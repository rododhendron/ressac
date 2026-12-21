# Décision : un seul champ de mode — 18 décembre 2026

**Statut :** en vigueur. **Règle :** R6 de `docs/architecture.md`.
**Mesure :** FF-MODES. **Mise en œuvre :** étape A5, faite le 2026-12-21
en six lots ; les écarts (état du piano et du tap hors du mode, types
concrets d'attente, état des modales reporté à A6, `vim_in_insert` dans
`VimRepeat`) sont dans les bilans de `20261218_plan_architecture.md`.

## Contexte

La pile de touches (`src/app_layers.jl`, `_active_layers`) est bien
construite : des couches ordonnées, et le même registre pour les touches,
la barre et l'aide. Mais elle se décide en lisant une quinzaine de champs
indépendants de `RessacApp` (`paused`, `piano_active`, `piano_rec`,
`tap_recording`, `loop`, `modul`, `modal`, `help_return`,
`pending_leader`, `pending_find`, `pending_gc`, `pending_obj`,
`pending_atelier`, `visual_active`, `visual_kind`, `placeholder_active`,
`vim_in_insert`), plus le global `_PANE_MODE` (`workspace_keymap.jl`).

Des combinaisons impossibles restent donc représentables. Exemple relevé
le 2026-12-18 : `_piano_start!` (`app_tap_piano.jl`) ne remet pas
`tap_recording` à faux, et `_tap_start!` ne remet pas `piano_active` à
faux ; seul l'ordre des tests dans `_active_layers` tranche. Une seule
réparation existe, `_validate_transients!` (`app_layers.jl:154`), et elle
ne couvre que les superpositions visuel et placeholder ; elle tourne
aussi pendant le rendu (deux appels à `_active_layers` par frame,
pour la barre de touches et le which-key).

## Décision

`RessacApp` porte **un** champ `mode` d'un type somme, plus une
superposition liée à un buffer :

```julia
abstract type InputMode end
struct NormalMode <: InputMode end
struct PausedMode <: InputMode end
struct PaneMode   <: InputMode end           # remplace _PANE_MODE
struct PianoMode  <: InputMode; s::PianoState end
struct TapMode    <: InputMode; s::TapState end
struct LoopMode   <: InputMode; rec::LoopRec end
struct ModulMode  <: InputMode; s::ModulState end
struct ModalMode  <: InputMode; kind::Symbol; state::Any; ret::Union{Nothing,ModalMode} end
struct PendingMode <: InputMode; kind::Symbol; data::Any end   # :leader :find :gc :obj :atelier

# Non exclusifs, liés au texte : la sélection visuelle, les trous d'un snippet.
overlay::Union{Nothing,VisualSel,Placeholders}
```

`_active_layers` devient une fonction de `m.mode` (un `if`/dispatch par
type) et de l'overlay. La ligne de commande reste au-dessus de tout,
comme aujourd'hui. Entrer dans un mode, c'est remplacer `m.mode` : on ne
peut plus être en piano et en tap à la fois.

*Analyse :* le mode vim de l'éditeur (`ed.mode`, `ed.pending_key`) reste
dans le `CodeEditor` de Tachikoma, qui en est le propriétaire.

## Migration

Un mode à la fois, chaque étape avec son test : pause, puis piano et tap
(qui récupèrent leurs 6 champs chacun dans `PianoState` / `TapState`),
puis loop et MODUL, puis les `pending_*`, puis les modales. FF-MODES
descend à chaque étape ; cible : `app_mode_fields = ["mode"]` plus
l'overlay.

## Conséquences

- La règle « un seul mode exclusif » devient un fait du type, pas une
  convention.
- Les 37 champs des modales migrent avec elles (voir la décision sur
  l'état possédé) : c'est la plus grosse étape, à faire en dernier.
