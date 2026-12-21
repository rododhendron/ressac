# Live-coding entry points used by the TUI. All routes go through
# `_route_to_slot!` which inspects `_EVAL_MODE` to choose between immediate
# `set_pattern!` and deferred `schedule_pattern!`. The TUI sets the mode
# before `Core.eval(player_module(), …)` and restores it in a `finally`.

const _EVAL_MODE = Ref{Tuple{Symbol,Int}}((:immediate, 0))
# La phase imposée à la prochaine pose d'un slot (`nothing` : sur la grille) :
# (où commence son cycle 0, à partir d'où il doit sonner). Les deux sont pris
# à l'instant du geste — pas à celui où l'évaluation aboutit, quelques
# millisecondes plus tard, qui laisserait tomber la première note.
const _SLOT_PHASE = Ref{Union{Nothing,Tuple{Rational{Int64},Float64}}}(nothing)
function _with_slot_phase(f, phase)
    old = _SLOT_PHASE[]
    _SLOT_PHASE[] = phase
    try
        return f()
    finally
        _SLOT_PHASE[] = old
    end
end

# `t_start` et `cps` changent ensemble (`set_cps!`) : lus sous le verrou.
_current_cycle(s::Scheduler) = lock(() -> (time() - s.t_start) * s.cps, s.lock)

# ── Transitions ─────────────────────────────────────────────────────
# `_EVAL_MODE[]` : (:immediate, 0) pose tout de suite ; (:deferred, n)
# pose au prochain cycle + n (le `jump` de Tidal) ; (:xfade, n) pose tout
# de suite un fondu de n cycles entre l'ancien pattern et le nouveau.

"""
    _fade_gain(p, t0, dur, rising) -> ControlPattern

`p` avec un gain qui monte (ou descend) linéairement de `t0` à
`t0 + dur` cycles, lu à l'attaque de chaque événement. Les événements
à gain nul sont retirés.
"""
function _fade_gain(p, t0::Rational{Int64}, dur::Int, rising::Bool)
    lifted = _lift_to_control(_as_pattern(p))
    Pattern{ControlMap}((s::Rational, e::Rational) -> begin
        out = Event{ControlMap}[]
        for ev in lifted(s, e)
            f = clamp(Float64((ev.start - t0) / dur), 0.0, 1.0)
            g = rising ? f : 1.0 - f
            g > 0 || continue
            cm = copy(ev.value)
            old = haskey(cm, :gain) ? _resolve_value(cm[:gain]) : 1.0
            cm[:gain] = (old isa Real ? old : 1.0) * g
            push!(out, Event{ControlMap}(ev.start, ev.stop, cm))
        end
        out
    end)
end

"""
    xfade_pattern(old, new, t0, dur) -> Pattern

Le fondu croisé : `old` s'éteint pendant que `new` monte, sur `dur`
cycles à partir de `t0`. Sans ancien pattern, `new` monte seul.
"""
xfade_pattern(old::Nothing, new, t0::Rational{Int64}, dur::Int) = _fade_gain(new, t0, dur, true)
xfade_pattern(old, new, t0::Rational{Int64}, dur::Int) =
    overlay(_fade_gain(old, t0, dur, false), _fade_gain(new, t0, dur, true))

const _ROUTE_CAPTURE = Ref{Union{Nothing,Vector{Pattern}}}(nothing)

"""
    _pattern_of_line(code) -> Union{Nothing,Pattern}

Le pattern qu'une ligne `@dN …` lancerait, sans la lancer : la ligne est
évaluée telle quelle, et `_route_to_slot!` nous rend son pattern au lieu de
le donner au scheduler. `nothing` si elle ne s'évalue pas.
"""
function _pattern_of_line(code::AbstractString)
    got = Pattern[]
    _ROUTE_CAPTURE[] = got
    try
        Core.eval(player_module(), Meta.parse(String(code)))
    catch
        return nothing
    finally
        _ROUTE_CAPTURE[] = nothing
    end
    return isempty(got) ? nothing : got[end]
end

"""
    _route_to_slot!(slot::Symbol, p::Pattern)

Install `p` at `slot` either immediately or at +N cycles, depending on
`_EVAL_MODE[]`. Called by the `@d1`..`@d64` macros.
"""
function _route_to_slot!(slot::Symbol, p::Pattern)
    # Une ligne évaluée « pour voir » (l'aperçu d'un motif rangé) : son
    # pattern est rendu à qui le demande, rien n'est lancé.
    cap = _ROUTE_CAPTURE[]
    cap === nothing || (push!(cap, p); return nothing)
    sched = _check_live()
    # Hors de la grille (Entrée, la boucle) : le cycle 0 du pattern commence
    # à `phase`, et ce qui tombe avant le curseur du scheduler part tout de
    # suite — on n'attend ni la barre ni la prochaine fenêtre.
    off = _SLOT_PHASE[]
    if off !== nothing
        (phase, from) = off
        play_now!(sched, slot, late(phase, p), from)
        return nothing
    end
    mode, n = _EVAL_MODE[]
    if mode === :immediate
        set_pattern!(sched, slot, p)
    elseif mode === :xfade
        t0 = Rational{Int64}(ceil(Int, _current_cycle(sched)))
        old = pattern_get(sched, slot)
        set_pattern!(sched, slot, xfade_pattern(old, p, t0, max(1, n)))
    else
        target = Rational{Int64}(ceil(Int, _current_cycle(sched)) + n)
        schedule_pattern!(sched, slot, p, target)
    end
    return nothing
end

"""
    _route_to_slot!(slot::Symbol, s::AbstractString)

String form: parse as mini-notation, then route as a `Pattern`. So both
`@d1 p"bd hh"` and `@d1 "bd hh"` work — the latter is what you get if
you forget the `p` prefix.
"""
function _route_to_slot!(slot::Symbol, s::AbstractString)
    return _route_to_slot!(slot, parse_minino(String(s)))
end

"""
    _route_to_slot!(slot::Symbol)

No-body form: unset the slot. Always immediate (musical "cut" doesn't
need to wait for a cycle boundary).
"""
function _route_to_slot!(slot::Symbol)
    unset_pattern!(_check_live(), slot)
    return nothing
end

"""
    _route_to_slot!(slot::Symbol, sym::Symbol)

Sample/synth name form: `@d1 :acid303` lifts to `pure(:acid303)`.
Lets users skip the explicit `pure()` wrap when they just want a
single named sound on a slot — matches the snippet library
convention `@d1 :name |> n(p"…")`.
"""
function _route_to_slot!(slot::Symbol, sym::Symbol)
    return _route_to_slot!(slot, pure(sym))
end

"""
    _route_to_slot!(slot::Symbol, f::Function)

Forme « contrôle seul » : `@d1 n("0 3 7")` ou `@d1 n "0 3 7"`. La fermeture
est appliquée à la source par défaut (`_DEFAULT_SOUND[]`, un pattern d'un
événement par cycle), comme si l'on avait écrit `@d1 :superpiano |> n(...)`.
"""
_route_to_slot!(slot::Symbol, f::Function) = _route_to_slot!(slot, _lift_head(f))

"""
    _DEFAULT_SOUND

Son utilisé quand une ligne ne fixe que des contrôles (`@d1 n "0 2 4"`).
`_DEFAULT_SOUND[] = :supersaw` pour changer.
"""
const _DEFAULT_SOUND = Ref{Symbol}(:superpiano)
_default_source() = pure(ControlMap(:s => _DEFAULT_SOUND[]))

# Tête de chaîne : une fermeture de contrôle (`n("0 2")`) devient un pattern.
_lift_head(f::Function) = f(_default_source())
_lift_head(x) = x

# ---------------------------------------------------------------------------
# Sucre Tidal : `@d1 n "0 2 4" |> s "piano" |> fast 2`
# ---------------------------------------------------------------------------
#
# Julia découpe les arguments d'une macro sur les espaces :
#   @d1 n "0 2" |> s "bd" |> fast 2   →   (n, "0 2" |> s, "bd" |> fast, 2)
# On aplatit les chaînes `|>` de chaque argument en une suite de jetons,
# on regroupe entre deux pipes, et chaque groupe `f a b` devient un appel :
#   * groupe de tête : `f a` → f(a) ; `f a b … x` → f(a, b, …)(x)
#     (`every 4 rev "bd"` → every(4, rev)("bd")) ;
#   * groupes suivants : `f a b` → f(a, b) (`fast 2` → fast(2)).
# Un groupe d'un seul jeton est laissé tel quel. La tête passe par
# `_lift_head` pour qu'un simple `n "0 2"` sonne.

_flatten_pipe!(out::Vector{Any}, ex) = (push!(out, ex); out)
function _flatten_pipe!(out::Vector{Any}, ex::Expr)
    if ex.head === :call && length(ex.args) == 3 && ex.args[1] === :|>
        _flatten_pipe!(out, ex.args[2])
        push!(out, :|>)
        _flatten_pipe!(out, ex.args[3])
    else
        push!(out, ex)
    end
    return out
end

function _sugar_group(tokens::Vector{Any}, head::Bool)
    length(tokens) == 1 && return tokens[1]
    f = tokens[1]
    if head
        length(tokens) == 2 && return Expr(:call, f, tokens[2])
        return Expr(:call, Expr(:call, f, tokens[2:end-1]...), tokens[end])
    end
    return Expr(:call, f, tokens[2:end]...)
end

function _tidal_sugar(args)
    tokens = Any[]
    for a in args
        _flatten_pipe!(tokens, a)
    end
    groups = Vector{Any}[Any[]]
    for t in tokens
        t === :|> ? push!(groups, Any[]) : push!(groups[end], t)
    end
    any(isempty, groups) && throw(ArgumentError("pipe `|>` sans opérande"))
    ex = Expr(:call, GlobalRef(@__MODULE__, :_lift_head), _sugar_group(groups[1], true))
    for g in groups[2:end]
        ex = Expr(:call, :|>, ex, _sugar_group(g, false))
    end
    return ex
end

# Generate @d1..@d64. Each expands to a `_route_to_slot!(:dN, body)` call,
# or `_route_to_slot!(:dN)` when called with no body.
for n in 1:64
    macro_name = Symbol("d", n)
    slot_name  = Symbol("d", n)
    @eval begin
        macro $(macro_name)(args...)
            isempty(args) && return Expr(:call, GlobalRef(@__MODULE__, :_route_to_slot!),
                                         QuoteNode($(QuoteNode(slot_name))))
            return Expr(:call, GlobalRef(@__MODULE__, :_route_to_slot!),
                        QuoteNode($(QuoteNode(slot_name))), esc(_tidal_sugar(collect(args))))
        end
    end
end
