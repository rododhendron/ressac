# Le routeur de Ressac : d'un événement de pattern au message OSC qui le
# joue. Il lit les registres de plugins (instruments, synthés, alias) et
# connaît les drones ; c'est pourquoi il vit dans la couche plugin, et non
# dans le scheduler (couche io), qui le reçoit par `set_scheduler_route!`
# (docs/architecture.md, R1 ; plan d'architecture, étape A2).

# ---------------------------------------------------------------------------
# Event → OSC mapping
# ---------------------------------------------------------------------------

"""
    event_to_osc(ev::Event) -> OSCMessage

Convert a pattern event to the OSC message that should fire it on the
synthesis backend.

For `Event{Symbol}`, dispatch is two-tier:

1. If `ev.value` matches a registered instrument
   ([`instrument_info`](@ref)), expand the instrument's params (in their
   declared TOML order, `s` first) into a `/dirt/play` arg list. Each value
   is converted through `_osc_value` for OSC type-safety; unsupported types
   log a warning and are dropped.
2. Otherwise, fall back to the bare sample dispatch `("s", name)`.

Override by adding a method for your own event value types.
"""
# ── Effets SuperDirt ───────────────────────────────────────────────
# Paramètres que SuperDirt applique lui-même (filtres, réverb, delay,
# waveshaping…). Un synth utilisateur qui en porte un doit passer par
# SuperDirt (/dirt/play) — le chemin direct /ressac/play les ignorerait.
const _DIRT_FX_KEYS = Set{Symbol}([
    :lpf, :cutoff, :hpf, :hcutoff, :resonance, :hresonance, :bandf, :bandq,
    :room, :size, :dry, :delay, :delaytime, :delayfeedback, :shape, :crush,
    :coarse, :vowel, :djf, :squiz, :comb, :distort, :triode, :krush, :kcutoff,
    :leslie, :lrate, :lsize, :ring, :ringf, :ringdf, :octer, :octersub,
    :octersubsub, :waveloss, :binshift, :hbrick, :lbrick, :xsdelay, :tsdelay,
    :scram, :enhance, :freeze, :smear, :fshift, :fshiftnote, :fshiftphase,
    :real, :imag, :phaserrate, :phaserdepth, :tremolorate, :tremolodepth,
    :speed, :accelerate, :cut, :legato, :orbit, :attack, :hold, :release,
])

# Défauts déclarés d'un synth utilisateur (`@synth :x (freq=220, …)`),
# depuis les métadonnées du registre. Vide si inconnus.
function _user_synth_params(name::Symbol)
    e = synth_info(name)
    e === nothing && return Dict{String,Any}()
    p = get(e.metadata, "params", nothing)
    p isa AbstractDict ? Dict{String,Any}(String(k) => v for (k, v) in p) : Dict{String,Any}()
end

# Quand un synth utilisateur passe par SuperDirt, on lui injecte son
# propre défaut de freq — sauf si l'événement pilote déjà la hauteur
# (n / note / freq / degree). La durée suit l'événement (`delta`), comme
# pour tout son Tidal : `sustain(x)` ou `legato(x)` pour la fixer.
function _inject_user_synth_defaults!(final::AbstractDict, name::Symbol)
    params = _user_synth_params(name)
    isempty(params) && return final
    pitch_keys = (:n, :note, :freq, :degree)
    if get(params, "freq", nothing) isa Real && !any(k -> haskey(final, k), pitch_keys)
        final[:freq] = params["freq"]
    end
    return final
end

"""
    _timing_args!(args, ev, cps)

Ajoute `cps`, `cycle` et `delta` (durée de l'événement en secondes) au
message, comme Tidal. SuperDirt en déduit `sustain = delta × legato` :
c'est ce qui fait qu'un `n("[0 3] 7")` joue des notes courtes sur `[0 3]`.
Sans `cps` connu (appel hors ordonnanceur) rien n'est ajouté.
"""
function _timing_args!(args::Vector{Any}, ev::Event, cps)
    cps === nothing && return args
    push!(args, "cps"); push!(args, Float32(cps))
    push!(args, "cycle"); push!(args, Float32(ev.start))
    push!(args, "delta"); push!(args, Float32(_event_delta(ev, cps)))
    return args
end
_event_delta(ev::Event, cps) = Float64(ev.stop - ev.start) / Float64(cps)

"""
    _direct_pitch!(final, sc_target)

Synth utilisateur joué en direct (/ressac/play) : SuperDirt n'est pas là
pour traduire `n` / `note` / `octave` / `midinote` en `freq`, on le fait
ici, avec sa convention (note 0 = do 5 = MIDI 60, `octave` 5 par défaut,
`n` vaut `note` pour un synth). Ne s'applique que si le SynthDef déclare
`freq` et que l'événement ne le fixe pas. Les clés de hauteur traduites
sont retirées, sauf celles que le SynthDef déclare lui-même.
"""
function _direct_pitch!(final::AbstractDict, sc_target::Symbol)
    target = _pitch_target(sc_target)
    params = _user_synth_params(sc_target)
    pitch_keys = (:midinote, :note, :n, :octave)
    if target === nothing
        # Pas de hauteur : on retire n / note / … si l'on connaît les
        # paramètres du synth (un SynthDef inconnu reçoit tout tel quel).
        isempty(params) && return final
        for k in pitch_keys
            haskey(params, String(k)) || delete!(final, k)
        end
        return final
    end
    if !haskey(final, target) && any(k -> haskey(final, k), pitch_keys)
        midi = _resolve_value(get(final, :midinote, nothing))
        note = _resolve_value(get(final, :note, get(final, :n, 0)))
        note isa Real || (note = 0)
        if !(midi isa Real)
            octave = _resolve_value(get(final, :octave, 5))
            midi = note + 12 * (octave isa Real ? octave : 5)
        end
        final[target] = target === :midinote ? Float64(midi) :
                        target === :note     ? Float64(note) :
                        440.0 * 2.0^((Float64(midi) - 69) / 12)
    end
    for k in pitch_keys
        k === target && continue
        haskey(params, String(k)) || delete!(final, k)
    end
    return final
end

# Paramètre qui reçoit la hauteur : `pitch = "…"` dans les métadonnées
# (`[synths.<nom>]` de plugin.toml), sinon `freq` si le SynthDef le
# déclare, sinon rien (le synth n'a pas de hauteur).
function _pitch_target(sc_target::Symbol)
    e = synth_info(sc_target)
    e === nothing && return nothing
    explicit = get(e.metadata, "pitch", nothing)
    explicit isa AbstractString && !isempty(explicit) && return Symbol(explicit)
    return haskey(_user_synth_params(sc_target), "freq") ? :freq : nothing
end

# Synth utilisateur joué en direct (/ressac/play) : la durée suit
# l'événement si le SynthDef a un paramètre `sustain` et que l'événement
# ne fixe pas `sustain` lui-même. `legato(x)` multiplie la durée.
function _direct_sustain!(final::AbstractDict, ev::Event, cps, sc_target::Symbol)
    cps === nothing && return final
    haskey(final, :sustain) && return final
    params = _user_synth_params(sc_target)
    haskey(params, "sustain") || return final
    legato = get(final, :legato, 1.0)
    lg = _resolve_value(legato)
    final[:sustain] = _event_delta(ev, cps) * (lg isa Real ? Float64(lg) : 1.0)
    delete!(final, :legato)
    return final
end

function event_to_osc(ev::Event{Symbol}; cps = nothing)
    base, idx = _split_variant(ev.value)
    instr = instrument_info(base)
    if instr !== nothing
        args = Any[]
        for (k, v) in instr.params
            converted = _osc_value(v)
            converted === missing && continue
            push!(args, k)
            push!(args, converted)
        end
        return OSCMessage("/dirt/play", _timing_args!(args, ev, cps))
    end
    # Synth alias → SC name. `p"wob"` where `wob` is the alias for
    # SynthDef \wob1: ship the SC name and route through /ressac/play
    # so the SynthDef's own defaults apply (SuperDirt has no record
    # of user synths and would reject the bare name).
    sc_name = resolve_synth_name(base)
    if _is_user_synth(sc_name)
        final = _direct_sustain!(ControlMap(), ev, cps, sc_name)
        args = Any[String(sc_name)]
        _push_kv_args!(args, final)
        return OSCMessage("/ressac/play", args)
    end
    args = Any["s", String(base)]
    idx === nothing || (push!(args, "n"); push!(args, idx))
    return OSCMessage("/dirt/play", _timing_args!(args, ev, cps))
end

"""
    event_to_osc(ev::Event{ControlMap}) -> OSCMessage

Dispatch a ControlMap-carrying event. The `:s` key drives an
instrument-registry lookup: if it matches, the preset's full param set
seeds the final dict (its `:s` is the literal sample to play). The
event's other keys then merge on top — pipe wins entirely on overlap.
If no instrument matches, the event's keys are shipped as-is.

Argument order: `:s` first, then the remaining keys sorted
alphabetically (SuperDirt parses by key name, but stable ordering keeps
tests and logs predictable).

Values that `_osc_value` cannot serialize log a warning and are
dropped from the message.
"""
function event_to_osc(ev::Event{ControlMap}; cps = nothing)
    cm = ev.value
    routing = get(cm, :s, nothing)
    final = ControlMap()

    if routing !== nothing
        sym = routing isa Symbol ? routing : Symbol(routing)
        instr = instrument_info(sym)
        if instr !== nothing
            for (k, v) in instr.params
                final[Symbol(k)] = v
            end
        else
            final[:s] = routing
        end
    end

    for (k, v) in cm
        k === :s && continue
        final[k] = v
    end

    # Route user-defined synths through /ressac/play to bypass SuperDirt's
    # freq/sustain/gain auto-injection. Pattern events end up using the
    # SynthDef's own defaults unless the user explicitly set the key.
    # Samples + super* synths from SuperDirt keep /dirt/play (they need
    # SuperDirt's machinery). When the `:s` is an alias, ship the
    # resolved SC SynthDef name (the alias is purely client-side).
    # « sn:3 » → s = sn, n = 3 (sauf n explicite).
    if haskey(final, :s)
        base, idx = _split_variant(final[:s] isa Symbol ? final[:s] : Symbol(final[:s]))
        final[:s] = base
        idx === nothing || haskey(final, :n) || (final[:n] = idx)
    end
    target = haskey(final, :s) ? Symbol(final[:s] isa Symbol ? final[:s] : Symbol(final[:s])) : nothing
    sc_target = target === nothing ? nothing : resolve_synth_name(target)
    if sc_target !== nothing && _is_user_synth(sc_target)
        if _drone_flag(final)
            # Slot en drone : chaque événement module le nœud tenu par SC.
            # Le slot (1er argument) est posé par `_inject_orbit!`, qui
            # seul le connaît. Pas de sustain : le nœud tient tout seul.
            args = Any["", String(SynthDSL.drone_def_name(sc_target))]
            delete!(final, :s); delete!(final, :drone)
            _direct_pitch!(final, sc_target)
            _push_kv_args!(args, final)
            return OSCMessage("/ressac/drone/set", args)
        end
        haskey(final, :drone) && delete!(final, :drone)
        if any(k -> k in _DIRT_FX_KEYS, keys(final))
            # Un effet SuperDirt est demandé : SuperDirt joue le synth
            # (par son nom de SynthDef), avec les défauts du synth pour
            # freq / sustain afin de garder son caractère.
            final[:s] = sc_target
            _inject_user_synth_defaults!(final, sc_target)
        else
            args = Any[String(sc_target)]
            delete!(final, :s)
            _direct_pitch!(final, sc_target)
            _direct_sustain!(final, ev, cps, sc_target)
            _push_kv_args!(args, final)
            return OSCMessage("/ressac/play", args)
        end
    end

    args = Any[]
    if haskey(final, :s)
        s_conv = _osc_value(final[:s])
        s_conv !== missing && (push!(args, "s"); push!(args, s_conv))
        delete!(final, :s)
    end
    _push_kv_args!(args, final)
    return OSCMessage("/dirt/play", _timing_args!(args, ev, cps))
end

"""
    _push_kv_args!(args, dict)

Push `(String(k), _osc_value(v))` into `args` for each entry of
`dict`, in alphabetical key order so the serialisation is stable
(SuperDirt parses by key name, but a deterministic order keeps
logs + tests legible). Values that `_osc_value` rejects (returns
`missing`) are dropped silently — they were already `@warn`'d at
conversion time.

Used by both `/ressac/play` and `/dirt/play` branches of
`event_to_osc(::Event{ControlMap})` to serialise the param tail.
The `:s` key is handled separately by the caller (it leads the
arg list and uses different framing per branch) and should be
removed from `dict` before calling.
"""
function _push_kv_args!(args::Vector{Any}, dict::AbstractDict{Symbol,<:Any})
    for k in sort!(collect(keys(dict)))
        v_conv = _osc_value(dict[k])
        v_conv === missing && continue
        push!(args, String(k)); push!(args, v_conv)
    end
    return args
end

"""
    _is_user_synth(name::Symbol) -> Bool

True if `name` is registered as a user-authored synth. Used by
`event_to_osc` to decide between /ressac/play (defaults-honouring)
and /dirt/play (SuperDirt-controlled). Two plugins qualify:

  * `"user-synths"` — saved via :save-synth (typically a .scd SynthDef)
  * `"user-dsl"`    — defined via the `@synth` macro at the REPL or
                      autoloaded from a `.jl` file in plugins/user-synths/

Both produce SynthDefs the user owns and expects to play with their
own parameter defaults, not SuperDirt's auto-injected values.
"""
function _is_user_synth(name::Symbol)
    entry = synth_info(name)
    entry === nothing && return false
    return entry.plugin == USER_SYNTHS_PLUGIN || entry.plugin == _LIVE_OWNER
end

# Repli : un pattern dont le type d'élément n'est pas connu d'avance
# (`Pattern{Any}` — `slot(1)`, `p"0 1" + 1`, tout ce qui mélange) se joue
# d'après la valeur réelle de chaque événement. Si cette valeur n'a pas de
# forme OSC (un nombre nu, par exemple), l'erreur dit laquelle.
function event_to_osc(ev::Event{T}; cps = nothing) where {T}
    V = typeof(ev.value)
    (V !== T && hasmethod(event_to_osc, Tuple{Event{V}})) ||
        throw(ArgumentError("un événement de valeur $(repr(ev.value)) ($(V)) ne se joue pas tel quel — " *
                            "il manque un son : `s(…)`, `n(…) |> s(…)`, ou un nom de sample"))
    return event_to_osc(Event{V}(ev.start, ev.stop, ev.value); cps = cps)
end

# ---------------------------------------------------------------------------
# Branchement sur le scheduler
# ---------------------------------------------------------------------------

set_scheduler_route!(event_to_osc)

# Un slot en drone : le registre des drones suit ce que le scheduler envoie
# (création du nœud au premier événement, puis valeurs courantes), avec les
# défauts déclarés du synth.
on_scheduler_fire!(:drone_mirror, (slot, ev, msg) ->
    msg.address == "/ressac/drone/set" && _drone_mirror!(slot, msg, _user_synth_params))
