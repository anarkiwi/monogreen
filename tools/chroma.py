#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Mean decoded RGB of N equal columns over a band of rows: chroma.py STILL.png N TOP BOTTOM"""

import subprocess
import sys

import numpy as np

W, H = 1920, 1080


def main(path, columns, top, bottom):
    """Print one line per column, from the middle half of each."""
    argv = [
        "ffmpeg",
        "-loglevel",
        "error",
        "-i",
        path,
        "-f",
        "rawvideo",
        "-pix_fmt",
        "rgb24",
        "pipe:1",
    ]
    img = np.frombuffer(
        subprocess.run(argv, stdout=subprocess.PIPE, check=True).stdout, np.uint8
    ).reshape(H, W, 3)
    step = W // columns
    band = img[top:bottom, : step * columns].reshape(bottom - top, columns, step, 3)
    print(np.rint(band[:, :, step // 4 : -step // 4].mean((0, 2))).astype(int))


if __name__ == "__main__":
    main(sys.argv[1], *map(int, sys.argv[2:5]))
