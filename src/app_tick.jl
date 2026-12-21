# src/app_tick.jl
# Les effets d'une frame (règle R8, étape A7). Tachikoma appelle
# `pre_render!` juste avant `view` à chaque frame (`Tachikoma.app`, boucle
# principale) : c'est là que l'app avance — files vidées, modes qui suivent
# le texte, ping de SuperCollider. `view` ne fait plus que lire et dessiner.

"""
    tick!(m, now = time())

Ce qui doit se passer à chaque frame, avant le rendu : relayer au journal
ce que disent les threads de fond, récupérer les travaux finis
(`_drain_jobs!`), lire le MIDI, puis, hors pause, avancer `m.tick` et les
`*_tick!` (redéfinition d'un son, drones orphelins, MODUL, explorateur,
sorties audio, DOC vivante, tutoriel) et envoyer le ping à SuperCollider.

En pause, seuls les relais tournent : l'écran est gelé, le reste attend.
Une exception est écrite au journal au lieu de remonter : Tachikoma
fermerait la session en plein jeu.
"""
function tick!(m::RessacApp, now::Float64 = time())
    try
        # Ce que les threads de fond (scheduler, écoute OSC) ont à dire.
        for line in _drain_notices!()
            _push_app_log!(m, line)
        end
        # …et les résultats des travaux de fond (requêtes, rendus hors-ligne).
        _drain_jobs!(m)
        _midi_tick!(m)                    # les notes d'un clavier MIDI branché
        m.mode isa PausedMode && return
        m.tick += 1
        _ensure_default_workspace!(m)
        _sync_editor_ticks!(m)
        # Un onglet de la réserve se souvient d'être le dernier ouvert ; un
        # motif en écoute s'arrête dès qu'on quitte les motifs.
        _reserve_index(modal_kind(m)) === nothing || (m.reserve.tab = modal_kind(m))
        modal_kind(m) === :patterns || _patterns_preview_stop!(m)
        # Un changement de focus dézoome (comme tmux).
        ws = current_workspace(m.workspaces)
        ws !== nothing && m.zoom_leaf != 0 && m.zoom_leaf != ws.focused_pane && (m.zoom_leaf = 0)
        _redefine_tick!(m)                # un son dont on a tiré un nombre
        _drone_orphans_tick!(m)           # un drone dont le bloc @synth n'est plus dans le texte
        _modul_tick!(m)                   # liens et @cc dont la ligne est partie ; MODUL suit ce qui reste
        _explore_slot_tick!(m)            # l'explorateur ouvert sur un slot : le candidat joue dans le pattern
        _audio_tick!(m)                   # SuperCollider vient de répondre : rebrancher les sorties choisies
        _update_live_doc!(m)
        _sound_doc_sync!(m)               # la DOC d'un son relit son texte
        _tutorial_tick!(m)                # le tutoriel avance quand l'étape est faite (après la synchro)
        _sc_ping!(m.scheduler.osc, now)
    catch err
        _push_app_log!(m, "[ERROR] tick — $(first(sprint(showerror, err), 160))")
    end
    return
end

TK.pre_render!(m::RessacApp) = tick!(m)

# Chaque éditeur de l'arbre reçoit le compteur de frames (le curseur
# clignote), y compris ceux qu'aucune pane ne montre en ce moment.
function _sync_editor_ticks!(m::RessacApp)
    ws = current_workspace(m.workspaces)
    ws === nothing && return
    for leaf in _all_leaves(ws.tree), tab in leaf.tabs
        tab isa EditorPane || continue
        for b in tab.tabs
            b.code_editor.tick = m.tick
        end
    end
    return
end
