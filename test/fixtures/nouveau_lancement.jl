# Un lancement de Ressac qui trouve des compteurs sur le disque, joue une
# ligne et accepte une complétion, puis montre les deux fichiers. Lancé dans
# son propre processus par test_usage.jl.
include(joinpath(@__DIR__, "..", "helpers.jl"))      # bac à sable, plugins du dépôt

cfg = mkpath(ENV["RESSAC_CONFIG_DIR"])
write(joinpath(cfg, "played.toml"), "[counts]\ngain = 40\nlpf = 12\n")
write(joinpath(cfg, "usage.toml"), "[counts]\n\"combinator:gain\" = 40\n\"combinator:lpf\" = 12\n")

_with_live_app() do app, _
    _set_buffer!(app, "@d1 p\"bd\" |> gain(0.5)")
    _key!(app, 'E')
    _key!(app, 'o')
    _type!(app, "x |> ga")
    _key!(app, :tab)                                 # « gain », la suggestion
end

foreach(f -> println("## ", read(joinpath(cfg, f), String)), ("played.toml", "usage.toml"))
