# Real-time scheduler: queries patterns over a small look-ahead window,
# converts events to OSC bundles with absolute time tags, and ships them
# to the synthesis backend.

# ---------------------------------------------------------------------------
# Crochets : ce que le scheduler ne sait pas faire seul
# ---------------------------------------------------------------------------
# Le scheduler est dans la couche io (docs/architecture.md, R1). Il ne
# connaît ni les registres de plugins, ni les drones, ni l'écran. Les
# couches hautes s'y branchent au chargement :
#
#   * le routeur (`set_scheduler_route!`) transforme un événement en
#     message OSC ; celui de Ressac est `event_to_osc` (plugin_routing.jl) ;
#   * les observateurs de tir (`on_scheduler_fire!`) voient chaque message
#     au moment de l'envoi (miroir des drones, notes jouées de l'accordeur) ;
#   * les observateurs de relâche (`on_slot_release!`) sont prévenus quand
#     un slot change de pattern ou se tait (`nothing` : tous les slots).

"""
    SchedulerHooks

Le routeur et les observateurs d'un [`Scheduler`](@ref). Par défaut, tous
les schedulers partagent `DEFAULT_SCHEDULER_HOOKS`, que les couches hautes
remplissent au chargement ; un test peut passer les siens
(`Scheduler(osc; hooks = SchedulerHooks())`).

Les listes d'observateurs sont remplacées en entier à chaque
enregistrement : la boucle lit un vecteur qui ne change plus sous elle.
"""
mutable struct SchedulerHooks
    route::Any                               # (ev; cps) -> OSCMessage
    on_fire::Vector{Pair{Symbol,Any}}        # (slot, ev, msg) -> _
    on_release::Vector{Pair{Symbol,Any}}     # (slot ou nothing) -> _
end

_route_unwired(ev; cps = nothing) =
    error("scheduler sans routeur : aucune couche n'a appelé set_scheduler_route!")

SchedulerHooks() = SchedulerHooks(_route_unwired, Pair{Symbol,Any}[], Pair{Symbol,Any}[])

"Les crochets partagés par défaut ; remplis au chargement de Ressac."
const DEFAULT_SCHEDULER_HOOKS = SchedulerHooks()

"""
    set_scheduler_route!(route; hooks = DEFAULT_SCHEDULER_HOOKS)

Installe le routeur : `route(ev; cps)` rend le `OSCMessage` qui joue `ev`.
"""
set_scheduler_route!(route; hooks::SchedulerHooks = DEFAULT_SCHEDULER_HOOKS) =
    (hooks.route = route; nothing)

# Remplace (ou ajoute) l'observateur `key` : enregistrer deux fois le même
# nom, comme le fait un rechargement, ne le double pas.
function _set_observer(list::Vector{Pair{Symbol,Any}}, key::Symbol, f)
    out = Pair{Symbol,Any}[kv for kv in list if first(kv) !== key]
    push!(out, key => f)
    return out
end

"""
    on_scheduler_fire!(key, f; hooks = DEFAULT_SCHEDULER_HOOKS)

`f(slot, ev, msg)` est appelé pour chaque message, juste avant son envoi.
Une erreur de `f` coupe le slot, comme une erreur du pattern.
"""
on_scheduler_fire!(key::Symbol, f; hooks::SchedulerHooks = DEFAULT_SCHEDULER_HOOKS) =
    (hooks.on_fire = _set_observer(hooks.on_fire, key, f); nothing)

"""
    on_slot_release!(key, f; hooks = DEFAULT_SCHEDULER_HOOKS)

`f(slot)` est appelé quand `slot` change de pattern, se tait ou est coupé ;
`f(nothing)` quand tous les slots se taisent (`hush!`).
"""
on_slot_release!(key::Symbol, f; hooks::SchedulerHooks = DEFAULT_SCHEDULER_HOOKS) =
    (hooks.on_release = _set_observer(hooks.on_release, key, f); nothing)

function _fire_observers(h::SchedulerHooks, slot::Symbol, ev, msg)
    for (_, f) in h.on_fire
        f(slot, ev, msg)
    end
end

function _release_observers(h::SchedulerHooks, slot::Union{Symbol,Nothing})
    for (_, f) in h.on_release
        f(slot)
    end
end

"""
    Scheduler{C}(osc; cps=0.5, lookahead=0.05, hooks=DEFAULT_SCHEDULER_HOOKS)

Holds the live state of the scheduling loop.

- `osc::C`: any object supporting `send_osc(osc, bytes::Vector{UInt8})`. The
  built-in [`OSCClient`](@ref) is the production choice; tests provide a mock.
- `cps`: cycles per second (tempo).
- `lookahead`: seconds of slack between query time and event fire time.
- `hooks`: le routeur et les observateurs ([`SchedulerHooks`](@ref)).

Use [`start!`](@ref) to launch the loop on a background task, and
[`set_pattern!`](@ref) / [`hush!`](@ref) / [`set_cps!`](@ref) to drive it
live. The mutator entry points lock around `patterns`/`cps` so the loop
thread never sees a torn read.
"""
mutable struct Scheduler{C}
    patterns::Dict{Symbol,Pattern}
    pending::Dict{Symbol,Tuple{Pattern,Rational{Int64}}}
    last_fired_at::Dict{Symbol,Float64}
    cps::Float64
    lookahead::Float64
    osc::C
    running::Threads.Atomic{Bool}
    t_start::Float64
    last_end_cycles::Float64
    lock::ReentrantLock
    events_shipped::Threads.Atomic{Int}
    task::Union{Task,Nothing}        # la boucle lancée par `start!`, pour l'attendre à l'arrêt
    hooks::SchedulerHooks
end

# Bornes du tempo. `Inf`, `NaN` ou un `1e9` de faute de frappe ne passent
# pas : un cps infini rebase `t_start` à -Inf et le scheduler ne sort plus
# rien jusqu'au redémarrage. 64 cycles/s, c'est 15 360 BPM — au-delà de tout
# usage musical, en deçà de ce qui noie la boucle.
const _CPS_MAX = 64.0

function _check_cps(cps::Real)
    (isfinite(cps) && 0 < cps <= _CPS_MAX) ||
        throw(ArgumentError("cps doit être un nombre fini entre 0 (exclu) et $(_CPS_MAX) — reçu $(cps)"))
    return Float64(cps)
end

# Au-delà de ce retard (secondes), la boucle live ne rattrape pas : après une
# mise en veille ou un long gel, rejouer d'un coup tout ce qui a été manqué
# enverrait des milliers de bundles déjà périmés. On reprend au présent.
const _CATCHUP_MAX = 1.0

function Scheduler(osc; cps::Real = 0.5, lookahead::Real = 0.05,
                   hooks::SchedulerHooks = DEFAULT_SCHEDULER_HOOKS)
    cps = _check_cps(cps)
    (isfinite(lookahead) && lookahead > 0) || throw(ArgumentError("lookahead must be positive"))
    Scheduler{typeof(osc)}(
        Dict{Symbol,Pattern}(),
        Dict{Symbol,Tuple{Pattern,Rational{Int64}}}(),
        Dict{Symbol,Float64}(),
        cps,
        Float64(lookahead),
        osc,
        Threads.Atomic{Bool}(false),
        0.0,
        0.0,
        ReentrantLock(),
        Threads.Atomic{Int}(0),
        nothing,
        hooks,
    )
end

"""
    live_scheduler() -> Union{Scheduler, Nothing}

Le scheduler de la session en cours (`start_live!`), ou `nothing`. Seule
la couche live l'écrit (`_LIVE_SCHEDULER[] = …`) ; les autres le lisent
par cet accesseur.
"""
live_scheduler() = _LIVE_SCHEDULER[]

"""
    live_send(address, args = Any[]) -> Bool

Envoie un message par la sortie OSC de la session live. Rend `false`, sans
rien envoyer, quand aucune session ne tourne.
"""
function live_send(address::AbstractString, args::AbstractVector = Any[])
    sched = live_scheduler()
    sched === nothing && return false
    send_osc(sched.osc, address, args)
    return true
end

# Le scheduler de la session. Défini ici, sous ceux qui le lisent (scope,
# drones, DSL de synthèse) ; écrit par live_boot.jl.
const _LIVE_SCHEDULER = Ref{Union{Scheduler,Nothing}}(nothing)

# Ce qu'un pattern voit de la session (`secs`, `slot(n)`, core_patterns.jl).
_session_of(s::Scheduler, cps::Float64 = s.cps) =
    SessionContext(cps, name -> pattern_get(s, name))

# Hors de la boucle (aperçus de l'interface) : la session en cours.
_SESSION_FALLBACK[] = () -> (s = live_scheduler(); s === nothing ? nothing : _session_of(s))

"""
    schedule_pattern!(s, slot, p, at_cycle::Rational{Int64})

Queue `p` to be installed at `slot` once cycle `at_cycle` enters the
scheduler's lookahead window. Replaces any prior pending entry for the
same slot. Thread-safe.
"""
function schedule_pattern!(s::Scheduler, slot::Symbol, p::Pattern, at_cycle::Rational{Int64})
    lock(s.lock) do
        s.pending[slot] = (p, at_cycle)
    end
    return nothing
end

# ---------------------------------------------------------------------------
# Slots et orbits
# ---------------------------------------------------------------------------
# Le passage d'un événement à un message OSC est le routeur (voir
# `SchedulerHooks` ; celui de Ressac est `event_to_osc`, plugin_routing.jl).
# Ici reste ce qui ne dépend que du slot.

"""
    _orbit_for_slot(slot::Symbol) -> Union{Int, Nothing}

Map a pattern slot to a SuperDirt orbit index (0-based). `:d1 → 0`,
`:d2 → 1`, …, `:d12 → 11`. Slots beyond 12 wrap (`:d13 → 0`) so they
still play, sharing an orbit with the lower slot. Anything that isn't
`d<N>` returns `nothing` (won't get an orbit injection).
"""
function _orbit_for_slot(slot::Symbol)
    s = String(slot)
    (length(s) >= 2 && s[1] == 'd') || return nothing
    n = tryparse(Int, SubString(s, 2))
    n === nothing && return nothing
    n < 1 && return nothing
    return (n - 1) % 12
end

"""
    _inject_orbit!(msg::OSCMessage, slot::Symbol) -> OSCMessage

Append `"orbit" => N` to a `/dirt/play` message's args so SuperDirt
routes the event through orbit `N`. No-op for any other address (e.g.
`/ressac/play` — user synths bypass SuperDirt's orbit system). Lets
the per-orbit RMS taps in SC see distinct levels per `@dN` slot.
"""
function _inject_orbit!(msg::OSCMessage, slot::Symbol)
    if msg.address == "/ressac/drone/set" && !isempty(msg.args) && msg.args[1] == ""
        msg.args[1] = String(slot)
        return msg
    end
    msg.address == "/dirt/play" || return msg
    orbit = _orbit_for_slot(slot)
    orbit === nothing && return msg
    # Skip if the user already set an orbit explicitly (defensive: today
    # no API exposes this, but if one ever does, respect it).
    for i in 1:2:length(msg.args)-1
        v = msg.args[i]
        if (v isa AbstractString && v == "orbit") || (v isa Symbol && v === :orbit)
            return msg
        end
    end
    push!(msg.args, "orbit"); push!(msg.args, Int32(orbit))
    return msg
end

# ---------------------------------------------------------------------------
# Stepping
# ---------------------------------------------------------------------------

"""
    _step!(s::Scheduler, now::Float64)

Process the lookahead window `(last_end_cycles, (now + lookahead) * cps]`:
query every registered pattern **one whole cycle at a time** (so event arcs
come back un-clipped) and fire each event whose natural onset falls in the
new slice. Updates `last_end_cycles` so the next call only touches events
that haven't yet been seen — this is the canonical defence against the
"sub-window re-fire" bug where a single long event gets shipped repeatedly
because each successive lookahead window contains a clipped fragment of it.

`now` is seconds since `t_start`. The live loop does not use this entry
point: it calls [`_tick!`](@ref), which reads the clock under the lock and
bounds the catch-up.
"""
_step!(s::Scheduler, now::Float64) = _advance!(s, () -> now, Inf)

"""
    step_to!(s::Scheduler, now::Real)

Avance `s` jusqu'à `now` secondes après son départ, sans lire l'horloge :
la même fenêtre que la boucle live (tous les événements dont l'attaque
tombe avant `now + lookahead`), de façon déterministe. C'est la couture
publique des tests de frontière (`test/test_frontieres.jl`) : un scheduler
dont la sortie est un puits OSC, avancé à la main, rend exactement ce que
la session enverrait à SuperDirt.
"""
step_to!(s::Scheduler, now::Real) = _step!(s, Float64(now))

"""
    _tick!(s::Scheduler)

Un pas de la boucle live. L'heure est lue **sous le verrou**, en même temps
que `t_start` et `cps` : un `set_cps!` qui rebase `t_start` entre la lecture
de l'horloge et celle du tempo ferait sinon sauter le curseur de centaines
de cycles. Le rattrapage est borné à `_CATCHUP_MAX` secondes.
"""
_tick!(s::Scheduler) = _advance!(s, () -> time() - s.t_start, _CATCHUP_MAX)

function _advance!(s::Scheduler, clock, catchup::Float64)
    # ── Snapshot phase (lock held only here) ──
    # Pull the state we need to query into local variables, drain
    # pending pattern swaps, advance last_end_cycles. The lock is then
    # RELEASED before we run user pattern code (which can be slow:
    # deep combinator chains, allocations, regex inside controls) and
    # before we encode + ship OSC bundles. Without this split, every
    # `set_pattern!` / `set_cps!` / `hush!` call from the UI thread
    # would block until a full pattern query completed — eval on a
    # complex chain stutters the audio.
    # `lock … try … finally` plutôt que `lock(s.lock) do … end` : la
    # fermeture d'un `do` capture ces variables, que Julia met alors en
    # boîte (`Core.Box`) — une allocation par tick et un type perdu sur le
    # chemin chaud (FF-ALLOC, A11). Un tick sans pattern n'alloue rien.
    local cps::Float64, t_start::Float64, start_cycles::Float64, end_cycles::Float64
    skipped = 0.0
    patterns_snapshot = nothing
    lock(s.lock)
    try
        cps = s.cps
        t_start = s.t_start
        end_cycles = (clock() + s.lookahead) * cps
        # Drain any pending pattern swaps whose apply_at_cycle has arrived.
        if !isempty(s.pending)
            to_install = Symbol[]
            for (slot, (_, at)) in pairs(s.pending)
                Float64(at) <= end_cycles && push!(to_install, slot)
            end
            for slot in to_install
                s.patterns[slot] = s.pending[slot][1]
                delete!(s.pending, slot)
            end
        end
        start_cycles = s.last_end_cycles
        # Trop de retard : on saute au présent plutôt que de tout rejouer.
        floor_cycles = end_cycles - (catchup + s.lookahead) * cps
        if start_cycles < floor_cycles
            skipped = floor_cycles - start_cycles
            start_cycles = floor_cycles
        end
        # Advance the cursor NOW so any concurrent step sees the new
        # boundary; we'll skip the work outside the lock if start>=end.
        if end_cycles > start_cycles
            s.last_end_cycles = end_cycles
            isempty(s.patterns) || (patterns_snapshot = collect(pairs(s.patterns)))  # shallow copy
        end
    finally
        unlock(s.lock)
    end
    skipped > 0 &&
        _notify!("[WARN] scheduler en retard — $(round(skipped; digits = 1)) cycle(s) sautés, reprise au présent")
    patterns_snapshot === nothing && return

    # ── Query + ship phase (no lock) ──
    # Chaque slot est isolé : un pattern qui lève (à la requête ou à
    # l'encodage) ne prive pas les autres de leur fenêtre.
    fired_at_local = Pair{Symbol,Float64}[]
    for (slot, pattern) in patterns_snapshot
        try
            _ship_slot!(s, slot, pattern, start_cycles, end_cycles, t_start, cps, fired_at_local)
        catch err
            _evict_faulty_slot!(s, slot, pattern, err)
        end
    end
    # Write back `last_fired_at` under lock — small, fast.
    isempty(fired_at_local) && return
    lock(s.lock)
    try
        for (slot, t) in fired_at_local
            s.last_fired_at[slot] = t
        end
    finally
        unlock(s.lock)
    end
    return nothing
end

function _ship_slot!(s::Scheduler, slot::Symbol, pattern::Pattern,
                     start_cycles::Float64, end_cycles::Float64,
                     t_start::Float64, cps::Float64,
                     fired::Vector{Pair{Symbol,Float64}})
    # Le pattern interroge la session de CE scheduler, au tempo de cette
    # fenêtre (`secs`, `slot(n)`).
    session = _session_of(s, cps)
    for n in floor(Int, start_cycles):(ceil(Int, end_cycles) - 1)
        # `Base.invokelatest` lets us call closures defined in
        # plugins loaded AFTER the scheduler task spawned. Without
        # it, world-age limits raise MethodError when a plugin's
        # Pattern is assigned to a slot post-boot (e.g. anything
        # from the reservoir plugin built via `Reservoir.spike_burst`).
        events = with_session_context(session) do
            Base.invokelatest(pattern, Rational{Int64}(n), Rational{Int64}(n + 1))
        end
        for ev in events
            ev_start = Float64(ev.start)
            start_cycles <= ev_start < end_cycles || continue
            fire_time = t_start + ev_start / cps
            msg = _inject_orbit!(s.hooks.route(ev; cps = cps), slot)
            _fire_observers(s.hooks, slot, ev, msg)
            send_osc(s.osc, encode(OSCBundle(fire_time, [msg])))
            Threads.atomic_add!(s.events_shipped, 1)
            push!(fired, slot => time())
        end
    end
    return nothing
end

# Un slot dont le pattern lève est retiré — sauf s'il a déjà été remplacé
# entre-temps — et le joueur est prévenu une fois, pas à chaque tick.
function _evict_faulty_slot!(s::Scheduler, slot::Symbol, pattern::Pattern, err)
    evicted = lock(s.lock) do
        if get(s.patterns, slot, nothing) === pattern
            delete!(s.patterns, slot)
            true
        else
            false
        end
    end
    evicted || return nothing
    _release_observers(s.hooks, slot)
    why = first(sprint(showerror, err), 200)
    _notify!("[ERROR] @$(slot) coupé — son pattern a levé : " * why * " (réévalue-le pour le relancer)")
    _notify_fault!(slot, why)
    return nothing
end

# ---------------------------------------------------------------------------
# Public mutators
# ---------------------------------------------------------------------------

"""
    pattern_keys(s::Scheduler) -> Vector{Symbol}

Atomic snapshot of the slot keys currently installed on `s`. Use
this from the UI thread instead of reading `s.patterns` directly:
the scheduler loop mutates the dict under `s.lock`, and a lock-free
read can observe torn state (missing or duplicated keys during
rehash). Returns a fresh `Vector`; safe to sort / mutate.
"""
function pattern_keys(s::Scheduler)
    lock(s.lock) do
        collect(keys(s.patterns))
    end
end

"""
    pattern_get(s::Scheduler, slot::Symbol) -> Union{Pattern, Nothing}

Atomic read of a single slot. Same rationale as [`pattern_keys`](@ref)
— the scheduler loop can be mid-`set_pattern!` when a UI thread reads
the dict, so the get must hold the lock for correctness.
"""
function pattern_get(s::Scheduler, slot::Symbol)
    lock(s.lock) do
        get(s.patterns, slot, nothing)
    end
end

"""
    pattern_snapshot(s::Scheduler) -> Vector{Pair{Symbol,Pattern}}

Atomic snapshot of the full slot-to-pattern map. Used by code that
needs to iterate every active pattern outside the scheduler loop
(e.g. solo / mute helpers that operate on all-but-one slot).
"""
function pattern_snapshot(s::Scheduler)
    lock(s.lock) do
        collect(pairs(s.patterns))
    end
end

"""
    fired_snapshot(s) -> Dict{Symbol,Float64}

L'instant du dernier coup envoyé par chaque slot, copié sous verrou. C'est
ce que lit l'écran pour allumer une ligne quand elle joue.
"""
fired_snapshot(s::Scheduler) = lock(() -> copy(s.last_fired_at), s.lock)

"""
    set_pattern!(s, slot, p)

Install (or replace) the pattern at `slot`. Thread-safe.
"""
function set_pattern!(s::Scheduler, slot::Symbol, p::Pattern)
    lock(s.lock) do
        s.patterns[slot] = p
    end
    # Un drone tenu par ce slot repart de zéro avec le nouveau pattern
    # (son premier événement recrée le nœud) : on relâche l'ancien.
    _release_observers(s.hooks, slot)
    return nothing
end

"""
    play_now!(s, slot, p, from_cycles)

Pose `p` sur `slot` tout de suite, et envoie ce qu'il joue entre
`from_cycles` (maintenant) et le curseur du scheduler — la fenêtre que la
boucle a déjà dépassée. Sans ça, une note posée à l'instant de la frappe
tomberait dans le passé du scheduler et ne sonnerait jamais.
"""
function play_now!(s::Scheduler, slot::Symbol, p::Pattern, from_cycles::Real)
    local cursor, t_start, cps
    lock(s.lock) do
        s.patterns[slot] = p
        delete!(s.pending, slot)
        cursor = s.last_end_cycles; t_start = s.t_start; cps = s.cps
    end
    _release_observers(s.hooks, slot)
    # Jamais plus loin en arrière que ce que la boucle elle-même rattrape :
    # un instant périmé ne fait pas rejouer des cycles entiers d'un coup.
    from = max(Float64(from_cycles), cursor - (_CATCHUP_MAX + s.lookahead) * cps)
    from < cursor || return nothing
    fired = Pair{Symbol,Float64}[]
    _ship_slot!(s, slot, p, from, cursor, t_start, cps, fired)
    isempty(fired) || lock(s.lock) do
        for (sl, t) in fired; s.last_fired_at[sl] = t; end
    end
    return nothing
end

"""
    hush!(s)

Remove every active pattern. The currently-queued lookahead window will
still fire on the synth, but no further events are scheduled.
"""
function hush!(s::Scheduler)
    lock(s.lock) do
        empty!(s.patterns)
    end
    _release_observers(s.hooks, nothing)
    return nothing
end

"""
    unset_pattern!(s, slot)

Remove the pattern at `slot`. No-op if the slot was unset. Thread-safe.
"""
function unset_pattern!(s::Scheduler, slot::Symbol)
    lock(s.lock) do
        delete!(s.patterns, slot)
    end
    _release_observers(s.hooks, slot)
    return nothing
end

"""
    set_cps!(s, cps)

Change tempo. `cps` doit être fini, strictement positif et au plus `_CPS_MAX`.
"""
function set_cps!(s::Scheduler, cps::Real)
    cps = _check_cps(cps)
    lock(s.lock) do
        # La position en cycles est conservée à travers le changement :
        # on rebase `t_start` pour que (now - t_start) * nouveau_cps donne
        # le même cycle qu'avant. Le curseur `last_end_cycles`, lui, est
        # déjà exprimé en cycles : il reste où il est. Le ramener à
        # `current_cycles` ferait réexpédier ce que le lookahead a déjà
        # envoyé (un flam à chaque coup de tap-tempo).
        now = time()
        current_cycles = max(0.0, (now - s.t_start) * s.cps)
        s.cps = cps
        s.t_start = now - current_cycles / s.cps
        s.last_end_cycles = max(s.last_end_cycles, current_cycles)
    end
    return nothing
end

# ---------------------------------------------------------------------------
# Loop control
# ---------------------------------------------------------------------------

"""
    start!(s::Scheduler)

Launch the scheduling loop on a background task. The loop polls every
`lookahead / 2` seconds; exceptions in a step are logged but do not crash
the loop. No-op if the loop is already running.
"""
function start!(s::Scheduler)
    # Un seul démarrage : deux boucles sur le même scheduler se
    # partageraient le curseur.
    Threads.atomic_cas!(s.running, false, true) === false || return nothing
    lock(s.lock) do
        s.t_start = time()
        s.last_end_cycles = 0.0
    end
    s.task = Threads.@spawn begin
        while s.running[]
            try
                _tick!(s)
            catch err
                _notify!("[ERROR] scheduler : " * first(sprint(showerror, err), 200))
            end
            sleep(s.lookahead / 2)
        end
    end
    return nothing
end

"""
    stop!(s::Scheduler; wait_for = 0)

Signal the loop to exit at the start of its next iteration. With
`wait_for > 0`, wait up to that many seconds for the loop task to finish
and return whether it did.
"""
function stop!(s::Scheduler; wait_for::Real = 0)
    s.running[] = false
    task = s.task
    (task === nothing || wait_for <= 0) && return nothing
    return timedwait(() -> istaskdone(task), wait_for) === :ok
end
