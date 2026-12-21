include(joinpath(@__DIR__, "helpers.jl"))
# Les fitness functions d'architecture (docs/architecture.md, § 4).
#
# Ce sont des CLIQUETS : chaque mesure est comparée à
# test/architecture/baseline.toml.
#   • une entrée nouvelle (une dépendance vers le haut, un global, un
#     `Core.eval(Main, …)` de plus…) échoue : c'est une régression ;
#   • une entrée disparue échoue aussi : le progrès est acté en baissant la
#     baseline, dans le même commit que le correctif.
# Régénérer la baseline (relire le diff avant de committer) :
#
#     RESSAC_FITNESS_UPDATE=1 julia --project=. test/test_architecture.jl

if !isdefined(Main, :ArchFitness)
    include(joinpath(@__DIR__, "architecture", "fitness.jl"))
end
using TOML

const _BASELINE_PATH = joinpath(@__DIR__, "architecture", "baseline.toml")

# Les champs de RessacApp qui encodent un mode ou un état transitoire de
# saisie (docs/journal/20261218_mode_unique_decision.md). Cible : un seul
# champ `mode`.
# `mode` et `overlay` sont la cible (décision du mode unique) ; tout autre
# champ qui ressemble à un drapeau de mode fait échouer le cliquet.
const _MODE_FIELD_RX = r"^(mode$|overlay$|pending_|.*_active$|paused$|tap_recording$|piano_rec$|modul$|loop$|modal$|help_return$|visual_kind$|vim_in_insert$)"

function _measure_all()
    m = ArchFitness.measure()
    m["app_field_count"] = fieldcount(Ressac.RessacApp)
    m["app_mode_fields"] = sort!([String(f) for f in fieldnames(Ressac.RessacApp)
                                  if occursin(_MODE_FIELD_RX, String(f))])
    return m
end

# Une chaîne TOML de base (`repr` de Julia échappe `$` en `\$`, invalide en TOML).
function _tomlstr(x::AbstractString)
    io = IOBuffer()
    print(io, '"')
    for c in x
        c == '"'  ? print(io, "\\\"") :
        c == '\\' ? print(io, "\\\\") :
        c == '\n' ? print(io, "\\n") :
        c == '\t' ? print(io, "\\t") :
        c < ' '   ? print(io, "\\u", string(UInt32(c), base = 16, pad = 4)) :
                    print(io, c)
    end
    print(io, '"')
    return String(take!(io))
end

function _write_baseline(m)
    open(_BASELINE_PATH, "w") do io
        println(io, "# Baseline des fitness functions d'architecture — générée par")
        println(io, "#   RESSAC_FITNESS_UPDATE=1 julia --project=. test/test_architecture.jl")
        println(io, "# Ne s'édite pas à la main sauf pour retirer une entrée corrigée.")
        println(io, "# Voir docs/architecture.md § 4.")
        # Une entrée par ligne, pour que le diff d'un commit montre ce qui change.
        for k in sort!(collect(keys(m)))
            v = m[k]
            println(io)
            if v isa AbstractVector
                println(io, k, " = [")
                foreach(x -> println(io, "    ", _tomlstr(String(x)), ","), v)
                println(io, "]")
            else
                println(io, k, " = ", v)
            end
        end
    end
end

# Une liste gelée : rien de nouveau, et ce qui a disparu doit sortir.
function _ratchet_set(name, current, baseline)
    cur, base = Set(String.(current)), Set(String.(baseline))
    new, gone = sort!(collect(setdiff(cur, base))), sort!(collect(setdiff(base, cur)))
    isempty(new) || @error "$name : régression — entrées nouvelles : corriger, ou changer la règle (décision dans docs/journal/, règle dans docs/architecture.md) puis régénérer" new
    isempty(gone) || @error "$name : progrès à acter — entrées disparues, retire-les de baseline.toml (RESSAC_FITNESS_UPDATE=1)" gone
    @test isempty(new)
    @test isempty(gone)
end

# Un compte gelé : jamais plus, et une baisse se reporte dans la baseline.
function _ratchet_count(name, current, baseline)
    current > baseline && @error "$name : $current > baseline $baseline — régression"
    current < baseline && @error "$name : $current < baseline $baseline — progrès à acter dans baseline.toml"
    @test current == baseline
end

@testset "architecture — fitness functions" begin
    m = _measure_all()

    if get(ENV, "RESSAC_FITNESS_UPDATE", "") == "1"
        _write_baseline(m)
        @info "baseline.toml régénérée" _BASELINE_PATH
        @test isfile(_BASELINE_PATH)
    else
        base = TOML.parsefile(_BASELINE_PATH)

        @testset "FF-INCLUDES — chaque fichier de src/ inclus une fois par Ressac.jl" begin
            inc = ArchFitness.include_list()
            files = setdiff(ArchFitness.src_files(), ["Ressac.jl"])
            @test length(inc) == length(unique(inc))
            @test isempty(setdiff(files, inc))      # pas de fichier orphelin
            @test isempty(setdiff(inc, files))      # pas d'include fantôme
        end

        @testset "FF-RANGEMENT — chaque fichier a une couche (layers.toml)" begin
            @test isempty(ArchFitness.unlayered_files())
        end

        @testset "FF-CARTE — le wiki d'architecture nomme chaque fichier de src/" begin
            (absent, phantom) = ArchFitness.doc_map_gaps("docs/wiki/10-architecture.md")
            isempty(absent) || @error "fichiers de src/ absents de docs/wiki/10-architecture.md" absent
            isempty(phantom) || @error "fichiers nommés par le wiki qui n'existent pas" phantom
            @test isempty(absent)
            @test isempty(phantom)
        end

        @testset "FF-COUCHES — aucune dépendance vers une couche plus haute" begin
            _ratchet_set("FF-COUCHES", m["layer_violations"], base["layer_violations"])
        end
        @testset "FF-GLOBAUX — pas de nouvel état mutable au niveau du module" begin
            _ratchet_set("FF-GLOBAUX", m["mutable_globals"], base["mutable_globals"])
        end
        @testset "FF-MAIN — pas de nouvelle évaluation dans Main" begin
            _ratchet_set("FF-MAIN", m["main_eval_sites"], base["main_eval_sites"])
        end
        @testset "FF-SOUS-MODULES — Ressac voit chaque nom de ses sous-modules (A10)" begin
            # `Ressac.Patterns` (core), `Ressac.Transport` (io), `Ressac.Synth`,
            # `Ressac.Plugins` et `Ressac.Live` sont importés nom par nom dans
            # Ressac.jl : un nom nouveau oublié dans la liste ne se verrait
            # qu'à l'exécution, en UndefVarError.
            forgotten = String[]
            for P in (Ressac.Patterns, Ressac.Transport, Ressac.Synth, Ressac.Plugins,
                      Ressac.Live), n in names(P; all = true)
                (startswith(string(n), '#') || n in (:eval, :include, nameof(P))) && continue
                Base.which(P, n) === P || continue          # repris d'un module plus bas
                isdefined(Ressac, n) && getglobal(Ressac, n) === getglobal(P, n) && continue
                push!(forgotten, "$(nameof(P)).$n")
            end
            isempty(forgotten) || @error "noms de sous-modules absents de l'import de Ressac.jl" forgotten
            @test isempty(forgotten)
        end
        @testset "FF-SYNTHDSL — pas de nouvelle évaluation dans SynthDSL" begin
            _ratchet_set("FF-SYNTHDSL", m["synthdsl_eval_sites"], base["synthdsl_eval_sites"])
        end
        @testset "FF-PLUGIN-NOMMÉ — le cœur ne nomme pas de plugin" begin
            _ratchet_set("FF-PLUGIN-NOMMÉ", m["plugin_name_refs"], base["plugin_name_refs"])
        end
        @testset "FF-TÂCHES — pas de nouvelle tâche hors de _background!" begin
            _ratchet_set("FF-TÂCHES", m["task_spawn_sites"], base["task_spawn_sites"])
        end
        @testset "FF-APP — RessacApp ne grossit plus" begin
            _ratchet_count("FF-APP", m["app_field_count"], base["app_field_count"])
        end
        @testset "FF-MODES — pas de nouveau drapeau de mode" begin
            _ratchet_set("FF-MODES", m["app_mode_fields"], base["app_mode_fields"])
        end
        @testset "FF-TESTS-PRIVÉS — les tests n'atteignent pas plus d'internes" begin
            _ratchet_set("FF-TESTS-PRIVÉS", m["private_test_names"], base["private_test_names"])
        end
        @testset "FF-DOUBLONS — pas de nom défini dans deux couches" begin
            # Un nom sans propriétaire unique échappe à FF-COUCHES.
            _ratchet_set("FF-DOUBLONS", m["multi_layer_defs"], base["multi_layer_defs"])
        end
    end
end
