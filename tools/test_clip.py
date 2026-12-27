# SPDX-License-Identifier: GPL-3.0-only
"""Animations show the right capture, the values reported for it, and nothing else."""

import json
from pathlib import Path

import numpy as np
import pytest
from PIL import Image

import clip

TOML = Path(__file__).parent.parent / "programs/anarkiwi/monogreen/monogreen.toml"
SECOND = 1_000_000_000


@pytest.mark.parametrize(
    "now, line, steps", [(0, 100, 100), (1, 150, 100), (2, 200, 200), (9, 200, 200)]
)
def test_points_are_joined_or_held(now, line, steps):
    """Points give a line, or steps that hold."""
    points = [[0, 100], [2, 200]]
    assert clip.value_at(points, now) == line
    assert clip.value_at(points, now, stepped=True) == steps


def test_readout_matches_the_unit():
    """Labels split the raw range evenly."""
    piece = {"value_labels": list("ABCDEFGH")}
    assert [clip.readout(piece, v) for v in (0, 127, 128, 1023)] == ["A", "A", "B", "H"]
    assert clip.readout({}, 1023) == "100%"


def test_schedule_never_shows_a_later_report():
    """A frame is the first capture due, with the last report before it."""
    frames = list(range(0, 3 * SECOND, SECOND // 60))
    log = [[t, [0] * 12] for t in range(SECOND // 7, 2 * SECOND, SECOND // 130)]
    shown, reported = clip.schedule(frames, log, 1.5)
    assert len(shown) == 1.5 * clip.FPS
    for i, (capture, at) in enumerate(zip(shown, reported)):
        due = log[0][0] + i * SECOND / clip.FPS
        assert 0 <= frames[capture] - due < SECOND / 60 + 1
        assert log[at][0] <= frames[capture] < log[at + 1][0]


def test_render_pairs_each_capture_with_its_value(tmp_path, monkeypatch):
    """The playhead advances with the pictures, over the whole clip."""
    levels = np.linspace(0, 1023, 31).astype(int).tolist()
    ticks = [i * SECOND // 10 for i in range(31)]
    data = {
        "clip": {"seconds": 3, "lfo": {"12": [512, 600, 1023, 512]}},
        "frames": ticks,
        "stored": [i // 2 for i in range(31)],
        "log": [[t, [0] * 11 + [v]] for t, v in zip(ticks, levels)],
    }
    (tmp_path / "ramp.json").write_text(json.dumps(data), encoding="utf-8")

    def decoded(_, shown):
        green = np.array(shown, np.uint8)[:, None, None, None] * 16
        return np.broadcast_to(green, (len(shown), clip.H, clip.W, 3)) * np.array(
            [0, 1, 0], np.uint8
        )

    monkeypatch.setattr(clip, "decode", decoded)
    parameters = clip.tomllib.loads(TOML.read_text(encoding="utf-8"))["parameter"]
    clip.render(tmp_path / "ramp.mkv", parameters, tmp_path)
    with Image.open(tmp_path / "ramp.png") as image:
        assert image.size == (clip.W, clip.H + clip.LANE)
        heads, greens, total = [], [], 0
        for i in range(image.n_frames):
            image.seek(i)
            frame = np.asarray(image.convert("RGB"))
            greens.append(int(frame[0, 0, 1]))
            panel = frame[clip.H + 3, clip.LEFT : clip.W - clip.RIGHT + 1]
            heads.append(int(np.flatnonzero((panel == 235).all(-1))[0]))
            total += image.info["duration"]
    assert total == 3000
    assert (np.diff(heads) > 0).all()
    assert (np.diff(greens) >= 0).all() and greens[-1] > greens[0]
