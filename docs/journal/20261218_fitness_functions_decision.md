# Décision : des fitness functions en cliquets — 18 décembre 2026

**Statut :** en vigueur. **Règles :** § 4, R11, R12 de
`docs/architecture.md`. Le point 4 sur JET est précisé par
`20261221_julia_113_decision.md` (plancher Julia 1.13 : FF-JET sur le job
`min`).

## Contexte

Ressac a une suite de tests riche (environ 10 700 assertions d'après la
CI du 2026-12-02), mais rien ne protège la **structure** : la règle de
`CONTRIBUTING.md` « une responsabilité par fichier » et celle du wiki
d'architecture « une pane ne connaît pas RessacApp » ne sont vérifiées
nulle part, et la doc d'architecture avait dérivé (fichiers disparus, flux
de touches attribué au mauvais fichier, « une poignée de globals » pour
plus de 180).

Une fitness function d'architecture est « tout mécanisme qui donne une
évaluation objective de l'intégrité d'une caractéristique d'architecture »
(Ford, Parsons, Kua, Sadalage, *Building Evolutionary Architectures*,
2e éd., O'Reilly 2022 ; cité
par [InfoQ](https://www.infoq.com/articles/fitness-functions-architecture/)).
L'outillage Julia n'a pas d'équivalent d'ArchUnit ou d'import-linter
(recherche du 2026-12-18) ; Aqua.jl, ExplicitImports.jl, JET.jl et
AllocCheck.jl couvrent l'hygiène du paquet, les imports, l'inférence et
les allocations.

## Décision

1. **Un fichier de test, `test/test_architecture.jl`**, lancé par
   `runtests.jl` comme les autres, sans dépendance nouvelle : il parse
   `src/` avec `Meta.parseall` (`test/architecture/fitness.jl`).
2. **Des cliquets, pas des seuils** : la baseline
   (`test/architecture/baseline.toml`) liste les écarts exacts. Une entrée
   nouvelle échoue ; une entrée disparue échoue aussi, pour que le progrès
   soit acté dans le commit qui le fait. L'idée du gel vient du
   `FreezingArchRule` d'ArchUnit, mais ArchUnit retire de lui-même une
   violation corrigée sans échouer
   ([User Guide](https://www.archunit.org/userguide/html/000_Index.html),
   § Freezing Arch Rules). L'échec sur une entrée disparue suit plutôt
   import-linter : une exception de `ignore_imports` qui ne correspond plus
   à rien fait échouer le contrat, par défaut
   (`unmatched_ignore_imports_alerting = error`,
   [contract types](https://github.com/seddonym/import-linter/blob/v1.10.0/docs/contract_types.rst)).
3. **Seul le déterministe bloque la CI** : comptes, listes, graphe. Les
   mesures de temps (gigue du scheduler, temps de rendu) tournent en
   nightly avec une tolérance, parce que les runners partagés sont
   bruités.
4. **Les outils Julia viennent quand ils ont prise** : Aqua dès qu'on
   accepte la dépendance de test ; ExplicitImports quand les sous-modules
   existent ; JET seulement sur le job Julia `1` (avec la série 0.13, pas
   d'effet sous 1.10),
   avec une vérification de `JET.JET_AVAILABLE`.
5. **La doc est sous test** : FF-CARTE vérifie que la carte du wiki nomme
   chaque fichier de `src/`.

## Conséquences

- Ajouter un global, un `@async`, une dépendance vers le haut ou un champ
  à `RessacApp` fait échouer la suite ; si c'est voulu, on le justifie
  dans `docs/architecture.md` et on régénère la baseline : le diff de
  `baseline.toml` montre la décision dans la revue.
- Corriger un écart demande de régénérer la baseline dans le même commit.
- Les limites des mesures (faux positifs possibles de FF-COUCHES, structs
  mutables invisibles pour FF-GLOBAUX) sont écrites dans
  `docs/architecture.md` § 4.3.
