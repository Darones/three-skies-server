extends Node3D

## HP card layout probe.
##
## Measures the player card HP bar/label geometry across the phone window
## matrix and saves battle HUD frames.
##   godot_console --path . tools/HudCardProbe.tscn
##   godot_console --path . tools/HudCardProbe.tscn -- --mobile --shots
##   godot_console --path . tools/HudCardProbe.tscn -- --desktop
##   ... --add=2280x1080   extra window size (a real phone backing store)
##
## Checks: the label rect sits inside the green bar rect (+-2 px), the bar is
## at least font_height + 4 tall, the label's own minimum fits, the card
## encloses both, and at 50% HP the label stays vertically centred.

const SIZES := [
	Vector2i(844, 390),
	Vector2i(1170, 540),
	Vector2i(1560, 720),
	Vector2i(1920, 920),
]

var failures := 0
var game: Node
var hud: Node
var want_shots := false


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	want_shots = args.has("--shots")
	var desktop := args.has("--desktop")
	var sizes := SIZES
	for arg in args:
		if arg.begins_with("--add="):
			# Extra window size on top of the phone matrix, e.g. a real phone
			# backing-store size: --add=2280x1080.
			var parts := arg.trim_prefix("--add=").split("x")
			if parts.size() == 2:
				sizes = sizes + [Vector2i(int(parts[0]), int(parts[1]))]
	if desktop:
		# Desktop keeps the original 1280x720 layout path (no UiLayout rects).
		sizes = [Vector2i(1440, 734)]
		DeviceProfile.mobile_ui = false
		DeviceProfile.touch_controls = false
		get_tree().root.content_scale_size = Vector2i(1440, 734)
	else:
		DeviceProfile.mobile_ui = true
		DeviceProfile.touch_controls = true
		get_tree().root.content_scale_size = Vector2i(960, 540)
	DisplayServer.window_set_size(sizes[0])
	for i in 3:
		await get_tree().process_frame
	get_tree().set_meta("tutorial_mode", true)
	get_tree().set_meta("selected_class", HeroUnit.Cls.WARRIOR)
	get_tree().set_meta("selected_team", 0)
	game = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	add_child(game)
	for i in 12:
		await get_tree().process_frame
	game.call("start_match", HeroUnit.Cls.WARRIOR, 0)
	for i in 180:
		await get_tree().process_frame
		if game.get("hud") != null and game.state == "live":
			break
	hud = game.get("hud")
	if hud == null:
		print("CARD_NO_HUD")
		get_tree().quit(1)
		return
	DirAccess.make_dir_recursive_absolute("user://ui_shots")

	for size in sizes:
		DisplayServer.window_set_size(size)
		for i in 8:
			await get_tree().process_frame
		await get_tree().create_timer(0.2).timeout
		_report(size)
		if want_shots and (size == SIZES[0] or size == SIZES[1] or desktop):
			await _shot("full_%dx%d" % [size.x, size.y])
			# Half HP: the bar shrinks, the text must stay centered.
			game.player.health = maxf(1.0, game.player.max_health * 0.5)
			for i in 8:
				await get_tree().process_frame
			await _report_half(size)
			await _shot("half_%dx%d" % [size.x, size.y])
			game.player.health = game.player.max_health
			for i in 4:
				await get_tree().process_frame

	print("HUD_CARD_FAILURES=%d" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _report(size: Vector2i) -> void:
	var bar: ProgressBar = hud.get("player_hp_bar")
	var label: Label = hud.get("player_hp_label")
	var card: Control = hud.get("player_panel")
	var rect_bar := bar.get_global_rect()
	var rect_label := label.get_global_rect()
	var font := label.get_theme_font("font")
	var font_size := label.get_theme_font_size("font_size")
	var font_h := font.get_height(font_size) if font != null else 0.0
	var view := get_viewport().get_visible_rect().size
	print("CARD size=%dx%d view=%s card=%s bar=%s label=%s font_h=%.1f text='%s'" % [
		size.x, size.y, view, card.get_global_rect(), rect_bar, rect_label, font_h, label.text])
	_check(rect_bar.size.y >= font_h + 4.0, "bar height %.1f >= font %.1f + 4" % [rect_bar.size.y, font_h])
	_check(
		rect_label.position.x >= rect_bar.position.x - 2.0
			and rect_label.end.x <= rect_bar.end.x + 2.0
			and rect_label.position.y >= rect_bar.position.y - 2.0
			and rect_label.end.y <= rect_bar.end.y + 2.0,
		"label %s inside bar %s" % [rect_label, rect_bar]
	)
	_check(
		label.get_minimum_size().y <= rect_label.size.y + 1.0,
		"label min height %.1f fits %.1f" % [label.get_minimum_size().y, rect_label.size.y]
	)
	_check(
		card.get_global_rect().encloses(rect_bar) and card.get_global_rect().encloses(rect_label),
		"card %s encloses bar and label" % card.get_global_rect()
	)


func _report_half(size: Vector2i) -> void:
	var bar: ProgressBar = hud.get("player_hp_bar")
	var label: Label = hud.get("player_hp_label")
	var rect_bar := bar.get_global_rect()
	var rect_label := label.get_global_rect()
	var ratio: float = (bar.value - bar.min_value) / maxf(0.001, bar.max_value - bar.min_value)
	print("CARD_HALF size=%dx%d ratio=%.2f bar=%s label=%s text='%s'" % [
		size.x, size.y, ratio, rect_bar, rect_label, label.text])
	_check(absf(ratio - 0.5) < 0.05, "half HP ratio %.2f" % ratio)
	_check(absf(rect_label.get_center().y - rect_bar.get_center().y) <= 2.0, "label vertically centered on the bar")


func _shot(step: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := "user://ui_shots/hud_card_%s.png" % step
	var error := image.save_png(path)
	if error != OK:
		failures += 1
		print("SHOT_FAIL ", step, " ", error)
	else:
		print("SHOT ", step, " ", image.get_size(), " ", path,
			" -> ", ProjectSettings.globalize_path(path))


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)
