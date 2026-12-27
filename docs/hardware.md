# Hardware notes

Measured on firmware 1.0.4 at 1080p30, HDMI in and out (`hd_hdmi` variant).

## Loading a build

`tools/hwcheck.py` streams a `.vmprog` with the serial command `program stream`, which saves nothing to
the card. Protocol: <https://lzxindustries.net/instruments/videomancer/manual/serial-command-guide>.

- With Developer Mode off (settings key 5 = 0) the unit refuses an unsigned package with
  `738197527` (0x2C000017, crypto verification failed). LZX documents that only signed programs run
  unless Developer Mode is on.
- A stream, accepted or refused, does not change which library program the unit takes as loaded. Loading
  that one again is acknowledged but does nothing; load a different program first.

## Vsync polarity

In the HDMI variants the core passes the receiver's vsync to `vsync_n` unchanged, and it can be active high.
A program that tests its level stays in reset for the whole picture and draws black. Use its edges.
`sim/still.py PIECE FRAMES OUT.ppm vsync-high` simulates this.

## Label defaults on knobs

`initial_value_label` on a rotary sets the raw 10-bit value to the label's index, not to that label's
range, so any default but the first is lost. Phosphor and Scanlines are therefore numeric. Toggles are
not affected.

## Formats

`tools/format.sh TIMING MODE OUTDIR` holds a mode on the playout Pi and runs `tools/formats.json`.

| Timing | Variant loaded | Layout | Colour |
| --- | --- | --- | --- |
| 1080p30, 720p60, 1080i59.94 | `hd_hdmi` | as designed | right |
| 480p, 576p | `hd_hdmi` | as designed | not judged |
| NTSC, PAL | `sd_hdmi` | as designed | not judged |

SD colour cannot be judged on this rig: LZX's Colorbars comes back with the same wrong colours, its black
as (0, 172, 0) at 480p and (0, 221, 130) at NTSC. The capture card returns one interpolated field at a
time, so 1080i field order rests on CEA-861 and the simulation. Analog, dual and standalone routings are
untested.

## Automation

`tools/automate.py` records the unit while `tools/clips.json` plays, reading all twelve outputs back about 140
times a second. `tools/clip.py` draws the takes, and needs no hardware. With a rig, and the unit in Developer
Mode:

```sh
tools/testcard.py ribbon | ssh pi@videopi 'cat > /dev/fb0'
tools/rig /venv/bin/python tools/automate.py prebuilt/monogreen.vmprog tools/clips.json captures/auto
tools/rig /venv/bin/python tools/clip.py programs/anarkiwi/monogreen/monogreen.toml docs/img/auto captures/auto/*.mkv
```

- With the unit's LFO on Level, captured brightness follows the reported output with a correlation of 0.999, 40 ms
  behind. The traces are not shifted to hide that delay; one animation frame is 100 ms.
- The animations show 10 of the 60 captures a second, scaled to 640x360 and 16 tones. `syncsummoner screen`
  rates all six safe, at no more than 0.5 flashes a second. At full Rate and Density with a strike every 16
  steps, Spirals, Plasma, Maze and Lattice rate the same, and Forest reaches 1.0. Swell, Plume and Mirror are not
  covered at such settings.
- Free LFO knobs: Time is speed, Space is depth with none at 512, and Slope is shape: 0 saw, 512 sine, 1023
  half-rectified.

## Chroma order

A program must drive `.u` with Cr and `.v` with Cb, so `C_SWAP_UV = true` is right.

| Program | Sent | Captured |
| --- | --- | --- |
| Passthru | red, green, blue, cyan, magenta, yellow, (48, 250, 100) | the same, the last as (45, 251, 96) |
| Colorbars, whose source sets u = Cb, v = Cr | white, yellow, cyan, green, magenta, red, blue, black | white, cyan, amber, green, magenta, blue, red, black |

Passthru shows the capture path keeps the order. Colorbars shows a program driving `.u` with Cb comes
back with its chroma exchanged. Stills: [Passthru](img/passthru.png), [Colorbars](img/colorbars.png).

Monogreen's lit dots capture as (50, 255, 99), against about (48, 250, 100) intended.

## Smoke test

`tools/smoke.json`, all steps correct: [contact sheet](img/smoke.png), left to right then down: as loaded, Spirals,
Forest, Plasma, Maze, Swell, Plume, Lattice, Mirror, Mirror with the input gate and another shape, Spirals with
the input gate, without it, hold, strike on, strike off, clear, running again, level 75, 50, 25, 0 and 100%.
The source was a soft white ribbon on black. Full size: [Spirals](img/spirals.png), [Forest](img/forest.png), [Plasma](img/plasma.png), [Maze](img/maze.png), [Swell](img/swell.png), [Plume](img/plume.png), [Lattice](img/lattice.png), [Mirror](img/mirror.png).

## Tools

`hwcheck.py` can fail with an empty recording when the capture card has not relocked after the load; run it again.

```sh
export RIG_IMAGE=anarkiwi/syncsummoner
tools/rig /venv/bin/python tools/hwcheck.py prebuilt/monogreen.vmprog tools/smoke.json captures/smoke
tools/testcard.py | ssh pi@videopi 'cat > /dev/fb0'
tools/rig /venv/bin/python tools/chroma.py captures/Colorbars/still-001.png 8 100 500
```
