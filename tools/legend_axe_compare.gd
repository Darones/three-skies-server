extends Node3D

## Compares the hand fit of the three warrior shop weapons (14 sword, 16 axe,
## 17 legendary axe) in the same idle and 2H_Melee_Idle poses. Read-only with
## respect to the catalogue and server.

const OUT_DIR := "user://ui_shots"
const WeaponCatalog = preload("res://scripts/weapon_catalog.gd")

var hero: HeroUnit


func _ready() -> void:
	MetaProgression.unlocked_weapons.assign([14, 16, 17])
	MetaProgression.weapons_enabled = {"warrior": true, "mage": true, "fairy": true}
	MetaProgression.equipped_skins = {"warrior": 0, "mage": 0, "fairy": 0}
	_build_stage()
	hero = HeroUnit.new()
	add_child(hero)
	hero.setup(null, 0, 0, true)
	hero.preview_mode = true
	hero.set_physics_process(false)
	hero.visual.rotation.y = PI
	DisplayServer.window_set_size(Vector2i(1000, 900))
	for i in 8:
		await get_tree().process_frame

	for item_id in [14, 16, 17]:
		var item := WeaponCatalog.get_item(item_id)
		print("COMPARE ", item_id, " ", item.get("name"), " rot=", item.get("rotation"),
			" roll=", item.get("roll"), " lean=", item.get("lean"))
		MetaProgression.equipped_weapons = {"warrior": item_id, "mage": 0, "fairy": 0}
		hero.refresh_equipped_gear()
		for i in 5:
			await get_tree().process_frame
		await _shot("axe_cmp_%d_idle_front" % item_id, Vector3(0.0, 1.45, 4.9), Vector3(0.0, 1.15, 0.0), 40.0)
		await _shot("axe_cmp_%d_idle_side" % item_id, Vector3(3.2, 1.5, 1.6), Vector3(0.0, 1.1, 0.0), 40.0)
		_play("2H_Melee_Idle")
		for i in 4:
			await get_tree().process_frame
		await _shot("axe_cmp_%d_combat_front" % item_id, Vector3(0.0, 1.45, 4.9), Vector3(0.0, 1.15, 0.0), 40.0)
		await _shot("axe_cmp_%d_combat_back" % item_id, Vector3(0.0, 1.55, -4.6), Vector3(0.0, 1.05, 0.0), 42.0)
		await _shot("axe_cmp_%d_combat_side" % item_id, Vector3(3.2, 1.55, 1.6), Vector3(0.0, 1.05, 0.0), 42.0)
	print("AXE_COMPARE_DONE")
	get_tree().quit()


func _play(clip: String) -> void:
	if hero.anim_player == null:
		return
	if hero.anim_player.has_animation(clip):
		hero.anim_player.play(clip)
		hero.anim_player.seek(0.45, true)
		hero.anim_player.pause()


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
	print("SHOT ", path, " ", image.get_size(), " err=", error)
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
