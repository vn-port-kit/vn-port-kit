class_name VNTestEnv
extends RefCounted
## Builds an isolated, self-contained VNContext for tests.
##
## Each environment gets its own directory under `user://_vnkit_tests/` containing
## `data/` (scripts, text tables, manifest) and `user/` (profile, saves), so tests
## never touch real player data and can run in any order.

static var _counter: int = 0

var root: String = ""
var data_root: String = ""
var user_dir: String = ""
var config: VNConfig = null
var ctx: VNContext = null


## Creates an environment. Options:
## - `name`: label used in the temp directory name.
## - `configure`: `Callable(config: VNConfig)` to tweak the config before creation.
## - `plugins`: initial plugin handlers.
## - `rng_seed`: initial RNG seed (default 12345).
## - `create_context`: set to `false` to configure data before creating the context.
static func create(opts: Dictionary = {}) -> VNTestEnv:
	_counter += 1
	var env := VNTestEnv.new()
	env.root = "user://_vnkit_tests/%s_%d" % [str(opts.get("name", "t")), _counter]
	env.data_root = env.root.path_join("data")
	env.user_dir = env.root.path_join("user")
	VNStorage.ensure_dir(env.data_root.path_join("scripts"))
	VNStorage.ensure_dir(env.data_root.path_join("text"))
	VNStorage.ensure_dir(env.root.path_join("assets"))

	var cfg := VNConfig.new()
	cfg.title = "Test Title"
	cfg.locales = PackedStringArray(["ja", "ko", "en"])
	cfg.default_locale = "ja"
	cfg.data_root = env.data_root
	cfg.asset_root = env.root.path_join("assets")
	cfg.save_slots = 3
	cfg.enable_devtools = false
	cfg.plugins_script = ""
	if opts.get("configure") is Callable:
		(opts["configure"] as Callable).call(cfg)
	env.config = cfg
	if bool(opts.get("create_context", true)):
		env.build_context(opts)
	return env


## Creates (or recreates) the context from the current config/data on disk.
## A previous context is disposed first so nothing leaks.
func build_context(opts: Dictionary = {}) -> VNContext:
	if ctx != null:
		ctx.dispose()
		ctx = null
	var create_opts: Dictionary = {
		"user_dir": user_dir,
		"rng_seed": int(opts.get("rng_seed", 12345)),
		"plugins": opts.get("plugins", {}),
	}
	if opts.has("audio_parent"):
		create_opts["audio_parent"] = opts["audio_parent"]
	ctx = VNContext.create(config, create_opts)
	return ctx


## Writes a compiled script and clears the script cache.
func write_script(script_id: String, instructions: Array) -> void:
	var data: Dictionary = {
		"ir_version": VNIr.IR_VERSION,
		"script_id": script_id,
		"source": "test",
		"instructions": instructions,
	}
	VNStorage.write_json(data_root.path_join("scripts").path_join(script_id + ".vns"), data)
	if ctx != null:
		ctx.scripts.clear_cache()


## Writes (merges) a locale text table and reloads localisation when a context exists.
func write_text(locale: String, table: Dictionary) -> void:
	var path: String = data_root.path_join("text").path_join(locale + ".json")
	var existing: Variant = VNStorage.read_json(path)
	var merged: Dictionary = existing.duplicate() if existing is Dictionary else {}
	merged.merge(table, true)
	VNStorage.write_json(path, merged)
	if ctx != null:
		ctx.loc.reload()


## Writes a manifest with the given sections.
func write_manifest(images: Dictionary = {}, audio: Dictionary = {}, movies: Dictionary = {}) -> void:
	VNStorage.write_json(data_root.path_join("manifest.json"), {
		"version": 1, "images": images, "audio": audio, "movies": movies,
	})


## Installs a minimal text table (story lines + UI strings) so scripts and the
## bundled default UI resolve cleanly in tests.
func install_default_text() -> void:
	write_text("ja", {
		"t_hello": "こんにちは、[name]！",
		"t_bye": "またね",
		"t_choice_a": "はい",
		"t_choice_b": "いいえ",
		"t_chapter": "第一章",
		"__var.name": "はる",
		"__ui.auto": "オート", "__ui.auto_delay": "オート送り間隔", "__ui.autosave": "オートセーブ",
		"__ui.back": "戻る", "__ui.backlog": "バックログ", "__ui.backlog_empty": "まだ台詞がありません",
		"__ui.bgm_volume": "BGM音量", "__ui.cancel": "キャンセル", "__ui.close": "閉じる",
		"__ui.confirm_quit": "ゲームを終了しますか？", "__ui.confirm_title": "タイトルに戻りますか？",
		"__ui.continue": "つづきから", "__ui.empty_slot": "空きスロット", "__ui.fullscreen": "フルスクリーン",
		"__ui.gallery": "ギャラリー", "__ui.gallery_cg": "思い出CG", "__ui.gallery_empty": "まだ解放されていません",
		"__ui.gallery_music": "音楽", "__ui.instant": "瞬時", "__ui.language": "言語", "__ui.load": "ロード",
		"__ui.locked": "未解放", "__ui.log": "ログ", "__ui.master_volume": "全体音量",
		"__ui.new_game": "はじめから", "__ui.no": "いいえ", "__ui.pause": "メニュー", "__ui.play": "再生",
		"__ui.playtime": "プレイ時間", "__ui.quit": "終了", "__ui.resume": "再開",
		"__ui.return_to_title": "タイトルへ戻る", "__ui.save": "セーブ",
		"__ui.save_load_hint_load": "ロードするデータを選んでください",
		"__ui.save_load_hint_save": "保存先のスロットを選んでください", "__ui.saved": "セーブしました",
		"__ui.se_volume": "効果音音量", "__ui.settings": "設定", "__ui.skip": "スキップ",
		"__ui.skip_unread": "未読もスキップ", "__ui.slot_n": "スロット %d",
		"__ui.stop": "停止", "__ui.stop_voice_on_advance": "進むとボイスを停止",
		"__ui.text_speed": "文字速度", "__ui.title": "タイトル", "__ui.voice_volume": "ボイス音量",
		"__ui.yes": "はい",
	})
	write_text("ko", {
		"t_hello": "안녕, [name]!",
		"t_bye": "또 만나",
		"t_choice_a": "응",
		"t_choice_b": "아니",
		"t_chapter": "제1장",
		"__var.name": "하루",
		"__ui.auto": "자동", "__ui.auto_delay": "자동 진행 간격", "__ui.autosave": "자동 저장",
		"__ui.back": "뒤로", "__ui.backlog": "백로그", "__ui.backlog_empty": "아직 대사가 없습니다",
		"__ui.bgm_volume": "BGM 볼륨", "__ui.cancel": "취소", "__ui.close": "닫기",
		"__ui.confirm_quit": "게임을 종료할까요?", "__ui.confirm_title": "타이틀로 돌아갈까요?",
		"__ui.continue": "이어하기", "__ui.empty_slot": "빈 슬롯", "__ui.fullscreen": "전체 화면",
		"__ui.gallery": "갤러리", "__ui.gallery_cg": "추억 CG", "__ui.gallery_empty": "아직 해금된 항목이 없습니다",
		"__ui.gallery_music": "음악", "__ui.instant": "즉시", "__ui.language": "언어", "__ui.load": "불러오기",
		"__ui.locked": "미해금", "__ui.log": "로그", "__ui.master_volume": "전체 볼륨",
		"__ui.new_game": "새로 시작", "__ui.no": "아니요", "__ui.pause": "메뉴", "__ui.play": "재생",
		"__ui.playtime": "플레이 시간", "__ui.quit": "종료", "__ui.resume": "계속하기",
		"__ui.return_to_title": "타이틀로 돌아가기", "__ui.save": "저장",
		"__ui.save_load_hint_load": "불러올 데이터를 선택하세요",
		"__ui.save_load_hint_save": "저장할 슬롯을 선택하세요", "__ui.saved": "저장했습니다",
		"__ui.se_volume": "효과음 볼륨", "__ui.settings": "설정", "__ui.skip": "스킵",
		"__ui.skip_unread": "안 읽은 대사도 스킵", "__ui.slot_n": "슬롯 %d",
		"__ui.stop": "정지", "__ui.stop_voice_on_advance": "진행 시 보이스 정지",
		"__ui.text_speed": "텍스트 속도", "__ui.title": "타이틀", "__ui.voice_volume": "보이스 볼륨",
		"__ui.yes": "예",
	})
	write_text("en", {
		"t_hello": "Hello, [name]!",
		"t_bye": "See you",
		"t_choice_a": "Yes",
		"t_choice_b": "No",
		"t_chapter": "Chapter 1",
		"__var.name": "Haru",
		"__ui.auto": "Auto", "__ui.auto_delay": "Auto mode delay", "__ui.autosave": "Autosave",
		"__ui.back": "Back", "__ui.backlog": "Backlog", "__ui.backlog_empty": "No dialogue yet.",
		"__ui.bgm_volume": "Music volume", "__ui.cancel": "Cancel", "__ui.close": "Close",
		"__ui.confirm_quit": "Quit the game?", "__ui.confirm_title": "Return to the title screen?",
		"__ui.continue": "Continue", "__ui.empty_slot": "Empty slot", "__ui.fullscreen": "Fullscreen",
		"__ui.gallery": "Gallery", "__ui.gallery_cg": "CG", "__ui.gallery_empty": "Nothing unlocked yet.",
		"__ui.gallery_music": "Music", "__ui.instant": "Instant", "__ui.language": "Language", "__ui.load": "Load",
		"__ui.locked": "Locked", "__ui.log": "Log", "__ui.master_volume": "Master volume",
		"__ui.new_game": "New Game", "__ui.no": "No", "__ui.pause": "Menu", "__ui.play": "Play",
		"__ui.playtime": "Play time", "__ui.quit": "Quit", "__ui.resume": "Resume",
		"__ui.return_to_title": "Return to Title", "__ui.save": "Save",
		"__ui.save_load_hint_load": "Choose a save to continue from.",
		"__ui.save_load_hint_save": "Choose a slot to save into.", "__ui.saved": "Saved",
		"__ui.se_volume": "Sound volume", "__ui.settings": "Settings", "__ui.skip": "Skip",
		"__ui.skip_unread": "Skip unread lines", "__ui.slot_n": "Slot %d",
		"__ui.stop": "Stop", "__ui.stop_voice_on_advance": "Stop voice when advancing",
		"__ui.text_speed": "Text speed", "__ui.title": "Title", "__ui.voice_volume": "Voice volume",
		"__ui.yes": "Yes",
	})


## Removes the environment directory and resets the context.
func cleanup() -> void:
	if ctx != null:
		ctx.dispose()
	ctx = null
	VNStorage.remove_dir(root)


# --- Demo title helpers ---------------------------------------------------------

## Creates a context for the bundled demo title (`res://demo/title.tres`) with an
## isolated user directory and the real plugin registry. When [param plugin_score]
## is >= 0 the `star_brew` plugin is overridden to always return that score (used
## to exercise the good / normal branches deterministically).
static func make_demo_context(user_dir: String, plugin_score: int = -1) -> VNContext:
	var cfg: VNConfig = load("res://demo/title.tres") as VNConfig
	var ctx: VNContext = VNContext.create(cfg, {"user_dir": user_dir, "rng_seed": 4242})
	if plugin_score >= 0:
		ctx.register_plugin("star_brew", func(_args: Dictionary): ctx.runtime.complete_plugin(plugin_score))
	else:
		var helper: Object = (load(cfg.plugins_script) as Script).new()
		helper.call("register", ctx)
	return ctx


## Drives a headless playthrough of the demo. Returns
## `{lines, trace, finished, steps}` where `lines` are the text ids shown in order
## and `trace` is the recorded event array.
static func play_demo(ctx: VNContext, choice_index: int = 0, max_steps: int = 400) -> Dictionary:
	var recorder := VNTraceRecorder.new()
	recorder.attach(ctx)
	var lines: Array[String] = []
	ctx.flow.start()
	recorder.start()
	ctx.flow.new_game()
	var steps: int = 0
	while steps < max_steps and ctx.runtime.state_id != VNRuntime.State.FINISHED:
		steps += 1
		match ctx.runtime.state_id:
			VNRuntime.State.WAIT_INPUT:
				lines.append(str(ctx.runtime.waiting_instruction().get("text", "")))
				ctx.runtime.send_intent(&"advance")
			VNRuntime.State.WAIT_CHOICE:
				ctx.runtime.send_intent(&"choice_selected", {"index": choice_index})
			VNRuntime.State.WAIT_TIMER:
				ctx.runtime.tick(10.0)
			VNRuntime.State.WAIT_PLUGIN:
				# Interactive plugins wait for UI input; complete them with the fallback.
				ctx.runtime.complete_plugin(null)
			_:
				break
	recorder.stop()
	return {
		"lines": lines,
		"trace": recorder.to_array(),
		"finished": ctx.runtime.state_id == VNRuntime.State.FINISHED,
		"steps": steps,
	}
