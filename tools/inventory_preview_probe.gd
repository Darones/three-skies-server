extends Node3D

## Inventory showcase probe (29.11.2026).
##
## Guards the simple "variant C" inventory: the 3D showcase backdrop/framing,
## the one-column wardrobe cards and the fact that equipping a weapon or a skin
## actually re-renders the preview.
##
##   godot_console --path . tools/InventoryPreviewProbe.tscn -- --layout=1440x734
##   godot_console --path . tools/InventoryPreviewProbe.tscn -- --layout=844x390 --mobile

const OUT_DIR := "user://ui_shots"

# The right wardrobe column holds one card per row (the profile column on the
# left got the extra width, so two columns per row no longer fit). A wardrobe
# card is a row: a 3:4-ish art thumb on the left, the name / rarity / action
# stack on the right. The thumb is the main visual, so it has to fill most of
# the row height; when it shrinks to a stamp the text stack has grown out of
# proportion with it (the 844x390 card used to be 124 px tall around a 64 px
# thumb).
const ART_MIN_HEIGHT_SHARE := 0.55
# The rest of the row belongs to the name / rarity / action stack, so the thumb
# must not take over the width either (it sits at 17-20 % of the row).
const ART_MAX_WIDTH_SHARE := 0.35
# Art is drawn in a 3:4 frame on mobile (48x64) and slightly wider on desktop
# (72x86); keep it portrait so the item silhouette is not squashed.
const ART_ASPECT_MIN := 0.70
const ART_ASPECT_MAX := 0.95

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
	_check_columns()
	_check_skills()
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


## The three lobby columns must sit side by side inside PlayerMenuColumns:
## profile (wide), 3D showcase, wardrobe (one card per row).
func _check_columns() -> void:
	var columns := lobby.find_child("PlayerMenuColumns", true, false) as Control
	var profile := lobby.get("player_menu_profile") as Control
	var hero := lobby.get("player_menu_hero") as Control
	var wardrobe := lobby.get("player_menu_wardrobe") as Control
	_check(columns != null and profile != null and hero != null and wardrobe != null,
		"player menu columns exist")
	if columns == null or profile == null or hero == null or wardrobe == null:
		return
	var columns_rect := columns.get_global_rect()
	var profile_rect := profile.get_global_rect()
	var hero_rect := hero.get_global_rect()
	var wardrobe_rect := wardrobe.get_global_rect()
	print("COLUMNS rect=", columns_rect)
	print("COLUMN profile=", profile_rect)
	print("COLUMN hero=", hero_rect)
	print("COLUMN wardrobe=", wardrobe_rect)
	var pairs := [
		[profile_rect, "profile", hero_rect, "hero"],
		[profile_rect, "profile", wardrobe_rect, "wardrobe"],
		[hero_rect, "hero", wardrobe_rect, "wardrobe"],
	]
	for pair in pairs:
		var a: Rect2 = pair[0]
		var b: Rect2 = pair[2]
		# Shrink 1 px so a shared edge is not counted as an overlap.
		_check(not a.grow(-1.0).intersects(b.grow(-1.0)),
			"%s and %s columns do not overlap" % [pair[1], pair[3]])
	for pair in pairs:
		var a: Rect2 = pair[0]
		_check(columns_rect.grow(1.0).encloses(a),
			"%s column stays inside PlayerMenuColumns" % pair[1])
	_check(profile_rect.size.x > hero_rect.size.x,
		"profile column is wider than the showcase (%.1f vs %.1f)"
		% [profile_rect.size.x, hero_rect.size.x])
	_check(profile_rect.size.x > wardrobe_rect.size.x,
		"profile column is wider than the wardrobe (%.1f vs %.1f)"
		% [profile_rect.size.x, wardrobe_rect.size.x])


## Skill rows carry the damage line («Название · N с · урон X») and never spill
## past the profile column: a clipped title hides exactly what the row is for.
func _check_skills() -> void:
	var box := lobby.find_child("SkillInfoBox", true, false) as VBoxContainer
	var profile := lobby.get("player_menu_profile") as Control
	_check(box != null and profile != null, "skill list exists")
	if box == null or profile == null:
		return
	var profile_rect := profile.get_global_rect()
	var rows := 0
	var with_damage := 0
	for row in box.get_children():
		rows += 1
		for node in row.find_children("*", "Label", true, false):
			var label := node as Label
			print("SKILL ", label.text, " size=", label.size,
				" min=", label.get_combined_minimum_size(),
				" autowrap=", label.autowrap_mode, " tooltip=", label.tooltip_text.replace("\n", " | "))
			var fits := label.autowrap_mode != TextServer.AUTOWRAP_OFF \
				or label.get_combined_minimum_size().x <= label.size.x + 1.0
			_check(fits, "skill line fits its column (%s)" % label.text)
			_check(label.get_global_rect().end.x <= profile_rect.end.x + 1.0,
				"skill line stays inside the profile column (%s)" % label.text)
			_check(label.text.count("·") >= 2,
				"skill line names the effect (%s)" % label.text)
			if label.text.contains("урон"):
				with_damage += 1
	_check(rows >= 3, "skill list has three rows (got %d)" % rows)
	_check(with_damage >= 1, "a skill line shows its damage (got %d)" % with_damage)


func _check_cards() -> void:
	var wardrobe := lobby.get("player_menu_wardrobe") as Control
	var skins_grid := wardrobe.find_child("Grid_СКИНЫ", true, false) as GridContainer
	var weapons_grid := wardrobe.find_child("Grid_ОРУЖИЕ", true, false) as GridContainer
	_check(skins_grid != null and skins_grid.columns == 1,
		"skins grid has one column (got %d)" % [0 if skins_grid == null else skins_grid.columns])
	_check(weapons_grid != null and weapons_grid.columns == 1,
		"weapons grid has one column (got %d)" % [0 if weapons_grid == null else weapons_grid.columns])
	var cards := 0
	for card in _visible_cards():
		cards += 1
		var card_rect := card.get_global_rect()
		var grid := card.get_parent() as GridContainer
		var grid_width := 0.0 if grid == null else grid.get_global_rect().size.x
		print("CARD ", card.name, " rect=", card_rect, " grid_width=", grid_width)
		# Cards live in a scroll: vertical clipping at the scroll edge is normal,
		# horizontal overflow is not.
		var panel_rect := wardrobe.get_global_rect()
		_check(card_rect.position.x >= panel_rect.position.x - 1.0
			and card_rect.end.x <= panel_rect.end.x + 1.0,
			"card %s stays inside the wardrobe width" % card.name)
		# One column: the single card takes the whole grid width (a scrollbar
		# may sit to its right, the grid is already narrowed by it).
		_check(grid_width <= 0.0 or absf(card_rect.size.x - grid_width) <= 2.0,
			"card %s fills the one-column grid width (%.1f of %.1f)"
			% [card.name, card_rect.size.x, grid_width])
		var art := card.get_meta("inventory_art", null) as Control
		if art != null:
			var art_rect := art.get_global_rect()
			var height_share := art_rect.size.y / maxf(1.0, card_rect.size.y)
			var width_share := art_rect.size.x / maxf(1.0, card_rect.size.x)
			var aspect := art_rect.size.x / maxf(1.0, art_rect.size.y)
			print("ART ", card.name, " rect=", art_rect, " height_share=%.3f width_share=%.3f aspect=%.3f"
				% [height_share, width_share, aspect])
			_check(height_share >= ART_MIN_HEIGHT_SHARE,
				"card %s art fills at least %d%% of the card height (got %d%%)"
				% [card.name, int(ART_MIN_HEIGHT_SHARE * 100.0), int(round(height_share * 100.0))])
			_check(width_share <= ART_MAX_WIDTH_SHARE,
				"card %s keeps the row width for the text stack (art %d%%)"
				% [card.name, int(round(width_share * 100.0))])
			_check(card_rect.encloses(art_rect),
				"card %s art stays inside the card" % card.name)
			_check(aspect >= ART_ASPECT_MIN and aspect <= ART_ASPECT_MAX,
				"card %s art keeps a portrait thumb (aspect %.2f)" % [card.name, aspect])
		var button := card.get_meta("inventory_action", null) as Control
		var ribbon := card.get_meta("inventory_ribbon", null) as Control
		print("ACTIONS ", card.name, " button=", button != null and button.visible,
			" ribbon=", ribbon != null and ribbon.visible)
		var actions := int(button != null and button.visible) + int(ribbon != null and ribbon.visible)
		_check(actions == 1, "card %s has exactly one action (ribbon or button)" % card.name)
		var action := button if button != null and button.visible else ribbon
		if action != null:
			_check(card_rect.grow(1.0).encloses(action.get_global_rect()),
				"card %s action stays inside the card" % card.name)
		var name_label := card.find_child("Name", true, false) as Label
		if name_label != null and not name_label.text.strip_edges().is_empty():
			_check(name_label.text.ends_with("…") == false,
				"card %s name is not ellipsized" % card.name)
		for text_name in ["Name", "Meta"]:
			var text_label := card.find_child(text_name, true, false) as Label
			if text_label == null:
				continue
			# clip_text zeroes the label's own minimum, so measure the glyph run.
			var text_font := text_label.get_theme_font("font")
			var text_size := text_label.get_theme_font_size("font_size")
			var text_width := text_font.get_string_size(text_label.text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, text_size).x
			print("CARD_TEXT ", card.name, " ", text_name, " text=", text_label.text,
				" width=", text_width, " box=", text_label.size.x,
				" font=", text_size)
			# The rarity line must stay whole; a long item name is allowed to
			# ellipsize (that is what the 18 px mobile floor buys at this width).
			if text_name == "Meta":
				_check(text_width <= text_label.size.x + 1.0,
					"card %s %s fits its row without clipping (%.1f of %.1f)"
					% [card.name, text_name, text_width, text_label.size.x])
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
