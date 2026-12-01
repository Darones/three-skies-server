class_name BridgeNone
extends "res://scripts/platform_bridge_base.gd"

## Local provider: a desktop build, a direct web build or a lab run. No SDK, no
## network. The player identity comes from MetaProgression (the same nickname
## the lobby already shows), cloud saves are plain files under user://, and
## every paid/rewarded call answers "unavailable" immediately.
##
## This is the stage-1 behavior for every platform: the game keeps working
## exactly as before the bridge existed.

const CLOUD_PREFIX := "user://cloud_"
const CLOUD_SUFFIX := ".json"
# Keys are file names, so anything outside this alphabet is dropped.
const KEY_ALPHABET := "abcdefghijklmnopqrstuvwxyz0123456789_-"


func setup() -> void:
	refresh_player()


func is_ready() -> bool:
	return true


func open_auth() -> void:
	# Nothing to sign in to locally: just re-read the local profile.
	refresh_player()


func refresh_player() -> void:
	var meta := autoload_node("MetaProgression")
	var id := ""
	var nick := ""
	if meta != null:
		var raw_id: Variant = meta.get("player_id")
		if raw_id is int or raw_id is float or raw_id is String:
			id = str(raw_id).strip_edges()
			# MetaProgression uses 0 for "no server account yet".
			if id == "0" or id == "0.0":
				id = ""
		var raw_nick: Variant = meta.get("player_nickname")
		if raw_nick is String:
			nick = (raw_nick as String).strip_edges()
	player_id = id
	player_name = nick
	authorized = not id.is_empty()


func save_cloud(key: String, data: Dictionary) -> void:
	var path := _cloud_path(key)
	if path.is_empty():
		return
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("[BridgeNone] cloud save failed: %s" % path)
		return
	file.store_string(JSON.stringify(data))
	file.close()


func load_cloud(key: String, cb: Callable) -> void:
	var data: Dictionary = {}
	var path := _cloud_path(key)
	if not path.is_empty() and FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			data = parsed
	_respond(cb, data)


func show_ad(_rewarded: bool = false) -> void:
	# No ad SDK. Report "not watched" on the next frame: callers listen for
	# ad_finished and must never wait on a promise that cannot settle.
	ad_finished.emit.call_deferred(false)


func buy(product_id: String, _developer_payload: String = "") -> void:
	purchase_finished.emit.call_deferred(false, product_id, "UNAVAILABLE")


func get_products(cb: Callable) -> void:
	_respond(cb, [])


func notify_game_started() -> void:
	pass


func _cloud_path(key: String) -> String:
	var safe := ""
	var lowered := key.strip_edges().to_lower()
	for i in lowered.length():
		var ch := lowered.substr(i, 1)
		if KEY_ALPHABET.contains(ch):
			safe += ch
	if safe.is_empty():
		return ""
	return CLOUD_PREFIX + safe + CLOUD_SUFFIX
