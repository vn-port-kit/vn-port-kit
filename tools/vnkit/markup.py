"""Compare VNText tokens while allowing translated readings and word order."""

import re
from collections import Counter


def signature(text: str):
    stack = []
    controls = []
    variables = Counter()
    for match in re.finditer(r"\\[\[\]]|\[([^\]]*)\]", text):
        token = match[1]
        if not token:
            continue
        name, _, value = token.partition("=")
        if token == "name":
            variables["name"] += 1
        elif name == "var":
            if not value:
                raise ValueError("empty variable")
            variables[value] += 1
        elif token in ("b", "i") or name in ("color", "ruby") and "=" in token:
            if "=" in token and not value:
                raise ValueError(f"empty {name}")
            stack.append(name)
            controls.append(name if name == "ruby" else token)
        elif token in ("/b", "/i", "/color", "/ruby"):
            if not stack or stack.pop() != name[1:]:
                raise ValueError(f"unexpected [{token}]")
            controls.append(token)
        elif token in ("br", "wc", "w") or name == "w":
            if token != "w" and name == "w" and not value.isdecimal():
                raise ValueError(f"invalid wait [{token}]")
            controls.append(token)
    if stack:
        raise ValueError(f"unclosed [{stack[-1]}]")
    return controls, variables
