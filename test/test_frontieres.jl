include(joinpath(@__DIR__, "helpers.jl"))
using Sockets
# Les tests de frontière (docs/journal/20261218_plan_architecture.md, A1).
#
# Ils décrivent ce que Ressac fait vu du dehors : du texte du joueur aux
# messages OSC, d'un plugin aux registres, des touches à l'écran. Ils ne
# passent que par l'API publique (noms exportés, `step_to!`,
# `decode_packet`) et par les helpers de test : aucun nom privé de Ressac
# (FF-TESTS-PRIVÉS le vérifie). C'est ce
# qui doit leur permettre de survivre aux refontes A2 à A10, qui déplacent
# l'intérieur.
#
# Le golden de « texte → OSC » se régénère avec :
#
#     RESSAC_GOLDEN_UPDATE=1 julia --project=. test/test_frontieres.jl
#
# puis on relit le diff de test/golden/texte_osc.txt avant de committer.

const _FR_FIXTURES = joinpath(@__DIR__, "fixtures", "plugins")
const _FR_GOLDEN = joinpath(@__DIR__, "golden", "texte_osc.txt")

# Un message lisible et stable : adresse puis arguments, les flottants
# arrondis (Float32 sur le fil).
_fr_arg(x::AbstractFloat) = string(round(Float64(x); digits = 4))
_fr_arg(x) = string(x)
_fr_line(m::OSCMessage) = join([m.address; _fr_arg.(m.args)], " ")

# Tous les messages qu'un puits a reçus, bundles ouverts.
_fr_messages(mock) = reduce(vcat, decode_packet.(mock.sent); init = OSCMessage[])

# Les arguments d'un message en dictionnaire clé → valeur (paires).
function _fr_kv(m::OSCMessage)
    d = Dict{String,Any}()
    for i in 1:2:length(m.args)-1
        d[string(m.args[i])] = m.args[i+1]
    end
    return d
end

# Le joueur évalue son texte dans son module, `Ressac.Session` (A9).
_fr_eval(code::AbstractString) = include_string(player_module(), code)

# Avance un scheduler jusqu'à la fin du cycle `n` (fenêtre de lookahead
# comprise) : tous les événements des cycles [0, n) partent.
_fr_to_cycle!(s::Scheduler, n::Real) = step_to!(s, n / s.cps - s.lookahead)

# Un plugin jetable : `files` est un dictionnaire chemin relatif → contenu.
function _fr_plugin(root, name, toml::AbstractString; files = Dict{String,String}())
    dir = mkpath(joinpath(root, name))
    write(joinpath(dir, "plugin.toml"),
          "name = \"$name\"\nversion = \"0.1.0\"\ndescription = \"test de frontière\"\n\n" * toml)
    for (rel, content) in files
        path = joinpath(dir, rel)
        mkpath(dirname(path))
        write(path, content)
    end
    return dir
end

_fr_manifest(name, roots...) = only(filter(m -> m.name == name, discover_plugins(collect(roots))))

# Ce que les registres contiennent, lu par les fonctions publiques.
function _fr_registries()
    (samples     = [(e.name, e.plugin) for e in list_samples()],
     instruments = [(e.name, e.plugin, e.params) for e in list_instruments()],
     synths      = [(e.name, e.plugin, Ressac.synth_alias_for(e.name)) for e in list_synths()],
     scales      = sort!(collect(list_scales())))
end

@testset "frontières (A1)" begin

    # ── 1. Texte → OSC ─────────────────────────────────────────────────
    @testset "1 — texte du joueur → messages OSC (golden)" begin
        corpus = [
            "@d1 p\"bd sn\"",
            "@d2 p\"bd*2 [~ sn] hh:3\" |> gain(0.8)",
            "@d3 p\"bd(3,8)\"",
            "@d4 every(2, fast(2), p\"hh cp\")",
            "@d5 n(p\"0 3 7\") |> s(p\"superpiano\")",
            "@d6 note(p\"c e g\") |> s(p\"supersaw\") |> lpf(800)",
            # Le hasard : ces lignes ne dépendent pas de la version de Julia
            # (test 1b).
            "@d7 p\"hh*8?\"",
            "@d8 p\"[bd|sn|hh]*4\"",
            "@d9 p\"hh*4\" |> pan(rand_pat())",
            "@d10 shuffle(4, p\"bd sn hh cp\")",
            "@d11 p\"bd*4\" |> degradeBy(0.5) |> pan(perlin())",
        ]
        lines = String[]
        for code in corpus
            _with_test_scheduler() do mock, sched
                _fr_eval(code)
                _fr_to_cycle!(sched, 2)
                push!(lines, "# " * code)
                append!(lines, _fr_line.(_fr_messages(mock)))
            end
        end
        got = join(lines, "\n") * "\n"
        if get(ENV, "RESSAC_GOLDEN_UPDATE", "") == "1"
            mkpath(dirname(_FR_GOLDEN))
            write(_FR_GOLDEN, got)
            @info "golden régénéré" _FR_GOLDEN
        end
        want = read(_FR_GOLDEN, String)
        got == want || @error "texte → OSC : la sortie a changé ; si c'est voulu, RESSAC_GOLDEN_UPDATE=1 puis relire le diff" got
        @test got == want
    end

    # ── 1b. Le hasard ne dépend pas de la version de Julia ─────────────
    # Les tirages (`rand`, `perlin`, `?`, `|`, `shuffle`…) passent par une
    # empreinte maison, pas par `Base.hash`, dont les valeurs ont changé avec
    # Julia 1.13 (NEWS 1.13 : « The `hash` algorithm and its values have
    # changed »). Ces valeurs sont donc les mêmes sur toute version : si
    # l'une bouge, le son d'une session enregistrée a changé.
    @testset "1b — le hasard est le même sur toute version de Julia" begin
        vals(p, s, e) = [ev.value for ev in sort(p(s, e); by = ev -> ev.start)]
        starts(p, s, e) = [ev.start for ev in sort(p(s, e); by = ev -> ev.start)]
        @test vals(rand_pat() |> segment(4), 0//1, 1//1) ==
              [0.26241122984226595, 0.7842407519246448, 0.11726275529176422, 0.8842593926192915]
        @test vals(uniform() |> segment(4), 0//1, 1//1) ==
              [0.6700183843811343, 0.7080729420484296, 0.6602738469830671, 0.16299907290833882]
        # perlin et walk passent par `cos` et des sommes : à l'arrondi près.
        @test vals(perlin() |> segment(4), 0//1, 1//1) ≈
              [0.16390916689348795, 0.3880084608076573, 0.7049327215793099, 0.9290320154934792] rtol = 1e-12
        @test [only(walk(0.1)(c//1, (c + 1)//1)).value for c in 0:3] ≈
              [0.575023075023023, 0.5888439328978369, 0.6516008866780536, 0.7101769830005449] rtol = 1e-12
        @test [only(choose([:a, :b, :c])(c//1, (c + 1)//1)).value for c in 0:7] ==
              [:a, :a, :c, :b, :a, :a, :c, :c]
        @test starts(degradeBy(0.5, p"hh*8"), 0//1, 1//1) == [1//8, 1//4, 3//8, 5//8, 3//4]
        # `?` : chaque coup tire pour soi, et deux `?` ne tombent pas ensemble.
        @test starts(p"hh*8?", 0//1, 1//1) == [0//1, 1//4, 1//2, 5//8, 3//4]
        @test vals(p"[a|b|c]*4", 0//1, 2//1) == [:a, :a, :a, :b, :b, :c, :c, :c]
        @test vals(shuffle(4, p"a b c d"), 0//1, 2//1) == [:d, :a, :c, :b, :c, :b, :a, :d]
    end

    # ── 2. Instrument → OSC ────────────────────────────────────────────
    @testset "2 — un instrument part avec ses paramètres, `s` en premier" begin
        with_clean_registries() do
            root = mktempdir()
            _fr_plugin(root, "frontiere-inst", """
                [instruments.frontiere_kick]
                s     = "bd"
                n     = 3
                gain  = 1.2
                lpf   = 200
                tags  = ["heavy"]
                description = "un kick de test"
                """)
            load_plugin(_fr_manifest("frontiere-inst", root))
            _with_test_scheduler() do mock, sched
                _fr_eval("@d1 p\"frontiere_kick\"")
                _fr_to_cycle!(sched, 1)
                msgs = _fr_messages(mock)
                @test length(msgs) == 1
                m = only(msgs)
                @test m.address == "/dirt/play"
                @test m.args[1:2] == ["s", "bd"]
                # `s` d'abord, puis les paramètres ; les métadonnées (tags,
                # description) ne partent pas. L'ordre des autres clés n'est
                # PAS celui du fichier : le TOML est lu dans un `Dict`.
                # SuperDirt lit les clés par leur nom, donc rien ne l'exige.
                keys_sent = string.(m.args[1:2:end])
                @test keys_sent[1] == "s"
                @test ["s", "n", "gain", "lpf"] ⊆ keys_sent
                kv = _fr_kv(m)
                @test kv["n"] == 3 && kv["gain"] ≈ 1.2 && kv["lpf"] == 200
                @test !haskey(kv, "tags") && !haskey(kv, "description")
            end
        end
    end

    # ── 3. Alias → OSC ─────────────────────────────────────────────────
    @testset "3 — un alias de synth part sous le vrai nom du SynthDef" begin
        with_clean_registries() do
            register_synth!(SynthEntry(:frontiere_sc1, "user-synths", Dict{String,Any}()))
            @test Ressac.register_synth_alias!(:frontiere, :frontiere_sc1)
            _with_test_scheduler() do mock, sched
                _fr_eval("@d1 p\"frontiere\"")
                _fr_to_cycle!(sched, 1)
                m = only(_fr_messages(mock))
                @test m.address == "/ressac/play"
                @test m.args[1] == "frontiere_sc1"
                @test !any(==("frontiere"), m.args)
            end
        end
    end

    # ── 4. Plugin → registres ──────────────────────────────────────────
    @testset "4 — un plugin chargé remplit les registres" begin
        with_clean_registries() do
            root = mktempdir()
            _fr_plugin(root, "frontiere-sons", "[samples]\nroots = [\"./samples\"]\n";
                       files = Dict("samples/frkick/a.wav" => "", "samples/frkick/b.wav" => ""))
            _with_test_scheduler() do mock, sched       # [samples] parle à une session
                for (name, dir) in (("withinst", _FR_FIXTURES), ("withscales", _FR_FIXTURES),
                                    ("withdocs", _FR_FIXTURES), ("frontiere-sons", root))
                    load_plugin(_fr_manifest(name, dir))
                end
            end
            @test instrument_info(:kicklourd) !== nothing
            @test instrument_info(:kicklourd).plugin == "withinst"
            @test any(e -> e.name === :bassline && e.plugin == "withinst", list_synths())
            @test :maqam_rast_test in list_scales()
            @test lookup_scale("bp_eq_test") !== nothing
            @test sample_info(:frkick) !== nothing
            @test sample_info(:frkick).plugin == "frontiere-sons"
            @test Ressac.lookup_doc("sample_doc") !== nothing
        end
    end

    # ── 5. Rechargement idempotent (FF-RELOAD) ─────────────────────────
    @testset "5 — FF-RELOAD : charger deux fois donne le même état" begin
        with_clean_registries() do
            ms = [_fr_manifest(n, _FR_FIXTURES) for n in ("withinst", "withscales", "chaos-fixture")]
            foreach(load_plugin, ms)
            before = _fr_registries()
            chaos_before = Ressac.Session.Chaos
            # Le second chargement ne dit rien d'inquiétant…
            @test_logs min_level = Base.CoreLogging.Warn foreach(load_plugin, ms)
            # … et ne change rien de ce qu'on peut observer.
            @test _fr_registries() == before
            # L'alias `chaos` suit le module rechargé (`const` redéfinie,
            # permise depuis Julia 1.12).
            @test Core.eval(Ressac.Session, :(chaos === Chaos))
            @test nameof(Ressac.Session.Chaos) === nameof(chaos_before)
        end
    end

    @testset "5b — FF-RELOAD : restart_live! relit les mêmes plugins" begin
        with_clean_registries() do
            # Des plugins du dépôt, dont chaos et reservoir (code [julia]) et
            # user-synths (synths .scd et .jl). Pas sc-discoverer, qui
            # attendrait SuperCollider deux minutes à chaque chargement. La
            # suite tourne dans un répertoire de projet vide : le chemin des
            # plugins passe par RESSAC_PLUGIN_PATH.
            root = mktempdir()
            for n in ("core", "chaos", "reservoir", "starter-instruments", "superdirt-synths", "user-synths")
                symlink(joinpath(_REPO_PLUGINS, n), joinpath(root, n))
            end
            withenv("RESSAC_PLUGIN_PATH" => root) do
                try
                    start_live!(; client = MockOSCClient(), plugins = false)
                    restart_live!(; client = MockOSCClient(), plugins = true)
                    before = _fr_registries()
                    @test !isempty(before.instruments) && !isempty(before.synths)
                    restart_live!(; client = MockOSCClient(), plugins = true)
                    @test _fr_registries() == before
                    @test Core.eval(Ressac.Session, :(chaos === Chaos))
                    @test Core.eval(Ressac.Session, :(reservoir === Reservoir))
                    # Le nom nu reste un nom : avant A8, le second chargement
                    # laissait chez le joueur deux `using .Reservoir` qui exportent
                    # `adex`, et le nom devenait ambigu (UndefVarError).
                    @test Core.eval(Ressac.Session, :(adex isa Function))
                    @test Core.eval(Ressac.Session, :(adex === reservoir.adex))
                    # Chaque chargement donne un module neuf ; les noms du
                    # joueur suivent le dernier.
                    @test Core.eval(Ressac.Session, :(Reservoir)) === Base.invokelatest(getglobal, plugin_module("reservoir"), :Reservoir)
                finally
                    stop_live!()
                end
            end
        end
    end

    @testset "5c — un `using Ressac` neuf part de registres vides" begin
        # La charge de précompilation crée des sons ; elle ne doit pas les
        # laisser dans l'image (avant le 2026-12-18, `kick`, `pluck` et
        # `warm_synth` y restaient, en « user-dsl »).
        # Le module du joueur arrive vide lui aussi (A9) : la charge de
        # précompilation n'y évalue rien.
        code = "using Ressac; print(length(list_synths()), \" \", length(list_instruments()), \" \", length(list_samples()), \" \", " *
               "count(n -> !startswith(string(n), '#') && n ∉ (:Session, :eval, :include), names(Ressac.Session; all = true)))"
        # Le sous-processus reprend le chemin de chargement du parent : sous
        # Pkg.test, c'est l'environnement de test, où Ressac est installé.
        cmd = addenv(`$(Base.julia_cmd()) --startup-file=no -e $code`,
                     "JULIA_LOAD_PATH" => join(Base.load_path(), Sys.iswindows() ? ';' : ':'))
        @test readchomp(cmd) == "0 0 0 0"
    end

    # ── 6. Isolation des plugins [julia] (A8) ──────────────────────────
    @testset "6 — deux plugins [julia] ne s'écrasent pas" begin
        with_clean_registries() do
            root = mktempdir()
            for (n, v) in (("frontiere-a", "a"), ("frontiere-b", "b"))
                _fr_plugin(root, n, "[julia]\nfiles = [\"./code.jl\"]\n";
                           files = Dict("code.jl" => "frontiere_qui() = \"$v\"\n_frontiere_privee = 1\n"))
            end
            load_plugin(_fr_manifest("frontiere-a", root))
            # Les deux montrent `frontiere_qui` au joueur : le second l'emporte, et le dit.
            @test_logs (:warn, r"remplace celui du plugin 'frontiere-a'") load_plugin(_fr_manifest("frontiere-b", root))
            ma, mb = plugin_module("frontiere-a"), plugin_module("frontiere-b")
            @test ma isa Module && mb isa Module && ma !== mb
            # Le code de chaque plugin vit dans son module : b n'a pas remplacé a.
            @test Base.invokelatest(Base.invokelatest(getglobal, ma, :frontiere_qui)) == "a"
            @test Base.invokelatest(Base.invokelatest(getglobal, mb, :frontiere_qui)) == "b"
            # Ce qu'un plugin montre au joueur : ses noms publics, pas ses `_`.
            @test plugin_exports(ma) == [:frontiere_qui]
            # Recharger donne un module neuf, sans rien dire, et le joueur suit.
            @test_logs min_level = Base.CoreLogging.Warn load_plugin(_fr_manifest("frontiere-b", root))
            @test plugin_module("frontiere-b") !== mb
            @test Base.invokelatest(Core.eval, Ressac.Session, :(frontiere_qui())) == "b"
        end
    end

    # ── 7. Touches → état visible ──────────────────────────────────────
    @testset "7 — taper un pattern et l'évaluer le fait jouer et le montre" begin
        _with_live_app() do app, frame
            _set_buffer!(app, "")
            _key!(app, 'i')
            _type!(app, "@d1 p\"bd sn\"")
            _key!(app, :escape)
            _key!(app, 'e')
            @test Ressac.pattern_get(app.scheduler, :d1) !== nothing
            _fr_to_cycle!(app.scheduler, 1)
            sounds = [_fr_kv(m)["s"] for m in _fr_messages(app.scheduler.osc) if m.address == "/dirt/play"]
            @test sounds == ["bd", "sn"]
            tb = Tachikoma.TestBackend(120, 40)
            f = Tachikoma.Frame(tb.buf, Tachikoma.Rect(1, 1, 120, 40),
                                Tachikoma.GraphicsRegion[], Tachikoma.PixelSnapshot[])
            _frame!(app, f)
            screen = join((Tachikoma.row_text(tb, y) for y in 1:40), "\n")
            @test occursin("@d1 p\"bd sn\"", screen)
        end
    end

    # ── 8. Cascade ─────────────────────────────────────────────────────
    @testset "8 — changer une valeur réévalue le slot qui la lit" begin
        _with_live_app() do app, frame
            _set_buffer!(app, "frontiere_g = 0.5\n@d1 p\"bd\" |> gain(frontiere_g)")
            _key!(app, 'E')                                  # tout le texte
            first_p = Ressac.pattern_get(app.scheduler, :d1)
            @test first_p !== nothing
            _set_buffer!(app, "frontiere_g = 0.25\n@d1 p\"bd\" |> gain(frontiere_g)")
            _key!(app, 'e')                                  # la ligne 1 seulement
            @test Ressac.pattern_get(app.scheduler, :d1) !== first_p
            _fr_to_cycle!(app.scheduler, 1)
            gains = [_fr_kv(m)["gain"] for m in _fr_messages(app.scheduler.osc) if m.address == "/dirt/play"]
            @test !isempty(gains) && all(g -> g ≈ 0.25, gains)
            # Le nom du joueur vit dans son module, pas dans Main (R10, A9).
            @test Base.invokelatest(getglobal, player_module(), :frontiere_g) == 0.25
            @test !isdefined(Main, :frontiere_g)
        end
    end

    # ── 9. Erreur du joueur (FF-SANDBOX) ───────────────────────────────
    @testset "9 — FF-SANDBOX : un slot qui lève ne prive pas les autres" begin
        _with_test_scheduler() do mock, sched
            set_pattern!(sched, :d1, p"bd*4")
            set_pattern!(sched, :d2, Pattern{Symbol}((s, e) -> error("boum")))
            # quatre cycles, fenêtre par fenêtre comme la boucle live
            for k in 1:16
                _fr_to_cycle!(sched, k / 4)
            end
            msgs = _fr_messages(mock)
            @test count(m -> get(_fr_kv(m), "s", nothing) == "bd", msgs) == 16
            @test Ressac.pattern_get(sched, :d2) === nothing   # coupé, une fois
            @test Ressac.pattern_get(sched, :d1) !== nothing
        end
    end

    # ── 10. Le scheduler seul (A2) ─────────────────────────────────────
    # Sans registre, sans drone, sans écran : le routeur et les observateurs
    # sont des valeurs qu'on lui passe (docs/architecture.md, R1).
    @testset "10 — le scheduler joue avec le routeur et les observateurs qu'on lui donne" begin
        hooks = Ressac.SchedulerHooks()
        Ressac.set_scheduler_route!((ev; cps = nothing) -> OSCMessage("/frontiere", Any[String(ev.value)]); hooks)
        tirs = Tuple{Symbol,String}[]
        relaches = Any[]
        Ressac.on_scheduler_fire!(:test, (slot, ev, msg) -> push!(tirs, (slot, msg.args[1])); hooks)
        Ressac.on_scheduler_fire!(:test, (slot, ev, msg) -> push!(tirs, (slot, uppercase(msg.args[1]))); hooks)  # remplace
        Ressac.on_slot_release!(:test, slot -> push!(relaches, slot); hooks)
        mock = MockOSCClient()
        s = Scheduler(mock; cps = 1.0, hooks)
        set_pattern!(s, :d1, p"a b")
        step_to!(s, 1 - s.lookahead)
        @test [m.address for m in _fr_messages(mock)] == ["/frontiere", "/frontiere"]
        @test tirs == [(:d1, "A"), (:d1, "B")]
        unset_pattern!(s, :d1); hush!(s)
        @test relaches == Any[:d1, :d1, nothing]          # set, unset, hush
        # Le scheduler par défaut garde le routeur de Ressac.
        @test Scheduler(MockOSCClient()).hooks === Ressac.DEFAULT_SCHEDULER_HOOKS
    end

    @testset "10b — secs et slot(n) lisent la session qui interroge" begin
        hooks = Ressac.SchedulerHooks()
        vus = Any[]
        Ressac.set_scheduler_route!((ev; cps = nothing) -> (push!(vus, ev.value); OSCMessage("/x", Any[])); hooks)
        s = Scheduler(MockOSCClient(); cps = 2.0, hooks)     # pas la session live
        set_pattern!(s, :d1, secs(p"1"))
        set_pattern!(s, :d2, slot(1))
        step_to!(s, 0.5 - s.lookahead)                       # un cycle à 2 cps
        @test 2.0 in vus                                     # 1 s = 2 cycles à 2 cps
        @test count(==(2.0), vus) == 2                       # d1, et d2 qui le rejoue
    end

    # ── 11. Les fils de la session (A3) ────────────────────────────────
    # L'écoute OSC du scope appartient à la session : `stop_live!` l'arrête
    # et rend son port, au lieu de la laisser tourner après le live.
    @testset "11 — stop_live! ferme l'écoute OSC et libère son port" begin
        prise(port) = (s = UDPSocket(); ok = bind(s, ip"127.0.0.1", port); close(s); !ok)
        libre = something(findfirst(p -> !prise(p), 47000:47999), 1) + 46999
        ancien = Ressac._SCOPE_LISTEN_PORT[]
        Ressac._SCOPE_LISTEN_PORT[] = libre
        try
            _with_live_app() do app, frame
                _exec_ex_command!(app, "scope wave")
                @test Ressac.scope_type() === :wave
                @test Ressac._SCOPE_LISTENER_SOCKET[] !== nothing
                @test prise(libre)                           # l'écoute tient le port
                Ressac.stop_live!()
                @test Ressac.live_scheduler() === nothing
                @test Ressac._SCOPE_LISTENER_SOCKET[] === nothing
                @test !prise(libre)                          # rendu
            end
        finally
            Ressac._SCOPE_LISTENER_SOCKET[] === nothing ||       # le test a cassé avant stop_live!
                _with_live_app((app, frame) -> Ressac.stop_live!())
            Ressac._SCOPE_LISTEN_PORT[] = ancien
            Ressac.scope_type!(:off)
        end
    end

    # ── 12. Le DSL de synthèse sans paramètres cachés (A4) ─────────────
    # `play_synth` envoie où on le lui dit, sans session live, et inscrit
    # le son par le crochet de la couche plugin ; le contexte posé autour
    # d'un texte évalué se défait seul, même sur une erreur.
    @testset "12 — un son compilé va où on le dit, et le contexte se défait" begin
        D = Ressac.SynthDSL
        @test Ressac.live_scheduler() === nothing
        mock = MockOSCClient()
        try
            D.play_synth(:fr12, D.saw(:freq); params = (freq = 110,),
                         out = Ressac.SynthOutput(mode = :install, osc = mock))
            @test [m.address for m in _fr_messages(mock)] == ["/dirt/evalSC", "/dirt/evalSC"]
            @test Ressac.synth_info(:fr12).metadata["params"]["freq"] == 110
            empty!(mock.sent)
            Ressac.with_synth_output(Ressac.SynthOutput(osc = mock, audition = Any["freq", 220.0f0])) do
                Core.eval(D, Meta.parse("@synth :fr12 sin_osc(:freq)"))
            end
            m = only(_fr_messages(mock))
            @test m.address == "/ressac/evalAndPlay" && m.args[1] == "fr12" && m.args[3:4] == Any["freq", 220.0f0]
            # Sortie par défaut, hors contexte : sans session live, rien ne part.
            @test Ressac.synth_output().mode === :play && isempty(Ressac.synth_output().audition)
            empty!(mock.sent)
            D.play_synth(:fr12, D.saw(:freq))
            @test isempty(mock.sent)
            cap = Any[]
            @test_throws ErrorException Ressac.with_synth_output(Ressac.SynthOutput(mode = :capture, capture = cap)) do
                D.play_synth(:fr12, D.saw(:freq)); error("boum")
            end
            @test length(cap) == 1 && Ressac.synth_output().mode === :play
            # Portée dynamique : une tâche lancée dans le bloc voit la sortie,
            # une tâche lancée avant, ailleurs, garde la sortie par défaut.
            empty!(mock.sent)
            Ressac.with_synth_output(Ressac.SynthOutput(mode = :install, osc = mock)) do
                wait(Threads.@spawn D.play_synth(:fr12, D.saw(:freq)))
            end
            @test [m.address for m in _fr_messages(mock)] == ["/dirt/evalSC", "/dirt/evalSC"]
            t_ailleurs = Threads.@spawn (sleep(0.05); Ressac.synth_output().mode)
            @test Ressac.with_synth_output(() -> fetch(t_ailleurs),
                                           Ressac.SynthOutput(mode = :install)) === :play
        finally
            delete!(Ressac._SYNTH_REGISTRY, :fr12)
        end
    end
end
