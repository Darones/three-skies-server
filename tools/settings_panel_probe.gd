extends Control

## Settings panel geometry probe (read-only QA tool for scripts/settings_panel.gd).
##
## Run with the real layouts:
##   godot_console --path . tools/SettingsPanelProbe.tscn -- --layout=1168x540 --mobile --tag=settings_new_1168x540
##   godot_console --path . tools/SettingsPanelProbe.tscn -- --layout=1440x734 --tag=settings_new_1440x734
##
## Mobile mirrors the game: a 844x390 window with DeviceProfile's 960x540 canvas
## gives the real 1168x540 logical viewport.
##
## Asserts, with numbers:
##   - the panel frame is fully on screen;
##   - every settings row (volume, quality, vibration, support, credits, reset,
##     delete, Back) sits inside the panel frame;
##   - "Вибрация" is visible without scrolling (its rect is inside the scroll's
##     visible rect at scroll 0);
##   - no two rows overlap.
##
## Saves user://ui_shots/<tag>.png (top) and <tag>_bottom.png (scrolled to the
## end, to prove the legal rows never leave the frame).

const SHOT_DIR := "user://ui_shots"
const ROW_NAMES := [
	"MasterVolume",
	"Quality_low",
	"Quality_medium",
	"Quality_high",
	"VibrationToggle",
	"SupportButton",
	"CreditsButton",
	"ResetProgressButton",
	"DeleteAccountButton",
	"BackButton",
]

var failures := 0
var mobile := false
var tag := "settings_probe"
var panel: Control


func _ready() -> void:
	var target := Vector2i(1440, 734)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--layout="):
			var parts := arg.trim_prefix("--layout=").split("x")
			if parts.size() == 2:
				target = Vector2i(int(parts[0]), int(parts[1]))
		elif arg == "--mobile":
			mobile = true
		elif arg.begins_with("--tag="):
			tag = arg.trim_prefix("--tag=")

	DeviceProfile.mobile_ui = mobile
	DeviceProfile.touch_controls = mobile
	if mobile:
		# Real phone canvas: a 960x540 logical viewport on a 1168x540 window,
		# exactly like the game on a phone, so the frame is 1168x540.
		get_tree().root.content_scale_size = Vector2i(960, 540)
		DisplayServer.window_set_size(Vector2i(1168, 540))
	else:
		get_tree().root.content_scale_size = target
		DisplayServer.window_set_size(target)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var background := ColorRect.new()
	background.color = Color(0.03, 0.05, 0.08, 1.0)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)

	for i in 4:
		await get_tree().process_frame
	panel = (load("res://scripts/settings_panel.gd") as GDScript).new() as Control
	add_child(panel)
	panel.visible = true
	for i in 8:
		await get_tree().process_frame

	var view := get_viewport_rect().size
	print("SETTINGS_PROBE_VIEW=%s mobile=%s" % [view, mobile])
	_check_frame(view)
	await _shot(tag)

	var scroll := panel.find_child("SettingsScroll", true, false) as ScrollContainer
	if scroll != null:
		scroll.scroll_vertical = 100000
		for i in 5:
			await get_tree().process_frame
		print("SETTINGS_PROBE_SCROLL_BOTTOM=%d max=%d" % [scroll.scroll_vertical, int(scroll.get_v_scroll_bar().max_value)])
		await _shot(tag + "_bottom")
		scroll.scroll_vertical = 0
		for i in 3:
			await get_tree().process_frame

	print("SETTINGS_PROBE_FAILURES=%d" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _check_frame(view: Vector2) -> void:
	var frame := _rect_of(panel.find_child("SettingsPanel", true, false))
	var scroll_node := panel.find_child("SettingsScroll", true, false) as Control
	var scroll_rect := _rect_of(scroll_node)
	print("SETTINGS_PROBE_PANEL_RECT=%s" % frame)
	print("SETTINGS_PROBE_SCROLL_RECT=%s scroll_vertical=%d" % [
		scroll_rect, int((scroll_node as ScrollContainer).scroll_vertical) if scroll_node is ScrollContainer else -1
	])
	if frame.size.x <= 0.0 or frame.size.y <= 0.0:
		failures += 1
		print("FAIL: settings panel frame has no size")
		return
	if frame.position.x < -0.5 or frame.position.y < -0.5 \
		or frame.end.x > view.x + 0.5 or frame.end.y > view.y + 0.5:
		failures += 1
		print("FAIL: settings panel is off screen rect=%s view=%s" % [frame, view])

	var rects := {}
	for row_name in ROW_NAMES:
		var node := panel.find_child(String(row_name), true, false) as Control
		if node == null:
			failures += 1
			print("FAIL: row '%s' does not exist" % row_name)
			continue
		if not node.is_visible_in_tree():
			failures += 1
			print("FAIL: row '%s' is not visible" % row_name)
			continue
		var rect := node.get_global_rect()
		rects[row_name] = rect
		print("SETTINGS_PROBE_ROW %s rect=%s h=%.1f" % [row_name, rect, rect.size.y])
		if not frame.grow(0.5).encloses(rect):
			failures += 1
			print("FAIL: row '%s' is outside the panel frame row=%s frame=%s" % [row_name, rect, frame])

	var vibration: Rect2 = rects.get("VibrationToggle", Rect2())
	if not vibration.has_area():
		failures += 1
		print("FAIL: vibration row missing")
	elif not scroll_rect.has_area() or not scroll_rect.grow(0.5).encloses(vibration):
		failures += 1
		print("FAIL: vibration row is not visible without scrolling row=%s scroll=%s" % [vibration, scroll_rect])
	else:
		print("SETTINGS_PROBE_VIBRATION_VISIBLE=true row=%s scroll=%s" % [vibration, scroll_rect])

	# Rows must not overlap each other. Rows inside the scroll are clipped by
	# it first: a row scrolled out of view has an off-area rect that must not
	# count as an overlap.
	var row_order := [
		"MasterVolume", "Quality_low", "Quality_medium", "Quality_high",
		"VibrationToggle", "SupportButton", "CreditsButton",
		"ResetProgressButton", "DeleteAccountButton", "BackButton",
	]
	var visible_rects := {}
	for row_name in row_order:
		var node := panel.find_child(String(row_name), true, false) as Control
		if node == null or not node.is_visible_in_tree():
			continue
		var rect: Rect2 = rects.get(row_name, Rect2())
		if _inside_scroll(node):
			rect = rect.intersection(scroll_rect)
		if rect.has_area():
			visible_rects[row_name] = rect
	for i in row_order.size():
		for j in range(i + 1, row_order.size()):
			var a: Rect2 = visible_rects.get(row_order[i], Rect2())
			var b: Rect2 = visible_rects.get(row_order[j], Rect2())
			if not a.has_area() or not b.has_area():
				continue
			if a.intersects(b):
				failures += 1
				print("FAIL: '%s' overlaps '%s' a=%s b=%s" % [row_order[i], row_order[j], a, b])

	print("SETTINGS_PROBE_VISIBLE_ROWS=%d/%d" % [visible_rects.size(), row_order.size()])
	var rows_box := panel.find_child("SettingsRows", true, false) as Control
	if rows_box != null:
		for child in rows_box.get_children():
			var child_control := child as Control
			if child_control == null or not child_control.is_visible_in_tree():
				continue
			print("SETTINGS_PROBE_BLOCK %s h=%.1f y=%.1f" % [
				child_control.name, child_control.size.y, child_control.get_global_rect().position.y,
			])

	var layout := panel.find_child("SettingsScroll", true, false)
	if layout != null and layout.get_child_count() > 0:
		var inner := layout.get_child(0) as Control
		if inner != null and scroll_rect.has_area():
			print("SETTINGS_PROBE_CONTENT_H=%.1f scroll_h=%.1f overflow=%s" % [
				inner.get_combined_minimum_size().y, scroll_rect.size.y,
				str(inner.get_combined_minimum_size().y > scroll_rect.size.y + 1.0),
			])


func _rect_of(node: Control) -> Rect2:
	return Rect2() if node == null else node.get_global_rect()


func _inside_scroll(node: Control) -> bool:
	var parent := node.get_parent()
	while parent != null:
		if parent is ScrollContainer:
			return true
		parent = parent.get_parent()
	return false


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(SHOT_DIR)
	var image := get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [SHOT_DIR, name]
	var error := image.save_png(path)
	if error != OK:
		failures += 1
		print("SHOT_FAIL %s %s" % [name, error])
	else:
		print("SHOT %s %s" % [image.get_size(), path])
