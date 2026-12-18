"""Local, content-addressed research and fidelity checks for a real port."""

from __future__ import annotations

import hashlib
import json
from collections import Counter
from functools import cache
from pathlib import Path

from . import proof
from .jsonio import loads

DIRECT = "VERIFIED_DIRECT"
EXPORT = "VERIFIED_EXPORT"
AUTO = "VERIFIED_AUTOMATED"
BY_TYPE = "VERIFIED_BY_TYPE"
OPEN = ("APPROXIMATED", "UNVERIFIED", "UNSUPPORTED")
STATUSES = (DIRECT, EXPORT, AUTO, BY_TYPE, *OPEN)
FIRST_HAND = (DIRECT, EXPORT, AUTO)
VISUAL_STATUSES = (DIRECT, EXPORT)


def write(path: Path, data: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temp = path.with_suffix(".tmp")
    temp.write_text(json.dumps(data, ensure_ascii=False) + "\n", encoding="utf-8")
    temp.replace(path)


def _read(path: Path) -> dict:
    obj = loads(path.read_text(encoding="utf-8"))
    if not isinstance(obj, dict):
        raise ValueError(f"expected an object in {path}")
    return obj


def build_digest(root: Path, artifacts: dict, hashes) -> str:
    """Bind successful checks to the actual project inputs, outputs and environment."""
    artifact_paths = proof.artifacts(root)
    files = [root / name for name in ("project.godot", "export_presets.cfg", "build/port-verify.log")]
    files.extend(root / artifact_paths[name] for name in artifacts)
    files.extend((root / "tools").glob("*.py"))
    files.extend(root / "tools" / name for name in ("pyproject.toml", "uv.lock"))
    for folder in ("addons", "game", "scripts", "tools/vnkit"):
        files.extend((root / folder).rglob("*"))
    digest = hashlib.sha256()
    for path in sorted(files):
        if path.name in (".DS_Store", "PORT_NOTES.md") or "__pycache__" in path.parts:
            continue
        if path.is_file():
            digest.update(path.relative_to(root).as_posix().encode() + b"\0" + bytes.fromhex(hashes(path)))
    return digest.hexdigest()


def _run_status(root, revision, completed_export, selected, hashes):
    run = root / "build/port/run.json"
    receipt = _read(run) if run.is_file() else {}
    if completed_export is None and receipt.get("revision") != revision:
        return False, {}, None
    built = receipt.get("exported") if completed_export is None else completed_export
    artifact_paths = proof.artifacts(root)
    artifacts = {}
    if built:
        for target in selected:
            path = root / artifact_paths[target]
            if not path.is_file() or not path.stat().st_size:
                if completed_export:
                    raise ValueError(f"missing or empty {target} export")
                return False, {}, None
            artifacts[target] = hashes(path)
    actual = {"revision": revision, "digest": build_digest(root, artifacts, hashes),
              "environment": proof.environment(artifacts), "exported": built, "artifacts": artifacts}
    if completed_export is None and actual != receipt:
        return False, {}, None
    return True, artifacts, actual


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
           *, save: bool = False, completed_export: bool | None = None, hashes=None, paths=None) -> dict:
    """Apply only explicitly submitted observations. Never refresh stale records on read."""
    hashes = hashes or proof.Hashes()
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
        return hashes(path)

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
    if incoming.get("revision") != revision or incoming.keys() - {"revision", "research", "units", "platforms"}:
        raise ValueError("record requires current revision and research and/or units")
    platforms = incoming.get("platforms", {})
    additions, updates = incoming.get("research", {}), incoming.get("units", {})
    if not isinstance(additions, dict) or not isinstance(updates, dict) or not isinstance(platforms, dict):
        raise ValueError("invalid record batch")
    if batch and not (additions or updates or platforms):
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
    adopted = proof.adopted_ui(index) if ready else {}
    source_gaps = proof.source_gaps(index, paths or [], ids) if ready else []
    if updates.keys() - ids:
        raise ValueError("unknown unit or stale source_index revision")
    selected = proof.targets(index) if ready else []
    passed, artifacts, receipt = _run_status(root, revision, completed_export, selected, hashes)
    exported = bool(artifacts)
    cases = _read(checks) if ready and checks and checks.is_file() else {}
    observed = proof.observed(root / "build/port-verify.log", cases) if passed else {}
    reports = records.setdefault("platforms", {})
    if not isinstance(reports, dict) or not all(isinstance(v, dict) for v in reports.values()):
        raise ValueError("invalid platform records")
    for target, name in platforms.items():
        if target not in artifacts or not _name(name):
            raise ValueError(f"{target}: need current export and platform report")
        fingerprint(name)
        log = proof.platform_run(_read(root / name), target, artifacts[target])
        if log == name:
            raise ValueError("supply separate platform test log")
        reports[target] = {"sha256": artifacts[target], "files": snapshot([name, log])}
    pending = [t for t in selected if t not in artifacts or reports.get(t, {}).get("sha256") != artifacts[t]
               or not current(reports[t].get("files"))]
    coverage = _read(game / "coverage.json") if ids and (game / "coverage.json").is_file() else {}
    mapped = coverage.get("mapped", {})
    if not isinstance(mapped, dict) or coverage.get("revision") != revision:
        mapped = {}

    @cache
    def case_digest(name):
        return hashlib.sha256(json.dumps(cases[name], sort_keys=True).encode()).hexdigest()

    def related_case(unit):
        target = mapped.get(unit)
        return target[5:] if isinstance(target, str) and target.startswith("case:") else None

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
            fingerprint(comparison)
            doc = _read(root / comparison)
            actual = proof.comparison(doc, unit, research[ref], selected, root=root)
            if comparison == actual:
                raise ValueError(f"{unit}: comparison needs a separate export capture")
            common = ["project.godot", "game/title.tres", "export_presets.cfg"]
            case = related_case(unit)
            row.update(reference=ref, files=snapshot([comparison, actual, *deps, *common]),
                       original=research[ref], platform=doc["platform"],
                       expect=case_digest(case) if case else None)
        elif status == EXPORT:
            spec, inspection = entry.get("source_spec"), entry.get("inspection")
            deps = entry.get("depends")
            if not exported or not checks or not _name(spec) or spec not in reusable:
                raise ValueError(f"{unit}: need current export and reusable source_spec research")
            if not _name(inspection) or inspection in research[spec] or not _names(deps) or not deps:
                raise ValueError(f"{unit}: supply separate inspection file and implementation dependencies")
            fingerprint(inspection)
            doc = _read(root / inspection)
            actual = proof.export_inspection(doc, unit, research[spec], selected, root=root)
            if inspection == actual:
                raise ValueError(f"{unit}: inspection needs a separate export capture")
            common = ["project.godot", "game/title.tres", "export_presets.cfg"]
            case = related_case(unit)
            row.update(source_spec=spec, files=snapshot([inspection, actual, *deps, *common]),
                       original=research[spec], platform=doc["platform"],
                       expect=case_digest(case) if case else None)
        elif status == AUTO:
            case = entry.get("case")
            if not _name(case) or case not in cases:
                raise ValueError(f"{unit}: need a passing named case")
            target = mapped.get(unit)
            if target not in observed.get(case, set()):
                raise ValueError(f"{unit}: case {case!r} did not execute {target!r}")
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
            raise ValueError(f"{unit}: distinctive unit in source_index.direct requires VERIFIED_EXPORT or VERIFIED_DIRECT")
        rows[unit] = row

    results = {}
    reasons = {}
    for unit in sorted(ids):
        entry = rows.get(unit, {})
        if not isinstance(entry, dict):
            raise ValueError(f"{unit}: invalid evidence record")
        status = entry.get("status", "UNVERIFIED")
        valid = entry.get("binding") == binding(unit) and unit in mapped
        if status == DIRECT:
            ref = entry.get("reference")
            if valid:
                if ref not in reusable or research.get(ref) != entry.get("original"):
                    reasons[unit] = "original reference changed"
                elif isinstance(entry.get("files"), dict):
                    stale = [f for f, value in entry["files"].items() if not current({f: value})]
                    if stale:
                        reasons[unit] = "changed or missing: " + ", ".join(stale[:5])
            valid = (valid and _name(ref) and ref in reusable and research[ref] == entry.get("original")
                     and entry.get("platform") in selected and current(entry.get("files")))
            case = related_case(unit)
            if case:
                valid = valid and case in cases and case_digest(case) == entry.get("expect")
        elif status == EXPORT:
            spec = entry.get("source_spec")
            if valid:
                if spec not in reusable or research.get(spec) != entry.get("original"):
                    reasons[unit] = "source_spec research changed"
                elif isinstance(entry.get("files"), dict):
                    stale = [f for f, value in entry["files"].items() if not current({f: value})]
                    if stale:
                        reasons[unit] = "changed or missing: " + ", ".join(stale[:5])
            valid = (valid and _name(spec) and spec in reusable and research[spec] == entry.get("original")
                     and entry.get("platform") in selected and current(entry.get("files")))
            case = related_case(unit)
            if case:
                valid = valid and case in cases and case_digest(case) == entry.get("expect")
        elif status == AUTO:
            case = entry.get("case")
            valid = (valid and _name(case) and mapped[unit] in observed.get(case, set())
                     and case_digest(case) == entry.get("expect"))
        elif status not in (*OPEN, BY_TYPE):
            raise ValueError(f"{unit}: invalid evidence status")
        if status not in OPEN and (not valid or (unit in direct and status not in VISUAL_STATUSES)):
            reasons.setdefault(unit, "recheck mapping, case, observed hits or build" if status == AUTO
                               else "capture inputs, source_spec, mapped expectation or source binding changed")
            status = "UNVERIFIED"
        results[unit] = status

    # A whole case may only substantiate one automatic claim. Use specific
    # executed IR/text targets for additional facts from the same walkthrough.
    claims = Counter(mapped[u] for u, status in results.items() if status == AUTO and related_case(u))
    for unit, status in results.items():
        if status == AUTO and claims[mapped[unit]] > 1:
            results[unit] = "UNVERIFIED"
            reasons[unit] = "multiple automatic claims for " + mapped[unit]
    _resolve_types(results, types, rows, index.get("samples", {}))
    counts = Counter(results.values())
    gaps = [unit for unit, status in results.items() if status in OPEN]
    local_target = proof.local_platform()
    remote_only_pending = bool(
        exported and direct and not gaps and not source_gaps and pending
        and all(t != local_target for t in pending)
    )
    summary = {"revision": revision, "source_index_current": ready, "checks_current": passed,
               "export_current": exported, "reusable": sorted(reusable), "stale": sorted(research.keys() - reusable),
               "counts": {s: counts[s] for s in STATUSES}, "examples_pending": gaps[:10],
               "artifacts": artifacts, "platforms_pending": pending, "direct_required": not direct,
               "adopted_ui": sorted(adopted), "host_capabilities": proof.host_capabilities(selected),
               "remote_only_pending": remote_only_pending,
               "source_gaps": len(source_gaps), "source_gap_examples": source_gaps[:10],
               "complete": bool(exported and direct and not gaps and not pending and not source_gaps)}
    if batch:
        write(ledger, records)
    if save:
        write(folder / "verification_coverage.json", {**summary, "units": results})
        for unit in gaps:
            row = rows.get(unit, {})
            if row.get("status") == BY_TYPE:
                reasons.setdefault(unit, "check group rationale, normal and boundary samples, representative and open units")
            reasons.setdefault(unit, row.get("reason", "missing evidence"))
        write(folder / "unresolved_issues.json", reasons)
    if completed_export is not None:
        write(folder / "run.json", receipt)
    return summary


def _resolve_types(results: dict, types: dict, rows: dict, samples: dict) -> None:
    # Resolve all links against first-hand evidence only. A counterexample
    # suspends inference for the whole variant until it has been investigated.
    invalid = {types[u] for u, s in results.items() if u in types and s in OPEN}
    if not isinstance(samples, dict):
        raise ValueError("source_index.samples must be an object")
    for group in set(types.values()):
        sample = samples.get(group, {})
        if not isinstance(sample, dict) or not _name(sample.get("rationale")):
            invalid.add(group)
            continue
        normal, edge = sample.get("normal"), sample.get("boundary")
        if (normal == edge or any(not _name(u) or types.get(u) != group or results.get(u) not in FIRST_HAND
                                  for u in (normal, edge))):
            invalid.add(group)
    for unit, status in results.items():
        if status == BY_TYPE:
            rep = rows[unit].get("representative")
            if (not _name(rep) or unit not in types or types.get(rep) != types[unit]
                    or results.get(rep) not in FIRST_HAND):
                invalid.add(types.get(unit))
    for unit, status in results.items():
        if status == BY_TYPE and types.get(unit) in invalid:
            results[unit] = "UNVERIFIED"
