# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""grain_table.py keeps finished parts between runs (tools/test_host.sh runs this on Linux): the same inputs take them,
a corrected curve makes them anew, and a fit left over from another curve is refused; a silver film has one layer, its print
from the black to the white of the film's own table. The particle model is not in the repository, so a small stand-in with
the same functions takes its place.

    python core/tools/test_grain_table.py TMP_DIR
"""
import json
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import grain_table  # noqa: E402

MODEL = '''
import json
from pathlib import Path
import numpy as np
HERE = Path(__file__).resolve().parent
CURVES = json.loads((HERE / "curves.json").read_text())
LN10 = np.log(10)
def use(stage, **extra): pass
def mix(): return np.eye(3)
def mid_logH(film): return film.grey
class Silver:
    base, grey = .2, 0.0
    def __init__(self, sheet, curve, rms): self.top = CURVES[sheet][curve]
    def slices(self, x): return self.top / (1 + np.exp(-2 * (x - self.grey)))
def block_mean(a, k): return a.reshape(len(a) // k, k, len(a) // k, k).mean((1, 3))
def density_field(rng, n, step, density): return np.kron(density + .04 * rng.standard_normal((n // 20, n // 20)), np.ones((20, 20)))
def print_positive(film, D): return 250 / (1 + np.exp(-4 * (D - 1)))
class Colour:
    base = dict(R=.1, G=.5, B=.7)
    def __init__(self, sheet, speed, grey_logH, pgi):
        self.top, self.grey = CURVES[sheet], grey_logH
        fit = HERE / f"fit_{sheet}.json"
        if not fit.exists(): fit.write_text(json.dumps(self.top))
        self.fitted = json.loads(fit.read_text())
    def net_sheet(self, c, x): return self.top / (1 + np.exp(-2 * (x - self.grey)))
    def mean(self, c, x): return self.fitted / (1 + np.exp(-2 * (x - self.grey)))
    def slices(self, c, x): return .1 + self.mean(c, x)
    def fog(self, c, x): return dict(D=.1)
'''


def main(tmp):
    tmp = Path(tmp)
    knowledge, work = tmp / "knowledge", tmp / "work"
    v2 = knowledge / "grain-model-v2"
    v2.mkdir(parents=True)
    (v2 / "grain_model.py").write_text(MODEL)
    grain_table.OUT = tmp / "grain.json"
    kinds = {"c41": {"mix": np.eye(3).tolist()}, "silver": {"mix": [[1]]}}
    grain_table.OUT.write_text(json.dumps({"kinds": kinds, "films": {}}, indent=2))

    def run(top):
        """the table's densest tone of each layer, with the sheet's curve reaching top; and when its parts were made"""
        (v2 / "curves.json").write_text(json.dumps({"portra400": top}))
        sys.modules.pop("grain_model", None)
        sys.argv = ["grain_table.py", str(knowledge), "portra400", "--work", str(work)]
        grain_table.main()
        layers = json.loads(grain_table.OUT.read_text())["films"]["portra400"]["layers"]
        return [q["tones"][-1][0] for q in layers], sorted((str(p), p.stat().st_mtime_ns) for p in work.rglob("*-*.json"))

    densest = lambda top: 0.1 + top / (1 + np.exp(-2 * grain_table.STOPS[-1] * np.log10(2)))
    first, made = run(2.0)
    assert np.allclose(first, densest(2.0), atol=0.03), first
    again, kept = run(2.0)
    assert again == first and kept == made, "the finished parts are taken again"
    other, _ = run(2.4)
    assert np.allclose(other, densest(2.4), atol=0.03), f"a corrected curve: the table still has the old parts, {other}"
    (v2 / "fit_portra400.json").write_text("2.0")
    try:
        run(2.4)
    except SystemExit as e:
        assert "remove it" in str(e), e
    else:
        raise AssertionError("a fit of another curve was taken")

    # one layer: a table whose greys go from 12 to 230, the film after the one that is there
    colour = json.loads(grain_table.OUT.read_text())["films"]["portra400"]
    (tmp / "films.json").write_text(json.dumps({"films": [{"index": 3, "key": "hp5"}]}))
    (tmp / "tables").mkdir()
    grey = np.linspace(12, 230, 9).round().astype(np.uint8)
    lut = np.zeros((9, 9, 9, 3), np.uint8)
    lut[range(9), range(9), range(9)] = grey[:, None]
    (tmp / "tables" / "LOOK03.LUT").write_bytes(b"FOL1    " + lut.tobytes())
    (v2 / "curves.json").write_text(json.dumps({"hp5plus": {"ilfotec_hc": 1.8}}))
    sys.modules.pop("grain_model", None)
    sys.argv = ["grain_table.py", str(knowledge), "hp5", "--work", str(work)]
    grain_table.main()
    films = json.loads(grain_table.OUT.read_text())["films"]
    hp5 = films["hp5"]
    assert list(films) == ["portra400", "hp5"] and films["portra400"] == colour, "the other film stays"
    assert hp5["kind"] == "silver" and hp5["base"] == [0.2] and len(hp5["layers"]) == 1, hp5
    assert np.isclose(hp5["layers"][0]["tones"][-1][0], densest(1.8) - 0.1, atol=0.03), hp5["layers"]
    scale = np.array(hp5["print"])
    assert scale.shape[1] == 2 and scale[0, 0] == 12 and scale[-1, 0] == 230 and (np.diff(scale, axis=0) > 0).all(), scale
    print("test_grain_table.py: passed")


if __name__ == "__main__":
    main(sys.argv[1])
