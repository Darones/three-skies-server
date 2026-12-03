class_name BridgeOK
extends "res://scripts/platform_bridge_base.gd"

## OK (Odnoklassniki) provider of the platform bridge.
##
## The project has no `OKSDK` copy on the page: OK is served by the same VK
## Bridge shell as VK (`tools/web_export.py` injects `vk-bridge.min.js` for
## every launcher), and `scripts/platform/ok_adapter.gd` already walks the whole
## OK sign-in chain:
##   1. signed `local_access_token` from the launch URL -> server `/auth/ok`;
##   2. mobile web: OK uid from the launch URL -> `/auth/ok` identity;
##   3. desktop: `VKWebAppGetAuthToken` (append_local) -> `/auth/ok`, and
##      `VKWebAppGetUserInfo` + its uid -> `/auth/ok` identity.
## This provider reuses that tested chain through the `Platform` autoload
## instead of a second SDK copy, and only keeps a direct link-URL fallback
## (token, then uid) for the case where the OK adapter is not the active one.
##
## What is real here:
##   ads       -> Platform (ok_adapter: Check/ShowNativeAds through the shell)
##   purchases -> Platform (VKWebAppShowOrderBox; the server grants shards on
##                /ok/pay and the client never adds currency)
##   vibration -> navigator.vibrate (browser motor; the shell has no OK taptic
##                call). Haptics owns the player setting and the NONE path.
##   cloud     -> local mirror files: the OK page exposes no app storage and the
##                server has no keyed cloud endpoint, so `user://cloud_ok_*.json`
##                is the honest answer. The server profile (`/profile`,
##                `/progress`) stays the source of truth.
##
## Nothing blocks: every SDK call answers through a signal or a callback, and a
## call off the web is a safe no-op.

const CLOUD_PREFIX := "user://cloud_ok_"
const CLOUD_SUFFIX := ".json"
# Keys become file names, so anything outside this alphabet is dropped.
const KEY_ALPHABET := "abcdefghijklmnopqrstuvwxyz0123456789_-"

# The launcher names the OK account differently depending on the shell;
# `logged_user_id` is what the OK iframe puts into the launch URL.
const UID_KEYS := ["logged_user_id", "vk_ok_user_id", "ok_user_id", "user_id"]

var _auth_busy := false
var _ready_cache := -1 ## -1 unknown, 1 bridge shell seen. A negative answer is not cached: the shell may still be loading.


func setup() -> void:
	refresh_player()


func is_ready() -> bool:
	if _ready_cache == 1:
		return true
	var bridge: Variant = _web_bridge()
	if bridge == null:
		return false
	var probe: Variant = bridge.call(
		"eval",
		"(typeof window.vkBridge !== 'undefined' && window.vkBridge && typeof window.vkBridge.send === 'function')",
		true
	)
	if probe is bool and bool(probe):
		_ready_cache = 1
		return true
	# A launcher-marked page is OK even before the shell script finishes loading.
	return not _ok_launch_marker().is_empty()


## Signs in through the platform adapter's OK chain (token, then bridge
## identity, then the uid fallback), and keeps a direct link-URL path for a
## build where the active adapter is not the OK one.
func open_auth() -> void:
	if _auth_busy:
		return
	if not is_ready():
		refresh_player()
		return
	_auth_busy = true
	_auth_async()


func refresh_player() -> void:
	var meta := autoload_node("MetaProgression")
	var server_id := ""
	var nick := ""
	var session := ""
	if meta != null:
		server_id = _clean_id(str(meta.get("player_id")))
		nick = str(meta.get("player_nickname")).strip_edges()
		session = str(meta.get("session_token")).strip_edges()
	var uid := _ok_user_id()
	# The OK account id keys the server pair (platform, id); the local profile id
	# is the fallback while the player is still a guest.
	player_id = uid if not uid.is_empty() else server_id
	player_name = nick
	authorized = not session.is_empty() or _platform_authenticated()


## OK signs the player with the `local_access_token` of the launch URL, which
## the game server verifies through the OK API. That token is the signed player
## blob; without it there is nothing to hand over.
func get_signed_player_data(cb: Callable) -> void:
	_respond(cb, _local_access_token())


func save_cloud(key: String, data: Dictionary) -> void:
	var path := _cloud_path(key)
	if path.is_empty():
		return
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("[BridgeOK] cloud save failed: %s" % path)
		return
	file.store_string(JSON.stringify(data))
	file.close()


func load_cloud(key: String, cb: Callable) -> void:
	var stored: Dictionary = {}
	var path := _cloud_path(key)
	if not path.is_empty() and FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			stored = parsed
	_respond(cb, stored)


func show_ad(rewarded: bool = false) -> void:
	_show_ad_async(rewarded)


func buy(product_id: String, developer_payload: String = "") -> void:
	_buy_async(product_id, developer_payload)


## OK has no product catalogue call in this build: prices live in the OK
## cabinet, so an empty list is the honest answer instead of a price table.
func get_products(cb: Callable) -> void:
	_respond(cb, [])


## OK orders are settled by the server callback (/ok/pay): the client must not
## mark an order as consumed, there is nothing local to release.
func consume_purchase(_purchase_id: String) -> void:
	pass


func vibrate(ms: int = 30) -> void:
	# The device motor is driven here, not by Haptics: this call arrives FROM
	# Haptics.vibrate (Haptics -> PlatformBridge -> provider), so handing it
	# back would be an endless loop that overflows the WASM stack.
	var bridge: Variant = _web_bridge()
	if bridge != null:
		var script := "if(navigator.vibrate) navigator.vibrate(%d);" % clampi(ms, 10, 1000)
		bridge.call("eval", script, true)
		return
	if OS.has_feature("mobile"):
		Input.vibrate_handheld(clampi(ms, 10, 1000))


## VKWebAppInit is already sent by the shell (index.html) before the engine
## starts; OK has no separate "game started" event to report.
func notify_game_started() -> void:
	pass


# --- auth -------------------------------------------------------------------


func _auth_async() -> void:
	var applied := false
	var platform := autoload_node("Platform")
	if platform != null and String(platform.get("platform_id")) == "ok" \
			and platform.has_method("authenticate"):
		var adapter_result: Variant = await platform.call("authenticate")
		applied = bool(adapter_result)
	if not applied:
		applied = await _auth_from_launch_url()
	_auth_busy = false
	refresh_player()
	if applied:
		player_ready.emit(player_id, player_name, true)


## Direct path for the link-URL identity: the signed token first, then the OK
## uid the launcher puts into the URL. Both land in NetworkClient, which keeps
## the shared `/auth/ok` slot and reports `auth_in_progress` while the lobby's
## own sign-in holds it.
func _auth_from_launch_url() -> bool:
	var net := autoload_node("NetworkClient")
	if net == null:
		return false
	var token := _local_access_token()
	if not token.is_empty():
		var token_result: Dictionary = await net.call("auth_ok", token)
		if _apply_profile(token_result):
			# Never log the token itself: only which path signed the player in.
			print("[BridgeOK] auth path=token (local_access_token)")
			return true
		if String(token_result.get("error", "")) == "auth_in_progress":
			return false
	var uid := _ok_user_id()
	if not uid.is_valid_int():
		return false
	var identity_result: Dictionary = await net.call("auth_ok_identity", uid, "", "")
	if not _apply_profile(identity_result):
		return false
	print("[BridgeOK] auth path=identity-url")
	return true


## Applies the server profile exactly like the platform adapters do, so the
## bridge and the lobby always end up with the same MetaProgression state.
func _apply_profile(result: Dictionary) -> bool:
	if not bool(result.get("success", false)):
		return false
	var profile: Dictionary = result.get("profile", {})
	var player_id_number := int(profile.get("player_id", 0))
	var token := String(profile.get("session_token", ""))
	if player_id_number <= 0 or token.is_empty():
		return false
	var meta := autoload_node("MetaProgression")
	if meta == null:
		return false
	var net := autoload_node("NetworkClient")
	if net != null:
		net.set("session_token", token)
	meta.set("player_id", player_id_number)
	meta.set("session_token", token)
	meta.set("account_level", maxi(1, int(profile.get("level", 1))))
	meta.call("apply_server_progress", profile, false)
	meta.call(
		"apply_server_profile",
		player_id_number,
		int(profile.get("sky_shards", 0)),
		profile.get("unlocked_wings", []),
		profile.get("unlocked_weapons", []),
		String(profile.get("nickname", "")),
		bool(profile.get("nickname_custom", false)),
		int(profile.get("matches_played", 0)),
		bool(profile.get("novice", false))
	)
	meta.call("persist_local")
	return true


# --- existing platform code -------------------------------------------------


func _show_ad_async(rewarded: bool) -> void:
	var platform := autoload_node("Platform")
	var method := "show_rewarded_ad" if rewarded else "show_interstitial"
	if platform == null or String(platform.get("platform_id")) != "ok" \
			or not platform.has_method(method):
		ad_finished.emit.call_deferred(false)
		return
	var shown: Variant = await platform.call(method, "bridge")
	ad_finished.emit(bool(shown))


## The OK order box opens through the VK Bridge shell; the shards are granted
## by the server callback (/ok/pay), never by the client.
func _buy_async(product_id: String, _developer_payload: String) -> void:
	var platform := autoload_node("Platform")
	if platform == null or String(platform.get("platform_id")) != "ok" \
			or not platform.has_method("purchase") \
			or not platform.has_method("is_purchase_available") \
			or not bool(platform.call("is_purchase_available")):
		purchase_finished.emit.call_deferred(false, product_id, "UNAVAILABLE")
		return
	var result: Dictionary = await platform.call("purchase", product_id)
	if bool(result.get("success", false)):
		purchase_finished.emit(true, product_id, "")
		return
	var reason := String(result.get("error", "")).strip_edges().to_upper()
	if reason.is_empty():
		reason = "FAILED"
	purchase_finished.emit(false, product_id, reason)


# --- launch URL -------------------------------------------------------------


func _local_access_token() -> String:
	var platform := autoload_node("Platform")
	if platform != null and platform.has_method("get_local_access_token"):
		return String(platform.call("get_local_access_token")).strip_edges()
	return _url_param("local_access_token")


func _ok_user_id() -> String:
	for key in UID_KEYS:
		var value := _url_param(key)
		if not value.is_empty():
			return value
	return ""


## OK marks its iframe in the launch URL (`local_access_token`, `ok_client`,
## `vk_client=ok`, `platform=ok`) and in the referrer; either one is enough to
## call the page an OK page before the shell finished loading.
func _ok_launch_marker() -> String:
	for key in ["local_access_token", "ok_client", "platform", "vk_client"]:
		var value := _url_param(key).to_lower()
		if value.is_empty():
			continue
		if key == "platform" and value != "ok":
			continue
		if key == "vk_client" and value != "ok":
			continue
		return value
	var bridge: Variant = _web_bridge()
	if bridge == null:
		return ""
	var referrer := str(bridge.call("eval", "String(document.referrer || '')", true)).to_lower()
	if referrer.contains("ok.ru"):
		return "referrer"
	return ""


## Reads one parameter from the query and from the hash fragment. The URL is
## read as one string because an eval'd object crosses the bridge with its own
## conversion rules.
func _url_param(param_name: String) -> String:
	var bridge: Variant = _web_bridge()
	if bridge == null:
		return ""
	var raw: Variant = bridge.call(
		"eval",
		"String(window.location.search || '') + '#' + String(window.location.hash || '')",
		true
	)
	var text := String(raw).strip_edges().replace("#", "&").replace("?", "&")
	var prefix := param_name + "="
	for pair in text.split("&", false):
		if pair.begins_with(prefix):
			return pair.substr(prefix.length()).uri_decode().strip_edges()
	return ""


func _platform_authenticated() -> bool:
	var platform := autoload_node("Platform")
	if platform == null or String(platform.get("platform_id")) != "ok" \
			or not platform.has_method("is_authenticated"):
		return false
	return bool(platform.call("is_authenticated"))


# --- values -----------------------------------------------------------------


func _clean_id(value: String) -> String:
	var cleaned := value.strip_edges()
	if cleaned == "0" or cleaned == "0.0" or cleaned == "null":
		return ""
	return cleaned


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


func _web_bridge() -> Variant:
	if not OS.has_feature("web") or not Engine.has_singleton("JavaScriptBridge"):
		return null
	return Engine.get_singleton("JavaScriptBridge")
