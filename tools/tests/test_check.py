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


def test_check_reports_non_utf8_and_resolves_uid_main_scene(tmp_path):
    _scaffold_project(tmp_path)
    (tmp_path / "game" / "legacy.gd").write_bytes(b"\x82\xa0\xff")
    report = check.check_project(tmp_path)
    assert not report.ok
    assert any("not valid UTF-8" in e for e in report.errors)

    (tmp_path / "game" / "legacy.gd").unlink()
    (tmp_path / "game" / "main.tscn").write_text('[gd_scene format=3 uid="uid://starter_scene"]\n', encoding="utf-8")
    (tmp_path / "project.godot").write_text('[application]\nrun/main_scene="uid://starter_scene"\n', encoding="utf-8")
    assert check.check_project(tmp_path).ok

    (tmp_path / "project.godot").write_text('[application]\nrun/main_scene="uid://missing_scene"\n', encoding="utf-8")
    missing = check.check_project(tmp_path)
    assert not missing.ok
    assert any("uid://missing_scene" in e for e in missing.errors)


def test_check_reports_both_variable_and_pause_warnings_and_nested_brackets(tmp_path):
    _scaffold_project(tmp_path)
    (tmp_path / "game" / "data" / "text" / "ja.json").write_text(
        json.dumps({"a": "[a [b][name][/b]][w=200]"}, ensure_ascii=False),
        encoding="utf-8",
    )
    (tmp_path / "game" / "data" / "text" / "ko.json").write_text(
        json.dumps({"a": "[a [b]안녕[/b]]"}, ensure_ascii=False),
        encoding="utf-8",
    )
    report = check.check_project(tmp_path, default_locale="ja")
    assert report.ok
    assert any("placeholder counts differ" in w for w in report.warnings)
    assert any("pause tags differ" in w for w in report.warnings)
    assert markup.inspect("[a [b]c[/b]]").variables == {}


def test_check_warns_on_non_ascii_macos_export_and_suspicious_chars_and_ui_errors(tmp_path):
    from vnkit import imagediff

    _scaffold_project(tmp_path)
    (tmp_path / "export_presets.cfg").write_text(
        '[preset.0]\nname="macOS"\nplatform="macOS"\nexport_path="build/macos/한글게임.zip"\n'
        '[preset.0.options]\napplication/bundle_identifier="dev.test.한글"\n',
        encoding="utf-8",
    )
    (tmp_path / "game" / "data" / "text" / "ja.json").write_text(
        json.dumps({"a": "壊れた\ufffd文字"}, ensure_ascii=False),
        encoding="utf-8",
    )
    (tmp_path / "game" / "data" / "text" / "ko.json").write_text(
        json.dumps({"a": "정상 텍스트"}, ensure_ascii=False),
        encoding="utf-8",
    )
    # Add a mismatched localized UI override.
    ui_ja = tmp_path / "game" / "assets" / "ui" / "ja" / "btn.png"
    ui_ko = tmp_path / "game" / "assets" / "ui" / "ko" / "btn.png"
    imagediff.write_png_rgba(ui_ja, 4, 4, bytes([10, 20, 30, 255] * 16))
    imagediff.write_png_rgba(ui_ko, 6, 4, bytes([10, 20, 30, 255] * 24))

    report = check.check_project(tmp_path, default_locale="ja")
    assert not report.ok
    assert any("non-ASCII" in w and "export_path" in w for w in report.warnings)
    assert any("bundle_identifier" in w for w in report.warnings)
    assert any("U+FFFD" in w for w in report.warnings)
    assert any("dimension mismatch" in e for e in report.errors)
    assert report.stats["ui_pairs"] == 1


def test_check_warns_on_non_ascii_project_config_name(tmp_path):
    _scaffold_project(tmp_path)
    (tmp_path / "project.godot").write_text(
        '[application]\nconfig/name="ぎゃるちぇん / Gal Change"\nrun/main_scene="res://game/main.tscn"\n',
        encoding="utf-8",
    )
    report = check.check_project(tmp_path)
    assert report.ok
    assert any("config/name" in w and "get_window().title" in w for w in report.warnings)

    (tmp_path / "project.godot").write_text(
        '[application]\nconfig/name="Gal Change"\nrun/main_scene="res://game/main.tscn"\n',
        encoding="utf-8",
    )
    clean = check.check_project(tmp_path)
    assert clean.ok
    assert not clean.warnings
