"""Boot tiny complete titles through the real autoload, app root and smoke runner."""

import json
import shutil
import subprocess
from pathlib import Path

import pytest

from vnkit.audit import audit_project
from vnkit.ir import write_script


ROOT = Path(__file__).resolve().parents[2]
pytestmark = pytest.mark.skipif(not shutil.which("godot"), reason="requires Godot (local verify)")


def run_game(root, *args):
    return subprocess.run(
        ["godot", "--headless", "--path", str(root), *args],
        capture_output=True, text=True, timeout=30, check=False,
    )


@pytest.fixture(scope="module")
def project(tmp_path_factory):
    root = tmp_path_factory.mktemp("integration")
    shutil.copytree(ROOT / "addons/vnkit", root / "addons/vnkit")
    game = root / "game"
    (game / "data/text").mkdir(parents=True)
    (game / "data/scripts").mkdir()
    shutil.copyfile(ROOT / "game/main.tscn", game / "main.tscn")
    shutil.copyfile(ROOT / "icon.svg", root / "icon.svg")
    shutil.copyfile(ROOT / "project.godot", root / "project.godot")
    (game / "data/manifest.json").write_text('{"version":1,"images":{},"audio":{},"movies":{}}')
    (game / "data/text/ja.json").write_text('{"left":"L","right":"R","done":"Done"}')
    (game / "world.tscn").write_text(
        '[gd_scene load_steps=2 format=3]\n[ext_resource type="Script" path="res://game/world.gd" id="1"]\n'
        '[node name="World" type="Node"]\nscript = ExtResource("1")\n'
    )
    (game / "world.gd").write_text('''extends Node
var ctx: VNContext
var folder: String

func port_setup(services: VNContext, user_dir: String) -> void:
    ctx = services
    folder = user_dir

func port_smoke(input: Dictionary) -> Dictionary:
    var coins := 10
    for price in input.prices:
        coins -= int(price)
    if ctx != null:
        if ctx.runtime != null or ctx.flow != null or ctx.scripts != null:
            return {}
        ctx.save.save_slot(1, {"coins": coins})
        coins = int(ctx.save.load_slot(1).state.coins)
    else:
        VNStorage.write_json(folder.path_join("world.json"), {"coins": coins})
        coins = int(VNStorage.read_json(folder.path_join("world.json")).coins)
    await get_tree().process_frame
    return {"shared": ctx != null, "coins": coins, "isolated": folder.begins_with("user://_vnkit_smoke/")}
''')
    (game / "plugin.gd").write_text('''extends RefCounted
func register(ctx: VNContext) -> void:
    ctx.register_plugin("bonus", func(args: Dictionary): ctx.runtime.complete_plugin(args.score))
''')
    result = run_game(root, "--import")
    assert result.returncode == 0 and "SCRIPT ERROR" not in result.stderr, result.stderr
    return root


def configure(root, mode, cases):
    game = root / "game"
    (game / "checks.json").write_text(json.dumps(cases))
    (game / "title.tres").write_text(
        '[gd_resource type="Resource" script_class="VNConfig" load_steps=2 format=3]\n'
        '[ext_resource type="Script" path="res://addons/vnkit/core/vn_config.gd" id="1"]\n'
        '[resource]\nscript = ExtResource("1")\n'
        f'port_mode = "{mode}"\nchecks_path = "res://game/checks.json"\n'
        'entry_scene = "res://game/world.tscn"\nplugins_script = "res://game/plugin.gd"\n'
    )


def smoke(root, success=True):
    result = run_game(root, "--", "--smoke")
    assert result.returncode == (0 if success else 1), result.stdout + result.stderr
    assert "SCRIPT ERROR" not in result.stderr, result.stderr
    assert ("VNKit smoke test: OK" in result.stdout) == success
    return result.stdout


@pytest.mark.parametrize("mode", ["C", "D"])
def test_independent_world_roundtrip(project, mode):
    case = {"input": {"prices": [2, 3]}, "expect": {"shared": mode == "C", "coins": 5, "isolated": True}}
    configure(project, mode, {"shop": case})
    assert audit_project(project).ok
    smoke(project)
    case["expect"]["coins"] = 6
    configure(project, mode, {"shop": case})
    assert "coins" in smoke(project, False)


def test_two_routes_with_plugin_and_cross_script_jump(project):
    scripts = project / "game/data/scripts"
    write_script(scripts / "main.vns", "main", [
        {"op": "label", "name": "start"},
        {"op": "choice", "options": [{"text": x, "target": x} for x in ("left", "right")]},
        {"op": "label", "name": "left"}, {"op": "say", "text": "left"}, {"op": "end"},
        {"op": "label", "name": "right"}, {"op": "plugin", "id": "bonus", "var": "score", "args": {"score": 3}},
        {"op": "jump", "script": "ending", "target": "final"},
    ])
    write_script(scripts / "ending.vns", "ending", [
        {"op": "label", "name": "final"}, {"op": "say", "text": "done"}, {"op": "end"},
    ])
    configure(project, "B", {
        "left": {"input": {"choices": [0]}, "expect": {"lines": ["left"], "script": "main", "flags": {}}},
        "right": {"input": {"choices": [1]}, "expect": {"lines": ["done"], "script": "ending", "flags": {"score": 3}}},
    })
    assert audit_project(project).ok
    assert "2 cases" in smoke(project)


@pytest.mark.parametrize("bad", [
    {"op": "plugin", "id": "missing"}, {"op": "say", "text": "missing"},
    {"op": "jump", "script": "missing", "target": "start"}, {"op": "bg", "id": "missing"},
])
def test_smoke_cannot_hide_failure(project, bad):
    write_script(project / "game/data/scripts/main.vns", "main", [
        {"op": "label", "name": "start"}, bad, {"op": "end"},
    ])
    configure(project, "A", {"broken": {"expect": {"script": "main"}}})
    smoke(project, False)


def test_selected_checkpoint_only_credits_executed_targets(project):
    write_script(project / "game/data/scripts/main.vns", "main", [
        {"op": "label", "name": "start"}, {"op": "say", "text": "left"},
        {"op": "say", "text": "right"}, {"op": "end"},
        {"op": "say", "text": "done"},
    ])
    configure(project, "A", {
        "other": {"expect": {"lines": ["wrong"]}},
        "late": {"input": {"checkpoint": {"script_id": "main", "pc": 2, "wait": {}}},
                 "expect": {"lines": ["right"]}},
    })
    run = run_game(project, "--", "--smoke", "--case=late")
    assert run.returncode == 0 and "VNKit smoke test: OK (1 cases)" in run.stdout, run.stderr
    [data] = [json.loads(s.removeprefix("VNKit coverage: ")) for s in run.stdout.splitlines()
              if s.startswith("VNKit coverage: ")]
    assert data["case"] == "late" and set(data["hits"]) == {"ir:main:2", "ir:main:3", "obs:late:lines", "text:right"}
    assert run_game(project, "--", "--smoke", "--case=missing").returncode == 1


def test_mode_cd_obs_and_custom_hits_and_headless_capture_rejected(project, tmp_path):
    (project / "game/world.gd").write_text('''extends Node
func port_setup(_services: VNContext, _user_dir: String) -> void:
    pass
func port_smoke(input: Dictionary) -> Dictionary:
    return {"coins": 5, "day": int(input.get("day", 1)), "_hits": ["shop/buy", "shop/exact"]}
''')
    configure(project, "D", {
        "shop": {"input": {"day": 2}, "expect": {"coins": 5, "day": 2}},
    })
    out = smoke(project)
    [data] = [json.loads(s.removeprefix("VNKit coverage: ")) for s in out.splitlines()
              if s.startswith("VNKit coverage: ")]
    assert set(data["hits"]) == {"obs:shop:coins", "obs:shop:day", "hit:shop/buy", "hit:shop/exact"}
    # Requesting GPU capture under --headless must fail fast with a clear message.
    bad = run_game(project, "--", "--smoke", f"--capture-dir={tmp_path / 'caps'}")
    assert bad.returncode == 1 and "GPU window" in (bad.stdout + bad.stderr)
