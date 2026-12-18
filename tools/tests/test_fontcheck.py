"""Tests for zero-dependency bundled TTF/OTF/TTC cmap coverage and suspicious-char checks."""

from __future__ import annotations

import json
import struct
from pathlib import Path

from vnkit import fontcheck, markup
from vnkit.cli import main as cli_main


def _build_cmap_format4(ranges: list[tuple[int, int]]) -> bytes:
    """Builds a minimal valid cmap Format 4 subtable covering inclusive BMP `ranges`."""
    segs = sorted(ranges) + [(0xFFFF, 0xFFFF)]
    seg_count = len(segs)
    end_codes = struct.pack(f">{seg_count}H", *(e for _, e in segs))
    start_codes = struct.pack(f">{seg_count}H", *(s for s, _ in segs))
    # Map every codepoint in non-terminal segments to a non-zero glyph ID (delta=1 works unless cp==0xFFFF).
    deltas = []
    for s, e in segs:
        if s == 0xFFFF and e == 0xFFFF:
            deltas.append(1)
        else:
            deltas.append(1)
    id_deltas = struct.pack(f">{seg_count}h", *deltas)
    id_range_offsets = struct.pack(f">{seg_count}H", *([0] * seg_count))
    body = end_codes + struct.pack(">H", 0) + start_codes + id_deltas + id_range_offsets
    length = 14 + len(body)
    header = struct.pack(">HHHHHHH", 4, length, 0, seg_count * 2, 0, 0, 0)
    return header + body


def _build_cmap_format12(ranges: list[tuple[int, int]]) -> bytes:
    """Builds a minimal valid cmap Format 12 subtable covering full-Unicode `ranges`."""
    groups = bytearray()
    gid = 1
    for start, end in sorted(ranges):
        groups.extend(struct.pack(">III", start, end, gid))
        gid += (end - start + 1)
    length = 16 + len(groups)
    header = struct.pack(">HHIII", 12, 0, length, 0, len(ranges))
    return header + bytes(groups)


def _build_sfnt_with_cmap(subtables: list[tuple[int, int, bytes]]) -> bytes:
    """Packs one SFNT font containing only a `cmap` table."""
    cmap_header_size = 4 + 8 * len(subtables)
    records = bytearray()
    bodies = bytearray()
    rel_offset = cmap_header_size
    for plat, enc, sub in subtables:
        records.extend(struct.pack(">HHI", plat, enc, rel_offset))
        bodies.extend(sub)
        rel_offset += len(sub)
    cmap_table = struct.pack(">HH", 0, len(subtables)) + bytes(records) + bytes(bodies)
    sfnt_header = struct.pack(">4sHHHH", b"\x00\x01\x00\x00", 1, 16, 0, 0)
    table_offset = 12 + 16
    table_record = struct.pack(">4sIII", b"cmap", 0, table_offset, len(cmap_table))
    return sfnt_header + table_record + cmap_table


def _build_ttc(sfnt_cmaps: list[bytes]) -> bytes:
    """Builds a minimal TrueType Collection (`.ttc`) with multiple sub-fonts."""
    n = len(sfnt_cmaps)
    ttc_header_len = 12 + 4 * n
    sfnt_offsets: list[int] = []
    pos = ttc_header_len
    for _ in range(n):
        sfnt_offsets.append(pos)
        pos += 12 + 16  # header + 1 table record per font
    table_offsets: list[int] = []
    for cmap_blob in sfnt_cmaps:
        table_offsets.append(pos)
        pos += len(cmap_blob)

    out = bytearray()
    out.extend(struct.pack(">4sHHI", b"ttcf", 1, 0, n))
    out.extend(struct.pack(f">{n}I", *sfnt_offsets))
    for i, cmap_blob in enumerate(sfnt_cmaps):
        out.extend(struct.pack(">4sHHHH", b"\x00\x01\x00\x00", 1, 16, 0, 0))
        out.extend(struct.pack(">4sIII", b"cmap", 0, table_offsets[i], len(cmap_blob)))
    for cmap_blob in sfnt_cmaps:
        out.extend(cmap_blob)
    return bytes(out)


def test_read_font_codepoints_format4_format12_and_ttc(tmp_path):
    sub4 = _build_cmap_format4([(0x0041, 0x005A), (0x3042, 0x3044)])  # A-Z, あ-い
    sub12 = _build_cmap_format12([(0x0041, 0x005A), (0x1F600, 0x1F602)])  # A-Z, 😀-😂
    ttf_path = tmp_path / "sample.ttf"
    ttf_path.write_bytes(_build_sfnt_with_cmap([(3, 1, sub4), (3, 10, sub12)]))

    cps = fontcheck.CodepointSet(fontcheck.read_font_codepoints(ttf_path))
    assert ord("A") in cps
    assert ord("あ") in cps
    assert 0x1F600 in cps
    assert ord("漢") not in cps

    # TTC combining sub-font 1 (ASCII A-Z) and sub-font 2 (Hangul 가-갂).
    cmap_a = struct.pack(">HH", 0, 1) + struct.pack(">HHI", 3, 1, 12) + _build_cmap_format4([(0x0041, 0x005A)])
    cmap_b = struct.pack(">HH", 0, 1) + struct.pack(">HHI", 3, 1, 12) + _build_cmap_format4([(0xAC00, 0xAC02)])
    ttc_path = tmp_path / "combo.ttc"
    ttc_path.write_bytes(_build_ttc([cmap_a, cmap_b]))
    ttc_cps = fontcheck.CodepointSet(fontcheck.read_font_codepoints(ttc_path))
    assert ord("Z") in ttc_cps and ord("가") in ttc_cps and ord("あ") not in ttc_cps


def test_check_fonts_includes_ruby_readings_ignores_markup_and_cli(tmp_path, capsys):
    data_dir = tmp_path / "data"
    fonts_dir = tmp_path / "fonts"
    (data_dir / "text").mkdir(parents=True)
    fonts_dir.mkdir()

    # Rendered text uses A, B, 漢, 読 (inside ruby reading!) — markup tags must be ignored.
    assert markup.rendered_text("[color=#ff0000][ruby=読]漢[/ruby][w=100][var=x]A[/color]") == "読漢A"

    (data_dir / "text" / "ja.json").write_text(
        json.dumps({"line1": "[color=#ff0000][ruby=読]漢[/ruby]A[/color]"}, ensure_ascii=False),
        encoding="utf-8",
    )
    # Font covers A and 漢, but NOT 読 (ruby reading).
    ttf = fonts_dir / "game.ttf"
    ttf.write_bytes(_build_sfnt_with_cmap([(3, 1, _build_cmap_format4([(ord("A"), ord("A")), (ord("漢"), ord("漢"))]))]))

    assert cli_main(["check-fonts", "--data", str(data_dir), "--fonts", str(fonts_dir), "--json"]) == 1
    payload = json.loads(capsys.readouterr().out)
    assert payload["ok"] is False
    assert [m["char"] for m in payload["missing_by_locale"]["ja"]] == ["読"]

    # Add per-locale font covering 読 -> passes!
    (fonts_dir / "ja").mkdir()
    (fonts_dir / "ja" / "ruby.ttf").write_bytes(
        _build_sfnt_with_cmap([(3, 1, _build_cmap_format4([(ord("読"), ord("読"))]))])
    )
    assert cli_main(["check-fonts", "--data", str(data_dir), "--fonts", str(fonts_dir), "--json"]) == 0
    assert json.loads(capsys.readouterr().out)["ok"] is True


def test_find_suspicious_chars_flags_replacement_and_pua():
    warnings = fontcheck.find_suspicious_chars({
        "ja": {"bad": "壊れた\ufffd文字", "gaiji": "外字\ue001テスト"},
    })
    assert any("U+FFFD" in w for w in warnings)
    assert any("U+E001" in w for w in warnings)
