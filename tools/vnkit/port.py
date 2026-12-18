"""Local agent workflow. Original files are hashed as data, never executed."""

from __future__ import annotations

import hashlib
import json
import os
import platform
import re
import shutil
import signal
import subprocess
import sys
import time
from collections import Counter
from dataclasses import asdict
from pathlib import Path

from . import audit, evidence, imagediff, proof
from .jsonio import loads

_NON_GAMEPLAY_SUFFIXES = frozenset({
    ".dll", ".ico", ".url", ".lnk", ".txt", ".md", ".pdf", ".html", ".htm", ".chm", ".log", ".ini",
})
_NON_GAMEPLAY_NAMES = re.compile(r"^(?:unins\d*|uninstall|setup|install|readme|license|manual|changelog)", re.IGNORECASE)


def _is_obvious_non_gameplay(rel_path: str) -> bool:
    p = Path(rel_path)
    return p.suffix.lower() in _NON_GAMEPLAY_SUFFIXES or bool(_NON_GAMEPLAY_NAMES.match(p.stem))


def _safe_slug(value: str) -> str:
    slug = re.sub(r"[^A-Za-z0-9_.-]+", "_", value).strip("_.-")
    return slug or "unit"


def _kit_digest(root: Path, hashes) -> str:
    digest = hashlib.sha256()
    paths: list[Path] = []
    for rel in ("scripts/verify.sh", "scripts/check_godot.py", "tools/pyproject.toml", "tools/uv.lock"):
        p = root / rel
        if p.is_file():
            paths.append(p)
    for folder in ("addons/vnkit", "tools/vnkit"):
        base = root / folder
        if base.is_dir():
            paths.extend(base.rglob("*"))
    for path in sorted(paths):
        if path.name == ".DS_Store" or "__pycache__" in path.parts or not path.is_file():
            continue
        digest.update(path.relative_to(root).as_posix().encode() + b"\0" + bytes.fromhex(hashes(path)))
    return digest.hexdigest()


def inventory(root: Path, hashes=None, *, paths=None) -> dict:
    hashes = hashes or proof.Hashes()
    source = root / "original"
    digest = hashlib.sha256()
    extensions = Counter()
    size = 0
    for path in sorted(source.rglob("*")):
        name = path.relative_to(source).as_posix()
        if name in {"README.md", ".gdignore", ".gitignore"} or path.name == ".DS_Store":
            continue
        if path.is_symlink():
            raise ValueError(f"original contains a symlink: {name}")
        if not path.is_file():
            continue
        digest.update(name.encode("utf-8") + b"\0" + bytes.fromhex(hashes(path)))
        if paths is not None:
            paths.append(name)
        extensions[path.suffix.lower() or "(none)"] += 1
        size += path.stat().st_size
    return {"revision": digest.hexdigest(), "files": sum(extensions.values()),
            "bytes": size, "extensions": dict(extensions)}


def init_index(root: Path, *, targets: list[str] | None = None, force: bool = False) -> dict:
    """Scaffolds `game/source_index.json` from `original/` to eliminate file-list boilerplate."""
    root = root.resolve()
    index_path = root / "game/source_index.json"
    if index_path.exists() and not force:
        raise ValueError("game/source_index.json already exists; use --sync-files or --force")
    paths: list[str] = []
    src = inventory(root, proof.Hashes(root / "build/port/hashes.json"), paths=paths)
    if not src["files"]:
        raise ValueError("Place original game files under original/ before initializing source_index.json")
    selected = targets if targets is not None else list(proof.ARTIFACTS)
    proof.targets({"targets": selected})
    files: dict[str, object] = {}
    excluded_count = 0
    for rel in paths:
        if _is_obvious_non_gameplay(rel):
            files[rel] = {"excluded": "Non-gameplay runtime/installer/doc file (review)"}
            excluded_count += 1
        else:
            files[rel] = ["title"]
    if excluded_count == len(paths) and paths:
        files[paths[0]] = ["title"]
        excluded_count -= 1
    doc = {
        "revision": src["revision"],
        "targets": selected,
        "units": ["title"],
        "direct": ["title"],
        "files": files,
        "types": {},
        "samples": {},
        "adopted_ui": {},
    }
    index_path.parent.mkdir(parents=True, exist_ok=True)
    index_path.write_text(json.dumps(doc, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return {
        "ok": True,
        "stage": "initialized",
        "path": "game/source_index.json",
        "revision": src["revision"],
        "targets": selected,
        "host_capabilities": proof.host_capabilities(selected),
        "files_total": len(paths),
        "files_excluded_draft": excluded_count,
        "next_action": "review_source_index_add_distinctive_menus_to_direct_and_prototype_converter",
        "next_command": "uv run --project tools vnkit port --converter tools/build_<title>.py --preview",
    }


def sync_files(root: Path) -> dict:
    """Reconciles `game/source_index.json` files and revision while preserving unit definitions."""
    root = root.resolve()
    index_path = root / "game/source_index.json"
    if not index_path.is_file():
        raise ValueError("game/source_index.json not found; run --init-index first")
    doc = loads(index_path.read_text(encoding="utf-8"))
    if not isinstance(doc, dict):
        raise ValueError("game/source_index.json must be a JSON object")
    paths: list[str] = []
    src = inventory(root, proof.Hashes(root / "build/port/hashes.json"), paths=paths)
    if not src["files"]:
        raise ValueError("original/ contains no game files")
    units = doc.get("units")
    fallback_unit = units[0] if isinstance(units, list) and units and isinstance(units[0], str) else "title"
    old_files = doc.get("files", {}) if isinstance(doc.get("files"), dict) else {}
    current_set = set(paths)
    removed = sorted(k for k in old_files if k not in current_set)
    added: list[str] = []
    new_files: dict[str, object] = {}
    for rel in paths:
        if rel in old_files:
            new_files[rel] = old_files[rel]
        else:
            added.append(rel)
            if _is_obvious_non_gameplay(rel):
                new_files[rel] = {"excluded": "Non-gameplay runtime/installer/doc file (review)"}
            else:
                new_files[rel] = [fallback_unit]
    doc["revision"] = src["revision"]
    doc["files"] = new_files
    index_path.write_text(json.dumps(doc, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    selected = proof.targets(doc)
    return {
        "ok": True,
        "stage": "synced",
        "path": "game/source_index.json",
        "revision": src["revision"],
        "added": added,
        "removed": removed,
        "host_capabilities": proof.host_capabilities(selected),
        "next_action": "review_added_files_and_run_port_workflow",
    }


def check_coverage(root: Path, revision: str, config: dict, *, preview=False) -> list[str]:
    """Compare the original observations to converter mappings and observed cases."""
    errors: list[str] = []
    folder = root / "game"
    source = audit._load_json(folder / "source_index.json", errors, "source_index")
    output = audit._load_json(folder / "coverage.json", errors, "coverage")
    checks = audit._resource(root, config.get("checks_path", ""), ".json")
    if checks is None:
        errors.append("release requires checks_path with original observations")
        return errors
    cases = audit._load_json(checks, errors, "checks")
    if not all(isinstance(obj, dict) for obj in (source, output, cases)):
        return errors or ["expected source_index, coverage and checks objects"]
    for name, obj in (("source_index", source), ("coverage", output)):
        if obj.get("revision") != revision:
            errors.append(f"{name}: original revision mismatch")
    expected = source.get("units")
    mapped = output.get("mapped")
    if not isinstance(expected, list) or not expected or not all(isinstance(k, str) and k.strip() for k in expected):
        return errors + ["source_index.units must list non-empty, stable source identifiers"]
    proof.targets(source)
    proof.adopted_ui(source)
    if not isinstance(mapped, dict) or len(expected) != len(set(expected)):
        return errors + ["duplicate source IDs or missing coverage.mapped"]
    missing = set(expected) - mapped.keys()
    extra = mapped.keys() - set(expected)
    if preview:
        gaps = []
        for key in ("unsupported", "unresolved"):
            items = output.get(key)
            if not isinstance(items, list) or not all(isinstance(u, str) for u in items):
                return errors + [f"coverage.{key} must list unit IDs"]
            gaps.extend(items)
        if len(set(gaps)) != len(gaps) or set(gaps) != missing:
            errors.append("preview must declare every unmapped unit exactly once")
        missing = set()
    if missing or extra:
        errors.append(f"coverage: missing {len(missing)} {sorted(missing)[:8]}, extra {len(extra)} {sorted(extra)[:8]}")
    if not preview and (output.get("unsupported") != [] or output.get("unresolved") != []):
        errors.append("coverage: unsupported and unresolved must both be empty arrays")
    # Each mapping names a concrete, observable destination (`case:`, `obs:`, `hit:`, or A/B `ir:`/`text:`).
    targets: set[str] = set()
    for case_name, case_obj in cases.items():
        targets.add("case:" + case_name)
        if isinstance(case_obj, dict) and isinstance(case_obj.get("expect"), dict):
            for obs_key in case_obj["expect"]:
                targets.add(f"obs:{case_name}:{obs_key}")
    if config.get("port_mode", "A") in ("A", "B"):
        data = audit._resource(root, config.get("data_root", "res://game/data"))
        if data is None:
            return errors + ["invalid data_root"]
        for file in (data / "scripts").glob("*.vns"):
            for index, ins in enumerate(loads(file.read_text(encoding="utf-8"))["instructions"]):
                targets.add(f"ir:{file.stem}:{index}")
                for _, text_id in audit._referenced_texts(ins):
                    targets.add("text:" + text_id)
    bad = [
        key for key, value in mapped.items()
        if not isinstance(value, str)
        or (value not in targets and not (value.startswith("hit:") and bool(value[4:].strip())))
    ]
    if bad:
        errors.append(f"coverage: {len(bad)} unknown targets for {bad[:8]}")
    return errors


def _build_hints(root: Path, result: dict) -> list[dict]:
    """Produces actionable remediation hints for failed or pending port stages."""
    hints: list[dict] = []
    stage = result.get("stage", "")
    ev = result.get("evidence", {}) if isinstance(result.get("evidence"), dict) else {}
    errors_joined = " ".join(str(e) for e in result.get("errors", []))

    if stage == "needs_original":
        hints.append({
            "issue": "no_original_files",
            "file": "original/",
            "detail": "Place the original game files under original/ before inspecting or porting.",
            "command": "uv run --project tools vnkit port --init-index",
        })
    if "source_index" in errors_joined or ev.get("source_gaps"):
        hints.append({
            "issue": "source_index_out_of_sync",
            "file": "game/source_index.json",
            "detail": "Initialize or reconcile original/ files with source_index.json without hand-writing every path.",
            "command": (
                "uv run --project tools vnkit port --sync-files"
                if (root / "game/source_index.json").is_file()
                else "uv run --project tools vnkit port --init-index"
            ),
        })
    if ev.get("examples_pending"):
        issues_path = root / "build/port/unresolved_issues.json"
        issues = loads(issues_path.read_text(encoding="utf-8")) if issues_path.is_file() else {}
        if any("multiple automatic claims" in str(v) for v in issues.values()):
            hints.append({
                "issue": "multiple_case_claims",
                "file": "game/coverage.json",
                "detail": "Each whole case:<name> justifies one automatic unit; map additional units to obs:<case>:<key>, hit:<id>, ir:<script>:<pc>, or text:<id>.",
                "command": "uv run --project tools vnkit port --status",
            })
        if not ev.get("export_current"):
            hints.append({
                "issue": "export_required_for_visual_verification",
                "file": "build/",
                "detail": "Run the converter with --export before capturing and recording visual checks.",
                "command": "uv run --project tools vnkit port --converter tools/build_<title>.py --export",
            })
        else:
            first_unit = ev["examples_pending"][0]
            hints.append({
                "issue": "pending_unit_evidence",
                "file": "build/port/unresolved_issues.json",
                "detail": f"Verify pending unit '{first_unit}'. For distinctive screens/menus, capture real GPU PNGs with scripts/capture.sh and record with --verify-capture.",
                "command": (
                    f"./scripts/capture.sh --out build/port/captures && "
                    f"uv run --project tools vnkit port --verify-capture --unit {first_unit} "
                    f"--source-spec <research_id> --actual build/port/captures/title.png "
                    f"--checkpoint startup --platform {proof.local_platform() or 'macos'} --locale ja "
                    f"--preserved \"<trait>\" --depends game/title.tres"
                ),
            })
    if ev.get("remote_only_pending"):
        remote = ", ".join(ev.get("platforms_pending", []))
        hints.append({
            "issue": "remote_native_platform_pending",
            "file": "build/port/",
            "detail": (
                f"All units and local host checks passed. Remaining native verification requires a real {remote} machine "
                "(do not use Wine to fake native runs). Hand off as partial or register the remote run log with --record-platform."
            ),
            "command": f"uv run --project tools vnkit port --record-platform {ev['platforms_pending'][0]} --log build/port/{ev['platforms_pending'][0]}-smoke.log",
        })
    elif ev.get("platforms_pending") and ev.get("export_current"):
        local = proof.local_platform()
        if local and local in ev["platforms_pending"]:
            hints.append({
                "issue": "local_platform_run_pending",
                "file": "build/",
                "detail": f"Register your isolated native {local} execution log against the current export.",
                "command": f"uv run --project tools vnkit port --record-platform {local} --log build/port/{local}-smoke.log",
            })
    return hints


def verify_capture(
    root: Path,
    *,
    unit: str,
    source_spec: str,
    actual: str,
    checkpoint: str,
    platform_name: str,
    locale: str,
    preserved: list[str],
    depends: list[str],
    allow_uniform: bool = False,
) -> dict:
    """One-shot `VERIFIED_EXPORT` check + report write + batch registration."""
    root = root.resolve()
    act_path = root / actual
    if not act_path.is_file():
        raise ValueError(f"actual capture file not found: {actual}")
    metrics = imagediff.inspect_png(act_path) if (act_path.suffix.lower() == ".png" or imagediff.is_png(act_path)) else None
    if metrics and metrics["is_blank"] and not allow_uniform:
        raise ValueError(f"{unit}: exported capture {actual} appears blank or uniform ({metrics['width']}x{metrics['height']})")
    paths: list[str] = []
    src = inventory(root, proof.Hashes(root / "build/port/hashes.json"), paths=paths)
    if not src["files"]:
        raise ValueError("original/ contains no game files")
    revision = src["revision"]
    report_rel = f"build/port/inspect-{_safe_slug(unit)}.json"
    report_doc: dict = {
        "unit": unit,
        "platform": platform_name,
        "locale": locale,
        "checkpoint": checkpoint,
        "actual": actual,
        "preserved_traits": [t.strip() for t in preserved if t.strip()],
        "issues": [],
        "result": "PASS",
    }
    if allow_uniform:
        report_doc["allow_uniform"] = True
    if metrics is not None:
        report_doc["metrics"] = metrics
    evidence.write(root / report_rel, report_doc)
    batch_rel = f"build/port/batch-inspect-{_safe_slug(unit)}.json"
    evidence.write(root / batch_rel, {
        "revision": revision,
        "units": {
            unit: {
                "status": evidence.EXPORT,
                "source_spec": source_spec,
                "inspection": report_rel,
                "depends": depends,
            }
        },
    })
    res = workflow(root, record=batch_rel)
    res["inspection_report"] = report_rel
    if metrics is not None:
        res["capture_metrics"] = metrics
    return res


def record_compare(
    root: Path,
    *,
    unit: str,
    reference: str,
    ref_image: str,
    actual: str,
    checkpoint: str,
    platform_name: str,
    locale: str,
    depends: list[str],
    inputs: list[str] | None = None,
    max_mae: float | None = None,
    max_diff_ratio: float | None = None,
    pixel_tolerance: int = 0,
    diff_out: str | None = None,
    allow_resize: bool = False,
) -> dict:
    """One-shot `VERIFIED_DIRECT` PNG diff + comparison report + batch registration."""
    root = root.resolve()
    ref_path = root / ref_image
    act_path = root / actual
    if not ref_path.is_file() or not act_path.is_file():
        raise ValueError("reference and actual capture files must both exist under project root")
    metrics = None
    if imagediff.is_png(ref_path) and imagediff.is_png(act_path):
        diff_path = root / diff_out if diff_out else None
        metrics = imagediff.compare_png(ref_path, act_path, pixel_tolerance=pixel_tolerance, diff_out=diff_path)
    paths: list[str] = []
    src = inventory(root, proof.Hashes(root / "build/port/hashes.json"), paths=paths)
    if not src["files"]:
        raise ValueError("original/ contains no game files")
    revision = src["revision"]
    report_rel = f"build/port/compare-{_safe_slug(unit)}.json"
    report_doc: dict = {
        "unit": unit,
        "platform": platform_name,
        "locale": locale,
        "checkpoint": checkpoint,
        "inputs": list(inputs or []),
        "reference": ref_image,
        "actual": actual,
        "differences": [],
        "result": "PASS",
    }
    if pixel_tolerance:
        report_doc["pixel_tolerance"] = pixel_tolerance
    if max_mae is not None:
        report_doc["max_mae"] = max_mae
    if max_diff_ratio is not None:
        report_doc["max_diff_ratio"] = max_diff_ratio
    if allow_resize:
        report_doc["allow_resize"] = True
    if metrics is not None:
        report_doc["metrics"] = metrics
    evidence.write(root / report_rel, report_doc)
    batch_rel = f"build/port/batch-compare-{_safe_slug(unit)}.json"
    evidence.write(root / batch_rel, {
        "revision": revision,
        "units": {
            unit: {
                "status": evidence.DIRECT,
                "reference": reference,
                "comparison": report_rel,
                "depends": depends,
            }
        },
    })
    res = workflow(root, record=batch_rel)
    res["comparison_report"] = report_rel
    if metrics is not None:
        res["compare_metrics"] = metrics
    return res


def record_platform(
    root: Path,
    *,
    target: str,
    log: str,
    os_name: str | None = None,
    locale: str = "ja",
) -> dict:
    """One-shot platform native isolated run registration bound to current artifact SHA-256."""
    root = root.resolve()
    if target not in proof.ARTIFACTS:
        raise ValueError(f"unknown platform target: {target!r} (expected macos or windows)")
    hashes = proof.Hashes(root / "build/port/hashes.json")
    paths: list[str] = []
    src = inventory(root, hashes, paths=paths)
    if not src["files"]:
        raise ValueError("original/ contains no game files")
    revision = src["revision"]
    config_path = root / "game/title.tres"
    config = audit.parse_tres_resource(config_path) if config_path.exists() else {}
    checks = audit._resource(root, config.get("checks_path"), ".json")
    summary = evidence.review(root, revision, checks, save=False, hashes=hashes, paths=paths)
    digest = summary.get("artifacts", {}).get(target)
    if not digest:
        raise ValueError(f"{target}: no current exported artifact; run vnkit port --converter ... --export first")
    report_rel = f"build/port/platform-{target}.json"
    evidence.write(root / report_rel, {
        "platform": target,
        "os": os_name or f"{platform.system()} {platform.release()}",
        "locale": locale,
        "native": True,
        "isolated": True,
        "result": "PASS",
        "sha256": digest,
        "log": log,
    })
    batch_rel = f"build/port/batch-platform-{target}.json"
    evidence.write(root / batch_rel, {"revision": revision, "platforms": {target: report_rel}})
    res = workflow(root, record=batch_rel)
    res["platform_report"] = report_rel
    return res


def port_status(root: Path) -> dict:
    """Read-only single-command dashboard summarizing port progress and the next command."""
    root = root.resolve()
    hashes = proof.Hashes(root / "build/port/hashes.json")
    paths: list[str] = []
    src = inventory(root, hashes, paths=paths)
    if not src["files"]:
        out = {
            "ok": False,
            "stage": "needs_original",
            "source": src,
            "host_capabilities": proof.host_capabilities(),
            "next_action": "request_original_files",
            "next_command": "Place original game files under original/ and run: uv run --project tools vnkit port --init-index",
        }
        out["hints"] = _build_hints(root, out)
        return out
    revision = src["revision"]
    config_path = root / "game/title.tres"
    config = audit.parse_tres_resource(config_path) if config_path.exists() else {}
    checks = audit._resource(root, config.get("checks_path"), ".json")
    ev = evidence.review(root, revision, checks, save=False, hashes=hashes, paths=paths)
    index_exists = (root / "game/source_index.json").is_file()
    if ev["complete"]:
        next_action = "run_fidelity_audit_and_confirm_target_platform_behavior"
        next_command = "uv run --project tools vnkit audit --fidelity --json"
    elif not index_exists:
        next_action = "initialize_source_index"
        next_command = "uv run --project tools vnkit port --init-index"
    elif not ev["source_index_current"] or ev["source_gaps"]:
        next_action = "reconcile_original_files_with_source_index"
        next_command = "uv run --project tools vnkit port --sync-files"
    elif not ev["export_current"]:
        next_action = "build_and_export_port"
        next_command = "uv run --project tools vnkit port --converter tools/build_<title>.py --export"
    elif ev["examples_pending"]:
        next_action = "verify_pending_units"
        next_command = "./scripts/capture.sh --out build/port/captures"
    elif ev["remote_only_pending"]:
        next_action = "handoff_partial_pending_remote_native_runs"
        next_command = (
            f"Run exported artifact natively on {', '.join(ev['platforms_pending'])} and record with: "
            f"uv run --project tools vnkit port --record-platform {ev['platforms_pending'][0]} --log <log>"
        )
    else:
        next_action = "record_local_native_platform_run"
        first_plat = ev["platforms_pending"][0]
        next_command = f"uv run --project tools vnkit port --record-platform {first_plat} --log build/port/{first_plat}-smoke.log"
    out = {
        "ok": True,
        "stage": "complete" if ev["complete"] else "in_progress",
        "source": src,
        "source_index_exists": index_exists,
        "checks_exists": bool(checks and checks.is_file()),
        "evidence": ev,
        "host_capabilities": ev.get("host_capabilities", proof.host_capabilities()),
        "next_action": next_action,
        "next_command": next_command,
    }
    out["hints"] = _build_hints(root, out)
    return out


def workflow(root: Path, converter: str | None = None, export: bool = False,
             record: str | None = None, *, preview=False, case=None, idle_timeout=1800,
             full_verify: bool = False) -> dict:
    root = root.resolve()
    build = root / "build"
    build.mkdir(exist_ok=True)
    state = build / "port-state.json"
    log = build / "port-history.jsonl"
    result = {"ok": False, "stage": "inspect", "errors": [], "completed": [],
              "python": sys.version.split()[0], "tools": {k: shutil.which(k) for k in ("uv", "godot", "bash")},
              "host_capabilities": proof.host_capabilities()}

    folder = build / "port"
    cache_path = folder / "hashes.json"
    kit_receipt_path = folder / "kit-verified.json"
    interactive = not converter or preview
    hashes = proof.Hashes(cache_path if interactive else None)

    def save():
        text = json.dumps(result, ensure_ascii=False)
        tmp = state.with_suffix(".tmp")
        tmp.write_text(text + "\n", encoding="utf-8")
        tmp.replace(state)
        with log.open("a", encoding="utf-8") as stream:
            stream.write(text + "\n")

    def execute(stage, args):
        result["stage"] = stage
        result["log"] = f"build/port-{stage}.log"
        save()
        path = root / result["log"]
        with path.open("w", encoding="utf-8") as stream:
            env = {**os.environ, "PORT_SOURCE_REVISION": result["source"]["revision"],
                   "PYTHONUNBUFFERED": "1", "PORT_TARGETS": " ".join(result.get("targets", list(proof.ARTIFACTS))),
                   "PORT_PREVIEW": "1" if preview else "0", "PORT_CASE": case or ""}
            with subprocess.Popen(args, cwd=root, stdout=stream, stderr=subprocess.STDOUT,
                                  env=env, start_new_session=os.name == "posix") as run:
                try:
                    stamp = path.stat().st_mtime_ns
                    deadline = time.monotonic() + idle_timeout
                    while True:
                        try:
                            run.wait(timeout=min(5, max(0, deadline - time.monotonic())))
                            break
                        except subprocess.TimeoutExpired:
                            current = path.stat().st_mtime_ns
                            if current != stamp:
                                deadline = time.monotonic() + idle_timeout
                                stamp = current
                            elif time.monotonic() >= deadline:
                                raise ValueError(f"{stage}: no log progress for {idle_timeout}s, inspect {path}")
                finally:
                    if run.poll() is None:
                        if os.name == "posix":
                            os.killpg(run.pid, signal.SIGKILL)
                        else:
                            run.kill()
        if run.returncode:
            raise ValueError(f"{stage} exited {run.returncode}, inspect {result['log']}")
        result["completed"].append(stage)

    try:
        if idle_timeout <= 0 or (case is not None and (not preview or not case)) or (preview and not converter):
            raise ValueError("use --preview with --converter, --case only for previews and a positive idle timeout")
        if not (root / "project.godot").is_file():
            raise ValueError("expected project.godot at root")
        if result["tools"]["godot"]:
            result["godot"] = subprocess.check_output(["godot", "--version"], text=True, timeout=15).strip()
        paths = []
        result["source"] = inventory(root, hashes, paths=paths)
        if not result["source"]["files"]:
            result["stage"] = "needs_original"
            raise ValueError("Place original game files under original/ before porting.")
        result["completed"].append("inspect")
        revision = result["source"]["revision"]
        evidence.write(folder / "inventory.json", {**result["source"], "paths": paths})
        (folder / ".gdignore").touch(exist_ok=True)
        config_path = root / "game/title.tres"
        if not converter:
            if export:
                raise ValueError("--export requires --converter")
            config = audit.parse_tres_resource(config_path) if config_path.exists() else {}
            checks = audit._resource(root, config.get("checks_path"), ".json")
            result["stage"] = "evidence"
            result["evidence"] = evidence.review(root, revision, checks, root / record if record else None,
                                                 save=True, hashes=hashes, paths=paths)
            result["host_capabilities"] = result["evidence"].get("host_capabilities", result["host_capabilities"])
            result.update(ok=True, stage="inspected")
            return result
        if record:
            raise ValueError("record independently of conversion")
        path = (root / converter).resolve()
        if path.parent != root / "tools" or not path.match("build_*.py") or not path.is_file():
            raise ValueError("select a reviewed tools/build_<title>.py converter")
        result["converter"] = str(path.relative_to(root))
        result["stage"] = "baseline"
        config = audit.parse_tres_resource(config_path)
        checks = audit._resource(root, config.get("checks_path"), ".json")
        index_path = root / "game/source_index.json"
        preview_gaps: list[str] = []
        baseline: dict[Path, bytes] = {}
        has_baseline = False
        if checks is not None and checks.is_file() and index_path.is_file():
            raw_index = loads(index_path.read_text(encoding="utf-8"))
            if isinstance(raw_index, dict) and raw_index.get("revision") == revision:
                has_baseline = True
                baseline = {p: p.read_bytes() for p in (index_path, checks)}
                result["targets"] = proof.targets(raw_index)
                result["host_capabilities"] = proof.host_capabilities(result["targets"])
                evidence._groups(raw_index)
                proof.adopted_ui(raw_index)
        if not has_baseline:
            if not preview:
                if checks is None or not checks.is_file():
                    raise ValueError("record source observations in checks_path before converting")
                raise ValueError("inspect changed source before updating source_index and checks")
            if not index_path.is_file():
                preview_gaps.append("missing_source_index")
            else:
                preview_gaps.append("stale_source_index")
            if checks is None or not checks.is_file():
                preview_gaps.append("missing_checks_path")
            result["targets"] = list(proof.ARTIFACTS)
        missing = [key for key, value in result["tools"].items() if not value]
        if missing:
            raise ValueError(f"missing dependencies: {missing}")
        # A failed or interrupted rebuild must never inherit an earlier success.
        evidence.write(folder / "run.json", {})
        execute("convert", [sys.executable, str(path)])
        if baseline and any(p.read_bytes() != expected for p, expected in baseline.items()):
            raise ValueError("converter changed source_index or checks. Restore independently gathered observations")
        if checks is not None and audit.parse_tres_resource(config_path).get("checks_path") != config.get("checks_path"):
            raise ValueError("converter changed checks_path")
        if inventory(root, hashes if preview else None) != result["source"]:
            raise ValueError("original input changed during conversion")
        result["stage"] = "audit"
        result.pop("log", None)
        report = audit.audit_project(root)
        result["audit"] = asdict(report)
        if not report.ok:
            raise ValueError("resolve audit.errors before verifying")
        config = audit.parse_tres_resource(config_path)
        result["mode"] = config.get("port_mode", "A")
        result["completed"].append("audit")
        result["stage"] = "coverage"
        if preview and not has_baseline:
            result["preview_gaps"] = preview_gaps
            result["remaining"] = {"unsupported": [], "unresolved": []}
            execute("preview", ["bash", "scripts/preview.sh"])
            if export:
                execute("preview-export", ["bash", "scripts/export.sh"])
            result.update(ok=True, stage="previewed", release_ready=False)
            return result
        result["errors"] = check_coverage(root, revision, config, preview=preview)
        if result["errors"]:
            return result
        result["completed"].append("coverage")
        if preview:
            coverage = evidence._read(root / "game/coverage.json")
            result["remaining"] = {k: coverage[k] for k in ("unsupported", "unresolved")}
            execute("preview", ["bash", "scripts/preview.sh"])
            if export:
                execute("preview-export", ["bash", "scripts/export.sh"])
            result.update(ok=True, stage="previewed", release_ready=False)
            return result

        # Run full kit+port verify on release (--export), --full-verify, or kit changes;
        # use fast --port-only verify when iterating purely on game/ and the converter.
        kit_hash = _kit_digest(root, hashes)
        prior_kit = None
        if kit_receipt_path.is_file():
            try:
                prior_kit = loads(kit_receipt_path.read_text(encoding="utf-8")).get("digest")
            except (OSError, ValueError, AttributeError):
                prior_kit = None
        run_port_only = (not export) and (not full_verify) and (prior_kit == kit_hash)
        verify_cmd = ["bash", "scripts/verify.sh", "--port-only"] if run_port_only else ["bash", "scripts/verify.sh"]
        result["verify_scope"] = "port-only" if run_port_only else "full"
        execute("verify", verify_cmd)
        if not run_port_only:
            evidence.write(kit_receipt_path, {"digest": kit_hash})
        if export:
            execute("export", ["bash", "scripts/export.sh"])
        result["stage"] = "evidence"
        result["evidence"] = evidence.review(root, revision, checks, save=True, completed_export=export,
                                             hashes=hashes, paths=paths)
        result.update(ok=True, stage="exported" if export else "verified")
    except (OSError, ValueError, subprocess.SubprocessError) as exc:
        result["errors"].append(str(exc))
    finally:
        if result["ok"]:
            evidence.write(cache_path, hashes.records)
        result["next_action"] = {
            "previewed": "resolve_remaining_units_then_run_full_workflow",
            "preview": "inspect_preview_log_and_fix",
            "preview-export": "inspect_preview_export_log_and_fix",
            "needs_original": "request_original_files",
            "inspected": "reuse_current_research_and_resolve_missing_evidence",
            "evidence": "check_evidence_files_and_revision",
            "baseline": "check_source_revision_and_original_observations",
            "convert": "inspect_converter_log_and_rebuild",
            "audit": "resolve_contract_errors_and_rebuild",
            "coverage": "map_missing_source_units_and_rebuild",
            "verify": "inspect_failed_checks_fix_and_rerun",
            "verified": "review_fidelity_and_export",
            "export": "inspect_export_log_and_retry",
        }.get(result["stage"], "check_environment_and_input")
        ev = result.get("evidence", {})
        if ev.get("complete"):
            result["next_action"] = "run_fidelity_audit_and_confirm_target_platform_behavior"
        elif ev.get("source_gaps"):
            result["next_action"] = "reconcile_original_files_with_source_index"
        elif ev.get("remote_only_pending"):
            result["next_action"] = "handoff_partial_pending_remote_native_runs"
        elif result["stage"] == "exported":
            result["next_action"] = "capture_distinctive_screens_and_record_missing_evidence"
        result["hints"] = _build_hints(root, result)
        save()
    return result
