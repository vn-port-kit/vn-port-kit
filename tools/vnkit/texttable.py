"""Locale text table helpers: read/write JSON tables and CSV round-trips.

Layout: `<data_dir>/text/<locale>.json` is a flat `{text_id: markup}` map. The
translation workbench exports every key from every table into one CSV
(`id,ja,ko,en,...`) and imports edited cells back into the per-locale tables.
"""

from __future__ import annotations

import csv
import json
import re
from pathlib import Path

from .jsonio import loads

RESERVED_COLUMNS: tuple[str, ...] = ("id", "note", "context", "speaker")
#: Locale columns that are written back on import. Any column that looks like a
#: locale code (lowercase letters, optional region) and is not reserved is used.
_LOCALE_COLUMN_RE = re.compile(r"^[a-z]{2,3}(?:[-_][A-Za-z0-9]{2,8})*$")


def text_dir(data_dir: Path) -> Path:
    """Returns the `text/` folder inside a game data directory."""
    return Path(data_dir) / "text"


def load_table(path: Path) -> dict[str, str]:
    """Loads one locale table; returns an empty dict when the file is missing."""
    path = Path(path)
    if not path.exists():
        return {}
    data = loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise ValueError(f"{path}: text table must be a JSON object")
    return {str(k): str(v) for k, v in data.items()}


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


def export_csv(data_dir: Path, out_csv: Path, locales: list[str] | None = None) -> dict[str, int]:
    """Exports all locale tables to one CSV file.

    Columns: `id`, then one column per locale (default locale first), then `note`.
    Returns `{locale: row_count}` for cells that were non-empty.
    """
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
        writer.writerow(["id", *locales, "note"])
        for key in ordered:
            row = [key]
            for loc in locales:
                value = tables.get(loc, {}).get(key, "")
                if value != "":
                    counts[loc] = counts.get(loc, 0) + 1
                row.append(value)
            row.append("")
            writer.writerow(row)
    return counts


def import_csv(csv_path: Path, data_dir: Path) -> dict[str, int]:
    """Imports edited CSV cells back into `<data_dir>/text/<locale>.json`.

    - Columns named like locale codes (other than reserved columns) are written.
    - Non-empty cells overwrite existing values; empty cells are skipped so a
      partially filled translation sheet never erases existing translations.
    - Existing keys that are not listed in the CSV are kept.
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
        tables: dict[str, dict[str, str]] = {}
        existed: dict[str, bool] = {}
        for _, loc in locale_columns:
            path = text_dir(data_dir) / f"{loc}.json"
            existed[loc] = path.exists()
            tables[loc] = load_table(path)
        updated: dict[str, int] = {loc: 0 for _, loc in locale_columns}
        for line_no, row in enumerate(reader, start=2):
            if not row or row[0].strip() == "":
                continue
            key = row[0].strip()
            for idx, loc in locale_columns:
                if idx >= len(row):
                    continue
                value = row[idx]
                if value == "":
                    continue
                if tables[loc].get(key) != value:
                    tables[loc][key] = value
                    updated[loc] += 1
    for _, loc in locale_columns:
        if existed[loc] or tables[loc]:
            write_table(text_dir(data_dir) / f"{loc}.json", tables[loc])
    return updated
