# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""common.load_scan takes the scale from the whole file, so a border that is cut away does not make the grain coarser."""
import sys
from pathlib import Path

import numpy as np
import pytest
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "filmcheck" / "grain"))


@pytest.fixture()
def common(tmp_path, monkeypatch):
    monkeypatch.setenv("MF_GRAIN_RUN", str(tmp_path / "run"))
    import common
    return common


def period(a):
    """the length, in px, of the waves across a picture"""
    row = a[a.shape[0] // 2 - 20:a.shape[0] // 2 + 20, 100:-100].mean((0, 2))
    n = 1 << 18
    F = np.abs(np.fft.rfft((row - row.mean()) * np.hanning(len(row)), n))
    return n / int(np.argmax(F))


@pytest.mark.parametrize("long_side", [4000, 9000])     # read as it is; box-reduced first
@pytest.mark.parametrize("border", [0.0, 0.08])
def test_grain_size_does_not_depend_on_a_border(common, tmp_path, long_side, border):
    mm, size = 36.0, 0.2                                 # waves 0.2 mm long on the film
    w, h = long_side, long_side * 2 // 3
    wave = size * long_side / mm
    a = np.tile(128 + 40 * np.sin(2 * np.pi * np.arange(w) / wave), (h, 1))
    b = int(border * long_side)
    if b:
        a[:b] = a[-b:] = 0
        a[:, :b] = a[:, -b:] = 0
    Image.fromarray(a.round().astype(np.uint8)).save(tmp_path / "scan.png")
    out, meta = common.load_scan(tmp_path / "scan.png", mm)
    assert period(out) == pytest.approx(size * common.SIDE / 36.0, rel=0.005)
    assert meta["scale"] == pytest.approx(long_side / common.SIDE, rel=0.002)
