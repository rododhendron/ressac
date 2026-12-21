include(joinpath(@__DIR__, "helpers.jl"))
# Drones : variante à porte du DSL, registre + OSC, D / T dans l'éditeur,
# réglettes sous le bloc et mode MODUL (gm), liens, boutons MIDI, hush / panic.
using Test
using Ressac
using Tachikoma

# Ce que fait le scheduler à l'envoi d'un message : il prévient ses
# observateurs, dont le miroir des drones (branché par plugin_routing.jl).
_drmirror!(slot, msg) = foreach(((_, f),) -> f(slot, nothing, msg), Ressac.DEFAULT_SCHEDULER_HOOKS.on_fire)

if !@isdefined(_DRMock)
    mutable struct _DRMock
        sent::Vector{Vector{UInt8}}
    end
    _DRMock() = _DRMock(Vector{UInt8}[])
    Ressac.send_osc(c::_DRMock, bytes::Vector{UInt8}) = push!(c.sent, bytes)
end

function _dr_app()
    mock = _DRMock()
    sched = Ressac.Scheduler(mock; cps = 0.5)
    app = Ressac.RessacApp(; scheduler = sched)
    tb = Tachikoma.TestBackend(140, 40)
    frame = Tachikoma.Frame(tb.buf, Tachikoma.Rect(1, 1, 140, 40),
                            Tachikoma.GraphicsRegion[], Tachikoma.PixelSnapshot[])
    Tachikoma.view(app, frame)
    ws = Ressac.current_workspace(app.workspaces)
    for leaf in Ressac._all_leaves(ws.tree)
        if any(t -> t isa Ressac.EditorPane, leaf.tabs)
            ws.tree = leaf; ws.focused_pane = leaf.id; break
        end
    end
    app.mode = Ressac.NormalMode()
    Ressac._active_editor(app).mode = :normal
    return app, tb, frame, mock
end
_drkey(app, c::Char) = Tachikoma.update!(app, Tachikoma.KeyEvent(c))
_drkey(app, s::Symbol) = Tachikoma.update!(app, Tachikoma.KeyEvent(s))
function _drscreen(app, tb, frame)
    Tachikoma.reset!(tb.buf); Tachikoma.view(app, frame)
    join((Tachikoma.row_text(tb, y) for y in 1:40), "\n")
end
_drmsgs(mock) = [Ressac.decode_message(b) for b in mock.sent]
_drlast(mock, addr) = (ms = filter(m -> m.address == addr, _drmsgs(mock)); isempty(ms) ? nothing : ms[end])
_drpairs(m, from) = Dict(Symbol(m.args[i]) => m.args[i + 1] for i in from:2:length(m.args) - 1)
# Focalise la (première) pane synth — `_find_pane(EditorPane)` rendrait PATTERNS.
# Le clavier revient dans le texte (le curseur y est resté, dans le son).
function _dr_focus_synth!(app)
    Ressac._focus_patterns!(app)
    Ressac._active_editor(app).mode = :normal
end

const _DR_SRC = "@synth :dronetest (freq=220, cutoff=800, sustain=0.5) saw(:freq) |> rlpf(:cutoff, 0.3)"

@testset "drone — variante à porte du DSL" begin
    sig = Ressac.SynthDSL.saw(:freq) |> s -> Ressac.SynthDSL.rlpf(s, :cutoff, 0.3)
    src = Ressac.SynthDSL.build_drone_synth(:zz, sig; params = (freq = 110, cutoff = 800))
    @test occursin("SynthDef(\\zz_drone", src)
    @test occursin("EnvGen.kr(Env.asr(0.01, 1, release), gate, doneAction: 2)", src)
    @test occursin("gate = 1", src) && occursin("release = 0.1", src)
    @test !occursin("Env.linen", src)
    # une enveloppe de note écrite à la main est retirée : un drone tient le son,
    # c'est la porte qui l'ouvre et le ferme
    sig2 = Ressac.SynthDSL.env_perc(sig, 0.01, 0.3)
    src2 = Ressac.SynthDSL.build_drone_synth(:zz, sig2; params = (freq = 110,))
    @test count("doneAction: 2", src2) == 1 && !occursin("Env.perc", src2)
    # un release déclaré par le synth est gardé tel quel
    src3 = Ressac.SynthDSL.build_drone_synth(:zz, sig; params = (freq = 110, release = 2.0))
    @test occursin("release = 2.0", src3) && count("release = ", src3) == 1
    @test Ressac.SynthDSL.drone_def_name(:acid) === :acid_drone

    names, defs = Ressac.drone_params((freq = 220, sustain = 0.5, gain = 0.5, cutoff = 800, gate = 1))
    @test names == [:freq, :sustain, :gain, :cutoff, :release]
    @test defs[:release] == 0.1 && defs[:cutoff] == 800.0
    names2, _ = Ressac.drone_params((freq = 220, release = 1.5))
    @test names2 == [:freq, :release]

    # pas de modulation : log pour les fréquences, linéaire sinon
    @test Ressac.drone_step(440.0, 220.0, 24) ≈ 880.0
    @test Ressac.drone_step(440.0, 220.0, -24) ≈ 220.0
    @test Ressac.drone_step(0.5, 0.5, 1) ≈ 0.5 + 0.05
    @test Ressac.drone_step(0.0, 0.0, -1) ≈ -0.05
    @test Ressac.drone_step(440.0, 220.0, 1; pas = 5) ≈ 880.0 && Ressac.drone_step(0.5, 0.5, 2; pas = 1) ≈ 0.502
end

@testset "drone — registre et messages OSC" begin
    mock = _DRMock()
    sched = Ressac.Scheduler(mock; cps = 0.5)
    old = Ressac._LIVE_SCHEDULER[]
    Ressac._LIVE_SCHEDULER[] = sched
    empty!(Ressac._DRONES)
    try
        names = [:freq, :release]; defs = Dict(:freq => 220.0, :release => 0.1)
        d = Ressac.drone_start!(:zz, :zz, :zz_drone, "SynthDef(\\zz_drone…", names, defs)
        m = _drlast(mock, "/ressac/drone/start")
        @test m.args[1:3] == ["zz", "zz_drone", "SynthDef(\\zz_drone…"]
        @test _drpairs(m, 4) == Dict(:freq => 220.0f0, :release => 0.1f0)
        @test Ressac.drone_running(:zz) && Ressac.drone_get(:zz) === d

        Ressac.drone_set!(d, :freq, 330)
        m = _drlast(mock, "/ressac/drone/set")
        @test m.args == Any["zz", "zz_drone", "freq", 330.0f0]
        @test d.values[:freq] == 330.0

        # redémarrage sous le même id : les valeurs passées sont gardées, le registre n'a qu'une entrée
        d2 = Ressac.drone_start!(:zz, :zz, :zz_drone, "", names, defs; values = d.values)
        @test length(Ressac.drone_list()) == 1 && d2.values[:freq] == 330.0
        m = _drlast(mock, "/ressac/drone/start")
        @test m.args[3] == "" && _drpairs(m, 4)[:freq] == 330.0f0

        @test Ressac.drone_stop!(:zz)
        @test _drlast(mock, "/ressac/drone/stop").args == Any["zz"]
        @test !Ressac.drone_running(:zz) && !Ressac.drone_stop!(:zz)

        Ressac.drone_start!(:a, :a, :a_drone, "", names, defs)
        Ressac.drone_start!(:b, :b, :b_drone, "", names, defs)
        @test Ressac.drone_stop_all!() == 2
        @test _drlast(mock, "/ressac/drone/stop").args == Any["*"]
        @test isempty(Ressac.drone_list()) && Ressac.drone_stop_all!() == 0
    finally
        Ressac._LIVE_SCHEDULER[] = old
        empty!(Ressac._DRONES)
    end
end

@testset "drone — l'installation d'un synth pose aussi son jumeau à porte" begin
    mock = _DRMock()
    sched = Ressac.Scheduler(mock; cps = 0.5)
    old = Ressac._LIVE_SCHEDULER[]
    Ressac._LIVE_SCHEDULER[] = sched
    try
        Ressac.SynthDSL.play_synth(:twin, Ressac.SynthDSL.saw(:freq); params = (freq = 110,),
                                   out = Ressac.SynthOutput(mode = :install))
        ms = filter(m -> m.address == "/dirt/evalSC", _drmsgs(mock))
        @test length(ms) == 2
        @test occursin("SynthDef(\\twin,", ms[1].args[1])
        @test occursin("SynthDef(\\twin_drone,", ms[2].args[1]) && occursin("Env.asr", ms[2].args[1])
    finally
        Ressac._LIVE_SCHEDULER[] = old
        delete!(Ressac._SYNTH_REGISTRY, :twin)
    end
end

@testset "drone — D / T dans le bloc d'un son, ses réglettes, gm" begin
    mktempdir() do dir
        mkpath(joinpath(dir, "plugins", "user-synths"))
        cd(dir) do
            app, tb, frame, mock = _dr_app()
            old = Ressac._LIVE_SCHEDULER[]
            Ressac._LIVE_SCHEDULER[] = app.scheduler
            empty!(Ressac._DRONES)
            try
                Ressac._open_sound!(app, "dronetest")
                snd = Ressac._current_sound(app)
                @test Ressac._sound_write!(snd, _DR_SRC)
                @test Ressac._focused_role(app) === :synth

                # D : rien n'est joué en one-shot, le drone démarre avec les défauts
                empty!(mock.sent)
                _drkey(app, 'D')
                @test _drlast(mock, "/ressac/evalAndPlay") === nothing
                m = _drlast(mock, "/ressac/drone/start")
                @test m !== nothing && m.args[1] == "dronetest" && m.args[2] == "dronetest_drone"
                @test occursin("SynthDef(\\dronetest_drone", m.args[3])
                kv = _drpairs(m, 4)
                @test kv[:freq] == 220.0f0 && kv[:cutoff] == 800.0f0 && kv[:release] == 0.1f0
                d = Ressac.drone_get(:dronetest)
                @test d !== nothing && d.origin === :editor && d.names == [:freq, :sustain, :gain, :cutoff, :release]
                @test occursin("drone dronetest ▶", app.logs[end])

                # ses réglettes s'ouvrent sous le bloc, le clavier est resté dans le texte, sur le son
                @test Ressac.modul_state(app) === nothing && Ressac._focused_role(app) === :synth
                scr = _drscreen(app, tb, frame)
                @test occursin(r"╰ freq\s+220\s+─+●─+", scr)
                @test occursin(r"cutoff\s+800", scr)

                # T réévalue le drone (nouveau start, pas d'evalAndPlay), sans rafale
                empty!(mock.sent)
                _drkey(app, 'T')
                @test _drlast(mock, "/ressac/evalAndPlay") === nothing
                @test _drlast(mock, "/ressac/drone/start") !== nothing
                @test occursin("réévalué", app.logs[end])
                Ressac._fire_t_with_accel!(app; held = true)
                @test count(m -> m.address == "/ressac/drone/start", _drmsgs(mock)) == 1
                d = Ressac.drone_get(:dronetest)      # nouveau nœud, nouvel objet

                # gm : j → cutoff… (freq, sustain, gain, cutoff), l module en log
                _drkey(app, 'g'); _drkey(app, 'm')
                _drkey(app, 'j'); _drkey(app, 'j'); _drkey(app, 'j')
                @test Ressac.modul_state(app).target == "dronetest.cutoff"
                empty!(mock.sent)
                _drkey(app, 'l')
                m = _drlast(mock, "/ressac/drone/set")
                @test m.args[1:3] == Any["dronetest", "dronetest_drone", "cutoff"]
                @test isapprox(m.args[4], 800 * 2^(1 / 24); rtol = 1e-5)
                @test isapprox(d.values[:cutoff], 800 * 2^(1 / 24); rtol = 1e-5)
                _drkey(app, 'L')
                @test isapprox(d.values[:cutoff], 800 * 2^(7 / 24); rtol = 1e-5)
                scr = _drscreen(app, tb, frame)
                @test occursin(r"cutoff\s+979 ", scr) && occursin("dronetest.cutoff", scr)

                # k remonte, h en linéaire sur gain
                _drkey(app, '0')
                _drkey(app, 'k')
                @test Ressac.modul_state(app).target == "dronetest.gain"
                _drkey(app, 'h')
                @test isapprox(d.values[:gain], 0.5 - 0.05)

                # T depuis le texte du son garde les réglages
                _drkey(app, :escape)
                _dr_focus_synth!(app)
                _drkey(app, 'T')
                d = Ressac.drone_get(:dronetest)
                @test isapprox(d.values[:gain], 0.5 - 0.05)
                @test _drpairs(_drlast(mock, "/ressac/drone/start"), 4)[:gain] ≈ Float32(0.5 - 0.05)

                # D relâche
                empty!(mock.sent)
                _drkey(app, 'D')
                @test _drlast(mock, "/ressac/drone/stop").args == Any["dronetest"]
                @test !Ressac.drone_running(:dronetest)
                @test occursin("relâché", app.logs[end])
                scr = _drscreen(app, tb, frame)
                @test !occursin("╰ freq", scr)                 # les rangées se referment

                # une erreur de DSL ne lance rien
                @test Ressac._sound_write!(snd, "@synth :dronetest (freq=220) saw(:freq) |> rlpf(")
                empty!(mock.sent)
                _drkey(app, 'D')
                @test _drlast(mock, "/ressac/drone/start") === nothing
                @test occursin("[ERROR]", app.logs[end])
                @test Ressac.synth_output().mode === :play          # la capture s'est défaite

                # hush et panic relâchent
                @test Ressac._sound_write!(snd, _DR_SRC)
                _drkey(app, 'D')
                _drkey(app, ',')
                @test isempty(Ressac.drone_list()) && occursin("1 drone(s) relâché(s)", app.logs[end])
                _drkey(app, 'D')
                _drkey(app, '!')
                @test isempty(Ressac.drone_list())

                # le drone est celui du son du curseur : un autre son, un autre drone
                _drkey(app, 'D')
                @test Ressac.drone_running(:dronetest)
                Ressac._open_sound!(app, "dronedeux")
                @test Ressac._editor_drone(app) === nothing
                _drkey(app, 'D')
                @test Ressac.drone_running(:dronedeux) && Ressac.drone_running(:dronetest)
                @test Ressac._editor_drone(app).id === :dronedeux
                Ressac._open_sound!(app, "dronetest")
                @test Ressac._editor_drone(app).id === :dronetest
                empty!(mock.sent)
                _drkey(app, 'D')
                @test _drlast(mock, "/ressac/drone/stop").args == Any["dronetest"]
                @test !Ressac.drone_running(:dronetest) && Ressac.drone_running(:dronedeux)
            finally
                Ressac._LIVE_SCHEDULER[] = old
                empty!(Ressac._DRONES)
            end
        end
    end
end

@testset "drone — avec la DOC du son à droite, rien ne s'ajoute : les réglettes sont dans le texte" begin
    app, tb, frame, mock = _dr_app()
    old = Ressac._LIVE_SCHEDULER[]
    Ressac._LIVE_SCHEDULER[] = app.scheduler
    empty!(Ressac._DRONES)
    try
        Ressac._build_screen!(app)                           # l'écran entier : le texte, et un volet à droite
        Ressac._active_editor(app).mode = :normal
        Ressac._open_sound!(app, "dronetest")
        @test Ressac._sound_write!(Ressac._current_sound(app), _DR_SRC)
        _drkey(app, 'X')                                     # la DOC du son, à droite ; le clavier reste dans le texte
        sdoc = Ressac._sound_doc(app)
        @test app.volet.which === :son && sdoc !== nothing && Ressac._focused_role(app) === :synth
        leaves() = collect(Ressac._all_leaves(Ressac.current_workspace(app.workspaces).tree))
        nleaves = length(leaves()); ntabs = sum(l -> length(l.tabs), leaves())
        _drkey(app, 'D')
        @test Ressac.drone_running(:dronetest)
        @test length(leaves()) == nleaves && sum(l -> length(l.tabs), leaves()) == ntabs   # ni pane ni onglet de plus
        @test Ressac._focused_role(app) === :synth                        # le clavier n'a pas bougé
        scr = _drscreen(app, tb, frame)
        @test !occursin("MODULATION", scr)
        @test occursin(r"╰ freq\s+220\s+─+●─+", scr)                      # sous le bloc, dans le texte
    finally
        Ressac._LIVE_SCHEDULER[] = old
        empty!(Ressac._DRONES)
    end
end

@testset "réglettes — la molette module celle qu'on survole" begin
    app, tb, frame, mock = _dr_app()
    old = Ressac._LIVE_SCHEDULER[]
    Ressac._LIVE_SCHEDULER[] = app.scheduler
    empty!(Ressac._DRONES)
    try
        names = [:freq, :cutoff, :release]
        defs = Dict(:freq => 220.0, :cutoff => 800.0, :release => 0.1)
        # Un drone d'éditeur vit tant que son bloc @synth est dans le texte.
        Tachikoma.set_text!(Ressac._patterns_editor(app), "@synth :mouse (freq=220, cutoff=800, release=0.1) saw(:freq)\n")
        d = Ressac.drone_start!(:mouse, :mouse, :mouse_drone, "", names, defs)
        _drscreen(app, tb, frame)
        @test [h[4] for h in app.screen.modul_hits] == ["mouse.freq", "mouse.cutoff", "mouse.release"]
        (y, x1, x2, _) = app.screen.modul_hits[2]
        wheel(x, y, b) = Tachikoma.update!(app, Tachikoma.MouseEvent(x, y, b, Tachikoma.mouse_press, false, false, false))
        wheel(x1 + 3, y, Tachikoma.mouse_scroll_up)
        @test isapprox(d.values[:cutoff], 800 * 2^(1 / 24); rtol = 1e-5)
        @test Ressac.modul_state(app) === nothing                                       # sans entrer dans le mode
        (y, x1, x2, _) = app.screen.modul_hits[1]
        wheel(x1, y, Tachikoma.mouse_scroll_down)
        @test isapprox(d.values[:freq], 220 * 2^(-1 / 24); rtol = 1e-5)
        @test d.values[:release] == 0.1
    finally
        Ressac._LIVE_SCHEDULER[] = old
        empty!(Ressac._DRONES)
    end
end

@testset "MODUL — plusieurs drones, le pas, le compte" begin
    app, tb, frame, mock = _dr_app()
    old = Ressac._LIVE_SCHEDULER[]
    Ressac._LIVE_SCHEDULER[] = app.scheduler
    empty!(Ressac._DRONES); empty!(Ressac._PAS)
    try
        ed = Ressac._patterns_editor(app)
        # rien à moduler : gm le dit et n'entre pas
        Tachikoma.set_text!(ed, "@synth :un (freq=220, cutoff=800) saw(:freq)\n\n@synth :deux (freq=110, amp=0.5) saw(:freq)\n")
        _drkey(app, 'g'); _drkey(app, 'm')
        @test Ressac.modul_state(app) === nothing && occursin("rien à moduler", app.logs[end])
        d1 = Ressac.drone_start!(:un, :un, :un_drone, "", [:freq, :cutoff], Dict(:freq => 220.0, :cutoff => 800.0))
        d2 = Ressac.drone_start!(:deux, :deux, :deux_drone, "", [:freq, :amp], Dict(:freq => 110.0, :amp => 0.5))
        ed.cursor_row = 1
        scr = _drscreen(app, tb, frame)
        # les deux drones montrent leurs réglettes en même temps, chacun sous son bloc
        @test occursin(r"╰ freq\s+220 ", scr) && occursin(r"╰ freq\s+110 ", scr) && occursin(r"amp\s+0\.5", scr)
        _drkey(app, 'g'); _drkey(app, 'm')
        @test Ressac.modul_state(app) !== nothing && Ressac.modul_state(app).target == "un.freq"
        scr = _drscreen(app, tb, frame)
        @test occursin(" MODUL ", scr) && occursin("un.freq", split(scr, "\n")[end - 1] * split(scr, "\n")[end])
        @test occursin("▸50 cents◂", scr)                                 # le pas, sous le drone tenu
        # j traverse les drones : un.freq → un.cutoff → deux.freq → deux.amp → un.freq
        _drkey(app, 'j'); @test Ressac.modul_state(app).target == "un.cutoff"
        _drkey(app, 'j'); @test Ressac.modul_state(app).target == "deux.freq"
        @test ed.cursor_row == 3                                          # le curseur du texte suit le groupe
        _drkey(app, 'j'); @test Ressac.modul_state(app).target == "deux.amp"
        _drkey(app, 'j'); @test Ressac.modul_state(app).target == "un.freq"
        _drkey(app, 'k'); @test Ressac.modul_state(app).target == "deux.amp"
        _drkey(app, :tab); @test Ressac.modul_state(app).target == "un.freq"
        # l : un cran de 50 cents ; ] : un ton ; [ [ [ : un cent
        _drkey(app, 'j')
        empty!(mock.sent)
        _drkey(app, 'l')
        @test isapprox(d1.values[:cutoff], 800 * 2^(50 / 1200); rtol = 1e-6)
        @test _drlast(mock, "/ressac/drone/set").args[1:3] == Any["un", "un_drone", "cutoff"]
        _drkey(app, '0'); @test d1.values[:cutoff] == 800.0
        _drkey(app, ']'); _drkey(app, 'l')
        @test isapprox(d1.values[:cutoff], 800 * 2^(200 / 1200); rtol = 1e-6)
        @test occursin("▸1 ton◂", _drscreen(app, tb, frame))
        _drkey(app, '0'); foreach(_ -> _drkey(app, '['), 1:5)             # borné au plus fin
        @test Ressac.arg_pas("un.cutoff") == 1
        _drkey(app, 'l')
        @test isapprox(d1.values[:cutoff], 800 * 2^(1 / 1200); rtol = 1e-8)
        # le pas est retenu par réglette : deux.amp est resté au sien
        @test Ressac.arg_pas("deux.amp") == 3
        # 8l : huit crans ; le compte ne survit pas à la touche
        _drkey(app, '0'); _drkey(app, ']'); _drkey(app, ']')              # 50 cents
        _drkey(app, '8'); @test Ressac.modul_state(app).count == "8"
        _drkey(app, 'l')
        @test isapprox(d1.values[:cutoff], 800 * 2^(8 * 50 / 1200); rtol = 1e-6) && Ressac.modul_state(app).count == ""
        _drkey(app, 'h')
        @test isapprox(d1.values[:cutoff], 800 * 2^(7 * 50 / 1200); rtol = 1e-6)
        # un argument linéaire : 0.05 × le défaut (au moins 1)
        _drkey(app, 'j'); _drkey(app, 'j'); @test Ressac.modul_state(app).target == "deux.amp"
        _drkey(app, 'L')
        @test isapprox(d2.values[:amp], 0.5 + 6 * 0.05)
        # = 0.2 ⏎ pose la valeur
        _drkey(app, '='); foreach(c -> _drkey(app, c), "0.2")
        @test occursin("=0.2▏", _drscreen(app, tb, frame))
        _drkey(app, :enter)
        @test d2.values[:amp] == 0.2 && !Ressac.modul_state(app).value_edit
        # le mode est exclusif : e n'évalue rien, : n'ouvre pas la ligne de commande
        _drkey(app, ':'); @test !Ressac.is_active(app.command_line)
        # un drone relâché : le mode passe à ce qui reste ; plus rien : il se ferme
        Ressac.drone_stop!(:deux); _drscreen(app, tb, frame)
        @test Ressac.modul_state(app) !== nothing && Ressac.modul_state(app).target == "un.freq"
        Ressac.drone_stop!(:un); _drscreen(app, tb, frame)
        @test Ressac.modul_state(app) === nothing && occursin("plus rien à moduler", app.logs[end])
        # Esc rend le clavier au texte
        Ressac.drone_start!(:un, :un, :un_drone, "", [:freq, :cutoff], Dict(:freq => 220.0, :cutoff => 800.0))
        _drkey(app, 'g'); _drkey(app, 'm'); @test Ressac.modul_state(app) !== nothing
        _drkey(app, :escape); @test Ressac.modul_state(app) === nothing
        @test occursin(" NORMAL ", _drscreen(app, tb, frame))
    finally
        Ressac._LIVE_SCHEDULER[] = old
        empty!(Ressac._DRONES); empty!(Ressac._PAS)
    end
end

@testset "@link — une réglette en pilote plusieurs" begin
    app, tb, frame, mock = _dr_app()
    old = Ressac._LIVE_SCHEDULER[]
    Ressac._LIVE_SCHEDULER[] = app.scheduler
    empty!(Ressac._DRONES); empty!(Ressac._LINKS); empty!(Ressac._PAS)
    try
        ed = Ressac._patterns_editor(app)
        Tachikoma.set_text!(ed, "@link :ouv 0:0.1:1 un.cutoff => (x -> 400 + 1000x) deux.amp => (x -> 1 - x) deux.freq\n\n@synth :un (freq=220, cutoff=800) saw(:freq)\n\n@synth :deux (freq=110, amp=0.5) saw(:freq)\n")
        d1 = Ressac.drone_start!(:un, :un, :un_drone, "", [:freq, :cutoff], Dict(:freq => 220.0, :cutoff => 800.0))
        d2 = Ressac.drone_start!(:deux, :deux, :deux_drone, "", [:freq, :amp], Dict(:freq => 110.0, :amp => 0.5))
        ed.cursor_row = 1
        _drkey(app, 'e')                                       # la ligne s'évalue comme le reste du texte
        l = Ressac.link_get(:ouv)
        @test l !== nothing && length(l.domain) == 11 && l.targets == [(:un, :cutoff), (:deux, :amp), (:deux, :freq)]
        @test l.pos == 1 && !l.moved
        @test d1.values[:cutoff] == 800.0                      # rien n'est envoyé avant le premier geste
        scr = _drscreen(app, tb, frame)
        @test occursin(r"╰ ouv\s+0\s+●─+\s+1/11", scr)
        @test occursin(r"cutoff\s+800\s+─+●─+ ∞", scr)         # une réglette liée porte ∞
        _drkey(app, 'g'); _drkey(app, 'm')
        @test Ressac.modul_state(app).target == "ouv"
        # un cran = une position ; chaque cible reçoit sa fonction de la valeur
        _drkey(app, 'l'); _drkey(app, 'l'); _drkey(app, 'l')
        @test l.pos == 4 && l.moved
        @test d1.values[:cutoff] ≈ 400 + 1000 * 0.3
        @test d2.values[:amp] ≈ 0.7 && d2.values[:freq] ≈ 0.3  # sans fonction : la valeur telle quelle
        # ] : deux positions par cran ; les bornes tiennent
        _drkey(app, ']'); _drkey(app, 'l'); @test l.pos == 6
        _drkey(app, '9'); _drkey(app, 'l'); @test l.pos == 11
        _drkey(app, '0'); @test l.pos == 1
        # = 0.52 ⏎ : la position la plus proche
        _drkey(app, '='); foreach(c -> _drkey(app, c), "0.52"); _drkey(app, :enter)
        @test l.pos == 6 && d1.values[:cutoff] ≈ 900.0
        scr = _drscreen(app, tb, frame)
        @test occursin("ouv", split(scr, "\n")[end - 1]) && occursin("6/11", split(scr, "\n")[end - 1])
        # réévaluer la ligne garde la position ; un drone qui démarre après reçoit la valeur du lien
        _drkey(app, :escape); ed.cursor_row = 1; _drkey(app, 'e')
        @test Ressac.link_get(:ouv).pos == 6
        Ressac.drone_stop!(:un)
        Ressac.drone_start!(:un, :un, :un_drone, "", [:freq, :cutoff], Dict(:freq => 220.0, :cutoff => 800.0))
        Ressac.links_apply_to!(:un)
        @test Ressac.drone_get(:un).values[:cutoff] ≈ 900.0
        # la ligne quitte le texte : le lien s'en va
        Tachikoma.set_text!(ed, "@synth :un (freq=220, cutoff=800) saw(:freq)\n")
        _drscreen(app, tb, frame)
        @test Ressac.link_get(:ouv) === nothing && occursin("lien ouv retiré", app.logs[end])
    finally
        Ressac._LIVE_SCHEDULER[] = old
        empty!(Ressac._DRONES); empty!(Ressac._LINKS); empty!(Ressac._PAS)
    end
end

@testset "@link — plage, vecteur, tableau ; les refus" begin
    old = Ressac._LIVE_SCHEDULER[]
    Ressac._LIVE_SCHEDULER[] = nothing
    empty!(Ressac._DRONES); empty!(Ressac._LINKS)
    try
        d = Ressac.drone_start!(:a, :a, :a_drone, "", [:freq, :amp], Dict(:freq => 220.0, :amp => 0.5))
        # sans plage : 0:0.01:1
        l = Ressac.@link :x a.amp
        @test length(l.domain) == 101 && l.table[1, 51] ≈ 0.5
        # un vecteur : ses valeurs sont les positions
        l = Ressac.@link :v [110, 165, 220] a.freq a.amp => f -> f / 440
        @test l.domain == [110.0, 165.0, 220.0] && !l.matrix
        Ressac.link_move!(l, 2)
        @test d.values[:freq] == 165.0 && d.values[:amp] ≈ 165 / 440
        # un tableau : une ligne par variable, une colonne par position
        l = Ressac.@link :m [110 220 440; 0.1 0.5 0.9] a.freq a.amp
        @test l.matrix && length(l.domain) == 3
        Ressac.link_move!(l, 3)
        @test d.values[:freq] == 440.0 && d.values[:amp] == 0.9
        Ressac.link_move!(l, 99); @test l.pos == 3              # borné
        # la forme à parenthèses
        l = Ressac.@link(:p, 0:0.5:1, a.amp => x -> 2x)
        @test l.table == [0.0 1.0 2.0]
        # les refus disent quoi écrire
        @test_throws "2 ligne(s) pour 1 variable(s)" Ressac.link_define!(:bad, [1 2; 3 4], Any[(:a, :amp, nothing)])
        @test_throws "doit rendre un nombre" Ressac.link_define!(:bad, 0:1, Any[(:a, :amp, x -> "non")])
        @test_throws "la plage doit être" Ressac.link_define!(:bad, "0..1", Any[(:a, :amp, nothing)])
        @test Ressac.link_get(:bad) === nothing
        @test_throws "il manque les variables" @macroexpand Ressac.@link :vide 0:1
        @test_throws "n'est pas une variable" @macroexpand Ressac.@link :mal 0:1 a.amp 42
        # une cible qui ne vit pas est ignorée
        l = Ressac.@link :fant fantome.freq a.amp
        Ressac.link_move!(l, 11); @test d.values[:amp] ≈ 0.1
    finally
        Ressac._LIVE_SCHEDULER[] = old
        empty!(Ressac._DRONES); empty!(Ressac._LINKS)
    end
end

@testset "boutons MIDI — @cc, midi.toml, lier au geste" begin
    app, tb, frame, mock = _dr_app()
    old = Ressac._LIVE_SCHEDULER[]
    Ressac._LIVE_SCHEDULER[] = app.scheduler
    empty!(Ressac._DRONES); empty!(Ressac._LINKS); empty!(Ressac._PAS)
    empty!(Ressac._CC_FILE); empty!(Ressac._CC_TEXT)
    cc(num, val) = (Ressac._handle_midi!(Any["cc", num, val, 0]); _drscreen(app, tb, frame))
    try
        ed = Ressac._patterns_editor(app)
        # (une liaison @cc vit tant que sa ligne est dans le texte)
        Tachikoma.set_text!(ed, "@link :ouv 0:0.1:1 un.cutoff => (x -> 400 + 1000x)\n@synth :un (freq=220, cutoff=800, amp=0.5) saw(:freq)\n" *
                                "@cc 21 un.cutoff\n@cc 22 un.amp pot 0:1\n@cc 23 un.cutoff enc\n@cc 24 un.cutoff enc 400:1000\n@cc 7 ouv\n")
        d = Ressac.drone_start!(:un, :un, :un_drone, "", [:freq, :cutoff, :amp], Dict(:freq => 220.0, :cutoff => 800.0, :amp => 0.5))
        ed.cursor_row = 1; _drkey(app, 'e')
        l = Ressac.link_get(:ouv)
        # un bouton lié à rien : un mot, une fois
        Ressac._CC_HINTED[] = false
        cc(99, 10)
        @test occursin("cc 99 reçu", app.logs[end])
        # un potentiomètre sans plage : une octave autour du défaut, en log
        Ressac.@cc 21 un.cutoff
        cc(21, 0);   @test d.values[:cutoff] ≈ 400.0
        cc(21, 127); @test d.values[:cutoff] ≈ 1600.0
        # avec sa plage ; linéaire pour une grandeur linéaire
        Ressac.@cc 22 un.amp pot 0:1
        cc(22, 127); @test d.values[:amp] ≈ 1.0
        cc(22, 0);   @test d.values[:amp] ≈ 0.0
        # un encodeur : un clic = un cran, au pas de la réglette ; 127 = un clic vers le bas
        Ressac.@cc 23 un.cutoff enc
        Ressac.drone_set!(d, :cutoff, 800.0)
        cc(23, 1);   @test isapprox(d.values[:cutoff], 800 * 2^(50 / 1200); rtol = 1e-6)
        cc(23, 127); @test isapprox(d.values[:cutoff], 800.0; rtol = 1e-6)
        Ressac._PAS["un.cutoff"] = 5
        cc(23, 2);   @test isapprox(d.values[:cutoff], 3200.0; rtol = 1e-6)
        # un encodeur borné par sa plage
        Ressac.@cc 24 un.cutoff enc 400:1000
        cc(24, 1);   @test d.values[:cutoff] == 1000.0
        # plusieurs boutons sur la même réglette : la rangée les montre
        @test [b.num for b in Ressac.cc_for("un.cutoff")] == [21, 23, 24]
        # un bouton sur un lien : 0–127 balaie ses positions, et il pilote tout ce que le lien tient
        Ressac.@cc 7 ouv
        cc(7, 127);  @test l.pos == 11 && d.values[:cutoff] ≈ 1400.0
        cc(7, 0);    @test l.pos == 1 && d.values[:cutoff] ≈ 400.0
        scr = _drscreen(app, tb, frame)
        @test occursin("◉ cc 7 pot", scr)
        # les refus
        @test_throws "pot` (potentiomètre" Ressac.cc_define!(1, "un.amp", :fader, NaN, NaN)
        @test_throws "le numéro du contrôleur" @macroexpand Ressac.@cc un.amp 21
        # le fichier : écrit, relu ; une ligne @cc du texte passe devant pour ce numéro
        empty!(Ressac._CC_TEXT)
        @test Ressac.cc_learn!(30, "un.amp")
        @test !Ressac.cc_learn!(30, "un.amp")                   # déjà lié
        push!(Ressac._CC_FILE, Ressac.CCBinding(31, -1, "un.cutoff", :enc, 200.0, 4000.0)); Ressac.cc_save!()
        empty!(Ressac._CC_FILE)
        @test Ressac.cc_load!() == 2
        @test Ressac._CC_FILE[2] == Ressac.CCBinding(31, -1, "un.cutoff", :enc, 200.0, 4000.0)
        Tachikoma.set_text!(ed, "@cc 30 un.cutoff pot 100:200\n@synth :un (freq=220, cutoff=800, amp=0.5) saw(:freq)\n")
        ed.cursor_row = 1; _drkey(app, 'e')
        @test [(b.num, b.target) for b in Ressac.cc_bindings()] == [(30, "un.cutoff"), (31, "un.cutoff")]
        cc(30, 127); @test d.values[:cutoff] == 200.0 && d.values[:amp] == 0.0
        # la ligne quitte le texte : le fichier reprend la main
        Tachikoma.set_text!(ed, "@synth :un (freq=220, cutoff=800, amp=0.5) saw(:freq)\n")
        _drscreen(app, tb, frame)
        @test isempty(Ressac._CC_TEXT)
        cc(30, 127); @test d.values[:amp] ≈ 1.0
        # une entrée mal formée du fichier est ignorée
        write(Ressac._cc_path(), "[[cc]]\nnum = 300\ntarget = \"un.amp\"\n\n[[cc]]\nnum = 5\ntarget = \"un.amp\"\nkind = \"enc\"\n")
        @test (@test_logs (:warn,) Ressac.cc_load!()) == 1
        @test Ressac._CC_FILE[1].kind === :enc
        # lier au geste : gm, b, on bouge le bouton
        empty!(Ressac._CC_FILE)
        ed.cursor_row = 1
        _drkey(app, 'g'); _drkey(app, 'm'); _drkey(app, 'j')
        @test Ressac.modul_state(app).target == "un.cutoff"
        _drkey(app, 'b')
        @test Ressac.modul_state(app).learn
        scr = _drscreen(app, tb, frame)
        @test occursin(" BOUTON ", scr) && occursin("bouge un bouton", scr)
        cc(40, 64)
        @test !Ressac.modul_state(app).learn && [b.num for b in Ressac.cc_for("un.cutoff")] == [40]
        @test occursin("cc 40 lié à un.cutoff", app.logs[end])
        @test occursin("num = 40", read(Ressac._cc_path(), String))
        @test occursin(r"cutoff\s+\S+\s+[─┼●]+ ◉", _drscreen(app, tb, frame))
        # b t : en encodeur ; b x : délié ; b Esc : annulé, on reste dans le mode
        _drkey(app, 'b'); _drkey(app, 't')
        @test Ressac._CC_FILE[1].kind === :enc && !Ressac.modul_state(app).learn
        _drkey(app, 'b'); _drkey(app, :escape)
        @test Ressac.modul_state(app) !== nothing && !Ressac.modul_state(app).learn
        _drkey(app, 'b'); _drkey(app, 'x')
        @test isempty(Ressac._CC_FILE) && occursin("délié", app.logs[end])
    finally
        Ressac._LIVE_SCHEDULER[] = old
        empty!(Ressac._DRONES); empty!(Ressac._LINKS); empty!(Ressac._PAS)
        empty!(Ressac._CC_FILE); empty!(Ressac._CC_TEXT)
        rm(Ressac._cc_path(); force = true)
    end
end

@testset "drone — côté PLAY : drone() sur un slot" begin
    mock = _DRMock()
    sched = Ressac.Scheduler(mock; cps = 0.5)
    old = Ressac._LIVE_SCHEDULER[]
    Ressac._LIVE_SCHEDULER[] = sched
    empty!(Ressac._DRONES)
    Ressac.register_synth!(Ressac.SynthEntry(:playdrone, "user-dsl",
        Dict{String,Any}("params" => Dict{String,Any}("freq" => 220, "cutoff" => 800, "sustain" => 0.5, "gain" => 0.5))))
    try
        pat = :playdrone |> Ressac.drone() |> Ressac.set(:cutoff, "<400 800>") |> Ressac.set(:freq, 110)
        evs = pat(0 // 1, 2 // 1)
        @test length(evs) == 2
        m = Ressac.event_to_osc(evs[1]; cps = 0.5)
        @test m.address == "/ressac/drone/set"
        @test m.args[1] == "" && m.args[2] == "playdrone_drone"
        kv = _drpairs(m, 3)
        @test kv[:cutoff] == 400.0f0 && kv[:freq] == 110.0f0
        @test !haskey(kv, :drone) && !haskey(kv, :sustain)     # le nœud tient tout seul
        # le slot est posé à l'envoi, et le registre suit
        Ressac._inject_orbit!(m, :d1)
        @test m.args[1] == "d1"
        _drmirror!(:d1, m)
        d = Ressac.drone_get(:d1)
        @test d !== nothing && d.origin === :slot && d.synth === :playdrone && d.def === :playdrone_drone
        @test d.values[:cutoff] == 400.0 && d.values[:freq] == 110.0 && d.values[:gain] == 0.5
        @test d.defaults[:cutoff] == 800.0 && :release in d.names
        @test d.names[1:2] == [:cutoff, :freq]                    # ce que le pattern pilote d'abord
        m2 = Ressac._inject_orbit!(Ressac.event_to_osc(evs[2]; cps = 0.5), :d1)
        _drmirror!(:d1, m2)
        @test Ressac.drone_get(:d1).values[:cutoff] == 800.0
        @test length(Ressac.drone_list()) == 1

        # la pane module aussi un drone de slot
        Ressac.drone_set!(d, :cutoff, 1000)
        @test _drlast(mock, "/ressac/drone/set").args == Any["d1", "playdrone_drone", "cutoff", 1000.0f0]

        # changer le pattern du slot relâche le nœud ; vider aussi ; hush aussi
        Ressac.set_pattern!(sched, :d1, pat)
        @test !Ressac.drone_running(:d1)
        @test _drlast(mock, "/ressac/drone/stop").args == Any["d1"]
        _drmirror!(:d2, Ressac._inject_orbit!(Ressac.event_to_osc(evs[1]; cps = 0.5), :d2))
        Ressac.unset_pattern!(sched, :d2)
        @test !Ressac.drone_running(:d2)
        _drmirror!(:d3, Ressac._inject_orbit!(Ressac.event_to_osc(evs[1]; cps = 0.5), :d3))
        # un drone d'éditeur n'est pas touché par le hush du scheduler
        Ressac.drone_start!(:ed, :ed, :ed_drone, "", [:freq], Dict(:freq => 220.0))
        Ressac.hush!(sched)
        @test !Ressac.drone_running(:d3) && Ressac.drone_running(:ed)
        Ressac.drone_stop_all!()

        # drone(0) : le slot joue ses notes
        pat0 = :playdrone |> Ressac.drone(0)
        m0 = Ressac.event_to_osc(pat0(0 // 1, 1 // 1)[1]; cps = 0.5)
        @test m0.address == "/ressac/play" && !("drone" in m0.args)

        # un sample ignore drone()
        ms = Ressac.event_to_osc((:bd |> Ressac.drone())(0 // 1, 1 // 1)[1]; cps = 0.5)
        @test ms.address == "/dirt/play"
    finally
        Ressac._LIVE_SCHEDULER[] = old
        empty!(Ressac._DRONES)
        delete!(Ressac._SYNTH_REGISTRY, :playdrone)
    end
end

@testset "drone — le scheduler qui tire un slot en drone remplit le registre" begin
    mock = _DRMock()
    sched = Ressac.Scheduler(mock; cps = 1.0, lookahead = 0.05)
    sched.t_start = 0.0
    empty!(Ressac._DRONES)
    Ressac.register_synth!(Ressac.SynthEntry(:tickdrone, "user-dsl",
        Dict{String,Any}("params" => Dict{String,Any}("freq" => 220, "cutoff" => 800))))
    try
        Ressac.set_pattern!(sched, :d4, :tickdrone |> Ressac.drone() |> Ressac.set(:cutoff, 500))
        Ressac._step!(sched, 0.0)
        @test length(mock.sent) == 1
        bytes = mock.sent[1]
        @test String(bytes[1:7]) == "#bundle"
        size = ntoh(reinterpret(Int32, bytes[17:20])[1])
        m = Ressac.decode_message(bytes[21:20 + size])
        @test m.address == "/ressac/drone/set" && m.args[1] == "d4"
        d = Ressac.drone_get(:d4)
        @test d !== nothing && d.origin === :slot && d.values[:cutoff] == 500.0
    finally
        empty!(Ressac._DRONES)
        delete!(Ressac._SYNTH_REGISTRY, :tickdrone)
    end
end

@testset "réglettes — ce que le pattern fait au drone, en direct" begin
    app, tb, frame, mock = _dr_app()
    old = Ressac._LIVE_SCHEDULER[]
    Ressac._LIVE_SCHEDULER[] = app.scheduler
    empty!(Ressac._DRONES)
    now = Ref(1000.0)
    oldclock = Ressac._DRONE_CLOCK[]
    Ressac._DRONE_CLOCK[] = () -> now[]
    Ressac.register_synth!(Ressac.SynthEntry(:livedrone, "user-dsl",
        Dict{String,Any}("params" => Dict{String,Any}("freq" => 220, "cutoff" => 800))))
    try
        pat = :livedrone |> Ressac.drone() |> Ressac.set(:cutoff, "<400 800 1600>")
        for (i, ev) in enumerate(pat(0 // 1, 3 // 1))
            msg = Ressac._inject_orbit!(Ressac.event_to_osc(ev; cps = 0.5), :d2)
            _drmirror!(:d2, msg)
        end
        d = Ressac.drone_get(:d2)
        @test d.origin === :slot
        @test Ressac.drone_driven(d, :cutoff) && !Ressac.drone_driven(d, :freq)
        @test d.trail[:cutoff] == [400.0, 800.0, 1600.0]
        @test Ressac._dr_sparkline(d.trail[:cutoff], 12) == "▁▃█"
        # le drone d'un slot montre ses réglettes sous le slot ; ce que le pattern pose est vert
        ed = Ressac._patterns_editor(app)
        Tachikoma.set_text!(ed, "@d2 :livedrone |> drone() |> set(:cutoff, \"<400 800 1600>\")\n")
        Ressac._active_editor(app).mode = :normal
        @test [g.name for g in Ressac._modul_groups(app, ed)] == [:d2]
        ed.cursor_row = 1
        _drkey(app, 'g'); _drkey(app, 'm')
        while Ressac.modul_state(app).target != "d2.cutoff"; _drkey(app, 'j'); end
        scr = _drscreen(app, tb, frame)
        @test occursin(r"cutoff\s+1600", scr) && occursin("≈ ▁▃█", scr)
        _drkey(app, :escape)
        # une seconde plus tard sans événement : plus piloté, la trace disparaît
        now[] += 2.0
        @test !Ressac.drone_driven(d, :cutoff)
        scr = _drscreen(app, tb, frame)
        @test !occursin("≈ ▁▃█", scr)
        # la trace est bornée
        for i in 1:40; Ressac._drone_touch!(d, :cutoff, Float64(i)); end
        @test length(d.trail[:cutoff]) == Ressac._DRONE_TRAIL
    finally
        Ressac._LIVE_SCHEDULER[] = old
        Ressac._DRONE_CLOCK[] = oldclock
        empty!(Ressac._DRONES)
        delete!(Ressac._SYNTH_REGISTRY, :livedrone)
    end
end
