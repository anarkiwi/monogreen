#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Record the Videomancer while its controls are automated, and log the value each control really has.

automate.py PROGRAM.vmprog CLIPS.json OUTDIR [CLIP...]   (inside the syncsummoner image, see tools/rig)

CLIPS maps a clip name to {"seconds", "set", "points", "lfo"}, all keyed by control "1".."12":
"set" holds fixed raw values; "points" lists [seconds, value] pairs, sent over USB and joined by straight
lines, or held until the next pair for the clip's "stepped" controls; "lfo" gives [manual, time, space, slope]
for the unit's own Free LFO, which then runs with no help from the host. OUTDIR gets NAME.mkv and NAME.json,
which holds each capture's time and stored picture, and the outputs the unit reported. tools/clip.py draws them.
"""

import json
import sys
import time
from pathlib import Path

from hwcheck import apply, session
from syncsummoner.device.stored import Stored
from tqdm import tqdm

from clip import value_at

KNOBS_AT_REST = (512, 512, 512)


def outputs(shell):
    """The output of all twelve controls, as the unit reports them."""
    return [m["o"] for m in shell.modulation_status()["modulators"]]


def perform(shell, clip, progress):
    """Play a clip's automation and return [time_ns, twelve outputs] rows, read back throughout."""
    log, sent, start = [], {}, time.monotonic()
    stepped = clip.get("stepped", [])
    while (now := time.monotonic() - start) < clip["seconds"]:
        for slot, points in clip.get("points", {}).items():
            value = value_at(points, now, slot in stepped)
            if sent.get(slot) != value:
                shell.set_modulation(int(slot) - 1, value)
                sent[slot] = value
        before = time.monotonic_ns()
        values = outputs(shell)
        log.append([(before + time.monotonic_ns()) // 2, values])
        progress.update(round(now, 1) - progress.n)
        time.sleep(0.005)
    return log


def stored(take, count):
    """The picture in the file that shows each capture; a repeat of the last one is stored once."""
    index = Stored.of(take)
    return index.index.tolist() if index else list(range(count))


def record(shell, recorder, clip, take):
    """Set a clip up, record it, and put the modulators it used back to rest."""
    lfo = clip.get("lfo", {})
    first = {slot: points[0][1] for slot, points in clip.get("points", {}).items()}
    apply(shell, {**clip.get("set", {}), **first})
    try:
        for slot, (manual, *knobs) in lfo.items():
            shell.set_source(int(slot) - 1, "Free LFO")
            shell.set_modulation(int(slot) - 1, manual, *knobs)
        with recorder.recording(take, settle_s=5.0):
            with tqdm(total=clip["seconds"], desc=take.stem, unit="s") as progress:
                return perform(shell, clip, progress)
    finally:
        for slot, (manual, *_) in lfo.items():
            shell.set_modulation(int(slot) - 1, manual, *KNOBS_AT_REST)
            shell.set_source(int(slot) - 1, "Disabled")


def main(program, clips, out, *names):
    """Record the named clips, or all of them, in one session."""
    clips, out = json.loads(Path(clips).read_text(encoding="utf-8")), Path(out)
    out.mkdir(parents=True, exist_ok=True)
    with session(program) as (shell, recorder):
        for name in names or clips:
            log = record(shell, recorder, clips[name], out / f"{name}.mkv")
            times = recorder.frame_log(out / f"{name}.mkv")["t_ns"].tolist()
            data = {
                "clip": clips[name],
                "frames": times,
                "stored": stored(out / f"{name}.mkv", len(times)),
                "log": log,
            }
            (out / f"{name}.json").write_text(json.dumps(data), encoding="utf-8")


if __name__ == "__main__":
    main(*sys.argv[1:])
