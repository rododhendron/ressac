# src/workspace_keymap.jl
# C-w pane mode. Pane mode is persistent: it stays active until the user
# explicitly exits with Esc / Enter / Ctrl-W. Splits, navigation, close all
# preserve the mode so a quick run of ops doesn't need a Ctrl-W between
# each. Since A5 it is `m.mode = PaneMode()` (app_input_mode.jl), no
# longer a global shared by every app.

# Les touches du mode pane (s, v, h/j/k/l, c, z, < > - + = r, et les sorties)
# sont au registre : scope `:pane_mode`, préfixe « Ctrl-w » — app_keymap.jl.
