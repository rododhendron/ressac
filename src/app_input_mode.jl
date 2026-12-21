# Le mode de saisie de l'app : un seul champ, `m.mode`.
#
# Avant, une quinzaine de drapeaux indépendants de `RessacApp` (`paused`,
# `piano_active`, `tap_recording`…) décidaient ensemble de la pile de
# touches, et des combinaisons impossibles restaient représentables : on
# pouvait être en piano et en tap à la fois, seul l'ordre des tests de
# `_active_layers` tranchait. Un mode est désormais une valeur : entrer dans
# un mode, c'est remplacer `m.mode`, ce qui fait sortir du précédent. Seule
# une modale (`ModalMode`) garde le mode qu'elle recouvre, pour le rendre
# en se fermant.
#
# Décision : docs/journal/20261218_mode_unique_decision.md (règle R6 de
# docs/architecture.md). La migration se fait mode par mode ; ce fichier
# grandit avec elle.

"""
    InputMode

Le mode exclusif de l'app, celui qui prend les touches avant les panes.
`NormalMode()` quand aucun ne l'est.
"""
abstract type InputMode end

"Aucun mode exclusif : les touches vont à la pane focalisée."
struct NormalMode <: InputMode end

"`:pause` : le rendu est gelé (pour sélectionner du texte) ; une touche reprend."
struct PausedMode <: InputMode end

"`:piano` : les lettres jouent le son courant ; l'état est `m.piano`."
struct PianoMode <: InputMode end

"`:tap` : Espace enregistre un coup ; l'état est `m.tap`."
struct TapMode <: InputMode end

"Le mode pane (`Ctrl-w`) : s, v, h/j/k/l… agissent sur les panes jusqu'à Échap."
struct PaneMode <: InputMode end

# Une boucle en cours d'enregistrement (app_offgrid.jl).
mutable struct LoopRec
    slot::Symbol
    expr::String                 # ce que la ligne joue, sans son `|> frappes(…)`
    rows::Tuple{Int,Int}         # le bloc de la ligne ; (0, r) : une ligne neuve sous r
    values::Vector{Any}          # ce que chaque frappe fait entendre, tour à tour
    t_open::Float64
    hits::Vector{Float64}
end

"Une boucle s'enregistre (`o` sur une ligne) : Espace frappe, `o` la ferme."
struct LoopMode <: InputMode
    rec::LoopRec
end

"MODUL (`gm`) : une réglette est tenue ; son état meurt avec le mode."
struct ModulMode <: InputMode
    s::ModulState
end

"""
    PendingMode

Une touche qui attend la suivante, dans l'éditeur en mode normal : le
leader (Espace), `f`/`t`, `gc`, un opérateur suivi de `a`/`i`, l'atelier
(`&`). Un seul à la fois : en ouvrir un, ou entrer dans un autre mode
(`Ctrl-w`, MODUL…), ferme celui qui attendait.
"""
abstract type PendingMode <: InputMode end

"Espace pressé : la touche suivante choisit dans le leader (snippet, maillon)."
struct LeaderPending <: PendingMode end

"`f` / `F` / `t` / `T` pressé : la touche suivante est le caractère cherché."
struct FindPending <: PendingMode
    motion::Char
end

"`gc` attend son mouvement ; `obj` vaut \"\" après `gc`, \"a\" / \"i\" quand un objet texte suit."
struct CommentPending <: PendingMode
    obj::String
end

"Un opérateur (`d`, `c`, `y`) puis `a` / `i` : l'objet texte suit (editor_links.jl)."
struct ObjectPending <: PendingMode
    op::Char
    kind::Char
end

"`&` pressé : la touche suivante choisit dans l'atelier (atelier.jl)."
struct AtelierPending <: PendingMode end

"""
    ModalMode(kind, ret = NormalMode())

Une modale ouverte (`kind` : `:help`, `:palette`, `:mixer`…) : elle prend
toutes les touches. `ret` est le mode à retrouver en la fermant, celui
sur lequel elle s'est ouverte (MODUL, piano… ; une modale pour l'aide,
qui s'ouvre par-dessus et la rend à la fermeture). L'état de chaque
modale est encore dans des champs de `RessacApp` (étape A6).
"""
struct ModalMode <: InputMode
    kind::Symbol
    ret::InputMode
end
ModalMode(kind::Symbol) = ModalMode(kind, NormalMode())

"La modale ouverte (`:help`, `:palette`…), ou `:none`."
modal_kind(m) = (mode = m.mode; mode isa ModalMode ? mode.kind : :none)

# Le mode sous les modales : celui qu'on retrouve en les fermant toutes.
_below_modals(mode::InputMode) = mode isa ModalMode ? _below_modals(mode.ret) : mode

"""
    _close_modal!(m)

Ferme la modale ouverte (et l'aide posée dessus) : `m` retrouve le mode
sur lequel elles s'étaient ouvertes. Sans modale, ne change rien.
"""
_close_modal!(m) = (m.mode isa ModalMode && (m.mode = _below_modals(m.mode)); nothing)

"La boucle en cours d'enregistrement, ou `nothing`."
loop_recording(m) = (mode = m.mode; mode isa LoopMode ? mode.rec : nothing)

"L'état de MODUL (la réglette tenue, le compte…), ou `nothing` hors de MODUL."
modul_state(m) = (mode = m.mode; mode isa ModulMode ? mode.s : nothing)

"""
    _leave_mode!(m, T)

Revient au mode normal si `m` est dans un mode de type `T` ; sinon ne
change rien (sortir du piano ne doit pas défaire une pause posée depuis).
"""
_leave_mode!(m, ::Type{T}) where {T<:InputMode} =
    (m.mode isa T && (m.mode = NormalMode()); nothing)

"""
    PianoState

L'état du piano. Il survit au mode : l'octave et le son choisis restent
d'une séance de piano à la suivante. `rec` et `events` sont remis à zéro
à chaque entrée.
"""
@kwdef mutable struct PianoState
    rec::Bool                            = false
    synth::String                        = "fmbell"
    octave::Int                          = 4        # octave MIDI (4 ≈ la 440 Hz)
    events::Vector{Tuple{Float64,Int}}   = Tuple{Float64,Int}[]
    steps::Int                           = 16
end

"""
    TapState

L'état du tap : les coups frappés et la façon de les lire, posés à
l'entrée par `_tap_start!`. `kind` vaut `:pattern`, `:loop` ou `:tempo`
(le cps tiré des coups).
"""
@kwdef mutable struct TapState
    events::Vector{Float64}  = Float64[]
    sample::String           = "bd"
    steps::Int               = 16
    bars::Int                = 1        # le même rythme joué N mesures → moyenne
    kind::Symbol             = :pattern
end
