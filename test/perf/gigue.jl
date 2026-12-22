# FF-GIGUE (A11, plan : docs/journal/20261218_plan_architecture.md) : le
# retard des envois du scheduler sur leur échéance, en temps réel.
#
#     julia --project=. test/perf/gigue.jl [ticks]      (défaut : 2 000)
#
# Le vrai scheduler tourne (`start!`, horloge réelle, un tick toutes les
# `lookahead / 2` secondes), sans terminal ni son : la sortie OSC note
# l'heure de chaque envoi et l'horodatage du bundle. Un événement d'heure
# `t` part au premier tick où `t ≤ maintenant + lookahead` : sans gigue,
# il part au plus tard `lookahead - période` avant `t`. Le retard d'un
# envoi est ce qu'il prend au-delà, en fraction de la période du tick.
#
# Budgets (sortie 1 si dépassés) : p99 ≤ 0,5 période, max ≤ 1 période ;
# au-delà d'une période de retard, l'événement est parti après son heure
# et SuperDirt le joue en retard. Bloquant dans le workflow perf.yml, lancé
# à la main.
# *Analyse :* le résultat dépend de la machine ; une CI partagée est
# bruyante, d'où un budget large et la mesure faite la nuit.

using Ressac

const NTP_OFFSET = 2_208_988_800

mutable struct EnvoisHorodates
    envoye::Vector{Float64}   # time() à l'envoi
    echeance::Vector{Float64} # horodatage du bundle, en secondes Unix
end
EnvoisHorodates() = EnvoisHorodates(Float64[], Float64[])

function Ressac.send_osc(r::EnvoisHorodates, bytes::Vector{UInt8})
    t = time()
    sec = ntoh(reinterpret(UInt32, bytes[9:12])[1])
    frac = ntoh(reinterpret(UInt32, bytes[13:16])[1])
    push!(r.envoye, t)
    push!(r.echeance, Float64(sec) - NTP_OFFSET + frac / 2.0^32)
    return nothing
end

quantile_tri(v, q) = v[clamp(ceil(Int, q * length(v)), 1, length(v))]

function mesure_gigue(ticks::Int; lookahead = 0.05, cps = 1.0)
    periode = lookahead / 2
    # Quatre slots, du plus clairsemé au plus dense (32 événements par cycle).
    motifs = (:d1 => p"bd*4", :d2 => p"hh*8", :d3 => p"~ sn ~ sn",
              :d4 => p"superpiano*16" |> n("0 3 7 10"))
    # Chauffe : un scheduler jetable avancé à la main compile requêtes,
    # routage et encodage ; sinon les premiers ticks mesurent le compilateur.
    chauffe = Scheduler(EnvoisHorodates(); cps = cps, lookahead = lookahead)
    foreach(((k, v),) -> set_pattern!(chauffe, k, v), motifs)
    for t in 0.0:periode:4.0
        step_to!(chauffe, t)
    end
    rec = EnvoisHorodates()
    s = Scheduler(rec; cps = cps, lookahead = lookahead)
    foreach(((k, v),) -> set_pattern!(s, k, v), motifs)
    start!(s)
    sleep(ticks * periode)
    stop!(s; wait_for = 1.0)
    # Les envois des deux premières périodes (démarrage de la tâche) ne comptent pas.
    t0 = isempty(rec.envoye) ? 0.0 : first(rec.envoye) + 2periode
    retards = Float64[]
    for (e, h) in zip(rec.envoye, rec.echeance)
        e < t0 && continue
        push!(retards, max(0.0, (e - (h - (lookahead - periode))) / periode))
    end
    sort!(retards)
    return (; envois = length(retards), periode,
              p50 = quantile_tri(retards, 0.50), p99 = quantile_tri(retards, 0.99),
              max = last(retards), apres_heure = count(>(1.0), retards))
end

if abspath(PROGRAM_FILE) == @__FILE__
    ticks = isempty(ARGS) ? 2_000 : parse(Int, ARGS[1])
    r = mesure_gigue(ticks)
    println("FF-GIGUE : $(r.envois) envois sur $ticks ticks de $(1000r.periode) ms")
    println("  retard en fraction de la période : p50 $(round(r.p50; digits = 3)), ",
            "p99 $(round(r.p99; digits = 3)), max $(round(r.max; digits = 3)) ; ",
            "$(r.apres_heure) envoi(s) après leur heure")
    ok = r.envois > 0 && r.p99 <= 0.5 && r.max <= 1.0
    ok || println("FF-GIGUE : budget dépassé (p99 ≤ 0,5, max ≤ 1)")
    exit(ok ? 0 : 1)
end
