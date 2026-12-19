"""Zero-dependency bundled font (`TTF`/`OTF`/`TTC`) cmap coverage & text character checks.

Reads OpenType `cmap` subtables (formats 12, 4, 6, 0) using Python's stdlib
`struct` module to verify that bundled fonts under `game/assets/fonts/` contain
glyphs for every rendered character in `game/data/text/*.json`. Also flags
suspicious codepoints (such as `U+FFFD` decoding corruption and Private Use Area
gaiji) statically across any locale table.
"""

from __future__ import annotations

from bisect import bisect_right
from dataclasses import dataclass, field
import json
from pathlib import Path
import struct
from typing import Any

from . import markup

FONT_EXTENSIONS = frozenset({".ttf", ".otf", ".ttc"})
_SFNT_MAGICS = frozenset({b"\x00\x01\x00\x00", b"OTTO", b"true", b"typ1"})


@dataclass
class FontCoverageReport:
    """Result of checking bundled fonts against locale text tables."""

    fonts_by_locale: dict[str, list[str]] = field(default_factory=dict)
    missing_by_locale: dict[str, list[dict[str, str]]] = field(default_factory=dict)
    skipped_locales: list[str] = field(default_factory=list)
    errors: list[str] = field(default_factory=list)
    warnings: list[str] = field(default_factory=list)

    @property
    def ok(self) -> bool:
        return not self.errors and not any(self.missing_by_locale.values())


def _merge_ranges(ranges: list[tuple[int, int]]) -> list[tuple[int, int]]:
    if not ranges:
        return []
    ranges.sort()
    merged: list[tuple[int, int]] = [ranges[0]]
    for start, end in ranges[1:]:
        prev_start, prev_end = merged[-1]
        if start <= prev_end + 1:
            if end > prev_end:
                merged[-1] = (prev_start, end)
        else:
            merged.append((start, end))
    return merged


def _parse_cmap_format0(data: bytes, offset: int) -> list[tuple[int, int]]:
    if offset + 262 > len(data):
        return []
    ranges: list[tuple[int, int]] = []
    glyph_ids = data[offset + 6:offset + 262]
    for cp, gid in enumerate(glyph_ids):
        if gid != 0:
            ranges.append((cp, cp))
    return ranges


def _parse_cmap_format4(data: bytes, offset: int) -> list[tuple[int, int]]:
    if offset + 14 > len(data):
        return []
    _fmt, length, _lang, seg_count_x2 = struct.unpack_from(">HHHH", data, offset)
    seg_count = seg_count_x2 // 2
    if seg_count == 0 or offset + length > len(data):
        return []
    end_off = offset + 14
    start_off = end_off + seg_count * 2 + 2
    delta_off = start_off + seg_count * 2
    range_off = delta_off + seg_count * 2
    if range_off + seg_count * 2 > len(data):
        return []

    end_codes = struct.unpack_from(f">{seg_count}H", data, end_off)
    start_codes = struct.unpack_from(f">{seg_count}H", data, start_off)
    id_deltas = struct.unpack_from(f">{seg_count}h", data, delta_off)
    id_range_offsets = struct.unpack_from(f">{seg_count}H", data, range_off)

    ranges: list[tuple[int, int]] = []
    for i in range(seg_count):
        start = start_codes[i]
        end = end_codes[i]
        if start == 0xFFFF and end == 0xFFFF:
            break
        if start > end:
            continue
        delta = id_deltas[i]
        ro = id_range_offsets[i]
        if ro == 0:
            # Exclude any single codepoint in [start, end] that maps to glyph 0.
            zero_cp = (-delta) & 0xFFFF
            if start <= zero_cp <= end:
                if start < zero_cp:
                    ranges.append((start, zero_cp - 1))
                if zero_cp < end:
                    ranges.append((zero_cp + 1, end))
            else:
                ranges.append((start, end))
        else:
            run_start: int | None = None
            base_pos = range_off + i * 2 + ro
            for cp in range(start, end + 1):
                g_pos = base_pos + (cp - start) * 2
                if g_pos + 2 > len(data):
                    break
                gid = struct.unpack_from(">H", data, g_pos)[0]
                mapped = (gid + delta) & 0xFFFF if gid != 0 else 0
                if mapped != 0:
                    if run_start is None:
                        run_start = cp
                elif run_start is not None:
                    ranges.append((run_start, cp - 1))
                    run_start = None
            if run_start is not None:
                ranges.append((run_start, end))
    return ranges


def _parse_cmap_format6(data: bytes, offset: int) -> list[tuple[int, int]]:
    if offset + 10 > len(data):
        return []
    _fmt, _length, _lang, first_code, entry_count = struct.unpack_from(">HHHHH", data, offset)
    if offset + 10 + entry_count * 2 > len(data):
        return []
    gids = struct.unpack_from(f">{entry_count}H", data, offset + 10)
    ranges: list[tuple[int, int]] = []
    run_start: int | None = None
    for idx, gid in enumerate(gids):
        cp = first_code + idx
        if gid != 0:
            if run_start is None:
                run_start = cp
        elif run_start is not None:
            ranges.append((run_start, cp - 1))
            run_start = None
    if run_start is not None:
        ranges.append((run_start, first_code + entry_count - 1))
    return ranges


def _parse_cmap_format12(data: bytes, offset: int) -> list[tuple[int, int]]:
    if offset + 16 > len(data):
        return []
    _fmt, _res, _length, _lang, num_groups = struct.unpack_from(">HHIII", data, offset)
    pos = offset + 16
    if pos + num_groups * 12 > len(data):
        return []
    ranges: list[tuple[int, int]] = []
    for _ in range(num_groups):
        start_cp, end_cp, start_gid = struct.unpack_from(">III", data, pos)
        pos += 12
        if start_cp > end_cp:
            continue
        if start_gid == 0:
            if start_cp < end_cp:
                ranges.append((start_cp + 1, end_cp))
        else:
            ranges.append((start_cp, end_cp))
    return ranges


def _parse_sfnt_cmap(data: bytes, sfnt_offset: int) -> list[tuple[int, int]]:
    if sfnt_offset + 12 > len(data):
        raise ValueError("truncated SFNT header")
    magic = data[sfnt_offset:sfnt_offset + 4]
    if magic not in _SFNT_MAGICS:
        raise ValueError(f"unsupported font header {magic!r}")
    num_tables = struct.unpack_from(">H", data, sfnt_offset + 4)[0]
    rec_pos = sfnt_offset + 12
    if rec_pos + num_tables * 16 > len(data):
        raise ValueError("truncated SFNT table directory")

    cmap_offset: int | None = None
    for _ in range(num_tables):
        tag = data[rec_pos:rec_pos + 4]
        _chk, tbl_off, _tbl_len = struct.unpack_from(">III", data, rec_pos + 4)
        rec_pos += 16
        if tag == b"cmap":
            cmap_offset = tbl_off
            break
    if cmap_offset is None or cmap_offset + 4 > len(data):
        raise ValueError("font missing cmap table")

    _ver, num_subtables = struct.unpack_from(">HH", data, cmap_offset)
    sub_pos = cmap_offset + 4
    if sub_pos + num_subtables * 8 > len(data):
        raise ValueError("truncated cmap encoding records")

    # Prefer full Unicode (platform 0 or platform 3 encoding 10/1).
    candidates: list[tuple[int, int]] = []
    for _ in range(num_subtables):
        plat_id, enc_id, rel_off = struct.unpack_from(">HHI", data, sub_pos)
        sub_pos += 8
        sub_off = cmap_offset + rel_off
        if sub_off + 2 > len(data):
            continue
        is_unicode = (plat_id == 0) or (plat_id == 3 and enc_id in (1, 10))
        if not is_unicode:
            continue
        fmt = struct.unpack_from(">H", data, sub_off)[0]
        if fmt in (0, 4, 6, 12):
            candidates.append((fmt, sub_off))

    ranges: list[tuple[int, int]] = []
    for fmt, sub_off in candidates:
        if fmt == 12:
            ranges.extend(_parse_cmap_format12(data, sub_off))
        elif fmt == 4:
            ranges.extend(_parse_cmap_format4(data, sub_off))
        elif fmt == 6:
            ranges.extend(_parse_cmap_format6(data, sub_off))
        elif fmt == 0:
            ranges.extend(_parse_cmap_format0(data, sub_off))
    return _merge_ranges(ranges)


def read_font_codepoints(path: str | Path) -> list[tuple[int, int]]:
    """Reads covered Unicode codepoint ranges `[(start, end), ...]` from a TTF/OTF/TTC file."""
    path = Path(path)
    data = path.read_bytes()
    if len(data) < 12:
        raise ValueError(f"{path}: truncated font file")
    magic = data[:4]
    if magic == b"ttcf":
        _major, _minor, num_fonts = struct.unpack_from(">HHI", data, 4)
        if 12 + num_fonts * 4 > len(data):
            raise ValueError(f"{path}: truncated TTC header")
        offsets = struct.unpack_from(f">{num_fonts}I", data, 12)
        all_ranges: list[tuple[int, int]] = []
        for off in offsets:
            all_ranges.extend(_parse_sfnt_cmap(data, off))
        return _merge_ranges(all_ranges)
    return _parse_sfnt_cmap(data, 0)


class CodepointSet:
    """Fast sorted-interval set for Unicode codepoint membership."""

    def __init__(self, ranges: list[tuple[int, int]] | None = None) -> None:
        self._ranges = _merge_ranges(list(ranges or []))
        self._starts = [r[0] for r in self._ranges]

    def update(self, ranges: list[tuple[int, int]]) -> None:
        self._ranges = _merge_ranges(self._ranges + list(ranges))
        self._starts = [r[0] for r in self._ranges]

    def __contains__(self, cp: int) -> bool:
        idx = bisect_right(self._starts, cp) - 1
        return idx >= 0 and cp <= self._ranges[idx][1]

    def __bool__(self) -> bool:
        return bool(self._ranges)


def is_ignorable_codepoint(cp: int) -> bool:
    """Returns True for whitespace, control chars, and zero-width formatters."""
    if cp <= 0x20 or cp == 0x7F or cp == 0x00A0 or cp == 0x3000:
        return True
    if 0x0080 <= cp <= 0x009F:
        return True
    if cp in (0x00AD, 0x200B, 0x200C, 0x200D, 0x200E, 0x200F, 0x2060, 0xFEFF):
        return True
    if 0xFE00 <= cp <= 0xFE0F:
        return True
    return False


def find_suspicious_chars(tables: dict[str, dict[str, str]]) -> list[str]:
    """Finds decoding corruption (`U+FFFD`) and Private Use Area gaiji (`U+E000..F8FF`)."""
    warnings: list[str] = []
    for locale, table in sorted(tables.items()):
        replacement_keys: list[str] = []
        pua_samples: dict[int, str] = {}
        for key, raw in sorted(table.items()):
            rendered = markup.rendered_text(raw)
            if "\ufffd" in rendered:
                replacement_keys.append(key)
            for ch in rendered:
                cp = ord(ch)
                if 0xE000 <= cp <= 0xF8FF and cp not in pua_samples:
                    pua_samples[cp] = key
        if replacement_keys:
            sample = ", ".join(replacement_keys[:5])
            more = "" if len(replacement_keys) <= 5 else f" (+{len(replacement_keys) - 5})"
            warnings.append(
                f"text[{locale}]: U+FFFD replacement character (possible decoding error) in {len(replacement_keys)} key(s): {sample}{more}"
            )
        if pua_samples:
            sample = ", ".join(f"U+{cp:04X} ({pua_samples[cp]})" for cp in sorted(pua_samples)[:5])
            more = "" if len(pua_samples) <= 5 else f" (+{len(pua_samples) - 5})"
            warnings.append(
                f"text[{locale}]: Private Use Area codepoint(s) that may render as tofu: {sample}{more}"
            )
    return warnings


def discover_bundled_fonts(fonts_path: Path, locales: list[str]) -> tuple[list[Path], dict[str, list[Path]]]:
    """Finds shared fonts under `fonts_path` and optional per-locale fonts under `fonts_path/<locale>/`."""
    if fonts_path.is_file():
        return ([fonts_path] if fonts_path.suffix.lower() in FONT_EXTENSIONS else []), {}
    if not fonts_path.is_dir():
        return [], {}
    locale_set = set(locales)
    shared: list[Path] = []
    per_locale: dict[str, list[Path]] = {loc: [] for loc in locales}
    for path in sorted(fonts_path.rglob("*")):
        if not path.is_file() or path.suffix.lower() not in FONT_EXTENSIONS:
            continue
        rel = path.relative_to(fonts_path)
        if len(rel.parts) >= 2 and rel.parts[0] in locale_set:
            per_locale[rel.parts[0]].append(path)
        else:
            shared.append(path)
    return shared, per_locale


def load_font_config(fonts_path: Path, config_path: Path | None = None) -> dict[str, Any]:
    """Loads optional `fonts.json` metadata controlling font scopes and system-font fallbacks.

    Schema (all keys optional)::

        {
          "allow_system_fallback": ["ja"],
          "fonts": {
            "Jua-Regular.ttf": {
              "locales": ["ko"],
              "scope": "ui",
              "key_prefixes": ["ui_", "cfg_", "title_"],
              "ignore": false
            }
          }
        }
    """
    cfg_file = config_path if config_path is not None else (fonts_path / "fonts.json" if fonts_path.is_dir() else None)
    if cfg_file is None or not cfg_file.is_file():
        return {}
    raw = json.loads(cfg_file.read_text(encoding="utf-8"))
    if not isinstance(raw, dict):
        raise ValueError(f"{cfg_file}: fonts.json root must be a JSON object")
    return raw


def _font_rule_for(fp: Path, fonts_root: Path, rules: dict[str, Any]) -> dict[str, Any]:
    if not rules:
        return {}
    candidates: list[str] = [fp.name]
    if fonts_root.is_dir():
        try:
            candidates.insert(0, fp.relative_to(fonts_root).as_posix())
        except ValueError:
            pass
    for key in candidates:
        entry = rules.get(key)
        if isinstance(entry, dict):
            return entry
    return {}


def check_font_coverage(
    tables: dict[str, dict[str, str]],
    fonts_path: str | Path,
    *,
    locales: list[str] | None = None,
    config_path: str | Path | None = None,
) -> FontCoverageReport:
    """Checks that bundled font(s) cover every rendered character in the locale text tables.

    Respects optional `fonts.json` (or `config_path`) for UI-only fonts, per-font locale
    restrictions, key-prefix scoping, and locales that intentionally fall back to system fonts.
    """
    fonts_path = Path(fonts_path)
    target_locales = locales if locales is not None else sorted(tables)
    report = FontCoverageReport()

    try:
        cfg = load_font_config(fonts_path, Path(config_path) if config_path else None)
    except (OSError, ValueError) as exc:
        report.errors.append(f"font config: {exc}")
        return report

    allow_fallback = {str(x) for x in cfg.get("allow_system_fallback", []) if isinstance(x, str)}
    font_rules_raw = cfg.get("fonts", {})
    font_rules: dict[str, Any] = font_rules_raw if isinstance(font_rules_raw, dict) else {}

    shared_fonts, per_locale_fonts = discover_bundled_fonts(fonts_path, target_locales)
    cache: dict[Path, list[tuple[int, int]]] = {}

    def _load(fp: Path) -> list[tuple[int, int]]:
        if fp not in cache:
            try:
                cache[fp] = read_font_codepoints(fp)
            except (OSError, ValueError) as exc:
                report.errors.append(f"font {fp}: {exc}")
                cache[fp] = []
        return cache[fp]

    for loc in target_locales:
        table = tables.get(loc)
        if not table:
            continue
        if loc in allow_fallback:
            report.skipped_locales.append(loc)
            continue

        # Collect fonts applicable to `loc`, honoring per-font `ignore` and `locales` rules.
        raw_candidates = list(per_locale_fonts.get(loc, [])) + list(shared_fonts)
        loc_fonts: list[Path] = []
        font_scopes: list[str] = []
        ui_prefixes: list[str] = []
        for fp in raw_candidates:
            rule = _font_rule_for(fp, fonts_path, font_rules)
            if bool(rule.get("ignore", False)):
                continue
            rule_locales = rule.get("locales")
            if isinstance(rule_locales, list) and rule_locales and loc not in rule_locales:
                continue
            loc_fonts.append(fp)
            scope = str(rule.get("scope", "dialogue")).strip().lower() or "dialogue"
            font_scopes.append(scope)
            prefixes = rule.get("key_prefixes")
            if isinstance(prefixes, list):
                ui_prefixes.extend(str(p) for p in prefixes if isinstance(p, str) and p)

        report.fonts_by_locale[loc] = [str(p) for p in loc_fonts]
        if not loc_fonts:
            # If fonts existed but were explicitly scoped to other locales / ignored, don't fail.
            if raw_candidates and font_rules:
                report.skipped_locales.append(loc)
            else:
                report.warnings.append(f"fonts[{loc}]: no bundled TTF/OTF/TTC files found under {fonts_path}")
            continue

        ui_only = all(s == "ui" for s in font_scopes)
        if ui_only and not ui_prefixes:
            # UI-only font without explicit key prefixes: skip full-dialogue coverage enforcement.
            report.skipped_locales.append(loc)
            continue

        covered = CodepointSet()
        for fp in loc_fonts:
            covered.update(_load(fp))
        missing: dict[int, str] = {}
        for key, raw in sorted(table.items()):
            if ui_only and not any(key.startswith(pref) for pref in ui_prefixes):
                continue
            for ch in markup.rendered_text(raw):
                cp = ord(ch)
                if is_ignorable_codepoint(cp) or cp in missing:
                    continue
                if cp not in covered:
                    missing[cp] = key
        if missing:
            report.missing_by_locale[loc] = [
                {"char": chr(cp), "codepoint": f"U+{cp:04X}", "sample_key": missing[cp]}
                for cp in sorted(missing)
            ]
    return report
