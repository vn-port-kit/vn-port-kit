"""KiriKiri / KAG3-subset adapter.

Compiles a KiriKiri-style project (loose files or an `.xp3` archive) into VN Port
Kit artefacts:

- `scripts/<id>.vns` — normalised IR v1 scripts (one per `scenario/*.ks`)
- `text/ja.json` — source text table (`text_id -> neutral markup`)
- `manifest.json` — logical asset keys (`bg/...`, `char/<id>/<pose>`, `cg/...`,
  `bgm/...`, `se/...`, `voice/...`, `movie/...`, `ui/...`) mapped to `res://` paths

Supported KAG subset (see `docs/ADAPTERS.md` for the full reference):

- `;` / `//` comments, `*label`, `#speaker` (persists until changed, `#` alone
  returns to narration), `@command key="value" ...`, plain text lines
- inline tags: `[voice storage="..."]`, `[ruby text="reading"]base[/ruby]`,
  `[l]`, `[r]`, `[p]`, `[w]` / `[w time="ms"]`, `[b]`, `[i]`, `[color=...]`,
  `[em]`, `[name]`, `[br]`, `[lb]`, `[rb]`
- choice links: lines made only of `[link target="*label"]text[/link]`
- commands: `@bg`, `@bgm` / `@playbgm`, `@stopbgm`, `@se`, `@show`, `@hide`,
  `@hideall`, `@cg`, `@cg_hide`, `@fx`, `@transition`, `@movie`, `@wait`,
  `@jump`, `@call`, `@return`, `@set`, `@if` / `@elsif` / `@else` / `@endif`,
  `@plugin`, `@chapter`, `@define`, `@textid`, `@textclear`, `@end`, `@nop`

Expressions in `@if exp="..."` / `[link cond="..."]` are converted by stripping
the `f.` / `sf.` prefixes and evaluated by the runtime's small condition language
(`== != >= <= > < && || ! and or not`, parentheses, numbers, strings, flags).
"""

from __future__ import annotations

import re
import tempfile
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

from .. import ir
from ..texttable import import_csv, write_table
from ..xp3 import extract_xp3

# --- Public API ------------------------------------------------------------------


@dataclass
class BuildReport:
    """Summary returned by :func:`build`."""

    scripts: list[str] = field(default_factory=list)
    text_count: int = 0
    assets: dict[str, int] = field(default_factory=dict)
    warnings: list[str] = field(default_factory=list)
    translations: dict[str, int] = field(default_factory=dict)


class KAGCompileError(Exception):
    """Raised when a scenario line cannot be compiled."""


def build(
    src_dir: str | Path | None,
    out_dir: str | Path,
    translations: str | Path | None = None,
    res_prefix: str = "res://game/assets",
    xp3: str | Path | None = None,
) -> BuildReport:
    """Compiles a KiriKiri source tree into VN Port Kit data files.

    :param src_dir: folder containing `scenario/*.ks` and `assets/`.
    :param out_dir: game data folder that receives `scripts/`, `text/ja.json`,
        `manifest.json`.
    :param translations: optional CSV (`id,ja,ko,en,...`) merged into the text
        tables after the source text table is written.
    :param res_prefix: `res://` prefix used for asset paths in the manifest.
    :param xp3: when given, the archive is extracted to a temporary folder and
        used as the source tree instead of ``src_dir``.
    """
    out_dir = Path(out_dir)
    if xp3 is not None:
        with tempfile.TemporaryDirectory(prefix="vnkit_xp3_") as tmp:
            extract_xp3(xp3, tmp)
            return _build_from_dir(Path(tmp), out_dir, translations, res_prefix)
    if src_dir is None:
        raise ValueError("either src_dir or xp3 must be provided")
    return _build_from_dir(Path(src_dir), out_dir, translations, res_prefix)


def compile_scenario(text: str, script_id: str, source: str = "") -> tuple[list[dict[str, Any]], dict[str, str], list[str]]:
    """Compiles one `.ks` scenario into `(instructions, text_table, warnings)`."""
    compiler = _ScenarioCompiler(script_id, source)
    compiler.feed(text)
    return compiler.instructions, compiler.text_table, compiler.warnings


def scan_manifest(assets_dir: str | Path, res_prefix: str = "res://game/assets") -> tuple[dict[str, Any], list[str]]:
    """Builds a manifest dictionary from an asset tree. Returns `(manifest, warnings)`."""
    assets_dir = Path(assets_dir)
    manifest: dict[str, Any] = {"version": 1, "images": {}, "audio": {}, "movies": {}}
    warnings: list[str] = []
    prefix = res_prefix.rstrip("/")
    if not assets_dir.is_dir():
        warnings.append(f"assets directory not found: {assets_dir}")
        return manifest, warnings
    for path in sorted(assets_dir.rglob("*")):
        if not path.is_file() or path.name.startswith("."):
            continue
        # Ignore Godot sidecar files that may live next to the source assets.
        if path.suffix.lower() in (".import", ".uid", ".tmp"):
            continue
        rel = path.relative_to(assets_dir).as_posix()
        parts = rel.split("/")
        stem = path.stem
        target = f"{prefix}/{rel}"
        if parts[0] == "bg" and len(parts) == 2:
            manifest["images"][f"bg/{stem}"] = target
        elif parts[0] == "chars" and len(parts) == 3:
            manifest["images"][f"char/{parts[1]}/{stem}"] = target
        elif parts[0] == "cg" and len(parts) == 2:
            manifest["images"][f"cg/{stem}"] = target
        elif parts[0] == "ui" and len(parts) == 2:
            manifest["images"][f"ui/{stem}"] = target
        elif parts[:2] == ["audio", "bgm"] and len(parts) == 3:
            manifest["audio"][f"bgm/{stem}"] = target
        elif parts[:2] == ["audio", "se"] and len(parts) == 3:
            manifest["audio"][f"se/{stem}"] = target
        elif parts[:2] == ["audio", "voice"] and len(parts) == 3:
            manifest["audio"][f"voice/{stem}"] = target
        elif parts[0] == "movies" and len(parts) == 2:
            manifest["movies"][f"movie/{stem}"] = target
        elif parts[0] in ("fonts", "ui", "bg", "cg", "chars", "audio", "movies"):
            warnings.append(f"asset path not mapped to a logical key: {rel}")
        # Other top-level files (README etc.) are ignored silently.
    return manifest, warnings


# --- Implementation --------------------------------------------------------------


def _build_from_dir(src_dir: Path, out_dir: Path, translations: str | Path | None, res_prefix: str) -> BuildReport:
    report = BuildReport()
    scenario_dir = src_dir / "scenario"
    if not scenario_dir.is_dir():
        raise FileNotFoundError(f"scenario directory not found: {scenario_dir}")

    scripts_dir = out_dir / "scripts"
    scripts_dir.mkdir(parents=True, exist_ok=True)
    for stale in scripts_dir.glob("*.vns"):
        stale.unlink()

    text_table: dict[str, str] = {}
    counter = _TextIdAllocator()

    # Compile `main.ks` first so text ids follow the main story order.
    ordered_scripts = sorted(scenario_dir.glob("*.ks"), key=lambda p: (p.stem != "main", p.stem))
    for ks_path in ordered_scripts:
        script_id = ks_path.stem
        compiler = _ScenarioCompiler(script_id, source=ks_path.name, allocator=counter, shared_text=text_table)
        compiler.feed(_read_scenario_text(ks_path))
        doc = ir.document(script_id, compiler.instructions, source=ks_path.name)
        errors = ir.validate_document(doc)
        if errors:
            raise KAGCompileError(f"{ks_path.name}: " + "; ".join(errors))
        ir.write_script(scripts_dir / f"{script_id}.vns", script_id, compiler.instructions, source=ks_path.name)
        report.scripts.append(script_id)
        report.warnings.extend(compiler.warnings)

    if not report.scripts:
        raise KAGCompileError(f"no .ks scenarios found in {scenario_dir}")

    write_table(out_dir / "text" / "ja.json", text_table)
    report.text_count = len(text_table)

    manifest, manifest_warnings = scan_manifest(src_dir / "assets", res_prefix)
    report.warnings.extend(manifest_warnings)
    (out_dir / "manifest.json").write_text(
        __import__("json").dumps(manifest, ensure_ascii=False, indent=2, sort_keys=False) + "\n",
        encoding="utf-8",
    )
    report.assets = {section: len(manifest[section]) for section in ("images", "audio", "movies")}

    if translations is not None:
        report.translations = import_csv(Path(translations), out_dir)
        # Translation ids that no scenario produces (and that are not UI strings)
        # are usually typos or leftovers from an older scenario revision.
        known = set(text_table.keys())
        for loc_table_path in sorted((out_dir / "text").glob("*.json")):
            if loc_table_path.stem == "ja":
                continue
            import json as _json

            table = _json.loads(loc_table_path.read_text(encoding="utf-8"))
            for key in sorted(table):
                if key not in known and not key.startswith("__"):
                    report.warnings.append(f"text id '{key}' in {loc_table_path.name} is not produced by any scenario")
    return report


class _TextIdAllocator:
    """Allocates sequential `t_0001` ids shared across all scripts of a title.

    Fixed ids (`preferred`, from `@textid`) are returned as-is and do not consume
    a sequential id, so pinning one line never shifts the ids of later lines.
    """

    def __init__(self) -> None:
        self.count = 0

    def next(self, preferred: str | None = None) -> str:
        if preferred:
            return preferred
        self.count += 1
        return f"t_{self.count:04d}"


# --- Attribute / expression helpers ------------------------------------------------


_ATTR_RE = re.compile(r'([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(?:"((?:[^"\\]|\\.)*)"|([^\s]+))')


def _parse_attrs(text: str) -> dict[str, str]:
    """Parses `key="value"` / `key=value` pairs from a KAG command or tag."""
    attrs: dict[str, str] = {}
    for match in _ATTR_RE.finditer(text):
        key = match.group(1)
        if match.group(2) is not None:
            value = re.sub(r"\\(.)", r"\1", match.group(2))
        else:
            value = match.group(3)
        attrs[key] = value
    return attrs


_INT_RE = re.compile(r"^[+-]?\d+$")
_FLOAT_RE = re.compile(r"^[+-]?(?:\d+\.\d*|\.\d+|\d+)(?:[eE][+-]?\d+)?$")


def _parse_scalar(value: str) -> Any:
    """Converts `"1"`, `"0.5"`, `"true"` into int/float/bool; other strings stay."""
    lowered = value.strip().lower()
    if lowered == "true":
        return True
    if lowered == "false":
        return False
    if _INT_RE.match(value.strip()):
        return int(value.strip())
    if _FLOAT_RE.match(value.strip()):
        return float(value.strip())
    return value


def _to_bool(value: str | None, default: bool = False) -> bool:
    if value is None:
        return default
    return value.strip().lower() in ("true", "1", "yes", "on")


def _to_dur(value: str | None, default_ms: float = 0.0) -> float:
    if value is None or value.strip() == "":
        return round(default_ms / 1000.0, 4)
    return round(float(value) / 1000.0, 4)


def _to_sec(value: str | None, default_ms: float = 0.0) -> float:
    return _to_dur(value, default_ms)


def _to_float(value: str | None, default: float) -> float:
    if value is None or value.strip() == "":
        return default
    return float(value)


def _norm_vol(value: str | None, default: float = 1.0) -> float:
    """Normalises a KAG volume to 0.0–1.0.

    KiriKiri scenarios commonly use 0–100 percentages (`vol="50"`), while the IR
    and audio director use linear 0–1 gains. Values greater than 1 are treated as
    percentages; the result is clamped to 0–1.
    """
    if value is None or value.strip() == "":
        return default
    volume = float(value)
    if volume > 1.0:
        volume /= 100.0
    return max(0.0, min(1.0, volume))


def _read_scenario_text(path: Path) -> str:
    """Reads a `.ks` scenario as UTF-8 (optional BOM), falling back to CP932.

    Real KiriKiri scenarios are frequently Shift-JIS encoded; decoding happens
    here, at the adapter boundary, so the rest of the pipeline is Unicode-only.
    """
    raw = path.read_bytes()
    for encoding in ("utf-8-sig", "cp932"):
        try:
            return raw.decode(encoding)
        except UnicodeDecodeError:
            continue
    raise KAGCompileError(f"{path.name}: cannot decode scenario as UTF-8 or CP932")


def _convert_expr(exp: str) -> str:
    """Converts a KAG/TJS-style condition into the runtime's condition language."""
    return re.sub(r"\b(?:f|sf|tf)\.", "", exp.strip())


# --- Text / markup helpers ----------------------------------------------------------


_VOICE_TAG_RE = re.compile(r"\[voice\s+([^\]]*)\]")
_RUBY_TEXT_RE = re.compile(r"\[ruby\s+text\s*=\s*(?P<q>[\"'])(?P<r>.*?)(?P=q)\]")
_RUBY_PLAIN_RE = re.compile(r"\[ruby\s+([^\]]*)\]")
_WAIT_TAG_RE = re.compile(r"\[w\s+time\s*=\s*\"?(\d+)\"?\]")


def _extract_voice(text: str) -> tuple[str, str]:
    """Removes `[voice storage="..."]` tags and returns `(text, voice_id)`."""
    voice_id = ""
    for match in _VOICE_TAG_RE.finditer(text):
        attrs = _parse_attrs(match.group(1))
        if "storage" in attrs:
            voice_id = attrs["storage"]
    return _VOICE_TAG_RE.sub("", text), voice_id


def _normalize_markup(text: str) -> str:
    """Converts KAG inline tags into the neutral VN Port Kit markup."""
    out = _RUBY_TEXT_RE.sub(lambda m: f"[ruby={m.group('r')}]", text)
    out = _RUBY_PLAIN_RE.sub(lambda m: f"[ruby={m.group(1).strip()}]", out)
    out = _WAIT_TAG_RE.sub(lambda m: f"[w={m.group(1)}]", out)
    out = out.replace("[p]", "[br][wc]")
    out = out.replace("[l]", "[br]")
    out = out.replace("[r]", "[br]")
    out = out.replace("[w]", "[w=300]")
    out = out.replace("[em]", "[b]").replace("[/em]", "[/b]")
    return out


_LINK_RE = re.compile(r"\[link(?:\s+([^\]]*))?\](.*?)\[/link\]")


def _parse_link_line(line: str) -> list[dict[str, Any]] | None:
    """Returns link descriptors when [line] consists only of `[link]` tags."""
    matches = list(_LINK_RE.finditer(line))
    if not matches:
        return None
    # Everything outside the links must be whitespace.
    remainder = _LINK_RE.sub("", line).strip()
    if remainder != "":
        return None
    links: list[dict[str, Any]] = []
    for match in matches:
        attrs = _parse_attrs(match.group(1) or "")
        if "target" not in attrs:
            raise KAGCompileError(f"[link] without target: {line}")
        links.append({"attrs": attrs, "text": match.group(2)})
    return links


# --- Scenario compiler ---------------------------------------------------------------


class _ScenarioCompiler:
    """Stateful line-by-line compiler for one `.ks` file."""

    def __init__(
        self,
        script_id: str,
        source: str = "",
        allocator: _TextIdAllocator | None = None,
        shared_text: dict[str, str] | None = None,
    ) -> None:
        self.script_id = script_id
        self.source = source
        self.allocator = allocator or _TextIdAllocator()
        self.text_table: dict[str, str] = shared_text if shared_text is not None else {}
        self.instructions: list[dict[str, Any]] = []
        self.warnings: list[str] = []
        self._labels: set[str] = set()
        self._speaker = ""
        self._pending_links: list[dict[str, Any]] = []
        self._pending_text_id: str | None = None
        self._if_stack: list[dict[str, Any]] = []
        self._anon = 0
        self._line_no = 0

    # -- utilities --

    def _error(self, message: str) -> KAGCompileError:
        return KAGCompileError(f"{self.source or self.script_id}:{self._line_no}: {message}")

    def _emit(self, op: str, **fields: Any) -> int:
        self.instructions.append(ir.instruction(op, **fields))
        return len(self.instructions) - 1

    def _anon_label(self, hint: str) -> str:
        self._anon += 1
        return f"__{hint}_{self._anon}"

    def _add_text(self, markup: str, preferred: str | None = None) -> str:
        text_id = self.allocator.next(preferred or self._pending_text_id)
        self._pending_text_id = None
        if text_id in self.text_table:
            raise self._error(f"duplicate text id '{text_id}'")
        self.text_table[text_id] = markup
        return text_id

    def _flush_links(self) -> None:
        if not self._pending_links:
            return
        self._emit("choice", options=self._pending_links)
        self._pending_links = []

    # -- main loop --

    def feed(self, text: str) -> None:
        for self._line_no, raw in enumerate(text.splitlines(), start=1):
            stripped = raw.strip()
            if stripped == "" or stripped.startswith(";") or stripped.startswith("//"):
                continue
            if stripped.startswith("*"):
                self._flush_links()
                label = stripped[1:].strip()
                if label in self._labels:
                    raise self._error(f"duplicate label '{label}'")
                self._labels.add(label)
                self._emit("label", name=label)
            elif stripped.startswith("#"):
                self._flush_links()
                self._speaker = stripped[1:].strip()
            elif stripped.startswith("@"):
                self._flush_links()
                self._command(stripped[1:])
            else:
                links = _parse_link_line(stripped)
                if links is not None:
                    self._link_line(links)
                else:
                    self._flush_links()
                    self._text_line(stripped)
        self._flush_links()
        if self._if_stack:
            self._line_no = len(text.splitlines())
            raise self._error("unclosed @if (missing @endif)")

    def _link_line(self, links: list[dict[str, Any]]) -> None:
        for link in links:
            attrs: dict[str, str] = link["attrs"]
            target = attrs["target"].lstrip("*")
            markup = _normalize_markup(link["text"].strip())
            text_id = self._add_text(markup)
            option: dict[str, Any] = {"text": text_id, "target": target}
            if "cond" in attrs and attrs["cond"].strip():
                option["cond"] = _convert_expr(attrs["cond"])
            self._pending_links.append(option)

    def _text_line(self, line: str) -> None:
        without_voice, voice_id = _extract_voice(line)
        markup = _normalize_markup(without_voice.strip())
        text_id = self._add_text(markup)
        fields: dict[str, Any] = {"speaker": self._speaker, "text": text_id}
        if voice_id:
            fields["voice"] = voice_id
        self._emit("say", **fields)

    # -- commands --

    def _command(self, line: str) -> None:
        parts = line.split(None, 1)
        name = parts[0].lower()
        attrs = _parse_attrs(parts[1]) if len(parts) > 1 else {}
        handler = getattr(self, f"_cmd_{name}", None)
        if handler is None:
            raise self._error(f"unknown command '@{name}'")
        handler(attrs)

    def _cmd_bg(self, a: dict[str, str]) -> None:
        self._require(a, "storage", "@bg")
        self._emit("bg", id=a["storage"], trans=a.get("trans", "fade"), dur=_to_dur(a.get("time"), 350.0))

    def _cmd_bgm(self, a: dict[str, str]) -> None:
        self._require(a, "storage", "@bgm")
        fade = a.get("fadein", a.get("fade"))
        self._emit(
            "bgm",
            id=a["storage"],
            loop=_to_bool(a.get("loop"), True),
            fade=_to_float(fade, 500.0) / 1000.0,
            vol=_norm_vol(a.get("vol"), 1.0),
        )

    _cmd_playbgm = _cmd_bgm

    def _cmd_stopbgm(self, a: dict[str, str]) -> None:
        fade = a.get("fadeout", a.get("fade"))
        self._emit("bgm_stop", fade=_to_float(fade, 500.0) / 1000.0)

    _cmd_bgm_stop = _cmd_stopbgm

    def _cmd_se(self, a: dict[str, str]) -> None:
        self._require(a, "storage", "@se")
        self._emit("se", id=a["storage"], vol=_norm_vol(a.get("vol"), 1.0))

    def _cmd_show(self, a: dict[str, str]) -> None:
        self._require(a, "char", "@show")
        pos: Any = a.get("pos", "center")
        if isinstance(pos, str) and _FLOAT_RE.match(pos):
            pos = float(pos)
        self._emit(
            "char_show",
            char=a["char"],
            pose=a.get("pose", "normal"),
            pos=pos,
            layer=int(a.get("layer", "0")),
            flip=_to_bool(a.get("flip"), False),
            trans=a.get("trans", "fade"),
            dur=_to_dur(a.get("time"), 200.0),
        )

    def _cmd_hide(self, a: dict[str, str]) -> None:
        self._require(a, "char", "@hide")
        self._emit("char_hide", char=a["char"], trans=a.get("trans", "fade"), dur=_to_dur(a.get("time"), 200.0))

    def _cmd_hideall(self, _a: dict[str, str]) -> None:
        self._emit("char_hide_all")

    def _cmd_cg(self, a: dict[str, str]) -> None:
        self._require(a, "storage", "@cg")
        self._emit("cg_show", id=a["storage"], trans=a.get("trans", "fade"), dur=_to_dur(a.get("time"), 400.0))

    def _cmd_cg_hide(self, a: dict[str, str]) -> None:
        self._emit("cg_hide", trans=a.get("trans", "fade"), dur=_to_dur(a.get("time"), 300.0))

    def _cmd_fx(self, a: dict[str, str]) -> None:
        self._require(a, "name", "@fx")
        params = {k: _parse_scalar(v) for k, v in a.items() if k != "name"}
        self._emit("fx", name=a["name"], params=params)

    def _cmd_transition(self, a: dict[str, str]) -> None:
        self._require(a, "kind", "@transition")
        self._emit("transition", kind=a["kind"], dur=_to_dur(a.get("time"), 300.0))

    def _cmd_movie(self, a: dict[str, str]) -> None:
        self._require(a, "storage", "@movie")
        self._emit("movie", id=a["storage"], loop=_to_bool(a.get("loop"), False), skippable=_to_bool(a.get("skippable"), True))

    def _cmd_wait(self, a: dict[str, str]) -> None:
        self._emit("wait", sec=_to_sec(a.get("time"), 0.0))

    def _cmd_jump(self, a: dict[str, str]) -> None:
        self._require(a, "target", "@jump")
        fields: dict[str, Any] = {"target": a["target"].lstrip("*")}
        if "storage" in a:
            fields["script"] = a["storage"].removesuffix(".ks")
        self._emit("jump", **fields)

    def _cmd_call(self, a: dict[str, str]) -> None:
        self._require(a, "target", "@call")
        self._emit("call", target=a["target"].lstrip("*"))

    def _cmd_return(self, _a: dict[str, str]) -> None:
        self._emit("ret")

    def _cmd_set(self, a: dict[str, str]) -> None:
        self._require(a, "var", "@set")
        operator = a.get("operator", a.get("op", "="))
        if operator not in ir.SET_OPERATORS:
            raise self._error(f"@set: unsupported operator '{operator}'")
        if "value" not in a:
            raise self._error("@set: missing value")
        self._emit("set", var=a["var"], operator=operator, value=_parse_scalar(a["value"]))

    def _cmd_if(self, a: dict[str, str]) -> None:
        self._require(a, "exp", "@if")
        else_label = self._anon_label("else")
        end_label = self._anon_label("endif")
        self._emit("if", cond=f"!({_convert_expr(a['exp'])})", target=else_label)
        self._if_stack.append({"end": end_label, "next": else_label, "jumps": [], "has_else": False})

    def _cmd_elsif(self, a: dict[str, str]) -> None:
        if not self._if_stack or self._if_stack[-1]["has_else"]:
            raise self._error("@elsif without matching @if")
        self._require(a, "exp", "@elsif")
        frame = self._if_stack[-1]
        self._emit("jump", target=frame["end"])
        self._emit("label", name=frame["next"])
        new_next = self._anon_label("elsif")
        self._emit("if", cond=f"!({_convert_expr(a['exp'])})", target=new_next)
        frame["next"] = new_next

    def _cmd_else(self, a: dict[str, str]) -> None:
        if not self._if_stack or self._if_stack[-1]["has_else"]:
            raise self._error("@else without matching @if")
        frame = self._if_stack[-1]
        self._emit("jump", target=frame["end"])
        self._emit("label", name=frame["next"])
        frame["has_else"] = True

    def _cmd_endif(self, _a: dict[str, str]) -> None:
        if not self._if_stack:
            raise self._error("@endif without matching @if")
        frame = self._if_stack.pop()
        if not frame["has_else"]:
            self._emit("label", name=frame["next"])
        self._emit("label", name=frame["end"])

    def _cmd_plugin(self, a: dict[str, str]) -> None:
        self._require(a, "id", "@plugin")
        fields: dict[str, Any] = {"id": a["id"]}
        if "var" in a:
            fields["var"] = a["var"]
        args = {k: _parse_scalar(v) for k, v in a.items() if k not in ("id", "var")}
        if args:
            fields["args"] = args
        self._emit("plugin", **fields)

    def _cmd_chapter(self, a: dict[str, str]) -> None:
        self._require(a, "text", "@chapter")
        self._emit("chapter", text=a["text"])

    def _cmd_define(self, a: dict[str, str]) -> None:
        self._require(a, "id", "@define")
        self._require(a, "text", "@define")
        text_id = a["id"]
        if text_id in self.text_table:
            raise self._error(f"duplicate text id '{text_id}'")
        self.text_table[text_id] = _normalize_markup(a["text"])

    def _cmd_textid(self, a: dict[str, str]) -> None:
        self._require(a, "id", "@textid")
        self._pending_text_id = a["id"]

    def _cmd_textclear(self, _a: dict[str, str]) -> None:
        self._emit("text_clear")

    _cmd_cleartext = _cmd_textclear

    def _cmd_end(self, _a: dict[str, str]) -> None:
        self._emit("end")

    def _cmd_nop(self, _a: dict[str, str]) -> None:
        self._emit("nop")

    def _require(self, attrs: dict[str, str], key: str, command: str) -> None:
        if key not in attrs or attrs[key] == "":
            raise self._error(f"{command}: missing required attribute '{key}'")
