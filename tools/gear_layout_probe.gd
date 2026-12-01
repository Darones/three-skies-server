extends Node3D

## Шестерёнка настроек в лобби: стоит справа от «ПРАВИЛ», не пересекается с
## ними, не вылезает за вьюпорт и совпадает с ними по центру Y.
## Run: --layout=1440x734 --tag=1440x734 [--mobile] [--hide-rules]

func _ready() -> void:
	var target := Vector2i(1440, 734)
	var force_mobile := false
	var hide_rules := false
	var tag := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--layout="):
			var parts := arg.trim_prefix("--layout=").split("x")
			if parts.size() == 2:
				target = Vector2i(int(parts[0]), int(parts[1]))
		elif arg == "--mobile":
			force_mobile = true
		elif arg == "--hide-rules":
			hide_rules = true
		elif arg.begins_with("--tag="):
			tag = arg.trim_prefix("--tag=")
	if tag.is_empty():
		tag = "%dx%d" % [target.x, target.y]
	if force_mobile:
		DeviceProfile.mobile_ui = true
		DeviceProfile.touch_controls = true
		get_tree().root.content_scale_size = Vector2i(960, 540)
	DisplayServer.window_set_size(target)
	for i in 3:
		await get_tree().process_frame

	var scene := load("res://scenes/Lobby.tscn") as PackedScene
	var lobby := scene.instantiate()
	add_child(lobby)
	for i in 10:
		await get_tree().process_frame
	if hide_rules:
		var hidden: Control = lobby.get("rules_button") as Control
		if hidden != null:
			hidden.visible = false
		lobby.call("_layout_lobby_layout")
		for i in 3:
			await get_tree().process_frame

	var viewport := get_viewport().get_visible_rect().size
	var gear: Control = lobby.get("settings_button") as Control
	var rules: Control = lobby.get("rules_button") as Control
	var gear_rect := gear.get_global_rect()
	var rules_rect := rules.get_global_rect()
	var inside := gear_rect.position.x >= -0.5 and gear_rect.position.y >= -0.5 \
			and gear_rect.end.x <= viewport.x + 0.5 and gear_rect.end.y <= viewport.y + 0.5
	var overlap := gear_rect.intersects(rules_rect)
	var dy := absf(gear_rect.get_center().y - rules_rect.get_center().y)
	print("GEAR viewport=%s gear=%s rules=%s gear_size=%s inside=%s overlap=%s dy=%.2f gap=%.2f" % [
		viewport, gear_rect, rules_rect, gear_rect.size, inside, overlap, dy,
		gear_rect.position.x - rules_rect.end.x,
	])
	var ok := inside and not overlap and (hide_rules or dy <= 2.0)
	print("GEAR_OK=", ok)

	DirAccess.make_dir_recursive_absolute("res://ui_shots")
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := "res://ui_shots/gear_right_%s.png" % tag
	image.save_png(path)
	print("GEAR_SHOT=", ProjectSettings.globalize_path(path), " size=", image.get_size())
	get_tree().quit()
