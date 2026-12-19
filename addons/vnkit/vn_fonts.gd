class_name VNFonts
extends RefCounted
## Locale-aware SystemFont chains covering macOS, Windows and Linux CJK + Latin.
##
## Caches created [SystemFont] instances by `(family, normalized_locale, weight)`
## so locale switches reuse live TextServer font RIDs instead of freeing fonts
## mid-frame. Call [method clear_cache] before engine exit (done automatically by
## [PortKit]) to release cached resources cleanly.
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

static var _cache: Dictionary = {}


static func sans(locale: String = "ja", weight: int = 400, use_cache: bool = true) -> SystemFont:
	var key: String = "sans:%s:%d" % [normalize_locale(locale), weight]
	if use_cache and _cache.has(key):
		return _cache[key] as SystemFont
	var font := SystemFont.new()
	font.font_names = PackedStringArray(_chain(SANS_PRIMARY, locale))
	font.font_weight = weight
	font.allow_system_fallback = true
	if use_cache:
		_cache[key] = font
	return font


static func serif(locale: String = "ja", weight: int = 500, use_cache: bool = true) -> SystemFont:
	var key: String = "serif:%s:%d" % [normalize_locale(locale), weight]
	if use_cache and _cache.has(key):
		return _cache[key] as SystemFont
	var font := SystemFont.new()
	font.font_names = PackedStringArray(_chain(SERIF_PRIMARY, locale))
	font.font_weight = weight
	font.allow_system_fallback = true
	if use_cache:
		_cache[key] = font
	return font


static func mono(weight: int = 400, use_cache: bool = true) -> SystemFont:
	var key: String = "mono:%d" % weight
	if use_cache and _cache.has(key):
		return _cache[key] as SystemFont
	var font := SystemFont.new()
	font.font_names = PackedStringArray(MONO_NAMES)
	font.font_weight = weight
	font.allow_system_fallback = true
	if use_cache:
		_cache[key] = font
	return font


## Wraps a bundled [Font] (or `res://` path to a TTF/OTF/TTC) in a [FontVariation]
## whose fallback chain delegates missing glyphs to the locale's [SystemFont]
## (`"sans"`, `"serif"`, or `"mono"`). Useful when a bundled UI font covers only
## one script (e.g. Hangul) while still needing CJK/Latin fallback.
## Cached automatically and released by [method clear_cache].
static func bundled_with_fallback(
	font_or_path: Variant,
	locale: String = "ja",
	style: String = "sans",
	weight: int = 400,
	use_cache: bool = true,
) -> Font:
	var base: Font = null
	var id_part: String = ""
	if font_or_path is Font:
		base = font_or_path as Font
		id_part = base.resource_path if base.resource_path != "" else str(base.get_instance_id())
	elif font_or_path is String and String(font_or_path) != "":
		id_part = String(font_or_path)
		if ResourceLoader.exists(id_part):
			base = ResourceLoader.load(id_part) as Font
	var norm_loc: String = normalize_locale(locale)
	var fallback: SystemFont = _fallback_for_style(norm_loc, style, weight, use_cache)
	if base == null:
		return fallback
	var key: String = "bundled:%s:%s:%s:%d" % [id_part, norm_loc, style.to_lower(), weight]
	if use_cache and _cache.has(key):
		return _cache[key] as Font
	var variation := FontVariation.new()
	variation.base_font = base
	var fallbacks: Array[Font] = [fallback]
	variation.fallbacks = fallbacks
	if use_cache:
		_cache[key] = variation
	return variation


static func _fallback_for_style(locale: String, style: String, weight: int, use_cache: bool) -> SystemFont:
	var norm_style: String = style.strip_edges().to_lower()
	if norm_style == "serif":
		return serif(locale, weight, use_cache)
	if norm_style == "mono":
		return mono(weight, use_cache)
	return sans(locale, weight, use_cache)


## Releases all cached [Font] resources so no TextServer RIDs remain at exit.
static func clear_cache() -> void:
	_cache.clear()


## Returns the number of currently cached [SystemFont] entries.
static func cache_size() -> int:
	return _cache.size()


## Returns unique printable characters in [param text] that [param font] cannot
## render on the current OS/TextServer (`font.has_char(codepoint) == false`).
static func missing_chars(font: Font, text: String) -> PackedStringArray:
	if font == null or text == "":
		return PackedStringArray()
	var seen: Dictionary = {}
	var missing: Array[String] = []
	for i in range(text.length()):
		var cp: int = text.unicode_at(i)
		if _is_ignorable_codepoint(cp) or seen.has(cp):
			continue
		seen[cp] = true
		if not font.has_char(cp):
			missing.append(String.chr(cp))
	missing.sort()
	return PackedStringArray(missing)


static func _is_ignorable_codepoint(cp: int) -> bool:
	if cp <= 0x20 or cp == 0x7F or cp == 0x00A0 or cp == 0x3000:
		return true
	if cp >= 0x0080 and cp <= 0x009F:
		return true
	if cp in [0x00AD, 0x200B, 0x200C, 0x200D, 0x200E, 0x200F, 0x2060, 0xFEFF]:
		return true
	if cp >= 0xFE00 and cp <= 0xFE0F:
		return true
	return false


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
