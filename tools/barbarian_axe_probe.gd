extends Node3D

## In-hand proof for the barbarian axe (id 16): warrior with the real
## WeaponCatalog hand attachment, full body + hand close-up, then the lobby
## wardrobe screen with the same item equipped.

const OUT_DIR := "user://ui_shots"
const WEAPON_ID := 16


func _ready() -> void:
	MetaProgression.unlocked_weapons.assign([1, 4, 7, 14, 16])
	MetaProgression.weapons_enabled = {"warrior": true, "mage": true, "fairy": true}
	MetaProgression.equipped_weapons = {"warrior": WEAPON_ID, "mage": 0, "fairy": 0}
	MetaProgression.equipped_skins = {"warrior": 0, "mage": 0, "fairy": 0}
	_build_stage()
	DirAccess.make_dir_recursive_absolute(OUT_DIR)

	var hero := HeroUnit.new()
	add_child(hero)
	hero.setup(null, HeroUnit.Cls.WARRIOR, 0, true)
	hero.preview_mode = true
	hero.set_physics_process(false)
	hero.position = Vector3.ZERO
	hero.visual.rotation.y = PI
	for i in 6:
		await get_tree().process_frame
	hero.pose_preview_idle()
	for i in 3:
		await get_tree().process_frame
	DisplayServer.window_set_size(Vector2i(1200, 900))
	for i in 3:
		await get_tree().process_frame

	var weapon = hero.get("weapon_instance")
	print("AXE_INSTANCE ", weapon.name if weapon != null else "<none>",
		" children=", weapon.get_child_count() if weapon != null else -1)
	await _shot("barbarian_axe_hand_full", Vector3(0.55, 1.55, 4.6), Vector3(0.0, 1.2, 0.0), 38.0, Vector3.UP)
	var bone := _hand_bone(hero)
	if not bone.is_empty():
		var at: Vector3 = bone["origin"]
		await _shot("barbarian_axe_hand_close", at + Vector3(0.6, 0.25, 1.1), at + Vector3(0.0, 0.35, 0.0), 34.0, Vector3.UP)
		await _shot("barbarian_axe_hand_side", at + Vector3(1.1, 0.15, 0.35), at + Vector3(0.0, 0.3, 0.0), 34.0, Vector3.UP)

	# Lobby wardrobe with the same weapon.
	hero.queue_free()
	NetworkClient.api_base_url = "http://127.0.0.1:9"
	MetaProgression.player_id = 424242
	MetaProgression.player_nickname = "Александр77"
	MetaProgression.nickname_custom = true
	MetaProgression.profile_loaded = true
	MetaProgression.sky_shards = 195321
	MetaProgression.matches_played = 128
	MetaProgression.novice = false
	MetaProgression.char_levels = {"warrior": 7, "mage": 5, "fairy": 4}
	MetaProgression.unlocked_weapons.assign([1, 2, 3, 4, 5, 6, 7, 8, 9, 14, 15, 16, 101, 102])
	MetaProgression.equipped_weapons = {"warrior": WEAPON_ID, "mage": 15, "fairy": 5}
	var lobby := (load("res://scenes/Lobby.tscn") as PackedScene).instantiate() as Control
	add_child(lobby)
	for i in 20:
		await get_tree().process_frame
	lobby.set("selected_class", 0)
	lobby.call("_refresh_selection")
	if lobby.has_method("_refresh_hero_preview"):
		lobby.call("_refresh_hero_preview")
	for i in 3:
		await get_tree().process_frame
	lobby.call("_open_player_menu")
	for i in 8:
		await get_tree().process_frame
	await _shot("barbarian_axe_lobby_16", Vector3(0.55, 1.55, 4.6), Vector3(0.0, 1.2, 0.0), 38.0, Vector3.UP)
	var preview = lobby.get("preview_hero")
	if preview != null:
		var preview_weapon = preview.get("weapon_instance")
		print("LOBBY_AXE ", preview_weapon.name if preview_weapon != null else "<none>")
	print("BARBARIAN_AXE_PROBE_DONE")
	get_tree().quit()


func _hand_bone(hero: HeroUnit) -> Dictionary:
	var skeleton := _find_skeleton(hero)
	if skeleton == null:
		return {}
	for i in range(skeleton.get_bone_count()):
		if String(skeleton.get_bone_name(i)) == "handslot.r":
			var world := skeleton.global_transform * skeleton.get_bone_global_pose(i)
			return {"origin": world.origin, "basis": world.basis}
	return {}


func _find_skeleton(node: Node) -> Skeleton3D:
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var current: Node = stack.pop_back()
		if current is Skeleton3D:
			return current as Skeleton3D
		for child in current.get_children():
			stack.append(child)
	return null


func _shot(name: String, camera_pos: Vector3, look_at: Vector3, fov: float, up: Vector3) -> void:
	DisplayServer.window_set_size(Vector2i(1200, 900))
	for i in 2:
		await get_tree().process_frame
	var camera := Camera3D.new()
	camera.position = camera_pos
	camera.fov = fov
	add_child(camera)
	camera.look_at_from_position(camera_pos, look_at, up)
	camera.current = true
	for i in 2:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var path := "%s/%s.png" % [OUT_DIR, name]
	var image := get_viewport().get_texture().get_image()
	image.save_png(path)
	print("SHOT ", path, " ", image.get_size())
	camera.queue_free()


func _build_stage() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.05, 0.07, 0.11)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.55, 0.65, 0.85)
	environment.ambient_light_energy = 0.6
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.94, 0.82)
	sun.light_energy = 1.7
	sun.rotation_degrees = Vector3(-48.0, -35.0, 0.0)
	sun.shadow_enabled = true
	add_child(sun)

	var rim := DirectionalLight3D.new()
	rim.light_color = Color(0.45, 0.7, 1.0)
	rim.light_energy = 0.9
	rim.rotation_degrees = Vector3(-25.0, 145.0, 0.0)
	add_child(rim)

	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(20.0, 20.0)
	ground.mesh = plane
	var ground_material := StandardMaterial3D.new()
	ground_material.albedo_color = Color(0.11, 0.13, 0.18)
	ground_material.roughness = 0.92
	ground.material_override = ground_material
	add_child(ground)
