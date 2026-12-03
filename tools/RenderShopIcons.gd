extends Node3D

## Renders the 512x512 shop icons for the KayKit pack weapons and shields.
##
## Puts one glTF mesh in a SubViewport, orients it automatically (the thinnest
## mesh axis - blade flat, shield face, bow plane - turns to the camera with a
## small yaw, then the long axis spins onto the icon diagonal, so the item reads
## as 3/4 instead of a flat card), frames it from the real vertices with the
## same ~30 px margin the hand-cropped weapon PNGs use, and saves a transparent
## WebP: ui/shop/weapons/<slug>.webp.
##
## Lighting is the skin_card_render.gd setup (key + violet rim + warm fill +
## colour ambient), so the new icons sit next to the old ones.
##
##   godot_console --path . tools/RenderShopIcons.tscn
##   ICON_ONLY=bow godot_console --path . tools/RenderShopIcons.tscn   # one item
##
## Then: python tools/check_icon_set.py and python tools/make_icon_sheet.py.
##
## The models come from the imported packs in res://assets/weapons/, which are
## the same files as
## _external_assets/extracted/KayKit_Adventurers_2.0_FREE/Assets/gltf and
## _external_assets/extracted/KayKit_Skeletons_1.1_FREE/assets/gltf.
## SSAO must stay off: with transparent_bg it eats the alpha channel.

const OUT_DIR := "res://ui/shop/weapons"
const ICON_SIZE := 512
const FILL := 0.88          # silhouette fills 88% of the square, ~30 px margin
const WEBP_QUALITY := 0.88
const CAMERA_FOV := 30.0

const ADVENTURERS := "res://assets/weapons/kaykit_adventurers/"
const SKELETONS := "res://assets/weapons/kaykit_skeletons/"

# slug -> source mesh. "flip" turns an item around its long axis (blade tip
# up / handle down) if the auto sign ever picks the wrong end. "tilt" overrides
# the auto diagonal in degrees; "kind": "shield" shows the face almost straight
# on instead of on the weapon diagonal.
const ITEMS := [
	{"slug": "sword_2handed", "src": ADVENTURERS + "sword_2handed.gltf"},
	{"slug": "axe_2handed", "src": ADVENTURERS + "axe_2handed.gltf"},
	{"slug": "crossbow_2handed", "src": ADVENTURERS + "crossbow_2handed.gltf"},
	{"slug": "bow", "src": ADVENTURERS + "bow_withString.gltf", "tilt": 13.0},
	{"slug": "staff", "src": ADVENTURERS + "staff.gltf"},
	{"slug": "skeleton_blade", "src": SKELETONS + "Skeleton_Blade.gltf"},
	{"slug": "skeleton_axe", "src": SKELETONS + "Skeleton_Axe.gltf"},
	{"slug": "skeleton_staff", "src": SKELETONS + "Skeleton_Staff.gltf"},
	{"slug": "skeleton_crossbow", "src": SKELETONS + "Skeleton_Crossbow.gltf"},
	{"slug": "shield_round", "src": ADVENTURERS + "shield_round.gltf", "kind": "shield"},
	{"slug": "shield_spikes", "src": ADVENTURERS + "shield_spikes.gltf", "kind": "shield"},
	{"slug": "shield_square", "src": ADVENTURERS + "shield_square.gltf", "kind": "shield"},
	{"slug": "shield_badge", "src": ADVENTURERS + "shield_badge.gltf", "kind": "shield"},
	{"slug": "shield_round_barbarian", "src": ADVENTURERS + "shield_round_barbarian.gltf", "kind": "shield"},
	{"slug": "skeleton_shield_large_a", "src": SKELETONS + "Skeleton_Shield_Large_A.gltf", "kind": "shield"},
	{"slug": "skeleton_shield_large_b", "src": SKELETONS + "Skeleton_Shield_Large_B.gltf", "kind": "shield"},
	{"slug": "skeleton_shield_small_a", "src": SKELETONS + "Skeleton_Shield_Small_A.gltf", "kind": "shield"},
	{"slug": "skeleton_shield_small_b", "src": SKELETONS + "Skeleton_Shield_Small_B.gltf", "kind": "shield"},
]


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var viewport := SubViewport.new()
	viewport.name = "ShopIconViewport"
	viewport.size = Vector2i(ICON_SIZE, ICON_SIZE)
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.msaa_3d = Viewport.MSAA_4X
	# UPDATE_ALWAYS, not UPDATE_ONCE: a one-shot redraw leaves the readback one
	# item behind (the image comes from the previously drawn frame).
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	_setup_world(viewport)

	var camera := Camera3D.new()
	camera.fov = CAMERA_FOV
	camera.current = true
	viewport.add_child(camera)

	var failed: Array[String] = []
	var only := OS.get_environment("ICON_ONLY")
	for item in ITEMS:
		if only != "" and String(item["slug"]) != only:
			continue
		var ok := await _render_item(viewport, camera, item)
		if not ok:
			failed.append(String(item["slug"]))
	print("SHOP_ICONS_DONE rendered=", ITEMS.size() - failed.size(), " failed=", failed)
	get_tree().quit(0 if failed.is_empty() else 1)


func _setup_world(viewport: SubViewport) -> void:
	var env := Environment.new()
	# BG_CLEAR_COLOR keeps the viewport clear colour, which transparent_bg turns
	# into real alpha, so the WebP drops onto any card background.
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.40, 0.45, 0.62)
	env.ambient_light_energy = 0.38
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.ssao_enabled = false
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	viewport.add_child(world_env)

	var key := DirectionalLight3D.new()
	key.light_energy = 1.55
	key.light_color = Color(1.0, 0.94, 0.85)
	key.rotation_degrees = Vector3(-42.0, -38.0, 0.0)
	key.shadow_enabled = true
	key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	key.directional_shadow_max_distance = 4.0
	viewport.add_child(key)

	# Cool kicker from behind the right shoulder separates the silhouette from
	# the card background the icon will sit on.
	var kicker := DirectionalLight3D.new()
	kicker.light_energy = 0.65
	kicker.light_color = Color(0.55, 0.64, 1.0)
	kicker.rotation_degrees = Vector3(-18.0, 148.0, 0.0)
	kicker.shadow_enabled = false
	viewport.add_child(kicker)

	var rim := OmniLight3D.new()
	rim.light_color = Color(0.58, 0.42, 1.0)
	rim.light_energy = 5.5
	rim.omni_range = 2.6
	rim.position = Vector3(-0.85, 0.75, -0.85)
	viewport.add_child(rim)

	var fill := OmniLight3D.new()
	fill.light_color = Color(1.0, 0.66, 0.38)
	fill.light_energy = 2.0
	fill.omni_range = 2.8
	fill.position = Vector3(0.9, 0.05, 0.8)
	viewport.add_child(fill)


func _render_item(viewport: SubViewport, camera: Camera3D, item: Dictionary) -> bool:
	var slug := String(item["slug"])
	var src := String(item["src"])
	var packed := load(src) as PackedScene
	if packed == null:
		push_error("cannot load " + src)
		print("ICON_FAIL ", slug, " load ", src)
		return false

	var icon := Node3D.new()
	icon.name = "Icon"
	viewport.add_child(icon)
	var instance := packed.instantiate()
	icon.add_child(instance)
	await _frames(2)

	var box := _mesh_aabb(icon)
	if box.size.length() < 0.0001:
		push_error("empty mesh " + src)
		print("ICON_FAIL ", slug, " empty ", src)
		icon.queue_free()
		return false

	# Longest / middle / thinnest axis: the long one becomes the icon diagonal,
	# the thin one (blade flat, shield face) turns to the camera.
	var sizes := [box.size.x, box.size.y, box.size.z]
	var order := [0, 1, 2]
	order.sort_custom(func(a: int, b: int) -> bool: return sizes[a] > sizes[b])
	var long_len: float = sizes[order[0]]
	var mid_len: float = sizes[order[1]]
	var aspect: float = long_len / maxf(mid_len, 0.0001)
	var is_shield := String(item.get("kind", "")) == "shield"

	# Thin items (swords, staffs, bows) stay near vertical like the existing
	# icons; compact ones (axes, crossbows) take the 3/4 diagonal.
	var tilt_deg: float = 10.0 if aspect >= 2.6 else 34.0
	if is_shield:
		tilt_deg = 12.0
	tilt_deg = float(item.get("tilt", tilt_deg))

	var long_axis := _axis(order[0])
	var mid_axis := _axis(order[1])
	if bool(item.get("flip", false)):
		long_axis = -long_axis
		mid_axis = -mid_axis
	var thin_axis := long_axis.cross(mid_axis)

	# Camera-facing normal: mostly +Z with a little yaw and pitch, so the item
	# shows some side thickness instead of a flat card.
	var normal := Vector3(-0.34, 0.30, 1.0).normalized()
	if thin_axis.dot(normal) < 0.0:
		thin_axis = -thin_axis
		mid_axis = -mid_axis

	# Turn the flat side (blade flat, shield face, bow plane) to the camera
	# first, then spin around the view axis until the long axis sits on the
	# icon diagonal. Doing it the other way round is impossible for a bow: its
	# plane normal is its own up axis.
	var face := Quaternion(thin_axis, normal)
	var spun := face * long_axis
	var tilt := deg_to_rad(tilt_deg)
	var target_long := (Vector3(sin(tilt), cos(tilt), 0.0) - normal * normal.dot(Vector3(sin(tilt), cos(tilt), 0.0))).normalized()
	var spin := Quaternion(normal, spun.signed_angle_to(target_long, normal))
	var rot := Basis(spin * face)

	# Uniform scale to a unit long side keeps the light rig identical for a
	# dagger-scale shield and a two-handed sword.
	var unit := 1.0 / long_len
	icon.transform = Transform3D(Basis(rot.x * unit, rot.y * unit, rot.z * unit), Vector3.ZERO)
	instance.position -= box.get_center()
	await _frames(2)

	var world := icon.transform * _mesh_aabb(icon)
	_frame_camera(camera, world, _world_vertices(icon))
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	await _frames(3)
	await RenderingServer.frame_post_draw

	var image := viewport.get_texture().get_image()
	image.convert(Image.FORMAT_RGBA8)
	var path := "%s/%s.webp" % [OUT_DIR, slug]
	var error := image.save_webp(ProjectSettings.globalize_path(path), true, WEBP_QUALITY)
	print(
		"ICON ", slug, " -> ", path, " err=", error, " size=", image.get_size(),
		" box=", box.size, " aspect=", snappedf(aspect, 0.01), " tilt=", tilt_deg
	)
	icon.queue_free()
	await _frames(1)
	return error == OK


## Framing: the silhouette fills FILL of the square. Uses the real vertices, so
## a curved bow or a tilted shield is framed tight instead of by its loose AABB.
## The camera looks down -Z from (0, 0, distance), so a vertex at z needs
## |x| / (distance - z) <= FILL * tan(fov/2), and the same for y.
func _frame_camera(camera: Camera3D, box: AABB, points: PackedVector3Array) -> void:
	var tan_half := tan(deg_to_rad(camera.fov * 0.5))
	var limit := FILL * tan_half
	var distance := 0.0
	if points.is_empty():
		distance = maxf(box.size.x, box.size.y) * 0.5 / limit
	else:
		for point in points:
			distance = maxf(distance, maxf(absf(point.x), absf(point.y)) / limit + point.z)
	camera.look_at_from_position(Vector3(0.0, 0.0, distance), Vector3(0.0, 0.0, 0.0), Vector3.UP)
	print("FRAME dist=", snappedf(distance, 0.001), " verts=", points.size())


## Every vertex of the icon in world space (icon transform included).
func _world_vertices(root: Node3D) -> PackedVector3Array:
	var points := PackedVector3Array()
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.mesh == null:
			continue
		var xform := root.transform * _relative_transform(root, mesh_instance)
		for surface in mesh_instance.mesh.get_surface_count():
			var arrays := mesh_instance.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			for vertex in vertices:
				points.append(xform * vertex)
	return points


func _mesh_aabb(root: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.mesh == null:
			continue
		var world := _relative_transform(root, mesh_instance) * mesh_instance.mesh.get_aabb()
		box = world if first else box.merge(world)
		first = false
	return box


func _relative_transform(root: Node3D, node: Node3D) -> Transform3D:
	var xform := Transform3D.IDENTITY
	var current: Node = node
	while current != null and current != root:
		if current is Node3D:
			xform = (current as Node3D).transform * xform
		current = current.get_parent()
	return xform


func _axis(index: int) -> Vector3:
	match index:
		0:
			return Vector3.RIGHT
		1:
			return Vector3.UP
		_:
			return Vector3.BACK


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame
