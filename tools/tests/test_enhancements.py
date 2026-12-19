"""Tests for fontcheck fonts.json scoping, UI region slice/reassemble, artifact inspection, and asset audit."""

from __future__ import annotations

import json
import struct
from pathlib import Path

from vnkit import assetcheck, fontcheck, imagediff, uiassets
from vnkit.cli import main as cli_main


def _build_minimal_ttf(ranges: list[tuple[int, int]]) -> bytes:
    segs = sorted(ranges) + [(0xFFFF, 0xFFFF)]
    seg_count = len(segs)
    end_codes = struct.pack(f">{seg_count}H", *(e for _, e in segs))
    start_codes = struct.pack(f">{seg_count}H", *(s for s, _ in segs))
    id_deltas = struct.pack(f">{seg_count}h", *([1] * seg_count))
    id_range_offsets = struct.pack(f">{seg_count}H", *([0] * seg_count))
    body = end_codes + struct.pack(">H", 0) + start_codes + id_deltas + id_range_offsets
    sub = struct.pack(">HHHHHHH", 4, 14 + len(body), 0, seg_count * 2, 0, 0, 0) + body
    cmap_table = struct.pack(">HH", 0, 1) + struct.pack(">HHI", 3, 1, 12) + sub
    sfnt_header = struct.pack(">4sHHHH", b"\x00\x01\x00\x00", 1, 16, 0, 0)
    table_record = struct.pack(">4sIII", b"cmap", 0, 28, len(cmap_table))
    return sfnt_header + table_record + cmap_table


def test_fontcheck_fonts_json_ui_scope_and_system_fallback(tmp_path: Path) -> None:
    fonts_dir = tmp_path / "fonts"
    fonts_dir.mkdir()
    # Hangul-only UI font (missing Japanese kanji and Korean body-only chars).
    (fonts_dir / "Jua.ttf").write_bytes(_build_minimal_ttf([(0xAC00, 0xAC10), (0x0041, 0x005A)]))
    (fonts_dir / "fonts.json").write_text(
        json.dumps({
            "allow_system_fallback": ["ja"],
            "fonts": {
                "Jua.ttf": {
                    "locales": ["ko"],
                    "scope": "ui",
                    "key_prefixes": ["ui_"],
                }
            },
        }),
        encoding="utf-8",
    )
    tables = {
        "ja": {"line_1": "漢字テスト"},
        "ko": {"ui_ok": "가각", "line_body": "한글본문"},
    }
    report = fontcheck.check_font_coverage(tables, fonts_dir)
    assert report.ok
    assert "ja" in report.skipped_locales
    assert "ko" in report.fonts_by_locale

    # If a UI-prefixed key contains an uncovered character, it still fails.
    tables_bad = {
        "ja": {"line_1": "漢字テスト"},
        "ko": {"ui_bad": "가한", "line_body": "한글본문"},
    }
    report_bad = fontcheck.check_font_coverage(tables_bad, fonts_dir)
    assert not report_bad.ok
    assert "ko" in report_bad.missing_by_locale


def test_fontcheck_ui_only_without_prefixes_skips_full_dialogue(tmp_path: Path) -> None:
    fonts_dir = tmp_path / "fonts"
    fonts_dir.mkdir()
    (fonts_dir / "Display.ttf").write_bytes(_build_minimal_ttf([(0x0041, 0x005A)]))
    (fonts_dir / "fonts.json").write_text(
        json.dumps({"fonts": {"Display.ttf": {"scope": "ui"}}}),
        encoding="utf-8",
    )
    report = fontcheck.check_font_coverage({"ko": {"line_1": "안녕하세요"}}, fonts_dir)
    assert report.ok
    assert "ko" in report.skipped_locales


def test_ui_slice_and_reassemble_with_resize_and_alpha_mask(tmp_path: Path) -> None:
    w, h = 24, 16
    rgba = bytearray(w * h * 4)
    for y in range(h):
        for x in range(w):
            off = (y * w + x) * 4
            rgba[off:off + 4] = bytes([10, 20, 30, 0 if x == 4 else 255])
    src_png = tmp_path / "atlas.png"
    imagediff.write_png_rgba(src_png, w, h, bytes(rgba))

    spec_path = tmp_path / "regions.json"
    spec_path.write_text(
        json.dumps({
            "regions": [
                {"name": "btn_ok", "x": 4, "y": 2, "w": 8, "h": 6, "preserve_alpha_mask": True},
                {"name": "opt_missing", "x": 12, "y": 2, "w": 4, "h": 4, "optional": True},
            ]
        }),
        encoding="utf-8",
    )
    crops_dir = tmp_path / "crops"
    sliced = uiassets.slice_ui_regions(src_png, spec_path, crops_dir)
    assert sliced["count"] == 2
    cw, ch, _ = imagediff.decode_png_rgba(crops_dir / "btn_ok.png")
    assert (cw, ch) == (8, 6)

    # Simulate an AI-edited crop returned at 2x resolution (16x12) with solid red + full alpha.
    edits_dir = tmp_path / "edits"
    edits_dir.mkdir()
    edit_rgba = bytes([240, 10, 10, 255] * (16 * 12))
    imagediff.write_png_rgba(edits_dir / "btn_ok.png", 16, 12, edit_rgba)

    out_png = tmp_path / "atlas_ko.png"
    res = uiassets.reassemble_ui_regions(src_png, spec_path, edits_dir, out_png)
    assert (res["width"], res["height"]) == (w, h)
    assert len(res["applied"]) == 1
    assert res["applied"][0]["resized"] is True
    assert res["skipped"] == ["opt_missing"]

    ow, oh, out_rgba = imagediff.decode_png_rgba(out_png)
    assert (ow, oh) == (w, h)
    # Inside region at x=4 (transparent in original): alpha preserved as 0!
    p_trans = (2 * w + 4) * 4
    assert out_rgba[p_trans + 3] == 0
    # Inside region at x=5 (opaque in original): red applied!
    p_red = (2 * w + 5) * 4
    assert out_rgba[p_red] == 240 and out_rgba[p_red + 3] == 255
    # Outside region at x=0: untouched original pixel!
    assert list(out_rgba[0:4]) == [10, 20, 30, 255]


def test_inspect_png_artifact_detection(tmp_path: Path) -> None:
    w, h = 64, 32
    # Clean gradient image should pass without artifact warnings.
    clean = bytearray(w * h * 4)
    for y in range(h):
        for x in range(w):
            off = (y * w + x) * 4
            clean[off:off + 4] = bytes([(x * 4) % 256, (y * 8) % 256, 128, 255])
    clean_png = tmp_path / "clean.png"
    imagediff.write_png_rgba(clean_png, w, h, bytes(clean))
    clean_info = imagediff.inspect_png(clean_png, check_artifacts=True)
    assert not clean_info["is_blank"]
    assert clean_info["artifact_warnings"] == []

    # Alternating stripe image should trigger artifact warning.
    striped = bytearray(w * h * 4)
    for y in range(h):
        col = bytes([250, 250, 250, 255]) if (y % 2 == 0) else bytes([10, 10, 10, 255])
        for x in range(w):
            off = (y * w + x) * 4
            striped[off:off + 4] = col
    striped_png = tmp_path / "striped.png"
    imagediff.write_png_rgba(striped_png, w, h, bytes(striped))
    striped_info = imagediff.inspect_png(striped_png, check_artifacts=True)
    assert striped_info["artifact_warnings"]


def test_assets_audit_and_cli_commands(tmp_path: Path, capsys) -> None:
    assets_dir = tmp_path / "game" / "assets"
    (assets_dir / "bg").mkdir(parents=True)
    (assets_dir / "voice").mkdir(parents=True)
    (assets_dir / "bg" / "used_bg.png").write_bytes(b"x" * 200)
    (assets_dir / "voice" / "unused_clip.ogg").write_bytes(b"y" * 500)
    data_dir = tmp_path / "game" / "data"
    data_dir.mkdir(parents=True)
    (data_dir / "script.json").write_text('{"bg": "bg/used_bg.png"}', encoding="utf-8")

    report = assetcheck.audit_assets(tmp_path)
    assert report.total_files == 2
    assert report.total_bytes == 700
    assert report.by_category["voice"]["bytes"] == 500
    assert [u["path"] for u in report.unreferenced_candidates] == ["voice/unused_clip.ogg"]

    rc = cli_main(["assets", "audit", "--root", str(tmp_path), "--json"])
    assert rc == 0
    payload = json.loads(capsys.readouterr().out)
    assert payload["ok"] is True
    assert payload["total_files"] == 2
