extends Node3D

## Skin scale probe: measures the body AABB (weapons / bone-attached gear
## excluded) of every hero variant through the real in-game pipeline, for both
## the local HeroUnit and the RemotePlayer puppet, and prints a table.
##
## Run headless for the numbers:
##   godot_console --headless --path . tools/SkinScaleProbe.tscn
##
## The probe exits 1 when any body height deviates more than TOLERANCE from the
## base warrior, or when a local hero and its remote twin differ by more than
## TOLERANCE (the guest must never see a different size).

const HERO_UNIT := preload("res://tools/skin_scale_hero_unit.gd")
const REMOTE_PLAYER := preload("res://scripts/remote_player.gd")
const SkinCatalog := preload("res://scripts/skin_catalog.gd")

const TOLERANCE := 0.02
const REFERENCE := "warrior"

# Base classes then every catalogue skin, in catalogue order.
const VARIANTS := [
	{"key": "warrior", "class": 0, "skin": 0, "title": "Воин (база)"},
	{"key": "mage", "class": 1, "skin": 0, "title": "Маг (база)"},
	{"key": "fairy", "class": 2, "skin": 0, "title": "Лучник (база)"},
	{"key": "skin1", "class": 0, "skin": 1, "title": "Скин 1 · Варвар"},
	{"key": "skin2", "class": 2, "skin": 2, "title": "Скин 2 · Охотница"},
	{"key": "skin3", "class": 2, "skin": 3, "title": "Скин 3 · Рейнджер"},
	{"key": "skin4", "class": 0, "skin": 4, "title": "Скин 4 · Скелет-воин"},
	{"key": "skin5", "class": 0, "skin": 5, "title": "Скин 5 · Скелет-миньон"},
	{"key": "skin6", "class": 2, "skin": 6, "title": "Скин 6 · Скелет-разбойник"},
	{"key": "skin7", "class": 1, "skin": 7, "title": "Скин 7 · Скелет-маг"},
]

var results: Array = []
var failures := 0


func _ready() -> void:
	_setup_world()
	for variant in VARIANTS:
		await _measure_variant(variant)
	_report()
	get_tree().quit(1 if failures > 0 else 0)


func _setup_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.055, 0.065, 0.10)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.42, 0.46, 0.62)
	env.ambient_light_energy = 0.65
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)


func _measure_variant(variant: Dictionary) -> void:
	var key := String(variant["key"])
	var hero_class := int(variant["class"])
	var skin_id := int(variant["skin"])
	var record := {
		"key": key,
		"title": String(variant["title"]),
		"class": hero_class,
		"skin": skin_id,
	}

	# --- local hero (HeroUnit, the body the player controls) ---
	var hero: Node3D = HERO_UNIT.new()
	hero.forced_skin_id = skin_id
	add_child(hero)
	hero.setup(null, hero_class, 0, false)
	hero.set_physics_process(false)
	hero.set_process(false)
	await _settle()
	var hero_body := _body_aabb(hero, "Visual/Model")
	var hero_full := _body_aabb(hero, "Visual/Model", true)
	record["local"] = _entry(hero, hero)
	record["local"]["body"] = _box(hero_body)
	record["local"]["full"] = _box(hero_full)
	record["local"]["fit_scale"] = snappedf(float(hero.get("model_fit_scale")), 0.0001)
	record["local"]["capsule"] = _capsule(hero)
	hero.queue_free()

	# --- remote puppet (RemotePlayer, what guests render for this hero) ---
	var remote: Node3D = REMOTE_PLAYER.new()
	add_child(remote)
	remote.setup(201, {
		"name": "ScaleProbe",
		"class": hero_class,
		"class_known": true,
		"team": 0,
		"bot": true,
		"skin_id": skin_id,
		"alive": true,
	})
	remote.set_physics_process(false)
	remote.set_process(false)
	await _settle()
	var remote_body := _body_aabb(remote, "Model")
	var remote_full := _body_aabb(remote, "Model", true)
	record["remote"] = _entry(remote, remote)
	record["remote"]["body"] = _box(remote_body)
	record["remote"]["full"] = _box(remote_full)
	record["remote"]["model_path"] = String(remote.get("model_path"))
	remote.queue_free()
	await get_tree().process_frame

	record["skin_name"] = String(SkinCatalog.get_item(skin_id).get("name", "")) if skin_id > 0 else ""
	record["height"] = snappedf(float(record["local"]["body"][0]), 0.0001)
	record["remote_height"] = snappedf(float(record["remote"]["body"][0]), 0.0001)
	results.append(record)
	get_tree().process_frame


func _entry(node: Node3D, _owner_node: Node3D) -> Dictionary:
	return {
		"node": String(node.name),
		"origin_y": snappedf(node.global_position.y, 0.0001),
	}


func _settle() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame


## World-space AABB of the body: every MeshInstance3D under `path` except the
## ones parented to a BoneAttachment3D (weapons, shields, staffs). Those follow
## the skeleton and must never decide how tall the body is.
func _body_aabb(root: Node3D, path: String, include_gear := false) -> AABB:
	var holder := root.get_node_or_null(path) as Node3D
	if holder == null:
		return AABB()
	var result := AABB()
	var first := true
	for child in holder.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		if not include_gear and _is_bone_attachment_mesh(mi):
			continue
		var box := mi.global_transform * mi.mesh.get_aabb()
		if first:
			result = box
			first = false
		else:
			result = result.merge(box)
	return result


func _is_bone_attachment_mesh(node: Node) -> bool:
	var parent := node.get_parent()
	while parent != null:
		if parent is BoneAttachment3D:
			return true
		parent = parent.get_parent()
	return false


func _capsule(root: Node3D) -> Dictionary:
	var col := root.get_node_or_null("Collision") as CollisionShape3D
	if col == null or col.shape == null:
		return {}
	var shape := col.shape as CapsuleShape3D
	if shape == null:
		return {}
	return {"radius": shape.radius, "height": shape.height, "y": col.position.y}


func _box(box: AABB) -> Array:
	return [
		snappedf(box.size.y, 0.0001),
		snappedf(box.position.y, 0.0001),
		snappedf(box.position.y + box.size.y, 0.0001),
		snappedf(box.size.x, 0.0001),
		snappedf(box.size.z, 0.0001),
	]


func _report() -> void:
	var reference := 0.0
	for record in results:
		if String(record["key"]) == REFERENCE:
			reference = float(record["height"])
	print("")
	print("SKIN_SCALE reference=%s height=%.3f m tolerance=%.3f m" % [REFERENCE, reference, TOLERANCE])
	print("%-9s %-26s %-8s %-8s %-8s %-8s %-8s" % [
		"key", "title", "local", "remote", "delta", "feet", "scale"])
	for record in results:
		var height := float(record["height"])
		var remote_height := float(record["remote_height"])
		var delta := height - reference
		var feet := float(record["local"]["body"][1]) - float(record["local"]["origin_y"])
		var ok := absf(delta) <= TOLERANCE and absf(remote_height - reference) <= TOLERANCE
		if not ok:
			failures += 1
		print("%-9s %-26s %-8.3f %-8.3f %+-8.3f %-8.3f %-8.4f %s" % [
			String(record["key"]), String(record["title"]), height, remote_height,
			delta, feet, float(record["local"]["fit_scale"]), "ok" if ok else "FAIL"])
		if absf(remote_height - height) > 0.001:
			print("          local/remote mismatch: %.4f vs %.4f" % [height, remote_height])
	var dir := "res://docs/qa-scale"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var file := FileAccess.open(dir + "/scale_measure.json", FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({
			"reference": REFERENCE,
			"reference_height": reference,
			"tolerance": TOLERANCE,
			"failures": failures,
			"variants": results,
		}, "  "))
		file.close()
	print("SKIN_SCALE_FAILURES=%d" % failures)
	print("SKIN_SCALE_DONE")
