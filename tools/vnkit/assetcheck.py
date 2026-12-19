"""Asset inventory, size breakdown, and heuristic unreferenced-asset audit (stdlib only).

Helps keep large full-voice/CG ports lean by surfacing:
- Total asset count and size by top-level category and file extension
- Largest individual files
- Heuristic candidates for assets not referenced in `game/data/` or `game/` scripts/scenes
"""

from __future__ import annotations

from dataclasses import dataclass, field
from pathlib import Path

_SKIP_EXTENSIONS = frozenset({".import", ".uid", ".gdignore", ".ds_store"})
_TEXT_EXTENSIONS = frozenset({".json", ".gd", ".tscn", ".tres", ".cfg", ".csv", ".txt", ".gdshader"})


@dataclass
class AssetAuditReport:
    """Summary of assets under `game/assets/`."""

    assets_dir: str
    total_files: int = 0
    total_bytes: int = 0
    by_category: dict[str, dict[str, int]] = field(default_factory=dict)
    by_extension: dict[str, dict[str, int]] = field(default_factory=dict)
    largest_files: list[dict[str, object]] = field(default_factory=list)
    unreferenced_candidates: list[dict[str, object]] = field(default_factory=list)
    unreferenced_bytes: int = 0


def _collect_reference_corpus(dirs: list[Path]) -> str:
    chunks: list[str] = []
    for base in dirs:
        if not base.is_dir():
            continue
        for path in sorted(base.rglob("*")):
            if not path.is_file():
                continue
            if path.suffix.lower() not in _TEXT_EXTENSIONS:
                continue
            try:
                chunks.append(path.read_text(encoding="utf-8", errors="ignore"))
            except OSError:
                continue
    return "\n".join(chunks)


def audit_assets(
    root: str | Path,
    *,
    assets_dir: str | Path | None = None,
    data_dir: str | Path | None = None,
    scripts_dir: str | Path | None = None,
    top: int = 15,
) -> AssetAuditReport:
    """Audits asset sizes and flags heuristic unreferenced asset candidates."""
    root = Path(root).resolve()
    assets_root = Path(assets_dir).resolve() if assets_dir else (root / "game" / "assets")
    data_root = Path(data_dir).resolve() if data_dir else (root / "game" / "data")
    scripts_root = Path(scripts_dir).resolve() if scripts_dir else (root / "game")

    report = AssetAuditReport(assets_dir=str(assets_root))
    if not assets_root.is_dir():
        return report

    files: list[tuple[Path, str, int]] = []
    for path in sorted(assets_root.rglob("*")):
        if not path.is_file():
            continue
        if path.name.startswith(".") or path.suffix.lower() in _SKIP_EXTENSIONS:
            continue
        try:
            size = path.stat().st_size
        except OSError:
            continue
        rel = path.relative_to(assets_root).as_posix()
        files.append((path, rel, size))

    report.total_files = len(files)
    report.total_bytes = sum(sz for _, _, sz in files)

    for _path, rel, size in files:
        cat = rel.split("/", 1)[0] if "/" in rel else "(root)"
        ext = Path(rel).suffix.lower() or "(none)"
        c_entry = report.by_category.setdefault(cat, {"files": 0, "bytes": 0})
        c_entry["files"] += 1
        c_entry["bytes"] += size
        e_entry = report.by_extension.setdefault(ext, {"files": 0, "bytes": 0})
        e_entry["files"] += 1
        e_entry["bytes"] += size

    ranked = sorted(files, key=lambda item: (-item[2], item[1]))
    report.largest_files = [
        {"path": rel, "bytes": size}
        for _, rel, size in ranked[: max(0, top)]
    ]

    # Build reference corpus from data + scripts (deduplicating overlapping directories).
    search_dirs: list[Path] = []
    for d in (data_root, scripts_root):
        if d.is_dir() and all(d != prev and not d.is_relative_to(prev) for prev in search_dirs):
            search_dirs.append(d)
    corpus = _collect_reference_corpus(search_dirs)

    if corpus:
        unref: list[dict[str, object]] = []
        unref_bytes = 0
        for path, rel, size in files:
            name = path.name
            stem = path.stem
            if rel in corpus or name in corpus or (len(stem) >= 3 and stem in corpus):
                continue
            unref.append({"path": rel, "bytes": size})
            unref_bytes += size
        unref.sort(key=lambda item: (-int(item["bytes"]), str(item["path"])))
        report.unreferenced_candidates = unref
        report.unreferenced_bytes = unref_bytes

    return report
