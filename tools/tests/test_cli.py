"""Tests for the vnkit command line interface."""

from __future__ import annotations

import csv
import json
import subprocess
import sys
from pathlib import Path

from vnkit import ir
from vnkit.cli import main as cli_main


def _write_data(data_dir: Path) -> None:
    scripts = data_dir / "scripts"
    scripts.mkdir(parents=True, exist_ok=True)
    doc = ir.document("main", [
        ir.instruction("label", name="start"),
        ir.instruction("say", speaker="mio", text="t_0001"),
        ir.instruction("say", text="t_0002"),
        ir.instruction("end"),
    ], source="test")
    ir.write_script(scripts / "main.vns", "main", doc["instructions"], source="test")
    (data_dir / "text").mkdir(parents=True, exist_ok=True)
    (data_dir / "text" / "ja.json").write_text(
        json.dumps({"t_0001": "こんにちは", "t_0002": "さようなら"}, ensure_ascii=False),
        encoding="utf-8",
    )


def test_validate_ir_cli(tmp_path, capsys):
    out = tmp_path / "data"
    _write_data(out)
    assert cli_main(["validate-ir", str(out / "scripts")]) == 0
    assert capsys.readouterr().out.startswith("ok")
    # A broken script makes the command exit with 1 and prints the errors.
    (out / "scripts" / "broken.vns").write_text(json.dumps({
        "ir_version": ir.IR_VERSION, "script_id": "broken",
        "instructions": [{"op": "jump", "target": "nowhere"}],
    }), encoding="utf-8")
    assert cli_main(["validate-ir", str(out / "scripts")]) == 1
    captured = capsys.readouterr()
    assert "FAIL" in captured.out and "unknown label 'nowhere'" in captured.out
    # A folder without .vns files fails cleanly.
    empty = tmp_path / "empty"
    empty.mkdir()
    assert cli_main(["validate-ir", str(empty)]) == 1
    assert "no .vns files" in capsys.readouterr().err


def test_pack_extract_xp3_cli(tmp_path, capsys):
    src = tmp_path / "src"
    (src / "scenario").mkdir(parents=True)
    (src / "scenario" / "main.ks").write_text("*start\n@end\n", encoding="utf-8")
    (src / "assets").mkdir()
    (src / "assets" / "note.txt").write_text("hello", encoding="utf-8")
    archive = tmp_path / "game.xp3"
    assert cli_main(["pack-xp3", str(src), str(archive), "--no-compress"]) == 0
    assert "packed 2 files" in capsys.readouterr().out
    extracted = tmp_path / "extracted"
    assert cli_main(["extract-xp3", str(archive), str(extracted)]) == 0
    assert "extracted 2 files" in capsys.readouterr().out
    assert (extracted / "scenario" / "main.ks").exists()
    bad = tmp_path / "bad.xp3"
    bad.write_bytes(b"garbage")
    assert cli_main(["extract-xp3", str(bad), str(tmp_path / "x")]) == 1
    assert "error:" in capsys.readouterr().err


def test_text_export_import_cli(tmp_path, capsys):
    out = tmp_path / "data"
    _write_data(out)
    sheet = tmp_path / "sheet.csv"
    assert cli_main(["text", "export-csv", "--data", str(out), "--out", str(sheet)]) == 0
    exported = capsys.readouterr().out
    assert "exported ->" in exported and "ja: 2" in exported
    with sheet.open(encoding="utf-8", newline="") as fh:
        rows = list(csv.reader(fh))
    assert rows[0] == ["id", "ja", "note"]
    # Add a Korean column and import it.
    with sheet.open("w", encoding="utf-8", newline="") as fh:
        writer = csv.writer(fh)
        writer.writerow(["id", "ja", "ko", "note"])
        for row in rows[1:]:
            writer.writerow([row[0], row[1], "안녕하세요" if row[0] == "t_0001" else "", row[2]])
    assert cli_main(["text", "import-csv", str(sheet), "--data", str(out)]) == 0
    assert "ko: 1 cells updated" in capsys.readouterr().out
    ko = json.loads((out / "text" / "ko.json").read_text(encoding="utf-8"))
    assert ko["t_0001"] == "안녕하세요"


def test_audit_cli_reports_errors_and_success(tmp_path, capsys):
    root = tmp_path / "project"
    (root / "game" / "data" / "scripts").mkdir(parents=True)
    (root / "game" / "data" / "text").mkdir(parents=True)
    (root / "game" / "title.tres").write_text(
        '[gd_resource type="Resource" script_class="VNConfig" load_steps=2 format=3]\n\n'
        '[ext_resource type="Script" path="res://addons/vnkit/core/vn_config.gd" id="1"]\n\n'
        '[resource]\n'
        'script = ExtResource("1")\n'
        'title = "T"\n'
        'locales = PackedStringArray("ja")\n'
        'default_locale = "ja"\n'
        'default_script = "main"\n'
        'start_label = "start"\n'
        'data_root = "res://game/data"\n'
        'asset_root = "res://game/assets"\n'
        'characters = {}\n'
        'ui_overrides = {}\n'
        'plugins_script = ""\n',
        encoding="utf-8",
    )
    ir.write_script(root / "game" / "data" / "scripts" / "main.vns", "main", [
        ir.instruction("label", name="start"),
        ir.instruction("say", text="t_0001"),
        ir.instruction("end"),
    ])
    (root / "game" / "data" / "text" / "ja.json").write_text(
        json.dumps({"t_0001": "hello"}), encoding="utf-8"
    )
    (root / "game" / "data" / "manifest.json").write_text(
        json.dumps({"version": 1, "images": {}, "audio": {}, "movies": {}}), encoding="utf-8"
    )
    assert cli_main(["audit", "--root", str(root)]) == 0
    assert "audit ok" in capsys.readouterr().out
    # Remove the text file: the audit must fail with a clear error.
    (root / "game" / "data" / "text" / "ja.json").write_text("{}", encoding="utf-8")
    assert cli_main(["audit", "--root", str(root)]) == 1
    captured = capsys.readouterr()
    assert "audit failed" in captured.out
    assert "missing text id 't_0001'" in captured.err


def test_module_entry_point_runs(tmp_path):
    # `python -m vnkit --version` works as an installed console script would.
    result = subprocess.run(
        [sys.executable, "-m", "vnkit", "--version"], capture_output=True, text=True, check=False,
        cwd=str(tmp_path),
        env={"PYTHONPATH": str(Path(__file__).resolve().parents[1])},
    )
    assert result.returncode == 0
    assert result.stdout.strip().startswith("vnkit ")


def test_godot_wrapper_checks_success_marker_and_script_errors():
    wrapper = Path(__file__).resolve().parents[2] / "scripts/check_godot.py"
    for output, expected in [
        ("", 1), ("VNKit smoke test: OK (1 cases)", 0),
        ("SCRIPT ERROR: broken\nVNKit smoke test: OK (1 cases)", 1),
    ]:
        result = subprocess.run(
            [sys.executable, str(wrapper), "smoke", sys.executable, "-c", f"print({output!r})"],
            capture_output=True, timeout=10,
        )
        assert result.returncode == expected
