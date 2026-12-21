include(joinpath(@__DIR__, "helpers.jl"))
# FF-VUE (règle R8, docs/architecture.md ; étape A7) : rendre une frame ne
# change pas l'app. Les effets d'une frame sont dans `tick!`, que Tachikoma
# appelle avant `view` (`pre_render!`) ; `view` ne fait que lire et dessiner.
#
# Mesure : on joue une frame complète (tick puis view) pour que l'app soit
# posée, on prend l'empreinte de son état, on rend UNE fois de plus (view
# seule), on reprend l'empreinte. Toute différence est une écriture du
# rendu. Seule exception : `m.screen` (ScreenCache, app_parts.jl), la
# partie où le rendu dépose ses caches et ses zones cliquables.
using Test
using Ressac
import Tachikoma

# Ce qui n'est pas de l'état : on n'y descend pas.
const _FP_OPAQUE = Union{Function,Task,Channel,IO,Base.AbstractLock,Threads.Condition,
                         Module,Type,Ptr,Base.Event}
const _FP_MAX_ELEMS = 4000

# L'empreinte : chemin → hash de la valeur, en descendant dans les
# structures (une seule fois par objet mutable : l'arbre des panes a des
# retours vers ses parents).
function _fingerprint(app)
    out = Dict{String,UInt}()
    seen = IdDict{Any,String}()
    for f in fieldnames(typeof(app))
        f === :screen && continue
        _fp!(out, String(f), getfield(app, f), seen)
    end
    return out
end

function _fp!(out, path, x, seen)
    if x isa _FP_OPAQUE
        return
    elseif x === nothing || x isa Union{Number,Symbol,AbstractString,Char,Bool,Enum}
        out[path] = hash(x)
        return
    end
    if ismutable(x)
        prev = get(seen, x, nothing)
        if prev !== nothing
            out[path] = hash(prev)          # le même objet qu'ailleurs
            return
        end
        seen[x] = path
    end
    if x isa Base.RefValue
        isassigned(x) && _fp!(out, path * "[]", x[], seen)
    elseif x isa AbstractDict
        out[path * "#"] = hash(length(x))
        for (k, v) in x
            _fp!(out, path * "[" * repr(k) * "]", v, seen)
        end
    elseif x isa AbstractArray || x isa AbstractSet
        out[path * "#"] = hash(length(x))
        for (i, v) in enumerate(x)
            i > _FP_MAX_ELEMS && break
            _fp!(out, path * "[" * string(i) * "]", v, seen)
        end
    elseif x isa Tuple
        for (i, v) in enumerate(x)
            _fp!(out, path * "." * string(i), v, seen)
        end
    else
        T = typeof(x)
        if fieldcount(T) == 0
            out[path] = hash(string(x))
        else
            for f in fieldnames(T)
                isdefined(x, f) || continue
                _fp!(out, path * "." * String(f), getfield(x, f), seen)
            end
        end
    end
    return
end

_fp_diff(a, b) = sort!([k for k in union(keys(a), keys(b)) if get(a, k, nothing) != get(b, k, nothing)])

# Une frame posée, puis un rendu seul : ce qui a bougé.
function _view_writes(app, frame)
    _frame!(app, frame)
    before = _fingerprint(app)
    Tachikoma.view(app, frame)
    return _fp_diff(before, _fingerprint(app))
end

function _vp_app()
    app, frame = _new_app()
    _set_buffer!(app, "@d1 p\"bd sn\"\n@d2 p\"hh*4\"\n")
    return app, frame
end

@testset "FF-VUE — rendre une frame ne change pas l'app" begin
    @testset "écran de départ" begin
        app, frame = _vp_app()
        @test _view_writes(app, frame) == String[]
    end
    @testset "aide ouverte" begin
        app, frame = _vp_app()
        _key!(app, '?')
        @test Ressac.modal_kind(app) === :help
        @test _view_writes(app, frame) == String[]
    end
    @testset "sélection visuelle" begin
        app, frame = _vp_app()
        _key!(app, 'V'); _key!(app, 'j')
        @test Ressac.visual_sel(app) !== nothing
        @test _view_writes(app, frame) == String[]
    end
    @testset "insertion" begin
        app, frame = _vp_app()
        _key!(app, 'A'); _key!(app, ' ')
        @test _view_writes(app, frame) == String[]
    end
    @testset "piano" begin
        app, frame = _vp_app()
        app.mode = Ressac.PianoMode()
        @test _view_writes(app, frame) == String[]
    end
    @testset "un tick fait avancer l'app, le rendu non" begin
        app, frame = _vp_app()
        _frame!(app, frame)
        t = app.tick
        Tachikoma.view(app, frame); Tachikoma.view(app, frame)
        @test app.tick == t
        Tachikoma.pre_render!(app)
        @test app.tick == t + 1
    end
end
