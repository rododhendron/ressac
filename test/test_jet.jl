# FF-JET (A11, plan : docs/journal/20261218_plan_architecture.md) : les
# appels à dispatch dynamique que JET voit dans un tick du scheduler.
#
# JET 0.13 couvre Julia 1.12 à 1.14 et se charge en coquille vide au-delà
# (README de JET, « Julia compatibility and versioning » ; décision :
# docs/journal/20261221_julia_113_decision.md, point 8) : sans
# `JET.JET_AVAILABLE`, le test est sauté à partir de Julia 1.15 et échoue
# avant (pas de faux vert sur les versions couvertes).
#
# Cliquet : 10 rapports le 2026-12-21 (JET 0.13.7, Julia 1.13.4), filtrés
# sur Ressac. Le test échoue s'il y en a plus et prévient s'il y en a
# moins, pour qu'on abaisse le plafond. La plupart sont voulus pour
# l'instant : les arguments OSC sont un `Vector{Any}`, le dictionnaire des
# slots tient des `Pattern` abstraits, les observateurs sont des fonctions
# stockées (R1) ; `invokelatest` (plugins chargés après le démarrage) n'est
# pas compté par JET.
import JET

struct _JetSink end
Ressac.send_osc(::_JetSink, ::Vector{UInt8}) = nothing

const _JET_PLAFOND = 10

@testset "FF-JET — dispatch dynamique dans un tick (A11)" begin
    if !JET.JET_AVAILABLE
        # Pas de faux vert : sur les versions que JET 0.13 couvre, une
        # coquille vide est une panne, pas une raison de sauter.
        @test VERSION >= v"1.15-"
        @info "FF-JET : JET n'est pas disponible pour Julia $(VERSION), test sauté"
    else
        r = JET.report_opt(step_to!, (Scheduler{_JetSink}, Float64); target_modules = (Ressac,))
        n = length(JET.get_reports(r))
        n > _JET_PLAFOND && (@error "FF-JET : $n rapports, plafond $_JET_PLAFOND"; show(stdout, r))
        n < _JET_PLAFOND && @warn "FF-JET : $n rapports, sous le plafond $_JET_PLAFOND ; l'abaisser dans test/test_jet.jl"
        @test n <= _JET_PLAFOND
    end
end
