# FF-RENDU (A11, plan : docs/journal/20261218_plan_architecture.md) : le
# temps de peindre une frame 120×40 de l'app, sans terminal.
#
#     julia --project=. test/perf/rendu.jl [budget_ms]
#
# Une app neuve (workspace par défaut, scheduler sur un puits OSC) peint
# dans le tampon d'un `Tachikoma.TestBackend` : `pre_render!` (tick! de
# l'app) puis `view`. L'écriture vers le vrai terminal (diff + ANSI) est à
# Tachikoma et n'est pas mesurée. On garde le minimum et la médiane de 200
# frames après 20 de chauffe.
#
# Sans argument : affiche la mesure (informatif, c'est ce que fait la suite
# de tests sur chaque PR). Avec un budget en ms : sortie 1 si la médiane le
# dépasse (bloquant dans le workflow perf.yml, lancé à la main).
# *Analyse :* le temps dépend de la machine ; le budget de perf.yml est large
# exprès, il attrape une régression d'un ordre de grandeur, pas de 10 %.

using Ressac
import Tachikoma

struct PuitsOSC end
Ressac.send_osc(::PuitsOSC, ::Vector{UInt8}) = nothing

function mesure_rendu(; frames::Int = 200, chauffe::Int = 20)
    app = Ressac.RessacApp(; scheduler = Scheduler(PuitsOSC(); cps = 0.5))
    tb = Tachikoma.TestBackend(120, 40)
    frame = Tachikoma.Frame(tb.buf, Tachikoma.Rect(1, 1, 120, 40),
                            Tachikoma.GraphicsRegion[], Tachikoma.PixelSnapshot[])
    peindre!() = (Tachikoma.pre_render!(app); Tachikoma.view(app, frame))
    for _ in 1:chauffe
        peindre!()
    end
    t = Vector{Float64}(undef, frames)
    for i in 1:frames
        t[i] = 1000 * @elapsed peindre!()
    end
    sort!(t)
    return (; min = t[1], mediane = t[cld(frames, 2)], max = t[end])
end

if abspath(PROGRAM_FILE) == @__FILE__
    r = mesure_rendu()
    println("FF-RENDU : frame 120×40, min $(round(r.min; digits = 3)) ms, ",
            "médiane $(round(r.mediane; digits = 3)) ms, max $(round(r.max; digits = 3)) ms")
    if !isempty(ARGS)
        budget = parse(Float64, ARGS[1])
        ok = r.mediane <= budget
        ok || println("FF-RENDU : médiane au-delà du budget de $budget ms")
        exit(ok ? 0 : 1)
    end
end
