# Architecture de Ressac : les règles

Ce document est **normatif** : il dit à quoi le code doit se conformer.
La visite guidée du code tel qu'il est vit dans
[`docs/wiki/10-architecture.md`](wiki/10-architecture.md) ; le chemin pour
passer de l'un à l'autre est dans
[`docs/journal/20261218_plan_architecture.md`](journal/20261218_plan_architecture.md).

Chaque règle a une **fitness function** : un test qui la mesure
(`test/test_architecture.jl`). Une règle que le code ne respecte pas
encore a ses écarts **gelés** dans `test/architecture/baseline.toml` : on
n'en ajoute pas, et chaque écart corrigé sort de la liste dans le même
commit. Changer une règle, c'est écrire une décision dans le journal
(§ 5) puis modifier ce document, le test et la baseline ensemble.

Rédigé le 2026-12-18, sur `main` @ `6e76746`.

---

## 1. Ce qu'on protège

Par ordre de priorité, et c'est l'ordre qui tranche quand deux règles
tirent dans des sens opposés :

1. **Le son ne s'arrête pas.** La boucle du scheduler n'attend personne :
   ni l'interface, ni un plugin, ni le code du joueur (ROADMAP, phase 1).
2. **Le code se lit dans un sens.** Pour comprendre une couche, on n'a
   besoin que des couches en dessous.
3. **Un état a un propriétaire.** On sait qui l'écrit, depuis quel fil,
   sous quel verrou.
4. **Le joueur peut tout évaluer sans casser l'app.** Ni ses noms, ni ses
   erreurs, ni ses plugins ne fuient dans le reste.

## 2. Les couches

Du plus bas au plus haut. La table qui range chaque fichier est
[`test/architecture/layers.toml`](../test/architecture/layers.toml) ; elle
fait foi.

| Couche | Rôle | Fichiers (aujourd'hui) | Ne connaît pas |
|---|---|---|---|
| `base` | où Ressac écrit sur le disque | `paths.jl` | tout le reste |
| `core` | le domaine pur : patterns, mini-notation, combinateurs, gammes | `core_*.jl`, `mix_helpers.jl` | le temps réel, l'OSC, les sons, l'UI |
| `io` | OSC, scheduler temps réel, écoute des retours de SC | `io_*.jl` | les sons, les plugins, la session, l'UI |
| `synth` | DSL de synthèse, parseur SC, génome, explorateur génétique, NRT | `synth_*`, `sc_*`, `genome*`, `ga_*`, `nrt_analysis.jl` | les plugins, la session, l'UI |
| `plugin` | chargement des plugins, registres qu'ils remplissent | `plugin_*.jl`, `extension_registry.jl` | la session, l'UI |
| `live` | la session de jeu : démarrage, `@dN`, liens de modulation | `live_*.jl`, `mod_links.jl` | l'UI |
| `ui` | l'application, tout ce qui se dessine ou se tape | `app_*`, `pane_*`, `modal_*`, `editor_*`, `workspace_*`… | — |

`src/Ressac.jl` est la **racine de composition** : il inclut tout, exporte
l'API et a le droit de tout connaître. C'est aussi le seul endroit où une
couche basse reçoit un comportement d'une couche haute (un *hook*, voir
R1).

**Cible** (décision [`20261218_couches_decision.md`](journal/20261218_couches_decision.md)) :
chaque couche devient un sous-module Julia (`Ressac.Core`, `Ressac.IO`,
`Ressac.Synth`, `Ressac.Plugins`, `Ressac.Live`, `Ressac.UI`). Un module
ne peut faire `using ..X` que vers une couche plus basse ; une flèche vers
le haut devient une erreur de chargement au lieu d'une ligne de baseline.

*Noms.* `Core` et `IO` sont déjà pris par Julia (`Core.eval`, le type
`IO`) : dans Ressac, un sous-module de ce nom les masquerait. La couche
core est donc `Ressac.Patterns`, la couche io `Ressac.Transport` ; la
couche synth est `Ressac.Synth`, la couche plugin `Ressac.Plugins`, la
couche live `Ressac.Live` (faits, A10 lots 2 à 6). La couche ui reste
dans la racine : aucune couche n'est au-dessus d'elle, un module de plus
n'y attraperait aucune flèche (la décision le permet, point 4).

## 3. Les règles

Chaque règle : l'énoncé, pourquoi, comment elle se mesure, où on en est.

### R1 — Les dépendances descendent

Un fichier n'utilise que des noms de sa couche ou des couches plus basses.
Quand une couche basse a besoin d'un comportement d'en haut (le scheduler
qui doit relâcher un drone, l'écoute OSC qui reçoit une note MIDI), elle
expose un **hook** (un callback ou une interface) que la racine ou la
couche haute remplit.

*Pourquoi :* aujourd'hui le scheduler (couche `io`) appelle directement
les drones (`synth`), les registres de plugins et la pane d'accordage
(`ui`) depuis son thread temps réel. Comprendre ou tester le chemin chaud
demande donc de connaître toute l'app.

*Mesure :* **FF-COUCHES**. Le test parse chaque fichier, relève les noms
qu'il appelle ou lit, et signale ceux qui sont définis dans une couche plus
haute.

*État :* **aucune** dépendance vers le haut depuis l'étape A10
(2026-12-21) : les 16 qui restaient venaient de `live()`, la racine de la
TUI, rangée dans `live_boot.jl` ; elle est passée dans `app_live.jl`
(couche ui). Les couches `core` et `io` n'en ont plus depuis l'étape A2 (2026-12-18,
41 auparavant), la couche `synth` depuis l'étape A4 (2026-12-19, 6
auparavant). Les hooks qui les remplacent :

- le scheduler reçoit un `SchedulerHooks` : un routeur
  (`set_scheduler_route!`, `event_to_osc` de `plugin_routing.jl`) et des
  observateurs de tir et de relâche (`on_scheduler_fire!`,
  `on_slot_release!`, remplis par `synth_drone.jl`, `plugin_routing.jl` et
  `pane_tuning.jl`) ;
- l'écoute OSC (`io_scope.jl`) passe `/ressac/midi` et `/ressac/level` à la
  table `osc_reply_handler!` (`io_osc.jl`), que `app_midi.jl` et
  `synth_audition.jl` remplissent ;
- `_LIVE_SCHEDULER` est défini dans `io_scheduler.jl`, lu par
  `live_scheduler()` et écrit seulement par `live_boot.jl` et la racine ;
- `secs`, `msecs` et `slot(n)` lisent un `SessionContext` (`core_patterns.jl`)
  que le scheduler pose pendant qu'il interroge un pattern ;
- `SynthDSL.play_synth` reçoit sa sortie, un `SynthOutput` (jouer,
  installer ou capturer ; client OSC ; note d'audition), en argument ou
  par `with_synth_output` autour du texte évalué, et prévient
  `on_synth_compiled!`, où `plugin_handlers.jl` branche
  `register_dsl_synth!`.

### R2 — Chaque fichier a une place

Chaque fichier de `src/` est inclus une seule fois par `Ressac.jl`, et
`layers.toml` le range dans une couche. Le préfixe d'un fichier dit sa
couche ; un fichier mal préfixé se renomme ou se range explicitement dans
`layers.toml` (c'est le cas de `synth_format.jl` et de
`genome_graph_view.jl`, qui sont de l'UI).

*Mesure :* **FF-INCLUDES**, **FF-RANGEMENT**. *État :* respectée.

### R3 — Un état a un propriétaire

Pas de nouvel état mutable au niveau du module. Un état appartient à un
objet de sa couche (`Scheduler`, un registre, un `ScopeState`, une
sous-structure de l'app) et se passe en argument. Les tables constantes
s'écrivent avec des types immuables (tuples, `NamedTuple`), pas avec des
`Dict` que n'importe qui peut modifier.

*Pourquoi :* l'état partagé entre threads a déjà produit des bugs
(ROADMAP L11, L12 ; « Vector cannot be resized concurrently »,
`docs/journal/20261120_todo_usage.md`). Un global se lit et s'écrit de
partout ; un objet passé en argument dit qui y a accès.

*Mesure :* **FF-GLOBAUX** (conteneurs mutables `Ref`/`Dict`/`Set`/`T[]`/
`IOBuffer`/`Condition`/`Memory`/`Lockable`/`OncePerProcess`…, y compris
construits dans un `let`, instances d'une `mutable struct` de `src/`, et
globaux non constants ; les verrous ne comptent pas). Limites au § 4.3.

*État :* 181 entrées gelées (`mutable_globals`, dont les 4 registres de
plugins ajoutés par A8), dont une partie sont des
tables constantes en pratique. Décision :
[`20261218_etat_possede_decision.md`](journal/20261218_etat_possede_decision.md).

### R4 — Les fils ne se marchent pas dessus

- Seule la tâche UI touche `RessacApp` (règle déjà écrite dans
  `src/app_jobs.jl`).
- Un travail lent passe par `_background!` / `_drain_jobs!` ; un thread
  de fond parle au journal par `_notify!`. Pas d'autre `@async` ni
  `Threads.@spawn`.
- Une donnée lue par deux fils est soit immuable (on remplace la `Ref`
  entière par une valeur neuve), soit atomique, soit sous un verrou
  nommé, propriété de l'objet qui la porte.
- Les fils, depuis Julia 1.12 (`-t1,1` par défaut,
  [NEWS 1.12](https://github.com/JuliaLang/julia/blob/v1.12.0/NEWS.md)) :
  la tâche UI tourne sur le thread interactif ; le scheduler et
  `_background!` partagent le pool par défaut. `-t 1` remet tout sur un
  seul thread. Un travail de fond qui calcule longtemps peut donc retarder
  le tick : à mesurer avec FF-GIGUE (A11) avant de donner au scheduler un
  pool à lui.
- Un paramètre dynamique (posé pour la durée d'un appel) est une
  `ScopedValue` sur le chemin froid, quand les tâches lancées dedans
  doivent le voir ; il reste dans `task_local_storage` sur le tick (entrer
  dans une portée `ScopedValue` alloue, R5) ou quand il est mutable.
  Décision : [`20261221_julia_113_decision.md`](journal/20261221_julia_113_decision.md).

*Mesure :* **FF-TÂCHES** (sites `@async` / `@spawn` / `@threads` sous
toutes leurs formes, `Task(f)`, `Timer(f, délai)`). *État :* 5 fichiers
gelés depuis l'étape A3 (7 avant), tous justifiés :

- `app_jobs.jl` : `_background!` lui-même ;
- `io_scheduler.jl` : la boucle du scheduler (`start!`) ;
- `io_scope.jl` : l'écoute OSC, arrêtée par `stop_live!` ;
- `nrt_analysis.jl`, `session_keyboard.jl` : deux `Timer` chiens de garde,
  qui tuent un processus externe trop lent. Leur rappel ne touche qu'au
  processus local, et le `Timer` est fermé quand le processus rend la main.

Les données du scope : un `ScopeState` (`io_scope.jl`) porte le type de
scope, la dernière trame, les mètres des orbits et l'entrée audio. Chaque
morceau est une valeur immuable dans un champ `@atomic`, remplacée en
entier par l'écoute ; le rendu lit un instantané (`scope_frame()`,
`orbit_meters()`, `audio_in()`). Les niveaux de l'explorateur
(`_GA_SLOT_LEVEL`) sont sous `_GA_LEVEL_LOCK`.

### R5 — Le chemin chaud reste court

La boucle du scheduler (`_tick!`, `src/io_scheduler.jl`) : prend son
verrou seulement le temps d'une copie, interroge les patterns hors verrou,
isole chaque slot (un slot qui lève est muté, les autres jouent), et
n'appelle que des fonctions de sa couche ou des hooks. Elle ne fait aucune
I/O autre que l'envoi UDP.

*Mesure :* FF-COUCHES pour les appels ; **FF-ALLOC** (un tick vide
n'alloue rien, les autres ont un budget gelé : zéro reste la cible),
**FF-GIGUE** (retard sur l'échéance, p99 et max, lancée à la main) et
**FF-JET** (plafond de dispatch dynamique), voir § 4.

### R6 — Un seul mode à la fois

L'état de saisie de l'app est **un** champ `mode` d'un type somme (normal,
pause, piano, tap, boucle, MODUL, mode pane, modale, attente d'une touche),
plus une éventuelle superposition liée à un buffer (visuel, placeholders).
Une combinaison impossible ne doit pas être représentable.

*Mesure :* **FF-MODES** (les champs de `RessacApp` qui encodent un mode).
*État :* cible atteinte (A5, 2026-12-21) : `app_mode_fields` = `mode` et
`overlay`, gelés. Décision :
[`20261218_mode_unique_decision.md`](journal/20261218_mode_unique_decision.md).
Le champ `mode` (`InputMode`, `src/app_input_mode.jl`) porte depuis A5 la
pause, le piano, le tap, la boucle, MODUL, le mode pane (un global,
`_PANE_MODE`, partagé par toutes les apps jusque-là) et les touches qui
attendent la suivante (`PendingMode` : leader, `f`/`t`, `gc`, objet texte,
atelier), et la modale ouverte (`ModalMode(kind, ret)`, qui rend en se
fermant le mode qu'elle recouvre). La superposition est le champ `overlay`
(`VisualSel` ou `Placeholders`, un seul à la fois, lié à son buffer). Le
`.` de vim garde son état dans `vim::VimRepeat` : ce n'est pas un mode,
l'insertion elle-même est `ed.mode` dans le `CodeEditor`.

### R7 — L'app est faite de parties

`RessacApp` ne gagne plus de champ. Un nouvel état va dans une
sous-structure qui a un nom et un responsable (l'état d'une modale, du
piano, du tap, de l'atelier…).

*Mesure :* **FF-APP** (`fieldcount(RessacApp)`). *État :* 45, gelé ;
objectif ≤ 60 atteint à l'étape A6 (2026-12-21). Les parties sont dans
`src/app_parts.jl` : une par modale qui a plus qu'un picker (`SccodeState`,
`BrowserState`, `EvolveState`, `AudioOut`…), `Completion`, `SlotState`,
`SessionInfo`, `ScreenCache` (ce que le dernier rendu laisse : caches et
zones cliquables) et quelques autres ; `RessacApp` les range par thème
(mode de saisie, modales, session et slots, écran). Avant A6 : 110
(142 avant A5 : les 13 champs du piano, du tap et de la pause sont devenus
`mode`, `piano::PianoState` et `tap::TapState` ; `loop`, `modul`, les
cinq `pending_*`, `modal` et `help_return` sont entrés dans `mode` ; les
neuf champs du visuel et des trous de snippet sont `overlay`, les six du
`.` de vim sont `vim::VimRepeat`).

### R8 — Dessiner ne change rien

`TK.view` et les `render!` lisent l'état ; ils ne le modifient pas. Les
effets (vider les files, avancer les modes, envoyer le ping SC) passent
dans un `tick!` appelé avant `view`. Les zones cliquables calculées au
rendu sont rendues comme une valeur (une *HitMap*), pas écrites dans
l'app.

*Mesure :* **FF-VUE** (`test/test_view_pure.jl`). *État :* respectée depuis
A7 (2026-12-21), avec deux limites. `tick!(m, now)` (`src/app_tick.jl`)
porte les effets d'une frame ; Tachikoma l'appelle par `pre_render!`, juste
avant `view`. Le rendu écrit encore dans `m.screen` (`ScreenCache` : caches
et zones cliquables), la seule partie exclue de la mesure : Tachikoma
appelle `view(model, frame)` sans rien en attendre, et la souris passe par
`update!`, donc la *HitMap* reste dans l'app, dans une partie désignée,
plutôt qu'en valeur rendue. Et la largeur des volets (`_volet_follow_width!`,
`_fiche_fit_width!`) se règle au rendu, seul moment où la taille de
l'écran est connue ; elle ne bouge qu'au changement de taille.

### R9 — Le cœur ne connaît pas les plugins par leur nom

Un plugin apporte ce qu'il veut par les sections de son `plugin.toml` et
les registres. Le cœur n'écrit jamais `Main.Reservoir`,
`Main.ScDiscoverer` ni un nom de dossier de plugin : s'il a besoin d'une
capacité (« ce type se visualise dans le scope », « cette commande existe
»), il la demande à un registre que le plugin remplit. Le code `[julia]`
d'un plugin vit dans **son** module, et le recharger donne le même état
que le charger une fois.

*Mesure :* **FF-PLUGIN-NOMMÉ** ; **FF-RELOAD** (charger deux fois le
même plugin, ou `restart_live!`, donne les mêmes registres et les mêmes
liaisons ; `test/test_frontieres.jl`, tests 5 à 6). *État :* **vide**
depuis A8 (`plugin_name_refs`) : chaque plugin a son module
(`plugin_module`), le scope demande `scope_attach`/`scope_graph` aux
adaptateurs que les plugins enregistrent, `:sc-rediscover` et
`:sc-cache-info` sont des commandes du plugin sc-discoverer
(`register_plugin_command!`), et les noms des deux plugins que remplit le
joueur sont déclarés une fois, en constantes (`USER_SYNTHS_PLUGIN`,
`SYNTH_SEEDS_PLUGIN`, `src/paths.jl`). Décision :
[`20261218_plugins_bac_a_sable_decision.md`](journal/20261218_plugins_bac_a_sable_decision.md).

### R10 — Le code du joueur s'évalue dans un bac à sable

Ce que le joueur écrit (blocs `@dN`, prélude, cascade, variations)
s'évalue dans un module de session dédié, pas dans `Main`. Ses noms ne
masquent ni ceux des plugins ni ceux de Ressac ; une erreur de son code ne
sort pas de son slot.

*Mesure :* **FF-MAIN** (sites `Core.eval(Main, …)`, `include(Main, …)`,
`Main.eval`, `@eval Main`) ;
**FF-SANDBOX** (un slot qui lève ne prive les autres d'aucune fenêtre ;
`test/test_frontieres.jl`, test 9). Pas encore mesuré : une boucle longue
du joueur, qui bloque tout le tick. *État :* **vide** depuis A9
(`main_eval_sites`) : le code du joueur s'évalue dans `Ressac.Session`
(`player_module()`, `src/plugin_session.jl`), où le loader lie aussi les
noms des plugins. Reste le code `@synth`, évalué dans `SynthDSL` : mesuré
par **FF-SYNTHDSL** (9 fichiers gelés, `synthdsl_eval_sites`).

### R11 — Les tests parlent à l'API

Un test vérifie un comportement par l'API publique : texte → événements
OSC, touches → état visible, plugin chargé → registres. Les tests
boîte blanche (`Ressac._x`) restent permis pour un algorithme, mais leur
nombre ne grandit plus : ce sont eux qui cassent à chaque refonte.

*Mesure :* **FF-TESTS-PRIVÉS** (noms privés atteints par `Ressac._x` ou
`using Ressac: _x`, dans tout `test/`). *État :* 468 noms, gelés un à un.

### R12 — La doc dit vrai

La carte des fichiers du wiki nomme chaque fichier de `src/` et rien qui
n'existe pas. Toute décision d'architecture s'écrit dans le journal
(`docs/journal/AAAAMMJJ_sujet_decision.md`) et entre dans l'index du § 5.

*Mesure :* **FF-CARTE**. *État :* respectée.

## 4. Les fitness functions

Une fitness function est « tout mécanisme qui donne une évaluation
objective de l'intégrité d'une caractéristique d'architecture » (Ford,
Parsons, Kua, *Building Evolutionary Architectures*, 2e éd., O'Reilly
2022, cités par [InfoQ, 2025](https://www.infoq.com/articles/fitness-functions-architecture/)).
Le Thoughtworks Technology Radar l'a rangée en *Trial* en novembre 2017
et mai 2018 ; elle n'est plus dans l'édition actuelle
([Radar](https://www.thoughtworks.com/radar/techniques/architectural-fitness-function),
consulté le 2026-12-18).

### 4.1 Le principe ici : des cliquets

Les mesures en place sont **gelées** : la baseline contient la liste
exacte des écarts d'aujourd'hui. L'idée vient du `FreezingArchRule`
d'ArchUnit, qui n'échoue que sur les nouvelles violations et retire
**de lui-même** du « violation store » celles qui sont corrigées
([ArchUnit User Guide](https://www.archunit.org/userguide/html/000_Index.html),
§ Freezing Arch Rules). Ici, une entrée corrigée fait au contraire
échouer le test tant qu'on ne l'a pas retirée de la baseline : c'est le
comportement par défaut (`error`) de l'option
`unmatched_ignore_imports_alerting` d'import-linter, qui signale une
exception de `ignore_imports` qui ne correspond plus à rien
([import-linter, contract types](https://github.com/seddonym/import-linter/blob/v1.10.0/docs/contract_types.rst)).

Concrètement, dans `test/test_architecture.jl` :

- une entrée **nouvelle** échoue : c'est une régression ; on la corrige,
  ou on change la règle par une décision ;
- une entrée **disparue** échoue aussi : le progrès s'acte en baissant
  la baseline dans le même commit
  (`RESSAC_FITNESS_UPDATE=1 julia --project=. test/test_architecture.jl`,
  puis relire le diff de `baseline.toml`).

*Analyse :* on aurait pu tolérer silencieusement les entrées disparues.
Les faire échouer coûte une commande, mais garantit que la baseline ne
garde pas de place libre pour une régression future.

### 4.2 Le catalogue

Les mesures statiques et déterministes bloquent la CI. Les mesures de
temps sont bruitées sur des runners partagés : elles ne bloquent que
dans un workflow lancé à la main (`perf.yml`), avec une tolérance (voir le fil d'annonce
d'[AirspeedVelocity.jl](https://discourse.julialang.org/t/easy-github-benchmarking-with-new-airspeedvelocity-jl/129327),
qui note la variance d'un job à l'autre).

| Id | Règle | Ce qui est mesuré | Comment | Type | Où | État |
|---|---|---|---|---|---|---|
| FF-INCLUDES | R2 | chaque fichier inclus une fois, pas d'include fantôme | parse de `Ressac.jl` | statique, atomique | CI | **en place** |
| FF-RANGEMENT | R2 | chaque fichier a une couche | `layers.toml` | statique | CI | **en place** |
| FF-COUCHES | R1 | noms utilisés venant d'une couche plus haute | parse des fichiers, propriétaire de chaque nom | statique, holiste | CI | **en place**, vide (A10) |
| FF-GLOBAUX | R3 | conteneurs mutables et globaux non constants | parse | statique | CI | **en place**, 181 gelés |
| FF-TÂCHES | R4 | sites `@async` / `@spawn` / `Task` / `Timer(f, …)`, par fichier | parse | statique | CI | **en place**, 5 fichiers gelés |
| FF-MODES | R6 | champs de mode de `RessacApp` | `fieldnames` | statique | CI | **en place**, `mode` et `overlay` (cible) |
| FF-APP | R7 | nombre de champs de `RessacApp` | `fieldcount` | statique | CI | **en place**, 45 (objectif ≤ 60 atteint) |
| FF-PLUGIN-NOMMÉ | R9 | `Main.X` et noms de dossiers de plugins dans `src/` (hors leur déclaration en `const`) | parse | statique | CI | **en place**, vide (A8) |
| FF-MAIN | R10 | `Core.eval(Main, …)`, `include(Main, …)`, `@eval Main`, `_expose_plugin!(Main, …)`, par fichier | parse | statique | CI | **en place**, vide (A9) |
| FF-SYNTHDSL | R10 | `Core.eval(SynthDSL, …)`, `include_string(SynthDSL, …)`, direct ou par `invokelatest`, par fichier | parse | statique | CI | **en place** (A9), 9 fichiers gelés |
| FF-TESTS-PRIVÉS | R11 | noms privés de Ressac atteints par `test/` | regex | statique | CI | **en place**, 468 gelés |
| FF-DOUBLONS | R1 | noms définis dans deux couches (ils échappent à FF-COUCHES) | parse | statique | CI | **en place**, 5 gelés |
| FF-CARTE | R12 | la carte du wiki nomme tout `src/`, rien de fantôme | regex | statique | CI | **en place** |
| FF-RELOAD | R9 | charger un plugin deux fois, ou `restart_live!` = même état ; `using Ressac` part de registres vides ; deux plugins `[julia]` ne s'écrasent pas | test de comportement | dynamique | CI | **en place** (`test_frontieres.jl`, tests 5 à 6, sans `@test_broken` depuis A8) |
| FF-SANDBOX | R10 | une erreur du joueur ne fait perdre aucune fenêtre aux autres slots | injection d'erreur, `step_to!` | dynamique | CI | **en place** pour l'erreur ; la boucle longue reste à mesurer |
| FF-VUE | R8 | `view` ne modifie pas l'app (hors `m.screen`) | empreinte de l'état avant/après un rendu sur `TestBackend`, cinq situations | dynamique | CI | **en place** (A7) |
| FF-ALLOC | R5 | zéro allocation par tick après chauffe | `@allocated` (`test/test_alloc.jl`) ; AllocCheck.jl pas encore | dynamique | CI | branché (A11) : tick vide = 0 octet, 5 scénarios à budget gelé (+25 %) |
| FF-GIGUE | R5, § 1 | retard des ticks sur l'échéance (p99, max, part en retard) | `test/perf/gigue.jl`, 2·10⁴ ticks | dynamique | `perf.yml`, à la main | branché (A11) : p99 ≤ 0,5 période, max ≤ 1 |
| FF-RENDU | R8 | temps d'une frame 120×40 | `test/perf/rendu.jl` (`@elapsed`, médiane de 200 frames) | dynamique | PR informatif, bloquant dans `perf.yml` (à la main) | branché (A11) : budget 8 ms |
| FF-AQUA | hygiène | ambiguïtés, piraterie, dépendances obsolètes, compat, tâches persistantes | [Aqua.jl](https://juliatesting.github.io/Aqua.jl/dev) `test_all` | statique | CI (`test/test_qualite.jl`) | branché (A10), rien de désactivé |
| FF-IMPORTS | R1 | imports explicites et accès qualifiés publics entre sous-modules | [ExplicitImports.jl](https://juliatesting.github.io/ExplicitImports.jl/stable/api) | statique | CI (`test/test_qualite.jl`) | branché (A10) : 4 vérifications tenues, imports implicites de la racine et accès non publics en cliquet, imports périmés non vérifiés |
| FF-JET | R5 | dispatch dynamique sur le chemin chaud | [JET.jl](https://aviatesk.github.io/JET.jl/dev) `@test_opt` | statique | CI, tout job où `JET.JET_AVAILABLE` (`test/test_jet.jl`) | branché (A11) : `report_opt` de `step_to!`, plafond 10 rapports |

*Analyse :* pourquoi des tests maison plutôt qu'un outil. Julia n'a pas
d'équivalent d'ArchUnit ou d'import-linter (pas trouvé dans la recherche
du 2026-12-18). Tant que tout vit dans un seul module, ExplicitImports ne
voit pas de frontière à vérifier : c'est le parse des fichiers qui en tient
lieu. *Correction (A10, 2026-12-21) :* on avait écrit que FF-IMPORTS
remplacerait FF-COUCHES une fois les sous-modules en place. Ce n'est pas
le cas : ce sont les sous-modules eux-mêmes qui refusent une flèche vers
le haut au chargement (le nom n'existe pas encore) ; ExplicitImports ne
connaît pas l'ordre des couches. Un accès qualifié `Ressac.f` écrit dans
une couche basse passerait les deux ; FF-COUCHES le voit encore, elle
reste.

### 4.3 Les limites connues des mesures

- **FF-COUCHES** relève les noms définis dans **un seul** fichier : une
  fonction générique étendue dans plusieurs fichiers (`render!`,
  `handle_key!`) ne crée pas d'arête. Pour qu'on ne contourne pas la règle
  en redéfinissant un nom dans une seconde couche, **FF-DOUBLONS** gèle
  les noms définis dans deux couches. Un nom local qui porte le même nom
  qu'une fonction d'une autre couche peut donner un faux positif ; les
  41 entrées de départ ont été vérifiées une à une le 2026-12-18.
- Le parse ne distingue pas les modules : `saw`, `square`, `tri` de
  `SynthDSL` (des UGens) et ceux de `core_*.jl` comptent comme un même nom
  dans deux couches. C'est un faux positif de FF-DOUBLONS, gelé tel quel.
- **FF-GLOBAUX** ne voit pas une table littérale `const X = [a, b]`, et
  compte une table `Dict` constante comme un global mutable (c'en est un :
  rien ne l'empêche d'être modifiée). Elle voit les instances de
  `mutable struct` depuis l'étape A3 (2026-12-19) ; avant, `_PANE_MODE` et
  `DEFAULT_SCHEDULER_HOOKS` lui échappaient.
- **FF-TÂCHES** et **FF-MAIN** comptent par fichier : un site déplacé d'une
  fonction à l'autre du même fichier ne se voit pas.
- L'évaluation dans `SynthDSL` (9 sites, dont un
  `invokelatest(Core.eval, SynthDSL, …)` dans `synth_explainer.jl`) pose
  le code `@synth` du joueur dans le module du DSL, ce qui va aussi contre
  R10. Depuis A9, **FF-SYNTHDSL** les compte et les gèle ; les déplacer
  reste à faire.
- **FF-TESTS-PRIVÉS** lit le texte : un nom cité en commentaire compte.
- JET 0.13 couvre Julia 1.12 à 1.14 et charge des coquilles vides
  au-delà ([README de JET](https://github.com/aviatesk/JET.jl), « Julia
  compatibility and versioning ») : FF-JET exige `JET.JET_AVAILABLE`
  sous Julia 1.12 à 1.14 (pas de faux vert) et se saute au-delà ; tant
  que `min` et `1` sont en 1.13, les deux jobs (et celui de nix) la font.

## 5. Les décisions en vigueur

Les décisions d'architecture vivent dans `docs/journal/`, une par fichier
`AAAAMMJJ_sujet_decision.md` : contexte, décision, conséquences, statut,
règles touchées. Le journal ne se réécrit pas : une décision remplacée
reçoit une ligne de statut qui renvoie à celle qui la remplace.

| Décision | Règles | Statut |
|---|---|---|
| [`20261218_couches_decision.md`](journal/20261218_couches_decision.md) | R1, R2 | en vigueur |
| [`20261218_etat_possede_decision.md`](journal/20261218_etat_possede_decision.md) | R3, R4, R7, R8 | en vigueur |
| [`20261218_mode_unique_decision.md`](journal/20261218_mode_unique_decision.md) | R6 | en vigueur |
| [`20261218_plugins_bac_a_sable_decision.md`](journal/20261218_plugins_bac_a_sable_decision.md) | R9, R10 | en vigueur |
| [`20261218_fitness_functions_decision.md`](journal/20261218_fitness_functions_decision.md) | § 4, R11, R12 | en vigueur |
| [`20261221_julia_113_decision.md`](journal/20261221_julia_113_decision.md) | R3, R4, R5, § 4 | en vigueur |

Les designs plus anciens qui portent encore des décisions en vigueur :

| Document | Ce qui reste en vigueur |
|---|---|
| `20260520_plugin_architecture_design.md` | le contrat `plugin.toml`, les sections et leurs handlers (noms de fichiers périmés) |
| `20260520_sample_banks_design.md`, `20260520_instruments_design.md` | `[samples]`, `[instruments]` |
| `20260522_dsl_extensions_design.md` | la sémantique de `\|>` (noms de fichiers périmés) |
| `20260527_extension_registry_design.md` | `[docs]`, `[snippets]` |
| `20260529_sc_autodiscover_design.md` | l'autodécouverte SC, le plugin `sc-discoverer` |
| `20260529_split_pane_design.md`, `20260530_split_pane_integration_design.md` | l'arbre de panes, les floats (pas les workspaces multiples) |
| `20260601_microtonal_design.md` | gammes et accordage |
| `20260602_synth_explorer_ga_design.md`, `20260603_synth_role_targeting_design.md` | l'explorateur génétique, le ciblage par rôle |
| `20260921_ui_ux_refonte_design.md` | le registre de touches (§ 3.1), le chrome (§ 3.2), l'UI en français |
| `20261117_ecran_unique_plan.md` | l'écran unique et ses « règles du chantier » |
| `20261119_refonte_visuelle.md`, `20261201_modulation.md` | le langage visuel, le mode MODUL |

Remplacés : `20260519_multiline_tui_design.md`,
`20260612_waveform_sculpt_design.md`, et les « workspaces » de
`20260921_ui_ux_refonte_design.md` § 3.3.
