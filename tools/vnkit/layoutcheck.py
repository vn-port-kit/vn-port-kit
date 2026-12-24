"""Mechanical UI layout auditing, bounding-box annotation, and zoomed ROI crops.

Consumes `<capture>.layout.json` files emitted by `PortSmokeRunner.capture()` /
`capture_layout()` and optional extracted original coordinate specs
(`game/data/ui_layout.json`) to catch misalignments, clipping, distortion, and
interactive button overlaps that vision models routinely miss on full-screen PNGs.

Zero external dependencies (Python 3.11+ stdlib only).
"""

from __future__ import annotations

from dataclasses import dataclass, field
import json
from pathlib import Path
import re
from typing import Any

from . import imagediff, uiassets
from .jsonio import loads

_VISUAL_CLASSES = frozenset({
    "TextureButton",
    "Button",
    "CheckBox",
    "CheckButton",
    "TextureRect",
    "NinePatchRect",
    "Sprite2D",
    "Label",
    "RichTextLabel",
    "VNTextLabel",
    "VNTextureButton",
    "HSlider",
    "VSlider",
    "ProgressBar",
    "TextureProgressBar",
})

_NON_STRETCH_CLASSES = frozenset({
    "NinePatchRect",
})

_SAFE_RE = re.compile(r"[^A-Za-z0-9_-]+")


@dataclass
class LayoutIssue:
    """One layout audit diagnostic."""

    severity: str  # "error" | "warning"
    kind: str
    node: str
    message: str
    actual_rect: list[float] | None = None
    expected_rect: list[float] | None = None
    delta: list[float] | None = None


@dataclass
class LayoutAuditReport:
    """Structured result of auditing a runtime layout dump."""

    viewport: list[float] = field(default_factory=list)
    node_count: int = 0
    spec_checked: int = 0
    errors: list[LayoutIssue] = field(default_factory=list)
    warnings: list[LayoutIssue] = field(default_factory=list)
    spec_matches: list[dict[str, Any]] = field(default_factory=list)

    @property
    def ok(self) -> bool:
        return not self.errors


def _safe_filename(name: str) -> str:
    cleaned = _SAFE_RE.sub("_", name).strip("_")
    return cleaned or "widget"


def _parse_rect(obj: Any) -> list[float] | None:
    if isinstance(obj, list) and len(obj) == 4:
        return [float(v) for v in obj]
    if isinstance(obj, dict):
        if "rect" in obj:
            return _parse_rect(obj["rect"])
        if all(k in obj for k in ("x", "y", "w", "h")):
            return [float(obj["x"]), float(obj["y"]), float(obj["w"]), float(obj["h"])]
        if all(k in obj for k in ("x", "y", "width", "height")):
            return [float(obj["x"]), float(obj["y"]), float(obj["width"]), float(obj["height"])]
    return None


def load_layout_dump(path: Path) -> dict[str, Any]:
    """Loads and validates a `<screen>.layout.json` file."""
    data = loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict) or not isinstance(data.get("nodes"), list):
        raise ValueError(f"{path}: invalid layout dump (expected object with 'nodes' list)")
    vp = data.get("viewport")
    if not isinstance(vp, list) or len(vp) != 2:
        raise ValueError(f"{path}: invalid layout dump (expected 'viewport': [w, h])")
    return data


def _normalize_spec_elements(raw: Any) -> list[dict[str, Any]]:
    out: list[dict[str, Any]] = []
    if isinstance(raw, list):
        for item in raw:
            if not isinstance(item, dict):
                continue
            rect = _parse_rect(item)
            name = str(item.get("name", "") or item.get("id", "")).strip()
            path = str(item.get("path", "")).strip()
            if not (name or path) or rect is None:
                continue
            out.append({
                "name": name or path,
                "path": path,
                "rect": rect,
                "tolerance": item.get("tolerance"),
                "optional": bool(item.get("optional", False)),
                "source": str(item.get("source", "")),
            })
    elif isinstance(raw, dict):
        for key, val in raw.items():
            if not isinstance(val, dict):
                rect = _parse_rect(val)
                if rect is None:
                    continue
                out.append({
                    "name": str(key),
                    "path": "",
                    "rect": rect,
                    "tolerance": None,
                    "optional": False,
                    "source": "",
                })
                continue
            rect = _parse_rect(val)
            if rect is None:
                continue
            out.append({
                "name": str(val.get("name", key)),
                "path": str(val.get("path", "")),
                "rect": rect,
                "tolerance": val.get("tolerance"),
                "optional": bool(val.get("optional", False)),
                "source": str(val.get("source", "")),
            })
    return out


def load_layout_spec(path: Path, screen: str = "") -> tuple[list[float] | None, list[dict[str, Any]]]:
    """Loads expected UI coordinates from `ui_layout.json` (single- or multi-screen)."""
    data = loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise ValueError(f"{path}: layout spec must be a JSON object")

    top_vp = data.get("viewport")
    vp = [float(top_vp[0]), float(top_vp[1])] if isinstance(top_vp, list) and len(top_vp) == 2 else None

    if "screens" in data and isinstance(data["screens"], dict):
        screens = data["screens"]
        if screen:
            if screen not in screens:
                available = ", ".join(sorted(screens.keys()))
                raise ValueError(f"{path}: screen {screen!r} not found (available: {available})")
            entry = screens[screen]
        elif len(screens) == 1:
            entry = next(iter(screens.values()))
        else:
            available = ", ".join(sorted(screens.keys()))
            raise ValueError(f"{path}: --screen is required for multi-screen spec (available: {available})")
        if isinstance(entry, dict):
            evp = entry.get("viewport")
            if isinstance(evp, list) and len(evp) == 2:
                vp = [float(evp[0]), float(evp[1])]
            elements = _normalize_spec_elements(entry.get("elements", entry))
        else:
            elements = _normalize_spec_elements(entry)
        return vp, elements

    if "elements" in data:
        return vp, _normalize_spec_elements(data["elements"])

    return vp, _normalize_spec_elements(data)


def _match_node(nodes: list[dict[str, Any]], spec_item: dict[str, Any]) -> tuple[dict[str, Any] | None, bool]:
    """Matches a spec element to a runtime layout node. Returns `(node, ambiguous)`."""
    want_path = spec_item.get("path", "")
    want_name = spec_item.get("name", "")
    if want_path:
        for n in nodes:
            if str(n.get("path", "")) == want_path:
                return n, False
    # Exact path match against name as well (if user put path into name).
    for n in nodes:
        if str(n.get("path", "")) == want_name:
            return n, False
    matches = [n for n in nodes if str(n.get("name", "")) == want_name]
    if not matches:
        return None, False
    if len(matches) == 1:
        return matches[0], False
    # Prefer interactive / textured leaf over generic container on name tie.
    preferred = [n for n in matches if n.get("interactive") or "texture_size" in n]
    return (preferred[0] if preferred else matches[0]), True


def _is_ancestor_path(a: str, b: str) -> bool:
    return b.startswith(a + "/") or a.startswith(b + "/")


def audit_layout(
    layout_path: Path,
    *,
    spec_path: Path | None = None,
    screen: str = "",
    tolerance_px: float = 2.0,
    aspect_tolerance: float = 0.05,
    overlap_tolerance_px: float = 2.0,
) -> LayoutAuditReport:
    """Audits a runtime `<screen>.layout.json` dump for geometry and spec errors."""
    dump = load_layout_dump(layout_path)
    vw, vh = float(dump["viewport"][0]), float(dump["viewport"][1])
    nodes: list[dict[str, Any]] = [n for n in dump["nodes"] if isinstance(n, dict)]

    report = LayoutAuditReport(viewport=[vw, vh], node_count=len(nodes))

    # 1. Optional spec verification.
    if spec_path is not None:
        spec_vp, spec_elements = load_layout_spec(spec_path, screen=screen)
        if spec_vp is not None and (
            abs(spec_vp[0] - vw) > tolerance_px or abs(spec_vp[1] - vh) > tolerance_px
        ):
            report.errors.append(LayoutIssue(
                severity="error",
                kind="viewport_mismatch",
                node="<viewport>",
                message=f"viewport {vw:g}x{vh:g} != spec {spec_vp[0]:g}x{spec_vp[1]:g}",
                actual_rect=[0.0, 0.0, vw, vh],
                expected_rect=[0.0, 0.0, spec_vp[0], spec_vp[1]],
            ))

        for spec in spec_elements:
            report.spec_checked += 1
            label = spec["path"] or spec["name"]
            expected = spec["rect"]
            tol = float(spec["tolerance"]) if spec.get("tolerance") is not None else tolerance_px
            node, ambiguous = _match_node(nodes, spec)
            if node is None:
                if not spec.get("optional", False):
                    report.errors.append(LayoutIssue(
                        severity="error",
                        kind="missing_spec",
                        node=label,
                        message=f"expected UI node {label!r} not visible in layout dump",
                        expected_rect=expected,
                    ))
                    report.spec_matches.append({
                        "name": label,
                        "status": "missing",
                        "expected": expected,
                        "actual": None,
                        "delta": None,
                    })
                continue

            if ambiguous:
                report.warnings.append(LayoutIssue(
                    severity="warning",
                    kind="ambiguous_name",
                    node=label,
                    message=f"multiple visible nodes named {label!r}; specify 'path' in ui_layout.json",
                ))

            actual = _parse_rect(node.get("rect"))
            if actual is None:
                continue
            delta = [round(actual[i] - expected[i], 2) for i in range(4)]
            max_err = max(abs(d) for d in delta)
            if max_err > tol:
                report.errors.append(LayoutIssue(
                    severity="error",
                    kind="spec_mismatch",
                    node=str(node.get("path", label)),
                    message=(
                        f"{label}: rect={actual} vs spec={expected} "
                        f"(dx={delta[0]:+g}, dy={delta[1]:+g}, dw={delta[2]:+g}, dh={delta[3]:+g}, tol={tol:g})"
                    ),
                    actual_rect=actual,
                    expected_rect=expected,
                    delta=delta,
                ))
                status = "mismatch"
            else:
                status = "ok"
            report.spec_matches.append({
                "name": label,
                "path": str(node.get("path", label)),
                "status": status,
                "expected": expected,
                "actual": actual,
                "delta": delta,
            })

    # 2. Per-node geometry checks (bounds, zero-size, texture aspect ratio).
    interactive_nodes: list[tuple[str, list[float]]] = []
    for node in nodes:
        npath = str(node.get("path", node.get("name", "<node>")))
        nclass = str(node.get("class", ""))
        rect = _parse_rect(node.get("rect"))
        if rect is None:
            continue
        x, y, w, h = rect
        is_interactive = bool(node.get("interactive", False))

        if w <= 0.0 or h <= 0.0:
            if is_interactive:
                report.errors.append(LayoutIssue(
                    severity="error",
                    kind="zero_size",
                    node=npath,
                    message=f"{npath} ({nclass}): interactive node has zero size ({w:g}x{h:g})",
                    actual_rect=rect,
                ))
            elif nclass in _VISUAL_CLASSES:
                report.warnings.append(LayoutIssue(
                    severity="warning",
                    kind="zero_size",
                    node=npath,
                    message=f"{npath} ({nclass}): visible node has zero size ({w:g}x{h:g})",
                    actual_rect=rect,
                ))
            continue

        if (
            x < -tolerance_px
            or y < -tolerance_px
            or (x + w) > (vw + tolerance_px)
            or (y + h) > (vh + tolerance_px)
        ):
            report.errors.append(LayoutIssue(
                severity="error",
                kind="out_of_bounds",
                node=npath,
                message=(
                    f"{npath} ({nclass}): rect=({x:g}, {y:g}, {w:g}, {h:g}) "
                    f"exceeds viewport {vw:g}x{vh:g}"
                ),
                actual_rect=rect,
            ))

        tex_size = node.get("texture_size")
        if (
            isinstance(tex_size, list)
            and len(tex_size) == 2
            and nclass not in _NON_STRETCH_CLASSES
        ):
            tw, th = float(tex_size[0]), float(tex_size[1])
            if tw > 0.0 and th > 0.0:
                tex_ratio = tw / th
                act_ratio = w / h
                rel_diff = abs(act_ratio - tex_ratio) / max(tex_ratio, 1e-6)
                if rel_diff > aspect_tolerance:
                    report.warnings.append(LayoutIssue(
                        severity="warning",
                        kind="aspect_distortion",
                        node=npath,
                        message=(
                            f"{npath} ({nclass}): rendered {w:g}x{h:g} (ratio {act_ratio:.3f}) "
                            f"distorts texture {tw:g}x{th:g} (ratio {tex_ratio:.3f}, diff {rel_diff * 100:.1f}%)"
                        ),
                        actual_rect=rect,
                    ))

        if is_interactive:
            interactive_nodes.append((npath, rect))

    # 3. Interactive sibling overlap check.
    for i in range(len(interactive_nodes)):
        pa, ra = interactive_nodes[i]
        ax0, ay0, ax1, ay1 = ra[0], ra[1], ra[0] + ra[2], ra[1] + ra[3]
        for j in range(i + 1, len(interactive_nodes)):
            pb, rb = interactive_nodes[j]
            if _is_ancestor_path(pa, pb):
                continue
            bx0, by0, bx1, by1 = rb[0], rb[1], rb[0] + rb[2], rb[1] + rb[3]
            ix0, iy0 = max(ax0, bx0), max(ay0, by0)
            ix1, iy1 = min(ax1, bx1), min(ay1, by1)
            iw, ih = ix1 - ix0, iy1 - iy0
            if iw > overlap_tolerance_px and ih > overlap_tolerance_px:
                report.errors.append(LayoutIssue(
                    severity="error",
                    kind="interactive_overlap",
                    node=f"{pa} <-> {pb}",
                    message=(
                        f"interactive overlap between {pa!r} and {pb!r}: "
                        f"{iw:.1f}x{ih:.1f} at ({ix0:.1f}, {iy0:.1f})"
                    ),
                    actual_rect=[round(ix0, 2), round(iy0, 2), round(iw, 2), round(ih, 2)],
                ))

    return report


# ---------------------------------------------------------------------------
# Stdlib RGBA drawing helpers for annotation & zoomed ROI crops
# ---------------------------------------------------------------------------

def _blend_pixel(buf: bytearray, w: int, h: int, x: int, y: int, rgba: tuple[int, int, int, int]) -> None:
    if x < 0 or y < 0 or x >= w or y >= h:
        return
    off = (y * w + x) * 4
    sr, sg, sb, sa = rgba
    if sa >= 255:
        buf[off] = sr
        buf[off + 1] = sg
        buf[off + 2] = sb
        buf[off + 3] = 255
        return
    if sa <= 0:
        return
    inv = 255 - sa
    buf[off] = (sr * sa + buf[off] * inv) // 255
    buf[off + 1] = (sg * sa + buf[off + 1] * inv) // 255
    buf[off + 2] = (sb * sa + buf[off + 2] * inv) // 255
    buf[off + 3] = 255


def _fill_rect(buf: bytearray, w: int, h: int, rx: int, ry: int, rw: int, rh: int, rgba: tuple[int, int, int, int]) -> None:
    x0 = max(0, rx)
    y0 = max(0, ry)
    x1 = min(w, rx + rw)
    y1 = min(h, ry + rh)
    for y in range(y0, y1):
        for x in range(x0, x1):
            _blend_pixel(buf, w, h, x, y, rgba)


def _draw_rect_outline(
    buf: bytearray,
    w: int,
    h: int,
    rx: int,
    ry: int,
    rw: int,
    rh: int,
    rgba: tuple[int, int, int, int],
    *,
    thickness: int = 1,
    dashed: bool = False,
) -> None:
    if rw <= 0 or rh <= 0:
        return
    for t in range(max(1, thickness)):
        x0, y0 = rx + t, ry + t
        x1, y1 = rx + rw - 1 - t, ry + rh - 1 - t
        if x0 > x1 or y0 > y1:
            break
        for x in range(x0, x1 + 1):
            if not dashed or ((x - x0) // 4) % 2 == 0:
                _blend_pixel(buf, w, h, x, y0, rgba)
                _blend_pixel(buf, w, h, x, y1, rgba)
        for y in range(y0, y1 + 1):
            if not dashed or ((y - y0) // 4) % 2 == 0:
                _blend_pixel(buf, w, h, x0, y, rgba)
                _blend_pixel(buf, w, h, x1, y, rgba)


def _draw_text(
    buf: bytearray,
    w: int,
    h: int,
    x: int,
    y: int,
    text: str,
    fg: tuple[int, int, int, int],
    bg: tuple[int, int, int, int] | None = None,
) -> None:
    font = uiassets._FONT_5X7
    clean = text.upper()
    text_w = len(clean) * 6
    if bg is not None and text_w > 0:
        _fill_rect(buf, w, h, x - 2, y - 2, text_w + 3, 11, bg)
    cx = x
    for ch in clean:
        glyph = font.get(ch, font["?"])
        for row_idx, row in enumerate(glyph):
            for col_idx, bit in enumerate(row):
                if bit == "#":
                    _blend_pixel(buf, w, h, cx + col_idx, y + row_idx, fg)
        cx += 6


def _is_full_viewport_container(node: dict[str, Any], vw: float, vh: float) -> bool:
    if node.get("interactive"):
        return False
    nclass = str(node.get("class", ""))
    if nclass in _VISUAL_CLASSES and "texture_size" in node:
        return False
    rect = _parse_rect(node.get("rect"))
    if rect is None:
        return True
    _, _, w, h = rect
    return (w >= vw * 0.92 and h >= vh * 0.92) and nclass not in ("Label", "RichTextLabel", "VNTextLabel")


def annotate_layout(
    image_path: Path,
    layout_path: Path,
    out_path: Path,
    *,
    spec_path: Path | None = None,
    screen: str = "",
    tolerance_px: float = 2.0,
) -> dict[str, Any]:
    """Draws bounding boxes, expected spec boxes, and error deltas onto a capture PNG."""
    w, h, rgba = imagediff.decode_png_rgba(image_path)
    canvas = bytearray(rgba)
    dump = load_layout_dump(layout_path)
    vw, vh = float(dump["viewport"][0]), float(dump["viewport"][1])
    nodes: list[dict[str, Any]] = [n for n in dump["nodes"] if isinstance(n, dict)]

    report = audit_layout(
        layout_path,
        spec_path=spec_path,
        screen=screen,
        tolerance_px=tolerance_px,
    )

    err_by_node: dict[str, list[LayoutIssue]] = {}
    warn_by_node: dict[str, list[LayoutIssue]] = {}
    for iss in report.errors:
        err_by_node.setdefault(iss.node, []).append(iss)
    for iss in report.warnings:
        warn_by_node.setdefault(iss.node, []).append(iss)

    # 1. Draw expected spec boxes in cyan (dashed) first so actual boxes overlay cleanly.
    spec_drawn = 0
    for match in report.spec_matches:
        exp = match.get("expected")
        if exp is None:
            continue
        ex, ey, ew, eh = (int(round(v)) for v in exp)
        _draw_rect_outline(canvas, w, h, ex, ey, ew, eh, (0, 224, 255, 255), thickness=2, dashed=True)
        spec_drawn += 1

    # 2. Draw actual boxes for leaf visual/interactive nodes and any flagged nodes.
    boxes_drawn = 0
    for node in nodes:
        npath = str(node.get("path", node.get("name", "")))
        nname = str(node.get("name", npath))
        rect = _parse_rect(node.get("rect"))
        if rect is None or rect[2] <= 0 or rect[3] <= 0:
            continue
        node_errs = err_by_node.get(npath, [])
        node_warns = warn_by_node.get(npath, [])
        if not node_errs and not node_warns and _is_full_viewport_container(node, vw, vh):
            continue
        if not node_errs and not node_warns and str(node.get("class", "")) not in _VISUAL_CLASSES and not node.get("interactive"):
            continue

        rx, ry, rw, rh = (int(round(v)) for v in rect)
        if node_errs:
            color = (255, 52, 84, 255)
            thickness = 2
            tag = nname
            for iss in node_errs:
                if iss.delta is not None:
                    tag = f"{nname} DX{iss.delta[0]:+.0f} DY{iss.delta[1]:+.0f}"
                    break
        elif node_warns:
            color = (255, 196, 40, 255)
            thickness = 2
            tag = f"{nname} WARN"
        else:
            color = (40, 230, 110, 255)
            thickness = 1
            tag = nname

        _draw_rect_outline(canvas, w, h, rx, ry, rw, rh, color, thickness=thickness)
        lx = max(2, min(w - max(24, len(tag) * 6 + 4), rx))
        ly = ry - 11 if ry >= 13 else ry + 2
        _draw_text(canvas, w, h, lx, ly, tag[:28], color, bg=(12, 14, 22, 210))
        boxes_drawn += 1

    # 3. Draw overlap regions explicitly in magenta-red.
    for iss in report.errors:
        if iss.kind == "interactive_overlap" and iss.actual_rect is not None:
            ox, oy, ow, oh = (int(round(v)) for v in iss.actual_rect)
            _fill_rect(canvas, w, h, ox, oy, ow, oh, (255, 40, 120, 110))
            _draw_rect_outline(canvas, w, h, ox, oy, ow, oh, (255, 40, 120, 255), thickness=2)

    imagediff.write_png_rgba(out_path, w, h, bytes(canvas))
    return {
        "out": str(out_path),
        "width": w,
        "height": h,
        "boxes_drawn": boxes_drawn,
        "spec_boxes_drawn": spec_drawn,
        "errors": len(report.errors),
        "warnings": len(report.warnings),
    }


def _crop_and_scale(rgba: bytes, img_w: int, x: int, y: int, cw: int, ch: int, scale: int) -> tuple[int, int, bytearray]:
    out_w = cw * scale
    out_h = ch * scale
    out = bytearray(out_w * out_h * 4)
    src_stride = img_w * 4
    dst_stride = out_w * 4
    for sy in range(ch):
        src_row = (y + sy) * src_stride + x * 4
        # Build one scaled scanline then copy `scale` times vertically.
        line = bytearray(dst_stride)
        dst_off = 0
        for sx in range(cw):
            soff = src_row + sx * 4
            px = rgba[soff:soff + 4]
            for _ in range(scale):
                line[dst_off:dst_off + 4] = px
                dst_off += 4
        for rep in range(scale):
            dy = sy * scale + rep
            out[dy * dst_stride:(dy + 1) * dst_stride] = line
    return out_w, out_h, out


def _build_overlay_crop(ref_rgba: bytes, act_rgba: bytes, img_w: int, x: int, y: int, cw: int, ch: int, scale: int) -> tuple[int, int, bytearray, float]:
    raw = bytearray(cw * ch * 4)
    src_stride = img_w * 4
    abs_sum = 0
    out_off = 0
    for sy in range(ch):
        row = (y + sy) * src_stride + x * 4
        for sx in range(cw):
            off = row + sx * 4
            rr, rg, rb, ra = ref_rgba[off], ref_rgba[off + 1], ref_rgba[off + 2], ref_rgba[off + 3]
            ar, ag, ab, aa = act_rgba[off], act_rgba[off + 1], act_rgba[off + 2], act_rgba[off + 3]
            dr = abs(rr - ar)
            dg = abs(rg - ag)
            db = abs(rb - ab)
            da = abs(ra - aa)
            abs_sum += dr + dg + db + da
            lum_ref = ((77 * rr + 150 * rg + 29 * rb) >> 8) * ra // 255
            lum_act = ((77 * ar + 150 * ag + 29 * ab) >> 8) * aa // 255
            if max(dr, dg, db, da) == 0:
                g = (lum_ref + lum_act) >> 1
                raw[out_off:out_off + 4] = bytes((g, g, g, 255))
            else:
                raw[out_off:out_off + 4] = bytes((lum_act, lum_ref, lum_ref, 255))
            out_off += 4
    mae = round(abs_sum / max(1, cw * ch * 4), 2)
    ow, oh, scaled = _crop_and_scale(bytes(raw), cw, 0, 0, cw, ch, scale)
    return ow, oh, scaled, mae


def _blit(dst: bytearray, dst_w: int, dst_h: int, src: bytes | bytearray, src_w: int, src_h: int, dx: int, dy: int) -> None:
    for sy in range(src_h):
        ty = dy + sy
        if ty < 0 or ty >= dst_h:
            continue
        src_off = sy * src_w * 4
        dst_off = (ty * dst_w + dx) * 4
        copy_w = min(src_w, dst_w - dx)
        if copy_w > 0:
            dst[dst_off:dst_off + copy_w * 4] = src[src_off:src_off + copy_w * 4]


def export_layout_crops(
    image_path: Path,
    layout_path: Path,
    out_dir: Path,
    *,
    ref_path: Path | None = None,
    scale: int = 2,
    padding: int = 12,
    max_crops: int = 32,
    only_interactive: bool = False,
) -> dict[str, Any]:
    """Exports zoomed 1:1 widget crops (optionally `[REF | PORT | OVERLAY]`) for pixel inspection."""
    if scale < 1 or scale > 6:
        raise ValueError("scale must be between 1 and 6")
    w, h, act_rgba = imagediff.decode_png_rgba(image_path)
    ref_rgba: bytes | None = None
    if ref_path is not None:
        rw, rh, ref_rgba_raw = imagediff.decode_png_rgba(ref_path)
        if (rw, rh) != (w, h):
            raise ValueError(f"reference dimensions {rw}x{rh} do not match capture {w}x{h}")
        ref_rgba = ref_rgba_raw

    dump = load_layout_dump(layout_path)
    vw, vh = float(dump["viewport"][0]), float(dump["viewport"][1])
    nodes: list[dict[str, Any]] = [n for n in dump["nodes"] if isinstance(n, dict)]

    selected: list[dict[str, Any]] = []
    for node in nodes:
        rect = _parse_rect(node.get("rect"))
        if rect is None or rect[2] <= 0 or rect[3] <= 0:
            continue
        is_interactive = bool(node.get("interactive", False))
        if only_interactive and not is_interactive:
            continue
        nclass = str(node.get("class", ""))
        if not is_interactive and nclass not in _VISUAL_CLASSES:
            continue
        # Skip full-screen backgrounds so crops stay focused on widgets.
        if rect[2] >= vw * 0.85 and rect[3] >= vh * 0.85:
            continue
        selected.append(node)
        if len(selected) >= max_crops:
            break

    out_dir.mkdir(parents=True, exist_ok=True)
    exported: list[dict[str, Any]] = []
    header_h = 16
    gap = 6

    for idx, node in enumerate(selected, start=1):
        name = str(node.get("name", f"node_{idx}"))
        npath = str(node.get("path", name))
        rx, ry, rw, rh = _parse_rect(node.get("rect")) or [0.0, 0.0, 0.0, 0.0]
        cx0 = max(0, int(rx) - padding)
        cy0 = max(0, int(ry) - padding)
        cx1 = min(w, int(round(rx + rw)) + padding)
        cy1 = min(h, int(round(ry + rh)) + padding)
        cw = cx1 - cx0
        ch = cy1 - cy0
        if cw <= 0 or ch <= 0:
            continue

        pw, ph, port_scaled = _crop_and_scale(act_rgba, w, cx0, cy0, cw, ch, scale)
        # Draw widget's actual bounding box outline in green on the zoomed port panel.
        bx = int(round((rx - cx0) * scale))
        by = int(round((ry - cy0) * scale))
        bw = max(1, int(round(rw * scale)))
        bh = max(1, int(round(rh * scale)))
        _draw_rect_outline(port_scaled, pw, ph, bx, by, bw, bh, (40, 230, 110, 255), thickness=1)

        mae: float | None = None
        if ref_rgba is not None:
            _, _, ref_scaled = _crop_and_scale(ref_rgba, w, cx0, cy0, cw, ch, scale)
            _, _, ov_scaled, mae = _build_overlay_crop(ref_rgba, act_rgba, w, cx0, cy0, cw, ch, scale)
            out_w = pw * 3 + gap * 2
            out_h = header_h + ph
            sheet = bytearray([18, 20, 28, 255] * (out_w * out_h))
            _blit(sheet, out_w, out_h, ref_scaled, pw, ph, 0, header_h)
            _blit(sheet, out_w, out_h, port_scaled, pw, ph, pw + gap, header_h)
            _blit(sheet, out_w, out_h, ov_scaled, pw, ph, (pw + gap) * 2, header_h)
            _draw_text(sheet, out_w, out_h, 4, 4, f"REF {name[:16]}", (0, 224, 255, 255))
            _draw_text(sheet, out_w, out_h, pw + gap + 4, 4, f"PORT {int(rx)},{int(ry)} {int(rw)}X{int(rh)}", (40, 230, 110, 255))
            _draw_text(sheet, out_w, out_h, (pw + gap) * 2 + 4, 4, f"OVERLAY MAE {mae}", (255, 110, 130, 255))
        else:
            out_w = max(pw, 180)
            out_h = header_h + ph
            sheet = bytearray([18, 20, 28, 255] * (out_w * out_h))
            _blit(sheet, out_w, out_h, port_scaled, pw, ph, 0, header_h)
            _draw_text(
                sheet, out_w, out_h, 4, 4,
                f"{name[:16]} {int(rx)},{int(ry)} {int(rw)}X{int(rh)} {scale}X",
                (235, 240, 255, 255),
            )

        out_file = out_dir / f"{idx:02d}_{_safe_filename(name)}.png"
        imagediff.write_png_rgba(out_file, out_w, out_h, bytes(sheet))
        item: dict[str, Any] = {
            "name": name,
            "path": npath,
            "file": str(out_file),
            "rect": [rx, ry, rw, rh],
            "crop_rect": [cx0, cy0, cw, ch],
            "scale": scale,
        }
        if mae is not None:
            item["mae"] = mae
        exported.append(item)

    manifest = {
        "image": str(image_path),
        "layout": str(layout_path),
        "ref": str(ref_path) if ref_path is not None else None,
        "count": len(exported),
        "crops": exported,
    }
    (out_dir / "manifest.json").write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return manifest
