extends Node3D

## Hand-fit pass for the two generated legendary weapons (ids 14, 15).
## Places a warrior and a mage side by side with the new weapon equipped and
## saves full-body + hand close-ups. Values come straight from WeaponCatalog,
## so the shots prove exactly what the shop item will look like in a match.

const HERO_CLASSES := [0, 1]
const WEAPON_IDS := [14, 15]
const OUT_DIR := "user://ui_shots"


func _ready() -> void:
	MetaProgression.unlocked_weapons.assign([14, 15])
	MetaProgression.weapons_enabled = {"warrior": true, "mage": true, "fairy": true}
	MetaProgression.equipped_weapons = {"warrior": 14, "mage": 15, "fairy": 0}
	MetaProgression.equipped_skins = {"warrior": 0, "mage": 0, "fairy": 0}
	_build_stage()
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var xs := [-1.4, 1.4]
	for i in HERO_CLASSES.size():
		var hero := HeroUnit.new()
		add_child(hero)
		hero.setup(null, HERO_CLASSES[i], 0, true)
		hero.preview_mode = true
		hero.set_physics_process(false)
		hero.position = Vector3(xs[i], 0.0, 0.0)
		hero.visual.rotation.y = PI
	for i in 6:
		await get_tree().process_frame
	for child in get_children():
		if child is HeroUnit:
			(child as HeroUnit).pose_preview_idle()
	for i in 3:
		await get_tree().process_frame
	DisplayServer.window_set_size(Vector2i(1600, 900))
	for i in 3:
		await get_tree().process_frame
	await _shot("legend_hand_pair", Vector3(0.0, 1.45, 4.9), Vector3(0.0, 1.15, 0.0), 40.0, Vector3.UP)
	for i in HERO_CLASSES.size():
		var bone := _hand_bone(xs[i])
		if bone.is_empty():
			continue
		var tag := "warrior" if HERO_CLASSES[i] == 0 else "mage"
		var at: Vector3 = bone["origin"]
		await _shot("legend_hand_%s_grip" % tag, at + Vector3(0.75, 0.35, 1.25), at, 34.0, Vector3.UP)
		await _shot("legend_hand_%s_front" % tag, at + Vector3(0.0, 0.25, 1.9), at + Vector3(0.0, 0.35, 0.0), 38.0, Vector3.UP)
		await _shot("legend_hand_%s_macro_front" % tag, at + Vector3(0.0, 0.08, 0.75), at, 30.0, Vector3.UP)
		await _shot("legend_hand_%s_macro_side" % tag, at + Vector3(0.85, 0.08, 0.0), at, 30.0, Vector3.UP)
		await _shot("legend_hand_%s_macro_top" % tag, at + Vector3(0.0, 0.85, 0.01), at, 30.0, Vector3.BACK)
	print("LEGEND_HAND_PROBE_DONE")
	get_tree().quit()


func _hand_bone(x: float) -> Dictionary:
	for child in get_children():
		if not (child is HeroUnit):
			continue
		var hero := child as HeroUnit
		if absf(hero.position.x - x) > 0.01:
			continue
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
	get_viewport().get_texture().get_image().save_png(path)
	print("SHOT ", path)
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
