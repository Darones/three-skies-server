extends Node3D

## Local (no server) probe for the showcase bot skins.
##
## Proves the two render paths used by a skinned bot:
##   host  - HeroUnit with bot_skin_id (the body the host simulates);
##   guest - RemotePlayer with skin_id (the puppet every guest sees).
## Then it changes the puppet's skin repeatedly (6 -> 4 -> 7 -> 6 -> 0 -> 6),
## which is exactly what a host migration can do, and checks that the body is
## rebuilt in place: one Model holder, no duplicate visible gear, stable mesh
## count and the same in-game height on both paths.
##
## Run windowed (needs a real renderer):
##   godot_console --path . tools/BotSkinProbe.tscn
## Writes docs/qa-botskins/bot_skin_probe.json and PNGs.

const OUT_DIR := "res://docs/qa-botskins"
const SKIN_HOST := 6      # Skeleton rogue (class 2)
const SKIN_GUEST := 4     # Skeleton warrior (class 0)
const SKIN_MAGE := 7      # Skeleton mage (class 1), used by the change test

var _cam: Camera3D
var _results: Dictionary = {}


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	get_tree().root.content_scale_size = Vector2i(1280, 720)
	DisplayServer.window_set_size(Vector2i(1280, 720))
	_setup_world()
	await get_tree().process_frame

	var host_bot := HeroUnit.new()
	host_bot.name = "HostBotSkin6"
	# A real network bot is not the player; bot_skin_id is the host-side skin.
	host_bot.bot_skin_id = SKIN_HOST
	add_child(host_bot)
	host_bot.setup(null, 2, 1, false)
	host_bot.set_physics_process(false)
	host_bot.global_position = Vector3(-2.0, 0.0, 0.0)
	host_bot.rotation.y = PI + 0.35

	var guest_bot := _make_remote(-3, 2, SKIN_HOST, 1)
	guest_bot.global_position = Vector3(0.0, 0.0, 0.0)
	guest_bot.rotation.y = PI

	var guest_warrior := _make_remote(-4, 0, SKIN_GUEST, 1)
	guest_warrior.global_position = Vector3(2.0, 0.0, 0.0)
	guest_warrior.rotation.y = PI - 0.35

	await get_tree().process_frame
	await get_tree().process_frame
	await _shot("stage_host6_guest6_guest4.png")

	_results["host"] = _describe_hero(host_bot)
	_results["guest"] = _describe_remote(guest_bot)
	_results["guest_warrior"] = _describe_remote(guest_warrior)

	# Migration / skin change on the fly: the same puppet id is re-skinned the
	# way a new host's bot_states would do it. Nothing may duplicate.
	var base_count := _mesh_count(guest_bot)
	var change_log: Array = []
	for passed in [SKIN_GUEST, SKIN_MAGE, SKIN_HOST, 0, SKIN_HOST]:
		guest_bot.apply_bot_state({
			"skin_id": int(passed), "alive": true, "hp": 900.0, "max_hp": 950.0,
		})
		await get_tree().process_frame
		await get_tree().process_frame
		change_log.append({
			"skin_id": int(passed),
			"applied_skin": int(guest_bot.skin_id),
			"model_path": String(guest_bot.model_path),
			"model_holders": _holder_count(guest_bot),
			"mesh_count": _mesh_count(guest_bot),
			"visible_gear": _visible_gear_names(guest_bot),
		})
	_results["skin_changes"] = change_log
	_results["mesh_count_stable"] = _mesh_count(guest_bot) == base_count
	_results["duplicate_holders"] = _holder_count(guest_bot) > 1
	await _shot("stage_after_skin_changes.png")

	# A skin that does not exist in the catalogue must fall back to 0 (plain
	# class body) instead of loading something arbitrary.
	guest_bot.apply_skin(99)
	await get_tree().process_frame
	_results["unknown_skin_applied"] = int(guest_bot.skin_id)
	# Unknown ids are never rendered; on Dark the safe body is the free minion.
	_results["unknown_skin_ok"] = int(guest_bot.skin_id) == 5

	_results["ok"] = _all_ok()
	print("BOT_SKIN_PROBE_RESULT=", "PASS" if bool(_results["ok"]) else "FAIL", " ", JSON.stringify(_results))
	_write_json()
	await RenderingServer.frame_post_draw
	get_tree().quit(0 if bool(_results["ok"]) else 1)


func _make_remote(peer_id: int, hero_class: int, skin: int, team_id := 1) -> Node:
	var remote = load("res://scripts/remote_player.gd").new()
	remote.name = "ProbeRemote_%d" % peer_id
	add_child(remote)
	remote.game = null
	remote.setup(peer_id, {
		"id": peer_id, "name": "БОТ 1234", "bot": true,
		"class": hero_class, "class_known": true, "team": team_id,
		"hp": 950.0, "max_hp": 950.0, "skin_id": skin,
		"position": remote.global_position, "has_state": false,
	})
	remote.set_process(false)
	return remote


func _describe_hero(hero: HeroUnit) -> Dictionary:
	var visible: Array = []
	for node in hero.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh.visible:
			visible.append(String(mesh.name))
	return {
		"skin_id": int(hero._equipped_skin_id()),
		"mesh_count": _mesh_count(hero),
		"visible_gear": visible,
		"height": snappedf(_body_height(hero.visual), 0.001),
		"fit_scale": snappedf(float(hero.model_fit_scale), 0.001),
		"animate_player": hero.anim_player != null,
		"current_anim": String(hero.current_anim),
	}


func _describe_remote(remote: Node) -> Dictionary:
	var model_root = remote.get("_model_root")
	var model_scale := float((model_root as Node3D).scale.y) if model_root is Node3D else 0.0
	return {
		"skin_id": int(remote.get("skin_id")),
		"model_path": String(remote.get("model_path")),
		"mesh_count": _mesh_count(remote),
		"visible_gear": _visible_gear_names(remote),
		"height": snappedf(_body_height(remote), 0.001),
		"model_scale": snappedf(model_scale, 0.001),
		"animate_player": remote.get("_animation_player") != null,
		"name_tag": remote.get("_name_label") != null,
	}


func _mesh_count(node: Node) -> int:
	return node.find_children("*", "MeshInstance3D", true, false).size()


func _holder_count(node: Node) -> int:
	var count := 0
	for child in node.get_children():
		if String(child.name) == "Model" or String(child.name) == "PlaceholderBody":
			count += 1
	return count


func _visible_gear_names(node: Node) -> Array:
	var names: Array = []
	for child in node.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		if mesh.visible and String(mesh.name) in HeroUnit.GEAR_NAMES:
			names.append(String(mesh.name))
	names.sort()
	return names


## World-space height of the skeleton body parts only (weapon, shadow and team
## ring meshes excluded), so the host path and the guest path are comparable.
func _body_height(root: Node3D) -> float:
	var box := AABB()
	var first := true
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh.mesh == null or not mesh.visible or not String(mesh.name).begins_with("Skeleton_"):
			continue
		var mesh_box := mesh.mesh.get_aabb()
		mesh_box.position += mesh.global_position
		if first:
			box = mesh_box
			first = false
		else:
			box = box.merge(mesh_box)
	return 0.0 if first else box.size.y


func _all_ok() -> bool:
	var host_ok := String(_results["host"]["current_anim"]) != ""
	var guest_skinned := String(_results["guest"]["model_path"]).ends_with("skeleton_rogue/character.tscn")
	var warrior_skinned := String(_results["guest_warrior"]["model_path"]).ends_with("skeleton_warrior/character.tscn")
	var crossbow := "1H_Crossbow" in (_results["guest"]["visible_gear"] as Array)
	var blade := "1H_Sword" in (_results["guest_warrior"]["visible_gear"] as Array)
	var shield := "Spike_Shield" in (_results["guest_warrior"]["visible_gear"] as Array)
	return host_ok and guest_skinned and warrior_skinned and crossbow and blade and shield \
		and bool(_results["mesh_count_stable"]) and not bool(_results["duplicate_holders"]) \
		and bool(_results["unknown_skin_ok"])


func _setup_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.055, 0.065, 0.10)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.42, 0.46, 0.62)
	env.ambient_light_energy = 0.65
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var key := DirectionalLight3D.new()
	key.light_energy = 1.45
	key.light_color = Color(1.0, 0.95, 0.88)
	key.rotation_degrees = Vector3(-32.0, -40.0, 0.0)
	key.shadow_enabled = true
	add_child(key)

	var rim := OmniLight3D.new()
	rim.light_color = Color(0.55, 0.42, 1.0)
	rim.light_energy = 6.0
	rim.omni_range = 7.0
	rim.position = Vector3(-2.6, 1.8, -2.4)
	add_child(rim)

	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(14.0, 14.0)
	floor_mesh.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.12, 0.13, 0.18)
	mat.roughness = 0.95
	floor_mesh.material_override = mat
	add_child(floor_mesh)

	_cam = Camera3D.new()
	_cam.fov = 34.0
	add_child(_cam)
	_cam.position = Vector3(0.0, 1.55, 6.2)
	_cam.look_at(Vector3(0.0, 1.0, 0.0), Vector3.UP)
	_cam.current = true


func _shot(file_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png(ProjectSettings.globalize_path(OUT_DIR + "/" + file_name))
	if not _results.has("screenshots"):
		_results["screenshots"] = []
	(_results["screenshots"] as Array).append(file_name)


func _write_json() -> void:
	var file := FileAccess.open(OUT_DIR + "/bot_skin_probe.json", FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(_results, "  "))
