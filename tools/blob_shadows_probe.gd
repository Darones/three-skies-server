extends Node3D

## Blob shadow verification probe (read-only QA tool).
##
## Runs the real Main.tscn twice (battle, then tutorial) at the phone viewport
## 1168x540 and saves three frames:
##   ui_shots/blob_shadows_1168x540.png            (battle, real camera)
##   ui_shots/blob_shadows_training_1168x540.png   (training, real camera)
##   ui_shots/blob_shadows_closeup_1168x540.png    (feet close-up, paused)
##
## The heroes are teleported onto the open floor for the shots (same staging
## trick FirstClashProbe uses): at the spawn bases the raised base discs
## already occlude everything 5 cm above the collision floor, so a base shot
## cannot show the blob at all.
##
## Besides the frames it verifies numerically:
##   * exactly one BlobShadow per hero, visible, +0.055 over the node origin,
##     cast_shadow off, all sharing ONE material instance;
##   * material contract: UNSHADED / ALPHA / albedo (0,0,0,0.35) / cull
##     disabled / depth test on / radial GradientTexture2D;
##   * fog occlusion, death and respawn hide/show it (HeroUnit + RemotePlayer);
##   * preview mode (lobby showcase) hides it;
##   * the dark ellipse is LOCAL: pixels inside the blob are darker than the
##     floor right outside it, and the floor far away matches the outside
##     ring (no "stain all over the floor").
##
## Run windowed (pixels need a real renderer):
##   godot_console --path . --rendering-method gl_compatibility tools/BlobShadowsProbe.tscn
##
## Prints BLOB_SHADOWS checks/failures and exits non-zero on any failure.

const MAIN_SCENE := "res://scenes/Main.tscn"
const REMOTE_PLAYER := preload("res://scripts/remote_player.gd")
const WINDOW_SIZE := Vector2i(1168, 540)
const BATTLE_TELEPORT := Vector3(0.0, 1.0, 12.0)
const TRAINING_TELEPORT := Vector3(4.0, 0.9, 18.0)

var checks := 0
var failures := 0
var game: Node = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DeviceProfile.mobile_ui = true
	DeviceProfile.touch_controls = true
	get_tree().root.content_scale_size = Vector2i(960, 540)
	DisplayServer.window_set_size(WINDOW_SIZE)
	for _i in 3:
		await get_tree().process_frame
	await _run_battle()
	await _run_training()
	_check_preview_gate()
	_report()


func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		print("BLOB_FAIL: %s" % label)


func _report() -> void:
	var passed := checks - failures
	print("BLOB_SHADOWS checks pass=%d fail=%d" % [passed, failures])
	print("BLOB_SHADOWS_RESULT=%s" % ("PASS" if failures == 0 else "FAIL"))
	get_tree().quit(1 if failures > 0 else 0)


func _wait_state(target: String, frames: int) -> void:
	for _i in frames:
		await get_tree().process_frame
		if String(game.get("state")) == target:
			return


func _run_battle() -> void:
	get_tree().set_meta("selected_class", HeroUnit.Cls.WARRIOR)
	get_tree().set_meta("selected_team", 0)
	get_tree().set_meta("tutorial_mode", false)
	game = (load(MAIN_SCENE) as PackedScene).instantiate()
	add_child(game)
	await _wait_state("select", 600)
	game.call("start_match", HeroUnit.Cls.WARRIOR, 0)
	await _wait_state("live", 1800)
	for _i in 30:
		await get_tree().process_frame
	var player: HeroUnit = game.get("player")
	var heroes: Array = game.get("heroes")
	# Stage the shot on the open floor: player + one ally beside him.
	player.global_position = BATTLE_TELEPORT
	var ally: HeroUnit = heroes[1] if heroes.size() > 1 else null
	if ally != null and int(ally.get("team")) == int(player.get("team")):
		ally.global_position = BATTLE_TELEPORT + Vector3(2.2, 0.0, 1.4)
	for _i in 90:
		await get_tree().process_frame
	# The walking ally would smear the pixel toggle below: park him away
	# from the sampling area (the blob follows him, so nothing is lost).
	if ally != null and int(ally.get("team")) == int(player.get("team")):
		ally.global_position = BATTLE_TELEPORT + Vector3(-9.0, 0.0, -6.0)
		for _i in 6:
			await get_tree().process_frame
	_structural_checks("battle")
	await _shot_and_measure("blob_shadows_1168x540.png", "battle")
	await _closeup_shot()
	await _remote_checks()
	_occlusion_and_death_checks()
	game.queue_free()
	for _i in 5:
		await get_tree().process_frame
	game = null


func _run_training() -> void:
	get_tree().set_meta("tutorial_mode", true)
	game = (load(MAIN_SCENE) as PackedScene).instantiate()
	add_child(game)
	for _i in 12:
		await get_tree().process_frame
	game.call("start_match", HeroUnit.Cls.WARRIOR, 0)
	for _i in 240:
		await get_tree().process_frame
		if game.get("tutorial_controller") != null:
			break
	var player: HeroUnit = game.get("player")
	player.global_position = TRAINING_TELEPORT
	for _i in 90:
		await get_tree().process_frame
	_structural_checks("training")
	await _shot_and_measure("blob_shadows_training_1168x540.png", "training")
	game.queue_free()
	for _i in 5:
		await get_tree().process_frame
	game = null


func _blob_of(node: Node) -> MeshInstance3D:
	var visual := node.get_node_or_null("Visual") as Node3D
	if visual == null:
		return null
	return visual.get_node_or_null("BlobShadow") as MeshInstance3D


func _structural_checks(tag: String) -> void:
	var shared := HeroUnit.blob_shadow_material()
	var heroes: Array = game.get("heroes")
	_check(heroes.size() > 0, "%s: heroes spawned" % tag)
	for hero in heroes:
		var node := hero as Node
		if node == null:
			continue
		var visual := node.get_node("Visual") as Node3D
		var count := 0
		for child in visual.get_children():
			if child is MeshInstance3D and String(child.name) == "BlobShadow":
				count += 1
		_check(count == 1, "%s: %s has exactly 1 blob (got %d)" % [tag, node.name, count])
		var blob := _blob_of(node)
		if blob == null:
			continue
		_check(blob.visible, "%s: %s blob visible" % [tag, node.name])
		_check(
			is_equal_approx(blob.global_position.y - node.global_position.y, 0.055),
			"%s: %s blob local y 0.055 (got %.4f)" % [tag, node.name, blob.global_position.y - node.global_position.y]
		)
		_check(
			blob.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
			"%s: %s blob cast_shadow off" % [tag, node.name]
		)
		_check(blob.material_override == shared, "%s: %s blob shares the pooled material" % [tag, node.name])
		var quad := blob.mesh as QuadMesh
		_check(
			quad != null and absf(quad.size.x - 0.9) < 0.001 and absf(quad.size.y - 0.9) < 0.001,
			"%s: %s blob quad 0.9x0.9" % [tag, node.name]
		)
	_check(
		shared.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED
			and shared.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA
			and shared.cull_mode == BaseMaterial3D.CULL_DISABLED
			and not shared.no_depth_test,
		"%s: material UNSHADED/ALPHA/CULL_DISABLED with depth test" % tag
	)
	_check(
		absf(shared.albedo_color.r) < 0.001 and absf(shared.albedo_color.g) < 0.001
			and absf(shared.albedo_color.b) < 0.001 and absf(shared.albedo_color.a - 0.35) < 0.001,
		"%s: material albedo Color(0,0,0,0.35)" % tag
	)
	var texture := shared.albedo_texture as GradientTexture2D
	_check(
		texture != null and texture.fill == GradientTexture2D.FILL_RADIAL,
		"%s: albedo texture is a radial GradientTexture2D" % tag
	)


func _patch_average(image: Image, center: Vector2i, radius: int) -> Color:
	var sum := Color(0.0, 0.0, 0.0, 0.0)
	var samples := 0
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			var x := clampi(center.x + dx, 0, image.get_width() - 1)
			var y := clampi(center.y + dy, 0, image.get_height() - 1)
			sum += image.get_pixel(x, y)
			samples += 1
	return sum / float(samples)


func _brightness(color: Color) -> float:
	return (color.r + color.g + color.b) / 3.0


func _screen_point(cam: Camera3D, world: Vector3) -> Vector2i:
	var raw := cam.unproject_position(world)
	return Vector2i(roundi(raw.x), roundi(raw.y))


func _shot_and_measure(file_name: String, tag: String) -> void:
	var player: HeroUnit = game.get("player")
	var cam: Camera3D = game.get("camera")
	var blob := _blob_of(player)
	_check(blob != null and cam != null, "%s: blob/camera present for pixel check" % tag)
	if blob == null or cam == null:
		return
	var center := blob.global_position
	var cam_pos := cam.global_position
	print("BLOB_DEBUG %s player=(%.2f, %.2f) blob_y=%.3f cam=(%.1f, %.1f, %.1f) cam_dist=%.1f" % [
		tag, player.global_position.x, player.global_position.z, center.y,
		cam_pos.x, cam_pos.y, cam_pos.z, cam_pos.distance_to(center)])
	# The 45-degree battle camera hides most of the blob behind the hero, and
	# idle sway moves feet over fixed sample points, so brightness comparisons
	# against the textured floor are brittle. Instead: pause the world, capture
	# the same frame with the blob on and off. Whatever toggles is exactly the
	# blob's own contribution, independent of texture, decals, other heroes
	# and the body above it.
	get_tree().paused = true
	var on_image := _capture()
	blob.visible = false
	for _i in 2:
		await get_tree().process_frame
	var off_image := _capture()
	blob.visible = true
	get_tree().paused = false
	if on_image == null or off_image == null:
		_check(false, "%s: both captures present" % tag)
		return
	var responders := 0
	var max_diff := 0.0
	# At the battle zoom the whole 0.9 m quad is only ~8 px wide, so a ring of
	# sample points collapses behind the hero. Scan every pixel of the
	# projected disc instead; the world is paused, so the two captures differ
	# by the blob alone and single-pixel diffs are noise-free.
	var disc_radius_px := 8.0
	var right := cam.global_transform.basis.x
	if not cam.is_position_behind(center + right * 0.45):
		var edge := _screen_point(cam, center + right * 0.45)
		var disc_center := _screen_point(cam, center)
		disc_radius_px = clampf(absf(float(edge.x - disc_center.x)), 4.0, 40.0)
	var disc_center_px := _screen_point(cam, center)
	var scan := int(ceil(disc_radius_px)) + 1
	for dy in range(-scan, scan + 1):
		for dx in range(-scan, scan + 1):
			if float(dx * dx + dy * dy) > (disc_radius_px + 0.5) * (disc_radius_px + 0.5):
				continue
			var px := Vector2i(disc_center_px.x + dx, disc_center_px.y + dy)
			if px.x < 0 or px.y < 0 or px.x >= on_image.get_width() or px.y >= on_image.get_height():
				continue
			var diff := absf(
				_brightness(on_image.get_pixel(px.x, px.y)) - _brightness(off_image.get_pixel(px.x, px.y))
			)
			max_diff = maxf(max_diff, diff)
			if diff >= 0.03:
				responders += 1
	print("BLOB_PIXELS %s responders=%d max_diff=%.3f disc_px=%.0f" % [tag, responders, max_diff, disc_radius_px])
	_check(responders >= 3, "%s: toggling the blob changes floor pixels under the hero" % tag)
	# Locality: the same toggle must NOT touch the floor outside the ellipse.
	for far_point in [center + Vector3(0.0, 0.0, 1.0), center + Vector3(0.0, 0.0, 2.5)]:
		if cam.is_position_behind(far_point):
			continue
		var px := _screen_point(cam, far_point)
		var diff := absf(
			_brightness(_patch_average(on_image, px, 1)) - _brightness(_patch_average(off_image, px, 1))
		)
		_check(diff < 0.02, "%s: floor 1-2.5 m away untouched by the toggle" % tag)
	_save(on_image, file_name)


func _closeup_shot() -> void:
	var player: HeroUnit = game.get("player")
	var cam: Camera3D = game.get("camera")
	var blob := _blob_of(player)
	if blob == null or cam == null:
		return
	get_tree().paused = true
	cam.global_position = player.global_position + Vector3(2.6, 1.5, 2.6)
	cam.look_at(player.global_position + Vector3(0.0, 0.1, 0.2), Vector3.UP)
	for _i in 3:
		await get_tree().process_frame
	var image := _capture()
	get_tree().paused = false
	if image == null:
		_check(false, "closeup: viewport image captured")
		return
	var center := blob.global_position
	var inner_px := _screen_point(cam, center)
	var outer_px := _screen_point(cam, center + Vector3(-1.0, 0.0, -1.0))
	var edge_px := _screen_point(cam, center + Vector3(0.45, 0.0, 0.0))
	var meter_px := _screen_point(cam, center + Vector3(1.0, 0.0, 0.0))
	var inner_b := _brightness(_patch_average(image, inner_px, 2))
	var outer_b := _brightness(_patch_average(image, outer_px, 2))
	var blob_radius_px := absf(inner_px.x - edge_px.x)
	var meter_px_span := absf(inner_px.x - meter_px.x)
	print("BLOB_CLOSEUP inner=%.3f outer=%.3f radius_px=%.0f meter_px=%.0f" % [
		inner_b, outer_b, blob_radius_px, meter_px_span])
	_check(inner_b < outer_b - 0.08, "closeup: blob center clearly darker")
	_check(absf(blob_radius_px - meter_px_span * 0.45) < meter_px_span * 0.12, "closeup: blob spans ~0.9 m")
	_save(image, "blob_shadows_closeup_1168x540.png")


func _occlusion_and_death_checks() -> void:
	var player: HeroUnit = game.get("player")
	var blob := _blob_of(player)
	_check(blob != null, "occlusion: player blob exists")
	if blob != null:
		player.set_occluded_from_player(true)
		_check(not blob.is_visible_in_tree(), "occlusion: fog hides the blob")
		player.set_occluded_from_player(false)
		_check(blob.is_visible_in_tree(), "occlusion: blob back after fog")
	# Kill a living ally (never occluded next to the player) and wait out the
	# death animation: the visual root hides and takes the blob with it. Some
	# flows free the body outright, which also removes the blob.
	var heroes: Array = game.get("heroes")
	var victim: HeroUnit = null
	for hero in heroes:
		if hero != player and not bool(hero.get("dead")) and int(hero.get("team")) == int(player.get("team")) and _blob_of(hero) != null:
			victim = hero
			break
	_check(victim != null, "death: a living ally to kill")
	if victim != null:
		victim.take_damage(1000000.0)
		var visual: Node3D = null
		for _i in 240:
			await get_tree().process_frame
			if not is_instance_valid(victim):
				break
			visual = victim.get_node_or_null("Visual") as Node3D
			if visual != null and not visual.visible:
				break
		if not is_instance_valid(victim):
			_check(true, "death: body freed, blob gone with it")
		else:
			_check(
				(victim.get_node_or_null("Visual") as Node3D) != null
					and not (victim.get_node("Visual") as Node3D).visible,
				"death: blob hidden with the corpse"
			)
			_check(not _blob_of(victim).is_visible_in_tree(), "death: blob hidden with the corpse (tree)")


func _remote_checks() -> void:
	var remote := REMOTE_PLAYER.new()
	add_child(remote)
	remote.game = game
	remote.setup(901, {
		"name": "R901", "bot": false, "class": 0, "team": 1, "slot": 3,
		"hp": 1000.0, "max_hp": 1000.0, "attack_damage": 40.0, "alive": true,
	})
	var blob := remote.get_node_or_null("BlobShadow") as MeshInstance3D
	_check(blob != null, "remote: blob created")
	if blob == null:
		remote.queue_free()
		return
	_check(blob.material_override == HeroUnit.blob_shadow_material(), "remote: pooled material")
	_check(is_equal_approx(blob.global_position.y - remote.global_position.y, 0.055), "remote: local y 0.055")
	_check(blob.is_visible_in_tree(), "remote: blob visible")
	remote.set_occluded_from_player(true)
	_check(not blob.is_visible_in_tree(), "remote: occlusion hides the blob")
	remote.set_occluded_from_player(false)
	_check(blob.is_visible_in_tree(), "remote: blob back after occlusion")
	remote.apply_network_death()
	# The death clip plays with the body (and its blob) on screen; the corpse is
	# released only after Death_A plus the pose hold.
	_check(blob.is_visible_in_tree(), "remote: death keeps the blob while Death_A plays")
	for _i in 240:
		await get_tree().process_frame
		if not blob.is_visible_in_tree():
			break
	_check(not blob.is_visible_in_tree(), "remote: death hides the blob after the clip")
	remote.apply_network_respawn(remote.global_position, remote.rotation.y)
	_check(blob.is_visible_in_tree(), "remote: respawn shows the blob")
	remote.queue_free()


func _check_preview_gate() -> void:
	var preview := HeroUnit.new()
	add_child(preview)
	preview.setup(null, HeroUnit.Cls.WARRIOR, 0, false)
	preview.set_physics_process(false)
	var blob := _blob_of(preview)
	_check(blob != null, "preview: blob exists before the gate")
	preview.set_preview_mode(true)
	_check(blob != null and not blob.visible, "preview: set_preview_mode(true) hides the blob")
	preview.set_preview_mode(false)
	_check(blob != null and blob.visible, "preview: gate restores the blob")
	preview.queue_free()


func _capture() -> Image:
	var texture := get_viewport().get_texture()
	if texture == null:
		return null
	return texture.get_image()


func _save(image: Image, file_name: String) -> void:
	DirAccess.make_dir_recursive_absolute("user://ui_shots")
	image.save_png("user://ui_shots/%s" % file_name)
	var dst_dir := ProjectSettings.globalize_path("res://ui_shots")
	DirAccess.make_dir_recursive_absolute(dst_dir)
	var error := DirAccess.copy_absolute(
		ProjectSettings.globalize_path("user://ui_shots/%s" % file_name),
		dst_dir + "/" + file_name
	)
	if error != OK:
		print("BLOB_FAIL: shot copy %s (err %d)" % [file_name, error])
		failures += 1
	else:
		print("BLOB_SHOT=ui_shots/%s" % file_name)
