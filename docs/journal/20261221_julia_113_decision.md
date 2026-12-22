# Décision : Julia 1.13 comme plancher — 21 décembre 2026

**Statut :** en vigueur. **Règles :** R3, R4, R5, § 4 de
`docs/architecture.md`.

## Contexte

Ressac déclarait `julia = "1.10"` et la CI testait 1.10 (la LTS) et `1`.
Plusieurs contournements n'existaient que pour 1.10 : la macro `@compte`
des tests de propriétés, les alias `chaos` / `reservoir` non constants, la
note sur la précompilation de HTTP. Ressac est jeune et n'a pas
d'utilisateurs à garder sur une LTS : Rodolphe a choisi, le 2026-12-21, de
porter directement sur la dernière stable, sans rétrocompatibilité.

Trois faits ont pesé :

- **Le hasard changeait avec Julia.** `_u01`, la source de `rand_pat`,
  `perlin`, `?`, `[a|b]`, `shuffle`, `degradeBy`…, passait par
  `Base.hash`. La doc de `hash` dit que sa valeur « may change when a new
  Julia process is started » (docstring de `Base.hash`, Julia 1.13.4), et
  Julia 1.13 a changé l'algorithme
  ([NEWS 1.13](https://github.com/JuliaLang/julia/blob/v1.13.0/NEWS.md),
  ligne 17). Le même code ne sonnait donc pas pareil d'une version à
  l'autre.
- **`Pkg.test` n'impose plus `--check-bounds=yes` depuis 1.13**
  ([highlights 1.13](https://julialang.org/blog/2026/09/julia-1.13-highlights/)),
  alors que `julia-runtest` v1.13.0 le passe encore par défaut.
- **Le job Nix ne testait pas ce qu'il disait** : le `flake.lock` épinglait
  nixpkgs du 2026-05-15, où `julia-bin` valait 1.12.6.

## Décision

1. **`[compat] julia = "1.13"`.** Pkg refuse le projet sur une version
   plus ancienne ; les scripts d'installation s'arrêtent avec un message.
2. **CI : `min` et `1`** (README de
   [setup-julia](https://github.com/julia-actions/setup-julia), « Julia
   versions ») : le plancher déclaré et la dernière stable. Aujourd'hui les
   deux donnent 1.13.x ; `1` suivra 1.14 seul. Le job `julia-runtest` écrit
   `check_bounds: 'yes'` ; le job Nix garde le mode par défaut, celui où
   l'on joue.
3. **Nix** : nixpkgs épinglé sur `23bf328` (nixos-unstable du
   2026-12-16), où `julia-bin` = 1.13.4. `flake.nix` garde
   `pkgs.julia-bin` : c'est le lock qui fixe la version.
4. **Un hash maison pour le hasard** (`_stable_hash`,
   `src/core_patterns.jl`) : un mot de 64 bits par élément (entier,
   rationnel, `Float64`, `Symbol`, tuple), absorbé par le mélangeur de
   splitmix64 déjà utilisé par `_mix64`. Les clés de Ressac sont des
   tuples courts de ces types ; un type hors de cette liste est une
   `MethodError`, pas un repli silencieux sur `Base.hash`. Le test de
   frontière 1b fige des valeurs par l'API publique : si elles bougent, le
   son a changé.
5. **`?` tire par coup**, avec une graine par `?` (son rang dans le texte),
   comme `[a|b]` : `hh*8?` gardait les huit coups ou aucun.
6. **Portée dynamique : `ScopedValue` ou `task_local_storage`.** Règle :
   - `ScopedValue` pour un paramètre dynamique du **chemin froid** qu'une
     tâche lancée dans la portée doit voir. Fait pour le mode des contrôles
     (`both` / `sampled`, `_CONTROL_STRUCT`) et pour la sortie des sons
     compilés (`with_synth_output`, étape A4, `_SYNTH_OUTPUT`).
   - `task_local_storage` reste pour `with_session_context` (le
     scheduler l'entre à chaque slot de chaque tick : R5) et pour la pile
     `:ressac_open_slots` de `slot(n)` (un `Vector` muté : hérité, il
     serait partagé entre tâches, ce que la doc de `ScopedValue` déconseille,
     [scopedvalues.md](https://github.com/JuliaLang/julia/blob/v1.13.0/doc/src/base/scopedvalues.md),
     « Care is also required when storing references to mutable state »).
   - Le drapeau `preview_query` attend FF-ALLOC (A11) : il est sur le
     chemin de l'interface, pas du tick, mais rien ne le mesure encore.

   Mesure locale, Julia 1.13.4, `-t auto`, médiane de 31 séries :

   | | `ScopedValue` | `task_local_storage` |
   |---|---|---|
   | lecture, rien de posé | 0 o, < 1 ns | 0 o, ≈ 4 ns |
   | lecture, valeur posée | 16 o, ≈ 60 ns | 0 o, ≈ 5 ns |
   | entrer dans une portée | 144 o, ≈ 80 ns | 0 o (dictionnaire de la tâche déjà créé), ≈ 58 ns |

   *Analyse :* sur le tick, `with_session_context` passerait de 0 à
   ≈ 144 o par slot ; c'est contraire à FF-ALLOC, d'où la règle. Ces
   chiffres viennent d'une seule machine (conteneur partagé) : l'ordre de
   grandeur compte, pas le détail.
7. **Contournements 1.10 retirés** : `@compte`, alias non constants (la
   redéfinition d'une constante suit l'âge du monde depuis 1.12,
   [NEWS 1.12](https://github.com/JuliaLang/julia/blob/v1.12.0/NEWS.md)).
   FF-GLOBAUX compte aussi `Memory`, `AtomicMemory`, `Lockable` (1.11) et
   `OncePerProcess` / `OncePerThread` / `OncePerTask` (1.12).
8. **FF-JET sur le job `min`**, en exigeant `JET.JET_AVAILABLE` : la série
   JET 0.13 couvre Julia 1.12 à 1.14 et charge des coquilles vides au-delà
   ([README de JET](https://github.com/aviatesk/JET.jl), « Julia
   compatibility and versioning ») ; le job `1` la saute quand JET n'est
   pas disponible, pour ne pas rougir à la sortie de 1.15.

## Alternatives écartées

- **Garder 1.10 (LTS).** Les contournements restaient, et ni
  `ScopedValue` (1.11) ni la redéfinition de constantes (1.12) n'étaient
  disponibles.
- **Épingler le hasard sur `Base.hash` d'une version donnée.** Impossible
  à tenir : la doc dit que la valeur peut changer d'un processus à l'autre.
- **Une dépendance de hash stable** (par exemple un paquet xxHash). Une
  dépendance de plus pour une trentaine de lignes, et il faudrait encore
  sérialiser les clés de façon stable.
- **Tout passer en `ScopedValue`.** Alloue sur le tick (tableau ci-dessus)
  et partage les états mutables entre tâches.

## Conséquences

- Toutes les séquences aléatoires changent une fois, puis ne bougent plus
  d'une version de Julia à l'autre (CHANGELOG, « Unreleased — Julia
  1.13 »).
- `reservoir` garde `Base.hash` et `MersenneTwister` dans
  `drive_sources.jl` et `route_pool.jl` : hors du moteur de patterns,
  laissé pour un passage sur le plugin.
- Défauts trouvés par l'audit, hors de ce port : les drapeaux
  « chargé une fois » `_PLAYED_LOADED` et `_GHOST_USAGE_LOADED` sont figés
  à `true` dans l'image précompilée (charge de travail de
  `src/Ressac.jl`), si bien que `played.toml` et `usage.toml` ne sont
  jamais relus ; au second chargement d'un plugin, `using .Reservoir` rend
  ses noms ambigus dans `Main` (test 5b, `@test_broken`, relève d'A8).
  *Corrigés depuis :* les noms ambigus par A8 (2026-12-21, PR #15) ; les
  deux historiques le 2026-12-22, `OncePerProcess` remplaçant le `Ref` et
  son drapeau (`src/usage.jl`, `src/editor_autocomplete.jl`).
