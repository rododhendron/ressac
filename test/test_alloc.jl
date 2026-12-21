# FF-ALLOC (A11, plan : docs/journal/20261218_plan_architecture.md) : ce que
# coûte en allocations un tick du scheduler, après chauffe.
#
# Le scheduler avance à la main (`step_to!`, sans horloge ni réseau) et
# envoie dans un puits qui jette tout : seules restent les allocations du
# tick lui-même (instantané sous verrou, requêtes des patterns, routage,
# encodage OSC).
#
# * Un tick sans pattern n'alloue rien : test strict.
# * Les autres scénarios ont un budget gelé (octets par tick, mesurés sous
#   Julia 1.13.4 le 2026-12-21). Le test échoue au-delà de +25 % et
#   signale un gain de plus de 25 %, pour qu'on abaisse le budget. Zéro,
#   la cible de la règle R5, est loin : chaque tick interroge un cycle
#   entier de chaque pattern (voir le bilan d'A11).
# * La couverture (`--code-coverage=user`, celle de julia-runtest) et
#   `--check-bounds=yes` ne changent pas ces nombres : mesuré le
#   2026-12-21, identiques au dixième d'octet près pour quatre scénarios
#   sur cinq (« n + gain » : 25 603,7 → 25 605,3). Les budgets s'appliquent donc dans tous les
#   jobs de la CI.

struct _AllocSink end
Ressac.send_osc(::_AllocSink, ::Vector{UInt8}) = nothing

const _ALLOC_BUDGETS = [
    # (nom, octets par tick, construction du pattern)
    ("silence",        431,   () -> Dict(:d1 => silence(Symbol))),
    ("p\"bd\"",        1_033, () -> Dict(:d1 => p"bd")),
    ("p\"bd*8 hh*8\"", 12_437, () -> Dict(:d1 => p"bd*8 hh*8")),
    ("n + gain",       25_604, () -> Dict(:d1 => p"superpiano*4" |> n("0 2 4 7") |> gain(0.8))),
    ("4 slots",        12_703, () -> Dict(Symbol("d", i) => p"bd hh sn hh" for i in 1:4)),
]

# Octets alloués par tick, moyenne sur `n` ticks de 25 ms après 50 de chauffe.
function _bytes_per_tick(patterns::Dict; n::Int = 200, dt::Float64 = 0.025)
    s = Scheduler(_AllocSink(); cps = 0.5)
    for (slot, p) in patterns
        set_pattern!(s, slot, p)
    end
    t = 0.0
    for _ in 1:50
        t += dt
        step_to!(s, t)
    end
    total = 0
    for _ in 1:n
        t += dt
        total += @allocated step_to!(s, t)
    end
    return total / n
end

@testset "FF-ALLOC — allocations d'un tick du scheduler (A11)" begin
    @test _bytes_per_tick(Dict{Symbol,Pattern}()) == 0
    for (nom, budget, motif) in _ALLOC_BUDGETS
        mesure = _bytes_per_tick(motif())
        mesure < 0.75 * budget &&
            @warn "FF-ALLOC $nom : $(round(mesure; digits = 1)) octets/tick, bien sous le budget $budget ; l'abaisser dans test/test_alloc.jl"
        mesure <= 1.25 * budget ||
            @error "FF-ALLOC $nom : $(round(mesure; digits = 1)) octets/tick, au-delà du budget $budget (+25 %)"
        @test mesure <= 1.25 * budget
    end
end
