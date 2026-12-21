# src/app_model.jl
# Le modèle RessacApp (état de l'app Tachikoma), ses accesseurs
# (éditeur/pane/rôle focalisés, buffers synth) et l'amorçage du workspace
# par défaut. Tout ce qui suit dans app_*.jl prend un `m::RessacApp`.

using Dates
using Random
# `using Tachikoma` and `const TK = Tachikoma` now live at the top
# of Ressac.jl so pane impls (loaded before this file) can reference
# TK types directly.

# Synths are no longer a separate side-panel structure — each open
# synth is a workspace EditorPane with role=:synth on its EditorBuffer
# (always DSL text — see `as_dsl`). See _all_synth_buffers /
# _current_synth_tab in this file.

"""
    _STARTER_BUFFER

Buffer text shown on first `live()` if no session is loaded. Doubles
as the minimal-but-runnable demo: 4-on-the-floor kick + closed hat +
clap on beat 3 + sub bass. The leading comments orient a first-time
user — they cover the four keys needed to actually play this back
(Esc, then E, then `m` to mute, then `:q` to quit), and point to
`:tutorial` for the interactive guide.
"""
const _STARTER_BUFFER = """
# Ressac — E joue ces lignes · m coupe celle du curseur · , arrête tout
# ? aide · :tutorial visite guidée · :q quitter

cps!(0.5)
@d1 p"bd bd bd bd"
@d2 p"~ ~ cp ~"
@d3 p"hh hh hh hh" |> gain(0.4)
"""

"""
    RessacApp

Top-level Tachikoma model. Holds the live scheduler, a patterns
CodeEditor, an optional stack of synth tabs (side panel when
non-empty), and the focus toggle for keystroke routing.
"""

@kwdef mutable struct RessacApp <: TK.Model
    scheduler::Scheduler
    # Pas de m.editor : l'éditeur de patterns et chaque synth sont des
    # EditorPanes de l'arbre du workspace (rôle :patterns / :synth) ; voir
    # `_active_editor(m)`, `_focused_buffer(m)`, `_focused_role(m)`,
    # `_all_synth_buffers(m)`.
    workspaces::WorkspaceManager = WorkspaceManager()

    # ── Le mode de saisie (app_input_mode.jl, règle R6) ──────────────────
    # Le mode exclusif : NormalMode, PausedMode (`:pause` gèle le rendu
    # pour copier du texte, une touche reprend), PianoMode, TapMode,
    # LoopMode (une boucle s'enregistre), ModulMode (gm, la réglette
    # tenue), PaneMode (Ctrl-w), les touches en attente de la suivante
    # (PendingMode : leader, f/t, gc, objet texte, atelier), ModalMode (une
    # modale ; la fermer rend le mode d'en dessous). Entrer dans un mode,
    # c'est remplacer ce champ.
    mode::InputMode = NormalMode()
    # La sélection visuelle (`V`, `v`) ou les trous d'un snippet : un seul
    # à la fois, lié à son buffer ; ils tombent dès que le focus le quitte
    # (`_validate_transients!`).
    overlay::Union{Nothing,VisualSel,Placeholders} = nothing
    # La barre `:` / `/`, au niveau de l'app pour être joignable d'où qu'on soit.
    command_line::CommandLine = CommandLine()
    prefix::PrefixState = PrefixState()           # which-key
    vim::VimRepeat = VimRepeat()                  # le `.` de vim
    completion::Completion = Completion()         # complétion et suggestion fantôme
    last_find::Union{Nothing,Tuple{Char,Char}} = nothing   # (motion, caractère) de f/t, pour `;` et `,`
    # La bulle de glossaire ouverte par la souris (app_hover.jl).
    hover::Union{Nothing,HoverState} = nothing
    # Une bordure de pane en cours de glissement (workspace_resize.jl).
    resize_drag::Union{Nothing,NamedTuple} = nothing
    keydebug::Bool = false                        # `:keydebug` : chaque KeyEvent au journal

    # ── Les modes qui gardent leur état d'une séance à l'autre ───────────
    tap::TapState = TapState()
    piano::PianoState = PianoState()

    # ── Les modales (une partie chacune ; le picker seul quand il suffit) ─
    modal_text::ModalText = ModalText()           # aide, guide, explication, liste
    help::HelpState = HelpState()
    synthlib::Picker = _picker()                  # :lib
    snip::SnipState = SnipState()
    mixer_table::TK.DataTable = _mixer_table()    # une ligne par slot (tk_picker.jl : _list_*)
    reserve::ReserveState = ReserveState()
    sccode::SccodeState = SccodeState()
    browser::BrowserState = BrowserState()
    pats::Picker = _picker()                      # patterns rangés : saisie + liste
    evolve::EvolveState = EvolveState()
    palette::Picker = _picker(; searching = true) # la palette est d'abord une barre de recherche
    audio::AudioOut = AudioOut()                  # :sorties
    # L'atelier (atelier.jl) : l'essai en cours et sa liste.
    atelier::Union{Nothing,AtelierState} = nothing
    at_pk::Picker = _picker()

    # ── La session et les slots ──────────────────────────────────────────
    session::SessionInfo = SessionInfo()
    slots::SlotState = SlotState()
    explore::ExploreState = ExploreState()
    # Un son à redéfinir quand la main s'arrête de tirer un nombre : (le son, échéance).
    redefine::Union{Nothing,Tuple{Sound,Float64}} = nothing
    audition::AuditionT = AuditionT()             # T : la note, T tenu
    recording::RecordingState = RecordingState()  # ● REC

    # ── L'écran ──────────────────────────────────────────────────────────
    show::ShowFlags = ShowFlags()                 # pistes, pixels, rangées, calme
    volet::VoletState = VoletState()              # le volet de droite (app_volet.jl)
    scope::ScopeView = ScopeView()                # zoom du scope
    # Zoom : id du leaf rendu seul dans tout le workspace (0 = aucun).
    # Ctrl-w z / :zoom basculent ; un changement de focus dézoome.
    zoom_leaf::Int = 0
    # Ctrl-Shift-F : cacher toutes les panes flottantes.
    floats_hidden::Bool = false
    # Le journal du bas : ses lignes, la vue qui suit le bas tant qu'on n'a
    # pas remonté, et sa hauteur (0 = replié ; `:log` bascule 3 → 10 → 0).
    logs::Vector{String} = String[]
    log_view::TK.ScrollPane = _scrollpane(; following = true)
    log_tail_rows::Int = 1
    # Ce que le dernier rendu a laissé (caches, zones cliquables) : l'étape
    # A7 (`tick!` puis `view`) le regarde de près.
    screen::ScreenCache = ScreenCache()
    tick::Int = 0
    quit::Bool = false
end


# Kitty CSI u reports numpad keys with their own :kp_<n> symbol instead
# of a :char event, so the CodeEditor (which only inserts on :char) drops
# them silently. Translate the numpad symbol set into the equivalent
# printable char + :char key so the editor handles them like regular
# digit / punctuation keystrokes.
const _NUMPAD_TO_CHAR = Dict{Symbol,Char}(
    :kp_0 => '0', :kp_1 => '1', :kp_2 => '2', :kp_3 => '3', :kp_4 => '4',
    :kp_5 => '5', :kp_6 => '6', :kp_7 => '7', :kp_8 => '8', :kp_9 => '9',
    :kp_decimal => '.', :kp_divide => '/', :kp_multiply => '*',
    :kp_subtract => '-', :kp_add => '+', :kp_equal => '=',
    :kp_separator => ',',
)

# Touches du pavé numérique qui ne sont pas des caractères mais des
# touches nommées : Entrée valide une saisie, les flèches déplacent.
const _NUMPAD_TO_KEY = Dict{Symbol,Symbol}(
    :kp_enter => :enter, :kp_left => :left, :kp_right => :right, :kp_up => :up,
    :kp_down => :down, :kp_pageup => :pageup, :kp_pagedown => :pagedown,
    :kp_home => :home, :kp_end => :end, :kp_delete => :delete, :kp_insert => :insert,
)

function _normalise_event(evt::TK.KeyEvent)
    c = get(_NUMPAD_TO_CHAR, evt.key, nothing)
    c === nothing || return TK.KeyEvent(:char, c, evt.action)
    k = get(_NUMPAD_TO_KEY, evt.key, nothing)
    k === nothing || return TK.KeyEvent(k, evt.action)
    return evt
end

"""
    _focused_buffer(m) -> Union{EditorBuffer, Nothing}

The `EditorBuffer` of the EditorPane currently focused in the active
workspace, or `nothing` if the focused leaf isn't an editor pane.
The single source of truth for "what is the user editing right now",
including its role (`:patterns` / `:synth`) and name.
"""
function _focused_buffer(m::RessacApp)
    _ensure_default_workspace!(m)
    ws = current_workspace(m.workspaces)
    ws === nothing && return nothing
    leaf = _find_leaf_by_id(ws.tree, ws.focused_pane)
    (leaf isa PaneLeaf && 1 <= leaf.current_tab <= length(leaf.tabs)) || return nothing
    pane = leaf.tabs[leaf.current_tab]
    (pane isa EditorPane && 1 <= pane.current_tab <= length(pane.tabs)) || return nothing
    return pane.tabs[pane.current_tab]
end

"""
    _active_editor(m) -> CodeEditor

The `TK.CodeEditor` the user is currently editing — the focused
EditorPane's editor, or the first editor pane found anywhere if the
focused leaf isn't an editor. Throws if no editor pane exists at all.
Single source of truth for "where typed text goes".
"""
function _active_editor(m::RessacApp)
    buf = _focused_buffer(m)
    buf !== nothing && return buf.code_editor
    ws = current_workspace(m.workspaces)
    if ws !== nothing
        # Le clavier est sur une pane sans texte (DOC, wiki…) : le
        # texte visé est celui du contexte — le son quand on travaille un
        # son, les patterns sinon.
        want = _workspace_mode(m) === :design ? :synth : :patterns
        fallback = nothing
        for any_leaf in _all_leaves(ws.tree), tab in any_leaf.tabs
            (tab isa EditorPane && 1 <= tab.current_tab <= length(tab.tabs)) || continue
            b = tab.tabs[tab.current_tab]
            b.role === want && return b.code_editor
            fallback === nothing && (fallback = b.code_editor)
        end
        fallback === nothing || return fallback
    end
    # No editor pane anywhere — patterns is a pane like any other and
    # may be closed. Callers that run every frame (view chrome) or on
    # every key (routing) must tolerate `nothing`; in-editor-context
    # callers never see it because they only run when an editor exists.
    return nothing
end

"""
    _patterns_editor(m) -> Union{TK.CodeEditor, Nothing}

Le texte des patterns du workspace courant : le buffer focalisé s'il est de
rôle `:patterns`, sinon le premier buffer de patterns de l'arbre. C'est la
cible des gestes de PLAY (`e`, `E`, `m`…), qui valent « quelle que soit la
pane focalisée » — le wiki, le journal ou la doc à côté. `nothing` quand le
workspace n'a pas de patterns.
"""
function _patterns_editor(m::RessacApp)
    buf = _focused_buffer(m)
    (buf !== nothing && buf.role === :patterns) && return buf.code_editor
    ws = current_workspace(m.workspaces)
    ws === nothing && return nothing
    for leaf in _all_leaves(ws.tree), tab in leaf.tabs
        tab isa EditorPane || continue
        1 <= tab.current_tab <= length(tab.tabs) || continue
        b = tab.tabs[tab.current_tab]
        b.role === :patterns && return b.code_editor
    end
    return nothing
end

"""
    _focused_role(m) -> Symbol

Sur quoi est le clavier : `:patterns` dans le texte principal, `:synth`
quand le curseur y est dans un bloc `@synth` (un son), `:other` ailleurs
(journal, doc, explorateur…). C'est ce qui fait suivre le mode au curseur.
"""
function _focused_role(m::RessacApp)
    buf = _focused_buffer(m)
    buf === nothing && return :other
    ed = buf.code_editor
    return _sound_block_at(ed.lines, ed.cursor_row) === nothing ? :patterns : :synth
end

"""
    _focused_editor_rect(m) -> Union{Nothing,TK.Rect}

Inner rect of the workspace leaf currently holding the focused
EditorPane — i.e. the on-screen area where `_active_editor(m)` is
rendered. Computed on demand from `m.screen.ws_area` +
`_compute_rects`; returns `nothing` if the workspace area hasn't
been published yet (pre-first-view) or if the focused leaf isn't
an editor pane.

Used by mouse hit-tests (click-into-editor) and overlay paths
(eval flash, playhead, visual selection, ghost autocomplete).
"""
function _focused_editor_rect(m::RessacApp)
    m.screen.ws_area === nothing && return nothing
    ws = current_workspace(m.workspaces)
    ws === nothing && return nothing
    leaf = _find_leaf_by_id(ws.tree, ws.focused_pane)
    leaf isa PaneLeaf || return nothing
    (1 <= leaf.current_tab <= length(leaf.tabs)) || return nothing
    pane = leaf.tabs[leaf.current_tab]
    pane isa EditorPane || return nothing
    rects = _workspace_rects(m, ws, m.screen.ws_area)
    r_nt = get(rects, leaf.id, nothing)
    r_nt === nothing && return nothing
    return _editor_text_rect(pane, _nt_to_rect(r_nt))
end

TK.should_quit(m::RessacApp) = m.quit

"""
    _place_pane!(m, kind, args) -> PaneImpl | Nothing

Met une pane dans le workspace courant : DANS le leaf racine s'il est
vide (workspace fraîchement créé), sinon en vsplit à droite du focus.
"""
function _place_pane!(m::RessacApp, kind::Symbol, args::AbstractDict)
    ws = current_workspace(m.workspaces)
    ws === nothing && return nothing
    leaf = ws.tree
    if leaf isa PaneLeaf && isempty(leaf.tabs)
        pane = _pane_new(kind, args)
        push!(leaf.tabs, pane)
        leaf.current_tab = 1
        ws.focused_pane = leaf.id
        return pane
    end
    cmd_vsplit!(m.workspaces, String(kind), args)
    return _focused_pane_impl(m)
end

"""
    _focused_pane_impl(m) -> Union{Nothing,PaneImpl}

La PaneImpl du leaf focalisé du workspace courant (onglet courant), ou
`nothing`. Sert au registre (scope de la pane) et à l'aide.
"""
function _focused_pane_impl(m::RessacApp)
    ws = current_workspace(m.workspaces)
    ws === nothing && return nothing
    leaf = _find_leaf_by_id(ws.tree, ws.focused_pane)
    (leaf === nothing || isempty(leaf.tabs)) && return nothing
    1 <= leaf.current_tab <= length(leaf.tabs) || return nothing
    return leaf.tabs[leaf.current_tab]
end

# ── Zoom de pane ────────────────────────────────────────────────────
"""
    _workspace_rects(m, ws, area) -> Dict{Int,NamedTuple}

Rects des leaves du workspace : tout l'arbre, ou seulement le leaf zoomé
(qui prend toute l'aire) quand `m.zoom_leaf` désigne le leaf focalisé.
"""
function _workspace_rects(m::RessacApp, ws::Workspace, area::NamedTuple)
    if m.zoom_leaf != 0 && m.zoom_leaf == ws.focused_pane &&
       _find_leaf_by_id(ws.tree, m.zoom_leaf) !== nothing
        return Dict{Int,NamedTuple}(m.zoom_leaf => area)
    end
    return _compute_rects(ws.tree, area)
end

"""
    _toggle_zoom!(m)

Zoome le leaf focalisé (seul à l'écran) ou dézoome s'il l'est déjà.
"""
function _toggle_zoom!(m::RessacApp)
    ws = current_workspace(m.workspaces)
    ws === nothing && return
    m.zoom_leaf = m.zoom_leaf == ws.focused_pane ? 0 : ws.focused_pane
    return
end

