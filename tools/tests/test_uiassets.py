"""Tests for localized UI image validation and checkerboard comparison sheets."""

from __future__ import annotations

import json
from pathlib import Path

from vnkit import imagediff, uiassets
from vnkit.cli import main as cli_main


def _write_transparent_btn(path: Path, w: int, h: int, fill_rgb: tuple[int, int, int]) -> None:
    """Writes a button with transparent 1px border (all 4 corners alpha=0) and solid interior."""
    rgba = bytearray(w * h * 4)
    r, g, b = fill_rgb
    for y in range(h):
        for x in range(w):
            off = (y * w + x) * 4
            if x == 0 or y == 0 or x == w - 1 or y == h - 1:
                rgba[off:off + 4] = bytes([0, 0, 0, 0])
            else:
                rgba[off:off + 4] = bytes([r, g, b, 255])
    imagediff.write_png_rgba(path, w, h, bytes(rgba))


def _write_opaque_rect(path: Path, w: int, h: int, fill_rgb: tuple[int, int, int]) -> None:
    rgba = bytearray(w * h * 4)
    r, g, b = fill_rgb
    for i in range(w * h):
        # Vary two pixels so the image isn't uniform/blank.
        delta = 40 if i == 0 else 0
        rgba[i * 4:i * 4 + 4] = bytes([(r + delta) & 0xFF, g, b, 255])
    imagediff.write_png_rgba(path, w, h, bytes(rgba))


def test_ui_check_supports_per_locale_and_base_override_layouts(tmp_path):
    # Layout A: ui/ja/... + ui/ko/...
    ui_a = tmp_path / "ui_a"
    _write_transparent_btn(ui_a / "ja" / "btn_start.png", 16, 12, (30, 80, 180))
    _write_transparent_btn(ui_a / "ko" / "btn_start.png", 16, 12, (40, 140, 90))
    report_a = uiassets.check_ui_assets(ui_a, default_locale="ja")
    assert report_a.ok
    assert report_a.checked_pairs == 1
    assert not report_a.warnings

    # Layout B: base ui/btn_load.png + override ui/ko/btn_load.png + non-locale subdir ui/btn/icon.png
    ui_b = tmp_path / "ui_b"
    _write_transparent_btn(ui_b / "btn_load.png", 12, 8, (50, 60, 70))
    _write_transparent_btn(ui_b / "btn" / "icon.png", 8, 8, (90, 90, 90))
    _write_transparent_btn(ui_b / "ko" / "btn_load.png", 12, 8, (70, 80, 90))
    report_b = uiassets.check_ui_assets(ui_b)
    assert report_b.ok
    assert report_b.checked_pairs == 1
    assert report_b.missing_overrides["ko"] == 1  # btn/icon.png intentionally not overridden
    assert any(
        "ui[ko]" in w and "no localized override" in w and "btn/icon.png" in w
        for w in report_b.warnings
    )


def test_ui_check_detects_size_mismatch_alpha_flattening_orphans_and_grid(tmp_path):
    ui = tmp_path / "ui"
    _write_transparent_btn(ui / "ja" / "size.png", 16, 12, (10, 20, 30))
    _write_transparent_btn(ui / "ko" / "size.png", 18, 12, (10, 20, 30))

    _write_transparent_btn(ui / "ja" / "flat.png", 12, 12, (10, 20, 30))
    _write_opaque_rect(ui / "ko" / "flat.png", 12, 12, (10, 20, 30))

    _write_transparent_btn(ui / "ko" / "orphan.png", 8, 8, (10, 20, 30))

    report = uiassets.check_ui_assets(ui, default_locale="ja")
    assert not report.ok
    assert any("dimension mismatch" in e for e in report.errors)
    assert any("alpha channel flattened" in e for e in report.errors)
    assert any("no matching reference image" in w for w in report.warnings)

    # Grid frame check (1x3 vertical button strip): height 10 not divisible by 3.
    strip_ui = tmp_path / "strip"
    _write_transparent_btn(strip_ui / "ja" / "btn.png", 12, 10, (10, 20, 30))
    _write_transparent_btn(strip_ui / "ko" / "btn.png", 12, 10, (20, 30, 40))
    grid_report = uiassets.check_ui_assets(strip_ui, default_locale="ja", grid=(1, 3))
    assert not grid_report.ok
    assert any("not evenly divisible by grid 1x3" in e for e in grid_report.errors)


def test_ui_comparison_sheet_and_cli(tmp_path, capsys):
    ui = tmp_path / "ui"
    _write_transparent_btn(ui / "ja" / "btn_start.png", 32, 16, (30, 80, 180))
    _write_transparent_btn(ui / "ko" / "btn_start.png", 32, 16, (40, 170, 90))
    _write_transparent_btn(ui / "ja" / "title.png", 64, 24, (100, 60, 140))
    _write_transparent_btn(ui / "ko" / "title.png", 64, 24, (140, 100, 60))

    assert cli_main(["ui", "check", "--ui", str(ui), "--default-locale", "ja", "--json"]) == 0
    chk = json.loads(capsys.readouterr().out)
    assert chk["ok"] is True and chk["checked_pairs"] == 2

    out_sheet = tmp_path / "sheet_ko.png"
    assert cli_main([
        "ui", "sheet", "--ui", str(ui), "--locale", "ko", "--default-locale", "ja",
        "--out", str(out_sheet), "--include-diff", "--json",
    ]) == 0
    payload = json.loads(capsys.readouterr().out)
    assert payload["ok"] is True
    assert payload["count"] == 2
    assert out_sheet.is_file()
    info = imagediff.inspect_png(out_sheet)
    assert info["is_blank"] is False
    assert info["width"] == payload["width"] and info["height"] == payload["height"]


def test_ui_check_and_project_check_warn_softly_on_missing_overrides(tmp_path, capsys):
    # Project with 2 reference UI PNGs in ja/ and only 1 override in ko/:
    # both `vnkit ui check` and `vnkit check` succeed (exit 0) with a soft warning.
    (tmp_path / "game" / "data" / "text").mkdir(parents=True)
    (tmp_path / "project.godot").write_text(
        '[application]\nconfig/name="Sample"\nrun/main_scene="res://game/main.tscn"\n',
        encoding="utf-8",
    )
    (tmp_path / "game" / "main.tscn").write_text("[gd_scene format=3]\n", encoding="utf-8")
    (tmp_path / "game" / "data" / "text" / "ja.json").write_text('{"a": "はい"}', encoding="utf-8")
    (tmp_path / "game" / "data" / "text" / "ko.json").write_text('{"a": "예"}', encoding="utf-8")

    ui = tmp_path / "game" / "assets" / "ui"
    _write_transparent_btn(ui / "ja" / "btn_start.png", 24, 12, (30, 80, 180))
    _write_transparent_btn(ui / "ja" / "btn_load.png", 24, 12, (60, 80, 180))
    _write_transparent_btn(ui / "ko" / "btn_start.png", 24, 12, (40, 160, 90))

    assert cli_main(["ui", "check", "--ui", str(ui), "--default-locale", "ja", "--json"]) == 0
    ui_out = json.loads(capsys.readouterr().out)
    assert ui_out["ok"] is True
    assert ui_out["missing_overrides"] == {"ko": 1}
    assert any("btn_load.png" in w and "no localized override" in w for w in ui_out["warnings"])

    assert cli_main(["check", "--root", str(tmp_path), "--default-locale", "ja", "--json"]) == 0
    chk_out = json.loads(capsys.readouterr().out)
    assert chk_out["ok"] is True
    assert any("btn_load.png" in w and "no localized override" in w for w in chk_out["warnings"])
