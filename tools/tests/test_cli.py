"""Tests for the vnkit command line interface."""

from __future__ import annotations

import csv
import json
import subprocess
import sys

from vnkit import cli, ir
from vnkit.adapters import kirikiri


def _write_source(src):
    (src / "scenario").mkdir(parents=True, exist_ok=True)
    (src / "scenario" / "main.ks").write_text(
        '@define id="ch_01" text="第一章"\n*start\n@chapter text="ch_01"\n#mio\nこんにちは\n@end\n',
        encoding="utf-8",
    )
    (src / "assets" / "bg").mkdir(parents=True, exist_ok=True)
    (src / "assets" / "bg" / "room.png").write_bytes(b"png")
    return src


def test_build_kirikiri_cli(tmp_path, capsys):
    src = _write_source(tmp_path / "src")
    out = tmp_path / "data"
    code = cli.main(["build-kirikiri", str(src), "--out", str(out)])
    captured = capsys.readouterr()
    assert code == 0
    assert "scripts: main" in captured.out
    assert "text ids: 2" in captured.out
    assert "images=1" in captured.out
    assert (out / "scripts" / "main.vns").exists()
    assert (out / "manifest.json").exists()
    # Without a source or --xp3 the CLI reports a usage error.
    assert cli.main(["build-kirikiri", "--out", str(out)]) == 2
    assert "provide a source folder or --xp3" in capsys.readouterr().err


def test_build_kirikiri_from_xp3_cli(tmp_path, capsys):
    src = _write_source(tmp_path / "src")
    archive = tmp_path / "game.xp3"
    assert cli.main(["pack-xp3", str(src), str(archive)]) == 0
    assert "packed 2 files" in capsys.readouterr().out
    out = tmp_path / "data"
    assert cli.main(["build-kirikiri", "--xp3", str(archive), "--out", str(out)]) == 0
    assert "scripts: main" in capsys.readouterr().out
    extracted = tmp_path / "extracted"
    assert cli.main(["extract-xp3", str(archive), str(extracted)]) == 0
    assert "extracted 2 files" in capsys.readouterr().out
    assert (extracted / "scenario" / "main.ks").exists()


def test_pack_xp3_no_compress_and_errors(tmp_path, capsys):
    src = _write_source(tmp_path / "src")
    archive = tmp_path / "raw.xp3"
    assert cli.main(["pack-xp3", str(src), str(archive), "--no-compress"]) == 0
    capsys.readouterr()
    bad = tmp_path / "bad.xp3"
    bad.write_bytes(b"garbage")
    assert cli.main(["extract-xp3", str(bad), str(tmp_path / "x")]) == 1
    assert "error:" in capsys.readouterr().err


def test_text_export_import_cli(tmp_path, capsys):
    src = _write_source(tmp_path / "src")
    out = tmp_path / "data"
    assert cli.main(["build-kirikiri", str(src), "--out", str(out)]) == 0
    capsys.readouterr()
    sheet = tmp_path / "sheet.csv"
    assert cli.main(["text", "export-csv", "--data", str(out), "--out", str(sheet)]) == 0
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
    assert cli.main(["text", "import-csv", str(sheet), "--data", str(out)]) == 0
    assert "ko: 1 cells updated" in capsys.readouterr().out
    ko = json.loads((out / "text" / "ko.json").read_text(encoding="utf-8"))
    assert ko["t_0001"] == "안녕하세요"


def test_validate_ir_cli(tmp_path, capsys):
    src = _write_source(tmp_path / "src")
    out = tmp_path / "data"
    kirikiri.build(src, out)
    capsys.readouterr()
    assert cli.main(["validate-ir", str(out / "scripts")]) == 0
    assert capsys.readouterr().out.startswith("ok")
    # A broken script makes the command exit with 1 and prints the errors.
    (out / "scripts" / "broken.vns").write_text(json.dumps({
        "ir_version": ir.IR_VERSION, "script_id": "broken",
        "instructions": [{"op": "jump", "target": "nowhere"}],
    }), encoding="utf-8")
    assert cli.main(["validate-ir", str(out / "scripts")]) == 1
    captured = capsys.readouterr()
    assert "FAIL" in captured.out and "unknown label 'nowhere'" in captured.out
    # A folder without .vns files fails cleanly.
    empty = tmp_path / "empty"
    empty.mkdir()
    assert cli.main(["validate-ir", str(empty)]) == 1
    assert "no .vns files" in capsys.readouterr().err


def test_module_entry_point_runs(tmp_path):
    # `python -m vnkit --version` works as an installed console script would.
    result = subprocess.run(
        [sys.executable, "-m", "vnkit", "--version"], capture_output=True, text=True, check=False,
        cwd=str(tmp_path),
        env={"PYTHONPATH": str(__import__("pathlib").Path(__file__).resolve().parents[1])},
    )
    assert result.returncode == 0
    assert result.stdout.strip().startswith("vnkit ")
