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
- **Neighbours.** Cells are written top left to bottom right, so a piece reads cells above and left as already
  updated, and cells right and below as they were. Circuit relies on this: each cell takes the lines arriving
  from above and left, so lines always join.
- **Input luma.** One low-passed 4-bit sample per cell, in two more block RAMs. Mirror maps it to glyphs by
  brightness; S10 lets a cell step only where it is in the upper half.
- **Working memory.** One block RAM: Spirals keeps the row above as it was before the pass, Plasma its column
  and row buffers, and Rings and Swell a time offset for each 8x8 block.
- **No multipliers.** 32 brightness levels index a YUV table. `.u` carries Cr and `.v` Cb
  ([hardware.md](hardware.md#chroma-order)).
- **Glyphs** are original geometry from `monogreen.py`. Do not import the Commodore character ROM.

## Strikes

The central idea is that a strike edits what the piece works from, so the order of events shapes the picture.
Every strike reverses a random set of blocks. What happens after that depends on the piece:

| Piece | A strike also |
| --- | --- |
| Rings, Swell | moves its blocks 40 steps in time; they fall back into line one step at a time, over 80 steps |
| Spirals | moves its blocks half a cycle on, which tears the waves |
| Plasma | bends the column buffer, which slides out over the next screen width |
| Circuit | opens or closes the east and south ends of its cells, so the lines beyond reroute |
| Plume, Listing | nothing: the reversed characters travel with the picture |
| Mirror | nothing: the cells are redrawn from the input |

Rings repeats every 16 steps, so a struck block passes through alignment twice on its way back.

## Roadmap

Candidate pieces, with prototypes and credits, are in [effects.md](effects.md).

1. syncsummoner: P1 and S7 suit frame-locked CC writes; P2, P4 and P12 suit audio envelopes. Its judging may
   assume output follows the source clip. Run `syncsummoner screen` on renders: strikes jump in brightness.
2. Submit to [videomancer-community-programs](https://github.com/lzxindustries/videomancer-community-programs)
   under its CONTRIBUTING.md: every variant, hardware test over full control ranges, README, media. Credit
   Robert Henke as inspiration without implying involvement, and disclose AI help.

Ask the owner before opening that pull request, publishing a release, changing firmware, or removing or
overwriting programs on a device.
