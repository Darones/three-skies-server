extends Node3D

## Renders one transparent shop icon per catalogue item from its ready-made
## Mesh resource. Run windowed (a real renderer is required):
##   godot_console --path . tools/RenderShopIcons.tscn
## Writes res://ui/shop/weapons/gear_<key>_shop.png (see ICON_PATHS).

const OUT_DIR := "res://ui/shop/weapons"
const WeaponCatalog = preload("res://scripts/weapon_catalog.gd")
const ICON_PATHS := {
	200: "gear_2h_sword_shop.png",
	201: "gear_2h_axe_shop.png",
	202: "gear_2h_crossbow_shop.png",
	203: "gear_bow_shop.png",
	204: "gear_staff_shop.png",
	205: "gear_skel_blade_shop.png",
	206: "gear_skel_axe_shop.png",
	207: "gear_skel_staff_shop.png",
	208: "gear_skel_crossbow_shop.png",
	300: "gear_shield_round_shop.png",
	301: "gear_shield_spikes_shop.png",
	302: "gear_shield_square_shop.png",
	303: "gear_shield_badge_shop.png",
	304: "gear_shield_barbarian_shop.png",
	305: "gear_shield_skel_large_a_shop.png",
	306: "gear_shield_skel_large_b_shop.png",
	307: "gear_shield_skel_small_a_shop.png",
	308: "gear_shield_skel_small_b_shop.png",
}


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	for item_id in ICON_PATHS.keys():
		await _render_item(int(item_id), String(ICON_PATHS[item_id]))
	print("SHOP_ICONS_DONE")
	get_tree().quit()


func _render_item(item_id: int, file_name: String) -> void:
	var item := WeaponCatalog.get_item(item_id)
	var mesh := load(String(item.get("mesh", ""))) as Mesh
	if mesh == null:
		print("SHOP_ICON_MISSING ", item_id)
		return
	var viewport := SubViewport.new()
	viewport.size = Vector2i(256, 256)
	viewport.transparent_bg = true
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_2X
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)

	var holder := Node3D.new()
	viewport.add_child(holder)
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	holder.add_child(instance)

	var env := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.62, 0.7, 0.85)
	environment.ambient_light_energy = 1.0
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = environment
	viewport.add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-35.0, 25.0, 0.0)
	key.light_energy = 1.6
	viewport.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-10.0, -140.0, 0.0)
	fill.light_energy = 0.8
	fill.light_color = Color(0.7, 0.82, 1.0)
	viewport.add_child(fill)

	await get_tree().process_frame
	var box := mesh.get_aabb()
	var center := box.get_center()
	instance.position = -center
	# Diagonal 3/4 view: the blade/staff no longer reads as a vertical line.
	var longest := maxf(box.size.x, maxf(box.size.y, box.size.z))
	var axis := Vector3.UP
	if box.size.x >= box.size.y and box.size.x >= box.size.z:
		axis = Vector3.RIGHT
	elif box.size.z >= box.size.y:
		axis = Vector3.BACK
	var target := Vector3(0.55, 0.83, 0.0).normalized()
	var cross := axis.cross(target)
	if cross.length() > 0.001:
		holder.basis = Basis(cross.normalized(), axis.angle_to(target))
	var radius := box.size.length() * 0.5
	var camera := Camera3D.new()
	camera.fov = 30.0
	camera.position = Vector3(0.0, 0.0, radius / tan(deg_to_rad(15.0)) * 1.35)
	camera.look_at_from_position(camera.position, Vector3.ZERO, Vector3.UP)
	viewport.add_child(camera)
	camera.current = true
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	if image != null:
		image.save_png(ProjectSettings.globalize_path(OUT_DIR + "/" + file_name))
		print("SHOP_ICON ", file_name, " ", image.get_size(), " used=", image.get_used_rect())
	viewport.queue_free()
	await get_tree().process_frame
