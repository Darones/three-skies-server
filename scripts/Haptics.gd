extends Node

const SETTINGS_PATH := "user://settings.cfg"
const LEGACY_SETTINGS_PATH := "user://game_settings.cfg"
const SETTINGS_SECTION := "haptics"
const SETTINGS_KEY := "haptics_enabled"
const DEFAULT_ENABLED := true
const MIN_DURATION_MS := 10
const MAX_DURATION_MS := 1000

var enabled := DEFAULT_ENABLED
## Re-entrancy guard: `vibrate` reaches the store SDK through PlatformBridge,
## and a provider must never call back into Haptics (that is an endless loop
## that overflows the WASM stack). A nested entry is dropped instead of
## trusting every current and future provider to keep the one-way flow.
var _vibrating := false


func _ready() -> void:
	var config := ConfigFile.new()
	var loaded := config.load(SETTINGS_PATH) == OK
	var has_setting := loaded and config.has_section_key(SETTINGS_SECTION, SETTINGS_KEY)
	if has_setting:
		enabled = bool(config.get_value(SETTINGS_SECTION, SETTINGS_KEY, DEFAULT_ENABLED))
	else:
		var legacy := ConfigFile.new()
		if legacy.load(LEGACY_SETTINGS_PATH) == OK:
			enabled = bool(legacy.get_value("mobile", "vibration", DEFAULT_ENABLED))
		else:
			enabled = DEFAULT_ENABLED
		save_settings()


func is_enabled() -> bool:
	return enabled


func set_enabled(value: bool) -> void:
	enabled = value
	save_settings()


func save_settings() -> void:
	var config := ConfigFile.new()
	config.load(SETTINGS_PATH)
	config.set_value(SETTINGS_SECTION, SETTINGS_KEY, enabled)
	var error := config.save(SETTINGS_PATH)
	if error != OK:
		push_warning("Haptics: could not save settings: %s" % error_string(error))


func vibrate(duration_ms: int) -> void:
	if not enabled or _vibrating:
		return
	_vibrating = true
	var duration := clampi(duration_ms, MIN_DURATION_MS, MAX_DURATION_MS)
	# A wired store provider owns the device motor through its own SDK call.
	# Until then (and on NONE) the local path below stays in charge, so nothing
	# that vibrates today goes silent.
	if _bridge_vibration_active():
		PlatformBridge.vibrate(duration)
	elif OS.has_feature("web"):
		var code := "if(navigator.vibrate) navigator.vibrate(" + str(duration) + ");"
		JavaScriptBridge.eval(code)
	elif OS.has_feature("mobile"):
		Input.vibrate_handheld(duration)
	_vibrating = false


## Stage 1 runs BridgeNone on every platform: it has no motor, so the direct
## web/mobile calls above keep working until a real provider is selected.
func _bridge_vibration_active() -> bool:
	if PlatformBridge == null:
		return false
	if PlatformBridge.platform == PlatformBridge.Platform.NONE:
		return false
	return PlatformBridge.provider_name() != "bridge_none"
