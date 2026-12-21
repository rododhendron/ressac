# The live session: `start_live!`, `stop_live!`, `restart_live!`
# (`live`, which boots the Tachikoma app, is in app_live.jl), plus the
# implicit-scheduler helpers (`d!`, `unset!`, `hush_all!`, `cps!`).

# `_LIVE_SCHEDULER` (défini dans io_scheduler.jl, lu par `live_scheduler()`)
# n'est écrit que par ce fichier et par la racine.

function _check_live()
    s = live_scheduler()
    s === nothing && error("Pas de scheduler live — lance start_live!() ou live() d'abord.")
    return s
end

d!(slot::Symbol, p::Pattern) = set_pattern!(_check_live(), slot, p)
unset!(slot::Symbol)         = unset_pattern!(_check_live(), slot)
hush_all!()                  = hush!(_check_live())
cps!(x::Real)                = set_cps!(_check_live(), x)

function start_live!(; host::AbstractString = "127.0.0.1",
                       port::Integer = 57120,
                       cps::Real = 0.5,
                       lookahead::Real = 0.05,
                       plugins::Bool = true,
                       client = nothing)
    if live_scheduler() !== nothing
        @warn "A live session is already running — returning the existing scheduler."
        return live_scheduler()
    end
    # `client` : n'importe quel puits qui a une méthode `send_osc` — un
    # enregistreur pour les tests, un pont vers autre chose que SuperDirt.
    client === nothing && (client = OSCClient(host, port))
    sched  = Scheduler(client; cps, lookahead)
    _LIVE_SCHEDULER[] = sched
    start!(sched)
    plugins && _load_plugins()
    return sched
end

function stop_live!()
    s = live_scheduler()
    s === nothing && return nothing
    stop!(s; wait_for = 1.0); hush!(s); _LIVE_SCHEDULER[] = nothing
    # L'écoute OSC (port 57121) appartient aussi à la session.
    _stop_app_scope_listener!()
    # Le socket d'envoi appartient à la session : sans ça, chaque
    # `restart_live!` en laissait un ouvert.
    s.osc isa OSCClient && close(s.osc)
    return nothing
end

# Un redémarrage repart de registres vides : les plugins sont relus tels
# qu'ils sont aujourd'hui (un manifeste édité, un synth retiré), au lieu de
# se superposer à l'état d'avant.
restart_live!(; kwargs...) = (stop_live!(); _reset_registries!(); start_live!(; kwargs...))

# `live()`, qui lance l'application, est dans app_live.jl (couche ui) : la
# session de jeu ne dépend pas de l'interface (FF-COUCHES, étape A10).
