"""Local, content-addressed research and fidelity checks for a real port."""

from __future__ import annotations

import hashlib
import json
from collections import Counter
from functools import cache
from pathlib import Path

DIRECT = "VERIFIED_DIRECT"
AUTO = "VERIFIED_AUTOMATED"
BY_TYPE = "VERIFIED_BY_TYPE"
OPEN = ("APPROXIMATED", "UNVERIFIED", "UNSUPPORTED")
STATUSES = (DIRECT, AUTO, BY_TYPE, *OPEN)


def write(path: Path, data: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temp = path.with_suffix(".tmp")
    temp.write_text(json.dumps(data, ensure_ascii=False) + "\n", encoding="utf-8")
    temp.replace(path)


def _read(path: Path) -> dict:
    obj = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(obj, dict):
        raise ValueError(f"expected an object in {path}")
    return obj


def _digest(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def build_digest(root: Path, exported: bool) -> str:
    """Bind successful checks to their actual project inputs, including C/D assets."""
    files = [root / name for name in ("project.godot", "export_presets.cfg", "build/port-verify.log")]
    if exported:
        for name in ("build/macos/VNPortKit.zip", "build/windows/VNPortKit.exe"):
            artifact = root / name
            if not artifact.is_file() or not artifact.stat().st_size:
                return ""
            files.append(artifact)
    files.extend((root / "tools").glob("*.py"))
    files.extend(root / "tools" / name for name in ("pyproject.toml", "uv.lock"))
    for folder in ("addons", "game", "scripts", "tests", "tools/vnkit", "tools/tests"):
        files.extend((root / folder).rglob("*"))
    digest = hashlib.sha256()
    for path in sorted(files):
        if path.name in (".DS_Store", "PORT_NOTES.md") or "__pycache__" in path.parts:
            continue
        if path.is_file():
            digest.update(path.relative_to(root).as_posix().encode() + b"\0" + bytes.fromhex(_digest(path)))
    return digest.hexdigest()


def _run_status(root: Path, revision: str, completed_export: bool | None) -> tuple[bool, bool]:
    run = root / "build/port/run.json"
    if completed_export is not None:
        digest = build_digest(root, completed_export)
        if not digest:
            raise ValueError("missing or empty macOS or Windows export")
        write(run, {"revision": revision, "digest": digest, "exported": completed_export})
        return True, completed_export
    receipt = _read(run) if run.is_file() else {}
    built = receipt.get("exported") is True
    passed = (receipt.get("revision") == revision and bool(receipt.get("digest"))
              and receipt["digest"] == build_digest(root, built))
    return passed, passed and built


def _name(value) -> bool:
    return isinstance(value, str) and bool(value.strip())


def _names(values) -> bool:
    return isinstance(values, list) and all(map(_name, values))


def _groups(index: dict) -> tuple[set, dict, set]:
    ids = index.get("units")
    types = index.get("types", {})
    direct = index.get("direct", [])
    if not _names(ids) or not ids or len(set(ids)) != len(ids):
        raise ValueError("invalid source_index.units")
    units = set(ids)
    if not isinstance(types, dict) or types.keys() - units or not all(map(_name, types.values())):
        raise ValueError("source_index.types must map known units to nonempty variant names")
    if not _names(direct) or set(direct) - units:
        raise ValueError("source_index.direct must list known units")
    return units, types, set(direct)


def review(root: Path, revision: str, checks: Path | None = None, batch: Path | None = None,
           *, save: bool = False, completed_export: bool | None = None) -> dict:
    """Apply only explicitly submitted observations. Never refresh stale records on read."""
    folder = root / "build/port"
    ledger = folder / "records.json"
    records = _read(ledger) if ledger.is_file() else {}
    if records.get("revision") != revision:
        records = {"revision": revision, "research": {}, "units": {}}
    research, rows = records.get("research"), records.get("units")
    if not isinstance(research, dict) or not isinstance(rows, dict):
        raise ValueError("invalid research or units in records.json")

    @cache
    def fingerprint(name: str) -> str:
        path = root / name
        if path.resolve() != path or not path.is_relative_to(root) or path.relative_to(root).as_posix() != name:
            raise ValueError(f"expected a canonical project-relative file: {name}")
        if not path.is_file():
            raise ValueError(f"missing or external evidence file: {name}")
        if not path.stat().st_size:
            raise ValueError(f"empty evidence file: {name}")
        return _digest(path)

    def snapshot(names):
        if not _names(names) or not names:
            raise ValueError("expected a nonempty list of project-relative files")
        return {name: fingerprint(name) for name in names}

    def current(files):
        try:
            return isinstance(files, dict) and bool(files) and all(
                fingerprint(name) == value for name, value in files.items())
        except (ValueError, OSError):
            return False

    incoming = _read(batch) if batch else {"revision": revision}
    if incoming.get("revision") != revision or incoming.keys() - {"revision", "research", "units"}:
        raise ValueError("record requires current revision and research and/or units")
    additions, updates = incoming.get("research", {}), incoming.get("units", {})
    if not isinstance(additions, dict) or not isinstance(updates, dict) or (batch and not (additions or updates)):
        raise ValueError("invalid or empty record batch")
    for key, files in additions.items():
        if not _name(key):
            raise ValueError("empty research id")
        research[key] = snapshot(files)
    reusable = {key for key, files in research.items() if current(files)}

    game = root / "game"
    index = _read(game / "source_index.json") if (game / "source_index.json").is_file() else {}
    ready = index.get("revision") == revision
    ids, types, direct = _groups(index) if ready else (set(), {}, set())
    if updates.keys() - ids:
        raise ValueError("unknown unit or stale source_index revision")
    passed, exported = _run_status(root, revision, completed_export)
    cases = _read(checks) if passed and checks and checks.is_file() else {}
    coverage = _read(game / "coverage.json") if ids and (game / "coverage.json").is_file() else {}
    mapped = coverage.get("mapped", {})
    if not isinstance(mapped, dict) or coverage.get("revision") != revision:
        mapped = {}

    @cache
    def case_digest(name):
        return hashlib.sha256(json.dumps(cases[name], sort_keys=True).encode()).hexdigest()

    def binding(unit):
        return [mapped.get(unit), types.get(unit), unit in direct]

    for unit, entry in updates.items():
        if not isinstance(entry, dict) or entry.get("status") not in STATUSES:
            raise ValueError(f"{unit}: unknown verification status")
        status = entry["status"]
        row = {"status": status, "binding": binding(unit)}
        if status == DIRECT:
            ref, comparison = entry.get("reference"), entry.get("comparison")
            deps = entry.get("depends")
            if not exported or not checks or not _name(ref) or ref not in reusable:
                raise ValueError(f"{unit}: need current export and reusable original reference")
            if not _name(comparison) or comparison in research[ref] or not _names(deps) or not deps:
                raise ValueError(f"{unit}: supply separate comparison file and implementation dependencies")
            common = ["project.godot", "game/title.tres", "export_presets.cfg", checks.relative_to(root).as_posix()]
            row.update(reference=ref, files=snapshot([comparison, *deps, *common]), original=research[ref])
        elif status == AUTO:
            case = entry.get("case")
            if not _name(case) or case not in cases:
                raise ValueError(f"{unit}: need a passing named case")
            target = mapped.get(unit)
            if isinstance(target, str) and target.startswith("case:") and target != "case:" + case:
                raise ValueError(f"{unit}: named case differs from converter mapping")
            row.update(case=case, expect=case_digest(case))
        elif status == BY_TYPE:
            rep = entry.get("representative")
            if not _name(rep) or rep == unit or unit not in types or types.get(rep) != types[unit]:
                raise ValueError(f"{unit}: need another representative of the same source type")
            row.update(representative=rep)
        else:
            if not _name(entry.get("reason")):
                raise ValueError(f"{unit}: record the remaining problem")
            row.update(reason=entry["reason"])
        if unit in direct and status in (AUTO, BY_TYPE):
            raise ValueError(f"{unit}: source index requires direct comparison")
        rows[unit] = row

    results = {}
    for unit in sorted(ids):
        entry = rows.get(unit, {})
        if not isinstance(entry, dict):
            raise ValueError(f"{unit}: invalid evidence record")
        status = entry.get("status", "UNVERIFIED")
        valid = entry.get("binding") == binding(unit) and unit in mapped
        if status == DIRECT:
            ref = entry.get("reference")
            valid = (valid and _name(ref) and ref in reusable and research[ref] == entry.get("original")
                     and current(entry.get("files")))
        elif status == AUTO:
            case = entry.get("case")
            valid = valid and _name(case) and case in cases and case_digest(case) == entry.get("expect")
        elif status not in (*OPEN, BY_TYPE):
            raise ValueError(f"{unit}: invalid evidence status")
        if status not in OPEN and (not valid or (unit in direct and status != DIRECT)):
            status = "UNVERIFIED"
        results[unit] = status

    _resolve_types(results, types, rows)
    counts = Counter(results.values())
    gaps = [unit for unit, status in results.items() if status in OPEN]
    summary = {"revision": revision, "source_index_current": ready, "checks_current": passed,
               "export_current": exported, "reusable": sorted(reusable), "stale": sorted(research.keys() - reusable),
               "counts": {s: counts[s] for s in STATUSES}, "examples_pending": gaps[:10],
               "complete": bool(exported and ids and not gaps)}
    if batch:
        write(ledger, records)
    if save:
        write(folder / "verification_coverage.json", {**summary, "units": results})
        write(folder / "unresolved_issues.json", {u: rows.get(u, {}).get("reason", "missing or stale evidence")
                                                 for u in gaps})
    return summary


def _resolve_types(results: dict, types: dict, rows: dict) -> None:
    # Resolve all links against first-hand evidence only. A counterexample
    # suspends inference for the whole variant until it has been investigated.
    invalid = {types[u] for u, s in results.items() if u in types and s in OPEN}
    for unit, status in results.items():
        if status == BY_TYPE:
            rep = rows[unit].get("representative")
            if (not _name(rep) or unit not in types or types.get(rep) != types[unit]
                    or results.get(rep) not in (DIRECT, AUTO)):
                invalid.add(types.get(unit))
    for unit, status in results.items():
        if status == BY_TYPE and types.get(unit) in invalid:
            results[unit] = "UNVERIFIED"
