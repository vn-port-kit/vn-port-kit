"""Tests for the KiriKiri / KAG-subset adapter."""

from __future__ import annotations

import json

import pytest

from vnkit import ir
from vnkit.adapters import kirikiri
from vnkit.xp3 import pack_directory


def _compile(text: str, script_id: str = "main"):
    instructions, table, warnings = kirikiri.compile_scenario(text, script_id, source="main.ks")
    doc = ir.document(script_id, instructions, source="main.ks")
    return instructions, table, warnings, doc


def _ops(instructions):
    return [i["op"] for i in instructions]


def test_basic_dialogue_speakers_and_voice():
    text = """
; comment line
// another comment
*start
#mio
こんにちは、[name]！
[voice storage="v_001"]「やっと来たね」
#
ナレーション。
#mio
「さようなら」
"""
    ins, table, warnings, doc = _compile(text)
    assert ir.validate_document(doc) == []
    assert _ops(ins) == ["label", "say", "say", "say", "say"]
    assert ins[0] == {"op": "label", "name": "start"}
    assert ins[1] == {"op": "say", "speaker": "mio", "text": "t_0001"}
    assert ins[2] == {"op": "say", "speaker": "mio", "text": "t_0002", "voice": "v_001"}
    assert ins[3] == {"op": "say", "speaker": "", "text": "t_0003"}
    assert ins[4]["speaker"] == "mio"
    assert table["t_0001"] == "こんにちは、[name]！"
    assert table["t_0002"] == "「やっと来たね」"
    assert table["t_0003"] == "ナレーション。"
    assert warnings == []


def test_inline_markup_normalisation():
    text = (
        "*start\n"
        "夜空を[ruby text=\"よこぎ\"]横切[/ruby]る[ruby=ほし]星[/ruby]。[l]二行目[r]三行目\n"
        "待って[w time=\"500\"]ね[w]と[em]強調[/em]と[p]ページ\n"
        "[b]太字[/b][i]斜体[/i][color=#ffcc00]色[/color][name]と[var=title]\n"
    )
    ins, table, _, _ = _compile(text)
    assert table["t_0001"] == (
        "夜空を[ruby=よこぎ]横切[/ruby]る[ruby=ほし]星[/ruby]。[br]二行目[br]三行目"
    )
    assert table["t_0002"] == (
        "待って[w=500]ね[w=300]と[b]強調[/b]と[br][wc]ページ"
    )
    assert table["t_0003"] == "[b]太字[/b][i]斜体[/i][color=#ffcc00]色[/color][name]と[var=title]"


def test_stage_audio_and_effect_commands():
    text = """
*start
@bg storage="bg_room" trans="fade" time="700"
@bgm storage="bgm_theme" loop="false" fadein="1200" vol="0.8"
@se storage="se_click" vol="0.5"
@show char="mio" pose="smile" pos="center" layer="2" flip="true" time="300"
@show char="shiori" pose="calm" pos="0.25" time="150"
@hide char="mio" time="100"
@hideall
@cg storage="cg_01" trans="fade" time="600"
@cg_hide time="200"
@fx name="shake" strength="6" dur="0.25" label="boom"
@transition kind="fade_out" time="400"
@movie storage="opening" loop="true" skippable="false"
@wait time="500"
@textclear
@bgm_stop fadeout="900"
@end
"""
    ins, _, _, doc = _compile(text)
    assert ir.validate_document(doc) == []
    by_op = {}
    for i in ins:
        by_op.setdefault(i["op"], []).append(i)
    assert by_op["bg"][0] == {"op": "bg", "id": "bg_room", "trans": "fade", "dur": 0.7}
    assert by_op["bgm"][0] == {"op": "bgm", "id": "bgm_theme", "loop": False, "fade": 1.2, "vol": 0.8}
    assert by_op["se"][0] == {"op": "se", "id": "se_click", "vol": 0.5}
    assert by_op["char_show"][0] == {
        "op": "char_show", "char": "mio", "pose": "smile", "pos": "center",
        "layer": 2, "flip": True, "trans": "fade", "dur": 0.3,
    }
    assert by_op["char_show"][1]["pos"] == 0.25
    assert by_op["char_show"][1]["layer"] == 0
    assert by_op["char_show"][1]["flip"] is False
    assert by_op["char_hide"][0] == {"op": "char_hide", "char": "mio", "trans": "fade", "dur": 0.1}
    assert by_op["char_hide_all"][0] == {"op": "char_hide_all"}
    assert by_op["cg_show"][0] == {"op": "cg_show", "id": "cg_01", "trans": "fade", "dur": 0.6}
    assert by_op["cg_hide"][0] == {"op": "cg_hide", "trans": "fade", "dur": 0.2}
    assert by_op["fx"][0] == {"op": "fx", "name": "shake", "params": {"strength": 6, "dur": 0.25, "label": "boom"}}
    assert by_op["transition"][0] == {"op": "transition", "kind": "fade_out", "dur": 0.4}
    assert by_op["movie"][0] == {"op": "movie", "id": "opening", "loop": True, "skippable": False}
    assert by_op["wait"][0] == {"op": "wait", "sec": 0.5}
    assert by_op["text_clear"][0] == {"op": "text_clear"}
    assert by_op["bgm_stop"][0] == {"op": "bgm_stop", "fade": 0.9}
    assert by_op["end"][0] == {"op": "end"}


def test_playbgm_and_cleartext_aliases():
    ins, _, _, _ = _compile('*start\n@playbgm storage="bgm_x"\n@cleartext\n@end\n')
    assert ins[1] == {"op": "bgm", "id": "bgm_x", "loop": True, "fade": 0.5, "vol": 1.0}
    assert ins[2] == {"op": "text_clear"}


def test_jump_call_return_and_set():
    text = """
*start
@set var="trust" op="+=" value="1"
@set var="name" op="=" value="Haru"
@set var="ratio" operator="=" value="0.5"
@set var="ok" op="=" value="true"
@call target="*sub"
@jump target="*after"
*sub
@return
*after
@jump target="*start" storage="epilogue.ks"
@end
"""
    ins, _, _, doc = _compile(text)
    assert ir.validate_document(doc) == []
    assert ins[1] == {"op": "set", "var": "trust", "operator": "+=", "value": 1}
    assert ins[2] == {"op": "set", "var": "name", "operator": "=", "value": "Haru"}
    assert ins[3] == {"op": "set", "var": "ratio", "operator": "=", "value": 0.5}
    assert ins[4] == {"op": "set", "var": "ok", "operator": "=", "value": True}
    assert ins[5] == {"op": "call", "target": "sub"}
    assert ins[6] == {"op": "jump", "target": "after"}
    assert {"op": "ret"} in ins
    assert {"op": "jump", "target": "start", "script": "epilogue"} in ins


def test_if_elsif_else_nested_compilation():
    text = """
*start
@if exp="f.trust >= 2"
@set var="tier" op="=" value="2"
@elsif exp="f.trust == 1 && !f.angry"
@set var="tier" op="=" value="1"
@else
@set var="tier" op="=" value="0"
@endif
@if exp="sf.route == 'mio'"
@if exp="f.tier > 0"
@say_ok
@endif
@endif
@end
"""
    text = text.replace("@say_ok\n", "")
    ins, _, _, doc = _compile(text)
    assert ir.validate_document(doc) == []
    # Outer if: inverted condition jumps to else label; elsif chain works.
    ifs = [i for i in ins if i["op"] == "if"]
    assert ifs[0]["cond"] == "!(trust >= 2)"
    assert ifs[1]["cond"] == "!(trust == 1 && !angry)"
    assert ifs[2]["cond"] == "!(route == 'mio')"
    assert ifs[3]["cond"] == "!(tier > 0)"
    labels = {i["name"] for i in ins if i["op"] == "label"}
    assert len(labels) >= 8  # start + generated else/endif labels
    # Every generated label is unique and every jump target resolves.
    assert len(labels) == len([i for i in ins if i["op"] == "label"])


def test_choice_links_and_conditions():
    text = """
*start
#shiori
「手伝う？」
[link target="*help"]「もちろん」[/link]
[link target="*watch" cond="f.trust >= 1"]「見せて」[/link]
*help
#mio
「ありがとう」
@jump target="*end"
*watch
@jump target="*end"
*end
@end
"""
    ins, table, _, doc = _compile(text)
    assert ir.validate_document(doc) == []
    choices = [i for i in ins if i["op"] == "choice"]
    assert len(choices) == 1
    options = choices[0]["options"]
    assert options == [
        {"text": "t_0002", "target": "help"},
        {"text": "t_0003", "target": "watch", "cond": "trust >= 1"},
    ]
    assert table["t_0002"] == "「もちろん」"
    assert table["t_0003"] == "「見せて」"
    # Choice is emitted before the target label.
    idx = ins.index(choices[0])
    assert ins[idx + 1] == {"op": "label", "name": "help"}


def test_multiple_links_on_one_line():
    ins, table, _, doc = _compile('*start\n[link target="*a"]A[/link] [link target="*b"]B[/link]\n*a\n@jump target="*end"\n*b\n*end\n@end\n')
    assert ir.validate_document(doc) == []
    opts = [i for i in ins if i["op"] == "choice"][0]["options"]
    assert [o["target"] for o in opts] == ["a", "b"]
    assert table["t_0001"] == "A"


def test_plugin_chapter_define_and_textid():
    text = """
@define id="ch_01" text="第一章　[ruby text='ほし']星[/ruby]"
@define id="t_brew" text="星の調合"
*start
@chapter text="ch_01"
@plugin id="star_brew" var="brew_score" title="t_brew" options="t_brew" scores="2,1,0" fallback="1" loop="true"
@textid id="t_custom"
#mio
「カスタムID」
@textid id="t_link_a"
[link target="*end"]選択肢[/link]
*end
@end
"""
    ins, table, _, doc = _compile(text)
    assert ir.validate_document(doc) == []
    assert table["ch_01"] == "第一章　[ruby=ほし]星[/ruby]"
    assert table["t_brew"] == "星の調合"
    assert table["t_custom"] == "「カスタムID」"
    assert table["t_link_a"] == "選択肢"
    chapter = [i for i in ins if i["op"] == "chapter"][0]
    assert chapter == {"op": "chapter", "text": "ch_01"}
    plugin = [i for i in ins if i["op"] == "plugin"][0]
    assert plugin["id"] == "star_brew"
    assert plugin["var"] == "brew_score"
    assert plugin["args"] == {"title": "t_brew", "options": "t_brew", "scores": "2,1,0", "fallback": 1, "loop": True}
    # Custom text ids do not consume sequential ids (t_0001 stays available).
    assert "t_0001" not in table


def test_textid_does_not_consume_sequential_ids():
    text = '*start\n@textid id="t_pinned"\n一行目\n二行目\n@textid id="t_pinned_2"\n三行目\n四行目\n@end\n'
    ins, table, _, doc = _compile(text)
    assert ir.validate_document(doc) == []
    assert [i["text"] for i in ins if i["op"] == "say"] == ["t_pinned", "t_0001", "t_pinned_2", "t_0002"]
    assert "t_0003" not in table


def test_volume_values_above_one_are_percentages():
    ins, _, _, doc = _compile(
        '*start\n@bgm storage="b" vol="50"\n@se storage="s" vol="0.25"\n@se storage="s2" vol="150"\n@end\n'
    )
    assert ir.validate_document(doc) == []
    assert ins[1]["vol"] == 0.5
    assert ins[2]["vol"] == 0.25
    assert ins[3]["vol"] == 1.0


def test_cp932_scenario_is_decoded(tmp_path):
    src = tmp_path / "src"
    (src / "scenario").mkdir(parents=True)
    text = "*start\n#mio\n「こんにちは、世界！」\nおわり\n@end\n"
    (src / "scenario" / "main.ks").write_bytes(text.encode("cp932"))
    out = tmp_path / "data"
    report = kirikiri.build(src, out)
    assert report.scripts == ["main"]
    table = json.loads((out / "text" / "ja.json").read_text(encoding="utf-8"))
    assert table["t_0001"] == "「こんにちは、世界！」"
    assert table["t_0002"] == "おわり"
    doc = json.loads((out / "scripts" / "main.vns").read_text(encoding="utf-8"))
    assert ir.validate_document(doc) == []


def test_undecodable_scenario_is_reported(tmp_path):
    src = tmp_path / "src"
    (src / "scenario").mkdir(parents=True)
    # 0x81 followed by 0x20 is an invalid CP932 sequence and not valid UTF-8.
    (src / "scenario" / "main.ks").write_bytes(b"*start\n\x81\x20\n")
    with pytest.raises(kirikiri.KAGCompileError, match="UTF-8 or CP932"):
        kirikiri.build(src, tmp_path / "data")


def test_expression_conversion_strips_flag_prefixes():
    assert kirikiri._convert_expr("f.trust >= 2") == "trust >= 2"
    assert kirikiri._convert_expr("sf.flag == 1 && !f.other") == "flag == 1 && !other"
    assert kirikiri._convert_expr("tf.title == 'x'") == "title == 'x'"


def test_compile_errors_are_reported_with_line_numbers():
    with pytest.raises(kirikiri.KAGCompileError, match="main.ks:2: unknown command '@bogus'"):
        kirikiri.compile_scenario("*start\n@bogus x=\"1\"\n", "main", source="main.ks")
    with pytest.raises(kirikiri.KAGCompileError, match="missing required attribute 'storage'"):
        kirikiri.compile_scenario("*start\n@bg trans=\"fade\"\n", "main", source="main.ks")
    with pytest.raises(kirikiri.KAGCompileError, match="unclosed @if"):
        kirikiri.compile_scenario("*start\n@if exp=\"true\"\n", "main", source="main.ks")
    with pytest.raises(kirikiri.KAGCompileError, match="@endif without matching @if"):
        kirikiri.compile_scenario("*start\n@endif\n", "main", source="main.ks")
    with pytest.raises(kirikiri.KAGCompileError, match="@else without matching @if"):
        kirikiri.compile_scenario("*start\n@if exp=\"true\"\n@else\n@else\n@endif\n", "main", source="main.ks")
    with pytest.raises(kirikiri.KAGCompileError, match="@elsif without matching @if"):
        kirikiri.compile_scenario("*start\n@if exp=\"true\"\n@else\n@elsif exp=\"false\"\n@endif\n", "main", source="main.ks")
    with pytest.raises(kirikiri.KAGCompileError, match="duplicate label"):
        kirikiri.compile_scenario("*start\n*start\n", "main", source="main.ks")
    with pytest.raises(kirikiri.KAGCompileError, match="duplicate text id"):
        kirikiri.compile_scenario('@define id="x" text="A"\n@define id="x" text="B"\n*start\n', "main", source="main.ks")
    with pytest.raises(kirikiri.KAGCompileError, match="unsupported operator"):
        kirikiri.compile_scenario('*start\n@set var="x" op="**" value="1"\n', "main", source="main.ks")
    with pytest.raises(kirikiri.KAGCompileError, match="missing required attribute 'exp'"):
        kirikiri.compile_scenario("*start\n@if\n@endif\n", "main", source="main.ks")
    with pytest.raises(kirikiri.KAGCompileError, match="without target"):
        kirikiri.compile_scenario("*start\n[link]x[/link]\n", "main", source="main.ks")


def _make_source_tree(tmp_path):
    src = tmp_path / "src"
    (src / "scenario").mkdir(parents=True)
    (src / "scenario" / "main.ks").write_text(
        '@define id="ch_01" text="第一章"\n'
        "*start\n"
        '@chapter text="ch_01"\n'
        '@bg storage="bg_room"\n'
        '@show char="mio" pose="smile" pos="center"\n'
        "#mio\n"
        "こんにちは\n"
        '[link target="*a"]はい[/link]\n'
        '[link target="*b"]いいえ[/link]\n'
        "*a\n@end\n"
        "*b\n@end\n",
        encoding="utf-8",
    )
    (src / "scenario" / "epilogue.ks").write_text("*start\n#\nおわり\n@end\n", encoding="utf-8")
    assets = src / "assets"
    files = {
        "bg/room.png": b"png",
        "chars/mio/smile.png": b"png",
        "cg/cg_01.jpg": b"jpg",
        "ui/title_bg.jpg": b"jpg",
        "audio/bgm/theme.ogg": b"ogg",
        "audio/se/click.wav": b"wav",
        "audio/voice/v_001.ogg": b"ogg",
        "movies/opening.ogv": b"ogv",
        "fonts/custom.ttf": b"ttf",
        "bg/room.png.import": b"sidecar",
        ".DS_Store": b"junk",
    }
    for rel, data in files.items():
        path = assets / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
    translations = tmp_path / "translations.csv"
    translations.write_text(
        "id,ja,ko,en,note\n"
        "ch_01,第一章,제1장,Chapter 1,\n"
        "t_0001,こんにちは,안녕하세요,Hello,\n"
        "t_0002,はい,네,Yes,\n"
        "t_0003,いいえ,아니요,No,\n"
        "t_0004,おわり,끝,The End,\n"
        "__ui.save,セーブ,저장,Save,\n"
        "t_9999,古い,오래됨,Stale,stale id\n",
        encoding="utf-8",
    )
    return src, translations


def test_build_directory_outputs(tmp_path):
    src, translations = _make_source_tree(tmp_path)
    out = tmp_path / "data"
    report = kirikiri.build(src, out, translations=translations)
    # main.ks is compiled first so its text ids come first.
    assert report.scripts == ["main", "epilogue"]
    assert report.text_count == 5  # ch_01 + 3 main lines + 1 epilogue line
    assert report.assets == {"images": 4, "audio": 3, "movies": 1}
    assert any("fonts/custom.ttf" in w for w in report.warnings)
    assert any("t_9999" in w for w in report.warnings)
    assert report.translations == {"ja": 2, "ko": 7, "en": 7}

    main_doc = json.loads((out / "scripts" / "main.vns").read_text(encoding="utf-8"))
    assert ir.validate_document(main_doc) == []
    epilogue_doc = json.loads((out / "scripts" / "epilogue.vns").read_text(encoding="utf-8"))
    assert ir.validate_document(epilogue_doc) == []
    assert epilogue_doc["instructions"][1]["text"] == "t_0004"

    ja = json.loads((out / "text" / "ja.json").read_text(encoding="utf-8"))
    ko = json.loads((out / "text" / "ko.json").read_text(encoding="utf-8"))
    en = json.loads((out / "text" / "en.json").read_text(encoding="utf-8"))
    assert ja["__ui.save"] == "セーブ" and ko["__ui.save"] == "저장" and en["__ui.save"] == "Save"
    assert ko["t_0001"] == "안녕하세요" and en["t_0004"] == "The End"
    assert ko["ch_01"] == "제1장"

    manifest = json.loads((out / "manifest.json").read_text(encoding="utf-8"))
    assert manifest["version"] == 1
    assert manifest["images"] == {
        "bg/room": "res://game/assets/bg/room.png",
        "char/mio/smile": "res://game/assets/chars/mio/smile.png",
        "cg/cg_01": "res://game/assets/cg/cg_01.jpg",
        "ui/title_bg": "res://game/assets/ui/title_bg.jpg",
    }
    assert manifest["audio"] == {
        "bgm/theme": "res://game/assets/audio/bgm/theme.ogg",
        "se/click": "res://game/assets/audio/se/click.wav",
        "voice/v_001": "res://game/assets/audio/voice/v_001.ogg",
    }
    assert manifest["movies"] == {"movie/opening": "res://game/assets/movies/opening.ogv"}


def test_build_from_xp3_matches_directory_build(tmp_path):
    src, translations = _make_source_tree(tmp_path)
    archive = tmp_path / "demo.xp3"
    pack_directory(src, archive)
    out_dir = tmp_path / "out_dir"
    out_xp3 = tmp_path / "out_xp3"
    kirikiri.build(src, out_dir, translations=translations, res_prefix="res://game/assets")
    kirikiri.build(None, out_xp3, translations=translations, xp3=archive, res_prefix="res://game/assets")
    for rel in ["scripts/main.vns", "scripts/epilogue.vns", "text/ja.json", "text/ko.json", "text/en.json", "manifest.json"]:
        assert (out_dir / rel).read_bytes() == (out_xp3 / rel).read_bytes(), rel


def test_build_errors(tmp_path):
    with pytest.raises(FileNotFoundError, match="scenario directory"):
        kirikiri.build(tmp_path / "nope", tmp_path / "out")
    src = tmp_path / "empty_src"
    (src / "scenario").mkdir(parents=True)
    with pytest.raises(kirikiri.KAGCompileError, match="no .ks scenarios"):
        kirikiri.build(src, tmp_path / "out")
    with pytest.raises(ValueError, match="src_dir or xp3"):
        kirikiri.build(None, tmp_path / "out")


def test_scan_manifest_custom_prefix_and_missing_dir(tmp_path):
    assets = tmp_path / "assets"
    (assets / "bg").mkdir(parents=True)
    (assets / "bg" / "room.png").write_bytes(b"x")
    manifest, warnings = kirikiri.scan_manifest(assets, res_prefix="res://custom/assets/")
    assert manifest["images"]["bg/room"] == "res://custom/assets/bg/room.png"
    assert warnings == []
    manifest2, warnings2 = kirikiri.scan_manifest(tmp_path / "missing")
    assert manifest2["images"] == {}
    assert any("not found" in w for w in warnings2)
