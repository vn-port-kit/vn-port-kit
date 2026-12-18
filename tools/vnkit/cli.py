"""Command line interface for the vnkit contract tooling.

Examples::

    vnkit audit --root . --config res://game/title.tres
    vnkit validate-ir game/data/scripts
    vnkit text export-csv --data game/data --out translations.csv
    vnkit pack-xp3 extracted/ game.xp3
    vnkit extract-xp3 game.xp3 extracted/
"""

from __future__ import annotations

import argparse
import json
from dataclasses import asdict
import sys
from pathlib import Path

from . import __version__, audit, imagediff, ir
from .texttable import export_csv, import_csv
from .xp3 import XP3Error, extract_xp3, pack_directory


def build_parser() -> argparse.ArgumentParser:
    """Creates the top-level parser and subcommands."""
    parser = argparse.ArgumentParser(prog="vnkit", description="VN Port Kit contract tooling.")
    parser.add_argument("--version", action="version", version=f"vnkit {__version__}")
    sub = parser.add_subparsers(dest="command", required=True)

    p = sub.add_parser("port", help="Inspect original input or run a reviewed converter and check the port.")
    p.add_argument("--root", default=".")
    action = p.add_mutually_exclusive_group()
    action.add_argument("--record", help="Record a JSON batch of research files and verification evidence")
    action.add_argument("--converter", help="Explicit project-relative tools/build_<title>.py")
    p.add_argument("--export", action="store_true", help="Export after all checks pass")
    p.add_argument("--preview", action="store_true", help="Development build with declared coverage gaps, no release credit")
    p.add_argument("--case", help="Run only this smoke case in a preview")
    p.add_argument("--idle-timeout", type=int, default=1800, help="Seconds without stage log progress before stopping")
    p.set_defaults(func=_cmd_port)

    # audit
    p = sub.add_parser("audit", help="Cross-check a ported title's config, IR, text, manifest and assets.")
    p.add_argument("--root", default=".", help="Project root (contains addons/ and game/). Default: current directory.")
    p.add_argument("--config", default=audit.DEFAULT_CONFIG, help="VNConfig resource path (res://... or file path).")
    p.add_argument("--json", action="store_true", help="Emit structured diagnostics for agents.")
    p.add_argument("--fidelity", action="store_true", help="Require a current port export and evidence for every source unit")
    p.set_defaults(func=_cmd_audit)

    # pack-xp3
    p = sub.add_parser("pack-xp3", help="Pack a directory into a standard XP3 archive.")
    p.add_argument("src_dir")
    p.add_argument("out_xp3")
    p.add_argument("--no-compress", action="store_true", help="Store files without zlib compression.")
    p.set_defaults(func=_cmd_pack_xp3)

    # extract-xp3
    p = sub.add_parser("extract-xp3", help="Extract a standard XP3 archive.")
    p.add_argument("archive")
    p.add_argument("out_dir")
    p.set_defaults(func=_cmd_extract_xp3)

    # text
    p = sub.add_parser("text", help="Translation workbench for text tables.")
    text_sub = p.add_subparsers(dest="text_command", required=True)
    pe = text_sub.add_parser("export-csv", help="Export all locale tables to one CSV.")
    pe.add_argument("--data", required=True, help="Game data folder containing text/.")
    pe.add_argument("--out", required=True, help="CSV file to write.")
    pe.add_argument("--locales", help="Comma-separated locale order (default: all tables, ja first).")
    pe.set_defaults(func=_cmd_text_export)
    pi = text_sub.add_parser("import-csv", help="Import edited CSV cells back into the locale tables.")
    pi.add_argument("csv")
    pi.add_argument("--data", required=True, help="Game data folder containing text/.")
    pi.set_defaults(func=_cmd_text_import)

    # validate-ir
    p = sub.add_parser("validate-ir", help="Validate .vns script files in isolation.")
    source = p.add_mutually_exclusive_group(required=True)
    source.add_argument("--config", help="Resolve script location and mode from the title resource")
    source.add_argument("path", nargs="?", help="A .vns file or a folder containing .vns files.")
    p.set_defaults(func=_cmd_validate_ir)

    # compare-images
    p = sub.add_parser("compare-images", help="Compare two PNG screenshots and report objective pixel metrics.")
    p.add_argument("reference", help="Reference PNG path (original capture).")
    p.add_argument("actual", help="Actual PNG path (exported port capture).")
    p.add_argument("--pixel-tolerance", type=int, default=0, help="Per-channel tolerance (0..255) before a pixel counts as differing.")
    p.add_argument("--max-mae", type=float, help="Fail with exit 1 if mean absolute error exceeds this value.")
    p.add_argument("--max-diff-ratio", type=float, help="Fail with exit 1 if differing pixel ratio exceeds this value.")
    p.add_argument("--diff-out", help="Optional path to write a visual diff PNG highlighting changed pixels.")
    p.add_argument("--json", action="store_true", help="Emit structured JSON output.")
    p.set_defaults(func=_cmd_compare_images)
    return parser


def _cmd_port(args: argparse.Namespace) -> int:
    from .port import workflow

    result = workflow(Path(args.root), args.converter, args.export, args.record,
                      preview=args.preview, case=args.case, idle_timeout=args.idle_timeout)
    print(json.dumps(result, ensure_ascii=False))
    return int(not result["ok"])


def _cmd_audit(args: argparse.Namespace) -> int:
    report = audit.audit_project(Path(args.root), args.config)
    if args.fidelity and report.ok:
        if args.config != audit.DEFAULT_CONFIG:
            raise ValueError("--fidelity uses the port workflow's game/title.tres")
        audit.check_fidelity(Path(args.root).resolve(), report)
    if args.json:
        print(json.dumps({"ok": report.ok, **asdict(report)}, ensure_ascii=False))
        return int(not report.ok)
    for warning in report.warnings:
        print(f"warning: {warning}", file=sys.stderr)
    for error in report.errors:
        print(f"error: {error}", file=sys.stderr)
    stats = report.stats
    summary = (
        f"{stats.get('scripts', 0)} scripts, {stats.get('instructions', 0)} instructions, "
        f"{stats.get('locales', 0)} locales, {stats.get('text_ids', 0)} referenced text ids, "
        f"{stats.get('images', 0)} images / {stats.get('audio', 0)} audio / {stats.get('movies', 0)} movies"
    )
    if args.fidelity:
        from .evidence import STATUSES

        summary += "".join(f", {key}={stats[key]}" for key in STATUSES if key in stats)
    if report.errors:
        print(f"audit failed: {len(report.errors)} error(s), {len(report.warnings)} warning(s) ({summary})")
        return 1
    print(f"audit ok: {len(report.warnings)} warning(s) ({summary})")
    return 0


def _cmd_pack_xp3(args: argparse.Namespace) -> int:
    count = pack_directory(args.src_dir, args.out_xp3, compress=not args.no_compress)
    print(f"packed {count} files -> {args.out_xp3}")
    return 0


def _cmd_extract_xp3(args: argparse.Namespace) -> int:
    names = extract_xp3(args.archive, args.out_dir)
    print(f"extracted {len(names)} files -> {args.out_dir}")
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


def _cmd_validate_ir(args: argparse.Namespace) -> int:
    if args.config:
        config = audit.parse_tres_resource(Path(args.config))
        mode = config.get("port_mode", "A")
        if mode in ("C", "D"):
            print(f"Mode {mode} uses scene checks instead of IR.")
            return 0
        if mode not in ("A", "B"):
            raise ValueError(f"unknown port_mode: {mode}")
        data = audit._resource(Path.cwd(), config.get("data_root", "res://game/data"))
        if data is None:
            raise ValueError("invalid data_root")
        path = data / "scripts"
    else:
        path = Path(args.path)
    files = sorted(path.glob("*.vns")) if path.is_dir() else [path]
    if not files:
        print(f"error: no .vns files found at {path}", file=sys.stderr)
        return 1
    failed = 0
    for file in files:
        try:
            doc = ir.load_script(file)
            errors = ir.validate_document(doc)
        except Exception as exc:  # noqa: BLE001 - report any read/parse failure
            errors = [str(exc)]
        if errors:
            failed += 1
            print(f"FAIL {file}")
            for error in errors:
                print(f"  - {error}")
        else:
            print(f"ok   {file}")
    return 1 if failed else 0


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
