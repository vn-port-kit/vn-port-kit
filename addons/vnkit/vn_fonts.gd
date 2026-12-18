class_name VNFonts
extends RefCounted
## Locale-aware SystemFont chains covering macOS, Windows and Linux CJK + Latin.
##
## Use directly for quick readable typography, or ship licensed font files under
## `game/assets/fonts/` for pixel-identical rendering.

const SANS_PRIMARY: Dictionary = {
	"ja": ["Hiragino Sans", "Hiragino Kaku Gothic ProN", "Yu Gothic UI", "Meiryo UI", "Noto Sans CJK JP", "Noto Sans JP"],
	"ko": ["Apple SD Gothic Neo", "Malgun Gothic", "Noto Sans CJK KR", "Noto Sans KR", "Hiragino Sans", "Yu Gothic UI"],
	"zh-hant": ["Heiti TC", "Microsoft JhengHei UI", "Noto Sans CJK TC", "Noto Sans TC", "Hiragino Sans GB"],
	"zh": ["Hiragino Sans GB", "Heiti SC", "Microsoft YaHei UI", "Noto Sans CJK SC", "Noto Sans SC"],
	"en": ["Segoe UI", "Helvetica Neue", "Noto Sans", "Arial"],
}

const SERIF_PRIMARY: Dictionary = {
	"ja": ["Hiragino Mincho ProN", "Yu Mincho", "Noto Serif CJK JP", "Noto Serif JP"],
	"ko": ["AppleMyungjo", "Batang", "Noto Serif CJK KR", "Noto Serif KR"],
	"zh-hant": ["Songti TC", "PMingLiU", "Noto Serif CJK TC", "Noto Serif TC"],
	"zh": ["Songti SC", "SimSun", "Noto Serif CJK SC", "Noto Serif SC"],
	"en": ["Georgia", "Times New Roman", "Noto Serif"],
}

const FALLBACK: Array = [
	"Hiragino Sans", "Yu Gothic UI", "Noto Sans CJK JP",
	"Apple SD Gothic Neo", "Malgun Gothic", "Noto Sans CJK KR",
	"Hiragino Sans GB", "Heiti SC", "Microsoft YaHei UI", "Noto Sans CJK SC",
	"Heiti TC", "Microsoft JhengHei UI", "Noto Sans CJK TC",
	"Segoe UI", "Helvetica Neue", "Arial", "sans-serif",
]

const MONO_NAMES: Array = ["SF Mono", "Menlo", "Consolas", "DejaVu Sans Mono", "Noto Sans Mono", "monospace"]


static func sans(locale: String = "ja", weight: int = 400) -> SystemFont:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(_chain(SANS_PRIMARY, locale))
	font.font_weight = weight
	font.allow_system_fallback = true
	return font


static func serif(locale: String = "ja", weight: int = 500) -> SystemFont:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(_chain(SERIF_PRIMARY, locale))
	font.font_weight = weight
	font.allow_system_fallback = true
	return font


static func mono(weight: int = 400) -> SystemFont:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(MONO_NAMES)
	font.font_weight = weight
	font.allow_system_fallback = true
	return font


static func normalize_locale(locale: String) -> String:
	var norm: String = locale.strip_edges().to_lower().replace("_", "-")
	if norm.begins_with("zh-hant") or norm.begins_with("zh-tw") or norm.begins_with("zh-hk") or norm.begins_with("zh-mo"):
		return "zh-hant"
	if norm.begins_with("zh"):
		return "zh"
	if norm.begins_with("ko"):
		return "ko"
	if norm.begins_with("ja"):
		return "ja"
	if norm.begins_with("en"):
		return "en"
	return "en"


static func _chain(primary: Dictionary, locale: String) -> Array:
	var out: Array = []
	var key: String = normalize_locale(locale)
	for name in primary.get(key, []):
		if not name in out:
			out.append(name)
	for name in FALLBACK:
		if not name in out:
			out.append(name)
	return out
