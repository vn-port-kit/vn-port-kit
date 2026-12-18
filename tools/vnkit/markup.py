"""Inspect VNText neutral markup for syntax, variables and pacing tags."""

from __future__ import annotations

import re
from collections import Counter
from dataclasses import dataclass


@dataclass(frozen=True)
class MarkupInfo:
    """Validated markup summary for one text entry."""

    variables: Counter[str]
    pauses: Counter[str]


def inspect(text: str) -> MarkupInfo:
    """Validates neutral markup in `text` and returns variable and pause counts."""
    stack: list[str] = []
    variables: Counter[str] = Counter()
    pauses: Counter[str] = Counter()
    for match in re.finditer(r"\\[\[\]]|\[([^\[\]]*)\]", text):
        token = match[1]
        if not token:
            continue
        name, has_eq, value = token.partition("=")
        if token == "name":
            variables["name"] += 1
        elif name == "var" and has_eq:
            if not value:
                raise ValueError("empty variable")
            variables[value] += 1
        elif token in ("b", "i") or (name in ("color", "ruby") and has_eq):
            if has_eq and not value:
                raise ValueError(f"empty {name}")
            stack.append(name)
        elif name == "size" and has_eq:
            if not value.isdecimal() or int(value) <= 0:
                raise ValueError(f"invalid size [{token}]")
            stack.append("size")
        elif token in ("/b", "/i", "/color", "/ruby", "/size"):
            if not stack or stack.pop() != name[1:]:
                raise ValueError(f"unexpected [{token}]")
        elif token in ("wc", "w") or (name == "w" and has_eq):
            if token != "w" and name == "w" and not value.isdecimal():
                raise ValueError(f"invalid wait [{token}]")
            pauses["wc" if token == "wc" else "w"] += 1
    if stack:
        raise ValueError(f"unclosed [{stack[-1]}]")
    return MarkupInfo(variables=variables, pauses=pauses)


def signature(text: str) -> tuple[Counter[str], Counter[str]]:
    """Returns `(variables, pauses)` after syntax validation."""
    info = inspect(text)
    return info.variables, info.pauses


def rendered_text(text: str) -> str:
    """Extracts characters rendered on screen (including ruby readings, excluding markup syntax)."""
    parts: list[str] = []
    pos = 0
    for match in re.finditer(r"\\[\[\]]|\[([^\[\]]*)\]", text):
        if match.start() > pos:
            parts.append(text[pos:match.start()])
        raw = match.group(0)
        token = match.group(1)
        if token is None:
            # Escaped bracket (`\[` or `\]`) renders literally.
            parts.append(raw[1:])
        else:
            name, has_eq, value = token.partition("=")
            if token == "br":
                parts.append("\n")
            elif token == "lb":
                parts.append("[")
            elif token == "rb":
                parts.append("]")
            elif token == "bs":
                parts.append("\\")
            elif name == "ruby" and has_eq and value:
                # Ruby reading is also rendered visually and must be covered by fonts.
                parts.append(value)
            elif (
                token in ("name", "b", "/b", "i", "/i", "/color", "/ruby", "/size", "wc", "w")
                or (name in ("var", "color", "size", "w") and has_eq)
            ):
                pass
            else:
                parts.append(raw)
        pos = match.end()
    if pos < len(text):
        parts.append(text[pos:])
    return "".join(parts)
