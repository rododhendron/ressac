# src/app_modal.jl
# Infrastructure des modaux (cadre, ouverture, curseur, fermeture, clic)
# et les modaux génériques à défilement : guide, synth guide, DSL guide,
# tutoriel, explain. Les modaux spécialisés vivent dans modal_*.jl.

# Le picker de la modale ouverte, s'il y en a un.
_modal_picker(m::RessacApp) =
    modal_kind(m) === :palette       ? m.palette :
    modal_kind(m) === :patterns      ? m.pats :
    modal_kind(m) === :sessions      ? m.reserve.pk :
    modal_kind(m) === :outputs       ? m.audio.pk :
    modal_kind(m) === :atelier       ? m.at_pk :
    modal_kind(m) === :synth_library ? m.synthlib :
    modal_kind(m) === :snippets      ? m.snip.pk :
    modal_kind(m) === :sccode        ? m.sccode.pk : nothing

# La liste (SelectableList ou DataTable) de la modale ouverte, pour la souris.
function _modal_list(m::RessacApp)
    pk = _modal_picker(m)
    pk === nothing || return pk.list
    modal_kind(m) === :evolve && return m.evolve.list
    modal_kind(m) === :mixer  && return m.mixer_table
    return nothing
end

"""
    _modal_mouse!(m, evt) -> Bool

La souris dans une modale : celles qui ont une liste (picker, variations,
mixer) reçoivent clic et molette ; les autres l'ignorent.
"""
function _modal_mouse!(m::RessacApp, evt::TK.MouseEvent)
    lst = _modal_list(m)
    if lst === nothing
        # Modale à texte (aide, guides, explication, liste) : molette et
        # barre vont à son ScrollPane ; le reste est avalé, la modale
        # possède la souris.
        TK.handle_mouse!(m.modal_text.view, evt)
        return true
    end
    # Un clic sur la ligne déjà sélectionnée vaut Entrée ; sinon la liste
    # sélectionne ou défile.
    _list_click_hits_selected(lst, evt) &&
        return dispatch!(((modal_scope(m), m),), TK.KeyEvent(:enter))
    TK.handle_mouse!(lst, evt)
    return true
end

# ── Le style des lignes de guide ─────────────────────────────────────
# Les guides et la référence sont des lignes écrites à la main : titres
# `▓ …` / `── … ──`, lignes de code (`p"…"`, `@d1 …`, `:commande`) avec
# un ` — ` qui les explique, et de la prose avec du `code` entre
# accents graves. On les colore comme le wiki, sans les reformater.
_guide_is_title(t) = startswith(t, "▓") || startswith(t, "──")
_guide_is_code(t) = startswith(t, "p\"") || startswith(t, "@d") || startswith(t, ":") ||
                    startswith(t, "@synth") || occursin("|>", t) || occursin(r"^[a-z_]+\(", t)

function _guide_spans(line::AbstractString)
    s = String(line)
    t = lstrip(s)
    isempty(t) && return TK.Span[]
    ind = " " ^ (length(s) - length(t))
    _guide_is_title(t) && return TK.Span[TK.Span(s, TK.tstyle(:accent, bold = true))]
    if _guide_is_code(t)
        # `code   — explication` : le code coloré, l'explication en texte.
        parts = split(t, " — "; limit = 2)
        out = TK.Span[TK.Span(ind, TK.tstyle(:text))]
        append!(out, _md_code_line(String(parts[1]), typemax(Int) ÷ 4))
        length(parts) == 2 && append!(out, vcat(TK.Span[TK.Span(" — ", TK.tstyle(:text_dim))], _md_inline(String(parts[2]))))
        return out
    end
    return vcat(TK.Span[TK.Span(ind, TK.tstyle(:text))], _md_inline(t))
end

_modal_lines(m::RessacApp) =
    modal_kind(m) === :synth_guide ? _SYNTH_GUIDE_LINES :
    modal_kind(m) === :dsl_guide   ? _DSL_GUIDE_LINES :
    modal_kind(m) === :explain     ? m.modal_text.explain :
    modal_kind(m) === :listing     ? m.modal_text.listing :
    String[]

"""
    _show_listing!(m, title, lines)

Affiche une liste dans un modal défilable plutôt que dans le journal :
trois lignes de log ne montrent rien d'une centaine de noms. `q` ou Esc
ferme, `j`/`k` et PgUp/PgDn défilent.
"""
function _show_listing!(m::RessacApp, title::AbstractString, lines::AbstractVector{<:AbstractString})
    m.modal_text.listing_title = String(title)
    m.modal_text.listing = collect(String, lines)
    m.mode = ModalMode(:listing, _below_modals(m.mode))
    m.modal_text.scroll = 0
    return nothing
end

"""
    _columnise(names; width = 96, gap = 2) -> Vector{String}

Met des noms courts en colonnes, pour qu'une liste de cent entrées tienne
à l'écran au lieu de défiler sur cent lignes.
"""
function _columnise(names::AbstractVector{<:AbstractString}; width::Int = 96, gap::Int = 2)
    isempty(names) && return String[]
    w = maximum(textwidth, names) + gap
    ncols = max(1, width ÷ w)
    nrows = cld(length(names), ncols)
    out = String[]
    for r in 1:nrows
        row = IOBuffer()
        for c in 0:(ncols - 1)
            i = r + c * nrows
            i <= length(names) || continue
            print(row, rpad(names[i], w))
        end
        push!(out, rstrip(String(take!(row))))
    end
    return out
end


const _DSL_GUIDE_LINES = String[
    "── DSL de synthèse — Julia → SuperCollider ── (j/k défiler, q fermer)",
    "",
    "Pour l'importer : `using Ressac.SynthDSL`",
    "",
    "▓ MINIMAL — trois mots, un SynthDef complet :",
    "",
    "    @synth :bare saw(:freq)",
    "",
    "Remplit freq=220, sustain=0.5, gain=0.5, une enveloppe Env.linen",
    "(doneAction:2 : le synth se libère seul), multiplie par :gain, et",
    "route vers SuperDirt via DirtPan.",
    "",
    "▓ PARAMÈTRES EXPLICITES :",
    "",
    "    @synth :acid (freq=80, cutoff=2000, q=0.3) saw(:freq) |>",
    "        rlpf(:cutoff, :q) |> tanh_drive(1.5)",
    "",
    "    @synth :wob (freq=80) saw(:freq) |>",
    "        rlpf(lfo(6; low=300, high=2000), 0.25)",
    "",
    "▓ DRONE (sans auto-libération) :",
    "",
    "    @synth :pad (freq=110, sustain=999) (auto_env=false,)",
    "        saw(:freq) |> low_pass(800) |> stereo_pan(0)",
    "",
    "▓ ENVELOPPES — multipliées dans la chaîne :",
    "",
    "    saw(:freq) |> env_perc(0.005, :sustain)        # sèche",
    "    saw(:freq) |> env_linen(0.01, :sustain, 0.2)   # tenue",
    "    saw(:freq) |> env_adsr(0.01, 0.1, 0.6, 0.3)    # avec gate (:gate)",
    "    sin_osc(:freq) |> env_sine(:sustain)           # en cloche",
    "    saw(:freq) |> env_pairs([0.1, 0.4, 0.5], [0, 1, 0.3, 0]; curve=:exp)",
    "",
    "▓ FILTRES :",
    "    low_pass(2000)               high_pass(200)",
    "    band_pass(1000, 0.4)         band_reject(800, 0.4)",
    "    rlpf(1500, 0.3)              rhpf(800, 0.3)        # résonants",
    "    moog_ff(1200, 2)             leak_dc()",
    "    b_low_pass(2000)             b_peak_eq(1000, 0.7, 6)",
    "",
    "▓ MODULATEURS — renvoient un Sig, pas curryfiés :",
    "    lfo(6; low=300, high=2000)   # lfo sinus mappé sur une plage",
    "    lfo_saw / lfo_tri / lfo_pulse",
    "    line(start, stop, dur)       x_line(...)         # rampes uniques",
    "    lag_kr(input, lag_time)      # lisse une entrée dans le temps",
    "",
    "▓ DELAYS / RÉVERB :",
    "    delay_n(0.25) / delay_l / delay_c",
    "    comb_l(0.05, 1.5)            # delay + feedback",
    "    free_verb(0.6, 0.8, 0.5)     # mix, room, damp",
    "    g_verb(roomsize=30, revtime=4)",
    "",
    "▓ BRUITS :",
    "    white() / pink() / brown() / gray()",
    "    dust(60)                     # impulsions aléatoires",
    "    crackle(1.95)                # générateur chaotique",
    "",
    "▓ MISE EN FORME :",
    "    tanh_drive(1.5)              # saturation douce",
    "    soft_clip() / cubic() / clip(-0.8, 0.8) / fold() / wrap()",
    "    decimator(11025, 8)          # bit-crush",
    "",
    "▓ ARITHMÉTIQUE — Sig supporte + - * / et les pipes :",
    "    sin_osc(:freq) + 0.3 * white()    # porteuse + un peu de souffle",
    "    saw(:freq) * lfo(2)               # ring-mod",
    "",
    "▓ STÉRÉO :",
    "    stereo_pan(lfo(0.5))           # auto-pan",
    "    stereo_balance(other_sig, 0)   # fondu",
    "    splay(0.8)                     # élargit une entrée multicanale",
    "",
    "▓ PATTERNS — utiliser le synth enregistré :",
    "",
    "    @d1 :acid |> n(p\"0 3 5 7 3 5 0 7\")",
    "",
    "▓ RECETTES — à copier-coller-tordre :",
    "",
    "  # Kick :",
    "    @synth :kick (sustain=0.4) sin_osc(line(80, 40, 0.05)) |> env_perc(0.001, :sustain)",
    "",
    "  # Cloche FM :",
    "    @synth :fmbell (freq=440, sustain=1.5) sin_osc(:freq + sin_osc(:freq*1.41) *",
    "        line(800, 50, 0.5)) |> env_perc(0, :sustain)",
    "",
    "  # Basse acid avec enveloppe sur le cutoff :",
    "    @synth :acid (freq=60, sustain=0.3) saw(:freq) |>",
    "        rlpf(line(3000, 500, :sustain), 0.18) |> tanh_drive(2)",
    "",
    "  # Corde pincée (façon Karplus) :",
    "    @synth :pluck (freq=220) comb_l(line(1/220, 1/220, 0.001), 0.7) *",
    "        white() |> env_perc(0.001, 0.001)",
    "",
    "  # Nappe avec chorus + réverb :",
    "    @synth :pad (freq=220, sustain=4) (auto_env=false,)",
    "        saw(:freq) + saw(:freq * 1.007) + saw(:freq * 0.993) |>",
    "        low_pass(2000) |> free_verb(0.5, 0.9, 0.5)",
    "",
    "▓ INSPECTER SANS JOUER :",
    "    synth_source(:name, sig; params=...)   # renvoie la source SC",
    "",
]

function _handle_modal_key!(m::RessacApp, evt::TK.KeyEvent)
    if modal_kind(m) === :browse
        _handle_browser_key!(m, evt)
        return
    elseif modal_kind(m) === :synth_library
        _handle_synthlib_key!(m, evt)
        return
    elseif modal_kind(m) === :sccode
        _handle_sccode_key!(m, evt)
        return
    elseif modal_kind(m) === :snippets
        _handle_snippets_key!(m, evt)
        return
    elseif modal_kind(m) === :mixer
        _handle_mixer_key!(m, evt)
        return
    elseif modal_kind(m) === :patterns
        _handle_patterns_key!(m, evt)
        return
    elseif modal_kind(m) === :sessions
        _handle_sessions_key!(m, evt)
        return
    elseif modal_kind(m) === :atelier
        _handle_atelier_key!(m, evt)
        return
    elseif modal_kind(m) === :outputs
        _handle_outputs_key!(m, evt)
        return
    elseif modal_kind(m) === :evolve
        _handle_evolve_key!(m, evt)
        return
    elseif modal_kind(m) === :palette
        _handle_palette_key!(m, evt)
        return
    end
    # Aide générée / modaux texte (tutoriel, explain…) : registre.
    dispatch!(((modal_scope(m), m),), evt)
    return
end

# ── Scopes des modaux ─────────────────────────────────────────────
const _MODAL_SCOPES = Dict{Symbol,Symbol}(
    :listing => :modal_text,
    :browse => :modal_browse, :synth_library => :modal_lib, :sccode => :modal_sccode,
    :snippets => :modal_snippets, :mixer => :modal_mixer, :patterns => :modal_patterns, :sessions => :modal_sessions, :atelier => :modal_atelier, :outputs => :modal_outputs, :evolve => :modal_evolve, :palette => :modal_palette,
    :help => :modal_help,
)
"""
    modal_scope(m) -> Symbol

Scope du registre pour le modal ouvert (`:modal_text` pour les modaux à
défilement : guide, tutoriel, explain…). `:none` si aucun modal.
"""
modal_scope(m::RessacApp) = modal_kind(m) === :none ? :none : get(_MODAL_SCOPES, modal_kind(m), :modal_text)

# Entrées communes à tous les modaux (documentaires : la navigation j/k
# et la fermeture Esc/q sont gérées par la liste Tachikoma et par chaque
# handler, qui pèle d'abord sa recherche).
"""
    _modal_hint_text(m, scope; max_width=90) -> String

`title_right` d'un modal : ses bindings `hint` + « ? aide », générés.
"""
function _modal_hint_text(m::RessacApp, scope::Symbol; max_width::Int = 90)
    txt = hint_text(((scope, m),); max_width = max_width)
    lookup(scope, "?") === nothing || return txt          # le scope a déjà sa touche ?
    return isempty(txt) ? "? aide" : txt * " · ? aide"
end

function _bind_modal_common!(scope::Symbol; nav::Bool = true)
    nav && bind!(scope, ["j", "k", "↓", "↑"], "naviguer"; group = :nav, hint = false)
    bind!(scope, ["Esc", "q"], "fermer"; group = :nav, hint = false)
    bind!(scope, "?", "aide"; group = :help, action = _open_help!)
end

scope!(:modal_text, "Texte (guide, tutoriel, explication)"; layer = :modal)
mixin_scroll_nav!(:modal_text, m -> m.modal_text.view; up_when = _always)
bind!(:modal_text, ["Esc", "q"], "fermer"; group = :nav,
      action = m -> (_close_modal!(m); _scroll_top!(m.modal_text.view)))

"""
    _render_modal!(m, area, buf)

Draw a centered modal box over the rendered scene. Pulls the line
vector from `_modal_lines(m)` into the ScrollPane `m.modal_text.view`, which
scrolls, clips and draws its bar.
"""
function _render_modal!(m::RessacApp, area::TK.Rect, buf::TK.Buffer)
    lines = _modal_lines(m)
    isempty(lines) && return
    title = modal_kind(m) === :synth_guide ? "SYNTH GUIDE" :
            modal_kind(m) === :dsl_guide   ? "DSL GUIDE" :
            modal_kind(m) === :explain     ? "EXPLAIN" :
            modal_kind(m) === :listing     ? m.modal_text.listing_title : "INFO"
    inner = _render_modal_block!(buf, area;
        title = title,
        title_right = _modal_hint_text(m, :modal_text),
        w_max = 100,
        h_target = min(length(lines) + 2, area.height - 4))
    TK.set_content!(m.modal_text.view, [_guide_spans(l) for l in lines])
    TK.render(m.modal_text.view, inner, buf)
end

"""
    _render_modal_block!(buf, area; title, title_right="", w_max=100, h_target=20) -> Rect

Center a bordered modal inside `area`. Clears the inner rect first so
the underlying editor / panes don't bleed through, then draws a
`TK.Block` with rounded corners + accent border. Returns the inner
`Rect` so the caller can pour content into it without computing
offsets.

The right-aligned title is the conventional spot for the help line
("j/k scroll · q close" etc.) — keep it short so it never collides
with the left title on narrow terminals.
"""
function _render_modal_block!(buf::TK.Buffer, area::TK.Rect;
                              title::AbstractString,
                              title_right::AbstractString = "",
                              w_min::Int = 40, w_max::Int = 100,
                              h_target::Int = 20)
    aw, ah = area.width, area.height
    box_w = clamp(w_max, w_min, max(w_min, aw - 4))
    box_h = clamp(h_target, 8, max(8, ah - 4))
    box_x = area.x + max(0, (aw - box_w) ÷ 2)
    box_y = area.y + max(0, (ah - box_h) ÷ 2)
    rect = TK.Rect(box_x, box_y, box_w, box_h)
    inner = _inner_rect(rect)
    # La fenêtre recouvre tout son rectangle (rien de ce qui est dessous ne
    # la traverse), prend le fond de ce qui flotte, et s'ouvre par une bande
    # de titre. Pas de cadre : le fond la détache du reste, déjà éteint.
    p = _ui()
    _clear_rect!(buf, rect)
    _surface!(rect, p.s2)
    # Les touches d'une fenêtre sont dans la ligne d'état, une seule fois :
    # la bande ne porte que son nom.
    _band!(buf, rect.x, rect.y, rect.width, String(title); focus = p.o, bg = p.s3)
    return inner
end

"""
    _scroll_to_show(cursor, total, body_h, scroll) -> Int

Updated scroll offset so that `cursor` (1-based) is visible inside the
window `[scroll+1, scroll+body_h]`. "Scroll-as-needed" semantics — if
cursor is already in view, leaves `scroll` alone (no jumpy
re-centering on every keystroke). When forced to move, scrolls just
enough to bring the cursor to the nearest edge of the window.

Result is clamped to `[0, max(0, total - body_h)]` so the window
never reveals empty rows past the end of a short list.

Pure helper — used by every list-style modal (browse / lib) to keep
the cursor visible as the user j/k's past the bottom of the viewport.
"""
function _scroll_to_show(cursor::Int, total::Int, body_h::Int, scroll::Int)
    body_h <= 0 && return 0
    new_scroll = scroll
    if cursor < new_scroll + 1
        new_scroll = max(0, cursor - 1)
    elseif cursor > new_scroll + body_h
        new_scroll = cursor - body_h
    end
    return clamp(new_scroll, 0, max(0, total - body_h))
end

"""
    _open_modal!(m, kind)

L'entrée commune des modales : ouvre `ModalMode(kind)` à la place de la
modale ouverte (on retrouvera en la fermant le mode d'en dessous, MODUL ou
piano par exemple) et remet en haut le
défilement du texte (`modal_view`) et celui des modales à curseur
(`modal_scroll`). Chaque modale remet ensuite son propre état (picker,
liste, requête).
"""
function _open_modal!(m::RessacApp, kind::Symbol)
    m.mode = ModalMode(kind, _below_modals(m.mode))
    m.modal_text.scroll = 0
    _scroll_top!(m.modal_text.view)
    return nothing
end

# ── Aide `?` — générée depuis le registre ─────────────────────────
# `?` ouvre l'aide du CONTEXTE : la pane focalisée d'abord (ou le modal
# ouvert), puis le global, puis l'éditeur. Tab montre toutes les
# sections. L'aide s'ouvre par-dessus un modal et le restaure à la
# fermeture. `?` / Esc / q ferment.

# Le mode sous l'aide quand elle est ouverte ; sinon le mode courant (celui
# sur lequel elle va s'ouvrir).
_help_under(m::RessacApp) = (mode = m.mode; mode isa ModalMode && mode.kind === :help ? mode.ret : mode)

"""
    _help_scopes(m) -> Vector{Symbol}

Sections de l'aide pour le contexte courant (ou toutes si `help_expanded`).
"""
function _help_scopes(m::RessacApp)
    m.help.expanded && return scopes_for_mode(_workspace_mode(m))
    under = _help_under(m)
    if under isa ModalMode                           # aide ouverte depuis un modal
        return Symbol[get(_MODAL_SCOPES, under.kind, :modal_text), :modal_help]
    end
    layers, _ = _visible_layers(m)
    out = Symbol[]
    for (sc, _) in layers
        sc in out || push!(out, sc)
    end
    # la section du mode juste après celle de la pane : ce sont les gestes
    # qu'on cherche d'abord
    i = findfirst(sc -> scope_layer(sc) === :mode, out)
    if i !== nothing && i > 2
        sc = out[i]; deleteat!(out, i); insert!(out, 2, sc)
    end
    # ce qui s'ouvre d'une touche depuis là : le leader, le visuel,
    # l'insertion, le mode pane, l'aide
    mode = _workspace_mode(m)
    mode === :explore || (sc = _leader_scope(m); sc in out || push!(out, sc))
    if _focused_pane_impl(m) isa EditorPane
        for sc in (:visual, :insert)
            sc in out || push!(out, sc)
        end
    end
    for sc in (:pane_mode, :modal_help)
        sc in out || push!(out, sc)
    end
    return out
end

# Scopes dont la cible des prédicats est une PANE (pas l'app) : ceux de
# la couche pane, hors l'éditeur et ses rôles (cible : l'app).
_pane_target_scope(s::Symbol) = scope_layer(s) === :pane && !(s in (:editor, :patterns, :synth))

# Cible des prédicats `when` d'un scope : la pane focalisée pour son
# propre scope, l'app pour les scopes app ; un scope de pane non
# focalisée n'a pas de cible (ses entrées ne sont pas grisées).
function _help_targets(m::RessacApp)
    t = Dict{Symbol,Any}()
    pane = _focused_pane_impl(m)
    if pane !== nothing && pane_scope(pane) !== :none
        t[pane_scope(pane)] = pane
    end
    for s in _SCOPE_ORDER
        (haskey(t, s) || _pane_target_scope(s)) || (t[s] = m)
    end
    return t
end

function _open_help!(m::RessacApp)
    modal_kind(m) === :help && return
    m.help.expanded = false
    m.help.scopes = _help_scopes(m)       # le contexte d'avant l'aide
    m.mode = ModalMode(:help, m.mode)     # par-dessus une modale, MODUL, le normal…
    _scroll_top!(m.modal_text.view)
    return
end

function _close_help!(m::RessacApp)
    mode = m.mode
    mode isa ModalMode && mode.kind === :help && (m.mode = mode.ret)
    _scroll_top!(m.modal_text.view)
    return
end


"""
    _help_lines(m) -> Vector{Tuple{String,Symbol}}

Lignes (texte, style) de l'aide : sections du registre puis la
référence statique (_GUIDE_REFERENCE_LINES). Styles : :title, :group,
:row, :dim, :note, :ref.
"""
# Les entrées de l'aide : (genre, touches, libellé). Les touches sont
# vides hors des lignes de raccourci.
function _help_entries(m::RessacApp)
    out = Tuple{Symbol,String,String}[]
    secs = help_sections(m.help.scopes; targets = _help_targets(m))
    for sec in secs
        push!(out, (:title, "", "▸ " * sec.title))
        kw = 0
        for g in sec.groups, r in g.rows
            kw = max(kw, textwidth(r.keys))
        end
        kw = min(kw, 22)
        for g in sec.groups
            push!(out, (:group, "", "  " * g.title))
            for r in g.rows
                push!(out, (r.dim ? :dim : :row, "    " * rpad(r.keys, kw), "  " * r.label))
            end
        end
        for n in sec.notes
            push!(out, (:note, "", "  " * n))
        end
        push!(out, (:row, "", ""))
    end
    push!(out, (:title, "", m.help.expanded ? "▸ Référence — tout $(_mode_label(_workspace_mode(m)))" :
                                              "▸ Référence   (Tab : toutes les touches de $(_mode_label(_workspace_mode(m))))"))
    for l in _GUIDE_REFERENCE_LINES
        push!(out, (startswith(l, "▓") ? :group : :ref, "", l))
    end
    return out
end

# La même chose en lignes de texte (tests, recherche).
_help_lines(m::RessacApp) = [(keys * label, kind) for (kind, keys, label) in _help_entries(m)]

# La ligne écran d'une entrée : touche en accent, libellé en texte, la
# référence colorée comme un guide.
function _help_spans(kind::Symbol, keys::String, label::String)
    kind === :ref && return _guide_spans(label)
    (kind === :row || kind === :dim) && return TK.Span[
        TK.Span(keys, TK.tstyle(:accent, bold = kind === :row)),
        TK.Span(label, kind === :dim ? TK.tstyle(:text_dim) : TK.tstyle(:text))]
    return _span_line(label, _help_style(kind))
end

function _render_help_modal!(m::RessacApp, area::TK.Rect, buf::TK.Buffer)
    entries = _help_entries(m)
    # Sur un écran large, l'aide se lit en colonnes (jusqu'à trois) : on en
    # voit trois fois plus d'un coup d'œil. Les touches de défilement
    # avancent dans la même liste ; la bande dit où l'on en est.
    box_w = clamp(150, 40, max(40, area.width - 4))
    ncol = clamp((box_w - 2) ÷ 46, 1, 3)
    max_h = max(4, area.height - 6)
    inner = _render_modal_block!(buf, area;
        title = "AIDE",
        title_right = _modal_hint_text(m, :modal_help),
        w_max = ncol > 1 ? 150 : 100,
        h_target = min(cld(length(entries), ncol) + 4, max_h + 2))
    lines = [_help_spans(kind, keys, label) for (kind, keys, label) in entries]
    TK.set_content!(m.modal_text.view, lines)        # la liste reste la source du défilement
    if ncol == 1
        TK.render(m.modal_text.view, inner, buf)
        return
    end
    # La liste est rendue d'abord : c'est elle qui tient la molette et la
    # barre de défilement (sa dernière colonne). Les colonnes la recouvrent.
    TK.render(m.modal_text.view, inner, buf)
    _clear_rect!(buf, TK.Rect(inner.x, inner.y, inner.width - 1, inner.height))
    n = length(entries)
    start = clamp(m.modal_text.view.offset + 1, 1, max(1, n))
    colw = (inner.width - 1) ÷ ncol
    col = 1; y = 0; last_shown = start - 1
    for i in start:n
        kind = entries[i][1]
        # Une colonne finie, ou un titre qui resterait seul en bas : colonne suivante.
        if y >= inner.height || (kind in (:title, :group) && y >= inner.height - 2)
            col += 1; y = 0
            col > ncol && break
        end
        last_shown = i
        (y == 0 && isempty(lines[i])) && continue      # pas de ligne vide en tête de colonne
        _md_draw_line!(buf, inner.x + (col - 1) * colw, inner.y + y, lines[i], colw - 2)
        y += 1
    end
    # Où l'on en est, à droite de la bande de titre.
    if start > 1 || last_shown < n
        ui = _ui()
        note = "$(start)–$(last_shown) sur $(n) · j k défilent"
        TK.set_string!(buf, inner.x + inner.width - textwidth(note), inner.y - 1, note, TK.Style(fg = ui.n, bg = ui.s3))
    end
    return
end

_help_style(kind::Symbol) =
    kind === :title ? TK.tstyle(:accent, bold = true) :
    kind === :group ? TK.tstyle(:title, bold = true) :
    kind === :dim   ? TK.tstyle(:text_dim) :
    kind === :note  ? TK.tstyle(:text_dim) :
                      TK.tstyle(:text)

_help_last(m::RessacApp) = _scroll_last(m.modal_text.view)
scope!(:modal_help, "Aide"; layer = :modal)
mixin_scroll_nav!(:modal_help, m -> m.modal_text.view; up_when = _always)
bind!(:modal_help, "Tab", "toutes les sections ⟷ contexte"; short = "tout", group = :help,
      action = m -> (m.help.expanded = !m.help.expanded; m.help.scopes = _help_scopes(m); _scroll_top!(m.modal_text.view)))
bind!(:modal_help, ["?", "Esc", "q"], "fermer l'aide"; short = "fermer", group = :help, action = _close_help!)

# ── Wiki des touches (docs/wiki/04-keys.md), généré ──────────────
"""
    keys_wiki_markdown() -> String

La page « Touches » du wiki, générée depuis le registre : une section
par mode puis par scope (`scopes_for_mode`), un tableau par groupe, puis les
notes du scope. `scripts/gen_keys_wiki.jl` l'écrit dans
docs/wiki/04-keys.md ; un test échoue si la page diverge.
"""
function keys_wiki_markdown()
    io = IOBuffer()
    println(io, "# Touches")
    println(io)
    println(io, "Page générée depuis le registre de bindings (`src/keymap.jl`, ",
                "`src/app_keymap.jl` et les scopes des panes/modaux) par ",
                "`scripts/gen_keys_wiki.jl` — ne pas éditer à la main. Dans l'app, ",
                "`?` ouvre la même chose pour le contexte courant, `Tab` tout le mode.")
    println(io)
    println(io, "Notation : `Space d` = Space puis d · `Ctrl-w s` = Ctrl-w puis s · ",
                "`g t` = g puis t. Les touches séparées par ` / ` sont des synonymes.")
    println(io)
    println(io, "Une touche descend les couches actives — transitoire (saisie, leader, mode pane…), ",
                "modale, pane focalisée, **mode** (PLAY · DESIGN · EXPLORE), partout — jusqu'à la ",
                "première qui la connaît. Les gestes d'un mode valent quelle que soit la pane.")
    section(sec) = begin
        println(io)
        println(io, "### ", sec.title)
        for g in sec.groups
            println(io)
            println(io, "**", g.title, "**")
            println(io)
            println(io, "| Touche | Action |")
            println(io, "|---|---|")
            for r in g.rows
                println(io, "| `", replace(r.keys, "|" => "\\|"), "` | ", r.label, " |")
            end
        end
        if !isempty(sec.notes)
            println(io)
            println(io, "```")
            foreach(n -> println(io, n), sec.notes)
            println(io, "```")
        end
    end
    everywhere = Symbol[s for s in _SCOPE_ORDER if scope_modes(s) == _ALL_MODES && !isempty(bindings(s))]
    for mode in _ALL_MODES
        println(io)
        println(io, "## ", _mode_label(mode))
        own = Symbol[s for s in scopes_for_mode(mode) if !(s in everywhere)]
        foreach(section, help_sections(own))
    end
    println(io)
    println(io, "## Partout")
    rank = Dict(:mode => 1, :global => 2, :pane => 3, :transient => 4, :modal => 5)
    sort!(everywhere; by = s -> rank[scope_layer(s)], alg = Base.Sort.MergeSort)
    foreach(section, help_sections(everywhere))
    return String(take!(io))
end
