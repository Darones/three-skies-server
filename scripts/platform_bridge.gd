extends Node

## Single entry point for platform services: sign-in, cloud saves, ads,
## purchases and vibration.
##
## The game calls `PlatformBridge.*` only; the SDK of one store lives in a
## provider (a PlatformBridgeBase subclass). Stage 1 runs the local BridgeNone
## provider on every platform, so the game behaves exactly as before the
## bridge existed.

enum Platform { NONE, VK, OK, PIKABU }

signal player_ready(id: String, name: String, authorized: bool)
signal ad_finished(rewarded: bool)
signal purchase_finished(success: bool, product_id: String, reason: String)

const ProviderScript := preload("res://scripts/platform_bridge_base.gd")
const BridgeNoneScript := preload("res://scripts/bridge_none.gd")
const PLATFORM_LABELS := ["none", "vk", "ok", "pikabu"]

var platform: int = Platform.NONE
var player_id: String = ""
var player_name: String = ""
var authorized: bool = false

var _provider: ProviderScript = null
var _provider_name := ""
## Identity last published through `player_ready`. Providers may report the same
## identity more than once (the Pikabu SDK answers setup, the first poll and
## `userAuthorized` with the same object), so the autoload is the one place that
## decides what counts as a new player. Both the provider signal and the public
## `refresh_player()` go through `_publish_identity()`.
var _published_identity := ""
## Re-entrancy guard for the cloud mirror. `save_cloud` is fire-and-forget and
## never touches the game state, but a provider that answers from inside the
## call must not be able to start a second save before the first one returns.
var _cloud_save_busy := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	setup()


## Chooses the provider for the detected platform and initializes it. Safe to
## call twice: an already initialized bridge is kept.
func setup() -> void:
	if _provider != null:
		return
	platform = _detect_platform()
	_provider = _create_provider(platform)
	_provider_name = _provider.get_script().resource_path.get_file().get_basename()
	_provider.platform = platform
	_provider.player_ready.connect(_on_provider_player_ready)
	_provider.ad_finished.connect(_on_provider_ad_finished)
	_provider.purchase_finished.connect(_on_provider_purchase_finished)
	_provider.setup()
	_sync_identity()
	_publish_identity()
	print("[PlatformBridge] platform=%s provider=%s ready=%s player=%s" % [
		platform_name(), _provider_name, is_ready(), player_id,
	])


func is_ready() -> bool:
	return _provider != null and _provider.is_ready()


## True once a store gave us an identity of its own (a signed-in account or the
## SDK's guest id). The id is an opaque string: VK and the game server use
## numbers, Pikabu hands out ids like `u-123`, so nothing here parses it.
func has_external_identity() -> bool:
	return not player_id.strip_edges().is_empty()


func platform_name() -> String:
	if platform >= 0 and platform < PLATFORM_LABELS.size():
		return String(PLATFORM_LABELS[platform])
	return "none"


func provider_name() -> String:
	return _provider_name


func open_auth() -> void:
	if _provider != null:
		_provider.open_auth()


## Re-reads id/nickname/authorized from the provider and reports them. The
## signal fires only when the identity really changed; a provider that already
## emitted `player_ready` for this change makes this call a silent no-op.
func refresh_player() -> void:
	if _provider != null:
		_provider.refresh_player()
	_sync_identity()
	_publish_identity()


func get_signed_player_data(cb: Callable) -> void:
	if _provider == null:
		if cb.is_valid():
			cb.call_deferred("")
		return
	_provider.get_signed_player_data(cb)


## Fire-and-forget mirror of the local save. This method never reads, writes or
## calls back into MetaProgression: the provider may fail, time out or answer
## late, and none of that may start another `_save_meta()` (that chain is what
## used to overflow the stack). A nested call is dropped instead.
func save_cloud(key: String, data: Dictionary) -> void:
	if _provider == null or _cloud_save_busy:
		return
	_cloud_save_busy = true
	_provider.save_cloud(key, data)
	_cloud_save_busy = false


func load_cloud(key: String, cb: Callable) -> void:
	if _provider == null:
		if cb.is_valid():
			cb.call_deferred({})
		return
	_provider.load_cloud(key, cb)


func show_ad(rewarded: bool = false) -> void:
	if _provider == null:
		ad_finished.emit.call_deferred(false)
		return
	_provider.show_ad(rewarded)


func buy(product_id: String, developer_payload: String = "") -> void:
	if _provider == null:
		purchase_finished.emit.call_deferred(false, product_id, "UNAVAILABLE")
		return
	_provider.buy(product_id, developer_payload)


func get_products(cb: Callable) -> void:
	if _provider == null:
		if cb.is_valid():
			cb.call_deferred([])
		return
	_provider.get_products(cb)


func consume_purchase(purchase_id: String) -> void:
	if _provider != null:
		_provider.consume_purchase(purchase_id)


func vibrate(ms: int = 30) -> void:
	if _provider != null:
		_provider.vibrate(ms)


func notify_game_started() -> void:
	if _provider != null:
		_provider.notify_game_started()


func _sync_identity() -> void:
	if _provider == null:
		return
	player_id = _provider.player_id
	player_name = _provider.player_name
	authorized = _provider.authorized


## Publishes the current identity at most once. The id is kept as the string the
## provider reported (Pikabu account ids are not numeric) and only stripped of
## surrounding spaces, because an empty id means "no external identity yet".
func _publish_identity() -> void:
	var clean_id := player_id.strip_edges()
	if clean_id.is_empty():
		return
	player_id = clean_id
	var key := "%s\n%s\n%s" % [clean_id, player_name, str(authorized)]
	if key == _published_identity:
		return
	_published_identity = key
	player_ready.emit(player_id, player_name, authorized)


func _on_provider_player_ready(id: String, name: String, is_authorized: bool) -> void:
	player_id = String(id)
	player_name = String(name)
	authorized = is_authorized
	_publish_identity()


func _on_provider_ad_finished(rewarded: bool) -> void:
	ad_finished.emit(rewarded)


func _on_provider_purchase_finished(success: bool, product_id: String, reason: String) -> void:
	purchase_finished.emit(success, product_id, reason)


## Stage 1: every platform runs the local provider. VK / OK / Pikabu providers
## replace the matching branch as their SDK work lands.
func _create_provider(platform_id: int) -> ProviderScript:
	if platform_id == Platform.OK:
		var ok_provider: ProviderScript = load("res://scripts/bridge_ok.gd").new()
		return ok_provider
	if platform_id == Platform.VK:
		var vk_provider: ProviderScript = load("res://scripts/bridge_vk.gd").new()
		return vk_provider
	if platform_id == Platform.PIKABU:
		var pkb_provider: ProviderScript = load("res://scripts/bridge_pikabu.gd").new()
		return pkb_provider
	return BridgeNoneScript.new()


## The page itself is the authority on the web: the shell (`tools/web_export.py`)
## sets `window.PLATFORM` from the host, the referrer and the launch URL before
## the engine starts, and it is the only source that knows a page is Pikabu.
## DeviceProfile only guesses (`is_vk` is simply "vkBridge exists"), which is
## exactly why a Pikabu page used to come up as VK: the Pikabu wrapper ships the
## VK Bridge script too. Device flags are read only when the page says nothing.
func _detect_platform() -> int:
	var declared := _web_platform()
	if not declared.is_empty():
		return _platform_from_name(declared)
	# No answer from the page (direct build, older shell, blocked eval). The
	# host name is still the one signal the VK Bridge script cannot fake, so it
	# is checked before the device flags.
	var host := _web_host()
	if not host.is_empty() and (host == "pikabu.ru" or host.ends_with(".pikabu.ru")):
		return Platform.PIKABU
	var profile := _device_profile()
	if profile != null:
		if _profile_flag(profile, "is_vk"):
			return Platform.VK
		if _profile_flag(profile, "is_ok"):
			return Platform.OK
		var named := str(profile.get("platform_name")).strip_edges().to_lower()
		match named:
			"vk":
				return Platform.VK
			"ok":
				return Platform.OK
			"pikabu":
				return Platform.PIKABU
	return Platform.NONE


## Maps the shell's answer to the enum. Anything that is not a known store
## (`none`, or a value a newer shell adds) means "not a store page": the flags
## are not consulted, because guessing is what turned Pikabu into VK.
func _platform_from_name(declared: String) -> int:
	match declared.strip_edges().to_lower():
		"pikabu":
			return Platform.PIKABU
		"vk":
			return Platform.VK
		"ok":
			return Platform.OK
	return Platform.NONE


func _device_profile() -> Node:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		var root := (loop as SceneTree).root
		if root != null:
			return root.get_node_or_null("DeviceProfile")
	return null


func _profile_flag(profile: Node, field: String) -> bool:
	var value: Variant = profile.get(field)
	return typeof(value) == TYPE_BOOL and bool(value)


func _web_host() -> String:
	if not OS.has_feature("web"):
		return ""
	if not Engine.has_singleton("JavaScriptBridge"):
		return ""
	var bridge := Engine.get_singleton("JavaScriptBridge")
	if not bridge.has_method("eval"):
		return ""
	var host: Variant = bridge.call("eval", "window.location.host", true)
	return str(host).strip_edges().to_lower()


## `window.PLATFORM` as the shell set it: `pikabu`, `vk`, `ok` or `none`. An
## empty string means the page did not answer at all (no bridge, an older shell,
## a blocked eval), which is different from an explicit `none`.
func _web_platform() -> String:
	if not OS.has_feature("web"):
		return ""
	if not Engine.has_singleton("JavaScriptBridge"):
		return ""
	var bridge := Engine.get_singleton("JavaScriptBridge")
	if not bridge.has_method("eval"):
		return ""
	var declared: Variant = bridge.call("eval", "String(window.PLATFORM || '')", true)
	if not declared is String:
		return ""
	return (declared as String).strip_edges().to_lower()
