extends Node

## Font fallback chain for the UI.
##
## Philosopher covers 538 codepoints and none of the decorative glyphs the UI
## wants (arrows, diamonds, ticks, stars, warning). On desktop
## `allow_system_fallback=true` hides that by pulling glyphs out of the OS, but
## the web export ships no system fonts, so every one of those characters drew a
## tofu square in a browser.
##
## This autoload (first in project.godot) mutates the *cached* FontFile
## instances, the same objects the theme and the ~15 `preload()` sites get back
## from ResourceLoader, so one edit covers every label without touching a single
## preload site or the ignored `.import` files.
##
## Chain, in order:
##   1. Alegreya-Variable - already in the project, covers → ← ↑ ↓ ↔ ◆ ◇ ■ □ ▲ ▼
##      ▶ ◀ ≤ ≥ ≈ − (and Latin).
##   2. NotoSansSymbols2 - covers what Alegreya lacks: ★ ☆ ● ○ ✓ ✔ ✗ ✕ ⚠.
##
## Emoji (U+1F300+) stay uncovered on purpose: Noto Color Emoji is ~10 MB and
## needs a colour-font path the Compatibility renderer does not take, so an
## emoji in a nickname is still a tofu square.

const REGULAR_PATH := "res://assets/fonts/Philosopher-Regular.ttf"
const BOLD_PATH := "res://assets/fonts/Philosopher-Bold.ttf"
const THEME_PATH := "res://assets/fonts/fantasy_theme.tres"

## Ordered fallbacks: arrows/shapes/math first, symbol dingbats second.
const FALLBACK_PATHS := [
	"res://assets/fonts/Alegreya-Variable.ttf",
	"res://assets/fonts/NotoSansSymbols2-Regular.ttf",
]

## Characters the chain is expected to draw; a missing one means the shipped
## font set changed and the audit (tools/font_coverage_audit.py) should be rerun.
## Written as escapes on purpose: tools/glyph_guard.py rejects the literal
## glyphs anywhere in scripts/, and this list is the one legitimate place for
## them (it is a coverage probe, not UI text).
const PROBE_TEXT := "\u2192\u2190\u2191\u2193\u2194\u25C6\u25C7\u25A0\u25A1\u25B2\u25BC\u25B6\u25C0\u25CF\u25CB\u2605\u2606\u2713\u2714\u2717\u2715\u26A0\u2264\u2265\u2248\u2212"

## Strong references to every patched FontFile.
##
## The ResourceLoader cache does not keep an imported font alive on its own: when
## the last reference drops (as it does when _ready() returns), the patched
## instance is freed and the next `preload()` reads a fresh one with an empty
## fallbacks array. Holding them here is what makes the patch apply to scripts
## parsed after this autoload.
var _patched: Array[Font] = []

## The project theme, kept alive for the same reason.
var _theme: Theme


func _ready() -> void:
	var chain := _load_fallbacks()
	if chain.is_empty():
		push_warning("UiFonts: no fallback font could be loaded, decorative glyphs will be tofu in the web build")
		return
	var regular := load(REGULAR_PATH) as FontFile
	var bold := load(BOLD_PATH) as FontFile
	_kept(regular)
	_kept(bold)
	_install(regular, chain)
	_install(bold, chain)
	_install_theme(chain)
	_report(regular, bold, chain)


## Keeps `font` (and its fallbacks) alive for the whole session.
func _kept(font: Font) -> void:
	if font != null and font not in _patched:
		_patched.append(font)


## Fallback fonts that actually loaded, without duplicate paths.
func _load_fallbacks() -> Array[Font]:
	var chain: Array[Font] = []
	for path in FALLBACK_PATHS:
		if not ResourceLoader.exists(path):
			push_warning("UiFonts: fallback font missing: %s" % path)
			continue
		var font := load(path) as Font
		if font == null:
			push_warning("UiFonts: fallback font failed to load: %s" % path)
			continue
		if font not in chain:
			chain.append(font)
	return chain


## Appends the chain to `font.fallbacks`, keeping whatever the import settings
## already declared and skipping fonts that are already there.
func _install(font: FontFile, chain: Array[Font]) -> void:
	if font == null:
		return
	var merged: Array[Font] = []
	for existing in font.fallbacks:
		if existing != null and existing not in merged:
			merged.append(existing)
	for extra in chain:
		if extra != font and extra not in merged:
			merged.append(extra)
	if merged.size() != font.fallbacks.size() or merged != font.fallbacks:
		font.fallbacks = merged


## The project theme points at the same cached Philosopher-Regular resource, so
## _install() usually already covered it; this makes the guarantee explicit and
## also catches a theme that was re-pointed at its own font copy.
func _install_theme(chain: Array[Font]) -> void:
	if not ResourceLoader.exists(THEME_PATH):
		return
	var theme := load(THEME_PATH) as Theme
	if theme == null:
		return
	var default_font := theme.default_font
	if default_font is FontFile:
		_kept(default_font)
		_install(default_font, chain)
	# The theme itself stays referenced by Godot's ThemeDB once it is the
	# project theme; keep it anyway so a probe that loads it by path sees the
	# same patched font.
	if _theme == null:
		_theme = theme


## Cheap self-check: count the probe glyphs the chain cannot draw and say so
## once in the log, so a broken font set shows up in the editor and CI runs.
func _report(font: FontFile, bold: FontFile, chain: Array[Font]) -> void:
	print("[UiFonts] fallback chain %d font(s) -> regular %d, bold %d" % [
		chain.size(),
		font.fallbacks.size() if font else -1,
		bold.fallbacks.size() if bold else -1])
	if font == null:
		return
	var missing := ""
	for i in PROBE_TEXT.length():
		var code := PROBE_TEXT.unicode_at(i)
		if not font.has_char(code):
			missing += PROBE_TEXT[i]
	if not missing.is_empty():
		push_warning("UiFonts: fallback chain still misses %s (U+%04X...)" % [
			missing, missing.unicode_at(0)])
