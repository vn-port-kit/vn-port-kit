import json

from vnkit.cli import main
from vnkit.port import check_coverage, inventory, workflow


def test_workflow_inspection_and_missing_inputs(tmp_path, capsys):
    (tmp_path / "project.godot").touch()
    source = tmp_path / "original"
    source.mkdir()
    (source / "README.md").write_text("ignored")
    assert main(["port", "--root", str(tmp_path)]) == 1
    assert json.loads(capsys.readouterr().out)["stage"] == "needs_original"
    file = source / "scene.bin"
    file.write_bytes(b"old")
    first = workflow(tmp_path)
    assert first["ok"] and first["stage"] == "inspected" and first["source"]["files"] == 1
    file.write_bytes(b"new")
    assert first["source"]["revision"] != inventory(tmp_path)["revision"]
    assert not workflow(tmp_path, "original/scene.bin")["ok"]
    assert file.read_bytes() == b"new"


def test_validate_source_observations(tmp_path):
    game = tmp_path / "game"
    game.mkdir()
    config = {"port_mode": "D", "checks_path": "res://game/checks.json"}
    (game / "checks.json").write_text('{"shop":{"expect":{"coins":5}}}')
    (game / "source_index.json").write_text('{"revision":"v","units":["shop","exit"]}')
    data = {"revision": "v", "mapped": {"shop": "case:shop"}, "unsupported": [], "unresolved": []}
    report = game / "coverage.json"
    report.write_text(json.dumps(data))
    assert "exit" in str(check_coverage(tmp_path, "v", config))
    data["mapped"]["exit"] = "case:missing"
    report.write_text(json.dumps(data))
    assert "unknown targets" in str(check_coverage(tmp_path, "v", config))
    data["mapped"]["exit"] = "case:shop"
    report.write_text(json.dumps(data))
    assert check_coverage(tmp_path, "v", config) == []
    assert check_coverage(tmp_path, "changed", config)
    data["unsupported"] = ["animation"]
    report.write_text(json.dumps(data))
    assert check_coverage(tmp_path, "v", config)


def test_agent_can_resume_after_converter_failure(tmp_path, monkeypatch):
    import shutil
    import sys

    for folder in ["original", "game", "tools", "scripts"]:
        (tmp_path / folder).mkdir()
    (tmp_path / "project.godot").touch()
    (tmp_path / "original/data").write_text("input")
    (tmp_path / "game/world.tscn").touch()
    (tmp_path / "game/title.tres").write_text(
        '[resource]\nport_mode = "D"\nentry_scene = "res://game/world.tscn"\nchecks_path = "res://game/checks.json"'
    )
    (tmp_path / "game/checks.json").write_text('{"shop":{"expect":{"coins":5}}}')
    revision = inventory(tmp_path)["revision"]
    (tmp_path / "game/source_index.json").write_text(json.dumps({"revision": revision, "units": ["a"]}))
    monkeypatch.setattr(shutil, "which", lambda key: sys.executable)
    monkeypatch.setattr("subprocess.check_output", lambda *a, **kw: "4.7.2")
    converter = "tools/build_shop.py"
    (tmp_path / converter).write_text("raise SystemExit(1)")
    result = workflow(tmp_path, converter)
    assert not result["ok"] and result["stage"] == "convert"
    (tmp_path / converter).write_text(
        'import os, json\nfrom pathlib import Path\nPath("game/coverage.json").write_text(json.dumps('
        '{"revision": os.environ["PORT_SOURCE_REVISION"],"mapped":{"a":"case:shop"},'
        '"unsupported":[],"unresolved":[]}))'
    )
    (tmp_path / "scripts/verify.sh").write_text("""echo 'VNKit coverage: {"case":"shop","hits":[]}'""")
    result = workflow(tmp_path, converter)
    assert result["ok"] and result["stage"] == "verified", result
    assert json.loads((tmp_path / "build/port-state.json").read_text()) == result
    assert "convert exited 1" in (tmp_path / "build/port-history.jsonl").read_text()

    (tmp_path / converter).write_text("open('game/checks.json','w').write('{}')")
    changed = workflow(tmp_path, converter)
    assert not changed["ok"] and "changed source_index or checks" in str(changed["errors"])


def test_interactive_hash_cache_reuses_only_unchanged_files(tmp_path, monkeypatch):
    from vnkit import proof
    (tmp_path / "project.godot").touch()
    (tmp_path / "original").mkdir()
    source = tmp_path / "original/item"
    source.write_bytes(b"first")
    old = workflow(tmp_path)["source"]
    calls = []
    original = proof.hashlib.file_digest
    def count(stream, algo):
        calls.append(stream.name)
        return original(stream, algo)
    monkeypatch.setattr(proof.hashlib, "file_digest", count)
    assert workflow(tmp_path)["source"] == old and not calls
    source.write_bytes(b"other")
    new = workflow(tmp_path)["source"]
    assert old != new and len(calls) == 1
    assert inventory(tmp_path) == new and len(calls) == 2


def test_init_index_sync_files_draft_preview_and_scoped_verify(tmp_path, monkeypatch, capsys):
    import shutil
    import sys

    for folder in ("original", "game", "tools", "scripts", "addons/vnkit"):
        (tmp_path / folder).mkdir(parents=True)
    (tmp_path / "project.godot").touch()
    (tmp_path / "addons/vnkit/stub.gd").write_text("# kit\n")
    (tmp_path / "original/data.xp3").write_bytes(b"game")
    (tmp_path / "original/unins000.exe").write_bytes(b"uninstaller")
    (tmp_path / "original/readme.txt").write_text("docs")
    (tmp_path / "game/world.tscn").touch()
    (tmp_path / "game/title.tres").write_text(
        '[resource]\nport_mode = "D"\nentry_scene = "res://game/world.tscn"\nchecks_path = "res://game/checks.json"'
    )
    (tmp_path / "game/checks.json").write_text('{"shop":{"expect":{"coins":5}}}')
    (tmp_path / "scripts/preview.sh").write_text("exit 0\n")
    (tmp_path / "tools/build_demo.py").write_text(
        'import json, os\nfrom pathlib import Path\n'
        'Path("game/coverage.json").write_text(json.dumps('
        '{"revision": os.environ["PORT_SOURCE_REVISION"], "mapped": {"title": "case:shop"}, '
        '"unsupported": [], "unresolved": []}))\n'
    )
    monkeypatch.setattr(shutil, "which", lambda key: sys.executable)
    monkeypatch.setattr("subprocess.check_output", lambda *a, **kw: "4.7.2")

    # Draft preview succeeds even before source_index.json exists.
    draft = workflow(tmp_path, "tools/build_demo.py", preview=True)
    assert draft["ok"] and draft["stage"] == "previewed" and not draft["release_ready"]
    assert "missing_source_index" in draft["preview_gaps"]

    # --init-index scaffolds files and excludes obvious non-gameplay files.
    assert main(["port", "--root", str(tmp_path), "--init-index", "--targets", "macos"]) == 0
    init_out = json.loads(capsys.readouterr().out)
    assert init_out["ok"] and init_out["files_excluded_draft"] == 2
    idx = json.loads((tmp_path / "game/source_index.json").read_text())
    assert idx["targets"] == ["macos"]
    assert "excluded" in idx["files"]["unins000.exe"]
    assert idx["files"]["data.xp3"] == ["title"]

    # --sync-files preserves custom metadata while reconciling added/removed files.
    idx["adopted_ui"] = {"component:settings": "generic sliders"}
    (tmp_path / "game/source_index.json").write_text(json.dumps(idx))
    (tmp_path / "original/voice.xp3").write_bytes(b"voices")
    (tmp_path / "original/readme.txt").unlink()
    assert main(["port", "--root", str(tmp_path), "--sync-files"]) == 0
    sync_out = json.loads(capsys.readouterr().out)
    assert sync_out["added"] == ["voice.xp3"] and sync_out["removed"] == ["readme.txt"]
    synced = json.loads((tmp_path / "game/source_index.json").read_text())
    assert synced["adopted_ui"] == {"component:settings": "generic sliders"}

    # Scoped verify: first run runs full verify.sh, second iterative run uses --port-only,
    # editing addons/vnkit/ or passing --full-verify returns to full verify.sh.
    (tmp_path / "scripts/verify.sh").write_text(
        'echo "ARGS=$*" > build/last_verify_args.txt\n'
        'echo \'VNKit coverage: {"case":"shop","hits":["obs:shop:coins"]}\'\n'
    )
    first = workflow(tmp_path, "tools/build_demo.py")
    assert first["ok"] and first["verify_scope"] == "full"
    assert (tmp_path / "build/last_verify_args.txt").read_text().strip() == "ARGS="

    second = workflow(tmp_path, "tools/build_demo.py")
    assert second["ok"] and second["verify_scope"] == "port-only"
    assert (tmp_path / "build/last_verify_args.txt").read_text().strip() == "ARGS=--port-only"

    (tmp_path / "addons/vnkit/stub.gd").write_text("# kit changed\n")
    third = workflow(tmp_path, "tools/build_demo.py")
    assert third["ok"] and third["verify_scope"] == "full"
