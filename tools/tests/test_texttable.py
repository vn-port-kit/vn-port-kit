"""Tests for locale text table helpers and the CSV translation workbench."""

from __future__ import annotations

import csv
import json

import pytest

from vnkit import texttable


def _make_data(tmp_path):
    data = tmp_path / "data"
    texttable.write_table(data / "text" / "ja.json", {
        "t_0002": "さようなら",
        "t_0001": "こんにちは、[name]！",
        "ch_01": "第一章",
        "__ui.save": "セーブ",
    })
    texttable.write_table(data / "text" / "ko.json", {
        "t_0001": "안녕, [name]!",
        "__ui.save": "저장",
    })
    texttable.write_table(data / "text" / "en.json", {})
    return data


def test_write_and_load_table_sorts_keys(tmp_path):
    path = tmp_path / "ja.json"
    texttable.write_table(path, {"b": "2", "a": "1"})
    raw = path.read_text(encoding="utf-8")
    assert raw.index('"a"') < raw.index('"b"')
    assert raw.endswith("\n")
    assert texttable.load_table(path) == {"a": "1", "b": "2"}
    assert texttable.load_table(tmp_path / "missing.json") == {}


def test_export_csv_contains_all_locales_and_keys(tmp_path):
    data = _make_data(tmp_path)
    out = tmp_path / "translations.csv"
    counts = texttable.export_csv(data, out)
    assert counts == {"ja": 4, "ko": 2}
    with out.open(encoding="utf-8", newline="") as fh:
        rows = list(csv.reader(fh))
    # ja comes first, other locales follow alphabetically (en, ko).
    assert rows[0] == ["id", "ja", "en", "ko", "note"]
    by_id = {row[0]: row for row in rows[1:]}
    # Rows follow the key order of the primary (ja) table (sorted keys on disk).
    assert [row[0] for row in rows[1:]] == ["__ui.save", "ch_01", "t_0001", "t_0002"]
    assert by_id["t_0001"][1] == "こんにちは、[name]！"
    assert by_id["t_0001"][2] == ""  # en table is empty
    assert by_id["t_0001"][3] == "안녕, [name]!"
    assert by_id["ch_01"][3] == ""
    assert by_id["__ui.save"][3] == "저장"


def test_export_csv_respects_explicit_locale_order(tmp_path):
    data = _make_data(tmp_path)
    out = tmp_path / "custom.csv"
    texttable.export_csv(data, out, locales=["en", "ja"])
    with out.open(encoding="utf-8", newline="") as fh:
        header = next(csv.reader(fh))
    assert header == ["id", "en", "ja", "note"]


def test_import_csv_updates_non_empty_cells_only(tmp_path):
    data = _make_data(tmp_path)
    sheet = tmp_path / "sheet.csv"
    with sheet.open("w", encoding="utf-8", newline="") as fh:
        writer = csv.writer(fh)
        writer.writerow(["id", "ja", "ko", "en", "note"])
        writer.writerow(["t_0001", "こんにちは、[name]！", "안녕, [name]!", "Hello [name]!", "greeting"])
        writer.writerow(["t_0002", "さようなら", "", "Goodbye", ""])
        writer.writerow(["ch_01", "第一章", "제1장", "Chapter 1", ""])
        writer.writerow(["__ui.save", "セーブ", "저장", "Save", ""])
        writer.writerow(["__ui.new", "はじめから", "새로 시작", "New Game", "ui only"])
        writer.writerow(["", "ignored", "ignored", "ignored", ""])
    updated = texttable.import_csv(sheet, data)
    assert updated == {"ja": 1, "ko": 2, "en": 5}
    ja = texttable.load_table(data / "text" / "ja.json")
    ko = texttable.load_table(data / "text" / "ko.json")
    en = texttable.load_table(data / "text" / "en.json")
    assert ja["__ui.new"] == "はじめから"
    assert ja["t_0002"] == "さようなら"  # empty cells never erase existing text
    assert ko["t_0001"] == "안녕, [name]!"
    assert "t_0002" not in ko  # an empty cell does not create a translation
    assert ko["__ui.new"] == "새로 시작"
    assert en["t_0001"] == "Hello [name]!"
    assert en["t_0002"] == "Goodbye"
    # A second import with no changes reports zero updates.
    assert texttable.import_csv(sheet, data) == {"ja": 0, "ko": 0, "en": 0}


def test_import_csv_into_fresh_data_creates_tables(tmp_path):
    # Importing without any pre-existing tables creates the locale tables.
    data = tmp_path / "fresh"
    sheet = tmp_path / "fresh.csv"
    sheet.write_text("id,ja,ko\nx,甲,갑\n", encoding="utf-8")
    assert texttable.import_csv(sheet, data) == {"ja": 1, "ko": 1}
    assert texttable.load_table(data / "text" / "ja.json") == {"x": "甲"}
    assert texttable.load_table(data / "text" / "ko.json") == {"x": "갑"}


def test_import_accepts_utf8_bom_and_reserved_columns(tmp_path):
    data = _make_data(tmp_path)
    sheet = tmp_path / "bom.csv"
    sheet.write_text("\ufeffid,ja,ko,en,note,context,speaker\nx,甲,갑,One,note,ctx,speaker\n", encoding="utf-8")
    updated = texttable.import_csv(sheet, data)
    assert updated == {"ja": 1, "ko": 1, "en": 1}
    assert texttable.load_table(data / "text" / "en.json")["x"] == "One"


def test_import_rejects_bad_header(tmp_path):
    data = _make_data(tmp_path)
    sheet = tmp_path / "bad.csv"
    sheet.write_text("key,ja\nx,甲\n", encoding="utf-8")
    with pytest.raises(ValueError, match="first column"):
        texttable.import_csv(sheet, data)


def test_export_import_roundtrip(tmp_path):
    data = _make_data(tmp_path)
    out = tmp_path / "roundtrip.csv"
    texttable.export_csv(data, out)
    before = {p.name: p.read_text(encoding="utf-8") for p in (data / "text").glob("*.json")}
    texttable.import_csv(out, data)
    after = {p.name: p.read_text(encoding="utf-8") for p in (data / "text").glob("*.json")}
    assert before == after
    json.loads(after["ja.json"])


def test_import_csv_does_not_create_empty_new_locale_table(tmp_path):
    data = tmp_path / "data"
    texttable.write_table(data / "text" / "ja.json", {"t_0001": "こんにちは"})
    sheet = tmp_path / "sheet.csv"
    sheet.write_text("id,ja,fr\nt_0001,こんにちは,\n", encoding="utf-8")
    assert texttable.import_csv(sheet, data) == {"ja": 0, "fr": 0}
    assert not (data / "text" / "fr.json").exists()


def test_export_csv_rejects_empty_locales_list(tmp_path):
    data = _make_data(tmp_path)
    with pytest.raises(ValueError, match="locales"):
        texttable.export_csv(data, tmp_path / "out.csv", locales=[])


def test_export_csv_includes_context_metadata_sidecar(tmp_path):
    data = _make_data(tmp_path)
    meta = data / "text_meta.json"
    meta.write_text(json.dumps({
        "t_0001": {
            "file": "scene01.ks",
            "line": 42,
            "label": "*intro",
            "speaker": "アリス",
            "context": "morning greeting",
            "note": "polite",
        }
    }, ensure_ascii=False), encoding="utf-8")

    out = tmp_path / "with_meta.csv"
    texttable.export_csv(data, out)
    with out.open(encoding="utf-8", newline="") as fh:
        rows = list(csv.reader(fh))
    assert rows[0] == ["id", "source", "speaker", "context", "ja", "en", "ko", "note"]
    by_id = {row[0]: row for row in rows[1:]}
    assert by_id["t_0001"][1] == "scene01.ks:42 *intro"
    assert by_id["t_0001"][2] == "アリス"
    assert by_id["t_0001"][3] == "morning greeting"
    assert by_id["t_0001"][-1] == "polite"

    # Re-importing ignores metadata columns cleanly.
    assert texttable.import_csv(out, data, strict=True) == {"ja": 0, "en": 0, "ko": 0}


def test_import_csv_rejects_duplicate_ids_bad_markup_and_strict_violations_atomically(tmp_path):
    data = _make_data(tmp_path)
    before_ko = (data / "text" / "ko.json").read_text(encoding="utf-8")

    # Duplicate ID row rejected before any file is modified.
    dup = tmp_path / "dup.csv"
    dup.write_text("id,ko\nt_0001,하나\nt_0001,둘\n", encoding="utf-8")
    with pytest.raises(ValueError, match="duplicate id"):
        texttable.import_csv(dup, data)
    assert (data / "text" / "ko.json").read_text(encoding="utf-8") == before_ko

    # Malformed markup rejected atomically.
    bad_mk = tmp_path / "bad_mk.csv"
    bad_mk.write_text("id,ko\nt_0002,[b]열기만 함\n", encoding="utf-8")
    with pytest.raises(ValueError, match="unclosed \\[b\\]"):
        texttable.import_csv(bad_mk, data)
    assert (data / "text" / "ko.json").read_text(encoding="utf-8") == before_ko

    # Strict mode rejects unknown keys and placeholder mismatches.
    unknown = tmp_path / "unknown.csv"
    unknown.write_text("id,ko\nnot_in_primary,안녕\n", encoding="utf-8")
    with pytest.raises(ValueError, match="unknown id"):
        texttable.import_csv(unknown, data, strict=True)

    mismatch = tmp_path / "mismatch.csv"
    mismatch.write_text("id,ko\nt_0001,안녕 이름 빠짐!\n", encoding="utf-8")
    with pytest.raises(ValueError, match="placeholders differ"):
        texttable.import_csv(mismatch, data, strict=True)
    assert (data / "text" / "ko.json").read_text(encoding="utf-8") == before_ko
