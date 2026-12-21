include(joinpath(@__DIR__, "helpers.jl"))
# Bibliothèque de patterns : ranger, retrouver, recharger sur un slot.
using Test
using Ressac
using Tachikoma
using Random

if !@isdefined(_PlMock)
    mutable struct _PlMock
        sent::Vector{Vector{UInt8}}
    end
    _PlMock() = _PlMock(Vector{UInt8}[])
    Ressac.send_osc(c::_PlMock, bytes::Vector{UInt8}) = push!(c.sent, bytes)
end

function _pl_app()
    app = Ressac.RessacApp(; scheduler = Ressac.Scheduler(_PlMock(); cps = 0.5))
    tb = Tachikoma.TestBackend(140, 40)
    frame = Tachikoma.Frame(tb.buf, Tachikoma.Rect(1, 1, 140, 40),
                            Tachikoma.GraphicsRegion[], Tachikoma.PixelSnapshot[])
    Tachikoma.view(app, frame)
    Ressac._active_editor(app).mode = :normal
    return app, tb, frame
end
_plkey(app, c::Char) = Tachikoma.update!(app, Tachikoma.KeyEvent(c))
_plkey(app, s::Symbol) = Tachikoma.update!(app, Tachikoma.KeyEvent(s))
_plex(app, cmd) = (_plkey(app, ':'); foreach(c -> _plkey(app, c), cmd); _plkey(app, :enter))
function _plscreen(app, tb, frame)
    Tachikoma.reset!(tb.buf); Tachikoma.view(app, frame)
    join((Tachikoma.row_text(tb, y) for y in 1:40), "\n")
end

@testset "bibliothèque de patterns — stockage sur disque" begin
    mktempdir() do dir
        cd(dir) do
            @test isempty(list_patterns())
            @test load_pattern("rien") === nothing
            @test delete_pattern!("rien") == false
            e = save_pattern!("jersey", "@d1 p\"bd(3,8)\" |> gain(0.9)"; tags = ["jersey", "kick"])
            @test e.name == "jersey" && e.tags == ["jersey", "kick"]
            @test isfile(e.path)
            back = load_pattern("jersey")
            @test back !== nothing
            @test back.code == "@d1 p\"bd(3,8)\" |> gain(0.9)"
            @test back.tags == ["jersey", "kick"]
            # un bloc multi-lignes garde ses lignes
            save_pattern!("longue", "@d2 p\"hh*8\"\n  |> gain(0.4)\n  |> pan(0.3)")
            @test occursin("|> pan(0.3)", load_pattern("longue").code)
            @test [x.name for x in list_patterns()] == ["jersey", "longue"]
            # le nom de fichier est assaini, le nom affiché reste entier
            save_pattern!("mon rythme/2", "@d3 p\"cp\"")
            @test load_pattern("mon rythme/2") !== nothing
            @test load_pattern("mon rythme/2").name == "mon rythme/2"
            # écrasement
            save_pattern!("jersey", "@d1 p\"bd*4\"")
            @test load_pattern("jersey").code == "@d1 p\"bd*4\""
            @test length(list_patterns()) == 3
            @test delete_pattern!("jersey") && load_pattern("jersey") === nothing
            @test_throws ArgumentError save_pattern!("", "@d1 p\"bd\"")
            @test_throws ArgumentError save_pattern!("vide", "   ")
        end
    end
end

@testset "retarget_pattern / pattern_slot" begin
    @test pattern_slot("@d3 p\"bd\"") == 3
    @test pattern_slot("  @d12 p\"bd\"") == 12
    @test pattern_slot("basse = p\"bd\"") === nothing
    @test retarget_pattern("@d1 p\"bd\" |> gain(1)", 7) == "@d7 p\"bd\" |> gain(1)"
    @test retarget_pattern("  @d1 p\"bd\"", 2) == "  @d2 p\"bd\""
    @test retarget_pattern("basse = p\"bd\"", 2) == "basse = p\"bd\""   # pas un slot : inchangé
    @test retarget_pattern("@d1 p\"bd\"\n  |> gain(1)", 4) == "@d4 p\"bd\"\n  |> gain(1)"
    @test_throws ArgumentError retarget_pattern("@d1 p\"bd\"", 0)
end

@testset ":save (:keep) / :recall / Espace P dans la TUI" begin
    mktempdir() do dir
        cd(dir) do
            app, tb, frame = _pl_app()
            old = Ressac._LIVE_SCHEDULER[]
            Ressac._LIVE_SCHEDULER[] = app.scheduler
            try
                ed = Ressac._active_editor(app)
                Tachikoma.set_text!(ed, "@d1 p\"bd(3,8)\"\n  |> gain(0.9)\n\n@d2 p\"hh*8\"")
                ed.cursor_row = 1; ed.cursor_col = 0
                _plex(app, "save jersey kick")
                e = load_pattern("jersey")
                @test e !== nothing
                @test e.code == "@d1 p\"bd(3,8)\" |> gain(0.9)"    # le bloc entier, recollé
                @test e.tags == ["kick"]
                @test occursin("rangé", app.logs[end])
                # sur un bloc @dN, :save (ou :keep) sans nom explique, ne range rien
                for verb in ("save", "keep")
                    _plex(app, verb)
                    @test occursin(":save <nom>", app.logs[end]) && occursin("@dN", app.logs[end])
                end
                @test [x.name for x in list_patterns()] == ["jersey"]
                # recharge sur un autre slot : le bloc est ajouté
                _plex(app, "recall jersey 5")
                txt = Tachikoma.text(ed)
                @test occursin("@d5 p\"bd(3,8)\"", txt) && occursin("@d1 p\"bd(3,8)\"", txt)
                @test haskey(app.scheduler.patterns, :d5)
                # recharger sur un slot déjà écrit remplace son bloc
                _plex(app, "recall jersey 2")
                txt = Tachikoma.text(ed)
                @test occursin("@d2 p\"bd(3,8)\"", txt) && !occursin("@d2 p\"hh*8\"", txt)
                @test count("bd(3,8)", txt) == 3
                _plex(app, "recall inconnu")
                @test occursin("pas de pattern", app.logs[end])

                # le sélecteur : Espace P, recherche, chargement au clavier
                save_pattern!("hats", "@d3 p\"hh*16\" |> gain(0.3)"; tags = ["hh"])
                _plkey(app, ' '); _plkey(app, 'P')
                @test Ressac.modal_kind(app) === :patterns
                scr = _plscreen(app, tb, frame)
                @test occursin("RÉSERVE", scr) && occursin("motifs", scr) && occursin("jersey", scr) && occursin("hats", scr)
                @test occursin("bd(3,8)", scr)                  # aperçu du code sélectionné
                @test length(Ressac._pattern_entries(app)) == 2
                _plkey(app, '/'); _plkey(app, 'h'); _plkey(app, 'a')
                @test Ressac._picker_query(app.pats) == "ha"
                @test [x.name for x in Ressac._pattern_entries(app)] == ["hats"]
                _plkey(app, :enter)                              # valide la recherche
                @test !app.pats.searching
                _plkey(app, '7')                                 # charge sur d7
                @test Ressac.modal_kind(app) === :none
                @test occursin("@d7 p\"hh*16\"", Tachikoma.text(ed))
                @test haskey(app.scheduler.patterns, :d7)
                # suppression depuis le sélecteur
                _plkey(app, ' '); _plkey(app, 'P')
                app.pats.list.selected = 1
                _plkey(app, 'x')
                @test length(list_patterns()) == 1
                _plkey(app, :escape)
                @test Ressac.modal_kind(app) === :none
            finally
                Ressac._LIVE_SCHEDULER[] = old
            end
        end
    end
end

@testset "variations de pattern — mutation, croisement, validité" begin
    seed = "@d1 p\"bd ~ sn bd\" |> gain(0.9)"
    @test Ressac._split_block(seed) == ("@d1 ", "p\"bd ~ sn bd\"", ["gain(0.9)"])
    @test Ressac._split_block("p\"bd\"") == ("", "p\"bd\"", String[])
    # un `|>` dans une chaîne ou des parenthèses ne coupe pas le bloc
    h, b, l = Ressac._split_block("@d1 p\"bd\" |> every(4, x -> x |> rev) |> gain(1)")
    @test l == ["every(4, x -> x |> rev)", "gain(1)"]
    @test Ressac._minino_steps("bd ~ [sn cp] bd*2") == ["bd", "~", "[sn cp]", "bd*2"]
    @test Ressac._minino_steps("<bd sn> hh") == ["<bd sn>", "hh"]
    @test Ressac._strip_mods("bd*2?") == "bd" && Ressac._strip_mods("bd(3,8)") == "bd"
    @test Ressac._rejoin_block("@d2 ", "p\"bd\"", ["rev"]) == "@d2 p\"bd\" |> rev"

    rng = Random.MersenneTwister(42)
    muts = [Ressac.mutate_pattern(seed; rng = rng) for _ in 1:30]
    @test all(m -> startswith(m, "@d1 "), muts)
    @test any(m -> m != seed, muts)
    @test all(Ressac.valid_pattern_code, muts)       # toute mutation reste jouable
    @test Ressac.crossover_patterns(seed, "@d3 p\"hh*8\" |> lpf(400)") == "@d1 p\"bd ~ sn bd\" |> lpf(400)"

    @test valid_pattern_code("@d1 p\"bd\" |> gain(0.5)")
    @test !valid_pattern_code("@d1 p\"bd\" |> nope(")
    @test !valid_pattern_code("")
    @test !valid_pattern_code("@d1 1 + 1")           # ce n'est pas un pattern

    vs = evolve_patterns([seed], 6; rng = Random.MersenneTwister(7))
    @test length(vs) == 6
    @test length(unique(vs)) == 6 && !(seed in vs)
    @test all(valid_pattern_code, vs)
    @test isempty(evolve_patterns(String[], 4))
end

@testset ":vary — écouter, verrouiller, relancer, garder" begin
    mktempdir() do dir
        cd(dir) do
            app, tb, frame = _pl_app()
            old = Ressac._LIVE_SCHEDULER[]
            Ressac._LIVE_SCHEDULER[] = app.scheduler
            try
                ed = Ressac._active_editor(app)
                Tachikoma.set_text!(ed, "@d1 p\"bd ~ sn bd\"\n  |> gain(0.9)")
                ed.cursor_row = 1
                app.evolve_rng = Random.MersenneTwister(3)
                _plex(app, "vary")
                @test Ressac.modal_kind(app) === :evolve
                @test app.evolve_seed == "@d1 p\"bd ~ sn bd\" |> gain(0.9)"
                @test length(app.evolve_items) == app.evolve_count
                @test all(Ressac.valid_pattern_code, app.evolve_items)
                scr = _plscreen(app, tb, frame)
                @test occursin("VARIATIONS", scr) && occursin("génération 1", scr)
                @test occursin("départ :", scr)
                # écoute sur le slot dédié, sans toucher à d1
                _plkey(app, ' ')
                @test haskey(app.scheduler.patterns, Symbol("d", Ressac._EVOLVE_SLOT))
                @test !haskey(app.scheduler.patterns, :d1)
                _plkey(app, 'x')
                @test !haskey(app.scheduler.patterns, Symbol("d", Ressac._EVOLVE_SLOT))
                # verrouillage puis relance : les verrouillées restent en tête
                app.evolve_list.selected = 2
                kept = app.evolve_items[2]
                _plkey(app, 'l')
                @test app.evolve_locked == [kept]
                _plkey(app, 'r')
                @test app.evolve_gen == 2
                @test app.evolve_items[1] == kept
                @test length(app.evolve_items) == app.evolve_count
                app.evolve_list.selected = 1
                _plkey(app, 'l'); @test isempty(app.evolve_locked)   # relâche
                _plkey(app, 'l'); @test app.evolve_locked == [kept]  # reverrouille
                # ranger dans la bibliothèque
                _plkey(app, 's')
                @test length(list_patterns()) == 1
                @test occursin("rangée", app.logs[end])
                # Entrée remplace le bloc de départ et évalue
                app.evolve_list.selected = 3
                chosen = app.evolve_items[3]
                _plkey(app, :enter)
                @test Ressac.modal_kind(app) === :none
                txt = Tachikoma.text(ed)
                @test occursin(replace(chosen, "@d1 " => ""), txt)
                @test count("@d1", txt) == 1
                @test haskey(app.scheduler.patterns, :d1)
                # sans bloc @dN sous le curseur, :vary explique
                Tachikoma.set_text!(ed, "basse = p\"bd\"")
                ed.cursor_row = 1
                _plex(app, "vary")
                @test Ressac.modal_kind(app) === :none && occursin("pose le curseur", app.logs[end])
            finally
                Ressac._LIVE_SCHEDULER[] = old
            end
        end
    end
end

@testset "palette — tout retrouver au même endroit (Ctrl-p)" begin
    mktempdir() do dir
        cd(dir) do
            app, tb, frame = _pl_app()
            Ressac.register_sample!(Ressac.SampleEntry(:plkick, "test", "", String[], Dict{String,Any}()))
            save_pattern!("plmotif", "@d2 p\"hh*8\"")
            old = Ressac._LIVE_SCHEDULER[]
            Ressac._LIVE_SCHEDULER[] = app.scheduler
            try
                ed = Ressac._active_editor(app)
                Tachikoma.update!(app, Tachikoma.KeyEvent(:ctrl, 'p'))
                @test Ressac.modal_kind(app) === :palette
                items = Ressac._palette_items(app)
                kinds = unique(i.kind for i in items)
                @test :cmd in kinds && :sound in kinds && :func in kinds && :pattern in kinds
                @test any(i -> i.label == ":hush", items)
                @test any(i -> i.label == "plkick" && i.kind === :sound, items)
                @test any(i -> i.label == "plmotif" && i.kind === :pattern, items)
                # taper filtre, le plus court d'abord
                for c in "plkick"; _plkey(app, c); end
                @test Ressac._picker_query(app.palette) == "plkick"
                f = Ressac._palette_items(app)
                @test !isempty(f) && f[1].label == "plkick"
                scr = _plscreen(app, tb, frame)
                @test occursin("PALETTE", scr) && occursin("plkick", scr)
                # Entrée insère le son au curseur
                Tachikoma.set_text!(ed, "@d1 p\"\"")
                ed.cursor_row = 1; ed.cursor_col = 6
                _plkey(app, :enter)
                @test Ressac.modal_kind(app) === :none
                @test Tachikoma.text(ed) == "@d1 p\"plkick\""
                # une commande de la palette s'exécute
                Tachikoma.update!(app, Tachikoma.KeyEvent(:ctrl, 'p'))
                for c in "hush"; _plkey(app, c); end
                @test Ressac._palette_items(app)[1].label == ":hush"
                _plkey(app, :enter)
                @test Ressac.modal_kind(app) === :none
                # retour arrière et Échap
                Tachikoma.update!(app, Tachikoma.KeyEvent(:ctrl, 'p'))
                _plkey(app, 'z'); _plkey(app, :backspace)
                @test isempty(Ressac._picker_query(app.palette))
                _plkey(app, :escape)
                @test Ressac.modal_kind(app) === :none
            finally
                Ressac._LIVE_SCHEDULER[] = old
                delete!(Ressac._SAMPLE_REGISTRY, :plkick)
            end
        end
    end
end

@testset "Espace a — chaîne d'effets type" begin
    app, tb, frame = _pl_app()
    ed = Ressac._active_editor(app)
    Tachikoma.set_text!(ed, "@d1 p\"bd\"")
    ed.cursor_row = 1; ed.cursor_col = 0
    _plkey(app, ' '); _plkey(app, 'a')
    @test Tachikoma.text(ed) == "@d1 p\"bd\" |> gain() |> lpf() |> room()"
    @test Ressac.placeholders(app) !== nothing && length(Ressac.placeholders(app).cols) == 3
end
