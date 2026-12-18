import json
import shutil
import sys

import pytest

from vnkit.cli import main
from vnkit.port import inventory, workflow


@pytest.fixture
def project(tmp_path, monkeypatch):
    root = tmp_path
    for folder in ("original", "game", "tools", "scripts", "build/port"):
        (root / folder).mkdir(parents=True)
    for name in ("original/data", "game/title.tscn", "game/shop.gd", "project.godot", "export_presets.cfg",
                 "build/port/title.png", "build/port/output.png", "build/port/catalog.json"):
        (root / name).write_text(name)
    (root / "build/port/comparison.json").write_text(json.dumps({
        "unit": "title", "checkpoint": "boot", "locale": "ja", "platform": "macos", "inputs": [],
        "reference": "build/port/title.png", "actual": "build/port/output.png", "result": "PASS", "differences": []}))
    (root / "game/title.tres").write_text(
        '[resource]\nport_mode = "D"\nentry_scene = "res://game/title.tscn"\nchecks_path = "res://game/checks.json"'
    )
    (root / "game/checks.json").write_text('{"buy":{"expect":{"coins":5}},"exit":{"expect":{"done":true}}}')
    revision = inventory(root)["revision"]
    index = {"revision": revision, "units": ["title", "a", "b", "c", "edge"], "direct": ["title"],
             "types": {"a": "shop", "b": "shop", "c": "shop", "edge": "shop"},
             "samples": {"shop": {"normal": "a", "boundary": "edge", "rationale": "same purchase handler"}}}
    index["files"] = {"data": index["units"]}
    (root / "game/source_index.json").write_text(json.dumps(index))
    coverage = {"revision": revision, "mapped": {u: "case:buy" for u in index["units"]},
                "unsupported": [], "unresolved": []}
    coverage["mapped"]["edge"] = "case:exit"
    (root / "tools/build_shop.py").write_text(
        f'from pathlib import Path\nPath("game/coverage.json").write_text({json.dumps(coverage)!r})')
    (root / "scripts/verify.sh").write_text(
        f'"{sys.executable}" -c \'import json; [print("VNKit coverage:",json.dumps(dict(case=c,hits=[]))) '
        'for c in json.load(open("game/checks.json"))]\'')
    (root / "scripts/export.sh").write_text(
        "mkdir -p build/macos build/windows\necho mac >build/macos/VNPortKit.zip\necho win >build/windows/VNPortKit.exe")
    monkeypatch.setattr(shutil, "which", lambda key: sys.executable)
    monkeypatch.setattr("subprocess.check_output", lambda *a, **kw: "4.7.2")
    return root


def run(root, export=True):
    result = workflow(root, "tools/build_shop.py", export)
    assert result["ok"], result
    return result["evidence"]


def batch(root, **data):
    path = root / "build/port/batch.json"
    path.write_text(json.dumps({"revision": inventory(root)["revision"], **data}))
    return workflow(root, record="build/port/batch.json")


def record(root):
    artifacts = run(root)["artifacts"]
    platforms = {}
    for target, digest in artifacts.items():
        name = f"build/port/{target}.json"
        log = f"build/port/{target}.log"
        (root / log).write_text("verified")
        (root / name).write_text(json.dumps({"platform": target, "sha256": digest, "native": True,
            "isolated": True, "os": target, "locale": "ko", "result": "PASS", "log": log}))
        platforms[target] = name
    result = batch(root, platforms=platforms, research={"title": ["build/port/title.png"], "catalog": ["build/port/catalog.json"]},
                   units={"title": {"status": "VERIFIED_DIRECT", "reference": "title",
                                    "comparison": "build/port/comparison.json", "depends": ["game/title.tscn"]},
                          "a": {"status": "VERIFIED_AUTOMATED", "case": "buy"},
                          "edge": {"status": "VERIFIED_AUTOMATED", "case": "exit"},
                          "b": {"status": "VERIFIED_BY_TYPE", "representative": "a"},
                          "c": {"status": "VERIFIED_BY_TYPE", "representative": "a"}})
    assert result["ok"] and result["evidence"]["complete"], result


def test_fidelity_requires_evidence_in_addition_to_coverage(project, capsys):
    args = ["audit", "--root", str(project), "--fidelity", "--json"]
    assert run(project)["counts"]["UNVERIFIED"] == 5
    assert main(args) == 1
    assert json.loads(capsys.readouterr().out)["stats"]["UNVERIFIED"] == 5
    record(project)
    assert main(args) == 0
    stats = json.loads(capsys.readouterr().out)["stats"]
    assert (stats["VERIFIED_DIRECT"], stats["VERIFIED_AUTOMATED"], stats["VERIFIED_BY_TYPE"]) == (1, 2, 2)
    (project / "build/windows/VNPortKit.exe").unlink()
    assert main(args) == 1


def test_reuse_research_across_edits_and_invalidate_comparison(project):
    record(project)
    (project / "game/shop.gd").write_text("new logic")
    evidence = workflow(project)["evidence"]
    assert not evidence["complete"] and evidence["counts"]["VERIFIED_DIRECT"] == 1
    assert run(project)["complete"]
    (project / "game/title.tscn").write_text("new title")
    evidence = run(project)
    assert evidence["reusable"] == ["catalog", "title"]
    assert evidence["examples_pending"] == ["title"]
    issues = json.loads((project / "build/port/unresolved_issues.json").read_text())
    assert "game/title.tscn" in issues["title"]
    (project / "original/data").write_text("other revision")
    evidence = workflow(project)["evidence"]
    assert not evidence["source_index_current"] and not evidence["reusable"]


def test_reference_deletion_or_replacement_needs_new_comparison(project):
    record(project)
    file = project / "build/port/title.png"
    file.unlink()
    evidence = workflow(project)["evidence"]
    assert evidence["stale"] == ["title"] and not evidence["complete"]
    file.write_text("different")
    result = batch(project, research={"title": ["build/port/title.png"]})
    assert result["evidence"]["examples_pending"] == ["title"]


@pytest.mark.parametrize("problem", ["UNSUPPORTED", "APPROXIMATED", "UNVERIFIED"])
def test_counterexample_stops_type_inference(project, problem):
    record(project)
    result = batch(project, units={"b": {"status": problem, "reason": "unexpected input"}})
    assert result["evidence"]["examples_pending"] == ["b", "c"]
    issues = json.loads((project / "build/port/unresolved_issues.json").read_text())
    assert issues["b"] == "unexpected input"


def test_chains_and_cycles_are_not_proof(project):
    record(project)
    for rep in ["a", "b"]:
        evidence = batch(project, units={"a": {"status": "VERIFIED_BY_TYPE", "representative": rep}})
        if rep == "a":
            assert not evidence["ok"]
        else:
            assert evidence["evidence"]["counts"]["VERIFIED_BY_TYPE"] == 0
    result = batch(project, units={"a": {"status": "VERIFIED_AUTOMATED", "case": "buy"},
                                   "c": {"status": "VERIFIED_BY_TYPE", "representative": "b"}})
    assert not result["evidence"]["complete"]


def test_invalid_batches_are_atomic(project):
    record(project)
    for bad in ({"revision": "old"}, {"research": {"empty": []}}, {"research": {"external": ["../outside"]}},
                {"units": {"title": {"status": "VERIFIED_AUTOMATED", "case": "buy"}}},
                {"units": {"b": {"status": "VERIFIED_BY_TYPE", "representative": "title"}}},
                {"units": {"b": {"status": "VERIFIED_AUTOMATED", "case": "exit"}}},
                {"units": {"a": {"status": "VERIFIED_AUTOMATED", "case": "absent"}}}):
        assert not batch(project, **bad)["ok"]
    assert workflow(project)["evidence"]["complete"]


def test_failed_rerun_or_changed_case_cannot_reuse_pass(project):
    record(project)
    assert not run(project, export=False)["complete"]
    (project / "game/checks.json").write_text('{"buy":{"expect":{"coins":7}},"exit":{"expect":{"done":false}}}')
    assert run(project)["counts"]["VERIFIED_AUTOMATED"] == 0
    (project / "scripts/verify.sh").write_text("exit 1")
    assert not workflow(project, "tools/build_shop.py", True)["ok"]
    assert not workflow(project)["evidence"]["checks_current"]


def test_research_before_conversion_and_independent_invalidation(project, capsys):
    (project / "game/source_index.json").unlink()
    path = project / "build/port/research.json"
    path.write_text(json.dumps({"revision": inventory(project)["revision"], "research": {
        "analysis": ["build/port/catalog.json", "tools/build_shop.py"], "title": ["build/port/title.png"]}}))
    assert main(["port", "--root", str(project), "--record", "build/port/research.json"]) == 0
    result = json.loads(capsys.readouterr().out)
    assert result["evidence"]["reusable"] == ["analysis", "title"]
    (project / "tools/build_shop.py").write_text("changed parser")
    assert workflow(project)["evidence"]["reusable"] == ["title"]


def test_bulk_verification_with_one_observed_case(project):
    revision = inventory(project)["revision"]
    ids = [f"line{i}" for i in range(10000)]
    index = {"revision": revision, "units": ids, "types": dict.fromkeys(ids, "advance")}
    (project / "game/source_index.json").write_text(json.dumps(index))
    coverage = {"revision": revision, "mapped": dict.fromkeys(ids, "case:buy"), "unsupported": [], "unresolved": []}
    (project / "tools/build_shop.py").write_text(
        f'from pathlib import Path\nPath("game/coverage.json").write_text({json.dumps(coverage)!r})')
    assert run(project)["counts"]["UNVERIFIED"] == len(ids)
    units = dict.fromkeys(ids, {"status": "VERIFIED_BY_TYPE", "representative": "line0"})
    units["line0"] = {"status": "VERIFIED_AUTOMATED", "case": "buy"}
    summary = batch(project, units=units)["evidence"]
    assert not summary["complete"] and summary["counts"]["VERIFIED_BY_TYPE"] == 0
    assert summary["counts"]["UNVERIFIED"] == len(ids) - 1
    assert summary["counts"]["VERIFIED_DIRECT"] == 0


def test_report_integrity_and_per_case_invalidation(project):
    record(project)
    checks = project / "game/checks.json"
    cases = json.loads(checks.read_text())
    cases["extra"] = {"expect": {"score": 3}}
    checks.write_text(json.dumps(cases))
    assert run(project)["complete"]
    (project / "build/port/windows.log").write_text("changed")
    status = workflow(project)["evidence"]
    assert status["platforms_pending"] == ["windows"] and not status["complete"]
    assert main(["audit", "--root", str(project), "--fidelity", "--json"]) == 1
    (project / "build/port/windows.json").write_text('{"result":"PASS"}')
    assert not batch(project, platforms={"windows": "build/port/windows.json"})["ok"]
    (project / "build/port/comparison.json").write_text('{"result":"PASS"}')
    assert not batch(project, units={"title": {"status": "VERIFIED_DIRECT", "reference": "title",
        "comparison": "build/port/comparison.json", "depends": ["game/title.tscn"]}})["ok"]
    assert workflow(project)["evidence"]["examples_pending"] == ["title"]


def test_preview_enforces_declared_gaps_and_cannot_release(project):
    record(project)
    coverage = json.loads((project / "game/coverage.json").read_text())
    coverage["mapped"].pop("c")
    converter = "tools/build_shop.py"
    def build():
        (project / converter).write_text(
            f'from pathlib import Path\nPath("game/coverage.json").write_text({json.dumps(coverage)!r})')
        return workflow(project, converter, preview=True, case="buy")
    assert build()["stage"] == "coverage"
    coverage["unresolved"] = ["c"]
    (project / "scripts/preview.sh").write_text('test "$PORT_CASE" = buy && test "$PORT_PREVIEW" = 1')
    result = build()
    assert result["ok"] and result["stage"] == "previewed" and not result["release_ready"]
    assert result["remaining"]["unresolved"] == ["c"]
    assert not workflow(project)["evidence"]["checks_current"]
    assert not workflow(project, converter, True)["ok"]


def test_auto_credit_requires_reached_ir_or_text(project):
    from vnkit import evidence
    index = json.loads((project / "game/source_index.json").read_text())
    coverage = {"revision": index["revision"], "mapped": {"a": "ir:main:2", "b": "text:missing",
                "title": "case:buy", "c": "text:seen", "edge": "case:exit"}, "unsupported": [], "unresolved": []}
    (project / "game/coverage.json").write_text(json.dumps(coverage))
    (project / "build/port-verify.log").write_text(
        'VNKit coverage: {"case":"buy","hits":["ir:main:1","text:seen"]}\n'
        'VNKit coverage: {"case":"exit","hits":["ir:main:2"]}\n')
    evidence.review(project, index["revision"], project / "game/checks.json", completed_export=False)
    for unit in ("a", "b"):
        assert not batch(project, units={unit: {"status": "VERIFIED_AUTOMATED", "case": "buy"}})["ok"]
    units = {"a": {"status": "VERIFIED_AUTOMATED", "case": "exit"},
             "c": {"status": "VERIFIED_AUTOMATED", "case": "buy"}}
    assert batch(project, units=units)["evidence"]["counts"]["VERIFIED_AUTOMATED"] == 2
    (project / "build/port-verify.log").write_text('VNKit coverage: {"case":"buy","hits":[]}\n')
    with pytest.raises(ValueError, match="trace"):
        evidence.review(project, index["revision"], project / "game/checks.json", completed_export=False)


def test_stalled_converter_has_a_stop_condition(project):
    path = "tools/build_shop.py"
    (project / path).write_text("import time; time.sleep(20)")
    result = workflow(project, path, idle_timeout=1)
    assert not result["ok"] and "no log progress" in str(result["errors"])


def test_missing_file_accounting_blocks_release(project):
    path = project / "game/source_index.json"
    index = json.loads(path.read_text())
    del index["files"]
    path.write_text(json.dumps(index))
    result = run(project)
    assert result["source_gaps"] == 6
    assert "data" in result["source_gap_examples"]


def test_target_selection_and_platform_log_staleness(project):
    path = project / "game/source_index.json"
    index = json.loads(path.read_text())
    index["targets"] = ["macos"]
    path.write_text(json.dumps(index))
    record(project)
    (project / "build/windows/VNPortKit.exe").unlink()
    assert workflow(project)["evidence"]["complete"]
    (project / "build/macos/VNPortKit.zip").write_bytes(b"replaced")
    assert not workflow(project)["evidence"]["complete"]


def test_one_case_cannot_prove_multiple_whole_case_claims(project):
    record(project)
    result = batch(project, units={"b": {"status": "VERIFIED_AUTOMATED", "case": "buy"}})
    assert result["evidence"]["examples_pending"] == ["a", "b", "c"]


def test_custom_export_paths_from_export_presets_and_png_metrics(project):
    from vnkit.imagediff import write_png_rgba

    (project / "export_presets.cfg").write_text(
        '[preset.0]\nname="macOS"\nexport_path="build/macos/MyTitle.zip"\n'
        '[preset.1]\nname="Windows Desktop"\nexport_path="build/windows/MyTitle.exe"\n'
    )
    (project / "scripts/export.sh").write_text(
        "mkdir -p build/macos build/windows\necho mac >build/macos/MyTitle.zip\necho win >build/windows/MyTitle.exe"
    )
    # Write real 2x2 PNGs to exercise mechanical PNG verification in proof.comparison().
    ref_px = bytes([20, 40, 60, 255] * 4)
    near_px = bytes([21, 40, 60, 255] * 4)
    far_px = bytes([200, 10, 10, 255] * 4)
    write_png_rgba(project / "build/port/title.png", 2, 2, ref_px)
    write_png_rgba(project / "build/port/output.png", 2, 2, near_px)
    (project / "build/port/comparison.json").write_text(json.dumps({
        "unit": "title", "checkpoint": "boot", "locale": "ja", "platform": "macos", "inputs": [],
        "reference": "build/port/title.png", "actual": "build/port/output.png",
        "max_mae": 2.0, "result": "PASS", "differences": [],
    }))
    record(project)
    assert main(["audit", "--root", str(project), "--fidelity", "--json"]) == 0

    # Editing an unrelated test file must not invalidate the build receipt.
    (project / "tests").mkdir(exist_ok=True)
    (project / "tests/test_extra.gd").write_text("# unrelated test edit\n")
    assert workflow(project)["evidence"]["complete"]

    # Substantially different PNG fails mechanical max_mae check.
    write_png_rgba(project / "build/port/output.png", 2, 2, far_px)
    res = batch(project, units={"title": {
        "status": "VERIFIED_DIRECT", "reference": "title",
        "comparison": "build/port/comparison.json", "depends": ["game/title.tscn"],
    }})
    assert not res["ok"] and "MAE" in str(res["errors"])

    # Mismatched PNG dimensions also fail mechanical comparison check.
    write_png_rgba(project / "build/port/output.png", 3, 2, bytes([20, 40, 60, 255] * 6))
    res = batch(project, units={"title": {
        "status": "VERIFIED_DIRECT", "reference": "title",
        "comparison": "build/port/comparison.json", "depends": ["game/title.tscn"],
    }})
    assert not res["ok"] and "dimensions mismatch" in str(res["errors"])


def test_verified_export_adopted_ui_and_one_shot_clis(project, capsys):
    from vnkit import port as port_mod
    from vnkit.imagediff import write_png_rgba

    # Allow generic utility UI adoption, reject replacing distinctive/core screens.
    index_path = project / "game/source_index.json"
    index = json.loads(index_path.read_text())
    index["adopted_ui"] = {"screen:title": "skip title"}
    index_path.write_text(json.dumps(index))
    assert not workflow(project)["ok"]

    index["adopted_ui"] = {"component:settings": "original only has volume and speed sliders"}
    index_path.write_text(json.dumps(index))
    run(project)

    # Record static source_spec research (no Wine screenshot needed).
    assert batch(project, research={"ui_spec": ["build/port/catalog.json"]})["ok"]

    # Blank/uniform PNG must be rejected by --verify-capture.
    blank_png = project / "build/port/blank.png"
    write_png_rgba(blank_png, 4, 4, bytes([10, 10, 10, 255] * 16))
    with pytest.raises(ValueError, match="blank or uniform"):
        port_mod.verify_capture(
            project, unit="title", source_spec="ui_spec", actual="build/port/blank.png",
            checkpoint="startup", platform_name="macos", locale="ja",
            preserved=["custom ring menu"], depends=["game/title.tscn"],
        )

    # Real non-blank rendered PNG passes --verify-capture and satisfies `direct` without Wine.
    good_png = project / "build/port/export-title.png"
    write_png_rgba(good_png, 2, 2, bytes([10, 20, 40, 255, 250, 210, 120, 255, 10, 20, 40, 255, 10, 20, 40, 255]))
    assert main([
        "port", "--root", str(project), "--verify-capture",
        "--unit", "title", "--source-spec", "ui_spec", "--actual", "build/port/export-title.png",
        "--checkpoint", "startup", "--platform", "macos", "--locale", "ja",
        "--preserved", "ring menu layout", "--preserved", "route unlock title emblem",
        "--depends", "game/title.tscn",
    ]) == 0
    out = json.loads(capsys.readouterr().out)
    assert out["ok"] and out["evidence"]["counts"]["VERIFIED_EXPORT"] == 1

    # Complete automated/by-type units + one-shot --record-platform for both targets.
    assert batch(project, units={
        "a": {"status": "VERIFIED_AUTOMATED", "case": "buy"},
        "edge": {"status": "VERIFIED_AUTOMATED", "case": "exit"},
        "b": {"status": "VERIFIED_BY_TYPE", "representative": "a"},
        "c": {"status": "VERIFIED_BY_TYPE", "representative": "a"},
    })["ok"]
    for target in ("macos", "windows"):
        log_rel = f"build/port/{target}-native.log"
        (project / log_rel).write_text("VNKit smoke test: OK")
        assert main(["port", "--root", str(project), "--record-platform", target, "--log", log_rel]) == 0
        capsys.readouterr()

    assert main(["audit", "--root", str(project), "--fidelity", "--json"]) == 0
    stats = json.loads(capsys.readouterr().out)["stats"]
    assert stats["VERIFIED_EXPORT"] == 1 and stats["VERIFIED_AUTOMATED"] == 2 and stats["VERIFIED_BY_TYPE"] == 2

    # Editing a declared dependency invalidates VERIFIED_EXPORT cleanly.
    (project / "game/title.tscn").write_text("changed title layout")
    assert main(["port", "--root", str(project), "--status"]) == 0
    status = json.loads(capsys.readouterr().out)
    assert status["ok"] and "title" in status["evidence"]["examples_pending"]


def test_remote_only_pending_signals_clean_partial_handoff(project, monkeypatch, capsys):
    from vnkit import proof as proof_mod
    from vnkit.imagediff import write_png_rgba

    monkeypatch.setattr(proof_mod, "local_platform", lambda: "macos")
    run(project)
    assert batch(project, research={"ui_spec": ["build/port/catalog.json"]})["ok"]
    write_png_rgba(project / "build/port/cap.png", 2, 1, bytes([10, 20, 30, 255, 220, 200, 120, 255]))
    assert main([
        "port", "--root", str(project), "--verify-capture",
        "--unit", "title", "--source-spec", "ui_spec", "--actual", "build/port/cap.png",
        "--checkpoint", "startup", "--platform", "macos", "--locale", "ja",
        "--preserved", "custom title menu", "--depends", "game/title.tscn",
    ]) == 0
    capsys.readouterr()
    assert batch(project, units={
        "a": {"status": "VERIFIED_AUTOMATED", "case": "buy"},
        "edge": {"status": "VERIFIED_AUTOMATED", "case": "exit"},
        "b": {"status": "VERIFIED_BY_TYPE", "representative": "a"},
        "c": {"status": "VERIFIED_BY_TYPE", "representative": "a"},
    })["ok"]
    (project / "build/port/mac.log").write_text("VNKit smoke test: OK")
    assert main(["port", "--root", str(project), "--record-platform", "macos", "--log", "build/port/mac.log"]) == 0
    payload = json.loads(capsys.readouterr().out)
    assert payload["evidence"]["remote_only_pending"] is True
    assert payload["next_action"] == "handoff_partial_pending_remote_native_runs"


def test_mode_cd_obs_and_hit_targets_allow_multiple_units_in_one_case(project):
    index = json.loads((project / "game/source_index.json").read_text())
    (project / "game/checks.json").write_text('{"buy":{"expect":{"coins":5,"day":1}},"exit":{"expect":{"done":true}}}')
    coverage = {
        "revision": index["revision"],
        "mapped": {
            "title": "case:buy",
            "a": "obs:buy:coins",
            "b": "obs:buy:day",
            "c": "hit:shop/discount",
            "edge": "case:exit",
        },
        "unsupported": [],
        "unresolved": [],
    }
    (project / "tools/build_shop.py").write_text(
        f'from pathlib import Path\nPath("game/coverage.json").write_text({json.dumps(coverage)!r})'
    )
    (project / "scripts/verify.sh").write_text(
        'echo \'VNKit coverage: {"case":"buy","hits":["obs:buy:coins","obs:buy:day","hit:shop/discount"]}\'\n'
        'echo \'VNKit coverage: {"case":"exit","hits":["obs:exit:done"]}\'\n'
    )
    run(project)
    res = batch(project, units={
        "a": {"status": "VERIFIED_AUTOMATED", "case": "buy"},
        "b": {"status": "VERIFIED_AUTOMATED", "case": "buy"},
        "c": {"status": "VERIFIED_AUTOMATED", "case": "buy"},
        "edge": {"status": "VERIFIED_AUTOMATED", "case": "exit"},
    })
    assert res["ok"] and res["evidence"]["counts"]["VERIFIED_AUTOMATED"] == 4
