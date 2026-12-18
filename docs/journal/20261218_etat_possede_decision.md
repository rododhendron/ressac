# Décision : l'état a un propriétaire — 18 décembre 2026

**Statut :** en vigueur. **Règles :** R3, R4, R7, R8 de
`docs/architecture.md`. **Mesure :** FF-GLOBAUX, FF-TÂCHES, FF-APP ; plus
tard FF-VUE.

## Contexte

L'état de Ressac est en deux endroits :

- `RessacApp` (`src/app_model.jl:55-348`) a 142 champs, et environ 490
  méthodes (dont 433 écrites en forme longue `function`) la prennent en
  premier argument, dans 48 fichiers (relevé du 2026-12-18). *Analyse :*
  ses champs se rangent en une douzaine de groupes, à quelques champs
  près selon le découpage : modales (environ 37 champs), vim et édition
  transitoire (environ 28), son et atelier, modes exclusifs
  piano/tap/pause, slots, visuels, layout…
- 188 conteneurs mutables ou globaux non constants au niveau du module
  (`mutable_globals` dans `test/architecture/baseline.toml`).

Les deux se mélangent : l'état d'un slot est réparti entre
`m.slot_errors` (dans l'app) et `_APP_MUTED_PATTERNS` (global) ; le
journal est `m.logs` mais aussi `_APP_LOG`, re-pointé à chaque
`_ensure_default_workspace!`.

Plusieurs fils touchent cet état :

- le listener OSC remplace `_APP_SCOPE_DATA` en entier (ce qui est sûr),
  mais écrit les `_APP_ORBIT_*` case par case sans verrou, et
  `src/io_scope.jl:252` fait `empty!` sur un vecteur déjà publié, pendant
  que le rendu les lit ; dans l'autre sens, la tâche UI écrit
  `_APP_SCOPE_TYPE` par `_app_scope_set!` ;
- `app_transport.jl` lance, dans `_export_current_synth!`, un `@async`
  qui modifie `m.recording` et écrit le journal, hors de la tâche UI ;
- `pane_synthdoc.jl` écrit `p.impacts` sous verrou depuis un thread, mais
  la tâche UI le lit et l'écrit sans ;
- `_AUDITION_ARGS`, `_DRONE_CAPTURE` et `_INSTALLING_SYNTH`
  (`plugin_registry.jl`) servent de paramètres cachés à
  `SynthDSL.play_synth` : six appelants les posent et les restaurent à
  la main (`app_drone.jl`, `app_explore_slot.jl`, `app_sound.jl`,
  `app_synth.jl`, `atelier.jl`, `plugin_handlers.jl`).

Enfin, `TK.view` n'est pas une lecture : elle vide les files, incrémente
`m.tick`, appelle les `*_tick!` des modes, envoie le ping SC et publie
des caches et des zones cliquables (`src/app_view.jl`).

## Décision

1. **Pas de nouvel état au niveau du module** (FF-GLOBAUX). Un état
   appartient à un objet de sa couche, passé en argument :
   - `ScopeState` (io) : les données du scope, des orbits et de l'entrée
     audio, avec un seul verrou, ou des valeurs remplacées en bloc et lues
     par instantané ;
   - le `Scheduler` porte ce qu'il diffuse (notes jouées, drones relâchés)
     par ses observateurs ;
   - les registres de plugins deviennent un objet `Registries` passé au
     routeur du scheduler ;
   - les paramètres de `play_synth` deviennent des arguments (ou un
     contexte explicite), plus des `Ref` posées et restaurées.
2. **Les tables constantes deviennent immuables** (tuples, `NamedTuple`,
   ou `Base.ImmutableDict`) : elles sortent ainsi de FF-GLOBAUX.
3. **`RessacApp` est faite de parties** (FF-APP) : un état par modale, un
   `PianoState`, un `TapState`, l'état vim, l'état de l'atelier. On ne lui
   ajoute plus de champ ; on en retire en regroupant.
4. **Une seule tâche touche l'app** : tout travail lent passe par
   `_background!` / `_drain_jobs!` (`src/app_jobs.jl`), tout thread de
   fond parle au journal par `_notify!` (FF-TÂCHES).
5. **`tick!` puis `view`** : les effets d'une frame passent dans un
   `tick!(m, now)` appelé avant `view` ; `view` et les `render!` ne
   modifient plus l'app (FF-VUE, à écrire).

## Alternatives écartées

- **Tout mettre dans `RessacApp`.** Ça déplacerait les globaux sans
  rien régler : le scheduler et le listener ne doivent pas connaître l'app.
- **Un verrou global sur l'app.** Simple, mais il ferait attendre le
  thread du scheduler derrière le rendu, contre la priorité n° 1 (« le
  son ne s'arrête pas »).

## Conséquences

- Beaucoup de signatures gagnent un argument. *Analyse :* c'est le prix
  de la lisibilité ; c'est aussi ce qui rend ces fonctions testables sans
  démarrer l'app.
- Le test de précompilation et `test/helpers.jl` (qui photographie 12
  registres globaux pour les restaurer entre fichiers) se simplifient à
  mesure que les globaux disparaissent.
