"""Command line interface for the vnkit helper tools.

Examples::

    vnkit check --root . [--check-fonts]
    vnkit text export-csv --data game/data --out translations.csv [--meta game/data/text_meta.json]
    vnkit text import-csv translations.csv --data game/data [--strict]
    vnkit ui check --ui game/assets/ui [--default-locale ja] [--grid 1x3]
    vnkit ui sheet --ui game/assets/ui --locale ko --out build/ui_sheet_ko.png [--include-diff]
    vnkit layout audit build/captures/title.layout.json --spec game/data/ui_layout.json --screen title
    vnkit layout annotate build/captures/title.png build/captures/title.layout.json --out build/captures/title.annotated.png
    vnkit layout crops build/captures/title.png build/captures/title.layout.json --out-dir build/captures/crops_title
    vnkit check-fonts --data game/data --fonts game/assets/fonts
    vnkit inspect-image build/captures/title.png --json
    vnkit compare-images ref.png actual.png --diff-out diff.png --overlay-out overlay.png
    vnkit extract-xp3 game.xp3 extracted/
    vnkit pack-xp3 extracted/ game.xp3
"""

from __future__ import annotations

import argparse
import json
import sys
from dataclasses import asdict
from pathlib import Path

from . import __version__, assetcheck, check, fontcheck, imagediff, layoutcheck, uiassets
from .texttable import export_csv, import_csv, load_tables
from .xp3 import XP3Error, extract_xp3, pack_directory


def build_parser() -> argparse.ArgumentParser:
    """Creates the top-level parser and subcommands."""
    parser = argparse.ArgumentParser(prog="vnkit", description="Lightweight helper tools for Godot 4 game ports.")
    parser.add_argument("--version", action="version", version=f"vnkit {__version__}")
    sub = parser.add_subparsers(dest="command", required=True)

    # check
    p = sub.add_parser("check", help="Validate project.godot, JSON data, locale text tables, UI overrides and fonts.")
    p.add_argument("--root", default=".", help="Project root (default: current directory).")
    p.add_argument("--default-locale", default="", help="Primary locale used for completeness checks.")
    p.add_argument("--check-fonts", action="store_true", help="Fail if any text character is missing from bundled fonts.")
    p.add_argument("--fonts", help="Optional font file or directory override (default: game/assets/fonts).")
    p.add_argument("--json", action="store_true", help="Emit structured JSON diagnostics.")
    p.set_defaults(func=_cmd_check)

    # text
    p = sub.add_parser("text", help="CSV translation workbench for text/<locale>.json tables.")
    text_sub = p.add_subparsers(dest="text_command", required=True)
    pe = text_sub.add_parser("export-csv", help="Export all locale tables to one CSV.")
    pe.add_argument("--data", required=True, help="Game data folder containing text/.")
    pe.add_argument("--out", required=True, help="CSV file to write.")
    pe.add_argument("--locales", help="Comma-separated locale order (default: all tables, ja first).")
    pe.add_argument("--meta", help="Optional text metadata JSON (default: auto-loads <data>/text_meta.json if present).")
    pe.set_defaults(func=_cmd_text_export)
    pi = text_sub.add_parser("import-csv", help="Import edited CSV cells back into locale tables.")
    pi.add_argument("csv")
    pi.add_argument("--data", required=True, help="Game data folder containing text/.")
    pi.add_argument("--strict", action="store_true", help="Reject unknown IDs and placeholder mismatches against primary locale.")
    pi.add_argument("--default-locale", default="", help="Primary locale for --strict checks.")
    pi.add_argument("--check-pauses", action="store_true", help="Under --strict, also require [w]/[wc] pause tag counts to match.")
    pi.set_defaults(func=_cmd_text_import)

    # ui
    p = sub.add_parser("ui", help="Validate localized UI images and build visual comparison sheets.")
    ui_sub = p.add_subparsers(dest="ui_command", required=True)
    pu_c = ui_sub.add_parser("check", help="Check localized UI PNG overrides for size, alpha and optional frame parity.")
    pu_c.add_argument("--ui", default="game/assets/ui", help="UI asset root directory (default: game/assets/ui).")
    pu_c.add_argument("--default-locale", default="", help="Primary locale folder name (if using per-locale subdirs).")
    pu_c.add_argument("--locales", help="Optional comma-separated known locale directory names.")
    pu_c.add_argument("--grid", help="Optional uniform frame grid '<cols>x<rows>' (e.g. '1x3' for 3-state vertical strip).")
    pu_c.add_argument("--json", action="store_true", help="Emit structured JSON diagnostics.")
    pu_c.set_defaults(func=_cmd_ui_check)

    pu_s = ui_sub.add_parser("sheet", help="Generate a checkerboard side-by-side comparison PNG sheet for a locale.")
    pu_s.add_argument("--ui", default="game/assets/ui", help="UI asset root directory (default: game/assets/ui).")
    pu_s.add_argument("--locale", required=True, help="Target locale to compare against base/default-locale images.")
    pu_s.add_argument("--out", required=True, help="Output PNG path for the comparison sheet.")
    pu_s.add_argument("--default-locale", default="", help="Primary locale folder name (if using per-locale subdirs).")
    pu_s.add_argument("--locales", help="Optional comma-separated known locale directory names.")
    pu_s.add_argument("--max-width", type=int, default=480, help="Max display width per image cell (default: 480).")
    pu_s.add_argument("--max-height", type=int, default=240, help="Max display height per image cell (default: 240).")
    pu_s.add_argument("--include-diff", action="store_true", help="Add a 3rd column highlighting changed pixels.")
    pu_s.add_argument("--grid", help="Optional uniform frame grid '<cols>x<rows>' for status badges.")
    pu_s.add_argument("--json", action="store_true", help="Emit structured JSON summary.")
    pu_s.set_defaults(func=_cmd_ui_sheet)

    pu_sl = ui_sub.add_parser("slice-regions", help="Crop named regions out of a UI atlas PNG for image-cli localization.")
    pu_sl.add_argument("--source", required=True, help="Source UI atlas PNG path.")
    pu_sl.add_argument("--regions", required=True, help="JSON spec listing named {name, x, y, w, h} regions.")
    pu_sl.add_argument("--out-dir", required=True, help="Output directory for cropped region PNGs.")
    pu_sl.add_argument("--json", action="store_true", help="Emit structured JSON summary.")
    pu_sl.set_defaults(func=_cmd_ui_slice_regions)

    pu_re = ui_sub.add_parser("reassemble", help="Paste localized region PNGs back into a copy of a UI atlas PNG.")
    pu_re.add_argument("--source", required=True, help="Original UI atlas PNG path.")
    pu_re.add_argument("--regions", required=True, help="JSON spec listing named {name, x, y, w, h} regions.")
    pu_re.add_argument("--edits-dir", required=True, help="Directory containing localized <name>.png crops.")
    pu_re.add_argument("--out", required=True, help="Output localized atlas PNG path.")
    pu_re.add_argument("--json", action="store_true", help="Emit structured JSON summary.")
    pu_re.set_defaults(func=_cmd_ui_reassemble)

    # layout
    p = sub.add_parser("layout", help="Audit runtime UI layout dumps, draw bounding-box overlays, and export zoomed widget crops.")
    layout_sub = p.add_subparsers(dest="layout_command", required=True)
    pl_a = layout_sub.add_parser("audit", help="Validate <screen>.layout.json against viewport bounds, overlaps, distortion, and optional ui_layout.json spec.")
    pl_a.add_argument("layout", help="Path to <screen>.layout.json emitted by PortSmokeRunner.")
    pl_a.add_argument("--spec", help="Optional extracted original ui_layout.json spec to compare against.")
    pl_a.add_argument("--screen", default="", help="Screen key inside a multi-screen ui_layout.json spec.")
    pl_a.add_argument("--tolerance", type=float, default=2.0, help="Allowed pixel delta for spec and bounds checks (default: 2.0).")
    pl_a.add_argument("--aspect-tolerance", type=float, default=0.05, help="Allowed relative aspect-ratio drift for textures (default: 0.05).")
    pl_a.add_argument("--overlap-tolerance", type=float, default=2.0, help="Allowed interactive sibling overlap in pixels (default: 2.0).")
    pl_a.add_argument("--json", action="store_true", help="Emit structured JSON diagnostics.")
    pl_a.set_defaults(func=_cmd_layout_audit)

    pl_an = layout_sub.add_parser("annotate", help="Render bounding-box and spec-delta overlays onto a captured PNG.")
    pl_an.add_argument("image", help="Captured PNG path.")
    pl_an.add_argument("layout", help="Matching <screen>.layout.json path.")
    pl_an.add_argument("--out", required=True, help="Output annotated PNG path.")
    pl_an.add_argument("--spec", help="Optional extracted original ui_layout.json spec.")
    pl_an.add_argument("--screen", default="", help="Screen key inside a multi-screen ui_layout.json spec.")
    pl_an.add_argument("--tolerance", type=float, default=2.0, help="Allowed pixel delta (default: 2.0).")
    pl_an.add_argument("--json", action="store_true", help="Emit structured JSON summary.")
    pl_an.set_defaults(func=_cmd_layout_annotate)

    pl_c = layout_sub.add_parser("crops", help="Export zoomed 1:1 widget crops (optionally [REF | PORT | OVERLAY]) for pixel inspection.")
    pl_c.add_argument("image", help="Captured PNG path.")
    pl_c.add_argument("layout", help="Matching <screen>.layout.json path.")
    pl_c.add_argument("--out-dir", required=True, help="Output directory for zoomed widget crop PNGs.")
    pl_c.add_argument("--ref", help="Optional original reference PNG for [REF | PORT | OVERLAY] side-by-side crops.")
    pl_c.add_argument("--scale", type=int, default=2, help="Integer nearest-neighbor magnification factor (1..6, default: 2).")
    pl_c.add_argument("--padding", type=int, default=12, help="Padding pixels around each widget (default: 12).")
    pl_c.add_argument("--max-crops", type=int, default=32, help="Maximum widgets to export (default: 32).")
    pl_c.add_argument("--only-interactive", action="store_true", help="Export only interactive buttons/controls.")
    pl_c.add_argument("--json", action="store_true", help="Emit structured JSON summary.")
    pl_c.set_defaults(func=_cmd_layout_crops)

    # assets
    p = sub.add_parser("assets", help="Inspect asset sizes and heuristic unreferenced asset candidates.")
    assets_sub = p.add_subparsers(dest="assets_command", required=True)
    pa_a = assets_sub.add_parser("audit", help="Report asset size breakdown, largest files, and unreferenced candidates.")
    pa_a.add_argument("--root", default=".", help="Project root (default: current directory).")
    pa_a.add_argument("--assets", help="Assets directory override (default: <root>/game/assets).")
    pa_a.add_argument("--data", help="Data directory override (default: <root>/game/data).")
    pa_a.add_argument("--scripts", help="Scripts/scenes directory override (default: <root>/game).")
    pa_a.add_argument("--top", type=int, default=15, help="Number of largest files to list (default: 15).")
    pa_a.add_argument("--json", action="store_true", help="Emit structured JSON report.")
    pa_a.set_defaults(func=_cmd_assets_audit)

    # check-fonts
    p = sub.add_parser("check-fonts", help="Check bundled TTF/OTF/TTC glyph coverage against text/<locale>.json tables.")
    p.add_argument("--data", default="game/data", help="Game data directory containing text/ (default: game/data).")
    p.add_argument("--fonts", default="game/assets/fonts", help="Bundled font file or directory (default: game/assets/fonts).")
    p.add_argument("--config", help="Optional fonts.json config override (default: <fonts>/fonts.json if present).")
    p.add_argument("--locales", help="Optional comma-separated locales to check.")
    p.add_argument("--json", action="store_true", help="Emit structured JSON diagnostics.")
    p.set_defaults(func=_cmd_check_fonts)

    # inspect-image
    p = sub.add_parser("inspect-image", help="Check PNG screenshot dimensions and reject blank/uniform captures.")
    p.add_argument("image", help="PNG path to inspect.")
    p.add_argument("--allow-uniform", action="store_true", help="Allow single-colour images without failing.")
    p.add_argument("--check-artifacts", action="store_true", help="Run heuristic checks for RLE streaking / horizontal stripe corruption.")
    p.add_argument("--json", action="store_true", help="Emit structured JSON output.")
    p.set_defaults(func=_cmd_inspect_image)

    # compare-images
    p = sub.add_parser("compare-images", help="Compare two PNG screenshots and report pixel metrics.")
    p.add_argument("reference", help="Reference PNG path.")
    p.add_argument("actual", help="Actual PNG path.")
    p.add_argument("--pixel-tolerance", type=int, default=0, help="Per-channel tolerance (0..255).")
    p.add_argument("--region", help="Optional sub-region 'x,y,w,h' to compare (ignores outside pixels).")
    p.add_argument("--max-mae", type=float, help="Fail with exit 1 if MAE exceeds this value.")
    p.add_argument("--max-diff-ratio", type=float, help="Fail with exit 1 if diff ratio exceeds this value.")
    p.add_argument("--diff-out", help="Optional path to write a visual diff PNG.")
    p.add_argument("--overlay-out", help="Optional path to write a red/cyan registration overlay PNG.")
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


def _parse_csv_list(raw: str | None) -> list[str] | None:
    if not raw:
        return None
    items = [item.strip() for item in raw.split(",") if item.strip()]
    return items or None


def _cmd_check(args: argparse.Namespace) -> int:
    report = check.check_project(
        Path(args.root),
        default_locale=args.default_locale,
        check_fonts=bool(args.check_fonts),
        fonts_dir=Path(args.fonts) if args.fonts else None,
    )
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
    if stats.get("ui_pairs", 0):
        summary += f", {stats['ui_pairs']} ui pairs"
    if report.errors:
        print(f"check failed: {len(report.errors)} error(s), {len(report.warnings)} warning(s) ({summary})")
        return 1
    print(f"check ok: {len(report.warnings)} warning(s) ({summary})")
    return 0


def _cmd_text_export(args: argparse.Namespace) -> int:
    locales = _parse_csv_list(args.locales)
    meta_path = Path(args.meta) if args.meta else None
    counts = export_csv(Path(args.data), Path(args.out), locales, meta_path=meta_path)
    print(f"exported -> {args.out} (" + ", ".join(f"{k}: {v}" for k, v in counts.items()) + ")")
    return 0


def _cmd_text_import(args: argparse.Namespace) -> int:
    updated = import_csv(
        Path(args.csv),
        Path(args.data),
        strict=bool(args.strict),
        default_locale=args.default_locale,
        check_pauses=bool(args.check_pauses),
    )
    print("imported: " + ", ".join(f"{k}: {v} cells updated" for k, v in updated.items()))
    return 0


def _cmd_ui_check(args: argparse.Namespace) -> int:
    grid = uiassets.parse_grid(args.grid)
    report = uiassets.check_ui_assets(
        Path(args.ui),
        default_locale=args.default_locale,
        locales=_parse_csv_list(args.locales),
        grid=grid,
    )
    if args.json:
        print(json.dumps({"ok": report.ok, **asdict(report)}, ensure_ascii=False))
        return int(not report.ok)
    for warning in report.warnings:
        print(f"warning: {warning}", file=sys.stderr)
    for error in report.errors:
        print(f"error: {error}", file=sys.stderr)
    if report.errors:
        print(
            f"ui check failed: {len(report.errors)} error(s), {len(report.warnings)} warning(s) "
            f"({report.checked_pairs} pairs)"
        )
        return 1
    print(f"ui check ok: {len(report.warnings)} warning(s) ({report.checked_pairs} pairs)")
    return 0


def _cmd_ui_sheet(args: argparse.Namespace) -> int:
    grid = uiassets.parse_grid(args.grid)
    summary = uiassets.build_comparison_sheet(
        Path(args.ui),
        args.locale,
        Path(args.out),
        default_locale=args.default_locale,
        locales=_parse_csv_list(args.locales),
        max_width=args.max_width,
        max_height=args.max_height,
        include_diff=bool(args.include_diff),
        grid=grid,
    )
    if args.json:
        print(json.dumps({"ok": summary["errors"] == 0, **summary}, ensure_ascii=False))
    else:
        print(
            f"sheet -> {summary['out']} ({summary['count']} pairs, "
            f"{summary['width']}x{summary['height']}, "
            f"{summary['errors']} error(s), {summary['warnings']} warning(s))"
        )
    return 0


def _cmd_ui_slice_regions(args: argparse.Namespace) -> int:
    summary = uiassets.slice_ui_regions(
        Path(args.source),
        Path(args.regions),
        Path(args.out_dir),
    )
    if args.json:
        print(json.dumps({"ok": True, **summary}, ensure_ascii=False))
    else:
        print(f"sliced {summary['count']} region(s) from {summary['source']} -> {summary['out_dir']}")
    return 0


def _cmd_ui_reassemble(args: argparse.Namespace) -> int:
    summary = uiassets.reassemble_ui_regions(
        Path(args.source),
        Path(args.regions),
        Path(args.edits_dir),
        Path(args.out),
    )
    if args.json:
        print(json.dumps({"ok": True, **summary}, ensure_ascii=False))
    else:
        print(
            f"reassembled {len(summary['applied'])} region(s) -> {summary['out']} "
            f"({summary['width']}x{summary['height']}, {len(summary['skipped'])} skipped)"
        )
    return 0


def _cmd_layout_audit(args: argparse.Namespace) -> int:
    report = layoutcheck.audit_layout(
        Path(args.layout),
        spec_path=Path(args.spec) if args.spec else None,
        screen=args.screen,
        tolerance_px=args.tolerance,
        aspect_tolerance=args.aspect_tolerance,
        overlap_tolerance_px=args.overlap_tolerance,
    )
    if args.json:
        print(json.dumps({"ok": report.ok, **asdict(report)}, ensure_ascii=False))
        return int(not report.ok)
    for w in report.warnings:
        print(f"warning: [{w.kind}] {w.message}", file=sys.stderr)
    for e in report.errors:
        print(f"error: [{e.kind}] {e.message}", file=sys.stderr)
    if report.errors:
        print(
            f"layout audit failed: {len(report.errors)} error(s), {len(report.warnings)} warning(s) "
            f"({report.node_count} nodes, {report.spec_checked} spec checked)"
        )
        return 1
    print(
        f"layout audit ok: {len(report.warnings)} warning(s) "
        f"({report.node_count} nodes, {report.spec_checked} spec checked)"
    )
    return 0


def _cmd_layout_annotate(args: argparse.Namespace) -> int:
    summary = layoutcheck.annotate_layout(
        Path(args.image),
        Path(args.layout),
        Path(args.out),
        spec_path=Path(args.spec) if args.spec else None,
        screen=args.screen,
        tolerance_px=args.tolerance,
    )
    if args.json:
        print(json.dumps({"ok": summary["errors"] == 0, **summary}, ensure_ascii=False))
    else:
        print(
            f"annotated -> {summary['out']} ({summary['boxes_drawn']} boxes, "
            f"{summary['spec_boxes_drawn']} spec, {summary['errors']} error(s), "
            f"{summary['warnings']} warning(s))"
        )
    return 0


def _cmd_layout_crops(args: argparse.Namespace) -> int:
    summary = layoutcheck.export_layout_crops(
        Path(args.image),
        Path(args.layout),
        Path(args.out_dir),
        ref_path=Path(args.ref) if args.ref else None,
        scale=args.scale,
        padding=args.padding,
        max_crops=args.max_crops,
        only_interactive=bool(args.only_interactive),
    )
    if args.json:
        print(json.dumps({"ok": True, **summary}, ensure_ascii=False))
    else:
        print(f"crops -> {args.out_dir} ({summary['count']} widget crop(s))")
    return 0


def _cmd_assets_audit(args: argparse.Namespace) -> int:
    report = assetcheck.audit_assets(
        Path(args.root),
        assets_dir=Path(args.assets) if args.assets else None,
        data_dir=Path(args.data) if args.data else None,
        scripts_dir=Path(args.scripts) if args.scripts else None,
        top=args.top,
    )
    if args.json:
        print(json.dumps({"ok": True, **asdict(report)}, ensure_ascii=False))
        return 0
    mb = report.total_bytes / (1024 * 1024)
    print(f"assets: {report.total_files} file(s), {mb:.2f} MiB under {report.assets_dir}")
    for cat, stats in sorted(report.by_category.items(), key=lambda kv: -kv[1]["bytes"]):
        print(f"  [{cat}] {stats['files']} file(s), {stats['bytes'] / (1024 * 1024):.2f} MiB")
    if report.unreferenced_candidates:
        umb = report.unreferenced_bytes / (1024 * 1024)
        print(
            f"unreferenced candidates (heuristic): {len(report.unreferenced_candidates)} file(s), {umb:.2f} MiB"
        )
    return 0


def _cmd_check_fonts(args: argparse.Namespace) -> int:
    tables = load_tables(Path(args.data))
    if not tables:
        raise FileNotFoundError(f"no locale tables found under {Path(args.data) / 'text'}")
    report = fontcheck.check_font_coverage(
        tables,
        Path(args.fonts),
        locales=_parse_csv_list(args.locales),
        config_path=Path(args.config) if getattr(args, "config", None) else None,
    )
    if args.json:
        print(json.dumps({"ok": report.ok, **asdict(report)}, ensure_ascii=False))
        return int(not report.ok)
    for warning in report.warnings:
        print(f"warning: {warning}", file=sys.stderr)
    for error in report.errors:
        print(f"error: {error}", file=sys.stderr)
    for loc, items in sorted(report.missing_by_locale.items()):
        sample = ", ".join(f"{m['codepoint']} '{m['char']}' ({m['sample_key']})" for m in items[:8])
        more = "" if len(items) <= 8 else f" (+{len(items) - 8})"
        print(f"error: fonts[{loc}]: {len(items)} missing glyph(s): {sample}{more}", file=sys.stderr)
    if not report.ok:
        total_missing = sum(len(v) for v in report.missing_by_locale.values())
        print(f"font check failed: {total_missing} missing glyph(s), {len(report.errors)} error(s)")
        return 1
    skipped = f", {len(report.skipped_locales)} skipped" if report.skipped_locales else ""
    print(f"font check ok: {len(report.fonts_by_locale)} locale(s) covered{skipped}")
    return 0


def _cmd_inspect_image(args: argparse.Namespace) -> int:
    check_art = bool(getattr(args, "check_artifacts", False))
    info = imagediff.inspect_png(Path(args.image), check_artifacts=check_art)
    artifact_warnings = info.get("artifact_warnings", []) if check_art else []
    ok = ((not info["is_blank"]) or bool(args.allow_uniform)) and not artifact_warnings
    payload = {"ok": ok, **info}
    if args.json:
        print(json.dumps(payload, ensure_ascii=False))
    else:
        status = "ok" if ok else ("artifact" if artifact_warnings else "blank")
        print(f"{status}: {info['width']}x{info['height']} uniform={info['uniform']} colors={info['distinct_colors_sampled']}")
        for w in artifact_warnings:
            print(f"warning: {w}", file=sys.stderr)
    return 0 if ok else 1


def _cmd_compare_images(args: argparse.Namespace) -> int:
    diff_out = Path(args.diff_out) if args.diff_out else None
    overlay_out = Path(args.overlay_out) if getattr(args, "overlay_out", None) else None
    region = imagediff.parse_region(args.region) if getattr(args, "region", None) else None
    metrics = imagediff.compare_png(
        Path(args.reference),
        Path(args.actual),
        pixel_tolerance=args.pixel_tolerance,
        region=region,
        diff_out=diff_out,
        overlay_out=overlay_out,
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
    except (XP3Error, OSError, ValueError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":  # pragma: no cover
    raise SystemExit(main())
