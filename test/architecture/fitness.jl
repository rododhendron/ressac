# test/architecture/fitness.jl
#
# Les mesures des fitness functions d'architecture (docs/architecture.md, § 4).
# Lecture du SOURCE uniquement : `Meta.parseall` sur chaque fichier de src/,
# sans charger Ressac. Les commentaires disparaissent au parse et les
# docstrings sont des chaînes : un mot de la doc ne compte jamais comme
# une dépendance.
#
# Chaque mesure rend un ensemble de clés lisibles (« fichier → nom »…) ou un
# nombre. test_architecture.jl les compare à baseline.toml : une clé
# nouvelle échoue (régression), une clé disparue échoue aussi (le progrès
# doit être acté en baissant la baseline). Régénérer :
#
#     RESSAC_FITNESS_UPDATE=1 julia --project=. test/test_architecture.jl
#
# Ce module ne dépend que de la bibliothèque standard.

module ArchFitness

using TOML

const ROOT = normpath(joinpath(@__DIR__, "..", ".."))
const SRC = joinpath(ROOT, "src")
const TESTDIR = joinpath(ROOT, "test")

# ── Les couches ──────────────────────────────────────────────────────
# La table est normative : docs/architecture.md § 2 la reprend.

"""
    layers() -> (order::Vector{String}, rules::Vector{Pair{Regex,String}})

Les couches du plus bas au plus haut, et la règle qui range un fichier
(première règle qui correspond). `Ressac.jl` (racine de composition) n'a
pas de couche : il a le droit de tout connaître.
"""
function layers()
    t = TOML.parsefile(joinpath(@__DIR__, "layers.toml"))
    order = String.(t["order"])
    rules = Pair{Regex,String}[Regex(r["pattern"]) => String(r["layer"]) for r in t["rule"]]
    return (order, rules)
end

function layer_of(file::AbstractString, rules)
    for (rx, l) in rules
        occursin(rx, file) && return l
    end
    return nothing
end

src_files() = sort!([f for f in readdir(SRC) if endswith(f, ".jl")])

# Mémoïsé par (fichier, date de modification) : chaque mesure relit tout src/.
const _PARSED = Dict{String,Tuple{Float64,Any}}()
function parse_file(f)
    path = joinpath(SRC, f)
    t = mtime(path)
    hit = get(_PARSED, f, nothing)
    hit !== nothing && hit[1] == t && return hit[2]
    ex = Meta.parseall(read(path, String); filename = f)
    _PARSED[f] = (t, ex)
    return ex
end

# ── Définitions de premier niveau ────────────────────────────────────

_unwrap_doc(ex) = (ex isa Expr && ex.head === :macrocall && length(ex.args) >= 4 &&
                   ex.args[1] == GlobalRef(Core, Symbol("@doc"))) ? ex.args[end] : ex

# Le nom défini par une signature `f(x)`, `f(x)::T`, `f(x) where T`, ou `nothing`
# pour une méthode ajoutée à une fonction d'un autre module (`TK.update!`).
function _sig_name(sig)
    while sig isa Expr && sig.head in (:where, :(::))
        sig = sig.args[1]
    end
    sig isa Expr && sig.head === :call || return nothing
    f = sig.args[1]
    f isa Symbol && return f
    f isa Expr && f.head === :curly && f.args[1] isa Symbol && return f.args[1]
    return nothing
end

_lhs_name(x) = x isa Symbol ? x :
               (x isa Expr && x.head === :(::) && x.args[1] isa Symbol) ? x.args[1] :
               (x isa Expr && x.head === :curly && x.args[1] isa Symbol) ? x.args[1] : nothing

"""
    toplevel_defs(ex) -> Vector{Tuple{Symbol,Symbol,Any}}

(nom, nature, valeur) de chaque définition de premier niveau — y compris
dans un `module` imbriqué (SynthDSL). Nature : `:function`, `:const`,
`:global`, `:type`, `:macro`.
"""
function toplevel_defs(ex, out = Tuple{Symbol,Symbol,Any}[])
    ex = _unwrap_doc(ex)
    ex isa Expr || return out
    h = ex.head
    if h === :toplevel || h === :block
        foreach(a -> toplevel_defs(a, out), ex.args)
    elseif h === :module
        toplevel_defs(ex.args[3], out)
    elseif h === :macrocall && _dotted(ex.args[1]) in ("@kwdef", "Base.@kwdef", "@static", "Base.@static",
                                             "@inline", "@noinline", "@generated", "@doc", "Core.@doc")
        toplevel_defs(ex.args[end], out)
    elseif h === :if
        foreach(a -> toplevel_defs(a, out), ex.args[2:end])
    elseif h === :function || (h === :(=) && _sig_name(ex.args[1]) !== nothing)
        n = _sig_name(ex.args[1])
        n === nothing || push!(out, (n, :function, nothing))
    elseif h === :macro
        n = _sig_name(ex.args[1])
        n === nothing || push!(out, (Symbol("@", n), :macro, nothing))
    elseif h === :struct || h === :abstract || h === :primitive
        n = _lhs_name(h === :struct ? ex.args[2] : ex.args[1])
        n isa Expr && (n = nothing)
        hd = h === :struct ? ex.args[2] : ex.args[1]
        if hd isa Expr && hd.head === :(<:)
            n = _lhs_name(hd.args[1])
        end
        n === nothing || push!(out, (n, :type, nothing))
    elseif h === :const
        a = ex.args[1]
        if a isa Expr && a.head === :(=)
            n = _lhs_name(a.args[1])
            n === nothing || push!(out, (n, :const, a.args[2]))
        end
    elseif h === :global
        for a in ex.args
            if a isa Expr && a.head === :(=)
                n = _lhs_name(a.args[1]); n === nothing || push!(out, (n, :global, a.args[2]))
            elseif a isa Symbol
                push!(out, (a, :global, nothing))
            end
        end
    elseif h === :(=)
        n = _lhs_name(ex.args[1])
        n === nothing || push!(out, (n, :global, ex.args[2]))
    end
    return out
end

"""
    owners() -> Dict{Symbol,String}

Le fichier qui définit chaque nom — seulement les noms définis dans UN
fichier (une fonction générique étendue partout, `render!`, n'a pas de
propriétaire et ne crée pas d'arête).
"""
function owners()
    seen = Dict{Symbol,Set{String}}()
    for f in src_files(), (n, _, _) in toplevel_defs(parse_file(f))
        push!(get!(seen, n, Set{String}()), f)
    end
    return Dict(n => first(fs) for (n, fs) in seen if length(fs) == 1)
end

"""
    multi_layer_defs() -> Set{String}

« nom : couche1, couche2 » pour chaque nom défini dans des fichiers de
couches différentes. Un tel nom n'a pas de propriétaire (`owners`) : il
échappe à FF-COUCHES. Ce cliquet empêche de contourner la règle en
redéfinissant un nom dans une seconde couche. Les fonctions génériques
étendues partout (`render!`, `handle_key!`) y figurent : c'est voulu, elles
sont gelées comme le reste.
"""
function multi_layer_defs()
    (_, rules) = layers()
    seen = Dict{Symbol,Set{String}}()
    for f in src_files(), (n, _, _) in toplevel_defs(parse_file(f))
        l = layer_of(f, rules)
        l === nothing && continue
        push!(get!(seen, n, Set{String}()), l)
    end
    return Set("$n : " * join(sort!(collect(ls)), ", ") for (n, ls) in seen if length(ls) > 1)
end

# ── Références d'un fichier ──────────────────────────────────────────
# Ce qui compte comme utiliser un nom : l'appeler, l'utiliser comme type,
# l'atteindre qualifié (`SynthDSL._x`), ou le lire quand il n'est jamais une
# variable locale du fichier (argument, affectation, boucle). Les symboles
# littéraux (`:lookup`) sont des QuoteNode : jamais des références.

function _locals!(ex, acc::Set{Symbol})
    ex isa Expr || return acc
    h = ex.head
    if h in (:(=), :local, :for, :let, :(->), :kw, :function)
        _bind!(ex.args[1], acc)
    elseif h === :generator
        for a in ex.args[2:end]
            a isa Expr && a.head === :filter ? foreach(b -> _bind!(b, acc), a.args[2:end]) : _bind!(a, acc)
        end
    end   # :do : le lambda (args[2]) est un `->`, déjà traité par la récursion
    foreach(a -> _locals!(a, acc), ex.args)
    return acc
end
function _bind!(x, acc)
    if x isa Symbol
        push!(acc, x)
    elseif x isa Expr
        h = x.head
        h === :call && (foreach(a -> _bind!(a, acc), x.args[2:end]); return)
        h in (:., :ref, :curly, :quote) && return
        h in (:(=), :kw, :(<:), :(>:)) && (_bind!(x.args[1], acc); return)  # pas la valeur
        h === :(::) && (length(x.args) == 2 && _bind!(x.args[1], acc); return) # pas le type
        foreach(a -> _bind!(a, acc), x.args)
    end
end

function _refs!(ex, acc::Vector{Symbol}, weak::Vector{Symbol})
    if ex isa Symbol
        push!(weak, ex)
    elseif ex isa Expr
        h = ex.head
        if h === :call && ex.args[1] isa Symbol
            push!(acc, ex.args[1])
            foreach(a -> _refs!(a, acc, weak), ex.args[2:end])
            return
        elseif h === :macrocall && ex.args[1] isa Symbol
            push!(acc, ex.args[1])
        elseif h === :. && length(ex.args) == 2 && ex.args[2] isa QuoteNode && ex.args[2].value isa Symbol
            push!(acc, ex.args[2].value)
            _refs!(ex.args[1], acc, weak)
            return
        elseif h === :(::)
            # `x::T` : seul T est une référence ; x est un nom local.
            length(ex.args) == 2 && _refs!(ex.args[1], acc, weak)
            t = ex.args[end]
            t isa Symbol ? push!(acc, t) : _refs!(t, acc, weak)
            return
        elseif h in (:curly, :(<:))
            for a in ex.args
                a isa Symbol ? push!(acc, a) : _refs!(a, acc, weak)
            end
            return
        elseif h === :quote
            return
        end
        foreach(a -> a isa QuoteNode ? nothing : _refs!(a, acc, weak), ex.args)
    end
    return
end

"""
    file_refs(f) -> Set{Symbol}

Les noms que le fichier `f` utilise (voir ci-dessus), hors ceux qu'il définit.
"""
function file_refs(f)
    ex = parse_file(f)
    strong, weak = Symbol[], Symbol[]
    _refs!(ex, strong, weak)
    locals = _locals!(ex, Set{Symbol}())
    own = Set(first.(toplevel_defs(ex)))
    out = Set{Symbol}(strong)
    for s in weak
        s in locals || push!(out, s)
    end
    return setdiff(out, own)
end

# ── FF-COUCHES : aucune dépendance vers une couche plus haute ────────

"""
    layer_violations() -> Set{String}

« fichier → nom (fichier_du_nom) » pour chaque nom qu'un fichier utilise
et qui est défini dans une couche plus haute que la sienne.
"""
function layer_violations()
    (order, rules) = layers()
    rank = Dict(l => i for (i, l) in enumerate(order))
    own = owners()
    out = Set{String}()
    for f in src_files()
        lf = layer_of(f, rules)
        lf === nothing && continue
        for n in file_refs(f)
            g = get(own, n, nothing)
            (g === nothing || g == f) && continue
            lg = layer_of(g, rules)
            lg === nothing && continue
            rank[lg] > rank[lf] && push!(out, "$f → $n ($g)")
        end
    end
    return out
end

"""
    unlayered_files() -> Set{String}

Les fichiers de src/ qu'aucune règle de layers.toml ne range (sauf la racine).
"""
unlayered_files() = Set(f for f in src_files()
                        if f != "Ressac.jl" && layer_of(f, layers()[2]) === nothing)

# ── FF-GLOBAUX : l'état mutable au niveau du module ──────────────────

const _MUTABLE_CTORS = (:Ref, :RefValue, :Dict, :IdDict, :Set, :WeakKeyDict, :Vector,
                        :Channel, :Atomic, :IOBuffer, :BitVector, :Condition, :Event,
                        :zeros, :ones, :fill, :similar,
                        # Disponibles depuis que Ressac demande Julia ≥ 1.13 :
                        # `Memory`, `AtomicMemory`, `Lockable` (1.11),
                        # `OncePerProcess`, `OncePerThread`, `OncePerTask`
                        # (1.12). Ils portent un état de module comme un `Ref`.
                        :Memory, :AtomicMemory, :Lockable,
                        :OncePerProcess, :OncePerThread, :OncePerTask)
# Les verrous (`ReentrantLock()`) ne comptent pas : ils gardent un état, ils
# n'en sont pas un.

# Les `mutable struct` définies dans src/ : une instance tenue par un `const`
# est un état global au même titre qu'un `Ref` (ajouté le 2026-12-19, étape
# A3 ; avant, `SCOPE_STATE` ou `DEFAULT_SCHEDULER_HOOKS` échappaient à la
# mesure).
function mutable_struct_names()
    out = Set{Symbol}()
    for f in src_files()
        _walk(parse_file(f)) do ex
            if ex isa Expr && ex.head === :struct && ex.args[1] === true
                hd = ex.args[2]
                hd isa Expr && hd.head === :(<:) && (hd = hd.args[1])
                n = _lhs_name(hd)
                n isa Symbol && push!(out, n)
            end
        end
    end
    return out
end

function _is_mutable_init(v, mstructs::Set{Symbol} = Set{Symbol}())
    v isa Expr || return false
    if v.head === :call
        f = v.args[1]
        f isa Expr && f.head === :curly && (f = f.args[1])
        f isa Expr && f.head === :. && (f = f.args[end] isa QuoteNode ? f.args[end].value : nothing)
        return f in _MUTABLE_CTORS || f in mstructs
    end
    # `T[]` et `[]` vides : un vecteur qu'on remplira. Un `T[a, b]` ou
    # `[a, b]` littéral est une table : non compté (limite, § 4.3).
    v.head === :ref && length(v.args) == 1 && return true
    v.head === :vect && isempty(v.args) && return true
    # `const X = let … ; Dict(…) end` : la valeur est la dernière expression.
    if v.head === :let || v.head === :block
        body = v.head === :let ? v.args[end] : v
        body isa Expr && body.head === :block || return _is_mutable_init(body, mstructs)
        i = findlast(a -> !(a isa LineNumberNode), body.args)
        return i !== nothing && _is_mutable_init(body.args[i], mstructs)
    end
    return false
end

"""
    mutable_globals() -> Set{String}

« fichier :: NOM » pour chaque global mutable : `const X = Ref/Dict/Set/…()`,
`const X = T[]`, `const X = let … Dict(…) end`, `const X = S(…)` où `S` est
une `mutable struct` de src/, et tout global non `const`. Ne voit pas les
tables littérales `const X = [a, b]` : limite connue
(docs/architecture.md § 4.3).
"""
function mutable_globals()
    out = Set{String}()
    mstructs = mutable_struct_names()
    for f in src_files(), (n, kind, v) in toplevel_defs(parse_file(f))
        if kind === :global || (kind === :const && _is_mutable_init(v, mstructs))
            push!(out, "$f :: $n")
        end
    end
    return out
end

# ── Recherche d'appels dans l'AST ────────────────────────────────────

function _walk(f, ex)
    f(ex)
    ex isa Expr && foreach(a -> _walk(f, a), ex.args)
end

_dotted(ex) = ex isa Symbol ? String(ex) :
              (ex isa Expr && ex.head === :. && length(ex.args) == 2 &&
               ex.args[2] isa QuoteNode && ex.args[2].value isa Symbol) ?
                  _dotted(ex.args[1]) * "." * String(ex.args[2].value) :
              (ex isa GlobalRef) ? string(ex.mod, ".", ex.name) : ""

"""
    count_sites(pred) -> Set{String}

« fichier ×n » pour chaque fichier où `pred(expr)` est vrai n fois (n > 0).
Granularité : le fichier. Le cliquet voit un site de plus ou de moins dans
un fichier (le compte change), mais pas un site déplacé d'une fonction à
une autre du même fichier.
"""
function count_sites(pred)
    out = Set{String}()
    for f in src_files()
        n = 0
        _walk(e -> (pred(e) && (n += 1)), parse_file(f))
        n > 0 && push!(out, "$f ×$n")
    end
    return out
end

# FF-MAIN : le code du joueur et des plugins est évalué dans Main.
# `Core.eval(Main, …)`, `include(Main, …)`, `include_string(Main, …)`,
# `Main.eval(…)`, `Main.include(…)` et `@eval Main …`, directement ou par
# `invokelatest`.
# `_expose_plugin!(Main, …)` lie les noms d'un plugin chez le joueur (A8) :
# c'est une écriture dans `Main` comme une autre.
const _MAIN_EVAL_FNS = ("Core.eval", "Base.eval", "eval", "Base.include", "include",
                        "include_string", "Base.include_string", "_expose_plugin!")
function is_main_eval(e)
    e isa Expr || return false
    if e.head === :call
        d = _dotted(e.args[1])
        d in ("Main.eval", "Main.include", "Main.include_string") && return true
        d in ("invokelatest", "Base.invokelatest") && length(e.args) >= 3 &&
            return _dotted(e.args[2]) in _MAIN_EVAL_FNS && e.args[3] === :Main
        return d in _MAIN_EVAL_FNS && length(e.args) >= 2 && e.args[2] === :Main
    elseif e.head === :macrocall
        return _dotted(e.args[1]) in ("@eval", "Base.@eval") &&
               count(a -> !(a isa LineNumberNode), e.args[2:end]) >= 2 &&
               e.args[findfirst(a -> !(a isa LineNumberNode), e.args[2:end]) + 1] === :Main
    end
    return false
end

# FF-SYNTHDSL : le code `@synth` du joueur (et des plugins) s'évalue dans le
# module `SynthDSL` lui-même : `Core.eval(SynthDSL, …)`,
# `include_string(SynthDSL, …)`, directement ou par `invokelatest`. Mesuré
# depuis A9, avant de le déplacer (plan d'architecture, « A8 et A9 »).
function is_synthdsl_eval(e)
    e isa Expr && e.head === :call || return false
    d = _dotted(e.args[1])
    d in ("invokelatest", "Base.invokelatest") && length(e.args) >= 3 &&
        return _dotted(e.args[2]) in _MAIN_EVAL_FNS && e.args[3] === :SynthDSL
    return d in _MAIN_EVAL_FNS && length(e.args) >= 2 && e.args[2] === :SynthDSL
end

# FF-PLUGIN-NOMMÉ : le cœur atteint un plugin par son nom : `Main.X`,
# `getfield(Main, :X)`, `isdefined(Main, :X)`. `Main.eval` et `Main.include`
# relèvent de FF-MAIN.
function main_access_name(e)
    e isa Expr || return nothing
    if e.head === :. && e.args[1] === :Main && length(e.args) == 2 &&
       e.args[2] isa QuoteNode && e.args[2].value isa Symbol
        n = e.args[2].value
        return n in (:eval, :include, :include_string) ? nothing : n
    elseif e.head === :call && _dotted(e.args[1]) in ("getfield", "isdefined", "Base.getfield",
                                                     "Base.isdefined", "getproperty") &&
           length(e.args) >= 3 && e.args[2] === :Main && e.args[3] isa QuoteNode
        return e.args[3].value
    end
    return nothing
end
is_main_access(e) = main_access_name(e) !== nothing
# Les noms de dossiers de plugins (« chaos », « reservoir » sont aussi des mots
# ordinaires du texte : seuls les noms à tiret sont sans ambiguïté).
is_plugin_const(e) = e isa Expr && e.head === :const && e.args[1] isa Expr &&
                     e.args[1].head === :(=) && is_plugin_literal(e.args[1].args[2])
is_plugin_literal(e) = e isa String && e in ("user-synths", "sc-discoverer", "synth-seeds",
                                             "starter-instruments", "superdirt-synths")

"""
    plugin_name_refs() -> Set{String}

« fichier → Main.X » et « fichier → "nom-de-plugin" ×n ».
"""
function plugin_name_refs()
    out = Set{String}()
    for f in src_files()
        lits = 0
        _walk(parse_file(f)) do e
            n = main_access_name(e)
            n === nothing || push!(out, "$f → Main.$n")
            is_plugin_literal(e) && (lits += 1)
            # Le nom déclaré une fois en constante (`const USER_SYNTHS_PLUGIN =
            # "user-synths"`, paths.jl) est le réglage, pas une répétition.
            is_plugin_const(e) && (lits -= 1)
        end
        lits > 0 && push!(out, "$f → littéral de plugin ×$lits")
    end
    return out
end

# FF-TÂCHES : chaque tâche, thread ou minuterie lancé hors de `_background!`.
# Les macros `@async`/`@spawn`/`@threads` sous toutes leurs formes
# qualifiées, `Task(f)` et `Timer(f, délai)` (la forme à rappel : un
# `Timer(délai)` seul n'exécute rien).
const _SPAWN_MACROS = ("@async", "Base.@async", "@spawn", "Threads.@spawn",
                       "Base.Threads.@spawn", "@threads", "Threads.@threads",
                       "Base.Threads.@threads")
function is_task_spawn(e)
    e isa Expr || return false
    e.head === :macrocall && return _dotted(e.args[1]) in _SPAWN_MACROS
    if e.head === :call
        d = _dotted(e.args[1])
        d in ("Task", "Core.Task", "Base.Task") && return true
        d in ("Timer", "Base.Timer") &&
            count(a -> !(a isa Expr && a.head === :parameters), e.args[2:end]) >= 2 && return true
    elseif e.head === :do && e.args[1] isa Expr && e.args[1].head === :call
        # `Timer(délai) do t … end` : le rappel est le bloc do.
        return _dotted(e.args[1].args[1]) in ("Timer", "Base.Timer")
    end
    return false
end

# ── FF-TESTS-PRIVÉS : les tests passent par l'API publique ───────────

"""
    private_names_in_tests() -> Set{String}

Les noms privés (`_x`) de Ressac que la suite atteint, par `Ressac._x`
(ou `Ressac.Live._x`, à travers un sous-module de couche ou `SynthDSL` ;
les internes d'un plugin, `Ressac.Session.Plugin._x`, n'en sont pas) ou par
`using/import Ressac: _x`. Tous les `.jl` de test/, sous-dossiers
compris, sauf test/architecture. Lecture textuelle (pas de parse) : un nom
cité dans un commentaire compte aussi, ce qui ne fait que durcir le cliquet.
"""
function private_names_in_tests()
    out = Set{String}()
    for (dir, _, files) in walkdir(TESTDIR)
        occursin("architecture", relpath(dir, TESTDIR)) && continue
        for f in files
            endswith(f, ".jl") || continue
            text = read(joinpath(dir, f), String)
            for m in eachmatch(r"Ressac\.(?:(?:Patterns|Transport|Synth|SynthDSL|Plugins|Live)\.)*(_[A-Za-z0-9_!]+)", text)
                push!(out, m.captures[1])
            end
            for m in eachmatch(r"(?:using|import)\s+(?:\.\.?)?Ressac\s*:\s*([^\n]+)", text)
                for n in split(m.captures[1], ',')
                    n = strip(first(split(n, r"\s+as\s+")))
                    startswith(n, "_") && push!(out, n)
                end
            end
        end
    end
    return out
end

# ── FF-INCLUDES et FF-CARTE : la carte des fichiers reste vraie ──────

"""
    include_list() -> Vector{String}

Les fichiers inclus par src/Ressac.jl, dans l'ordre.
"""
function include_list()
    out = String[]
    _walk(parse_file("Ressac.jl")) do e
        if e isa Expr && e.head === :call && e.args[1] === :include && e.args[2] isa String
            push!(out, e.args[2])
        end
    end
    return out
end

"""
    doc_map_gaps(doc) -> (absents::Set{String}, fantomes::Set{String})

Les fichiers de src/ que la page `doc` ne nomme pas, et les `*.jl` qu'elle
nomme sans qu'ils existent (dans src/, test/ ou scripts/).
"""
function doc_map_gaps(doc::AbstractString)
    text = read(joinpath(ROOT, doc), String)
    named = Set(m.match for m in eachmatch(r"[A-Za-z0-9_]+\.jl", text))
    files = Set(src_files())
    absent = setdiff(files, named)
    exists(n) = n in files || isfile(joinpath(TESTDIR, n)) || isfile(joinpath(ROOT, "scripts", n)) ||
                isfile(joinpath(TESTDIR, "architecture", n))
    phantom = Set(n for n in named if !exists(n))
    return (absent, phantom)
end

# ── Le relevé complet ────────────────────────────────────────────────

"""
    measure() -> Dict{String,Any}

Toutes les mesures statiques, sous les clés de baseline.toml.
"""
function measure()
    return Dict{String,Any}(
        "layer_violations"   => sort!(collect(layer_violations())),
        "mutable_globals"    => sort!(collect(mutable_globals())),
        "main_eval_sites"    => sort!(collect(count_sites(is_main_eval))),
        "plugin_name_refs"   => sort!(collect(plugin_name_refs())),
        "synthdsl_eval_sites" => sort!(collect(count_sites(is_synthdsl_eval))),
        "task_spawn_sites"   => sort!(collect(count_sites(is_task_spawn))),
        "private_test_names" => sort!(collect(private_names_in_tests())),
        "multi_layer_defs"   => sort!(collect(multi_layer_defs())),
    )
end

end # module ArchFitness
