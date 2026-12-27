# Monogreen

An 80x25 green character screen for the [LZX Videomancer](https://lzxindustries.net/products/videomancer):
a visual instrument with memory, phosphor glow, eight pieces, and strikes that edit the picture. Inspired
by the look of Robert Henke's [CBM 8032 AV](https://roberthenke.com/concerts/cbm8032av.html); he is not
involved.

![Spirals evolving, and torn by two strikes](docs/img/auto/spirals.png)

*Spirals, captured from a real unit. Each strike tears the waves, and they grow back differently.*

The aim is to submit it to the
[community programs](https://github.com/lzxindustries/videomancer-community-programs). It can be tried and
developed from this repository either way. **The picture flickers and strikes flash.**

## Try it

You need a Videomancer with a valid video input, for sync and for the parts that follow the picture, and
[LZX Connect](https://lzxindustries.net/connect).

1. Turn on **Developer Mode** in the Videomancer's SYSTEM menu. Without it the unit refuses this build,
   which is not signed by LZX.
2. Download [`prebuilt/monogreen.vmprog`](prebuilt/monogreen.vmprog).
3. In LZX Connect use **Choose a program file to try**. Nothing is saved to the card; the program is gone
   when you load another or restart.
4. Turn Developer Mode off again when you are done.

| Control | Function |
| --- | --- |
| P1 | Piece, see below |
| P2 | Step rate |
| P3 | Shape: 4 variants per piece |
| P4 | Density: share of cells that change per step; ink in Listing, thinning in Plume |
| P5 | Phosphor length |
| P6 | Scanline depth (not at 480i or 576i) |
| S7 | Strike, on either edge: flips blocks, and in Rings to Swell changes what they do next |
| S8 | Strike every 16 steps |
| S9 | Hold |
| S10 | Input gate: cells change only where the input is bright |
| S11 | Clear |
| P12 | Level, fades to black |

| Piece | |
| --- | --- |
| Rings | Bars moving out from the centre |
| Spirals | Waves that chase each other and curl into spirals |
| Plasma | Folding bands of shading that keep changing pattern |
| Circuit | Lines that reroute themselves and always join up |
| Swell | A wave surface with thinner textures below |
| Plume | Characters rising and spreading from a vent |
| Listing | A scrolling printout |
| Mirror | The input picture, drawn in characters |

Tested on hardware over HDMI in and out; see [docs/hardware.md](docs/hardware.md) for each format. Reports from analog, dual
and standalone routing are especially useful: please
[open an issue](https://github.com/anarkiwi/monogreen/issues) with your firmware version, routing, video
format and a photo or capture.

## Automation

Every control can be moved by the Videomancer's own modulators, or over USB or MIDI. These animations are
captures of a real unit's HDMI output. The traces are the values the unit reported while it was recorded.

**The unit's Free LFO** on Density and Level, with nothing sent from the computer:

![Density and Level driven by the unit's LFO](docs/img/auto/lfo.png)

**Piece**, stepped over USB. Each piece starts from what the last one left on screen:

![All eight pieces in turn](docs/img/auto/pieces.png)

**Rate and Phosphor**, ramped over USB:

![Rate and Phosphor ramps](docs/img/auto/knobs.png)

**Strike, Hold and Clear**. A strike flips blocks, and reroutes their lines, even while the piece is held:

![Strike, Hold and Clear on Circuit](docs/img/auto/strikes.png)

**Input picture**, a soft white disc. Mirror draws it in each shape, then the input gate confines Rings to it:

![Mirror and the input gate](docs/img/auto/input.png)

[docs/hardware.md](docs/hardware.md#automation) says how to record them again.

## Develop it

Everything runs in one image, which holds the FPGA tools and the Videomancer SDK:

```sh
docker build -t monogreen .
alias mg='docker run --rm --user "$(id -u):$(id -g)" -v "$PWD:/work" monogreen'
mg sim/test.sh                                # simulate every format and check the pictures
mg python3 sim/still.py 1 60 spirals.ppm 720p # save one simulated picture
mg tools/build.sh                             # build all variants into prebuilt/monogreen.vmprog
```

| Path | Contents |
| --- | --- |
| `programs/anarkiwi/monogreen/` | VHDL, TOML and glyph generator, in the community repository's layout |
| `sim/` | Verilator raster driver and tests |
| `tools/` | Build, and hardware capture for a [syncsummoner](https://github.com/anarkiwi/syncsummoner) rig |
| `docs/design.md` | How it works, and the roadmap |
| `docs/hardware.md` | What was measured on a real unit |

After editing `monogreen.py`, run it to regenerate `monogreen_rom_pkg.vhd`.

## License

GPL-3.0-only. Developed with the help of AI tools. The ideas behind the pieces are credited in
[docs/effects.md](docs/effects.md).
