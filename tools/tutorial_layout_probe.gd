extends Node3D

## Layout check for the tutorial top strip. The left stage card is gone
## (owner: the strip is the only place for "what to do now"), so every stage
## must show its goal in the strip and no card at all.
## Run: --layout=844x390 --mobile, --layout=1440x734.

var failures := 0
var game: Node
var hud: Node
var tutorial: Node
var tag := ""


func _ready() -> void:
	var target := Vector2i(1440, 734)
	var force_mobile := false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--layout="):
			var parts := arg.trim_prefix("--layout=").split("x")
			if parts.size() == 2:
				target = Vector2i(int(parts[0]), int(parts[1]))
		elif arg == "--mobile":
			force_mobile = true
	if force_mobile or target.x < 500:
		DeviceProfile.mobile_ui = true
		DeviceProfile.touch_controls = true
	if force_mobile:
		get_tree().root.content_scale_size = Vector2i(960, 540)
	else:
		get_tree().root.content_scale_size = target
	DisplayServer.window_set_size(target)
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
	for i in 120:
		await get_tree().process_frame
		if game.get("tutorial_controller") != null:
			break
	tutorial = game.get("tutorial_controller")
	hud = game.get("hud")
	if tutorial == null or hud == null:
		print("LAYOUT_NO_TUTORIAL")
		get_tree().quit(1)
		return
	# Name the files by the saved image size (the real window), not by the
	# logical canvas that is larger under content scaling.
	tag = "%dx%d" % [DisplayServer.window_get_size().x, DisplayServer.window_get_size().y]
	DirAccess.make_dir_recursive_absolute("user://ui_shots")

	# Welcome / run to the arena center: no card, the strip carries the goal.
	await get_tree().create_timer(0.4).timeout
	await _shot("welcome")
	_check_stage("reach_center", "Беги вперёд — к центру арены", "welcome")
	_check_no_card("welcome")

	# Stage 1/3: the real duel starts when the player reaches the center.
	tutorial.set("stage", "reach_center")
	game.player.global_position = Vector3(0.0, 0.76, 0.0)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().create_timer(0.4).timeout
	await _shot("stage1")
	_check_stage("duel", "Этап 1/3 · Дуэль", "stage1")
	_check_no_card("stage1")
	_check_strip_geometry("stage1")

	# Fountain: the progress line lives in the same strip.
	tutorial.set("stage", "go_fountain")
	game.player.global_position = Vector3(37.0, 0.76, 0.0)
	await get_tree().process_frame
	tutorial.call("_start_coin_collection")
	await get_tree().create_timer(0.4).timeout
	await _shot("fountain")
	_check_stage("collect_coins", "Собери 15 монет", "fountain")
	_check_no_card("fountain")

	# Shop: one line, the card cannot cover the shop anymore.
	tutorial.set("stage", "go_shop")
	game.player.global_position = game.SHOP_INTERACTION_POINT + Vector3(3.5, 0.0, 0.0)
	game.player.seconds_since_damage = 0.0
	await get_tree().process_frame
	tutorial.call("_show_shop_hint")
	await get_tree().create_timer(0.4).timeout
	await _shot("shop")
	_check_stage("buy_item", "Купи «Сапоги Ветра»", "shop")
	_check_no_card("shop")

	# Stage 2/3: pair with an allied bot.
	tutorial.set("stage", "buy_item")
	tutorial.call("_start_team_fight_intro")
	await get_tree().process_frame
	tutorial.call("_start_team_fight")
	await get_tree().create_timer(0.4).timeout
	await _shot("stage2")
	_check_stage("team_fight", "Этап 2/3 ·", "stage2")
	_check_no_card("stage2")
	_check_strip_geometry("stage2")

	# Stage 3/3: 3v3, enemies leaving their base.
	tutorial.set("stage", "team_fight_done")
	tutorial.call("_start_team_fight_final")
	await get_tree().process_frame
	await get_tree().create_timer(0.4).timeout
	await _shot("stage3")
	_check_stage("team_fight_final_wait", "Этап 3/3 · Враги выходят с базы", "stage3")
	_check_no_card("stage3")
	_check_strip_geometry("stage3")

	print("LAYOUT_FAILURES=%d" % failures)
	print("LAYOUT_DIR=", ProjectSettings.globalize_path("user://ui_shots"))
	get_tree().quit(1 if failures > 0 else 0)


func _check_stage(expected_stage: String, expected_text: String, screen: String) -> void:
	var stage := String(tutorial.get("stage"))
	_check(stage == expected_stage, "%s stage is %s (got %s)" % [screen, expected_stage, stage])
	var strip: Label = hud.get("tutorial_hint")
	_check(
		strip != null and strip.visible and String(strip.text).begins_with(expected_text),
		"%s strip shows '%s' (got '%s')" % [
			screen, expected_text, strip.text if strip != null else "<null>"]
	)


func _check_no_card(screen: String) -> void:
	var overlay: Control = hud.get("tutorial_overlay")
	var panel: Control = hud.get("tutorial_card_panel")
	_check(
		not overlay.visible and not panel.is_visible_in_tree(),
		"%s has no left stage card" % screen
	)


func _check_strip_geometry(screen: String) -> void:
	var strip: Rect2 = hud.get("tutorial_hint").get_global_rect()
	var card: Rect2 = hud.get("player_panel").get_global_rect()
	var skip: Rect2 = hud.get("tutorial_skip_button").get_global_rect()
	var size := get_viewport().get_visible_rect().size
	print("LAYOUT_STRIP %s hint=%s card=%s skip=%s" % [screen, strip, card, skip])
	_check(
		strip.position.x >= card.end.x and strip.end.x <= skip.position.x,
		"%s strip sits between the avatar card and the skip button" % screen
	)
	_check(
		strip.position.y >= 0.0 and strip.end.y <= size.y and strip.position.x >= 0.0
			and strip.end.x <= size.x,
		"%s strip stays on screen" % screen
	)


func _shot(step: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := "user://ui_shots/tutorial_layout_%s_%s.png" % [tag, step]
	var error := image.save_png(path)
	if error != OK:
		failures += 1
		print("SHOT_FAIL ", step, " ", error)
	else:
		print("SHOT ", step, " ", image.get_size(), " ", path)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)
