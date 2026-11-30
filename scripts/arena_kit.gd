class_name ArenaKit
extends RefCounted

const FLOOR_LIGHT_TEX := "res://art/textures/temple_floor/img-6adcd384-a1c6-4d03-ab8f-2885c6220fd5-1793744216285-0_1793744216285_y4vdgmr5.png"
const FLOOR_DARK_TEX := "res://art/textures/obsidian_rock/img-6adcd384-a1c6-4d03-ab8f-2885c6220fd5-1793744225681-0_1793744225682_zroihsmf.png"
const SLATE_DIR := "res://art/textures/slate_floor"
const GLOWING_TREE_SCENE := preload("res://scenes/GlowingFantasyTree.tscn")
const BUSH_SCENE: PackedScene = preload("res://assets/kaykit_arena/forest/Bush_4_B_Color1.gltf")
# Кусты в 1.5 раза крупнее: визуал, зона укрытия и радиус занятости растут
# вместе, чтобы спрятаться можно было ровно там, где стоит куст.
const BUSH_SCALE := 1.5
const BUSH_TARGET_HEIGHT := 2.3 * BUSH_SCALE
const BUSH_SHELTER_RADIUS := 3.9 * BUSH_SCALE
const BUSH_CLUSTER_SPREAD := BUSH_SCALE
const BUSH_PAIR_HALF_SPACING := 1.5
const NAVIGATION_SOURCE_GROUP := "navigation_mesh_source_group"

# Реальные границы игровой площадки в мировых координатах.
# Island в Main.tscn отмасштабирован вдвое, поэтому локальные HALF_X/HALF_Z
# относятся только к геометрии острова, а декор живёт в мировых координатах.
const ARENA_HALF_X := 52.0
const ARENA_HALF_Z := 37.0
const PLAZA_RADIUS := 17.0
const GRASS_HALF_X := 100.0
const GRASS_HALF_Z := 80.0
const SHOP_POINT := Vector3(-40.0, 0.0, 0.0)
const FOUNTAIN_POINT := Vector3(37.0, 0.0, 0.0)

const KAYKIT_TREE_SCENES: Array[PackedScene] = [
	preload("res://assets/kaykit_arena/forest/Tree_1_A_Color1.gltf"),
	preload("res://assets/kaykit_arena/forest/Tree_1_B_Color1.gltf"),
	preload("res://assets/kaykit_arena/forest/Tree_1_C_Color1.gltf"),
	preload("res://assets/kaykit_arena/forest/Tree_2_A_Color1.gltf"),
	preload("res://assets/kaykit_arena/forest/Tree_2_B_Color1.gltf"),
	preload("res://assets/kaykit_arena/forest/Tree_2_C_Color1.gltf"),
	preload("res://assets/kaykit_arena/forest/Tree_3_A_Color1.gltf"),
	preload("res://assets/kaykit_arena/forest/Tree_3_B_Color1.gltf"),
	preload("res://assets/kaykit_arena/forest/Tree_3_C_Color1.gltf"),
	preload("res://assets/kaykit_arena/forest/Tree_4_A_Color1.gltf"),
	preload("res://assets/kaykit_arena/forest/Tree_4_B_Color1.gltf"),
	preload("res://assets/kaykit_arena/forest/Tree_4_C_Color1.gltf"),
	preload("res://assets/kaykit_arena/forest/Tree_Bare_1_A_Color1.gltf"),
]
const KAYKIT_ROCK_SCENES: Array[PackedScene] = [
	preload("res://assets/kaykit_arena/forest/Rock_1_A_Color1.gltf"),
	preload("res://assets/kaykit_arena/forest/Rock_1_B_Color1.gltf"),
	preload("res://assets/kaykit_arena/forest/Rock_1_C_Color1.gltf"),
	preload("res://assets/kaykit_arena/forest/Rock_2_A_Color1.gltf"),
	preload("res://assets/kaykit_arena/forest/Rock_2_B_Color1.gltf"),
	preload("res://assets/kaykit_arena/forest/Rock_3_A_Color1.gltf"),
	preload("res://assets/kaykit_arena/forest/Rock_3_B_Color1.gltf"),
]
const KAYKIT_COIN_STACK_SCENE: PackedScene = preload("res://assets/kaykit_arena/dungeon/coin_stack_large.glb")
const KAYKIT_BARREL_SCENE: PackedScene = preload("res://assets/kaykit_arena/dungeon/barrel_large.glb")
const KAYKIT_CRATES_SCENE: PackedScene = preload("res://assets/kaykit_arena/dungeon/crates_stacked.glb")
const KAYKIT_PILLAR_SCENE: PackedScene = preload("res://assets/kaykit_arena/dungeon/pillar.glb")
const KAYKIT_PILLAR_DECORATED_SCENE: PackedScene = preload("res://assets/kaykit_arena/dungeon/pillar_decorated.glb")
const KAYKIT_TORCH_SCENE: PackedScene = preload("res://assets/kaykit_arena/dungeon/torch_lit.glb")
const KAYKIT_WELL_SCENE: PackedScene = preload("res://assets/kaykit_arena/medieval/building_well_green.gltf")
const KAYKIT_GOLD_BARS_SCENE: PackedScene = preload("res://assets/kaykit_arena/resource/Gold_Bars.gltf")
const KAYKIT_GOLD_NUGGETS_SCENE: PackedScene = preload("res://assets/kaykit_arena/resource/Gold_Nuggets.gltf")
const KAYKIT_WOOD_LOGS_SCENE: PackedScene = preload("res://assets/kaykit_arena/resource/Wood_Log_Stack.gltf")
const KAYKIT_TEXTILES_SCENE: PackedScene = preload("res://assets/kaykit_arena/resource/Textiles_A.gltf")
const KAYKIT_POT_SCENE: PackedScene = preload("res://assets/kaykit_arena/restaurant/pot_A.gltf")

const HALF_X := 27.0
const HALF_Z := 19.5
const PERIMETER_RIDGE_SEGMENTS := 96

static func _first_texture(folder: String, fallback: String) -> Texture2D:
	var dir := DirAccess.open(folder)
	if dir != null:
		for file in dir.get_files():
			if file.ends_with(".png") or file.ends_with(".jpg"):
				var tex := load(folder + "/" + file) as Texture2D
				if tex != null:
					return tex
	return load(fallback) as Texture2D


## The no-argument material factories below hand out one shared instance per
## process. Every arena build (warmup viewport, match) used to allocate a fresh
## StandardMaterial3D with identical properties; the shader was shared by the
## engine, but the resource itself was not, so warmup and match kept separate
## references and lifetimes. One instance = one lifetime to keep warm.
## Materials with per-call arguments (glow/crystal) stay uncached.
static var _floor_light_material: StandardMaterial3D = null
static var _rock_material: StandardMaterial3D = null
static var _plaza_material: StandardMaterial3D = null
static var _grass_material: StandardMaterial3D = null
static var _stone_trim_material: StandardMaterial3D = null
static var _marble_material: StandardMaterial3D = null
static var _gold_material: StandardMaterial3D = null


static func floor_light_material() -> StandardMaterial3D:
	if _floor_light_material != null:
		return _floor_light_material
	var mat := StandardMaterial3D.new()
	var tex := _first_texture(SLATE_DIR, FLOOR_LIGHT_TEX)
	if tex != null:
		mat.albedo_texture = tex
	mat.albedo_color = Color(0.82, 0.81, 0.76)
	mat.roughness = 0.88
	mat.emission_enabled = true
	mat.emission = Color(0.08, 0.075, 0.06)
	mat.emission_energy_multiplier = 0.35
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(0.12, 0.12, 0.12)
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_floor_light_material = mat
	return mat

static func floor_dark_material() -> StandardMaterial3D:
	return floor_light_material()

static func rock_material() -> StandardMaterial3D:
	if _rock_material != null:
		return _rock_material
	var mat := StandardMaterial3D.new()
	var tex := load(FLOOR_DARK_TEX) as Texture2D
	if tex != null:
		mat.albedo_texture = tex
	mat.albedo_color = Color(0.52, 0.49, 0.56)
	mat.roughness = 0.95
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(0.12, 0.12, 0.12)
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	_rock_material = mat
	return mat

static func gold_material() -> StandardMaterial3D:
	if _gold_material != null:
		return _gold_material
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.82, 0.42)
	mat.metallic = 0.25
	mat.roughness = 0.32
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.7, 0.32)
	mat.emission_energy_multiplier = 0.18
	_gold_material = mat
	return mat

static func marble_material() -> StandardMaterial3D:
	if _marble_material != null:
		return _marble_material
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.5, 0.53, 0.6)
	mat.roughness = 0.72
	_marble_material = mat
	return mat

static func glow_material(color: Color, energy: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = energy
	mat.roughness = 0.25
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return mat

static func crystal_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 0.65
	mat.roughness = 0.12
	mat.metallic = 0.35
	return mat

static func _is_inside(x: float, z: float) -> bool:
	var nx := x / HALF_X
	var nz := z / HALF_Z
	var ang := atan2(nz, nx)
	var wobble := 1.0 + 0.05 * sin(ang * 3.0) + 0.04 * sin(ang * 5.0 + 1.2) + 0.025 * sin(ang * 9.0 + 2.4)
	return nx * nx + nz * nz <= 0.97 * 0.97 * wobble

static func _shape_point(ang: float, scale: float) -> Vector2:
	var wobble := 1.0 + 0.06 * sin(ang * 3.0 + 0.4) + 0.045 * sin(ang * 5.0 + 1.2) + 0.03 * sin(ang * 9.0 + 2.4)
	return Vector2(cos(ang) * HALF_X * scale * wobble, sin(ang) * HALF_Z * scale * wobble)


static func _floor_height(x: float, z: float) -> float:
	return -0.02 * sin(x * 0.7) - 0.02 * cos(z * 0.6)


static func build_floor_mesh(mat_light: StandardMaterial3D, mat_dark: StandardMaterial3D) -> ArrayMesh:
	var st_light := SurfaceTool.new()
	var st_dark := SurfaceTool.new()
	st_light.begin(Mesh.PRIMITIVE_TRIANGLES)
	st_light.set_material(mat_light)
	st_dark.begin(Mesh.PRIMITIVE_TRIANGLES)
	st_dark.set_material(mat_dark)
	var step := 1.5
	var x := -HALF_X
	while x < HALF_X - 0.01:
		var z := -HALF_Z
		while z < HALF_Z - 0.01:
			var x1 := x + step
			var z1 := z + step
			if _is_inside((x + x1) * 0.5, (z + z1) * 0.5):
				var surface := st_light if (z + z1) * 0.5 < 0.0 else st_dark
				var a := Vector3(x, _floor_height(x, z), z)
				var b := Vector3(x1, _floor_height(x1, z), z)
				var c := Vector3(x1, _floor_height(x1, z1), z1)
				var d := Vector3(x, _floor_height(x, z1), z1)
				_add_quad(surface, a, b, c, d)
			z += step
		x += step
	st_light.index()
	st_light.generate_normals()
	var mesh := ArrayMesh.new()
	st_light.commit(mesh)
	st_dark.index()
	st_dark.generate_normals()
	st_dark.commit(mesh)
	return mesh


static func plaza_material() -> StandardMaterial3D:
	if _plaza_material != null:
		return _plaza_material
	var mat := StandardMaterial3D.new()
	var tex := load(FLOOR_LIGHT_TEX) as Texture2D
	if tex != null:
		mat.albedo_texture = tex
	mat.albedo_color = Color(0.72, 0.68, 0.6)
	mat.roughness = 0.9
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(0.09, 0.09, 0.09)
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_plaza_material = mat
	return mat


static func grass_material() -> StandardMaterial3D:
	if _grass_material != null:
		return _grass_material
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	mat.metallic = 0.0
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	_grass_material = mat
	return mat


static func stone_trim_material() -> StandardMaterial3D:
	if _stone_trim_material != null:
		return _stone_trim_material
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.4, 0.41, 0.37)
	mat.roughness = 0.92
	_stone_trim_material = mat
	return mat


## The tutorial runs on phones first and must hold 60 FPS even on a weak GPU:
## flat background, no decor, two lights, no particles. Every branch below is
## gated by the same tree meta the rest of the tutorial uses, so the match is
## untouched.
static func _tutorial_mode_enabled() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	return tree != null and bool(tree.get_meta("tutorial_mode", false))


## Flat, cheap look for the tutorial: solid dark-blue background instead of the
## sky (no radiance cubemap, no fog, no glow) and only AltarGlow + WarmRim left
## as omni lights. Applied to the WorldEnvironment that is actually rendered,
## after _ensure_forest_lighting()/apply_quality() may have rewritten it.
static func apply_tutorial_look(root: Node) -> void:
	if root == null:
		return
	for node in root.find_children("*", "WorldEnvironment", true, false):
		var world_env := node as WorldEnvironment
		if world_env == null or world_env.environment == null:
			continue
		var env := world_env.environment
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.045, 0.06, 0.11)
		env.sky = null
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.52, 0.6, 0.74)
		env.ambient_light_energy = 0.4
		env.ambient_light_sky_contribution = 0.0
		env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
		env.glow_enabled = false
		env.fog_enabled = false
		env.ssao_enabled = false
		env.ssil_enabled = false
		env.volumetric_fog_enabled = false
	for node in root.find_children("*", "OmniLight3D", true, false):
		var light := node as OmniLight3D
		var light_name := String(light.name)
		light.visible = light_name == "AltarGlow" or light_name == "WarmRim"
		light.shadow_enabled = false
	for node in root.find_children("*", "DirectionalLight3D", true, false):
		(node as DirectionalLight3D).shadow_enabled = false


## One source of truth for the low/medium look. Both the warmup flow and the
## match call this, before their first drawn frame, so they compile the same
## shader variants instead of one running high-quality passes and the other low.
## High quality returns immediately: the desktop look is untouched.
static func apply_quality(root: Node, quality: String) -> void:
	if root == null:
		return
	if _tutorial_mode_enabled():
		apply_tutorial_look(root)
	if quality == "high":
		return
	for node in root.find_children("*", "WorldEnvironment", true, false):
		var world_env := node as WorldEnvironment
		if world_env == null or world_env.environment == null:
			continue
		var env := world_env.environment
		env.glow_enabled = false
		env.fog_enabled = false
		env.ssao_enabled = false
		env.ssil_enabled = false
		env.volumetric_fog_enabled = false
	for node in root.find_children("*", "DirectionalLight3D", true, false):
		var sun := node as DirectionalLight3D
		sun.shadow_enabled = false
	for node in root.find_children("*", "OmniLight3D", true, false):
		var light := node as OmniLight3D
		light.shadow_enabled = false
		if quality != "low":
			continue
		var light_name := String(light.name).to_lower()
		var parent_name := String(light.get_parent().name).to_lower() if light.get_parent() != null else ""
		var keep := light_name.contains("fountain") or light_name.contains("shop") or light_name.contains("altar") or light_name.contains("rim") or light_name.contains("halfglow") or parent_name.contains("base")
		if not keep:
			light.visible = false


static func _device_quality() -> String:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return "high"
	var profile := tree.root.get_node_or_null("DeviceProfile")
	if profile != null and profile.has_method("effective_quality"):
		return String(profile.call("effective_quality"))
	return "high"


static func _build_circle_mesh(radius: float, segments: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	for i in segments:
		var a0 := TAU * float(i) / float(segments)
		var a1 := TAU * float(i + 1) / float(segments)
		var p0 := Vector3(cos(a0) * radius, 0.0, sin(a0) * radius)
		var p1 := Vector3(cos(a1) * radius, 0.0, sin(a1) * radius)
		st.set_uv(Vector2(0.5, 0.5))
		st.add_vertex(Vector3.ZERO)
		st.set_uv(Vector2(p0.x, p0.z) * 0.09 + Vector2(0.5, 0.5))
		st.add_vertex(p0)
		st.set_uv(Vector2(p1.x, p1.z) * 0.09 + Vector2(0.5, 0.5))
		st.add_vertex(p1)
	var mesh := ArrayMesh.new()
	st.commit(mesh)
	return mesh


static func _build_annulus_mesh(inner: float, outer: float, segments: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	for i in segments:
		var a0 := TAU * float(i) / float(segments)
		var a1 := TAU * float(i + 1) / float(segments)
		var i0 := Vector3(cos(a0) * inner, 0.0, sin(a0) * inner)
		var i1 := Vector3(cos(a1) * inner, 0.0, sin(a1) * inner)
		var o0 := Vector3(cos(a0) * outer, 0.0, sin(a0) * outer)
		var o1 := Vector3(cos(a1) * outer, 0.0, sin(a1) * outer)
		for p in [i0, o0, o1, i0, o1, i1]:
			st.set_uv(Vector2(p.x, p.z) * 0.09 + Vector2(0.5, 0.5))
			st.add_vertex(p)
	var mesh := ArrayMesh.new()
	st.commit(mesh)
	return mesh


static func _grass_color(x: float, z: float) -> Color:
	var dark := Color(0.08, 0.17, 0.06)
	var light := Color(0.16, 0.29, 0.1)
	var shade := clampf(0.5 + 0.3 * sin(x * 0.21 + z * 0.17) + 0.18 * sin(x * 0.53 - z * 0.37) + 0.08 * sin(x * 1.3 + z * 1.1), 0.0, 1.0)
	return dark.lerp(light, shade)


static func _build_grass_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var step := 2.0
	var x := -GRASS_HALF_X
	while x < GRASS_HALF_X - 0.01:
		var z := -GRASS_HALF_Z
		while z < GRASS_HALF_Z - 0.01:
			var x1 := x + step
			var z1 := z + step
			var cx := (x + x1) * 0.5
			var cz := (z + z1) * 0.5
			if Vector2(cx, cz).length() >= PLAZA_RADIUS - 0.5:
				var a := Vector3(x, _floor_height(x, z) + 0.08, z)
				var b := Vector3(x1, _floor_height(x1, z) + 0.08, z)
				var c := Vector3(x1, _floor_height(x1, z1) + 0.08, z1)
				var d := Vector3(x, _floor_height(x, z1) + 0.08, z1)
				for p in [a, b, c, a, c, d]:
					st.set_color(_grass_color(p.x, p.z))
					st.set_uv(Vector2(p.x, p.z) * 0.12)
					st.add_vertex(p)
			z += step
		x += step
	st.generate_normals()
	var mesh := ArrayMesh.new()
	st.commit(mesh)
	return mesh


static func _add_path(parent: Node3D, from: Vector3, to: Vector3, width: float, mat: StandardMaterial3D) -> void:
	var direction := to - from
	if direction.length() < 0.1:
		return
	var plane := PlaneMesh.new()
	plane.size = Vector2(width, direction.length())
	var path := MeshInstance3D.new()
	path.name = "Path"
	path.mesh = plane
	path.material_override = mat
	path.position = Vector3((from.x + to.x) * 0.5, 0.16, (from.z + to.z) * 0.5)
	path.rotation.y = atan2(direction.x, direction.z)
	path.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(path)


static func _add_ground_overlay(arena_root: Node3D) -> void:
	if arena_root.get_node_or_null("GroundOverlay") != null:
		return
	var overlay := Node3D.new()
	overlay.name = "GroundOverlay"
	arena_root.add_child(overlay)
	var plaza_mat := plaza_material()
	var trim_mat := stone_trim_material()

	var ground_body := StaticBody3D.new()
	ground_body.name = "GroundOverlayCollision"
	ground_body.collision_layer = 1
	ground_body.collision_mask = 1
	var ground_shape := CollisionShape3D.new()
	var ground_box := BoxShape3D.new()
	ground_box.size = Vector3(ARENA_HALF_X * 2.0, 0.26, ARENA_HALF_Z * 2.0)
	ground_shape.shape = ground_box
	ground_body.add_child(ground_shape)
	overlay.add_child(ground_body)

	# Tutorial: the grass sheet spans 100x80 m beyond the fence; it is never in
	# frame and is one of the biggest vertex loads of the arena. A single flat
	# quad under the fence keeps the floor solid inside the arena.
	if not _tutorial_mode_enabled():
		var grass := MeshInstance3D.new()
		grass.name = "Grass"
		grass.mesh = _build_grass_mesh()
		grass.material_override = grass_material()
		grass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		overlay.add_child(grass)
	else:
		var floor_plane := MeshInstance3D.new()
		floor_plane.name = "TutorialFloor"
		var plane := PlaneMesh.new()
		plane.size = Vector2(ARENA_HALF_X * 2.0, ARENA_HALF_Z * 2.0)
		floor_plane.mesh = plane
		floor_plane.material_override = plaza_mat
		floor_plane.position.y = 0.14
		floor_plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		overlay.add_child(floor_plane)
	var plaza := MeshInstance3D.new()
	plaza.name = "Plaza"
	plaza.mesh = _build_circle_mesh(PLAZA_RADIUS, 64)
	plaza.material_override = plaza_mat
	plaza.position.y = 0.15
	plaza.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	overlay.add_child(plaza)

	var border := MeshInstance3D.new()
	border.name = "PlazaBorder"
	border.mesh = _build_annulus_mesh(PLAZA_RADIUS - 0.55, PLAZA_RADIUS + 0.55, 64)
	border.material_override = trim_mat
	border.position.y = 0.17
	border.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	overlay.add_child(border)

	var altar_ring := MeshInstance3D.new()
	altar_ring.name = "AltarRing"
	altar_ring.mesh = _build_annulus_mesh(6.5, 7.0, 48)
	altar_ring.material_override = trim_mat
	altar_ring.position.y = 0.17
	altar_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	overlay.add_child(altar_ring)

	_add_path(overlay, Vector3(0.0, 0.0, PLAZA_RADIUS - 0.4), Vector3(0.0, 0.0, 23.0), 4.6, plaza_mat)
	_add_path(overlay, Vector3(0.0, 0.0, -PLAZA_RADIUS + 0.4), Vector3(0.0, 0.0, -23.0), 4.6, plaza_mat)
	_add_path(overlay, Vector3(-PLAZA_RADIUS + 0.4, 0.0, 0.0), Vector3(SHOP_POINT.x + 6.0, 0.0, 0.0), 4.6, plaza_mat)
	_add_path(overlay, Vector3(PLAZA_RADIUS - 0.4, 0.0, 0.0), Vector3(FOUNTAIN_POINT.x - 5.0, 0.0, 0.0), 4.6, plaza_mat)

	for pad_spec in [
		{"pos": SHOP_POINT, "radius": 5.0},
		{"pos": FOUNTAIN_POINT, "radius": 4.4},
	]:
		var pad := MeshInstance3D.new()
		pad.name = "StonePad"
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = pad_spec["radius"]
		cylinder.bottom_radius = pad_spec["radius"] + 0.25
		cylinder.height = 0.14
		cylinder.radial_segments = 40
		pad.mesh = cylinder
		pad.material_override = plaza_mat
		pad.position = pad_spec["pos"] + Vector3(0.0, 0.09, 0.0)
		pad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		overlay.add_child(pad)


## Merges several box pieces into one ArrayMesh so a fence side costs one draw
## call instead of nine. Used by the perimeter wall: 44 MeshInstance3D became 12.
static func _merged_box_mesh(node_name: String, boxes: Array, material: Material) -> MeshInstance3D:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(material)
	for box_spec in boxes:
		var box := BoxMesh.new()
		box.size = box_spec["size"]
		var center: Vector3 = box_spec["center"]
		var basis := Basis()
		if box_spec.has("rot_y"):
			basis = Basis(Vector3.UP, float(box_spec["rot_y"]))
		surface.append_from(box, 0, Transform3D(basis, center))
	var mesh := ArrayMesh.new()
	surface.commit(mesh)
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.material_override = material
	return instance


static func _ensure_boundary_wall_style(arena_root: Node3D) -> void:
	var island := arena_root.get_node_or_null("Island") as Node3D
	if island != null:
		for wall_name in ["BoundaryWall_North", "BoundaryWall_South", "BoundaryWall_East", "BoundaryWall_West"]:
			var old_wall := island.get_node_or_null(wall_name) as MeshInstance3D
			if old_wall != null:
				old_wall.visible = false
	if arena_root.get_node_or_null("ForestWalls") != null:
		return
	var walls := Node3D.new()
	walls.name = "ForestWalls"
	arena_root.add_child(walls)
	var wall_mat := StandardMaterial3D.new()
	wall_mat.albedo_color = Color(0.36, 0.37, 0.33)
	wall_mat.roughness = 0.95
	var cap_mat := StandardMaterial3D.new()
	cap_mat.albedo_color = Color(0.5, 0.5, 0.44)
	cap_mat.roughness = 0.9
	var pilaster_mat := StandardMaterial3D.new()
	pilaster_mat.albedo_color = Color(0.29, 0.3, 0.27)
	pilaster_mat.roughness = 0.95
	var wall_specs := [
		{"name": "North", "center": Vector3(0.0, 0.6, ARENA_HALF_Z), "size": Vector3(ARENA_HALF_X * 2.0, 1.2, 1.2), "axis": "x", "length": ARENA_HALF_X * 2.0},
		{"name": "South", "center": Vector3(0.0, 0.6, -ARENA_HALF_Z), "size": Vector3(ARENA_HALF_X * 2.0, 1.2, 1.2), "axis": "x", "length": ARENA_HALF_X * 2.0},
		{"name": "East", "center": Vector3(ARENA_HALF_X, 0.6, 0.0), "size": Vector3(1.2, 1.2, ARENA_HALF_Z * 2.0), "axis": "z", "length": ARENA_HALF_Z * 2.0},
		{"name": "West", "center": Vector3(-ARENA_HALF_X, 0.6, 0.0), "size": Vector3(1.2, 1.2, ARENA_HALF_Z * 2.0), "axis": "z", "length": ARENA_HALF_Z * 2.0},
	]
	for spec in wall_specs:
		var side := Node3D.new()
		side.name = "Wall%s" % str(spec["name"])
		walls.add_child(side)
		side.add_child(_merged_box_mesh("Base", [{"size": spec["size"], "center": spec["center"]}], wall_mat))
		var wall_size: Vector3 = spec["size"]
		var cap_size := Vector3(
			wall_size.x + (0.3 if spec["axis"] == "z" else 0.0),
			0.18,
			wall_size.z + (0.3 if spec["axis"] == "x" else 0.0)
		)
		var cap_center: Vector3 = spec["center"] + Vector3(0.0, 0.69, 0.0)
		side.add_child(_merged_box_mesh("Cap", [{"size": cap_size, "center": cap_center}], cap_mat))
		var pilasters: Array = []
		var pilaster_rot := 0.0 if spec["axis"] == "x" else PI / 2.0
		for i in range(-4, 5):
			var offset := float(i) * (float(spec["length"]) / 10.0)
			var pil_position: Vector3 = spec["center"]
			if spec["axis"] == "x":
				pil_position.x += offset
			else:
				pil_position.z += offset
			pil_position.y = 0.66
			pilasters.append({
				"size": Vector3(0.55, 1.34, 1.46),
				"center": pil_position,
				"rot_y": pilaster_rot,
			})
		side.add_child(_merged_box_mesh("Pilasters", pilasters, pilaster_mat))
	var torch_positions := [
		Vector3(-ARENA_HALF_X + 2.0, 0.0, ARENA_HALF_Z - 2.0),
		Vector3(ARENA_HALF_X - 2.0, 0.0, ARENA_HALF_Z - 2.0),
		Vector3(-ARENA_HALF_X + 2.0, 0.0, -ARENA_HALF_Z + 2.0),
		Vector3(ARENA_HALF_X - 2.0, 0.0, -ARENA_HALF_Z + 2.0),
	]
	# Четыре факела по углам вместо восьми по всему периметру и без OmniLight:
	# периметр за стеной не должен добавлять свет в кадр боя (было 4 огня).
	# В обучении факелы не нужны: вне кадра урока, а это 4 модели с огнём.
	if not _tutorial_mode_enabled():
		for i in torch_positions.size():
			_add_kaykit_torch(walls, torch_positions[i], 1.8, false)
	# Стена и её факелы за периметром: тени не попадают в игровую зону.
	_disable_shadows(walls)


static func _ensure_forest_lighting(arena_root: Node3D) -> void:
	var world_env := arena_root.get_node_or_null("Stage/WorldEnvironment") as WorldEnvironment
	if world_env != null and world_env.environment != null:
		var env := world_env.environment.duplicate() as Environment
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.52, 0.6, 0.74)
		env.ambient_light_energy = 0.36
		# Cheap radiance for low/medium: the background is already BG_COLOR, so
		# dropping the sky removes the reflection cubemap (USE_RADIANCE_MAP)
		# without changing the visible background. High keeps the sky and the
		# metallic/glass reflections exactly as before.
		if _device_quality() != "high":
			env.sky = null
			env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
		env.tonemap_mode = Environment.TONE_MAPPER_ACES
		env.tonemap_exposure = 0.78
		env.tonemap_white = 1.4
		# Glow включается только на high: apply_quality гасит его для low/medium
		# уже после этого вызова, здесь задаём только «среднюю» силу.
		env.glow_intensity = 0.35
		env.glow_bloom = 0.05
		env.glow_hdr_threshold = 1.2
		env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
		env.fog_enabled = true
		env.fog_light_color = Color(0.045, 0.06, 0.13)
		env.fog_density = 0.055
		env.fog_depth_begin = 28.0
		env.fog_depth_end = 100.0
		if env.sky != null:
			var sky := env.sky.duplicate() as Sky
			if sky.sky_material is ProceduralSkyMaterial:
				var sky_mat := sky.sky_material.duplicate() as ProceduralSkyMaterial
				sky_mat.sky_top_color = Color(0.03, 0.12, 0.28)
				sky_mat.sky_horizon_color = Color(0.16, 0.66, 0.72)
				sky_mat.ground_horizon_color = Color(0.08, 0.34, 0.36)
				sky_mat.ground_bottom_color = Color(0.02, 0.06, 0.12)
				sky.sky_material = sky_mat
			env.sky = sky
		world_env.environment = env
	var sun := arena_root.get_node_or_null("Stage/Sun") as DirectionalLight3D
	if sun != null:
		sun.light_color = Color(1.0, 0.95, 0.88)
		sun.light_energy = 0.78
		sun.rotation_degrees = Vector3(-52.0, 28.0, 0.0)
		# Для вида сверху двух каскадов теней достаточно: меньше draw calls в shadow pass.
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		sun.directional_shadow_max_distance = 90.0
	var dark_fill := arena_root.get_node_or_null("Stage/DarkFill") as DirectionalLight3D
	if dark_fill != null:
		dark_fill.light_energy = 0.16
	# Средний вариант освещения арены (−25 %): энергии и кривая затухания.
	# Значения продублированы в Main.tscn, чтобы кадр до _ensure_forest_lighting
	# не отличался от боя.
	var omni_specs := [
		["AltarGlow", 2.0],
		["WarmRim", 1.2],
		["LightHalfGlow", 1.15],
		["DarkHalfGlow", 1.3],
	]
	for spec in omni_specs:
		var light := arena_root.get_node_or_null("Stage/%s" % str(spec[0])) as OmniLight3D
		if light == null:
			continue
		light.light_energy = float(spec[1])
		light.omni_attenuation = 1.4


static func _ensure_altar_and_ruins_style(arena_root: Node3D) -> void:
	var marble := marble_material()
	var gold := gold_material()
	var altar := arena_root.get_node_or_null("Altar") as Node3D
	if altar != null:
		for spec in [["Pedestal", marble], ["AltarDisc", marble], ["PedestalCrown", gold]]:
			var mesh_instance := altar.get_node_or_null(str(spec[0])) as MeshInstance3D
			if mesh_instance != null:
				mesh_instance.material_override = spec[1]
	var ruins := arena_root.get_node_or_null("Ruins") as Node3D
	if ruins != null:
		for child in ruins.get_children():
			if child is MeshInstance3D:
				(child as MeshInstance3D).material_override = marble


static func _ensure_altar_clear(arena_root: Node3D) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var tutorial_mode := tree != null and bool(tree.get_meta("tutorial_mode", false))
	var altar := arena_root.get_node_or_null("Altar") as Node3D
	if altar != null and tutorial_mode:
		# В обучении центр должен быть пустым: манекен стоит на площади.
		for node_name in ["Pedestal", "PedestalCrown", "PedestalCollision"]:
			var node := altar.get_node_or_null(str(node_name))
			if node != null:
				node.queue_free()
	var decor := arena_root.get_node_or_null("Decor") as Node3D
	if decor != null:
		for child in decor.get_children():
			var child_name := String(child.name)
			if child_name == "AltarCrystal" or child_name.begins_with("CrystalCluster"):
				child.queue_free()


static func _ensure_base_style(arena_root: Node3D) -> void:
	var specs := [
		["LightBase", Color(0.55, 0.85, 1.0)],
		["DarkBase", Color(0.68, 0.32, 1.0)],
	]
	for spec in specs:
		var base := arena_root.get_node_or_null("Bases/%s" % str(spec[0])) as Node3D
		if base == null or base.get_node_or_null("TeamRing") != null:
			continue
		var ring := MeshInstance3D.new()
		ring.name = "TeamRing"
		var torus := TorusMesh.new()
		torus.inner_radius = 4.7
		torus.outer_radius = 4.95
		torus.rings = 48
		torus.ring_segments = 8
		ring.mesh = torus
		ring.material_override = crystal_material(spec[1])
		ring.position.y = 0.24
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		base.add_child(ring)
		for child in base.get_children():
			if child is OmniLight3D:
				(child as OmniLight3D).light_energy = 1.0
				(child as OmniLight3D).omni_range = 8.0


static func build(root: Node3D) -> void:
	var mat_light := floor_light_material()
	var mat_dark := floor_dark_material()
	var mat_rock := rock_material()
	var mat_gold := gold_material()
	var mat_marble := marble_material()

	var stage := Node3D.new()
	stage.name = "Stage"
	root.add_child(stage)
	_add_environment(stage)

	var island := Node3D.new()
	island.name = "Island"
	root.add_child(island)
	_add_island(island, mat_light, mat_dark, mat_rock)

	var altar := Node3D.new()
	altar.name = "Altar"
	root.add_child(altar)
	_add_altar(altar, mat_marble, mat_gold, mat_rock)

	var ruins := Node3D.new()
	ruins.name = "Ruins"
	root.add_child(ruins)
	_add_ruins(ruins, mat_marble, mat_gold, mat_rock)

	var bases := Node3D.new()
	bases.name = "Bases"
	root.add_child(bases)
	_add_base(bases, 28.0, Color(0.55, 0.85, 1.0), mat_rock, "LightBase")
	_add_base(bases, -28.0, Color(0.68, 0.32, 1.0), mat_rock, "DarkBase")

	var decor := Node3D.new()
	decor.name = "Decor"
	root.add_child(decor)
	# Обучение: за забором ничего не строим (лес, кусты, камни, кристаллы,
	# жаровни). Остаются пол арены, четыре стены-забора, алтарь и бойцы.
	if _tutorial_mode_enabled():
		ensure_arena_features(root)
		return
	_add_braziers(decor, mat_gold, mat_rock)
	add_crystal_scatter(decor)
	add_bushes(root)
	ensure_perimeter_ridge(root)
	ensure_arena_features(root)


static func ensure_arena_features(arena_root: Node3D) -> void:
	var island := arena_root.get_node_or_null("Island") as Node3D
	var ruins := arena_root.get_node_or_null("Ruins") as Node3D
	if island != null:
		_ensure_light_floor(island)
		_ensure_visible_boundary_walls(island)
		_ensure_fence_collision(island)
		island.add_to_group("navigation_mesh_source_group", true)
	if ruins != null:
		for child in ruins.get_children():
			child.queue_free()
	_add_ground_overlay(arena_root)
	_ensure_boundary_wall_style(arena_root)
	_ensure_forest_lighting(arena_root)
	_ensure_altar_and_ruins_style(arena_root)
	_ensure_altar_clear(arena_root)
	_ensure_base_style(arena_root)
	_rebuild_decor(arena_root)
	_ensure_decor_collisions(arena_root)
	_ensure_navigation_region(arena_root)
	_hide_legacy_island_visuals(arena_root)
	if _tutorial_mode_enabled():
		apply_tutorial_look(arena_root)


static var _occupied: Array = []


static func _is_free(p: Vector3, radius: float, extra: float) -> bool:
	for entry in _occupied:
		var other: Vector3 = entry["pos"]
		var other_radius: float = entry["radius"]
		if Vector2(p.x, p.z).distance_to(Vector2(other.x, other.z)) < radius + other_radius + extra:
			return false
	return true


static func _occupy(p: Vector3, radius: float) -> void:
	_occupied.append({"pos": p, "radius": radius})


static func _hide_legacy_island_visuals(arena_root: Node3D) -> void:
	# Старые Floor/Cliffs/стены острова заменены GroundOverlay и ForestWalls.
	# Скрываем их вместе с тенями, иначе сквозь траву проступают тёмные камни.
	var island := arena_root.get_node_or_null("Island") as Node3D
	if island == null:
		return
	for node in island.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		mi.visible = false
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func _rebuild_decor(arena_root: Node3D) -> void:
	# Р—Р°РїРµС‡С‘РЅРЅС‹Р№ РІ СЃС†РµРЅСѓ РґРµРєРѕСЂ Р±РѕР»СЊС€Рµ РЅРµ РёСЃРїРѕР»СЊР·СѓРµС‚СЃСЏ: Р°СЂРµРЅР° С†РµР»РёРєРѕРј
	# СЃС‚СЂРѕРёС‚СЃСЏ РёР· РєРѕРґР°, РёРЅР°С‡Рµ РїСЂР°РІРєРё РІ СЂР°СЃРєР»Р°РґРєРµ РЅРµ РґРѕРµР·Р¶Р°СЋС‚ РґРѕ РёРіСЂС‹.
	_occupied.clear()
	for node_name in ["Decor", "Bushes"]:
		var old := arena_root.get_node_or_null(node_name)
		if old != null:
			arena_root.remove_child(old)
			old.queue_free()
	# В обучении декор за забором не создаётся: ни кустов, ни леса, ни камней.
	# Пустой Decor нужен как родитель для лавки/колодца из game.gd.
	if _tutorial_mode_enabled():
		var decor_empty := Node3D.new()
		decor_empty.name = "Decor"
		arena_root.add_child(decor_empty)
		return
	# РєСѓСЃС‚С‹ РїРµСЂРІС‹РјРё: РѕСЃС‚Р°Р»СЊРЅРѕР№ РґРµРєРѕСЂ РїРѕС‚РѕРј РѕР±С…РѕРґРёС‚ РёС… СЃС‚РѕСЂРѕРЅРѕР№
	add_bushes(arena_root)
	var decor := Node3D.new()
	decor.name = "Decor"
	arena_root.add_child(decor)
	_add_decor(decor, rock_material())
	add_bushes(arena_root)


static func _ensure_light_floor(island: Node3D) -> void:
	var floor_node := island.get_node_or_null("Floor") as MeshInstance3D
	if floor_node == null or floor_node.mesh == null or floor_node.mesh.get_surface_count() == 0:
		return
	var source_material := floor_node.mesh.surface_get_material(0) as StandardMaterial3D
	if source_material == null:
		return
	var material := source_material.duplicate() as StandardMaterial3D
	material.albedo_color = Color(0.82, 0.81, 0.76, 1.0)
	material.emission_enabled = true
	material.emission = Color(0.08, 0.075, 0.06)
	material.emission_energy_multiplier = 0.35
	material.roughness = 0.88
	floor_node.mesh.surface_set_material(0, material)


static func _ensure_visible_boundary_walls(island: Node3D) -> void:
	if island.get_node_or_null("BoundaryWall_North") != null:
		return
	var wall_material := StandardMaterial3D.new()
	wall_material.albedo_color = Color(0.46, 0.49, 0.54)
	wall_material.roughness = 0.92
	var wall_specs := [
		["BoundaryWall_North", Vector3(0.0, 0.7, HALF_Z - 1.0), Vector3(HALF_X * 2.0 - 2.0, 1.4, 1.0)],
		["BoundaryWall_South", Vector3(0.0, 0.7, -HALF_Z + 1.0), Vector3(HALF_X * 2.0 - 2.0, 1.4, 1.0)],
		["BoundaryWall_East", Vector3(HALF_X - 1.0, 0.7, 0.0), Vector3(1.0, 1.4, HALF_Z * 2.0 - 2.0)],
		["BoundaryWall_West", Vector3(-HALF_X + 1.0, 0.7, 0.0), Vector3(1.0, 1.4, HALF_Z * 2.0 - 2.0)],
	]
	for wall_spec in wall_specs:
		var wall := MeshInstance3D.new()
		wall.name = wall_spec[0]
		var box := BoxMesh.new()
		box.size = wall_spec[2]
		wall.mesh = box
		wall.material_override = wall_material
		wall.position = wall_spec[1]
		island.add_child(wall)
		if island.owner != null:
			wall.owner = island.owner


static func _ensure_fence_collision(island: Node3D) -> void:
	var fence := island.get_node_or_null("FenceCollision") as StaticBody3D
	if fence != null and fence.get_child_count() == 4:
		return
	if fence == null:
		fence = island.get_node_or_null("Walls") as StaticBody3D
	if fence == null:
		fence = StaticBody3D.new()
		island.add_child(fence)
	else:
		for old_shape in fence.get_children():
			fence.remove_child(old_shape)
			old_shape.free()
	fence.name = "FenceCollision"
	fence.collision_layer = 1
	fence.collision_mask = 1
	var wall_specs := [
		[Vector3(0.0, 0.7, HALF_Z - 1.0), Vector3(HALF_X * 2.0 - 2.0, 1.4, 1.0)],
		[Vector3(0.0, 0.7, -HALF_Z + 1.0), Vector3(HALF_X * 2.0 - 2.0, 1.4, 1.0)],
		[Vector3(HALF_X - 1.0, 0.7, 0.0), Vector3(1.0, 1.4, HALF_Z * 2.0 - 2.0)],
		[Vector3(-HALF_X + 1.0, 0.7, 0.0), Vector3(1.0, 1.4, HALF_Z * 2.0 - 2.0)],
	]
	for wall_spec in wall_specs:
		var collider := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = wall_spec[1]
		collider.shape = shape
		collider.position = wall_spec[0]
		fence.add_child(collider)
	if island.owner != null:
		fence.owner = island.owner
		for collider in fence.get_children():
			collider.owner = island.owner


static func _ensure_ruin_columns(ruins: Node3D) -> void:
	if ruins.get_node_or_null("RuinColumn_WestRear") != null:
		return
	var column_material := StandardMaterial3D.new()
	column_material.albedo_color = Color(0.58, 0.57, 0.54)
	column_material.roughness = 0.9
	var column_specs := [
		["RuinColumn_WestRear", Vector3(-15.0, 0.85, -1.1), 1.7, -5.0],
		["RuinColumn_WestFront", Vector3(-15.0, 0.6, 5.0), 1.2, 7.0],
		["RuinColumn_EastRear", Vector3(15.0, 1.1, -1.1), 2.2, 4.0],
		["RuinColumn_EastFront", Vector3(15.0, 0.8, 5.0), 1.6, -8.0],
	]
	for column_spec in column_specs:
		var column := MeshInstance3D.new()
		column.name = column_spec[0]
		var mesh := CylinderMesh.new()
		mesh.top_radius = 0.34
		mesh.bottom_radius = 0.48
		mesh.height = column_spec[2]
		mesh.radial_segments = 8
		column.mesh = mesh
		column.material_override = column_material
		column.position = column_spec[1]
		column.rotation_degrees.z = column_spec[3]
		ruins.add_child(column)
		if ruins.owner != null:
			column.owner = ruins.owner


static func _ensure_decor_collisions(arena_root: Node3D) -> void:
	var ruins := arena_root.get_node_or_null("Ruins") as Node3D
	if ruins != null:
		for child in ruins.get_children():
			if child is MeshInstance3D:
				_ensure_mesh_collision(child as MeshInstance3D)
	var decor := arena_root.get_node_or_null("Decor") as Node3D
	if decor != null:
		for child in decor.get_children():
			if child is Node3D and child.name.begins_with("CrystalCluster_"):
				_ensure_crystal_collision(child as Node3D)
			elif child is MeshInstance3D and (child as MeshInstance3D).mesh is SphereMesh and not child.has_meta("floating_decor"):
				_ensure_rock_collision(decor, child as MeshInstance3D)
	_ensure_shell_navigation_blocker(arena_root)
	arena_root.add_to_group(NAVIGATION_SOURCE_GROUP, true)


static func _ensure_mesh_collision(mesh_node: MeshInstance3D) -> void:
	for child in mesh_node.get_children():
		if child is StaticBody3D:
			return
	var mesh := mesh_node.mesh
	if mesh == null:
		return
	var shape_resource: Shape3D = null
	if mesh is BoxMesh:
		var box := BoxShape3D.new()
		box.size = (mesh as BoxMesh).size
		shape_resource = box
	elif mesh is CylinderMesh:
		var cylinder_mesh := mesh as CylinderMesh
		var cylinder := CylinderShape3D.new()
		cylinder.radius = maxf(cylinder_mesh.top_radius, cylinder_mesh.bottom_radius)
		cylinder.height = cylinder_mesh.height
		shape_resource = cylinder
	if shape_resource == null:
		return
	var body := StaticBody3D.new()
	body.name = mesh_node.name + "Collision"
	body.collision_layer = 1
	body.collision_mask = 1
	var collider := CollisionShape3D.new()
	collider.name = "Shape"
	collider.shape = shape_resource
	body.add_child(collider)
	mesh_node.add_child(body)
	if mesh_node.owner != null:
		body.owner = mesh_node.owner
		collider.owner = mesh_node.owner


static func _ensure_crystal_collision(cluster: Node3D) -> void:
	for child in cluster.get_children():
		if child is StaticBody3D:
			return
	var bounds := AABB()
	var found_shard := false
	for child in cluster.get_children():
		if child is MeshInstance3D and (child as MeshInstance3D).mesh != null:
			var shard := child as MeshInstance3D
			var shard_bounds := _transform_aabb(shard.mesh.get_aabb(), shard.transform)
			bounds = shard_bounds if not found_shard else bounds.merge(shard_bounds)
			found_shard = true
	if not found_shard:
		return
	var body := StaticBody3D.new()
	body.name = "CrystalCollision"
	body.collision_layer = 1
	body.collision_mask = 1
	var collider := CollisionShape3D.new()
	collider.name = "Shape"
	var crystal := CylinderShape3D.new()
	crystal.radius = maxf(0.55, maxf(bounds.size.x, bounds.size.z) * 0.46)
	crystal.height = maxf(0.9, bounds.size.y)
	collider.shape = crystal
	collider.position = Vector3(bounds.get_center().x, crystal.height * 0.5, bounds.get_center().z)
	body.add_child(collider)
	cluster.add_child(body)
	if cluster.owner != null:
		body.owner = cluster.owner
		collider.owner = cluster.owner


static func _ensure_rock_collision(parent: Node3D, rock: MeshInstance3D) -> void:
	var body_name := String(rock.name) + "Collision"
	if parent.get_node_or_null(body_name) != null:
		return
	var sphere := rock.mesh as SphereMesh
	if sphere == null:
		return
	var body := StaticBody3D.new()
	body.name = body_name
	body.collision_layer = 1
	body.collision_mask = 1
	body.transform = rock.transform
	var collider := CollisionShape3D.new()
	collider.name = "Shape"
	var rock_shape := SphereShape3D.new()
	rock_shape.radius = sphere.radius * 0.9
	collider.shape = rock_shape
	body.add_child(collider)
	parent.add_child(body)
	if parent.owner != null:
		body.owner = parent.owner
		collider.owner = parent.owner


static func _ensure_shell_navigation_blocker(arena_root: Node3D) -> void:
	var existing := arena_root.get_node_or_null("ShellNavBlocker") as StaticBody3D
	if existing != null:
		existing.collision_layer = 2
		existing.collision_mask = 0
		var existing_shape := existing.get_child(0) as CollisionShape3D if existing.get_child_count() > 0 else null
		if existing_shape != null and existing_shape.shape is CylinderShape3D:
			var blocker_shape := existing_shape.shape as CylinderShape3D
			blocker_shape.radius = 1.8
			blocker_shape.height = 5.0
			existing_shape.position = Vector3(0.0, 2.5, 0.0)
		return
	var body := StaticBody3D.new()
	body.name = "ShellNavBlocker"
	body.collision_layer = 2
	body.collision_mask = 0
	var collider := CollisionShape3D.new()
	collider.name = "Shape"
	var blocker := CylinderShape3D.new()
	blocker.radius = 1.8
	blocker.height = 5.0
	collider.shape = blocker
	collider.position = Vector3(0.0, 2.5, 0.0)
	body.add_child(collider)
	arena_root.add_child(body)
	if arena_root.owner != null:
		body.owner = arena_root.owner
		collider.owner = arena_root.owner


static func _ensure_navigation_region(arena_root: Node3D) -> void:
	var region := arena_root.get_node_or_null("ArenaNavigation") as NavigationRegion3D
	if region == null:
		region = NavigationRegion3D.new()
		region.name = "ArenaNavigation"
		arena_root.add_child(region)
		if arena_root.owner != null:
			region.owner = arena_root.owner
	var navigation_mesh := region.navigation_mesh
	if navigation_mesh == null:
		navigation_mesh = NavigationMesh.new()
		region.navigation_mesh = navigation_mesh
	navigation_mesh.agent_radius = 0.75
	navigation_mesh.agent_height = 1.75
	navigation_mesh.agent_max_climb = 0.25
	navigation_mesh.agent_max_slope = 40.0
	navigation_mesh.cell_size = 0.25
	navigation_mesh.cell_height = 0.25
	navigation_mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	navigation_mesh.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN
	navigation_mesh.geometry_source_group_name = NAVIGATION_SOURCE_GROUP
	navigation_mesh.geometry_collision_mask = 0xFFFFFFFF
	navigation_mesh.filter_baking_aabb = AABB(Vector3(-51.0, -0.2, -36.0), Vector3(102.0, 3.2, 72.0))
	_remove_navmesh_disc(navigation_mesh, Vector3.ZERO, 2.2)
	region.navigation_mesh = navigation_mesh
	# Bake off the main thread. A synchronous bake here froze the first frame
	# of every battle for hundreds of milliseconds on mobile/Web.
	region.bake_navigation_mesh(true)


static func _remove_navmesh_disc(navigation_mesh: NavigationMesh, center: Vector3, radius: float) -> void:
	var vertices := navigation_mesh.get_vertices()
	var kept: Array[PackedInt32Array] = []
	var center_2d := Vector2(center.x, center.z)
	for polygon_index in navigation_mesh.get_polygon_count():
		var polygon := navigation_mesh.get_polygon(polygon_index)
		var centroid := Vector2.ZERO
		for vertex_index in polygon:
			var vertex := vertices[vertex_index]
			centroid += Vector2(vertex.x, vertex.z)
		centroid /= float(polygon.size())
		if centroid.distance_to(center_2d) > radius:
			kept.append(polygon)
	navigation_mesh.clear_polygons()
	for polygon in kept:
		navigation_mesh.add_polygon(polygon)


static func _place_inside(pos: Vector3) -> Vector3:
	var p := pos
	var guard := 0
	while not _is_inside(p.x, p.z) and guard < 14:
		p.x *= 0.92
		p.z *= 0.92
		guard += 1
	return p


static func _add_environment(stage: Node3D) -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.025, 0.09, 0.24)
	sky_mat.sky_horizon_color = Color(0.13, 0.62, 0.69)
	sky_mat.sky_curve = 0.15
	sky_mat.ground_horizon_color = Color(0.1, 0.46, 0.55)
	sky_mat.ground_bottom_color = Color(0.02, 0.055, 0.13)
	sky_mat.sun_angle_max = 18.0
	sky_mat.sun_curve = 0.1

	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	# Previous background: BG_SKY (2); sky top (0.025, 0.09, 0.24), sky horizon (0.13, 0.62, 0.69), ground horizon (0.1, 0.46, 0.55), ground bottom (0.02, 0.055, 0.13).
	# Previous fog: Color(0.075, 0.06, 0.18), depth begin 48.0, depth end 78.0.
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.0, 0.0, 0.02)
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 1.0
	env.ambient_light_energy = 0.75
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_bloom = 0.08
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.0, 0.0, 0.02)
	env.fog_light_energy = 0.9
	env.fog_density = 0.16
	env.fog_depth_begin = 10.0
	env.fog_depth_end = 55.0
	env.fog_depth_curve = 1.15
	env.fog_sky_affect = 0.25
	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	stage.add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-48.0, 34.0, 0.0)
	sun.light_color = Color(0.78, 0.86, 1.0)
	sun.light_energy = 0.95
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 120.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	stage.add_child(sun)

	var fill := DirectionalLight3D.new()
	fill.name = "DarkFill"
	fill.rotation_degrees = Vector3(-26.0, 205.0, 0.0)
	fill.light_color = Color(0.55, 0.42, 0.95)
	fill.light_energy = 0.38
	stage.add_child(fill)

	var altar_glow := OmniLight3D.new()
	altar_glow.name = "AltarGlow"
	altar_glow.position = Vector3(0.0, 5.0, 0.0)
	altar_glow.light_color = Color(0.68, 0.45, 1.0)
	altar_glow.light_energy = 2.6
	altar_glow.omni_range = 20.0
	stage.add_child(altar_glow)

	var rim := OmniLight3D.new()
	rim.name = "WarmRim"
	rim.position = Vector3(-12.0, 6.0, -14.0)
	rim.light_color = Color(1.0, 0.82, 0.55)
	rim.light_energy = 1.6
	rim.omni_range = 26.0
	stage.add_child(rim)

	var light_half := OmniLight3D.new()
	light_half.name = "LightHalfGlow"
	light_half.position = Vector3(0.0, 7.0, -9.0)
	light_half.light_color = Color(0.55, 0.78, 1.0)
	light_half.light_energy = 1.5
	light_half.omni_range = 22.0
	stage.add_child(light_half)

	var dark_half := OmniLight3D.new()
	dark_half.name = "DarkHalfGlow"
	dark_half.position = Vector3(0.0, 7.0, 9.0)
	dark_half.light_color = Color(0.6, 0.34, 1.0)
	dark_half.light_energy = 1.7
	dark_half.omni_range = 22.0
	stage.add_child(dark_half)


static func _add_island(island: Node3D, mat_light: StandardMaterial3D, mat_dark: StandardMaterial3D, mat_rock: StandardMaterial3D) -> void:
	var floor_node := MeshInstance3D.new()
	floor_node.name = "Floor"
	floor_node.mesh = build_floor_mesh(mat_light, mat_dark)
	island.add_child(floor_node)

	var skirt := SurfaceTool.new()
	var skirt_mesh := ArrayMesh.new()
	skirt.begin(Mesh.PRIMITIVE_TRIANGLES)
	skirt.set_material(mat_rock)
	var segments := 64
	for i in segments:
		var a0 := TAU * float(i) / float(segments)
		var a1 := TAU * float(i + 1) / float(segments)
		var p0 := _shape_point(a0, 1.0)
		var p1 := _shape_point(a1, 1.0)
		var deep0 := -7.0 - 2.5 * (0.5 + 0.5 * sin(a0 * 4.0 + 0.7))
		var deep1 := -7.0 - 2.5 * (0.5 + 0.5 * sin(a1 * 4.0 + 0.7))
		_add_quad(skirt, Vector3(p0.x, 0.0, p0.y), Vector3(p1.x, 0.0, p1.y), Vector3(p1.x, deep1, p1.y), Vector3(p0.x, deep0, p0.y))
		for k in 3:
			var t0 := float(k) / 3.0
			var t1 := float(k + 1) / 3.0
			var r0 := 1.0 - 0.55 * t0
			var r1 := 1.0 - 0.55 * t1
			var y0 := deep0 - 3.2 * t0
			var y1 := deep1 - 3.2 * t1
			_add_quad(skirt,
				Vector3(p0.x * r0, y0, p0.y * r0),
				Vector3(p1.x * r0, y0, p1.y * r0),
				Vector3(p1.x * r1, y1, p1.y * r1),
				Vector3(p0.x * r1, y1, p0.y * r1))
	skirt.generate_normals()
	skirt.commit(skirt_mesh)
	var skirt_node := MeshInstance3D.new()
	skirt_node.name = "Cliffs"
	skirt_node.mesh = skirt_mesh
	island.add_child(skirt_node)

	var body := StaticBody3D.new()
	body.name = "GroundBody"
	island.add_child(body)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(HALF_X * 2.0 - 2.0, 3.0, HALF_Z * 2.0 - 2.0)
	col.shape = shape
	col.position = Vector3(0.0, -1.5, 0.0)
	body.add_child(col)

	var walls := StaticBody3D.new()
	walls.name = "FenceCollision"
	island.add_child(walls)
	var wall_specs := [
		[Vector3(HALF_X - 1.0, 0.7, 0.0), Vector3(1.0, 1.4, HALF_Z * 2.0 - 2.0)],
		[Vector3(-HALF_X + 1.0, 0.7, 0.0), Vector3(1.0, 1.4, HALF_Z * 2.0 - 2.0)],
		[Vector3(0.0, 0.7, HALF_Z - 1.0), Vector3(HALF_X * 2.0 - 2.0, 1.4, 1.0)],
		[Vector3(0.0, 0.7, -HALF_Z + 1.0), Vector3(HALF_X * 2.0 - 2.0, 1.4, 1.0)],
	]
	for spec in wall_specs:
		var wc := CollisionShape3D.new()
		var ws := BoxShape3D.new()
		ws.size = spec[1]
		wc.shape = ws
		wc.position = spec[0]
		walls.add_child(wc)


static func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	var uv_scale := 1.0 / 10.0
	st.set_uv(Vector2(a.x, a.z) * uv_scale)
	st.add_vertex(a)
	st.set_uv(Vector2(b.x, b.z) * uv_scale)
	st.add_vertex(b)
	st.set_uv(Vector2(c.x, c.z) * uv_scale)
	st.add_vertex(c)
	st.set_uv(Vector2(a.x, a.z) * uv_scale)
	st.add_vertex(a)
	st.set_uv(Vector2(c.x, c.z) * uv_scale)
	st.add_vertex(c)
	st.set_uv(Vector2(d.x, d.z) * uv_scale)
	st.add_vertex(d)


static func _add_altar(altar: Node3D, mat_marble: StandardMaterial3D, mat_gold: StandardMaterial3D, mat_rock: StandardMaterial3D) -> void:
	var disc := MeshInstance3D.new()
	disc.name = "AltarDisc"
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 5.9
	cylinder.bottom_radius = 6.1
	cylinder.height = 0.16
	cylinder.radial_segments = 48
	disc.mesh = cylinder
	disc.material_override = mat_rock
	disc.position = Vector3(0.0, 0.06, 0.0)
	altar.add_child(disc)

	var pedestal := MeshInstance3D.new()
	pedestal.name = "Pedestal"
	var ped_mesh := CylinderMesh.new()
	ped_mesh.top_radius = 1.55
	ped_mesh.bottom_radius = 1.75
	ped_mesh.height = 0.45
	ped_mesh.radial_segments = 12
	pedestal.mesh = ped_mesh
	pedestal.material_override = mat_rock
	pedestal.position = Vector3(0.0, 0.22, 0.0)
	altar.add_child(pedestal)

	var crown := MeshInstance3D.new()
	crown.name = "PedestalCrown"
	var crown_mesh := TorusMesh.new()
	crown_mesh.inner_radius = 0.95
	crown_mesh.outer_radius = 1.15
	crown_mesh.rings = 32
	crown_mesh.ring_segments = 8
	crown.mesh = crown_mesh
	crown.material_override = mat_gold
	crown.position = Vector3(0.0, 0.5, 0.0)
	altar.add_child(crown)



static func _add_ruins(ruins: Node3D, mat_marble: StandardMaterial3D, mat_gold: StandardMaterial3D, mat_rock: StandardMaterial3D) -> void:
	for side in [-1.0, 1.0]:
		var block := MeshInstance3D.new()
		var block_mesh := BoxMesh.new()
		block_mesh.size = Vector3(2.6, 0.9, 1.4)
		block.mesh = block_mesh
		block.material_override = mat_rock
		block.position = Vector3(15.0 * side, 0.45, 2.0)
		block.rotation_degrees = Vector3(0.0, 24.0 * side, 6.0 * side)
		ruins.add_child(block)


static func _add_base(bases: Node3D, z: float, color: Color, mat_rock: StandardMaterial3D, node_name: String) -> void:
	var base := Node3D.new()
	base.name = node_name
	base.position = Vector3(0.0, 0.0, z)
	bases.add_child(base)

	var platform := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 4.8
	mesh.bottom_radius = 5.05
	mesh.height = 0.18
	mesh.radial_segments = 40
	platform.mesh = mesh
	platform.material_override = mat_rock
	platform.position = Vector3(0.0, 0.09, 0.0)
	base.add_child(platform)

	var team_ring := MeshInstance3D.new()
	team_ring.name = "TeamRing"
	var torus := TorusMesh.new()
	torus.inner_radius = 4.7
	torus.outer_radius = 4.95
	torus.rings = 48
	torus.ring_segments = 8
	team_ring.mesh = torus
	team_ring.material_override = crystal_material(color)
	team_ring.position.y = 0.24
	team_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	base.add_child(team_ring)


	for i in 5:
		var ang := TAU * float(i) / 5.0
		var pylon := MeshInstance3D.new()
		var pylon_mesh := CylinderMesh.new()
		pylon_mesh.top_radius = 0.0
		pylon_mesh.bottom_radius = 0.32
		pylon_mesh.height = 1.9
		pylon_mesh.radial_segments = 6
		pylon.mesh = pylon_mesh
		pylon.material_override = crystal_material(color)
		pylon.position = Vector3(cos(ang) * 4.45, 0.95, sin(ang) * 4.45)
		base.add_child(pylon)

	var light := OmniLight3D.new()
	light.position = Vector3(0.0, 2.4, 0.0)
	light.light_color = color
	light.light_energy = 1.0
	light.omni_range = 8.0
	base.add_child(light)


static func _kaykit_scene(parent: Node3D, scene: PackedScene, pos: Vector3, rot_y: float, scale_factor: float, node_name := "") -> Node3D:
	if scene == null:
		return null
	var node := scene.instantiate() as Node3D
	if node == null:
		return null
	if not node_name.is_empty():
		node.name = node_name
	node.position = pos
	node.rotation_degrees.y = rot_y
	node.scale = Vector3.ONE * scale_factor
	parent.add_child(node)
	return node


static func _add_pillar_collision(node: Node3D, radius: float, height: float) -> void:
	if node == null or node.get_node_or_null("PillarCollision") != null:
		return
	var body := StaticBody3D.new()
	body.name = "PillarCollision"
	body.collision_layer = 1
	body.collision_mask = 1
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = radius
	cylinder.height = height
	shape.shape = cylinder
	shape.position = Vector3(0.0, height * 0.5, 0.0)
	body.add_child(shape)
	node.add_child(body)


static func _disable_shadows(node: Node) -> void:
	if node == null:
		return
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for child in node.get_children():
		_disable_shadows(child)


static func _add_kaykit_tree(parent: Node3D, pos: Vector3, scale_factor: float, index: int) -> void:
	if KAYKIT_TREE_SCENES.is_empty():
		return
	var scene: PackedScene = KAYKIT_TREE_SCENES[index % KAYKIT_TREE_SCENES.size()]
	var tree := _kaykit_scene(parent, scene, pos, float(index) * 47.0, scale_factor, "KayKitTree_%02d" % index)
	if tree == null:
		return
	# Деревья стоят за стеной: их тени не попадают на арену, а shadow pass стоит дорого.
	_disable_shadows(tree)
	var visibility_body := StaticBody3D.new()
	visibility_body.name = "VisibilityOccluder"
	visibility_body.collision_layer = 2
	visibility_body.collision_mask = 0
	var visibility_shape := CollisionShape3D.new()
	var visibility_capsule := CapsuleShape3D.new()
	visibility_capsule.radius = 1.2
	visibility_capsule.height = 5.5
	visibility_shape.shape = visibility_capsule
	visibility_shape.position = Vector3(0.0, 2.75, 0.0)
	visibility_body.add_child(visibility_shape)
	tree.add_child(visibility_body)


static func _add_kaykit_rock(parent: Node3D, pos: Vector3, size: float, index: int) -> void:
	if KAYKIT_ROCK_SCENES.is_empty():
		return
	var scene: PackedScene = KAYKIT_ROCK_SCENES[index % KAYKIT_ROCK_SCENES.size()]
	var rock := _kaykit_scene(parent, scene, pos, float(index) * 63.0, size, "KayKitRock_%02d" % index)
	_disable_shadows(rock)


static func _add_kaykit_torch(parent: Node3D, pos: Vector3, scale_factor := 1.0, with_light := true) -> void:
	var torch := _kaykit_scene(parent, KAYKIT_TORCH_SCENE, pos, 0.0, scale_factor, "KayKitTorch")
	if torch == null:
		return
	_disable_shadows(torch)
	if not with_light:
		return
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.64, 0.3)
	light.light_energy = 1.8
	light.omni_range = 7.0
	light.position = Vector3(0.0, 1.6, 0.0)
	torch.add_child(light)


static func _world_shape_point(ang: float, scale: float) -> Vector2:
	var wobble := 1.0 + 0.05 * sin(ang * 3.0 + 0.4) + 0.04 * sin(ang * 5.0 + 1.2) + 0.025 * sin(ang * 9.0 + 2.4)
	return Vector2(cos(ang) * ARENA_HALF_X * scale * wobble, sin(ang) * ARENA_HALF_Z * scale * wobble)


static func _perimeter_point(ang: float, margin_x: float, margin_z: float) -> Vector2:
	var dir := Vector2(cos(ang), sin(ang))
	var half_x := ARENA_HALF_X + margin_x
	var half_z := ARENA_HALF_Z + margin_z
	var tx := half_x / maxf(absf(dir.x), 0.001)
	var tz := half_z / maxf(absf(dir.y), 0.001)
	return dir * minf(tx, tz)


static func _add_kaykit_structures(decor: Node3D) -> void:
	if decor == null:
		return
	# Алтарь: только кольцо резных колонн. Свечи убраны с площадки совсем —
	# и в бою, и в обучении они мешали читать центр арены.
	for i in 8:
		var ang := TAU * float(i) / 8.0 + PI / 8.0
		var pos := Vector3(cos(ang) * 7.4, 0.0, sin(ang) * 7.4)
		var pillar := _kaykit_scene(decor, KAYKIT_PILLAR_DECORATED_SCENE, pos, rad_to_deg(-ang) + 90.0, 0.95, "AltarPillar_%02d" % i)
		_add_pillar_collision(pillar, 1.0, 4.0)
	# Базы: колонны в цветах команды. Факелы и знамёна убраны: огонь и
	# висящие полотнища читались как баги, а не как декор.
	for team in [0, 1]:
		var base_z := 28.0 if team == 0 else -28.0
		for i in 6:
			var ang := TAU * float(i) / 6.0
			var pos := Vector3(cos(ang) * 7.2, 0.0, base_z + sin(ang) * 7.2)
			var pillar := _kaykit_scene(decor, KAYKIT_PILLAR_SCENE, pos, rad_to_deg(-ang) + 90.0, 0.8, "BasePillar_%d_%02d" % [team, i])
			_add_pillar_collision(pillar, 1.0, 4.0)
	# Руины и упавшие колонны убраны: внутри арены не должно быть каменных обломков.


static func _add_decor(decor: Node3D, _mat_rock: StandardMaterial3D) -> void:
	# Один двухрядный пояс леса сразу за стеной. Внешние кольца (9–22 м от
	# стены) убраны 28.11.2026: бой видит только 10 м вокруг героя, дальше
	# чёрный туман, поэтому 50 деревьев и валунов давали draw calls и ноль
	# картинки. Ближний пояс по-прежнему закрывает горизонт у стены.
	_add_forest_ring(decor)
	_add_kaykit_structures(decor)


## Лес за стеной: два ряда на 2.6–6.8 м от периметра, сгруппированные в
## MultiMesh по варианту дерева (5 draw calls вместо 56). Коллайдеры не нужны:
## игрок за FenceCollision не попадает, а лучи видимости героев не выходят за
## прямоугольник арены, так что стволы на линии огня всё равно не стоят.
static func _add_forest_ring(decor: Node3D) -> void:
	var rows := [
		{"count": 18, "margin": 2.6, "jitter": 1.0, "offset": 0.11},
		{"count": 18, "margin": 5.4, "jitter": 1.4, "offset": 0.37},
	]
	var transforms_by_variant: Dictionary = {}
	var variants := [0, 2, 4, 7, 10]
	var instance_index := 0
	for row in rows:
		var row_count := int(row["count"])
		for i in row_count:
			var ang := TAU * float(i) / float(row_count) + float(row["offset"])
			var margin := float(row["margin"]) + float(row["jitter"]) * (0.5 + 0.5 * sin(float(instance_index) * 1.7))
			var p := _perimeter_point(ang, margin, margin)
			var scale_factor := 1.05 + 0.3 * sin(float(instance_index) * 1.3 + 0.4)
			var variant := int(variants[instance_index % variants.size()])
			if not transforms_by_variant.has(variant):
				transforms_by_variant[variant] = []
			var basis := Basis(Vector3.UP, float(instance_index) * 1.37 + 0.4).scaled(Vector3.ONE * scale_factor)
			var transforms: Array = transforms_by_variant[variant]
			transforms.append(Transform3D(basis, Vector3(p.x, 0.0, p.y)))
			transforms_by_variant[variant] = transforms
			instance_index += 1
	for variant in transforms_by_variant.keys():
		_add_tree_batch(decor, int(variant), transforms_by_variant[variant])


static func _tree_mesh(scene: PackedScene) -> Mesh:
	if scene == null:
		return null
	var root := scene.instantiate()
	if root == null:
		return null
	var mesh: Mesh = null
	if root is MeshInstance3D:
		mesh = (root as MeshInstance3D).mesh
	else:
		for node in root.find_children("*", "MeshInstance3D", true, false):
			var mesh_instance := node as MeshInstance3D
			if mesh_instance.mesh != null:
				mesh = mesh_instance.mesh
				break
	root.free()
	return mesh


## Собирает MultiMesh одного варианта дерева. Тени выключены: пояс стоит за
## стеной, его тени на арену не попадают, а shadow pass на WebGL дорогой.
static func _add_tree_batch(decor: Node3D, variant: int, transforms: Array) -> void:
	if transforms.is_empty():
		return
	var mesh := _tree_mesh(KAYKIT_TREE_SCENES[variant])
	if mesh == null:
		return
	var multi_mesh := MultiMesh.new()
	multi_mesh.transform_format = MultiMesh.TRANSFORM_3D
	multi_mesh.mesh = mesh
	multi_mesh.instance_count = transforms.size()
	for index in transforms.size():
		multi_mesh.set_instance_transform(index, transforms[index])
	var batch := MultiMeshInstance3D.new()
	batch.name = "ForestTrees_%02d" % variant
	batch.multimesh = multi_mesh
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	decor.add_child(batch)


static func _add_tree(parent: Node3D, pos: Vector3, scale_factor: float, dark: bool, trunk_mat: StandardMaterial3D, green_mat: StandardMaterial3D, gold_mat: StandardMaterial3D, dark_mat: StandardMaterial3D) -> void:
	var tree := Node3D.new()
	tree.position = pos
	tree.scale = Vector3.ONE * scale_factor
	parent.add_child(tree)

	var trunk := MeshInstance3D.new()
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.18
	trunk_mesh.bottom_radius = 0.3
	trunk_mesh.height = 3.2
	trunk_mesh.radial_segments = 6
	trunk.mesh = trunk_mesh
	trunk.material_override = trunk_mat
	trunk.position = Vector3(0.0, 1.6, 0.0)
	trunk.rotation_degrees = Vector3(0.0, 0.0, 5.0 if dark else 0.0)
	tree.add_child(trunk)

	for i in 3:
		var leaves := MeshInstance3D.new()
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 1.5 - float(i) * 0.32
		cone.height = 1.7
		cone.radial_segments = 7
		leaves.mesh = cone
		leaves.material_override = dark_mat if dark else (green_mat if i % 2 == 0 else gold_mat)
		leaves.position = Vector3(0.0, 2.6 + float(i) * 0.85, 0.0)
		tree.add_child(leaves)

	var visibility_body := StaticBody3D.new()
	visibility_body.name = "VisibilityOccluder"
	visibility_body.collision_layer = 2
	visibility_body.collision_mask = 0
	var visibility_shape := CollisionShape3D.new()
	var visibility_capsule := CapsuleShape3D.new()
	visibility_capsule.radius = 1.35
	visibility_capsule.height = 5.4
	visibility_shape.shape = visibility_capsule
	visibility_shape.position = Vector3(0.0, 2.7, 0.0)
	visibility_body.add_child(visibility_shape)
	tree.add_child(visibility_body)
	_add_tree_body(tree, 0.5, 4.0)


static func _add_tree_body(tree: Node3D, radius: float, height: float) -> void:
	var body := StaticBody3D.new()
	body.name = "TreeCollision"
	body.collision_layer = 1
	body.collision_mask = 1
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = radius
	cylinder.height = height
	shape.shape = cylinder
	shape.position = Vector3(0.0, height * 0.5, 0.0)
	body.add_child(shape)
	tree.add_child(body)


static func _add_glowing_tree(parent: Node3D, pos: Vector3, scale_factor: float, tree_index: int) -> void:
	var tree := GLOWING_TREE_SCENE.instantiate() as Node3D
	if tree == null:
		return
	tree.name = "GlowingLightTree_%02d" % tree_index
	tree.position = pos
	tree.scale = Vector3.ONE * 4.8 * scale_factor
	parent.add_child(tree)

	var visibility_body := StaticBody3D.new()
	visibility_body.name = "VisibilityOccluder"
	visibility_body.collision_layer = 2
	visibility_body.collision_mask = 0
	var visibility_shape := CollisionShape3D.new()
	var visibility_capsule := CapsuleShape3D.new()
	visibility_capsule.radius = 0.17
	visibility_capsule.height = 0.9
	visibility_shape.shape = visibility_capsule
	visibility_shape.position = Vector3(0.0, 0.5, 0.0)
	visibility_body.add_child(visibility_shape)
	tree.add_child(visibility_body)
	_add_tree_body(tree, 0.22, 1.0)


static func _add_rock(parent: Node3D, pos: Vector3, size: float, mat: StandardMaterial3D, floating := false) -> void:
	var rock := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = size
	mesh.height = size * 1.4
	mesh.radial_segments = 6
	mesh.rings = 3
	rock.mesh = mesh
	rock.material_override = mat
	rock.position = pos
	rock.scale = Vector3(1.0, 0.7 + 0.3 * sin(pos.x), 1.0)
	rock.rotation = Vector3(pos.x * 0.3, pos.z * 0.2, pos.y * 0.4)
	if floating:
		rock.rotation_degrees = Vector3(20.0 * sin(pos.x), pos.y * 12.0, 15.0 * cos(pos.z))
		rock.set_meta("floating_decor", true)
	parent.add_child(rock)


static func _add_crystal_cluster(parent: Node3D, pos: Vector3, color: Color, size: float, cluster_name := "CrystalCluster") -> void:
	var cluster := Node3D.new()
	cluster.name = cluster_name
	cluster.position = pos
	parent.add_child(cluster)
	var mat := crystal_material(color)
	for i in 4:
		var shard := MeshInstance3D.new()
		shard.name = "Shard_%d" % (i + 1)
		var mesh := PrismMesh.new()
		mesh.left_to_right = 0.5
		mesh.size = Vector3(0.45, size * (0.6 + 0.3 * float(i % 2)), 0.45)
		shard.mesh = mesh
		shard.material_override = mat
		shard.position = Vector3(cos(i * 1.7) * 0.5, size * 0.3, sin(i * 1.7) * 0.5)
		shard.rotation_degrees = Vector3(18.0 * cos(i * 1.2), i * 42.0, 12.0 * sin(i * 2.0))
		cluster.add_child(shard)
	var light := OmniLight3D.new()
	light.name = "CrystalGlow"
	light.position = Vector3(0.0, size * 0.7, 0.0)
	light.light_color = color
	light.light_energy = 0.8
	light.omni_range = 4.5
	cluster.add_child(light)


static func add_crystal_scatter(parent: Node3D) -> void:
	if parent == null or parent.get_node_or_null("CrystalCluster_01") != null:
		return
	var spots := [
		[Vector3(-34.0, 0.0, 20.0), Color(0.68, 0.34, 1.0), 2.0],
		[Vector3(34.0, 0.0, 20.0), Color(0.68, 0.34, 1.0), 1.8],
		[Vector3(-34.0, 0.0, -20.0), Color(0.5, 0.3, 1.0), 1.6],
		[Vector3(34.0, 0.0, -20.0), Color(0.4, 0.75, 1.0), 1.4],
	]
	for index in spots.size():
		var spot: Array = spots[index]
		_add_crystal_cluster(parent, _place_inside(spot[0]), spot[1], spot[2], "CrystalCluster_%02d" % (index + 1))


static func add_bushes(arena: Node3D) -> void:
	if arena == null or arena.get_node_or_null("Bushes") != null:
		return
	var bushes := Node3D.new()
	bushes.name = "Bushes"
	arena.add_child(bushes)
	var spots: Array[Vector3] = [
		Vector3(18.0, 0.0, 10.0),
		Vector3(-10.0, 0.0, 20.0),
		Vector3(-22.0, 0.0, -8.0),
		Vector3(8.0, 0.0, -20.0),
		Vector3(21.0, 0.0, -12.0),
	]
	for index in spots.size():
		var zone := Area3D.new()
		zone.name = "BushZone_%02d" % (index + 1)
		zone.position = spots[index]
		_occupy(zone.position, BUSH_SHELTER_RADIUS)
		zone.collision_layer = 0
		zone.collision_mask = 1
		bushes.add_child(zone)
		var detection := CollisionShape3D.new()
		detection.name = "StealthRange"
		detection.position = Vector3(0.0, 1.5, 0.0)
		var shape := SphereShape3D.new()
		shape.radius = BUSH_SHELTER_RADIUS
		detection.shape = shape
		zone.add_child(detection)
	rebuild_bush_visuals(bushes)


static func rebuild_bush_visuals(bushes_root: Node3D) -> void:
	var old_visuals := bushes_root.get_node_or_null("BushVisuals")
	if old_visuals != null:
		bushes_root.remove_child(old_visuals)
		old_visuals.free()
	var zones: Array[Area3D] = []
	for child in bushes_root.get_children():
		if child is Area3D and child.name.begins_with("BushZone_"):
			var zone := child as Area3D
			zones.append(zone)
			var old_visual := zone.get_node_or_null("BushVisual")
			if old_visual != null:
				zone.remove_child(old_visual)
				old_visual.free()
	if zones.is_empty():
		return
	var source_root := BUSH_SCENE.instantiate() as Node3D
	if source_root == null:
		return
	bushes_root.add_child(source_root)
	var mesh_specs: Array[Dictionary] = []
	var model_bounds := AABB()
	var found_mesh := false
	var pending: Array[Node] = [source_root]
	while not pending.is_empty():
		var current: Node = pending.pop_back()
		if current is MeshInstance3D:
			var mesh_instance := current as MeshInstance3D
			if mesh_instance.mesh != null:
				var local_transform := source_root.global_transform.affine_inverse() * mesh_instance.global_transform
				var mesh_bounds := _transform_aabb(mesh_instance.get_aabb(), local_transform)
				model_bounds = mesh_bounds if not found_mesh else model_bounds.merge(mesh_bounds)
				found_mesh = true
				mesh_specs.append({"mesh": mesh_instance.mesh, "transform": local_transform, "name": mesh_instance.name})
		for child in current.get_children():
			pending.append(child)
	bushes_root.remove_child(source_root)
	source_root.free()
	if not found_mesh or model_bounds.size.y <= 0.0:
		return
	var visual_scale := BUSH_TARGET_HEIGHT / model_bounds.size.y
	var visual_root := Node3D.new()
	visual_root.name = "BushVisuals"
	bushes_root.add_child(visual_root)
	if bushes_root.owner != null:
		_assign_owner_recursive(visual_root, bushes_root.owner)
	var cluster_offsets: Array[Vector2] = [
		Vector2(0.0, 0.0),
		Vector2(1.35, 0.7),
		Vector2(-1.15, 0.85),
		Vector2(0.35, -1.35),
	]
	for offset_index in cluster_offsets.size():
		cluster_offsets[offset_index] *= BUSH_CLUSTER_SPREAD
	var cluster_scales: Array[float] = [1.0, 0.86, 0.92, 0.78]
	var instance_count := zones.size() * cluster_offsets.size()
	for mesh_spec in mesh_specs:
		var multi_mesh := MultiMesh.new()
		multi_mesh.transform_format = MultiMesh.TRANSFORM_3D
		multi_mesh.mesh = mesh_spec["mesh"]
		multi_mesh.instance_count = instance_count
		var mesh_batch := MultiMeshInstance3D.new()
		mesh_batch.name = "%sBatch" % mesh_spec["name"]
		mesh_batch.multimesh = multi_mesh
		mesh_batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		visual_root.add_child(mesh_batch)
		var instance_index := 0
		for zone_index in zones.size():
			var zone := zones[zone_index]
			for slot in cluster_offsets.size():
				var offset := cluster_offsets[slot]
				var instance_scale := visual_scale * cluster_scales[slot]
				var plant_position := zone.position + Vector3(offset.x, 0.0, offset.y)
				plant_position.y = -model_bounds.position.y * instance_scale
				var basis := Basis(Vector3.UP, float(zone_index) * 1.7 + float(slot) * 2.1).scaled(Vector3.ONE * instance_scale)
				var placement := Transform3D(basis, plant_position)
				multi_mesh.set_instance_transform(instance_index, placement * mesh_spec["transform"])
				instance_index += 1
	if bushes_root.owner != null:
		_assign_owner_recursive(visual_root, bushes_root.owner)


static func _assign_owner_recursive(node: Node, scene_owner: Node) -> void:
	node.owner = scene_owner
	for child in node.get_children():
		_assign_owner_recursive(child, scene_owner)


static func _combined_model_aabb(model_root: Node3D) -> AABB:
	var bounds := AABB()
	var found_mesh := false
	var pending: Array[Dictionary] = [{"node": model_root, "transform": Transform3D.IDENTITY}]
	while not pending.is_empty():
		var entry: Dictionary = pending.pop_back()
		var current := entry["node"] as Node3D
		var current_transform: Transform3D = entry["transform"]
		if current is MeshInstance3D:
			var mesh_instance := current as MeshInstance3D
			if mesh_instance.mesh != null:
				var mesh_bounds := _transform_aabb(mesh_instance.get_aabb(), current_transform)
				bounds = mesh_bounds if not found_mesh else bounds.merge(mesh_bounds)
				found_mesh = true
		for child in current.get_children():
			if child is Node3D:
				pending.append({"node": child, "transform": current_transform * (child as Node3D).transform})
	return bounds


static func _transform_aabb(source: AABB, transform: Transform3D) -> AABB:
	var result := AABB()
	var found_point := false
	for x in [source.position.x, source.end.x]:
		for y in [source.position.y, source.end.y]:
			for z in [source.position.z, source.end.z]:
				var point := transform * Vector3(x, y, z)
				result = AABB(point, Vector3.ZERO) if not found_point else result.expand(point)
				found_point = true
	return result


static func _add_braziers(parent: Node3D, mat_gold: StandardMaterial3D, mat_rock: StandardMaterial3D) -> void:
	var spots := [
		Vector3(-24.0, 0.0, -16.0), Vector3(24.0, 0.0, -16.0),
		Vector3(-24.0, 0.0, 16.0), Vector3(24.0, 0.0, 16.0),
	]
	var flame_mat := glow_material(Color(1.0, 0.62, 0.24), 3.4)
	for spot in spots:
		var brazier := Node3D.new()
		brazier.position = _place_inside(spot)
		parent.add_child(brazier)
		var post := MeshInstance3D.new()
		var post_mesh := CylinderMesh.new()
		post_mesh.top_radius = 0.16
		post_mesh.bottom_radius = 0.28
		post_mesh.height = 1.5
		post_mesh.radial_segments = 6
		post.mesh = post_mesh
		post.material_override = mat_rock
		post.position = Vector3(0.0, 0.75, 0.0)
		brazier.add_child(post)
		var bowl := MeshInstance3D.new()
		var bowl_mesh := CylinderMesh.new()
		bowl_mesh.top_radius = 0.42
		bowl_mesh.bottom_radius = 0.24
		bowl_mesh.height = 0.28
		bowl_mesh.radial_segments = 8
		bowl.mesh = bowl_mesh
		bowl.material_override = mat_gold
		bowl.position = Vector3(0.0, 1.62, 0.0)
		brazier.add_child(bowl)
		var flame := MeshInstance3D.new()
		var flame_mesh := SphereMesh.new()
		flame_mesh.radius = 0.26
		flame_mesh.height = 0.72
		flame_mesh.radial_segments = 6
		flame_mesh.rings = 3
		flame.mesh = flame_mesh
		flame.material_override = flame_mat
		flame.position = Vector3(0.0, 1.95, 0.0)
		brazier.add_child(flame)
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.66, 0.34)
		light.light_energy = 2.4
		light.omni_range = 9.0
		light.position = Vector3(0.0, 2.1, 0.0)
		brazier.add_child(light)


static func _add_rim(parent: Node3D, mat_rock: StandardMaterial3D) -> void:
	var segments := 46
	for i in segments:
		var ang := TAU * float(i) / float(segments)
		var p := _shape_point(ang, 0.985)
		var stone := MeshInstance3D.new()
		var mesh := SphereMesh.new()
		var size := 1.0 + 0.35 * sin(float(i) * 2.3)
		mesh.radius = size
		mesh.height = size * 1.2
		mesh.radial_segments = 5
		mesh.rings = 2
		stone.mesh = mesh
		stone.material_override = mat_rock
		stone.position = Vector3(p.x, -0.25 + 0.15 * sin(float(i) * 1.7), p.y)
		stone.rotation = Vector3(0.2 * sin(float(i)), ang, 0.15 * cos(float(i) * 0.7))
		stone.scale = Vector3(1.0, 0.55, 1.0)
		parent.add_child(stone)


static func ensure_perimeter_ridge(arena: Node3D) -> void:
	if arena == null or arena.get_node_or_null("PerimeterRidge") != null:
		return
	# Обучение: void-задник (128 сегментов до 10 км) и 96 коллайдеров за забором
	# не видны с камеры урока. Кадр и так обрезан стеной.
	if _tutorial_mode_enabled():
		return

	var island := arena.get_node_or_null("Island") as Node3D
	var island_scale := island.scale if island != null else Vector3.ONE
	var ridge := Node3D.new()
	ridge.name = "PerimeterRidge"
	arena.add_child(ridge)

	var void_surface := SurfaceTool.new()
	void_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var void_segments := 128
	var void_outer_scale := 100.0
	for index in void_segments:
		var angle0 := TAU * float(index) / float(void_segments)
		var angle1 := TAU * float(index + 1) / float(void_segments)
		var inner0 := _shape_point(angle0, 0.985)
		var inner1 := _shape_point(angle1, 0.985)
		var outer0 := Vector2(cos(angle0) * HALF_X * void_outer_scale, sin(angle0) * HALF_Z * void_outer_scale)
		var outer1 := Vector2(cos(angle1) * HALF_X * void_outer_scale, sin(angle1) * HALF_Z * void_outer_scale)
		_add_quad(void_surface,
			Vector3(inner0.x * island_scale.x, 0.0, inner0.y * island_scale.z),
			Vector3(outer0.x * island_scale.x, 0.0, outer0.y * island_scale.z),
			Vector3(outer1.x * island_scale.x, 0.0, outer1.y * island_scale.z),
			Vector3(inner1.x * island_scale.x, 0.0, inner1.y * island_scale.z))
	void_surface.generate_normals()
	var void_mesh := ArrayMesh.new()
	void_surface.commit(void_mesh)
	var void_backdrop := MeshInstance3D.new()
	void_backdrop.name = "VoidBlackout"
	void_backdrop.mesh = void_mesh
	void_backdrop.position.y = -0.18
	void_backdrop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var void_material := StandardMaterial3D.new()
	void_material.albedo_color = Color.BLACK
	void_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	void_material.cull_mode = BaseMaterial3D.CULL_BACK
	void_material.disable_fog = true
	void_backdrop.material_override = void_material
	ridge.add_child(void_backdrop)

	var barrier := StaticBody3D.new()
	barrier.name = "CollisionBarrier"
	barrier.collision_layer = 0
	barrier.collision_mask = 0
	ridge.add_child(barrier)

	for index in PERIMETER_RIDGE_SEGMENTS:
		var angle := TAU * float(index) / float(PERIMETER_RIDGE_SEGMENTS)
		var point := _shape_point(angle, 0.955)
		var position := Vector3(point.x * island_scale.x, 0.52, point.y * island_scale.z)
		var collider := CollisionShape3D.new()
		var shape := CylinderShape3D.new()
		shape.radius = 1.9
		shape.height = 1.6
		collider.shape = shape
		collider.position = position + Vector3.UP * 0.25
		barrier.add_child(collider)




