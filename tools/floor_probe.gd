extends Node3D

## Пол арены: один сплошной тайл, без наложенных плоскостей.
## Run: godot_console --path . --rendering-method gl_compatibility \
##        tools/FloorProbe.tscn
## Кадр: user://ui_shots/floor_fixed_1168x540.png (mobile_ui, content 960x540).

var failures := 0
var game: Node
var overlay: Node3D


func _ready() -> void:
	DeviceProfile.mobile_ui = true
	DeviceProfile.touch_controls = true
	get_tree().root.content_scale_size = Vector2i(960, 540)
	DisplayServer.window_set_size(Vector2i(1168, 540))
	for i in 3:
		await get_tree().process_frame
	get_tree().set_meta("tutorial_mode", true)
	get_tree().set_meta("selected_class", HeroUnit.Cls.WARRIOR)
	get_tree().set_meta("selected_team", 0)
	game = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	add_child(game)
	for i in 12:
		await get_tree().process_frame
	game.call("start_match", HeroUnit.Cls.WARRIOR, 0)
	for i in 120:
		await get_tree().process_frame
		if game.get("tutorial_controller") != null:
			break
	overlay = game.get_node_or_null("Arena/GroundOverlay") as Node3D
	if overlay == null:
		print("FLOOR_NO_OVERLAY")
		get_tree().quit(1)
		return

	var floor_node := overlay.get_node_or_null("ArenaFloor") as MeshInstance3D
	_check(floor_node != null, "ArenaFloor exists")
	_check(overlay.get_node_or_null("Plaza") == null, "no Plaza plate over the floor")
	var paths := 0
	for child in overlay.get_children():
		if String(child.name).begins_with("Path") and child is MeshInstance3D:
			paths += 1
	_check(paths == 0, "no overlay path quads (got %d)" % paths)
	# Над полом не должно быть второй заливки: только кольца-разметка и
	# каменные площадки под магазином/колодцем.
	var fills: Array[String] = []
	var allowed := ["PlazaBorder", "AltarRing", "StonePad"]
	for child in overlay.get_children():
		var mi := child as MeshInstance3D
		if mi == null or mi == floor_node or String(mi.name) in allowed:
			continue
		if absf(mi.position.y - floor_node.position.y) < 0.05 and mi.get_aabb().size.x > 20.0:
			fills.append(String(mi.name))
	_check(fills.is_empty(), "no second full-size surface within 5 cm of the floor %s" % [fills])

	if floor_node != null and floor_node.mesh != null:
		var mesh := floor_node.mesh
		var arrays := mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var mat := floor_node.material_override as StandardMaterial3D
		print("FLOOR_MAT tex=%s tri=%s uv1_scale=%s tex_filter=%s" % [
			mat.albedo_texture.resource_path if mat.albedo_texture else "<none>",
			mat.uv1_triplanar, mat.uv1_scale, mat.texture_filter])
		print("FLOOR_MESH vertices=%d surfaces=%d" % [verts.size(), mesh.get_surface_count()])
		# Шаг UV на метр по X и по Z: тайл должен быть квадратным и совпадать
		# с ArenaKit.FLOOR_TILE_METERS. UV линейны по x/z, поэтому берём две
		# противоположные вершины квада и делим приращение UV на метры.
		var uv_per_m_x := 0.0
		var uv_per_m_z := 0.0
		var dx := verts[1].x - verts[0].x
		var dz := verts[1].z - verts[0].z
		if not is_zero_approx(dx):
			uv_per_m_x = absf((uvs[1].x - uvs[0].x) / dx)
		if not is_zero_approx(dz):
			uv_per_m_z = absf((uvs[1].y - uvs[0].y) / dz)
		var tile_x := 1.0 / maxf(uv_per_m_x, 0.0001)
		var tile_z := 1.0 / maxf(uv_per_m_z, 0.0001)
		print("FLOOR_UVSTEP uv_per_meter_x=%.4f uv_per_meter_z=%.4f" % [uv_per_m_x, uv_per_m_z])
		print("FLOOR_TILE_METRES x=%.4f z=%.4f (ArenaKit=%.4f)" % [
			tile_x, tile_z, ArenaKit.FLOOR_TILE_METERS])
		_check(
			is_equal_approx(floor_node.material_override.uv1_scale.x, 1.0)
				and is_equal_approx(floor_node.material_override.uv1_scale.z, 1.0)
				and not mat.uv1_triplanar,
			"floor material uses mesh UVs, no triplanar rescale"
		)
		_check(
			is_equal_approx(tile_x, tile_z) and is_equal_approx(tile_x, ArenaKit.FLOOR_TILE_METERS),
			"tile is square and 4 m: x=%.3f z=%.3f" % [tile_x, tile_z]
		)

	# Ставим бойца ближе к центру: кадр обучения с полом в кадре.
	await get_tree().create_timer(0.4).timeout
	var tutorial: Node = game.get("tutorial_controller")
	if tutorial != null:
		tutorial.set("stage", "reach_center")
		game.player.global_position = Vector3(0.0, 0.76, 6.0)
	await get_tree().create_timer(0.5).timeout
	DirAccess.make_dir_recursive_absolute("user://ui_shots")
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := "user://ui_shots/floor_fixed_1168x540.png"
	var error := image.save_png(path)
	_check(error == OK, "saved %s" % path)
	print("FLOOR_SHOT ", image.get_size(), " ", ProjectSettings.globalize_path(path))
	print("FLOOR_FAILURES=%d" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)
