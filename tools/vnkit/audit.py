"""Cross-checks a ported title under `game/` against the VN Port Kit data contract.

`validate-ir` checks one script's structure in isolation. `audit_project` checks
the project as a whole: config -> scripts -> text tables -> manifest -> assets ->
UI overrides -> plugins. It is the machine-readable definition of done for a
ported title (see `AGENTS.md`).

The config is a Godot `.tres` resource; this module parses the small value
syntax used by `VNConfig` without depending on Godot.
"""

from __future__ import annotations

import re
import subprocess
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

from . import ir, markup
from .jsonio import loads

DEFAULT_CONFIG = "res://game/title.tres"
DEFAULT_UI_IDS_FILE = "addons/vnkit/contracts/vn_ui_ids.gd"
DEFAULT_UI_DIR = "addons/vnkit/ui_default"


@dataclass
class AuditReport:
    """Result of auditing one project."""

    errors: list[str] = field(default_factory=list)
    warnings: list[str] = field(default_factory=list)
    stats: dict[str, int] = field(default_factory=dict)

    @property
    def ok(self) -> bool:
        return not self.errors


# --- Minimal Godot .tres reader -------------------------------------------------


class _TresError(ValueError):
    pass


def _strip_comment(text: str) -> str:
    """Removes a `#` comment outside string literals."""
    out: list[str] = []
    quote = ""
    escaped = False
    for ch in text:
        if quote:
            out.append(ch)
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == quote:
                quote = ""
            continue
        if ch in "\"'":
            quote = ch
            out.append(ch)
        elif ch == "#":
            break
        else:
            out.append(ch)
    return "".join(out)


def _bracket_delta(text: str) -> int:
    """Returns the net open-bracket count outside string literals."""
    delta = 0
    quote = ""
    escaped = False
    for ch in text:
        if quote:
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == quote:
                quote = ""
            continue
        if ch in "\"'":
            quote = ch
        elif ch in "{[(":
            delta += 1
        elif ch in "}])":
            delta -= 1
    return delta


class _ValueParser:
    """Recursive-descent parser for the value syntax used in `.tres` files."""

    def __init__(self, text: str) -> None:
        self.text = text
        self.pos = 0

    def parse(self) -> Any:
        self._ws()
        value = self._value()
        self._ws()
        if self.pos != len(self.text):
            raise _TresError(f"trailing characters in value: {self.text[self.pos:]!r}")
        return value

    def _ws(self) -> None:
        while self.pos < len(self.text) and self.text[self.pos] in " \t\r\n":
            self.pos += 1

    def _peek(self) -> str:
        return self.text[self.pos] if self.pos < len(self.text) else ""

    def _value(self) -> Any:
        self._ws()
        ch = self._peek()
        if ch == '"':
            return self._string()
        if ch == "{":
            return self._dict()
        if ch == "[":
            return self._array()
        if ch and (ch.isdigit() or ch == "-"):
            return self._number()
        if ch and (ch.isalpha() or ch == "_"):
            ident = self._ident()
            self._ws()
            if self._peek() == "(":
                args = self._call_args()
                if ident == "PackedStringArray":
                    return list(args)
                return {ident: args}
            if ident == "true":
                return True
            if ident == "false":
                return False
            if ident == "null":
                return None
            return ident
        raise _TresError(f"unexpected character {ch!r} at {self.pos}")

    def _string(self) -> str:
        assert self._peek() == '"'
        self.pos += 1
        out: list[str] = []
        while self.pos < len(self.text):
            ch = self.text[self.pos]
            self.pos += 1
            if ch == '"':
                return "".join(out)
            if ch == "\\":
                if self.pos >= len(self.text):
                    break
                esc = self.text[self.pos]
                self.pos += 1
                out.append({"n": "\n", "t": "\t", "r": "\r", '"': '"', "\\": "\\"}.get(esc, esc))
            else:
                out.append(ch)
        raise _TresError("unterminated string")

    def _ident(self) -> str:
        start = self.pos
        while self.pos < len(self.text) and (self.text[self.pos].isalnum() or self.text[self.pos] in "_."):
            self.pos += 1
        return self.text[start:self.pos]

    def _number(self) -> int | float:
        start = self.pos
        if self._peek() == "-":
            self.pos += 1
        seen_dot = False
        while self.pos < len(self.text):
            ch = self.text[self.pos]
            if ch.isdigit():
                self.pos += 1
            elif ch == "." and not seen_dot:
                seen_dot = True
                self.pos += 1
            else:
                break
        raw = self.text[start:self.pos]
        return float(raw) if seen_dot else int(raw)

    def _array(self) -> list[Any]:
        assert self._peek() == "["
        self.pos += 1
        out: list[Any] = []
        self._ws()
        if self._peek() == "]":
            self.pos += 1
            return out
        while True:
            out.append(self._value())
            self._ws()
            ch = self._peek()
            if ch == ",":
                self.pos += 1
                self._ws()
                if self._peek() == "]":
                    self.pos += 1
                    return out
            elif ch == "]":
                self.pos += 1
                return out
            else:
                raise _TresError(f"expected ',' or ']' at {self.pos}")

    def _call_args(self) -> list[Any]:
        assert self._peek() == "("
        self.pos += 1
        out: list[Any] = []
        self._ws()
        if self._peek() == ")":
            self.pos += 1
            return out
        while True:
            out.append(self._value())
            self._ws()
            ch = self._peek()
            if ch == ",":
                self.pos += 1
                self._ws()
                if self._peek() == ")":
                    self.pos += 1
                    return out
            elif ch == ")":
                self.pos += 1
                return out
            else:
                raise _TresError(f"expected ',' or ')' at {self.pos}")

    def _dict(self) -> dict[str, Any]:
        assert self._peek() == "{"
        self.pos += 1
        out: dict[str, Any] = {}
        self._ws()
        if self._peek() == "}":
            self.pos += 1
            return out
        while True:
            self._ws()
            if self._peek() == '"':
                key = self._string()
            else:
                key = self._ident()
            self._ws()
            if self._peek() != ":":
                raise _TresError(f"expected ':' after key {key!r} at {self.pos}")
            self.pos += 1
            out[key] = self._value()
            self._ws()
            ch = self._peek()
            if ch == ",":
                self.pos += 1
                self._ws()
                if self._peek() == "}":
                    self.pos += 1
                    return out
            elif ch == "}":
                self.pos += 1
                return out
            else:
                raise _TresError(f"expected ',' or '}}' at {self.pos}")


def parse_tres_resource(path: Path) -> dict[str, Any]:
    """Parses the `[resource]` section of a Godot `.tres` file into a dict."""
    text = path.read_text(encoding="utf-8")
    lines = text.splitlines()
    in_resource = False
    fields: dict[str, Any] = {}
    i = 0
    while i < len(lines):
        raw = lines[i]
        stripped = raw.strip()
        if stripped == "[resource]":
            in_resource = True
            i += 1
            continue
        if in_resource and stripped.startswith("[") and stripped.endswith("]"):
            break
        if not in_resource or not stripped or stripped.startswith(";"):
            i += 1
            continue
        match = re.match(r"^([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)$", stripped)
        if not match:
            i += 1
            continue
        key, value_text = match.group(1), _strip_comment(match.group(2)).strip()
        # Accumulate multi-line dictionaries / arrays / constructors.
        depth = _bracket_delta(value_text)
        while depth > 0 and i + 1 < len(lines):
            i += 1
            nxt = _strip_comment(lines[i]).strip()
            value_text += "\n" + nxt
            depth += _bracket_delta(nxt)
        try:
            fields[key] = _ValueParser(value_text).parse()
        except _TresError as exc:
            raise _TresError(f"{path}: cannot parse field '{key}': {exc}") from exc
        i += 1
    return fields


# --- Audit ----------------------------------------------------------------------


def _res_path(root: Path, value: str) -> Path | None:
    if value.startswith("res://"):
        return root / value[len("res://"):]
    if value.startswith("user://"):
        return None
    return root / value


def _load_json(path: Path, errors: list[str], label: str) -> Any:
    if not path.is_file():
        errors.append(f"{label}: file not found: {path}")
        return None
    try:
        value = loads(path.read_text(encoding="utf-8"))
        if value is None:
            errors.append(f"{label}: JSON root cannot be null")
        return value
    except (OSError, ValueError) as exc:
        errors.append(f"{label}: cannot parse JSON: {exc}")
        return None


def _known_ui_ids(root: Path) -> set[str]:
    path = root / DEFAULT_UI_IDS_FILE
    if not path.is_file():
        return set()
    text = path.read_text(encoding="utf-8")
    ids: set[str] = set()
    for match in re.finditer(r'const\s+\w+\s*:\s*String\s*=\s*"([^"]+)"', text):
        value = match.group(1)
        if not value.startswith("res://"):
            ids.add(value)
    return ids


def _ui_keys_used_by_default_ui(root: Path) -> set[str]:
    keys: set[str] = set()
    base = root / DEFAULT_UI_DIR
    if not base.is_dir():
        return keys
    for path in sorted(base.rglob("*.gd")):
        text = path.read_text(encoding="utf-8")
        for match in re.finditer(r'VNUiText\.text\(\s*[^,]+,\s*"([a-z0-9_]+)"', text):
            keys.add(match.group(1))
    return keys


def _referenced_assets(instruction: dict[str, Any]) -> list[tuple[str, str]]:
    """Returns `(section, logical_key)` pairs referenced by one instruction."""
    op = str(instruction.get("op", ""))
    out: list[tuple[str, str]] = []
    if op == "bg":
        out.append(("images", f"bg/{instruction.get('id', '')}"))
    elif op == "char_show":
        out.append(("images", f"char/{instruction.get('char', '')}/{instruction.get('pose', '')}"))
    elif op == "cg_show":
        out.append(("images", f"cg/{instruction.get('id', '')}"))
    elif op == "bgm":
        out.append(("audio", f"bgm/{instruction.get('id', '')}"))
    elif op == "se":
        out.append(("audio", f"se/{instruction.get('id', '')}"))
    elif op == "say" and instruction.get("voice"):
        out.append(("audio", f"voice/{instruction.get('voice', '')}"))
    elif op == "movie":
        out.append(("movies", f"movie/{instruction.get('id', '')}"))
    return out


def _referenced_texts(instruction: dict[str, Any]) -> list[tuple[str, str]]:
    """Returns `(field, text_id)` pairs referenced by one instruction."""
    op = str(instruction.get("op", ""))
    out: list[tuple[str, str]] = []
    if op == "say":
        out.append(("say.text", str(instruction.get("text", ""))))
    elif op == "chapter":
        out.append(("chapter.text", str(instruction.get("text", ""))))
    elif op == "choice":
        if instruction.get("prompt"):
            out.append(("choice.prompt", str(instruction["prompt"])))
        options = instruction.get("options", [])
        if isinstance(options, list):
            for oi, opt in enumerate(options):
                if isinstance(opt, dict):
                    out.append((f"choice.options[{oi}].text", str(opt.get("text", ""))))
    return out


def _resource(root: Path, value: str, suffix: str = "") -> Path | None:
    if not isinstance(value, str) or not value.startswith("res://") or not value.endswith(suffix):
        return None
    path = (root / value[6:]).resolve()
    if not path.is_relative_to(root) or path in (root, root / "original"):
        return None
    if path.relative_to(root).parts[0] in {"original", "tools", "tests", "build", "docs", "scripts"}:
        return None
    return path


def _audit_cases(root: Path, path: str, uses_ir: bool, report: AuditReport) -> None:
    target = _resource(root, path, ".json")
    if target is None:
        report.errors.append("config.checks_path: expected a res:// JSON file")
        return
    cases = _load_json(target, report.errors, "checks")
    if not isinstance(cases, dict) or not cases:
        report.errors.append("checks: expected a non-empty object of named cases")
        return
    for name, case in cases.items():
        if not name.strip() or not isinstance(case, dict) or not isinstance(case.get("input", {}), dict):
            report.errors.append(f"checks[{name}]: invalid case name or input")
            continue
        expected = case.get("expect")
        if not isinstance(expected, dict) or not expected:
            report.errors.append(f"checks[{name}]: expect must be a non-empty object")
        if uses_ir:
            choices = case.get("input", {}).get("choices", [])
            if not isinstance(choices, list) or any(type(i) is not int or i < 0 for i in choices):
                report.errors.append(f"checks[{name}]: expected non-negative choice indices")
    report.stats["cases"] = len(cases)


def audit_project(root: str | Path, config_res: str = DEFAULT_CONFIG) -> AuditReport:
    """Audits a VN Port Kit project rooted at [param root]."""
    root = Path(root).resolve()
    report = AuditReport()
    errors = report.errors
    warnings = report.warnings

    config_path = _res_path(root, config_res)
    if config_path is None or not config_path.is_file():
        errors.append(f"config: file not found: {config_res}")
        return report
    try:
        cfg = parse_tres_resource(config_path)
    except (ValueError, OSError) as exc:
        errors.append(f"config: {exc}")
        return report

    def cfg_str(key: str, default: str = "") -> str:
        value = cfg.get(key, default)
        return str(value) if value is not None else ""

    def cfg_list(key: str, default: list[str]) -> list[str]:
        value = cfg.get(key, default)
        if isinstance(value, list):
            return [str(v) for v in value]
        return list(default)

    project = root / "project.godot"
    if config_path.resolve() == root / "game/title.tres" and project.is_file():
        section = ""
        for raw in project.read_text(encoding="utf-8").splitlines():
            line = raw.strip()
            if line.startswith("["):
                section = line
            key, sep, value = line.partition("=")
            if section == "[vnkit]" and sep and key.strip() == "config_path":
                if value.partition(";")[0].strip() != f'"{DEFAULT_CONFIG}"':
                    errors.append(f"project.godot: vnkit/config_path must match {DEFAULT_CONFIG}")
    mode = cfg_str("port_mode", "A")
    if mode not in ("A", "B", "C", "D"):
        errors.append(f"config.port_mode: unknown mode {mode!r}")
        return report
    uses_ir = mode in ("A", "B")
    if not uses_ir:
        scene = _resource(root, cfg_str("entry_scene"), ".tscn")
        if scene is None or not scene.is_file():
            errors.append("config.entry_scene: expected an existing res:// scene for mode " + mode)
    if not uses_ir or cfg_str("checks_path"):
        _audit_cases(root, cfg_str("checks_path"), uses_ir, report)
    if mode == "D":
        return report

    data_root_value = cfg_str("data_root", "res://game/data")
    asset_root_value = cfg_str("asset_root", "res://game/assets")
    default_script = cfg_str("default_script", "main")
    start_label = cfg_str("start_label", "start")
    default_locale = cfg_str("default_locale", "ja")
    locales = cfg_list("locales", ["ja"])
    characters = cfg.get("characters", {}) if isinstance(cfg.get("characters"), dict) else {}
    ui_overrides = cfg.get("ui_overrides", {}) if uses_ir and isinstance(cfg.get("ui_overrides"), dict) else {}
    plugins_script = cfg_str("plugins_script", "") if uses_ir else ""
    title_background = cfg_str("title_background", "") if uses_ir else ""
    title_logo = cfg_str("title_logo", "") if uses_ir else ""

    if not data_root_value.startswith("res://"):
        errors.append(f"config: data_root must start with res:// (got {data_root_value!r})")
    if not asset_root_value.startswith("res://"):
        errors.append(f"config: asset_root must start with res:// (got {asset_root_value!r})")
    if not locales:
        errors.append("config: locales must not be empty")
    if default_locale not in locales:
        errors.append(f"config: default_locale {default_locale!r} is not in locales {locales}")

    data_root = _resource(root, data_root_value)
    asset_root = _resource(root, asset_root_value)
    if data_root is None or not data_root.is_dir():
        errors.append(f"config: data_root directory not found: {data_root_value}")
        return report
    if asset_root is None:
        errors.append(f"config: asset_root is invalid: {asset_root_value}")

    # Text tables: every configured locale must exist and be a string map.
    tables: dict[str, dict[str, str]] = {}
    for locale in locales:
        table_path = data_root / "text" / f"{locale}.json"
        raw = _load_json(table_path, errors, f"text[{locale}]")
        if raw is None:
            continue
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
    default_table = tables.get(default_locale, {})
    for locale, table in tables.items():
        if locale == default_locale:
            continue
        extra_keys = sorted(k for k in table if k not in default_table)
        if extra_keys:
            sample = ", ".join(extra_keys[:5])
            more = "" if len(extra_keys) <= 5 else f" (+{len(extra_keys) - 5})"
            warnings.append(f"text[{locale}]: {len(extra_keys)} key(s) not in default locale: {sample}{more}")

    for key, source in default_table.items():
        try:
            expected = markup.inspect(source)
        except ValueError as exc:
            errors.append(f"text[{default_locale}] {key}: markup: {exc}")
            continue
        for locale, table in tables.items():
            if locale == default_locale:
                continue
            if not table.get(key, "").strip():
                if mode == "C" and source.strip():
                    errors.append(f"text[{locale}]: missing or empty scene text id {key!r}")
                continue
            try:
                actual = markup.inspect(table[key])
            except ValueError as exc:
                errors.append(f"text[{locale}] {key}: markup: {exc}")
                continue
            if expected.variables != actual.variables:
                errors.append(f"text[{locale}] {key}: markup variables differ from {default_locale}")
            elif expected.pauses != actual.pauses:
                warnings.append(f"text[{locale}] {key}: pause tags differ from {default_locale}")
    for locale, table in tables.items():
        if locale == default_locale:
            continue
        for key, value in table.items():
            if key in default_table or not value.strip():
                continue
            try:
                markup.inspect(value)
            except ValueError as exc:
                errors.append(f"text[{locale}] {key}: markup: {exc}")

    # Scripts: structural validation, cross-script targets, text/asset/speaker refs.
    scripts_dir = data_root / "scripts"
    script_docs: dict[str, dict[str, Any]] = {}
    labels_by_script: dict[str, set[str]] = {}
    if uses_ir and not scripts_dir.is_dir():
        errors.append(f"scripts: directory not found: {scripts_dir}")
    elif uses_ir:
        files = sorted(scripts_dir.glob("*.vns"))
        if not files:
            errors.append(f"scripts: no .vns files found in {scripts_dir}")
        for path in files:
            try:
                doc = ir.load_script(path)
            except Exception as exc:  # noqa: BLE001 - report any read/parse failure
                errors.append(f"script[{path.stem}]: cannot load: {exc}")
                continue
            for err in ir.validate_document(doc):
                errors.append(f"script[{path.stem}]: {err}")
            script_id = str(doc.get("script_id", path.stem)) if isinstance(doc, dict) else path.stem
            if script_id != path.stem:
                errors.append(f"script[{path.stem}]: script_id {script_id!r} does not match file name")
            if not isinstance(doc, dict) or not isinstance(doc.get("instructions"), list):
                continue
            script_docs[path.stem] = doc
            labels: set[str] = set()
            for ins in doc["instructions"]:
                if isinstance(ins, dict) and ins.get("op") == "label":
                    labels.add(str(ins.get("name", "")))
            labels_by_script[path.stem] = labels

    if uses_ir and default_script not in script_docs:
        errors.append(f"config: default_script {default_script!r} has no script file under {data_root_value}/scripts")
    elif uses_ir and start_label not in labels_by_script.get(default_script, set()):
        errors.append(f"config: start_label {start_label!r} not found in script {default_script!r}")

    # Cross-script jump targets are skipped by validate_document; check them here.
    for script_id, doc in script_docs.items():
        for index, ins in enumerate(doc.get("instructions", [])):
            if not isinstance(ins, dict):
                continue
            op = ins.get("op")
            if op == "jump" and ins.get("script") and str(ins["script"]) != script_id:
                target_script = str(ins["script"])
                target_label = str(ins.get("target", ""))
                if target_script not in script_docs:
                    errors.append(
                        f"script[{script_id}] instruction {index} (jump): unknown script {target_script!r}"
                    )
                elif target_label not in labels_by_script.get(target_script, set()):
                    errors.append(
                        f"script[{script_id}] instruction {index} (jump): label {target_label!r} "
                        f"not found in script {target_script!r}"
                    )

    # Manifest + assets.
    manifest_raw = _load_json(data_root / "manifest.json", errors, "manifest")
    manifest: dict[str, dict[str, str]] = {"images": {}, "audio": {}, "movies": {}}
    if isinstance(manifest_raw, dict):
        if type(manifest_raw.get("version")) is not int or manifest_raw["version"] != 1:
            errors.append("manifest: expected version 1")
        for section in ("images", "audio", "movies"):
            raw_section = manifest_raw.get(section)
            if not isinstance(raw_section, dict):
                errors.append(f"manifest: section {section!r} must be an object")
                continue
            for key, value in raw_section.items():
                if not isinstance(value, str) or value == "":
                    errors.append(f"manifest: {section}[{key!r}] must be a non-empty path string")
                    continue
                manifest[section][str(key)] = value
                target = _resource(root, value)
                if target is None:
                    errors.append(f"manifest: {section}[{key!r}] expected res:// path inside project: {value}")
                    continue
                if not target.is_file():
                    errors.append(f"manifest: {section}[{key!r}] points to missing file: {value}")
                elif target.suffix.lower() in (".import", ".uid"):
                    errors.append(f"manifest: {section}[{key!r}] points to a Godot sidecar file: {value}")
    elif manifest_raw is not None:
        errors.append("manifest: root must be a JSON object")

    # Collect per-instruction references.
    text_refs: dict[str, list[str]] = {}
    asset_refs: dict[tuple[str, str], list[str]] = {}
    plugin_ids: dict[str, list[str]] = {}
    speakers: set[str] = set()
    referenced_text_ids: set[str] = set()
    instruction_count = 0
    for script_id, doc in script_docs.items():
        for index, ins in enumerate(doc.get("instructions", [])):
            if not isinstance(ins, dict):
                continue
            instruction_count += 1
            where = f"script[{script_id}] instruction {index}"
            for field_name, text_id in _referenced_texts(ins):
                if text_id == "":
                    errors.append(f"{where} ({field_name}): empty text id")
                    continue
                referenced_text_ids.add(text_id)
                text_refs.setdefault(text_id, []).append(f"{where} ({field_name})")
            for section, key in _referenced_assets(ins):
                asset_refs.setdefault((section, key), []).append(f"{where} ({ins.get('op')})")
            if ins.get("op") == "plugin":
                pid = str(ins.get("id", ""))
                if pid == "":
                    errors.append(f"{where} (plugin): empty plugin id")
                else:
                    plugin_ids.setdefault(pid, []).append(where)
            if ins.get("op") == "say":
                speaker = str(ins.get("speaker", ""))
                if speaker != "":
                    speakers.add(speaker)

    # Config-level asset references.
    if title_background:
        asset_refs.setdefault(("images", f"ui/{title_background}"), []).append("config.title_background")
    if title_logo:
        asset_refs.setdefault(("images", f"ui/{title_logo}"), []).append("config.title_logo")

    # Text reference checks against every configured locale.
    for text_id, places in sorted(text_refs.items()):
        for locale in locales:
            table = tables.get(locale)
            if table is None:
                continue
            if text_id not in table:
                errors.append(f"text[{locale}]: missing text id {text_id!r} referenced by {places[0]}")
            elif table[text_id].strip() == "":
                errors.append(f"text[{locale}]: empty value for text id {text_id!r} referenced by {places[0]}")

    # Default UI keys are optional (English fallback) but reported as warnings.
    ui_keys = _ui_keys_used_by_default_ui(root) if uses_ir else set()
    for locale in locales:
        table = tables.get(locale)
        if table is None:
            continue
        missing_ui = sorted(k for k in ui_keys if f"__ui.{k}" not in table)
        if missing_ui:
            warnings.append(
                f"text[{locale}]: {len(missing_ui)} of {len(ui_keys)} __ui.* keys missing "
                "(English fallback will be shown)"
            )

    # Stale default-locale keys are a signal of text-id drift.
    stale_ids = sorted(
        k for k in default_table if not k.startswith("__") and k not in referenced_text_ids
    )
    if uses_ir and stale_ids:
        sample = ", ".join(stale_ids[:5])
        more = "" if len(stale_ids) <= 5 else f" (+{len(stale_ids) - 5})"
        warnings.append(f"text[{default_locale}]: {len(stale_ids)} unreferenced key(s): {sample}{more}")

    # Speaker ids must exist in VNConfig.characters.
    for speaker in sorted(speakers):
        if speaker not in characters:
            errors.append(f"config.characters: speaker id {speaker!r} used by a script is not defined")

    # Referenced assets must exist in the manifest and on disk.
    for (section, key), places in sorted(asset_refs.items()):
        if key not in manifest.get(section, {}):
            errors.append(f"manifest[{section}]: missing asset key {key!r} referenced by {places[0]}")

    # UI override ids and files.
    known_ids = _known_ui_ids(root)
    for ui_id, path_value in sorted(ui_overrides.items()):
        if known_ids and str(ui_id) not in known_ids:
            errors.append(f"config.ui_overrides: unknown UI id {ui_id!r}")
        if not isinstance(path_value, str) or path_value == "":
            errors.append(f"config.ui_overrides[{ui_id!r}]: path must be a non-empty string")
            continue
        target = _resource(root, path_value)
        if target is None or not target.is_file():
            errors.append(f"config.ui_overrides[{ui_id!r}]: file not found: {path_value}")
        elif target.suffix.lower() not in (".tscn", ".gd"):
            errors.append(f"config.ui_overrides[{ui_id!r}]: expected .tscn or .gd: {path_value}")

    # Plugin script + plugin id registration (literal ids only; warning otherwise).
    registered_plugins: set[str] = set()
    if plugins_script:
        plugin_path = _resource(root, plugins_script)
        if plugin_path is None or not plugin_path.is_file():
            errors.append(f"config.plugins_script: file not found: {plugins_script}")
        else:
            try:
                plugin_text = plugin_path.read_text(encoding="utf-8")
                for match in re.finditer(r'register_plugin\(\s*["\']([^"\']+)["\']', plugin_text):
                    registered_plugins.add(match.group(1))
            except OSError as exc:
                errors.append(f"config.plugins_script: cannot read: {exc}")
    elif plugin_ids:
        warnings.append("config.plugins_script is empty but scripts use plugin instructions")

    for pid, places in sorted(plugin_ids.items()):
        if pid not in registered_plugins:
            warnings.append(
                f"plugin id {pid!r} referenced by {places[0]} has no literal register_plugin(...) "
                f"in {plugins_script or '(no plugins_script)'}"
            )

    report.stats.update({
        "scripts": len(script_docs),
        "instructions": instruction_count,
        "locales": len(locales),
        "text_ids": len(referenced_text_ids),
        "images": len(manifest["images"]),
        "audio": len(manifest["audio"]),
        "movies": len(manifest["movies"]),
    })
    return report


def check_fidelity(root: Path, report: AuditReport) -> None:
    """Additional release checks for real ports. Kit CI needs no original files."""
    from . import evidence
    from .port import check_coverage, inventory

    try:
        paths = []
        source = inventory(root, paths=paths)
        if not source["files"]:
            raise ValueError("fidelity requires the original files")
        config = parse_tres_resource(root / "game/title.tres")
        report.errors.extend(check_coverage(root, source["revision"], config))
        if report.errors:
            return
        checks = _resource(root, config.get("checks_path"), ".json")
        summary = evidence.review(root, source["revision"], checks, paths=paths)
        report.stats.update(summary["counts"])
        if summary["source_gaps"]:
            report.errors.append(f"fidelity: source files or units unaccounted for: {summary['source_gap_examples']}")
        if summary["direct_required"]:
            report.errors.append("fidelity: declare and verify distinctive screens/menus in source_index.direct")
        if summary["platforms_pending"]:
            report.errors.append(f"fidelity: native isolated runs pending for {summary['platforms_pending']}")
        if not summary["export_current"]:
            report.errors.append("fidelity: run the reviewed converter with --export for this project revision")
        if summary["examples_pending"]:
            report.errors.append(f"fidelity: missing, stale or incomplete evidence for {summary['examples_pending']}")
    except (OSError, ValueError, subprocess.SubprocessError) as exc:
        report.errors.append(f"fidelity: {exc}")
