extends Node3D

## One-off proof for TASK 17 (lobby «Магазин» plate) and TASK 3 (shop revert).
##
## Usage:
##   godot_console --path . tools/ShopPlateProbe.tscn -- --layout=1168x540
##   godot_console --path . tools/ShopPlateProbe.tscn -- --layout=844x390 --mobile
##
## Prints the plate rect, the hero/settings rects, every intersection and the
## padding around both text lines, then a real mouse click on the plate, then
## the shop panel geometry. Saves two frames to user://ui_shots.

const OUT_DIR := "user://ui_shots"
var lobby: Control
var target := Vector2i(1168, 540)
var force_mobile := false
var size_explicit := false


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--layout="):
			var parts := arg.trim_prefix("--layout=").split("x")
			if parts.size() == 2:
				target = Vector2i(int(parts[0]), int(parts[1]))
				size_explicit = true
		elif arg == "--mobile":
			force_mobile = true
	if not size_explicit and force_mobile:
		target = Vector2i(960, 540)
	NetworkClient.api_base_url = "http://127.0.0.1:9"
	MetaProgression.player_id = 424242
	MetaProgression.player_nickname = "Александр77"
	MetaProgression.nickname_custom = true
	MetaProgression.profile_loaded = true
	MetaProgression.sky_shards = 5000
	MetaProgression.matches_played = 128
	MetaProgression.novice = false
	MetaProgression.char_levels = {"warrior": 7, "mage": 5, "fairy": 4}
	MetaProgression.unlocked_weapons.assign([1, 2, 3, 4, 5, 6, 7, 8, 9, 101, 102])
	DeviceProfile.mobile_ui = force_mobile
	get_tree().root.content_scale_size = target
	DisplayServer.window_set_size(target)
	for i in 3:
		await get_tree().process_frame
	lobby = (load("res://scenes/Lobby.tscn") as PackedScene).instantiate() as Control
	add_child(lobby)
	for i in 24:
		await get_tree().process_frame
	var tag := "%dx%d" % [target.x, target.y]
	print("SIZE ", target, " mobile=", DeviceProfile.mobile_ui,
		" viewport=", get_viewport().get_visible_rect().size)
	_dump_plate()
	await _shot("lobby17_%s" % tag)
	await _click_plate()
	await _shot("shop3_reverted_%s" % tag)
	_dump_shop()
	get_tree().quit()


func _dump_plate() -> void:
	var vp := get_viewport().get_visible_rect().size
	var plate := lobby.get("shard_shop_button") as Control
	var plate_rect := plate.get_global_rect()
	print("PLATE name=", plate.name, " rect=", plate_rect,
		" min=", plate.get_combined_minimum_size(), " inside_viewport=",
		plate_rect.position.x >= 0.0 and plate_rect.end.x <= vp.x
		and plate_rect.position.y >= 0.0 and plate_rect.end.y <= vp.y)
	var others := {
		"hero_1": lobby.get("cards")[0] as Control,
		"hero_2": lobby.get("cards")[1] as Control,
		"hero_3": lobby.get("cards")[2] as Control,
		"settings": lobby.get("settings_button") as Control,
		"profile": lobby.get("profile_button") as Control,
		"logo": lobby.get("lobby_logo") as Control,
	}
	var clashes := []
	for key in others.keys():
		var other := others[key] as Control
		if other == null:
			print("OTHER ", key, " missing")
			continue
		var r := other.get_global_rect()
		var hit := plate_rect.intersects(r)
		if hit:
			clashes.append(key)
		print("OTHER ", key, " rect=", r, " intersects_plate=", hit,
			" gap_x=%.1f" % maxf(r.position.x - plate_rect.end.x, plate_rect.position.x - r.end.x),
			" gap_y=%.1f" % maxf(r.position.y - plate_rect.end.y, plate_rect.position.y - r.end.y))
	print("PLATE_CLASHES ", clashes, " count=", clashes.size())
	var content := plate.get_child(0) as Control
	print("PLATE content rect=", content.get_global_rect(), " sep=",
		content.get_theme_constant("separation"), " align=", content.alignment)
	var row := content.get_child(0) as Control
	var row_rect := row.get_global_rect()
	print("PLATE row(balance) rect=", row_rect,
		" pad_top=%.1f" % (row_rect.position.y - plate_rect.position.y),
		" pad_bottom=%.1f" % (plate_rect.end.y - row_rect.end.y))
	for child in row.get_children():
		var c := child as Control
		print("PLATE row child ", c.get_class(), " rect=", c.get_global_rect())
	var title := content.get_child(1) as Label
	var title_rect := title.get_global_rect()
	print("PLATE line2 text=", title.text, " fs=", title.get_theme_font_size("font_size"),
		" line_h=", title.get_line_height(), " rect=", title_rect,
		" pad_top=%.1f" % (title_rect.position.y - plate_rect.position.y),
		" pad_bottom=%.1f" % (plate_rect.end.y - title_rect.end.y))
	var pad_ok := (
		row_rect.position.y - plate_rect.position.y >= 2.0
		and title_rect.end.y <= plate_rect.end.y - 2.0
	)
	var sym := (
		(row_rect.position.y - plate_rect.position.y)
		- (plate_rect.end.y - title_rect.end.y)
	)
	print("PLATE_TEXT_INSIDE pad_ok=", pad_ok, " top_pad=%.1f" % (row_rect.position.y - plate_rect.position.y),
		" bottom_pad=%.1f" % (plate_rect.end.y - title_rect.end.y),
		" asym=%.1f" % sym,
		" balance_box_h=%.1f" % row_rect.size.y,
		" total_text_h=%.1f" % (title_rect.end.y - row_rect.position.y))


func _click_plate() -> void:
	var plate := lobby.get("shard_shop_button") as Control
	var center := plate.get_global_rect().get_center()
	var overlay := lobby.get("shard_shop_overlay") as Control
	print("CLICK at ", center, " overlay_visible_before=", overlay.visible)
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = center
		ev.global_position = center
		get_viewport().push_input(ev)
		for i in 4:
			await get_tree().process_frame
	print("CLICK overlay_visible_after=", overlay.visible)


func _dump_shop() -> void:
	var panel := lobby.get("shop_panel") as Control
	var row := lobby.get("shop_cards_row") as Control
	var panel_rect := panel.get_global_rect()
	print("SHOP panel rect=", panel_rect, " min=", panel.get_combined_minimum_size(),
		" clip=", panel.clip_contents)
	print("SHOP row rect=", row.get_global_rect(), " min=", row.get_combined_minimum_size())
	var names := []
	for child in row.get_children():
		var c := child as Control
		if c != null and c.name.begins_with("ShopCard_"):
			names.append("%s@%s" % [c.name, c.get_global_rect()])
	print("SHOP cards ", names)
	for label_name in ["shop_page_label", "shop_hint_label"]:
		var lb := lobby.get(label_name) as Label
		if lb != null:
			print("SHOP footer ", label_name, " rect=", lb.get_global_rect(),
				" inside_panel=", panel_rect.encloses(lb.get_global_rect()))


func _shot(shot_name: String) -> void:
	for i in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var image := get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [OUT_DIR, shot_name]
	image.save_png(path)
	print("SHOT ", path, " ", image.get_size())
