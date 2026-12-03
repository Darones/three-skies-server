extends Node3D

## Gear fit probe (fix/skel-gear): stages every catalogue weapon and shield on
## the skin it is sold for, through the real HeroUnit gear pipeline, and writes
## one close-up per item plus a contact sheet. Prints the grip gap (mesh vs hand
## bone) and the head overlap in metres.
##
##   godot_console --path . tools/GearFitProbe.tscn

const OUT_DIR := "res://docs/qa-skelgear/fit"
const WeaponCatalog = preload("res://scripts/weapon_catalog.gd")
const SkinCatalog = preload("res://scripts/skin_catalog.gd")

var _cam: Camera3D
var _results: Array = []
var failures := 0


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	get_tree().root.content_scale_size = Vector2i(1280, 720)
	DisplayServer.window_set_size(Vector2i(1280, 720))
	_setup_world()
	for item_id in WeaponCatalog.ORDER:
		await _probe_item(int(item_id))
	_write_sheet()
	print("GEAR_FIT_FAILURES=%d" % failures)
	print("GEAR_FIT_DONE")
	get_tree().quit(1 if failures > 0 else 0)


func _setup_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.05, 0.055, 0.08)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.6, 0.75)
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var key := DirectionalLight3D.new()
	key.light_energy = 1.5
	key.rotation_degrees = Vector3(-35.0, -35.0, 0.0)
	key.shadow_enabled = true
	add_child(key)
	var fill := OmniLight3D.new()
	fill.light_energy = 2.0
	fill.omni_range = 6.0
	fill.position = Vector3(1.6, 1.6, 1.6)
	add_child(fill)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(8.0, 8.0)
	floor_mesh.mesh = plane
	add_child(floor_mesh)
	_cam = Camera3D.new()
	_cam.fov = 32.0
	add_child(_cam)
	_cam.position = Vector3(-1.7, 1.7, -4.2)
	_cam.look_at(Vector3(0.0, 1.0, 0.0), Vector3.UP)
	_cam.current = true


func _probe_item(item_id: int) -> void:
	var item := WeaponCatalog.get_item(item_id)
	var hero_class := int(item.get("class", 0))
	var skins: Array = item.get("skins", [])
	var skin_id := int(skins[0]) if not skins.is_empty() else 0
	var key := str(skin_id)
	var character_key := String(WeaponCatalog.CLASS_KEYS[hero_class])
	MetaProgression.equipped_skins[character_key] = skin_id
	MetaProgression.equipped_weapons[character_key] = 0
	MetaProgression.equipped_shields[character_key] = 0
	if not item_id in MetaProgression.unlocked_weapons:
		MetaProgression.unlocked_weapons.append(item_id)
	if WeaponCatalog.is_shield(item_id):
		MetaProgression.equipped_shields[character_key] = item_id
	else:
		MetaProgression.equipped_weapons[character_key] = item_id

	var hero := HeroUnit.new()
	add_child(hero)
	hero.is_player = true
	hero.game = self
	hero.team = 1 if SkinCatalog.side_of(skin_id) == SkinCatalog.SIDE_DARK else 0
	hero.setup(null, hero_class, hero.team, true)
	hero.set_physics_process(false)
	hero.set_preview_mode(true)
	hero.global_position = Vector3.ZERO
	hero.rotation.y = PI
	for i in 10:
		await get_tree().process_frame

	var external := hero.get("external_gear") as Array
	var entry: Dictionary = {}
	for candidate in external:
		var candidate_entry: Dictionary = candidate
		if bool(candidate_entry.get("weapon", false)) == (not WeaponCatalog.is_shield(item_id)):
			entry = candidate_entry
			break
	var instance := entry.get("instance") as Node3D
	var skeleton := entry.get("skeleton") as Skeleton3D
	var bone_index := int(entry.get("bone_index", -1))
	var gap := -1.0
	var head_gap := -1.0
	if instance != null and skeleton != null and bone_index >= 0:
		var hand := (skeleton.global_transform * skeleton.get_bone_global_pose(bone_index)).origin
		var box: AABB = instance.global_transform * (instance as MeshInstance3D).mesh.get_aabb()
		gap = _gap(hand, box)
		var head := skeleton.find_bone("head")
		if head >= 0:
			var head_point := (skeleton.global_transform * skeleton.get_bone_global_pose(head)).origin
			head_gap = _gap(head_point, box)
	var ok := instance != null and gap <= 0.30
	if not ok:
		failures += 1
	print("FIT id=%d kind=%s class=%d skin=%d model=%s visible=%s gap=%.3f head=%.3f ok=%s" % [
		item_id, String(item.get("kind", "")), hero_class, skin_id,
		String(hero.model_path).get_file(), str(instance != null and instance.is_visible_in_tree()),
		gap, head_gap, str(ok)])
	_results.append({
		"id": item_id, "name": String(item.get("name", "")), "kind": String(item.get("kind", "")),
		"class": hero_class, "skin": skin_id, "model": String(hero.model_path),
		"gap": snappedf(gap, 0.001), "head": snappedf(head_gap, 0.001), "ok": ok,
	})
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png(ProjectSettings.globalize_path("%s/%d_%s.png" % [OUT_DIR, item_id, key]))
	hero.queue_free()
	await get_tree().process_frame


func _gap(point: Vector3, box: AABB) -> float:
	var clamped := Vector3(
		clampf(point.x, box.position.x, box.position.x + box.size.x),
		clampf(point.y, box.position.y, box.position.y + box.size.y),
		clampf(point.z, box.position.z, box.position.z + box.size.z)
	)
	return clamped.distance_to(point)


func _write_sheet() -> void:
	var f := FileAccess.open(OUT_DIR + "/results.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_results, "\t"))
		f.close()
	print("wrote ", OUT_DIR, "/results.json")
