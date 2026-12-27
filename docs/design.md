# Design and roadmap

- **Cell memory, not a framebuffer.** 80x25 cells. Each holds the current glyph (8 bits, bit 7 =
  reverse), the previous glyph (8) and an age (4): 10 block RAMs, plus 2 for a 128-glyph ROM.
- **Raster.** One raster, driven by a table per timing ID (`raster_of` in `monogreen.vhd`):

  | Format | Pixels per dot | Lines per dot | Picture | Side, top border |
  | --- | --- | --- | --- | --- |
  | 1080p, 1080i | 3 | 5 | 1920x1000 | 0, 40 |
  | 720p | 2 | 3 | 1280x600 | 0, 60 |
  | 480p, 480i | 1 | 2 | 640x400 | 40, 40 |
  | 576p, 576i | 1 | 2 | 640x400 | 40, 88 |

  At 480i and 576i a dot is one line of each field, so it has no scanline gap. 1080i dots straddle the
  fields, so its raster takes the field from where vsync falls in the line; the core ties `field_n` high.
- **Fetch.** One cell every 8 clocks at the narrowest dot: cell memory, then the current and previous glyph
  rows. Wider dots start the fetch earlier, which keeps the latency at 32 clocks in every format.
  `C_PROCESSING_DELAY_CLKS` and the TOML must agree.
- **Vsync** polarity follows the source, so only its edges are used.
- **Phosphor.** A pixel lit only in the previous glyph shows at `C_DECAY(age)`: fast drop, long tail. One
  ghost per cell; a second change drops the older one.
- **Engine.** 13 clocks per cell, once per vertical period, run below the picture so characters never tear.
  Steps are counted in vertical periods, so 60 Hz formats run faster than 24 to 30 Hz ones.
- **Neighbours.** Cells are written top left to bottom right, so the cells above and left have already changed when
  a cell is updated. An automaton must see all four as they were, so the engine keeps the old left cell and row above.
- **State.** An automaton's whole state is in the character codes: a phase for Spirals, Forest and Lattice, and a mirror
  and four walkers for Maze. Each can therefore start from whatever another piece left on screen.
- **Input luma.** One low-passed 4-bit sample per cell, in two more block RAMs. Mirror maps it to glyphs by
  brightness; S10 lets a cell step only where it is in the upper half.
- **Working memory.** One block RAM: the automata keep the row above as it was before the pass, Plasma its
  column and row buffers, and Swell a time offset for each column.
- **No multipliers.** 32 brightness levels index a YUV table. `.u` carries Cr and `.v` Cb
  ([hardware.md](hardware.md#chroma-order)).
- **Glyphs** are original geometry from `monogreen.py`. Do not import the Commodore character ROM.

## Strikes

The central idea is that a strike edits what the piece works from, so the order of events shapes the picture.
What it does depends on the piece:

| Piece | A strike |
| --- | --- |
| Swell | moves the surface up to 63 steps in time, by a smooth amount across the columns; it settles back within 126 steps |
| Spirals | moves its patches half a cycle on, which tears the waves |
| Forest | sets its patches alight |
| Plasma | bends the column buffer, which slides out over the next screen width |
| Maze | flips its mirrors, so later walkers go another way |
| Lattice | swaps live and dead cells |
| Plume | nothing: the reversed characters travel with the picture |
| Mirror | nothing: the cells are redrawn from the input |

A strike falls in ragged patches: where three slanting waves with random phases, and a little noise, add up high. Outside the automata, it also reverses their characters.

## Roadmap

Candidate pieces, with prototypes and credits, are in [effects.md](effects.md).

1. syncsummoner: P1 and S7 suit frame-locked CC writes; P2, P4 and P12 suit audio envelopes. Its judging may
   assume output follows the source clip. Run `syncsummoner screen` on renders: strikes jump in brightness.
2. Submit to [videomancer-community-programs](https://github.com/lzxindustries/videomancer-community-programs)
   under its CONTRIBUTING.md: every variant, hardware test over full control ranges, README, media. Credit
   Robert Henke as inspiration without implying involvement, and disclose AI help.

Ask the owner before opening that pull request, publishing a release, changing firmware, or removing or
overwriting programs on a device.
