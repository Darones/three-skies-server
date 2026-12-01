extends Control

## TEMP probe for the flat-rows rework in scripts/settings_panel.gd.
## Delete after the task is accepted. Checks, with numbers:
##   - every listed settings row draws with StyleBoxFlat border_width_* == 0
##     in every overridden state, on both layouts (bindings are desktop-only);
##   - the vibration row has no gold frame, no gold text and the neutral
##     fill of every other row, its pill track has no outline either;
##   - the rendered mobile frame contains no pixels of the old border
##     colours (blue row frame, red danger frame) and no gold ring around
##     the vibration row.
##
## Run: godot_console --path . tools/_SettingsBorderProbe.tscn
## Exit code 0 = all checks passed.

const OLD_BLUE_BORDER_BLENDED := Color(0.383, 0.452, 0.58)
const OLD_RED_BORDER := Color(0.85, 0.28, 0.24)
const GOLD := Color(0.95, 0.76, 0.38)
const NEUTRAL_TEXT := Color(0.9, 0.92, 0.98)
const NEUTRAL_FILL := Color(0.07, 0.09, 0.13, 0.93)
const ROW_STATES := ["normal", "hover", "pressed", "hover_pressed"]
const BINDING_ACTIONS := [
	"move_forward", "move_back", "move_left", "move_right",
	"ability_1", "ability_2", "ability_3",
]

var failures := 0


func _ready() -> void:
	# The same phone mirror as tools/settings_panel_probe.gd: a 960x540
	# logical canvas on a 1168x540 window renders 1:1 (canvas_items/expand,
	# scale 1.0), so canvas rects map straight to image pixels.
	get_tree().root.content_scale_size = Vector2i(960, 540)
	DisplayServer.window_set_size(Vector2i(1168, 540))
	var background := ColorRect.new()
	background.color = Color(0.03, 0.05, 0.08, 1.0)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	await _check_layout(true)
	await _check_layout(false)
	print("SETTINGS_BORDER_FAILURES=%d" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _check_layout(mobile: bool) -> void:
	DeviceProfile.mobile_ui = mobile
	DeviceProfile.touch_controls = mobile
	var panel := (load("res://scripts/settings_panel.gd") as GDScript).new() as Control
	add_child(panel)
	panel.visible = true
	for i in 8:
		await get_tree().process_frame
	_check_fit(panel, mobile)
	var rows := [
		"VibrationToggle", "SupportButton", "CreditsButton",
		"ResetProgressButton", "DeleteAccountButton",
		"Quality_low", "Quality_medium", "Quality_high",
	]
	if not mobile:
		for action in BINDING_ACTIONS:
			rows.append("Binding_" + String(action))
	for row_name in rows:
		_check_row(panel, String(row_name))
	_check_vibration(panel)
	if mobile:
		await _frame_checks(panel)
	print("BORDER_LAYOUT mobile=%s failures_so_far=%d" % [mobile, failures])
	panel.queue_free()


func _check_fit(panel: Control, mobile: bool) -> void:
	## Task point 5: on the 1168x540 phone canvas the panel must fit without
	## scrolling (a few pixels of slack are tolerated, nothing more).
	var scroll := panel.find_child("SettingsScroll", true, false) as ScrollContainer
	if scroll == null:
		failures += 1
		print("FAIL: SettingsScroll not found for the fit check")
		return
	var rows_box := panel.find_child("SettingsRows", true, false) as Control
	var content_h := rows_box.get_combined_minimum_size().y if rows_box != null else 0.0
	var overflow := content_h - scroll.size.y
	print("BORDER_FIT mobile=%s content_h=%.1f scroll_h=%.1f overflow=%.1f" % [
		mobile, content_h, scroll.size.y, overflow,
	])
	if mobile and overflow > 12.0:
		failures += 1
		print("FAIL: mobile settings need scrolling, overflow=%.1f px" % overflow)
	var frame := panel.find_child("SettingsPanel", true, false) as Control
	var view := get_viewport_rect().size
	if frame != null:
		var rect: Rect2 = frame.get_global_rect()
		print("BORDER_PANEL_RECT=%s view=%s" % [rect, view])
		if mobile and (rect.position.y < -0.5 or rect.end.y > view.y + 0.5):
			failures += 1
			print("FAIL: mobile panel hangs off screen rect=%s view=%s" % [rect, view])


func _check_row(panel: Control, row_name: String) -> void:
	var node := panel.find_child(row_name, true, false) as Control
	if node == null:
		failures += 1
		print("FAIL: row '%s' not found" % row_name)
		return
	for state in ROW_STATES:
		if not node.has_theme_stylebox_override(String(state)):
			continue
		var style := node.get_theme_stylebox(String(state)) as StyleBoxFlat
		if style == null:
			failures += 1
			print("FAIL: '%s'/%s override is not a StyleBoxFlat" % [row_name, state])
			continue
		var widths := [
			int(style.border_width_left), int(style.border_width_top),
			int(style.border_width_right), int(style.border_width_bottom),
		]
		if widths[0] + widths[1] + widths[2] + widths[3] != 0:
			failures += 1
			print("FAIL: '%s'/%s border widths %s" % [row_name, state, widths])
	print("OK: '%s' all overridden states border-free" % row_name)


func _check_vibration(panel: Control) -> void:
	var vib := panel.find_child("VibrationToggle", true, false) as Button
	if vib == null:
		failures += 1
		print("FAIL: VibrationToggle not found")
		return
	var font_color := vib.get_theme_color("font_color")
	if not font_color.is_equal_approx(NEUTRAL_TEXT):
		failures += 1
		print("FAIL: vibration text is not neutral: %s" % font_color)
	var fill := (vib.get_theme_stylebox("normal") as StyleBoxFlat).bg_color
	if not fill.is_equal_approx(NEUTRAL_FILL):
		failures += 1
		print("FAIL: vibration fill is not neutral: %s" % fill)
	var track := vib.find_child("SwitchTrack", true, false) as Panel
	if track != null:
		var track_style := track.get_theme_stylebox("panel") as StyleBoxFlat
		if track_style != null and (
			int(track_style.border_width_left) + int(track_style.border_width_top)
			+ int(track_style.border_width_right) + int(track_style.border_width_bottom) != 0):
			failures += 1
			print("FAIL: vibration pill track still has a border")
	print("OK: vibration text=%s fill=%s pressed=%s" % [
		font_color, fill, vib.text,
	])


func _frame_checks(panel: Control) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute("res://ui_shots")
	var shot_path := "res://ui_shots/settings_flat_1168x540.png"
	var save_error := image.save_png(shot_path)
	if save_error != OK:
		failures += 1
		print("FAIL: could not save %s (%s)" % [shot_path, save_error])
	else:
		print("SHOT %s -> %s" % [image.get_size(), shot_path])
	if image.is_empty():
		failures += 1
		print("FAIL: frame did not render, image is empty (run without --headless)")
		return
	if image.get_format() != Image.FORMAT_RGBA8 and image.get_format() != Image.FORMAT_RGB8:
		print("SKIP: unexpected image format %s" % image.get_format())
		return
	# 0) Render sanity: the row interior must not be uniformly black, or the
	# colour scans below would pass vacuously on a dummy renderer.
	var vib_sanity := panel.find_child("VibrationToggle", true, false) as Control
	if vib_sanity != null:
		var inner: Rect2 = vib_sanity.get_global_rect().grow(-3)
		if _count_luma(image, inner, 0.02) < 500:
			failures += 1
			print("FAIL: frame looks unrendered (vibration interior dark)")
			return
	# 1) Old border colours must be gone from the rows area. The header
	# back arrow ("<-", chrome, not a settings row) keeps its thin frame, so
	# the scan is clipped to the scroll where the rows live.
	var scroll := panel.find_child("SettingsScroll", true, false) as Control
	var clip := Rect2(Vector2(8192, 8192), Vector2()) if scroll == null else scroll.get_global_rect()
	var blue := _count_near(image, OLD_BLUE_BORDER_BLENDED, 0.025, clip)
	var red := _count_near(image, OLD_RED_BORDER, 0.05, clip)
	print("BORDER_PIXELS blue=%d red=%d clip=%s size=%s" % [blue, red, clip, image.get_size()])
	if blue > 40:
		print("BLUE_BBOX=%s" % _bbox_near(image, OLD_BLUE_BORDER_BLENDED, 0.025, clip))
		failures += 1
		print("FAIL: old blue row frames still render, blue=%d" % blue)
	if red > 40:
		failures += 1
		print("FAIL: old red danger frames still render, red=%d" % red)
	# 2) No gold band around the vibration row (the frame was drawn on the
	# row edge; text starts 14 px in, the pill knob 16 px in, so a 3 px band
	# can only catch a frame).
	var vib := panel.find_child("VibrationToggle", true, false) as Control
	if vib == null:
		failures += 1
		print("FAIL: VibrationToggle missing for the pixel scan")
		return
	var rect: Rect2 = vib.get_global_rect()
	var gold := 0
	var band := 3
	for y in range(maxi(0, int(rect.position.y) - band), mini(image.get_height(), int(rect.end.y) + band)):
		for x in range(maxi(0, int(rect.position.x) - band), mini(image.get_width(), int(rect.end.x) + band)):
			if rect.grow(-band).has_point(Vector2(x, y)):
				continue
			if _near(image.get_pixel(x, y), GOLD, 0.06):
				gold += 1
	print("VIBRATION_GOLD_RING=%d rect=%s" % [gold, rect])
	if gold > 0:
		failures += 1
		print("FAIL: gold pixels around the vibration row: %d" % gold)


func _count_near(image: Image, target: Color, tolerance: float, clip: Rect2) -> int:
	var data := image.get_data()
	var step := 4
	if image.get_format() == Image.FORMAT_RGB8:
		step = 3
	var count := 0
	var i := 0
	while i + 2 < data.size():
		var pixel := i / step
		var point := Vector2i(pixel % image.get_width(), pixel / image.get_width())
		if clip.has_point(point) and _near_bytes(data, i, target, tolerance):
			count += 1
		i += step
	return count


func _count_luma(image: Image, clip: Rect2, threshold: float) -> int:
	var data := image.get_data()
	var step := 4
	if image.get_format() == Image.FORMAT_RGB8:
		step = 3
	var count := 0
	var i := 0
	while i + 2 < data.size():
		var pixel := i / step
		var point := Vector2i(pixel % image.get_width(), pixel / image.get_width())
		if clip.has_point(point) and (data[i] + data[i + 1] + data[i + 2]) / 765.0 > threshold:
			count += 1
		i += step
	return count


func _bbox_near(image: Image, target: Color, tolerance: float, clip: Rect2) -> Rect2i:
	var step := 4
	if image.get_format() == Image.FORMAT_RGB8:
		step = 3
	var data := image.get_data()
	var box := Rect2i()
	var found := false
	var i := 0
	while i + 2 < data.size():
		var pixel := i / step
		var point := Vector2i(pixel % image.get_width(), pixel / image.get_width())
		if clip.has_point(point) and _near_bytes(data, i, target, tolerance):
			if not found:
				box = Rect2i(point, Vector2i(1, 1))
				found = true
			else:
				box = box.expand(point)
		i += step
	return box


func _near_bytes(data: PackedByteArray, i: int, target: Color, tolerance: float) -> bool:
	return absf(data[i] / 255.0 - target.r) <= tolerance \
		and absf(data[i + 1] / 255.0 - target.g) <= tolerance \
		and absf(data[i + 2] / 255.0 - target.b) <= tolerance


func _near(pixel: Color, target: Color, tolerance: float) -> bool:
	return absf(pixel.r - target.r) <= tolerance \
		and absf(pixel.g - target.g) <= tolerance \
		and absf(pixel.b - target.b) <= tolerance
