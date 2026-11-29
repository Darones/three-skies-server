extends Node3D

## Inventory showcase probe (29.11.2026).
##
## Guards the simple "variant C" inventory: the 3D showcase backdrop/framing,
## the 2-column wardrobe cards and the fact that equipping a weapon or a skin
## actually re-renders the preview.
##
##   godot_console --path . tools/InventoryPreviewProbe.tscn -- --layout=1440x734
##   godot_console --path . tools/InventoryPreviewProbe.tscn -- --layout=844x390 --mobile

const OUT_DIR := "user://ui_shots"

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

	NetworkClient.api_base_url = "http://127.0.0.1:9"
	MetaProgression.player_id = 424242
	MetaProgression.player_nickname = "Александр77"
	MetaProgression.nickname_custom = true
	MetaProgression.profile_loaded = true
	MetaProgression.sky_shards = 5000
	MetaProgression.matches_played = 128
	MetaProgression.char_levels = {"warrior": 7, "mage": 5, "fairy": 4}
	MetaProgression.unlocked_weapons.assign([1, 2, 3, 4, 5, 6, 7, 8, 9, 101, 102])
	MetaProgression.equipped_weapons = {"warrior": 4, "mage": 3, "fairy": 2}
	MetaProgression.equipped_skins = {"warrior": 1, "mage": 0, "fairy": 0}

	lobby = (load("res://scenes/Lobby.tscn") as PackedScene).instantiate() as Control
	add_child(lobby)
	for i in 20:
		await get_tree().process_frame
	MetaProgression.profile_loaded = true
	lobby.set("selected_class", 0)
	lobby.call("_refresh_selection")
	for i in 6:
		await get_tree().process_frame
	lobby.call("_open_player_menu")
	for i in 20:
		await get_tree().process_frame

	_check_showcase()
	await _check_cards()
	await _shot("qa_inventory_preview_%s" % tag)

	# Legendary axe (id 4) is equipped at this point: swap it for the longsword.
	var before_weapon := await _preview_hash()
	var before_signature := String(lobby.get("preview_weapon_signature"))
	lobby.call("_on_inventory_weapon_pressed", 7)
	await _frames(18)
	var after_weapon := await _preview_hash()
	_check(after_weapon != before_weapon, "equipping a weapon re-renders the 3D preview")
	_check(String(lobby.get("preview_weapon_signature")) != before_signature,
		"preview weapon signature changes")
	_check(_preview_weapon_model().contains("longsword"),
		"preview holds the newly equipped longsword (got '%s')" % _preview_weapon_model())
	await _shot("qa_inventory_preview_weapon_%s" % tag)

	# Skin swap: the barbarian skin is on, switch to the standard look.
	var before_skin := await _preview_hash()
	lobby.call("_on_default_skin_pressed")
	await _frames(24)
	var after_skin := await _preview_hash()
	_check(after_skin != before_skin, "unequipping the skin re-renders the 3D preview")
	_check(not _preview_name_text().contains("Варвар"),
		"caption follows the standard look (got '%s')" % _preview_name_text())
	await _shot("qa_inventory_preview_default_skin_%s" % tag)
	lobby.call("_on_inventory_skin_pressed", 1)
	await _frames(24)

	_check(lobby.get("preview_viewport").render_target_update_mode == SubViewport.UPDATE_ONCE,
		"preview viewport goes back to UPDATE_ONCE (zero 3D frames at rest)")

	lobby.call("_close_player_menu")
	await _frames(6)
	lobby.call("_open_shard_shop")
	lobby.call("_select_shop_hero", 2)
	lobby.call("_change_shop_page", 1)
	await _frames(10)
	_check_shop_cards()
	await _shot("qa_shop_preview_%s" % tag)
	# Warrior page 3 carries the legendary skin card: 3:4 art, no crop.
	lobby.call("_change_shop_page", 1)
	await _frames(8)
	await _shot("qa_shop_skin_card_%s" % tag)

	print("INVENTORY_PREVIEW_FAILURES=%d" % failures)
	print("INVENTORY_PREVIEW_DIR=", ProjectSettings.globalize_path(OUT_DIR))
	get_tree().quit(1 if failures > 0 else 0)


func _check_showcase() -> void:
	var panel := lobby.get("player_menu_hero") as Control
	var stage := lobby.get("preview_stage") as Control
	var viewport := lobby.get("preview_viewport") as SubViewport
	_check(panel != null and stage != null and viewport != null, "showcase nodes exist")
	if panel == null or stage == null or viewport == null:
		return
	print("SHOWCASE panel=", panel.get_global_rect(), " stage=", stage.get_global_rect(),
		" viewport=", viewport.size)
	_check(stage.get_global_rect().size.y >= 0.5 * panel.get_global_rect().size.y,
		"3D stage takes at least half of the hero panel")
	_check(panel.get_global_rect().encloses(stage.get_global_rect()),
		"3D stage stays inside the hero panel")
	_check(viewport.size.x > 100 and viewport.size.y > 100, "preview viewport has a real size")
	var backdrop := stage.find_child("PreviewBackdrop", true, false) as TextureRect
	var vignette := stage.find_child("PreviewVignette", true, false) as TextureRect
	_check(backdrop != null and backdrop.texture != null, "gradient backdrop is drawn")
	_check(vignette != null and vignette.texture != null, "vignette layer is drawn")
	_check(stage.get_node_or_null("SelectedHeroPreview") is SubViewportContainer,
		"3D window is a SubViewportContainer")
	var round_material := lobby.get("preview_round_material") as ShaderMaterial
	_check(round_material != null and round_material.shader != null,
		"rounded-corner material is applied to the 3D window")
	_check(_preview_name_text() != "" and _preview_rarity_text() != "",
		"showcase caption has a name and a rarity line")


func _check_cards() -> void:
	var wardrobe := lobby.get("player_menu_wardrobe") as Control
	var skins_grid := wardrobe.find_child("Grid_СКИНЫ", true, false) as GridContainer
	var weapons_grid := wardrobe.find_child("Grid_ОРУЖИЕ", true, false) as GridContainer
	_check(skins_grid != null and skins_grid.columns == 2, "skins grid has two columns")
	_check(weapons_grid != null and weapons_grid.columns == 2, "weapons grid has two columns")
	var cards := 0
	for card in _visible_cards():
		cards += 1
		var card_rect := card.get_global_rect()
		print("CARD ", card.name, " rect=", card_rect)
		# Cards live in a scroll: vertical clipping at the scroll edge is normal,
		# horizontal overflow is not.
		var panel_rect := wardrobe.get_global_rect()
		_check(card_rect.position.x >= panel_rect.position.x - 1.0
			and card_rect.end.x <= panel_rect.end.x + 1.0,
			"card %s stays inside the wardrobe width" % card.name)
		var art := card.get_meta("inventory_art", null) as Control
		if art != null:
			_check(art.get_global_rect().size.y >= 0.6 * card_rect.size.y,
				"card %s art takes most of the card height" % card.name)
		var button := card.get_meta("inventory_action", null) as Control
		var ribbon := card.get_meta("inventory_ribbon", null) as Control
		print("ACTIONS ", card.name, " button=", button != null and button.visible,
			" ribbon=", ribbon != null and ribbon.visible)
		var actions := int(button != null and button.visible) + int(ribbon != null and ribbon.visible)
		_check(actions == 1, "card %s has exactly one action (ribbon or button)" % card.name)
		var name_label := card.find_child("Name", true, false) as Label
		if name_label != null and not name_label.text.strip_edges().is_empty():
			_check(name_label.text.ends_with("…") == false,
				"card %s name is not ellipsized" % card.name)
	_check(cards >= 4, "the wardrobe shows at least four cards (got %d)" % cards)
	var equipped_cards := 0
	for card in _visible_cards():
		var ribbon := card.get_meta("inventory_ribbon", null) as Control
		if ribbon != null and ribbon.visible:
			equipped_cards += 1
	_check(equipped_cards == 2, "one skin and one weapon carry the gold ribbon (got %d)" % equipped_cards)
	# Hover: the first visible card lifts by 2 % and swaps to the bright frame.
	var hover_card: PanelContainer = null
	for card in _visible_cards():
		if card.get_meta("inventory_ribbon", null) == null:
			continue
		hover_card = card
		break
	if hover_card != null:
		hover_card.mouse_entered.emit()
		for i in 10:
			await get_tree().process_frame
		_check(hover_card.scale.x > 1.01, "hover lifts the card (scale %.3f)" % hover_card.scale.x)
		var hover_style := hover_card.get_theme_stylebox("panel") as StyleBoxFlat
		_check(hover_style != null and hover_style.border_color.a > 0.5,
			"hover swaps to the brighter frame")
		hover_card.mouse_exited.emit()
		for i in 10:
			await get_tree().process_frame
		_check(hover_card.scale.x < 1.01, "mouse exit drops the card back")


func _check_shop_cards() -> void:
	var row := lobby.get("shop_cards_row") as Control
	var panel := lobby.get("shop_panel") as Control
	_check(row != null and panel != null, "shop row exists")
	if row == null or panel == null:
		return
	var cards := 0
	for child in row.get_children():
		if child is PanelContainer:
			cards += 1
			var card := child as Control
			_check(panel.get_global_rect().encloses(card.get_global_rect()),
				"shop card %s stays inside the panel" % card.name)
			var image := card.find_child("ShopCardImage", true, false) as Control
			_check(image != null and image.get_global_rect().size.x >= 0.8 * card.get_global_rect().size.x,
				"shop card %s art uses the card width" % card.name)
	_check(cards == 3, "shop row has three cards (got %d)" % cards)


func _visible_cards() -> Array[Control]:
	var result: Array[Control] = []
	var wardrobe := lobby.get("player_menu_wardrobe") as Control
	if wardrobe == null:
		return result
	for node in wardrobe.find_children("*", "PanelContainer", true, false):
		var card := node as PanelContainer
		if card.visible and card.has_meta("inventory_art"):
			result.append(card)
	return result


func _preview_weapon_model() -> String:
	var hero := lobby.get("preview_hero") as Node
	if hero == null:
		return ""
	var weapon = hero.get("weapon_instance")
	if weapon == null or not is_instance_valid(weapon):
		return ""
	return String((weapon as Node).scene_file_path)


func _preview_name_text() -> String:
	var label := lobby.get("preview_name_label") as Label
	return "" if label == null else label.text


func _preview_rarity_text() -> String:
	var label := lobby.get("preview_rarity_label") as Label
	return "" if label == null else label.text


func _preview_hash() -> int:
	await RenderingServer.frame_post_draw
	var viewport := lobby.get("preview_viewport") as SubViewport
	if viewport == null:
		return 0
	var image := viewport.get_texture().get_image()
	image.convert(Image.FORMAT_RGBA8)
	return hash(image.get_data())


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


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
