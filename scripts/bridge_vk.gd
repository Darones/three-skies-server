class_name BridgeVK
extends PlatformBridgeBase

## VK provider of the platform bridge.
##
## VK signs the launch params in the page URL (`vk_user_id`, `vk_ts`, `sign`).
## Those are the identity the server already accepts today through
## NetworkClient.auth_vk(/auth/vk), so this provider only re-reads them and
## hands them to the same server call; the profile is applied to MetaProgression
## exactly like the old Platform adapter did.
##
## Everything else is either real VK Bridge work (StorageSet/StorageGet) or a
## deliberate hand-off to code that already ships and is tested:
##   ads       -> Platform (vk_adapter: Check/ShowNativeAds, busy guard, timeouts)
##   purchases -> Platform (VKWebAppShowOrderBox; the server grants the shards)
##   vibration -> navigator.vibrate (browser motor; VK's taptic calls have no
##                duration). Haptics owns the player setting and the NONE path.
## A provider never blocks: every bridge call answers through a callback and
## every public method returns at once.

## VK answers a healthy bridge call in well under a second; the budget only
## covers a slow connect, never an ad or a payment (those go through Platform).
const BRIDGE_TIMEOUT_MS := 8000
const STORAGE_TIMEOUT_MS := 8000
# VK keeps 4096 bytes per storage value. Anything longer is refused by the
# bridge, and a silent failure looks like a saved game that is not there.
const STORAGE_VALUE_LIMIT := 4000

## Defined once per page. One callback (`window.__tsBridgeCb`) carries answers
## for every request, tagged with the request id, so a late promise can never
## be mistaken for the next request's answer.
const GLUE_JS := """
(function(){
	if (typeof window.__tsBridgeSend === 'function') return true;
	window.__tsBridgeSend = function(id, method, params, timeoutMs) {
		var settled = false;
		var timer = null;
		function done(result) {
			if (settled) return;
			settled = true;
			if (timer !== null) { try { clearTimeout(timer); } catch (e) {} timer = null; }
			result.id = id;
			try { window.__tsBridgeCb(JSON.stringify(result)); } catch (e) {}
		}
		timer = setTimeout(function() { done({ ok: false, error: 'js_timeout' }); }, timeoutMs);
		var bridge = window.vkBridge;
		if (!bridge || typeof bridge.send !== 'function') {
			done({ ok: false, error: 'bridge_unavailable' });
			return;
		}
		try {
			bridge.send(method, params).then(function(data) {
				done({ ok: true, data: data || {} });
			}).catch(function(err) {
				var message = 'bridge_error';
				try { message = err && err.message ? String(err.message) : JSON.stringify(err); } catch (e) {}
				done({ ok: false, error: message });
			});
		} catch (e) {
			done({ ok: false, error: String(e) });
		}
	};
	return true;
})()
"""

## Reads the signed set from the query and from the hash; VK can put it in
## either. Returns a JSON string because an eval'd object crosses the bridge
## with its own conversion rules, while a string is unambiguous.
const LAUNCH_JS := """
(function(){
	var out = {};
	function add(params) {
		params.forEach(function(value, key) {
			if (key === 'sign' || key.indexOf('vk_') === 0) out[key] = String(value);
		});
	}
	try { add(new URLSearchParams(window.location.search)); } catch (e) {}
	try {
		var hash = String(window.location.hash || '').replace(/^#/, '');
		if (hash) add(new URLSearchParams(hash));
	} catch (e) {}
	return JSON.stringify(out);
})()
"""

var _launch_params: Dictionary = {}
var _launch_read := false
var _vk_user_id := ""
var _vk_name := ""
var _vk_ready_cache := -1 ## -1 unknown, 1 bridge confirmed. A negative answer is not cached: the shell may still be loading the bridge.
var _auth_busy := false
var _js_callback: Variant = null
var _glue_ready := false
var _request_seq := 0
var _pending: Dictionary = {}


func setup() -> void:
	refresh_player()


func is_ready() -> bool:
	return _bridge_available()


func open_auth() -> void:
	if _auth_busy:
		return
	_auth_busy = true
	var params := _read_launch_params()
	if _signed(params):
		# /auth/vk wants the exact signed set VK put in the URL.
		_auth_with_vk(params)
		return
	# A VK iframe can hide the query behind the bridge, so ask the SDK for the
	# same signed set instead of giving up on an empty URL.
	_vk_call(
		"VKWebAppGetLaunchParams",
		{},
		BRIDGE_TIMEOUT_MS,
		Callable(self, "_on_launch_params_for_auth")
	)


func refresh_player() -> void:
	var meta := autoload_node("MetaProgression")
	var server_id := ""
	var nick := ""
	var token := ""
	if meta != null:
		server_id = _clean_id(str(meta.get("player_id")))
		nick = str(meta.get("player_nickname")).strip_edges()
		token = str(meta.get("session_token")).strip_edges()
	var params := _read_launch_params()
	if _vk_user_id.is_empty():
		_vk_user_id = String(params.get("vk_user_id", "")).strip_edges()
	# The platform identity is the VK user id (the server keys accounts by the
	# platform pair), with the local profile id as a standalone fallback.
	player_id = _vk_user_id if not _vk_user_id.is_empty() else server_id
	player_name = nick if not nick.is_empty() else _vk_name
	authorized = _signed(params) or not token.is_empty()


## VK signs launch params itself; there is no separate signed player blob to
## hand to a purchase/receipt endpoint, so the contract gets an empty string.
## `open_auth()` is the path that uses the signature.
func get_signed_player_data(cb: Callable) -> void:
	_respond(cb, "")


func save_cloud(key: String, data: Dictionary) -> void:
	var storage_key := key.strip_edges()
	if storage_key.is_empty():
		return
	var value := JSON.stringify(data)
	if value.length() > STORAGE_VALUE_LIMIT:
		push_warning("[BridgeVK] cloud '%s' is %d chars, VK stores at most 4096" % [
			storage_key, value.length(),
		])
		return
	_vk_call(
		"VKWebAppStorageSet",
		{"key": storage_key, "value": value},
		STORAGE_TIMEOUT_MS,
		Callable(self, "_on_storage_set").bind(storage_key)
	)


func load_cloud(key: String, cb: Callable) -> void:
	var storage_key := key.strip_edges()
	if storage_key.is_empty():
		_respond(cb, {})
		return
	_vk_call(
		"VKWebAppStorageGet",
		{"keys": [storage_key]},
		STORAGE_TIMEOUT_MS,
		Callable(self, "_on_storage_get").bind(storage_key, cb)
	)


func show_ad(rewarded: bool = false) -> void:
	_show_ad_async(rewarded)


func buy(product_id: String, developer_payload: String = "") -> void:
	_buy_async(product_id, developer_payload)


## VK has no product catalogue endpoint: the order box is priced by the VK
## cabinet, so there is nothing to enumerate. An empty list is the honest
## answer, not a hardcoded price table.
func get_products(cb: Callable) -> void:
	_respond(cb, [])


## VK orders are settled by the server callback (/vk/pay): the client must not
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
## starts; VK has no separate "game started" event to report.
func notify_game_started() -> void:
	pass


# --- auth -------------------------------------------------------------------


func _auth_with_vk(params: Dictionary) -> void:
	_vk_user_id = String(params.get("vk_user_id", _vk_user_id)).strip_edges()
	_vk_call(
		"VKWebAppGetUserInfo",
		{},
		BRIDGE_TIMEOUT_MS,
		Callable(self, "_on_user_info_for_auth").bind(params)
	)


func _on_launch_params_for_auth(result: Dictionary) -> void:
	if not bool(result.get("ok", false)):
		_auth_busy = false
		return
	var data: Variant = result.get("data", {})
	var params := {}
	if data is Dictionary:
		for key in (data as Dictionary).keys():
			var name := String(key)
			# Never mix URL and bridge values: each set has its own signature.
			if name == "sign" or name.begins_with("vk_"):
				params[name] = String((data as Dictionary)[key])
	if not _signed(params):
		_auth_busy = false
		return
	_launch_params = params
	_launch_read = true
	_auth_with_vk(params)


func _on_user_info_for_auth(result: Dictionary, params: Dictionary) -> void:
	var avatar := ""
	if bool(result.get("ok", false)):
		var data: Variant = result.get("data", {})
		if data is Dictionary:
			var user: Dictionary = data
			var name := _display_name(user)
			if not name.is_empty():
				_vk_name = name
			avatar = String(user.get("photo_200", user.get("photo_100", "")))
	# The name is cosmetic; the signature is what proves the identity, so a
	# failed user-info read must not cancel the sign-in.
	_auth_request(params, _vk_name, avatar)


func _auth_request(params: Dictionary, display_name: String, avatar: String) -> void:
	# Looked up at runtime: the provider must also load in a bare tool script
	# where autoload globals are not registered.
	var net: Variant = autoload_node("NetworkClient")
	if net == null:
		_auth_busy = false
		refresh_player()
		return
	var result: Dictionary = await net.auth_vk(params, display_name, avatar)
	if String(result.get("error", "")) == "auth_in_progress":
		# The lobby's own VK sign-in holds the shared slot; it will apply the
		# same profile, so this request is simply dropped.
		_auth_busy = false
		refresh_player()
		return
	var applied := _apply_server_profile(result)
	_auth_busy = false
	refresh_player()
	if applied:
		player_ready.emit(player_id, player_name, true)


func _apply_server_profile(result: Dictionary) -> bool:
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
	meta.call("apply_server_profile",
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
	if platform == null or String(platform.get("platform_id")) != "vk" \
			or not platform.has_method(method):
		ad_finished.emit.call_deferred(false)
		return
	var shown: bool = await platform.call(method, "bridge")
	ad_finished.emit(shown)


func _buy_async(product_id: String, _developer_payload: String) -> void:
	var platform := autoload_node("Platform")
	if platform == null or not platform.has_method("purchase") \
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


# --- VK Bridge plumbing -----------------------------------------------------


func _vk_call(method: String, params: Dictionary, timeout_ms: int, cb: Callable) -> void:
	if not _bridge_available():
		_respond(cb, {"ok": false, "error": "bridge_unavailable"})
		return
	var bridge: Variant = Engine.get_singleton("JavaScriptBridge")
	var window: Variant = bridge.call("get_interface", "window")
	if window == null:
		_respond(cb, {"ok": false, "error": "bridge_unavailable"})
		return
	if _js_callback == null:
		_js_callback = bridge.call("create_callback", Callable(self, "_on_vk_js"))
	if _js_callback == null:
		_respond(cb, {"ok": false, "error": "bridge_unavailable"})
		return
	if not _glue_ready:
		var glue: Variant = bridge.call("eval", GLUE_JS, true)
		if glue is bool and not bool(glue):
			_respond(cb, {"ok": false, "error": "bridge_unavailable"})
			return
		_glue_ready = true
	# The callback object must be reachable from the page for the answer to
	# come back; it is re-assigned on every call in case the page reloaded.
	window.__tsBridgeCb = _js_callback
	_request_seq += 1
	var request_id := _request_seq
	_pending[request_id] = cb
	var script := "window.__tsBridgeSend(%d, %s, %s, %d);" % [
		request_id, JSON.stringify(method), JSON.stringify(params), timeout_ms,
	]
	var started: Variant = bridge.call("eval", script, true)
	if started is bool and not bool(started):
		_pending.erase(request_id)
		_respond(cb, {"ok": false, "error": "bridge_unavailable"})
		return
	_watchdog(request_id, timeout_ms)


## A backgrounded tab stops JavaScript timers, so the page-side timeout above
## may never fire. This engine-side guard settles the caller anyway; both
## paths land in `_on_vk_js`/`_respond`, and the first answer wins because the
## pending entry is removed on settlement.
func _watchdog(request_id: int, timeout_ms: int) -> void:
	var tree := _scene_tree()
	if tree == null:
		return
	await tree.create_timer(float(timeout_ms) / 1000.0 + 0.5).timeout
	if not _pending.has(request_id):
		return
	var cb: Callable = _pending[request_id]
	_pending.erase(request_id)
	_respond(cb, {"ok": false, "error": "timeout"})


func _on_vk_js(args: Array) -> void:
	if args.is_empty():
		return
	var parsed: Variant = JSON.parse_string(String(args[0]))
	if not parsed is Dictionary:
		return
	var result: Dictionary = parsed
	var request_id := int(result.get("id", -1))
	if not _pending.has(request_id):
		# Late answer to a request the watchdog already settled.
		return
	var cb: Callable = _pending[request_id]
	_pending.erase(request_id)
	_respond(cb, result)


func _on_storage_set(result: Dictionary, key: String) -> void:
	if not bool(result.get("ok", false)):
		push_warning("[BridgeVK] cloud save '%s' failed: %s" % [
			key, String(result.get("error", "bridge_error")),
		])


func _on_storage_get(result: Dictionary, key: String, cb: Callable) -> void:
	var value := ""
	if bool(result.get("ok", false)):
		var data: Variant = result.get("data", {})
		if data is Dictionary:
			var payload: Dictionary = data
			var entries: Variant = payload.get("keys", [])
			if entries is Array:
				for entry in entries:
					if entry is Dictionary and String((entry as Dictionary).get("key", "")) == key:
						value = String((entry as Dictionary).get("value", ""))
						break
			if value.is_empty() and payload.has(key):
				# Some bridge builds answer with the bare map {key: value}.
				value = String(payload.get(key, ""))
	var out: Dictionary = {}
	if not value.is_empty():
		var parsed: Variant = JSON.parse_string(value)
		if parsed is Dictionary:
			out = parsed
	_respond(cb, out)


func _bridge_available() -> bool:
	if _vk_ready_cache == 1:
		return true
	if _web_bridge() == null:
		return false
	var bridge: Variant = Engine.get_singleton("JavaScriptBridge")
	var probe: Variant = bridge.call(
		"eval",
		"(typeof window.vkBridge !== 'undefined' && window.vkBridge && typeof window.vkBridge.send === 'function')",
		true
	)
	if probe is bool and bool(probe):
		_vk_ready_cache = 1
		return true
	# A signed launch URL means the page was opened by VK even if the bridge
	# object is still loading; the provider stays usable in that case.
	return _signed(_read_launch_params())


func _read_launch_params() -> Dictionary:
	if _launch_read:
		return _launch_params
	_launch_read = true
	if _web_bridge() == null:
		return _launch_params
	var bridge: Variant = Engine.get_singleton("JavaScriptBridge")
	var raw: Variant = bridge.call("eval", LAUNCH_JS, true)
	if raw is String:
		var parsed: Variant = JSON.parse_string(String(raw))
		if parsed is Dictionary:
			_launch_params = parsed
	return _launch_params


func _signed(params: Dictionary) -> bool:
	for required in ["vk_user_id", "vk_app_id", "vk_ts", "sign"]:
		if String(params.get(required, "")).strip_edges().is_empty():
			return false
	return true


func _display_name(data: Dictionary) -> String:
	var first := String(data.get("first_name", "")).strip_edges()
	var last := String(data.get("last_name", "")).strip_edges()
	var name := (first + " " + last).strip_edges()
	if name.is_empty():
		name = String(data.get("screen_name", "")).strip_edges()
	return name


func _clean_id(value: String) -> String:
	var cleaned := value.strip_edges()
	if cleaned == "0" or cleaned == "null":
		return ""
	return cleaned


func _web_bridge() -> Variant:
	if not OS.has_feature("web") or not Engine.has_singleton("JavaScriptBridge"):
		return null
	return Engine.get_singleton("JavaScriptBridge")


func _scene_tree() -> SceneTree:
	var loop := Engine.get_main_loop()
	return loop as SceneTree
