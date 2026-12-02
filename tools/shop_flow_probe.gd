extends Node

## DIAGNOSTIC ONLY. Shop -> equip -> battle visibility:
##  Lobby (real account) -> open shop -> buy skin 1 (Варвар, 5000) and weapon 4
##  (Боевой топор, 100) through lobby's own shop handler -> equip both -> Play
##  -> network battle -> read the player's model and weapon nodes.
##
##   godot_console --path . tools/ShopFlowProbe.tscn -- --pid=2 --token=... \
##     --name=ЛавкаТест --out=res://docs/diag-cycle/shop_flow.json

const OUT_DIR := "res://docs/diag-cycle"
const SKIN_ID := 1
const WEAPON_ID := 4

var player_id := 0
var token := ""
var player_name := "Probe"
var out_path := ""


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--pid="):
			player_id = int(arg.trim_prefix("--pid="))
		elif arg.begins_with("--token="):
			token = arg.trim_prefix("--token=")
		elif arg.begins_with("--name="):
			player_name = arg.trim_prefix("--name=")
		elif arg.begins_with("--out="):
			out_path = arg.trim_prefix("--out=")

	get_tree().root.content_scale_size = Vector2i(1440, 734)
	DisplayServer.window_set_size(Vector2i(1440, 734))
	Engine.max_fps = 30
	MetaProgression.player_id = player_id
	MetaProgression.session_token = token
	MetaProgression.player_nickname = player_name
	MetaProgression.profile_loaded = false
	NetworkClient.session_token = token

	var watcher := Watcher.new()
	watcher.name = "ShopFlowWatcher"
	watcher.out_path = out_path
	await get_tree().process_frame
	get_tree().root.add_child(watcher)
	await get_tree().process_frame
	get_tree().change_scene_to_file.call_deferred("res://scenes/Lobby.tscn")


class Watcher extends Node:
	var out_path := ""
	var started_ms := 0
	var done := false
	var phase := "lobby"
	var failures: Array[String] = []
	var events: Array = []
	var shots: Array[String] = []
	var lobby: Node = null
	var game: Node = null
	var steps: Dictionary = {}
	var wait_until_ms := 0
	var pending_buy := ""
	var battle_ms := 0


	func _ready() -> void:
		started_ms = Time.get_ticks_msec()
		process_priority = 900


	func _process(_delta: float) -> void:
		if done:
			return
		if Time.get_ticks_msec() - started_ms > 240000:
			_fail("watchdog: shop flow did not finish (phase=%s)" % phase)
			_finish()
			return
		var scene := get_tree().current_scene
		if scene == null:
			return
		var scene_name := String(scene.name)
		match phase:
			"lobby":
				if scene_name != "Lobby" or not MetaProgression.profile_loaded:
					return
				lobby = scene
				_open_shop()
			"buy_skin":
				if MetaProgression.is_skin_unlocked(SKIN_ID):
					steps["skin_unlocked_after_buy"] = {
						"shards": MetaProgression.sky_shards,
						"waited_ms": Time.get_ticks_msec() - wait_until_ms,
					}
					_check(true, "skin %d unlocked through the server purchase" % SKIN_ID)
					_buy_weapon()
				elif Time.get_ticks_msec() - wait_until_ms > 12000:
					steps["skin_unlocked_after_buy"] = {
						"shards": MetaProgression.sky_shards,
						"pending": MetaProgression.pending_purchase_type,
						"error": "timeout",
					}
					_fail("skin purchase did not unlock in 12 s")
					_buy_weapon()
			"buy_weapon":
				if WEAPON_ID in MetaProgression.unlocked_weapons:
					steps["weapon_unlocked_after_buy"] = {
						"shards": MetaProgression.sky_shards,
						"waited_ms": Time.get_ticks_msec() - wait_until_ms,
					}
					_check(true, "weapon %d unlocked through the server purchase" % WEAPON_ID)
					_equip_and_play()
				elif Time.get_ticks_msec() - wait_until_ms > 12000:
					steps["weapon_unlocked_after_buy"] = {
						"shards": MetaProgression.sky_shards,
						"pending": MetaProgression.pending_purchase_type,
						"error": "timeout",
					}
					_fail("weapon purchase did not unlock in 12 s")
					_equip_and_play()
			"battle":
				if scene_name == "Main":
					_tick_battle(scene)


	func _open_shop() -> void:
		steps["before_buy"] = {
			"shards": MetaProgression.sky_shards,
			"unlocked_weapons": MetaProgression.unlocked_weapons.duplicate(),
			"matches_played": MetaProgression.matches_played,
		}
		_check(MetaProgression.sky_shards >= 5100, "account starts with enough shards (%d)" % MetaProgression.sky_shards)
		lobby.call("_open_shard_shop")
		var item := _shop_item("skin", SKIN_ID)
		if item.is_empty():
			_fail("shop has no skin %d" % SKIN_ID)
			_finish()
			return
		var button := lobby.find_child("ShopBuy_skin%d" % SKIN_ID, true, false) as Button
		if button == null:
			# The card may live on a later page: press through the same handler
			# the button would call.
			steps["skin_button_found"] = false
			lobby.call("_on_shop_item_pressed", item)
		else:
			steps["skin_button_found"] = true
			button.emit_signal("pressed")
		pending_buy = "skin"
		wait_until_ms = Time.get_ticks_msec()
		phase = "buy_skin"


	func _buy_weapon() -> void:
		var item := _shop_item("weapon", WEAPON_ID)
		if item.is_empty():
			_fail("shop has no weapon %d" % WEAPON_ID)
			_finish()
			return
		var button := lobby.find_child("ShopBuy_weapon%d" % WEAPON_ID, true, false) as Button
		if button == null:
			steps["weapon_button_found"] = false
			lobby.call("_on_shop_item_pressed", item)
		else:
			steps["weapon_button_found"] = true
			button.emit_signal("pressed")
		pending_buy = "weapon"
		wait_until_ms = Time.get_ticks_msec()
		phase = "buy_weapon"


	func _shop_item(type: String, id: int) -> Dictionary:
		var items: Array = lobby.call("_shop_items_for", 0)
		for item in items:
			if String((item as Dictionary).get("type", "")) == type and int((item as Dictionary).get("id", -1)) == id:
				return item
		return {}


	func _equip_and_play() -> void:
		var skin_ok := MetaProgression.set_equipped_skin("warrior", SKIN_ID)
		var weapon_ok := MetaProgression.set_equipped_weapon("warrior", WEAPON_ID)
		steps["equip"] = {
			"skin_ok": skin_ok,
			"weapon_ok": weapon_ok,
			"equipped_skin": MetaProgression.get_equipped_skin("warrior"),
			"equipped_weapon": MetaProgression.get_equipped_weapon("warrior"),
			"shards_after": MetaProgression.sky_shards,
		}
		_check(skin_ok and MetaProgression.get_equipped_skin("warrior") == SKIN_ID, "skin is equipped")
		_check(weapon_ok and MetaProgression.get_equipped_weapon("warrior") == WEAPON_ID, "weapon is equipped")
		await _save_shot("shop_after_buy")
		var play: Variant = lobby.get("play_button")
		if not (play is Button):
			_fail("no play button")
			_finish()
			return
		(play as Button).emit_signal("pressed")
		phase = "battle"


	func _tick_battle(scene: Node) -> void:
		game = scene
		var state := String(game.get("state"))
		if state != "live":
			return
		if battle_ms == 0:
			battle_ms = Time.get_ticks_msec()
		if Time.get_ticks_msec() - battle_ms < 2500:
			return
		var player: Variant = game.get("player")
		if player == null or not is_instance_valid(player):
			_fail("no player hero in battle")
			_finish()
			return
		var model_paths := _scene_paths(player.get("visual"))
		var weapon: Variant = player.get("weapon_instance")
		var weapon_path := ""
		if weapon != null and is_instance_valid(weapon):
			weapon_path = String((weapon as Node).scene_file_path)
		steps["battle"] = {
			"state": state,
			"player_class": int(player.get("hero_class")),
			"models": model_paths,
			"weapon_instance": weapon_path,
			"equipped_skin": MetaProgression.get_equipped_skin("warrior"),
			"equipped_weapon": MetaProgression.get_equipped_weapon("warrior"),
		}
		var skin_model := String(SkinCatalog.get_item(SKIN_ID).get("model", ""))
		_check(model_paths.has(skin_model), "battle hero uses the purchased skin model (%s)" % skin_model)
		var weapon_model := String(WeaponCatalog.get_item(WEAPON_ID).get("model", ""))
		_check(weapon_path == weapon_model, "battle hero holds the purchased weapon (%s)" % weapon_path)
		await _save_shot("battle")
		_finish()


	func _scene_paths(root: Variant) -> Array[String]:
		var found: Array[String] = []
		if root == null or not is_instance_valid(root):
			return found
		_collect_paths(root as Node, found)
		return found


	func _collect_paths(node: Node, found: Array[String]) -> void:
		var path := String(node.scene_file_path)
		if not path.is_empty() and not found.has(path):
			found.append(path)
		for child in node.get_children():
			_collect_paths(child, found)


	func _save_shot(label: String) -> void:
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		if image == null:
			return
		DirAccess.make_dir_recursive_absolute(OUT_DIR)
		var path := "%s/shop_%s.png" % [OUT_DIR, label]
		image.save_png(path)
		shots.append(ProjectSettings.globalize_path(path))


	func _check(condition: bool, label: String) -> void:
		if condition:
			print("PASS: ", label)
		else:
			_fail(label)


	func _fail(label: String) -> void:
		failures.append(label)
		print("FAIL: ", label)


	func _finish() -> void:
		if done:
			return
		done = true
		var summary := {
			"player_id": MetaProgression.player_id,
			"steps": steps,
			"failures": failures,
			"shots": shots,
			"shards_final": MetaProgression.sky_shards,
		}
		DirAccess.make_dir_recursive_absolute(OUT_DIR)
		var path := out_path if not out_path.is_empty() else OUT_DIR + "/shop_flow.json"
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(summary, "  "))
			file.close()
		print("SHOP_FLOW_RESULT=", JSON.stringify({
			"failures": failures,
			"steps": steps,
			"source": path,
		}))
		NetworkManager.disconnect_from_server(false)
		get_tree().quit(0 if failures.is_empty() else 1)
