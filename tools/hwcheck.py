#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Run a control scenario on the Videomancer, record it and save one still per step.

hwcheck.py PROGRAM SCENARIO.json OUTDIR [TIMING]   (inside the syncsummoner image, see tools/rig)

PROGRAM is a .vmprog, streamed to the FPGA without touching the card, or the name of an installed
program. SCENARIO is a list of {"label", "set": {"1".."12": 0..1023}, "hold": seconds}; a step's still
is the last capture of its hold. TIMING is the format the source is already playing;
the card scales every format to the recorded size. Passthru is loaded and the manual values are put back at the end.
"""

import json
import subprocess
import sys
import time
from contextlib import contextmanager
from pathlib import Path

import numpy as np
from pyvmancer.device import open_shell
from pyvmancer.errors import ShellError
from pyvmancer.shell import PUT_CHUNK
from syncsummoner.device.recorder import Recorder
from syncsummoner.device.stored import captures
from syncsummoner.device.transport import transmitting
from tqdm import tqdm

FPGA_CONFIG_TIMEOUT = 738197512
STREAM_TRIES = 3
STALL_S = 45.0


def stream(shell, path):
    """Sideload a .vmprog with ``program stream``; a configuration timeout is resent, as LZX documents."""
    data, name = path.read_bytes(), path.stem
    for left in reversed(range(STREAM_TRIES)):
        watch = shell.watch(f"streaming {name}")
        reply = shell.command("program", "stream", len(data), name, watch=watch)
        if reply.payload != "ready":
            raise RuntimeError(f"program stream answered {reply.payload!r}, not ready")
        shell.synced = False
        try:
            # pylint: disable=protected-access
            for at in tqdm(range(0, len(data), PUT_CHUNK), desc=f"stream {name}"):
                shell._transport.write(data[at : at + PUT_CHUNK])
            shell._answer("program stream", watch)
            return
        except ShellError as err:
            if err.code != FPGA_CONFIG_TIMEOUT or not left:
                raise


def restore(shell, manual):
    """Load Passthru and put the manual values back.

    A stream, accepted or not, does not change which library program the device takes as loaded, and
    loading that one again is acknowledged but does nothing, so another program is loaded first.
    """
    shell.load_program("Colorbars")
    shell.load_program("Passthru")
    apply(shell, dict(enumerate(manual, 1)))


def await_output(shell, timing, timeout_s=40.0):
    """Wait for the HDMI transmitter to drive a picture again after a load."""
    end = time.monotonic() + timeout_s
    while not transmitting(shell.video_state(), timing):
        if time.monotonic() > end:
            raise TimeoutError(f"no {timing} output: {shell.video_state().raw}")
        time.sleep(0.25)


def apply(shell, values):
    """Set 1-based slots to raw 10-bit manual values and return the combined output of all twelve."""
    for slot, value in values.items():
        shell.set_modulation(int(slot) - 1, value)
    time.sleep(0.1)
    return [m["o"] for m in shell.modulation_status()["modulators"]]


@contextmanager
def session(program, timing="1080p30"):
    """The unit running a program and a recorder for it; Passthru and the manual values come back after."""
    with open_shell(stall=STALL_S) as shell:
        manual = shell.program_state()["m"]
        try:
            if program.endswith(".vmprog"):
                stream(shell, Path(program))
            else:
                shell.load_program(program)
            await_output(shell, timing)
            yield shell, Recorder("/dev/video0", width=1920, height=1080, fps=30.0)
        finally:
            restore(shell, manual)


def stills(take, rows, out):
    """Decode the listed capture indices of a take to PNG, in one pass."""
    order = sorted({row["capture"] for row in rows})
    pick = "+".join(f"eq(n,{i})" for i in order)
    with captures(take) as source:
        argv = [
            "ffmpeg",
            "-loglevel",
            "error",
            "-y",
            *source,
            "-vf",
            f"select='{pick}'",
        ]
        subprocess.run(
            [*argv, "-fps_mode", "passthrough", str(out / "still-%03d.png")], check=True
        )
    for row in rows:
        row["still"] = f"still-{order.index(row['capture']) + 1:03d}.png"


def main(program, scenario, out, timing="1080p30"):
    """Load, record the scenario, restore the device, then write stills and steps.json."""
    steps, out = json.loads(Path(scenario).read_text(encoding="utf-8")), Path(out)
    out.mkdir(parents=True, exist_ok=True)
    take, rows = out / "take.mkv", []
    with session(program, timing) as (shell, recorder):
        info = {
            "fpga": shell.command("fpga", "status").json(),
            "initial": shell.program_state()["m"],
        }
        info["variant"] = shell.command("fpga", "preferred-variant").payload
        with recorder.recording(take, settle_s=5.0):
            for step in tqdm(steps, desc="steps"):
                start = time.monotonic_ns()
                combined = apply(shell, step.get("set", {}))
                time.sleep(step["hold"])
                rows.append(
                    {
                        **step,
                        "o": combined,
                        "t0_ns": start,
                        "t1_ns": time.monotonic_ns(),
                    }
                )
        info["video"] = shell.video_state().raw
    times = recorder.frame_log(take)["t_ns"]
    for row in rows:
        row["first"], row["capture"] = (
            int(np.searchsorted(times, row[k])) - 1 for k in ("t0_ns", "t1_ns")
        )
    stills(take, rows, out)
    (out / "steps.json").write_text(
        json.dumps({"info": info, "steps": rows}, indent=1), encoding="utf-8"
    )
    print(json.dumps(info))


if __name__ == "__main__":
    main(*sys.argv[1:])
