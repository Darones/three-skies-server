extends Node3D

## Hand-fit QA for the generated legendary axe (item 17) and shop-card check.
## Runs alone, no PCK, no deploy. Candidate hand transforms are applied in
## memory so scripts/weapon_catalog.gd is not touched while a deploy is running.

const OUT_DIR := "user://ui_shots"
const ITEM_ID := 17
const WeaponCatalog = preload("res://scripts/weapon_catalog.gd")

var hero: HeroUnit

const CANDIDATES := [
	{"name": "a_current", "rot": Vector3(75.10, -37.40, 38.52), "offset": Vector3.ZERO, "roll": 0.0, "lean": 0.0},
	{"name": "b_z50", "rot": Vector3(75.10, -37.40, 50.0), "offset": Vector3.ZERO, "roll": 0.0, "lean": 0.0},
	{"name": "c_z60", "rot": Vector3(75.10, -37.40, 60.0), "offset": Vector3.ZERO, "roll": 0.0, "lean": 0.0},
	{"name": "d_z25", "rot": Vector3(75.10, -37.40, 25.0), "offset": Vector3.ZERO, "roll": 0.0, "lean": 0.0},
	{"name": "e_lean12", "rot": Vector3(75.10, -37.40, 38.52), "offset": Vector3.ZERO, "roll": 0.0, "lean": 12.0},
	{"name": "f_lean_m12", "rot": Vector3(75.10, -37.40, 38.52), "offset": Vector3.ZERO, "roll": 0.0, "lean": -12.0},
	{"name": "g_roll20_z50", "rot": Vector3(75.10, -37.40, 50.0), "offset": Vector3.ZERO, "roll": 20.0, "lean": 0.0},
]


func _ready() -> void:
	MetaProgression.unlocked_weapons.assign([ITEM_ID])
	MetaProgression.weapons_enabled = {"warrior": true, "mage": true, "fairy": true}
	MetaProgression.equipped_weapons = {"warrior": ITEM_ID, "mage": 0, "fairy": 0}
	MetaProgression.equipped_skins = {"warrior": 0, "mage": 0, "fairy": 0}

	_build_stage()
	hero = HeroUnit.new()
	add_child(hero)
	hero.setup(null, 0, 0, true)
	hero.preview_mode = true
	hero.set_physics_process(false)
	hero.position = Vector3.ZERO
	hero.visual.rotation.y = PI
	for i in 8:
		await get_tree().process_frame
	hero.pose_preview_idle()
	for i in 4:
		await get_tree().process_frame

	DisplayServer.window_set_size(Vector2i(1280, 900))
	for i in 3:
		await get_tree().process_frame

	_report_weapon()
	var bone := _hand_bone()
	print("HAND_BONE ", bone.get("origin", Vector3.ZERO))

	for candidate in CANDIDATES:
		hero.weapon_rotation_offset = candidate["rot"]
		hero.weapon_world_offset = candidate["offset"]
		hero.weapon_roll = float(candidate["roll"])
		hero.weapon_lean = float(candidate["lean"])
		hero.weapon_base_scale = 1.0
		hero._update_weapon_transform()
		for i in 3:
			await get_tree().process_frame
		var tag := String(candidate["name"])
		var at: Vector3 = bone.get("origin", Vector3(0.8, 1.0, 0.0))
		await _shot("axe17b_%s_idle" % tag, Vector3(0.0, 1.45, 4.9), Vector3(0.0, 1.15, 0.0), 40.0)
		_play_clip(["2H_Melee_Idle"])
		for i in 3:
			await get_tree().process_frame
		await _shot("axe17b_%s_combat" % tag, Vector3(0.0, 1.45, 4.9), Vector3(0.0, 1.15, 0.0), 40.0)
		await _shot("axe17b_%s_back" % tag, Vector3(0.0, 1.55, -4.6), Vector3(0.0, 1.05, 0.0), 42.0)
		await _shot("axe17b_%s_hand" % tag, at + Vector3(0.75, 0.35, 1.25), at, 34.0)
		print("CANDIDATE ", tag, " rot=", candidate["rot"], " roll=", candidate["roll"], " lean=", candidate["lean"])
		hero.pose_preview_idle()
		for i in 2:
			await get_tree().process_frame

	print("AXE17_HAND_PROBE_DONE")
	get_tree().quit()


func _report_weapon() -> void:
	var item := WeaponCatalog.get_item(ITEM_ID)
	print("CATALOG17 name=", item.get("name"), " price=", item.get("price"),
		" class=", item.get("class"), " model=", item.get("model"), " icon=", item.get("icon"))
	var weapon = hero.weapon_instance
	print("WEAPON_INSTANCE ", weapon)
	if weapon == null:
		return
	var meshes := weapon.find_children("*", "MeshInstance3D", true, false)
	print("WEAPON_MESHES ", meshes.size())
	for node in meshes:
		var mesh := node as MeshInstance3D
		var aabb := mesh.get_aabb()
		print("MESH ", mesh.name, " aabb=", aabb, " materials=", mesh.mesh.get_surface_count(),
			" mat0=", mesh.mesh.surface_get_material(0))
	var total := AABB()
	var first := true
	for node in meshes:
		var aabb: AABB = (node as MeshInstance3D).get_aabb()
		if first:
			total = aabb
			first = false
		else:
			total = total.merge(aabb)
	print("WEAPON_LOCAL_AABB ", total, " size=", total.size)


func _play_clip(names: Array) -> void:
	if hero.anim_player == null:
		print("NO_ANIM_PLAYER")
		return
	print("ANIM_CLIPS ", hero.anim_player.get_animation_list())
	for clip in names:
		if hero.anim_player.has_animation(clip):
			hero.anim_player.play(clip)
			hero.anim_player.seek(0.45, true)
			hero.anim_player.pause()
			print("PLAYING ", clip)
			return


func _hand_bone() -> Dictionary:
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


func _shot(name: String, camera_pos: Vector3, look_at: Vector3, fov: float) -> void:
	var camera := Camera3D.new()
	camera.position = camera_pos
	camera.fov = fov
	add_child(camera)
	camera.look_at_from_position(camera_pos, look_at, Vector3.UP)
	camera.current = true
	for i in 2:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var image := get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [OUT_DIR, name]
	var error := image.save_png(path)
	if error != OK:
		print("SHOT_FAIL ", name, " ", error)
	else:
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
