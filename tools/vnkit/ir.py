"""Helpers for writing and validating VN Port Kit IR v1 documents (`.vns`).

The instruction set mirrors `addons/vnkit/core/vn_ir.gd`; keep both in sync when
the IR changes. See `docs/IR_SPEC.md` for field-level documentation.
"""

from __future__ import annotations

import json
import re
from pathlib import Path
from typing import Any, Iterable

from .jsonio import loads

IR_VERSION = 1

OPS: tuple[str, ...] = (
    "nop", "label", "jump", "call", "ret", "if", "set", "choice",
    "say", "text_clear", "wait", "chapter", "plugin", "end",
    "bg", "char_show", "char_hide", "char_hide_all", "cg_show", "cg_hide",
    "fx", "transition", "movie",
    "bgm", "bgm_stop", "se",
)

REQUIRED_FIELDS: dict[str, tuple[str, ...]] = {
    "nop": (),
    "label": ("name",),
    "jump": ("target",),
    "call": ("target",),
    "ret": (),
    "if": ("cond", "target"),
    "set": ("var", "operator", "value"),
    "choice": ("options",),
    "say": ("text",),
    "text_clear": (),
    "wait": ("sec",),
    "chapter": ("text",),
    "plugin": ("id",),
    "end": (),
    "bg": ("id",),
    "char_show": ("char", "pose", "pos"),
    "char_hide": ("char",),
    "char_hide_all": (),
    "cg_show": ("id",),
    "cg_hide": (),
    "fx": ("name",),
    "transition": ("kind",),
    "movie": ("id",),
    "bgm": ("id",),
    "bgm_stop": (),
    "se": ("id",),
}

SET_OPERATORS: tuple[str, ...] = ("=", "+=", "-=")

_IDENT_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_.]*$")

# --- Condition language validation (mirrors VNCondition in vn_condition.gd) ----

_TWO_CHAR_OPS = ("||", "&&", "==", "!=", ">=", "<=")
_ONE_CHAR_OPS = ("!", ">", "<", "(", ")")
_COMPARE_OPS = ("==", "!=", ">=", "<=", ">", "<")


def _is_ascii_digit(ch: str) -> bool:
    return "0" <= ch <= "9"


def _is_ident_start(ch: str) -> bool:
    return ("a" <= ch <= "z") or ("A" <= ch <= "Z") or ch == "_"


def _is_ident_part(ch: str) -> bool:
    return _is_ident_start(ch) or _is_ascii_digit(ch) or ch in ".:" or ord(ch) >= 0x80


def _tokenize_condition(expr: str) -> tuple[list[tuple[str, Any]], str]:
    """Tokenizes a condition expression. Returns `(tokens, error)`."""
    tokens: list[tuple[str, Any]] = []
    i = 0
    n = len(expr)
    while i < n:
        ch = expr[i]
        if ch in " \t\n\r":
            i += 1
            continue
        two = expr[i:i + 2]
        if two in _TWO_CHAR_OPS:
            tokens.append(("op", two))
            i += 2
            continue
        if ch in _ONE_CHAR_OPS:
            tokens.append(("op", ch))
            i += 1
            continue
        if _is_ascii_digit(ch) or (ch == "-" and i + 1 < n and _is_ascii_digit(expr[i + 1])):
            start = i
            i += 1
            seen_dot = False
            while i < n and (
                _is_ascii_digit(expr[i])
                or (expr[i] == "." and not seen_dot and i + 1 < n and _is_ascii_digit(expr[i + 1]))
            ):
                if expr[i] == ".":
                    seen_dot = True
                i += 1
            tokens.append(("num", expr[start:i]))
            continue
        if ch in "\"'":
            quote = ch
            i += 1
            closed = False
            while i < n:
                cur = expr[i]
                if cur == "\\" and i + 1 < n:
                    i += 2
                    continue
                if cur == quote:
                    i += 1
                    closed = True
                    break
                i += 1
            if not closed:
                return tokens, "unterminated string literal"
            tokens.append(("str", ""))
            continue
        if _is_ident_start(ch):
            start = i
            i += 1
            while i < n and _is_ident_part(expr[i]):
                i += 1
            tokens.append(("ident", expr[start:i]))
            continue
        return tokens, f"unexpected character '{ch}'"
    return tokens, ""


class _ConditionValidator:
    """Recursive-descent validator for the runtime condition grammar."""

    def __init__(self, tokens: list[tuple[str, Any]]) -> None:
        self.tokens = tokens
        self.pos = 0
        self.error = ""

    def _peek(self) -> tuple[str, Any] | None:
        return self.tokens[self.pos] if self.pos < len(self.tokens) else None

    def _match_op(self, values: tuple[str, ...]) -> str:
        tok = self._peek()
        if tok is not None and tok[0] == "op" and tok[1] in values:
            self.pos += 1
            return str(tok[1])
        return ""

    def _match_keyword(self, word: str) -> bool:
        tok = self._peek()
        if tok is not None and tok[0] == "ident" and str(tok[1]).lower() == word:
            self.pos += 1
            return True
        return False

    def parse_or(self) -> None:
        self.parse_and()
        while not self.error and (self._match_op(("||",)) or self._match_keyword("or")):
            self.parse_and()

    def parse_and(self) -> None:
        self.parse_not()
        while not self.error and (self._match_op(("&&",)) or self._match_keyword("and")):
            self.parse_not()

    def parse_not(self) -> None:
        if self._match_op(("!",)) or self._match_keyword("not"):
            self.parse_not()
        else:
            self.parse_compare()

    def parse_compare(self) -> None:
        self.parse_primary()
        if self.error:
            return
        if self._match_op(_COMPARE_OPS):
            self.parse_primary()

    def parse_primary(self) -> None:
        tok = self._peek()
        if tok is None:
            self.error = "unexpected end of expression"
            return
        kind, value = tok
        if kind == "op" and value == "(":
            self.pos += 1
            self.parse_or()
            if not self._match_op((")",)) and not self.error:
                self.error = "missing closing parenthesis"
        elif kind in ("num", "str"):
            self.pos += 1
        elif kind == "ident":
            self.pos += 1
        else:
            self.error = f"unexpected token '{value}'"


def validate_condition(expr: str) -> str:
    """Validates a condition expression. Returns an error message or `""`."""
    tokens, error = _tokenize_condition(expr)
    if error:
        return error
    if not tokens:
        return "empty condition"
    validator = _ConditionValidator(tokens)
    validator.parse_or()
    if not validator.error and validator.pos < len(validator.tokens):
        validator.error = f"unexpected token '{validator.tokens[validator.pos][1]}'"
    return validator.error


def instruction(op: str, **fields: Any) -> dict[str, Any]:
    """Builds an instruction dictionary with `op` set."""
    return {"op": op, **fields}


def document(script_id: str, instructions: Iterable[dict[str, Any]], source: str = "") -> dict[str, Any]:
    """Wraps instructions in a complete `.vns` document."""
    return {
        "ir_version": IR_VERSION,
        "script_id": script_id,
        "source": source,
        "instructions": list(instructions),
    }


def write_script(path: Path, script_id: str, instructions: Iterable[dict[str, Any]], source: str = "") -> None:
    """Writes a `.vns` document as pretty-printed UTF-8 JSON."""
    path.parent.mkdir(parents=True, exist_ok=True)
    doc = document(script_id, instructions, source)
    path.write_text(json.dumps(doc, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def load_script(path: Path) -> dict[str, Any]:
    """Loads a `.vns` document."""
    return loads(path.read_text(encoding="utf-8"))


def validate_document(doc: Any) -> list[str]:
    """Validates a `.vns` document and returns a list of human-readable errors.

    Mirrors `VNScript.from_dict` / `VNIr.validate_instruction` in GDScript,
    including the condition grammar and field constraints, so adapter output is
    rejected at build time instead of failing at runtime.
    """
    errors: list[str] = []
    if not isinstance(doc, dict):
        return ["script root must be a JSON object"]
    version = doc.get("ir_version")
    if isinstance(version, bool) or not isinstance(version, (int, float)) or float(version) != IR_VERSION:
        errors.append(f"unsupported ir_version: {doc.get('ir_version')!r} (expected {IR_VERSION})")
    instructions = doc.get("instructions")
    if not isinstance(instructions, list):
        return errors + ["'instructions' must be an array"]

    labels: set[str] = set()
    for i, ins in enumerate(instructions):
        if not isinstance(ins, dict):
            errors.append(f"instruction {i}: expected an object")
            continue
        op = ins.get("op")
        if not isinstance(op, str) or op not in REQUIRED_FIELDS:
            errors.append(f"instruction {i}: unknown op {op!r}")
            continue
        for field in REQUIRED_FIELDS[op]:
            if field not in ins:
                errors.append(f"instruction {i} ({op}): missing required field '{field}'")
        if op in ("jump", "call", "if"):
            destinations = ("target", "script") if op == "jump" else ("target",)
            for field in destinations:
                if field in ins and (not isinstance(ins[field], str) or not ins[field].strip()):
                    errors.append(f"instruction {i} ({op}): {field} must be a non-empty string")
        if op == "label":
            name = ins.get("name")
            if not isinstance(name, str) or not name.strip():
                errors.append(f"instruction {i}: label name must not be empty")
            elif name in labels:
                errors.append(f"instruction {i}: duplicate label '{name}'")
            else:
                labels.add(name)
        if op == "set" and ins.get("operator") not in SET_OPERATORS:
            errors.append(f"instruction {i} (set): invalid operator {ins.get('operator')!r}")
        if op == "if":
            cond_error = validate_condition(str(ins.get("cond", "")))
            if cond_error:
                errors.append(f"instruction {i} (if): invalid condition: {cond_error}")
        if op == "choice":
            options = ins.get("options")
            if not isinstance(options, list) or not options:
                errors.append(f"instruction {i} (choice): 'options' must be a non-empty array")
            else:
                for oi, opt in enumerate(options):
                    if not isinstance(opt, dict) or "text" not in opt or "target" not in opt:
                        errors.append(f"instruction {i} (choice): option {oi} needs 'text' and 'target'")
                        continue
                    if not isinstance(opt["target"], str) or not opt["target"].strip():
                        errors.append(f"instruction {i} (choice): option {oi} needs a non-empty target")
                    if opt.get("cond") not in (None, ""):
                        cond_error = validate_condition(str(opt["cond"]))
                        if cond_error:
                            errors.append(f"instruction {i} (choice): option {oi} invalid condition: {cond_error}")
                    if "set" in opt and opt["set"] is not None:
                        if not isinstance(opt["set"], dict):
                            errors.append(f"instruction {i} (choice): option {oi} 'set' must be an object")
                        elif "operator" in opt["set"] and opt["set"]["operator"] not in SET_OPERATORS:
                            errors.append(f"instruction {i} (choice): option {oi} invalid set operator")
        if op == "wait":
            sec = ins.get("sec")
            if not isinstance(sec, (int, float)) or isinstance(sec, bool) or sec < 0:
                errors.append(f"instruction {i} (wait): 'sec' must be a non-negative number")
        if op == "bgm":
            if "fade" in ins:
                fade = ins["fade"]
                if not isinstance(fade, (int, float)) or isinstance(fade, bool) or fade < 0:
                    errors.append(f"instruction {i} (bgm): 'fade' must not be negative")
        if op == "char_show":
            pos = ins.get("pos")
            if not isinstance(pos, (str, int, float)) or isinstance(pos, bool):
                errors.append(f"instruction {i} (char_show): 'pos' must be a name or a number")

    # Target checks (labels are collected in the first pass above, so do a second pass).
    for i, ins in enumerate(instructions):
        if not isinstance(ins, dict):
            continue
        op = ins.get("op")
        if op in ("jump", "call", "if"):
            if op == "jump" and ins.get("script") and ins.get("script") != doc.get("script_id"):
                continue
            target = ins.get("target")
            if isinstance(target, str) and target and target not in labels:
                errors.append(f"instruction {i} ({op}): unknown label '{target}'")
        if op == "choice" and isinstance(ins.get("options"), list):
            for oi, opt in enumerate(ins["options"]):
                if isinstance(opt, dict):
                    target = opt.get("target")
                    if isinstance(target, str) and target and target not in labels:
                        errors.append(f"instruction {i} (choice): option {oi} targets unknown label '{target}'")
    return errors
