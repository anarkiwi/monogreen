#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""still.py PIECE(0-3) FRAMES OUT.ppm [vsync-high] : run FRAMES 1080p frames, save the last."""

import pathlib, subprocess, sys

k, n, out = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
R = [
    (0, 900, 0, 900, 300, 600, 2, 1023),
    (300, 900, 256, 420, 300, 600, 2, 1023),
    (600, 1023, 300, 0, 300, 600, 2, 1023),
    (900, 900, 0, 0, 0, 600, 2, 1023),
][k]
lines = "".join(f"{int(i == n - 1)} {' '.join(map(str, R))}\n" for i in range(n))
exe = pathlib.Path(__file__).parent / "build/obj/Vsimtop"
# the argument "swap" decodes with Cb/Cr exchanged; matches C_SWAP_UV = true
raw = subprocess.run(
    [exe, "swap", *sys.argv[4:]],
    input=lines.encode(),
    stdout=subprocess.PIPE,
    check=True,
).stdout
pathlib.Path(out).write_bytes(b"P6 1920 1080 255\n" + raw)
