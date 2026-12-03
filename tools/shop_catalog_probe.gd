extends Node3D

## Merged shop catalogue QA (03.12.2026).
##
## Reconciles the two branches that met in `mobile-ui`:
##  * feat/remove-short-bow — weapons are no longer for sale at all (ids 1..17
##    stay owned-capable but shop_enabled=false), the short bow (id 5) is gone,
##    owned weapons 4/6/7/13 still equip, an old `equipped_weapons.fairy = 5`
##    save rolls back to 0 and no weapon card is drawn;
##  * feat/dark-skins — seven skins (ids 1..7), the KayKit Ranger and skeletons
##    3..7 with their «Скин Света/Тьмы · …» labels, prices 5000 (minion 1500),
##    unlock ids 103..107, purchases queued once, and the shop/inventory tabs.
##
## The shop must therefore show seven skin cards, zero weapon cards, all three
## class tabs non-empty.
##
##   godot_console --path . tools/ShopCatalogProbe.tscn -- --layout=1440x734

const OUT_DIR := "res://docs/qa-darkskins"
const WeaponCatalog = preload("res://scripts/weapon_catalog.gd")
const SkinCatalog = preload("res://scripts/skin_catalog.gd")

var failures := 0
var tag := "desktop"
var lobby: Control

const EXPECTED := {
	1: {"class": 0, "price": 5000, "label": "Скин Легенды · Воин"},
	2: {"class": 2, "price": 5000, "label": "Скин Легенды · Лучник"},
	3: {"class": 2, "price": 5000, "label": "Скин Света · Лучник"},
	4: {"class": 0, "price": 5000, "label": "Скин Тьмы · Воин"},
	5: {"class": 0, "price": 1500, "label": "Скин Тьмы · Воин"},
	6: {"class": 2, "price": 5000, "label": "Скин Тьмы · Лучник"},
	7: {"class": 1, "price": 5000, "label": "Скин Тьмы · Маг"},
}
const SLOT_BY_ID := {
	1: "1H_Sword", 2: "1H_Crossbow", 3: "Bow", 4: "1H_Sword",
	5: "1H_Sword", 6: "1H_Crossbow", 7: "1H_Wand",
}
# SHOP_HERO_TABS order: 0 Охотница (class 2), 1 Маг (1), 2 Воин (0).
const TABS_BY_CLASS := {0: 2, 1: 1, 2: 0}


func _ready() -> void:
	var target := Vector2i(1440, 734)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--layout="):
			var parts := arg.trim_prefix("--layout=").split("x")
			if parts.size() == 2:
				target = Vector2i(int(parts[0]), int(parts[1]))
	tag = "desktop" if target.x >= 500 else "mobile"
	get_tree().root.content_scale_size = target
	DisplayServer.window_set_size(target)
	for i in 3:
		await get_tree().process_frame

	NetworkClient.api_base_url = "http://127.0.0.1:9"
	MetaProgression.player_id = 424242
	MetaProgression.player_nickname = "CatalogProbe"
	MetaProgression.nickname_custom = true
	MetaProgression.profile_loaded = true
	MetaProgression.sky_shards = 100000
	MetaProgression.matches_played = 12
	# Owned weapons must survive the shop cut; every skin is owned so the
	# inventory tab check can count them (the purchase gate re-adds 103..107).
	MetaProgression.unlocked_weapons.assign(
		[1, 2, 3, 4, 6, 7, 8, 9, 13, 101, 102, 103, 104, 105, 106, 107])
	MetaProgression.equipped_weapons = {"warrior": 0, "mage": 0, "fairy": 0}
	MetaProgression.equipped_skins = {"warrior": 4, "mage": 7, "fairy": 3}

	await _check_weapon_catalogue()
	_check_owned_weapons()
	await _check_catalogue()
	await _check_purchase_gate()
	await _check_weapon_gate()
	await _check_scenes()
	await _check_scale()

	lobby = (load("res://scenes/Lobby.tscn") as PackedScene).instantiate() as Control
	add_child(lobby)
	for i in 20:
		await get_tree().process_frame
	lobby.call("_open_shard_shop")
	await _frames(6)
	await _check_shop_cards()
	await _check_inventory_tabs()

	print("SHOP_CATALOG_FAILURES=%d" % failures)
	get_tree().quit(1 if failures > 0 else 0)


## feat/remove-short-bow: no weapon is offered, the short bow is gone, and the
## reward bow 13 keeps the retired model/icon.
func _check_weapon_catalogue() -> void:
	print("=== weapon catalogue (retired sale) ===")
	_check(WeaponCatalog.get_item(5).is_empty(), "weapon id 5 is gone from ITEMS")
	_check(not WeaponCatalog.ORDER.has(5), "weapon id 5 is gone from ORDER")
	var bow13 := WeaponCatalog.get_item(13)
	_check(not bow13.is_empty(), "reward bow 13 stays in the catalogue")
	_check(String(bow13.get("model", "")).ends_with("short_bow_model.glb"),
		"id 13 still uses the short_bow model")
	_check(String(bow13.get("icon", "")).ends_with("short_bow.png"),
		"id 13 still uses the short_bow icon")
	for weapon_id in WeaponCatalog.ORDER:
		var item := WeaponCatalog.get_item(int(weapon_id))
		_check(not item.is_empty(), "id %d stays in the catalogue" % int(weapon_id))
		_check(not bool(item.get("shop_enabled", true)),
			"id %d is hidden from the shop" % int(weapon_id))
	for hero_class in [0, 1, 2]:
		var ids: Array = WeaponCatalog.item_ids_for_class(int(hero_class))
		print("class ", hero_class, " weapons=", ids)
		_check(ids.is_empty(), "class %d sells no weapons" % int(hero_class))


## feat/remove-short-bow: purchased weapons keep working and old saves fall back.
func _check_owned_weapons() -> void:
	print("=== owned weapons still equip ===")
	for case in [{ "key": "warrior", "id": 4 }, { "key": "warrior", "id": 7 },
			{ "key": "mage", "id": 6 }, { "key": "fairy", "id": 13 }]:
		var key := String(case["key"])
		var weapon_id := int(case["id"])
		MetaProgression.equipped_weapons = {"warrior": 0, "mage": 0, "fairy": 0}
		MetaProgression.equipped_weapons[key] = weapon_id
		_check(MetaProgression.get_equipped_weapon(key) == weapon_id,
			"owned id %d still equips for %s" % [weapon_id, key])
		_check(MetaProgression._valid_weapon_id(weapon_id) == weapon_id,
			"_valid_weapon_id keeps %d" % weapon_id)

	print("=== old save rollback ===")
	MetaProgression.equipped_weapons = {"warrior": 0, "mage": 0, "fairy": 5}
	_check(MetaProgression.get_equipped_weapon("fairy") == 0,
		"equipped fairy 5 rolls back to the standard weapon")
	_check(MetaProgression._valid_weapon_id(5) == 0, "_valid_weapon_id rejects 5")
	_check(MetaProgression._valid_weapon_id(13) == 13, "_valid_weapon_id keeps 13")
	MetaProgression.equipped_weapons = {"warrior": 7, "mage": 6, "fairy": 13}


## feat/dark-skins: seven skins, class split, price, label, model, weapon slot.
func _check_catalogue() -> void:
	print("=== skin catalogue ===")
	_check(SkinCatalog.ORDER == [1, 2, 3, 4, 5, 6, 7], "catalogue order is 1..7")
	var by_class := {0: [], 1: [], 2: []}
	for id in SkinCatalog.ORDER:
		var item := SkinCatalog.get_item(int(id))
		var want: Dictionary = EXPECTED[int(id)]
		_check(int(item.get("class", -1)) == int(want["class"]), "skin %d class" % int(id))
		_check(int(item.get("price", 0)) == int(want["price"]), "skin %d price" % int(id))
		_check(String(item.get("label", "")) == String(want["label"]), "skin %d label" % int(id))
		_check(not String(item.get("model", "")).is_empty(), "skin %d has a model" % int(id))
		_check(not String(item.get("icon", "")).is_empty(), "skin %d has an icon" % int(id))
		_check(not String(item.get("description", "")).is_empty(), "skin %d has a description" % int(id))
		var slot := String(item.get("weapon_slot", ""))
		_check(slot == String(SLOT_BY_ID[int(id)]), "skin %d weapon slot" % int(id))
		var gear: Array = item.get("default_gear", [])
		_check(gear.has(slot), "skin %d default gear contains its slot" % int(id))
		by_class[int(want["class"])].append(int(id))
	_check(by_class[0] == [1, 4, 5], "warrior tab has skins 1, 4, 5")
	_check(by_class[1] == [7], "mage tab has skin 7")
	_check(by_class[2] == [2, 3, 6], "fairy tab has skins 2, 3, 6")
	_check(SkinCatalog.items_for_class(0).size() == 3, "items_for_class(warrior) = 3")
	_check(SkinCatalog.items_for_class(1).size() == 1, "items_for_class(mage) = 1")
	_check(SkinCatalog.items_for_class(2).size() == 3, "items_for_class(fairy) = 3")


## Skins use the same /buy_weapon endpoint as 100 + skin id. The purchase is
## queued once; a repeat while pending (or after the unlock) never charges.
func _check_purchase_gate() -> void:
	print("=== skin purchase gate ===")
	for id in range(103, 108):
		_check(SkinCatalog.is_unlock_id(id), "unlock id %d is a skin" % id)
	_check(not SkinCatalog.is_unlock_id(108), "unlock id 108 is unknown")
	for skin_id in [3, 4, 5, 6, 7]:
		var item := SkinCatalog.get_item(skin_id)
		var cost := int(item["price"])
		var unlock := SkinCatalog.unlock_id(skin_id)
		MetaProgression.pending_purchase_type = ""
		MetaProgression.pending_purchase_id = 0
		MetaProgression.unlocked_weapons.erase(unlock)
		_check(MetaProgression.buy_skin(skin_id, cost),
			"buy_skin(%d) queues the purchase" % skin_id)
		_check(MetaProgression.pending_purchase_type == "weapon"
			and MetaProgression.pending_purchase_id == unlock,
			"buy_skin(%d) sends unlock id %d" % [skin_id, unlock])
		# A second press while the first is in flight is ignored, so the client
		# cannot send a duplicate charge request.
		_check(not MetaProgression.buy_skin(skin_id, cost),
			"buy_skin(%d) is ignored while pending" % skin_id)
		MetaProgression.pending_purchase_type = ""
		MetaProgression.pending_purchase_id = 0
		MetaProgression.unlocked_weapons.append(unlock)
		# An owned skin is never charged again (the server answers idempotently
		# too: TestSkinPurchaseIsIdempotent in server/main_test.go).
		_check(not MetaProgression.buy_skin(skin_id, cost),
			"owned skin %d cannot be bought twice" % skin_id)


## Weapons are not for sale: the client offers none and refuses a purchase of
## any catalogue id 1..17, matching the server's 400 "Invalid purchase"
## (server/main_test.go::TestWeaponPurchaseValidation).
func _check_weapon_gate() -> void:
	print("=== weapon purchase gate ===")
	for weapon_id in range(1, 18):
		var offered := false
		for hero_class in [0, 1, 2]:
			offered = offered or WeaponCatalog.item_ids_for_class(hero_class).has(weapon_id)
		_check(not offered, "weapon %d is not in any shop list" % weapon_id)
		MetaProgression.pending_purchase_type = ""
		MetaProgression.pending_purchase_id = 0
		MetaProgression.unlocked_weapons.erase(weapon_id)
		_check(not MetaProgression.buy_weapon(weapon_id, 5000),
			"weapon %d purchase is refused (Invalid purchase)" % weapon_id)


func _check_scenes() -> void:
	print("=== skin scenes ===")
	for id in SkinCatalog.ORDER:
		var item := SkinCatalog.get_item(int(id))
		var path := String(item.get("model", ""))
		var packed := load(path) as PackedScene
		_check(packed != null, "skin %d scene loads (%s)" % [int(id), path])
		if packed == null:
			continue
		var model := packed.instantiate()
		var slot := String(SLOT_BY_ID[int(id)])
		if int(id) >= 3:
			# The imported KayKit skins must ship the weapon their slot names.
			# Skins 1/2 are the older rigs: the barbarian rig has no sword mesh
			# (hero.gd attaches a fallback blade), so they are not checked here.
			var mesh := model.find_child(slot, true, false) as MeshInstance3D
			_check(mesh != null, "skin %d ships its %s mesh" % [int(id), slot])
			var skeleton := model.find_child("Skeleton3D", true, false) as Skeleton3D
			_check(skeleton != null and skeleton.get_bone_count() >= 23,
				"skin %d has the 23-bone KayKit skeleton" % int(id))
			var player := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
			_check(player != null and player.get_animation_list().size() >= 76,
				"skin %d shares the 76-clip library" % int(id))
		model.free()


## Requirement 4: the KayKit skins must sit at the base warrior's in-game
## height (fit 0.626) with their feet on the floor, weapon included.
func _check_scale() -> void:
	print("=== skin scale ===")
	var keys := ["warrior", "mage", "fairy"]
	for skin_id in [3, 4, 5, 6, 7]:
		var item := SkinCatalog.get_item(skin_id)
		var hero_class := int(item["class"])
		MetaProgression.equipped_skins[keys[hero_class]] = skin_id
		var hero: Node3D = load("res://tools/dark_skin_hero_unit.gd").new()
		hero.forced_model_path = String(item["model"])
		add_child(hero)
		hero.setup(null, hero_class, 0, false)
		hero.set_physics_process(false)
		hero.set_preview_mode(true)
		await _frames(2)
		_check(absf(float(hero.model_fit_scale) - 0.626) < 0.001,
			"skin %d fit scale is the base warrior's 0.626 (got %.3f)"
			% [skin_id, float(hero.model_fit_scale)])
		var body_bottom := _model_bottom(hero)
		_check(body_bottom < 900.0 and absf(body_bottom) < 0.06,
			"skin %d feet rest on the floor (model bottom %.3f)" % [skin_id, body_bottom])
		hero.queue_free()
		await _frames(1)
	MetaProgression.equipped_skins = {"warrior": 4, "mage": 7, "fairy": 3}


## Lowest world-space vertex-ish bound of the equipped model (the "Model" holder
## under hero.visual), ignoring the blob shadow / team ring that live next to it.
func _model_bottom(hero: Node3D) -> float:
	var holder := hero.visual.get_node_or_null("Model") as Node3D
	if holder == null:
		return 999.0
	var bottom := 999.0
	for node in holder.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh == null or mesh.mesh == null or not mesh.is_visible_in_tree():
			continue
		if _under_bone_attachment(mesh):
			# Held weapon: it can hang below the boots in a pose; the feet are
			# what must sit on the floor.
			continue
		var box := mesh.global_transform * mesh.mesh.get_aabb()
		bottom = minf(bottom, box.position.y)
	return bottom


func _under_bone_attachment(node: Node) -> bool:
	var parent := node.get_parent()
	while parent != null:
		if parent is BoneAttachment3D:
			return true
		parent = parent.get_parent()
	return false


## Seven skin cards, zero weapon cards, every class tab non-empty and visible.
func _check_shop_cards() -> void:
	print("=== shop cards ===")
	var seen_skins := {}
	var price_mismatch := 0
	var card_failures := 0
	for hero_index in 3:
		var hero_class := int([2, 1, 0][hero_index])
		var tab := lobby.find_child("ShopHeroTab" + ["fairy", "mage", "warrior"][hero_index],
			true, false) as Button
		_check(tab != null and tab.visible, "class tab %d stays visible" % hero_class)
		_check(not (lobby.call("_shop_items_for", hero_index) as Array).is_empty(),
			"class tab %d is not empty" % hero_class)
		lobby.call("_select_shop_hero", hero_index)
		lobby.set("shop_page", 0)
		lobby.call("_refresh_shop")
		await _frames(3)
		_check(int(lobby.get("shop_selected_hero")) == hero_index,
			"class tab %d can be selected" % hero_class)
		var expected_cards := SkinCatalog.items_for_class(hero_class).size()
		var pages := int(lobby.call("_shop_page_count"))
		var tab_cards := 0
		for page in pages:
			var row := lobby.get("shop_cards_row") as Control
			var page_has_skin := false
			for child in row.get_children():
				if not (child is PanelContainer):
					continue
				var card := child as Control
				var card_name := String(card.name)
				if card_name.begins_with("ShopCard_weapon"):
					continue
				if not card_name.begins_with("ShopCard_skin"):
					continue
				page_has_skin = true
				tab_cards += 1
				var skin_id := int(card_name.trim_prefix("ShopCard_skin"))
				seen_skins[skin_id] = true
				var expected_label := String(EXPECTED[skin_id]["label"])
				var label_node := card.find_child("ShopSkinLabel", true, false) as Label
				_check(label_node != null and label_node.text == expected_label,
					"skin %d card shows the label '%s'" % [skin_id, expected_label])
				var expected_price := str(int(EXPECTED[skin_id]["price"]))
				var has_price := false
				for label in _labels(card):
					if label.text.strip_edges() == expected_price:
						has_price = true
				if not has_price:
					price_mismatch += 1
					print("PRICE_MISSING skin=", skin_id, " want=", expected_price)
			if page_has_skin:
				await _shot("shop_tab_%d_skins_%s" % [hero_index, tag])
			if pages > 1:
				lobby.call("_change_shop_page", 1)
				await _frames(3)
		var weapon_cards := lobby.find_children("ShopCard_weapon*", "", true, false)
		if not weapon_cards.is_empty():
			card_failures += 1
			print("WEAPON_CARDS tab=", hero_index, " ", weapon_cards)
		_check(weapon_cards.is_empty(), "class tab %d shows no weapon cards" % hero_class)
		_check(tab_cards == expected_cards,
			"class tab %d shows %d/%d skin cards" % [hero_class, tab_cards, expected_cards])
		await _shot("shop_tab_%d_%s" % [hero_index, tag])
	_check(price_mismatch == 0, "every skin card shows its price")
	_check(card_failures == 0, "no weapon card is drawn in the shop")
	_check(seen_skins.size() == 7, "shop shows 7 skin cards (got %d)" % seen_skins.size())
	for id in SkinCatalog.ORDER:
		_check(seen_skins.has(int(id)), "shop lists skin %d" % int(id))
	# "0 weapon cards among skins": a skin entry always carries its 100+id
	# unlock key, a weapon entry never does. No card can be both.
	var overlap := 0
	for hero_index in 3:
		var items: Array = lobby.call("_shop_items_for", hero_index)
		for item in items:
			if String(item["type"]) == "weapon":
				overlap += 1
			elif String(item["type"]) == "skin":
				if not item.has("unlock_id") or int(item["unlock_id"]) != SkinCatalog.unlock_id(int(item["id"])):
					overlap += 1
			elif item.has("unlock_id"):
				overlap += 1
	_check(overlap == 0, "skin and weapon cards never mix their ids")


func _check_inventory_tabs() -> void:
	print("=== inventory tabs ===")
	lobby.call("_close_shard_shop")
	await _frames(4)
	for hero_index in 3:
		var hero_class: int = [2, 1, 0][hero_index]
		lobby.set("selected_class", hero_class)
		lobby.call("_refresh_selection")
		await _frames(6)
		lobby.call("_open_player_menu")
		await _frames(16)
		var cards := lobby.get("skin_inventory_cards") as Dictionary
		var visible := 0
		var expected := 0
		for id in SkinCatalog.ORDER:
			var item := SkinCatalog.get_item(int(id))
			if int(item["class"]) != hero_class:
				continue
			expected += 1
			var card: Control = null
			if cards != null:
				card = cards.get(int(id)) as Control
			if card != null and card.visible:
				visible += 1
		_check(visible == expected and expected > 0,
			"class %d wardrobe shows %d/%d skins" % [hero_class, visible, expected])
		await _shot("inventory_class_%d_%s" % [hero_class, tag])
		lobby.call("_close_player_menu")
		await _frames(4)


func _labels(node: Node) -> Array[Label]:
	var out: Array[Label] = []
	if node is Label:
		out.append(node as Label)
	for child in node.get_children():
		out.append_array(_labels(child))
	return out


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
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var image := get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [OUT_DIR, screen_name]
	var error := image.save_png(ProjectSettings.globalize_path(path))
	if error != OK:
		failures += 1
		print("SHOT_FAIL ", screen_name, " ", error)
	else:
		print("SHOT ", screen_name, " ", image.get_size())


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)
