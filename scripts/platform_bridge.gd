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
	print("[PlatformBridge] platform=%s provider=%s ready=%s player=%s" % [
		platform_name(), _provider_name, is_ready(), player_id,
	])


func is_ready() -> bool:
	return _provider != null and _provider.is_ready()


func platform_name() -> String:
	if platform >= 0 and platform < PLATFORM_LABELS.size():
		return String(PLATFORM_LABELS[platform])
	return "none"


func provider_name() -> String:
	return _provider_name


func open_auth() -> void:
	if _provider != null:
		_provider.open_auth()


## Re-reads id/nickname/authorized from the provider and reports them.
func refresh_player() -> void:
	if _provider != null:
		_provider.refresh_player()
	_sync_identity()
	player_ready.emit(player_id, player_name, authorized)


func get_signed_player_data(cb: Callable) -> void:
	if _provider == null:
		if cb.is_valid():
			cb.call_deferred("")
		return
	_provider.get_signed_player_data(cb)


func save_cloud(key: String, data: Dictionary) -> void:
	if _provider != null:
		_provider.save_cloud(key, data)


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


func _on_provider_player_ready(id: String, name: String, is_authorized: bool) -> void:
	player_id = id
	player_name = name
	authorized = is_authorized
	player_ready.emit(player_id, player_name, authorized)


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


## DeviceProfile owns the runtime platform flags. `is_ok` and `platform_name`
## do not exist yet; both reads are optional so the field can appear without
## touching this file.
func _detect_platform() -> int:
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
	# Pikabu has no SDK marker in the launch URL: the host name is the only
	# signal, and it exists on the web build only.
	var host := _web_host()
	if not host.is_empty() and (host == "pikabu.ru" or host.ends_with(".pikabu.ru")):
		return Platform.PIKABU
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
