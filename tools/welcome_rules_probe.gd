extends Node3D

## Welcome rules link probe (no lobby / no profile needed).
##
## Checks the small "Правила" button under Play on the first-launch Welcome
## card: layout, visibility by state, the modal rules panel, and Back.
##
## godot_console --path . tools/WelcomeRulesProbe.tscn

const LAYOUTS := [
	[Vector2i(1440, 734), false],
	[Vector2i(1280, 720), false],
	[Vector2i(844, 390), true],
]

var _pass := 0
var _fail := 0
var _play_hits := 0


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute("user://ui_shots")
	for entry in LAYOUTS:
		await _run_layout(entry[0], entry[1])
	print("WELCOME_RULES checks pass=%d fail=%d" % [_pass, _fail])
	var ok := _fail == 0
	print("WELCOME_RULES_RESULT=", "PASS" if ok else "FAIL")
	print("WELCOME_RULES_DIR=", ProjectSettings.globalize_path("user://ui_shots"))
	get_tree().quit(0 if ok else 1)


func _run_layout(target: Vector2i, mobile: bool) -> void:
	DeviceProfile.mobile_ui = mobile
	DeviceProfile.touch_controls = mobile
	get_tree().root.content_scale_size = target
	DisplayServer.window_set_size(target)
	for i in 4:
		await get_tree().process_frame

	var overlay := preload("res://scripts/welcome_overlay.gd").new() as Control
	add_child(overlay)
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.95, 0.76, 0.38)
	normal.set_corner_radius_all(10)
	overlay.call("apply_play_styles", normal, normal, normal, normal)
	_play_hits = 0
	overlay.connect("play_pressed", func() -> void: _play_hits += 1)
	overlay.call("show_welcome")
	for i in 6:
		await get_tree().process_frame
	await get_tree().create_timer(0.15).timeout

	var size := get_viewport().get_visible_rect().size
	var tag := "%dx%d" % [int(size.x), int(size.y)]
	var screen := Rect2(Vector2.ZERO, size)
	var play := overlay.get("play_button") as Button
	var rules := overlay.get("rules_button") as Button
	var legal := overlay.find_child("WelcomeLegal", true, false) as Control
	print("WELCOME_RULES_LAYOUT target=%dx%d viewport=%s mobile=%s" % [
		target.x, target.y, size, mobile,
	])
	_check(
		absi(int(size.x) - target.x) <= 1 and absi(int(size.y) - target.y) <= 1,
		"%s: viewport matches requested size" % tag
	)
	_check(play != null and rules != null and legal != null, "%s: controls built" % tag)
	if play == null or rules == null or legal == null:
		overlay.queue_free()
		await get_tree().process_frame
		return

	# --- Welcome layout -----------------------------------------------------
	_check(rules.visible and play.visible, "%s: play and rules visible in Welcome" % tag)
	_check(rules.text == "Правила", "%s: rules text" % tag)
	_check(rules.focus_mode == Control.FOCUS_NONE, "%s: rules has no focus" % tag)
	_check(overlay.state_name() == "welcome", "%s: overlay is in Welcome" % tag)

	var play_rect := play.get_global_rect()
	var rules_rect := rules.get_global_rect()
	var legal_rect := legal.get_global_rect()
	var gap := rules_rect.position.y - play_rect.end.y
	print("WELCOME_RULES_RECTS %s play=%s rules=%s legal=%s gap=%.1f" % [
		tag, play_rect, rules_rect, legal_rect, gap,
	])
	_check(gap >= 8.0 and gap <= 16.0, "%s: gap under Play %.1f px" % [tag, gap])
	_check(not rules_rect.intersects(play_rect), "%s: rules does not overlap Play" % tag)
	_check(
		rules_rect.end.y <= legal_rect.position.y and not rules_rect.intersects(legal_rect),
		"%s: rules sits above the consent line" % tag
	)
	_check(screen.encloses(play_rect), "%s: Play inside screen" % tag)
	_check(screen.encloses(rules_rect), "%s: rules inside screen" % tag)
	_check(screen.encloses(legal_rect), "%s: consent inside screen" % tag)
	_check(
		absf(rules_rect.get_center().x - screen.get_center().x) <= 2.0,
		"%s: rules centered" % tag
	)
	_check(
		rules_rect.size.y >= 26.0 and rules_rect.size.y <= 32.0,
		"%s: rules height %.1f in 26..32" % [tag, rules_rect.size.y]
	)
	_check(
		rules_rect.size.x >= 110.0 and rules_rect.size.x <= 160.0,
		"%s: rules width %.1f in 110..160" % [tag, rules_rect.size.x]
	)
	var rules_font := rules.get_theme_font_size("font_size")
	_check(rules_font >= 13 and rules_font <= 15, "%s: rules font %d" % [tag, rules_font])
	var rules_style := rules.get_theme_stylebox("normal")
	var frame_ok := true
	if rules_style is StyleBoxFlat:
		var flat := rules_style as StyleBoxFlat
		frame_ok = flat.border_width_top <= 1 and flat.border_color.a <= 0.5
	_check(frame_ok, "%s: no heavy gold frame" % tag)

	# --- Hidden in loading / error, back in Welcome -------------------------
	overlay.call("show_loading")
	for i in 3:
		await get_tree().process_frame
	_check(not rules.visible and not play.visible, "%s: rules hidden while loading" % tag)
	overlay.call("show_error")
	for i in 3:
		await get_tree().process_frame
	_check(not rules.visible and not play.visible, "%s: rules hidden on error" % tag)
	overlay.call("show_welcome")
	for i in 5:
		await get_tree().process_frame
	_check(rules.visible and play.visible, "%s: rules returns with Welcome" % tag)

	# --- Screenshot: Welcome with the link ----------------------------------
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png("user://ui_shots/welcome_rules_%s_welcome.png" % tag)

	# --- Open the rules panel by a real click -------------------------------
	rules_rect = rules.get_global_rect()
	play_rect = play.get_global_rect()
	_push_click(rules_rect.get_center())
	await _settle(4)
	var panel := overlay.get("rules_panel") as Control
	_check(
		panel != null and is_instance_valid(panel) and panel.visible,
		"%s: rules panel opens" % tag
	)
	_check(overlay.is_welcome_visible(), "%s: Welcome stays open under the panel" % tag)
	_check(play.visible, "%s: Play is still part of the card" % tag)
	var box: Control = null
	if panel != null and is_instance_valid(panel):
		box = panel.find_child("RulesPanel", true, false) as Control
		_check(panel.z_index >= 10, "%s: panel z above the card" % tag)
	_check(box != null, "%s: rules panel body found" % tag)
	if box != null:
		var box_rect := box.get_global_rect()
		print("WELCOME_RULES_PANEL %s rect=%s z=%d" % [tag, box_rect, panel.z_index])
		_check(screen.encloses(box_rect), "%s: rules panel inside screen" % tag)

	# The full-screen dim must swallow a click aimed at Play.
	var hits_before := _play_hits
	_push_click(play_rect.position + Vector2(play_rect.size.x * 0.5, 6.0))
	await _settle(2)
	_check(_play_hits == hits_before, "%s: modal blocks Play" % tag)

	await RenderingServer.frame_post_draw
	image = get_viewport().get_texture().get_image()
	image.save_png("user://ui_shots/welcome_rules_%s_panel.png" % tag)

	# --- Back closes the panel, Play works again ----------------------------
	var back := _find_button(panel, "Назад")
	_check(back != null, "%s: Back button found" % tag)
	if back != null:
		_push_click(back.get_global_rect().get_center())
		await _settle(4)
		var closed = overlay.get("rules_panel")
		var hidden := not is_instance_valid(closed) or not (closed as Control).visible
		_check(hidden, "%s: panel closes on Back" % tag)
		_check(overlay.is_welcome_visible(), "%s: Welcome untouched after Back" % tag)
		_check(
			play.visible and not play.disabled
				and play.mouse_filter == Control.MOUSE_FILTER_STOP,
			"%s: Play is available after Back" % tag
		)
		hits_before = _play_hits
		_push_click(play.get_global_rect().get_center())
		await _settle(2)
		_check(_play_hits == hits_before + 1, "%s: Play click works after Back" % tag)

	overlay.queue_free()
	for i in 3:
		await get_tree().process_frame


func _check(ok: bool, what: String) -> void:
	if ok:
		_pass += 1
	else:
		_fail += 1
	print("WELCOME_RULES_CHECK=", "PASS" if ok else "FAIL", " ", what)


## Real click through the viewport (press + release), so the test goes
## through the same input path as a player.
func _push_click(point: Vector2) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = point
	press.global_position = point
	get_viewport().push_input(press, true)

	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = point
	release.global_position = point
	get_viewport().push_input(release, true)


func _settle(frames: int) -> void:
	for i in frames:
		await get_tree().process_frame


func _find_button(root: Node, text: String) -> Button:
	if root == null:
		return null
	for child in root.get_children():
		if child is Button and (child as Button).text == text:
			return child as Button
		var found := _find_button(child, text)
		if found != null:
			return found
	return null
