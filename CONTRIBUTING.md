# Contributing

Thanks for considering a contribution! This file is short — the
[architecture wiki page](docs/wiki/10-architecture.md) is where the
real "how it works" lives.

## Quick start

```bash
git clone https://github.com/<you>/ressac && cd ressac
# Pick the install script for your OS, e.g.:
bash install/install-debian.sh
just test                  # the whole suite, ~2 min
just live                  # start the TUI (needs `just audio` running)
```

## Filing an issue

A useful bug report has:

1. The exact command you ran (`:tap`, `Space E …`, etc.)
2. What you expected vs what happened
3. The relevant log line — `:copylogs` puts the whole buffer on your
   clipboard. Paste from there.
4. Your Julia version + OS

If audio doesn't play, walk through
[docs/wiki/12-troubleshooting.md](docs/wiki/12-troubleshooting.md) first.

## Proposing a change

Open an issue describing the user-facing change before writing code,
unless the change is small enough that the diff IS the explanation.
For larger features, a short design discussion in the issue saves
both sides time.

## Architecture rules

The rules the code must follow live in
[`docs/architecture.md`](docs/architecture.md) (in French): seven layers
(`base` → `core` → `io` → `synth` → `plugin` → `live` → `ui`), owned state
instead of module-level globals, one input mode at a time, plugins reached
through registries, user code kept out of `Main`. Each rule is checked by
`test/test_architecture.jl` against a frozen baseline
(`test/architecture/baseline.toml`):

- a **new** entry fails (a new upward dependency, global, `@async`,
  `RessacApp` field, `Core.eval(Main, …)`…): fix it, or, if the rule
  should change, record a decision in
  `docs/journal/AAAAMMJJ_sujet_decision.md`, update the rule in
  `docs/architecture.md`, then regenerate the baseline;
- an entry that **disappeared** also fails: lower the baseline in the
  same commit with
  `RESSAC_FITNESS_UPDATE=1 julia --project=. test/test_architecture.jl`,
  and read the `baseline.toml` diff before committing.

The plan that brings the code to these rules is
`docs/journal/20261218_plan_architecture.md`.

## Code style

Files are grouped by **layer** (the prefix usually says which one; a few
files don't match their prefix, and `test/architecture/layers.toml` is
the reference), then by **local responsibility**. The
top-level rules:

- **One concern per file** — `modal_*.jl` per modal, `editor_pattern.jl`
  for the playhead + pattern ops, `app_tap_piano.jl` for tap+piano,
  `editor_autocomplete.jl` for completion, etc. When a file passes ~500 LOC,
  ask whether it has two concerns hiding inside.
- **No unnecessary abstractions** — three similar lines is better than
  a premature helper. Add structure when the same shape appears in
  three or more places.
- **Docstrings on every public function** — `_helper` underscored
  names ARE public to other parts of the codebase, so they get
  docstrings too. One paragraph max, explaining the *why*; the *what*
  is the function signature.
- **No comments narrating the obvious** — `# Sort the list` above a
  `sort!` call adds nothing. Comments earn their keep by explaining
  *why* a non-obvious choice was made.

## Testing

```bash
just test
```

runs the full suite. Every `test/test_*.jl` also runs on its own
(`julia --project=. test/test_scheduler.jl`): they all start with
`include("helpers.jl")`, which sandboxes the disk, stubs the network and
provides the shared helpers. When you add a function:

- A unit test that covers the happy path
- One that covers an edge case (empty input, malformed input, etc.)
- For algorithmic functions (anything that "decides" something —
  `_detect_tap_period` is the canonical example), pin down the
  expected behaviour with a regression test. The constants tuned over
  several iterations of user feedback live there too.

The `test/test_tap_detection.jl` file is the best template — short
testset blocks per behaviour, each tagged with the reason it exists.

## Commit messages

Conventional-commits style:

```
feat(area): short summary

Longer paragraph explaining the why. Reference the audit item,
issue number, or user feedback that triggered this change.

Co-Authored-By: ...
```

`area` is loose but useful: `feat(patterns)`, `fix(scheduler)`,
`refactor`, `docs(wiki)`, `perf(render)`, `test(tap)`, etc. The
git history reads as a narrative this way — much easier to scan
than `update stuff`.

## Adding a new feature

The mental flow that works in this codebase:

1. **Sketch the user-facing surface first.** What does the user type?
   What do they see in response? Write it down in the issue, then
   code to that.
2. **Find the right file** — and its layer: a lower layer never calls a
   higher one (`docs/architecture.md`, R1). New modal → `modal_<name>.jl`. New
   pattern op → `editor_pattern.jl`. New control → `core_controls.jl`. New
   combinator → `core_combinators.jl` (or `core_tidal.jl` for the Tidal
   vocabulary). New DSL UGen → `synth_dsl.jl`. New snippet or starter → a
   `.toml` + `.jl` pair under `plugins/core/snippets/`. Every exported
   name needs a fiche in `plugins/core/docs/` (a test checks it).
3. **Register dispatch if needed** — ex-commands in `app_commands.jl`
   (`_register_*!`), leader snippets in `editor_snippets.jl`, keys in
   `app_keymap.jl` or the pane's own `bind!` calls.
4. **Update the wiki** — at minimum the `02-patterns` or `06-modes`
   page if it's user-visible.
5. **Add a test.**
6. **`just test`** until green.

## Larger refactors

Look at the recent commits in `git log --oneline -20` — most of the
`refactor:` ones extract a cohesive block from a file that had grown too
large into its own file. The pattern that worked:

1. Identify a contiguous block of related functions.
2. Move them verbatim to `src/<area>.jl` (no rewrites).
3. Replace the block with `include("<area>.jl")` at the original
   location so load order stays identical.
4. Run `just test`. If green, commit. If not, the include is in the
   wrong place — Julia load order is the only thing that can break.
5. If the move removed an architecture violation, `test_architecture.jl`
   tells you: lower the baseline in the same commit.

This pattern keeps the diff small per commit (1 file extracted at a
time) and the risk near zero.

## Where things live

The file map is [`docs/wiki/10-architecture.md`](docs/wiki/10-architecture.md)
(« Qui possède quoi »), grouped by layer. A test (FF-CARTE) checks that it
names every file in `src/`, so it stays the one map to trust. In short:

```
src/Ressac.jl             include order, exports, precompile workload, __init__
src/core_*.jl             the pure pattern domain
src/io_*.jl               OSC, the real-time scheduler, the OSC listener
src/synth_*.jl, sc_*.jl, genome*.jl, ga_*.jl   synthesis and the GA explorer
src/plugin_*.jl           plugins and the registries they fill
src/live_*.jl             the live session (start_live!, @dN)
src/app_*.jl, pane_*.jl, modal_*.jl, editor_*.jl, workspace_*.jl   the TUI
scripts/                  live.jl, build_sysimage.jl, superdirt-startup.scd
test/                     one test_<area>.jl per area + helpers.jl;
                          test/architecture/ holds the fitness functions
```

## License

By contributing you agree your work is released under the MIT License
(see [LICENSE](LICENSE)).
