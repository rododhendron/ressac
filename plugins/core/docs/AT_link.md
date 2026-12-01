+++
examples = ["@link :open rezzbass.depth softpad.cutoff", "@link :open 0:0.01:1 rezzbass.depth => (x -> 500 + 3500x) softpad.air => (x -> 1 - x)", "@link :chord [110 165 220; 220 330 440] bass.freq pad.freq"]
name = "@link"
short = "One slider that drives several drone arguments at once: `@link :name [range] sound.arg [=> f] …`."
tags = ["drone"]
+++

# @link

One slider that drives several drone arguments at once.

`@link :name [range] sound.arg [=> f] …` is a line of the text. Evaluate it (`e`) and a slider named `name` opens under the line. Moving it (`gm`, then `h` / `l`, or a MIDI knob bound with `@cc`) sets every listed argument on the drones that are held.

- **The range** is what the slider walks through. `0:0.01:1` (the default) has 101 positions and its step is the finest move. A vector (`[110, 165, 220]`) has one position per value.
- **`sound.arg`** receives the slider's value as it is. **`sound.arg => f`** receives `f(value)`: `x -> 500 + 3500x` maps 0–1 onto 500–4000, `x -> 1 - x` runs backwards.
- **A 2-D array** gives the values directly: one row per argument, one column per position. Its first dimension must match the number of arguments.

Nothing is sent until the slider first moves. A drone started later takes the link's current value. Re-evaluating the line keeps the position when the number of positions is unchanged. The link goes away when its line leaves the text.

In MODUL mode `[` and `]` change how many positions one step covers (1, 2, 5, 10, 25), `=` jumps to the nearest value, `0` goes back to the first position.
