# Décision : plugins par contrat, joueur dans un bac à sable — 18 décembre 2026

**Statut :** en vigueur ; points 1 à 3 mis en œuvre par l'étape A8,
point 4 par l'étape A9 (2026-12-21, voir leurs bilans dans
`20261218_plan_architecture.md`), sauf le code `@synth`, encore évalué
dans `SynthDSL`. Complète `20260520_plugin_architecture_design.md`
(le contrat `plugin.toml` reste). **Règles :** R9, R10 de
`docs/architecture.md`. **Mesure :** FF-PLUGIN-NOMMÉ, FF-MAIN ; plus tard
FF-RELOAD, FF-SANDBOX.

## Contexte

Le contrat déclaratif des plugins est propre : `plugin.toml`, des
sections, des handlers enregistrés, un ordre fixé
(`src/plugin_registry.jl`). Le contrat exécutable l'est moins :

- la section `[julia]` fait `Base.include(Main, path)`
  (`src/plugin_handlers.jl`) : le code d'un plugin vit dans `Main`. Chaos
  et Reservoir y définissent un module **et** un alias `const chaos =
  Chaos` / `const reservoir = Reservoir`. Sous Julia 1.10, recharger le
  plugin redéfinit le module mais pas la constante (redéfinir une
  constante y est une erreur, rattrapée et journalisée par le handler) :
  l'alias pointe sur l'ancien module. C'est l'explication la plus
  probable de l'échec CI `Main.chaos === Main.Chaos` (`test_chaos.jl:16`,
  Julia 1.10 seulement) ;
- le cœur nomme des plugins : `Main.Reservoir` (`src/app_scope.jl`),
  `Main.ScDiscoverer` (`src/app_commands.jl`), et le nom de dossier
  `"user-synths"` dans une dizaine de fichiers, dont le routage OSC du
  scheduler (`src/io_scheduler.jl`) ;
- l'app évalue dans `Main` depuis 9 fichiers (`main_eval_sites` dans la
  baseline) : le code du joueur dans 7 d'entre eux, le code `[julia]` des
  plugins dans `plugin_handlers.jl`, et un `using Ressac.SynthDSL` dans
  `live_boot.jl`. Les noms du joueur, des plugins et des tests partagent
  donc le même espace. Le code `@synth` du joueur, lui, s'évalue dans
  `SynthDSL` (8 sites), ce qui pose le même problème ailleurs ;

Conséquence observée à la lecture : après un rechargement de Reservoir, un
réservoir créé avant est de l'ancien type, `obj isa
Main.Reservoir.CoupledReservoirs` devient faux et le `catch` de
`app_scope.jl` avale l'erreur : le scope se fige sans message.

## Décision

1. **Le code `[julia]` d'un plugin vit dans son module**, créé par le
   loader (`Ressac.Plugins.<Nom>`), pas dans `Main`. Pas d'alias `const`
   au niveau de `Main`. Le plugin exporte ce qu'il offre au joueur ; le
   bac à sable de session en fait `using`.
2. **Recharger = remplacer proprement** : le loader jette l'ancien module
   et les entrées du plugin dans chaque registre, puis recharge. Un test
   (FF-RELOAD) vérifie que charger deux fois donne le même état.
3. **Le cœur demande des capacités, pas des noms.** Le scope demande à un
   registre « qui sait visualiser cet objet ? » au lieu de tester
   `Main.Reservoir.CoupledReservoirs` ; `:sc-rediscover` est une commande
   que le plugin `sc-discoverer` enregistre ; le dossier des sons du
   joueur est un réglage (`user_synths_dir()`), pas un littéral répété.
4. **Le joueur évalue dans un module de session** (`Ressac.Session` ou
   un module neuf par session), qui fait `using Ressac` et `using` des
   plugins chargés. `Main` n'est plus touché par l'app.

## Alternatives écartées

- **Garder `Main` et corriger seulement les alias.** Règle le symptôme de
  Julia 1.10, pas le partage de noms entre joueur, plugins et tests.
- **Un processus par session de joueur.** Isolement total, mais il
  faudrait sérialiser les patterns vers le scheduler : hors de proportion.

## Conséquences

- Les sessions existantes qui comptent sur un nom de `Main` (rare) devront
  passer par `Ressac.` ou par ce que le plugin exporte. *Analyse :* à
  vérifier sur `sessions/` et le wiki avant la bascule (plan A9).
- Un test qui évalue du code de joueur le fait dans un module de session
  neuf : il ne laisse plus de noms dans `Main` pour les fichiers de test
  suivants (aujourd'hui, `_isolated_include` de `test/runtests.jl`
  restaure les registres globaux, pas les noms de `Main`).
