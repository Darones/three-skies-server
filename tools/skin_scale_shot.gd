extends Node3D

## Visual proof for the skin scale work, one tile per variant at the same camera,
## plus a pair shot of the local hero next to the RemotePlayer twin a guest
## renders. A measured ruler sits behind every subject: 0.5 m steps, the
## 1.65 m body-height line is gold.
##
##   godot_console --path . tools/SkinScaleShot.tscn -- --tag=after
##
## Saves docs/qa-scale/tile_<key>.png, pair_<tag>.png, sheet_<tag>.png and prints
## the measured body height per variant.

const HERO_UNIT := preload("res://tools/skin_scale_hero_unit.gd")
const REMOTE_PLAYER := preload("res://scripts/remote_player.gd")
const OUT_DIR := "res://docs/qa-scale"

const VARIANTS := [
	{"key": "warrior", "class": 0, "skin": 0, "title": "Воин"},
	{"key": "mage", "class": 1, "skin": 0, "title": "Маг"},
	{"key": "fairy", "class": 2, "skin": 0, "title": "Лучник"},
	{"key": "skin1", "class": 0, "skin": 1, "title": "Варвар"},
	{"key": "skin2", "class": 2, "skin": 2, "title": "Охотница"},
	{"key": "skin3", "class": 2, "skin": 3, "title": "Рейнджер"},
	{"key": "skin4", "class": 0, "skin": 4, "title": "Скелет-воин"},
	{"key": "skin5", "class": 0, "skin": 5, "title": "Миньон"},
	{"key": "skin6", "class": 2, "skin": 6, "title": "Скелет-разб."},
	{"key": "skin7", "class": 1, "skin": 7, "title": "Скелет-маг"},
]

var tag := "after"
var heights: Dictionary = {}
var tiles: Dictionary = {}
var cam: Camera3D


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--tag="):
			tag = arg.trim_prefix("--tag=")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_setup_world()
	for variant in VARIANTS:
		await _capture_tile(variant)
	await _capture_pair()
	await _capture_sheet()
	get_tree().quit(0)


func _setup_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.045, 0.05, 0.075)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.54, 0.68)
	env.ambient_light_energy = 0.85
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var key := DirectionalLight3D.new()
	key.light_energy = 1.55
	key.light_color = Color(1.0, 0.96, 0.9)
	key.rotation_degrees = Vector3(-40.0, -30.0, 0.0)
	key.shadow_enabled = true
	add_child(key)

	var fill := OmniLight3D.new()
	fill.light_color = Color(0.55, 0.5, 1.0)
	fill.light_energy = 2.4
	fill.omni_range = 8.0
	fill.position = Vector3(-1.6, 2.0, -1.5)
	add_child(fill)

	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(8.0, 8.0)
	floor_mesh.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.12, 0.13, 0.18)
	mat.roughness = 0.95
	floor_mesh.material_override = mat
	add_child(floor_mesh)

	# Ruler wall behind the subject: a mark every 0.5 m, gold at body height.
	var gold := StandardMaterial3D.new()
	gold.albedo_color = Color(1.0, 0.78, 0.22)
	gold.emission_enabled = true
	gold.emission = Color(1.0, 0.66, 0.12)
	gold.emission_energy_multiplier = 0.7
	var dim := StandardMaterial3D.new()
	dim.albedo_color = Color(0.62, 0.68, 0.8)
	var steps := [0.5, 1.0, 1.5, 2.0]
	for step in steps:
		_add_rule(float(step), dim)
	_add_rule(1.65, gold)

	cam = Camera3D.new()
	cam.fov = 30.0
	add_child(cam)
	cam.position = Vector3(0.0, 1.15, -4.3)
	cam.look_at(Vector3(0.0, 1.0, 0.0), Vector3.UP)
	cam.current = true


func _add_rule(height: float, material: Material) -> void:
	var line := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(3.2, 0.012, 0.012)
	line.mesh = box
	line.material_override = material
	line.position = Vector3(0.0, height, 0.85)
	add_child(line)
	# Short label post on the right so the line is readable as a height.
	var post := MeshInstance3D.new()
	post.mesh = box
	post.material_override = material
	post.position = Vector3(1.62, height, 0.85)
	add_child(post)


func _capture_tile(variant: Dictionary) -> void:
	var key := String(variant["key"])
	var hero := _spawn_hero(variant, Vector3.ZERO)
	await _settle()
	var height := _body_world_height(hero.get_node("Visual/Model"))
	heights[key] = snappedf(height, 0.001)
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png(ProjectSettings.globalize_path(OUT_DIR + "/tile_" + key + ".png"))
	tiles[key] = image
	print("SCALE_TILE %-8s body=%.3f m" % [key, height])
	hero.queue_free()
	await get_tree().process_frame


## Local hero on the left, the RemotePlayer puppet a guest renders on the right.
## Same skin, same idle: the two silhouettes must be the same height.
func _capture_pair() -> void:
	var warrior: Dictionary = VARIANTS[0]
	var skeleton: Dictionary = VARIANTS[6]
	var local := _spawn_hero(warrior, Vector3(-0.62, 0.0, 0.0))
	local.rotation.y = 0.15
	var remote: Node3D = REMOTE_PLAYER.new()
	add_child(remote)
	remote.setup(202, {
		"name": "Гость",
		"class": int(skeleton["class"]),
		"class_known": true,
		"team": 0,
		"bot": true,
		"skin_id": int(skeleton["skin"]),
		"alive": true,
	})
	# setup() puts a body without a first state packet at the far spawn; place it
	# next to the local hero like a real synced puppet (feet at y = 0).
	remote.global_position = Vector3(0.62, 0.0, 0.0)
	remote.rotation.y = -0.15
	remote.set_physics_process(false)
	remote.set_process(false)
	remote.call("_set_name_visible", false)
	await _settle()
	var local_h := _body_world_height(local.get_node("Visual/Model"))
	var remote_holder := remote.get_node_or_null("Model") as Node3D
	var remote_h := _body_world_height(remote_holder) if remote_holder != null else 0.0
	print("SCALE_PAIR local_warrior=%.3f remote_skeleton=%.3f" % [local_h, remote_h])
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(
		ProjectSettings.globalize_path(OUT_DIR + "/pair_" + tag + ".png"))
	local.queue_free()
	remote.queue_free()
	await get_tree().process_frame


func _capture_sheet() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var bg := ColorRect.new()
	bg.color = Color(0.035, 0.04, 0.06)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(bg)
	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 18
	root.offset_right = -18
	root.offset_top = 12
	root.offset_bottom = -12
	root.add_theme_constant_override("separation", 6)
	layer.add_child(root)
	var title := Label.new()
	title.text = "Рост тела в бою: все скины и базовые классы = 1.65 м (%s)" % [tag]
	title.add_theme_font_size_override("font_size", 22)
	root.add_child(title)
	var grid := GridContainer.new()
	grid.columns = 5
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 4)
	root.add_child(grid)
	for variant in VARIANTS:
		var key := String(variant["key"])
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.size_flags_vertical = Control.SIZE_EXPAND_FILL
		cell.add_theme_constant_override("separation", 1)
		grid.add_child(cell)
		var tex := TextureRect.new()
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tex.custom_minimum_size = Vector2(236.0, 200.0)
		if tiles.has(key):
			tex.texture = ImageTexture.create_from_image(tiles[key])
		cell.add_child(tex)
		var label := Label.new()
		label.text = "%s — %.2f м" % [String(variant["title"]), float(heights.get(key, 0.0))]
		label.add_theme_font_size_override("font_size", 13)
		cell.add_child(label)
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(
		ProjectSettings.globalize_path(OUT_DIR + "/sheet_" + tag + ".png"))
	var file := FileAccess.open(OUT_DIR + "/heights_" + tag + ".json", FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(heights, "  "))
		file.close()
	print("SCALE_SHEET saved %s/sheet_%s.png heights=%s" % [OUT_DIR, tag, str(heights)])


func _body_world_height(holder: Node3D) -> float:
	if holder == null:
		return 0.0
	var result := AABB()
	var first := true
	for child in holder.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null or _is_bone_attachment_mesh(mi):
			continue
		var box := mi.global_transform * mi.mesh.get_aabb()
		if first:
			result = box
			first = false
		else:
			result = result.merge(box)
	return 0.0 if first else result.size.y


func _is_bone_attachment_mesh(node: Node) -> bool:
	var parent := node.get_parent()
	while parent != null:
		if parent is BoneAttachment3D:
			return true
		parent = parent.get_parent()
	return false


func _spawn_hero(variant: Dictionary, at: Vector3) -> Node3D:
	var hero: Node3D = HERO_UNIT.new()
	hero.forced_skin_id = int(variant["skin"])
	hero.position = at
	add_child(hero)
	hero.setup(null, int(variant["class"]), 0, false)
	hero.set_physics_process(false)
	hero.set_process(false)
	var name_label = hero.get("name_label")
	if name_label != null and is_instance_valid(name_label):
		name_label.visible = false
	return hero


func _settle() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
