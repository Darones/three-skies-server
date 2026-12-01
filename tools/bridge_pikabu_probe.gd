extends SceneTree

## Temporary probe for scripts/bridge_pikabu.gd: compiles the provider and walks
## every contract method on a desktop/headless run, where the JS wrapper does
## not exist. Deleted after the check.

var _failures := 0


func _initialize() -> void:
	_run()


func _check(condition: bool, label: String) -> void:
	if condition:
		print("[BridgePikabuProbe] OK ", label)
		return
	_failures += 1
	printerr("[BridgePikabuProbe] FAIL ", label)


func _run() -> void:
	var script := load("res://scripts/bridge_pikabu.gd")
	_check(script != null, "script loads")
	if script == null:
		quit(1)
		return
	var bridge: PlatformBridgeBase = script.new()
	_check(bridge != null, "instance created")
	if bridge == null:
		quit(1)
		return
	_check(bridge.get_script() == script, "bridge_pikabu.gd script attached")
	_check(bridge.is_ready() == false, "is_ready false off-platform")

	bridge.setup()
	_check(bridge.is_ready() == false, "is_ready false after setup")
	_check(bridge.player_id == "" and bridge.player_name == "", "empty identity")
	_check(bridge.authorized == false, "not authorized off-platform")

	bridge.refresh_player()
	bridge.open_auth()
	_check(bridge.player_id == "", "refresh_player leaves empty id off-platform")

	var signed_payload := ""
	var signed_done := [false]
	bridge.get_signed_player_data(func(value: String) -> void:
		signed_payload = value
		signed_done[0] = true
	)

	bridge.save_cloud("probe", {"a": 1})
	bridge.save_cloud("", {"a": 1})
	var loaded: Variant = null
	bridge.load_cloud("probe", func(data: Dictionary) -> void:
		loaded = data
	)
	var empty_key_loaded: Variant = null
	bridge.load_cloud("", func(data: Dictionary) -> void:
		empty_key_loaded = data
	)

	var ad_answers := []
	bridge.ad_finished.connect(func(rewarded: bool) -> void: ad_answers.append(rewarded))
	bridge.show_ad(true)
	bridge.show_ad(false)

	var purchases := []
	bridge.purchase_finished.connect(func(success: bool, product_id: String, reason: String) -> void:
		purchases.append([success, product_id, reason])
	)
	bridge.buy("shards_100", "probe")
	bridge.buy("", "")

	var products: Variant = null
	bridge.get_products(func(list: Array) -> void: products = list)
	bridge.consume_purchase("probe")
	bridge.consume_purchase("")
	bridge.vibrate(30)
	bridge.notify_game_started()
	bridge.notify_game_started()

	for _i in range(8):
		await process_frame

	_check(signed_done[0] and signed_payload == "", "get_signed_player_data -> ''")
	_check(loaded is Dictionary and (loaded as Dictionary).is_empty(), "load_cloud -> {}")
	_check(empty_key_loaded is Dictionary and (empty_key_loaded as Dictionary).is_empty(),
		"load_cloud empty key -> {}")
	_check(ad_answers.size() == 2 and ad_answers[0] == false and ad_answers[1] == false,
		"ad_finished false twice")
	_check(purchases.size() == 2, "purchase_finished emitted per buy")
	if purchases.size() == 2:
		_check(purchases[0][0] == false and purchases[0][1] == "shards_100",
			"purchase failure keeps id")
		_check(purchases[0][2] == "UNAVAILABLE", "purchase reason UNAVAILABLE")
		_check(purchases[1][2] == "INVALID_PRODUCT_ID", "empty product id is invalid")
	_check(products is Array and (products as Array).is_empty(), "get_products -> []")
	_check(bridge.is_ready() == false, "is_ready still false")

	print("[BridgePikabuProbe] failures=%d" % _failures)
	quit(0 if _failures == 0 else 1)
