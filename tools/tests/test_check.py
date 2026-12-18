"""Tests for the lightweight `vnkit.check` project integrity checker."""

from __future__ import annotations

import json
from pathlib import Path

from vnkit import check, markup


def _scaffold_project(root: Path) -> None:
    (root / "game" / "data" / "text").mkdir(parents=True)
    (root / "game" / "assets").mkdir(parents=True)
    (root / "project.godot").write_text(
        '[application]\nrun/main_scene="res://game/main.tscn"\n',
        encoding="utf-8",
    )
    (root / "game" / "main.tscn").write_text("[gd_scene format=3]\n", encoding="utf-8")
    (root / "game" / "data" / "text" / "ja.json").write_text(
        json.dumps({"t_0001": "こんにちは、[name]！[size=32]！[/size]"}, ensure_ascii=False),
        encoding="utf-8",
    )


def test_check_valid_minimal_project(tmp_path):
    _scaffold_project(tmp_path)
    report = check.check_project(tmp_path)
    assert report.ok
    assert not report.warnings
    assert report.stats["locales"] == 1
    assert report.stats["text_keys"] == 1


def test_check_rejects_duplicate_json_keys_and_bad_markup(tmp_path):
    _scaffold_project(tmp_path)
    (tmp_path / "game" / "data" / "extra.json").write_text('{"a": 1, "a": 2}\n', encoding="utf-8")
    (tmp_path / "game" / "data" / "text" / "ja.json").write_text(
        json.dumps({"bad": "[b]unclosed"}), encoding="utf-8"
    )
    report = check.check_project(tmp_path)
    assert not report.ok
    assert any("duplicate JSON key" in e for e in report.errors)
    assert any("unclosed [b]" in e for e in report.errors)


def test_check_cross_locale_missing_error_and_placeholder_warning(tmp_path):
    _scaffold_project(tmp_path)
    (tmp_path / "game" / "data" / "text" / "ja.json").write_text(
        json.dumps({"a": "[name]、[name]ってば！", "b": "二行目"}, ensure_ascii=False),
        encoding="utf-8",
    )
    # Placeholder count differs (warning, not error), and key `b` is missing (error).
    (tmp_path / "game" / "data" / "text" / "ko.json").write_text(
        json.dumps({"a": "[name], 일어나!"}, ensure_ascii=False),
        encoding="utf-8",
    )
    report = check.check_project(tmp_path, default_locale="ja")
    assert not report.ok
    assert any("missing or empty text id 'b'" in e for e in report.errors)
    assert any("placeholder counts differ" in w for w in report.warnings)


def test_check_optional_manifest_and_original_leak(tmp_path):
    _scaffold_project(tmp_path)
    (tmp_path / "game" / "assets" / "bg.png").write_bytes(b"png")
    (tmp_path / "game" / "data" / "manifest.json").write_text(
        json.dumps({
            "images": {
                "ok": "res://game/assets/bg.png",
                "missing": "res://game/assets/nope.png",
                "sidecar": "res://game/assets/bg.png.import",
            }
        }),
        encoding="utf-8",
    )
    (tmp_path / "game" / "assets" / "bg.png.import").write_text("import", encoding="utf-8")
    (tmp_path / "game" / "main.gd").write_text('var p = "res://original/data.xp3"\n', encoding="utf-8")
    report = check.check_project(tmp_path)
    assert not report.ok
    assert any("missing asset file" in e for e in report.errors)
    assert any("sidecar file" in e for e in report.errors)
    assert any("res://original/" in e for e in report.errors)


def test_markup_size_tag_validation():
    info = markup.inspect("[size=36][ruby=おおきい]大きい[/ruby][/size][w=200][wc]")
    assert info.pauses["w"] == 1
    assert info.pauses["wc"] == 1
    try:
        markup.inspect("[size=abc]nope[/size]")
    except ValueError as exc:
        assert "invalid size" in str(exc)
    else:
        raise AssertionError("expected invalid size error")
