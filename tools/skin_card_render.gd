extends Node3D

## Renders the 2D shop cards for the imported KayKit skins.
##
## Uses the real HeroUnit preview path (equipped skin -> gear selection ->
## generated fit scale -> idle/attack pose) so the card shows exactly what the
## player gets, including the native weapon. Output: ui/skins/skin_<id>.png
## (384x512, the portrait ratio the shop and the wardrobe expect).
##
##   godot_console --path . tools/SkinCardRender.tscn

const OUT_DIR := "res://ui/skins"
const CARD_SIZE := Vector2i(384, 512)

# id, class, pose clip, pose time. The warriors swing, the casters raise and
# the ranged classes aim: the card reads as an action pose, not a T-pose.
const CARDS := [
	{"id": 3, "class": 2, "clip": "1H_Ranged_Aiming", "time": 0.6},
	{"id": 4, "class": 0, "clip": "1H_Melee_Attack_Chop", "time": 0.38},
	{"id": 5, "class": 0, "clip": "1H_Melee_Attack_Chop", "time": 0.38},
	{"id": 6, "class": 2, "clip": "1H_Ranged_Aiming", "time": 0.55},
	{"id": 7, "class": 1, "clip": "Spellcast_Raise", "time": 0.35},
]
const KEYS := ["warrior", "mage", "fairy"]


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var viewport := SubViewport.new()
	viewport.name = "SkinCardViewport"
	viewport.size = CARD_SIZE
	viewport.own_world_3d = true
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	_setup_world(viewport)
	var camera := Camera3D.new()
	camera.fov = 27.0
	viewport.add_child(camera)
	camera.current = true

	MetaProgression.equipped_weapons = {"warrior": 0, "mage": 0, "fairy": 0}
	MetaProgression.equipped_skins = {"warrior": 0, "mage": 0, "fairy": 0}
	MetaProgression.pending_purchase_type = ""
	MetaProgression.sky_shards = 100000
	for card in CARDS:
		await _render_card(viewport, camera, card)
	print("SKIN_CARDS_DONE")
	get_tree().quit()


func _setup_world(viewport: SubViewport) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.035, 0.042, 0.075)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.45, 0.48, 0.64)
	env.ambient_light_energy = 0.65
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	viewport.add_child(world_env)

	var key := DirectionalLight3D.new()
	key.light_energy = 1.7
	key.light_color = Color(1.0, 0.95, 0.86)
	key.rotation_degrees = Vector3(-34.0, -38.0, 0.0)
	key.shadow_enabled = true
	viewport.add_child(key)

	var rim := OmniLight3D.new()
	rim.light_color = Color(0.55, 0.42, 1.0)
	rim.light_energy = 7.0
	rim.omni_range = 7.0
	rim.position = Vector3(-2.0, 2.0, -2.4)
	viewport.add_child(rim)

	var fill := OmniLight3D.new()
	fill.light_color = Color(1.0, 0.66, 0.38)
	fill.light_energy = 2.4
	fill.omni_range = 6.0
	fill.position = Vector3(2.2, 1.3, 1.4)
	viewport.add_child(fill)

	# A dim backdrop disc behind the hero separates the silhouette from the
	# flat background without a painted set.
	var backdrop := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(3.4, 3.4)
	backdrop.mesh = quad
	backdrop.position = Vector3(0.0, 1.15, -1.9)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.06, 0.07, 0.12)
	material.roughness = 1.0
	material.emission_enabled = true
	material.emission = Color(0.08, 0.09, 0.16)
	material.emission_energy_multiplier = 0.35
	backdrop.material_override = material
	viewport.add_child(backdrop)


func _render_card(viewport: SubViewport, camera: Camera3D, card: Dictionary) -> void:
	var skin_id := int(card["id"])
	var hero_class := int(card["class"])
	MetaProgression.equipped_skins[KEYS[hero_class]] = skin_id
	var hero := HeroUnit.new()
	hero.name = "CardHero"
	viewport.add_child(hero)
	hero.setup(null, hero_class, 0, false)
	hero.set_physics_process(false)
	hero.set_preview_mode(true)
	hero.visual.rotation.y = PI - deg_to_rad(22.0)
	hero.health_back.visible = false
	hero.health_fill.visible = false
	hero.health_label.visible = false
	hero.name_label.visible = false
	var ring := hero.visual.get_node_or_null("TeamRing")
	if ring != null:
		ring.visible = false
	var player := hero.anim_player
	if player != null and player.has_animation(String(card["clip"])):
		player.play(String(card["clip"]))
		player.seek(float(card["time"]), true)
		player.pause()
	await _frames(2)
	await _frame_camera(camera, hero)
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await _frames(2)
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	var path := "%s/skin_%d.png" % [OUT_DIR, skin_id]
	var error := image.save_png(ProjectSettings.globalize_path(path))
	print("CARD ", skin_id, " -> ", path, " err=", error, " size=", image.get_size())
	hero.queue_free()
	await _frames(1)


## Frames the posed model: the visible body silhouette fills ~78% of the card
## height and sits above the bottom padding.
func _frame_camera(camera: Camera3D, hero: Node3D) -> void:
	var box := AABB()
	var first := true
	for node in hero.visual.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh == null or mesh.mesh == null:
			continue
		# The hero visual also carries the team ring and the hidden UI quads:
		# they are invisible in the match and must not drive the card framing.
		if not mesh.is_visible_in_tree():
			continue
		var mesh_name := String(mesh.name).to_lower()
		if mesh_name.contains("ring") or mesh_name.contains("shadow") or mesh_name.contains("halo"):
			continue
		var world := mesh.global_transform * mesh.mesh.get_aabb()
		box = world if first else box.merge(world)
		first = false
	if first or box.size.y < 0.1:
		return
	var height := box.size.y
	var center_y := box.get_center().y
	var vertical_span := height / 0.86
	var distance := (vertical_span * 0.5) / tan(deg_to_rad(camera.fov * 0.5)) * 1.04
	print("FRAME box=", box, " height=", height, " dist=", distance)
	camera.look_at_from_position(
		Vector3(0.0, center_y + height * 0.02, distance),
		Vector3(0.0, center_y, 0.0),
		Vector3.UP
	)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame
