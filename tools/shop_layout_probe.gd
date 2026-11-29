extends Node3D

## Read-only diagnostics for the shard-shop card layout at a given window size.

const OUT_DIR := "user://ui_shots"
var lobby: Control
var target := Vector2i(1440, 734)
var native_stretch := false


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--layout="):
			var parts := arg.trim_prefix("--layout=").split("x")
			if parts.size() == 2:
				target = Vector2i(int(parts[0]), int(parts[1]))
		elif arg == "--native":
			native_stretch = true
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
	DeviceProfile.mobile_ui = target.x < 500
	if not native_stretch:
		get_tree().root.content_scale_size = target
	DisplayServer.window_set_size(target)
	for i in 3:
		await get_tree().process_frame
	lobby = (load("res://scenes/Lobby.tscn") as PackedScene).instantiate() as Control
	add_child(lobby)
	for i in 20:
		await get_tree().process_frame
	lobby.call("_open_shard_shop")
	for i in 6:
		await get_tree().process_frame
	lobby.call("_select_shop_hero", 2)
	for i in 4:
		await get_tree().process_frame
	lobby.call("_change_shop_page", 1)
	for i in 10:
		await get_tree().process_frame
	_dump()
	await _shot("shop_layout_%dx%d" % [target.x, target.y])
	get_tree().quit()


func _dump() -> void:
	var panel := lobby.get("shop_panel") as Control
	var area := lobby.get("shop_cards_area") as Control
	var row := lobby.get("shop_cards_row") as Control
	print("SIZE ", target, " viewport=", get_viewport().get_visible_rect().size,
		" scale_size=", get_tree().root.content_scale_size, " native=", native_stretch)
	print("PANEL rect=", panel.get_global_rect(), " min=", panel.get_combined_minimum_size())
	print("AREA rect=", area.get_global_rect(), " min=", area.get_combined_minimum_size())
	print("ROW rect=", row.get_global_rect(), " min=", row.get_combined_minimum_size(),
		" clip=", row.clip_contents)
	for id in [14, 16, 17]:
		var card := lobby.find_child("ShopCard_weapon%d" % id, true, false) as Control
		if card == null:
			print("CARD ", id, " MISSING")
			continue
		var content := card.get_child(0) as Control
		print("CARD ", id, " rect=", card.get_global_rect(), " min=", card.get_combined_minimum_size(),
			" clip=", card.clip_contents)
		print("  CONTENT rect=", content.get_global_rect(), " min=", content.get_combined_minimum_size(),
			" clip=", content.clip_contents)
		for child in content.get_children():
			var c := child as Control
			print("  CHILD ", c.name, " type=", c.get_class(),
				" rect=", c.get_global_rect(), " min=", c.get_combined_minimum_size(),
				" flagsV=", c.size_flags_vertical)
	var button := lobby.find_child("ShopBuy_weapon17", true, false) as Control
	if button != null:
		print("BUTTON17 rect=", button.get_global_rect(), " min=", button.get_combined_minimum_size())


func _shot(name: String) -> void:
	for i in 2:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var image := get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [OUT_DIR, name]
	image.save_png(path)
	print("SHOT ", path, " ", image.get_size())
