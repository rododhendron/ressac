# src/genome_operators.jl
# Opérateurs = fonctions (Genome[, rng]) -> mutent en place, puis repair!.
# Paramétrique, structurel, croisement.
using Random: Random, AbstractRNG

_copy_genome(g::Genome) = deserialize_genome(serialize_genome(g))

# ── Conservation « biologique » ────────────────────────────────────
# Les nœuds essentiels = l'épine dorsale qui rend le son audible : les
# sources atteignables depuis la sortie + le nœud de sortie. On les mute
# MOINS (comme les gènes essentiels), en laissant la variance aux nœuds
# périphériques/décoratifs.
function _essential_nodes(g::Genome)
    ess = Set{Int}()
    g.output_id == 0 && return ess
    push!(ess, g.output_id)
    for id in _reachable_from_output(g)
        n = g.nodes[id]
        spec = ugen_spec(n.ugen)
        spec === nothing && continue
        (spec.role === :source && n.ugen !== :FbIn) && push!(ess, id)
    end
    return ess
end

# Tire un id de nœud en évitant l'essentiel avec proba `conservation`.
function _pick_node(g::Genome, rng::AbstractRNG; conservation::Float64 = 0.85)
    ids = collect(keys(g.nodes))
    isempty(ids) && return nothing
    if rand(rng) < conservation
        ess = _essential_nodes(g)
        peripheral = [i for i in ids if !(i in ess)]
        isempty(peripheral) || return rand(rng, peripheral)
    end
    return rand(rng, ids)
end

# Les opérateurs ne manient que ce que le catalogue décrit. Un génome
# remonté d'un texte (sculpt, graine prise dans un synth du joueur) contient
# aussi des UGens sans fiche et des nœuds de structure (tableaux, méthodes) :
# ils sont laissés tels quels, jamais tirés au sort.

# Les constantes réglables : celles qui occupent un slot du catalogue.
function _const_slots(g::Genome)
    out = Tuple{Int,Int}[]   # (node_id, arg_index)
    for (id, n) in g.nodes
        spec = ugen_spec(n.ugen)
        spec === nothing && continue
        for (i, a) in enumerate(n.args)
            (a isa ConstArg && i <= length(spec.slots) && isfinite(a.value)) && push!(out, (id, i))
        end
    end
    return out
end

function op_perturb_const!(g::Genome, rng::AbstractRNG; radius::Float64 = 0.5)
    slots = _const_slots(g)
    isempty(slots) && return g
    (nid, i) = rand(rng, slots)
    n = g.nodes[nid]
    sp = ugen_spec(n.ugen).slots[i]
    cur = n.args[i].value
    if sp.lo <= cur <= sp.hi
        new = clamp(cur + randn(rng) * (sp.hi - sp.lo) * 0.25 * radius, sp.lo, sp.hi)
    else
        # Une valeur lue dans un texte peut sortir de la plage du catalogue
        # (un `* 250 + 550` qui balaie un filtre, un `* -1` qui inverse) :
        # la plage décrit ce que la mutation invente, pas ce qui est permis.
        # On bouge autour de la valeur, en proportion, sans la ramener.
        new = cur * exp(randn(rng) * 0.25 * radius)
    end
    n.args[i] = ConstArg(new)
    return g
end

function op_change_rate!(g::Genome, rng::AbstractRNG)
    ids = collect(keys(g.nodes))
    isempty(ids) && return g
    nid = rand(rng, ids)
    n = g.nodes[nid]
    spec = ugen_spec(n.ugen)
    spec === nothing && return g
    length(spec.rates) > 1 && (n.rate = rand(rng, spec.rates))
    return g
end

# Perturbe les CONTRÔLES du génome (freq/sustain/release) — ce qui fait
# varier la hauteur et l'enveloppe d'un candidat à l'autre. La freq est
# multipliée par un ratio (musical, borné) ; sustain/release jités.
function op_perturb_control!(g::Genome, rng::AbstractRNG; radius::Float64 = 0.5)
    g.controls[:freq] = clamp(control(g, :freq) * 2.0 ^ (randn(rng) * radius),
                              40.0, 4000.0)
    if rand(rng) < 0.5
        g.controls[:sustain] = clamp(control(g, :sustain) + randn(rng) * 0.3 * radius,
                                     0.1, 4.0)
    else
        g.controls[:release] = clamp(control(g, :release) + randn(rng) * 0.2 * radius,
                                     0.0, 2.0)
    end
    return g
end

# Cible d'énergie par défaut + raideur du ressort (cf. _apply_structural_op!).
# κ faible = rappel mou → l'énergie peut DÉPASSER la cible (oscillation),
# nécessaire pour découvrir les bons systèmes complexes (« permettre
# l'overflow »). Pas de plafond dur — juste une dérive de rappel.
const _DEFAULT_ENERGY_TARGET = 8.0
const _DEFAULT_STIFFNESS = 0.4

# Mutation = applique 1..k opérateurs selon le rayon, puis répare.
# radius 0 → uniquement paramétrique (1 perturbation).
# structural=false → GÈLE le graphe : aucun opérateur structurel n'est
#   tiré, seuls consts/rate/contrôles bougent (mode « réglage fin »).
# control_floor → plancher du rayon appliqué aux contrôles (pitch/env).
#   0.3 par défaut (variété de hauteur) ; 0.0 pour un tuning vraiment fin.
# target/stiffness → ressort d'énergie : au-dessus de la cible on élague,
#   en dessous on grossit (cf. _apply_structural_op!).
const _PARAM_OPS = Function[op_perturb_const!, op_change_rate!, op_perturb_control!]
const _STRUCT_OPS = Function[]   # rempli en bas de fichier (union grow+prune+neutre)

function mutate(g0::Genome, rng::AbstractRNG; radius::Float64 = 0.5,
                structural::Bool = true, control_floor::Float64 = 0.3,
                target::Float64 = _DEFAULT_ENERGY_TARGET,
                stiffness::Float64 = _DEFAULT_STIFFNESS)
    g = _copy_genome(g0)
    # Toujours bouger un peu les contrôles (pitch/enveloppe) → chaque
    # candidat a une hauteur distincte, même à faible rayon.
    op_perturb_control!(g, rng; radius = max(radius, control_floor))
    n_ops = 1 + floor(Int, radius * 3)
    for _ in 1:n_ops
        if structural && !isempty(_STRUCT_OPS) && rand(rng) < radius
            _apply_structural_op!(g, rng; target = target, stiffness = stiffness)
        else
            op = rand(rng, _PARAM_OPS)
            if op === op_perturb_const! || op === op_perturb_control!
                op(g, rng; radius = radius)
            else
                op(g, rng)
            end
        end
        repair!(g)   # normalise entre chaque op : invariants toujours tenus
    end
    repair_audible!(g)   # corrige les muets (source → sortie) ; no-op sinon
    repair!(g)
    return g
end

# Choix d'opérateur structurel piloté par l'ÉNERGIE (ressort doux vers la
# cible E*). p_grow = σ(κ·(E* − énergie)) : au-dessus de la cible on tend
# à élaguer, en dessous à grossir. Les ops neutres en taille (swap/rewire)
# gardent une part fixe. Aucun plafond dur : la dérive ramène toute seule.
function _apply_structural_op!(g::Genome, rng::AbstractRNG;
                               target::Float64 = _DEFAULT_ENERGY_TARGET,
                               stiffness::Float64 = _DEFAULT_STIFFNESS)
    if rand(rng) < 0.25                       # ops neutres en taille
        rand(rng, _NEUTRAL_OPS)(g, rng)
        return g
    end
    e = genome_energy(g)
    p_grow = 1.0 / (1.0 + exp(stiffness * (e - target)))
    pool = rand(rng) < p_grow ? _GROW_OPS : _PRUNE_OPS
    rand(rng, pool)(g, rng)
    return g
end

# ── Opérateurs structurels ─────────────────────────────────────────

# A slot that carries a signal (audio input OR modulatable control) —
# both are valid graft / rewire targets for structural mutation.
_is_signalish(kind::Symbol) = kind === :signal || kind === :audio

function _signal_slot_edges(g::Genome)
    # (node_id, arg_index) où le slot porte un signal.
    out = Tuple{Int,Int}[]
    for (id, n) in g.nodes
        spec = ugen_spec(n.ugen)
        spec === nothing && continue
        for (i, sp) in enumerate(spec.slots)
            _is_signalish(sp.kind) && i <= length(n.args) && push!(out, (id, i))
        end
    end
    return out
end

# Le slot où entre le signal qu'un nœud traite : son entrée audio s'il en a
# une (ce n'est pas toujours la première — `Median.ar(length, in)`), sinon
# son premier slot modulable. `nothing` pour une source sans entrée.
function _input_slot(spec::UGenSpec)
    i = findfirst(sp -> sp.kind === :audio, spec.slots)
    i === nothing || return i
    return findfirst(sp -> _is_signalish(sp.kind), spec.slots)
end

function _new_node_from_spec!(g::Genome, spec::UGenSpec, input::Arg)
    at = _input_slot(spec)
    args = Arg[i == at ? input : ConstArg(sp.default) for (i, sp) in enumerate(spec.slots)]
    return add_node!(g, spec.name, spec.rates[1], args)
end

function op_insert_node!(g::Genome, rng::AbstractRNG)
    edges = _signal_slot_edges(g)
    isempty(edges) && return g
    (nid, i) = rand(rng, edges)
    cands = vcat(catalog_by_role(:filter), catalog_by_role(:math))
    isempty(cands) && return g
    spec = rand(rng, cands)
    cur = g.nodes[nid].args[i]
    new_id = _new_node_from_spec!(g, spec, cur)
    g.nodes[nid].args[i] = NodeRef(new_id)
    return g
end

function op_remove_node!(g::Genome, rng::AbstractRNG)
    length(g.nodes) <= 1 && return g
    nid = _pick_node(g, rng)              # protège l'épine dorsale
    nid === nothing && return g
    n = g.nodes[nid]
    spec = ugen_spec(n.ugen)
    spec === nothing && return g          # hors catalogue : on n'y touche pas
    # Bypass through the node's signal path: prefer its audio input
    # (the real signal it processes), else any signalish slot.
    sig_idxs = [i for (i, sp) in enumerate(spec.slots)
                if _is_signalish(sp.kind) && i <= length(n.args)]
    audio_pos = findfirst(i -> spec.slots[i].kind === :audio, sig_idxs)
    pick = audio_pos !== nothing ? sig_idxs[audio_pos] :
           isempty(sig_idxs) ? nothing : sig_idxs[1]
    bypass = pick === nothing ? ConstArg(0.0) : n.args[pick]
    delete!(g.nodes, nid)
    for other in values(g.nodes), j in eachindex(other.args)
        other.args[j] isa NodeRef && other.args[j].id == nid &&
            (other.args[j] = bypass)
    end
    g.output_id == nid &&
        (g.output_id = bypass isa NodeRef ? bypass.id : 0)
    return g
end

function op_swap_ugen!(g::Genome, rng::AbstractRNG)
    isempty(g.nodes) && return g
    nid = _pick_node(g, rng)              # protège l'épine dorsale
    nid === nothing && return g
    n = g.nodes[nid]
    old = ugen_spec(n.ugen)
    old === nothing && return g           # hors catalogue : on n'y touche pas
    cands = [s for s in catalog_by_role(old.role) if s.name !== n.ugen]
    isempty(cands) && return g
    spec = rand(rng, cands)
    n.args = _remap_args(old, spec, n.args)
    n.ugen = spec.name
    n.rate in spec.rates || (n.rate = spec.rates[1])
    return g
end

# Les arguments d'un nœud qui change d'UGen : chaque slot du nouveau reprend
# l'argument du slot de même nom, à défaut le premier pas encore repris de
# même nature (un signal reste un signal, un scalaire un scalaire), à défaut
# sa valeur par défaut. Une constante reprise est ramenée dans la plage du
# nouveau slot : la fréquence 220 d'un Saw ne devient pas le `chaos = 220`
# d'un Logistic (plage 3.5–4).
function _remap_args(old::UGenSpec, new::UGenSpec, args::Vector{Arg})
    used = falses(length(args))
    take!(pred) = begin
        i = findfirst(k -> k <= length(old.slots) && !used[k] && pred(old.slots[k]), eachindex(args))
        i === nothing && return nothing
        used[i] = true
        args[i]
    end
    out = Arg[]
    for sp in new.slots
        a = take!(o -> o.name === sp.name)
        a === nothing && (a = take!(o -> o.kind === sp.kind))
        a === nothing && (a = take!(o -> _is_signalish(o.kind) && _is_signalish(sp.kind)))
        a === nothing && (a = ConstArg(sp.default))
        a isa ConstArg && sp.lo < sp.hi && (a = ConstArg(clamp(a.value, sp.lo, sp.hi)))
        push!(out, a)
    end
    return out
end

function op_rewire!(g::Genome, rng::AbstractRNG)
    edges = _signal_slot_edges(g)
    ids = collect(keys(g.nodes))
    (isempty(edges) || isempty(ids)) && return g
    (nid, i) = rand(rng, edges)
    g.nodes[nid].args[i] = NodeRef(rand(rng, ids))
    return g   # repair! casse un éventuel cycle
end

function op_graft_mod!(g::Genome, rng::AbstractRNG)
    slots = _const_slots(g)
    isempty(slots) && return g
    (nid, i) = rand(rng, slots)
    mods = catalog_by_role(:mod)
    isempty(mods) && return g
    spec = rand(rng, mods)
    mod_id = _new_node_from_spec!(g, spec, ConstArg(spec.slots[1].default))
    g.nodes[nid].args[i] = NodeRef(mod_id)
    return g
end

function op_add_feedback!(g::Genome, rng::AbstractRNG)
    edges = _signal_slot_edges(g)
    isempty(edges) && return g
    # un seul FbIn par génome (SC n'autorise qu'un LocalIn par SynthDef).
    fb_ids = [id for (id, n) in g.nodes if n.ugen === :FbIn]
    fb = isempty(fb_ids) ? add_node!(g, :FbIn, :ar, Arg[]) : first(fb_ids)
    (nid, i) = rand(rng, edges)
    nid == fb && return g                       # ne pas auto-référencer FbIn
    g.nodes[nid].args[i] = NodeRef(fb)
    return g
end

# Duplique un GROUPE FONCTIONNEL : clone le sous-graphe enraciné sur un
# nœud et mixe le clone en parallèle (comme une duplication de gène).
# Permet de construire de la complexité — oscillos détunés, filtres
# doublés, etc. Borné pour éviter l'explosion combinatoire.
function op_duplicate_subgraph!(g::Genome, rng::AbstractRNG)
    length(g.nodes) >= 30 && return g          # garde-fou de sécurité (pas un cap)
    ids = collect(keys(g.nodes))
    isempty(ids) && return g
    root = rand(rng, ids)
    sub = collect(_subtree_ids(g, root))
    # Les edges du graphe EXISTANT, relevées avant le clonage : un Mix posé
    # dans le clone bouclerait sur sa propre racine (cycle) et laisserait le
    # clone détaché de la sortie — repair! le casserait puis l'élaguerait.
    edges = _signal_slot_edges(g)
    remap = Dict{Int,Int}()
    for old in sub
        remap[old] = g.next_id; g.next_id += 1
    end
    for old in sub
        dn = g.nodes[old]
        newargs = Arg[a isa NodeRef && haskey(remap, a.id) ? NodeRef(remap[a.id]) : a
                      for a in dn.args]
        g.nodes[remap[old]] = UGenNode(remap[old], dn.ugen, dn.rate, newargs)
    end
    # Mixe le clone en parallèle sur une edge signal (le clone et
    # l'existant se superposent → épaississement / détune).
    if !isempty(edges)
        (nid, i) = rand(rng, edges)
        existing = g.nodes[nid].args[i]
        mixid = add_node!(g, :Mix, :ar, Arg[existing, NodeRef(remap[root])])
        g.nodes[nid].args[i] = NodeRef(mixid)
    end
    return g
end

# Opérateurs structurels classés par effet sur l'ÉNERGIE :
#   grow   → ajoutent de la complexité (insert, mod, feedback, duplication)
#   prune  → en retirent (remove)
#   neutre → réorganisent sans changer la taille (swap, rewire)
# Le ressort d'énergie (_apply_structural_op!) choisit grow vs prune selon
# l'énergie courante ; les neutres gardent une part fixe.
const _GROW_OPS = Function[op_insert_node!, op_graft_mod!,
                           op_add_feedback!, op_add_feedback!,   # ×2 : feedback plus fréquent
                           op_duplicate_subgraph!]
const _PRUNE_OPS = Function[op_remove_node!]
const _NEUTRAL_OPS = Function[op_swap_ugen!, op_rewire!]
append!(_STRUCT_OPS, vcat(_GROW_OPS, _PRUNE_OPS, _NEUTRAL_OPS))

# ── Croisement (swap de sous-graphe) ───────────────────────────────

function _subtree_ids(g::Genome, root::Int, acc = Set{Int}())
    (root in acc || !haskey(g.nodes, root)) && return acc
    push!(acc, root)
    for a in g.nodes[root].args
        a isa NodeRef && _subtree_ids(g, a.id, acc)
    end
    return acc
end

function crossover(a0::Genome, b0::Genome, rng::AbstractRNG)
    child = _copy_genome(b0)
    isempty(a0.nodes) && (repair!(child); return child)
    donor_root = rand(rng, collect(keys(a0.nodes)))
    ids = collect(_subtree_ids(a0, donor_root))
    remap = Dict{Int,Int}()
    for old in ids
        remap[old] = child.next_id
        child.next_id += 1
    end
    for old in ids
        dn = a0.nodes[old]
        newargs = Arg[]
        for arg in dn.args
            push!(newargs, arg isa NodeRef && haskey(remap, arg.id) ?
                           NodeRef(remap[arg.id]) : arg)
        end
        child.nodes[remap[old]] = UGenNode(remap[old], dn.ugen, dn.rate, newargs)
    end
    edges = _signal_slot_edges(child)
    if !isempty(edges)
        (nid, i) = rand(rng, edges)
        child.nodes[nid].args[i] = NodeRef(remap[donor_root])
    end
    repair!(child)
    repair_audible!(child)
    repair!(child)
    return child
end
