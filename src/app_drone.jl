# src/app_drone.jl
# Drone depuis le texte d'un son : D le lance en drone (variante à porte),
# ses réglettes s'ouvrent sous le bloc (app_modul.jl) ; T réévalue le drone
# vivant ; D de nouveau le relâche. Les fermetures, hush et panic
# relâchent ce qu'il faut.

_drone_id(tab::Sound) = Symbol(tab.name)

# Le drone du buffer synth focalisé, s'il tourne (lancé par l'éditeur).
function _editor_drone(m::RessacApp)
    tab = _current_sound(m)
    tab === nothing && return nothing
    d = drone_get(_drone_id(tab))
    (d !== nothing && d.origin === :editor) ? d : nothing
end

"""
    _drone_toggle!(m)

`D` dans un son : lance le son en drone, ou le relâche s'il
tourne déjà.
"""
function _drone_toggle!(m::RessacApp)
    tab = _current_sound(m)
    tab === nothing && return
    d = drone_get(_drone_id(tab))
    if d !== nothing
        rel = get(d.values, :release, 0.1)
        drone_stop!(d.id)
        _push_app_log!(m, "[INFO] drone $(d.id) relâché (release $(round(rel; digits = 2)) s)")
        return
    end
    _drone_launch!(m, tab)
end

"""
    _drone_launch!(m, tab)

Évalue le buffer avec la capture drone (rien n'est joué), puis démarre
le nœud avec les valeurs déjà réglées si le drone tournait, ou les
défauts du synth. Ses réglettes s'ouvrent sous le bloc.
"""
function _drone_launch!(m::RessacApp, tab::Sound)
    if live_scheduler() === nothing
        _push_app_log!(m, "[ERROR] drone : pas de serveur SuperCollider")
        return
    end
    src = _sound_text(tab)
    cap = Any[]
    try
        with_synth_output(SynthOutput(mode = :capture, capture = cap)) do
            Core.eval(SynthDSL, SynthDSL._dsl_parse_all(src))
        end
    catch err
        _push_app_log!(m, "[ERROR] éval DSL : $(sprint(showerror, err))")
        return
    end
    if isempty(cap)
        _push_app_log!(m, "[ERROR] drone : aucun @synth dans le buffer")
        return
    end
    (sc_name, dsrc, eff) = cap[end]
    names, defaults = drone_params(eff)
    id = _drone_id(tab)
    prev = drone_get(id)
    values = prev === nothing ? copy(defaults) : copy(prev.values)
    # La note d'audition (:note) fixe la hauteur de départ.
    extra = _audition_args(m, tab, src)
    if length(extra) == 2 && Symbol(extra[1]) in names && prev === nothing
        values[Symbol(extra[1])] = Float64(extra[2])
    end
    drone_start!(id, sc_name, SynthDSL.drone_def_name(sc_name), dsrc, names, defaults;
                 values = values, origin = :editor)
    links_apply_to!(id)               # un lien déjà bougé lui donne sa valeur
    m.show.inline = true                   # ses réglettes s'ouvrent sous le bloc
    if prev === nothing
        _push_app_log!(m, "[INFO] drone $(id) ▶ — gm module ses réglettes (h/l, [ ] le pas, b un bouton) · T réévalue · D relâche")
    else
        _push_app_log!(m, "[INFO] drone $(id) réévalué — les réglages sont gardés")
    end
    return
end

"""
    _drone_orphans_tick!(m)

À chaque image : un drone tenu depuis un son dont le bloc `@synth` n'est
plus dans le texte est relâché. (Hors frappe : en train de retaper le nom
du son, le bloc n'a pas disparu.)
"""
function _drone_orphans_tick!(m::RessacApp)
    isempty(_DRONES) && return
    ed = _patterns_editor(m)
    (ed === nothing || ed.mode !== :normal) && return
    for d in drone_list()
        d.origin === :editor || continue
        _sound_block_named(ed.lines, String(d.id)) === nothing || continue
        drone_stop!(d.id)
        _push_app_log!(m, "[INFO] drone $(d.id) relâché : son bloc @synth n'est plus dans le texte")
    end
    return
end
