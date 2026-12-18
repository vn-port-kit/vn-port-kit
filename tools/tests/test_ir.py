"""Tests for the Python IR validator (parity with VNScript/VNCondition in GDScript)."""

from __future__ import annotations

import pytest

from vnkit import ir


def _doc(instructions, version=1):
    return {"ir_version": version, "script_id": "main", "instructions": instructions}


def test_valid_document_passes():
    doc = _doc([
        {"op": "label", "name": "start"},
        {"op": "bgm", "id": "theme", "loop": True, "fade": 0.5, "vol": 0.8},
        {"op": "if", "cond": "trust >= 2 && !angry && name == \"Haru\"", "target": "start"},
        {"op": "choice", "options": [
            {"text": "t_a", "target": "start", "cond": "flag", "set": {"var": "x", "operator": "+=", "value": 1}},
            {"text": "t_b", "target": "start"},
        ]},
        {"op": "wait", "sec": 0.0},
        {"op": "char_show", "char": "mio", "pose": "smile", "pos": 0.5},
        {"op": "end"},
    ])
    assert ir.validate_document(doc) == []


@pytest.mark.parametrize("expr", [
    "trust >= 2 && flag",
    "not (x == 1)",
    "!(trust < 2)",
    "name == 'it\\'s'",
    "quote == \"it's\"",
    "true",
    "false",
    "flag and not other",
    "(a or b) && c",
    "-2 < delta",
    "ratio < -0.25",
    "score == 3.0 || score == 4",
    "route == 'mio'",
    "trust",
])
def test_valid_conditions(expr):
    assert ir.validate_condition(expr) == ""


@pytest.mark.parametrize("expr", [
    "",
    "   ",
    "trust >=",
    "(trust > 1",
    "trust > 1)",
    "name == \"unterminated",
    "trust @ 2",
    "trust + 1",
    "&& flag",
    "trust >= 2 &&",
    "好感度 >= 1",
    "trust >= ２",
])
def test_invalid_conditions(expr):
    assert ir.validate_condition(expr) != ""


def test_document_reports_invalid_conditions_and_fields():
    doc = _doc([
        {"op": "label", "name": "start"},
        {"op": "if", "cond": "trust >=", "target": "start"},
        {"op": "choice", "options": [{"text": "t_a", "target": "start", "cond": "(broken"}]},
        {"op": "choice", "options": [{"text": "t_a", "target": "start", "set": {"var": "x", "operator": "**", "value": 1}}]},
        {"op": "bgm", "id": "theme", "fade": -1},
        {"op": "bgm", "id": "theme", "fade": "fast"},
        {"op": "wait", "sec": True},
        {"op": "char_show", "char": "mio", "pose": "smile", "pos": True},
    ])
    errors = ir.validate_document(doc)
    assert len(errors) == 7, errors
    assert any("(if): invalid condition" in e for e in errors)
    assert any("option 0 invalid condition" in e for e in errors)
    assert any("invalid set operator" in e for e in errors)
    assert sum("(bgm): 'fade'" in e for e in errors) == 2
    assert any("(wait)" in e for e in errors)
    assert any("(char_show)" in e for e in errors)


def test_ir_version_accepts_1_and_1_point_0_only():
    assert ir.validate_document(_doc([{"op": "end"}], version=1)) == []
    assert ir.validate_document(_doc([{"op": "end"}], version=1.0)) == []
    for bad in (1.5, 2, True, "1", None):
        errors = ir.validate_document(_doc([{"op": "end"}], version=bad))
        assert any("unsupported ir_version" in e for e in errors), bad


def test_document_structure_errors():
    assert ir.validate_document("nope") == ["script root must be a JSON object"]
    assert any("instructions" in e for e in ir.validate_document({"ir_version": 1}))
    errors = ir.validate_document(_doc([
        {"op": "label", "name": "start"},
        {"op": "label", "name": "start"},
        {"op": "jump", "target": "nowhere"},
        {"op": "teleport"},
        {"op": "say"},
        {"op": "set", "var": "x", "operator": "="},
        "not-an-object",
    ]))
    assert any("duplicate label" in e for e in errors)
    assert any("unknown label 'nowhere'" in e for e in errors)
    assert any("unknown op 'teleport'" in e for e in errors)
    assert any("missing required field 'text'" in e for e in errors)
    assert any("missing required field 'value'" in e for e in errors)
    assert any("expected an object" in e for e in errors)


def test_cross_script_jump_skips_local_label_check():
    doc = _doc([
        {"op": "label", "name": "start"},
        {"op": "jump", "target": "start", "script": "epilogue"},
        {"op": "jump", "target": "missing", "script": "main"},
    ])
    errors = ir.validate_document(doc)
    assert len(errors) == 1
    assert "unknown label 'missing'" in errors[0]


@pytest.mark.parametrize("bad", [
    {"op": "jump", "target": ""},
    {"op": "jump", "target": "start", "script": ""},
    {"op": "call", "target": " "},
    {"op": "choice", "options": [{"text": "yes", "target": ""}]},
    {"op": "if", "target": None, "cond": "true"},
    {"op": [], "target": {}},
])
def test_reject_bad_flow(bad):
    assert ir.validate_document(_doc([{"op": "label", "name": "start"}, bad]))
