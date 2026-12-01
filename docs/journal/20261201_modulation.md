# Moduler plusieurs drones — 1er décembre 2026

Demande : pouvoir moduler plusieurs drones en même temps, avec demain
plusieurs boutons par paramètre, des paramètres liés à une même valeur, et
le choix de la granularité d'un cran. Maquettes d'abord
(https://claude.ai/artifact/NdU4D5TuXLbwBuiiTQsRKT), puis ses décisions.

## Ce qui a été décidé

- La pane MODULATION est supprimée. Les réglettes d'un drone s'ouvrent sous
  son bloc `@synth` (sous son slot pour un `drone()` de pattern), dans le
  texte, toutes visibles en même temps.
- Tout ce qui se module a une adresse : `son.argument`, ou le nom d'un lien.
- `gm` entre dans le mode MODUL (couche exclusive, comme le piano).
- Un lien porte une valeur rapportée aux variables, avec une fonction
  possible entre la réglette et chaque variable ; sa plage est une plage
  Julia, un vecteur, ou un tableau 2D dont la première dimension est le
  nombre de variables.
- Les boutons : un fichier à côté (`midi.toml`) et une ligne `@cc` du texte
  qui passe devant ; le type (`pot` / `enc`) et la plage se déclarent.

## Ce qui a changé

- `src/mod_links.jl` (nouveau, sans l'app) : le pas (`drone_step(…; pas)`,
  cinq crans), `Link` / `@link` / `link_move!`, `CCBinding` / `@cc` /
  `cc_apply!`, lecture et écriture de `midi.toml`.
- `src/app_modul.jl` (nouveau) : les groupes à l'écran, le rendu des
  rangées, le mode et ses touches, `b` pour lier, la molette, le ménage
  (`_modul_tick!` : un lien ou un `@cc` dont la ligne est partie s'en va).
- `src/pane_drone.jl` supprimé ; une disposition sauvée qui la contenait
  est relue sans elle.
- `slot_marks.jl` ouvre les rangées (mêmes `_ROW_GAPS` que les slots) et
  les dessine devant la grille ; la ligne du bas montre MODUL / BOUTON,
  l'adresse, la valeur, le pas.
- Le pas linéaire par défaut passe de 1/24 à 0.05 du défaut, pour une
  échelle qui se lit (0.001 · 0.01 · 0.05 · 0.25 · 1).

## Ce qui n'est pas vérifié

- Aucun contrôleur MIDI ici : le chemin `/ressac/midi cc` → réglette est
  testé avec des messages fabriqués. L'encodage `enc` retenu est le
  « relatif en complément à deux » (1–63 monte, 65–127 descend) ; un
  contrôleur qui en parle un autre demandera un type de plus.
- Rien entendu (pas de SuperCollider) : les `drone/set` partent, c'est tout
  ce que les tests voient.
- Les canaux MIDI sont ignorés à la liaison au geste (`chan` absent = tous).
