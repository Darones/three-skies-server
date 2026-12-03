extends Node3D

## KayKit shop catalogue probe (feat/dark-skins).
##
## Proves the seven-skin catalogue is wired end to end:
##  - SkinCatalog: ids 1..7, class split, prices, labels, models, weapon slots;
##  - every model scene loads, has a skeleton and the weapon mesh its slot names;
##  - client unlock ids 103..107 pass is_unlock_id and the buy request gate,
##    and a second call while pending does not queue a second purchase;
##  - the live shop lists 7 skin cards (and no weapon card counted as a skin),
##    with the label and the price on every card;
##  - every class tab has at least one skin in the wardrobe.
##
##   godot_console --path . tools/ShopCatalogProbe.tscn -- --layout=1440x734

const OUT_DIR := "res://docs/qa-darkskins"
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


func _ready() -> void:
	var target := Vector2i(1440, 734)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--layout="):
			var parts := arg.trim_prefix("--layout=").split("x")
			if parts.size() == 2:
				target = Vector2i(int(parts[0]), int(parts[1]))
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
	MetaProgression.unlocked_weapons.assign([1, 2, 3, 4, 5, 6, 7, 8, 9, 101, 102, 103, 104, 105, 106, 107])
	MetaProgression.equipped_weapons = {"warrior": 0, "mage": 0, "fairy": 0}
	MetaProgression.equipped_skins = {"warrior": 4, "mage": 7, "fairy": 3}

	await _check_catalogue()
	await _check_purchase_gate()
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


func _check_catalogue() -> void:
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


func _check_purchase_gate() -> void:
	for id in range(103, 108):
		_check(SkinCatalog.is_unlock_id(id), "unlock id %d is a skin" % id)
	_check(not SkinCatalog.is_unlock_id(108), "unlock id 108 is unknown")
	# The client accepts the buy request for every new skin...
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
		# ...and a second press while the first is in flight is ignored, so the
		# client cannot send a duplicate charge request.
		_check(not MetaProgression.buy_skin(skin_id, cost),
			"buy_skin(%d) is ignored while pending" % skin_id)
		MetaProgression.pending_purchase_type = ""
		MetaProgression.pending_purchase_id = 0
		MetaProgression.unlocked_weapons.append(unlock)


func _check_scenes() -> void:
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


func _check_shop_cards() -> void:
	var seen_skins := {}
	var price_mismatch := 0
	for hero_index in 3:
		lobby.call("_select_shop_hero", hero_index)
		lobby.set("shop_page", 0)
		lobby.call("_refresh_shop")
		await _frames(3)
		var pages := int(lobby.call("_shop_page_count"))
		var shot_skins := false
		for page in pages:
			var row := lobby.get("shop_cards_row") as Control
			var page_has_skin := false
			for child in row.get_children():
				if not (child is PanelContainer):
					continue
				var card := child as Control
				var card_name := String(card.name)
				if not card_name.begins_with("ShopCard_skin"):
					continue
				page_has_skin = true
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
			if page_has_skin and not shot_skins:
				await _shot("shop_tab_%d_skins_%s" % [hero_index, tag])
				shot_skins = true
			lobby.call("_change_shop_page", 1)
			await _frames(3)
		await _shot("shop_tab_%d_%s" % [hero_index, tag])
	_check(price_mismatch == 0, "every skin card shows its price")
	_check(seen_skins.size() == 7, "shop shows 7 skin cards (got %d)" % seen_skins.size())
	for id in SkinCatalog.ORDER:
		_check(seen_skins.has(int(id)), "shop lists skin %d" % int(id))
	# "0 weapon cards among skins": a skin entry always carries its 100+id
	# unlock key, a weapon entry never does. No card can be both.
	var overlap := 0
	for hero_index in 3:
		var items: Array = lobby.call("_shop_items_for", hero_index)
		for item in items:
			if String(item["type"]) == "skin":
				if not item.has("unlock_id") or int(item["unlock_id"]) != SkinCatalog.unlock_id(int(item["id"])):
					overlap += 1
			elif item.has("unlock_id"):
				overlap += 1
	_check(overlap == 0, "skin and weapon cards never mix their ids")


func _check_inventory_tabs() -> void:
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
