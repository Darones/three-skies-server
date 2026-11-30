extends Node3D

## Profile card layout probe (30.11.2026).
##
## Scenario wrapper: tools/ProfileCardProbe.tscn
##
## Run:
##   godot_console --headless --path . res://tools/ProfileCardProbe.tscn
##
## Instantiates the real lobby (res://scenes/Lobby.tscn) once, then measures
## the profile card at 844x390, 1170x540 and 1920x920:
##   1. profile_name_label rect is inside profile_name_holder rect (+-2 px);
##   2. profile_name_holder height >= theme font line height of the nickname;
##   3. experience_bar is the last visible ProfileInfo child, sits below the
##      XP caption (xp_row) and xp_row is visible;
##   4. every visible ProfileInfo child is inside the profile card (+-2 px);
##   5. the XP bar has a positive max_value.
##
## Prints one SIZE line per window and PROFILE_CARD_FAILURES=N at the end.

const SIZES := [
	Vector2i(844, 390),
	Vector2i(1170, 540),
	Vector2i(1920, 920),
]

var failures := 0
var lobby: Control


func _ready() -> void:
	NetworkClient.api_base_url = "http://127.0.0.1:9"
	_seed_player()
	DisplayServer.window_set_size(SIZES[0])
	DeviceProfile.mobile_ui = true
	DeviceProfile.touch_controls = true
	get_tree().root.content_scale_size = SIZES[0]
	for i in 3:
		await get_tree().process_frame

	var packed := load("res://scenes/Lobby.tscn") as PackedScene
	if packed == null:
		print("PROFILE_CARD lobby scene missing")
		print("PROFILE_CARD_FAILURES=1")
		get_tree().quit(1)
		return
	lobby = packed.instantiate() as Control
	add_child(lobby)
	for i in 20:
		await get_tree().process_frame
	_hide_welcome()
	lobby.call("_layout_lobby_layout")
	for i in 4:
		await get_tree().process_frame

	if lobby.get("profile_button") == null:
		print("PROFILE_CARD profile_button not found")
		print("PROFILE_CARD_FAILURES=1")
		get_tree().quit(1)
		return

	for size in SIZES:
		DeviceProfile.mobile_ui = size.x < 500
		DeviceProfile.touch_controls = DeviceProfile.mobile_ui
		get_tree().root.content_scale_size = size
		DisplayServer.window_set_size(size)
		for i in 6:
			await get_tree().process_frame
		await get_tree().create_timer(0.15).timeout
		lobby.call("_layout_lobby_layout")
		for i in 4:
			await get_tree().process_frame
		_report(size)

	print("PROFILE_CARD_FAILURES=%d" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _seed_player() -> void:
	MetaProgression.player_id = 424242
	MetaProgression.player_nickname = "Александр77"
	MetaProgression.nickname_custom = true
	MetaProgression.profile_loaded = true
	MetaProgression.char_levels = {"warrior": 7, "mage": 5, "fairy": 4}
	MetaProgression.char_xps = {"warrior": 650, "mage": 210, "fairy": 0}


func _hide_welcome() -> void:
	var welcome := lobby.get("welcome_overlay") as Node
	if welcome == null:
		return
	if welcome.has_method("hide_overlay"):
		welcome.call("hide_overlay")
	if welcome is CanvasItem:
		(welcome as CanvasItem).visible = false


func _report(size: Vector2i) -> void:
	var card := lobby.get("profile_button") as Control
	var holder := lobby.get("profile_name_holder") as Control
	var label := lobby.get("profile_name_label") as Label
	var bar := lobby.get("experience_bar") as ProgressBar
	var xp_row := lobby.get("profile_xp_row") as Control
	if card == null or holder == null or label == null or bar == null or xp_row == null:
		failures += 1
		print("SIZE %dx%d missing nodes card=%s holder=%s label=%s bar=%s xp_row=%s" % [
			size.x, size.y, str(card), str(holder), str(label), str(bar), str(xp_row)])
		return
	var info := holder.get_parent()

	var rect_card := card.get_global_rect()
	var rect_holder := holder.get_global_rect()
	var rect_label := label.get_global_rect()
	var rect_bar := bar.get_global_rect()
	var rect_xp := xp_row.get_global_rect()

	var name_font := label.get_theme_font("font")
	var name_size := label.get_theme_font_size("font_size")
	var font_h := name_font.get_height(name_size) if name_font != null else 0.0

	# 1. Label inside holder (+-2 px).
	_check(
		rect_label.position.x >= rect_holder.position.x - 2.0
			and rect_label.end.x <= rect_holder.end.x + 2.0
			and rect_label.position.y >= rect_holder.position.y - 2.0
			and rect_label.end.y <= rect_holder.end.y + 2.0,
		"label %s inside holder %s" % [rect_label, rect_holder]
	)
	# 2. Holder tall enough for the real line box.
	_check(
		rect_holder.size.y >= font_h - 0.5,
		"holder %.1f >= font %.1f" % [rect_holder.size.y, font_h]
	)
	# 3. Bar is the last visible child and sits under the XP caption.
	var last_visible: Control = null
	for child in info.get_children():
		if child is Control and (child as Control).is_visible_in_tree():
			last_visible = child as Control
	var xp_above_bar := rect_bar.position.y >= rect_xp.end.y - 1.0
	_check(last_visible == bar, "experience_bar is the last visible ProfileInfo child")
	_check(xp_row.visible, "xp_row visible (caption shown above the bar)")
	_check(xp_above_bar, "bar top %.1f >= xp bottom %.1f - 1" % [rect_bar.position.y, rect_xp.end.y])
	# 4. All visible ProfileInfo children inside the card (+-2 px).
	var card_ok := true
	var card_detail := ""
	for child in info.get_children():
		if not (child is Control) or not (child as Control).is_visible_in_tree():
			continue
		if not rect_card.grow(2.0).encloses((child as Control).get_global_rect()):
			card_ok = false
			card_detail += "%s=%s " % [child.name, str((child as Control).get_global_rect())]
	_check(card_ok, "ProfileInfo children inside card %s %s" % [rect_card, card_detail])
	# 5. XP bar has progress to show.
	_check(bar.max_value > 0.0, "experience_bar max_value %.1f > 0" % bar.max_value)

	print(
		"SIZE %dx%d name_in_holder=%s holder_h=%d font_h=%d bar_h=%d xp_above_bar=%s children_in_card=%s" % [
			size.x, size.y,
			_result(rect_label.position.x >= rect_holder.position.x - 2.0
				and rect_label.end.x <= rect_holder.end.x + 2.0
				and rect_label.position.y >= rect_holder.position.y - 2.0
				and rect_label.end.y <= rect_holder.end.y + 2.0),
			int(roundf(rect_holder.size.y)), int(roundf(font_h)),
			int(roundf(rect_bar.size.y)), _result(xp_above_bar), _result(card_ok),
		]
	)


func _result(ok: bool) -> String:
	return "PASS" if ok else "FAIL"


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)
