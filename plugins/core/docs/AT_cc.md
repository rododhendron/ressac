+++
examples = ["@cc 21 rezzbass.depth", "@cc 21 rezzbass.depth pot 200:4000", "@cc 22 softpad.cutoff enc", "@cc 7 open"]
name = "@cc"
short = "Binds a MIDI knob to a drone argument or a link, for this piece: `@cc number target [pot|enc] [low:high]`."
tags = ["drone"]
+++

# @cc

Binds a MIDI knob (control change) to a drone argument or a link, for this piece.

`@cc number target [pot|enc] [low:high]` is a line of the text; evaluate it with `e`.

- **target**: `sound.arg`, or the name of a `@link`.
- **`pot`** (default): a potentiometer with end stops. Its travel 0–127 sweeps the range, logarithmically for a frequency. Without a range: one octave either side of the default for a frequency, zero to twice the default otherwise. On a link it sweeps the positions.
- **`enc`**: an endless encoder sending relative values (1–63 up, 65–127 down). One click is one step, at the step size chosen for that slider (`[` / `]` in MODUL mode). A range, if given, bounds it.

Several knobs may drive the same argument (a coarse one and a fine one), and one knob bound to a link drives several drones.

Bindings that follow your hardware live in `midi.toml`, in the configuration folder: in MODUL mode (`gm`) press `b` on a slider and move the knob. A `@cc` line in the text takes over that controller number while the line is there.
