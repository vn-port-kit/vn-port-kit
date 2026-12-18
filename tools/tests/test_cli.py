"""Tests for the slim vnkit command line interface."""

from __future__ import annotations

import csv
import json
import os
import subprocess
import sys
from pathlib import Path

from vnkit.cli import main as cli_main
from vnkit.imagediff import write_png_rgba


def _write_text_data(data_dir: Path) -> None:
    (data_dir / "text").mkdir(parents=True, exist_ok=True)
    (data_dir / "text" / "ja.json").write_text(
        json.dumps({"t_0001": "こんにちは", "t_0002": "さようなら"}, ensure_ascii=False),
        encoding="utf-8",
    )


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
    _write_text_data(out)
    sheet = tmp_path / "sheet.csv"
    assert cli_main(["text", "export-csv", "--data", str(out), "--out", str(sheet)]) == 0
    exported = capsys.readouterr().out
    assert "exported ->" in exported and "ja: 2" in exported
    with sheet.open(encoding="utf-8", newline="") as fh:
        rows = list(csv.reader(fh))
    assert rows[0] == ["id", "ja", "note"]
    with sheet.open("w", encoding="utf-8", newline="") as fh:
        writer = csv.writer(fh)
        writer.writerow(["id", "ja", "ko", "note"])
        for row in rows[1:]:
            writer.writerow([row[0], row[1], "안녕하세요" if row[0] == "t_0001" else "", row[2]])
    assert cli_main(["text", "import-csv", str(sheet), "--data", str(out)]) == 0
    assert "ko: 1 cells updated" in capsys.readouterr().out
    ko = json.loads((out / "text" / "ko.json").read_text(encoding="utf-8"))
    assert ko["t_0001"] == "안녕하세요"


def test_check_cli_reports_ok_and_errors(tmp_path, capsys):
    root = tmp_path / "project"
    (root / "game" / "data" / "text").mkdir(parents=True)
    (root / "project.godot").write_text('[application]\nrun/main_scene="res://game/main.tscn"\n', encoding="utf-8")
    (root / "game" / "main.tscn").write_text("[gd_scene format=3]\n", encoding="utf-8")
    (root / "game" / "data" / "text" / "ja.json").write_text(json.dumps({"t_0001": "hello"}), encoding="utf-8")

    assert cli_main(["check", "--root", str(root)]) == 0
    assert "check ok" in capsys.readouterr().out

    (root / "game" / "data" / "text" / "ko.json").write_text("{}", encoding="utf-8")
    assert cli_main(["check", "--root", str(root)]) == 1
    captured = capsys.readouterr()
    assert "check failed" in captured.out
    assert "missing or empty text id 't_0001'" in captured.err


def test_inspect_image_cli(tmp_path, capsys):
    blank = tmp_path / "blank.png"
    rich = tmp_path / "rich.png"
    write_png_rgba(blank, 2, 2, bytes([0, 0, 0, 255] * 4))
    write_png_rgba(rich, 2, 2, bytes([10, 20, 30, 255, 200, 100, 50, 255, 0, 0, 0, 255, 255, 255, 255, 255]))
    assert cli_main(["inspect-image", str(blank), "--json"]) == 1
    assert json.loads(capsys.readouterr().out)["is_blank"] is True
    assert cli_main(["inspect-image", str(rich), "--json"]) == 0
    assert json.loads(capsys.readouterr().out)["ok"] is True


def test_module_entry_point_runs(tmp_path):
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
        ("", 1),
        ("PortKit smoke: OK (1 cases)", 0),
        ("SCRIPT ERROR: broken\nPortKit smoke: OK (1 cases)", 1),
    ]:
        result = subprocess.run(
            [sys.executable, str(wrapper), "smoke", sys.executable, "-c", f"print({output!r})"],
            capture_output=True, timeout=10,
            env={**os.environ, "PORT_SMOKE_TIMEOUT": ""},
        )
        assert result.returncode == expected
