"""Localized UI image validation and side-by-side comparison sheet generator.

Supports two standard directory layouts under `game/assets/ui/` (stdlib only):
1. Per-locale directories: `ui/ja/btn_start.png` + `ui/ko/btn_start.png`
2. Base + locale overrides: `ui/btn_start.png` + `ui/ko/btn_start.png`

Checks exact dimension parity, non-blank output, alpha-flattening regressions,
corner transparency preservation, and optional uniform grid frames (`cols x rows`).
Also renders checkerboard-backed `[original | localized | diff]` comparison sheets
for rapid visual inspection.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from pathlib import Path
import re
from typing import Any

from . import imagediff

_LOCALE_DIR_RE = re.compile(r"^[a-z]{2,3}(?:[-_][A-Za-z0-9]{2,8})*$")
# Common non-locale UI asset subfolder names that happen to match 2-3 letter patterns.
_NON_LOCALE_DIR_NAMES = frozenset({
    "bg", "ui", "cg", "se", "sd", "fx", "hud", "btn", "sys", "map", "nav",
    "bar", "box", "ico", "img", "sub", "top", "end", "opt", "cfg", "log",
    "sav", "new", "old", "raw", "src", "tmp", "win", "msg", "dlg", "tab",
})
_KNOWN_LOCALE_PRIMARY = frozenset({
    "ja", "ko", "en", "zh", "fr", "de", "es", "it", "pt", "ru", "vi", "th",
    "id", "pl", "tr", "uk", "ar", "nl", "sv", "cs", "hu", "ro", "el", "he",
    "hi", "ms", "fil", "tl",
})

# Minimal 5x7 ASCII bitmap font (uppercase/digits/common punctuation) for contact-sheet headers.
_FONT_5X7: dict[str, tuple[str, ...]] = {
    " ": (".....", ".....", ".....", ".....", ".....", ".....", "....."),
    "!": ("..#..", "..#..", "..#..", "..#..", "..#..", ".....", "..#.."),
    "(": ("...#.", "..#..", ".#...", ".#...", ".#...", "..#..", "...#."),
    ")": (".#...", "..#..", "...#.", "...#.", "...#.", "..#..", ".#..."),
    "+": (".....", "..#..", "..#..", "#####", "..#..", "..#..", "....."),
    "-": (".....", ".....", ".....", "#####", ".....", ".....", "....."),
    ".": (".....", ".....", ".....", ".....", ".....", "##...", "##..."),
    "/": ("....#", "...#.", "...#.", "..#..", ".#...", ".#...", "#...."),
    ":": (".....", "..#..", "..#..", ".....", "..#..", "..#..", "....."),
    "[": (".###.", ".#...", ".#...", ".#...", ".#...", ".#...", ".###."),
    "]": (".###.", "...#.", "...#.", "...#.", "...#.", "...#.", ".###."),
    "_": (".....", ".....", ".....", ".....", ".....", ".....", "#####"),
    "|": ("..#..", "..#..", "..#..", "..#..", "..#..", "..#..", "..#.."),
    "0": (".###.", "#...#", "#..##", "#.#.#", "##..#", "#...#", ".###."),
    "1": ("..#..", ".##..", "..#..", "..#..", "..#..", "..#..", ".###."),
    "2": (".###.", "#...#", "....#", "..##.", ".#...", "#....", "#####"),
    "3": (".###.", "#...#", "....#", "..##.", "....#", "#...#", ".###."),
    "4": ("...#.", "..##.", ".#.#.", "#..#.", "#####", "...#.", "...#."),
    "5": ("#####", "#....", "####.", "....#", "....#", "#...#", ".###."),
    "6": (".###.", "#....", "####.", "#...#", "#...#", "#...#", ".###."),
    "7": ("#####", "....#", "...#.", "..#..", ".#...", ".#...", ".#..."),
    "8": (".###.", "#...#", "#...#", ".###.", "#...#", "#...#", ".###."),
    "9": (".###.", "#...#", "#...#", ".####", "....#", "...#.", ".##.."),
    "A": ("..#..", ".#.#.", "#...#", "#...#", "#####", "#...#", "#...#"),
    "B": ("####.", "#...#", "#...#", "####.", "#...#", "#...#", "####."),
    "C": (".###.", "#...#", "#....", "#....", "#....", "#...#", ".###."),
    "D": ("####.", "#...#", "#...#", "#...#", "#...#", "#...#", "####."),
    "E": ("#####", "#....", "#....", "####.", "#....", "#....", "#####"),
    "F": ("#####", "#....", "#....", "####.", "#....", "#....", "#...."),
    "G": (".###.", "#...#", "#....", "#..##", "#...#", "#...#", ".###."),
    "H": ("#...#", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"),
    "I": (".###.", "..#..", "..#..", "..#..", "..#..", "..#..", ".###."),
    "J": ("..###", "...#.", "...#.", "...#.", "#..#.", "#..#.", ".##.."),
    "K": ("#...#", "#..#.", "#.#..", "##...", "#.#..", "#..#.", "#...#"),
    "L": ("#....", "#....", "#....", "#....", "#....", "#....", "#####"),
    "M": ("#...#", "##.##", "#.#.#", "#.#.#", "#...#", "#...#", "#...#"),
    "N": ("#...#", "##..#", "#.#.#", "#..##", "#...#", "#...#", "#...#"),
    "O": (".###.", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."),
    "P": ("####.", "#...#", "#...#", "####.", "#....", "#....", "#...."),
    "Q": (".###.", "#...#", "#...#", "#...#", "#.#.#", "#..#.", ".##.#"),
    "R": ("####.", "#...#", "#...#", "####.", "#.#..", "#..#.", "#...#"),
    "S": (".###.", "#...#", "#....", ".###.", "....#", "#...#", ".###."),
    "T": ("#####", "..#..", "..#..", "..#..", "..#..", "..#..", "..#.."),
    "U": ("#...#", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."),
    "V": ("#...#", "#...#", "#...#", "#...#", "#...#", ".#.#.", "..#.."),
    "W": ("#...#", "#...#", "#...#", "#.#.#", "#.#.#", "##.##", "#...#"),
    "X": ("#...#", "#...#", ".#.#.", "..#..", ".#.#.", "#...#", "#...#"),
    "Y": ("#...#", "#...#", ".#.#.", "..#..", "..#..", "..#..", "..#.."),
    "Z": ("#####", "....#", "...#.", "..#..", ".#...", "#....", "#####"),
    "?": (".###.", "#...#", "....#", "..##.", "..#..", ".....", "..#.."),
}


@dataclass
class UIPairResult:
    """Inspection result for one `(reference, localized)` UI PNG pair."""

    locale: str
    rel_path: str
    ref_path: str
    loc_path: str
    ref_size: tuple[int, int] | None = None
    loc_size: tuple[int, int] | None = None
    errors: list[str] = field(default_factory=list)
    warnings: list[str] = field(default_factory=list)

    @property
    def status(self) -> str:
        if self.errors:
            return "ERR"
        if self.warnings:
            return "WARN"
        return "OK"


@dataclass
class UICheckReport:
    """Summary of localized UI image checks under a UI asset directory."""

    default_locale: str = ""
    locales: list[str] = field(default_factory=list)
    checked_pairs: int = 0
    errors: list[str] = field(default_factory=list)
    warnings: list[str] = field(default_factory=list)
    pairs: list[UIPairResult] = field(default_factory=list)
    missing_overrides: dict[str, int] = field(default_factory=dict)

    @property
    def ok(self) -> bool:
        return not self.errors


def _is_locale_dir(name: str, known_locales: set[str] | None) -> bool:
    if known_locales is not None:
        return name in known_locales
    if name in _NON_LOCALE_DIR_NAMES or not _LOCALE_DIR_RE.match(name):
        return False
    primary = name.replace("_", "-").split("-", 1)[0].lower()
    return primary in _KNOWN_LOCALE_PRIMARY


def _collect_pngs(directory: Path, *, skip_dirs: set[str] | None = None) -> dict[str, Path]:
    found: dict[str, Path] = {}
    if not directory.is_dir():
        return found
    for path in sorted(directory.rglob("*.png")):
        if not path.is_file():
            continue
        rel = path.relative_to(directory)
        if skip_dirs and rel.parts[0] in skip_dirs:
            continue
        found[rel.as_posix()] = path
    return found


def discover_ui_layout(
    ui_dir: Path,
    *,
    default_locale: str = "",
    locales: list[str] | set[str] | None = None,
) -> tuple[str, dict[str, Path], dict[str, dict[str, Path]]]:
    """Discovers `(primary_locale, reference_pngs, localized_pngs_by_locale)`.

    Supports both:
    - `ui/<primary_locale>/...` + `ui/<other_locale>/...`
    - `ui/<rel.png>` (base) + `ui/<locale>/<rel.png>` (overrides)
    """
    ui_dir = Path(ui_dir)
    if not ui_dir.is_dir():
        return default_locale, {}, {}

    known = set(locales) if locales is not None else None
    if known is not None and default_locale:
        known.add(default_locale)

    locale_dirs: list[str] = []
    for child in sorted(ui_dir.iterdir()):
        if child.is_dir() and _is_locale_dir(child.name, known):
            locale_dirs.append(child.name)

    locale_dir_set = set(locale_dirs)
    base_pngs = _collect_pngs(ui_dir, skip_dirs=locale_dir_set)

    primary = default_locale
    if not primary:
        if "ja" in locale_dir_set:
            primary = "ja"
        elif not base_pngs and locale_dirs:
            primary = locale_dirs[0]

    ref_pngs = dict(base_pngs)
    if primary and primary in locale_dir_set:
        ref_pngs.update(_collect_pngs(ui_dir / primary))

    per_locale: dict[str, dict[str, Path]] = {}
    for loc in locale_dirs:
        if loc == primary:
            continue
        files = _collect_pngs(ui_dir / loc)
        if files:
            per_locale[loc] = files

    return primary, ref_pngs, per_locale


def _alpha_stats(width: int, height: int, rgba: bytes) -> dict[str, Any]:
    total = width * height
    opaque = 0
    transparent = 0
    first = rgba[:4]
    uniform = True
    for off in range(0, len(rgba), 4):
        px = rgba[off:off + 4]
        a = px[3]
        if a > 0:
            opaque += 1
        if a < 255:
            transparent += 1
        if uniform and px != first:
            uniform = False

    def _alpha_at(x: int, y: int) -> int:
        return rgba[(y * width + x) * 4 + 3]

    corners = (
        _alpha_at(0, 0),
        _alpha_at(width - 1, 0),
        _alpha_at(0, height - 1),
        _alpha_at(width - 1, height - 1),
    )
    return {
        "total": total,
        "opaque": opaque,
        "transparent": transparent,
        "uniform": uniform,
        "is_blank": (opaque == 0) or (total > 1 and uniform),
        "corners": corners,
    }


def _crop_rgba(width: int, rgba: bytes, x0: int, y0: int, cw: int, ch: int) -> bytes:
    out = bytearray(cw * ch * 4)
    src_stride = width * 4
    dst_stride = cw * 4
    for y in range(ch):
        s_off = (y0 + y) * src_stride + x0 * 4
        d_off = y * dst_stride
        out[d_off:d_off + dst_stride] = rgba[s_off:s_off + dst_stride]
    return bytes(out)


def parse_grid(spec: str | None) -> tuple[int, int] | None:
    """Parses a `<cols>x<rows>` frame grid specification (e.g. `1x3` or `2x2`)."""
    if not spec:
        return None
    parts = spec.lower().split("x")
    if len(parts) != 2 or not parts[0].isdecimal() or not parts[1].isdecimal():
        raise ValueError(f"invalid grid spec {spec!r} (expected '<cols>x<rows>', e.g. '1x3')")
    cols, rows = int(parts[0]), int(parts[1])
    if cols <= 0 or rows <= 0:
        raise ValueError(f"grid dimensions must be positive: {spec!r}")
    return cols, rows


def inspect_ui_pair(
    ref_path: Path,
    loc_path: Path,
    *,
    locale: str = "",
    rel_path: str = "",
    grid: tuple[int, int] | None = None,
) -> UIPairResult:
    """Validates one `(reference, localized)` PNG pair for dimensions, alpha and optional frames."""
    result = UIPairResult(
        locale=locale,
        rel_path=rel_path or loc_path.name,
        ref_path=str(ref_path),
        loc_path=str(loc_path),
    )
    try:
        rw, rh, ref_rgba = imagediff.decode_png_rgba(ref_path)
    except (OSError, ValueError) as exc:
        result.errors.append(f"cannot decode reference PNG: {exc}")
        return result
    result.ref_size = (rw, rh)

    try:
        lw, lh, loc_rgba = imagediff.decode_png_rgba(loc_path)
    except (OSError, ValueError) as exc:
        result.errors.append(f"cannot decode localized PNG: {exc}")
        return result
    result.loc_size = (lw, lh)

    if (rw, rh) != (lw, lh):
        result.errors.append(f"dimension mismatch: expected {rw}x{rh}, got {lw}x{lh}")
        return result

    ref_s = _alpha_stats(rw, rh, ref_rgba)
    loc_s = _alpha_stats(lw, lh, loc_rgba)

    if loc_s["is_blank"] and not ref_s["is_blank"]:
        result.errors.append("localized image is blank or uniform single color")
    if ref_s["transparent"] > 0 and loc_s["transparent"] == 0:
        result.errors.append("alpha channel flattened (reference has transparency, localized is 100% opaque)")
    elif all(a == 0 for a in ref_s["corners"]) and any(a > 0 for a in loc_s["corners"]):
        result.warnings.append("corner transparency lost (possible opaque backdrop artifact)")

    if grid is not None:
        cols, rows = grid
        if rw % cols != 0 or rh % rows != 0:
            result.errors.append(f"dimensions {rw}x{rh} are not evenly divisible by grid {cols}x{rows}")
        else:
            cw, ch = rw // cols, rh // rows
            for gy in range(rows):
                for gx in range(cols):
                    rc = _alpha_stats(cw, ch, _crop_rgba(rw, ref_rgba, gx * cw, gy * ch, cw, ch))
                    lc = _alpha_stats(cw, ch, _crop_rgba(lw, loc_rgba, gx * cw, gy * ch, cw, ch))
                    if lc["is_blank"] and not rc["is_blank"]:
                        result.errors.append(f"frame ({gx},{gy}) is blank or uniform")
                    elif rc["transparent"] > 0 and lc["transparent"] == 0:
                        result.errors.append(f"frame ({gx},{gy}) alpha channel flattened")
    return result


def check_ui_assets(
    ui_dir: str | Path,
    *,
    default_locale: str = "",
    locales: list[str] | set[str] | None = None,
    grid: tuple[int, int] | None = None,
) -> UICheckReport:
    """Validates all localized UI image overrides under `ui_dir`."""
    ui_dir = Path(ui_dir)
    primary, ref_pngs, per_locale = discover_ui_layout(
        ui_dir, default_locale=default_locale, locales=locales
    )
    report = UICheckReport(default_locale=primary, locales=sorted(per_locale))

    for loc, files in sorted(per_locale.items()):
        matched = 0
        for rel, loc_path in sorted(files.items()):
            ref_path = ref_pngs.get(rel)
            if ref_path is None:
                report.warnings.append(f"ui[{loc}] {rel}: no matching reference image in base/{primary or 'root'}")
                continue
            matched += 1
            pair = inspect_ui_pair(ref_path, loc_path, locale=loc, rel_path=rel, grid=grid)
            report.pairs.append(pair)
            report.checked_pairs += 1
            for err in pair.errors:
                report.errors.append(f"ui[{loc}] {rel}: {err}")
            for warn in pair.warnings:
                report.warnings.append(f"ui[{loc}] {rel}: {warn}")
        if ref_pngs:
            missing_rels = sorted(rel for rel in ref_pngs if rel not in files)
            missing = len(missing_rels)
            report.missing_overrides[loc] = missing
            if missing > 0:
                sample = ", ".join(missing_rels[:5])
                more = "" if missing <= 5 else f" (+{missing - 5})"
                report.warnings.append(
                    f"ui[{loc}]: {missing} reference image(s) have no localized override "
                    f"(ok if text-free): {sample}{more}"
                )

    return report


# --- Checkerboard side-by-side comparison sheet ------------------------------

def _resize_rgba(width: int, height: int, rgba: bytes, dst_w: int, dst_h: int) -> bytes:
    if (width, height) == (dst_w, dst_h):
        return rgba
    out = bytearray(dst_w * dst_h * 4)
    for dy in range(dst_h):
        sy0 = (dy * height) // dst_h
        sy1 = max(sy0 + 1, ((dy + 1) * height) // dst_h)
        for dx in range(dst_w):
            sx0 = (dx * width) // dst_w
            sx1 = max(sx0 + 1, ((dx + 1) * width) // dst_w)
            r = g = b = a = count = 0
            for sy in range(sy0, min(sy1, height)):
                row_off = sy * width * 4
                for sx in range(sx0, min(sx1, width)):
                    off = row_off + sx * 4
                    r += rgba[off]
                    g += rgba[off + 1]
                    b += rgba[off + 2]
                    a += rgba[off + 3]
                    count += 1
            d_off = (dy * dst_w + dx) * 4
            out[d_off] = r // count
            out[d_off + 1] = g // count
            out[d_off + 2] = b // count
            out[d_off + 3] = a // count
    return bytes(out)


def _fit_size(w: int, h: int, max_w: int, max_h: int) -> tuple[int, int]:
    scale = min(1.0, max_w / w if max_w > 0 else 1.0, max_h / h if max_h > 0 else 1.0)
    return max(1, int(round(w * scale))), max(1, int(round(h * scale)))


def _make_diff_rgba(rw: int, rh: int, ref_px: bytes, lw: int, lh: int, loc_px: bytes) -> tuple[int, int, bytes]:
    if (rw, rh) != (lw, lh):
        # Solid red warning block when dimensions mismatch.
        w, h = max(rw, lw), max(rh, lh)
        return w, h, bytes([180, 40, 60, 255] * (w * h))
    out = bytearray(len(ref_px))
    for off in range(0, len(ref_px), 4):
        pmax = max(
            abs(ref_px[off] - loc_px[off]),
            abs(ref_px[off + 1] - loc_px[off + 1]),
            abs(ref_px[off + 2] - loc_px[off + 2]),
            abs(ref_px[off + 3] - loc_px[off + 3]),
        )
        if pmax > 0:
            out[off] = 255
            out[off + 1] = 48
            out[off + 2] = 96
            out[off + 3] = 255
        else:
            out[off] = loc_px[off] // 3
            out[off + 1] = loc_px[off + 1] // 3
            out[off + 2] = loc_px[off + 2] // 3
            out[off + 3] = 255
    return rw, rh, bytes(out)


def _fill_rect(canvas: bytearray, cw: int, x: int, y: int, w: int, h: int, color: tuple[int, int, int, int]) -> None:
    r, g, b, a = color
    for yy in range(y, y + h):
        row = yy * cw * 4
        for xx in range(x, x + w):
            off = row + xx * 4
            canvas[off] = r
            canvas[off + 1] = g
            canvas[off + 2] = b
            canvas[off + 3] = a


def _draw_checkerboard_blit(
    canvas: bytearray,
    cw: int,
    dx: int,
    dy: int,
    sw: int,
    sh: int,
    src_rgba: bytes,
    *,
    tile: int = 8,
) -> None:
    for y in range(sh):
        dst_row = (dy + y) * cw * 4
        src_row = y * sw * 4
        ty = (y // tile) & 1
        for x in range(sw):
            bg = 212 if (((x // tile) & 1) ^ ty) else 242
            s_off = src_row + x * 4
            sr, sg, sb, sa = src_rgba[s_off], src_rgba[s_off + 1], src_rgba[s_off + 2], src_rgba[s_off + 3]
            inv = 255 - sa
            d_off = dst_row + (dx + x) * 4
            canvas[d_off] = (sr * sa + bg * inv) // 255
            canvas[d_off + 1] = (sg * sa + bg * inv) // 255
            canvas[d_off + 2] = (sb * sa + bg * inv) // 255
            canvas[d_off + 3] = 255


def _draw_border(canvas: bytearray, cw: int, x: int, y: int, w: int, h: int, color: tuple[int, int, int, int]) -> None:
    _fill_rect(canvas, cw, x, y, w, 1, color)
    _fill_rect(canvas, cw, x, y + h - 1, w, 1, color)
    _fill_rect(canvas, cw, x, y, 1, h, color)
    _fill_rect(canvas, cw, x + w - 1, y, 1, h, color)


def _draw_text(canvas: bytearray, cw: int, ch: int, x: int, y: int, text: str, color: tuple[int, int, int, int]) -> None:
    r, g, b, a = color
    cursor = x
    for raw_ch in text.upper():
        glyph = _FONT_5X7.get(raw_ch, _FONT_5X7["?"])
        for gy, row_bits in enumerate(glyph):
            py = y + gy
            if py < 0 or py >= ch:
                continue
            for gx, bit in enumerate(row_bits):
                if bit != "#":
                    continue
                px = cursor + gx
                if 0 <= px < cw:
                    off = (py * cw + px) * 4
                    canvas[off] = r
                    canvas[off + 1] = g
                    canvas[off + 2] = b
                    canvas[off + 3] = a
        cursor += 6


def build_comparison_sheet(
    ui_dir: str | Path,
    locale: str,
    out_png: str | Path,
    *,
    default_locale: str = "",
    locales: list[str] | set[str] | None = None,
    max_width: int = 480,
    max_height: int = 240,
    include_diff: bool = False,
    grid: tuple[int, int] | None = None,
) -> dict[str, Any]:
    """Builds a checkerboard-backed comparison sheet PNG for `locale` vs reference UI images."""
    ui_dir = Path(ui_dir)
    out_png = Path(out_png)
    known = set(locales) if locales is not None else None
    if known is not None:
        known.add(locale)
    primary, ref_pngs, per_locale = discover_ui_layout(
        ui_dir, default_locale=default_locale, locales=known
    )
    loc_files = per_locale.get(locale, {})
    if not loc_files:
        raise FileNotFoundError(f"no localized PNG files found for locale {locale!r} under {ui_dir}")

    rows_data: list[dict[str, Any]] = []
    for rel, loc_path in sorted(loc_files.items()):
        ref_path = ref_pngs.get(rel)
        if ref_path is None:
            continue
        pair = inspect_ui_pair(ref_path, loc_path, locale=locale, rel_path=rel, grid=grid)
        if pair.ref_size is None or pair.loc_size is None:
            continue
        rw, rh, ref_rgba = imagediff.decode_png_rgba(ref_path)
        lw, lh, loc_rgba = imagediff.decode_png_rgba(loc_path)
        frw, frh = _fit_size(rw, rh, max_width, max_height)
        flw, flh = _fit_size(lw, lh, max_width, max_height)
        ref_scaled = _resize_rgba(rw, rh, ref_rgba, frw, frh)
        loc_scaled = _resize_rgba(lw, lh, loc_rgba, flw, flh)
        diff_scaled: tuple[int, int, bytes] | None = None
        if include_diff:
            dw, dh, diff_rgba = _make_diff_rgba(rw, rh, ref_rgba, lw, lh, loc_rgba)
            fdw, fdh = _fit_size(dw, dh, max_width, max_height)
            diff_scaled = (fdw, fdh, _resize_rgba(dw, dh, diff_rgba, fdw, fdh))
        rows_data.append({
            "pair": pair,
            "ref": (frw, frh, ref_scaled),
            "loc": (flw, flh, loc_scaled),
            "diff": diff_scaled,
        })

    if not rows_data:
        raise ValueError(f"no matched reference/localized PNG pairs found for locale {locale!r} under {ui_dir}")

    pad = 12
    gap = 12
    header_h = 18
    col_count = 3 if include_diff else 2

    col_w = 180
    for item in rows_data:
        col_w = max(col_w, item["ref"][0], item["loc"][0])
        if item["diff"] is not None:
            col_w = max(col_w, item["diff"][0])

    sheet_w = pad * 2 + col_count * (col_w + 2) + (col_count - 1) * gap
    row_heights: list[int] = []
    for item in rows_data:
        img_h = max(item["ref"][1], item["loc"][1], item["diff"][1] if item["diff"] else 0)
        row_heights.append(header_h + img_h + 2)
    sheet_h = pad * 2 + sum(row_heights) + max(0, len(row_heights) - 1) * pad

    canvas = bytearray(sheet_w * sheet_h * 4)
    _fill_rect(canvas, sheet_w, 0, 0, sheet_w, sheet_h, (24, 28, 38, 255))

    y = pad
    summary_rows: list[dict[str, Any]] = []
    for item, row_h in zip(rows_data, row_heights):
        pair: UIPairResult = item["pair"]
        badge_color = (96, 220, 140, 255) if pair.status == "OK" else (
            (245, 195, 80, 255) if pair.status == "WARN" else (245, 92, 108, 255)
        )
        size_label = f"{pair.ref_size[0]}x{pair.ref_size[1]}" if pair.ref_size == pair.loc_size else (
            f"{pair.ref_size[0]}x{pair.ref_size[1]}/{pair.loc_size[0]}x{pair.loc_size[1]}"
        )
        _draw_text(canvas, sheet_w, sheet_h, pad, y + 4, f"[{pair.status}]", badge_color)
        _draw_text(canvas, sheet_w, sheet_h, pad + 42, y + 4, f"{pair.rel_path} ({size_label})", (232, 236, 244, 255))

        img_y = y + header_h
        cells = [item["ref"], item["loc"]]
        if item["diff"] is not None:
            cells.append(item["diff"])
        x = pad
        for idx, (cw_img, ch_img, px) in enumerate(cells):
            border_color = badge_color if idx == 1 else (90, 100, 122, 255)
            _draw_border(canvas, sheet_w, x, img_y, cw_img + 2, ch_img + 2, border_color)
            _draw_checkerboard_blit(canvas, sheet_w, x + 1, img_y + 1, cw_img, ch_img, px)
            x += col_w + 2 + gap

        summary_rows.append({
            "rel_path": pair.rel_path,
            "ref_size": list(pair.ref_size) if pair.ref_size else None,
            "loc_size": list(pair.loc_size) if pair.loc_size else None,
            "status": pair.status,
            "errors": pair.errors,
            "warnings": pair.warnings,
        })
        y += row_h + pad

    imagediff.write_png_rgba(out_png, sheet_w, sheet_h, bytes(canvas))
    return {
        "out": str(out_png),
        "locale": locale,
        "default_locale": primary,
        "width": sheet_w,
        "height": sheet_h,
        "count": len(summary_rows),
        "errors": sum(len(r["errors"]) for r in summary_rows),
        "warnings": sum(len(r["warnings"]) for r in summary_rows),
        "rows": summary_rows,
    }
