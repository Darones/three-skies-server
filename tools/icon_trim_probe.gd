extends Node3D

## Read-only shop shot used to compare weapon-icon framing before/after the
## transparent-padding trim (ui/shop/weapons/*.png).
##
##   godot_console --path . tools/IconTrimProbe.tscn -- --layout=1440x734 --hero=1 --page=0 --out=icon_trim_before
##
## hero: 0 fairy, 1 mage, 2 warrior.  Writes user://ui_shots/<out>.png.

const OUT_DIR := "user://ui_shots"
var lobby: Control
var target := Vector2i(1440, 734)
var hero_index := 1
var page := 0
var out_name := "icon_trim"
var mobile := false


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--layout="):
			var parts := arg.trim_prefix("--layout=").split("x")
			if parts.size() == 2:
				target = Vector2i(int(parts[0]), int(parts[1]))
		elif arg.begins_with("--hero="):
			hero_index = int(arg.trim_prefix("--hero="))
		elif arg.begins_with("--page="):
			page = int(arg.trim_prefix("--page="))
		elif arg.begins_with("--out="):
			out_name = arg.trim_prefix("--out=")
	mobile = target.x < 500
	DeviceProfile.mobile_ui = mobile
	if mobile:
		get_tree().root.content_scale_size = Vector2i(960, 540)
	else:
		get_tree().root.content_scale_size = target
	DisplayServer.window_set_size(target)
	for i in 3:
		await get_tree().process_frame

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
	MetaProgression.equipped_weapons = {"warrior": 4, "mage": 6, "fairy": 5}

	lobby = (load("res://scenes/Lobby.tscn") as PackedScene).instantiate() as Control
	add_child(lobby)
	for i in 20:
		await get_tree().process_frame
	lobby.call("_open_shard_shop")
	for i in 6:
		await get_tree().process_frame
	lobby.call("_select_shop_hero", hero_index)
	for i in 4:
		await get_tree().process_frame
	for i in page:
		lobby.call("_change_shop_page", 1)
		for f in 4:
			await get_tree().process_frame
	for i in 8:
		await get_tree().process_frame

	_dump()
	await _shot(out_name)
	get_tree().quit()


func _dump() -> void:
	var area := lobby.get("shop_cards_area") as Control
	var row := lobby.get("shop_cards_row") as Control
	print("SHOT ", out_name, " layout=", target, " hero=", hero_index, " page=", page,
		" viewport=", get_viewport().get_visible_rect().size)
	if area != null:
		print("AREA rect=", area.get_global_rect())
	if row != null:
		print("ROW rect=", row.get_global_rect())
	for card in lobby.find_children("ShopCard_*", "PanelContainer", true, false):
		var content := card.get_child(0) as Control
		var preview := card.find_child("ShopCardImage", true, false) as Control
		var tex_rect := preview.get_child(0) as TextureRect if preview != null else null
		var tex := tex_rect.texture if tex_rect != null else null
		var art := Vector2.ZERO
		var shown := Vector2.ZERO
		if tex_rect != null and tex != null:
			shown = tex_rect.size
			var scale := minf(shown.x / tex.get_width(), shown.y / tex.get_height())
			art = Vector2(tex.get_width(), tex.get_height()) * scale
		print("CARD ", card.name, " image_area=", preview.size if preview != null else Vector2.ZERO,
			" texture=", (Vector2(tex.get_width(), tex.get_height()) if tex != null else Vector2.ZERO),
			" drawn=", shown, " art_fit=", art)


func _shot(name: String) -> void:
	for i in 2:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var image := get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [OUT_DIR, name]
	image.save_png(path)
	print("SHOT_PATH ", path, " ", image.get_size())
