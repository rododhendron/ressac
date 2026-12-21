# A10 : Aqua.jl et ExplicitImports.jl (plan : docs/journal/20261218_plan_architecture.md).
#
# Aqua tourne en entier, aucune vérification désactivée. `undocumented_names`
# est éteinte par défaut dans Aqua ; test_doc_coverage.jl tient ce rôle.
#
# ExplicitImports : quatre propriétés tiennent et se testent telles quelles.
# Deux ne tiennent pas encore et sont des cliquets (échouent sur un ajout
# comme sur un retrait, comme les fitness functions) :
#   * les imports implicites de la racine (les `using Tachikoma`, `using
#     Dates`… des fichiers d'UI) ; les sous-modules n'en ont plus ;
#   * les accès qualifiés à des noms non publics (surtout Tachikoma, dont
#     tk_patches.jl remplace des fonctions, et quelques internes de Base).
# Non vérifié : les imports « périmés » (stale). Les listes `import .X: …`
# de Ressac.jl reprennent tous les noms d'une couche pour garder
# `Ressac.nom` : la plupart sont « inutilisés » par construction.
# `Ressac.Plugins` est inanalysable (son `include` dynamique, celui des
# modules de plugin) : ExplicitImports le saute en le signalant.
import Aqua
import ExplicitImports as EI

const _IMPLICITES_GELES = Set([
        "Ressac.@compile_workload",
        "Ressac.CodeEditor",
        "Ressac.Dates",
        "Ressac.HTTP",
        "Ressac.KeyEvent",
        "Ressac.MersenneTwister",
        "Ressac.PrecompileTools",
        "Ressac.Random",
        "Ressac.TOML",
        "Ressac.Tachikoma",
        "Ressac.Token",
        "Ressac.TokenKind",
        "Ressac.done",
        "Ressac.inner",
        "Ressac.key",
        "Ressac.key_press",
        "Ressac.text",
        "Ressac.tokenize_line",
        "Ressac.tstyle",
    ])

const _NON_PUBLICS_GELES = Set([
        "Ressac.Live: Core.eval",
        "Ressac.Plugins: Base.include",
        "Ressac.Plugins: Core.eval",
        "Ressac.Synth.SynthDSL: Base.Meta.parseall",
        "Ressac.Synth.SynthDSL: Base.broadcastable",
        "Ressac.Synth: Base.SIGKILL",
        "Ressac.Synth: Core.eval",
        "Ressac.Transport: Base.StatusClosed",
        "Ressac.Transport: Base.StatusClosing",
        "Ressac.Transport: Base.setindex",
        "Ressac: Base.IOError",
        "Ressac: Base.Meta.ParseError",
        "Ressac: Base.kwarg_decl",
        "Ressac: Base.method_argnames",
        "Ressac: Base.unwrap_unionall",
        "Ressac: Core.eval",
        "Ressac: HTTP.get",
        "Ressac: Tachikoma.AbstractColor",
        "Ressac: Tachikoma.CELL_PX",
        "Ressac: Tachikoma.Cell",
        "Ressac: Tachikoma.KITTY_FUNCTIONAL_KEYS",
        "Ressac: Tachikoma.NoColor",
        "Ressac: Tachikoma._SHIFT_SYMBOL_MAP",
        "Ressac: Tachikoma._mark_dirty!",
        "Ressac: Tachikoma._max_offset",
        "Ressac: Tachikoma._push_undo!",
        "Ressac: Tachikoma._update_search_matches!",
        "Ressac: Tachikoma.buf_index",
        "Ressac: Tachikoma.encode_kitty_rgba",
        "Ressac: Tachikoma.pre_render!",
        "Ressac: Tachikoma.should_quit",
        "Ressac: Tachikoma.update!",
        "Ressac: Tachikoma.view",
    ])

function _cliquet_qualite(nom, mesure, gele)
    nouveaux, disparus = setdiff(mesure, gele), setdiff(gele, mesure)
    isempty(nouveaux) || @error "$nom : nouvelles entrées" nouveaux
    isempty(disparus) || @error "$nom : entrées disparues, les retirer de la liste gelée" disparus
    @test isempty(nouveaux) && isempty(disparus)
end

@testset "qualité — Aqua et ExplicitImports (A10)" begin
    @testset "Aqua" begin
        Aqua.test_all(Ressac)
    end
    @testset "ExplicitImports — ce qui tient" begin
        @test (EI.check_all_explicit_imports_via_owners(Ressac); true)
        @test (EI.check_all_qualified_accesses_via_owners(Ressac); true)
        @test (EI.check_no_self_qualified_accesses(Ressac); true)
        @test (EI.check_all_explicit_imports_are_public(Ressac); true)
    end
    @testset "ExplicitImports — imports implicites (cliquet)" begin
        mesure = Set{String}()
        for (m, rs) in EI.explicit_imports(Ressac)
            rs === nothing && continue
            foreach(r -> push!(mesure, "$m.$(r.name)"), rs)
        end
        _cliquet_qualite("imports implicites", mesure, _IMPLICITES_GELES)
    end
    @testset "ExplicitImports — accès non publics (cliquet)" begin
        mesure = Set{String}()
        for (m, rs) in EI.improper_qualified_accesses(Ressac)
            rs === nothing && continue
            for r in rs
                r.public_access || push!(mesure, "$m: $(r.accessing_from).$(r.name)")
            end
        end
        _cliquet_qualite("accès non publics", mesure, _NON_PUBLICS_GELES)
    end
end
