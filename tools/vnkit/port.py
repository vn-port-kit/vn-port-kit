"""Local agent workflow. Original files are hashed as data, never executed."""

from __future__ import annotations

import hashlib
import json
import os
import shutil
import subprocess
import sys
from collections import Counter
from dataclasses import asdict
from pathlib import Path

from . import audit, evidence


def inventory(root: Path) -> dict:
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
        with path.open("rb") as stream:
            checksum = hashlib.file_digest(stream, "sha256")
        digest.update(name.encode("utf-8") + b"\0" + checksum.digest())
        extensions[path.suffix.lower() or "(none)"] += 1
        size += path.stat().st_size
    return {"revision": digest.hexdigest(), "files": sum(extensions.values()),
            "bytes": size, "extensions": dict(extensions)}


def check_coverage(root: Path, revision: str, config: dict) -> list[str]:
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
    if not isinstance(mapped, dict) or len(expected) != len(set(expected)):
        return errors + ["duplicate source IDs or missing coverage.mapped"]
    missing = set(expected) - mapped.keys()
    extra = mapped.keys() - set(expected)
    if missing or extra:
        errors.append(f"coverage: missing {len(missing)} {sorted(missing)[:8]}, extra {len(extra)} {sorted(extra)[:8]}")
    if output.get("unsupported") != [] or output.get("unresolved") != []:
        errors.append("coverage: unsupported and unresolved must both be empty arrays")
    # Each mapping names a concrete, observable destination.
    targets = {"case:" + name for name in cases}
    if config.get("port_mode", "A") in ("A", "B"):
        data = audit._resource(root, config.get("data_root", "res://game/data"))
        if data is None:
            return errors + ["invalid data_root"]
        for file in (data / "scripts").glob("*.vns"):
            for index, ins in enumerate(json.loads(file.read_text(encoding="utf-8"))["instructions"]):
                targets.add(f"ir:{file.stem}:{index}")
                for _, text_id in audit._referenced_texts(ins):
                    targets.add("text:" + text_id)
    bad = [key for key, value in mapped.items() if not isinstance(value, str) or value not in targets]
    if bad:
        errors.append(f"coverage: {len(bad)} unknown targets for {bad[:8]}")
    return errors


def workflow(root: Path, converter: str | None = None, export: bool = False,
             record: str | None = None) -> dict:
    root = root.resolve()
    build = root / "build"
    build.mkdir(exist_ok=True)
    state = build / "port-state.json"
    log = build / "port-history.jsonl"
    result = {"ok": False, "stage": "inspect", "errors": [], "completed": [],
              "python": sys.version.split()[0], "tools": {k: shutil.which(k) for k in ("uv", "godot", "bash")}}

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
            run = subprocess.run(args, cwd=root, stdout=stream, stderr=subprocess.STDOUT,
                                 env={**os.environ, "PORT_SOURCE_REVISION": result["source"]["revision"]})
        if run.returncode:
            raise ValueError(f"{stage} exited {run.returncode}, inspect {result['log']}")
        result["completed"].append(stage)

    try:
        if not (root / "project.godot").is_file():
            raise ValueError("expected project.godot at root")
        if result["tools"]["godot"]:
            result["godot"] = subprocess.check_output(["godot", "--version"], text=True, timeout=15).strip()
        result["source"] = inventory(root)
        if not result["source"]["files"]:
            result["stage"] = "needs_original"
            raise ValueError("Place original game files under original/ before porting.")
        result["completed"].append("inspect")
        revision = result["source"]["revision"]
        folder = build / "port"
        evidence.write(folder / "inventory.json", result["source"])
        (folder / ".gdignore").touch(exist_ok=True)
        config_path = root / "game/title.tres"
        if not converter:
            if export:
                raise ValueError("--export requires --converter")
            config = audit.parse_tres_resource(config_path) if config_path.exists() else {}
            checks = audit._resource(root, config.get("checks_path"), ".json")
            result["stage"] = "evidence"
            result["evidence"] = evidence.review(root, revision, checks, root / record if record else None,
                                                 save=True)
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
        if checks is None:
            raise ValueError("record source observations in checks_path before converting")
        baseline = {p: p.read_bytes() for p in (root / "game/source_index.json", checks)}
        source_index = json.loads(baseline[root / "game/source_index.json"])
        if not isinstance(source_index, dict) or source_index.get("revision") != result["source"]["revision"]:
            raise ValueError("inspect changed source before updating source_index and checks")
        missing = [key for key, value in result["tools"].items() if not value]
        if missing:
            raise ValueError(f"missing dependencies: {missing}")
        # A failed or interrupted rebuild must never inherit an earlier success.
        evidence.write(folder / "run.json", {})
        execute("convert", [sys.executable, str(path)])
        if any(path.read_bytes() != expected for path, expected in baseline.items()):
            raise ValueError("converter changed source_index or checks. Restore independently gathered observations")
        if audit.parse_tres_resource(config_path).get("checks_path") != config["checks_path"]:
            raise ValueError("converter changed checks_path")
        if inventory(root) != result["source"]:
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
        result["errors"] = check_coverage(root, result["source"]["revision"], config)
        if result["errors"]:
            return result
        result["completed"].append("coverage")
        execute("verify", ["bash", "scripts/verify.sh"])
        if export:
            execute("export", ["bash", "scripts/export.sh"])
        result["stage"] = "evidence"
        result["evidence"] = evidence.review(root, revision, checks, save=True, completed_export=export)
        result.update(ok=True, stage="exported" if export else "verified")
    except (OSError, ValueError, subprocess.SubprocessError) as exc:
        result["errors"].append(str(exc))
    finally:
        result["next_action"] = {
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
        if result.get("evidence", {}).get("complete"):
            result["next_action"] = "run_fidelity_audit_and_confirm_target_platform_behavior"
        elif result["stage"] == "exported":
            result["next_action"] = "compare_export_and_record_missing_evidence"
        save()
    return result
