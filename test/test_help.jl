include(joinpath(@__DIR__, "helpers.jl"))
# Aide `?` générée depuis le registre — bout en bout via TK.update!.
using Test
using Ressac
import Tachikoma

# Sandbox : :synth / U écrivent dans plugins/user-synths → on travaille
# dans un répertoire temporaire pour ne rien laisser dans le dépôt.
const _HELP_SANDBOX = mktempdir()
mkpath(joinpath(_HELP_SANDBOX, "plugins", "user-synths"))
const _HELP_OLD_PWD = pwd()
cd(_HELP_SANDBOX)

function _help_app()
    sched = Ressac.Scheduler(MockOSCClient(); cps = 0.5)
    app = Ressac.RessacApp(; scheduler = sched)
    tb = Tachikoma.TestBackend(120, 40)
    frame = Tachikoma.Frame(tb.buf, Tachikoma.Rect(1, 1, 120, 40),
                            Tachikoma.GraphicsRegion[], Tachikoma.PixelSnapshot[])
    Tachikoma.view(app, frame)
    Ressac._active_editor(app).mode = :normal
    return app, tb, frame
end
_hkey(app, c::Char) = Tachikoma.update!(app, Tachikoma.KeyEvent(c))
_hkey(app, s::Symbol) = Tachikoma.update!(app, Tachikoma.KeyEvent(s))
_hex(app, cmd) = (_hkey(app, ':'); foreach(c -> _hkey(app, c), cmd); _hkey(app, :enter))
function _screen(app, tb, frame)
    Tachikoma.reset!(tb.buf); Tachikoma.view(app, frame)
    join((Tachikoma.row_text(tb, y) for y in 1:40), "\n")
end

@testset "help — ? depuis la pane patterns : contexte, toggle, Esc" begin
    app, tb, frame = _help_app()
    _hkey(app, '?')
    @test Ressac.modal_kind(app) === :help
    @test app.help.scopes[1] === :patterns
    @test :leader in app.help.scopes && :global in app.help.scopes
    scr = _screen(app, tb, frame)
    @test occursin("AIDE", scr)
    @test occursin("Pane patterns", scr)
    @test occursin("évaluer la ligne", scr)
    _hkey(app, '?')                                  # toggle
    @test Ressac.modal_kind(app) === :none
    _hkey(app, '?'); _hkey(app, :escape)
    @test Ressac.modal_kind(app) === :none
    _hkey(app, '?'); _hkey(app, 'q')
    @test Ressac.modal_kind(app) === :none
end

@testset "help — :help / :guide / Space ? ouvrent l'aide" begin
    app, tb, frame = _help_app()
    _hex(app, "help");  @test Ressac.modal_kind(app) === :help; _hkey(app, :escape)
    _hex(app, "guide"); @test Ressac.modal_kind(app) === :help; _hkey(app, :escape)
    _hkey(app, ' '); _hkey(app, '?')
    @test Ressac.modal_kind(app) === :help
end

@testset "help — le curseur dans un bloc @synth, la section du son vient en premier" begin
    app, tb, frame = _help_app()
    _hex(app, "synth kick")
    @test Ressac._focused_role(app) === :synth
    _hkey(app, '?')
    @test Ressac.modal_kind(app) === :help
    @test app.help.scopes[1] === :synth
    @test occursin("entendre le son", _screen(app, tb, frame))
end

@testset "help — depuis une pane non-éditeur (log, explorer) : ? fonctionne" begin
    app, tb, frame = _help_app()
    _hex(app, "vsplit log")
    @test Ressac._focused_role(app) === :other
    _hkey(app, '?')
    @test Ressac.modal_kind(app) === :help
    @test app.help.scopes[1] === :log
    _hkey(app, :escape)
    app2, tb2, frame2 = _help_app()
    _hex(app2, "vsplit explorer")
    _hkey(app2, '?')
    @test Ressac.modal_kind(app2) === :help
    @test app2.help.scopes[1] === :explorer
    scr = _screen(app2, tb2, frame2)
    @test occursin("Explorateur", scr)
    @test occursin("Lecture d'une carte", scr) || app2.modal_text.scroll == 0   # note de scope présente dans les lignes
    @test any(occursin("Lecture d'une carte", l) for (l, _) in Ressac._help_lines(app2))
end

@testset "help — par-dessus un modal, et retour au modal à la fermeture" begin
    app, tb, frame = _help_app()
    _hex(app, "lib")
    @test Ressac.modal_kind(app) === :synth_library
    _hkey(app, '?')
    @test Ressac.modal_kind(app) === :help
    @test app.help.scopes[1] === :modal_lib
    @test occursin("Librairie de synths", _screen(app, tb, frame))
    _hkey(app, :escape)
    @test Ressac.modal_kind(app) === :synth_library                # restauré
    _hkey(app, :escape)
    @test Ressac.modal_kind(app) === :none
    # browse : ? n'est pas avalé par le filtre texte
    _hex(app, "browse")
    _hkey(app, '?')
    @test Ressac.modal_kind(app) === :help
    @test isempty(Ressac._browser_query(app))
    _hkey(app, 'q'); @test Ressac.modal_kind(app) === :browse
end

@testset "help — Tab montre toutes les sections, défilement borné" begin
    app, tb, frame = _help_app()
    _hkey(app, '?')
    n_ctx = length(app.help.scopes)
    _hkey(app, :tab)
    @test app.help.expanded
    @test length(app.help.scopes) > n_ctx
    @test :modal_mixer in app.help.scopes && !(:explorer in app.help.scopes)   # tout… du mode PLAY
    _screen(app, tb, frame)                                  # l'aide rendue : son ScrollPane a son contenu
    last = Ressac._help_last(app)
    @test last > 0
    _hkey(app, 'G'); @test app.modal_text.view.offset == last
    _hkey(app, 'j'); @test app.modal_text.view.offset == last
    _hkey(app, 'g'); @test app.modal_text.view.offset == 0
    _hkey(app, 'k'); @test app.modal_text.view.offset == 0
    # la référence statique est en queue
    @test any(occursin("MINI-NOTATION", l) for (l, _) in Ressac._help_lines(app))
end

@testset "help — aucun conflit de touches dans le registre" begin
    @test Ressac.keymap_conflicts() == String[]
end

# ── Barre de touches générée ────────────────────────────────────────
function _bottom_bar(app, tb, frame)
    scr = _screen(app, tb, frame)
    rows = split(scr, "\n")
    # la barre est la ligne juste au-dessus du journal (la dernière ligne)
    i = length(rows)
    i === nothing ? "" : rows[i - 1]
end

@testset "keybar — suit le curseur et le focus : patterns, son, DOC du son, explorer" begin
    app, tb, frame = _help_app()
    bar = _bottom_bar(app, tb, frame)
    @test occursin("? aide", bar)
    @test occursin("e évaluer", bar)
    @test occursin("Space snippet", bar)
    @test !occursin("T entendre", bar)
    _hex(app, "synth kick")                                  # le curseur arrive dans le bloc @synth : touches du son
    bar = _bottom_bar(app, tb, frame)
    @test occursin("SON · kick", bar)                        # la ligne d'état dit où est le curseur
    @test occursin("e évaluer", bar) && occursin("T entendre", bar) && occursin("D drone", bar)
    @test !occursin("Space snippet", bar)
    @test !occursin("Tab patterns", bar)                     # plus de bascule patterns ⟷ synth
    _hex(app, "son")                                         # sa DOC, à droite : toujours les touches du son
    bar = _bottom_bar(app, tb, frame)
    @test occursin("T entendre", bar)
    _hex(app, "back")                                        # la fiche revient, le clavier au texte
    bar = _bottom_bar(app, tb, frame)
    @test occursin("SON · kick", bar) && occursin("T entendre", bar)
    ed = Ressac._patterns_editor(app)                        # le curseur sort du bloc : touches des patterns
    ed.cursor_row = 1; ed.cursor_col = 0
    @test Ressac._focused_role(app) === :patterns
    bar = _bottom_bar(app, tb, frame)
    @test occursin("Space snippet", bar) && !occursin("T entendre", bar)
    app2, tb2, frame2 = _help_app()
    _hex(app2, "vsplit explorer")
    bar = _bottom_bar(app2, tb2, frame2)
    @test occursin("T entendre", bar)
    @test occursin("n génération", bar)
    @test occursin("? aide", bar)
end

@testset "keybar — leader Space liste les snippets, mode pane ses touches, insertion" begin
    app, tb, frame = _help_app()
    _hkey(app, ' ')
    @test app.mode isa Ressac.LeaderPending
    bar = _bottom_bar(app, tb, frame)
    @test occursin("d slot", bar) && occursin("n n()", bar)        # les premières du menu, dans son ordre
    _hkey(app, :escape)
    @test !(app.mode isa Ressac.LeaderPending)
    Tachikoma.update!(app, Tachikoma.KeyEvent(:ctrl, 'w'))
    @test (app.mode isa Ressac.PaneMode)
    bar = _bottom_bar(app, tb, frame)
    @test occursin("v split vertical", bar)
    _hkey(app, :escape)
    app.mode = Ressac.NormalMode()
    _hkey(app, 'i')
    bar = _bottom_bar(app, tb, frame)
    @test occursin("Esc retour", bar)
    _hkey(app, :escape)
end

@testset "keybar — modal : title_right généré depuis son scope" begin
    app, tb, frame = _help_app()
    _hex(app, "lib")
    scr = _screen(app, tb, frame)
    @test occursin("Space écouter", scr)
    @test occursin("Enter ouvrir", scr)
    @test occursin("? aide", scr)
    _hkey(app, :escape)
    _hex(app, "mixer")
    scr = _screen(app, tb, frame)
    @test occursin("u tout démuter", scr)      # (m mute demande un slot actif)
end

# ── Which-key ─────────────────────────────────────────────────────────
@testset "whichkey — Space : popup immédiat avec les snippets ; Esc le ferme" begin
    app, tb, frame = _help_app()
    scr = _screen(app, tb, frame)
    @test !occursin("ESPACE", scr)
    _hkey(app, ' ')
    scr = _screen(app, tb, frame)
    @test occursin("ESPACE", scr)
    @test occursin("slot @dN", scr) && occursin("▸ wiki", scr)
    @test app.prefix.kind === :leader
    _hkey(app, :escape)
    scr = _screen(app, tb, frame)
    @test !occursin("ESPACE", scr)
    @test app.prefix.kind === :none
end

@testset "whichkey — g et Ctrl-w : après le délai seulement" begin
    app, tb, frame = _help_app()
    _hex(app, "synth kick")                                     # dans un son : g w / g x s'ajoutent à ceux de vim
    _hkey(app, 'g')
    @test Ressac._active_editor(app).pending_key == 'g'
    scr = _screen(app, tb, frame)
    @test !occursin("g + …", scr)                               # trop tôt
    app.prefix.since = time() - 1.0
    scr = _screen(app, tb, frame)
    @test occursin("g + …", scr)
    @test occursin("w  ouvrir le wiki, à droite", scr) && occursin("x  ouvrir l'explorateur", scr)
    @test occursin("début / fin du buffer", scr)
    _hkey(app, 'w')                                             # g w : consomme le préfixe
    @test Ressac._patterns_editor(app).pending_key === nothing
    @test app.volet.which === :wiki
    @test !occursin("g + …", _screen(app, tb, frame))
    Tachikoma.update!(app, Tachikoma.KeyEvent(:ctrl, 'w'))
    @test !occursin("Ctrl-w + …", _screen(app, tb, frame))
    app.prefix.since = time() - 1.0
    scr = _screen(app, tb, frame)
    @test occursin("Ctrl-w + …", scr) && occursin("split vertical", scr)
    _hkey(app, :escape)
    app.mode = Ressac.NormalMode()
end

@testset "wiki — docs/wiki/04-keys.md est à jour avec le registre" begin
    path = joinpath(@__DIR__, "..", "docs", "wiki", "04-keys.md")
    md = Ressac.keys_wiki_markdown()
    @test startswith(md, "# Touches")
    @test occursin("## Pane patterns", md) && occursin("| `e` | évaluer la ligne |", md)
    @test occursin("## Explorateur de synths (GA)", md)
    # S'il diverge : julia --project=. scripts/gen_keys_wiki.jl
    @test read(path, String) == md
end

# ── Géométrie du chrome ─────────────────────────────────────────────
@testset "chrome — 3 lignes en haut/bas : status, barre de touches, journal 3 lignes" begin
    app, tb, frame = _help_app()
    scr = _screen(app, tb, frame)
    rows = split(scr, "\n")
    @test occursin("RESSAC", rows[1])                          # en haut : le nom, la session, ce qui joue
    @test occursin("NORMAL", rows[39]) && occursin("PATTERNS", rows[39])   # en bas : le mode et où l'on est
    # Le journal tient sur la dernière ligne, sans cadre ; la barre de touches est juste au-dessus.
    @test !any(r -> startswith(r, " JOURNAL"), rows)
    @test occursin("? aide", rows[39])
    @test !any(occursin("insert · visual", r) for r in rows)   # plus de mode strip
    @test !occursin("PLAY", rows[1]) && !occursin("DESIGN", rows[1])   # un seul écran : plus de pastilles
    # :log déplie (3 lignes, 10 lignes), replie, puis revient à une ligne
    _hex(app, "log"); rows = split(_screen(app, tb, frame), "\n")
    i = findfirst(r -> startswith(r, " JOURNAL"), rows)
    @test i == 40 - 4                                     # sa bande de titre, puis ses lignes
    @test occursin("? aide", rows[i - 1])
    _hex(app, "log"); rows = split(_screen(app, tb, frame), "\n")
    @test findfirst(r -> startswith(r, " JOURNAL"), rows) == 40 - 11
    _hex(app, "log"); rows = split(_screen(app, tb, frame), "\n")
    @test findfirst(r -> startswith(r, " JOURNAL"), rows) === nothing
    @test occursin("? aide", rows[40])                    # la barre est alors tout en bas
    _hex(app, "log"); rows = split(_screen(app, tb, frame), "\n")
    @test app.log_tail_rows == 1 && occursin("? aide", rows[39])
    _hex(app, "log 3")
    @test app.log_tail_rows == 3
end

@testset "chrome — un modal ne recouvre ni la barre de touches ni le journal" begin
    app, tb, frame = _help_app()
    _hex(app, "lib")
    rows = split(_screen(app, tb, frame), "\n")
    @test occursin("? aide", rows[39]) && occursin(": commande", rows[39])   # la barre, au-dessus du journal
    @test !any(occursin(": commande─", r) for r in rows)       # plus d'artefact sur la bordure
    @test occursin("LIBRAIRIE", rows[39])                       # la ligne d'état dit la fenêtre ouverte
    # la barre de commande prend la place de la barre de touches
    _hkey(app, ':')
    rows = split(_screen(app, tb, frame), "\n")
    @test occursin(":", rows[39]) && !occursin("? aide", rows[39])
    _hkey(app, :escape)
end

@testset "modales dans le champ de mode — l'aide rend ce qu'elle recouvre (A5)" begin
    # L'aide ouverte par-dessus une modale la rend à la fermeture.
    app, _, _ = _help_app()
    _hex(app, "patterns")
    @test Ressac.modal_kind(app) === :patterns
    _hkey(app, '?'); @test Ressac.modal_kind(app) === :help
    _hkey(app, :escape); @test Ressac.modal_kind(app) === :patterns
    # Par-dessus MODUL (un clic sur « ? » l'ouvre de partout) : MODUL revient,
    # avec sa réglette. Avant, MODUL restait dessous et cédait aux modales.
    s = Ressac.ModulState("/drone/1/freq")
    app.mode = Ressac.ModalMode(:help, Ressac.ModulMode(s))
    _hkey(app, :escape)
    @test app.mode isa Ressac.ModulMode && Ressac.modul_state(app) === s
    # Une modale en remplace une autre : la fermer revient au mode d'en dessous.
    app.mode = Ressac.ModalMode(:listing, Ressac.PianoMode())
    _hex(app, "patterns")
    @test app.mode == Ressac.ModalMode(:patterns, Ressac.PianoMode())
    # Ctrl-w ne pose pas le mode pane sur une modale ouverte : il l'effacerait.
    app.mode = Ressac.ModalMode(:patterns)
    Tachikoma.update!(app, Tachikoma.KeyEvent(:ctrl, 'w'))
    @test Ressac.modal_kind(app) === :patterns
    app.mode = Ressac.NormalMode()
end

cd(_HELP_OLD_PWD)   # fin du sandbox

# ── Look : bandeaux, pastilles, cadres arrondis colorés par le mode ──────
_cell(tb, x, y) = tb.buf.content[(y - 1) * tb.buf.area.width + x]
# Colonne (en caractères) d'une sous-chaîne dans une ligne rendue — findfirst
# renvoie des offsets en OCTETS, faux dès qu'il y a un ♪ ou un ─ avant.
_col(row, needle) = length(row[1:prevind(row, findfirst(needle, row).start)]) + 1

@testset "look — la ligne du haut et la ligne d'état sont des bandes ; le mode est une pastille" begin
    app, tb, frame = _help_app()
    _screen(app, tb, frame)
    th = Tachikoma.theme()
    ui = Ressac._ui()
    @test _cell(tb, 60, 1).style.bg == ui.s1                # bande du haut
    @test _cell(tb, 2, 1).style.bg == ui.o                  # pastille RESSAC
    rows = split(join((Tachikoma.row_text(tb, y) for y in 1:40), "\n"), "\n")
    ky = length(rows) - 1
    @test _cell(tb, 60, ky).style.bg == ui.s1               # ligne d'état
    # le mode : une pastille de sa couleur (NORMAL = accent, INSERTION = success)
    x_mode = _col(rows[ky], "NORMAL")
    @test _cell(tb, x_mode, ky).style.bg == Ressac._ui_rgb(th.accent)
    _hkey(app, 'i'); _screen(app, tb, frame)
    rows = split(join((Tachikoma.row_text(tb, y) for y in 1:40), "\n"), "\n")
    x_mode = _col(rows[ky], "INSERTION")
    @test _cell(tb, x_mode, ky).style.bg == Ressac._ui_rgb(th.success)
    _hkey(app, :escape)
end

@testset "look — pas de cadre : une bande de titre, dans la couleur du mode quand la pane a le clavier" begin
    app, tb, frame = _help_app()
    _screen(app, tb, frame)
    th = Tachikoma.theme()
    ui = Ressac._ui()
    rows = split(join((Tachikoma.row_text(tb, y) for y in 1:40), "\n"), "\n")
    @test !any(c -> c in ('╭', '╮', '╰', '╯'), join(rows))   # plus aucun cadre
    xp = _col(rows[2], "PATTERNS")
    @test _cell(tb, xp, 2).style.bg == ui.s2                 # la bande
    @test Ressac._ui_rgb(_cell(tb, xp, 2).style.fg) == Ressac._ui_rgb(th.accent)   # focalisée : couleur du mode normal
    _hex(app, "vsplit log")                                  # focus → JOURNAL
    _screen(app, tb, frame)
    rows = split(join((Tachikoma.row_text(tb, y) for y in 1:40), "\n"), "\n")
    @test _cell(tb, _col(rows[2], "PATTERNS"), 2).style.fg == ui.tx   # PATTERNS n'a plus le clavier
    xj = _col(rows[2], "JOURNAL")
    @test Ressac._ui_rgb(_cell(tb, xj, 2).style.fg) == Ressac._ui_rgb(th.accent)
    @test _cell(tb, xj - 1, 3).char == '│'                   # un filet la sépare de sa voisine
end

# ── Boutons : barre de touches, status line, cadre des panes ────────────
_click(app, x, y) = Tachikoma.update!(app, Tachikoma.MouseEvent(x, y, Tachikoma.mouse_left, Tachikoma.mouse_press, false, false, false))

@testset "boutons — la barre de touches est cliquable (touche = action), ? aide aussi" begin
    app, tb, frame = _help_app()
    rows = split(_screen(app, tb, frame), "\n")
    ky = length(rows) - 1
    _click(app, _col(rows[ky], "Space snippet"), ky)
    @test app.mode isa Ressac.LeaderPending                  # « Space snippet… » = Space
    _hkey(app, :escape)
    _click(app, _col(rows[ky], "? aide"), ky)
    @test Ressac.modal_kind(app) === :help
    # sous le modal, la barre montre ses raccourcis : « ? fermer » referme
    rows = split(_screen(app, tb, frame), "\n")
    _click(app, _col(rows[ky], ": commande"), ky)
    @test Ressac.is_active(app.command_line)
    _hkey(app, :escape)
    _hkey(app, :escape)
    @test Ressac.modal_kind(app) === :none
end

@testset "boutons — la pastille RESSAC de la status line ouvre l'aide" begin
    app, tb, frame = _help_app()
    rows = split(_screen(app, tb, frame), "\n")
    _click(app, 3, 1)                                        # pastille RESSAC
    @test Ressac.modal_kind(app) === :help
    _hkey(app, :escape)
end

# ── Wiki : le style « bloc de code » survit au défilement ; livedoc englobante ──
@testset "wiki — une ligne de bloc de code reste stylée quand la clôture est hors écran" begin
    app, tb, frame = _help_app()
    _hex(app, "wiki")
    wp = Ressac._focused_pane_impl(app)
    @test wp isa Ressac.WikiPane
    # une page avec un bloc de code (l'intro n'en a plus)
    pi = findfirst(pg -> any(l -> startswith(strip(l), "```"), pg.lines), wp.pages)
    @test pi !== nothing
    wp.idx = pi
    page = wp.pages[pi]
    _screen(app, tb, frame)                                  # rend la page : le ScrollPane a son contenu
    lines = wp.pane.content
    fence = findfirst(l -> startswith(join(sp.content for sp in l), "┄"), lines)
    @test fence !== nothing
    wp.pane.offset = fence                                   # 1re ligne visible = 1re ligne du bloc (offset 0-based)
    _screen(app, tb, frame)
    rows = split(join((Tachikoma.row_text(tb, y) for y in 1:40), "\n"), "\n")
    ty = findfirst(r -> occursin("WIKI ·", r), rows)
    y = ty + 1
    # la pane wiki : de son filet (juste avant son titre) au bord droit de l'écran
    x0 = _col(rows[ty], "WIKI ·") - 1
    x1 = 121
    x = x0 + 1                                               # début de la colonne contenu
    xs = [i for i in x:min(x1 - 1, 120) if _cell(tb, i, y).char != ' ']
    @test !isempty(xs)
    # la ligne de code est colorée comme dans l'éditeur, même si la clôture est hors écran
    code = lines[fence + 1]
    @test Ressac._ui_rgb(_cell(tb, xs[1], y).style.fg) == Ressac._ui_rgb(code[1].style.fg)
    @test code[1].style.fg != Tachikoma.tstyle(:text).fg
    _hkey(app, :escape)
end

@testset "livedoc — dans les parenthèses d'un appel, la doc de l'appel reste affichée" begin
    app, tb, frame = _help_app()
    ed = Ressac._active_editor(app)
    Tachikoma.set_text!(ed, "SinOsc.ar(440, 0)")
    ed.cursor_row = 1; ed.cursor_col = 11                    # sur « 440 »
    ld = Ressac._livedoc_under_cursor(app)
    @test ld !== nothing && ld[1] == "SinOsc"
    ed.cursor_col = 15                                       # sur « 0 »
    @test Ressac._livedoc_under_cursor(app)[1] == "SinOsc"
    Tachikoma.set_text!(ed, "x = 42"); ed.cursor_col = 5
    @test Ressac._livedoc_under_cursor(app) === nothing
end

# ── Snippet Espace : on reste en mode normal, Tab saute entre les trous ──
@testset "snippet — Space d laisse en mode normal ; Tab / i / Esc" begin
    app, tb, frame = _help_app()
    ed = Ressac._active_editor(app)
    Tachikoma.set_text!(ed, ""); ed.cursor_row = 1; ed.cursor_col = 0
    _hkey(app, ' '); _hkey(app, 'd')
    @test ed.mode === :normal
    @test Ressac.placeholders(app) !== nothing && Ressac.placeholders(app).idx == 1
    @test occursin("@d1 p\"\"", Tachikoma.text(ed))            # slot pré-rempli, curseur dans le pattern
    _hkey(app, 'i')                                    # remplir
    @test ed.mode === :insert
    _hkey(app, 'b'); _hkey(app, 'd')
    @test occursin("@d1 p\"bd\"", Tachikoma.text(ed))
    _hkey(app, :escape)
    @test ed.mode === :normal && Ressac.placeholders(app) !== nothing
    _hkey(app, :escape)                                # sort des trous
    @test Ressac.placeholders(app) === nothing
    _hkey(app, ' '); _hkey(app, 'e')                   # every : deux trous, Tab / Maj-Tab
    @test Ressac.placeholders(app) !== nothing && Ressac.placeholders(app).idx == 1
    c1 = ed.cursor_col
    _hkey(app, :tab)
    @test Ressac.placeholders(app).idx == 2 && ed.cursor_col > c1 && ed.mode === :normal
    _hkey(app, :backtab)
    @test Ressac.placeholders(app).idx == 1
end
