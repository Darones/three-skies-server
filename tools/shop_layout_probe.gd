extends Node3D

## Read-only diagnostics for the shard-shop card layout at a given window size.
##
## Usage:
##   godot_console --path . tools/ShopLayoutProbe.tscn -- --layout=1168x540 --mobile --hero=2 --page=1|2|3
##   godot_console --path . tools/ShopLayoutProbe.tscn -- --layout=1440x734
##   godot_console --path . tools/ShopLayoutProbe.tscn -- --layout=844x390 --mobile
##
## --mobile      force DeviceProfile.mobile_ui = true (content scale 960x540 when
##               no --layout is given, otherwise the --layout size)
## --page=N      last page to land on (1-based, like the UI label); pages 1..N
##               are all measured and shot
## --hero=N      hero tab index (0..2)
## --native      keep the project's own stretch config instead of forcing one

const OUT_DIR := "user://ui_shots"
var lobby: Control
var target := Vector2i(1440, 734)
var native_stretch := false
var force_mobile := false
var last_page := 0
var hero_index := 2
var size_explicit := false


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--layout="):
			var parts := arg.trim_prefix("--layout=").split("x")
			if parts.size() == 2:
				target = Vector2i(int(parts[0]), int(parts[1]))
				size_explicit = true
		elif arg.begins_with("--page="):
			last_page = maxi(0, int(arg.trim_prefix("--page=")) - 1)
		elif arg.begins_with("--hero="):
			hero_index = clampi(int(arg.trim_prefix("--hero=")), 0, 2)
		elif arg == "--native":
			native_stretch = true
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
	MetaProgression.unlocked_weapons.assign([1, 2, 3, 4, 6, 7, 8, 9, 101, 102])
	DeviceProfile.mobile_ui = force_mobile or target.x < 500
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
	lobby.call("_select_shop_hero", hero_index)
	for i in 6:
		await get_tree().process_frame
	lobby.call("_change_shop_page", -99) # normalise to page 0
	for i in 4:
		await get_tree().process_frame
	var pages := int(lobby.call("_shop_page_count"))
	last_page = clampi(last_page, 0, pages - 1)
	var tag := "mob" if DeviceProfile.mobile_ui else "desk"
	print("SIZE ", target, " mobile=", DeviceProfile.mobile_ui,
		" viewport=", get_viewport().get_visible_rect().size,
		" scale_size=", get_tree().root.content_scale_size, " native=", native_stretch,
		" hero=", hero_index, " pages=", pages)
	var row_mins := []
	for p in range(last_page + 1):
		if p > 0:
			lobby.call("_change_shop_page", 1)
			for i in 10:
				await get_tree().process_frame
		var stats := _dump(p)
		row_mins.append(stats)
		await _shot("shop_layout_%dx%d_%s_p%d" % [target.x, target.y, tag, p + 1])
	print("ROW_MIN_Y across pages: ", row_mins, " spread=",
		(float(row_mins.max()) - float(row_mins.min())) if row_mins.size() > 1 else 0.0)
	get_tree().quit()


func _dump(page_index: int) -> float:
	var vp := get_viewport().get_visible_rect().size
	var panel := lobby.get("shop_panel") as Control
	var area := lobby.get("shop_cards_area") as Control
	var row := lobby.get("shop_cards_row") as Control
	var panel_rect := panel.get_global_rect()
	var row_rect := row.get_global_rect()
	var ok_panel := panel_rect.end.y <= vp.y - 2.0 and panel_rect.end.x <= vp.x - 2.0
	print("--- PAGE ", page_index + 1)
	print("PANEL rect=", panel_rect, " min=", panel.get_combined_minimum_size(),
		" clip=", panel.clip_contents, " inside=", ok_panel,
		" over_y=", "%.1f" % maxf(0.0, panel_rect.end.y - (vp.y - 2.0)),
		" over_x=", "%.1f" % maxf(0.0, panel_rect.end.x - (vp.x - 2.0)))
	print("AREA rect=", area.get_global_rect(), " min=", area.get_combined_minimum_size())
	print("ROW rect=", row_rect, " min=", row.get_combined_minimum_size(),
		" clip=", row.clip_contents, " align=", row.alignment)
	print("ROW inside panel: ", row_rect.end.y <= panel_rect.end.y)
	var cards := 0
	for child in row.get_children():
		var card := child as Control
		if card == null or not card.name.begins_with("ShopCard_"):
			continue
		cards += 1
		var content := card.get_child(0) as Control
		# The card frame is a MarginContainer around a VBox now (padding for the
		# 3:4 art), so unwrap it before reading the content rows.
		if content is MarginContainer and content.get_child_count() > 0:
			content = content.get_child(0) as Control
		print("CARD ", card.name, " rect=", card.get_global_rect(), " min=", card.get_combined_minimum_size(),
			" minY=", card.get_global_rect().position.y)
		print("  CONTENT rect=", content.get_global_rect(), " align=", content.alignment,
			" sep=", content.get_theme_constant("separation"))
		for sub in content.get_children():
			var c := sub as Control
			if c is Label:
				_report_label(c as Label, "  LBL ")
			elif c is Button:
				var b := c as Button
				print("  BTN ", b.text, " fs=", b.get_theme_font_size("font_size"),
					" rect=", b.get_global_rect(),
					" min=", b.get_combined_minimum_size())
			elif c is Control and c.name == "ShopCardImage":
				var stack := c
				print("  IMG rect=", stack.get_global_rect(),
					" min=", stack.get_combined_minimum_size(),
					" flagsV=", stack.size_flags_vertical)
			else:
				print("  CHILD ", c.name, " type=", c.get_class(),
					" rect=", c.get_global_rect(), " min=", c.get_combined_minimum_size())
				for sub2 in c.get_children():
					if sub2 is Label:
						_report_label(sub2 as Label, "    LBL ")
					elif sub2 is Control:
						var icon := sub2 as Control
						print("    ICON ", icon.get_class(), " rect=", icon.get_global_rect(),
							" min=", icon.get_combined_minimum_size())
	print("CARDS on page: ", cards)
	for label_name in ["shop_page_label", "shop_hint_label"]:
		var lb := lobby.get(label_name) as Label
		if lb == null:
			continue
		var r := lb.get_global_rect()
		print("FOOTER ", label_name, " text=", lb.text, " fs=", lb.get_theme_font_size("font_size"),
			" rect=", r, " inside_panel=", panel_rect.encloses(r))
	return row_rect.position.y


func _report_label(lb: Label, prefix: String) -> void:
	var fs := lb.get_theme_font_size("font_size")
	var f := lb.get_theme_font("font")
	var text_w := f.get_string_size(lb.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	print(prefix, lb.text.left(24), " fs=", fs, " line_h=", lb.get_line_height(),
		" rect=", lb.get_global_rect(), " text_w=", "%.1f" % text_w,
		" fits_text=", text_w <= lb.size.x + 0.5,
		" overrun=", lb.text_overrun_behavior)


func _shot(shot_name: String) -> void:
	if DisplayServer.get_name() == "headless":
		print("SHOT skipped (headless): ", shot_name)
		return
	for i in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var image := get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [OUT_DIR, shot_name]
	image.save_png(path)
	print("SHOT ", path, " ", image.get_size())
