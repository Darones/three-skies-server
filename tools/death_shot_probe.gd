extends Node3D

# Rendered proof for the death animation: real frames, not just numbers.
# Run WITHOUT --headless (a window opens, the probe quits itself):
#   godot_console --path . tools/DeathShotProbe.tscn
# Shots: local hero falling (0.15/0.5/1.2 s) and a RemotePlayer falling.

const REMOTE_SCRIPT := preload("res://scripts/remote_player.gd")

var game: Node = null


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var path := "user://ui_shots/%s.png" % name
	var image := get_viewport().get_texture().get_image()
	image.save_png(path)
	print("[DEATH_SHOT] %s -> %s" % [name, ProjectSettings.globalize_path(path)])


func _ready() -> void:
	game = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	add_child(game)
	for i in 12:
		await get_tree().process_frame
	game.call("start_match", HeroUnit.Cls.WARRIOR, 0)
	for i in 20:
		await get_tree().process_frame
	var player = game.get("player")
	if player == null:
		print("DEATH_SHOT_FAIL no player")
		get_tree().quit(1)
		return

	# A remote puppet standing next to the local hero, so both deaths are in
	# the same camera frame (this is what a guest sees for the host).
	var remote_root := Node3D.new()
	remote_root.name = "ProbeRemoteRoot"
	add_child(remote_root)
	var remote = REMOTE_SCRIPT.new()
	remote_root.add_child(remote)
	remote.game = game
	remote.setup(77, {
		"name": "Guest", "class": 1, "class_known": true, "team": 1,
		"hp": 1000.0, "max_hp": 1000.0, "alive": true,
	})
	var spot: Vector3 = player.global_position + Vector3(2.0, 0.0, 0.0)
	remote.global_position = spot
	remote.target_position = spot
	# Close camera + no HUD so the frames show the fall itself.
	if game.get("hud") != null:
		(game.get("hud") as CanvasLayer).visible = false
	game.set("camera_distance", 6.5)
	for i in 40:
		await get_tree().process_frame

	await _shot("death_00_before")

	player.call("_die")
	remote.call("apply_network_death")
	await get_tree().create_timer(0.15).timeout
	await _shot("death_01_t015")
	await get_tree().create_timer(0.35).timeout
	await _shot("death_02_t050")
	await get_tree().create_timer(0.7).timeout
	await _shot("death_03_t120")

	var anim: AnimationPlayer = player.get("anim_player")
	var r_anim: AnimationPlayer = remote.get("_animation_player")
	print("[DEATH_SHOT] local clip=%s playing=%s visual=%s" % [
		anim.current_animation if anim != null else "<null>",
		str(anim.is_playing()) if anim != null else "?",
		str(player.get("visual").visible)])
	print("[DEATH_SHOT] remote clip=%s playing=%s model=%s" % [
		r_anim.current_animation if r_anim != null else "<null>",
		str(r_anim.is_playing()) if r_anim != null else "?",
		str((remote.get("_model_root") as Node3D).visible)])
	print("DEATH_SHOT_DONE")
	get_tree().quit(0)
