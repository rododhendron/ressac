# src/modal_evolve.jl
# Modal « VARIATIONS » — on part du bloc sous le curseur, on écoute des
# variantes, on verrouille celles qui plaisent et on relance depuis
# elles. Ce qu'on garde s'écrit dans le buffer ou se range d'une touche.

const _EVOLVE_SLOT = 64        # slot d'écoute, hors des seize premiers

function _open_evolve_modal!(m::RessacApp)
    seed = _block_under_cursor(m)
    if seed === nothing || isempty(strip(seed)) || pattern_slot(seed) === nothing
        _push_app_log!(m, "[WARN] :vary — pose le curseur sur un bloc @dN à faire varier")
        return
    end
    m.evolve.seed = strip(String(seed))
    m.evolve.locked = String[]
    m.evolve.gen = 1
    m.evolve.list.selected = 1; m.evolve.list.offset = 0
    _evolve_breed!(m)
    _open_modal!(m, :evolve)
    _push_app_log!(m, "[INFO] variations — Espace écoute · l verrouille · r relance · Entrée remplace le bloc · K range")
end

"""
    _evolve_breed!(m)

Remplit la liste de candidats depuis les graines : les verrouillés s'ils
existent, sinon le bloc de départ.
"""
function _evolve_breed!(m::RessacApp)
    seeds = isempty(m.evolve.locked) ? String[m.evolve.seed] :
            vcat(m.evolve.locked, m.evolve.seed)
    kept = copy(m.evolve.locked)
    fresh = evolve_patterns(seeds, max(1, m.evolve.count - length(kept)); rng = m.evolve.rng)
    m.evolve.items = vcat(kept, fresh)
    _evolve_sync!(m)
    if isempty(m.evolve.items)
        # Aucune variante n'a survécu à la validation : c'est presque
        # toujours que le bloc de départ lui-même ne s'évalue pas.
        why = valid_pattern_code(m.evolve.seed) ? "aucune variante valide n'est sortie" :
              "le bloc de départ ne s'évalue pas — corrige-le puis relance"
        _push_app_log!(m, "[WARN] variations : $why")
    end
    return m.evolve.items
end

_evolve_is_locked(m::RessacApp, code::AbstractString) = code in m.evolve.locked

# Pose les candidats dans la liste : cadenas et vert pour les verrouillés.
function _evolve_sync!(m::RessacApp)
    lst = m.evolve.list
    lst.items = [TK.ListItem((_evolve_is_locked(m, c) ? "🔒 " : "   ") * c,
                             _evolve_is_locked(m, c) ? TK.tstyle(:success) : TK.tstyle(:text))
                 for c in m.evolve.items]
    lst.selected = clamp(lst.selected, 1, max(1, length(m.evolve.items)))
    return
end

_evolve_cur(m::RessacApp) =
    (i = m.evolve.list.selected; 1 <= i <= length(m.evolve.items) ? m.evolve.items[i] : nothing)

function _evolve_toggle_lock!(m::RessacApp)
    code = _evolve_cur(m)
    code === nothing && return
    if code in m.evolve.locked
        filter!(!=(code), m.evolve.locked)
    else
        push!(m.evolve.locked, code)
    end
    _evolve_sync!(m)
end

# Joue le candidat sur un slot d'écoute dédié, sans toucher aux slots joués.
function _evolve_preview!(m::RessacApp)
    code = _evolve_cur(m)
    code === nothing && return
    sched = live_scheduler()
    sched === nothing && return
    try
        ex = Meta.parse(retarget_pattern(code, _EVOLVE_SLOT))
        Core.eval(player_module(), ex)
        _push_app_log!(m, "[INFO] variation sur d$(_EVOLVE_SLOT) — Espace pour la suivante, x coupe l'écoute")
    catch err
        _push_app_log!(m, "[ERROR] variation : $(sprint(showerror, err))")
    end
end

function _evolve_stop_preview!(m::RessacApp)
    sched = live_scheduler()
    sched === nothing && return
    unset_pattern!(sched, Symbol("d", _EVOLVE_SLOT))
end

# Remplace le bloc de départ par le candidat, dans le buffer.
function _evolve_accept!(m::RessacApp)
    code = _evolve_cur(m)
    code === nothing && return
    ed = _active_editor(m)
    ed === nothing && return
    _evolve_stop_preview!(m)
    slot = something(pattern_slot(m.evolve.seed), 1)
    final = retarget_pattern(code, slot)
    lines = collect(String, split(TK.text(ed), '\n'; keepempty = true))
    head_rx = Regex("^\\s*@d$(slot)\\b")
    idx = findfirst(l -> match(head_rx, l) !== nothing, lines)
    row = if idx === nothing
        push!(lines, final); length(lines)
    else
        (a, b) = _logical_block_range(lines, idx)
        splice!(lines, a:max(b, a), split(final, '\n'))
        a
    end
    _edit_text!(ed, join(lines, '\n'))
    ed.cursor_row = clamp(row, 1, length(ed.lines))
    ed.cursor_col = 0
    _close_modal!(m)
    _push_app_log!(m, "[INFO] variation posée sur d$slot")
    _eval_current_line!(m)
end

# Range le candidat dans la bibliothèque, sous un nom dérivé.
function _evolve_keep!(m::RessacApp)
    code = _evolve_cur(m)
    code === nothing && return
    base = "var-" * Dates.format(Dates.now(), "HHMMSS")
    try
        e = save_pattern!(base, code; tags = ["variation"])
        _push_app_log!(m, "[INFO] variation rangée sous « $(e.name) » — :recall $(e.name) la rappelle")
    catch err
        _push_app_log!(m, "[ERROR] :keep — $(sprint(showerror, err))")
    end
end

function _handle_evolve_key!(m::RessacApp, evt::TK.KeyEvent)
    if evt.key === :escape || evt.char == 'q'
        _evolve_stop_preview!(m)
        _close_modal!(m)
        return
    end
    dispatch!(((:modal_evolve, m),), evt) && return
    return
end

function _render_evolve_modal!(m::RessacApp, area::TK.Rect, buf::TK.Buffer)
    items = m.evolve.items
    n = length(items)
    inner = _render_modal_block!(buf, area;
        title = "VARIATIONS · génération $(m.evolve.gen)",
        title_right = _modal_hint_text(m, :modal_evolve),
        w_max = 120,
        h_target = max(14, min(area.height - 4, n + 8)))
    inner.width < 24 && return
    lock_txt = "$(length(m.evolve.locked)) verrouillée$(length(m.evolve.locked) == 1 ? "" : "s")"
    TK.set_string!(buf, inner.x, inner.y,
                   first(rpad("départ : " * m.evolve.seed, max(0, inner.width - textwidth(lock_txt))),
                         max(0, inner.width - textwidth(lock_txt))),
                   TK.tstyle(:text_dim))
    TK.set_string!(buf, inner.x + inner.width - textwidth(lock_txt), inner.y,
                   lock_txt, TK.tstyle(:text_dim))
    _evolve_sync!(m)
    TK.render(m.evolve.list, TK.Rect(inner.x, inner.y + 2, inner.width, inner.height - 2), buf)
end

# ── Registre de touches ────────────────────────────────────────────
scope!(:modal_evolve, "Variations de pattern"; layer = :modal, modes = (:play,))
bind!(:modal_evolve, ["Space", "K"], "écouter"; short = "écouter", group = :audio,
      action = m -> _evolve_preview!(m))
bind!(:modal_evolve, "l", "verrouiller / relâcher"; short = "verrouiller", group = :edit,
      action = m -> _evolve_toggle_lock!(m))
bind!(:modal_evolve, "r", "relancer depuis les verrouillées"; short = "relancer", group = :edit,
      action = m -> (m.evolve.gen += 1; _evolve_breed!(m)))
bind!(:modal_evolve, "Enter", "remplacer le bloc"; short = "remplacer", group = :edit,
      action = m -> _evolve_accept!(m))
bind!(:modal_evolve, "s", "ranger dans la bibliothèque"; short = "ranger", group = :file,
      action = m -> _evolve_keep!(m))
bind!(:modal_evolve, "x", "couper l'écoute"; group = :audio, hint = false,
      action = m -> _evolve_stop_preview!(m))
mixin_list_nav!(:modal_evolve, (m, key) -> _list_nav!(m.evolve.list, key))
_bind_modal_common!(:modal_evolve; nav = false)
