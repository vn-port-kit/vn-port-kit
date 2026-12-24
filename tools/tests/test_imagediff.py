"""Tests for stdlib PNG decoding and visual image comparison metrics."""

from __future__ import annotations

import json
import struct
import zlib

import pytest

from vnkit import imagediff
from vnkit.cli import main as cli_main


def _encode_png(width: int, height: int, color_type: int, raw_scanlines: bytes, *, palette: bytes = b"") -> bytes:
    ihdr = struct.pack(">IIBBBBB", width, height, 8, color_type, 0, 0, 0)
    parts = [imagediff.PNG_MAGIC, imagediff._chunk(b"IHDR", ihdr)]
    if palette:
        parts.append(imagediff._chunk(b"PLTE", palette))
    parts.append(imagediff._chunk(b"IDAT", zlib.compress(raw_scanlines)))
    parts.append(imagediff._chunk(b"IEND", b""))
    return b"".join(parts)


def test_compare_identical_and_differing_pngs_and_diff_map(tmp_path):
    a = tmp_path / "ref.png"
    b = tmp_path / "act.png"
    diff = tmp_path / "diff.png"
    px_a = bytes([10, 20, 30, 255, 40, 50, 60, 255, 70, 80, 90, 255, 100, 110, 120, 255])
    imagediff.write_png_rgba(a, 2, 2, px_a)
    imagediff.write_png_rgba(b, 2, 2, px_a)

    same = imagediff.compare_png(a, b)
    assert same["dimensions_match"] is True
    assert same["mae"] == 0.0
    assert same["diff_pixels"] == 0
    assert same["similarity"] == 1.0

    px_b = bytearray(px_a)
    px_b[0] = 30  # +20 on R of pixel 0
    imagediff.write_png_rgba(b, 2, 2, bytes(px_b))
    res = imagediff.compare_png(a, b, pixel_tolerance=2, diff_out=diff)
    assert res["diff_pixels"] == 1
    assert res["diff_ratio"] == 0.25
    assert res["max_diff"] == 20
    assert res["mae"] == pytest.approx(20 / 16, abs=1e-4)
    assert diff.is_file()
    dw, dh, drgba = imagediff.decode_png_rgba(diff)
    assert (dw, dh) == (2, 2)
    assert list(drgba[:4]) == [255, 48, 96, 255]


def test_decode_png_filters_and_color_types(tmp_path):
    # RGB with Sub (1), Up (2), Average (3) and Paeth (4) filter rows.
    # Target 2x4 RGB image:
    # row0: (10,20,30), (20,40,60)   -> Sub: (10,20,30), (10,20,30)
    # row1: (15,25,35), (25,45,65)   -> Up:  (5,5,5), (5,5,5)
    # row2: (15,25,35), (25,45,65)   -> Avg: first=(15-(0+15)//2=8, 25-12=13, 35-17=18)
    row0 = bytes([1, 10, 20, 30, 10, 20, 30])
    row1 = bytes([2, 5, 5, 5, 5, 5, 5])
    row2 = bytes([3, 8, 13, 18, 5, 10, 15])
    row3 = bytes([4, 0, 0, 0, 0, 0, 0])
    rgb_path = tmp_path / "rgb.png"
    rgb_path.write_bytes(_encode_png(2, 4, 2, row0 + row1 + row2 + row3))
    w, h, rgba = imagediff.decode_png_rgba(rgb_path)
    assert (w, h) == (2, 4)
    assert list(rgba[0:8]) == [10, 20, 30, 255, 20, 40, 60, 255]
    assert list(rgba[8:16]) == [15, 25, 35, 255, 25, 45, 65, 255]
    assert list(rgba[16:24]) == [15, 25, 35, 255, 25, 45, 65, 255]
    assert list(rgba[24:32]) == [15, 25, 35, 255, 25, 45, 65, 255]

    # Indexed PNG (color type 3)
    idx_path = tmp_path / "indexed.png"
    idx_path.write_bytes(_encode_png(2, 1, 3, bytes([0, 0, 1]), palette=bytes([1, 2, 3, 4, 5, 6])))
    w, h, rgba = imagediff.decode_png_rgba(idx_path)
    assert (w, h) == (2, 1)
    assert list(rgba) == [1, 2, 3, 255, 4, 5, 6, 255]


def test_compare_images_cli(tmp_path, capsys):
    a = tmp_path / "a.png"
    b = tmp_path / "b.png"
    imagediff.write_png_rgba(a, 2, 1, bytes([10, 10, 10, 255, 10, 10, 10, 255]))
    imagediff.write_png_rgba(b, 2, 1, bytes([10, 10, 10, 255, 50, 50, 50, 255]))

    assert cli_main(["compare-images", str(a), str(b), "--max-mae", "20", "--json"]) == 0
    payload = json.loads(capsys.readouterr().out)
    assert payload["ok"] is True and payload["diff_pixels"] == 1

    assert cli_main(["compare-images", str(a), str(b), "--max-mae", "1", "--json"]) == 1
    payload = json.loads(capsys.readouterr().out)
    assert payload["ok"] is False


def test_compare_images_region_and_overlay(tmp_path, capsys):
    ref = tmp_path / "ref.png"
    act = tmp_path / "act.png"
    ov = tmp_path / "overlay.png"
    # 4x2 image: top row identical, bottom-right pixel shifted/different.
    ref_px = bytearray([40, 40, 40, 255] * 8)
    act_px = bytearray(ref_px)
    # Change (3, 1) -> bright white in actual, dark in ref.
    off = (1 * 4 + 3) * 4
    act_px[off:off + 4] = bytes([240, 240, 240, 255])
    imagediff.write_png_rgba(ref, 4, 2, bytes(ref_px))
    imagediff.write_png_rgba(act, 4, 2, bytes(act_px))

    # Comparing top row region (0,0,4,1) ignores the difference at (3,1).
    assert cli_main([
        "compare-images", str(ref), str(act),
        "--region", "0,0,4,1",
        "--max-mae", "0",
        "--json",
    ]) == 0
    top = json.loads(capsys.readouterr().out)
    assert top["ok"] is True and top["diff_pixels"] == 0 and top["region"] == [0, 0, 4, 1]

    # Full comparison with --overlay-out highlights (3,1) in red (R=lum_act, G/B=lum_ref).
    assert cli_main([
        "compare-images", str(ref), str(act),
        "--overlay-out", str(ov),
        "--json",
    ]) == 0
    full = json.loads(capsys.readouterr().out)
    assert full["diff_pixels"] == 1
    assert ov.is_file()
    ow, oh, orgba = imagediff.decode_png_rgba(ov)
    assert (ow, oh) == (4, 2)
    # Pixel (0,0) matched -> neutral gray
    assert orgba[0] == orgba[1] == orgba[2]
    # Pixel (3,1) differed -> actual brighter than ref => R > G == B
    assert orgba[off] > orgba[off + 1] and orgba[off + 1] == orgba[off + 2]


def test_inspect_png_detects_blank_and_rendered(tmp_path):
    uniform = tmp_path / "uniform.png"
    transparent = tmp_path / "transparent.png"
    rendered = tmp_path / "rendered.png"
    imagediff.write_png_rgba(uniform, 4, 4, bytes([15, 20, 30, 255] * 16))
    imagediff.write_png_rgba(transparent, 4, 4, bytes([0, 0, 0, 0] * 16))
    imagediff.write_png_rgba(rendered, 2, 1, bytes([10, 20, 30, 255, 200, 180, 90, 255]))

    assert imagediff.inspect_png(uniform)["is_blank"] is True
    assert imagediff.inspect_png(transparent)["is_blank"] is True
    info = imagediff.inspect_png(rendered)
    assert info["is_blank"] is False and info["uniform"] is False and info["distinct_colors_sampled"] == 2
