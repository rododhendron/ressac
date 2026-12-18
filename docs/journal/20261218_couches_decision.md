# Décision : des couches, puis des sous-modules — 18 décembre 2026

**Statut :** en vigueur. **Règles :** R1, R2 de `docs/architecture.md`.
**Mesure :** FF-COUCHES, FF-RANGEMENT, FF-INCLUDES ; plus tard FF-IMPORTS.

## Contexte

Ressac est un seul module Julia : `src/Ressac.jl` inclut 134 fichiers à
plat, et seul `SynthDSL` est un sous-module (`src/synth_dsl.jl`). L'ordre
des `include` dessine des couches (core, io, live, plugin, synth, ui),
mais rien ne les fait respecter : un fichier peut appeler n'importe quel
nom de n'importe quel autre, puisque Julia résout les noms à l'appel.

Une lecture du code le 2026-12-18 a confirmé 41 dépendances vers une couche
plus haute (`test/architecture/baseline.toml`, `layer_violations`). Les
plus coûteuses :

- le scheduler (`io_scheduler.jl`) appelle les drones (`synth_drone.jl`),
  les registres de plugins (`plugin_registry.jl`) et la pane d'accordage
  (`pane_tuning.jl`, `push_played_note!`) depuis son thread temps réel ;
- `io_scheduler.jl` et `synth_drone.jl` forment un cycle
  (`_drone_mirror!` d'un côté, `_user_synth_params` de l'autre) ;
- l'écoute OSC (`io_scope.jl`) appelle la gestion MIDI de l'app
  (`app_midi.jl`) et l'audition (`synth_audition.jl`) ;
- `live_boot.jl` connaît 15 fonctions de l'UI et le type `RessacApp`,
  parce que `live()` y est la racine de la TUI ;
- `_LIVE_SCHEDULER` (défini dans `live_boot.jl`) est lu dans 21 autres
  fichiers hors de `Ressac.jl`, dont des couches basses (`core_tidal.jl`,
  `mix_helpers.jl`, `synth_dsl.jl`).

## Décision

1. Sept couches, du bas vers le haut : `base`, `core`, `io`, `synth`,
   `plugin`, `live`, `ui`. Un fichier n'utilise que sa couche et celles du
   dessous. `test/architecture/layers.toml` range chaque fichier et fait
   foi.
2. Une couche basse qui a besoin d'un comportement d'en haut expose un
   **hook** : un routeur d'événements pour le scheduler (au lieu
   d'appeler `synth_info` / `instrument_info`), des observateurs
   `on_fire` / `on_slot_release` (au lieu de `_drone_mirror!` et
   `push_played_note!`), et pour `/ressac/midi` et `/ressac/level`, traités
   aujourd'hui par deux branches en dur (`io_scope.jl:316-320`), la table
   `_OSC_AD_HOC_HANDLERS` qui existe déjà, remplie par
   `osc_reply_handler!`. La racine
   (`Ressac.jl`) ou la couche haute les remplit.
3. `_LIVE_SCHEDULER[]` s'atteint par un accesseur (`live_scheduler()`),
   puis se passe en argument là où c'est possible.
4. Quand les flèches vers le haut sont à zéro pour une couche, elle devient
   un sous-module (`Ressac.Core`, `Ressac.IO`, `Ressac.Synth`,
   `Ressac.Plugins`, `Ressac.Live`, `Ressac.UI`), qui fait `using ..X`
   vers les couches du dessous seulement. `live()` part dans `Ressac.UI`
   (ou reste dans la racine), puisque c'est la composition de la TUI.
5. Les fichiers mal préfixés se renomment au passage : `synth_format.jl`
   et `genome_graph_view.jl` sont de l'UI, `mod_links.jl` est du live.

## Pourquoi cet ordre des couches

`synth` est sous `plugin` parce que les handlers de plugins compilent des
sons (`[synthdefs]`, `[synths]`) : le plugin dépend de la synthèse, pas
l'inverse. `live` est au-dessus de `plugin` parce que démarrer une session
charge les plugins. *Analyse :* l'autre ordre (plugin sous synth) aurait
obligé `SynthDSL` à rester dépendant des registres, ce qui est justement
le couplage à défaire (voir la décision sur l'état possédé).

## Alternatives écartées

- **Garder un seul module et compter sur la discipline.** C'est la
  situation actuelle ; les 41 flèches sont arrivées sans que personne ne
  le décide.
- **Passer tout de suite aux sous-modules.** Chaque flèche vers le haut
  deviendrait une erreur de chargement le jour même : le refactor serait
  un seul gros commit, impossible à relire. Les cliquets permettent
  d'avancer fichier par fichier, l'app jouable à chaque commit.
- **Un paquet Julia par couche.** Trop lourd pour un projet tenu par une
  personne ; les sous-modules donnent la même frontière sans la gestion
  de versions.

## Conséquences

- FF-COUCHES gèle les 41 flèches. Chaque étape du plan
  (`20261218_plan_architecture.md`) en retire un groupe.
- Les hooks ajoutent une indirection sur le chemin chaud : un appel de
  fonction stockée par événement. *Analyse :* négligeable devant
  l'encodage OSC, à confirmer par FF-ALLOC et FF-GIGUE.
- Après les sous-modules, ExplicitImports.jl (FF-IMPORTS) remplace le
  parse maison pour les flèches entre modules.
