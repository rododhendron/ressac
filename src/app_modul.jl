# src/app_modul.jl
# Le mode MODUL : moduler au clavier, dans le texte. Chaque drone tenu
# montre ses réglettes sous son bloc `@synth` (ou sous son slot), chaque
# `@link` sous sa ligne. `gm` y entre : j/k passent d'une réglette à
# l'autre à travers tous les drones, h/l modulent, [ ] changent le pas,
# b lie un bouton MIDI. Les registres sont dans mod_links.jl.

"""
    ModGroup

Ce qui s'ouvre sous une ligne du texte : les réglettes d'un drone
(`:drone`) ou celle d'un lien (`:link`). `row` : la ligne sous laquelle
il s'ouvre.
"""
struct ModGroup
    kind::Symbol
    name::Symbol
    row::Int
    addrs::Vector{String}
end

_link_row(lines, name::Symbol) =
    findfirst(l -> occursin(Regex("^\\s*@link[\\s(]+:" * String(name) * "\\b"), String(l)), lines)
_cc_row(lines, b::CCBinding) =
    findfirst(l -> (s = String(l); occursin(Regex("^\\s*@cc[\\s(]+" * string(b.num) * "\\b"), s) && occursin(b.target, s)), lines)

"""
    _modul_groups(m, ed) -> Vector{ModGroup}

Les liens et les drones qui ont une place dans le texte, dans l'ordre des
lignes. Un drone d'éditeur s'ouvre sous son bloc `@synth`, un drone de
slot sous son slot.
"""
function _modul_groups(m::RessacApp, ed::TK.CodeEditor)
    gs = ModGroup[]
    for l in link_list()
        r = _link_row(ed.lines, l.name)
        r === nothing && continue
        push!(gs, ModGroup(:link, l.name, _logical_block_range(ed.lines, r)[2], [String(l.name)]))
    end
    slots = nothing
    for d in drone_list()
        row = if d.origin === :editor
            b = _sound_block_named(ed.lines, String(d.id))
            b === nothing ? nothing : b.last_row
        else
            slots === nothing && (slots = _slot_lines(m))
            i = findfirst(s -> s.slot === d.id, slots)
            i === nothing ? nothing : slots[i].last_row
        end
        row === nothing && continue
        push!(gs, ModGroup(:drone, d.id, row, [mod_address(d.id, k) for k in d.names]))
    end
    return sort!(gs; by = g -> g.row)
end

function _modul_addrs(m::RessacApp)
    ed = _patterns_editor(m)
    ed === nothing && return String[]
    out = String[]
    foreach(g -> append!(out, g.addrs), _modul_groups(m, ed))
    return out
end

# « son.argument » → (drone, argument) vivants ; « nom » → le lien.
function _modul_resolve(addr::AbstractString)
    dot = findlast('.', addr)
    if dot === nothing
        l = link_get(Symbol(addr))
        return l === nothing ? nothing : (:link, l, :_)
    end
    d = drone_get(Symbol(addr[1:prevind(addr, dot)]))
    key = Symbol(addr[nextind(addr, dot):end])
    (d === nothing || !(key in d.names)) && return nothing
    return (:arg, d, key)
end

# ── La géométrie des rangées ─────────────────────────────────────────
const _MOD_GAUGE = 7
const _MOD_VALW = 5
_mod_namew(d::Drone) = clamp(maximum(k -> length(String(k)), d.names; init = 4), 4, 8)
_mod_cellw(d::Drone) = _mod_namew(d) + 1 + _MOD_VALW + 1 + _MOD_GAUGE + 1 + 2
_mod_percol(d::Drone, width::Int) = max(1, (width + 1) ÷ (_mod_cellw(d) + 1))
# Dans une cellule de cinq caractères : « 2378 », « 0.833 ».
_mod_cell_num(v::Float64) = abs(v) >= 100 ? string(round(Int, v)) : _mod_num(round(v; sigdigits = 3))

# Combien de rangées le groupe prend. Le drone qui a la réglette tenue en
# prend une de plus : son pas, ses boutons.
function _modul_rows(m::RessacApp, g::ModGroup, width::Int)
    g.kind === :link && return 1
    d = drone_get(g.name)
    (d === nothing || isempty(d.names)) && return 0
    n = cld(length(d.names), _mod_percol(d, width))
    return (modul_state(m) !== nothing && modul_state(m).target in g.addrs) ? n + 1 : n
end

# ── Le rendu ─────────────────────────────────────────────────────────

# La trace des dernières valeurs posées par le pattern, en barres.
const _DR_SPARK = ('▁', '▂', '▃', '▄', '▅', '▆', '▇', '█')
function _dr_sparkline(vals::Vector{Float64}, width::Int)
    (isempty(vals) || width < 2) && return ""
    v = vals[max(1, end - width + 1):end]
    lo, hi = minimum(v), maximum(v)
    span = hi - lo
    return String([span <= 0 ? '▄' : _DR_SPARK[clamp(1 + round(Int, 7 * (x - lo) / span), 1, 8)] for x in v])
end

# La valeur par rapport au défaut (┼) : une octave de part et d'autre pour
# une fréquence, une fois le défaut sinon.
function _mod_gauge(cur::Float64, default::Float64, w::Int)
    r = _arg_is_log(cur, default) ? clamp(log2(cur / default), -1.0, 1.0) :
        clamp((cur - default) / (default == 0 ? 1.0 : abs(default)), -1.0, 1.0)
    mid = (w + 1) ÷ 2
    pos = clamp(mid + round(Int, r * (mid - 1)), 1, w)
    (pos == mid && cur != default) && (pos += cur > default ? 1 : -1)
    c = fill('─', w); c[mid] = '┼'; c[pos] = '●'
    return c
end

_cc_text(b::CCBinding) = "◉ cc $(b.num) $(b.kind)" * (isnan(b.lo) ? "" : " $(_mod_num(b.lo))–$(_mod_num(b.hi))")

"""
    _render_modul_rows!(m, buf, ed, mods, rowy, x0, right, top, bottom)

Dessine les réglettes dans les rangées ouvertes pour elles. `mods` : les
groupes et combien de rangées les précèdent sous leur ligne.
"""
function _render_modul_rows!(m::RessacApp, buf::TK.Buffer, ed::TK.CodeEditor, mods, rowy, x0::Int, right::Int, top::Int, bottom::Int)
    p = _ui(); ms = modul_state(m)
    width = right - x0 + 1
    st(fg; bold = false) = TK.Style(fg = fg, bg = p.bg, bold = bold)
    function put!(x, y, s, sty)
        (top <= y <= bottom && x <= right) || return x + length(s)
        TK.set_string!(buf, x, y, first(s, right - x + 1), sty)
        return x + length(s)
    end
    for (g, off) in mods
        y = rowy(g.row) + 1 + off
        n = _modul_rows(m, g, width)
        for yy in y:(y + n - 1), x in (x0 - 2):right
            top <= yy <= bottom && TK.set_char!(buf, x, yy, ' ', TK.Style(bg = p.bg))
        end
        put!(x0 - 2, y, "╰", st(p.x))
        held = ms !== nothing && ms.target in g.addrs
        if g.kind === :link
            l = link_get(g.name)
            l === nothing && continue
            addr = String(l.name)
            push!(m.screen.modul_hits, (y, x0, right, addr))
            x = put!(x0, y, addr, held ? st(p.o; bold = true) : st(p.d)) + 2
            val = (held && ms.value_edit) ? "= $(ms.value_buf)▏" : l.matrix ? "col $(l.pos)" : _mod_num(l.domain[l.pos])
            x = put!(x, y, rpad(val, 8), held ? st(p.o; bold = true) : l.moved ? st(p.tx) : st(p.n)) + 1
            w = 21; np = length(l.domain)
            at = np == 1 ? 1 : 1 + round(Int, (l.pos - 1) / (np - 1) * (w - 1))
            for i in 1:w
                put!(x + i - 1, y, i == at ? "●" : "─", i == at ? st(held ? p.o : l.moved ? p.tx : p.d; bold = true) : st(p.x))
            end
            x = put!(x + w + 2, y, "$(l.pos)/$(np)", st(p.n)) + 2
            for b in cc_for(addr)
                x = put!(x, y, _cc_text(b), st(p.tx)) + 2
            end
            (held && ms.learn) && put!(x, y, "◉ bouge un bouton…", st(p.v; bold = true))
            continue
        end
        d = drone_get(g.name)
        d === nothing && continue
        namew = _mod_namew(d); cw = _mod_cellw(d) + 1; per = _mod_percol(d, width)
        for (i, k) in enumerate(d.names)
            cx = x0 + ((i - 1) % per) * cw; cy = y + (i - 1) ÷ per
            addr = mod_address(d.id, k)
            on = ms !== nothing && ms.target == addr
            cur = d.values[k]; def = d.defaults[k]
            driven = drone_driven(d, k)
            push!(m.screen.modul_hits, (cy, cx, cx + cw - 2, addr))
            put!(cx, cy, rpad(first(String(k), namew), namew), on ? st(p.o; bold = true) : driven ? st(p.g) : st(p.d))
            val = (on && ms.value_edit) ? "=$(ms.value_buf)▏" : _mod_cell_num(cur)
            put!(cx + namew + 1, cy, rpad(first(val, _MOD_VALW), _MOD_VALW),
                 on ? st(p.o; bold = true) : driven ? st(p.g) : cur == def ? st(p.n) : st(p.tx))
            gx = cx + namew + 1 + _MOD_VALW + 1
            for (j, c) in enumerate(_mod_gauge(cur, def, _MOD_GAUGE))
                put!(gx + j - 1, cy, string(c), c == '●' ? st(on ? p.o : driven ? p.g : cur == def ? p.d : p.tx; bold = true) :
                                                c == '┼' ? st(p.n) : st(p.x))
            end
            mark = (isempty(cc_for(addr)) ? "" : "◉") * (isempty(links_of(d.id, k)) ? "" : "∞")
            isempty(mark) || put!(gx + _MOD_GAUGE + 1, cy, mark, st(p.n))
        end
        held || continue
        # La rangée de la réglette tenue : son pas, ses boutons.
        r = _modul_resolve(ms.target)
        (r === nothing || r[1] !== :arg) && continue
        yd = y + cld(length(d.names), per)
        cur = d.values[r[3]]; def = d.defaults[r[3]]
        x = put!(x0, yd, "pas", st(p.d)) + 2
        for (i, s) in enumerate(pas_labels(cur, def))
            sel = i == arg_pas(ms.target)
            x = put!(x, yd, sel ? "▸" * s * "◂" : " " * s * " ", sel ? st(p.o; bold = true) : st(p.n)) + 1
        end
        x += 2
        for b in cc_for(ms.target)
            x = put!(x, yd, _cc_text(b), st(p.tx)) + 2
        end
        ms.learn && (x = put!(x, yd, "◉ bouge un bouton…", st(p.v; bold = true)) + 2)
        drone_driven(d, r[3]) && put!(x, yd, "≈ " * _dr_sparkline(get(d.trail, r[3], Float64[]), 12), st(p.g))
    end
    return
end

# Ce que la ligne du bas dit de la réglette tenue : (texte, couleur) …
function _modul_status(m::RessacApp)
    ms = modul_state(m); p = _ui()
    out = Tuple{String,Any,Bool}[]
    ms.learn && return push!(out, ("bouge le bouton à lier", p.v, false))
    r = _modul_resolve(ms.target)
    r === nothing && return out
    if r[1] === :link
        l = r[2]
        push!(out, (l.matrix ? "col $(l.pos)" : _mod_num(l.domain[l.pos]), p.o, true))
        push!(out, ("$(l.pos)/$(length(l.domain))", p.n, false))
        k = _PAS_LINK[clamp(link_pas(ms.target), 1, 5)]
        push!(out, ("pas $(k) position$(k > 1 ? "s" : "")", p.d, false))
    else
        d, key = r[2], r[3]
        push!(out, (_mod_num(d.values[key]), p.o, true))
        push!(out, ("défaut $(_mod_num(d.defaults[key]))", p.n, false))
        push!(out, ("pas " * pas_labels(d.values[key], d.defaults[key])[clamp(arg_pas(ms.target), 1, 5)], p.d, false))
    end
    isempty(ms.count) || push!(out, ("×" * ms.count, p.o, true))
    return out
end

# ── Entrer, sortir, se déplacer ──────────────────────────────────────

# Le curseur du texte suit le groupe de la réglette tenue : la vue aussi.
function _modul_follow!(m::RessacApp)
    ed = _patterns_editor(m)
    (ed === nothing || modul_state(m) === nothing) && return
    for g in _modul_groups(m, ed)
        modul_state(m).target in g.addrs || continue
        ed.cursor_row = clamp(g.row, 1, length(ed.lines)); ed.cursor_col = 0
        return
    end
    return
end

"""
    _modul_enter!(m)

`gm` : entre dans le mode MODUL, sur la première réglette du groupe où est
le curseur (ou du suivant).
"""
function _modul_enter!(m::RessacApp)
    ed = _patterns_editor(m)
    ed === nothing && return
    gs = _modul_groups(m, ed)
    if isempty(gs)
        _push_app_log!(m, "[INFO] rien à moduler — D dans un son le tient en drone ; `@link :nom son.argument …` relie plusieurs réglettes")
        return
    end
    m.show.inline = true
    i = findfirst(g -> g.row >= ed.cursor_row, gs)
    g = gs[something(i, length(gs))]
    m.mode = ModulMode(ModulState(first(g.addrs)))
    _modul_follow!(m)
    return
end

_modul_exit!(m::RessacApp) = (_leave_mode!(m, ModulMode); nothing)

_modul_count(m::RessacApp) = (n = tryparse(Int, modul_state(m).count); n === nothing ? 1 : max(n, 1))

function _modul_move!(m::RessacApp, delta::Int)
    addrs = _modul_addrs(m)
    isempty(addrs) && return
    i = something(findfirst(==(modul_state(m).target), addrs), 1)
    modul_state(m).target = addrs[mod1(i + delta * _modul_count(m), length(addrs))]
    _modul_follow!(m)
end

function _modul_group!(m::RessacApp, delta::Int)
    ed = _patterns_editor(m)
    ed === nothing && return
    gs = _modul_groups(m, ed)
    isempty(gs) && return
    i = something(findfirst(g -> modul_state(m).target in g.addrs, gs), 1)
    modul_state(m).target = first(gs[mod1(i + delta, length(gs))].addrs)
    _modul_follow!(m)
end

# `steps` crans sur l'adresse, à son pas.
function _modul_nudge_addr!(addr::AbstractString, steps::Int)
    r = _modul_resolve(addr)
    r === nothing && return false
    if r[1] === :link
        l = r[2]
        link_move!(l, l.pos + steps * _PAS_LINK[clamp(link_pas(addr), 1, 5)])
    else
        d, key = r[2], r[3]
        drone_set!(d, key, drone_step(d.values[key], d.defaults[key], steps; pas = arg_pas(addr)))
    end
    return true
end

_modul_nudge!(m::RessacApp, steps::Int) = (_modul_nudge_addr!(modul_state(m).target, steps * _modul_count(m)); nothing)

function _modul_pas!(m::RessacApp, delta::Int)
    addr = modul_state(m).target
    cur = occursin('.', addr) ? arg_pas(addr) : link_pas(addr)
    _PAS[addr] = clamp(cur + delta, 1, 5)
    return
end

function _modul_reset!(m::RessacApp)
    r = _modul_resolve(modul_state(m).target)
    r === nothing && return
    r[1] === :link ? link_move!(r[2], 1) : drone_set!(r[2], r[3], r[2].defaults[r[3]])
    return
end

_modul_begin_value!(m::RessacApp) = (modul_state(m).value_edit = true; modul_state(m).value_buf = ""; nothing)

function _modul_commit_value!(m::RessacApp)
    ms = modul_state(m)
    v = tryparse(Float64, strip(ms.value_buf))
    ms.value_edit = false; ms.value_buf = ""
    r = _modul_resolve(ms.target)
    (v === nothing || r === nothing) && return
    if r[1] === :link
        l = r[2]
        link_move!(l, l.matrix ? round(Int, v) : argmin(abs.(l.domain .- v)))
    else
        drone_set!(r[2], r[3], v)
    end
    return
end

# ── Les boutons ──────────────────────────────────────────────────────

_modul_learn!(m::RessacApp) = (modul_state(m).learn = true; nothing)

function _modul_unbind!(m::RessacApp)
    n = cc_unbind!(modul_state(m).target)
    modul_state(m).learn = false
    _push_app_log!(m, n == 0 ? "[INFO] $(modul_state(m).target) : aucun bouton à délier dans midi.toml" :
                               "[INFO] $(modul_state(m).target) : $(n) bouton$(n > 1 ? "s" : "") délié$(n > 1 ? "s" : "")")
end

function _modul_kind!(m::RessacApp)
    k = cc_toggle_kind!(modul_state(m).target)
    modul_state(m).learn = false
    _push_app_log!(m, k === nothing ? "[INFO] $(modul_state(m).target) : aucun bouton lié — bouge-en un d'abord" :
                      "[INFO] $(modul_state(m).target) : boutons en $(k === :pot ? "potentiomètre à butée (pot)" : "encodeur sans fin (enc)")")
end

function _modul_escape!(m::RessacApp)
    modul_state(m).learn ? (modul_state(m).learn = false) : _modul_exit!(m)
    return
end

const _CC_HINTED = Ref(false)

"""
    _midi_cc!(m, ev)

Un bouton MIDI a bougé : en attente d'une liaison (`b`), il est lié à la
réglette tenue ; sinon il pilote ce à quoi il est lié.
"""
function _midi_cc!(m::RessacApp, ev)
    ms = modul_state(m)
    if ms !== nothing && ms.learn
        ms.learn = false
        fresh = cc_learn!(ev.num, ms.target)
        _push_app_log!(m, fresh ? "[INFO] bouton cc $(ev.num) lié à $(ms.target) (pot) — b puis t : encodeur ; sa plage : midi.toml, ou `@cc $(ev.num) $(ms.target) pot bas:haut` dans le texte" :
                                  "[INFO] bouton cc $(ev.num) : déjà lié à $(ms.target)")
        return
    end
    hit = cc_apply!(ev.num, ev.val, ev.chan)
    if isempty(hit) && !_CC_HINTED[] && !any(b -> b.num == ev.num, cc_bindings())
        _CC_HINTED[] = true
        _push_app_log!(m, "[INFO] bouton MIDI cc $(ev.num) reçu — gm puis b sur une réglette pour le lier")
    end
    return
end

# La molette sur une réglette la module, dans le mode ou non.
function _modul_wheel!(m::RessacApp, evt::TK.MouseEvent)
    i = findfirst(h -> h[1] == evt.y && h[2] <= evt.x <= h[3], m.screen.modul_hits)
    i === nothing && return false
    addr = m.screen.modul_hits[i][4]
    sign = evt.button === TK.mouse_scroll_up ? 1 : -1
    _modul_nudge_addr!(addr, sign * (evt.shift ? 6 : 1))
    modul_state(m) === nothing || (modul_state(m).target = addr)
    return true
end

"""
    _modul_tick!(m)

À chaque image : un lien ou un `@cc` dont la ligne a quitté le texte
s'en va (hors frappe) ; le mode suit ce qui reste à moduler, et se ferme
quand il n'y a plus rien.
"""
function _modul_tick!(m::RessacApp)
    ed = _patterns_editor(m)
    ed === nothing && return
    if ed.mode === :normal
        for l in link_list()
            _link_row(ed.lines, l.name) === nothing || continue
            link_remove!(l.name)
            _push_app_log!(m, "[INFO] lien $(l.name) retiré : sa ligne @link n'est plus dans le texte")
        end
        isempty(_CC_TEXT) || filter!(b -> _cc_row(ed.lines, b) !== nothing, _CC_TEXT)
    end
    ms = modul_state(m)
    ms === nothing && return
    addrs = _modul_addrs(m)
    ms.target in addrs && return
    if isempty(addrs)
        _leave_mode!(m, ModulMode)
        _push_app_log!(m, "[INFO] MODUL fermé : plus rien à moduler")
    else
        ms.target = first(addrs); ms.learn = false; ms.value_edit = false
        _modul_follow!(m)
    end
    return
end

# ── Le clavier ───────────────────────────────────────────────────────

# Avant le registre : la saisie d'une valeur, et le compte (« 8 » avant l).
function _modul_engine!(m::RessacApp, evt::TK.KeyEvent)
    ms = modul_state(m)
    ms === nothing && return false
    ch = evt.char; k = evt.key
    if ms.value_edit
        if k === :enter || ch == '\r'
            _modul_commit_value!(m)
        elseif k === :escape
            ms.value_edit = false; ms.value_buf = ""
        elseif k === :backspace || ch == '\b' || ch == '\x7f'
            isempty(ms.value_buf) || (ms.value_buf = ms.value_buf[1:prevind(ms.value_buf, lastindex(ms.value_buf))])
        elseif ch isa Char && (isdigit(ch) || ch in ('.', '-', 'e', 'E'))
            ms.value_buf *= ch
        end
        return true
    end
    if !ms.learn && ch isa Char && isdigit(ch) && (ch != '0' || !isempty(ms.count))
        length(ms.count) < 3 && (ms.count *= ch)
        return true
    end
    return false
end

_km_modul(m) = modul_state(m) !== nothing && !modul_state(m).learn
_km_modul_learn(m) = modul_state(m) !== nothing && modul_state(m).learn

scope!(:modul, "Moduler (gm) : drones, liens, boutons"; layer = :transient, modes = (:play, :design))
bind!(:modul, ["l", "→"], "moduler + (8l : huit crans)"; short = "moduler", group = :edit, when = _km_modul, repeat = true,
      action = m -> _modul_nudge!(m, +1))
bind!(:modul, ["h", "←"], "moduler −"; group = :edit, hint = false, when = _km_modul, repeat = true,
      action = m -> _modul_nudge!(m, -1))
bind!(:modul, "L", "moduler + (six crans)"; group = :edit, hint = false, when = _km_modul, repeat = true,
      action = m -> _modul_nudge!(m, +6))
bind!(:modul, "H", "moduler − (six crans)"; group = :edit, hint = false, when = _km_modul, repeat = true,
      action = m -> _modul_nudge!(m, -6))
bind!(:modul, ["j", "↓"], "réglette suivante (à travers tous les drones)"; short = "réglette", group = :nav, when = _km_modul,
      repeat = true, action = m -> _modul_move!(m, +1))
bind!(:modul, ["k", "↑"], "réglette précédente"; group = :nav, hint = false, when = _km_modul, repeat = true,
      action = m -> _modul_move!(m, -1))
bind!(:modul, "Tab", "drone ou lien suivant"; short = "suivant", group = :nav, hint = false, when = _km_modul,
      action = m -> _modul_group!(m, +1))
bind!(:modul, "S-Tab", "drone ou lien précédent"; group = :nav, hint = false, when = _km_modul,
      action = m -> _modul_group!(m, -1))
bind!(:modul, "]", "un cran plus gros ([ : plus fin)"; short = "pas", group = :edit, when = _km_modul, action = m -> _modul_pas!(m, +1))
bind!(:modul, "[", "un cran plus fin"; group = :edit, hint = false, when = _km_modul, action = m -> _modul_pas!(m, -1))
bind!(:modul, "=", "saisir une valeur"; short = "saisir", group = :edit, hint = false, when = _km_modul, action = _modul_begin_value!)
bind!(:modul, "0", "revenir au défaut (un lien : à sa première position)"; short = "défaut", group = :edit, hint = false,
      when = _km_modul, action = _modul_reset!)
bind!(:modul, "b", "lier un bouton MIDI : b, puis bouge le bouton"; short = "bouton", group = :audio, when = _km_modul,
      action = _modul_learn!)
bind!(:modul, "x", "délier les boutons de cette réglette (midi.toml)"; short = "délier", group = :audio,
      when = _km_modul_learn, action = _modul_unbind!)
bind!(:modul, "t", "ses boutons : potentiomètre ⟷ encodeur"; short = "pot/enc", group = :audio,
      when = _km_modul_learn, action = _modul_kind!)
bind!(:modul, "Esc", "rendre le clavier au texte (ou annuler la liaison)"; short = "texte", group = :nav,
      action = _modul_escape!)
bind!(:modul, ["Enter", "Bksp"], "saisie de valeur : valider / effacer"; group = :submode, hint = false)

bind!(:patterns, "g m", "moduler : les réglettes des drones et des liens"; short = "moduler", group = :audio, hint = false,
      when = _km_patterns, action = _modul_enter!)
bind!(:synth, "g m", "moduler : les réglettes des drones et des liens"; short = "moduler", group = :audio,
      when = m -> _km_synth(m) && !isempty(_DRONES), action = _modul_enter!)
