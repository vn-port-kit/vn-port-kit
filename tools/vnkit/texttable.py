"""Locale text table helpers: read/write JSON tables and CSV round-trips.

Layout: `<data_dir>/text/<locale>.json` is a flat `{text_id: markup}` map. An
optional sidecar `<data_dir>/text_meta.json` (kept outside `text/` so it never
interferes with locale auto-discovery) can supply per-ID context metadata
(`file`, `line`, `speaker`, `label`, `context`, `note`) included during
`export-csv`.
"""

from __future__ import annotations

import csv
import json
import re
from pathlib import Path
from typing import Any

from . import markup
from .jsonio import loads

RESERVED_COLUMNS: tuple[str, ...] = (
    "id",
    "note",
    "context",
    "speaker",
    "source",
    "file",
    "line",
    "label",
)
#: Locale columns that are written back on import. Any column that looks like a
#: locale code (lowercase letters, optional region) and is not reserved is used.
_LOCALE_COLUMN_RE = re.compile(r"^[a-z]{2,3}(?:[-_][A-Za-z0-9]{2,8})*$")


def text_dir(data_dir: Path) -> Path:
    """Returns the `text/` folder inside a game data directory."""
    return Path(data_dir) / "text"


def default_meta_path(data_dir: Path) -> Path:
    """Returns the optional sidecar context metadata path (`<data_dir>/text_meta.json`)."""
    return Path(data_dir) / "text_meta.json"


def load_table(path: Path) -> dict[str, str]:
    """Loads one locale table; returns an empty dict when the file is missing."""
    path = Path(path)
    if not path.exists():
        return {}
    data = loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise ValueError(f"{path}: text table must be a JSON object")
    return {str(k): str(v) for k, v in data.items()}


def load_meta(path: Path) -> dict[str, dict[str, Any]]:
    """Loads optional per-key context metadata from a JSON object `{id: {...}}`."""
    path = Path(path)
    if not path.exists():
        return {}
    data = loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise ValueError(f"{path}: text metadata must be a JSON object")
    out: dict[str, dict[str, Any]] = {}
    for key, val in data.items():
        if isinstance(val, dict):
            out[str(key)] = val
        elif isinstance(val, str):
            out[str(key)] = {"note": val}
    return out


def _format_source(meta: dict[str, Any]) -> str:
    if meta.get("source"):
        return str(meta["source"])
    parts: list[str] = []
    file_name = str(meta.get("file", "")).strip()
    line = meta.get("line")
    if file_name:
        if line is not None and str(line).strip() != "":
            parts.append(f"{file_name}:{line}")
        else:
            parts.append(file_name)
    label = str(meta.get("label", "")).strip()
    if label:
        parts.append(label)
    return " ".join(parts)


def write_table(path: Path, table: dict[str, str]) -> None:
    """Writes a locale table with sorted keys and a trailing newline."""
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    ordered = {k: table[k] for k in sorted(table)}
    path.write_text(json.dumps(ordered, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def load_tables(data_dir: Path) -> dict[str, dict[str, str]]:
    """Loads every `<locale>.json` table under `<data_dir>/text/`."""
    directory = text_dir(data_dir)
    tables: dict[str, dict[str, str]] = {}
    if not directory.is_dir():
        return tables
    for path in sorted(directory.glob("*.json")):
        tables[path.stem] = load_table(path)
    return tables


def export_csv(
    data_dir: Path,
    out_csv: Path,
    locales: list[str] | None = None,
    *,
    meta_path: Path | None = None,
) -> dict[str, int]:
    """Exports all locale tables to one CSV file.

    Without metadata: columns are `id`, then one column per locale, then `note`.
    When metadata is provided via `meta_path` (or auto-discovered at
    `<data_dir>/text_meta.json`), columns are `id,source,speaker,context,<locales...>,note`.
    Returns `{locale: row_count}` for cells that were non-empty.
    """
    data_dir = Path(data_dir)
    tables = load_tables(data_dir)
    if not tables:
        raise FileNotFoundError(f"no locale tables found under {text_dir(data_dir)}")
    if locales is None:
        locales = list(tables.keys())
        if "ja" in locales:
            locales.remove("ja")
            locales.insert(0, "ja")
    if not locales:
        raise ValueError("locales must not be empty")

    resolved_meta = Path(meta_path) if meta_path is not None else default_meta_path(data_dir)
    if meta_path is not None and not resolved_meta.is_file():
        raise FileNotFoundError(f"metadata file not found: {resolved_meta}")
    meta = load_meta(resolved_meta) if resolved_meta.is_file() else {}
    include_context = bool(meta)

    seen: dict[str, None] = {}
    for loc in locales:
        for key in tables.get(loc, {}):
            seen[key] = None
    # Keep the source order of the default table, then extras alphabetically.
    primary = tables.get(locales[0], {})
    ordered = [k for k in primary if k in seen] + sorted(k for k in seen if k not in primary)

    out_csv = Path(out_csv)
    out_csv.parent.mkdir(parents=True, exist_ok=True)
    counts: dict[str, int] = {}
    with out_csv.open("w", encoding="utf-8", newline="") as fh:
        writer = csv.writer(fh)
        if include_context:
            writer.writerow(["id", "source", "speaker", "context", *locales, "note"])
        else:
            writer.writerow(["id", *locales, "note"])
        for key in ordered:
            entry_meta = meta.get(key, {})
            if include_context:
                row = [
                    key,
                    _format_source(entry_meta),
                    str(entry_meta.get("speaker", "")),
                    str(entry_meta.get("context", "")),
                ]
            else:
                row = [key]
            for loc in locales:
                value = tables.get(loc, {}).get(key, "")
                if value != "":
                    counts[loc] = counts.get(loc, 0) + 1
                row.append(value)
            row.append(str(entry_meta.get("note", "")) if include_context else "")
            writer.writerow(row)
    return counts


def import_csv(
    csv_path: Path,
    data_dir: Path,
    *,
    strict: bool = False,
    default_locale: str = "",
    check_pauses: bool = False,
) -> dict[str, int]:
    """Imports edited CSV cells back into `<data_dir>/text/<locale>.json`.

    Always validates before writing any file:
    - Rejects duplicate `id` rows in the CSV.
    - Rejects invalid VNText neutral markup syntax in any non-empty cell.

    With `strict=True`:
    - Rejects keys not present in the existing primary locale table.
    - Rejects `[name]` / `[var=...]` placeholder mismatches against the primary locale
      (and pause tag mismatches when `check_pauses=True`).

    Non-empty cells overwrite existing values; empty cells are skipped so a
    partially filled translation sheet never erases existing translations.
    Returns `{locale: updated_cell_count}`.
    """
    csv_path = Path(csv_path)
    data_dir = Path(data_dir)
    with csv_path.open("r", encoding="utf-8-sig", newline="") as fh:
        reader = csv.reader(fh)
        try:
            header = next(reader)
        except StopIteration as exc:  # pragma: no cover - empty file
            raise ValueError(f"{csv_path}: empty CSV") from exc
        header = [h.strip() for h in header]
        if not header or header[0] != "id":
            raise ValueError(f"{csv_path}: first column must be 'id'")
        locale_columns: list[tuple[int, str]] = [
            (i, name) for i, name in enumerate(header)
            if i > 0 and name not in RESERVED_COLUMNS and _LOCALE_COLUMN_RE.match(name)
        ]
        existing_all = load_tables(data_dir)
        tables: dict[str, dict[str, str]] = {}
        existed: dict[str, bool] = {}
        for _, loc in locale_columns:
            path = text_dir(data_dir) / f"{loc}.json"
            existed[loc] = path.exists()
            tables[loc] = load_table(path)

        primary_loc = ""
        primary_table: dict[str, str] = {}
        primary_info: dict[str, markup.MarkupInfo] = {}
        if strict:
            if default_locale:
                primary_loc = default_locale
            elif "ja" in existing_all:
                primary_loc = "ja"
            elif existing_all:
                primary_loc = sorted(existing_all)[0]
            elif locale_columns:
                primary_loc = locale_columns[0][1]
            primary_table = existing_all.get(primary_loc, {})
            if not primary_table:
                raise ValueError(f"{csv_path}: strict import requires existing primary locale table ({primary_loc or 'none'})")
            for k, src in primary_table.items():
                primary_info[k] = markup.inspect(src)

        updated: dict[str, int] = {loc: 0 for _, loc in locale_columns}
        seen_ids: dict[str, int] = {}
        validation_errors: list[str] = []

        for line_no, row in enumerate(reader, start=2):
            if not row or row[0].strip() == "":
                continue
            key = row[0].strip()
            if key in seen_ids:
                validation_errors.append(
                    f"{csv_path}:{line_no}: duplicate id {key!r} (first seen at line {seen_ids[key]})"
                )
                continue
            seen_ids[key] = line_no

            if strict and key not in primary_table:
                validation_errors.append(
                    f"{csv_path}:{line_no}: unknown id {key!r} not in primary locale {primary_loc!r}"
                )
                continue

            for idx, loc in locale_columns:
                if idx >= len(row):
                    continue
                value = row[idx]
                if value == "":
                    continue
                try:
                    actual_info = markup.inspect(value)
                except ValueError as exc:
                    validation_errors.append(f"{csv_path}:{line_no}: [{loc}] {key}: markup: {exc}")
                    continue
                if strict and loc != primary_loc and key in primary_info:
                    expected_info = primary_info[key]
                    if actual_info.variables != expected_info.variables:
                        validation_errors.append(
                            f"{csv_path}:{line_no}: [{loc}] {key}: placeholders differ from {primary_loc}"
                        )
                        continue
                    if check_pauses and actual_info.pauses != expected_info.pauses:
                        validation_errors.append(
                            f"{csv_path}:{line_no}: [{loc}] {key}: pause tags differ from {primary_loc}"
                        )
                        continue
                if tables[loc].get(key) != value:
                    tables[loc][key] = value
                    updated[loc] += 1

        if validation_errors:
            preview = "; ".join(validation_errors[:5])
            more = "" if len(validation_errors) <= 5 else f" (+{len(validation_errors) - 5} more)"
            raise ValueError(f"{preview}{more}")

    for _, loc in locale_columns:
        if existed[loc] or tables[loc]:
            write_table(text_dir(data_dir) / f"{loc}.json", tables[loc])
    return updated
