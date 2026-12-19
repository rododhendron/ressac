# Live audio scope inside the synth pane. SC sends analysis frames
# (amplitude, waveform samples, spectrum bands) to Ressac via OSC on
# UDP port 57121; this file owns the listener, decodes frames into
# m.scope_data, and renders ASCII viz inside the synth pane.

# Une Ref : la suite de tests y met un port libre pour ne pas dépendre de ce
# qui tourne sur la machine (un Ressac en cours de jeu tient le 57121).
const _SCOPE_LISTEN_PORT = Ref{Int}(57121)
const _SCOPE_CYCLE_ORDER = (:off, :amp, :wave, :spectrum,
                            :xy, :goni, :spectrogram, :peak,
                            :pitch, :onset, :hist, :corr,
                            :reservoir, Symbol("reservoir-graph"))

# ---------------------------------------------------------------------------
# ScopeState : ce que l'écoute OSC publie, ce que le rendu lit
# ---------------------------------------------------------------------------
# L'écoute tourne sur son propre fil ; le rendu, sur la tâche UI. Chaque
# morceau d'état est une valeur immuable, remplacée en entier par un champ
# `@atomic` : le rendu lit un instantané cohérent, jamais une valeur à moitié
# écrite (docs/architecture.md, R4 ; plan d'architecture, étape A3).

"""
    ScopeFrame(data, ts)

Une trame d'analyse reçue de SC (amplitude, onde, spectre…) et l'instant de
sa réception. `data` n'est plus modifié après publication.
"""
struct ScopeFrame
    data::Vector{Float32}
    ts::Float64
end

"""
    OrbitMeters

Les niveaux des 12 orbits SuperDirt (`@d1`…`@d12`, orbit 0 → indice 1) :
RMS reçu de `/ressac/rms`, crête tenue `_PEAK_HOLD_SEC`, et l'instant de
chaque valeur.
"""
struct OrbitMeters
    rms::NTuple{12,Float32}
    rms_ts::NTuple{12,Float64}
    peak::NTuple{12,Float32}
    peak_ts::NTuple{12,Float64}
end
OrbitMeters() = OrbitMeters(ntuple(_ -> 0.0f0, 12), ntuple(_ -> 0.0, 12),
                            ntuple(_ -> 0.0f0, 12), ntuple(_ -> 0.0, 12))

"""
    AudioIn(value, bands, ts)

L'entrée audio, reçue de `/ressac/audio_in` (~50 Hz, SynthDef
`\\ressac_audio_in` de plugins/reservoir/audio_in.scd) : RMS mono, bandes
optionnelles, instant.
"""
struct AudioIn
    value::Float64
    bands::Vector{Float64}
    ts::Float64
end

"""
    ScopeState

Le type de scope choisi, la dernière trame, les mètres des orbits et
l'entrée audio. Une seule instance, `SCOPE_STATE` ; on la lit par
`scope_type()`, `scope_frame()`, `orbit_meters()`, `audio_in()`.
"""
mutable struct ScopeState
    @atomic type::Symbol
    @atomic frame::ScopeFrame
    @atomic orbits::OrbitMeters
    @atomic audio_in::AudioIn
end

const SCOPE_STATE = ScopeState(:off, ScopeFrame(Float32[], 0.0), OrbitMeters(),
                               AudioIn(0.0, Float64[], 0.0))

"Le type de scope choisi (`:off`, `:wave`, …)."
scope_type() = @atomic SCOPE_STATE.type
"Change le type de scope, sans rien demander à SC (voir `_app_scope_set!`)."
scope_type!(t::Symbol) = (@atomic SCOPE_STATE.type = t; nothing)

"La dernière trame reçue ([`ScopeFrame`](@ref))."
scope_frame() = @atomic SCOPE_STATE.frame
_scope_publish!(data::Vector{Float32}, ts::Float64 = time()) =
    (@atomic SCOPE_STATE.frame = ScopeFrame(data, ts); nothing)

"Les mètres des orbits ([`OrbitMeters`](@ref))."
orbit_meters() = @atomic SCOPE_STATE.orbits
reset_orbit_meters!() = (@atomic SCOPE_STATE.orbits = OrbitMeters(); nothing)

"L'entrée audio ([`AudioIn`](@ref)) ; `audio_in_level()` pour le seul RMS."
audio_in() = @atomic SCOPE_STATE.audio_in
audio_in_level() = audio_in().value

"""
    set_audio_in!(value, bands = nothing; ts = time())

Publie une lecture de l'entrée audio, bornée à `[0, 1]`. Sans `bands`, les
bandes précédentes restent.
"""
function set_audio_in!(value::Real, bands = nothing; ts::Float64 = time())
    old = audio_in()
    b = bands === nothing ? old.bands : Float64[clamp(x, 0.0, 1.0) for x in bands]
    @atomic SCOPE_STATE.audio_in = AudioIn(clamp(Float64(value), 0.0, 1.0), b, ts)
    return nothing
end

"""
    _handle_audio_in!(args)

OSC handler for `/ressac/audio_in <rms> [band1, band2, …]`. First arg
is the broadband RMS, subsequent args are optional per-band magnitudes.
Both are clamped to `[0, 1]` so the reservoir input scaling stays
predictable across input levels.
"""
function _handle_audio_in!(args)
    isempty(args) && return
    floats = Float64[]
    for v in args
        v isa Number && push!(floats, Float64(v))
    end
    isempty(floats) && return
    set_audio_in!(floats[1], length(floats) > 1 ? floats[2:end] : nothing)
    return
end


"""
    _force_directed_layout(W, N; iterations=120) -> Vector{Tuple{Float64,Float64}}

Fruchterman-Reingold layout: nodes repel each other globally; edges
(weighted by |W|) pull connected pairs together. Result is a vector
of `N` (x, y) positions in `[0, 1]²`, where strongly-coupled units
cluster and weakly-connected units spread out.
"""
function _force_directed_layout(W::AbstractMatrix{Float64}, N::Int;
                                iterations::Int = 120,
                                edge_threshold_frac::Real = 0.15)
    pos = Vector{Tuple{Float64,Float64}}(undef, N)
    for i in 1:N
        θ = 2π * (i - 1) / N
        pos[i] = (0.5 + 0.35 * cos(θ), 0.5 + 0.35 * sin(θ))
    end
    k = sqrt(1.0 / N)
    max_w = maximum(abs, W) + 1e-12
    thr = edge_threshold_frac * max_w

    for iter in 1:iterations
        disp = fill((0.0, 0.0), N)
        # Repulsion — every pair.
        @inbounds for i in 1:N, j in (i+1):N
            dx = pos[i][1] - pos[j][1]
            dy = pos[i][2] - pos[j][2]
            d  = sqrt(dx * dx + dy * dy) + 1e-9
            f  = (k * k) / d
            ux, uy = dx / d, dy / d
            disp[i] = (disp[i][1] + f * ux, disp[i][2] + f * uy)
            disp[j] = (disp[j][1] - f * ux, disp[j][2] - f * uy)
        end
        # Attraction — symmetrised over W (undirected for layout purposes).
        @inbounds for i in 1:N, j in (i+1):N
            w = (abs(W[i, j]) + abs(W[j, i])) / 2
            w < thr && continue
            wnorm = w / max_w
            dx = pos[i][1] - pos[j][1]
            dy = pos[i][2] - pos[j][2]
            d  = sqrt(dx * dx + dy * dy) + 1e-9
            f  = wnorm * (d * d) / k
            ux, uy = dx / d, dy / d
            disp[i] = (disp[i][1] - f * ux, disp[i][2] - f * uy)
            disp[j] = (disp[j][1] + f * ux, disp[j][2] + f * uy)
        end
        # Cool-down + step limit (simulated annealing).
        temp = 0.08 * (1.0 - iter / iterations)
        @inbounds for i in 1:N
            dx, dy = disp[i]
            d = sqrt(dx * dx + dy * dy)
            if d > 1e-9
                lim = min(d, temp)
                px = pos[i][1] + (dx / d) * lim
                py = pos[i][2] + (dy / d) * lim
                pos[i] = (clamp(px, 0.0, 1.0), clamp(py, 0.0, 1.0))
            end
        end
    end
    pos
end

# History ring size — large enough to cover a few seconds of activity
# at typical step rates (1000 Hz → 4 s @ 4000 entries). Memory cost is
# ~N bytes per snapshot ; for N=64 neurons that's ~256 KB total.
const _SCOPE_RESERVOIR_CAPACITY = 4000
# Rolling history for the waterfall spectrogram. Each entry is a
# 32-band magnitude snapshot; oldest at front, newest at back.
# Écrit par le thread d'écoute OSC, lu par le rendu : toujours sous
# `_SPECTROGRAM_LOCK`, le rendu travaille sur `_spectrogram_snapshot()`.
const _APP_SPECTROGRAM_HISTORY = Ref{Vector{Vector{Float32}}}(Vector{Float32}[])
const _SPECTROGRAM_LOCK = ReentrantLock()

function _spectrogram_push!(frame::Vector{Float32})
    lock(_SPECTROGRAM_LOCK) do
        hist = _APP_SPECTROGRAM_HISTORY[]
        push!(hist, frame)
        while length(hist) > 60
            popfirst!(hist)
        end
    end
    return nothing
end

_spectrogram_snapshot() = lock(() -> copy(_APP_SPECTROGRAM_HISTORY[]), _SPECTROGRAM_LOCK)

const _SCOPE_LISTENER_TASK = Ref{Union{Task,Nothing}}(nothing)
const _SCOPE_LISTENER_SOCKET = Ref{Union{UDPSocket,Nothing}}(nothing)
const _SCOPE_LISTENER_RUNNING = Threads.Atomic{Bool}(false)

# SuperCollider répond-il ? L'instant du dernier paquet reçu de lui, tenu par
# la boucle d'écoute. L'app lui envoie un `/ressac/ping` toutes les deux
# secondes (`_sc_ping!`), auquel il répond `/ressac/pong` : sans réponse
# depuis `_SC_SILENT_AFTER`, la status line le dit.
const _SC_LAST_SEEN = Threads.Atomic{Float64}(0.0)
const _SC_SILENT_AFTER = 5.0
const _SC_PING_EVERY = 2.0
const _SC_LAST_PING = Ref(0.0)

"""
    _sc_state(now = time()) -> :alive | :silent | :unknown

`:unknown` tant que l'écoute n'est pas ouverte (pas de session, tests) :
on n'affirme rien qu'on ne peut pas savoir.
"""
function _sc_state(now::Float64 = time())
    _SCOPE_LISTENER_RUNNING[] || return :unknown
    return now - _SC_LAST_SEEN[] <= _SC_SILENT_AFTER ? :alive : :silent
end

# Un ping, au plus toutes les `_SC_PING_EVERY` secondes, quand l'écoute est
# ouverte. Appelé par la vue.
function _sc_ping!(osc, now::Float64 = time())
    _SCOPE_LISTENER_RUNNING[] || return false
    now - _SC_LAST_PING[] >= _SC_PING_EVERY || return false
    _SC_LAST_PING[] = now
    try
        send_osc(osc, encode(OSCMessage("/ressac/ping", Any[])))
    catch
    end
    return true
end
# Crête des orbits : elle monte aussitôt à un nouveau maximum, puis retombe
# après `_PEAK_HOLD_SEC` sans plus fort (l'indicateur « peak » d'un VU).
const _PEAK_HOLD_SEC     = 1.5

# The scope path: `_app_scope_set!`,
# `_app_scope_listener_loop`, the rendering helpers, and the external
# OSC trigger / RMS receivers.

"""
    _app_scope_set!(type)

Set the scope type for the new Tachikoma app. Doesn't need a model
reference; the listener writes to globals and the app reads from
them at render time. `type ∈ (:off, :amp, :wave, :spectrum)`.
"""
function _app_scope_set!(type::Symbol)
    type in _SCOPE_CYCLE_ORDER ||
        return false
    sched = live_scheduler()
    sched === nothing && return false
    if type !== :off
        _ensure_app_scope_listener!()
    end
    scope_type!(type)
    _scope_publish!(Float32[])         # une trame vide, jamais un `empty!` sur une trame publiée
    send_osc(sched.osc, encode(OSCMessage("/ressac/scope", Any[String(type)])))
    return true
end

# Pourquoi le port d'écoute n'a pas pu être pris ("" quand tout va bien).
# Un autre processus sur 57121 (un sclang de trop, lancé quand 57120
# était déjà pris) avale toutes les réponses de SC : scope, mètres,
# découverte des UGens. Mieux vaut le dire que d'attendre en silence.
const _SCOPE_LISTENER_ERROR = Ref{String}("")

function _ensure_app_scope_listener!()
    _SCOPE_LISTENER_SOCKET[] !== nothing && return true
    sock = UDPSocket()
    try
        bind(sock, ip"127.0.0.1", _SCOPE_LISTEN_PORT[]) ||
            error("bind refusé")
        _SCOPE_LISTENER_SOCKET[] = sock
        _SCOPE_LISTENER_RUNNING[] = true
        _SCOPE_LISTENER_TASK[] = Threads.@spawn _app_scope_listener_loop()
        _SCOPE_LISTENER_ERROR[] = ""
        return true
    catch err
        close(sock)                     # un bind raté ne laisse pas de socket ouvert
        _SCOPE_LISTENER_ERROR[] = "port UDP $(_SCOPE_LISTEN_PORT[]) indisponible ($(sprint(showerror, err))) — " *
            "un autre processus l'occupe ? `ss -ulnp | grep $(_SCOPE_LISTEN_PORT[])` ; un sclang de trop se tue par son pid"
        return false
    end
end

"""
    _stop_app_scope_listener!(; wait_for = 1.0) -> Bool

Ferme l'écoute OSC : le socket fermé débloque `recv`, la boucle sort.
Appelée par `stop_live!` (avant l'étape A3, l'écoute n'était jamais
arrêtée). Rend `true` si la tâche d'écoute est finie dans le délai.
"""
function _stop_app_scope_listener!(; wait_for::Real = 1.0)
    sock = _SCOPE_LISTENER_SOCKET[]
    sock === nothing && return true
    _SCOPE_LISTENER_RUNNING[] = false
    close(sock)
    task = _SCOPE_LISTENER_TASK[]
    done = task === nothing || timedwait(() -> istaskdone(task), wait_for) === :ok
    _SCOPE_LISTENER_SOCKET[] = nothing
    _SCOPE_LISTENER_TASK[] = nothing
    return done
end

function _app_scope_listener_loop()
    sock = _SCOPE_LISTENER_SOCKET[]
    sock === nothing && return
    failures = 0
    while _SCOPE_LISTENER_RUNNING[]
        try
            data = recv(sock)
            _SC_LAST_SEEN[] = time()                 # SuperCollider vient de parler
            msg = try
                decode_message(data)
            catch
                continue
            end
            addr = String(msg.address)
            # External-trigger paths: /ressac/trigger fires a sample,
            # /ressac/set tweaks live state (cps, etc.). Useful for
            # MIDI controllers, hardware sequencers, TouchOSC layouts —
            # anything that can send OSC.
            if addr == "/ressac/trigger"
                _handle_external_trigger!(msg.args)
                continue
            elseif addr == "/ressac/set"
                _handle_external_set!(msg.args)
                continue
            elseif addr == "/ressac/rms"
                _handle_orbit_rms!(msg.args)
                continue
            elseif addr == "/ressac/audio_in"
                _handle_audio_in!(msg.args)
                continue
            elseif addr == "/ressac/synthError"
                _handle_synth_error!(msg.args)
                continue
            elseif (handler = _osc_reply_handler(addr)) !== nothing
                # Ephemeral handler installed by short-lived callers
                # (sc-discoverer waiting on /ressac/sc-meta-reply or
                # /ressac/sc-discovery-done, etc.). Last in the chain
                # so it can never override a built-in handler.
                try
                    handler(msg.args)
                catch err
                    _notify!("[WARN] OSC $addr — le destinataire a levé : $(sprint(showerror, err))")
                end
                continue
            end
            # Otherwise: scope data frame.
            floats = Float32[]
            skipped = 0
            for v in msg.args
                if v isa Number
                    if skipped < 2 && v isa Integer
                        skipped += 1
                        continue
                    end
                    push!(floats, Float32(v))
                end
            end
            if !isempty(floats)
                _scope_publish!(floats)
                # Spectrogram waterfall: keep a rolling history so the
                # renderer can stack frames vertically. We append every
                # frame regardless of current scope type — the renderer
                # only reads it when type == :spectrogram, and the cost
                # of keeping ~60 small Vector{Float32} alive is trivial.
                endswith(addr, "/spectrogram") && _spectrogram_push!(floats)
            end
            failures = 0
        catch err
            err isa InterruptException && break
            # Socket fermé (arrêt de la session) : on sort. Toute autre
            # erreur est dite une fois, puis on temporise — un `recv` qui
            # échoue en continu ne doit pas faire tourner la boucle à vide.
            (isopen(sock) && _SCOPE_LISTENER_RUNNING[]) || break
            failures += 1
            failures == 1 &&
                _notify!("[WARN] écoute OSC : $(first(sprint(showerror, err), 160))")
            sleep(min(1.0, 0.01 * failures))
        end
    end
end

# ---------------------------------------------------------------------
# Rendering helpers
# ---------------------------------------------------------------------

# RessacApp has its own scope renderers
# (`_app_render_amp`, `_app_render_wave`, `_app_render_spectrum` in
# app_scope.jl) which use Tachikoma's buffer API directly.

# ---------------------------------------------------------------------
# External OSC trigger / set — shared with the scope listener socket.
# Lets MIDI controllers, hardware sequencers, TouchOSC layouts, or
# any OSC-speaking tool drive Ressac without a Julia MIDI dep.
# Wire-up doc: docs/wiki/13-external-midi.md
# ---------------------------------------------------------------------

"""
    _handle_external_trigger!(args)

`/ressac/trigger s:<name> [key value ...]` — forward to SuperDirt
as a one-shot `/dirt/play`. Args after the name are passed through
unchanged so the sender can include `freq`, `gain`, `n`, `cut`, etc.
"""
function _handle_external_trigger!(args::Vector)
    isempty(args) && return
    sched = live_scheduler()
    sched === nothing && return
    # First arg is the sample/synth name.
    name = args[1] isa AbstractString ? String(args[1]) :
           args[1] isa Symbol ? String(args[1]) : return
    out = Any["s", name]
    # Pass through the rest verbatim. SuperDirt's /dirt/play accepts
    # alternating key/value pairs; we trust the caller to obey that.
    append!(out, args[2:end])
    send_osc(sched.osc, encode(OSCMessage("/dirt/play", out)))
end

"""
    _handle_synth_error!(args)

`/ressac/synthError <name> <message>` — SC failed to build a SynthDef
and reported it back instead of silently replaying the previous synth.
Handed to the app log through `_notify!` (this runs on the OSC listener
thread) so it's visible in the LOGS pane + chrome row.
"""
function _handle_synth_error!(args::Vector)
    name = length(args) >= 1 ? string(args[1]) : "?"
    emsg = length(args) >= 2 ? string(args[2]) : "build failed"
    _notify!("[SC ERROR] synth $name: $emsg")
    return nothing
end

"""
    _handle_external_set!(args)

`/ressac/set s:<key> v:<value>` — mutate a global. Supported keys:
  "cps"  → set_cps!(value)
others are logged but ignored. The bridge is intentionally narrow:
arbitrary state mutation from outside would be hard to debug.
"""
function _handle_external_set!(args::Vector)
    length(args) >= 2 || return
    sched = live_scheduler()
    sched === nothing && return
    key = args[1] isa AbstractString ? String(args[1]) :
          args[1] isa Symbol ? String(args[1]) : return
    val = args[2]
    if key == "cps" && val isa Number
        try
            set_cps!(sched, Float64(val))
        catch err
            _notify!("[WARN] /ressac/set cps refusé : $(sprint(showerror, err))")
        end
    end
end

"""
    _handle_orbit_rms!(args)

`/ressac/rms <nodeID:Int> <replyID:Int> <orbitIdx:Int> <amp:Float>`
SC SendReply prepends two ints (node + reply id); we skip them.
Stores the latest amp per orbit + timestamp so the `:mixer` renderer
can show real per-slot levels.
"""
function _handle_orbit_rms!(args::Vector)
    length(args) >= 4 || return
    orbit_raw = args[3]
    amp_raw   = args[4]
    orbit = orbit_raw isa Integer ? Int(orbit_raw) :
            orbit_raw isa Number  ? Int(round(orbit_raw)) : return
    (0 <= orbit < 12) || return
    amp = amp_raw isa Number ? Float32(amp_raw) : return
    modifyfield!(SCOPE_STATE, :orbits, _orbit_with, (orbit + 1, amp, time()), :sequentially_consistent)
    return nothing
end

# Les mètres avec une nouvelle lecture `amp` pour l'orbit d'indice `i`.
# Crête : monte aussitôt à un nouveau maximum, ne redescend qu'après
# `_PEAK_HOLD_SEC` sous la crête (l'œil voit un transitoire d'une trame).
function _orbit_with(o::OrbitMeters, (i, amp, now)::Tuple{Int,Float32,Float64})
    rms = Base.setindex(o.rms, amp, i)
    rms_ts = Base.setindex(o.rms_ts, now, i)
    if amp > o.peak[i] || (now - o.peak_ts[i]) > _PEAK_HOLD_SEC
        return OrbitMeters(rms, rms_ts, Base.setindex(o.peak, amp, i), Base.setindex(o.peak_ts, now, i))
    end
    return OrbitMeters(rms, rms_ts, o.peak, o.peak_ts)
end

"""
    _orbit_rms(slot::Symbol) -> Float32

Look up the most recent RMS reading for `slot` (`:d1` → orbit 0, etc).
Returns 0.0 if the slot isn't a `d<N>` form, the orbit is out of
range, or no reading has arrived in the last 1.5 s (so the bar drops
to zero when SC stops sending, instead of getting stuck on the last
value forever).
"""
function _orbit_rms(slot::Symbol)
    orbit = _orbit_for_slot(slot)
    orbit === nothing && return 0.0f0
    (0 <= orbit < 12) || return 0.0f0
    o = orbit_meters()
    (time() - o.rms_ts[orbit + 1] > 1.5) && return 0.0f0
    return o.rms[orbit + 1]
end

"""
    _orbit_peak(slot::Symbol) -> Float32

Peak-hold reading for `slot`. Same staleness rules as `_orbit_rms`
but the freshness window is `_PEAK_HOLD_SEC` — the peak indicator
naturally fades away if the slot stops producing audio.
"""
function _orbit_peak(slot::Symbol)
    orbit = _orbit_for_slot(slot)
    orbit === nothing && return 0.0f0
    (0 <= orbit < 12) || return 0.0f0
    o = orbit_meters()
    (time() - o.peak_ts[orbit + 1] > _PEAK_HOLD_SEC) && return 0.0f0
    return o.peak[orbit + 1]
end
