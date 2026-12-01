extends Node3D

## Временная проба нижней левой колонки лобби: ИГРАТЬ/ОБУЧЕНИЕ/ПРАВИЛА
## на одном x, шестерёнка справа от «ПРАВИЛ» (зазор 10, центр высоты),
## размеры кнопок не изменились, пересечений с карточками героев и плашкой
## магазина нет, всё внутри вьюпорта.
## Run: --layout=1168x540, --layout=1440x734

var failures := 0
var mobile_mode := false


func _ready() -> void:
	var target := Vector2i(1440, 734)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--layout="):
			var parts := arg.trim_prefix("--layout=").split("x")
			if parts.size() == 2:
				target = Vector2i(int(parts[0]), int(parts[1]))
		elif arg == "--mobile":
			mobile_mode = true
	DisplayServer.window_set_size(target)
	if mobile_mode:
		# Телефон: mobile_ui + content scale 960x540 -> канвас равен окну.
		DeviceProfile.mobile_ui = true
		DeviceProfile.touch_controls = true
		get_tree().root.content_scale_size = Vector2i(960, 540)
	else:
		# Десктоп-макет лобби считает геометрию от логического канваса:
		# приравниваем его к размеру окна, чтобы проба гоняла именно
		# 1168x540 / 1440x734.
		get_tree().root.content_scale_size = target
	for i in 3:
		await get_tree().process_frame

	var lobby := (load("res://scenes/Lobby.tscn") as PackedScene).instantiate()
	add_child(lobby)
	for i in 10:
		await get_tree().process_frame

	var viewport := get_viewport().get_visible_rect().size
	var play: Control = lobby.get("play_button")
	var tutorial: Control = lobby.get("tutorial_button")
	var rules: Control = lobby.get("rules_button")
	var gear: Control = lobby.get("settings_button")
	var names := ["play", "tutorial", "rules", "gear"]
	var buttons := [play, tutorial, rules, gear]
	var rects: Array[Rect2] = []
	for button in buttons:
		rects.append(button.get_global_rect())

	# 1. Одна колонка (десктоп): левый край ПРАВИЛ == левый край ОБУЧЕНИЯ/ИГРАТЬ.
	var dx := absf(rects[1].position.x - rects[2].position.x)
	var dx_play := absf(rects[0].position.x - rects[2].position.x)
	var gap := rects[3].position.x - rects[2].end.x
	var dy := absf(rects[3].get_center().y - rects[2].get_center().y)
	if not mobile_mode:
		_fail_if(dx > 1.0, "rules.x != tutorial.x (dx=%.2f)" % dx)
		_fail_if(dx_play > 1.0, "rules.x != play.x (dx=%.2f)" % dx_play)

		# 2. Шестерёнка: зазор 10 от ПРАВИЛ, центр её высоты.
		_fail_if(absf(gap - 10.0) > 1.0, "gear gap=%.2f (want 10)" % gap)
		_fail_if(dy > 1.0, "gear center dy=%.2f" % dy)

		# 3. Размеры кнопок не изменились: ширины заданы макетом
		# (300/300/246/44), шестерёнка 44x44. Высоты ИГРАТЬ/ОБУЧЕНИЕ/
		# ПРАВИЛА растут от стилей шрифта, их формулы не менялись.
		var expected_w := {
			"play": 300.0,
			"tutorial": 300.0,
			"rules": 246.0,
			"gear": 44.0,
		}
		for i in names.size():
			var w_diff := absf(rects[i].size.x - expected_w[names[i]])
			_fail_if(w_diff > 1.0, "%s width=%.2f (want %.0f)" % [
				names[i], rects[i].size.x, expected_w[names[i]]])
		_fail_if(absf(rects[3].size.y - 44.0) > 1.0,
			"gear height=%.2f (want 44)" % rects[3].size.y)

	# 4. Кнопки не пересекаются между собой.
	for i in rects.size():
		for j in range(i + 1, rects.size()):
			_fail_if(rects[i].intersects(rects[j]),
				"%s overlaps %s" % [names[i], names[j]])

	# 5. Кнопки не пересекаются с карточками героев, плашкой магазина,
	# профилем, логотипом и столом ежедневок.
	var blockers: Array = []
	var cards: Array = lobby.get("cards")
	for card in cards:
		blockers.append(card)
	for key in ["shard_shop_button", "profile_button", "lobby_logo", "daily_quests_panel"]:
		var node: Node = lobby.get(key)
		if node is Control and (node as Control).is_visible_in_tree():
			blockers.append(node)
	var overlaps := 0
	for i in rects.size():
		for blocker in blockers:
			var blocker_rect: Rect2 = (blocker as Control).get_global_rect()
			if rects[i].intersects(blocker_rect):
				overlaps += 1
				print("COLUMN OVERLAP %s x %s: %s vs %s" % [
					names[i], blocker.name, rects[i], blocker_rect])
	_fail_if(overlaps > 0, "button overlaps blockers=%d" % overlaps)

	# 6. Всё внутри вьюпорта.
	for i in rects.size():
		var rect := rects[i]
		_fail_if(rect.position.x < -0.5 or rect.position.y < -0.5
			or rect.end.x > viewport.x + 0.5 or rect.end.y > viewport.y + 0.5,
			"%s outside viewport %s" % [names[i], rect])

	print("COLUMN viewport=%s" % viewport)
	for i in names.size():
		print("COLUMN %s rect=%s" % [names[i], rects[i]])
	print("COLUMN dx_tutorial_rules=%.2f dx_play_rules=%.2f gap=%.2f dy_center=%.2f overlaps=%d" % [
		dx, dx_play, gap, dy, overlaps])
	print("BUTTONS_COLUMN_FAILURES=%d" % failures)

	DirAccess.make_dir_recursive_absolute("res://ui_shots")
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := "res://ui_shots/buttons_column_%dx%d.png" % [target.x, target.y]
	image.save_png(path)
	print("COLUMN_SHOT=", ProjectSettings.globalize_path(path), " size=", image.get_size())
	get_tree().quit(1 if failures > 0 else 0)


func _fail_if(condition: bool, message: String) -> void:
	if condition:
		failures += 1
		print("COLUMN_FAIL ", message)
