# src/plugin_session.jl
# Le module où s'évalue le code du joueur (règle R10 de
# docs/architecture.md ; décision
# docs/journal/20261218_plugins_bac_a_sable_decision.md, point 4 ; étape A9).
#
# Blocs `@dN`, prélude, cascade, variations, aperçus, `:eval` : tout ce que
# le joueur écrit s'évalue dans `Ressac.Session`, plus dans `Main`. Le
# module voit Ressac et le DSL de synthèse (`using`), et le loader y lie les
# noms que montrent les plugins (`_expose_plugin!`). Les noms du joueur ne
# touchent ni `Main` (celui de la REPL, des tests, des autres paquets) ni
# Ressac.
#
# Rangé dans la couche plugin (layers.toml) : le loader y lie les noms des
# plugins, et la couche plugin est sous live et ui, qui y évaluent.
#
# Un seul module pour le processus, pas un neuf par session : un
# `restart_live!` garde les variables du joueur, comme avant A9.
# Rien ne s'y évalue pendant la précompilation : l'image de Ressac le livre
# vide (test 5c de test/test_frontieres.jl).

module Session
using ...Ressac            # Session est dans Plugins, lui-même dans Ressac
using ...Ressac.SynthDSL
end

"""
    player_module() -> Module

Le module où s'évalue le code du joueur (`Ressac.Session`).
"""
player_module() = Session
