extends Node3D

# Dark-skin import probe (feat/dark-skins).
#
# Loads every new KayKit character scene, proves the skeleton + shared clip
# library are bound, plays Idle/Walking/Running/Attack/Death and measures how
# far real bones travel between frames. Saves one screenshot per character plus
# a labelled contact sheet into docs/qa-darkskins/.
#
# Run windowed (needs a real renderer):
#   godot_console --path . tools/DarkSkinProbe.tscn

const OUT_DIR := "res://docs/qa-darkskins"

const CHARS := [
	{
		"id": "skeleton_warrior",
		"title": "Skeleton Warrior (KayKit, dark)",
		"hero_class": 0,
		"scene": "res://art/generated/skeleton_warrior/character.tscn",
		"gear": "Skeleton_Blade on handslot.r, Shield_Large_A on handslot.l",
		"clips": ["Idle", "Walking_A", "Running_A", "1H_Melee_Attack_Chop", "2H_Melee_Attack_Slice", "Death_A"],
		"shot_clip": "1H_Melee_Attack_Chop",
		"shot_time": 0.4,
	},
	{
		"id": "skeleton_minion",
		"title": "Skeleton Minion (KayKit, dark)",
		"hero_class": 0,
		"scene": "res://art/generated/skeleton_minion/character.tscn",
		"gear": "Skeleton_Axe on handslot.r, Shield_Small_A on handslot.l",
		"clips": ["Idle", "Walking_A", "Running_A", "1H_Melee_Attack_Chop", "Death_A"],
		"shot_clip": "1H_Melee_Attack_Chop",
		"shot_time": 0.35,
	},
	{
		"id": "skeleton_rogue",
		"title": "Skeleton Rogue (KayKit, dark)",
		"hero_class": 2,
		"scene": "res://art/generated/skeleton_rogue/character.tscn",
		"gear": "Skeleton_Crossbow on handslot.r",
		"clips": ["Idle", "Walking_A", "Running_A", "1H_Ranged_Aiming", "1H_Ranged_Shoot", "Death_A"],
		"shot_clip": "1H_Ranged_Aiming",
		"shot_time": 0.55,
	},
	{
		"id": "skeleton_mage",
		"title": "Skeleton Mage (KayKit, dark)",
		"hero_class": 1,
		"scene": "res://art/generated/skeleton_mage/character.tscn",
		"gear": "Skeleton_Staff on handslot.r",
		"clips": ["Idle", "Spellcasting", "Walking_A", "Running_A", "1H_Melee_Attack_Chop", "Spellcast_Shoot", "Spellcast_Raise", "Death_A"],
		"shot_clip": "Spellcast_Shoot",
		"shot_time": 0.4,
	},
	{
		"id": "ranger",
		"title": "Ranger (KayKit, light)",
		"hero_class": 2,
		"scene": "res://art/generated/ranger/character.tscn",
		"gear": "bow_withString on handslot.l (2H_Ranged clips, string hand = handslot.r)",
		"clips": ["Idle", "Walking_A", "Running_A", "1H_Melee_Attack_Chop", "1H_Ranged_Aiming", "1H_Ranged_Shoot", "2H_Ranged_Aiming", "2H_Ranged_Shoot", "Death_A"],
		"shot_clip": "2H_Ranged_Aiming",
		"shot_time": 0.6,
	},
]

const MEASURE_BONES := ["hips", "chest", "head", "hand.r", "handslot.r", "foot.l", "foot.r"]

var _cam: Camera3D
var _results: Array = []
var failures := 0


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_setup_world()
	for entry in CHARS:
		await _probe_character(entry)
	_write_json()
	await _make_contact_sheet()
	print("DARKSKIN_PROBE_FAILURES=%d" % failures)
	print("DARKSKIN_PROBE_DONE")
	get_tree().quit(1 if failures > 0 else 0)


func _setup_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.055, 0.065, 0.10)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.42, 0.46, 0.62)
	env.ambient_light_energy = 0.65
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var key := DirectionalLight3D.new()
	key.light_energy = 1.45
	key.light_color = Color(1.0, 0.95, 0.88)
	key.rotation_degrees = Vector3(-32.0, -40.0, 0.0)
	key.shadow_enabled = true
	add_child(key)

	var rim := OmniLight3D.new()
	rim.light_color = Color(0.55, 0.42, 1.0)
	rim.light_energy = 6.0
	rim.omni_range = 6.0
	rim.position = Vector3(-1.6, 1.6, -1.4)
	add_child(rim)

	var fill := OmniLight3D.new()
	fill.light_color = Color(1.0, 0.62, 0.32)
	fill.light_energy = 2.2
	fill.omni_range = 5.0
	fill.position = Vector3(1.8, 1.2, 1.2)
	add_child(fill)

	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(12.0, 12.0)
	floor_mesh.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.12, 0.13, 0.18)
	mat.roughness = 0.95
	floor_mesh.material_override = mat
	add_child(floor_mesh)

	_cam = Camera3D.new()
	_cam.fov = 30.0
	add_child(_cam)
	_cam.position = Vector3(-2.45, 1.9, -5.3)
	_cam.look_at(Vector3(0.0, 1.02, 0.0), Vector3.UP)
	_cam.current = true


func _probe_character(entry: Dictionary) -> void:
	var id := String(entry["id"])
	print("--- ", id, " ---")
	var packed := load(String(entry["scene"])) as PackedScene
	if packed == null:
		_results.append({"id": id, "error": "scene load failed"})
		return
	var model := packed.instantiate() as Node3D
	add_child(model)
	await get_tree().process_frame
	await get_tree().process_frame

	var skeleton: Skeleton3D = null
	var stack: Array[Node] = [model]
	while not stack.is_empty() and skeleton == null:
		var n: Node = stack.pop_back()
		if n is Skeleton3D:
			skeleton = n as Skeleton3D
			break
		for c in n.get_children():
			stack.append(c)
	var ap := model.find_child("AnimationPlayer", true, false) as AnimationPlayer

	var record := {
		"id": id,
		"title": String(entry["title"]),
		"scene": String(entry["scene"]),
		"gear": String(entry["gear"]),
		"skeleton": skeleton != null,
		"skeleton_bones": skeleton.get_bone_count() if skeleton != null else 0,
		"animation_player": ap != null,
		"animation_count": ap.get_animation_list().size() if ap != null else 0,
		"clips": [],
	}
	if skeleton == null or ap == null:
		record["error"] = "missing skeleton or AnimationPlayer"
		_results.append(record)
		model.queue_free()
		return

	var bones: Array = []
	for b in MEASURE_BONES:
		bones.append({"name": b, "index": skeleton.find_bone(b)})
	record["bones"] = bones

	# Pose first: BoneAttachment3D only copies the bone transform once a pose
	# is applied, so the gear check must not run on the untouched rest scene.
	if ap.has_animation("Idle"):
		ap.play("Idle")
		ap.seek(0.35, true)
		ap.pause()
		await get_tree().process_frame
		await get_tree().process_frame

	var gear_report := _probe_gear(model, skeleton)
	record["gear_check"] = gear_report
	record["hero_bindings"] = _probe_hero_bindings(ap, int(entry["hero_class"]))
	record["hero_scene"] = await _probe_hero_scene(entry)

	for clip in entry["clips"]:
		var clip_name := String(clip)
		var info := await _measure_clip(ap, skeleton, clip_name)
		info["name"] = clip_name
		record["clips"].append(info)
		print("   %-28s exists=%s dur=%.2f moved=%.3f m bones=%d" % [
			clip_name, str(info["exists"]), float(info["duration"]),
			float(info["max_bone_delta"]), int(info["moved_bones"]),
		])

	# Hero shot(s) at a readable attack/aim pose.
	var shots: Array = [{
		"clip": String(entry["shot_clip"]),
		"time": float(entry["shot_time"]),
		"name": id,
		"camera": "default",
	}]
	if id == "ranger":
		# The bow's draw is only readable mid-release; keep both the aim frame
		# and a side frame of 2H_Ranged_Shoot where the arrow leaves forward.
		shots.append({
			"clip": "2H_Ranged_Shoot",
			"time": 0.45,
			"name": "ranger_shoot",
			"camera": "side",
		})
	var bow_aims: Array = []
	var default_camera := _cam.global_transform
	for shot in shots:
		var shot_name := String(shot["name"])
		var shot_clip := String(shot["clip"])
		var side_cam: Camera3D = null
		if ap.has_animation(shot_clip):
			ap.play(shot_clip)
			ap.seek(float(shot["time"]), true)
			ap.pause()
		await get_tree().process_frame
		await get_tree().process_frame
		if String(shot["camera"]) == "side":
			# A dedicated camera: re-aiming the probe camera between two draws
			# left the second frame framed much tighter than its transform.
			side_cam = Camera3D.new()
			side_cam.fov = 30.0
			side_cam.near = 0.05
			add_child(side_cam)
			side_cam.position = Vector3(6.4, 1.5, 0.0)
			side_cam.look_at(Vector3(0.0, 1.0, 0.0), Vector3.UP)
			side_cam.current = true
			for i in 4:
				await get_tree().process_frame
		var aim := _bow_aim(model, shot_clip)
		if not aim.is_empty():
			bow_aims.append(aim)
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		var path := OUT_DIR + "/" + shot_name + ".png"
		image.save_png(ProjectSettings.globalize_path(path))
		record["screenshot"] = path
		record["screenshot_size"] = [image.get_width(), image.get_height()]
		if not record.has("screenshots"):
			record["screenshots"] = {}
		(record["screenshots"] as Dictionary)[shot_name] = path
		if side_cam != null:
			side_cam.queue_free()
			_cam.current = true
		_cam.global_transform = default_camera
	record["bow_aim"] = bow_aims

	_results.append(record)
	ap.stop()
	model.queue_free()
	await get_tree().process_frame


## The bow's own face must point where the archer faces: the baked mesh keeps
## the string at local x = -0.366 and the limb back at +X, so local +X is the
## shooting side. The KayKit rig faces its local +Z and the ranger scene rotates
## Visual by 180°, so Visual's world +Z axis is the character's facing.
const BOW_AIM_MIN_DOT := 0.6


func _bow_aim(model: Node3D, clip: String) -> Dictionary:
	var bow := model.find_child("Bow", true, false) as MeshInstance3D
	var visual := model.get_node_or_null("Visual") as Node3D
	if bow == null or visual == null:
		return {}
	var forward := visual.global_transform.basis.z.normalized()
	var bow_face := bow.global_transform.basis.x.normalized()
	var dot := bow_face.dot(forward)
	var ok := dot >= BOW_AIM_MIN_DOT
	if not ok:
		failures += 1
	print("BOW_AIM clip=%s dot=%.3f ok=%s forward=%s face=%s" % [
		clip, dot, str(ok), forward, bow_face])
	return {
		"clip": clip,
		"dot": snappedf(dot, 0.001),
		"threshold": BOW_AIM_MIN_DOT,
		"ok": ok,
		"forward": [snappedf(forward.x, 0.01), snappedf(forward.y, 0.01), snappedf(forward.z, 0.01)],
		"bow_face": [snappedf(bow_face.x, 0.01), snappedf(bow_face.y, 0.01), snappedf(bow_face.z, 0.01)],
	}


func _measure_clip(ap: AnimationPlayer, skeleton: Skeleton3D, clip: String) -> Dictionary:
	var out := {
		"exists": ap.has_animation(clip),
		"duration": 0.0,
		"max_bone_delta": 0.0,
		"moved_bones": 0,
		"track_count": 0,
		"bind_ok": false,
	}
	if not ap.has_animation(clip):
		return out
	var anim := ap.get_animation(clip)
	out["duration"] = anim.length
	out["track_count"] = anim.get_track_count()
	# Confirm the tracks really point at this skeleton and this bone.
	var first := String(anim.track_get_path(0))
	out["first_track"] = first
	out["bind_ok"] = first.begins_with(ap.get_path_to(skeleton)) or first.contains("Skeleton3D")

	var names: Array = []
	for b in MEASURE_BONES:
		names.append(skeleton.find_bone(b))
	var base: Array = []
	ap.play(clip)
	ap.seek(0.0, true)
	await get_tree().process_frame
	for idx in names:
		base.append(_bone_world(skeleton, int(idx)))
	var peak := 0.0
	var moved := {}
	for step in range(1, 9):
		ap.seek(anim.length * float(step) / 8.0, true)
		await get_tree().process_frame
		for i in range(names.size()):
			var idx: int = names[i]
			if idx < 0:
				continue
			var delta: float = _bone_world(skeleton, idx).distance_to(base[i])
			peak = maxf(peak, delta)
			if delta > 0.01:
				moved[MEASURE_BONES[i]] = true
	out["max_bone_delta"] = snappedf(peak, 0.001)
	out["moved_bones"] = moved.size()
	return out


func _bone_world(skeleton: Skeleton3D, idx: int) -> Vector3:
	if idx < 0:
		return Vector3.ZERO
	return skeleton.global_transform * skeleton.get_bone_global_pose(idx).origin


func _probe_gear(model: Node3D, skeleton: Skeleton3D) -> Dictionary:
	var report := {"weapons": [], "ok": true}
	var left := skeleton.find_bone("handslot.l")
	var right := skeleton.find_bone("handslot.r")
	var left_world := skeleton.global_transform * skeleton.get_bone_global_pose(left).origin if left >= 0 else Vector3.ZERO
	var right_world := skeleton.global_transform * skeleton.get_bone_global_pose(right).origin if right >= 0 else Vector3.ZERO
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null or mi.mesh.get_aabb().size.length() < 0.4:
			continue
		var mesh_name := String(mi.name)
		var world_box := mi.global_transform * mi.mesh.get_aabb()
		var center := world_box.get_center()
		var dl := _gap_to_box(left_world, world_box)
		var dr := _gap_to_box(right_world, world_box)
		var entry := {
			"node": mesh_name,
			"global_center": [snappedf(center.x, 0.01), snappedf(center.y, 0.01), snappedf(center.z, 0.01)],
			"aabb_size": [snappedf(world_box.size.x, 0.01), snappedf(world_box.size.y, 0.01), snappedf(world_box.size.z, 0.01)],
			"gap_to_left_hand": snappedf(dl, 0.01),
			"gap_to_right_hand": snappedf(dr, 0.01),
		}
		if mesh_name in ["1H_Sword", "1H_Crossbow", "1H_Wand", "Spike_Shield", "Bow"]:
			entry["gear_slot"] = true
			if minf(dl, dr) > 0.35:
				report["ok"] = false
			report["weapons"].append(entry)
	return report


func _probe_hero_bindings(ap: AnimationPlayer, hero_class: int) -> Dictionary:
	# Uses hero.gd itself (`_resolve_anim`, `_preferred_anim_names`) so this is
	# the exact lookup the live game performs, not a re-implementation.
	var hero := HeroUnit.new()
	hero.hero_class = hero_class
	hero.preview_mode = true
	hero.anim_player = ap
	var out := {
		"class": ["WARRIOR", "MAGE", "FAIRY"][hero_class],
		"resolved": {},
		"missing": [],
	}
	for key in ["idle", "walk", "run", "attack", "aim", "cast", "1h_ranged_shoot", "spellcast_shoot", "death"]:
		var resolved := hero._resolve_anim(key)
		out["resolved"][key] = resolved
		if resolved == "" and key in ["idle", "walk", "run", "attack", "death"]:
			out["missing"].append(key)
	hero.free()
	out["ok"] = out["missing"].is_empty()
	return out


func _probe_hero_scene(entry: Dictionary) -> Dictionary:
	# Runs the real HeroUnit pipeline on the forced scene (same call order as
	# lobby.gd's preview): setup -> gear selection -> _play_anim.
	var script := load("res://tools/dark_skin_hero_unit.gd")
	var hero: Node3D = script.new()
	hero.forced_model_path = String(entry["scene"])
	add_child(hero)
	hero.setup(null, int(entry["hero_class"]), 0, false)
	hero.set_physics_process(false)
	hero.set_preview_mode(true)
	await get_tree().process_frame
	await get_tree().process_frame
	var out := {
		"animate_player": hero.anim_player != null,
		"idle_playing": String(hero.current_anim),
		"gear_nodes": hero.gear_nodes.keys(),
		"weapon_attachment": String(hero.weapon_attachment.name) if hero.weapon_attachment != null else "",
		"fit_scale": snappedf(float(hero.model_fit_scale), 0.001),
	}
	var skeleton: Skeleton3D = null
	var stack: Array[Node] = [hero]
	while not stack.is_empty() and skeleton == null:
		var n: Node = stack.pop_back()
		if n is Skeleton3D:
			skeleton = n
			break
		for c in n.get_children():
			stack.append(c)
	out["skeleton_found"] = skeleton != null
	if skeleton != null and hero.anim_player != null:
		var attack_clip: String = hero._resolve_anim("attack")
		out["attack_clip"] = attack_clip
		var info := await _measure_clip(hero.anim_player, skeleton, attack_clip)
		out["attack_hand_delta"] = float(info["max_bone_delta"])
		out["current_anim_after_attack"] = String(hero.current_anim)
		out["ok"] = hero.anim_player != null and float(info["max_bone_delta"]) > 0.05
	else:
		out["ok"] = false
	hero.queue_free()
	await get_tree().process_frame
	return out


func _gap_to_box(point: Vector3, box: AABB) -> float:
	var clamped := Vector3(
		clampf(point.x, box.position.x, box.position.x + box.size.x),
		clampf(point.y, box.position.y, box.position.y + box.size.y),
		clampf(point.z, box.position.z, box.position.z + box.size.z)
	)
	return clamped.distance_to(point)


func _write_json() -> void:
	var f := FileAccess.open(OUT_DIR + "/probe_results.json", FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(_results, "\t"))
	f.close()
	print("wrote ", OUT_DIR, "/probe_results.json")


func _make_contact_sheet() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var bg := ColorRect.new()
	bg.color = Color(0.035, 0.04, 0.06)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(bg)

	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 26
	root.offset_top = 18
	root.offset_right = -26
	root.offset_bottom = -18
	root.add_theme_constant_override("separation", 8)
	layer.add_child(root)

	var title := Label.new()
	title.text = "KayKit dark skins + light Ranger - animation probe (docs/qa-darkskins)"
	title.add_theme_font_size_override("font_size", 26)
	root.add_child(title)

	var grid := GridContainer.new()
	grid.columns = 3
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 8)
	root.add_child(grid)

	for rec in _results:
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.size_flags_vertical = Control.SIZE_EXPAND_FILL
		cell.add_theme_constant_override("separation", 2)
		grid.add_child(cell)
		var tex := TextureRect.new()
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tex.custom_minimum_size = Vector2(370.0, 210.0)
		var path := String(rec.get("screenshot", ""))
		if path != "":
			var img := Image.load_from_file(ProjectSettings.globalize_path(path))
			if img != null:
				tex.texture = ImageTexture.create_from_image(img)
		cell.add_child(tex)
		var name_label := Label.new()
		name_label.text = String(rec.get("title", rec.get("id", "?")))
		name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		name_label.add_theme_font_size_override("font_size", 15)
		cell.add_child(name_label)
		var move := 0.0
		for clip in rec.get("clips", []):
			move = maxf(move, float(clip.get("max_bone_delta", 0.0)))
		var summary := Label.new()
		summary.text = "bones=%d  clips=%d  max bone move=%.2f m  gear=%s" % [
			int(rec.get("skeleton_bones", 0)), int(rec.get("animation_count", 0)), move,
			"ok" if bool(rec.get("gear_check", {}).get("ok", false)) else "CHECK",
		]
		summary.add_theme_font_size_override("font_size", 12)
		summary.modulate = Color(0.72, 0.78, 0.92)
		cell.add_child(summary)

	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png(ProjectSettings.globalize_path(OUT_DIR + "/contact_sheet.png"))
	print("wrote contact sheet ", image.get_size())
