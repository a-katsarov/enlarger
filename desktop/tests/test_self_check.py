# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""gui_api.py self-check: the packages are built with every file that developing opens, and the check that the build
scripts run on the frozen backend notices one that is not there.

    python -m pytest -p no:cacheprovider desktop/tests/test_self_check.py
"""
import json
import shutil
import sys

import pytest

from fake_core import CORE_DATA, DESKTOP, import_develop, real_darkroom

import_develop()
import gui_api  # noqa: E402

pytestmark = pytest.mark.skipif(real_darkroom() is None, reason="the core is not built")


@pytest.fixture
def data(tmp_path, monkeypatch):
    """A copy of core/data in the darkroom's hands."""
    d = tmp_path / "data"
    shutil.copytree(CORE_DATA, d)
    monkeypatch.setattr(real_darkroom(), "DATA", d)
    monkeypatch.setattr(gui_api, "darkroom", real_darkroom())
    monkeypatch.setattr(gui_api.develop, "darkroom", real_darkroom())
    gui_api.paper_list.cache_clear()
    yield d
    gui_api.paper_list.cache_clear()


def run(capsys, monkeypatch):
    monkeypatch.setattr(sys, "argv", ["gui_api.py", "self-check"])
    code = gui_api.main()
    return code, json.loads(capsys.readouterr().out)


def test_every_film_develops(data, capsys, monkeypatch):
    n = len(json.loads((data / "films.json").read_text())["films"])
    assert run(capsys, monkeypatch) == (0, {"films": n, "error": ""})


@pytest.mark.parametrize("name", ["grain.json", "papers.json", "filters.json", "filters.bin", "tables/LOOK05.LUT"])
def test_a_forgotten_file_is_noticed(data, capsys, monkeypatch, name):
    (data / name).unlink()
    code, got = run(capsys, monkeypatch)
    assert code == 1 and name in got["error"]


@pytest.mark.parametrize("how", ["missing", "cut short", "another shape"])
def test_without_the_filters_the_rest_goes_on(data, tmp_path, capsys, monkeypatch, how):
    """The rolls are read and developed without filters; only the check says what is wrong."""
    f = data / "filters.json"
    text = f.read_text()
    f.unlink()
    if how != "missing":
        f.write_text(text[:300] if how == "cut short" else "[]")
    res = gui_api.scan(None, tmp_path / "out")
    assert res["filters"] == [] and len(res["films"]) > 50 and all(x["filters"] == [] for x in res["films"])
    code, got = run(capsys, monkeypatch)
    assert code == 1 and got["error"]


@pytest.mark.parametrize("script", ["build_appimage.sh", "build_package.sh"])
def test_the_packages_take_all_the_data_and_check_it(script):
    text = (DESKTOP / "tools" / script).read_text()
    for f in CORE_DATA.iterdir():
        assert f"core/data/{f.name}" in text.replace("$CORE/", "core/"), f"{script} does not take {f.name}"
    assert '"$BACKEND" api self-check ||' in text
