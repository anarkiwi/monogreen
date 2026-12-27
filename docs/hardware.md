# Hardware notes

Measured on firmware 1.0.4 at 1080p30, HDMI in and out (`hd_hdmi` variant).

## Loading a build

`tools/hwcheck.py` streams a `.vmprog` with the serial command `program stream`, which saves nothing to
the card. Protocol: <https://lzxindustries.net/instruments/videomancer/manual/serial-command-guide>.

- With Developer Mode off (settings key 5 = 0) the unit refuses an unsigned package with
  `738197527` (0x2C000017, crypto verification failed). LZX documents that only signed programs run
  unless Developer Mode is on.
- A refused stream leaves the FPGA in `error`. Loading the previous library program is then acknowledged
  but does nothing; load a different program first.

## Chroma order

A program must drive `.u` with Cr and `.v` with Cb, so `C_SWAP_UV = true` is right.

| Program | Sent | Captured |
| --- | --- | --- |
| Passthru | red, green, blue, cyan, magenta, yellow, (48, 250, 100) | the same, the last as (45, 251, 96) |
| Colorbars, whose source sets u = Cb, v = Cr | white, yellow, cyan, green, magenta, red, blue, black | white, cyan, amber, green, magenta, blue, red, black |

Passthru shows the capture path keeps the order. Colorbars shows a program driving `.u` with Cb comes
back with its chroma exchanged. Stills: [Passthru](img/passthru.png), [Colorbars](img/colorbars.png).

## Tools

```sh
export RIG_IMAGE=anarkiwi/syncsummoner
tools/rig /venv/bin/python tools/hwcheck.py prebuilt/monogrid.vmprog tools/smoke.json captures/smoke
tools/testcard.py | ssh pi@videopi 'cat > /dev/fb0'
tools/rig /venv/bin/python tools/chroma.py captures/Colorbars/still-001.png 8 100 500
```
