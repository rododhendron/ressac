# src/app_parts.jl
# Les parties de RessacApp (règle R7, étape A6) : chaque groupe de champs
# qui vont ensemble devient une sous-structure nommée, champ de l'app.
# L'état possédé : docs/journal/20261218_etat_possede_decision.md.

using Random

"""
    ModalText

Le texte des modales : la vue qui défile (aide, guide, explication,
liste), le défilement des modales à curseur, les lignes de `:explain` et
de la liste longue.
"""
@kwdef mutable struct ModalText
    view::TK.ScrollPane = _scrollpane()
    scroll::Int = 0
    explain::Vector{String} = String[]
    listing::Vector{String} = String[]   # modal :listing (listes longues)
    listing_title::String = "LISTE"
end

"""
    HelpState

L'aide `?` : les sections affichées et « tout montrer ».
"""
@kwdef mutable struct HelpState
    scopes::Vector{Symbol} = Symbol[]
    expanded::Bool = false
end

"""
    PrefixState

Le which-key : le préfixe en attente (`:leader`, `:g`, `:pane_mode` ou
`:none`) et depuis quand.
"""
@kwdef mutable struct PrefixState
    kind::Symbol = :none
    since::Float64 = 0.0
end

"""
    SnipState

La modale des snippets : son picker et la catégorie affichée.
"""
@kwdef mutable struct SnipState
    pk::Picker = _picker()
    category::String = ""
end

"""
    ScreenCache

Ce que le dernier rendu a laissé : caches de dessin (playhead, pixels,
rangées), lignes flashées après une évaluation, zones cliquables (barre de
touches, barre d'état, réglettes MODUL) et rectangles mémorisés pour la
souris. Rien ici n'est l'état de la session.
"""
@kwdef mutable struct ScreenCache
    flash_rows::Vector{Int} = Int[]
    flash_ts::Float64 = 0.0
    playhead::Dict{Int,Tuple{UInt64,Any}} = Dict{Int,Tuple{UInt64,Any}}()
    pixel_scene::Union{Nothing,PixelScene} = nothing
    pixel_cache::Dict{Symbol,Tuple{Any,Vector{PixelNote}}} = Dict{Symbol,Tuple{Any,Vector{PixelNote}}}()
    lane_cache::Dict{Symbol,Tuple{Any,Vector{Char}}} = Dict{Symbol,Tuple{Any,Vector{Char}}}()
    log_rect::Union{Nothing,TK.Rect} = nothing
    ws_area::Union{Nothing,NamedTuple} = nothing
    keybar_hits::Vector{Tuple{Int,Int,Function}} = Tuple{Int,Int,Function}[]
    keybar_y::Int = 0
    status_hits::Vector{Tuple{Int,Int,Function}} = Tuple{Int,Int,Function}[]
    status_y::Int = 0
    modul_hits::Vector{Tuple{Int,Int,Int,String}} = Tuple{Int,Int,Int,String}[]   # (y, x1, x2, adresse) des réglettes à l'écran
end

"""
    ShowFlags

Ce qui se montre sous les slots : les pistes (`lanes`), les pixels, les
rangées (`:rangées`), et le calme (`:calme`, rien ne s'allume au coup).
"""
@kwdef mutable struct ShowFlags
    lanes::Bool = true
    pixels::Bool = true
    inline::Bool = true          # `:rangées` — les rangées sous les slots (réglages, visuels)
    calm::Bool = false           # `:calme` — rien ne s'allume au coup
end

"""
    VoletState

Le volet de droite : lequel (`which`), l'arbre de chacun (`nodes`), celui
qui est affiché (`shown`).
"""
@kwdef mutable struct VoletState
    which::Symbol = :fiche
    nodes::Dict{Symbol,LayoutNode} = Dict{Symbol,LayoutNode}()
    shown::Union{Nothing,LayoutNode} = nothing
end

"""
    SessionInfo

La session ouverte : son nom, la précédente, et l'empreinte du dernier
enregistrement.
"""
@kwdef mutable struct SessionInfo
    name::String = ""
    prev::String = ""
    saved::UInt64 = UInt64(0)
end

"""
    ReserveState

La réserve (modal_reserve.jl) : le picker des sessions, l'onglet, l'écoute
des motifs.
"""
@kwdef mutable struct ReserveState
    pk::Picker = _picker()
    tab::Symbol = :patterns
    pat_preview::Bool = false
end

"""
    SlotState

L'état des slots vu par l'app : la dernière expression évaluée, les
erreurs, les décalages hors grille, le relevé des blocs, la densité.
"""
@kwdef mutable struct SlotState
    evaluated::Dict{Symbol,String} = Dict{Symbol,String}()
    errors::Dict{Symbol,SlotError} = Dict{Symbol,SlotError}()
    offgrid::Dict{Symbol,Rational{Int64}} = Dict{Symbol,Rational{Int64}}()
    scan::Tuple{UInt64,Vector{SlotBlock}} = (UInt64(0), SlotBlock[])
    density::Dict{Symbol,Tuple{Int,UInt64,Int}} = Dict{Symbol,Tuple{Int,UInt64,Int}}()
end

"""
    SccodeState

Le navigateur sccode.org (modal_sccode.jl).
"""
@kwdef mutable struct SccodeState
    entries::Vector{_SccodeEntry} = _SccodeEntry[]
    pk::Picker = _picker()       # recherche (titre + id) et liste
    page::Int = 1
    loading::Bool = false
    wanted::Tuple{Int,String} = (0, "")     # (page, tag) de la demande en cours : seule sa réponse compte
    tag::String = ""
end

"""
    BrowserState

Le navigateur de sons (modal_browser.jl).
"""
@kwdef mutable struct BrowserState
    search::TK.TextInput = _search_input()   # `/` : la frappe va dans la recherche
    cursor::Int = 1
    filter::Symbol = :all   # :all | :instruments | :samples | :synths
    last_preview::Float64 = 0.0
    cols::Int = 1      # colonnes de la grille (posé au rendu)
    rows::Int = 1      # lignes visibles (idem)
end

"""
    EvolveState

Les variations d'un pattern (modal_evolve.jl).
"""
@kwdef mutable struct EvolveState
    seed::String = ""
    items::Vector{String} = String[]
    locked::Vector{String} = String[]
    list::TK.SelectableList = TK.SelectableList(TK.ListItem[]; focused = true)
    gen::Int = 1
    count::Int = 8
    rng::Random.MersenneTwister = Random.MersenneTwister(0)
end

"""
    ExploreState

L'exploration d'un slot (app_explore_slot.jl) : le slot d'origine,
l'essai, ce qui a été entendu.
"""
@kwdef mutable struct ExploreState
    slot::Union{Nothing,Tuple{Symbol,Pattern}} = nothing
    trial::Union{Nothing,Pattern} = nothing
    heard::Tuple{Int,Int} = (0, -1)
end

"""
    AudioOut

Les sorties audio (modal_outputs.jl) : le picker, le graphe PipeWire lu,
ce qui cloche, et si le réglage a été rebranché.
"""
@kwdef mutable struct AudioOut
    pk::Picker = _picker()
    graph::Union{Nothing,AudioGraph} = nothing
    note::String = ""
    applied::Bool = false
end

"""
    ScopeView

Le zoom du scope : `zoom` en amplitude (Y), `zoom_x` en temps (X).
"""
@kwdef mutable struct ScopeView
    zoom::Float64 = 1.0       # Y / amplitude
    zoom_x::Float64 = 1.0       # X / time
end

"""
    Completion

La complétion en insertion : les candidats du picker et la façon de les
insérer, et la suggestion fantôme qui suit le curseur (Tab l'accepte).
"""
@kwdef mutable struct Completion
    candidates::Vector{String} = String[]
    idx::Int = 0
    splice::Union{Function,Nothing} = nothing
    label::String = ""           # picker title prefix
    cols::Int = 1
    ghost::String = ""
    ghost_row::Int = 0
    ghost_col::Int = 0   # 0-based; the col AT which the suggestion would be inserted
end

"""
    AuditionT

L'audition par T : la note (demi-tons, 0 = do 5 ; `nothing` = les défauts
du SynthDef) et l'accélération quand T est tenu.
"""
@kwdef mutable struct AuditionT
    note::Union{Nothing,Int} = nothing
    last_fire::Float64 = 0.0
    hold_ms::Float64 = 0.0
end

"""
    RecordingState

L'enregistrement WAV (posé quand /ressac/recStart arrive) ; la barre
d'état montre ● REC.
"""
@kwdef mutable struct RecordingState
    on::Bool = false
    path::String = ""
    start_ts::Float64 = 0.0
end
