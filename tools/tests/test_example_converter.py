"""Verify that the minimal reference port converter builds an audit-clean project."""

from __future__ import annotations

import importlib.util
from pathlib import Path

from vnkit import audit

ROOT = Path(__file__).resolve().parents[2]


def test_minimal_port_reference_converter_passes_audit(tmp_path):
    spec = importlib.util.spec_from_file_location(
        "build_sample", ROOT / "examples" / "minimal_port" / "build_sample.py"
    )
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)

    (tmp_path / "game" / "assets").mkdir(parents=True)
    (tmp_path / "game" / "title.tres").write_text(
        '[gd_resource type="Resource" script_class="VNConfig" load_steps=2 format=3]\n'
        '[ext_resource type="Script" path="res://addons/vnkit/core/vn_config.gd" id="1"]\n'
        '[resource]\n'
        'script = ExtResource("1")\n'
        'title = "Sample"\n'
        'locales = PackedStringArray("ja", "ko")\n'
        'default_locale = "ja"\n'
        'default_script = "main"\n'
        'start_label = "start"\n'
        'data_root = "res://game/data"\n'
        'asset_root = "res://game/assets"\n'
        'characters = {"mio": {"ja": "ミオ", "ko": "미오"}}\n'
        'plugins_script = ""\n',
        encoding="utf-8",
    )
    module.build_sample(tmp_path, revision="rev1")
    report = audit.audit_project(tmp_path)
    assert report.ok, report.errors
    assert report.warnings == [], report.warnings
    assert report.stats["scripts"] == 1
    assert report.stats["locales"] == 2
