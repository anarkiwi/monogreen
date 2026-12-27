#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Simulate one piece and save the last picture: still.py PIECE(0-7) PERIODS OUT.ppm [FORMAT] [vsync-high]

A period is a frame, or a field in an interlaced format. FORMAT is a key of SIZES.
"""

import pathlib
import subprocess
import sys

EXE = pathlib.Path(__file__).parent / "build/obj/Vsimtop"
SIZES = {
    "1080p": (1920, 1080),
    "1080i": (1920, 1080),
    "720p": (1280, 720),
    "576p": (720, 576),
    "480p": (720, 480),
    "576i": (720, 576),
    "480i": (720, 480),
}
PIECES = [
    (0, 1023, 0, 900, 300, 600, 0, 1023),
    (150, 1023, 0, 900, 300, 600, 0, 1023),
    (300, 1023, 0, 900, 300, 600, 0, 1023),
    (420, 1023, 0, 900, 300, 600, 0, 1023),
    (550, 1023, 0, 900, 300, 600, 0, 1023),
    (680, 1023, 256, 600, 600, 600, 2, 1023),
    (810, 1023, 0, 1023, 300, 600, 0, 1023),
    (1000, 900, 0, 900, 300, 600, 0, 1023),
]


def simulate(periods, fmt, *flags):
    """Run one register tuple (P1..P6, toggles, P12) per period and return the last picture as rgb24 bytes."""
    last = len(periods) - 1
    lines = "".join(
        f"{int(i == last)} {' '.join(map(str, regs))}\n"
        for i, regs in enumerate(periods)
    )
    return subprocess.run(
        [EXE, fmt, *flags], input=lines.encode(), stdout=subprocess.PIPE, check=True
    ).stdout


def main(piece, periods, out, *options):
    """Save the picture as a PPM."""
    fmt, *flags = options or ("1080p",)
    raw = simulate([PIECES[int(piece)]] * int(periods), fmt, *flags)
    pathlib.Path(out).write_bytes(b"P6 %d %d 255\n" % SIZES[fmt] + raw)


if __name__ == "__main__":
    main(*sys.argv[1:])
