# Architecture

Comment une touche devient du son, et quel fichier possède quoi. Utile
pour contribuer, déboguer un pattern qui ne joue pas, ou par curiosité.

Cette page **décrit** le code tel qu'il est. Les règles auxquelles il doit
se conformer, l'architecture visée et les écarts connus sont dans
[`docs/architecture.md`](../architecture.md). Un test
(`test/test_architecture.jl`, FF-CARTE) vérifie que cette page nomme
chaque fichier de `src/` quelque part, et aucun fichier `.jl` qui n'existe
pas.

## La version en 30 secondes

```
ta touche
      ↓
boucle terminal Tachikoma (~/.julia/packages/Tachikoma)
      ↓ KeyEvent
src/app_key_engines.jl :: TK.update!(m, evt)
      ↓ src/app_layers.jl :: _resolve_key! — la pile des couches de touches
      ↓ l'action mute l'éditeur / le scheduler
src/io_scheduler.jl :: _tick! (tâche de fond, toutes les lookahead/2 s)
      ↓ interroge les patterns, construit les bundles OSC
src/io_osc.jl :: encode → datagramme UDP
      ↓
SuperCollider / SuperDirt (port 57120)
      ↓
tes enceintes
```

Tout Ressac vit dans le module Julia `Ressac`. Cinq couches y ont leur
sous-module : `Patterns` (core), `Transport` (io), `Synth` (avec
`SynthDSL`), `Plugins` et `Live` ; `base` et `ui` restent dans la racine.
Les fichiers s'`include`nt
dans l'ordre fixé par `src/Ressac.jl`, qui est **l'unique table des
includes**. `Ressac.jl` contient aussi les exports, la charge de
précompilation (`_precompile_tour!`) et `__init__`.

Les fichiers sont rangés en **couches** (`test/architecture/layers.toml`) :
`base` → `core` → `io` → `synth` → `plugin` → `live` → `ui`. Un fichier ne
dépend que de sa couche et des couches plus basses, sans exception depuis
le 2026-12-21 (voir [`docs/architecture.md`](../architecture.md) § 3).

## Qui possède quoi

```
src/
  Ressac.jl                ★ racine : ordre d'include, exports, précompilation, __init__

  ── base ──
  paths.jl                   où Ressac écrit : _config_dir / _cache_dir / _project_dir

  ── core : le domaine pur (aucune I/O), module Ressac.Patterns ──
  core_patterns.jl         ★ Pattern{T}, Event{T} — requête d'attaque, requête de
                             tenue (_held), hasard déterministe (_u01)
  core_mininotation.jl       le parseur de p"…"
  core_combinators.jl        fast/slow/jux/every/sometimes/…, signaux continus
  core_algebra.jl            opérateurs arithmétiques sur patterns
  core_tuning.jl             Scale, registre des gammes (_SCALES)
  core_controls.jl           gain/lpf/hpf/pan/n/… (les |> )
  core_tidal.jl              le reste du vocabulaire Tidal (fix, bite, ur, …)
  core_maths.jl              courbes, lois de probabilité, suites, hauteurs
  mix_helpers.jl             duck / avoid / band / fan / declash / clashes, slot(n)

  ── io : OSC et temps réel, module Ressac.Transport ──
  io_notices.jl              threads de fond → journal de l'app (_notify!)
  io_osc.jl                  format OSC (encode/decode), client UDP, table des
                             destinataires des messages reçus (osc_reply_handler!)
  io_scheduler.jl          ★ la boucle temps réel — le chemin chaud.
                             Voir « discipline de verrou » plus bas. Le routage
                             et les observateurs lui sont branchés (SchedulerHooks).
  io_scope.jl                écoute OSC 57121 : scope, mètres, réponses SC

  ── synth : sons, génome, explorateur, module Ressac.Synth ──
  synth_dsl.jl               module SynthDSL : Julia → SC, @synth, wrappers d'UGens
  synth_library.jl           recettes DSL intégrées (kick, acid303, …)
  synth_drone.jl             drones tenus par SC : registre + OSC start/set/stop
  synth_audition.jl          écoute des candidats de l'explorateur (OSC)
  synth_explainer.jl         « pourquoi ça sonne comme ça » + genome_from_dsl
  synth_roles.jl             rôles d'usage (bass/kick/…) + adéquation
  sc_expr_parse.jl           expression SC → Genome (inverse de genome_render)
  sc_synthdef.jl             SynthDef SC écrit à la main → DSL (:todsl)
  genome.jl                  Genome (DAG d'UGens) + catalogue UGEN_CATALOG
  genome_validity.jl         validate + repair!
  genome_render.jl           render_synthdef + render_dsl
  genome_prune.jl            élagage : indices statiques + impact mesuré par nœud
  genome_edit.jl             retirer un nœud (court-circuit), greffer un modulateur
  genome_archetypes.jl       sérialisation JSON + graines
  genome_operators.jl        mutation + croisement
  genome_moves.jl            « bons coups » + guidage directionnel
  ga_engine.jl               population, sélection, génération suivante
  ga_targeting.jl            grand pool → top-k (ciblage par rôle)
  ga_analysis.jl             distance génétique, clustering
  nrt_analysis.jl            descripteurs acoustiques hors-ligne (sclang headless)

  ── plugin : registres, chargement, routage, module Ressac.Plugins ──
  plugin_registry.jl       ★ découverte, ordre, _SAMPLE/_INSTRUMENT/_SYNTH_REGISTRY
  plugin_capabilities.jl     le module de chaque plugin, ses noms chez le joueur, ses commandes `:`, ses adaptateurs de scope
  plugin_session.jl          Ressac.Session : le module où s'évalue le code du joueur et où arrivent les noms des plugins
  plugin_handlers.jl         sections [julia] [samples] [synthdefs] [instruments] [synths]
  plugin_routing.jl          event_to_osc : événement → message OSC, d'après les
                             registres ; branché sur le scheduler au chargement
  extension_registry.jl      sections [docs] [snippets] [wiki] [scales]

  ── live : la session de jeu, module Ressac.Live ──
  live_boot.jl               start_live!, stop_live!, restart_live!, écrit _LIVE_SCHEDULER,
                             d!, hush_all!, cps! (par _check_live)
  live_api.jl                @d1..@d64, _route_to_slot! (par _check_live)
  mod_links.jl               adresses « son.argument », le pas, @link, @cc, midi.toml

  ── ui : panes et workspace ──
  pane_interface.jl        ★ contrat PaneImpl + register_pane_kind!
  workspace_manager.jl       arbre de splits, focus, floats
  workspace_commands.jl      cmd_split!/cmd_close!/cmd_focus!/…
  workspace_resize.jl        proportions des panes : clavier (mode pane) et souris
  workspace_keymap.jl        mode pane (Ctrl-w) : m.mode = PaneMode()
  workspace_persistence.jl   :layout save / :layout load
  pane_editor.jl             EditorPane (le texte des patterns, celui d'un son)
  pane_log.jl                le journal
  pane_doc.jl                la fiche (DOC)
  pane_scope.jl              le scope dans une pane
  pane_tuning.jl             accordage, notes jouées (_LAST_NOTES)
  pane_synth_explorer.jl     l'explorateur génétique (SynthExplorerPane)
  pane_waveform.jl           l'onde complète d'un son, zoomable
  pane_synthdoc.jl           DOC d'un son : doc · explication · graphe
  pane_wiki.jl               le wiki à côté des patterns
  pane_tutorial.jl           le tutoriel pas à pas
  pane_notes.jl              visualiseur de notes (piano-roll défilant)
  snippet_panes.jl           panes créées par :snippet
  command_line.jl            la barre `:` / `/` (widget indépendant)
  genome_graph_view.jl       le graphe d'un son en cellules de texte
  tk_scroll.jl               ScrollPane partagé : défilement, molette, barre
  tk_picker.jl               saisie de filtre + liste
  tk_patches.jl              correctifs de Tachikoma 2.1.0 appliqués à l'exécution

  ── ui : contenu, configuration, style ──
  content_markdown.jl        rendu markdown partagé (wiki, fiches)
  content_glossary.jl        glossaire : index des termes, bulles
  content_livedoc.jl         docs des UGens SC, guide du DSL
  content_sccode.jl          client HTTP sccode.org
  content_wiki.jl            chargement de docs/wiki/*.md
  session_config.jl          RessacConfig, _load_ressac_config!
  session_keyboard.jl        disposition du clavier (azerty/qwerty, détection)
  session_themes.jl          thèmes, _apply_theme!
  ui_style.jl                la palette, les fonds, les bandes, la dernière passe du rendu
  audio_outputs.jl           les sorties PipeWire : graphe, plan de routage (pur)
  keymap.jl                  registre de touches (pur) : scopes, couches, aide
  editor_fuzzy.jl            complétion : score flou, contexte du curseur, candidats

  ── ui : l'application (chaque fichier prend un m::RessacApp) ──
  app_input_mode.jl          InputMode (m.mode : normal, pause, piano, tap, boucle, MODUL, pane, touches en attente, modale), m.overlay (VisualSel, Placeholders), PianoState, TapState, VimRepeat
  app_parts.jl               les parties de RessacApp (R7) : une par modale, ScreenCache (ce que le rendu laisse), Completion, SlotState…
  app_model.jl             ★ RessacApp + accesseurs (_active_editor, _focused_pane_impl…)
  app_jobs.jl                travail lent hors de la tâche UI (_background!, _drain_jobs!)
  app_hover.jl               bulle de glossaire au survol
  app_layers.jl            ★ la pile des couches de touches et le résolveur
  app_key_engines.jl         TK.update! clavier : les moteurs (frappe, vim, leader…)
  app_input.jl               TK.update! souris, routage vers la pane, _drain_requests!
  app_keymap.jl              les touches de l'app (global, éditeur, leader…)
  app_modes.jl               _workspace_mode et son libellé (plus d'écrans PLAY/DESIGN/EXPLORE)
  app_editor.jl              motions vim, nudge des nombres, raccourcis
  editor_edit.jl             la seule porte d'écriture : _edit_text!, _load_text!
  editor_pattern.jl          playhead, zoom/shift/subdivise dans p"…"
  editor_snippets.jl         Space-leader : templates + placeholders
  editor_autocomplete.jl     Tab : identifiants, ghost, commandes
  editor_vim_ops.jl          opérations texte pures (mots, lignes)
  editor_comment.jl          gcc / gc + mouvement, :format
  editor_links.jl            le maillon, objet texte : dam · yam · cim
  app_tap_piano.jl           tap / piano / bpm
  app_volet.jl             ★ l'écran unique : les patterns à gauche, le volet à droite
  slot_state.jl              blocs @dN du texte et état de chaque ligne (pur)
  app_slots.jl               l'état des lignes lu sur l'app (scheduler, erreurs)
  slot_marks.jl              signes de marge, ligne éclairée, piste d'un cycle
  row_layout.jl              rangées sous les slots : réglages, visuels
  pixel_types.jl             PixelNote, PixelLane, PixelScene
  pixel_layer.jl             la grille du cycle en pixels, derrière le texte (kitty)
  usage.jl                   ce qui a été joué : classement, « pas encore essayé »
  app_sessions.jl            sessions : :w :e :enew, état d'un lancement à l'autre
  app_patterns.jl            mute/solo, preview, eval @dN + cascade (graphe de calcul)
  app_offgrid.jl             Entrée = maintenant (phase d'un slot), la boucle libre
  app_explore_slot.jl        gx : les candidats de l'explorateur joués dans un slot
  atelier_types.jl           LinkSpan, AtelierItem, AtelierState
  atelier.jl                 travailler un son dans son texte : o / O / cim, préfixe &
  synth_format.jl            mise en forme d'un son : pipes en tête, nombres courts
  app_sound.jl               un son vit dans le texte : bloc @synth, :keep
  app_son.jl                 le volet d'un son : texte ⟷ DOC, élagage, :todsl
  app_synth.jl               ouvrir / sauver / tester un son
  app_drone.jl               D : drone depuis l'éditeur
  app_modul.jl               gm : le mode MODUL, les réglettes sous les drones
  app_live.jl                live() : la racine de la TUI, au-dessus de start_live!
  app_midi.jl                entrée MIDI : les notes du clavier branché
  app_scope.jl               :scope + rendu des vues
  app_transport.jl           rec / export / panic / hush
  app_ex_registry.jl         commandes ex : tables, enregistrement, dispatch, historique
  app_commands.jl            les commandes ex et leurs handlers
  app_command_docs.jl        une ligne par commande : palette et complétion
  app_livedoc.jl             :doc, K, la pane DOC qui suit le curseur
  app_modal.jl               infra des modales + guide/tutoriel/explain
  modal_browser.jl           :browse
  modal_reserve.jl           la réserve : sons · motifs · sessions · recettes
  modal_mixer.jl             :mixer
  modal_outputs.jl           :sorties — routage, casque
  modal_synth_library.jl     :lib
  modal_wiki.jl              :wiki
  modal_snippets.jl          :snip
  modal_patterns.jl          sélecteur de patterns rangés
  modal_evolve.jl            modale « variations »
  modal_palette.jl           palette universelle (Ctrl-p)
  modal_sccode.jl            :sccode
  pattern_library.jl         patterns rangés sur disque
  pattern_evolve.jl          variations de patterns (mutation, croisement)
  app_tick.jl                tick! : les effets d'une frame (files, *_tick!, ping SC), appelé par pre_render! avant view
  app_view.jl              ★ TK.view : chrome + arbre de panes + modale (ne fait que dessiner ; écrit seulement m.screen)
```

★ = à lire en premier pour comprendre la mécanique.

Préfixes trompeurs (le plan du 2026-12-18 propose de les renommer) :
`synth_format.jl` et `genome_graph_view.jl` sont rangés dans l'UI malgré
leur préfixe `synth_`/`genome_`, et `mod_links.jl` est rangé dans la
couche live. Le rangement qui fait foi est `test/architecture/layers.toml`.

## Globals — qui écrit, qui lit

Ressac tient beaucoup d'état au niveau du module : 188 conteneurs mutables
ou globaux non constants (`Ref`, `Dict`, `Set`, `T[]`…) au 2026-12-18, dont
une partie sont des tables constantes en pratique. La liste exacte, fichier
par fichier, est `mutable_globals` dans `test/architecture/baseline.toml` ;
FF-GLOBAUX refuse d'en ajouter un. La cible est de les ramener dans des
objets possédés (`docs/journal/20261218_etat_possede_decision.md`). Les plus
importants :

```
_LIVE_SCHEDULER :: Ref{Union{Nothing,Scheduler}}    io_scheduler.jl
  Écrit par : start_live! / stop_live! (live_boot.jl) et la racine.
  Lu par : live_scheduler() — app_*, live_api.jl par _check_live(), et
           depuis le thread du scheduler (core_tidal.jl, mix_helpers.jl,
           synth_drone.jl).

_SAMPLE_REGISTRY / _INSTRUMENT_REGISTRY / _SYNTH_REGISTRY / _SYNTH_ALIASES
                                                     plugin_registry.jl
  Écrits par : register_sample! / register_instrument! / register_synth!
           (plugin_handlers.jl au chargement ; :import-wav, :w à chaud,
           adoption d'un candidat de l'explorateur), sous _REGISTRY_LOCK.
  Lus par : browse, complétion, ghost, snippets, event_to_osc (thread du
           scheduler, par les lecteurs verrouillés).

SCOPE_STATE :: ScopeState, _APP_SPECTROGRAM_HISTORY      io_scope.jl
  Type de scope, dernière trame, mètres des orbits, entrée audio : des
           valeurs immuables dans des champs @atomic, remplacées en entier.
  Écrits par : le listener OSC (/ressac/scope/*, /ressac/rms,
           /ressac/audio_in), sur son thread ; le type par la tâche UI
           (_app_scope_set!). Le spectrogramme est sous _SPECTROGRAM_LOCK.
  Lus par : le rendu (app_scope.jl, pane_scope.jl, pixel_layer.jl, mixer)
           par scope_type(), scope_frame(), orbit_meters(), audio_in().
  _APP_SCOPE_RESERVOIR* et _APP_GRAPH_LAYOUT sont de l'état de vue : ils
           vivent dans app_scope.jl.

_DRONES (+ _DRONES_LOCK)                             synth_drone.jl
  Les drones tenus par SC ; le scheduler les relâche quand leur slot part.

_ON_SYNTH_COMPILED                                   synth_dsl.jl
  Le crochet de play_synth (on_synth_compiled!) : plugin_handlers.jl y
  branche register_dsl_synth!. La sortie d'un son (jouer, installer,
  capturer) n'est plus un global : c'est un SynthOutput, passé en argument
  ou posé par with_synth_output pour la tâche qui évalue le texte.

_GHOST_USAGE / _PLAYED                    editor_autocomplete.jl, usage.jl
  Complétions acceptées (usage.toml) et noms joués (played.toml). Lus au
  premier accès de chaque lancement (OncePerProcess, que la précompilation
  ne fige pas), réécrits à chaque comptage (écriture synchrone).

_LEADER_SNIPPETS / _LEADER_ACTIONS / _LEADER_LABELS  editor_snippets.jl
  Le menu Espace ; _LEADER_SNIPPETS est complété par la table du joueur
  (app_keymap.jl).

_EVAL_MODE / _SLOT_PHASE / _ROUTE_CAPTURE            live_api.jl
  Contexte de l'évaluation en cours, posé par la tâche UI.

_APP_MUTED_PATTERNS                                  app_patterns.jl
  Écrit par mute/solo ; lu par unmute, le mixer et l'état des lignes.

_APP_LOG                                             pane_log.jl
  Alias de m.logs, re-pointé par _ensure_default_workspace!.

_EXPLORER_EXPORT_REQUEST / _EXPLORER_WAVEFORM_REQUEST / _EXPLORER_SCULPT_REQUEST
                                                     pane_synth_explorer.jl
_WIKI_POSE_REQUEST                                   pane_wiki.jl
  « Seams » : une pane poste une requête, _drain_requests! la draine
  après la touche suivante (une pane ne connaît pas RessacApp). Les
  drains sont dans app_input.jl, app_son.jl (sculpt) et app_volet.jl (wiki).
```

## Deux questions à un pattern (core_patterns.jl)

Un `Pattern` répond d'abord à la **requête d'attaque** : `p(s, e)` rend les
événements qui *commencent* dans `[s, e)`, chacun avec son créneau entier
(jamais rogné). C'est ce que joue le scheduler : chaque attaque part une
fois, et aucun fragment n'est pris pour un coup.

La seconde est la **requête de tenue**, `_held(p, s, e)` : tout ce dont le
créneau *recouvre* `[s, e)`, y compris ce qui a commencé avant. C'est la
question d'un contrôle (`lpf("<400 2000>/2")`), d'un masque, d'un facteur
patterné, de `chop` / `ply` / `rev` : « quelle valeur est en cours ? ». Un
combinateur qui lit une valeur passe par `_held` (ou `_value_at`), jamais
par la requête d'attaque — sinon tout événement de plus d'un cycle
disparaît hors du cycle de son attaque.

Les sources et les transformations de temps (`pure`, la mini-notation,
`fast` / `slow`, `early` / `late`, `stack`, les signaux) donnent leur tenue
exactement. Un combinateur qui ne la transmet pas retombe sur un repli :
`_HELD_LOOKBACK` (16) cycles en arrière.

## Discipline de verrou (io_scheduler.jl)

Le scheduler détient le dict de patterns (`s.patterns`), le curseur de
cycle (`s.last_end_cycles`), le tempo (`s.cps`), tous protégés par
`s.lock`. Le chemin chaud (`_tick!` pour la boucle live, `_step!` pour les
tests et le rendu hors-ligne) est en deux phases :

1. **Snapshot** (verrou tenu, rapide) : lit l'horloge, draine les swaps de
   patterns en attente, copie `cps`, `t_start` et une copie superficielle
   du dict, avance `last_end_cycles`. La boucle live borne ici son
   rattrapage : après un gel, elle reprend au présent.
2. **Query + envoi** (verrou relâché) : pour chaque (slot, pattern),
   interroge les events de la fenêtre de lookahead, encode le bundle,
   envoie en UDP, accumule `last_fired_at` localement. **Chaque slot est
   isolé** : un pattern qui lève est retiré et annoncé une fois, les autres
   jouent leur fenêtre.

Une troisième prise de verrou minuscule réécrit `last_fired_at`. Les
mutateurs `set_pattern!` / `set_cps!` / `hush!` ne sont donc JAMAIS
bloqués par la complexité d'un pattern : l'eval ne fait pas bégayer
l'audio.

Si tu ajoutes de l'état au scheduler, garde la même discipline :
snapshot + avance + relâche avant tout travail long.

D'autres états sont partagés entre threads, chacun sous son verrou :
les registres de sons (`_REGISTRY_LOCK` — toute lecture et écriture passe
par `sample_info` / `synth_info` / `register_*!`…), les notes jouées de la
pane d'accordage (`_LAST_NOTES_LOCK`), les destinataires OSC éphémères
(`_OSC_AD_HOC_LOCK`), le spectrogramme (`_SPECTROGRAM_LOCK`), les notices
(`_NOTICE_LOCK`), les travaux de fond (`_JOB_LOCK`), les drones
(`_DRONES_LOCK`) et le MIDI entrant (`_MIDI_LOCK`). S'y ajoutent des
verrous portés par un objet : celui du `Scheduler`, des patterns à état
(`core_patterns.jl`, `core_tidal.jl` : `_with_onset_rank`), des chaînes
`_CycleChain` (`core_maths.jl`), et les niveaux de l'explorateur
(`_GA_LEVEL_LOCK`, `synth_audition.jl`).

L'état du scope n'a pas de verrou : chaque morceau est une valeur immuable
remplacée en entier dans un champ `@atomic` de `SCOPE_STATE`
(`docs/architecture.md`, R4).

Un thread de fond ne touche **jamais** au journal de l'app : il dépose une
ligne avec `_notify!`, que `tick!` verse à la frame suivante.

## Routage OSC

Deux chemins sortants, tous deux en UDP vers localhost:57120 :

```
/dirt/play       dispatch géré par SuperDirt. Samples et instruments
                 (tout ce qui doit passer par le calcul freq/sustain/
                 gain de SuperDirt + les effets globaux). Le nom du
                 synth est dans le champ `s`.

/ressac/play     contourne SuperDirt pour les synths utilisateur. Reprend
                 les defaults de params du SynthDef, donc un synth DSL
                 avec (freq=110, sustain=999) les garde vraiment.
                 event_to_osc choisit via `_is_user_synth(name)`.
```

Plus quelques canaux annexes :

```
/ressac/evalAndPlay      T dans un son — envoie le source SC et
                         instancie une voix pour écoute.
/ressac/freeByName       mute d'un slot — libère les voix du SynthDef.
/ressac/panic            ! / :panic / :hush — s.freeAll côté SC.
/ressac/safety           bascule [LeakDC + HPF 10 Hz + Limiter 0.95].
/ressac/scope            abonne / désabonne l'analyse scope.
/dirt/loadSampleFolder   :import-wav — SC charge une nouvelle banque.
```

Entrant (UDP 57121, écouté par io_scope.jl) :

```
/ressac/scope/amp        RMS par frame (60 Hz)
/ressac/scope/wave       buffer d'onde braille (60 Hz)
/ressac/scope/spectrum   magnitudes FFT (45 Hz)
/ressac/scope/{xy,goni,spectrogram,peak,pitch,onset,hist,corr}
/ressac/rms              RMS par orbit (taps Amplitude.kr)
/ressac/audio_in         RMS + bandes du bus d'entrée
/ressac/sc-meta-reply    version SC + nombre d'UGens (sc-autodiscover)
/ressac/sc-discovery-done
/ressac/midi             notes et CC du clavier branché (app_midi.jl)
/ressac/level            niveau d'un candidat de l'explorateur (synth_audition.jl)
```

Les deux derniers et les réponses ponctuelles passent par la table
`osc_reply_handler!` (io_osc.jl) : l'écoute ne connaît pas leurs fichiers.

Ils atterrissent dans `SCOPE_STATE` (trame, mètres des orbits, entrée
audio) et `view()` en lit un instantané à chaque frame pour rendre le scope.

### Convention : les réponses SC → Ressac passent par `~ressacScopeAddr`

L'argument `addr` d'un callback OSCdef est le port éphémère SORTANT de
l'émetteur, pas le port d'écoute de Ressac. Répondre via
`addr.sendMsg(...)` jette le paquet sur un socket fermé : la session
semble saine jusqu'à ce qu'on attende une réponse qui n'arrive jamais.

Tout handler SC qui doit répondre utilise le global `~ressacScopeAddr`
(= `NetAddr("127.0.0.1", 57121)`, déclaré en tête de
`scripts/superdirt-startup.scd`). Voir `/ressac/rms`, `/ressac/audio_in`,
`/ressac/sc-meta` dans ce fichier pour le motif canonique.

Symptôme classique : un helper aller-retour Julia (`_sc_meta_roundtrip`,
`_handle_sc_discover`…) expire à chaque fois alors que le log SC montre
que le handler a tourné.

### Le listener démarre au boot

`_ensure_app_scope_listener!()` ouvre le socket de réception et lance la
boucle de dispatch. `live()` l'appelle au démarrage (`app_live.jl`) et
journalise une erreur si le port est pris. La fonction est idempotente :
`:scope`, `:audio-in` et les handlers sc-autodiscover la rappellent, et
tout code qui envoie un paquet OSC en attendant une réponse doit
l'appeler d'abord (utile hors de `live()`, dans les tests par exemple).

## Flux de rendu

À chaque frame (au fps configuré, 120 par défaut), Tachikoma appelle
`pre_render!` puis `view`. `TK.pre_render!(m)` est `tick!(m)`
(app_tick.jl) : il vide les notices des threads, les travaux de fond et
le MIDI, puis, hors pause, incrémente `m.tick`, appelle les `*_tick!` des
modes et envoie le ping SC. `TK.view(m::RessacApp, f::TK.Frame)`
(app_view.jl) ne fait ensuite que dessiner. Il :

1. découpe l'écran : status line / arbre de panes / barre de touches (ou
   de commande) / journal ;
2. rend l'arbre de panes du workspace courant (`_render_tree!`, chaque
   `PaneImpl.render!` dans son rect, bordure accentuée sur le focus),
   puis les floats ;
3. peint par-dessus la pane des patterns : les marques de chaque ligne
   @dN (signe, fond, piste — slot_marks.jl), le flash d'éval, la sélection
   visuelle, le jeton en cours, la complétion fantôme ;
4. rend le chrome : status line, barre de touches ou de commande, journal,
   puis le popup which-key ;
5. rend le modal par-dessus, en laissant la dernière ligne à la barre de
   commande persistante ;
6. rend la bulle de survol, puis `_ui_finish!` (`ui_style.jl`) pose les
   fonds et les couleurs exactes.

Le playhead et le flash peignent APRÈS l'éditeur, donc par-dessus les
cellules sans rien savoir de l'état de l'éditeur. Tout cela se passe dans
`_view!` ; seule la couche pixel (`pixel_layer.jl`, la grille du cycle
sous le texte dans kitty) passe après, dans `TK.view`.

`view` n'écrit que dans `m.screen` (`ScreenCache`) : les caches de rendu
(playhead, pistes, pixels) et les zones cliquables que la souris lit
ensuite. FF-VUE (`test/test_view_pure.jl`) le vérifie. Seule exception
voulue : la largeur des volets se règle au rendu, où la taille de l'écran
est connue. Dans les tests, `_frame!(app, frame)` (`test/helpers.jl`)
joue la frame comme Tachikoma : `pre_render!` puis `view`.

## Routage d'une touche

`TK.update!(m, ::KeyEvent)` (app_key_engines.jl) normalise la touche puis
appelle `_resolve_key!` (app_layers.jl). Celui-ci construit **la pile des
couches** du moment (`_active_layers`) et la descend jusqu'à la première
couche qui connaît la touche. Une couche a un scope du registre de touches
(keymap.jl) et/ou un moteur ; une couche `exclusive` arrête la descente.
Dans l'ordre de priorité :

1. la bulle de survol (hover), si elle est ouverte ;
2. la barre de commande active → elle prend tout ;
3. `_pre_engine!` : `!` (panic) et Ctrl-f, depuis n'importe où (sauf saisie) ;
4. les états exclusifs (`m.mode`) : pause, piano, tap, boucle (`loop`),
   MODUL ;
5. le mode pane (`Ctrl-w`) ;
6. l'ouverture d'un transitoire (`:`, `/`, et `Ctrl-w` hors modale) ;
7. la modale ouverte (`m.mode` aussi) ;
8. le leader Espace en attente ;
9. une pane focalisée qui n'est pas l'éditeur → ses touches, puis le mode,
   puis le global ;
10. l'éditeur. En mode normal : le visuel, les attentes (`f`/`t`, `gc`,
    objet texte, `&`), puis les couches du registre (le rôle
    patterns/synth, le mode, `:editor`, `:global`), puis les moteurs
    vim et enfin celui du CodeEditor Tachikoma. En insertion : la couche
    `:insert` et son moteur, exclusive.

Après chaque touche (et seulement alors), `_drain_requests!`
(app_input.jl, appelé par app_key_engines.jl) vide les requêtes postées
par les panes. Une pane ne connaît pas `RessacApp` : quand elle a
besoin de l'app (ouvrir un son, exporter), elle poste une requête dans un
`Ref` global que `update!` draine (« seams », voir globals).

Le mode exclusif est le champ `m.mode` (`InputMode`, app_input_mode.jl) :
`NormalMode`, `PausedMode`, `PianoMode`, `TapMode`, `LoopMode(rec)`,
`ModulMode(s)`, `PaneMode`, et les touches qui attendent la suivante
(`PendingMode` : `LeaderPending`, `FindPending(motion)`,
`CommentPending(obj)`, `ObjectPending(op, kind)`, `AtelierPending`), et
la modale ouverte, `ModalMode(kind, ret)` (lue par `modal_kind(m)`).
Entrer dans un mode, c'est remplacer ce champ ;
`_leave_mode!(m, T)` revient au normal si l'on est encore en `T`. L'état
du piano et du tap vit dans `m.piano` et `m.tap`, qui survivent au mode
(l'octave reste) ; celui de la boucle et de MODUL meurt avec lui
(`loop_recording(m)`, `modul_state(m)`). Une modale garde dans `ret` le
mode qu'elle recouvre : `_close_modal!(m)` le rend (une modale qui en
remplace une autre hérite de ce mode), et l'aide, ouverte par-dessus une
modale, rend cette modale (`_close_help!`). L'état de chaque modale est
une partie de `RessacApp` (`src/app_parts.jl`), ou un simple `Picker`
quand il suffit (`docs/journal/20261218_mode_unique_decision.md`).

À côté du mode, `m.overlay` tient ce qui appartient à un texte : la
sélection visuelle (`VisualSel` : le buffer, `:line` ou `:char`, l'ancre)
ou les trous d'un snippet (`Placeholders` : le buffer, la ligne, les
colonnes, le trou courant), un seul des deux. Lecture : `visual_sel(m)`,
`placeholders(m)` ; `_drop_overlay!(m, T)` le ferme. `_validate_transients!`
(app_layers.jl) le fait tomber quand le focus quitte son buffer ou que sa
ligne n'existe plus. L'état du `.` de vim est `m.vim::VimRepeat`.

## Tâches de fond

```
boucle scheduler        io_scheduler.jl::start! — Threads.@spawn,
                        toutes les lookahead/2 s (25 ms par défaut).
listener OSC            io_scope.jl::_ensure_app_scope_listener! —
                        Threads.@spawn, port 57121, lancé par live() ;
                        arrêté par stop_live! (_stop_app_scope_listener!).
moniteur stdin          Tachikoma — réveille la boucle de rendu.
travaux de fond         app_jobs.jl::_background! — requêtes et pages
                        sccode, mesure d'impact de :prune et de P
                        (pane_synthdoc.jl), attentes de :export
                        (app_transport.jl), graphe audio de
                        :sorties (modal_outputs.jl) ; le résultat revient
                        à la tâche UI par une file que la vue vide
                        (_drain_jobs!). C'est LE patron à suivre.
minuteries             Timer chiens de garde dans nrt_analysis.jl et
                        session_keyboard.jl : ils tuent un processus
                        externe trop lent, et rien d'autre.
```

FF-TÂCHES (test/test_architecture.jl) refuse un nouveau `@async`,
`Threads.@spawn`, `Task(…)` ou `Timer(f, …)` en dehors de ceux-ci.

## Le registre de touches

Toutes les touches sont déclarées dans le registre (`src/keymap.jl`) :
`app_keymap.jl` pour l'app, chaque pane et chaque modal pour les
siennes. La barre de touches, l'aide `?`, le popup which-key et
`docs/wiki/04-keys.md` (généré par `scripts/gen_keys_wiki.jl`) en
dérivent. La refonte qui a mené là est décrite dans
`docs/journal/20260921_ui_ux_refonte_design.md`.
