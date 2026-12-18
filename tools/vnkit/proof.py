"""Private smoke trace, export and comparison evidence for the port workflow."""

import hashlib
import os
import platform
import subprocess
from pathlib import Path

from .jsonio import loads

ARTIFACTS = {"macos": "build/macos/VNPortKit.zip", "windows": "build/windows/VNPortKit.exe"}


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


def environment(artifacts):
    system = platform.system()
    info = {"python": platform.python_version(), "system": system, "arch": platform.machine(),
            "godot": subprocess.check_output(["godot", "--version"], text=True, timeout=15).strip()}
    if artifacts:
        base = Path(os.environ.get("XDG_DATA_HOME", Path.home() / ".local/share")) / "godot"
        if system == "Darwin":
            base = Path.home() / "Library/Application Support/Godot"
        elif system == "Windows":
            base = Path(os.environ.get("APPDATA", Path.home() / "AppData/Roaming")) / "Godot"
        templates = base / "export_templates/4.7.2.stable"
        names = {"macos": "macos.zip", "windows": "windows_release_x86_64.exe"}
        for target in artifacts:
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


def comparison(doc, unit, references, selected):
    if (doc.get("unit") != unit or doc.get("result") != "PASS" or doc.get("differences") != []
            or doc.get("platform") not in selected
            or not _fields(doc, ("checkpoint", "locale", "reference", "actual"))
            or doc["reference"] not in references or doc["actual"] in references
            or not isinstance(doc.get("inputs"), list)):
        raise ValueError(f"{unit}: need structured PASS comparison, checkpoint, inputs and distinct captures")
    return doc["actual"]


def platform_run(doc, target, digest):
    if (doc.get("platform") != target or doc.get("sha256") != digest
            or doc.get("result") != "PASS" or doc.get("native") is not True
            or doc.get("isolated") is not True or not _fields(doc, ("os", "locale", "log"))):
        raise ValueError(f"{target}: need native isolated PASS report for current artifact")
    return doc["log"]
