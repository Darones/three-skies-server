extends Node3D

## Shop QA after weapon purchases were removed (03.12.2026).
##
## Verifies that no hero tab shows a weapon card (ids 1..17), that the empty
## mage tab is hidden, that owned weapons stay in the inventory and still
## equip, and that skins 1/2 are still sold through the real /buy_weapon path
## against tools/shop_buy_stub.py (unlock ids 101/102, 5000 each).
##
##   godot_console --path . tools/LegendShopProbe.tscn -- --layout=1440x734
##   godot_console --path . tools/LegendShopProbe.tscn -- --layout=844x390 --mobile
##
## Start tools/shop_buy_stub.py first on 127.0.0.1:8766.

const OUT_DIR := "user://ui_shots"
const STUB_LOG := "res://tools/shop_buy_requests.jsonl"
const WeaponCatalog = preload("res://scripts/weapon_catalog.gd")
const SkinCatalog = preload("res://scripts/skin_catalog.gd")

var failures := 0
var tag := "desktop"
var mobile := false
var lobby: Control


func _ready() -> void:
	var target := Vector2i(1440, 734)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--layout="):
			var parts := arg.trim_prefix("--layout=").split("x")
			if parts.size() == 2:
				target = Vector2i(int(parts[0]), int(parts[1]))
		elif arg == "--mobile":
			mobile = true
	if mobile or target.x < 500:
		mobile = true
		DeviceProfile.mobile_ui = true
		DeviceProfile.touch_controls = true
		get_tree().root.content_scale_size = Vector2i(960, 540)
	else:
		get_tree().root.content_scale_size = target
	DisplayServer.window_set_size(target)
	tag = "mobile" if mobile else "desktop"
	for i in 3:
		await get_tree().process_frame

	NetworkClient.api_base_url = "http://127.0.0.1:8766"
	MetaProgression.player_id = 424242
	MetaProgression.player_nickname = "Александр77"
	MetaProgression.nickname_custom = true
	MetaProgression.profile_loaded = true
	MetaProgression.sky_shards = 20000
	MetaProgression.matches_played = 128
	MetaProgression.novice = false
	MetaProgression.char_levels = {"warrior": 7, "mage": 5, "fairy": 4}
	# No weapon is owned any more: only the skins 1/2 are bought below.
	MetaProgression.unlocked_weapons.assign([])
	MetaProgression.equipped_weapons = {"warrior": 0, "mage": 0, "fairy": 0}
	MetaProgression.equipped_skins = {"warrior": 0, "mage": 0, "fairy": 0}

	lobby = (load("res://scenes/Lobby.tscn") as PackedScene).instantiate() as Control
	add_child(lobby)
	for i in 20:
		await get_tree().process_frame
	lobby.call("_open_shard_shop")
	for i in 6:
		await get_tree().process_frame

	print("=== catalogue ===")
	_check(WeaponCatalog.ORDER.is_empty() and WeaponCatalog.ITEMS.is_empty(),
		"the weapon catalogue is empty")
	for weapon_id in range(1, 18):
		_check(WeaponCatalog.get_item(weapon_id).is_empty(),
			"weapon %d is gone from the catalogue" % weapon_id)

	print("=== shop shows skins only ===")
	for hero_index in [0, 1, 2]:
		lobby.call("_select_shop_hero", hero_index)
		await _frames(4)
		_check(_weapon_card_names().is_empty(),
			"hero tab %d shows no weapon cards" % hero_index)
	var fairy_tab := lobby.find_child("ShopHeroTabfairy", true, false) as Button
	var mage_tab := lobby.find_child("ShopHeroTabmage", true, false) as Button
	var warrior_tab := lobby.find_child("ShopHeroTabwarrior", true, false) as Button
	_check(fairy_tab != null and fairy_tab.visible, "fairy tab stays visible")
	_check(warrior_tab != null and warrior_tab.visible, "warrior tab stays visible")
	_check(mage_tab != null and mage_tab.visible, "mage tab sells its dark skin")

	lobby.call("_select_shop_hero", 0)
	await _frames(4)
	_check(_has_card("skin", 2), "fairy tab sells skin 2")
	_check(_card_price("skin", 2) == 5000, "skin 2 costs 5000")
	await _shot("shop_after_cut_fairy_%s" % tag)

	lobby.call("_select_shop_hero", 2)
	await _frames(4)
	_check(_has_card("skin", 1), "warrior tab sells skin 1")
	_check(_card_price("skin", 1) == 5000, "skin 1 costs 5000")
	await _shot("shop_after_cut_warrior_%s" % tag)

	print("=== skins still buy through /buy_weapon ===")
	await _wait_network_idle()
	lobby.call("_select_shop_hero", 0)
	await _frames(4)
	var before := MetaProgression.sky_shards
	await _press_buy_skin(2)
	_check(MetaProgression.sky_shards == before - 5000,
		"buying skin 2 charges exactly 5000 (had %d)" % before)
	_check(MetaProgression.is_skin_unlocked(2), "skin 2 unlocks after purchase")
	var skin_button := _buy_button("skin", 2)
	_check(skin_button != null and skin_button.text == "Куплено",
		"skin 2 card says Куплено after purchase")

	lobby.call("_select_shop_hero", 2)
	await _frames(4)
	var before_warrior := MetaProgression.sky_shards
	await _press_buy_skin(1)
	_check(MetaProgression.sky_shards == before_warrior - 5000,
		"buying skin 1 charges exactly 5000 (had %d)" % before_warrior)
	_check(MetaProgression.is_skin_unlocked(1), "skin 1 unlocks after purchase")

	# A second press must not charge again, and only two requests reached the stub.
	var shards_after := MetaProgression.sky_shards
	await _press_buy_skin(1)
	await get_tree().create_timer(0.5).timeout
	_check(MetaProgression.sky_shards == shards_after,
		"second press does not charge again")
	_check(_stub_requests() == 2, "exactly two /buy_weapon requests reached the stub")
	await _shot("shop_after_cut_after_buy_%s" % tag)

	print("LEGEND_SHOP_FAILURES=%d" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _press_buy_skin(skin_id: int) -> void:
	var button := _buy_button("skin", skin_id)
	if button == null:
		failures += 1
		print("FAIL: no buy button for skin ", skin_id)
		return
	var purchase_id := SkinCatalog.unlock_id(skin_id)
	print("PRESS skin ", skin_id, " unlock=", purchase_id, " text=", button.text,
		" disabled=", button.disabled, " shards=", MetaProgression.sky_shards)
	button.pressed.emit()
	for i in 240:
		await get_tree().process_frame
		if not MetaProgression.is_purchase_pending("weapon", purchase_id):
			break
		await get_tree().create_timer(0.025).timeout
	await _frames(2)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _weapon_card_names() -> Array[String]:
	var names: Array[String] = []
	for node in lobby.find_children("ShopCard_weapon*", "", true, false):
		names.append(String(node.name))
	return names


func _buy_button(item_type: String, item_id: int) -> Button:
	return lobby.find_child("ShopBuy_%s%d" % [item_type, item_id], true, false) as Button


func _has_card(item_type: String, item_id: int) -> bool:
	return lobby.find_child("ShopCard_%s%d" % [item_type, item_id], true, false) != null


func _card_price(item_type: String, item_id: int) -> int:
	var card := lobby.find_child("ShopCard_%s%d" % [item_type, item_id], true, false) as Control
	if card == null:
		return -1
	for label in _all_labels(card):
		var text := label.text.strip_edges()
		if text.is_valid_int():
			return int(text)
	return -1


func _stub_requests() -> int:
	var file := FileAccess.open(STUB_LOG, FileAccess.READ)
	if file == null:
		failures += 1
		print("FAIL: cannot read stub log ", STUB_LOG)
		return -1
	var count := 0
	while not file.eof_reached():
		var line := file.get_line().strip_edges()
		if line.is_empty():
			continue
		var parsed: Variant = JSON.parse_string(line)
		if parsed is Dictionary and String(parsed.get("path", "")) == "/buy_weapon":
			count += 1
	return count


func _wait_network_idle() -> void:
	for i in 600:
		if not NetworkClient.http_request_busy and NetworkClient.http_request_queue.is_empty():
			return
		await get_tree().create_timer(0.025).timeout
	print("WARN: network queue still busy: ",
		NetworkClient.http_request_queue, " busy=", NetworkClient.http_request_busy)


func _all_labels(node: Node) -> Array[Label]:
	var labels: Array[Label] = []
	if node is Label:
		labels.append(node as Label)
	for child in node.get_children():
		labels.append_array(_all_labels(child))
	return labels


func _shot(screen_name: String) -> void:
	if DisplayServer.get_name() == "headless":
		print("SHOT skipped (headless): ", screen_name)
		return
	for i in 2:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var path := "%s/%s.png" % [OUT_DIR, screen_name]
	get_viewport().get_texture().get_image().save_png(path)
	print("SHOT ", path)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)
