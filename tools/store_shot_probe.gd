extends Node3D

## Store screenshot probe (QA tool, read-only: it changes no game code).
##
## Starts the real Main.tscn offline with bots, sets a clean player nickname,
## stages one clash in the arena centre and saves a full-screen PNG for the
## Pikabu studio store page.
##
##   godot_console --path . tools/StoreShotProbe.tscn -- --tag=battle
##
## Writes res://ui_shots/store/_raw_<tag>.png

const MAIN_SCENE := "res://scenes/Main.tscn"
const OUT_DIR := "res://ui_shots/store"

var tag := "battle"
var target_size := Vector2i(1440, 734)
var game: Node = null
var phase := "boot"


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--tag="):
			tag = arg.trim_prefix("--tag=")
		elif arg.begins_with("--layout="):
			var parts := arg.trim_prefix("--layout=").split("x")
			if parts.size() == 2:
				target_size = Vector2i(int(parts[0]), int(parts[1]))

	DeviceProfile.mobile_ui = false
	DeviceProfile.touch_controls = false
	get_tree().root.content_scale_size = target_size
	DisplayServer.window_set_size(target_size)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0

	MetaProgression.player_id = 173
	MetaProgression.player_nickname = "Александр77"
	MetaProgression.nickname_custom = true
	MetaProgression.profile_loaded = true
	MetaProgression.sky_shards = 5000
	MetaProgression.matches_played = 128
	MetaProgression.novice = false

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))

	for _i in 3:
		await get_tree().process_frame
	await _run()


func _wait_live(deadline_usec: int) -> bool:
	while Time.get_ticks_usec() < deadline_usec:
		await get_tree().process_frame
		if String(game.get("state")) == "live":
			return true
	return false


func _run() -> void:
	phase = "load_main"
	var packed := load(MAIN_SCENE) as PackedScene
	if packed == null:
		push_error("store_shot: Main.tscn did not load")
		get_tree().quit(1)
		return
	game = packed.instantiate()
	add_child(game)

	var deadline := Time.get_ticks_usec() + 45_000_000
	while Time.get_ticks_usec() < deadline:
		await get_tree().process_frame
		if game.get("hud") != null and String(game.get("state")) == "select":
			break
	for _i in 10:
		await get_tree().process_frame

	phase = "start_match"
	var start_usec := Time.get_ticks_usec()
	game.call("start_match", HeroUnit.Cls.WARRIOR, 0)
	if not await _wait_live(start_usec + 90_000_000):
		push_error("store_shot: never reached live")
		get_tree().quit(1)
		return

	phase = "live"
	# Let the first frames settle (spawn VFX, camera) and the HUD fill in.
	await get_tree().create_timer(1.6).timeout

	phase = "stage"
	var player: Node3D = game.get("player")
	if player == null or not is_instance_valid(player):
		push_error("store_shot: no player")
		get_tree().quit(1)
		return
	var enemy: Node3D = _pick_enemy(player)
	if enemy == null:
		push_error("store_shot: no enemy")
		get_tree().quit(1)
		return

	var mid := Vector3(0.0, 0.76, 0.0)
	var cam := Camera3D.new()
	cam.name = "StoreShotCamera"
	cam.fov = 33.0
	add_child(cam)
	cam.global_position = mid + Vector3(1.2, 3.4, 7.8)
	cam.look_at(mid + Vector3(0.0, 1.15, 0.0), Vector3.UP)
	cam.current = true

	# Stage the clash at shot time so the wandering bot cannot drift away.
	_stage(player, enemy)
	await get_tree().create_timer(0.25).timeout
	_stage(player, enemy)

	# Fire the warrior ultimate so the shot carries a visible skill effect.
	player.set("attack_cd", 0.0)
	player.call("use_ability", 2, true)
	await get_tree().create_timer(0.12).timeout
	await _save("battle_t12")
	await get_tree().create_timer(0.12).timeout
	await _save("battle_t24")
	await get_tree().create_timer(0.18).timeout
	await _save("battle_t42")

	# A plain exchange: both heroes trade a hit with sparks and numbers.
	_stage(player, enemy)
	player.set("attack_cd", 0.0)
	player.call("_try_auto_attack", Vector3.ZERO)
	enemy.set("attack_cd", 0.0)
	enemy.call("_try_auto_attack", Vector3.ZERO)
	await get_tree().create_timer(0.1).timeout
	await _save("battle_hit")

	get_tree().quit(0)


func _pick_enemy(player: Node3D) -> Node3D:
	var best: Node3D = null
	var best_dist := 1e9
	for hero in (game.get("heroes") as Array):
		if hero == null or not is_instance_valid(hero):
			continue
		if bool(hero.get("is_player")):
			continue
		if int(hero.get("team")) == int(player.get("team")):
			continue
		if bool(hero.get("dead")):
			continue
		var d := player.global_position.distance_to((hero as Node3D).global_position)
		if d < best_dist:
			best_dist = d
			best = hero
	return best


func _face(hero: Node3D, target: Node3D) -> void:
	var direction := target.global_position - hero.global_position
	direction.y = 0.0
	if direction.length_squared() < 0.001:
		return
	hero.call("_face", direction, 1.0)
	var facing: Vector3 = hero.call("_facing_direction")
	var visual: Node3D = hero.get("visual")
	if visual != null and facing.dot(direction.normalized()) < 0.0:
		visual.rotation.y += PI


func _stage(player: Node3D, enemy: Node3D) -> void:
	var mid := Vector3(0.0, 0.76, 0.0)
	player.set("spawn_protection", 0.0)
	enemy.set("spawn_protection", 0.0)
	player.global_position = mid + Vector3(-0.85, 0.0, 0.75)
	enemy.global_position = mid + Vector3(0.85, 0.0, -0.75)
	player.velocity = Vector3.ZERO
	enemy.velocity = Vector3.ZERO
	_face(player, enemy)
	_face(enemy, player)


func _save(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := "%s/_raw_%s.png" % [OUT_DIR, shot_name]
	var error := image.save_png(ProjectSettings.globalize_path(path))
	print("STORE_SHOT=", ProjectSettings.globalize_path(path), " ", image.get_width(), "x", image.get_height(), " err=", error)

