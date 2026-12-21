# Reservoir plugin — multiple reservoir kinds (AdEx spiking, RECA cellular
# automaton, future contributions) sharing one interface so the routes
# (Route I spike→burst, Route II IFFT, Route III modulator) work
# generically on any kind.
#
# ╭─ Interface contract (all reservoir kinds must implement) ─────╮
# │   step!(r, input::AbstractVector{<:Real}) -> nothing           │
# │   spikes(r) -> AbstractVector{Bool}                            │
# │   Base.length(r) -> Int                                        │
# │   steps_per_cycle(r) -> Int                                    │
# │   read_state(r, kind::Symbol, neuron::Int) -> Float64          │
# ╰────────────────────────────────────────────────────────────────╯
#
# A new reservoir type (e.g. Echo State Network, FORCE network) only
# has to satisfy these four functions to plug into the existing routes.

module Reservoir

using Random
import Ressac
using Ressac: Pattern, Event, ControlMap

export step!, spikes, steps_per_cycle, read_state,
       adex, reca, meanfield, spike_burst, modulator, spectral_cloud, pool_burst,
       rate_voice,
       couple, connect!, CoupledReservoirs, record_history!,
       register_reservoir!, list_reservoirs,
       register_layout!, list_layouts, compute_layout,
       AdExParams, ADEX_REGULAR, ADEX_BURSTING, ADEX_FAST,
       ADEX_TONIC, ADEX_ADAPTING, ADEX_INITIAL_BURST, ADEX_REGULAR_BURST,
       ADEX_DELAYED_ACCEL, ADEX_DELAYED_BURST, ADEX_TRANSIENT, ADEX_IRREGULAR,
       adex_presets,
       drive_const, drive_sin, drive_square, drive_ramp, drive_tri,
       drive_burst, drive_sum

# --------------------------------------------------------------------
# Generic methods — concrete reservoir types overload these.
# --------------------------------------------------------------------

"""
    step!(r, input::AbstractVector{<:Real}) -> nothing

Advance the reservoir by one internal step, optionally driven by an
input vector of size `length(r)`. Must update `spikes(r)` to reflect
this step's activity.
"""
function step! end

"""
    spikes(r) -> AbstractVector{Bool}

Return a vector (one bool per neuron / cell) indicating which units
fired during the most recent `step!`.
"""
function spikes end

"""
    steps_per_cycle(r) -> Int

Number of `step!` calls that map to one Ressac cycle. Tighter values
mean higher temporal resolution at the cost of more compute per query.
"""
function steps_per_cycle end

"""
    read_state(r, kind::Symbol, neuron::Int) -> Float64

Read a scalar from the reservoir for the modulator route (Route III).
The set of valid `kind` values is per-type — AdEx exposes `:V`, `:w`,
`:spike`, `:density`; RECA exposes `:bit`, `:spike`, `:density`.
"""
function read_state end

"""
    default_modulator_kind(r) -> Symbol

The `kind` to use when the user doesn't specify one. AdEx → `:V`,
RECA → `:bit`. New reservoir types should define this so `modulator(r)`
works with no args.
"""
function default_modulator_kind end

# --------------------------------------------------------------------
# Extension registries
# --------------------------------------------------------------------

const _RESERVOIR_REGISTRY = Dict{Symbol, Function}()
const _LAYOUT_REGISTRY    = Dict{Symbol, Function}()

"""
    register_reservoir!(name, constructor) -> Symbol

Register a reservoir constructor under `name`. The constructor is any
callable that returns a value satisfying the interface contract.
"""
function register_reservoir!(name::Symbol, constructor)
    _RESERVOIR_REGISTRY[name] = constructor
    return name
end

list_reservoirs() = sort!(collect(keys(_RESERVOIR_REGISTRY)))

"""
    register_layout!(name, f) -> Symbol

Register a frequency-layout function under `name`. The function must
accept `(N::Int, lo::Real, hi::Real; kwargs...) -> Vector{Float64}` and
return an `N`-element frequency vector.
"""
function register_layout!(name::Symbol, f)
    _LAYOUT_REGISTRY[name] = f
    return name
end

list_layouts() = sort!(collect(keys(_LAYOUT_REGISTRY)))

# --------------------------------------------------------------------
# Load the sub-files (each file registers itself into the appropriate
# registry, so adding a new file = adding a new line here OR shipping
# a separate plugin that calls `register_*!`).
# --------------------------------------------------------------------

include("adex.jl")
include("reca.jl")
include("meanfield.jl")
include("layouts.jl")
include("coupling.jl")
include("drive_sources.jl")
include("route_spike.jl")
include("route_modulator.jl")
include("route_spectral.jl")
include("route_pool.jl")
include("route_rate.jl")

# ── Ce que le scope de Ressac sait en montrer ────────────────────────
# `:scope reservoir <var>` et `:scope reservoir-graph` passent par cet
# adaptateur : le cœur ne nomme pas ce plugin (règle R9, étape A8). D'un
# groupe couplé, on montre le membre de sortie.
function _scope_target(obj, capacity::Integer)
    target = obj isa CoupledReservoirs ? obj.members[obj.output_idx] : obj
    applicable(record_history!, target, Int(capacity)) || return nothing
    record_history!(target, Int(capacity))
    return target
end
_scope_graph(t) = t isa AdExReservoir ? (t.W, t.N) : nothing
Ressac.register_scope_adapter!(:reservoir, _scope_target; graph = _scope_graph)

# ── La chauffe ───────────────────────────────────────────────────────
# Julia compile une fonction à son premier appel : sans ça, le premier
# réservoir qu'on évalue gèle l'écran (sa construction) puis fait bégayer le
# son (son premier pas) pendant plusieurs secondes. On fait donc tourner une
# fois, en fond et en tout petit, chaque réservoir et chaque route.
function _warmup()
    for make in (() -> adex(N = 16, steps_per_cycle = 8, σ_noise = 100.0, inhibitory_fraction = 0.25, seed = 1),
                 () -> reca(N = 16, steps_per_cycle = 8), () -> meanfield(N = 16, steps_per_cycle = 8))
        try
            r = make()
            input = zeros(Float64, length(r))
            for _ in 1:8; step!(r, input); spikes(r); end
            for route in (spike_burst, spectral_cloud, pool_burst, rate_voice, modulator)
                try
                    p = route(r)
                    p(0 // 1, 1 // 1)
                catch
                end
            end
        catch
        end
    end
    return nothing
end

# Seulement quand on joue (une session est ouverte), et sur un autre fil :
# `@spawn` part dans le pool par défaut, qui est un autre fil si on est sur
# le fil interactif (le cas par défaut depuis Julia 1.12, `-t1,1` : NEWS
# 1.12) ou si le pool par défaut en a plusieurs.
_other_thread() = Threads.threadpool() === :interactive || Threads.nthreads(:default) > 1
(Ressac._LIVE_SCHEDULER[] !== nothing && _other_thread()) && Threads.@spawn _warmup()

end # module Reservoir

# JS-style namespace alias so `reservoir.adex(...)` works for the player.
# Ce fichier est inclus dans un module neuf à chaque chargement
# (`plugin_module("reservoir")`, étape A8) : rien ne s'empile au rechargement.
const reservoir = Reservoir

# Les noms exportés par `Reservoir` (`adex`, `spike_burst`, `modulator`,
# `drive_*`…) se tapent nus : le loader montre au joueur ce que ce `using`
# fait entrer (`plugin_exports`), en liaisons constantes remplacées à chaque
# rechargement.
using .Reservoir
