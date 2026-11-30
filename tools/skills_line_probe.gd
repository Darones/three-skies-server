extends Node3D

## Inventory skill list probe: «name · cd · damage» on every row.
##
## The lobby renders HeroUnit.skill_line() in _refresh_skill_info(); this probe
## opens the real inventory, checks that every row shows exactly that line and
## measures the text against the real profile column, so a longer effect string
## or a layout change shows up as a number instead of a silently clipped label.
## It never edits lobby.gd.
##
##   godot_console --path . tools/SkillsLineProbe.tscn -- --layout=844x390 --mobile
##   godot_console --path . tools/SkillsLineProbe.tscn -- --layout=1440x734
##
## Screenshots: user://ui_shots/skill_lines_<class>_<tag>.png plus a 2x crop of
## the skills block: skill_lines_crop_<class>_<tag>.png.
## Exit code 1 when a row text differs from skill_line(), a line is wider than
## its column, a line has a newline or an ability has no effect text.

const SHOT_DIR := "user://ui_shots"
const CLASS_NAMES := ["warrior", "mage", "fairy"]
# A clipped label leaves no ellipsis behind (clip_text), so a couple of pixels
# of slack keeps the check honest without failing on sub-pixel rounding.
const WIDTH_TOLERANCE := 2.0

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

	_seed_returning_player()
	lobby = (load("res://scenes/Lobby.tscn") as PackedScene).instantiate() as Control
	add_child(lobby)
	for i in 20:
		await get_tree().process_frame
	MetaProgression.profile_loaded = true
	lobby.call("_refresh_shop")
	lobby.call("_refresh_player_menu")
	lobby.call("_open_player_menu")
	for i in 8:
		await get_tree().process_frame

	for class_index in [0, 1, 2]:
		await _capture_class(class_index)

	print("SKILL_LINES_FAILURES=%d" % failures)
	print("SKILL_LINES_DIR=", ProjectSettings.globalize_path(SHOT_DIR))
	get_tree().quit(1 if failures > 0 else 0)


func _seed_returning_player() -> void:
	NetworkClient.api_base_url = "http://127.0.0.1:9"
	MetaProgression.player_id = 424242
	MetaProgression.player_nickname = "Александр77"
	MetaProgression.nickname_custom = true
	MetaProgression.profile_loaded = true
	MetaProgression.sky_shards = 195321
	MetaProgression.account_level = 7
	MetaProgression.matches_played = 128
	MetaProgression.char_levels = {"warrior": 7, "mage": 5, "fairy": 4}
	MetaProgression.char_xps = {"warrior": 650, "mage": 210, "fairy": 0}
	MetaProgression.unlocked_weapons.assign([1, 2, 3, 4, 5, 6, 7, 8, 9, 101, 102])
	MetaProgression.equipped_weapons = {"warrior": 4, "mage": 3, "fairy": 2}
	MetaProgression.equipped_skins = {"warrior": 1, "mage": 0, "fairy": 0}
	MetaProgression.stats_all = {
		"matches": 128, "wins": 77, "kills": 12345, "deaths": 3210,
		"damage": 1234567, "shells": 89, "crystals": 45,
		"xp": 9876543, "shards": 54321,
	}
	MetaProgression.stats_session = {
		"matches": 3, "wins": 2, "kills": 41, "deaths": 9,
		"damage": 98765, "shells": 4, "crystals": 2, "xp": 4321, "shards": 120,
	}
	MetaProgression.stats_last = {
		"won": true, "place": 1, "kills": 12, "deaths": 4,
		"damage": 45678, "shells": 2, "crystals": 1, "xp": 2310, "shards": 75,
	}


func _capture_class(class_index: int) -> void:
	lobby.set("selected_class", class_index)
	lobby.call("_refresh_skill_info")
	for i in 4:
		await get_tree().process_frame
	var box := lobby.get("skills_info_box") as VBoxContainer
	if box == null:
		failures += 1
		print("FAIL: SkillInfoBox not found")
		return
	# The lobby now renders HeroUnit.skill_line() itself: check that the row
	# really shows it, then measure the text against the real column width.
	var rows: Array[Control] = []
	for child in box.get_children():
		if child is Control:
			rows.append(child as Control)
	var abilities: Array = HeroUnit.CLASS_DATA[class_index]["abilities"]
	for index in range(rows.size()):
		var label := _first_label(rows[index])
		if label == null:
			failures += 1
			print("FAIL: no label in skill row %d" % index)
			continue
		var line := HeroUnit.skill_line(class_index, index)
		if line.find("\n") >= 0:
			failures += 1
			print("FAIL: skill line has a newline: ", line)
		if String(abilities[index].get("effect", "")).is_empty():
			failures += 1
			print("FAIL: ability has no effect text: ", abilities[index])
		if label.text != line:
			failures += 1
			print("FAIL: row %d text=%s expected=%s" % [index, label.text, line])
	for i in 3:
		await get_tree().process_frame
	var scroll := _scroll_ancestor(box)
	if scroll != null:
		scroll.ensure_control_visible(box)
		for i in 3:
			await get_tree().process_frame
		# The phone column fades its last ~40 px as a "scroll for more" hint;
		# lift the block above it so the third row is not read as cut text.
		scroll.scroll_vertical += 40
		for i in 3:
			await get_tree().process_frame

	# Measure now that the layout settled.
	var panel := lobby.get("player_menu_profile") as Control
	for index in range(rows.size()):
		var label := _first_label(rows[index])
		if label == null:
			continue
		var font := label.get_theme_font("font")
		var font_size := label.get_theme_font_size("font_size")
		var text_width := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var column := label.size.x
		var status := "ok"
		if text_width > column + WIDTH_TOLERANCE:
			status = "OVERFLOW"
			failures += 1
		print("SKILL_LINE class=%s row=%d font=%d text=%.1f column=%.1f status=%s | %s" % [
			CLASS_NAMES[class_index], index, font_size, text_width, column, status, label.text])
	if panel != null:
		print("SKILL_PANEL class=%s rect=%s" % [CLASS_NAMES[class_index], panel.get_global_rect()])

	await _shot("skill_lines_%s_%s" % [CLASS_NAMES[class_index], tag])
	await _shot_crop(box, panel, "skill_lines_crop_%s_%s" % [CLASS_NAMES[class_index], tag])


func _first_label(node: Node) -> Label:
	if node is Label:
		return node as Label
	for child in node.get_children():
		var found := _first_label(child)
		if found != null:
			return found
	return null


func _scroll_ancestor(node: Node) -> ScrollContainer:
	var current := node.get_parent()
	while current != null:
		if current is ScrollContainer:
			return current as ScrollContainer
		current = current.get_parent()
	return null


func _shot(screen: String) -> void:
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(SHOT_DIR)
	var image := get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [SHOT_DIR, screen]
	var error := image.save_png(path)
	if error != OK:
		failures += 1
		print("SHOT_FAIL ", screen, " ", error)
	else:
		print("SHOT ", screen, " ", image.get_size(), " ", path)


func _shot_crop(control: Control, panel: Control, screen: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var logical := get_viewport().get_visible_rect().size
	if logical.x <= 0.0 or logical.y <= 0.0:
		return
	var scale := float(image.get_width()) / logical.x
	var rect := control.get_global_rect()
	var left := rect.position.x if panel == null else minf(rect.position.x, panel.get_global_rect().position.x)
	var right := rect.end.x if panel == null else maxf(rect.end.x, panel.get_global_rect().end.x)
	# A little air around the block: the rows sit on the panel background.
	var crop := Rect2i(
		int(maxf(0.0, left * scale)) - 4,
		int(maxf(0.0, (rect.position.y - 26.0) * scale)) - 4,
		int((right - left) * scale) + 8,
		int((rect.size.y + 34.0) * scale) + 8)
	crop = crop.intersection(Rect2i(Vector2i.ZERO, image.get_size()))
	if crop.size.x <= 0 or crop.size.y <= 0:
		return
	var zoom := image.get_region(crop)
	zoom.resize(zoom.get_width() * 2, zoom.get_height() * 2, Image.INTERPOLATE_NEAREST)
	var path := "%s/%s.png" % [SHOT_DIR, screen]
	if zoom.save_png(path) != OK:
		failures += 1
		print("SHOT_FAIL ", screen)
	else:
		print("SHOT ", screen, " ", zoom.get_size(), " ", path)
