"""Command line interface for the `vnkit` adapter tooling.

Examples::

    vnkit build-kirikiri tools/demo_source --out game/data --translations tools/demo_source/translations.csv
    vnkit build-kirikiri --xp3 demo.xp3 --out game/data
    vnkit pack-xp3 tools/demo_source demo.xp3
    vnkit extract-xp3 demo.xp3 extracted/
    vnkit text export-csv --data game/data --out translations.csv
    vnkit text import-csv translations.csv --data game/data
    vnkit validate-ir game/data/scripts
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

from . import __version__, ir
from .adapters import kirikiri
from .texttable import export_csv, import_csv
from .xp3 import XP3Error, extract_xp3, pack_directory


def build_parser() -> argparse.ArgumentParser:
    """Creates the top-level argument parser with all subcommands."""
    parser = argparse.ArgumentParser(prog="vnkit", description="Adapter tooling for VN Port Kit.")
    parser.add_argument("--version", action="version", version=f"vnkit {__version__}")
    sub = parser.add_subparsers(dest="command", required=True)

    # build-kirikiri
    p = sub.add_parser("build-kirikiri", help="Compile KiriKiri/KAG sources into IR, text tables and a manifest.")
    p.add_argument("src", nargs="?", help="Source folder containing scenario/ and assets/.")
    p.add_argument("--xp3", help="Read the source tree from an XP3 archive instead of a folder.")
    p.add_argument("--out", required=True, help="Game data folder (receives scripts/, text/, manifest.json).")
    p.add_argument("--translations", help="Translation CSV (id,ja,ko,en,...) merged into the text tables.")
    p.add_argument("--res-prefix", default="res://game/assets", help="res:// prefix used for manifest asset paths.")
    p.set_defaults(func=_cmd_build_kirikiri)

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
    p = sub.add_parser("validate-ir", help="Validate .vns script files.")
    p.add_argument("path", help="A .vns file or a folder containing .vns files.")
    p.set_defaults(func=_cmd_validate_ir)
    return parser


def _cmd_build_kirikiri(args: argparse.Namespace) -> int:
    if not args.src and not args.xp3:
        print("error: provide a source folder or --xp3", file=sys.stderr)
        return 2
    report = kirikiri.build(
        args.src, args.out, translations=args.translations, res_prefix=args.res_prefix, xp3=args.xp3,
    )
    print(f"scripts: {', '.join(report.scripts)}")
    print(f"text ids: {report.text_count}")
    print("assets: " + ", ".join(f"{k}={v}" for k, v in report.assets.items()))
    if report.translations:
        print("translations: " + ", ".join(f"{k}={v}" for k, v in report.translations.items()))
    for warning in report.warnings:
        print(f"warning: {warning}", file=sys.stderr)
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


def main(argv: list[str] | None = None) -> int:
    """Entry point. Returns the process exit code."""
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        return int(args.func(args))
    except (kirikiri.KAGCompileError, XP3Error, FileNotFoundError, ValueError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":  # pragma: no cover
    raise SystemExit(main())
