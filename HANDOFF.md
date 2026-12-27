# Monogrid handoff

A character-screen visual instrument for the LZX Videomancer, inspired by the
look of Robert Henke's *CBM 8032 AV* (https://roberthenke.com/concerts/cbm8032av.html,
technical notes at https://roberthenke.com/technology/inside8032av.html).
Goal: a public submission to `lzxindustries/videomancer-community-programs`.

## State on 2026-12-27

**Runs on hardware at 1080p30 HDMI** ([docs/hardware.md](docs/hardware.md)). Built with videomancer-sdk
(checkout of 2026-12-19). Internal name was `petgrid`.

| Variant | Fmax MHz | Needed | Logic cells / 7680 | Block RAM / 32 |
|---|---|---|---|---|
| HD Analog | 115.86 | 74.25 | 1927 | 12 |
| SD Analog | 121.01 | 27 | 2052 | 13 |
| HD HDMI | 120.80 | 74.25 | 1918 | 12 |
| SD HDMI | 112.04 | 27 | 1945 | 15 |
| HD Dual | 95.20 | 74.25 | 2007 | 13 |
| SD Dual | 108.34 | 27 | 2122 | 16 |
| HD Standalone | 102.26 | 74.25 | 2017 | 12 |
| SD Standalone | 105.98 | 27 | 2151 | 15 |

These are the SDK script's figures. It takes the last Fmax line in nextpnr's log.
Before chroma was made switchable, nextpnr printed two Fmax lines per HD HDMI run;
the lowest of either line over three seeds was 92.03 MHz.
**A clean build does not mean a correct picture:** the raster is hard-coded for 1080p. 720p and SD
build but will draw wrongly. HD Standalone took 314 s, most likely a slow
placement seed; consider `[firmware] seed`.

## Files

- `programs/anarkiwi/monogrid/` VHDL, TOML and the glyph ROM generator, in the community repo's layout
- `prebuilt/monogrid.vmprog` unsigned build of exactly that source
- `sim/` Verilator harness: `SDK=... sim/build.sh`, then `sim/still.py 1 30 out.ppm`
- `media/monogrid_simulated_1080p30.mp4` four pieces, 3 s each, simulated. Contains flicker

## Design

- **Cell memory, not a framebuffer.** 80x25 cells. Each holds the current
  glyph (8 bits, bit 7 = reverse), the previous glyph (8) and an age (4):
  10 block RAMs, plus 2 for a 128-glyph ROM.
- **Dots.** 3x5 HD pixels per dot, 1920x1000 with 40-line borders. Lines 4 and 5
  of each dot row are the scanline gap.
- **Phosphor.** A pixel lit only in the previous glyph shows at `C_DECAY(age)`:
  fast drop, long tail. One ghost per cell; a second change drops the older one.
- **Engine.** 13 clocks per cell for 2000 cells, run below the picture, so
  characters never tear. 26,000 clocks, about 12 of 1080p's lines.
- **No multipliers.** 32 brightness levels index a YUV table.
- **Latency** 32 clocks. `C_PROCESSING_DELAY_CLKS` and the TOML must agree.
- **Glyphs** are original geometry from `monogrid.py`. Do not import the
  Commodore character ROM.

| Control | Function |
|---|---|
| P1 | Piece: Rings, Weave, Drift, Automaton |
| P2 | Step rate, every 1 to 16 frames |
| P3 | Shape, 4 variants per piece |
| P4 | Density: share of cells updated per step (Rings and Weave only) |
| P5 | Phosphor length |
| P6 | Scanline depth |
| S7 | Strike on either edge: inverts blocks, reseeds the automaton |
| S8 | Strike every 16 steps |
| S9 | Hold |
| S10 | Unused |
| S11 | Clear |
| P12 | Level, fades to black |

The central idea: strikes edit what is already on screen and the piece then
works over the edit, so the order of events shapes the picture.

## Do next, in order

1. **Done. Hardware smoke test at 1080p30 HDMI.** The program needs a valid input
   for sync. It should fill the frame with 40-line black borders. Check all
   four pieces, S7, S11, and P12 to black.
2. **Done: `C_SWAP_UV = true` is right. Settle chroma order.** Expected colour is about RGB(48, 250, 100) on lit
   lines. `C_SWAP_UV = true` drives `.u` with Cr. The sources disagree:
   czartroniks' Invaders and Matrix Rain call the swap hardware-confirmed;
   danyel's `ca_common.vhd` says SDK colorbars use u = Cb; syncsummoner's
   `docs/hardware.md` found Colorbars comes back exchanged and Passthru does not.
   If the capture is yellow-green, flip the constant. Rule out the capture
   path first, using Passthru on a known clip.
3. **Raster by timing ID** (`registers_in(8)(3 downto 0)`): 720p at 2x3 dots
   (1280x600), then SD and interlaced. SD is 720 pixels wide, so 640 dots at 1x
   need side borders. The engine must fit each format's spare lines.
4. **Replace or rework Automaton.** It overlaps danyel/Elementary and Cascade.
   Make it clearly character-based, or drop it.
5. **Grow to 6 to 8 pieces.** Optional: seed cells from input luma.
   Give S10 a job or remove it.
6. **syncsummoner.** P1 and S7 suit frame-locked CC writes; P2, P4 and P12 suit
   audio envelopes on the audio/CV inputs. The judging code may assume output
   follows the source clip; this program ignores its input. Check before
   trusting verdicts. Run `syncsummoner screen` on renders: strikes jump in brightness.
7. **Submission.** Follow the community CONTRIBUTING.md: every variant, hardware
   test over full control ranges, GPL-3.0 headers, comments, README, media.
   Credit Henke as inspiration without implying involvement, and disclose AI help.
   No equivalent was found among the 171 community programs on 2026-12-27; LZX's own
   Git server and the full official library were not checked. Look at the
   official Phosphor program.

## Loading a build

- Build: put the program folder where `VIDEOMANCER_PROGRAMS_DIR` points, then
  `VIDEOMANCER_ALLOW_UNSIGNED=1 bash ./build_programs.sh monogrid`. Use bash, not sh.
- LZX Connect's "Load VMPROG File" sideloads unsigned builds without touching the card.
- pyvmancer has `put_file(path, data)` on its shell for copying to the SD card;
  the card index is rebuilt at boot, so restart the unit. Whether an unsigned
  build loads from the card is untested.
- The SDK's TOML validator rejects `processing_delay_clks`, but the converter reads
  it and existing community programs (Teletext, for one) fail the same check.

## Ask the owner first

Opening a pull request, publishing a release, and changing firmware or
removing programs on the device.
