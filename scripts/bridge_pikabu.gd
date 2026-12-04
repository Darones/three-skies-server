class_name BridgePikabu
extends "res://scripts/platform_bridge_base.gd"

## Pikabu Games provider: player identity, cloud saves, ads and purchases
## through the JS wrapper the shell puts on the page (`window.PkbRunner`).
##
## The shell owns `PkbSDK.init()` and all SDK events (`userAuthorized`,
## autopause, ...); this provider only calls the wrapper and never touches the
## SDK itself. Expected wrapper API:
##
##   PkbRunner.getPlayer()             -> {id, name, isAuthorized}
##   PkbRunner.signedPlayer(cb)        -> cb(jwt) identity for the game server
##   PkbRunner.save(key, json)         -> stores one JSON string under key
##   PkbRunner.load(key)               -> JSON string | object | null
##   PkbRunner.showAd()                -> ad completed, or false/throw
##   PkbRunner.products(cb)            -> cb([{id, name, price, currencyCode,
##                                          formattedPrice}]), price in kopecks
##   PkbRunner.purchase(id, payload)   -> {success, purchase} | {success:false, reason}
##   PkbRunner.consume(id)             -> consumes a consumable purchase
##   PkbRunner.vibrate(ms)             -> device vibration
##   PkbRunner.gameStarted()           -> first screen was shown
##
## Every call answers either by returning a value/Promise or through the `done`
## callback handed to the expression, so a wrapper that uses one style still
## works. Off the web, or while the wrapper is missing, everything is a safe
## no-op that answers immediately: no caller ever waits on a bridge that cannot
## come.

## The SDK script loads asynchronously and the player id changes from the guest
## id to the account id on `userAuthorized`, so identity is re-read on a timer.
const POLL_INTERVAL := 2.0
## 60 ticks of 2 s: the poll must not outlive the handshake by much. A signed-in
## identity stops it earlier (see _poll_identity).
const POLL_MAX_TICKS := 60

## One callback (`window.__tsPkbCb`) carries answers for every request, tagged
## with the request id, so a late promise is never mistaken for the next one.
## The expression is evaluated with `done` in scope.
const JS_CALL := """
(function(){
	var id = %d;
	var settled = false;
	var timer = null;
	function reply(payload) {
		if (settled) { return; }
		settled = true;
		if (timer !== null) { try { clearTimeout(timer); } catch (e) {} timer = null; }
		payload.id = id;
		var body;
		try { body = JSON.stringify(payload); }
		catch (e) { body = JSON.stringify({id: id, ok: false, error: 'json_error'}); }
		try { window.__tsPkbCb(body); } catch (e) {}
	}
	function finish(value) { reply({ok: true, data: (value === undefined ? null : value)}); }
	function fail(error) {
		var text = 'js_error';
		try { text = (error && error.message) ? String(error.message) : String(error); } catch (e) {}
		reply({ok: false, error: text});
	}
	function done(value) { finish(value); }
	timer = setTimeout(function() { fail('timeout'); }, %d);
	try {
		var result = (%s);
		if (result && typeof result.then === 'function') {
			result.then(finish).catch(fail);
		} else if (typeof result !== 'undefined') {
			finish(result);
		}
	} catch (e) { fail(e); }
})();
"""

## Identity read. A JSON string is used because an eval'd object crosses the
## bridge with its own conversion rules, while a string is unambiguous.
const PLAYER_JS := """
(function(){
	var runner = window.PkbRunner;
	if (!runner || typeof runner.getPlayer !== 'function') { return null; }
	var player = runner.getPlayer();
	if (!player) { return null; }
	return JSON.stringify({
		id: (player.id === null || player.id === undefined) ? '' : String(player.id),
		name: (player.name === null || player.name === undefined) ? '' : String(player.name),
		authorized: (player.isAuthorized === true)
	});
})()
"""

const CALL_TIMEOUT_MS := 15000
const SAVE_TIMEOUT_MS := 15000
## The runner answers getProducts after its own 8 s readiness budget, so this
## covers that plus the round trip instead of racing it.
const PRODUCTS_TIMEOUT_MS := 12000
## One retry, once, while the SDK handshake lands.
const PRODUCTS_RETRY_DELAY := 2.5
const SIGNED_TIMEOUT_MS := 15000
const CONSUME_TIMEOUT_MS := 15000
# The ad and the payment window stay open for as long as the player watches or
# pays: the budget covers the whole screen, not just its load.
const AD_TIMEOUT_MS := 120000
const PURCHASE_TIMEOUT_MS := 240000

const PRODUCT_KEYS := ["products", "items", "list"]
const TOKEN_KEYS := ["token", "jwt", "signedData", "signed_data", "data"]

## True once the SDK handshake finished. The runner's `is_ready` is a live getter
## (`sdk !== null`), so this only ever caches the positive answer: a page whose
## init lands late must be able to turn ready later.
const SDK_READY_JS := """
(function(){
	try {
		var runner = window.PkbRunner;
		if (!runner) { return false; }
		if (typeof runner.isReady === 'function') { return runner.isReady() === true; }
		return runner.is_ready === true;
	} catch (e) { return false; }
})()
"""

## The runner's own reason for an empty catalog (no SDK, an SDK error, a catalog
## that really has no products). Empty when it has nothing to say.
const PRODUCTS_ERROR_JS := """
(function(){
	try {
		var runner = window.PkbRunner;
		if (!runner) { return 'no_runner'; }
		if (typeof runner.lastProductsError === 'function') {
			return String(runner.lastProductsError() || '');
		}
		return '';
	} catch (e) { return ''; }
})()
"""

var _runner_present := false
var _sdk_ready := false
## The catalog is asked for at startup, before the SDK handshake usually lands, so
## one empty answer is retried once instead of being shown as "no products".
var _products_retry_used := false
var _game_started := false
var _polling := false
var _js_cb: Variant = null
var _request_seq := 0
var _pending: Dictionary = {}


func setup() -> void:
	refresh_player()
	_start_identity_poll()


## True when the wrapper script exists *and* `PkbSDK.init()` resolved. A payment
## or an ad cannot start before that, so "the script is on the page" is not
## enough. Every call re-probes (the runner re-arms its own wait), which is what
## keeps a late init from being reported as a permanent false.
func is_ready() -> bool:
	if _sdk_ready:
		return true
	if not _runner_available():
		return false
	if _js_flag(SDK_READY_JS):
		_note_ready(player_id)
	return _sdk_ready


## One console line the first time the handshake is seen, so the startup log
## (`ready=false` while the SDK is still connecting) has a matching "now it is"
## instead of leaving the reader to guess.
func _note_ready(id: String) -> void:
	if _sdk_ready:
		return
	_sdk_ready = true
	print("[PKB] sdk ready player=%s" % (id if not id.is_empty() else "-"))


## Re-reads the identity from `PkbRunner.getPlayer()`. The id is an opaque string
## on Pikabu (`u-123` for a guest profile, an account id after sign-in), so it is
## stored exactly as the SDK reports it: no numeric conversion, no digits check.
## A change is published through the autoload, which drops a repeated identity
## and is therefore the only emitter besides `PlatformBridge.refresh_player()`.
func refresh_player() -> void:
	if not _runner_available():
		player_id = ""
		player_name = ""
		authorized = false
		return
	var info: Variant = _json(_js(PLAYER_JS))
	if not info is Dictionary:
		# One bad read must not blank a working session: the id is always
		# present in Pikabu (a guest id is stored in the browser).
		return
	var data: Dictionary = info
	var new_id := _string_field(data, "id")
	var new_name := _string_field(data, "name")
	var new_authorized := _truthy(data.get("authorized"))
	# An id only exists after PkbSDK.init(): the runner keeps the guest id in the
	# browser, empty until the SDK answered. A player read is therefore proof of
	# readiness, which the identity poll repeats every two seconds.
	if not new_id.is_empty():
		_note_ready(new_id)
	var changed := new_id != player_id or new_name != player_name \
		or new_authorized != authorized
	player_id = new_id
	player_name = new_name
	authorized = new_authorized
	if changed and not player_id.is_empty():
		player_ready.emit(player_id, player_name, authorized)


## One identity field as a string. `id` may arrive as a number from an older
## wrapper, `name` may be null: both become a plain trimmed string.
func _string_field(data: Dictionary, key: String) -> String:
	if not data.has(key):
		return ""
	var value: Variant = data.get(key)
	if value == null:
		return ""
	return str(value).strip_edges()


## The shell owns PkbSDK's auth dialog. A wrapper may expose `openAuth()`; when
## it does not, the dialog is opened by the page and the identity poll reports
## the new account within one tick.
func open_auth() -> void:
	if not _runner_available():
		return
	_js("""
	(function(){
		try {
			var runner = window.PkbRunner;
			if (runner && typeof runner.openAuth === 'function') { runner.openAuth(); }
		} catch (e) {}
	})()
	""")
	refresh_player()


## Hands the signed player JWT to the caller; the server verifies the HS256
## signature with the game secret that never reaches the client.
func get_signed_player_data(cb: Callable) -> void:
	var on_signed := func(result: Dictionary) -> void:
		_respond(cb, _signed_token(result))
	_js_async("window.PkbRunner.signedPlayer(done)", on_signed, SIGNED_TIMEOUT_MS)


func save_cloud(key: String, data: Dictionary) -> void:
	var cloud_key := key.strip_edges()
	if cloud_key.is_empty() or not _runner_available():
		return
	var payload := JSON.stringify(data)
	_js_async(
		"window.PkbRunner.save(%s, %s)" % [JSON.stringify(cloud_key), JSON.stringify(payload)],
		Callable(self, "_on_cloud_save").bind(cloud_key),
		SAVE_TIMEOUT_MS
	)


func load_cloud(key: String, cb: Callable) -> void:
	var cloud_key := key.strip_edges()
	if cloud_key.is_empty():
		_respond(cb, {})
		return
	var on_loaded := func(result: Dictionary) -> void:
		var stored: Dictionary = {}
		if bool(result.get("ok", false)):
			var value: Variant = _json(result.get("data"))
			if value is Dictionary:
				stored = value
		_respond(cb, stored)
	_js_async(
		"window.PkbRunner.load(%s)" % JSON.stringify(cloud_key),
		on_loaded,
		CALL_TIMEOUT_MS
	)


## The Pikabu SDK serves one ad format, so `rewarded` only says which button the
## player pressed; both paths report the same "the ad was completed" flag.
func show_ad(rewarded: bool = false) -> void:
	if not _runner_available():
		ad_finished.emit.call_deferred(false)
		return
	var on_ad := func(result: Dictionary) -> void:
		var completed := bool(result.get("ok", false)) and _ad_completed(result.get("data"))
		if not completed:
			print("[BridgePikabu] ad not completed rewarded=%s error=%s" % [
				rewarded, String(result.get("error", "")),
			])
		ad_finished.emit(completed)
	_js_async("window.PkbRunner.showAd(done)", on_ad, AD_TIMEOUT_MS)


func buy(product_id: String, developer_payload: String = "") -> void:
	var product := product_id.strip_edges()
	if product.is_empty():
		purchase_finished.emit.call_deferred(false, product_id, "INVALID_PRODUCT_ID")
		return
	if not _runner_available():
		purchase_finished.emit.call_deferred(false, product_id, "UNAVAILABLE")
		return
	var on_purchase := func(result: Dictionary) -> void:
		var data: Variant = _json(result.get("data"))
		var success := bool(result.get("ok", false)) and _purchase_done(data)
		var reason := "" if success else _purchase_reason(result, data)
		purchase_finished.emit(success, product_id, reason)
	_js_async(
		"window.PkbRunner.purchase(%s, %s)" % [
			JSON.stringify(product), JSON.stringify(developer_payload),
		],
		on_purchase,
		PURCHASE_TIMEOUT_MS
	)


## The SDK answers `[{id, name, price, currencyCode, formattedPrice}]`, price in
## kopecks. Entries are passed through unchanged: the shop shows the SDK price
## and never hardcodes one.
##
## `store.getProducts` needs no authorization (a guest id gets the catalog too),
## but it does need the SDK handshake, and the panel asks right after the lobby is
## built. An empty answer is therefore usually "not ready yet": it is retried once
## after a couple of seconds and every outcome is logged with its reason, so the
## console says whether the SDK, the catalog or the request was at fault.
func get_products(cb: Callable) -> void:
	var on_products := func(result: Dictionary) -> void:
		var list := _product_list(result)
		if not list.is_empty():
			_products_retry_used = true
			print("[PKB] products n=%d ids=%s" % [list.size(), _product_ids(list)])
			_respond(cb, list)
			return
		if _products_retry_used:
			print("[PKB] products n=0 reason=%s" % _products_reason(result))
			_respond(cb, list)
			return
		_products_retry_used = true
		print("[PKB] products n=0 reason=%s, retry in %.1fs" % [
			_products_reason(result), PRODUCTS_RETRY_DELAY,
		])
		_retry_products(cb)
	_js_async("window.PkbRunner.products(done)", on_products, PRODUCTS_TIMEOUT_MS)


## The single second attempt. The panel gets an answer either way; an empty list
## keeps its own price table, which is the designed fallback off the platform.
func _retry_products(cb: Callable) -> void:
	var tree := _scene_tree()
	if tree != null:
		await tree.create_timer(PRODUCTS_RETRY_DELAY).timeout
	var on_products := func(result: Dictionary) -> void:
		var list := _product_list(result)
		if list.is_empty():
			print("[PKB] products n=0 reason=%s after retry" % _products_reason(result))
		else:
			print("[PKB] products n=%d ids=%s after retry" % [
				list.size(), _product_ids(list),
			])
		_respond(cb, list)
	_js_async("window.PkbRunner.products(done)", on_products, PRODUCTS_TIMEOUT_MS)


## Why the catalog came back empty: the runner's reason first, then the transport
## error, then "the catalog really is empty".
func _products_reason(result: Dictionary) -> String:
	var reason := String(result.get("error", "")).strip_edges()
	if reason.is_empty() and bool(result.get("ok", false)):
		reason = _runner_string(PRODUCTS_ERROR_JS)
	if reason.is_empty():
		reason = "empty_catalog"
	return reason


func _product_ids(list: Array) -> String:
	var ids: Array = []
	for entry in list:
		if not entry is Dictionary:
			continue
		var product_id := String((entry as Dictionary).get("id", "")).strip_edges()
		if not product_id.is_empty() and product_id not in ids:
			ids.append(product_id)
	ids.sort()
	return ",".join(ids)


func consume_purchase(purchase_id: String) -> void:
	var purchase := purchase_id.strip_edges()
	if purchase.is_empty() or not _runner_available():
		return
	_js_async(
		"window.PkbRunner.consume(%s)" % JSON.stringify(purchase),
		Callable(self, "_on_consume").bind(purchase),
		CONSUME_TIMEOUT_MS
	)


func vibrate(ms: int = 30) -> void:
	if not _runner_available():
		return
	_js("(function(){try{window.PkbRunner.vibrate(%d);}catch(e){}})()"
		% clampi(ms, 0, 4000))


func notify_game_started() -> void:
	if _game_started or not _runner_available():
		return
	_game_started = true
	_js("(function(){try{window.PkbRunner.gameStarted();}catch(e){}})()")


# --- identity poll ----------------------------------------------------------


## Started only on the web: the SDK script and the wrapper appear after the page
## loads, and the account id arrives with `userAuthorized` long after setup.
func _start_identity_poll() -> void:
	if _polling or not OS.has_feature("web"):
		return
	var tree := _scene_tree()
	if tree == null:
		return
	_polling = true
	_poll_identity(tree)


func _poll_identity(tree: SceneTree) -> void:
	# Bounded: the guest->account switch lands soon after the SDK handshake, so
	# the loop stops on the first authorised identity and, failing that, after a
	# fixed budget instead of ticking for the whole app lifetime.
	var ticks := 0
	while _polling:
		await tree.create_timer(POLL_INTERVAL).timeout
		if not _polling:
			return
		# `refresh_player()` compares the answer with the current fields and emits
		# `player_ready` on a real change (the guest id turning into the account
		# id after `userAuthorized`). The autoload mirrors that signal into its own
		# fields and drops a repeated identity, so the game sees one event.
		refresh_player()
		ticks += 1
		if not player_id.is_empty() and authorized:
			_polling = false
			return
		if ticks >= POLL_MAX_TICKS:
			_polling = false
			return


# --- results ----------------------------------------------------------------


func _on_cloud_save(result: Dictionary, key: String) -> void:
	var ok := bool(result.get("ok", false))
	var reason := String(result.get("error", "")).strip_edges()
	if ok and _explicit_failure(result.get("data")):
		ok = false
		reason = _failure_text(result.get("data"))
	if ok:
		return
	if reason.is_empty():
		reason = "unknown"
	# Not a warning: a page that answers late is not proof of lost data, and the
	# save is mirrored by the game server anyway.
	print("[BridgePikabu] cloud save '%s' not confirmed: %s" % [key, reason])


func _on_consume(result: Dictionary, purchase: String) -> void:
	if bool(result.get("ok", false)) and not _explicit_failure(result.get("data")):
		return
	var reason := _failure_text(result.get("data"))
	if reason.is_empty():
		reason = String(result.get("error", "")).strip_edges()
	if reason.is_empty():
		reason = "unknown"
	print("[BridgePikabu] consume '%s' failed: %s" % [purchase, reason])


# --- JS plumbing ------------------------------------------------------------


## Evaluates one JS expression and returns its value, or null off the web and on
## a hard eval failure. Every expression here is a guarded IIFE, so a `false`
## answer can only mean "the bridge is not usable".
func _js(expr: String) -> Variant:
	var bridge: Variant = _web_bridge()
	if bridge == null:
		return null
	return bridge.call("eval", expr, true)


## Runs one wrapper call and answers `cb` with `{ok, data, error}`. The
## expression may return a value or a Promise and also receives `done(value)`.
func _js_async(expr: String, cb: Callable, timeout_ms: int = CALL_TIMEOUT_MS) -> void:
	if not _runner_available():
		_respond(cb, {"ok": false, "error": "no_runner"})
		return
	var bridge: Variant = _web_bridge()
	if bridge == null:
		_respond(cb, {"ok": false, "error": "bridge_unavailable"})
		return
	var window: Variant = bridge.call("get_interface", "window")
	if window == null:
		_respond(cb, {"ok": false, "error": "bridge_unavailable"})
		return
	if _js_cb == null:
		_js_cb = bridge.call("create_callback", Callable(self, "_on_js"))
	if _js_cb == null:
		_respond(cb, {"ok": false, "error": "bridge_unavailable"})
		return
	# Re-assigned on every call: the page may have reloaded its globals.
	window.__tsPkbCb = _js_cb
	_request_seq += 1
	var request_id := _request_seq
	_pending[request_id] = cb
	var script := JS_CALL % [request_id, timeout_ms, expr]
	var started: Variant = bridge.call("eval", script, true)
	if started is bool and not bool(started):
		_pending.erase(request_id)
		_respond(cb, {"ok": false, "error": "eval_failed"})
		return
	_watchdog(request_id, timeout_ms)


## A backgrounded tab stops JavaScript timers, so the page-side timeout above
## may never fire. This engine-side guard settles the caller anyway; the first
## answer wins because the pending entry is removed on settlement.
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


func _on_js(args: Array) -> void:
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


## Probes `window.PkbRunner`, caching only the positive answer. Caching a negative
## one was what froze the bridge: a single early probe (the shell script not yet
## run, a blocked eval) turned every later call into `unavailable` and every
## product request into an empty list for the whole session.
func _runner_available() -> bool:
	if _runner_present:
		return true
	_runner_present = _js_flag("typeof window !== 'undefined' && !!window.PkbRunner")
	return _runner_present


## A JS expression that answers a boolean. `eval` may hand a 1/0 or a "true"
## string back depending on how the page wrote it, so every shape counts.
func _js_flag(expr: String) -> bool:
	return _truthy(_js(expr))


## A JS expression that answers a string; null/unavailable becomes "".
func _runner_string(expr: String) -> String:
	var value: Variant = _js(expr)
	if value == null:
		return ""
	return str(value).strip_edges()


func _web_bridge() -> Variant:
	if not OS.has_feature("web") or not Engine.has_singleton("JavaScriptBridge"):
		return null
	return Engine.get_singleton("JavaScriptBridge")


func _scene_tree() -> SceneTree:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		return loop as SceneTree
	return null


# --- value helpers ----------------------------------------------------------


## Parses a JSON-encoded answer; a value that is already a plain Variant is
## returned unchanged.
func _json(value: Variant) -> Variant:
	if value is String:
		return JSON.parse_string((value as String).strip_edges())
	return value


## The SDK answers the raw JWT (`eyJ...`), which is not JSON: running it
## through JSON.parse_string was what dropped the session with "Parse JSON
## failed" and left the player unsigned. A bare string is therefore the token
## itself; only a `{`/`[`/`"`-shaped string (a wrapper that answered JSON) is
## unwrapped, and a JWT can never start with those characters.
func _signed_token(result: Dictionary) -> String:
	if not bool(result.get("ok", false)):
		return ""
	return _token_from_answer(result.get("data"))


func _token_from_answer(value: Variant) -> String:
	if value is String:
		return _token_from_string(value as String)
	if value is Dictionary:
		for key in TOKEN_KEYS:
			var token := _token_from_answer((value as Dictionary).get(key))
			if not token.is_empty():
				return token
	return ""


## One answer level: a non-JSON-shaped string is the token itself, a
## JSON-shaped one is parsed once (a JWT never parses, so it is never fed to
## the parser and the console stays clean).
func _token_from_string(value: String) -> String:
	var clean := value.strip_edges()
	if clean.is_empty():
		return ""
	var first := clean[0]
	if first == "{" or first == "[" or first == "\"":
		var parsed: Variant = JSON.parse_string(clean)
		if parsed is String:
			return _token_from_string(parsed as String)
		if parsed is Dictionary:
			return _token_from_answer(parsed)
	return clean


func _product_list(result: Dictionary) -> Array:
	var list: Array = []
	if not bool(result.get("ok", false)):
		return list
	var value: Variant = _json(result.get("data"))
	if value is Dictionary:
		var data: Dictionary = value
		for key in PRODUCT_KEYS:
			if data.get(key) is Array:
				value = _json(data.get(key))
				break
	if value is Array:
		for entry in value:
			var item: Variant = _json(entry)
			if item is Dictionary:
				list.append(item)
	return list


func _ad_completed(value: Variant) -> bool:
	if value is Dictionary:
		var data: Dictionary = value
		for key in ["success", "rewarded", "completed", "result", "ok"]:
			if data.has(key):
				return _truthy(data.get(key))
		# Some wrappers resolve with the purchase/ad object itself.
		return not data.is_empty()
	if value == null:
		return false
	return _truthy(value)


func _purchase_done(value: Variant) -> bool:
	if not value is Dictionary:
		# A bare `true` is the only positive answer that is not an object.
		return value is bool and bool(value)
	var data: Dictionary = value
	if data.has("success"):
		return _truthy(data.get("success"))
	if data.has("purchase"):
		var purchase: Variant = data.get("purchase")
		return purchase is Dictionary and not (purchase as Dictionary).is_empty()
	return false


func _purchase_reason(result: Dictionary, data: Variant) -> String:
	var code := _failure_text(data)
	if code.is_empty():
		code = String(result.get("error", "")).strip_edges()
	if code.is_empty():
		return "UNKNOWN"
	return code.to_upper()


func _explicit_failure(value: Variant) -> bool:
	if not value is Dictionary:
		return false
	var data: Dictionary = value
	for key in ["success", "ok"]:
		if data.has(key):
			return not _truthy(data.get(key))
	return false


func _failure_text(value: Variant) -> String:
	if not value is Dictionary:
		return ""
	var data: Dictionary = value
	for key in ["reason", "error", "code", "message"]:
		var text := String(data.get(key, "")).strip_edges()
		if not text.is_empty():
			return text
	return ""


func _truthy(value: Variant) -> bool:
	if value is bool:
		return value
	if value is int:
		return int(value) != 0
	if value is float:
		return float(value) != 0.0
	if value is String:
		var text := (value as String).strip_edges().to_lower()
		return text == "true" or text == "1" or text == "ok" \
			or text == "success" or text == "completed" or text == "rewarded"
	return value != null
