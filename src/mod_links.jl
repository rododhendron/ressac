# src/mod_links.jl
# Moduler plusieurs drones. Tout ce qui se module a une adresse :
#   « son.argument »  — un argument d'un drone vivant (synth_drone.jl) ;
#   « nom »           — un lien (`@link`), une réglette qui en pilote plusieurs.
# Trois choses parlent en adresses : le clavier (mode MODUL, app_modul.jl),
# les liens, et les boutons MIDI (`@cc`, midi.toml). Ce fichier ne connaît
# pas l'app : il tient les registres et parle aux drones.

# ── Le pas : ce que vaut un cran ─────────────────────────────────────
# Cinq crans du plus fin au plus gros. Une grandeur « fréquence » avance
# en cents, une grandeur linéaire en fractions de son défaut, un lien en
# positions de sa plage.
const _PAS_CENTS = (1.0, 10.0, 50.0, 200.0, 1200.0)
const _PAS_LIN = (0.001, 0.01, 0.05, 0.25, 1.0)
const _PAS_LINK = (1, 2, 5, 10, 25)
const _PAS_DEFAULT = 3
const _PAS = Dict{String,Int}()            # adresse => cran choisi

mod_address(id::Symbol, key::Symbol) = string(id, ".", key)
arg_pas(addr::AbstractString) = get(_PAS, addr, _PAS_DEFAULT)
link_pas(addr::AbstractString) = get(_PAS, addr, 1)

# Une grandeur « fréquence » : positive, défaut ≥ 10. Elle se module en log.
_arg_is_log(cur::Float64, default::Float64) = cur > 0 && default >= 10

"""
    drone_step(cur, default, steps; pas = 3) -> Float64

`steps` crans depuis `cur`. Le cran vaut `_PAS_CENTS[pas]` cents pour une
fréquence, `_PAS_LIN[pas]` fois le défaut (au moins 1) sinon.
"""
function drone_step(cur::Float64, default::Float64, steps::Int; pas::Int = _PAS_DEFAULT)
    pas = clamp(pas, 1, length(_PAS_CENTS))
    if _arg_is_log(cur, default)
        return clamp(cur * 2.0^(steps * _PAS_CENTS[pas] / 1200), 1e-3, 1e6)
    end
    unit = max(abs(default), 1.0) * _PAS_LIN[pas]
    return clamp(cur + steps * unit, -1e6, 1e6)
end

function _mod_num(v::Real)
    r = round(Float64(v); sigdigits = 4)
    return (isinteger(r) && abs(r) < 1e7) ? string(Int(r)) : string(r)
end

# Les cinq crans d'un argument, dans son unité.
function pas_labels(cur::Float64, default::Float64)
    _arg_is_log(cur, default) && return ["1 cent", "10 cents", "50 cents", "1 ton", "octave"]
    unit = max(abs(default), 1.0)
    return [_mod_num(unit * f) for f in _PAS_LIN]
end

# ── Les liens ────────────────────────────────────────────────────────

"""
    Link

Une réglette qui en pilote plusieurs. `domain` : la valeur de la réglette
à chaque position ; `table[c, i]` : ce que reçoit la cible `c` à la
position `i` (la fonction de la cible déjà appliquée).
"""
mutable struct Link
    name::Symbol
    targets::Vector{Tuple{Symbol,Symbol}}     # (drone, argument)
    domain::Vector{Float64}
    table::Matrix{Float64}
    matrix::Bool                              # plage donnée en tableau : la position est une colonne
    pos::Int
    moved::Bool                               # rien n'est envoyé avant le premier geste
end

const _LINKS = Link[]

link_list() = copy(_LINKS)
link_get(name::Symbol) = (i = findfirst(l -> l.name === name, _LINKS); i === nothing ? nothing : _LINKS[i])
link_remove!(name::Symbol) = (filter!(l -> l.name !== name, _LINKS); delete!(_PAS, String(name)); nothing)

"""
    link_define!(name, domain, targets) -> Link

`targets` : des `(drone, argument, f | nothing)`. `domain` : une plage ou
un vecteur (la valeur de la réglette, passée à chaque `f`), ou un tableau
à deux dimensions — une ligne par cible, une colonne par position.
Redéfinir un lien garde sa position quand le nombre de positions n'a pas
changé.
"""
function link_define!(name::Symbol, domain, targets::Vector)
    nt = length(targets)
    val(f, x) = begin
        v = f === nothing ? x : Base.invokelatest(f, x)
        v isa Real || error("@link :$name — la fonction doit rendre un nombre, pas $(typeof(v))")
        Float64(v)
    end
    if domain isa AbstractMatrix
        size(domain, 1) == nt ||
            error("@link :$name — le tableau a $(size(domain, 1)) ligne(s) pour $nt variable(s) : une ligne par variable")
        n = size(domain, 2)
        n >= 1 || error("@link :$name — le tableau est vide")
        table = Float64[val(targets[c][3], domain[c, i]) for c in 1:nt, i in 1:n]
        dom = collect(1.0:n); ismat = true
    elseif domain isa AbstractVector
        n = length(domain)
        n >= 1 || error("@link :$name — la plage est vide")
        all(x -> x isa Real, domain) || error("@link :$name — la plage ne contient pas que des nombres")
        table = Float64[val(targets[c][3], domain[i]) for c in 1:nt, i in 1:n]
        dom = Float64[x for x in domain]; ismat = false
    else
        error("@link :$name — la plage doit être `0:0.01:1`, un vecteur, ou un tableau (une ligne par variable)")
    end
    old = link_get(name)
    keep = old !== nothing && length(old.domain) == n
    l = Link(name, Tuple{Symbol,Symbol}[(t[1], t[2]) for t in targets], dom, table, ismat,
             keep ? old.pos : 1, keep && old.moved)
    i = findfirst(x -> x.name === name, _LINKS)
    i === nothing ? push!(_LINKS, l) : (_LINKS[i] = l)
    l.moved && link_apply!(l)
    return l
end

"""
    link_apply!(l; only = nothing)

Pose sur chaque cible vivante la valeur de la position courante.
"""
function link_apply!(l::Link; only::Union{Nothing,Symbol} = nothing)
    for (c, (id, key)) in enumerate(l.targets)
        (only === nothing || only === id) || continue
        d = drone_get(id)
        (d === nothing || !(key in d.names)) && continue
        drone_set!(d, key, l.table[c, l.pos])
    end
    return l
end

link_move!(l::Link, pos::Integer) = (l.pos = clamp(Int(pos), 1, length(l.domain)); l.moved = true; link_apply!(l))

# Un drone vient de démarrer : les liens déjà bougés lui donnent leur valeur.
function links_apply_to!(id::Symbol)
    for l in _LINKS
        l.moved && link_apply!(l; only = id)
    end
    return
end

# Les liens qui pilotent cette adresse.
links_of(id::Symbol, key::Symbol) = [l for l in _LINKS if (id, key) in l.targets]

# « son.argument » ou « son.argument => f » dans un appel de macro.
function _link_target(a)
    if a isa Expr && a.head === :. && length(a.args) == 2 && a.args[1] isa Symbol && a.args[2] isa QuoteNode
        return (a.args[1], a.args[2].value, nothing)
    elseif a isa Expr && a.head === :call && length(a.args) == 3 && a.args[1] === :(=>)
        t = _link_target(a.args[2])
        (t === nothing || t[3] !== nothing) && return nothing
        return (t[1], t[2], a.args[3])
    end
    return nothing
end

"""
    @link :nom [plage] son.argument [=> f] …

Une réglette `nom` qui pilote plusieurs arguments de drones. Voir la fiche
`link`.
"""
macro link(name, args...)
    nm = name isa QuoteNode ? name.value : name
    nm isa Symbol || error("@link — le nom s'écrit `:ouverture`")
    rest = collect(Any, args)
    dom = :(0:0.01:1)
    (!isempty(rest) && _link_target(rest[1]) === nothing) && (dom = popfirst!(rest))
    isempty(rest) && error("@link :$nm — il manque les variables : `son.argument`, ou `son.argument => x -> …`")
    ts = Any[]
    for a in rest
        t = _link_target(a)
        t === nothing && error("@link :$nm — `$a` n'est pas une variable : écris `son.argument`, ou `son.argument => x -> …`")
        push!(ts, :(($(QuoteNode(t[1])), $(QuoteNode(t[2])), $(t[3] === nothing ? nothing : esc(t[3])))))
    end
    return :(link_define!($(QuoteNode(nm)), $(esc(dom)), Any[$(ts...)]))
end

# ── Les boutons (MIDI CC) ────────────────────────────────────────────

"""
    CCBinding

Un bouton lié à une adresse. `kind` : `:pot` (un potentiomètre à butée,
0–127 balaie la plage) ou `:enc` (un encodeur sans fin, un clic = un
cran). `lo`/`hi` : la plage, `NaN` pour celle par défaut. `chan` : −1 =
tous les canaux.
"""
struct CCBinding
    num::Int
    chan::Int
    target::String
    kind::Symbol
    lo::Float64
    hi::Float64
end

const _CC_FILE = CCBinding[]     # midi.toml : suit le matériel
const _CC_TEXT = CCBinding[]     # `@cc` dans le texte : suit le morceau, passe devant

"""
    cc_bindings() -> Vector{CCBinding}

Les liaisons en vigueur : celles du texte, puis celles du fichier dont le
numéro n'est pas repris dans le texte.
"""
function cc_bindings()
    taken = Set(b.num for b in _CC_TEXT)
    return vcat(_CC_TEXT, [b for b in _CC_FILE if !(b.num in taken)])
end
cc_for(target::AbstractString) = [b for b in cc_bindings() if b.target == target]

function cc_define!(num::Integer, target::AbstractString, kind::Symbol, lo::Real, hi::Real)
    kind in (:pot, :enc) || error("@cc $num — le type est `pot` (potentiomètre à butée) ou `enc` (encodeur sans fin), pas `$kind`")
    0 <= num <= 127 || error("@cc $num — un numéro de contrôleur va de 0 à 127")
    b = CCBinding(Int(num), -1, String(target), kind, Float64(lo), Float64(hi))
    filter!(x -> !(x.num == b.num && x.target == b.target), _CC_TEXT)
    push!(_CC_TEXT, b)
    return b
end

"""
    @cc numéro cible [pot|enc] [bas:haut]

Lie un bouton MIDI à `son.argument` ou à un lien, pour ce morceau. Voir
la fiche `cc`.
"""
macro cc(num, target, opts...)
    num isa Integer || error("@cc — le numéro du contrôleur d'abord : `@cc 21 son.argument`")
    t = _link_target(target)
    addr = t !== nothing && t[3] === nothing ? string(t[1], ".", t[2]) :
           target isa Symbol ? String(target) :
           target isa QuoteNode && target.value isa Symbol ? String(target.value) :
           error("@cc $num — la cible est `son.argument` ou le nom d'un lien")
    kind = :pot; range = nothing
    for o in opts
        s = o isa QuoteNode ? o.value : o
        if s isa Symbol
            kind = s
        elseif o isa Expr && o.head === :call && o.args[1] === :(:)
            range = o
        else
            error("@cc $num — `$o` : j'attends `pot`, `enc`, ou une plage `bas:haut`")
        end
    end
    r = range === nothing ? :((NaN, NaN)) : :(extrema($(esc(range))))
    return :(cc_define!($num, $addr, $(QuoteNode(kind)), $r...))
end

# La plage d'un potentiomètre sur un argument, quand elle n'est pas donnée :
# une octave de part et d'autre du défaut pour une fréquence, de zéro au
# double du défaut sinon.
function _cc_arg_range(b::CCBinding, default::Float64)
    isnan(b.lo) || return (b.lo, b.hi)
    default >= 10 && return (default / 2, default * 2)
    default == 0 && return (0.0, 1.0)
    return (min(0.0, 2default), max(0.0, 2default))
end

# Un encodeur « relatif » : 1–63 = vers le haut, 65–127 = vers le bas.
_cc_delta(val::Int) = val < 64 ? val : val - 128

function _cc_drive!(b::CCBinding, val::Int)
    dot = findlast('.', b.target)
    if dot === nothing
        l = link_get(Symbol(b.target))
        l === nothing && return false
        n = length(l.domain)
        lo, hi = isnan(b.lo) ? (1, n) : (clamp(round(Int, b.lo), 1, n), clamp(round(Int, b.hi), 1, n))
        pos = b.kind === :pot ? lo + round(Int, val / 127 * (hi - lo)) :
              clamp(l.pos + _cc_delta(val) * _PAS_LINK[clamp(link_pas(b.target), 1, 5)], lo, hi)
        link_move!(l, pos)
        return true
    end
    id = Symbol(b.target[1:prevind(b.target, dot)]); key = Symbol(b.target[nextind(b.target, dot):end])
    d = drone_get(id)
    (d === nothing || !(key in d.names)) && return false
    def = d.defaults[key]; cur = d.values[key]
    lo, hi = _cc_arg_range(b, def)
    v = if b.kind === :pot
        t = val / 127
        (lo > 0 && hi > 0 && def >= 10) ? lo * (hi / lo)^t : lo + t * (hi - lo)
    else
        w = drone_step(cur, def, _cc_delta(val); pas = arg_pas(b.target))
        isnan(b.lo) ? w : clamp(w, min(lo, hi), max(lo, hi))
    end
    drone_set!(d, key, v)
    return true
end

"""
    cc_apply!(num, val, chan) -> Vector{String}

Un bouton a bougé : chaque liaison de ce numéro pilote sa cible. Rend les
adresses touchées.
"""
function cc_apply!(num::Int, val::Int, chan::Int = 0)
    hit = String[]
    for b in cc_bindings()
        (b.num == num && (b.chan < 0 || b.chan == chan)) || continue
        _cc_drive!(b, clamp(val, 0, 127)) && push!(hit, b.target)
    end
    return hit
end

# ── midi.toml ────────────────────────────────────────────────────────

_cc_path() = joinpath(_config_dir(), "midi.toml")

"""
    cc_load!(path = _cc_path()) -> Int

Lit les liaisons du fichier. Une entrée mal formée est ignorée avec un
avertissement.
"""
function cc_load!(path::AbstractString = _cc_path())
    empty!(_CC_FILE)
    isfile(path) || return 0
    data = TOML.parsefile(path)
    for e in get(data, "cc", Any[])
        num = get(e, "num", nothing); target = get(e, "target", nothing)
        kind = Symbol(get(e, "kind", "pot")); r = get(e, "range", nothing)
        if !(num isa Integer && 0 <= num <= 127 && target isa AbstractString && kind in (:pot, :enc) &&
             (r === nothing || (r isa AbstractVector && length(r) == 2 && all(x -> x isa Real, r))))
            @warn "midi.toml : entrée ignorée (num 0–127, target \"son.argument\", kind pot|enc, range [bas, haut])" path e
            continue
        end
        chan = get(e, "chan", -1)
        push!(_CC_FILE, CCBinding(Int(num), chan isa Integer ? Int(chan) : -1, String(target), kind,
                                  r === nothing ? NaN : Float64(r[1]), r === nothing ? NaN : Float64(r[2])))
    end
    return length(_CC_FILE)
end

function cc_save!(path::AbstractString = _cc_path())
    mkpath(dirname(path))
    open(path, "w") do io
        println(io, "# Les boutons MIDI liés aux réglettes (mode MODUL : b sur une réglette, puis bouge le bouton).")
        println(io, "# kind : \"pot\" (potentiomètre à butée) ou \"enc\" (encodeur sans fin). range : [bas, haut], facultatif.")
        println(io, "# Une ligne `@cc 21 son.argument enc 200:4000` dans le texte passe devant, pour ce morceau.")
        for b in _CC_FILE
            println(io, "\n[[cc]]")
            println(io, "num = ", b.num)
            b.chan >= 0 && println(io, "chan = ", b.chan)
            println(io, "target = ", repr(b.target))
            println(io, "kind = \"", b.kind, "\"")
            isnan(b.lo) || println(io, "range = [", b.lo, ", ", b.hi, "]")
        end
    end
    return path
end

function cc_learn!(num::Int, target::AbstractString; kind::Symbol = :pot)
    any(b -> b.num == num && b.target == target, _CC_FILE) && return false
    push!(_CC_FILE, CCBinding(num, -1, String(target), kind, NaN, NaN))
    cc_save!()
    return true
end

function cc_unbind!(target::AbstractString)
    n = length(_CC_FILE)
    filter!(b -> b.target != target, _CC_FILE)
    n == length(_CC_FILE) && return 0
    cc_save!()
    return n - length(_CC_FILE)
end

# Bascule pot ⟷ enc pour les liaisons du fichier vers `target`.
function cc_toggle_kind!(target::AbstractString)
    kind = nothing
    for (i, b) in enumerate(_CC_FILE)
        b.target == target || continue
        kind = b.kind === :pot ? :enc : :pot
        _CC_FILE[i] = CCBinding(b.num, b.chan, b.target, kind, b.lo, b.hi)
    end
    kind === nothing || cc_save!()
    return kind
end

# ── L'état du mode MODUL (lu par l'app) ──────────────────────────────

mutable struct ModulState
    target::String        # l'adresse tenue
    count::String         # un compte à la vim : « 8 » avant l
    value_edit::Bool
    value_buf::String
    learn::Bool           # b pressé : le prochain bouton qui bouge est lié
end
ModulState(target::AbstractString) = ModulState(String(target), "", false, "", false)
