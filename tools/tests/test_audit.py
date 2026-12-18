"""Tests for the project audit (config + IR + text + manifest + assets)."""

from __future__ import annotations

import json
from pathlib import Path

from vnkit import audit, ir


def _write_project(root: Path, *, locale_extra: bool = True, speaker: str = "mio") -> None:
    (root / "game" / "data" / "scripts").mkdir(parents=True)
    (root / "game" / "data" / "text").mkdir(parents=True)
    (root / "game" / "assets" / "bg").mkdir(parents=True)
    (root / "game" / "assets" / "ui").mkdir(parents=True)
    (root / "game" / "assets" / "bg" / "room.png").write_bytes(b"png")
    (root / "game" / "assets" / "ui" / "title.jpg").write_bytes(b"jpg")
    (root / "game" / "title.tres").write_text(
        '[gd_resource type="Resource" script_class="VNConfig" load_steps=2 format=3]\n\n'
        '[ext_resource type="Script" path="res://addons/vnkit/core/vn_config.gd" id="1"]\n\n'
        '[resource]\n'
        'script = ExtResource("1")\n'
        'title = "Test"\n'
        'locales = PackedStringArray("ja", "ko")\n'
        'default_locale = "ja"\n'
        'default_script = "main"\n'
        'start_label = "start"\n'
        'data_root = "res://game/data"\n'
        'asset_root = "res://game/assets"\n'
        'title_background = "title"\n'
        'characters = {\n'
        '"mio": {\n'
        '"ja": "ミオ",\n'
        '"ko": "미오",\n'
        '},\n'
        '}\n'
        'ui_overrides = {\n'
        '"screen:title": "res://game/ui/title_screen.gd",\n'
        '}\n'
        'plugins_script = "res://game/gameplay/game_plugins.gd"\n',
        encoding="utf-8",
    )
    (root / "game" / "ui").mkdir(parents=True)
    (root / "game" / "ui" / "title_screen.gd").write_text("extends VNTitleScreen\n", encoding="utf-8")
    (root / "game" / "gameplay").mkdir(parents=True)
    (root / "game" / "gameplay" / "game_plugins.gd").write_text(
        'func register(ctx: VNContext) -> void:\n\tctx.register_plugin("mini", func(_a): pass)\n',
        encoding="utf-8",
    )
    ir.write_script(root / "game" / "data" / "scripts" / "main.vns", "main", [
        ir.instruction("label", name="start"),
        ir.instruction("bg", id="room"),
        ir.instruction("say", speaker=speaker, text="t_0001"),
        ir.instruction("plugin", id="mini"),
        ir.instruction("jump", target="end", script="epilogue"),
    ])
    ir.write_script(root / "game" / "data" / "scripts" / "epilogue.vns", "epilogue", [
        ir.instruction("label", name="end"),
        ir.instruction("end"),
    ])
    (root / "game" / "data" / "text" / "ja.json").write_text(
        json.dumps({"t_0001": "こんにちは"}, ensure_ascii=False), encoding="utf-8"
    )
    if locale_extra:
        (root / "game" / "data" / "text" / "ko.json").write_text(
            json.dumps({"t_0001": "안녕하세요"}, ensure_ascii=False), encoding="utf-8"
        )
    (root / "game" / "data" / "manifest.json").write_text(
        json.dumps({
            "version": 1,
            "images": {
                "bg/room": "res://game/assets/bg/room.png",
                "ui/title": "res://game/assets/ui/title.jpg",
            },
            "audio": {},
            "movies": {},
        }),
        encoding="utf-8",
    )


def _contract_assets(root: Path) -> None:
    """Adds the UI id table used by the audit to validate ui_overrides keys."""
    ids = root / "addons" / "vnkit" / "contracts"
    ids.mkdir(parents=True)
    (ids / "vn_ui_ids.gd").write_text(
        'const SCREEN_TITLE: String = "screen:title"\n'
        'const COMP_TEXTBOX: String = "component:textbox"\n',
        encoding="utf-8",
    )


def test_valid_project_passes_without_errors(tmp_path):
    _write_project(tmp_path)
    _contract_assets(tmp_path)
    report = audit.audit_project(tmp_path)
    assert report.errors == []
    assert report.stats["scripts"] == 2
    assert report.stats["locales"] == 2
    assert report.stats["text_ids"] == 1


def test_missing_text_translation_and_asset(tmp_path):
    _write_project(tmp_path)
    _contract_assets(tmp_path)
    (tmp_path / "game" / "data" / "text" / "ko.json").write_text("{}", encoding="utf-8")
    (tmp_path / "game" / "assets" / "bg" / "room.png").unlink()
    report = audit.audit_project(tmp_path)
    assert any("missing text id 't_0001'" in e and "ko" in e for e in report.errors)
    assert any("points to missing file" in e for e in report.errors)


def test_missing_locale_table_is_an_error(tmp_path):
    _write_project(tmp_path, locale_extra=False)
    _contract_assets(tmp_path)
    report = audit.audit_project(tmp_path)
    assert any("text[ko]" in e and "file not found" in e for e in report.errors)


def test_unknown_speaker_is_an_error(tmp_path):
    _write_project(tmp_path, speaker="ghost")
    _contract_assets(tmp_path)
    report = audit.audit_project(tmp_path)
    assert any("speaker id 'ghost'" in e for e in report.errors)


def test_cross_script_jump_target_is_checked(tmp_path):
    _write_project(tmp_path)
    _contract_assets(tmp_path)
    ir.write_script(tmp_path / "game" / "data" / "scripts" / "main.vns", "main", [
        ir.instruction("label", name="start"),
        ir.instruction("jump", target="missing", script="epilogue"),
    ])
    report = audit.audit_project(tmp_path)
    assert any("label 'missing' not found in script 'epilogue'" in e for e in report.errors)


def test_unresolved_asset_key_and_bad_ui_override(tmp_path):
    _write_project(tmp_path)
    _contract_assets(tmp_path)
    manifest = json.loads((tmp_path / "game" / "data" / "manifest.json").read_text(encoding="utf-8"))
    manifest["images"].pop("bg/room")
    (tmp_path / "game" / "data" / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
    (tmp_path / "game" / "ui" / "title_screen.gd").unlink()
    report = audit.audit_project(tmp_path)
    assert any("missing asset key 'bg/room'" in e for e in report.errors)
    assert any("config.ui_overrides['screen:title']" in e for e in report.errors)


def test_unknown_ui_override_id(tmp_path):
    _write_project(tmp_path)
    _contract_assets(tmp_path)
    cfg = tmp_path / "game" / "title.tres"
    cfg.write_text(
        cfg.read_text(encoding="utf-8").replace('"screen:title"', '"screen:nope"'),
        encoding="utf-8",
    )
    report = audit.audit_project(tmp_path)
    assert any("unknown UI id 'screen:nope'" in e for e in report.errors)


def test_plugin_registration_is_checked(tmp_path):
    _write_project(tmp_path)
    _contract_assets(tmp_path)
    (tmp_path / "game" / "gameplay" / "game_plugins.gd").write_text(
        "func register(ctx: VNContext) -> void:\n\tpass\n", encoding="utf-8"
    )
    report = audit.audit_project(tmp_path)
    assert report.errors == []
    assert any("plugin id 'mini'" in w for w in report.warnings)


def test_stale_and_missing_ui_keys_are_warnings(tmp_path):
    _write_project(tmp_path)
    _contract_assets(tmp_path)
    (tmp_path / "game" / "data" / "text" / "ja.json").write_text(
        json.dumps({"t_0001": "こんにちは", "t_9999": "stale"}, ensure_ascii=False), encoding="utf-8"
    )
    report = audit.audit_project(tmp_path)
    assert report.errors == []
    assert any("unreferenced key" in w and "t_9999" in w for w in report.warnings)


def test_reject_null_locale_bad_manifest_and_nonpackaged_assets(tmp_path):
    _write_project(tmp_path)
    data = tmp_path / "game/data"
    (data / "text/ja.json").write_text("null")
    manifest = json.loads((data / "manifest.json").read_text())
    manifest["version"] = 200
    manifest["images"]["bg/room"] = "user://missing.png"
    (data / "manifest.json").write_text(json.dumps(manifest))
    errors = audit.audit_project(tmp_path).errors
    for message in ("text[ja]", "version", "user://"):
        assert any(message in e for e in errors), errors


def test_custom_scene_modes_need_no_ir(tmp_path):
    _write_project(tmp_path)
    game = tmp_path / "game"
    for path in (game / "data/scripts").glob("*.vns"):
        path.unlink()
    (game / "world.tscn").write_text('[gd_scene format=3]\n[node name="World" type="Node"]')
    (game / "checks.json").write_text('{"day":{"input":{"days":2},"expect":{"coins":8}}}')
    for mode in ("C", "D"):
        if mode == "D":
            (game / "data/manifest.json").unlink()
        (game / "title.tres").write_text(
            f'[resource]\nport_mode = "{mode}"\nentry_scene = "res://game/world.tscn"\n'
            'checks_path = "res://game/checks.json"\n'
        )
        report = audit.audit_project(tmp_path)
        assert report.ok and not report.warnings, report
    (game / "world.tscn").unlink()
    (game / "checks.json").write_text('{"day":{"expect":{}}}')
    errors = audit.audit_project(tmp_path).errors
    assert any("entry_scene" in e for e in errors)
    assert any("expect" in e for e in errors)


def test_duplicate_case_and_divergent_launch_config(tmp_path):
    _write_project(tmp_path)
    with (tmp_path / "game/title.tres").open("a") as file:
        file.write('checks_path = "res://game/checks.json"\n')
    (tmp_path / "game/checks.json").write_text('{"a":{"expect":{"x":1}},"a":{"expect":{"x":2}}}')
    (tmp_path / "project.godot").write_text('[vnkit]\nconfig_path="res://game/other.tres"')
    errors = str(audit.audit_project(tmp_path).errors)
    assert "duplicate" in errors and "config_path" in errors


def test_locale_controls_and_empty_scene_table(tmp_path):
    _write_project(tmp_path)
    def put(locale, text):
        (tmp_path / f"game/data/text/{locale}.json").write_text(json.dumps({"t_0001": text} if text else {}))
    # Ruby, line breaks and formatting order may legitimately differ across locales.
    put("ja", r"\[br] [ruby=ほし]星[/ruby]と[name]と[var=a][br][w=300][b]A[/b][wc]")
    put("ko", "[b]B[/b] [var=a]와 [var=name][w=300][wc]")
    report = audit.audit_project(tmp_path)
    assert report.ok, report.errors
    assert not any("pause tags" in w for w in report.warnings)

    # Dropped or extra pause tags warn without blocking valid localization.
    put("ko", "[var=a]와 [name]")
    report = audit.audit_project(tmp_path)
    assert report.ok, report.errors
    assert any("pause tags differ" in w for w in report.warnings)

    # Missing variables or broken markup nesting remain hard errors.
    for bad in ("short", "[name][var=a][w=300][b]B[wc]", "[name][var=a][ruby=]X[/ruby]"):
        put("ko", bad)
        assert "markup" in str(audit.audit_project(tmp_path).errors)

    put("ko", "")
    (tmp_path / "game/world.tscn").touch()
    (tmp_path / "game/checks.json").write_text('{"a":{"expect":{"x":1}}}')
    with (tmp_path / "game/title.tres").open("a") as file:
        file.write('port_mode = "C"\nentry_scene = "res://game/world.tscn"\nchecks_path = "res://game/checks.json"\n')
    assert "t_0001" in str(audit.audit_project(tmp_path).errors)
