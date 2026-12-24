"""Tests for `vnkit layout audit`, `annotate`, and `crops`."""

from __future__ import annotations

import json
from pathlib import Path

from vnkit import imagediff, layoutcheck
from vnkit.cli import main as cli_main


def _write_json(path: Path, data: dict) -> Path:
    path.write_text(json.dumps(data, indent=2), encoding="utf-8")
    return path


def _make_canvas_png(path: Path, w: int = 320, h: int = 180, color: tuple[int, int, int, int] = (20, 24, 36, 255)) -> Path:
    imagediff.write_png_rgba(path, w, h, bytes(color) * (w * h))
    return path


def test_layout_audit_passes_on_matching_spec(tmp_path, capsys):
    layout = _write_json(tmp_path / "title.layout.json", {
        "viewport": [320, 180],
        "root": "Title",
        "nodes": [
            {"name": "Title", "path": "Title", "class": "Control", "rect": [0, 0, 320, 180], "interactive": False},
            {
                "name": "BtnStart",
                "path": "Buttons/BtnStart",
                "class": "TextureButton",
                "rect": [40, 80, 100, 30],
                "texture_size": [100, 30],
                "interactive": True,
            },
            {
                "name": "BtnLoad",
                "path": "Buttons/BtnLoad",
                "class": "TextureButton",
                "rect": [40, 120, 100, 30],
                "texture_size": [100, 30],
                "interactive": True,
            },
        ],
    })
    spec = _write_json(tmp_path / "ui_layout.json", {
        "viewport": [320, 180],
        "screens": {
            "title": {
                "elements": [
                    {"name": "BtnStart", "rect": [40, 80, 100, 30], "source": "extracted"},
                    {"path": "Buttons/BtnLoad", "x": 40, "y": 120, "w": 100, "h": 30, "source": "extracted"},
                ]
            }
        },
    })

    rc = cli_main([
        "layout", "audit", str(layout),
        "--spec", str(spec),
        "--screen", "title",
        "--tolerance", "1",
        "--json",
    ])
    assert rc == 0
    out = json.loads(capsys.readouterr().out)
    assert out["ok"] is True
    assert out["spec_checked"] == 2
    assert out["errors"] == []
    assert out["warnings"] == []


def test_layout_audit_detects_drift_oob_overlap_and_distortion(tmp_path, capsys):
    layout = _write_json(tmp_path / "title.layout.json", {
        "viewport": [320, 180],
        "root": "Title",
        "nodes": [
            {
                "name": "BtnStart",
                "path": "BtnStart",
                "class": "TextureButton",
                "rect": [55, 80, 100, 30],  # +15px X drift vs spec
                "texture_size": [100, 30],
                "interactive": True,
            },
            {
                "name": "BtnOverlap",
                "path": "BtnOverlap",
                "class": "TextureButton",
                "rect": [100, 90, 100, 30],  # overlaps BtnStart
                "texture_size": [100, 60],   # aspect ratio distorted (100x30 vs 100x60)
                "interactive": True,
            },
            {
                "name": "BtnOffscreen",
                "path": "BtnOffscreen",
                "class": "TextureButton",
                "rect": [260, 160, 100, 30],  # exceeds 320x180 viewport
                "texture_size": [100, 30],
                "interactive": True,
            },
        ],
    })
    spec = _write_json(tmp_path / "ui_layout.json", {
        "viewport": [320, 180],
        "elements": [
            {"name": "BtnStart", "rect": [40, 80, 100, 30]},
            {"name": "BtnMissing", "rect": [40, 140, 100, 30]},
        ],
    })

    rc = cli_main(["layout", "audit", str(layout), "--spec", str(spec), "--tolerance", "2", "--json"])
    assert rc == 1
    out = json.loads(capsys.readouterr().out)
    assert out["ok"] is False
    error_kinds = {e["kind"] for e in out["errors"]}
    warning_kinds = {w["kind"] for w in out["warnings"]}
    assert "spec_mismatch" in error_kinds
    assert "missing_spec" in error_kinds
    assert "out_of_bounds" in error_kinds
    assert "interactive_overlap" in error_kinds
    assert "aspect_distortion" in warning_kinds

    mismatch = next(e for e in out["errors"] if e["kind"] == "spec_mismatch")
    assert mismatch["delta"] == [15.0, 0.0, 0.0, 0.0]


def test_layout_annotate_and_crops_with_and_without_ref(tmp_path, capsys):
    img = _make_canvas_png(tmp_path / "title.png", 320, 180)
    ref = _make_canvas_png(tmp_path / "ref.png", 320, 180, (20, 24, 36, 255))
    layout = _write_json(tmp_path / "title.layout.json", {
        "viewport": [320, 180],
        "root": "Title",
        "nodes": [
            {"name": "Bg", "path": "Bg", "class": "TextureRect", "rect": [0, 0, 320, 180], "interactive": False},
            {"name": "BtnStart", "path": "BtnStart", "class": "TextureButton", "rect": [48, 84, 96, 28], "interactive": True},
        ],
    })
    spec = _write_json(tmp_path / "spec.json", {
        "viewport": [320, 180],
        "elements": [{"name": "BtnStart", "rect": [40, 84, 96, 28]}],
    })

    annotated = tmp_path / "title.annotated.png"
    rc = cli_main([
        "layout", "annotate", str(img), str(layout),
        "--spec", str(spec),
        "--out", str(annotated),
        "--json",
    ])
    assert rc == 0
    ann = json.loads(capsys.readouterr().out)
    assert ann["boxes_drawn"] >= 1
    assert ann["spec_boxes_drawn"] == 1
    assert ann["errors"] == 1
    assert annotated.is_file()
    aw, ah, _ = imagediff.decode_png_rgba(annotated)
    assert (aw, ah) == (320, 180)

    # Single-mode zoomed crops
    crops_dir = tmp_path / "crops"
    rc = cli_main([
        "layout", "crops", str(img), str(layout),
        "--out-dir", str(crops_dir),
        "--scale", "2",
        "--json",
    ])
    assert rc == 0
    cr = json.loads(capsys.readouterr().out)
    assert cr["count"] == 1
    assert Path(cr["crops"][0]["file"]).is_file()
    assert (crops_dir / "manifest.json").is_file()

    # Ref side-by-side zoomed crops
    crops_ref_dir = tmp_path / "crops_ref"
    rc = cli_main([
        "layout", "crops", str(img), str(layout),
        "--ref", str(ref),
        "--out-dir", str(crops_ref_dir),
        "--scale", "2",
        "--json",
    ])
    assert rc == 0
    cr_ref = json.loads(capsys.readouterr().out)
    assert cr_ref["count"] == 1
    assert cr_ref["crops"][0]["mae"] == 0.0
    assert Path(cr_ref["crops"][0]["file"]).is_file()
