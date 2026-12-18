"""Private smoke trace, export and comparison evidence for the port workflow."""

from __future__ import annotations

import hashlib
import os
import platform
import re
import subprocess
from pathlib import Path

from . import imagediff
from .jsonio import loads

ARTIFACTS = {"macos": "build/macos/VNPortKit.zip", "windows": "build/windows/VNPortKit.exe"}
_PRESET_TARGETS = {"macOS": "macos", "Windows Desktop": "windows"}


def artifacts(root: Path | None = None) -> dict[str, str]:
    """Resolves export artifact paths from `export_presets.cfg`, falling back to defaults."""
    resolved = dict(ARTIFACTS)
    if root is None:
        return resolved
    presets = root / "export_presets.cfg"
    if not presets.is_file():
        return resolved
    section = ""
    current_name = ""
    current_path = ""

    def flush() -> None:
        target = _PRESET_TARGETS.get(current_name)
        if target and current_path:
            resolved[target] = current_path

    for raw in presets.read_text(encoding="utf-8", errors="replace").splitlines():
        line = raw.strip()
        if line.startswith("[") and line.endswith("]"):
            if section.startswith("[preset.") and not section.endswith(".options]"):
                flush()
            section = line
            current_name = ""
            current_path = ""
            continue
        if not (section.startswith("[preset.") and not section.endswith(".options]")):
            continue
        key, sep, value = line.partition("=")
        if not sep:
            continue
        k = key.strip()
        v = value.strip()
        if len(v) >= 2 and v[0] == '"' and v[-1] == '"':
            v = v[1:-1]
        if k == "name":
            current_name = v
        elif k == "export_path":
            current_path = v
    if section.startswith("[preset.") and not section.endswith(".options]"):
        flush()
    return resolved


def targets(index):
    selected = index.get("targets", list(ARTIFACTS))
    if (not isinstance(selected, list) or not selected or any(t not in tuple(ARTIFACTS) for t in selected)
            or len(set(selected)) != len(selected)):
        raise ValueError("source_index.targets must list distinct macos and/or windows")
    return selected


def source_gaps(index, paths, ids):
    """Require an independent disposition for each file and provenance for every unit."""
    files = index.get("files", {})
    if not isinstance(files, dict):
        raise ValueError("source_index.files must be an object")
    gaps = sorted(set(paths) ^ files.keys())
    covered = set()
    for name, value in files.items():
        if isinstance(value, dict) and _fields(value, ("excluded",)):
            continue
        if (not isinstance(value, list) or not value
                or any(not isinstance(u, str) or u not in ids for u in value)):
            gaps.append(name)
        else:
            covered.update(value)
    return gaps + ["unit:" + u for u in sorted(ids - covered)]


def _template_version_dir(godot_version: str) -> str:
    match = re.match(r"^(\d+\.\d+(?:\.\d+)?)\.([A-Za-z0-9_-]+)", godot_version.strip())
    if match:
        return f"{match.group(1)}.{match.group(2)}"
    plain = re.match(r"^(\d+\.\d+(?:\.\d+)?)$", godot_version.strip())
    if plain:
        return f"{plain.group(1)}.stable"
    return "4.7.2.stable"


def environment(target_artifacts):
    system = platform.system()
    godot_ver = subprocess.check_output(["godot", "--version"], text=True, timeout=15).strip()
    info = {"python": platform.python_version(), "system": system, "arch": platform.machine(),
            "godot": godot_ver}
    if target_artifacts:
        base = Path(os.environ.get("XDG_DATA_HOME", Path.home() / ".local/share")) / "godot"
        if system == "Darwin":
            base = Path.home() / "Library/Application Support/Godot"
        elif system == "Windows":
            base = Path(os.environ.get("APPDATA", Path.home() / "AppData/Roaming")) / "Godot"
        templates = base / "export_templates" / _template_version_dir(godot_ver)
        names = {"macos": "macos.zip", "windows": "windows_release_x86_64.exe"}
        for target in target_artifacts:
            path = templates / names[target]
            if path.is_file():
                stat = path.stat()
                info[target] = [stat.st_size, stat.st_mtime_ns, stat.st_ctime_ns]
    return info


class Hashes:
    """Stat cache for interactive inspection only. Release runs start empty."""

    def __init__(self, cache_path=None):
        self.records = {}
        if cache_path and cache_path.is_file():
            try:
                data = loads(cache_path.read_bytes())
                if isinstance(data, dict):
                    self.records = data
            except ValueError:
                pass

    def __call__(self, path: Path):
        stat = path.stat()
        key = str(path)
        stamp = [stat.st_dev, stat.st_ino, stat.st_size, stat.st_mtime_ns, stat.st_ctime_ns]
        prior = self.records.get(key)
        if (isinstance(prior, list) and len(prior) == 2 and prior[0] == stamp and isinstance(prior[1], str)
                and len(prior[1]) == 64 and all(c in "0123456789abcdef" for c in prior[1])):
            return prior[1]
        with path.open("rb") as stream:
            digest = hashlib.file_digest(stream, "sha256").hexdigest()
        self.records[key] = [stamp, digest]
        return digest


def observed(log: Path, cases: dict) -> dict:
    hits = {}
    with log.open(encoding="utf-8", errors="replace") as stream:
        for line in stream:
            if not line.startswith("VNKit coverage: "):
                continue
            item = loads(line.removeprefix("VNKit coverage: "))
            if not isinstance(item, dict) or not isinstance(item.get("case"), str):
                raise ValueError("malformed smoke trace")
            case, values = item["case"], item.get("hits")
            if (case in hits or not isinstance(values, list)
                    or not all(isinstance(v, str) and v.startswith(("ir:", "text:")) for v in values)):
                raise ValueError(f"duplicate or invalid smoke trace: {case}")
            hits[case] = set(values) | {"case:" + case}
    if hits.keys() != cases.keys():
        raise ValueError("smoke trace case set differs from checks")
    return hits


def _fields(doc, keys):
    return all(isinstance(doc.get(k), str) and doc[k].strip() for k in keys)


def comparison(doc, unit, references, selected, root: Path | None = None):
    if (doc.get("unit") != unit or doc.get("result") != "PASS" or doc.get("differences") != []
            or doc.get("platform") not in selected
            or not _fields(doc, ("checkpoint", "locale", "reference", "actual"))
            or doc["reference"] not in references or doc["actual"] in references
            or not isinstance(doc.get("inputs"), list)):
        raise ValueError(f"{unit}: need structured PASS comparison, checkpoint, inputs and distinct captures")
    if root is not None:
        ref_path = root / doc["reference"]
        act_path = root / doc["actual"]
        if ref_path.is_file() and act_path.is_file() and imagediff.is_png(ref_path) and imagediff.is_png(act_path):
            tolerance = int(doc.get("pixel_tolerance", 0))
            metrics = imagediff.compare_png(ref_path, act_path, pixel_tolerance=tolerance)
            if not metrics["dimensions_match"] and not doc.get("allow_resize", False):
                raise ValueError(
                    f"{unit}: PNG dimensions mismatch ({metrics['width']}x{metrics['height']} vs "
                    f"{metrics['actual_width']}x{metrics['actual_height']})"
                )
            max_mae = doc.get("max_mae")
            if max_mae is not None and metrics["mae"] is not None and metrics["mae"] > float(max_mae):
                raise ValueError(f"{unit}: PNG MAE {metrics['mae']} exceeds max_mae {max_mae}")
            max_diff_ratio = doc.get("max_diff_ratio")
            if (max_diff_ratio is not None and metrics["diff_ratio"] is not None
                    and metrics["diff_ratio"] > float(max_diff_ratio)):
                raise ValueError(
                    f"{unit}: PNG diff_ratio {metrics['diff_ratio']} exceeds max_diff_ratio {max_diff_ratio}"
                )
    return doc["actual"]


def platform_run(doc, target, digest):
    if (doc.get("platform") != target or doc.get("sha256") != digest
            or doc.get("result") != "PASS" or doc.get("native") is not True
            or doc.get("isolated") is not True or not _fields(doc, ("os", "locale", "log"))):
        raise ValueError(f"{target}: need native isolated PASS report for current artifact")
    return doc["log"]
