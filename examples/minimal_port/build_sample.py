"""Minimal deterministic reference converter for Mode A/B ports.

Demonstrates:
- decoding CP932 or UTF-8 source text at the boundary;
- emitting IR v1 scripts with stable source-derived text IDs and `sf.*` flags;
- writing locale text tables where Japanese ruby tags do not block Korean/English
  translations;
- building `manifest.json` and `coverage.json` cleanly and deterministically.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
if str(ROOT / "tools") not in sys.path:
    sys.path.insert(0, str(ROOT / "tools"))

from vnkit import ir, texttable  # noqa: E402

SAMPLE_SOURCE_JA = (
    "*start\n"
    "@chapter title=第1章\n"
    "#mio\n"
    "[ruby text=\"ほし\"]星[/ruby]が降る夜だね、[name]。[l]準備はいい？\n"
    "@choice a=出発する|b=もう一度見る|cond_b=sf.cleared\n"
    "*a\n"
    "@set var=sf.cleared value=true\n"
    "@end\n"
    "*b\n"
    "@end\n"
)


def decode_source(raw: bytes) -> str:
    """Decodes UTF-8 (with optional BOM) first, falling back to CP932."""
    for encoding in ("utf-8-sig", "cp932"):
        try:
            return raw.decode(encoding)
        except UnicodeDecodeError:
            continue
    raise ValueError("cannot decode source as UTF-8 or CP932")


def normalize_inline(text: str) -> str:
    """Normalizes a small KAG-like inline dialect into VNText neutral markup."""
    out = re.sub(r'\[ruby\s+text="([^"]+)"\]', r"[ruby=\1]", text)
    out = out.replace("[l]", "[wc]").replace("[r]", "[br]")
    return out


def compile_script(script_id: str, source_text: str) -> tuple[list[dict], dict[str, str]]:
    instructions: list[dict] = []
    ja_text: dict[str, str] = {}
    speaker = ""
    line_no = 0
    for raw_line in source_text.splitlines():
        line_no += 1
        line = raw_line.strip()
        if not line or line.startswith(";"):
            continue
        if line.startswith("*"):
            instructions.append(ir.instruction("label", name=line[1:]))
        elif line.startswith("#"):
            speaker = line[1:]
        elif line.startswith("@chapter "):
            tid = f"{script_id}_ch_{line_no:04d}"
            ja_text[tid] = line.split("title=", 1)[1]
            instructions.append(ir.instruction("chapter", text=tid))
        elif line.startswith("@choice "):
            parts = dict(item.split("=", 1) for item in line[len("@choice "):].split("|"))
            opts = []
            for key in ("a", "b"):
                if key not in parts:
                    continue
                tid = f"{script_id}_opt_{line_no:04d}_{key}"
                ja_text[tid] = parts[key]
                opt: dict = {"text": tid, "target": key}
                if f"cond_{key}" in parts:
                    opt["cond"] = parts[f"cond_{key}"]
                opts.append(opt)
            instructions.append(ir.instruction("choice", options=opts))
        elif line.startswith("@set "):
            kv = dict(item.split("=", 1) for item in line[len("@set "):].split())
            raw_val = kv["value"]
            val: object = True if raw_val == "true" else False if raw_val == "false" else raw_val
            instructions.append(ir.instruction("set", var=kv["var"], operator="=", value=val))
        elif line == "@end":
            instructions.append(ir.instruction("end"))
        else:
            tid = f"{script_id}_say_{line_no:04d}"
            ja_text[tid] = normalize_inline(line)
            ins = ir.instruction("say", text=tid)
            if speaker:
                ins["speaker"] = speaker
            instructions.append(ins)
            speaker = ""
    return instructions, ja_text


def build_sample(out_root: Path, *, revision: str = "") -> None:
    data_dir = out_root / "game" / "data"
    scripts_dir = data_dir / "scripts"
    text_dir = data_dir / "text"
    scripts_dir.mkdir(parents=True, exist_ok=True)
    text_dir.mkdir(parents=True, exist_ok=True)

    # Clean stale scripts before writing.
    for old in scripts_dir.glob("*.vns"):
        old.unlink()

    instructions, ja_text = compile_script("main", decode_source(SAMPLE_SOURCE_JA.encode("cp932")))
    doc = ir.document("main", instructions, source="sample.ks")
    errors = ir.validate_document(doc)
    if errors:
        raise ValueError("generated invalid IR: " + "; ".join(errors))
    ir.write_script(scripts_dir / "main.vns", "main", instructions, source="sample.ks")

    ja_text["__var.name"] = "はる"
    ko_text = {
        "__var.name": "하루",
        "main_ch_0002": "제1장",
        "main_say_0004": "별이 내리는 밤이야, [name].[wc]준비됐어?",
        "main_opt_0005_a": "출발한다",
        "main_opt_0005_b": "한 번 더 본다",
    }
    texttable.write_table(text_dir / "ja.json", ja_text)
    texttable.write_table(text_dir / "ko.json", ko_text)

    manifest = {"version": 1, "images": {}, "audio": {}, "movies": {}}
    (data_dir / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

    coverage = {
        "revision": revision or os.environ.get("PORT_SOURCE_REVISION", "sample"),
        "mapped": {
            "intro": "text:main_say_0004",
            "clear_flag": "ir:main:5",
        },
        "unsupported": [],
        "unresolved": [],
    }
    (out_root / "game" / "coverage.json").write_text(
        json.dumps(coverage, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )


def main() -> int:
    parser = argparse.ArgumentParser(description="Build the minimal reference port data.")
    parser.add_argument("--out", required=True, help="Output project root directory.")
    args = parser.parse_args()
    build_sample(Path(args.out))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
