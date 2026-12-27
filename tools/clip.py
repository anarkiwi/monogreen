#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Draw takes recorded by tools/automate.py as animated PNGs.

clip.py PROGRAM.toml OUTDIR TAKE.mkv...

Each frame is a capture, scaled down, above one trace per automated control. A trace is the output the unit
reported, and its bright part ends at the last report before that capture.
"""

import json
import subprocess
import sys
import tomllib
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

FPS = 10
W, H, LANE = 640, 360, 30
LEFT, RIGHT = 100, 70
TONES = 16
UI = [(0, 0, 0), (40, 60, 48), (110, 255, 150), (235, 235, 235)]
BACK, DIM, BRIGHT, TEXT = range(TONES, TONES + len(UI))


def value_at(points, now, stepped=False):
    """The value at a time of a line through [seconds, value] points, or of steps between them."""
    times, values = np.array(points, float).T
    if stepped:
        return int(values[max(np.searchsorted(times, now, "right") - 1, 0)])
    return int(round(np.interp(now, times, values)))


def readout(parameter, value):
    """A raw 10-bit value as the unit displays it: a label, or a percentage."""
    labels = parameter.get("value_labels")
    if labels:
        return labels[value * len(labels) >> 10]
    return f"{value * 100 / 1023:.0f}%"


def schedule(frames, log, seconds):
    """The capture to show at each animation frame, and the last report at or before it."""
    start = log[0][0]
    ticks = start + (np.arange(int(seconds * FPS)) * 1e9 / FPS).astype(np.int64)
    shown = np.searchsorted(frames, ticks).clip(0, len(frames) - 1)
    times = np.array([t for t, _ in log])
    reported = np.searchsorted(times, np.array(frames)[shown], "right") - 1
    return shown, reported.clip(0)


def tones(pictures):
    """Pictures as brightness indices, and the mean captured colour of each index."""
    index = (pictures.max(-1).astype(np.uint16) * TONES >> 8).astype(np.uint8)
    count = np.bincount(index.ravel(), minlength=TONES).clip(1)
    colour = [
        np.bincount(index.ravel(), pictures[..., c].ravel(), TONES) / count
        for c in range(3)
    ]
    return index, np.rint(np.stack(colour, 1)).astype(np.uint8)


def draw_lanes(lanes, log, at):
    """The panel of traces with the first ``at`` reports lit, as palette indices."""
    font = ImageFont.load_default(15)
    image = Image.new("P", (W, LANE * len(lanes)), BACK)
    draw = ImageDraw.Draw(image)
    draw.fontmode = "1"
    t = np.array([row[0] for row in log], float)
    x = LEFT + (t - t[0]) / (t[-1] - t[0]) * (W - LEFT - RIGHT)
    for row, (slot, parameter) in enumerate(lanes):
        values = np.array([v[slot - 1] for _, v in log])
        y = (row + 1) * LANE - 5 - values / 1023 * (LANE - 10)
        path = list(zip(x.tolist(), y.tolist()))
        draw.line(path, DIM, 2)
        draw.line(path[: at + 1] * (1 if at else 2), BRIGHT, 2)
        draw.line([(x[at], row * LANE + 2), (x[at], (row + 1) * LANE - 3)], TEXT)
        middle = row * LANE + LANE // 2
        draw.text((8, middle), parameter["name_label"], TEXT, font, "lm")
        draw.text((W - 6, middle), readout(parameter, values[at]), TEXT, font, "rm")
    return np.asarray(image)


def animate(index, palette, panels, out):
    """Save the frames as one looping paletted APNG."""
    colours = np.concatenate([palette, np.array(UI, np.uint8)]).tobytes()
    images = []
    for picture, panel in zip(index, panels):
        images.append(Image.fromarray(np.concatenate([picture, panel])))
        images[-1].putpalette(colours)
    images[0].save(
        out, save_all=True, append_images=images[1:], duration=1000 // FPS, loop=0
    )


def decode(take, shown):
    """The listed pictures of a take, scaled to (N, H, W, 3)."""
    argv = ["ffmpeg", "-loglevel", "error", "-i", str(take), "-frames:v"]
    argv += [str(max(shown) + 1), "-vf", f"scale={W}:{H}:flags=area"]
    argv += ["-fps_mode", "passthrough", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"]
    unique, back = np.unique(shown, return_inverse=True)
    wanted, kept = set(unique.tolist()), []
    with subprocess.Popen(argv, stdout=subprocess.PIPE) as ffmpeg:
        for i in range(max(shown) + 1):
            raw = ffmpeg.stdout.read(W * H * 3)
            if i in wanted:
                kept.append(np.frombuffer(raw, np.uint8).reshape(H, W, 3))
    return np.stack(kept)[back]


def render(take, parameters, out):
    """Draw one take, and return a line about it."""
    data = json.loads(take.with_suffix(".json").read_text(encoding="utf-8"))
    clip, log = data["clip"], data["log"]
    slots = sorted(int(s) for s in {**clip.get("points", {}), **clip.get("lfo", {})})
    lanes = [(slot, parameters[slot - 1]) for slot in slots]
    shown, reported = schedule(data["frames"], log, clip["seconds"])
    index, palette = tones(decode(take, np.array(data["stored"])[shown]))
    target = out / f"{take.stem}.png"
    animate(index, palette, [draw_lanes(lanes, log, at) for at in reported], target)
    return f"{target}: {len(shown)} frames, {target.stat().st_size / 1e6:.1f} MB"


def main(toml, out, *takes):
    """Draw every take in parallel."""
    parameters = tomllib.loads(Path(toml).read_text(encoding="utf-8"))["parameter"]
    out = Path(out)
    out.mkdir(parents=True, exist_ok=True)
    with ProcessPoolExecutor() as pool:
        jobs = [pool.submit(render, Path(t), parameters, out) for t in takes]
        for job in jobs:
            print(job.result())


if __name__ == "__main__":
    main(*sys.argv[1:])
