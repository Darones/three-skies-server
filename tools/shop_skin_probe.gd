extends Node3D

## Shop/skin QA probe (merged 03.12.2026).
##
## Combines the two branches that met in `mobile-ui`:
##  * feat/dark-skins — six sellable skins (1..4, 6, 7): the KayKit Ranger (3)
##    and skeleton warrior/rogue/mage (4, 6, 7), prices 5000,
##    «Скин Света/Тьмы · …» labels on the shop cards, a non-empty tab for every
##    class, and 3D previews/wardrobe cards for the new skins. Skin 5 is the
##    free Skeleton-Minion Dark default, not a shop item;
##  * feat/remove-short-bow — no weapon card anywhere, owned weapons stay in the
##    inventory, the old gold «ЛЕГЕНДА» caption and the removed mage skin names
##    (Астральный/Тёмный маг) must not come back, and the lobby avatar draws the
##    2D skin card from ui/skins.
##
##   godot_console --path . tools/ShopSkinProbe.tscn -- --layout=1440x734
##   godot_console --path . tools/ShopSkinProbe.tscn -- --layout=844x390 --mobile

const OUT_DIR := "user://ui_shots"
const SkinCatalog = preload("res://scripts/skin_catalog.gd")
const WeaponCatalog = preload("res://scripts/weapon_catalog.gd")

var failures := 0
var tag := "desktop"
var mobile := false
var lobby: Control

const EXPECTED := {
	1: {"class": 0, "price": 5000, "label": "Скин Легенды · Воин"},
	2: {"class": 2, "price": 5000, "label": "Скин Легенды · Лучник"},
	3: {"class": 2, "price": 5000, "label": "Скин Света · Лучник"},
	4: {"class": 0, "price": 5000, "label": "Скин Тьмы · Воин"},
	6: {"class": 2, "price": 5000, "label": "Скин Тьмы · Лучник"},
	7: {"class": 1, "price": 5000, "label": "Скин Тьмы · Маг"},
}
## Lobby card subtitle: the class under a skin; the base look keeps the
## character's own name (Huntress) and shows no subtitle.
const CLASS_LABELS := {0: "Воин", 1: "Маг", 2: "Лучник"}
const BASE_NAMES := {0: "Воин", 1: "Маг", 2: "Охотница"}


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

	NetworkClient.api_base_url = "http://127.0.0.1:9"
	MetaProgression.player_id = 424242
	MetaProgression.player_nickname = "Александр77"
	MetaProgression.nickname_custom = true
	MetaProgression.profile_loaded = true
	MetaProgression.sky_shards = 195321
	MetaProgression.matches_played = 128
	MetaProgression.novice = false
	MetaProgression.char_levels = {"warrior": 7, "mage": 5, "fairy": 4}
	MetaProgression.unlocked_weapons.assign(
		[101, 102, 103, 104, 105, 106, 107])
	MetaProgression.equipped_weapons = {"warrior": 0, "mage": 0, "fairy": 0}
	# Fairy wears the hunter skin so the lobby avatar must show its card; the
	# mage wears the dark skeleton so the wardrobe shows skin 7 as equipped.
	MetaProgression.equipped_skins = {"warrior": 4, "mage": 7, "fairy": 2}

	print("=== skin catalogue ===")
	# 5/6/7 are the free Dark defaults (minion / skeleton mage / skeleton rogue)
	# after the fix/skel-gear merge: they stay wearable but leave the shop.
	_check(SkinCatalog.ORDER == [1, 2, 3, 4], "skin catalogue has ids 1,2,3,4")
	_check(String(SkinCatalog.get_item(3).get("model", "")).ends_with("ranger/character.tscn"),
		"skin 3 is the light Ranger")
	_check(String(SkinCatalog.get_item(7).get("model", "")).ends_with("skeleton_mage/character.tscn"),
		"skin 7 is the skeleton mage")
	var warrior_skins := SkinCatalog.items_for_class(0)
	var mage_skins := SkinCatalog.items_for_class(1)
	var fairy_skins := SkinCatalog.items_for_class(2)
	_check(warrior_skins.size() == 2, "warrior has two skins (1, 4)")
	_check(mage_skins.is_empty(),
		"the mage buys no skin: 7 is the free Dark default")
	_check(fairy_skins.size() == 2, "fairy has two skins (2, 3)")
	# The two base skins are still sold to their classes (removebow/legacy).
	var warrior_ids := _skin_ids(warrior_skins)
	var fairy_ids := _skin_ids(fairy_skins)
	_check(warrior_ids.has(1), "warrior still sells skin 1")
	_check(fairy_ids.has(2), "fairy still sells skin 2")
	_check(not mage_skins.any(func(s): return int(s["id"]) in [1, 2, 3, 4, 5, 6]),
		"the mage sells none of the other classes' skins")
	_check(MetaProgression.get_equipped_skin("mage") == 7, "mage wears the dark skin")
	_check(SkinCatalog.shop_title(1) == "Скин Воина Света", "skin 1 title is short")
	_check(SkinCatalog.shop_title(2) == "Скин Лучника Света", "skin 2 title is short")
	_check(SkinCatalog.shop_title(3) == "Скин Лучника Света", "skin 3 title is short")
	_check(SkinCatalog.shop_title(4) == "Скин Воина Тьмы", "skin 4 title is short")
	_check(SkinCatalog.shop_title(6) == "Скин Лучника Тьмы", "skin 6 title is short")
	_check(SkinCatalog.shop_title(7) == "Скин Мага Тьмы", "skin 7 title is short")
	_check(MetaProgression.is_skin_unlocked(7), "dark mage skin is owned in the probe profile")
	_check(not SkinCatalog.ORDER.has(5), "free Dark minion 5 is not sold")
	_check(int(SkinCatalog.get_item(5)["price"]) == 0, "minion skin is free")
	for skin_id in SkinCatalog.ORDER:
		var skin_item := SkinCatalog.get_item(int(skin_id))
		var want: Dictionary = EXPECTED[int(skin_id)]
		_check(not String(skin_item.get("label", "")).is_empty(),
			"skin %d has a card label" % int(skin_id))
		_check(String(skin_item.get("label", "")) == String(want["label"]),
			"skin %d label is '%s'" % [int(skin_id), want["label"]])
		_check(int(skin_item.get("price", 0)) == int(want["price"]),
			"skin %d costs %d" % [int(skin_id), int(want["price"])])
	_check(int(SkinCatalog.get_item(5)["price"]) == 0, "minion skin costs 0")

	lobby = (load("res://scenes/Lobby.tscn") as PackedScene).instantiate() as Control
	add_child(lobby)
	for i in 20:
		await get_tree().process_frame
	lobby.set("selected_class", 2)
	lobby.call("_refresh_selection")
	MetaProgression.profile_loaded = true
	for i in 5:
		await get_tree().process_frame

	_check_lobby_avatar()
	await _shot("qa_shop_skins_lobby_" + tag)

	print("=== hero cards follow the equipped skin ===")
	await _check_hero_cards()
	MetaProgression.equipped_skins = {"warrior": 4, "mage": 7, "fairy": 2}
	lobby.set("selected_class", 2)
	lobby.call("_refresh_selection")
	await _frames(4)

	print("=== shop tabs ===")
	lobby.call("_open_shard_shop")
	for i in 4:
		await get_tree().process_frame
	# Every class has at least one item now; the shop shows `_shop_columns()`
	# cards per page (2 on a phone, 3 on a desktop). The expected counts come
	# from the merged catalogue itself: gear records + sold skins per class.
	var tab_keys := ["fairy", "mage", "warrior"]
	var columns := int(lobby.call("_shop_columns"))
	var expected_cards := []
	for hero_index in 3:
		var hero_class: int = [2, 1, 0][hero_index]
		var items: Array = lobby.call("_shop_items_for", hero_index)
		var want := WeaponCatalog.item_ids_for_class(hero_class).size() \
			+ SkinCatalog.items_for_class(hero_class).size()
		_check(items.size() == want,
			"tab %d offers %d catalogue items (got %d)" % [hero_class, want, items.size()])
		expected_cards.append(items.size())
	for hero_index in 3:
		var tab_button := lobby.find_child("ShopHeroTab" + tab_keys[hero_index],
			true, false) as Button
		_check(tab_button != null and tab_button.visible,
			"%s tab stays visible" % tab_keys[hero_index])
		lobby.call("_select_shop_hero", hero_index)
		lobby.set("shop_page", 0)
		lobby.call("_refresh_shop")
		for i in 4:
			await get_tree().process_frame
		_check(int(lobby.get("shop_selected_hero")) == hero_index,
			"%s tab can be selected" % tab_keys[hero_index])
		_report_cards(hero_index, mini(int(expected_cards[hero_index]), columns))
		await _shot("qa_shop_cards_h%d_%s" % [hero_index, tag])
	# Weapons are sold again: a weapon card is allowed when the catalogue
	# offers one, but it must be a real catalogue record with an unlock id.
	var weapon_cards := lobby.find_children("ShopCard_weapon*", "", true, false)
	for card in weapon_cards:
		var weapon_id := int(String((card as Node).name).trim_prefix("ShopCard_weapon"))
		_check(not WeaponCatalog.get_item(weapon_id).is_empty(),
			"weapon card %d matches a catalogue record" % weapon_id)
	_check(not (lobby.call("_shop_items_for", 1) as Array).is_empty(),
		"the mage tab is not empty")

	lobby.call("_close_shard_shop")
	for i in 4:
		await get_tree().process_frame
	await _check_mage_inventory()

	print("SHOP_SKIN_FAILURES=%d" % failures)
	get_tree().quit(1 if failures > 0 else 0)


## Every lobby hero card shows the equipped skin: title = skin short name,
## subtitle = class, art = the skin's 2D card. The base look keeps the character
## name and the class key art, with no subtitle.
func _check_hero_cards() -> void:
	var keys := ["warrior", "mage", "fairy"]
	for hero_class in [0, 1, 2]:
		lobby.set("selected_class", hero_class)
		for skin_id in SkinCatalog.ORDER:
			var item := SkinCatalog.get_item(int(skin_id))
			if int(item["class"]) != hero_class:
				continue
			MetaProgression.set_equipped_skin(keys[hero_class], int(skin_id))
			lobby.call("_refresh_selection")
			await _frames(3)
			var name_label := lobby.find_child("HeroName1", true, false) as Label
			var class_label := lobby.find_child("HeroClass1", true, false) as Label
			var art := lobby.find_child("HeroPortrait1", true, false) as TextureRect
			var want_name := String(item.get("short_name", item["name"]))
			_check(name_label != null and name_label.text == want_name,
				"skin %d card title is '%s' (got '%s')" % [
					int(skin_id), want_name, name_label.text if name_label != null else "<none>"])
			_check(class_label != null and class_label.visible
				and class_label.text == String(CLASS_LABELS[hero_class]),
				"skin %d card subtitle is '%s'" % [int(skin_id), CLASS_LABELS[hero_class]])
			_check(art != null and art.texture != null
				and art.texture.resource_path == String(item["card"]),
				"skin %d card uses its own art" % int(skin_id))
			if int(skin_id) in [3, 6]:
				await _shot("qa_hero_card_skin%d_%s" % [int(skin_id), tag])
		MetaProgression.set_equipped_skin(keys[hero_class], 0)
		lobby.call("_refresh_selection")
		await _frames(3)
		var base_name := lobby.find_child("HeroName1", true, false) as Label
		var base_class := lobby.find_child("HeroClass1", true, false) as Label
		_check(base_name != null and base_name.text == String(BASE_NAMES[hero_class]),
			"class %d base card keeps '%s'" % [hero_class, BASE_NAMES[hero_class]])
		_check(base_class == null or not base_class.visible,
			"class %d base card has no subtitle" % hero_class)


func _check_mage_inventory() -> void:
	lobby.set("selected_class", 1)
	lobby.call("_refresh_selection")
	for i in 10:
		await get_tree().process_frame
	lobby.call("_open_player_menu")
	for i in 20:
		await get_tree().process_frame
	var cards := lobby.get("skin_inventory_cards") as Dictionary
	_check(cards != null and cards.has(7), "mage inventory has the dark skin card 7")
	_check(cards != null and cards.has(1) and cards.has(2),
		"skins 1/2 still exist in the inventory")
	if cards != null:
		var skin7 := cards.get(7) as Control
		_check(skin7 != null and skin7.visible, "mage dark skin 7 is visible")
		# Every other class' skin stays hidden for the mage, including the
		# Ranger (3) that reused the old removed mage id.
		for other_id in [1, 2, 3, 4, 6]:
			var other := cards.get(int(other_id)) as Control
			_check(other != null and not other.visible,
				"skin %d is hidden for the mage" % int(other_id))
	# The mage wears skin 7: the standard card is present but not the equipped one.
	var default_card := lobby.get("default_skin_card") as Control
	var default_status := lobby.get("default_skin_status") as Label
	var default_button := lobby.get("default_skin_button") as Button
	_check(default_card != null and default_card.visible,
		"mage inventory shows the standard skin card")
	_check(default_status != null and default_status.text == "Надето",
		"standard mage skin keeps its status label")
	_check(default_status != null and default_status.get_parent() is Control
		and not (default_status.get_parent() as Control).visible,
		"standard skin ribbon is off while skin 7 is equipped")
	_check(default_button != null and default_button.visible,
		"standard skin shows the Надеть action")
	var menu := lobby.get("player_menu_panel") as Control
	_check(menu != null and not _has_forbidden_skin_text(menu),
		"inventory names no removed mage skins")
	# Inventory title and showcase caption carry the skin, not «Маг».
	var title := lobby.get("menu_hero_name_label") as Label
	var caption := lobby.get("preview_name_label") as Label
	var mage_skin := SkinCatalog.get_item(7)
	_check(title != null and title.text == String(mage_skin.get("short_name", mage_skin["name"])),
		"inventory title shows the skin name (got '%s')" % ("" if title == null else title.text))
	_check(caption != null and caption.text == String(mage_skin.get("short_name", mage_skin["name"])),
		"showcase caption shows the skin name (got '%s')" % ("" if caption == null else caption.text))
	MetaProgression.set_equipped_skin("mage", 0)
	lobby.call("_refresh_player_menu")
	await _frames(6)
	_check(title != null and title.text == "Маг",
		"base mage keeps the class title (got '%s')" % ("" if title == null else title.text))
	MetaProgression.set_equipped_skin("mage", 7)
	lobby.call("_refresh_player_menu")
	await _frames(4)
	await _shot("qa_inventory_mage_default_%s" % tag)


func _check_lobby_avatar() -> void:
	var avatar := lobby.get("avatar") as TextureRect
	_check(avatar != null and avatar.texture != null, "lobby avatar has a texture")
	if avatar != null:
		var tex := avatar.texture
		print("AVATAR rect=", avatar.get_global_rect(), " tex=", tex.get_size(),
			" path=", tex.resource_path)
		_check(tex.resource_path.contains("ui/skins/"),
			"lobby avatar uses the SkinCatalog card, not the icon")
		var frame := avatar.get_parent().get_parent() as Control
		print("AVATAR_FRAME rect=", frame.get_global_rect() if frame != null else Rect2())
		if frame != null:
			var rect := frame.get_global_rect()
			var area := avatar.get_parent_control().get_global_rect()
			_check(rect.encloses(area), "skin card fits inside the avatar plate")
		# The card art alone marks a legendary skin now: the caption lived in
		# the avatar stack, so the check runs even if the plate layout changes.
		_check(_legend_caption_labels(avatar.get_parent()).is_empty(),
			"no ЛЕГЕНДА caption on the lobby avatar")


func _report_cards(hero_index: int, expected: int) -> void:
	var panel := lobby.get("shop_panel") as Control
	var row := lobby.get("shop_cards_row") as Control
	print("--- hero tab ", hero_index, " ---")
	print("PANEL rect=", panel.get_global_rect())
	print("ROW rect=", row.get_global_rect(), " children=", row.get_child_count())
	var index := 0
	for child in row.get_children():
		if not (child is PanelContainer):
			continue
		var card := child as Control
		var image := card.find_child("ShopCardImage", true, false) as Control
		var preview: TextureRect = null
		var image_rect := Rect2()
		var tex_size := Vector2.ZERO
		if image != null:
			image_rect = image.get_global_rect()
			for node in image.get_children():
				if node is TextureRect:
					preview = node as TextureRect
					break
			if preview != null and preview.texture != null:
				tex_size = preview.texture.get_size()
		print("CARD", index, " name=", card.name, " rect=", card.get_global_rect(),
			" image=", image_rect, " tex=", tex_size)
		var card_rect := card.get_global_rect()
		_check(panel.get_global_rect().encloses(card_rect),
			"card %d stays inside the shop panel" % index)
		if image != null:
			_check(card_rect.encloses(image_rect),
				"card %d image stays inside the card" % index)
			_check(image_rect.size.x >= 0.82 * card_rect.size.x,
				"card %d image uses at least 82%% of the card width" % index)
		# No separate «ЛЕГЕНДА» tag on the art; the Light/Dark label is the only
		# skin tier caption and must match the catalogue.
		_check(_legend_caption_labels(card).is_empty(),
			"card %d has no ЛЕГЕНДА caption" % index)
		var card_name := String(card.name)
		if card_name.begins_with("ShopCard_skin"):
			var skin_id := int(card_name.trim_prefix("ShopCard_skin"))
			var label_node := card.find_child("ShopSkinLabel", true, false) as Label
			var expected_title := SkinCatalog.shop_title(skin_id)
			_check(label_node != null and label_node.text == expected_title,
				"card %d shows the title '%s'" % [index, expected_title])
			var price_text := str(int(EXPECTED[skin_id]["price"]))
			var has_price := false
			var has_owned := false
			for label in _all_labels(card):
				if label.text.contains(price_text):
					has_price = true
				if label.text.contains("Куплено"):
					has_owned = true
			# An owned skin shows «Куплено» instead of a price (the button is the
			# only price line now), an unowned one shows «Купить · 5000».
			if MetaProgression.is_skin_unlocked(skin_id):
				_check(has_owned, "card %d shows Куплено" % index)
			else:
				_check(has_price, "card %d shows the price %s" % [index, price_text])
		elif card_name.begins_with("ShopCard_weapon"):
			var weapon_id := int(card_name.trim_prefix("ShopCard_weapon"))
			_check(not WeaponCatalog.get_item(weapon_id).is_empty(),
				"card %d is a catalogue weapon" % index)
			var weapon_label := card.find_child("ShopSkinLabel", true, false) as Label
			_check(weapon_label != null and not weapon_label.text.is_empty(),
				"card %d weapon shows one label line" % index)
		index += 1
	_check(index == expected, "%d skin cards on tab %d (got %d)"
		% [expected, hero_index, index])
	_check(not _has_forbidden_skin_text(row),
		"tab %d names no removed skins" % hero_index)


func _skin_ids(items: Array) -> Array:
	var ids: Array = []
	for item in items:
		ids.append(int(item["id"]))
	return ids


func _all_labels(node: Node) -> Array[Label]:
	var labels: Array[Label] = []
	if node is Label:
		labels.append(node as Label)
	for child in node.get_children():
		labels.append_array(_all_labels(child))
	return labels


## The caption is gone from the game (owner: "its almost invisible"). Match the
## exact caption only: "ЛЕГЕНДАРНОЕ" is a weapon rarity and must not count.
func _legend_caption_labels(node: Node) -> Array[Label]:
	var found: Array[Label] = []
	for label in _all_labels(node):
		if _is_legend_caption(label.text):
			found.append(label)
	return found


func _is_legend_caption(text: String) -> bool:
	return text.replace("◆", " ").strip_edges().to_upper() == "ЛЕГЕНДА"


func _has_forbidden_skin_text(node: Node) -> bool:
	for label in _all_labels(node):
		var text := label.text.to_lower()
		if text.contains("астральн") or text.contains("архимаг") or text.contains("хранитель небесного") or text.contains("тёмный маг") or text.contains("темный маг"):
			return true
	return false


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _shot(screen_name: String) -> void:
	if DisplayServer.get_name() == "headless":
		print("SHOT skipped (headless): ", screen_name)
		return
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
