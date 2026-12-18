"""Command line interface for the vnkit helper tools.

Examples::

    vnkit check --root .
    vnkit text export-csv --data game/data --out translations.csv
    vnkit text import-csv translations.csv --data game/data
    vnkit inspect-image build/captures/title.png --json
    vnkit compare-images ref.png actual.png --diff-out diff.png
    vnkit extract-xp3 game.xp3 extracted/
    vnkit pack-xp3 extracted/ game.xp3
"""

from __future__ import annotations

import argparse
import json
import sys
from dataclasses import asdict
from pathlib import Path

from . import __version__, check, imagediff
from .texttable import export_csv, import_csv
from .xp3 import XP3Error, extract_xp3, pack_directory


def build_parser() -> argparse.ArgumentParser:
    """Creates the top-level parser and subcommands."""
    parser = argparse.ArgumentParser(prog="vnkit", description="Lightweight helper tools for Godot 4 game ports.")
    parser.add_argument("--version", action="version", version=f"vnkit {__version__}")
    sub = parser.add_subparsers(dest="command", required=True)

    # check
    p = sub.add_parser("check", help="Validate project.godot, JSON data, locale text tables and optional manifest.")
    p.add_argument("--root", default=".", help="Project root (default: current directory).")
    p.add_argument("--default-locale", default="", help="Primary locale used for completeness checks.")
    p.add_argument("--json", action="store_true", help="Emit structured JSON diagnostics.")
    p.set_defaults(func=_cmd_check)

    # text
    p = sub.add_parser("text", help="CSV translation workbench for text/<locale>.json tables.")
    text_sub = p.add_subparsers(dest="text_command", required=True)
    pe = text_sub.add_parser("export-csv", help="Export all locale tables to one CSV.")
    pe.add_argument("--data", required=True, help="Game data folder containing text/.")
    pe.add_argument("--out", required=True, help="CSV file to write.")
    pe.add_argument("--locales", help="Comma-separated locale order (default: all tables, ja first).")
    pe.set_defaults(func=_cmd_text_export)
    pi = text_sub.add_parser("import-csv", help="Import edited CSV cells back into locale tables.")
    pi.add_argument("csv")
    pi.add_argument("--data", required=True, help="Game data folder containing text/.")
    pi.set_defaults(func=_cmd_text_import)

    # inspect-image
    p = sub.add_parser("inspect-image", help="Check PNG screenshot dimensions and reject blank/uniform captures.")
    p.add_argument("image", help="PNG path to inspect.")
    p.add_argument("--allow-uniform", action="store_true", help="Allow single-colour images without failing.")
    p.add_argument("--json", action="store_true", help="Emit structured JSON output.")
    p.set_defaults(func=_cmd_inspect_image)

    # compare-images
    p = sub.add_parser("compare-images", help="Compare two PNG screenshots and report pixel metrics.")
    p.add_argument("reference", help="Reference PNG path.")
    p.add_argument("actual", help="Actual PNG path.")
    p.add_argument("--pixel-tolerance", type=int, default=0, help="Per-channel tolerance (0..255).")
    p.add_argument("--max-mae", type=float, help="Fail with exit 1 if MAE exceeds this value.")
    p.add_argument("--max-diff-ratio", type=float, help="Fail with exit 1 if diff ratio exceeds this value.")
    p.add_argument("--diff-out", help="Optional path to write a visual diff PNG.")
    p.add_argument("--json", action="store_true", help="Emit structured JSON output.")
    p.set_defaults(func=_cmd_compare_images)

    # pack-xp3
    p = sub.add_parser("pack-xp3", help="Pack a directory into a standard unencrypted XP3 archive.")
    p.add_argument("src_dir")
    p.add_argument("out_xp3")
    p.add_argument("--no-compress", action="store_true", help="Store files without zlib compression.")
    p.set_defaults(func=_cmd_pack_xp3)

    # extract-xp3
    p = sub.add_parser("extract-xp3", help="Stream-extract a standard unencrypted XP3 archive.")
    p.add_argument("archive")
    p.add_argument("out_dir")
    p.set_defaults(func=_cmd_extract_xp3)

    return parser


def _cmd_check(args: argparse.Namespace) -> int:
    report = check.check_project(Path(args.root), default_locale=args.default_locale)
    if args.json:
        print(json.dumps({"ok": report.ok, **asdict(report)}, ensure_ascii=False))
        return int(not report.ok)
    for warning in report.warnings:
        print(f"warning: {warning}", file=sys.stderr)
    for error in report.errors:
        print(f"error: {error}", file=sys.stderr)
    stats = report.stats
    summary = (
        f"{stats.get('json_files', 0)} json, {stats.get('locales', 0)} locales, "
        f"{stats.get('text_keys', 0)} text keys, {stats.get('manifest_assets', 0)} manifest assets"
    )
    if report.errors:
        print(f"check failed: {len(report.errors)} error(s), {len(report.warnings)} warning(s) ({summary})")
        return 1
    print(f"check ok: {len(report.warnings)} warning(s) ({summary})")
    return 0


def _cmd_text_export(args: argparse.Namespace) -> int:
    locales = [loc.strip() for loc in args.locales.split(",") if loc.strip()] if args.locales else None
    counts = export_csv(Path(args.data), Path(args.out), locales)
    print(f"exported -> {args.out} (" + ", ".join(f"{k}: {v}" for k, v in counts.items()) + ")")
    return 0


def _cmd_text_import(args: argparse.Namespace) -> int:
    updated = import_csv(Path(args.csv), Path(args.data))
    print("imported: " + ", ".join(f"{k}: {v} cells updated" for k, v in updated.items()))
    return 0


def _cmd_inspect_image(args: argparse.Namespace) -> int:
    info = imagediff.inspect_png(Path(args.image))
    ok = (not info["is_blank"]) or bool(args.allow_uniform)
    payload = {"ok": ok, **info}
    if args.json:
        print(json.dumps(payload, ensure_ascii=False))
    else:
        status = "ok" if ok else "blank"
        print(f"{status}: {info['width']}x{info['height']} uniform={info['uniform']} colors={info['distinct_colors_sampled']}")
    return 0 if ok else 1


def _cmd_compare_images(args: argparse.Namespace) -> int:
    diff_out = Path(args.diff_out) if args.diff_out else None
    metrics = imagediff.compare_png(
        Path(args.reference),
        Path(args.actual),
        pixel_tolerance=args.pixel_tolerance,
        diff_out=diff_out,
    )
    ok = bool(metrics["dimensions_match"])
    if ok and args.max_mae is not None and metrics["mae"] is not None and metrics["mae"] > args.max_mae:
        ok = False
    if ok and args.max_diff_ratio is not None and metrics["diff_ratio"] is not None and metrics["diff_ratio"] > args.max_diff_ratio:
        ok = False
    payload = {"ok": ok, **metrics}
    if args.json:
        print(json.dumps(payload, ensure_ascii=False))
    else:
        if not metrics["dimensions_match"]:
            print(
                f"mismatch: dimensions {metrics['width']}x{metrics['height']} vs "
                f"{metrics['actual_width']}x{metrics['actual_height']}",
                file=sys.stderr,
            )
        else:
            status = "ok" if ok else "fail"
            print(
                f"{status}: {metrics['width']}x{metrics['height']} "
                f"mae={metrics['mae']} rmse={metrics['rmse']} max_diff={metrics['max_diff']} "
                f"diff_ratio={metrics['diff_ratio']} similarity={metrics['similarity']}"
            )
    return 0 if ok else 1


def _cmd_pack_xp3(args: argparse.Namespace) -> int:
    count = pack_directory(args.src_dir, args.out_xp3, compress=not args.no_compress)
    print(f"packed {count} files -> {args.out_xp3}")
    return 0


def _cmd_extract_xp3(args: argparse.Namespace) -> int:
    names = extract_xp3(args.archive, args.out_dir)
    print(f"extracted {len(names)} files -> {args.out_dir}")
    return 0


def main(argv: list[str] | None = None) -> int:
    """Entry point. Returns the process exit code."""
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        return int(args.func(args))
    except (XP3Error, FileNotFoundError, ValueError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":  # pragma: no cover
    raise SystemExit(main())
