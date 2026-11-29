extends Node3D

## Shop QA for the generated legendary weapons (ids 14, 15, 17) and the
## barbarian axe cut from the warrior rig (id 16).
##
## Verifies class filtering, the shard prices (800/800/500/1500), card
## geometry at desktop and phone layouts, rarity captions of ids 6/9/16, and
## runs the real client purchase path against a local stub of POST /buy_weapon
## (server/main.go rules: fixed price, idempotent retry).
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
	MetaProgression.sky_shards = 5000
	MetaProgression.matches_played = 128
	MetaProgression.novice = false
	MetaProgression.char_levels = {"warrior": 7, "mage": 5, "fairy": 4}
	MetaProgression.unlocked_weapons.assign([1, 2, 3, 4, 5, 6, 7, 8, 9, 101, 102])
	MetaProgression.equipped_weapons = {"warrior": 7, "mage": 9, "fairy": 5}

	lobby = (load("res://scenes/Lobby.tscn") as PackedScene).instantiate() as Control
	add_child(lobby)
	for i in 20:
		await get_tree().process_frame
	lobby.call("_open_shard_shop")
	for i in 6:
		await get_tree().process_frame

	print("=== catalogue ===")
	for weapon_id in [14, 15, 16, 17]:
		var item := WeaponCatalog.get_item(weapon_id)
		print("ITEM ", weapon_id, " name=", item.get("name"), " class=", item.get("class"),
			" price=", item.get("price"), " rarity=", item.get("rarity"),
			" shop=", item.get("shop_enabled"), " model=", item.get("model"))
	var expected := {14: [0, 800], 15: [1, 800], 16: [0, 500], 17: [0, 1500]}
	for weapon_id in [14, 15, 16, 17]:
		var item := WeaponCatalog.get_item(weapon_id)
		_check(int(item.get("price", 0)) == int(expected[weapon_id][1]),
			"item %d costs %d shards" % [weapon_id, int(expected[weapon_id][1])])
		_check(int(item.get("class", -1)) == int(expected[weapon_id][0]),
			"item %d has the right class" % weapon_id)
	_check(WeaponCatalog.get_item(16).get("name") == "Топор варвара",
		"item 16 is named Топор варвара")
	_check(WeaponCatalog.get_item(16).get("hand") == "handslot.r",
		"item 16 is held in handslot.r")
	_check(String(WeaponCatalog.get_item(16).get("model", "")).ends_with("barbarian_axe.glb"),
		"item 16 points at barbarian_axe.glb")
	_check(WeaponCatalog.get_item(17).get("name") == "Топор Небесного Осколка",
		"item 17 is named Топор Небесного Осколка")
	_check(WeaponCatalog.get_item(17).get("hand") == "handslot.r",
		"item 17 is held in handslot.r")
	_check(String(WeaponCatalog.get_item(17).get("model", "")).ends_with("legendary_axe.glb"),
		"item 17 points at legendary_axe.glb")
	_check(String(WeaponCatalog.get_item(17).get("icon", "")).ends_with("legendary_axe.png"),
		"item 17 uses legendary_axe.png")
	_check(WeaponCatalog.get_item(17).get("rarity") == "Легендарное",
		"item 17 rarity is Легендарное")
	_check(bool(WeaponCatalog.get_item(17).get("shop_enabled", false)),
		"item 17 is enabled in the shop")
	_check(not bool(WeaponCatalog.get_item(17).get("builtin", true)),
		"item 17 is not builtin")
	_check(WeaponCatalog.get_item(6).get("rarity") == "Обычное",
		"item 6 rarity is Обычное")
	_check(WeaponCatalog.get_item(9).get("rarity") == "Редкое",
		"item 9 rarity is Редкое")
	_check(int(WeaponCatalog.get_item(6).get("price", 0)) == 100,
		"item 6 still costs 100 shards")
	_check(int(WeaponCatalog.get_item(9).get("price", 0)) == 400,
		"item 9 still costs 400 shards")

	print("=== skins ===")
	_check(SkinCatalog.ORDER == [1, 2], "skin catalogue has only ids 1 and 2")
	_check(SkinCatalog.get_item(3).is_empty() and SkinCatalog.get_item(4).is_empty(),
		"mage skins 3/4 are removed from the catalogue")
	_check(SkinCatalog.items_for_class(1).is_empty(), "mage has no skin offers")
	var warrior_skins := SkinCatalog.items_for_class(0)
	var fairy_skins := SkinCatalog.items_for_class(2)
	_check(warrior_skins.size() == 1 and int(warrior_skins[0]["id"]) == 1,
		"warrior keeps skin 1")
	_check(fairy_skins.size() == 1 and int(fairy_skins[0]["id"]) == 2,
		"fairy keeps skin 2")
	_check(MetaProgression.get_equipped_skin("mage") == 0,
		"mage uses the standard skin")

	var warrior_ids: Array = WeaponCatalog.item_ids_for_class(0)
	var mage_ids: Array = WeaponCatalog.item_ids_for_class(1)
	_check(warrior_ids.has(4), "warrior shop lists 4")
	_check(warrior_ids.has(14), "warrior shop lists 14")
	_check(warrior_ids.has(16), "warrior shop lists 16")
	_check(warrior_ids.has(17), "warrior shop lists 17")
	_check(not mage_ids.has(16), "mage shop hides 16")
	_check(not mage_ids.has(17), "mage shop hides 17")
	_check(not warrior_ids.has(15), "warrior shop hides 15")
	_check(mage_ids.has(15), "mage shop lists 15")
	_check(mage_ids.has(6), "mage shop lists 6")
	_check(mage_ids.has(9), "mage shop lists 9")
	_check(warrior_ids.count(16) == 1 and warrior_ids.count(14) == 1 and warrior_ids.count(4) == 1
		and warrior_ids.count(17) == 1,
		"ids 4, 14, 16 and 17 appear exactly once")
	_check(int(WeaponCatalog.get_item(4).get("price", 0)) != int(WeaponCatalog.get_item(16).get("price", 0)),
		"axe 16 and axe 4 have different prices")
	var unique_ids := {}
	for item_id in WeaponCatalog.ORDER:
		_check(not unique_ids.has(item_id), "ORDER id %d is unique" % item_id)
		unique_ids[item_id] = true
	_check(int(WeaponCatalog.get_item(16).get("id", 0)) == 16, "item 16 carries id 16")
	_check(int(WeaponCatalog.get_item(14).get("id", 0)) == 14, "item 14 carries id 14")

	# Warrior, page 2: the legendary sword (14), the barbarian axe (16) and
	# the legendary axe (17).
	lobby.call("_select_shop_hero", 2)
	await _frames(4)
	lobby.call("_change_shop_page", 1)
	await _frames(4)
	_report_page(0, 14, "warrior")
	_report_page(0, 16, "warrior")
	_report_page(0, 17, "warrior")
	await _shot("shop_new_warrior_14_16_17_%s" % tag)
	_check(_has_card(14), "warrior page 2 shows card 14")
	_check(_has_card(16), "warrior page 2 shows card 16")
	_check(_has_card(17), "warrior page 2 shows card 17")
	_check(not _has_card(15), "warrior page 2 does not show card 15")
	_check(_card_price(14) == 800, "card 14 shows price 800")
	_check(_card_price(16) == 500, "card 16 shows price 500")
	_check(_card_price(17) == 1500, "card 17 shows price 1500")
	_check(_card_icon_path(14).contains("legendary_sword.png"),
		"card 14 uses the sword icon")
	_check(_card_icon_path(16).contains("barbarian_axe.png"),
		"card 16 uses the barbarian axe icon")
	_check(_card_icon_path(17).contains("legendary_axe.png"),
		"card 17 uses the legendary axe icon")
	_check(_card_type_text(14) == "Оружие · Легендарное", "card 14 is legendary")
	_check(_card_type_text(16) == "Оружие · Редкое", "card 16 is rare")
	_check(_card_type_text(17) == "Оружие · Легендарное", "card 17 is legendary")
	_check(_card_type_color(16).is_equal_approx(Color(1.0, 0.55, 0.4)),
		"card 16 rare caption is orange")
	_check(_card(16).get_global_rect().size.x > 10.0, "card 16 has a real width")
	_check(_card(17).get_global_rect().size.x > 10.0, "card 17 has a real width")

	# Mage, page 1: the two re-rarified staffs, ids 6 and 9.
	lobby.call("_select_shop_hero", 1)
	await _frames(4)
	await _shot("shop_new_mage_staffs_6_9_%s" % tag)
	_check(_has_card(6), "mage page 1 shows card 6")
	_check(_has_card(9), "mage page 1 shows card 9")
	_check(_card_type_text(6) == "Оружие · Обычное", "card 6 caption is Обычное")
	_check(_card_type_color(6).is_equal_approx(Color(0.62, 0.68, 0.78)),
		"card 6 ordinary caption is grey-blue")
	_check(_card_type_text(9) == "Оружие · Редкое", "card 9 caption is Редкое")
	_check(_card_type_color(9).is_equal_approx(Color(1.0, 0.55, 0.4)),
		"card 9 rare caption is orange")
	_check(_card_price(6) == 100, "card 6 shows price 100")
	_check(_card_price(9) == 400, "card 9 shows price 400")
	_check(not _has_skin_card(3) and not _has_skin_card(4),
		"mage page 1 has no removed skin cards")
	var mage_row := lobby.get("shop_cards_row") as Control
	_check(mage_row != null and not _has_forbidden_skin_text(mage_row),
		"mage page 1 names no removed skins")

	# Mage, page 2: the new staff is the only card, now 800.
	lobby.call("_change_shop_page", 1)
	await _frames(4)
	_report_page(1, 15, "mage")
	await _shot("shop_new_mage_15_%s" % tag)
	_check(_has_card(15), "mage page 2 shows card 15")
	_check(not _has_card(14), "mage page 2 does not show card 14")
	_check(_card_price(15) == 800, "card 15 shows price 800")
	_check(_card_icon_path(15).contains("legendary_staff.png"),
		"card 15 uses the staff icon")

	# Buy the sword and the axe through the real buttons and NetworkClient path.
	lobby.call("_select_shop_hero", 2)
	await _frames(4)
	lobby.call("_change_shop_page", 1)
	await _frames(4)
	print("NET before buy: busy=", NetworkClient.http_request_busy,
		" queue=", NetworkClient.http_request_queue.size())
	await _wait_network_idle()
	var before := MetaProgression.sky_shards
	await _press_buy(14)
	_check(MetaProgression.sky_shards == before - 800,
		"buying 14 charges exactly 800 shards (had %d)" % before)
	_check(14 in MetaProgression.unlocked_weapons, "weapon 14 is unlocked after purchase")
	var purchased_button := _buy_button(14)
	_check(purchased_button != null and purchased_button.text == "Куплено",
		"card 14 says Куплено after purchase")
	_check(purchased_button != null and purchased_button.disabled,
		"buy button 14 is disabled once owned")
	var shards_before_axe := MetaProgression.sky_shards
	await _press_buy(16)
	_check(MetaProgression.sky_shards == shards_before_axe - 500,
		"buying 16 charges exactly 500 shards (had %d)" % shards_before_axe)
	_check(16 in MetaProgression.unlocked_weapons, "weapon 16 is unlocked after purchase")
	var axe_button := _buy_button(16)
	_check(axe_button != null and axe_button.text == "Куплено",
		"card 16 says Куплено after purchase")
	_check(axe_button != null and axe_button.disabled,
		"buy button 16 is disabled once owned")
	var shards_before_legend := MetaProgression.sky_shards
	await _press_buy(17)
	_check(MetaProgression.sky_shards == shards_before_legend - 1500,
		"buying 17 charges exactly 1500 shards (had %d)" % shards_before_legend)
	_check(17 in MetaProgression.unlocked_weapons, "weapon 17 is unlocked after purchase")
	var legend_button := _buy_button(17)
	_check(legend_button != null and legend_button.text == "Куплено",
		"card 17 says Куплено after purchase")
	_check(legend_button != null and legend_button.disabled,
		"buy button 17 is disabled once owned")
	await _shot("shop_new_after_buy_%s" % tag)

	# A second press must not reach the server or charge again.
	var shards_after := MetaProgression.sky_shards
	await _press_buy(14)
	await _press_buy(16)
	await _press_buy(17)
	await get_tree().create_timer(0.5).timeout
	_check(MetaProgression.sky_shards == shards_after,
		"second press does not charge again")
	_check(_stub_requests() == 3, "exactly three /buy_weapon requests reached the server")

	print("LEGEND_SHOP_FAILURES=%d" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _press_buy(weapon_id: int) -> void:
	var button := _buy_button(weapon_id)
	if button == null:
		failures += 1
		print("FAIL: no buy button for ", weapon_id)
		return
	print("NET before press ", weapon_id, ": busy=", NetworkClient.http_request_busy,
		" queue=", NetworkClient.http_request_queue.size())
	print("PRESS ", weapon_id, " text=", button.text, " disabled=", button.disabled,
		" shards=", MetaProgression.sky_shards, " loaded=", MetaProgression.profile_loaded,
		" player=", MetaProgression.player_id)
	button.pressed.emit()
	print("AFTER PRESS pending=", MetaProgression.pending_purchase_type, "/", MetaProgression.pending_purchase_id)
	# The local stub answers in a few milliseconds; 6 s is only a safety cap.
	for i in 240:
		await get_tree().process_frame
		if not MetaProgression.is_purchase_pending("weapon", weapon_id):
			break
		await get_tree().create_timer(0.025).timeout
	for i in 2:
		await get_tree().process_frame


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _buy_button(weapon_id: int) -> Button:
	return lobby.find_child("ShopBuy_weapon%d" % weapon_id, true, false) as Button


func _has_card(weapon_id: int) -> bool:
	return lobby.find_child("ShopCard_weapon%d" % weapon_id, true, false) != null


func _has_skin_card(skin_id: int) -> bool:
	return lobby.find_child("ShopCard_skin%d" % skin_id, true, false) != null


func _card(weapon_id: int) -> Control:
	return lobby.find_child("ShopCard_weapon%d" % weapon_id, true, false) as Control


func _card_price(weapon_id: int) -> int:
	var card := _card(weapon_id)
	if card == null:
		return -1
	for label in _all_labels(card):
		var text := label.text.strip_edges()
		if text.is_valid_int():
			return int(text)
	return -1


func _card_type_label(weapon_id: int) -> Label:
	var card := _card(weapon_id)
	if card == null:
		return null
	for label in _all_labels(card):
		if label.text.begins_with("Оружие · "):
			return label
	return null


func _card_type_text(weapon_id: int) -> String:
	var label := _card_type_label(weapon_id)
	return "" if label == null else label.text


func _card_type_color(weapon_id: int) -> Color:
	var label := _card_type_label(weapon_id)
	if label == null:
		return Color.BLACK
	return label.get_theme_color("font_color")


func _card_icon_path(weapon_id: int) -> String:
	var card := _card(weapon_id)
	if card == null:
		return ""
	var image := card.find_child("ShopCardImage", true, false)
	if image == null:
		return ""
	for node in image.get_children():
		if node is TextureRect and (node as TextureRect).texture != null:
			return (node as TextureRect).texture.resource_path
	return ""


func _report_page(hero_index: int, weapon_id: int, tag_name: String) -> void:
	var panel := lobby.get("shop_panel") as Control
	var row := lobby.get("shop_cards_row") as Control
	print("--- ", tag_name, " hero tab ", hero_index, " ---")
	print("PANEL rect=", panel.get_global_rect())
	print("ROW rect=", row.get_global_rect(), " children=", row.get_child_count(),
		" page=", lobby.get("shop_page"), "/", int(lobby.call("_shop_page_count")))
	var card := _card(weapon_id)
	_check(card != null, "%s: card %d exists" % [tag_name, weapon_id])
	if card == null:
		return
	var card_rect := card.get_global_rect()
	print("CARD", weapon_id, " rect=", card_rect, " price=", _card_price(weapon_id),
		" icon=", _card_icon_path(weapon_id))
	_check(panel.get_global_rect().encloses(card_rect),
		"%s: card %d stays inside the shop panel" % [tag_name, weapon_id])
	var image := card.find_child("ShopCardImage", true, false) as Control
	if image != null:
		_check(card_rect.encloses(image.get_global_rect()),
			"%s: card %d image stays inside the card" % [tag_name, weapon_id])
		_check(image.get_global_rect().size.x >= 0.82 * card_rect.size.x,
			"%s: card %d image uses at least 82%% of the width" % [tag_name, weapon_id])
	var buy := _buy_button(weapon_id)
	if buy != null:
		_check(card_rect.encloses(buy.get_global_rect()),
			"%s: buy button %d stays inside the card" % [tag_name, weapon_id])
		_check(buy.visible, "%s: buy button %d is visible" % [tag_name, weapon_id])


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


func _has_forbidden_skin_text(node: Node) -> bool:
	for label in _all_labels(node):
		var text := label.text.to_lower()
		if text.contains("астральн") or text.contains("архимаг") or text.contains("хранитель небесного") or text.contains("тёмный маг") or text.contains("темный маг"):
			return true
	return false


func _shot(screen_name: String) -> void:
	for i in 2:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var image := get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [OUT_DIR, screen_name]
	var error := image.save_png(path)
	if error != OK:
		failures += 1
		print("SHOT_FAIL ", screen_name, " ", error)
	else:
		print("SHOT ", screen_name, " ", image.get_size(), " ", path)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)
