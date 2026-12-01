class_name PlatformBridgeBase
extends RefCounted

## Virtual interface of one platform provider (VK / OK / Pikabu / none).
##
## The autoload `PlatformBridge` owns the public API and forwards every call
## here, so a provider only implements the calls its SDK really supports. The
## defaults are safe no-ops with empty answers: a caller never waits for a
## callback that cannot come.
##
## Providers report asynchronous results through the signals below. They are
## connected to the identically named signals of `PlatformBridge`; a provider
## never emits the autoload's signals itself.
##
## `refresh_player()` only re-reads the identity fields (player_id,
## player_name, authorized). The autoload emits `player_ready` afterwards, so a
## provider must not emit it from that method to avoid a double signal. It may
## emit `player_ready` on its own when the identity changes later (for example
## after a bridge sign-in settles).

signal player_ready(id: String, name: String, authorized: bool)
signal ad_finished(rewarded: bool)
signal purchase_finished(success: bool, product_id: String, reason: String)

## Platform enum value of the owner (PlatformBridge.Platform). Set by the host.
var platform: int = 0
var player_id: String = ""
var player_name: String = ""
var authorized: bool = false


func setup() -> void:
	pass


func is_ready() -> bool:
	return false


func open_auth() -> void:
	pass


func refresh_player() -> void:
	pass


## Calls back with an empty string: this provider has no signed identity token.
func get_signed_player_data(cb: Callable) -> void:
	_respond(cb, "")


func save_cloud(_key: String, _data: Dictionary) -> void:
	pass


## Calls back with an empty dictionary instead of leaving the caller hanging.
func load_cloud(_key: String, cb: Callable) -> void:
	_respond(cb, {})


func show_ad(_rewarded: bool = false) -> void:
	pass


func buy(_product_id: String, _developer_payload: String = "") -> void:
	pass


func get_products(cb: Callable) -> void:
	_respond(cb, [])


func consume_purchase(_purchase_id: String) -> void:
	pass


func vibrate(_ms: int = 30) -> void:
	pass


func notify_game_started() -> void:
	pass


## Hands a result back one frame later, so a caller can finish its own call
## stack (and connect its signals) before the answer arrives. A freed or
## missing callable is ignored instead of raising.
func _respond(cb: Callable, value: Variant) -> void:
	if not cb.is_valid():
		return
	cb.call_deferred(value)


## Looks up a top-level autoload by name without a compile-time dependency:
## providers are RefCounted, and a stripped build may not have every autoload.
static func autoload_node(node_name: String) -> Node:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		var root := (loop as SceneTree).root
		if root != null:
			return root.get_node_or_null(NodePath(node_name))
	return null
