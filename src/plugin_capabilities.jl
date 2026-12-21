# src/plugin_capabilities.jl
# Ce qu'un plugin apporte au reste de Ressac sans que le cœur ait à le
# nommer (règle R9 de docs/architecture.md ; décision
# docs/journal/20261218_plugins_bac_a_sable_decision.md ; étape A8) :
#
#   - le module où vit son code `[julia]` (`plugin_module`), et les noms
#     que ce module montre au joueur (`_expose_plugin!`) ;
#   - des commandes `:` (`register_plugin_command!`) ;
#   - des adaptateurs de scope (`register_scope_adapter!`) : « je sais
#     montrer cet objet ».
#
# Les trois suivent la règle d'enregistrement commune (`_register!`,
# plugin_registry.jl) et repartent de zéro avec `_reset_registries!`
# (`restart_live!`) : recharger un plugin remplace ce qu'il avait posé.

# ── Le plugin en cours de chargement ──────────────────────────────────
# Le loader (`_handle_julia`) le pose pendant l'inclusion du code : ce que
# ce code enregistre lui est attribué sans qu'il ait à répéter son nom.
const _LOADING_PLUGIN = Base.ScopedValues.ScopedValue("")

"""
    loading_plugin() -> String

Le plugin dont le code `[julia]` est en cours de chargement (`""` hors
chargement).
"""
loading_plugin() = _LOADING_PLUGIN[]

_owner(plugin::AbstractString) = isempty(plugin) ? (isempty(loading_plugin()) ? "?" : loading_plugin()) : String(plugin)

# ── Le module de chaque plugin ────────────────────────────────────────
# Un module neuf par chargement, gardé ici et nulle part ailleurs : rien
# n'est lié dans `Main` ni dans `Ressac`. Recharger jette l'ancien.
const _PLUGIN_MODULES = Dict{String,Module}()

"""
    plugin_module(name) -> Union{Module,Nothing}

Le module où vit le code `[julia]` du plugin `name` (le dernier chargé), ou
`nothing` si le plugin n'a pas de code chargé.
"""
plugin_module(name::AbstractString) = lock(() -> get(_PLUGIN_MODULES, String(name), nothing), _REGISTRY_LOCK)

# « sc-discoverer » → `PluginScDiscoverer` : distinct du module que le code
# du plugin déclare souvent (`ScDiscoverer`), pour que les traces se lisent.
_module_name(plugin::AbstractString) =
    Symbol("Plugin", join(uppercasefirst.(filter(!isempty, split(plugin, r"[^A-Za-z0-9]+")))))

function _new_plugin_module(plugin::AbstractString)
    mod = Module(_module_name(plugin))
    # Ce qu'un module déclaré par `module … end` a d'office.
    Core.eval(mod, :(include(p::AbstractString) = Base.include($mod, p)))
    Core.eval(mod, :(eval(x) = Core.eval($mod, x)))
    lock(() -> (_PLUGIN_MODULES[String(plugin)] = mod), _REGISTRY_LOCK)
    return mod
end

"""
    plugin_exports(mod) -> Vector{Symbol}

Les noms qu'un module de plugin montre au joueur : ce qu'il définit sans
`_` (ses modules, ses alias comme `chaos`), plus ce qu'il fait entrer par
`using .Sous` d'un de ses sous-modules (le `using .Reservoir` du plugin
reservoir rend `adex` nu).
"""
# Lu au monde le plus récent : le code du plugin vient d'être inclus, ses
# liaisons sont plus jeunes que l'appelant.
plugin_exports(mod::Module) = Base.invokelatest(_plugin_exports, mod)

function _plugin_exports(mod::Module)
    out = Symbol[]
    keep(n) = !startswith(String(n), '_') && !startswith(String(n), '#') &&
              n ∉ (:include, :eval) && isdefined(mod, n) && getglobal(mod, n) !== mod
    for n in names(mod; all = true)
        keep(n) && push!(out, n)
    end
    for n in copy(out)
        sub = getglobal(mod, n)
        (sub isa Module && sub !== mod && parentmodule(sub) === mod) || continue
        for e in names(sub)
            (e === nameof(sub) || e in out) && continue
            # Entré par `using .Sous` : le nom se résout dans `mod` et vient de `sub`.
            isdefined(mod, e) && Base.which(mod, e) === sub && push!(out, e)
        end
    end
    return sort!(out)
end

# Qui a posé chaque nom chez le joueur : un plugin qui reprend le nom d'un
# autre l'écrase, avec un `@warn`, comme les autres registres.
const _EXPOSED_NAMES = Dict{Symbol,String}()

"""
    _expose_plugin!(target::Module, plugin, mod)

Lie chez le joueur (`target`) chaque nom de `plugin_exports(mod)`, en
`const` : recharger le plugin remplace la liaison (constantes redéfinies,
Julia ≥ 1.12), au lieu d'empiler des `using` qui rendraient les noms
ambigus. Un nom déjà global non constant chez le joueur est laissé et
signalé.
"""
function _expose_plugin!(target::Module, plugin::AbstractString, mod::Module)
    for n in plugin_exports(mod)
        prev = lock(() -> get(_EXPOSED_NAMES, n, nothing), _REGISTRY_LOCK)
        prev === nothing || prev == plugin ||
            @warn "nom '$n' du plugin '$plugin' remplace celui du plugin '$prev'"
        try
            Core.eval(target, Expr(:const, Expr(:(=), n, getglobal(mod, n))))
            lock(() -> (_EXPOSED_NAMES[n] = String(plugin)), _REGISTRY_LOCK)
        catch err
            @error "plugin '$plugin' : impossible de lier '$n' chez le joueur — $(sprint(showerror, err))"
        end
    end
    return nothing
end

# ── Commandes `:` ─────────────────────────────────────────────────────

"""
    PluginCommand(name, plugin, doc, run)

Une commande `:name` apportée par un plugin. `run(say)` l'exécute ; `say(line)`
écrit une ligne dans le journal de l'app (`[INFO] …`, `[ERROR] …`).
"""
struct PluginCommand
    name::String
    plugin::String
    doc::String
    run::Function
end

const _PLUGIN_COMMANDS = Dict{String,PluginCommand}()

"""
    register_plugin_command!(name, run; doc, plugin = loading_plugin())

Enregistre la commande `:name`. `run(say)` reçoit de quoi écrire dans le
journal ; `doc` est la ligne que montrent la palette et la complétion.
"""
function register_plugin_command!(name::AbstractString, run::Function;
                                  doc::AbstractString, plugin::AbstractString = "")
    _register!((old, new, owner) -> new, _PLUGIN_COMMANDS,
               PluginCommand(String(name), _owner(plugin), String(doc), run), "command"; update = false)
end

plugin_command(name::AbstractString) = lock(() -> get(_PLUGIN_COMMANDS, String(name), nothing), _REGISTRY_LOCK)
list_plugin_commands() = lock(() -> sort!(collect(values(_PLUGIN_COMMANDS)); by = c -> c.name), _REGISTRY_LOCK)

# ── Adaptateurs de scope ──────────────────────────────────────────────

"""
    ScopeAdapter(name, plugin, attach, graph)

Ce qu'un plugin sait montrer dans le scope. `attach(obj, capacity)` rend
l'objet à dessiner (un objet qui a `history::Vector{Vector{Bool}}`), après
avoir allumé son historique, ou `nothing` s'il ne connaît pas `obj`.
`graph(target)` rend `(W, N)` (matrice de poids, nombre de neurones) pour la
vue en graphe, ou `nothing`.
"""
struct ScopeAdapter
    name::Symbol
    plugin::String
    attach::Function
    graph::Function
end

const _SCOPE_ADAPTERS = Dict{Symbol,ScopeAdapter}()

"""
    register_scope_adapter!(name, attach; graph = _ -> nothing, plugin = loading_plugin())

Enregistre un adaptateur de scope (voir `ScopeAdapter`).
"""
function register_scope_adapter!(name::Symbol, attach::Function;
                                 graph::Function = _ -> nothing, plugin::AbstractString = "")
    _register!((old, new, owner) -> new, _SCOPE_ADAPTERS,
               ScopeAdapter(name, _owner(plugin), attach, graph), "scope adapter"; update = false)
end

_scope_adapters() = lock(() -> sort!(collect(values(_SCOPE_ADAPTERS)); by = a -> a.name), _REGISTRY_LOCK)

"""
    scope_attach(obj, capacity) -> target ou nothing

Le premier adaptateur qui connaît `obj` le prépare pour le scope.
"""
function scope_attach(obj, capacity::Integer)
    for a in _scope_adapters()
        t = Base.invokelatest(a.attach, obj, capacity)
        t === nothing || return t
    end
    return nothing
end

"""
    scope_graph(target) -> (W, N) ou nothing
"""
function scope_graph(target)
    target === nothing && return nothing
    for a in _scope_adapters()
        g = Base.invokelatest(a.graph, target)
        g === nothing || return g
    end
    return nothing
end

# Les quatre registres de ce fichier, pour qui doit les photographier (la
# suite de tests remet chaque registre global entre deux fichiers).
_capability_registries() = (_PLUGIN_MODULES, _EXPOSED_NAMES, _PLUGIN_COMMANDS, _SCOPE_ADAPTERS)

function _reset_capabilities!()
    lock(_REGISTRY_LOCK) do
        empty!(_PLUGIN_MODULES); empty!(_EXPOSED_NAMES)
        empty!(_PLUGIN_COMMANDS); empty!(_SCOPE_ADAPTERS)
    end
    return nothing
end
