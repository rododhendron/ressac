# sc-discoverer runner — registers _handle_sc_discover so the
# plugin loader auto-runs SC UGen discovery at start_live!.
#
# Companion file: discover.scd (the SC introspection script).
# Generated content target: ~/.cache/ressac/plugins/sc-autodiscover/.

# Le loader inclut ce fichier dans un module propre au plugin
# (`plugin_module("sc-discoverer")`, étape A8) ; `ScDiscoverer` en est un
# sous-module, que le joueur voit sous ce nom.
module ScDiscoverer

using Ressac
using SHA
using TOML
using Dates

"""
    _sc_cache_dir() -> String

Absolute path to the generated cache plugin directory. Override
via the `RESSAC_CACHE_DIR` env var (e.g. for Docker / read-only
Nix store scenarios). Defaults to `~/.cache/ressac`.
"""
_sc_cache_dir() = joinpath(Ressac._cache_dir(), "plugins", "sc-autodiscover")

"""
    _sc_script_sha256(scd_path) -> String

SHA-256 hex digest of the SC script content at `scd_path`. Used by
`_sc_cache_valid` to detect any change to `discover.scd` and auto-
invalidate the cache — frees us from maintaining a manual version
constant. Cosmetic edits (whitespace, comments) DO trigger
re-discovery; acceptable since discovery is only at `start_live!`
and takes ~10s.
"""
_sc_script_sha256(scd_path::AbstractString) =
    bytes2hex(SHA.sha256(read(scd_path, String)))

"""
    _sc_cache_valid(cache_dir, scd_path; sc_meta) -> Bool

Decide whether the cache at `cache_dir` is up to date.

`sc_meta` is a tuple `(sc_version::String, ugen_count::Int)` obtained
from an OSC roundtrip with SC, or `nothing` if the roundtrip failed.
A failed roundtrip is treated as "assume invalid" — we can't prove
freshness without SC, so re-discover.

Returns `false` (and triggers re-discovery) when ANY of:
  * the meta file is missing
  * the meta TOML is corrupted
  * `sc_meta === nothing` (SC unreachable)
  * `sc_version`, `ugen_count`, or `discover_script_sha256` mismatch
"""
function _sc_cache_valid(cache_dir::AbstractString, scd_path::AbstractString;
                        sc_meta::Union{Tuple{AbstractString,Integer}, Nothing})
    sc_meta === nothing && return false
    meta_path = joinpath(cache_dir, "cache_meta.toml")
    isfile(meta_path) || return false
    meta = try
        TOML.parsefile(meta_path)
    catch
        @warn "sc-autodiscover: cache_meta.toml corrupted, will rediscover"
        return false
    end
    sha_now = _sc_script_sha256(scd_path)
    get(meta, "discover_script_sha256", "") == sha_now || return false
    sc_version, sc_ugen_count = sc_meta
    get(meta, "sc_version", "")  == sc_version  &&
    get(meta, "ugen_count", -1)  == sc_ugen_count
end

"""
    _take_with_timeout(ch::Channel, timeout::Real) -> Union{T, Nothing}

Try to take a value from `ch` within `timeout` seconds. Returns the
value, or `nothing` on timeout. Used to bound the wait time on OSC
acks from SC.
"""
function _take_with_timeout(ch::Channel{T}, timeout::Real) where T
    timer = Timer(timeout) do _
        close(ch)
    end
    try
        try
            return take!(ch)
        catch
            return nothing   # channel closed by timeout
        end
    finally
        close(timer)
    end
end

"""
    _sc_meta_roundtrip(; timeout = 3.0) -> Union{Tuple{String,Int}, Nothing}

Ship `/ressac/sc-meta` to SC, listen for
`/ressac/sc-meta-reply <version> <count>` on the OSC dispatch loop.
Returns `(version, ugen_count)` on success or `nothing` if the live
scheduler isn't running, or if SC doesn't reply within `timeout`
seconds.

The listener is installed with `Ressac.osc_reply_handler!` (a
process-wide table consumed by `io_scope.jl`'s listener loop) and
removed in the `finally`.
"""
function _sc_meta_roundtrip(; timeout::Real = 3.0)
    sched = Ressac._LIVE_SCHEDULER[]
    sched === nothing && return nothing
    ch = Channel{Tuple{String,Int}}(1)
    Ressac.osc_reply_handler!("/ressac/sc-meta-reply") do args
        length(args) >= 2 || return
        v = String(args[1])
        c = Int(args[2])
        try; put!(ch, (v, c)); catch; end
    end
    try
        Ressac.send_osc(sched.osc, "/ressac/sc-meta")
        _take_with_timeout(ch, timeout)
    finally
        Ressac.osc_reply_handler_remove!("/ressac/sc-meta-reply")
    end
end

"""
    _handle_sc_discover(plugin_dir, data, plugin_name;
                        sc_meta_override = nothing,
                        discovery_timeout = 30.0)

Section handler for the `[sc_discover]` block in
`plugins/sc-discoverer/plugin.toml`.

Flow:
  1. If no live session is up, log a warning and return (deferred to next boot).
  2. Roundtrip `/ressac/sc-meta` to learn SC's current state. The
     `sc_meta_override` kwarg lets tests inject a mocked value.
  3. If `_sc_cache_valid` reports the cache as fresh, log + return.
  4. Otherwise ship `discover.scd` via `/dirt/evalSC`, install an ack
     listener on `/ressac/sc-discovery-done`, and block until the ack
     arrives or `discovery_timeout` seconds elapse.
  5. After ack, write `cache_meta.toml` capturing the current SC version,
     UGen count, generation timestamp, and the SHA of discover.scd.
"""
function _handle_sc_discover(plugin_dir, data, plugin_name;
                             sc_meta_override::Union{Tuple{AbstractString,Integer},Nothing} = nothing,
                             discovery_timeout::Real = 120.0)
    sched = Ressac._LIVE_SCHEDULER[]
    if sched === nothing
        @warn "sc-autodiscover: no live session, discovery deferred"
        return nothing
    end
    # Ressac's UDP listener on 127.0.0.1:57121 starts lazily — first
    # :scope / :audio-in / etc. activation. At plugin-load time it's
    # not running yet, so any ack from SC would hit a closed port and
    # be dropped. Force it on now so our OSC roundtrip + discovery
    # ack can actually land.
    cache_dir = _sc_cache_dir()
    scd_path = joinpath(plugin_dir, "discover.scd")
    cached = isfile(joinpath(cache_dir, "cache_meta.toml"))
    if !Ressac._ensure_app_scope_listener!() && sc_meta_override === nothing
        # Sans port d'écoute, aucune réponse de SC n'arrivera : on ne va
        # pas attendre deux minutes pour rien. Le cache reste utilisé.
        @error "sc-autodiscover: " * Ressac._SCOPE_LISTENER_ERROR[] *
               (cached ? " — les docs UGen en cache servent telles quelles" : " — pas de docs UGen (pas de cache)")
        return nothing
    end
    t0 = time()
    sc_meta = sc_meta_override === nothing ?
              _sc_meta_roundtrip(timeout = 3.0) :
              sc_meta_override
    if _sc_cache_valid(cache_dir, scd_path; sc_meta = sc_meta)
        @info "sc-autodiscover: cache fresh, skipping discovery"
        return nothing
    end
    if sc_meta === nothing && cached
        # SC ne répond pas (pas encore prêt, ou pas lancé) : les docs en
        # cache valent mieux qu'une découverte à l'aveugle qui ne pourra
        # pas se conclure. :sc-rediscover la force plus tard.
        @warn "sc-autodiscover: SC n'a pas répondu en 3 s — docs UGen en cache gardées (:sc-rediscover pour forcer)"
        return nothing
    end
    @info "sc-autodiscover: cache invalid, running discovery (may take ~10s)"
    mkpath(joinpath(cache_dir, "docs"))
    script = read(scd_path, String)
    # Install ack listener BEFORE sending eval, to avoid a race.
    ack_ch = Channel{Int}(1)
    Ressac.osc_reply_handler!("/ressac/sc-discovery-done") do args
        count = isempty(args) ? -1 : Int(args[1])
        try; put!(ack_ch, count); catch; end
    end
    try
        Ressac.send_osc(sched.osc, "/dirt/evalSC", Any[script])
        result = _take_with_timeout(ack_ch, discovery_timeout)
        if result === nothing
            @error "sc-autodiscover: discovery timed out after $(discovery_timeout)s"
            return nothing
        end
        @info "sc-autodiscover: discovered $result UGens in $(round(time() - t0; digits = 1)) s"
        # Capture SC state for cache_meta. Prefer in this order:
        #   1. sc_meta_override (tests)
        #   2. the sc_meta we already obtained at the top (it's the
        #      same SC state, just measured a few seconds earlier)
        #   3. a fresh post-discovery roundtrip (last resort, can fail
        #      if SC is still settling after the heavy discovery work)
        # Without this fallback, the cache_meta isn't written when the
        # post-roundtrip times out, and every boot re-runs discovery.
        sc_meta_for_cache = if sc_meta_override !== nothing
            sc_meta_override
        elseif sc_meta !== nothing
            sc_meta
        else
            _sc_meta_roundtrip(timeout = 3.0)
        end
        if sc_meta_for_cache !== nothing
            _write_cache_meta(cache_dir, scd_path, sc_meta_for_cache)
            @info "sc-autodiscover: wrote cache_meta.toml"
        else
            @warn "sc-autodiscover: could not determine SC state — cache_meta not written, next boot will re-discover"
        end
    finally
        Ressac.osc_reply_handler_remove!("/ressac/sc-discovery-done")
    end
    return nothing
end

"""
    _write_cache_meta(cache_dir, scd_path, sc_meta)

Write `cache_meta.toml` capturing the SHA of `scd_path` plus the
SC version + UGen count from `sc_meta`. Called after a successful
discovery so subsequent boots can short-circuit.
"""
function _write_cache_meta(cache_dir::AbstractString, scd_path::AbstractString,
                           sc_meta::Tuple{AbstractString,Integer})
    sc_version, sc_ugen_count = sc_meta
    sha = _sc_script_sha256(scd_path)
    ts = Dates.format(Dates.now(Dates.UTC), "yyyy-mm-ddTHH:MM:SSZ")
    open(joinpath(cache_dir, "cache_meta.toml"), "w") do io
        println(io, "sc_version             = \"$sc_version\"")
        println(io, "ugen_count             = $sc_ugen_count")
        println(io, "generated_at           = \"$ts\"")
        println(io, "discover_script_sha256 = \"$sha\"")
    end
end

Ressac.register_section_handler!(:sc_discover, _handle_sc_discover)

# ── Commandes `:` du plugin ───────────────────────────────────────────
# Le cœur ne nomme pas ce plugin (règle R9) : il exécute les commandes que
# le plugin enregistre. `say(line)` écrit dans le journal de l'app.

const _PLUGIN_DIR = @__DIR__

"""
    _sc_rediscover(say)

Force re-discovery of SC UGen docs. Deletes `cache_meta.toml` so the
next `_handle_sc_discover` invocation treats the cache as invalid,
then calls the handler synchronously. The docs/*.md files stay in
place during the delete — if discovery fails halfway, the user
still has the old docs to fall back on.
"""
function _sc_rediscover(say)
    if Ressac.live_scheduler() === nothing
        say("[ERROR] :sc-rediscover demande une session SC active — lance d'abord le live")
        return
    end
    meta_path = joinpath(_sc_cache_dir(), "cache_meta.toml")
    if isfile(meta_path)
        rm(meta_path)
        say("[INFO] :sc-rediscover — cache vidé, redécouverte en cours")
    end
    try
        _handle_sc_discover(_PLUGIN_DIR, Dict{String,Any}(), "sc-discoverer")
        say("[INFO] :sc-rediscover — terminé. Relance le live pour recharger les docs.")
    catch err
        say("[ERROR] :sc-rediscover a échoué : $(sprint(showerror, err))")
    end
end

"""
    _sc_cache_info(say)

Print the contents of `cache_meta.toml` + cache dir path to the log.
Useful for debugging stale caches or verifying SC version matches.
"""
function _sc_cache_info(say)
    cache_dir = _sc_cache_dir()
    say("[INFO] :sc-cache-info — répertoire du cache : $cache_dir")
    meta_path = joinpath(cache_dir, "cache_meta.toml")
    if !isfile(meta_path)
        say("[INFO] :sc-cache-info — pas encore de cache_meta.toml (jamais découvert)")
        return
    end
    for line in eachline(meta_path)
        say("[INFO]   $line")
    end
    docs_dir = joinpath(cache_dir, "docs")
    if isdir(docs_dir)
        n = count(f -> endswith(f, ".md"), readdir(docs_dir))
        say("[INFO] :sc-cache-info — $n fichiers MD en cache")
    end
end

Ressac.register_plugin_command!("sc-rediscover", _sc_rediscover;
    doc = "redemander à SuperCollider la liste de ses UGens")
Ressac.register_plugin_command!("sc-cache-info", _sc_cache_info;
    doc = "ce que Ressac sait des UGens de SuperCollider")

end # module ScDiscoverer
