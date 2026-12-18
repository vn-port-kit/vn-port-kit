"""Lightweight universal integrity checker for Godot 4 game ports.

Checks invariants that apply to any port regardless of genre, script format or
UI structure:
- `project.godot` exists and `run/main_scene` points to an existing scene.
- Every JSON file under `game/data/` parses cleanly without duplicate keys.
- If `game/data/text/*.json` exists: validates locale table structure, neutral
  markup syntax/nesting, and cross-locale key completeness.
- If `game/data/manifest.json` exists: verifies every `res://` asset exists on
  disk inside the project and is not a Godot sidecar file.
- Rejects references to `res://original/` in `project.godot` or `game/`.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from pathlib import Path
import re
from typing import Any

from . import fontcheck, markup, uiassets
from .jsonio import loads

_DISALLOWED_ROOTS = frozenset({"original", "tools", "tests", "build", "docs", "scripts"})
_SCENE_UID_RE = re.compile(r'\buid="([^"]+)"')


@dataclass
class CheckReport:
    """Result of checking a Godot port workspace."""

    errors: list[str] = field(default_factory=list)
    warnings: list[str] = field(default_factory=list)
    stats: dict[str, int] = field(default_factory=dict)

    @property
    def ok(self) -> bool:
        return not self.errors


def _res_path(root: Path, value: str) -> Path | None:
    if not isinstance(value, str) or not value.startswith("res://"):
        return None
    rel = value[len("res://"):]
    if not rel:
        return None
    path = (root / rel).resolve()
    if not path.is_relative_to(root) or path == root:
        return None
    if path.relative_to(root).parts[0] in _DISALLOWED_ROOTS:
        return None
    return path


def _resolve_uid_scene(root: Path, uid: str) -> Path | None:
    if not uid.startswith("uid://"):
        return None
    for path in sorted(root.rglob("*")):
        if not path.is_file():
            continue
        rel_parts = path.relative_to(root).parts
        if any(part.startswith(".") for part in rel_parts) or rel_parts[0] in _DISALLOWED_ROOTS:
            continue
        suffix = path.suffix.lower()
        if suffix == ".tscn":
            try:
                with path.open("r", encoding="utf-8", errors="replace") as fh:
                    header = fh.readline()
            except OSError:
                continue
            match = _SCENE_UID_RE.search(header)
            if match and match.group(1) == uid:
                return path
        elif path.name.lower().endswith((".tscn.uid", ".scn.uid")):
            try:
                if path.read_text(encoding="utf-8", errors="replace").strip() == uid:
                    target = path.with_suffix("")
                    if target.is_file():
                        return target
            except OSError:
                continue
    return None


def _parse_godot_string_value(val: str) -> str:
    stripped = val.strip()
    if stripped.startswith('"'):
        out: list[str] = []
        escaped = False
        for ch in stripped[1:]:
            if escaped:
                out.append(ch)
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == '"':
                return "".join(out)
            else:
                out.append(ch)
        return "".join(out)
    return stripped.partition(";")[0].strip()


def _read_application_setting(project_godot: Path, setting_key: str) -> str:
    section = ""
    for raw in project_godot.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if line.startswith("[") and line.endswith("]"):
            section = line
            continue
        if section != "[application]":
            continue
        key, sep, val = line.partition("=")
        if sep and key.strip() == setting_key:
            return _parse_godot_string_value(val)
    return ""


def _read_main_scene(project_godot: Path) -> str:
    return _read_application_setting(project_godot, "run/main_scene")


def _iter_manifest_res_paths(node: Any, prefix: str = "") -> list[tuple[str, str]]:
    found: list[tuple[str, str]] = []
    if isinstance(node, dict):
        for k, v in node.items():
            label = f"{prefix}.{k}" if prefix else str(k)
            found.extend(_iter_manifest_res_paths(v, label))
    elif isinstance(node, list):
        for i, v in enumerate(node):
            found.extend(_iter_manifest_res_paths(v, f"{prefix}[{i}]"))
    elif isinstance(node, str) and node.startswith("res://"):
        found.append((prefix, node))
    return found


def _check_export_presets(root: Path) -> list[str]:
    """Warns on macOS export settings likely to break ad-hoc codesign or zip seals."""
    presets_file = root / "export_presets.cfg"
    if not presets_file.is_file():
        return []
    try:
        lines = presets_file.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        return []

    presets: dict[str, dict[str, str]] = {}
    section = ""
    for raw in lines:
        line = raw.strip()
        if line.startswith("[") and line.endswith("]"):
            section = line[1:-1]
            continue
        k, sep, v = line.partition("=")
        if not sep or not section.startswith("preset."):
            continue
        base_section = section[:-len(".options")] if section.endswith(".options") else section
        bucket = presets.setdefault(base_section, {})
        bucket[k.strip()] = v.strip().strip('"')

    warnings: list[str] = []
    for preset_id, fields in sorted(presets.items()):
        platform = fields.get("platform", "")
        name = fields.get("name", "")
        if platform != "macOS" and name != "macOS":
            continue
        export_path = fields.get("export_path", "")
        if export_path:
            export_name = Path(export_path).name
            if not export_name.isascii():
                warnings.append(
                    f"export_presets.cfg[{preset_id}]: macOS export_path filename {export_name!r} "
                    "contains non-ASCII characters (use ASCII bundle/executable names to avoid macOS codesign failures)"
                )
        bundle_id = fields.get("application/bundle_identifier", "")
        if bundle_id and not bundle_id.isascii():
            warnings.append(
                f"export_presets.cfg[{preset_id}]: macOS bundle_identifier {bundle_id!r} contains non-ASCII characters"
            )
    return warnings


def check_project(
    root: str | Path,
    *,
    default_locale: str = "",
    check_fonts: bool = False,
    fonts_dir: str | Path | None = None,
) -> CheckReport:
    """Checks project configuration, JSON data, locale text tables, UI overrides, fonts and manifest."""
    root = Path(root).resolve()
    report = CheckReport()
    errors = report.errors
    warnings = report.warnings

    # 1. project.godot & main scene.
    project_file = root / "project.godot"
    if not project_file.is_file():
        errors.append(f"project.godot not found at {root}")
        return report

    try:
        project_text = project_file.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError) as exc:
        errors.append(f"project.godot: cannot read as UTF-8: {exc}")
        return report
    if "res://original/" in project_text:
        errors.append("project.godot must not reference res://original/")

    main_scene = _read_main_scene(project_file)
    scene_path = _resolve_uid_scene(root, main_scene) if main_scene.startswith("uid://") else _res_path(root, main_scene)
    if scene_path is None or not scene_path.is_file() or scene_path.suffix.lower() not in (".tscn", ".scn"):
        errors.append(f"project.godot: run/main_scene must point to an existing scene (got {main_scene!r})")

    app_name = _read_application_setting(project_file, "config/name")
    if app_name and not app_name.isascii():
        warnings.append(
            f"project.godot: config/name {app_name!r} contains non-ASCII characters "
            "(Godot derives macOS bundle/executable/.pck names from config/name, which can break APFS codesign seals; "
            "use an ASCII config/name and localize the window title at runtime via get_window().title)"
        )

    warnings.extend(_check_export_presets(root))

    # 2. Check for accidental references to res://original/ in game/ scripts/scenes.
    game_dir = root / "game"
    if game_dir.is_dir():
        for path in sorted(game_dir.rglob("*")):
            if not path.is_file() or path.suffix.lower() not in (".gd", ".tscn", ".tres", ".json", ".gdshader"):
                continue
            rel = path.relative_to(root).as_posix()
            try:
                content = path.read_text(encoding="utf-8")
            except UnicodeDecodeError as exc:
                errors.append(f"{rel}: file is not valid UTF-8 ({exc})")
                continue
            except OSError:
                continue
            if "res://original/" in content:
                errors.append(f"{rel}: must not reference res://original/ at runtime")

    # 3. Validate all JSON files under game/data/ for syntax and duplicate keys.
    data_dir = game_dir / "data"
    json_count = 0
    if data_dir.is_dir():
        for path in sorted(data_dir.rglob("*.json")):
            json_count += 1
            try:
                parsed = loads(path.read_text(encoding="utf-8"))
                if parsed is None:
                    errors.append(f"{path.relative_to(root).as_posix()}: JSON root cannot be null")
            except (OSError, ValueError) as exc:
                errors.append(f"{path.relative_to(root).as_posix()}: invalid JSON: {exc}")

    # 4. Optional locale text tables under game/data/text/*.json.
    text_dir = data_dir / "text"
    tables: dict[str, dict[str, str]] = {}
    if text_dir.is_dir():
        for path in sorted(text_dir.glob("*.json")):
            locale = path.stem
            try:
                raw = loads(path.read_text(encoding="utf-8"))
            except (OSError, ValueError):
                continue  # Already recorded in step 3.
            if not isinstance(raw, dict):
                errors.append(f"text[{locale}]: root must be a JSON object")
                continue
            table: dict[str, str] = {}
            for key, value in raw.items():
                if not isinstance(value, str):
                    errors.append(f"text[{locale}]: value for {key!r} must be a string")
                    continue
                table[str(key)] = value
            tables[locale] = table

    primary = default_locale
    if tables:
        primary = default_locale if default_locale in tables else ("ja" if "ja" in tables else sorted(tables)[0])
        if default_locale and default_locale not in tables:
            errors.append(f"text: requested default locale {default_locale!r} not found in {sorted(tables)}")
        primary_table = tables[primary]

        # Inspect markup in primary table and compare against all other locales.
        primary_info: dict[str, markup.MarkupInfo] = {}
        for key, source in primary_table.items():
            try:
                primary_info[key] = markup.inspect(source)
            except ValueError as exc:
                errors.append(f"text[{primary}] {key}: markup: {exc}")

        for locale, table in sorted(tables.items()):
            if locale == primary:
                continue
            extra_keys = sorted(k for k in table if k not in primary_table)
            if extra_keys:
                sample = ", ".join(extra_keys[:5])
                more = "" if len(extra_keys) <= 5 else f" (+{len(extra_keys) - 5})"
                warnings.append(f"text[{locale}]: {len(extra_keys)} key(s) not in {primary}: {sample}{more}")

            for key, source in primary_table.items():
                if not source.strip():
                    continue
                val = table.get(key, "")
                if not val.strip():
                    if key.startswith("__ui."):
                        warnings.append(f"text[{locale}]: missing UI key {key!r}")
                    else:
                        errors.append(f"text[{locale}]: missing or empty text id {key!r}")
                    continue
                try:
                    actual = markup.inspect(val)
                except ValueError as exc:
                    errors.append(f"text[{locale}] {key}: markup: {exc}")
                    continue
                expected = primary_info.get(key)
                if expected is not None:
                    if expected.variables != actual.variables:
                        warnings.append(f"text[{locale}] {key}: placeholder counts differ from {primary}")
                    if expected.pauses != actual.pauses:
                        warnings.append(f"text[{locale}] {key}: pause tags differ from {primary}")

            for key in extra_keys:
                val = table[key]
                if not val.strip():
                    continue
                try:
                    markup.inspect(val)
                except ValueError as exc:
                    errors.append(f"text[{locale}] {key}: markup: {exc}")

        warnings.extend(fontcheck.find_suspicious_chars(tables))

    # 5. Optional manifest.json asset existence check.
    manifest_path = data_dir / "manifest.json"
    manifest_assets = 0
    if manifest_path.is_file():
        try:
            manifest_raw = loads(manifest_path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            manifest_raw = None
        if manifest_raw is not None:
            for label, value in _iter_manifest_res_paths(manifest_raw):
                manifest_assets += 1
                target = _res_path(root, value)
                if target is None:
                    errors.append(f"manifest[{label}]: invalid project res:// path: {value}")
                elif not target.is_file():
                    errors.append(f"manifest[{label}]: missing asset file: {value}")
                elif target.suffix.lower() in (".import", ".uid"):
                    errors.append(f"manifest[{label}]: points to Godot sidecar file: {value}")

    # 6. Optional localized UI image override checks under game/assets/ui/.
    ui_dir = game_dir / "assets" / "ui"
    ui_pairs = 0
    if ui_dir.is_dir():
        ui_report = uiassets.check_ui_assets(
            ui_dir,
            default_locale=primary,
            locales=list(tables.keys()) if tables else None,
        )
        ui_pairs = ui_report.checked_pairs
        errors.extend(ui_report.errors)
        warnings.extend(ui_report.warnings)

    # 7. Optional bundled font cmap coverage checks under game/assets/fonts/.
    resolved_fonts = Path(fonts_dir) if fonts_dir is not None else (game_dir / "assets" / "fonts")
    has_bundled_fonts = resolved_fonts.is_file() or (
        resolved_fonts.is_dir()
        and any(p.is_file() and p.suffix.lower() in fontcheck.FONT_EXTENSIONS for p in resolved_fonts.rglob("*"))
    )
    font_missing = 0
    if tables and (check_fonts or fonts_dir is not None or has_bundled_fonts):
        fc = fontcheck.check_font_coverage(tables, resolved_fonts)
        errors.extend(fc.errors)
        warnings.extend(fc.warnings)
        for loc, missing_items in sorted(fc.missing_by_locale.items()):
            font_missing += len(missing_items)
            sample = ", ".join(f"{m['codepoint']} '{m['char']}' ({m['sample_key']})" for m in missing_items[:6])
            more = "" if len(missing_items) <= 6 else f" (+{len(missing_items) - 6})"
            msg = f"fonts[{loc}]: {len(missing_items)} character(s) missing from bundled fonts: {sample}{more}"
            if check_fonts:
                errors.append(msg)
            else:
                warnings.append(msg)

    report.stats.update({
        "json_files": json_count,
        "locales": len(tables),
        "text_keys": max((len(t) for t in tables.values()), default=0),
        "manifest_assets": manifest_assets,
        "ui_pairs": ui_pairs,
        "font_missing_chars": font_missing,
    })
    return report
