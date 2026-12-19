"""Zero-dependency PNG decoder and visual comparison metrics for port verification.

Supports standard 8-bit non-interlaced PNGs (Grayscale, RGB, Indexed/PLTE,
Grayscale+Alpha, RGBA) across all five PNG scanline filters. Provides objective
pixel metrics (`mae`, `rmse`, `max_diff`, `diff_ratio`, `similarity`) and
optional visual diff map export so screenshot comparisons can be checked
mechanically rather than purely by self-attestation.
"""

from __future__ import annotations

import math
import struct
import zlib
from pathlib import Path

PNG_MAGIC = b"\x89PNG\r\n\x1a\n"
_BPP = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}


def is_png(path: Path) -> bool:
    """Returns True when `path` begins with the PNG file signature."""
    try:
        with path.open("rb") as stream:
            return stream.read(8) == PNG_MAGIC
    except OSError:
        return False


def _paeth(a: int, b: int, c: int) -> int:
    p = a + b - c
    pa = abs(p - a)
    pb = abs(p - b)
    pc = abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c


def decode_png_rgba(path: Path) -> tuple[int, int, bytes]:
    """Decodes an 8-bit non-interlaced PNG into `(width, height, rgba_bytes)`."""
    data = path.read_bytes()
    if len(data) < 33 or not data.startswith(PNG_MAGIC):
        raise ValueError(f"{path}: not a PNG file")
    pos = 8
    width = height = bit_depth = color_type = 0
    saw_ihdr = False
    palette: bytes | None = None
    trns: bytes | None = None
    idat_parts: list[bytes] = []
    while pos + 12 <= len(data):
        length = struct.unpack_from(">I", data, pos)[0]
        ctype = data[pos + 4:pos + 8]
        start = pos + 8
        end = start + length
        if end + 4 > len(data):
            raise ValueError(f"{path}: truncated PNG chunk {ctype!r}")
        chunk = data[start:end]
        pos = end + 4
        if ctype == b"IHDR":
            if length != 13:
                raise ValueError(f"{path}: invalid IHDR length")
            width, height, bit_depth, color_type, comp, filt, interlace = struct.unpack(">IIBBBBB", chunk)
            if width <= 0 or height <= 0:
                raise ValueError(f"{path}: invalid dimensions {width}x{height}")
            if bit_depth != 8 or comp != 0 or filt != 0 or interlace != 0:
                raise ValueError(f"{path}: unsupported PNG encoding (bit_depth={bit_depth}, interlace={interlace})")
            if color_type not in _BPP:
                raise ValueError(f"{path}: unsupported PNG color type {color_type}")
            saw_ihdr = True
        elif ctype == b"PLTE":
            palette = chunk
        elif ctype == b"tRNS":
            trns = chunk
        elif ctype == b"IDAT":
            idat_parts.append(chunk)
        elif ctype == b"IEND":
            break
    if not saw_ihdr or not idat_parts:
        raise ValueError(f"{path}: missing IHDR or IDAT")
    if color_type == 3 and not palette:
        raise ValueError(f"{path}: indexed PNG missing PLTE")

    try:
        raw = zlib.decompress(b"".join(idat_parts))
    except zlib.error as exc:
        raise ValueError(f"{path}: corrupt IDAT: {exc}") from exc

    bpp = _BPP[color_type]
    stride = width * bpp
    expected = height * (stride + 1)
    if len(raw) < expected:
        raise ValueError(f"{path}: truncated pixel data")

    prev = bytearray(stride)
    rgba = bytearray(width * height * 4)
    out_pos = 0
    in_pos = 0
    for _ in range(height):
        ftype = raw[in_pos]
        in_pos += 1
        line = bytearray(raw[in_pos:in_pos + stride])
        in_pos += stride
        if ftype == 0:
            pass
        elif ftype == 1:
            for i in range(bpp, stride):
                line[i] = (line[i] + line[i - bpp]) & 0xFF
        elif ftype == 2:
            for i in range(stride):
                line[i] = (line[i] + prev[i]) & 0xFF
        elif ftype == 3:
            for i in range(stride):
                left = line[i - bpp] if i >= bpp else 0
                line[i] = (line[i] + ((left + prev[i]) >> 1)) & 0xFF
        elif ftype == 4:
            for i in range(stride):
                left = line[i - bpp] if i >= bpp else 0
                up = prev[i]
                up_left = prev[i - bpp] if i >= bpp else 0
                line[i] = (line[i] + _paeth(left, up, up_left)) & 0xFF
        else:
            raise ValueError(f"{path}: unknown PNG filter type {ftype}")
        prev = line

        if color_type == 6:
            rgba[out_pos:out_pos + stride] = line
            out_pos += stride
        elif color_type == 2:
            for i in range(0, stride, 3):
                rgba[out_pos] = line[i]
                rgba[out_pos + 1] = line[i + 1]
                rgba[out_pos + 2] = line[i + 2]
                rgba[out_pos + 3] = 255
                out_pos += 4
        elif color_type == 0:
            for val in line:
                rgba[out_pos] = val
                rgba[out_pos + 1] = val
                rgba[out_pos + 2] = val
                rgba[out_pos + 3] = 255
                out_pos += 4
        elif color_type == 4:
            for i in range(0, stride, 2):
                val = line[i]
                rgba[out_pos] = val
                rgba[out_pos + 1] = val
                rgba[out_pos + 2] = val
                rgba[out_pos + 3] = line[i + 1]
                out_pos += 4
        elif color_type == 3:
            assert palette is not None
            max_idx = len(palette) // 3
            for idx in line:
                if idx >= max_idx:
                    raise ValueError(f"{path}: palette index out of range")
                rgba[out_pos] = palette[idx * 3]
                rgba[out_pos + 1] = palette[idx * 3 + 1]
                rgba[out_pos + 2] = palette[idx * 3 + 2]
                rgba[out_pos + 3] = trns[idx] if (trns and idx < len(trns)) else 255
                out_pos += 4
    return width, height, bytes(rgba)


def _chunk(ctype: bytes, payload: bytes) -> bytes:
    return struct.pack(">I", len(payload)) + ctype + payload + struct.pack(">I", zlib.crc32(ctype + payload) & 0xFFFFFFFF)


def write_png_rgba(path: Path, width: int, height: int, rgba: bytes) -> None:
    """Writes an 8-bit RGBA PNG file."""
    if len(rgba) != width * height * 4:
        raise ValueError("RGBA buffer size does not match width * height * 4")
    stride = width * 4
    raw = bytearray()
    for y in range(height):
        raw.append(0)
        raw.extend(rgba[y * stride:(y + 1) * stride])
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    out = PNG_MAGIC + _chunk(b"IHDR", ihdr) + _chunk(b"IDAT", zlib.compress(bytes(raw), 6)) + _chunk(b"IEND", b"")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(out)


def _detect_artifacts(width: int, height: int, rgba: bytes) -> dict:
    """Heuristic detector for common decoder bugs (RLE horizontal streaking / stripe bands)."""
    warnings: list[str] = []
    if width < 16 or height < 16:
        return {"right_edge_streak_ratio": 0.0, "alternating_row_ratio": 0.0, "artifact_warnings": warnings}

    stride = width * 4
    margin_w = max(8, width // 6)
    margin_start = width - margin_w
    streaked_rows = 0
    non_empty_margin_rows = 0

    for y in range(height):
        row_off = y * stride
        first_off = row_off + margin_start * 4
        first_px = rgba[first_off:first_off + 4]
        if first_px[3] == 0:
            # Check if the right margin is completely transparent (normal sprite padding).
            all_trans = True
            for x in range(margin_start, width):
                if rgba[row_off + x * 4 + 3] > 0:
                    all_trans = False
                    break
            if all_trans:
                continue
        non_empty_margin_rows += 1
        same = 0
        for x in range(margin_start, width):
            off = row_off + x * 4
            if rgba[off:off + 4] == first_px:
                same += 1
        # A completely flat opaque horizontal run across the right margin that differs from the row above
        # is a classic symptom of RLE op/stride desync (horizontal streaks).
        if same == margin_w and y > 0:
            prev_off = (y - 1) * stride + margin_start * 4
            if rgba[prev_off:prev_off + 4] != first_px:
                streaked_rows += 1

    streak_ratio = round(streaked_rows / max(1, non_empty_margin_rows), 4)

    # Alternating row stripe detector: rows that match row y-2 closely while differing sharply from y-1.
    alt_rows = 0
    step_x = max(1, width // 32)
    sample_xs = list(range(0, width, step_x))
    for y in range(2, height):
        r0 = y * stride
        r1 = (y - 1) * stride
        r2 = (y - 2) * stride
        diff_prev = 0
        diff_prev2 = 0
        for x in sample_xs:
            o0 = r0 + x * 4
            o1 = r1 + x * 4
            o2 = r2 + x * 4
            diff_prev += abs(rgba[o0] - rgba[o1]) + abs(rgba[o0 + 1] - rgba[o1 + 1]) + abs(rgba[o0 + 2] - rgba[o1 + 2])
            diff_prev2 += abs(rgba[o0] - rgba[o2]) + abs(rgba[o0 + 1] - rgba[o2 + 1]) + abs(rgba[o0 + 2] - rgba[o2 + 2])
        denom = max(1, len(sample_xs) * 3)
        if (diff_prev / denom) >= 40.0 and (diff_prev2 / denom) <= 6.0:
            alt_rows += 1
    alt_ratio = round(alt_rows / max(1, height - 2), 4)

    if non_empty_margin_rows >= 16 and streak_ratio >= 0.35:
        warnings.append(
            f"possible RLE/stride horizontal streaking on right edge (ratio={streak_ratio})"
        )
    if height >= 16 and alt_ratio >= 0.35:
        warnings.append(
            f"possible alternating horizontal stripe corruption (ratio={alt_ratio})"
        )
    return {
        "right_edge_streak_ratio": streak_ratio,
        "alternating_row_ratio": alt_ratio,
        "artifact_warnings": warnings,
    }


def inspect_png(path: Path, *, check_artifacts: bool = False) -> dict:
    """Validates a PNG screenshot and checks whether it contains non-blank rendered content."""
    width, height, rgba = decode_png_rgba(path)
    total_pixels = width * height
    first = rgba[:4]
    uniform = True
    opaque_pixels = 0
    seen_colors: set[bytes] = set()
    for off in range(0, len(rgba), 4):
        px = rgba[off:off + 4]
        if px[3] > 0:
            opaque_pixels += 1
        if uniform and px != first:
            uniform = False
        if len(seen_colors) < 16:
            seen_colors.add(px)
    is_blank = (opaque_pixels == 0) or (total_pixels > 1 and uniform)
    result = {
        "width": width,
        "height": height,
        "total_pixels": total_pixels,
        "opaque_pixels": opaque_pixels,
        "uniform": uniform,
        "distinct_colors_sampled": len(seen_colors),
        "is_blank": is_blank,
    }
    if check_artifacts:
        result.update(_detect_artifacts(width, height, rgba))
    return result


def compare_png(
    reference: Path,
    actual: Path,
    *,
    pixel_tolerance: int = 0,
    diff_out: Path | None = None,
) -> dict:
    """Compares two PNG screenshots and returns objective pixel metrics."""
    if pixel_tolerance < 0 or pixel_tolerance > 255:
        raise ValueError("pixel_tolerance must be between 0 and 255")
    rw, rh, ref_px = decode_png_rgba(reference)
    aw, ah, act_px = decode_png_rgba(actual)
    if (rw, rh) != (aw, ah):
        return {
            "width": rw,
            "height": rh,
            "actual_width": aw,
            "actual_height": ah,
            "dimensions_match": False,
            "mae": None,
            "rmse": None,
            "max_diff": None,
            "diff_pixels": None,
            "total_pixels": rw * rh,
            "diff_ratio": None,
            "similarity": 0.0,
        }
    total_pixels = rw * rh
    abs_sum = 0
    sq_sum = 0
    max_diff = 0
    diff_pixels = 0
    diff_rgba = bytearray(len(ref_px)) if diff_out is not None else None
    for off in range(0, len(ref_px), 4):
        dr = abs(ref_px[off] - act_px[off])
        dg = abs(ref_px[off + 1] - act_px[off + 1])
        db = abs(ref_px[off + 2] - act_px[off + 2])
        da = abs(ref_px[off + 3] - act_px[off + 3])
        abs_sum += dr + dg + db + da
        sq_sum += dr * dr + dg * dg + db * db + da * da
        pmax = max(dr, dg, db, da)
        if pmax > max_diff:
            max_diff = pmax
        if pmax > pixel_tolerance:
            diff_pixels += 1
            if diff_rgba is not None:
                diff_rgba[off] = 255
                diff_rgba[off + 1] = 48
                diff_rgba[off + 2] = 96
                diff_rgba[off + 3] = 255
        elif diff_rgba is not None:
            # Dim matching pixels so differences stand out clearly.
            diff_rgba[off] = act_px[off] // 3
            diff_rgba[off + 1] = act_px[off + 1] // 3
            diff_rgba[off + 2] = act_px[off + 2] // 3
            diff_rgba[off + 3] = 255
    if diff_out is not None and diff_rgba is not None:
        write_png_rgba(diff_out, rw, rh, bytes(diff_rgba))
    channels = total_pixels * 4
    mae = abs_sum / channels
    rmse = math.sqrt(sq_sum / channels)
    diff_ratio = diff_pixels / total_pixels
    return {
        "width": rw,
        "height": rh,
        "actual_width": aw,
        "actual_height": ah,
        "dimensions_match": True,
        "mae": round(mae, 4),
        "rmse": round(rmse, 4),
        "max_diff": max_diff,
        "diff_pixels": diff_pixels,
        "total_pixels": total_pixels,
        "diff_ratio": round(diff_ratio, 6),
        "similarity": round(1.0 - mae / 255.0, 6),
    }
