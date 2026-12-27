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
range. Phosphor "Medium" loads as 1 and Scanlines "Deep" as 2, so both start at their first label.
Toggles are not affected.

## Chroma order

A program must drive `.u` with Cr and `.v` with Cb, so `C_SWAP_UV = true` is right.

| Program | Sent | Captured |
| --- | --- | --- |
| Passthru | red, green, blue, cyan, magenta, yellow, (48, 250, 100) | the same, the last as (45, 251, 96) |
| Colorbars, whose source sets u = Cb, v = Cr | white, yellow, cyan, green, magenta, red, blue, black | white, cyan, amber, green, magenta, blue, red, black |

Passthru shows the capture path keeps the order. Colorbars shows a program driving `.u` with Cb comes
back with its chroma exchanged. Stills: [Passthru](img/passthru.png), [Colorbars](img/colorbars.png).

Monogrid's lit dots capture as (50, 255, 99), against about (48, 250, 100) intended.

## Smoke test

`tools/smoke.json`, all steps correct: [contact sheet](img/smoke.png), left to right then down: as loaded, Rings,
Weave, Drift, Automaton, Rings without auto strike, hold, strike on, strike off, clear, running again, level
75, 50, 25, 0 and 100%. Full size: [Rings](img/rings.png), [Weave](img/weave.png), [Drift](img/drift.png),
[Automaton](img/automaton.png).

## Tools

`hwcheck.py` can fail with an empty recording when the capture card has not relocked after the load; run it again.

```sh
docker run --rm --user "$(id -u):$(id -g)" -v "$PWD:/work" -w /work --entrypoint /bin/bash anarkiwi/syncsummoner tools/build.sh
export RIG_IMAGE=anarkiwi/syncsummoner
tools/rig /venv/bin/python tools/hwcheck.py prebuilt/monogrid.vmprog tools/smoke.json captures/smoke
tools/testcard.py | ssh pi@videopi 'cat > /dev/fb0'
tools/rig /venv/bin/python tools/chroma.py captures/Colorbars/still-001.png 8 100 500
```
