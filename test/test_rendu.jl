# FF-RENDU sur chaque PR : informatif (A11). La mesure et son budget
# bloquant sont dans test/perf/rendu.jl, lancé à la main (workflow perf.yml).
include(joinpath(@__DIR__, "perf", "rendu.jl"))

@testset "FF-RENDU — temps d'une frame 120×40 (informatif, A11)" begin
    r = mesure_rendu(; frames = 50, chauffe = 10)
    @info "FF-RENDU : médiane $(round(r.mediane; digits = 3)) ms, min $(round(r.min; digits = 3)) ms (budget de perf.yml : 8 ms)"
    @test isfinite(r.mediane)
end
