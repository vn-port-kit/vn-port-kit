"""Verifies that the committed demo data matches the demo source (freshness check)."""

from __future__ import annotations

import csv
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))

import build_demo  # noqa: E402
from vnkit import ir  # noqa: E402


def test_demo_data_is_up_to_date(tmp_path):
    out = tmp_path / "data"
    report = build_demo.build_into(out, tmp_path / "demo.xp3")
    diffs = build_demo.compare_dirs(out, ROOT / "demo" / "data")
    assert diffs == [], "demo/data is stale; run `uv run --project tools python tools/build_demo.py`:\n" + "\n".join(diffs)
    assert report.scripts == ["main", "epilogue"]
    assert report.text_count == 31
    assert report.assets == {"images": 7, "audio": 4, "movies": 0}


def test_committed_scripts_are_valid_ir():
    scripts = sorted((ROOT / "demo" / "data" / "scripts").glob("*.vns"))
    assert [p.stem for p in scripts] == ["epilogue", "main"]
    for path in scripts:
        doc = ir.load_script(path)
        assert ir.validate_document(doc) == [], path.name


def test_demo_translations_cover_every_text_id():
    data = ROOT / "demo" / "data" / "text"
    tables = {p.stem: json.loads(p.read_text(encoding="utf-8")) for p in data.glob("*.json")}
    assert sorted(tables) == ["en", "ja", "ko"]
    ja = tables["ja"]
    # Every scenario text id and every UI string exists in all three locales.
    for locale in ("ko", "en"):
        missing = sorted(set(ja) - set(tables[locale]))
        assert missing == [], f"{locale} is missing: {missing}"
        for key, value in tables[locale].items():
            assert value.strip() != "", f"empty translation {locale}:{key}"
    # Every non-UI ja entry is produced by a scenario (no stale ids).
    scenario_ids = {k for k in ja if not k.startswith("__")}
    assert "t_0001" in scenario_ids and "ch_01" in scenario_ids
    assert all(k.startswith(("t_", "ch_")) for k in scenario_ids)
    # The demo sheet itself must list all UI keys too.
    with (ROOT / "tools" / "demo_source" / "translations.csv").open(encoding="utf-8", newline="") as fh:
        sheet_ids = {row["id"] for row in csv.DictReader(fh)}
    assert set(ja) <= sheet_ids


def test_demo_manifest_matches_assets_directory():
    manifest = json.loads((ROOT / "demo" / "data" / "manifest.json").read_text(encoding="utf-8"))
    total = 0
    for section in ("images", "audio", "movies"):
        for key, res_path in manifest[section].items():
            assert res_path.startswith("res://demo/assets/"), (section, key, res_path)
            rel = res_path.removeprefix("res://demo/assets/")
            file_path = ROOT / "demo" / "assets" / rel
            assert file_path.is_file(), f"manifest points to missing asset: {res_path}"
            assert not rel.endswith(".import"), res_path
            total += 1
    assert total == 11
