# Plan : amener le code aux règles d'architecture — 18 décembre 2026

Ce plan suit l'audit du 2026-12-18 et met en œuvre les décisions du même
jour (`*_decision.md`). La cible et les règles sont dans
`docs/architecture.md` ; ici, l'ordre des chantiers et ce qui prouve que
chacun est fini.

## Les règles du chantier

Elles reprennent celles de l'écran unique (`20261117_ecran_unique_plan.md`) :

- **L'app reste jouable à chaque commit.** Pas de branche qui casse tout
  pendant trois semaines.
- **Un chantier = un groupe d'entrées de la baseline qui disparaît.** Le
  critère de fin est une fitness function, pas une impression.
- **On déplace avant de réécrire** (méthode de `CONTRIBUTING.md`, « Larger
  refactors ») : extraire, inclure au même endroit, tests verts, commit.
- **Les tests de frontière d'abord** (A1) : ce sont eux qui disent qu'un
  refactor n'a rien changé.

## Ordre et raisons

*Analyse :* l'ordre suit le risque. D'abord le filet, puis le chemin chaud
(c'est là qu'un bug coupe le son), puis l'état partagé entre threads
(bugs réels déjà vus), puis la forme de l'app, puis les frontières de
modules, qui ne sont possibles qu'une fois les flèches vers le haut
coupées.

| Étape | Sujet | Critère de fin (fitness function) | Taille |
|---|---|---|---|
| A0 | CI verte, fitness functions en place | CI verte sur 1.10 et `1` ; `test_architecture.jl` dans la suite | fait (2026-12-18) |
| A1 | Tests de frontière | 9 tests listés plus bas, verts ; FF-RELOAD et FF-SANDBOX écrites | fait (2026-12-18), voir le bilan plus bas |
| A2 | Le chemin chaud ne remonte plus | FF-COUCHES : 0 entrée depuis `io_*.jl` ; cycle scheduler ↔ drones coupé | fait (2026-12-18), voir le bilan plus bas |
| A3 | L'état du scope et les fils | FF-TÂCHES sans `app_transport.jl` ni `pane_synthdoc.jl`, `Timer` justifiés ; plus aucune écriture sans verrou depuis le listener | fait (2026-12-19), voir le bilan plus bas |
| A4 | `SynthDSL` sans paramètres cachés | FF-COUCHES : 0 entrée depuis `synth_*.jl` ; `_AUDITION_ARGS`, `_DRONE_CAPTURE`, `_INSTALLING_SYNTH` sortent de FF-GLOBAUX | fait (2026-12-19), voir le bilan plus bas |
| A5 | Un seul mode | FF-MODES : `mode` + l'overlay | fait (2026-12-21, six lots), voir les bilans plus bas |
| A6 | `RessacApp` en parties | FF-APP : objectif ≤ 60 champs | fait (2026-12-21) : 45 champs, voir le bilan plus bas |
| A7 | `tick!` puis `view` | FF-VUE écrite et verte | fait (2026-12-21), voir le bilan plus bas |
| A8 | Plugins dans leur module | FF-PLUGIN-NOMMÉ vide ; FF-RELOAD verte, test 5b (`using .Reservoir` au second chargement) sans `@test_broken` | fait (2026-12-21), voir le bilan plus bas |
| A9 | Le joueur dans un bac à sable | FF-MAIN vide | fait (2026-12-21), voir le bilan plus bas |
| A10 | Sous-modules | FF-COUCHES vide ; `Ressac.Core` … `Ressac.UI` ; Aqua et ExplicitImports branchés | fait (2026-12-21) : FF-COUCHES vide, `Ressac.Patterns` (core), `Ressac.Transport` (io), `Ressac.Synth`, `Ressac.Plugins`, `Ressac.Live` ; ui laissée dans la racine ; Aqua et ExplicitImports dans `test/test_qualite.jl`, voir le bilan plus bas |
| A11 | Fitness functions dynamiques | FF-ALLOC en CI, FF-GIGUE et FF-RENDU en nightly | fait (2026-12-21), avec FF-JET ; GIGUE et RENDU lancées à la main depuis le 2026-12-22 ; écarts au bilan plus bas |

A2, A3 et A4 sont indépendantes entre elles une fois A1 faite. A5 et A6
se font ensemble, mode par mode. A10 demande A2, A4, A8 et A9.

## A0 — Le filet

- Faire passer les 4 tests en échec de la CI (traité dans un autre fil le
  2026-12-18 : clavier, duplication du génome, amplitude de `perlin`,
  alias de Chaos/Reservoir sous 1.10).
- `test/test_architecture.jl` entre dans `runtests.jl` : fait avec ce plan.

## A1 — Les tests de frontière

Ils n'utilisent que l'API publique, et protègent tout ce qui suit.

1. **Texte → OSC (golden).** Un corpus de lignes `@dN …` ; avancer d'un
   cycle avec un `MockOSCClient` ; décoder les messages ; comparer à un
   fichier de référence. Demande une couture publique déterministe, par
   exemple `render_osc(p, t0, t1; cps)` construite sur `query` et
   `event_to_osc`, à la place de `Ressac._step!`.
2. **Instrument → OSC.** Un instrument d'un plugin de test produit ses
   paramètres dans l'ordre du TOML, `s` en premier.
3. **Alias → OSC.** `register_synth_alias!` puis le message porte le vrai
   nom.
4. **Plugin → registres.** `discover_plugins` puis `load_plugin` sur des
   fixtures : `list_synths`, `instrument_info`, `sample_info`,
   `list_scales`, la fiche.
5. **Rechargement idempotent (FF-RELOAD).** Charger deux fois : registres
   identiques, aucun avertissement, modules et alias identiques. Ce test
   aurait trouvé le bug de Chaos sous 1.10 de façon déterministe. Plus un
   cycle `restart_live!`.
6. **Isolation des plugins `[julia]`.** Deux plugins qui définissent la
   même fonction ne s'écrasent pas. Échoue aujourd'hui : c'est la
   spécification de A8 (marqué `@test_broken` jusque-là).
7. **Touches → état visible.** Taper `i`, `@d1 "bd sn"`, `Échap`, `e` ;
   vérifier que `:d1` joue ; rendre une frame sur le `TestBackend` et lire
   l'écran.
8. **Cascade.** `x = 1` puis `@d1 … gain(x)` ; changer `x` et évaluer :
   `d1` est réévalué.
9. **Erreur du joueur (FF-SANDBOX).** Un pattern qui lève sur un slot :
   les autres slots jouent toutes leurs fenêtres (pas de tick perdu).

**Bilan au 2026-12-18.** Les neuf tests sont dans `test/test_frontieres.jl`
(le golden de 1 dans `test/golden/texte_osc.txt`). Deux coutures publiques
ont été ajoutées : `step_to!(s, now)` (avancer un scheduler sans horloge)
et `decode_packet(bytes)` (ouvrir un bundle OSC). Le test 6 est
`@test_broken`, comme prévu. Ce que l'écriture des tests a appris :

- **Un vrai bug, corrigé** : la seconde charge de précompilation de
  `src/Ressac.jl` laissait trois sons (`kick`, `pluck`, `warm_synth`, en
  « user-dsl ») dans l'image : `list_synths()` les montrait dès
  `using Ressac`, jusqu'au premier `restart_live!`. Test 5c.
- **Une spécification fausse** : le test 2 prévoyait les paramètres d'un
  instrument « dans l'ordre du TOML ». Le code ne le fait pas : le TOML
  est lu dans un `Dict`, et l'ordre suit son hachage. SuperDirt lit les
  clés par leur nom, donc rien n'est faux à l'oreille ; le test vérifie
  `s` en premier et les bonnes clés.
- `restart_live!` dépend du répertoire courant (`default_plugin_path()`
  part de `pwd()`) : dans un autre dossier, il repart de registres vides.
  Le test passe par `RESSAC_PLUGIN_PATH`.

## A2 — Le chemin chaud ne remonte plus

- Un accesseur `live_scheduler()` remplace `_LIVE_SCHEDULER[]` (lu dans
  21 fichiers hors de `live_boot.jl`, qui le définit, et de `Ressac.jl`,
  qui l'écrit ; `live_api.jl` passe déjà par `_check_live()`), sans
  changer le comportement.
- Le scheduler reçoit un **routeur** (`route(ev) -> (adresse, args)`) à sa
  création, au lieu d'appeler `synth_info`, `instrument_info`,
  `resolve_synth_name` et `_osc_value` ; le routeur par défaut est
  construit par la racine avec les registres. Le littéral `"user-synths"`
  du routage part dans ce routeur.
- Des observateurs `on_fire` et `on_slot_release` remplacent
  `push_played_note!` et `_drone_*` ; `_user_synth_params` quitte
  `io_scheduler.jl` (cycle coupé).
- `io_scope.jl` traite `/ressac/midi` et `/ressac/level` par deux
  branches écrites en dur (`src/io_scope.jl:316-320`) ; elles passent par
  la table `_OSC_AD_HOC_HANDLERS` et son enregistreur
  `osc_reply_handler!`, qui existent déjà ; l'état de vue qu'il porte
  (`_APP_GRAPH_LAYOUT`, `_APP_SCOPE_RESERVOIR*`) part dans l'UI.
- `secs` / `msecs` (`core_tidal.jl`) et `slot(n)` (`mix_helpers.jl`)
  reçoivent le tempo et le scheduler par contexte au lieu de lire le
  global.

**Bilan au 2026-12-18.** FF-COUCHES passe de 41 à 22 entrées ; `core` et
`io` n'en ont plus aucune. Ce qui a été fait, et où ça s'écarte du plan :

- **Routeur** : `event_to_osc` et ses aides (`_DIRT_FX_KEYS`, hauteur et
  durée des synths utilisateur, `_is_user_synth`) quittent
  `io_scheduler.jl` pour `plugin_routing.jl` (couche plugin). Le
  scheduler reçoit un `SchedulerHooks` (routeur et observateurs), par
  défaut `DEFAULT_SCHEDULER_HOOKS`. Écart : le routeur n'est pas construit
  par la racine mais branché par `plugin_routing.jl` au chargement
  (`set_scheduler_route!(event_to_osc)`) ; la racine n'a pas de logique.
  Il garde la signature `route(ev; cps) -> OSCMessage` d'`event_to_osc`,
  et non `(adresse, args)`, pour que l'`event_to_osc` public ne change pas.
- **Observateurs** : `on_scheduler_fire!` (miroir des drones, notes de
  l'accordeur) et `on_slot_release!` (drones). `_drone_mirror!` reçoit
  les défauts du synth par argument : `synth_drone.jl` ne passe plus par
  le registre. Les tests de drones passent par les observateurs.
- **Scope** : `/ressac/midi` et `/ressac/level` passent par la table de
  `osc_reply_handler!`, déplacée dans `io_osc.jl` (inclus avant les
  fichiers qui s'y inscrivent). L'état de vue (`_APP_GRAPH_LAYOUT`,
  `_APP_SCOPE_RESERVOIR*`) est dans `app_scope.jl`.
- **`_LIVE_SCHEDULER`** est défini dans `io_scheduler.jl` et lu par
  `live_scheduler()` (50 sites de `src/`). Les plugins et les tests qui
  l'écrivent gardent le nom.
- **`secs`, `msecs`, `slot(n)`** lisent `session_context()` : le scheduler
  pose un `SessionContext` (son tempo, ses slots) pendant qu'il interroge
  un pattern ; hors de sa boucle, la session en cours. Changement voulu :
  un scheduler qui n'est pas celui de la session (tests, rendu hors
  ligne) donne désormais son propre tempo à `secs` (test 10b).
- Un global de plus pour FF-GLOBAUX (`_SESSION_FALLBACK`, 189), et
  `DEFAULT_SCHEDULER_HOOKS`, que la mesure ne voit pas (§ 4.3 de
  `docs/architecture.md`).
- Tests de frontière 10 et 10b : le scheduler seul, avec un routeur et des
  observateurs de test.

## A3 — L'état du scope et les fils

- Un `ScopeState` (io) porte les données du scope, des orbits et de
  l'entrée audio ; le listener remplace des valeurs entières, le rendu lit
  un instantané. Les écarts visés : les `_APP_ORBIT_*` écrits case par
  case, l'`empty!` sur un vecteur déjà publié (`io_scope.jl:252`), et
  `_APP_SCOPE_TYPE` écrit depuis l'UI par `_app_scope_set!`.
  (`_APP_SCOPE_DATA`, remplacé en entier, est déjà conforme.)
- Le listener s'arrête avec `stop_live!` (il n'est jamais arrêté
  aujourd'hui).
- Le `@async` de `_export_current_synth!` (`app_transport.jl`, qui écrit
  aussi le journal depuis sa tâche) passe par `_background!`.
- Les deux `Timer` à rappel (`nrt_analysis.jl`, `session_keyboard.jl`)
  sont relus : ce qu'ils touchent, et depuis quel fil.
- `pane_synthdoc.jl` lit `p.impacts` sous son verrou ; `_GA_SLOT_LEVEL`
  idem.

**Bilan au 2026-12-19.** FF-TÂCHES passe de 7 à 5 fichiers, tous
justifiés (`docs/architecture.md`, R4). Ce qui a été fait :

- **`ScopeState`** (`io_scope.jl`) : type de scope, dernière trame
  (`ScopeFrame`), mètres des orbits (`OrbitMeters`, des tuples) et entrée
  audio (`AudioIn`), chacun dans un champ `@atomic`, remplacé en entier.
  Écart au plan : pas de verrou mais des valeurs immuables dans des champs
  atomiques, ce que le modèle mémoire de Julia garantit. Les mètres des
  orbits se mettent à jour par `modifyfield!`. Le `empty!` sur une trame
  publiée est remplacé par la publication d'une trame vide. Accès :
  `scope_type()`, `scope_frame()`, `orbit_meters()`, `audio_in()` ; le
  plugin reservoir lit `audio_in_level()`.
- **L'écoute OSC** s'arrête avec `stop_live!` (`_stop_app_scope_listener!` :
  le socket fermé débloque `recv`).
- **`_export_current_synth!`** passe par deux `_background!` enchaînés :
  les attentes en fond, tout ce qui touche à l'app (jouer le son, fermer la
  prise, le journal) dans les suites, sur la tâche UI. Petit changement : si
  le son ne joue pas, la prise est quand même fermée au bout de la durée.
- **La mesure d'impacts** (`P`, `pane_synthdoc.jl`) passe par
  `_background!` : le pane n'est plus écrit que par la tâche UI, son verrou
  disparaît.
- **Les deux `Timer`** sont des chiens de garde qui tuent un processus
  externe ; commentés. Celui de `session_keyboard.jl` est désormais fermé
  même si la lecture échoue.
- **`_GA_SLOT_LEVEL`** : écrit et lu sous `_GA_LEVEL_LOCK`, le pane lit une
  copie (`_slot_levels()`).
- **FF-GLOBAUX** compte désormais les instances de `mutable struct` de
  `src/` (angle mort du § 4.3). Elle passe de 189 à 182 : 10 `Ref` du scope
  en moins, `SCOPE_STATE` en plus, et deux entrées qui existaient déjà sans
  être vues (`_PANE_MODE`, `DEFAULT_SCHEDULER_HOOKS`).
- Test de frontière 11 : `stop_live!` ferme l'écoute et rend son port.

## A4 — `SynthDSL` sans paramètres cachés

- `play_synth` reçoit sa sortie OSC (sur le modèle de
  `synth_audition.jl`, qui la reçoit déjà) et ses options en arguments ;
  les trois `Ref` de `plugin_registry.jl` disparaissent, et avec elles les
  sauvegardes/restaurations à la main de six appelants (`app_drone.jl`,
  `app_explore_slot.jl`, `app_sound.jl`, `app_synth.jl`, `atelier.jl`,
  `plugin_handlers.jl`).
- L'enregistrement d'un son compilé passe par un callback fourni par la
  couche plugin.
- Au passage, l'idiome `send_osc(osc, encode(OSCMessage(…)))`, recopié
  environ 26 fois dans `src/`, passe par une seule fonction : il existe
  déjà deux aides locales (`_send`, `_drone_send`) à unifier.

**Bilan au 2026-12-19.** FF-COUCHES passe de 22 à 16 entrées (plus rien
depuis `synth_*.jl`), FF-GLOBAUX de 182 à 180.

- **`SynthOutput`** (`synth_dsl.jl`) dit ce que `play_synth` fait d'un son
  compilé : `:play` (`/ressac/evalAndPlay`, avec la note d'audition),
  `:install` (`/dirt/evalSC` du son et de son jumeau à porte) ou
  `:capture` (rien n'est envoyé, la variante drone est rendue). Son client
  OSC est un champ : `nothing` prend la session live.
- **Écart au plan** : `play_synth` est appelé par la macro `@synth`, au
  milieu d'un texte que l'appelant évalue ; il ne peut donc pas recevoir
  d'arguments de cet appelant. La sortie se passe soit en argument
  (`out = …`, pour un appel direct), soit par `with_synth_output(f, out)`,
  une portée dynamique qui se défait seule, même sur une erreur. D'abord
  un `task_local_storage` (Ressac tenait Julia 1.10), c'est une
  `ScopedValue`, vue des tâches filles, depuis le passage à Julia 1.13
  (`20261221_julia_113_decision.md`).
- Les trois `Ref` de `plugin_registry.jl` disparaissent, avec les
  sauvegardes et restaurations à la main des six appelants.
- **L'inscription au registre** passe par un crochet :
  `on_synth_compiled!` (couche synth), rempli par `plugin_handlers.jl`
  avec `register_dsl_synth!` (couche plugin, public). FF-GLOBAUX : trois
  `Ref` en moins, le crochet `_ON_SYNTH_COMPILED` en plus.
- **L'idiome d'envoi** : `send_osc(client, adresse, args)` (`io_osc.jl`)
  remplace les 30 copies de `send_osc(c, encode(OSCMessage(…)))` de `src/`
  (le plan en comptait 26 : quatre tenaient sur plusieurs lignes), plus
  deux dans le plugin `sc-discoverer` ; `live_send(adresse, args)`
  (`io_scheduler.jl`) envoie par la session live et rend `false` sans
  elle. `_send` (`synth_audition.jl`) et `_drone_send` (`synth_drone.jl`)
  disparaissent.
- Test de frontière 12 : un son compilé va où on le dit, sans session
  live, et le contexte se défait après une erreur.

## A5 et A6 — Un seul mode, `RessacApp` en parties

Mode par mode, dans l'ordre de `20261218_mode_unique_decision.md` : pause,
piano et tap (avec `PianoState` / `TapState`), loop et MODUL, les
`pending_*`, puis les modales (37 champs, un état par modale). Chaque
étape fait baisser FF-MODES et FF-APP.

**Bilan du premier lot, au 2026-12-21.** FF-MODES passe de 17 à 13
champs, FF-APP de 142 à 132.

- `InputMode` (`src/app_input_mode.jl`) : `NormalMode`, `PausedMode`,
  `PianoMode`, `TapMode`, dans le champ `m.mode`. `_active_layers` lit ce
  champ ; entrer en piano fait sortir du tap, et l'inverse, par
  construction (le défaut relevé dans la décision).
  `_leave_mode!(m, T)` revient au normal seulement si l'on est encore en
  `T`.
- **Écart à la décision** : `PianoMode` et `TapMode` ne portent pas leur
  état. Celui-ci vit dans `m.piano::PianoState` et `m.tap::TapState`, parce
  qu'une partie doit survivre au mode : l'octave et le son du piano restent
  d'une séance à la suivante, et le tap relit ses coups juste après en être
  sorti (`_tap_commit!`). Ce sont des parties de l'app au sens de R7, qui
  préparent A6.
- Les 13 champs `paused`, `piano_*` (6) et `tap_*` (6) deviennent `mode`,
  `piano` et `tap`. Le paramètre `mode` de `_tap_start!` (`:pattern`,
  `:loop`, `:tempo`) s'appelle `kind` dans `TapState`.

**Bilan du deuxième lot, au 2026-12-21.** FF-MODES passe de 13 à 11
champs, FF-APP de 132 à 130.

- `LoopMode(rec::LoopRec)` et `ModulMode(s::ModulState)` : ici l'état
  meurt avec le mode, comme le prévoyait la décision. `LoopRec` passe de
  `app_model.jl` à `app_input_mode.jl`. Lecture : `loop_recording(m)` et
  `modul_state(m)` (`nothing` hors du mode).
- MODUL cède toujours aux modales, qui ne sont pas encore dans `m.mode` :
  la couche MODUL ne s'empile que si `m.modal === :none`.

**Bilan du troisième lot, au 2026-12-21.** Le mode pane devient
`PaneMode` dans `m.mode`. Il n'était pas un champ de `RessacApp` mais un
global (`_PANE_MODE`, `workspace_keymap.jl`) partagé par toutes les apps :
FF-MODES et FF-APP ne bougent pas, FF-GLOBAUX passe de 180 à 179 et
FF-TESTS-PRIVÉS de 465 à 464. Les tests qui remettaient ce global à faux
après chaque création d'app n'en ont plus besoin (une app neuve est en
`NormalMode`) ; ceux qui le font en cours de test écrivent
`app.mode = Ressac.NormalMode()`.

**Bilan du quatrième lot, au 2026-12-21.** Les cinq `pending_*`
(`pending_leader`, `pending_find`, `pending_gc`, `pending_obj`,
`pending_atelier`) deviennent des modes : FF-MODES passe de 11 à 6, FF-APP
de 130 à 125 ; FF-GLOBAUX et FF-TESTS-PRIVÉS ne bougent pas.

- Écart avec la décision : elle prévoyait un seul
  `PendingMode(kind::Symbol, data::Any)`. *Analyse :* j'ai pris un type
  abstrait `PendingMode` et cinq types concrets (`LeaderPending`,
  `FindPending(motion)`, `CommentPending(obj)`, `ObjectPending(op, kind)`,
  `AtelierPending`), comme `LoopMode(rec)` : la pile teste
  `m.mode isa FindPending` au lieu de comparer un symbole, et la donnée
  garde son type au lieu de passer par `Any`.
- Changement de comportement voulu : une attente ne survit plus à un autre
  mode. Avant, `f` puis `Ctrl-w` puis Échap laissait `pending_find` posé,
  et la touche suivante était prise comme cible de `f` ; désormais
  `PaneMode` remplace `FindPending`. Test : « une seule touche en attente »
  (`test_editor_keys.jl`). La ligne de commande (`:`) n'est pas un mode et
  ne touche pas à `m.mode` : Espace puis `:` garde le leader, comme avant.
- Restent, dans FF-MODES : `modal` et `help_return` (lot suivant, les
  modales et leurs 37 champs), puis `visual_active`, `visual_kind`,
  `placeholder_active` (la superposition de la décision) et
  `vim_in_insert`, que la décision ne range nulle part. *À trancher* au
  moment de la superposition.

**Bilan du cinquième lot, au 2026-12-21.** `modal` et `help_return`
deviennent `ModalMode(kind, ret)` dans `m.mode` : FF-MODES passe de 6 à 4,
FF-APP de 125 à 123 ; FF-GLOBAUX et FF-TESTS-PRIVÉS ne bougent pas (les
tests lisent `Ressac.modal_kind(app)`, un nom public).

- `kind` reste un symbole, comme dans la décision : une vingtaine de
  modales sont dispatchées par symbole (`_MODAL_SCOPES`, le rendu, la
  souris), et un type par modale serait un autre chantier.
- `ret` généralise `help_return`. Une modale garde le mode qu'elle
  recouvre et le rend en se fermant (`_close_modal!`) ; une modale qui en
  remplace une autre hérite de ce mode ; l'aide garde la modale entière et
  la rend (`_close_help!`). La règle « MODUL cède aux modales » n'a plus
  lieu d'être : une modale ouverte sur MODUL (l'aide, d'un clic) est le
  mode, et MODUL revient à sa fermeture avec sa réglette.
- Changements de comportement voulus, testés dans `test_help.jl`
  (« modales dans le champ de mode ») :
  - `Ctrl-w` ne pose plus le mode pane sur une modale ouverte (il
    l'effacerait) ; avant, le mode pane passait devant la modale.
  - Une modale ouverte d'un clic sur le piano, le tap ou la pause prend le
    clavier, puis rend ce mode ; avant, ces modes passaient devant elle et
    la modale restait affichée sans touches. *Analyse :* conséquence non
    testée, le MIDI ne joue plus dans le piano tant qu'une modale le
    recouvre (`app_midi.jl` lit `m.mode isa PianoMode`).
- **Écart au plan** : la décision voulait faire migrer les 37 champs des
  modales avec elles. Ce lot ne déplace que le mode ; l'état de chaque
  modale (environ 35 champs selon le relevé de la décision : `browse_*`, `sccode_*`, `evolve_*`,
  `listing_*`…) devient une partie à l'étape A6, dont c'est l'objet
  (`RessacApp` ≤ 60 champs). *Analyse :* un seul lot aurait touché la
  plupart des fichiers `modal_*` en plus des ~200 lectures de `m.modal`.
- Restent dans FF-MODES : `visual_active`, `visual_kind`,
  `placeholder_active` (la superposition de la décision) et
  `vim_in_insert`, que la décision ne range nulle part. *À trancher* : la
  superposition est le dernier lot d'A5.

**Bilan du sixième lot, au 2026-12-21 : A5 est faite.** FF-MODES atteint
sa cible : `app_mode_fields` = `mode` et `overlay` (la regex de
`test_architecture.jl` les compte désormais, pour qu'un retour en arrière
se voie). FF-APP passe de 123 à 110 ; FF-GLOBAUX et FF-TESTS-PRIVÉS ne
bougent pas (les tests lisent `Ressac.visual_sel(app)` et
`Ressac.placeholders(app)`, des noms publics).

- `overlay::Union{Nothing,VisualSel,Placeholders}`, comme dans la
  décision. Chaque valeur porte son buffer (`ed`) : `transient_ed`
  disparaît. `VisualSel` est immuable (on en ouvre une autre),
  `Placeholders` mutable (le trou courant avance, les colonnes suivent la
  frappe). Neuf champs deviennent un.
- `vim_in_insert`, que la décision ne rangeait nulle part. *Analyse :* ce
  n'est pas un mode de l'app mais l'état de la répétition `.` (« une
  insertion est en cours d'enregistrement ») ; l'insertion elle-même est
  `ed.mode`, que la décision laisse au `CodeEditor`. Il part avec les cinq
  autres champs du `.` dans `vim::VimRepeat`, une partie au sens de R7.
- Changement de comportement voulu : un seul overlay. Avant, `V` sur des
  trous de snippet ouverts empilait les deux couches ; désormais la
  sélection ferme les trous. Test : « U9 » (`test_editor_edit.jl`).

- Prochaine étape : A6 (`RessacApp` en parties, ≤ 60 champs), à commencer
  par l'état des modales.

**Bilan d'A6, au 2026-12-21.** FF-APP passe de 110 à 45 champs
(objectif ≤ 60). Dix-neuf parties, dans `src/app_parts.jl` (nouveau
fichier, inclus juste avant `app_model.jl`) :

- une par modale qui a plus qu'un picker : `ModalText` (la vue et le
  défilement des modales texte, `:explain`, la liste longue), `HelpState`,
  `SnipState`, `ReserveState`, `SccodeState`, `BrowserState`,
  `EvolveState`, `AudioOut` (`:sorties`) ; les modales à un seul picker
  gardent leur champ (`synthlib`, `pats`, `palette`, `at_pk`) ;
- `ScreenCache` : ce que le dernier rendu laisse (caches du playhead, des
  pixels et des pistes, lignes flashées, zones cliquables, rectangles
  mémorisés). *Analyse :* les regrouper prépare A7, qui doit séparer ce
  que `view` écrit de l'état de la session ;
- `Completion` (les candidats et la suggestion fantôme), `PrefixState`
  (which-key), `SlotState`, `SessionInfo`, `ExploreState`, `ShowFlags`
  (pistes, pixels, rangées, calme), `VoletState`, `ScopeView`,
  `AuditionT` (la note de T et T tenu ; `AuditionState` existe déjà dans
  `synth_audition.jl`), `RecordingState`.

`RessacApp` range ses 45 champs par thème (mode de saisie, modes à
état, modales, session et slots, écran) au lieu de l'ordre d'arrivée.
Les accès changent de forme (`m.sccode_page` → `m.sccode.page`,
`m.ghost` → `m.completion.ghost`, `m.volet` → `m.volet.which`) ; la
réécriture est mécanique (une regex limitée aux receveurs `m`, `app`,
`app2`, `app3`, qui laisse `cl.completion_*` de `CommandLine` et
`p.explain_lines` d'une pane), sur 60 fichiers dont les tests. Aucun
comportement ne change. FF-GLOBAUX, FF-MODES et FF-TESTS-PRIVÉS ne
bougent pas.

## A7 — `tick!` puis `view`

Déplacer de `TK.view` vers `tick!` : le vidage des files, `m.tick += 1`,
les `*_tick!`, `_sc_ping!`, `_patterns_preview_stop!`. Les zones
cliquables deviennent une valeur rendue par le rendu. Écrire FF-VUE :
rendre une frame ne change pas l'app (hors caches listés).

**Bilan d'A7, au 2026-12-21.** `tick!(m, now)` (nouveau
`src/app_tick.jl`) reprend ce que `TK.view` faisait avant de dessiner :
relayer les notices des threads, `_drain_jobs!`, `_midi_tick!`, puis hors
pause `m.tick += 1`, l'horloge des éditeurs, l'onglet de la réserve,
`_patterns_preview_stop!`, le dézoom au changement de focus, les sept
`*_tick!` et `_sc_ping!`. Tachikoma 2.1 appelle `pre_render!(model)` juste
avant `view` à chaque frame (`src/app.jl` de Tachikoma, boucle de
`app`) : `TK.pre_render!(m::RessacApp) = tick!(m)`. Les tests rendent par
`_frame!(app, frame)` (`test/helpers.jl`), qui joue cette même séquence ;
166 appels à `Tachikoma.view` y sont passés.

FF-VUE (`test/test_view_pure.jl`) : après une frame complète, une empreinte
de l'état (chaque feuille de chaque champ, en descendant dans les
structures) avant et après un rendu seul doit être identique, dans cinq
situations (départ, aide, visuel, insertion, piano) ; un sixième test
vérifie que `m.tick` n'avance qu'au tick. J'ai vérifié que la mesure
mord : en injectant `m.tick += 1` et une bascule de `m.help.expanded` dans
`view`, 7 des 9 assertions échouent.

- **Écart au plan** : les zones cliquables ne deviennent pas une valeur
  rendue. Tachikoma appelle `view(model, frame)` sans rien en attendre et
  la souris passe par `update!` ; elles restent dans `m.screen`
  (`ScreenCache`, A6), la seule partie que le rendu écrit et que FF-VUE
  exclut.
- *Limite* : la mesure part d'une frame posée ; elle voit un rendu qui
  écrit à chaque frame, pas une écriture faite une seule fois au premier
  rendu. La largeur des volets se règle ainsi au rendu (la taille de
  l'écran n'est connue que là), et c'est voulu.

## Bilan d'A8 (2026-12-21)

**Le code `[julia]` d'un plugin vit dans son module.** `_handle_julia`
(`src/plugin_handlers.jl`) crée un module neuf à chaque chargement et y
inclut les fichiers ; `plugin_module(nom)` le rend
(`src/plugin_capabilities.jl`). Ce que le joueur voit
(`plugin_exports`) : les noms publics du module (`Chaos`, `chaos`,
`Reservoir`, `reservoir`, `ScDiscoverer`) et ce qu'il fait entrer par
`using .Sous` (`adex`, `spike_burst`… du plugin reservoir). Ces noms sont
liés chez le joueur en `const`, remplacées à chaque rechargement, au lieu
d'empiler des `using` : c'est ce qui rendait `adex` ambigu au second
chargement (test 5b, maintenant `@test`). Les noms d'un joueur restent ceux
d'avant : `Chaos.lorenz()`, `reservoir.adex(…)`, `adex(…)` nu.

**Le cœur demande des capacités.** Le scope passe par
`scope_attach`/`scope_graph`, que le plugin reservoir remplit
(`register_scope_adapter!`) ; `:sc-rediscover` et `:sc-cache-info` sont
des commandes du plugin sc-discoverer (`register_plugin_command!`), que le
dispatch `:`, la complétion et la palette trouvent comme les autres ; le
dossier des sons du joueur est `user_synths_dir()`. FF-PLUGIN-NOMMÉ : 13 →
0. Tests ajoutés : test 6 (deux plugins ne s'écrasent pas ; un nom repris
par un autre plugin est signalé), l'adaptateur de scope
(`test_reservoir.jl`), les commandes du plugin (`test_plugin_rules.jl`,
`test_command_docs.jl`).

**Écarts avec la décision.**

- Le module n'est pas lié en `Ressac.Plugins.<Nom>` : il est anonyme et
  rangé dans un registre (`plugin_module`). *Analyse :* lier un nom dans le
  module du paquet au moment de l'exécution est possible, mais un registre
  se vide avec les autres (`_reset_registries!`) et ne laisse rien derrière
  un plugin retiré.
- Les noms sont encore liés dans `Main` (`_expose_plugin!(Main, …)`) : le
  module de session est A9. FF-MAIN compte cet appel (le détecteur le
  reconnaît désormais, directement ou par `invokelatest`). Conséquence
  jusqu'à A9 : un plugin retiré laisse ses anciens noms dans `Main`.
- FF-PLUGIN-NOMMÉ ignore la déclaration d'un nom de plugin en `const`
  (`USER_SYNTHS_PLUGIN = "user-synths"`) : c'est le réglage, pas une
  répétition.
- FF-GLOBAUX passe de 179 à 183 (les quatre registres de
  `plugin_capabilities.jl`) et FF-TESTS-PRIVÉS de 464 à 465
  (`_capability_registries`, pour que la suite remette ces registres entre
  deux fichiers). Ces registres sont ceux que demande la décision ; ils
  suivent la règle d'enregistrement commune (`_register!`).

## Bilan d'A9 (2026-12-21)

**Le code du joueur s'évalue dans `Ressac.Session`.** Un module défini
dans `src/plugin_session.jl` (`using Ressac`, `using Ressac.SynthDSL`),
rendu par `player_module()`. Les 9 fichiers qui faisaient `Core.eval(Main,
…)` (blocs `@dN`, cascade, variations, réserve, `:eval` hors grille,
aperçu d'une ligne) y évaluent ; le loader y lie les noms des plugins ;
`:scope reservoir <var>` y cherche la variable ; `live()` ne fait plus
`using Ressac.SynthDSL` dans `Main`. FF-MAIN : 9 → 0. Tests : le nom
d'un bloc évalué est dans `Ressac.Session` et pas dans `Main` (test 8) ;
une image neuve livre `Ressac.Session` vide (test 5c).

**Mesure ajoutée : FF-SYNTHDSL**, 9 fichiers gelés (le code `@synth` du
joueur et des plugins, évalué dans `SynthDSL`). Les déplacer n'est pas
fait : ce code est évalué dans `SynthDSL` pour que les noms du DSL s'y
résolvent (commentaire de `src/modal_synth_library.jl:108`), y compris
ceux qu'il n'exporte pas ; l'évaluer ailleurs demande de vérifier quels
noms chaque son utilise. *Analyse :* à
traiter avec les sous-modules (A10), où `SynthDSL` devient un module
comme les autres.

**Choix et écarts.**

- Un seul module pour le processus, pas un neuf par session (la décision
  laissait les deux) : un `restart_live!` garde les variables du joueur,
  comme avant. *Conséquence :* les noms d'un plugin retiré restent jusqu'à
  la fin du processus.
- Le module est rangé dans la couche plugin (`plugin_session.jl`) : le
  loader y lie les noms des plugins, et la couche plugin est sous live et
  ui. Le ranger en live faisait dépendre le loader d'une couche plus haute
  (FF-COUCHES l'a refusé).
- À la REPL, `Main` ne voit plus les noms du joueur ni ceux des plugins
  (`Chaos`, `adex`…) : `Ressac.Session.Chaos` ou `using Ressac.Session`
  ne suffit pas (les noms liés n'y sont pas exportés). *Analyse :* l'usage
  documenté passe par l'app (`live()`) ; la REPL garde l'API de Ressac
  (`d!`, `set_pattern!`…), qui ne change pas.
- `sessions/` n'existe pas dans le dépôt et le wiki n'écrit nulle part
  `Main.` : rien à migrer côté joueur.

## Bilan d'A10, lots 1 à 4 (2026-12-21)

**Lot 1 : FF-COUCHES vide.** Les 16 dépendances vers le haut venaient
toutes de `live()`, qui lance l'application, rangée dans `live_boot.jl`
(couche live). `live()` et `_request_alternate_keys` passent dans
`src/app_live.jl` (couche ui). Rien d'autre ne bouge.

**Lot 2 : la couche core dans son module, `Ressac.Patterns`.** Les neuf
fichiers `core_*.jl` et `mix_helpers.jl` sont inclus dans `module
Patterns` (`src/Ressac.jl`) ; Ressac importe ses 439 noms un à un
(`import .Patterns: …`, `import` parce que d'autres couches leur ajoutent
des méthodes). Pour le reste de Ressac, pour les tests et pour le joueur,
rien ne change. Ce qui change : un fichier core qui appellerait un nom d'une
couche plus haute échoue maintenant au chargement (le nom n'existe pas
dans `Patterns`), plus seulement dans FF-COUCHES. Garde-fou ajouté :
FF-SOUS-MODULES (`test/test_architecture.jl`) échoue si un nom de
`Patterns` manque à la liste d'import.

**Écart de nom.** Le plan disait `Ressac.Core` ; `Core` est le module de
Julia (`Core.eval` partout dans Ressac), un sous-module de ce nom le
masquerait. Même chose pour `IO` (le type de Base) à la couche suivante.

**Lot 3 : la couche io dans `Ressac.Transport`.** Les quatre `io_*.jl`
(`io_scope.jl` remonte à côté des trois autres : il n'utilisait rien de ce
qui était inclus entre eux). `Transport` importe les noms de `Patterns` ;
Ressac importe les 112 que `Transport` définit lui-même. `_advance!`,
défini en core et en io (FF-DOUBLONS), reste une seule fonction : io lui
ajoute des méthodes par l'import, comme avant dans l'espace plat.
FF-SOUS-MODULES couvre les deux modules.

**Lot 4 : la couche synth dans `Ressac.Synth`.** Ses 20 fichiers sont
regroupés ; trois étaient inclus parmi ceux de l'UI (`synth_audition.jl`,
`genome_edit.jl`, `sc_synthdef.jl`) et remontent avec les autres. `Synth`
importe `Patterns`, `Transport` et deux noms de la racine
(`_project_dir`, `SYNTH_SEEDS_PLUGIN`) ; Ressac importe les 373 noms que
`Synth` définit. `SynthDSL` devient `Ressac.Synth.SynthDSL`, toujours
joignable en `Ressac.SynthDSL` (importé), et la racine garde son `using
.SynthDSL` (fait avant par `synth_library.jl`, inclus à la racine) ;
`SynthDSL` importe `live_scheduler` et `send_osc` de `Transport`.

**Lot 5 : la couche plugin dans `Ressac.Plugins`.** Les cinq fichiers
`plugin_*.jl` et `extension_registry.jl` étaient inclus en trois endroits
de `Ressac.jl` (registre et capacités avant la couche synth, les
extensions entre deux blocs d'UI, handlers, routage et session plus
loin) ; ils sont regroupés juste après `Synth`. `Plugins` importe `Patterns`, `Transport`, `Synth`, fait `using
..SynthDSL` et prend sept noms de la racine (les chemins de `paths.jl`) ;
Ressac importe les 113 noms que `Plugins` définit. Le module du joueur
devient `Ressac.Plugins.Session`, toujours joignable en `Ressac.Session`
(importé) ; il fait `using ...Ressac` et `using ...Ressac.SynthDSL`.

**Lot 6 : la couche live dans `Ressac.Live`.** `live_boot.jl` et
`live_api.jl` (inclus avant la couche synth) et `mod_links.jl` (inclus
après les plugins) sont regroupés dans `module Live`, après `Plugins`.
`Live` importe les quatre couches du dessous, `SynthDSL`, `TOML` (pour
`midi.toml`) et les chemins ; Ressac importe ses 129 noms, dont les
macros `@d1`…`@d64`.

**Écart : pas de `Ressac.UI`.** Le plan visait un module par couche,
ui compris. *Analyse :* un sous-module sert à transformer une flèche
vers le haut en erreur de chargement ; rien n'est au-dessus de l'ui, un
module `UI` n'en attraperait aucune. Il coûterait une liste d'import de
plus (96 fichiers inclus après `Live`) pour séparer l'ui de la racine de
composition, qui n'a plus que `paths.jl`, les exports et la charge de
précompilation. La décision des couches laisse ce choix (point 4,
« ou reste dans la racine »). À reprendre si la racine grossit.

**Lot 7 : Aqua.jl et ExplicitImports.jl** (`test/test_qualite.jl`,
versions 0.8.19 et 1.15.0, les dernières du registre General au
2026-12-18). Aqua a trouvé trois choses, corrigées : `every(4, 1, p)`
était ambigu entre `every(n, f, p)` et `every(n, décalage, f)` (aucune des
deux n'a de sens, la nouvelle méthode lève une `ArgumentError` qui dit
quoi écrire) ; `cat(ps::Pattern{T}...)` laissait `T` non lié pour
`cat()` (au moins un pattern exigé) ; `Test` n'avait pas de borne de
compat. `Aqua.test_all` passe ensuite sans rien désactiver.

ExplicitImports : quatre vérifications tiennent (imports et accès
qualifiés via le module propriétaire, pas d'auto-qualification, imports
explicites de noms publics). Les sous-modules n'ont plus d'import
implicite (`using Random: Random`, `using Sockets: …` dans `io_osc.jl`).
Deux mesures sont des cliquets gelés dans le test : les 19 imports
implicites de la racine (les `using Tachikoma`, `Dates`, `HTTP`… de
l'UI) et 33 accès qualifiés à des noms non publics (Tachikoma surtout,
que `tk_patches.jl` corrige, et des internes de Base). Les imports
« périmés » ne sont pas vérifiés : les listes `import .X: …` reprennent
tous les noms d'une couche, la plupart inutilisés par la racine par
construction. *Analyse :* les réduire à ce que la racine et les tests
utilisent vraiment est un chantier à part, qui toucherait l'API vue
par `Ressac.nom`. `Ressac.Plugins` reste inanalysable pour
ExplicitImports (l'`include` dynamique des modules de plugin).

## A8 et A9 — Plugins et joueur hors de `Main`

Suivre `20261218_plugins_bac_a_sable_decision.md`. Avant de basculer le
joueur dans un module de session, relire `sessions/` et les exemples du
wiki pour les noms qu'ils prennent dans `Main`. A9 traite aussi les 9
sites qui évaluent le code `@synth` du joueur dans `SynthDSL`
(`Core.eval(SynthDSL, …)`, `include_string(SynthDSL, …)`, un
`invokelatest(Core.eval, SynthDSL, …)`), que FF-MAIN
ne mesure pas encore : y ajouter une mesure avant de les déplacer.

## A10 — Les sous-modules

Une couche par sous-module, de bas en haut (`Core` d'abord, qui n'a plus
de dépendance après A2). Puis brancher Aqua.jl (`test_all`, en documentant
chaque vérification désactivée) et ExplicitImports.jl
(`check_no_implicit_imports`, `check_all_qualified_accesses_are_public`).

## A11 — Les fitness functions dynamiques

- **FF-ALLOC** : `@allocated` d'un tick après chauffe = 0, puis
  AllocCheck.jl sur le point d'entrée du tick.
- **FF-GIGUE** : un harnais sans terminal ni audio, 10⁵ ticks, retard sur
  l'échéance ; budget exprimé en fraction de la période du tick (p99 et
  max). En nightly, sur une machine stable si possible.
- **FF-RENDU** : une frame 120×40 dans un `IOBuffer`, suivie par
  BenchmarkTools / AirspeedVelocity ; informatif sur les PR, bloquant en
  nightly.
- **FF-JET** : `@test_opt` sur le tick, sur le job `min` en exigeant
  `JET.JET_AVAILABLE` (voir `20261221_julia_113_decision.md`).

### Bilan d'A11 (2026-12-21)

**FF-ALLOC** (`test/test_alloc.jl`, en CI). Mesure : `@allocated
step_to!` sur un scheduler qui envoie dans un puits, 200 ticks de 25 ms
après 50 de chauffe. Un tick vide allouait 320 octets : `_advance!`
prenait le verrou par `lock(s.lock) do … end`, dont la fermeture mettait
ses variables en boîte (`Core.Box`), et créait deux vecteurs vides à
chaque tick. Passé à `lock … try … finally` et sans vecteur quand il n'y
a rien à installer : 0 octet, testé strictement. **Écart :** la cible
« zéro allocation par tick » n'est pas tenue avec des patterns : de 431
octets/tick (un slot `silence`) à 25 604 (`n + gain`). Ces budgets sont
gelés (+25 % fait échouer, −25 % demande de les abaisser). La couverture
et `--check-bounds=yes` ne changent pas ces nombres (mesuré). *Analyse :*
le gros du coût vient de ce que chaque tick (25 ms) interroge un cycle
entier de chaque pattern et jette ce qui tombe hors de sa fenêtre : à
`cps = 0,5`, 80 requêtes du même cycle. Garder la requête d'un cycle
d'un tick à l'autre serait le levier ; il faut d'abord savoir ce qui la
rend impure (contexte de session, `slot(n)`, tempo). AllocCheck.jl
attendra : `invokelatest` et les arguments OSC `Vector{Any}` le feraient
tout rejeter.

**FF-GIGUE** (`test/perf/gigue.jl`, workflow `perf.yml`). Le vrai scheduler
tourne en temps réel sur quatre slots (32 événements par cycle) ; la
sortie note l'heure d'envoi et l'horodatage de chaque bundle. Le retard
est mesuré au-delà du pire cas sans gigue (`lookahead − période`), en
fraction de la période du tick. Budget : p99 ≤ 0,5, max ≤ 1 (au-delà,
l'événement part après son heure). En local (conteneur, 800 ticks, deux
essais) : p99 0,07, max 0,08 et 0,76. Une chauffe à la main compile
d'abord requêtes et encodage, sinon les premiers ticks mesurent le
compilateur (p99 19 périodes sans elle). **Écart :** 2·10⁴ ticks (8
minutes) au lieu de 10⁵ (42 minutes) par nuit.

**FF-RENDU** (`test/perf/rendu.jl`). Une app neuve peint dans le tampon
d'un `TestBackend` 120×40 (`pre_render!` puis `view`). Dans la suite,
sur chaque PR : affiché seulement. Dans `perf.yml` : la médiane doit tenir
sous 8 ms, la moitié d'une frame à 60 Hz ; en local elle est de 0,3 à
0,6 ms. **Écart :** ni BenchmarkTools ni AirspeedVelocity, un `@elapsed`
sur 200 frames suffit à attraper un ordre de grandeur ; le suivi fin
d'une PR à l'autre reste à faire.

**FF-JET** (`test/test_jet.jl`). `JET.report_opt(step_to!, …)` filtré
sur Ressac : 10 rapports de dispatch dynamique (arguments OSC
`Vector{Any}`, dictionnaire de `Pattern` abstraits, observateurs
stockés, `task_local_storage` du contexte de session). Plafond gelé à
10. Sous Julia 1.12–1.14, JET doit être disponible ; au-delà, le test se
saute.

**Le workflow `perf.yml`** (`.github/workflows/perf.yml`) : jeton en
lecture seule, actions épinglées par SHA comme `CI.yml`. Fusionné le
2026-12-21 en job nightly (`nightly.yml`, chaque nuit à 3 h 37 UTC) ;
**décision du 2026-12-22 (Rodolphe) :** chaque nuit, c'était trop, on le
lance à la main (`workflow_dispatch` seul). Un `schedule` se déclenche à
l'heure dite, que le code ait bougé ou non (la doc GitHub, « Events that
trigger workflows », § `schedule`, ne prévoit aucune condition sur les
changements). Il n'avait pas encore tourné : zéro exécution au
2026-12-22 10 h UTC. Le bouton « Run workflow » n'apparaît que si le
fichier est sur la branche par défaut (même doc, § `workflow_dispatch`).

## Ce que ce plan ne fait pas

- Pas de réécriture du moteur de patterns : `core_*` est déjà la partie
  la plus saine (aucune dépendance vers le haut sauf deux lectures du
  scheduler).
- Pas de changement visible pour le joueur, sauf A9 (le bac à sable), qui
  sera annoncé dans le wiki.
