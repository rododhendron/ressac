# Per-event OSC param map. Used by effect chains and pattern-value
# overrides. See docs/journal/20260522_dsl_extensions_design.md.

"""
    ControlMap

Alias for `Dict{Symbol,Any}`. Every event in an effect-chain pattern
carries one of these as its `value`. Keys are OSC param names
(`:s, :n, :gain, :lpf, ...`); values are anything `_osc_value` can
serialize (or that the user wants to pass through and will be dropped
with a warning at dispatch time).
"""
const ControlMap = Dict{Symbol,Any}

"""
    ControlPattern

Alias for `Pattern{ControlMap}`. The result type of every effect helper.
"""
const ControlPattern = Pattern{ControlMap}

# ── Variantes « nom:3 » ──────────────────────────────────────────────
"""
    _split_variant(sym) -> (base::Symbol, idx::Union{Nothing,Int})

`Symbol("sn:3")` → `(:sn, 3)` ; `:sn` → `(:sn, nothing)`. SuperDirt ne
sépare pas lui-même : c'est nous qui envoyons `s sn n 3` (comme Tidal).
Un suffixe qui n'est pas un entier (`bd:x`) fait partie du nom.
"""
function _split_variant(sym::Symbol)
    str = String(sym)
    i = findlast(':', str)
    i === nothing && return (sym, nothing)
    idx = tryparse(Int, str[nextind(str, i):end])
    idx === nothing && return (sym, nothing)
    return (Symbol(str[1:prevind(str, i)]), idx)
end

"""
    _symbol_to_control_map(sym) -> ControlMap

Lift a single `Pattern{Symbol}` event value into the ControlMap shape:
`:bd` → `{:s => :bd}`; `Symbol("bd:1")` → `{:s => :bd, :n => 1}`
(see [`_split_variant`](@ref) — the one place that reads the `:N` suffix).
"""
function _symbol_to_control_map(sym::Symbol)::ControlMap
    base, idx = _split_variant(sym)
    return idx === nothing ? ControlMap(:s => base) : ControlMap(:s => base, :n => idx)
end

"""
    _lift_to_control(p::Pattern{Symbol}) -> ControlPattern

Lift each event's symbol value into a ControlMap. Used by effect helpers
to accept either flavour of pattern transparently. Idempotent: lifting
an already-lifted pattern returns it unchanged (no nested wrapping).
"""
function _lift_to_control(p::Pattern{Symbol})::ControlPattern
    lifted(evs) = Event{ControlMap}[Event{ControlMap}(ev.start, ev.stop, _symbol_to_control_map(ev.value))
                                    for ev in evs]
    Pattern{ControlMap}((s::Rational, e::Rational) -> lifted(p(s, e)),
                        (s::Rational, e::Rational) -> lifted(_held(p, s, e)))
end

_lift_to_control(p::ControlPattern) = p

# Type d'élément inconnu d'avance (`Pattern{Any}` : `slot(1)`, arithmétique
# mixte…) : chaque valeur est levée d'après ce qu'elle est vraiment.
function _lift_to_control(p::Pattern)::ControlPattern
    lifted(evs) = Event{ControlMap}[Event{ControlMap}(ev.start, ev.stop, _value_to_control_map(ev.value))
                                    for ev in evs]
    Pattern{ControlMap}((s::Rational, e::Rational) -> lifted(p(s, e)),
                        (s::Rational, e::Rational) -> lifted(_held(p, s, e)))
end

_value_to_control_map(v::ControlMap) = v
_value_to_control_map(v::Symbol) = _symbol_to_control_map(v)
_value_to_control_map(v::AbstractString) = _symbol_to_control_map(Symbol(v))
_value_to_control_map(v) = throw(ArgumentError(
    "la valeur $(repr(v)) ($(typeof(v))) n'est ni un nom de son ni un jeu de contrôles — " *
    "un contrôle (`gain`, `lpf`, …) ne s'applique qu'à un pattern de sons"))

"""
    set(key::Symbol, val) -> (Pattern -> ControlPattern)

Curried setter: returns a function that maps a pattern into a
ControlPattern with `key => val` on every event. `set` is **always
overwrite** — a second `set(:key, ...)` in a chain replaces the
previous value entirely (no composition).

If `val` is itself a `Pattern`, see the `set(::Symbol, ::Pattern)`
method.
"""
function set(key::Symbol, val)
    return function (p)
        p = _as_pattern(p)
        lifted = _lift_to_control(p)
        Pattern{ControlMap}((s::Rational, e::Rational) -> begin
            inner = lifted(s, e)
            out = Vector{Event{ControlMap}}(undef, length(inner))
            for (i, ev) in enumerate(inner)
                new_cm = copy(ev.value)
                new_cm[key] = val
                out[i] = Event{ControlMap}(ev.start, ev.stop, new_cm)
            end
            out
        end)
    end
end

"""
    set(key::Symbol, pat::Pattern) -> (Pattern -> ControlPattern)

Pattern-valued override: for each event in the input pattern, intersect
its arc with every event of `pat`; emit a sub-event for each
intersection carrying that value. Input events with no overlap are
dropped (the value pattern gates the input).

This matches TidalCycles' `#` operator semantics.
"""
# Bare-string val: parse as mini-notation, then route to the
# Pattern overload. Lets users write `set(:cutoff, "<400 800>")`.
set(key::Symbol, s::AbstractString) = set(key, _string_control_value(String(s)))
set(key::Symbol, xs::Union{AbstractVector,AbstractRange}) = set(key, _as_pattern(xs))

# Une chaîne qui n'est qu'un seul jeton constant (`"c"`, `"bd:3"`, `"0.5"`)
# vaut sa valeur scalaire : les événements plus longs qu'un cycle ne sont
# pas découpés par l'intersection avec un pattern d'un événement par cycle.
# Tout ce qui varie (`"<a b>"`, `"a?"`, plusieurs pas) reste un pattern.
function _string_control_value(str::String)
    pat = parse_minino(str)
    occursin(r"^\s*[A-Za-z0-9_.#:-]+\s*$", str) || return pat   # tout opérateur → pattern
    evs = pat(0 // 1, 1 // 1)
    if length(evs) == 1 && evs[1].start == 0 && evs[1].stop == 1
        return evs[1].value
    end
    return pat
end

function set(key::Symbol, pat::Pattern)
    return function (p)
        mode = _control_struct()
        lifted = _lift_to_control(_as_pattern(p))
        _apply_control_pattern(lifted, pat, mode) do cm, v
            cm[key] = _resolve_value(v)
        end
    end
end

# ── La structure d'un contrôle à valeur pattern ──────────────────────
# `"bd*4" |> n("0 1 2")` : qui donne le rythme ? Par défaut la GAUCHE,
# comme le `#` de Tidal : chaque événement garde son créneau et lit la
# valeur du contrôle à son attaque (quatre coups, n = 0 0 1 2). Une
# exception qui garde l'idiome de Ressac : un son SANS rythme (`:bd`,
# `"bd"` — un événement d'un cycle entier) prend le rythme du contrôle
# (`:bd |> n("0 1 2")` fait trois coups). `sampled(f)` impose la gauche
# même là ; `both(f)` découpe aux intersections (le `|>|` de Tidal), ce
# que `pump` et `bend` demandent.
#
# Le mode est une portée dynamique (ScopedValue, Julia ≥ 1.11) : `both(f)`
# sur la tâche UI ne change pas ce que voit le scheduler quand il appelle,
# sur son thread, un `f(p)` construit à la requête (un Ref global partagé
# faisait exactement ça). Une tâche lancée DANS la portée en hérite, ce
# que `task_local_storage` ne faisait pas ; une tâche lancée ailleurs
# garde `:left`. Entrer dans la portée alloue (≈ 160 o mesurés sous
# 1.13.4) : c'est le chemin froid, une fois par requête de `both`/`sampled`.
const _CONTROL_STRUCT = Base.ScopedValues.ScopedValue(:left)   # :left | :strict | :both

_control_struct() = _CONTROL_STRUCT[]

_with_control_struct(mode::Symbol, f) = Base.ScopedValues.with(f, _CONTROL_STRUCT => mode)

"""
    both(f) -> (Pattern -> ControlPattern)

Applique l'étape `f` avec la structure des DEUX côtés : les événements
sont découpés aux intersections (le `|>|` de Tidal). `"bd sn" |>
both(gain("1 0.5 1 0.5"))` fait quatre fragments.
"""
both(f) = p -> _with_control_struct(:both, () -> f(p))

"""
    sampled(f) -> (Pattern -> ControlPattern)

Applique l'étape `f` avec la structure de gauche, strictement (le `#` de
Tidal) : même un son sans rythme garde son unique événement, qui lit la
valeur à son attaque.
"""
sampled(f) = p -> _with_control_struct(:strict, () -> f(p))

# Un événement qui occupe exactement un cycle : un son sans rythme.
_whole_cycle(ev) = ev.start == floor(ev.start) && ev.stop == ev.start + 1

"""
    _apply_control_pattern(combine!, lifted, val, mode) -> ControlPattern

Pose la valeur de `val` sur chaque événement de `lifted` via
`combine!(cm, v)` (qui mute `cm`), selon `mode` (voir `_control_struct`).
"""
function _apply_control_pattern(combine!, lifted::ControlPattern, val::Pattern, mode::Symbol)
    Pattern{ControlMap}((s::Rational, e::Rational) -> begin
        out = Event{ControlMap}[]
        # Le contrôle est lu par sa tenue : une valeur posée avant la
        # fenêtre (`"<400 2000>/2"`, `slow(4, …)`) vaut encore dedans.
        evs_val = _held(val, s, e)
        # Découpe aux intersections : le rythme vient (aussi) du contrôle,
        # et chaque morceau compte là où il commence.
        cut!(ev_in) = for ev_v in evs_val
            a = max(ev_in.start, ev_v.start)
            b = min(ev_in.stop,  ev_v.stop)
            (a < b && s <= a < e) || continue
            cm = copy(ev_in.value); combine!(cm, ev_v.value)
            push!(out, Event{ControlMap}(a, b, cm))
        end
        if mode === :both
            foreach(cut!, _held(lifted, s, e))
        else
            for ev_in in lifted(s, e)
                if mode === :left && _whole_cycle(ev_in)
                    cut!(ev_in)          # un son sans rythme prend celui du contrôle
                    continue
                end
                # Structure de gauche : la valeur en cours à l'attaque ; à
                # défaut (un silence dans le contrôle), la dernière posée
                # dans le cycle.
                hit = _event_at(val, ev_in.start)
                if hit === nothing
                    c = Rational{Int64}(floor(Int, ev_in.start))
                    earlier = [x for x in val(c, c + 1) if x.start <= ev_in.start]
                    isempty(earlier) && continue
                    hit = last(earlier)
                end
                cm = copy(ev_in.value); combine!(cm, hit.value)
                push!(out, Event{ControlMap}(ev_in.start, ev_in.stop, cm))
            end
        end
        sort!(out, by = ev -> ev.start)
        out
    end)
end

"""
    _control_op(key, op, val) -> (Pattern -> ControlPattern)

The shared backend for every named helper. Like `set`, but composes
with any existing `key` in each event via `op(old, new)` instead of
overwriting. `val` is either a scalar or a Pattern (arc-intersected
per-event).

If the input event has no value at `key` yet, the new value is set
directly (no composition with a synthetic identity — first-write is
just a write).
"""
function _control_op(key::Symbol, op, val)
    # Auto-parse a string `val` as mini-notation so users can write
    # `set(:cutoff, "<400 800 1600>")` instead of
    # `set(:cutoff, p"<400 800 1600>")`. Single-token strings like
    # `"1000"` round-trip through `_resolve_value` to numeric.
    val = val isa AbstractString ? _string_control_value(String(val)) :
          (val isa AbstractVector || val isa AbstractRange) ? _as_pattern(val) : val
    # n / note : un nom de note (c, e5, cs, af4) vaut ses demi-tons.
    resolve = key in (:n, :note) ? _resolve_note : _resolve_value
    resolved_scalar = resolve(val)
    return function (p)
        # Auto-lift any of (Pattern | Symbol | AbstractString) so
        # users can drop the `p"…"` prefix:
        #   @d1 "bd hh sn hh" |> gain(0.5)
        #   :bd |> n("0 3 5 7")
        p = _as_pattern(p)
        p isa Pattern || throw(MethodError(_control_op, (key, op, val, p)))
        lifted = _lift_to_control(p)
        if val isa Pattern
            mode = _control_struct()
            _apply_control_pattern(lifted, val, mode) do cm, v
                r = resolve(v)
                cm[key] = haskey(cm, key) ? op(cm[key], r) : r
            end
        else
            Pattern{ControlMap}((s::Rational, e::Rational) -> begin
                inner = lifted(s, e)
                out = Vector{Event{ControlMap}}(undef, length(inner))
                for (i, ev) in enumerate(inner)
                    new_cm = copy(ev.value)
                    new_cm[key] = haskey(new_cm, key) ?
                                  op(new_cm[key], resolved_scalar) :
                                  resolved_scalar
                    out[i] = Event{ControlMap}(ev.start, ev.stop, new_cm)
                end
                out
            end)
        end
    end
end

"""
    _resolve_value(v) -> Any

Coerce a value to a useful OSC type. The mini-notation parser stores
every atom as a `Symbol` (so `p"3 2 2 1"` yields `:3, :2, …` and
`p"0.5 1.0"` yields `:0.5, :1.0`). When that value flows into a helper
expecting a number (`n`, `gain`, `release`, …) we'd rather treat it as
the obvious numeric.

Rule: a Symbol that parses cleanly as Int → Int; else as Float64 →
Float64; else stays a Symbol. Non-Symbols pass through unchanged.
"""
function _resolve_value(v::Symbol)
    str = String(v)
    iv = tryparse(Int, str)
    iv !== nothing && return iv
    fv = tryparse(Float64, str)
    fv !== nothing && return fv
    return v
end
_resolve_value(v) = v

# Pour n / note : nom de note Tidal → demi-tons, sinon comme _resolve_value.
function _resolve_note(v::Symbol)
    nn = _note_number(String(v))
    return nn === nothing ? _resolve_value(v) : nn
end
_resolve_note(v) = _resolve_value(v)

"""
    drone(on = 1) -> (Pattern -> ControlPattern)

Tient le synth utilisateur du slot en drone : le premier événement crée le
nœud (variante à porte du synth), les suivants le modulent au lieu de
déclencher une voix — le pattern devient une automation du son vivant.
`drone(0)` rend le slot à ses notes. Changer ou vider le slot relâche le
nœud avec son `release`.

    @d1 :acid |> drone() |> lpf("<400 800 1600>")
"""
drone(on = 1) = _control_op(:drone, _overwrite, on)

"""
    gain(x) -> (Pattern -> ControlPattern)

Multiplicative gain. Chains via `gain(a) |> gain(b) = gain(a * b)`.
`x` is a scalar or a pattern.
"""
gain(x) = _control_op(:gain, *, x)

"""
    lpf(x) — low-pass filter cutoff (Hz). Composes via `min`
    (the more restrictive cutoff wins).
"""
# SuperDirt ne connaît pas la clé « lpf » : son passe-bas s'appelle
# `cutoff` (et le passe-haut `hcutoff`). Tidal fait le même alias côté
# Haskell — envoyer « lpf » ne filtrait rien du tout.
lpf(x) = _control_op(:cutoff, min, x)
const cutoff = lpf

"""
    hpf(x) — high-pass filter cutoff (Hz). Composes via `max`.
"""
hpf(x) = _control_op(:hcutoff, max, x)
const hcutoff = hpf

"""
    speed(x) — sample playback speed. Composes multiplicatively.
"""
speed(x) = _control_op(:speed, *, x)

# Binary "overwrite" op: ignore the old value, take the new one.
# Used as the op for helpers that don't make musical sense to compose
# arithmetically (pan, room, delay, shape, n).
_overwrite(_old, new) = new

"""
    pan(x) — stereo pan, overwrite semantics.
    n(x) — sample variant index, overwrite.
    room(x) — reverb amount, overwrite.
    delay(x) — delay send level, overwrite.
    shape(x) — waveshaping amount, overwrite.

All five last-write-wins inside a chain. They are not multiplicative
because the musical concept doesn't compose that way (you don't want
`pan(0.5) |> pan(0.3)` to mean pan = 0.15).
"""
pan(x)   = _control_op(:pan,   _overwrite, x)
n(x)     = _control_op(:n,     _overwrite, x)
room(x)  = _control_op(:room,  _overwrite, x)
delay(x) = _control_op(:delay, _overwrite, x)
shape(x) = _control_op(:shape, _overwrite, x)

# Direct chromatic pitch in semitones. SuperDirt's `:note` accepts
# Float64 — `note(60.5)` plays a quarter-tone sharp middle C.
# Overwrite semantics like `n`.
note(x)  = _control_op(:note,  _overwrite, x)

"""
    degree(x) -> (Pattern -> ControlPattern)

Degré dans une gamme, à convertir en demi-tons par `scale` :
`:pad |> degree("0 2 4") |> scale(:minor)`. Sans `scale`, le degré n'a
pas de sens et n'est pas envoyé.
"""
degree(x) = _control_op(:degree, _overwrite, x)

"""
    s(x) / sound(x) -> (Pattern -> ControlPattern)

Le son (sample ou synth) : `n("0 3 7") |> s("superpiano")`, `s("bd:3 sn")`.
Les variantes `bd:3` posent aussi `n` à l'envoi. Écrase la valeur précédente.
"""
s(x)     = _control_op(:s,     _overwrite, x)
const sound = s

"""
    up(x) -> (Pattern -> ControlPattern)

Alias Tidal de `note` (demi-tons).
"""
up(x)    = _control_op(:note,  _overwrite, x)

"""
    begin_(x) / end_(x) -> (Pattern -> ControlPattern)

Fenêtre de lecture du sample, 0..1 (`begin` et `end` sont des mots-clés
Julia, d'où le tiret bas) : `:amen |> begin_(0.25) |> end_(0.5)`.
"""
begin_(x) = _control_op(:begin, _overwrite, x)
end_(x)   = _control_op(:end,   _overwrite, x)

"""
    scale(s) — apply a `Scale` to a degree pattern, producing :note

`s` is either a `Scale` value or a Symbol that resolves via
`lookup_scale`. The input pattern's values are interpreted as
scale degrees (Integer or Float), mapped through
`scale_to_semitones(s, v)`, and written as `:note` in the output
ControlMap.

```julia
"0 2 4 7" |> scale(:major)            # by symbol → registry
myscale = edo(:n19, 19)
"0 2 4 7" |> scale(myscale)            # by value
"0 2 4 7" |> scale(myscale) |> gain(0.5)
```

When the input value isn't numeric (e.g. `:bd` from a sample
pattern), no `:note` is set — the event passes through. When the
input was originally a numeric symbol parsed into the `:s` field
by an earlier `_lift_to_control` step, `:s` is stripped (it was
a degree marker, not a sample name).
"""
function scale(s::Scale)
    return function (p)
        p = _as_pattern(p)
        Pattern{ControlMap}((start::Rational, stop::Rational) -> begin
            evs = p(start, stop)
            out = Vector{Event{ControlMap}}(undef, length(evs))
            for (i, ev) in enumerate(evs)
                # D'où vient le degré : `degree` explicite, sinon `n`
                # (`n("0 2 4") |> scale(:minor)` est l'écriture courante),
                # sinon `note`, sinon un nom de son numérique.
                cm, deg_src, from_n = if ev.value isa ControlMap
                    cm_copy = copy(ev.value)
                    src = get(cm_copy, :degree, nothing)
                    used_n = false
                    if src === nothing && haskey(cm_copy, :n)
                        src = cm_copy[:n]; used_n = true
                    end
                    if src === nothing
                        src = get(cm_copy, :note, get(cm_copy, :s, nothing))
                    end
                    (cm_copy, src, used_n)
                else
                    (Dict{Symbol,Any}(), ev.value, false)
                end
                v = _resolve_value(deg_src)
                if v isa Real
                    cm[:note] = scale_to_semitones(s, Float64(v))
                    from_n && delete!(cm, :n)   # c'était un degré, pas une variante
                    if haskey(cm, :s) && _resolve_value(cm[:s]) isa Real
                        delete!(cm, :s)
                    end
                end
                delete!(cm, :degree)
                out[i] = Event{ControlMap}(ev.start, ev.stop, cm)
            end
            out
        end)
    end
end

function scale(name::Symbol)
    s = lookup_scale(name)
    s === nothing && throw(ArgumentError("scale($name): unknown scale — try Ressac.list_scales()"))
    return scale(s)
end

"""
    transpose_cents(c) — shift :note by `c / 100` semitones

Pattern combinator. Adds `c / 100` semitones to whatever `:note`
value each event already carries (sets `:note = c/100` if absent).
`c` is in cents, so 100 = one chromatic semitone, 50 = quarter
tone, 1200 = octave.

```julia
"0 2 4" |> scale(:major) |> transpose_cents(50)    # ¼-tone sharp
pat |> note(60) |> transpose_cents(-25)            # 25¢ flat
```
"""
function transpose_cents(c::Real)
    semis = Float64(c) / 100.0
    return function (p)
        p = _as_pattern(p)
        lifted = _lift_to_control(p)
        Pattern{ControlMap}((s::Rational, e::Rational) -> begin
            inner = lifted(s, e)
            out = Vector{Event{ControlMap}}(undef, length(inner))
            for (i, ev) in enumerate(inner)
                cm = copy(ev.value)
                cm[:note] = haskey(cm, :note) ? cm[:note] + semis : semis
                out[i] = Event{ControlMap}(ev.start, ev.stop, cm)
            end
            out
        end)
    end
end

"""
    scale_stretch(s::Scale, factor) -> Scale

Scale transform. Returns a new `Scale` with every interval (cents
and period) multiplied by `factor`. `factor < 1` compresses
(squished octave); `factor > 1` expands (xenharmonic stretch).
Doesn't operate on patterns — works at the `Scale` level so the
stretched scale composes with `scale()` like any other.

```julia
squished = scale_stretch(lookup_scale(:major), 0.95)
"0 2 4 7" |> scale(squished)
```
"""
function scale_stretch(s::Scale, factor::Real)
    f = Float64(factor)
    f > 0 || throw(ArgumentError("scale_stretch: factor must be > 0"))
    new_name = Symbol(string(s.name, "_stretched"))
    return Scale(new_name, s.cents .* f, s.period_cents * f)
end

"""
    bend(curve) — time-varying pitch bend (curve in cents)

Pattern combinator. `curve` is a continuous `Pattern{Float64}` in
cents (often built via `sine() |> range_pat(-50, 50)` or similar);
for each event, the curve is sampled at the event's start time and
added to `:note`. The curve doesn't need to be continuous — any
`Pattern{<:Real}` works; non-continuous patterns produce stepped
bend.

```julia
"60 62 64 60" |> note(p"0") |> bend(range_pat(-50, 50, sine()))
```
"""
function bend(curve::Pattern)
    return function (p)
        p = _as_pattern(p)
        lifted = _lift_to_control(p)
        Pattern{ControlMap}((s::Rational, e::Rational) -> begin
            inner = lifted(s, e)
            out = Vector{Event{ControlMap}}(undef, length(inner))
            for (i, ev) in enumerate(inner)
                cm = copy(ev.value)
                # La courbe est lue à l'attaque : un signal continu y est
                # échantillonné, une courbe en paliers donne le palier en
                # cours (même commencé avant).
                hit = _event_at(curve, ev.start)
                cents = hit === nothing ? 0.0 : Float64(_resolve_value(hit.value))
                shift = cents / 100.0
                cm[:note] = haskey(cm, :note) ? cm[:note] + shift : shift
                out[i] = Event{ControlMap}(ev.start, ev.stop, cm)
            end
            out
        end)
    end
end

"""
    nrun(count) -> (Pattern -> ControlPattern)

Shortcut for `p |> n(runp(count))` — iterate through `count`
sample variants (or note offsets) once per cycle. The most common
combo by far, so worth a dedicated name:

```julia
@d1 :supersaw |> nrun(8)        # arpège 0→7 (=  |> n(runp(8)))
@d1 :amen     |> nrun(16)       # cycle through amen:0..amen:15
```
"""
nrun(count::Int) = p -> _as_pattern(p) |> n(runp(count))

"""
    pump(steps_per_cycle=4, depth=0.6) -> (Pattern -> Pattern)

Sidechain-style gain ducking, faked via a per-cycle gain pattern.
Generates `steps_per_cycle` gain values that dip then ramp back:
the first step is the duck floor (`1 - depth`) and the rest of the
cycle ramps linearly back to 1.0 — sounds like a kick is squashing
the chain on every beat.

```julia
@d1 :pad |> pump()         # 4 ducks per cycle, depth 0.6 (default)
@d1 :pad |> pump(8, 0.8)   # 8 ducks per cycle, deeper duck
```

This is NOT true audio sidechain (no actual amplitude follower —
no audio routing exists between Ressac patterns) but it produces
the recognisable "pumping" sound users want. For real sidechain
on SuperCollider side, see the global compressor wiring in the
SuperDirt boot script.
"""
pump(steps_per_cycle::Real, depth::Real = 0.6) = pump(round(Int, steps_per_cycle), depth)
function pump(steps_per_cycle::Int = 4, depth::Real = 0.6)
    n_steps = max(2, steps_per_cycle)
    floor_v = clamp(1.0 - float(depth), 0.0, 1.0)
    # Build a Pattern{Float64} that emits one gain value per step.
    # The first slot is the duck floor; each subsequent slot ramps
    # linearly up toward 1.0 by the end of the cycle.
    Pattern_T = Pattern{Float64}
    return function (p)
        p = _as_pattern(p)
        gain_pat = Pattern_T((s::Rational, e::Rational) -> begin
            out = Event{Float64}[]
            cyc_start = floor(Int, s)
            cyc_stop  = ceil(Int, e)
            step_dur = Rational{Int64}(1, n_steps)
            for cyc in cyc_start:(cyc_stop - 1)
                for k in 0:(n_steps - 1)
                    a = Rational{Int64}(cyc) + k * step_dur
                    b = a + step_dur
                    a >= e && break
                    b <= s && continue
                    # k=0 is the floor, k=n-1 should be back near 1.0
                    t = k / (n_steps - 1)
                    val = floor_v + (1.0 - floor_v) * t
                    push!(out, Event{Float64}(a, b, val))
                end
            end
            out
        end)
        both(gain(gain_pat))(p)          # la pompe DÉCOUPE : structure des deux côtés
    end
end

# ---------------------------------------------------------------------
# Auto-generated SuperDirt param helpers
# ---------------------------------------------------------------------
#
# Every name below becomes a function `<name>(x) = _control_op(:<name>,
# _overwrite, x)` — same shape as the curated helpers above, but for
# SuperDirt params that don't have a custom composition op. Composition
# defaults to overwrite: `attack(0.1) |> attack(0.5)` is `attack=0.5`.
#
# We only auto-generate names that:
#   - aren't Julia keywords (`end`, `begin`, `do`, ...)
#   - aren't already in `_COMBINATOR_NAMES` or otherwise exported by Ressac
#   - aren't likely to shadow Base / common imports (we skip `cut`, `gate`,
#     `loop`, `lock` to play safe — use `set(:cut, …)` for those.)
#
# Users can declare more helpers themselves by calling `_control_op` —
# the function is exported in spirit, just a leading underscore.

"""
    _SUPERDIRT_PARAM_HELPERS

The list of SuperDirt param names auto-defined as overwrite helpers.
"""
const _SUPERDIRT_PARAM_HELPERS = [
    # Pitch
    :freq,
    # Envelope
    :attack, :release, :hold, :sustain, :legato,
    # Filters
    :resonance, :bandq, :bandf, :hresonance,
    # Distortion / bit-crush
    :crush, :coarse,
    # Modulation
    :accelerate, :vibrato, :tremolorate, :tremolodepth,
    :phaserrate, :phaserdepth,
    # Delay extras (plain :delay is already a hand-curated helper)
    :delaytime, :delayfeedback,
    # Pitch
    :octave, :slide, :pitch1, :pitch2, :pitch3, :detune,
    # Sample window
    :sampleloop, :speedup,
    # Formant / FX
    :vowel, :enhance, :leslie, :leslierate, :lesliespeed,
    # Spatial
    :pan2, :panspan, :panorbit, :panwidth,
    # Compression — SuperDirt orbit-level compressor params.
    # `compress(x)` lowers dynamics. Composition is overwrite, last wins.
    :compress, :compressThreshold, :compressRatio,
    # Tidal : lecture, routage, timing
    :unit, :cut, :orbit, :nudge, :loop, :squiz, :midinote, :channel, :dry,
]

for name in _SUPERDIRT_PARAM_HELPERS
    @eval $(name)(x) = _control_op($(QuoteNode(name)), _overwrite, x)
end

