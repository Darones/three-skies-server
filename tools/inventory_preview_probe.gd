extends Node3D

## Inventory showcase probe (29.11.2026).
##
## Guards the simple "variant C" inventory: the 3D showcase backdrop/framing,
## the one-column wardrobe cards and the fact that equipping a weapon or a skin
## actually re-renders the preview.
##
##   godot_console --path . tools/InventoryPreviewProbe.tscn -- --layout=1440x734
##   godot_console --path . tools/InventoryPreviewProbe.tscn -- --layout=844x390 --mobile

const OUT_DIR := "user://ui_shots"

# The right wardrobe column holds one card per row (the profile column on the
# left got the extra width, so two columns per row no longer fit). A wardrobe
# card is a row: a 3:4-ish art thumb on the left, the name / rarity / action
# stack on the right. The thumb is the main visual, so it has to fill most of
# the row height; when it shrinks to a stamp the text stack has grown out of
# proportion with it (the 844x390 card used to be 124 px tall around a 64 px
# thumb).
const ART_MIN_HEIGHT_SHARE := 0.55
# The rest of the row belongs to the name / rarity / action stack, so the thumb
# must not take over the width either (it sits at 17-20 % of the row).
const ART_MAX_WIDTH_SHARE := 0.35
# Art is drawn in a 3:4 frame on mobile (48x64) and slightly wider on desktop
# (72x86); keep it portrait so the item silhouette is not squashed.
const ART_ASPECT_MIN := 0.70
const ART_ASPECT_MAX := 0.95

# Bug 11 (one showcase scale): flipping between Warrior / Mage / Huntress must
# neither resize the hero on the stand nor move the feet off the plinth line.
# The body silhouette (weapon excluded) has to cover the same share of the stage
# height, and the bottom edge has to land on the same pixel row.
const SCALE_HEIGHT_TOLERANCE := 0.03
const SCALE_BOTTOM_TOLERANCE_PX := 2.0
# The lobby's PREVIEW_BOTTOM_BIAS: the silhouette bottom sits this share of the
# window height below the plinth-centre row (report only; the check compares the
# classes with each other).
const PREVIEW_BOTTOM_BIAS_FOR_PROBE := 0.03

var failures := 0
var tag := "desktop"
var mobile := false
var lobby: Control


func _ready() -> void:
	var target := Vector2i(1440, 734)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--layout="):
			var parts := arg.trim_prefix("--layout=").split("x")
			if parts.size() == 2:
				target = Vector2i(int(parts[0]), int(parts[1]))
		elif arg == "--mobile":
			mobile = true
	if mobile or target.x < 500:
		mobile = true
		DeviceProfile.mobile_ui = true
		DeviceProfile.touch_controls = true
		get_tree().root.content_scale_size = Vector2i(960, 540)
	else:
		get_tree().root.content_scale_size = target
	DisplayServer.window_set_size(target)
	tag = "mobile" if mobile else "desktop"
	for i in 3:
		await get_tree().process_frame

	NetworkClient.api_base_url = "http://127.0.0.1:9"
	MetaProgression.player_id = 424242
	MetaProgression.player_nickname = "Александр77"
	MetaProgression.nickname_custom = true
	MetaProgression.profile_loaded = true
	MetaProgression.sky_shards = 5000
	MetaProgression.matches_played = 128
	MetaProgression.char_levels = {"warrior": 7, "mage": 5, "fairy": 4}
	MetaProgression.unlocked_weapons.assign([1, 2, 3, 4, 5, 6, 7, 8, 9, 101, 102])
	MetaProgression.equipped_weapons = {"warrior": 4, "mage": 3, "fairy": 2}
	MetaProgression.equipped_skins = {"warrior": 1, "mage": 0, "fairy": 0}

	lobby = (load("res://scenes/Lobby.tscn") as PackedScene).instantiate() as Control
	add_child(lobby)
	for i in 20:
		await get_tree().process_frame
	MetaProgression.profile_loaded = true
	lobby.set("selected_class", 0)
	lobby.call("_refresh_selection")
	for i in 6:
		await get_tree().process_frame
	lobby.call("_open_player_menu")
	for i in 20:
		await get_tree().process_frame

	_check_showcase()
	_check_columns()
	_check_skills()
	await _check_preview_scale()
	await _check_cards()
	await _shot("qa_inventory_preview_%s" % tag)

	# Legendary axe (id 4) is equipped at this point: swap it for the longsword.
	var before_weapon := await _preview_hash()
	var before_signature := String(lobby.get("preview_weapon_signature"))
	lobby.call("_on_inventory_weapon_pressed", 7)
	await _frames(18)
	var after_weapon := await _preview_hash()
	_check(after_weapon != before_weapon, "equipping a weapon re-renders the 3D preview")
	_check(String(lobby.get("preview_weapon_signature")) != before_signature,
		"preview weapon signature changes")
	_check(_preview_weapon_model().contains("longsword"),
		"preview holds the newly equipped longsword (got '%s')" % _preview_weapon_model())
	await _shot("qa_inventory_preview_weapon_%s" % tag)

	# Skin swap: the barbarian skin is on, switch to the standard look.
	var before_skin_share := _preview_share()
	var before_skin := await _preview_hash()
	lobby.call("_on_default_skin_pressed")
	await _frames(24)
	var after_skin := await _preview_hash()
	_check(after_skin != before_skin, "unequipping the skin re-renders the 3D preview")
	_check(not _preview_name_text().contains("Варвар"),
		"caption follows the standard look (got '%s')" % _preview_name_text())
	# Bug 11: a skin is a different model (the barbarian is 22 % taller than the
	# standard warrior), but the stand must not resize around it.
	var after_skin_share := _preview_share()
	print("PREVIEW_SKIN_SCALE before=%.4f after=%.4f" % [before_skin_share, after_skin_share])
	_check(absf(after_skin_share - before_skin_share) <= SCALE_HEIGHT_TOLERANCE,
		"skin swap keeps the showcase size (%.1f%% vs %.1f%%)"
		% [after_skin_share * 100.0, before_skin_share * 100.0])
	await _shot("qa_inventory_preview_default_skin_%s" % tag)
	lobby.call("_on_inventory_skin_pressed", 1)
	await _frames(24)

	_check(lobby.get("preview_viewport").render_target_update_mode == SubViewport.UPDATE_ONCE,
		"preview viewport goes back to UPDATE_ONCE (zero 3D frames at rest)")

	await _check_weapon_in_hand()

	lobby.call("_close_player_menu")
	await _frames(6)
	lobby.call("_open_shard_shop")
	lobby.call("_select_shop_hero", 2)
	lobby.call("_change_shop_page", 1)
	await _frames(10)
	_check_shop_cards()
	await _shot("qa_shop_preview_%s" % tag)
	# Warrior page 3 carries the legendary skin card: 3:4 art, no crop.
	lobby.call("_change_shop_page", 1)
	await _frames(8)
	await _shot("qa_shop_skin_card_%s" % tag)

	print("INVENTORY_PREVIEW_FAILURES=%d" % failures)
	print("INVENTORY_PREVIEW_DIR=", ProjectSettings.globalize_path(OUT_DIR))
	get_tree().quit(1 if failures > 0 else 0)


func _check_showcase() -> void:
	var panel := lobby.get("player_menu_hero") as Control
	var stage := lobby.get("preview_stage") as Control
	var viewport := lobby.get("preview_viewport") as SubViewport
	_check(panel != null and stage != null and viewport != null, "showcase nodes exist")
	if panel == null or stage == null or viewport == null:
		return
	print("SHOWCASE panel=", panel.get_global_rect(), " stage=", stage.get_global_rect(),
		" viewport=", viewport.size)
	_check(stage.get_global_rect().size.y >= 0.5 * panel.get_global_rect().size.y,
		"3D stage takes at least half of the hero panel")
	_check(panel.get_global_rect().encloses(stage.get_global_rect()),
		"3D stage stays inside the hero panel")
	_check(viewport.size.x > 100 and viewport.size.y > 100, "preview viewport has a real size")
	var backdrop := stage.find_child("PreviewBackdrop", true, false) as TextureRect
	var vignette := stage.find_child("PreviewVignette", true, false) as TextureRect
	_check(backdrop != null and backdrop.texture != null, "gradient backdrop is drawn")
	_check(vignette != null and vignette.texture != null, "vignette layer is drawn")
	_check(stage.get_node_or_null("SelectedHeroPreview") is SubViewportContainer,
		"3D window is a SubViewportContainer")
	var round_material := lobby.get("preview_round_material") as ShaderMaterial
	_check(round_material != null and round_material.shader != null,
		"rounded-corner material is applied to the 3D window")
	_check(_preview_name_text() != "" and _preview_rarity_text() != "",
		"showcase caption has a name and a rarity line")


## The three lobby columns must sit side by side inside PlayerMenuColumns:
## profile (wide), 3D showcase, wardrobe (one card per row).
func _check_columns() -> void:
	var columns := lobby.find_child("PlayerMenuColumns", true, false) as Control
	var profile := lobby.get("player_menu_profile") as Control
	var hero := lobby.get("player_menu_hero") as Control
	var wardrobe := lobby.get("player_menu_wardrobe") as Control
	_check(columns != null and profile != null and hero != null and wardrobe != null,
		"player menu columns exist")
	if columns == null or profile == null or hero == null or wardrobe == null:
		return
	var columns_rect := columns.get_global_rect()
	var profile_rect := profile.get_global_rect()
	var hero_rect := hero.get_global_rect()
	var wardrobe_rect := wardrobe.get_global_rect()
	print("COLUMNS rect=", columns_rect)
	print("COLUMN profile=", profile_rect)
	print("COLUMN hero=", hero_rect)
	print("COLUMN wardrobe=", wardrobe_rect)
	var pairs := [
		[profile_rect, "profile", hero_rect, "hero"],
		[profile_rect, "profile", wardrobe_rect, "wardrobe"],
		[hero_rect, "hero", wardrobe_rect, "wardrobe"],
	]
	for pair in pairs:
		var a: Rect2 = pair[0]
		var b: Rect2 = pair[2]
		# Shrink 1 px so a shared edge is not counted as an overlap.
		_check(not a.grow(-1.0).intersects(b.grow(-1.0)),
			"%s and %s columns do not overlap" % [pair[1], pair[3]])
	for pair in pairs:
		var a: Rect2 = pair[0]
		_check(columns_rect.grow(1.0).encloses(a),
			"%s column stays inside PlayerMenuColumns" % pair[1])
	_check(profile_rect.size.x > hero_rect.size.x,
		"profile column is wider than the showcase (%.1f vs %.1f)"
		% [profile_rect.size.x, hero_rect.size.x])
	_check(profile_rect.size.x > wardrobe_rect.size.x,
		"profile column is wider than the wardrobe (%.1f vs %.1f)"
		% [profile_rect.size.x, wardrobe_rect.size.x])


## Skill rows carry the damage line («Название · N с · урон X») and never spill
## past the profile column: a clipped title hides exactly what the row is for.
func _check_skills() -> void:
	var box := lobby.find_child("SkillInfoBox", true, false) as VBoxContainer
	var profile := lobby.get("player_menu_profile") as Control
	_check(box != null and profile != null, "skill list exists")
	if box == null or profile == null:
		return
	var profile_rect := profile.get_global_rect()
	var rows := 0
	var with_damage := 0
	for row in box.get_children():
		rows += 1
		for node in row.find_children("*", "Label", true, false):
			var label := node as Label
			print("SKILL ", label.text, " size=", label.size,
				" min=", label.get_combined_minimum_size(),
				" autowrap=", label.autowrap_mode, " tooltip=", label.tooltip_text.replace("\n", " | "))
			var fits := label.autowrap_mode != TextServer.AUTOWRAP_OFF \
				or label.get_combined_minimum_size().x <= label.size.x + 1.0
			_check(fits, "skill line fits its column (%s)" % label.text)
			_check(label.get_global_rect().end.x <= profile_rect.end.x + 1.0,
				"skill line stays inside the profile column (%s)" % label.text)
			_check(label.text.count("·") >= 2,
				"skill line names the effect (%s)" % label.text)
			if label.text.contains("урон"):
				with_damage += 1
	_check(rows >= 3, "skill list has three rows (got %d)" % rows)
	_check(with_damage >= 1, "a skill line shows its damage (got %d)" % with_damage)


## Bug 11: the showcase frames a fixed reference body, so the three classes must
## land at the same on-screen size and on the same plinth line. Measures the
## body silhouette from mesh vertices (the in-hand weapon is excluded — a long
## staff is not the character) and prints the numbers per class.
func _check_preview_scale() -> void:
	var stage := lobby.get("preview_stage") as Control
	var viewport := lobby.get("preview_viewport") as SubViewport
	_check(stage != null and viewport != null, "showcase for the scale check exists")
	if stage == null or viewport == null or viewport.size.y <= 8.0:
		return
	var keys := ["warrior", "mage", "fairy"]
	var shares: Array[float] = []
	var bottoms: Array[float] = []
	for cls in 3:
		lobby.set("selected_class", cls)
		lobby.call("_refresh_hero_preview")
		await _frames(20)
		var hero := lobby.get("preview_hero") as Node3D
		var camera := lobby.get("preview_camera") as Camera3D
		_check(hero != null and camera != null, "%s preview rig exists" % keys[cls])
		if hero == null or camera == null:
			continue
		var silhouette := _preview_silhouette(hero, camera)
		var rect: Rect2 = silhouette["rect"]
		var share := rect.size.y / viewport.size.y
		print("PREVIEW_SCALE class=%d hero=%s scale=%.3f pos_y=%.4f body_h=%.2f m screen_h=%.1f stage=(%.0fx%.0f) share=%.4f bottom=%.1f feet_y=%.4f meshes=%d verts=%d cam=%s target_row=%.1f" % [
			cls, keys[cls], hero.scale.y, hero.position.y, silhouette["height"], rect.size.y,
			viewport.size.x, viewport.size.y, share, rect.end.y, silhouette["min_y"],
			silhouette["meshes"], silhouette["vertices"], str(camera.global_position),
			camera.unproject_position(Vector3(0.0, 0.025, 0.0)).y
				+ viewport.size.y * PREVIEW_BOTTOM_BIAS_FOR_PROBE])
		shares.append(share)
		bottoms.append(rect.end.y)
		await _shot_named("preview_scale_%s" % keys[cls])
	# Back to the warrior: the rest of the probe expects his wardrobe.
	lobby.set("selected_class", 0)
	lobby.call("_refresh_hero_preview")
	await _frames(16)
	if shares.size() < 3:
		_check(false, "three hero classes measured (got %d)" % shares.size())
		return
	var min_share: float = shares.min()
	var max_share: float = shares.max()
	var average := (min_share + max_share) * 0.5
	var spread := (max_share - min_share) / maxf(average, 0.0001)
	var bottom_spread: float = bottoms.max() - bottoms.min()
	print("PREVIEW_SCALE_SPREAD shares=%s spread=%.2f%% bottom_px=%s bottom_delta=%.1f" % [
		str(shares), spread * 100.0, str(bottoms), bottom_spread])
	_check(spread <= SCALE_HEIGHT_TOLERANCE,
		"heroes share one showcase size (spread %.1f%% of the stage height, limit %d%%)"
		% [spread * 100.0, int(SCALE_HEIGHT_TOLERANCE * 100.0)])
	_check(bottom_spread <= SCALE_BOTTOM_TOLERANCE_PX,
		"feet land on the same plinth line (%.1f px, limit %.0f px)"
		% [bottom_spread, SCALE_BOTTOM_TOLERANCE_PX])


## Share of the showcase window the current hero's body silhouette covers.
func _preview_share() -> float:
	var hero := lobby.get("preview_hero") as Node3D
	var camera := lobby.get("preview_camera") as Camera3D
	var viewport := lobby.get("preview_viewport") as SubViewport
	if hero == null or camera == null or viewport == null or viewport.size.y <= 8.0:
		return 0.0
	var rect: Rect2 = _preview_silhouette(hero, camera)["rect"]
	return rect.size.y / viewport.size.y


## Same measurement the lobby uses: visible body vertices (weapon skipped),
## projected through the showcase camera.
func _preview_silhouette(hero: Node3D, camera: Camera3D) -> Dictionary:
	var skip: Array[Node] = []
	for property in ["weapon_instance", "weapon_attachment"]:
		var node := hero.get(property) as Node
		if node != null and is_instance_valid(node):
			skip.append(node)
	var top := INF
	var bottom := -INF
	var left := INF
	var right := -INF
	var min_y := INF
	var max_y := -INF
	var meshes := 0
	var vertices := 0
	for node in hero.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh == null or mesh.mesh == null or not mesh.visible or skip.has(mesh):
			continue
		meshes += 1
		var xform := mesh.global_transform
		for surface in mesh.mesh.get_surface_count():
			var arrays: Array = mesh.mesh.surface_get_arrays(surface)
			if arrays.size() <= Mesh.ARRAY_VERTEX:
				continue
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var step := maxi(1, points.size() / 3000)
			for index in range(0, points.size(), step):
				var world: Vector3 = xform * points[index]
				vertices += 1
				min_y = minf(min_y, world.y)
				max_y = maxf(max_y, world.y)
				if camera.is_position_behind(world):
					continue
				var point := camera.unproject_position(world)
				left = minf(left, point.x)
				right = maxf(right, point.x)
				top = minf(top, point.y)
				bottom = maxf(bottom, point.y)
	var result := {"rect": Rect2(), "min_y": 0.0, "height": 0.0, "meshes": 0, "vertices": 0}
	if top == INF:
		return result
	result["rect"] = Rect2(Vector2(left, top), Vector2(right - left, bottom - top))
	result["min_y"] = min_y
	result["height"] = max_y - min_y
	result["meshes"] = meshes
	result["vertices"] = vertices
	return result


## Bug (02.12.2026): the equipped weapon did not read on the showcase hero.
## Guards both halves of the fix: the model is really attached to the hand bone
## (grip point on the palm), it is drawn (pixel diff with the model culled, not
## just `visible = true`), it has a usable on-screen size, and its shaft is not
## pointing at the lens (the old mage staff drew as a gold blob in the fist).
const WEAPON_MIN_SCREEN_PX := 18.0
const WEAPON_MIN_DRAWN_PX := 100
const WEAPON_HAND_TOLERANCE := 0.02
const WEAPON_MAX_AXIS_DEPTH := 0.60
const WEAPON_LEGENDARY := {"warrior": 17, "mage": 15, "fairy": 8}


func _check_weapon_in_hand() -> void:
	var viewport := lobby.get("preview_viewport") as SubViewport
	_check(viewport != null, "weapon check has the showcase viewport")
	if viewport == null:
		return
	var keys := ["warrior", "mage", "fairy"]
	for cls in keys.size():
		var key: String = keys[cls]
		MetaProgression.equipped_skins[key] = 0
		for variant in [["standard", 0], ["legendary", int(WEAPON_LEGENDARY[key])]]:
			var kind := String(variant[0])
			MetaProgression.equipped_weapons[key] = int(variant[1])
			lobby.set("selected_class", cls)
			lobby.call("_refresh_selection")
			lobby.call("_refresh_weapon_shop")
			lobby.call("_refresh_hero_preview")
			await _frames(34)
			var hero := lobby.get("preview_hero") as Node3D
			var camera := lobby.get("preview_camera") as Camera3D
			_check(hero != null and camera != null, "%s/%s rig exists" % [key, kind])
			if hero == null or camera == null:
				continue
			var snapshot := await _weapon_snapshot(hero, camera, viewport)
			var label := "%s/%s" % [key, kind]
			print("WEAPON_PREVIEW %s external=%s visible=%s attached=%s grip=%.4f size=%.1fx%.1f drawn=%d axis=%.2f model=%s" % [
				label, str(snapshot["external"]), str(snapshot["visible"]),
				str(snapshot["attached"]), float(snapshot["grip"]),
				(snapshot["rect"] as Rect2).size.x, (snapshot["rect"] as Rect2).size.y,
				int(snapshot["drawn"]), float(snapshot["axis"]), String(snapshot["model"])])
			_check(bool(snapshot["visible"]), "weapon %s model is visible" % label)
			_check(bool(snapshot["attached"]), "weapon %s hangs on the hand bone" % label)
			if bool(snapshot["external"]):
				_check(float(snapshot["grip"]) <= WEAPON_HAND_TOLERANCE,
					"weapon %s grip sits in the palm (%.3f m, limit %.2f)"
					% [label, float(snapshot["grip"]), WEAPON_HAND_TOLERANCE])
			var rect: Rect2 = snapshot["rect"]
			_check(rect.size.x >= WEAPON_MIN_SCREEN_PX and rect.size.y >= WEAPON_MIN_SCREEN_PX,
				"weapon %s has a real on-screen size (%.0fx%.0f px, limit %.0f)"
				% [label, rect.size.x, rect.size.y, WEAPON_MIN_SCREEN_PX])
			_check(int(snapshot["drawn"]) >= WEAPON_MIN_DRAWN_PX,
				"weapon %s is really drawn in the showcase (%d px, limit %d)"
				% [label, int(snapshot["drawn"]), WEAPON_MIN_DRAWN_PX])
			if bool(snapshot["external"]):
				_check(float(snapshot["axis"]) <= WEAPON_MAX_AXIS_DEPTH,
					"weapon %s reads from the showcase camera (shaft %.2f of the view, limit %.2f)"
					% [label, float(snapshot["axis"]), WEAPON_MAX_AXIS_DEPTH])
			if kind == "legendary":
				await _shot_named("weapon_preview_%s" % key)
				await _shot_weapon_closeup("weapon_preview_%s_close" % key, viewport)
			else:
				await _shot_named("weapon_preview_%s_standard" % key)
				await _shot_weapon_closeup("weapon_preview_%s_standard_close" % key, viewport)
	# Leave the wardrobe as the rest of the probe expects it (the shop opens next).
	MetaProgression.equipped_weapons["warrior"] = 7
	MetaProgression.equipped_skins["warrior"] = 1
	lobby.set("selected_class", 0)
	lobby.call("_refresh_selection")
	lobby.call("_refresh_weapon_shop")
	lobby.call("_refresh_hero_preview")
	await _frames(10)


## Everything the weapon check needs, measured on the real preview nodes.
func _weapon_snapshot(hero: Node3D, camera: Camera3D, viewport: SubViewport) -> Dictionary:
	var weapon := hero.get("weapon_instance") as Node3D
	var external := weapon != null and is_instance_valid(weapon)
	var meshes: Array = []
	if external:
		if weapon is MeshInstance3D:
			meshes.append(weapon)
		meshes.append_array(weapon.find_children("*", "MeshInstance3D", true, false))
	else:
		var gears := hero.get("gear_nodes") as Dictionary
		for gear_name in gears.keys():
			var mesh := gears[gear_name] as MeshInstance3D
			if mesh == null or not mesh.visible:
				continue
			var item_name := String(gear_name)
			# A shield or a mug is not the weapon on display.
			if item_name.contains("Shield") or item_name.contains("Mug"):
				continue
			meshes.append(mesh)
	var rect := _weapon_screen_rect(meshes, camera)
	var palm := Vector3.INF
	var skeleton := hero.get("weapon_skeleton") as Skeleton3D
	var bone_index := int(hero.get("weapon_bone_index"))
	if skeleton != null and is_instance_valid(skeleton) and bone_index >= 0:
		palm = (skeleton.global_transform * skeleton.get_bone_global_pose(bone_index)).origin
	var grip := -1.0
	if external and palm.x != INF:
		var closest = lobby.call("_preview_weapon_closest_point", weapon, palm)
		if closest != null:
			grip = palm.distance_to(closest)
	var axis_depth := -1.0
	if external:
		var long_axis: Vector3 = lobby.call("_preview_weapon_long_axis", weapon)
		if long_axis != Vector3.ZERO:
			var forward := (-camera.global_transform.basis.z).normalized()
			var direction := (weapon.global_transform.basis * long_axis).normalized()
			axis_depth = absf(direction.dot(forward))
	var attached := false
	if external:
		attached = skeleton != null and is_instance_valid(skeleton) and bone_index >= 0
	elif not meshes.is_empty():
		var node: Node = (meshes[0] as Node).get_parent()
		while node != null:
			if node is BoneAttachment3D:
				attached = true
				break
			node = node.get_parent()
	var visible := false
	for node in meshes:
		if (node as MeshInstance3D).is_visible_in_tree():
			visible = true
			break
	var model := ""
	if external:
		model = String(weapon.name)
	return {
		"external": external,
		"visible": visible,
		"attached": attached,
		"grip": grip,
		"rect": rect,
		"drawn": await _weapon_drawn_pixels(meshes, viewport),
		"axis": axis_depth,
		"model": model,
	}


func _weapon_screen_rect(meshes: Array, camera: Camera3D) -> Rect2:
	var left := INF
	var top := INF
	var right := -INF
	var bottom := -INF
	for node in meshes:
		var mesh := node as MeshInstance3D
		if mesh == null or mesh.mesh == null or not mesh.is_visible_in_tree():
			continue
		var xform := mesh.global_transform
		for surface in mesh.mesh.get_surface_count():
			var arrays: Array = mesh.mesh.surface_get_arrays(surface)
			if arrays.size() <= Mesh.ARRAY_VERTEX:
				continue
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var step := maxi(1, vertices.size() / 2500)
			for index in range(0, vertices.size(), step):
				var world: Vector3 = xform * vertices[index]
				if camera.is_position_behind(world):
					continue
				var point := camera.unproject_position(world)
				left = minf(left, point.x)
				top = minf(top, point.y)
				right = maxf(right, point.x)
				bottom = maxf(bottom, point.y)
	if left == INF:
		return Rect2()
	return Rect2(Vector2(left, top), Vector2(right - left, bottom - top))


## Renders the showcase with the weapon meshes culled and diffs the pixels: the
## only honest proof that the model is on screen (a `visible` flag is not).
func _weapon_drawn_pixels(meshes: Array, viewport: SubViewport) -> int:
	if meshes.is_empty():
		return 0
	var saved := {}
	for node in meshes:
		var mesh := node as MeshInstance3D
		if mesh == null:
			continue
		saved[mesh] = mesh.layers
		mesh.layers = 0
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	await _frames(3)
	await RenderingServer.frame_post_draw
	var without := viewport.get_texture().get_image()
	for mesh in saved.keys():
		(mesh as MeshInstance3D).layers = saved[mesh]
	await _frames(3)
	await RenderingServer.frame_post_draw
	var with_weapon := viewport.get_texture().get_image()
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	if without == null or with_weapon == null:
		return 0
	var width := mini(without.get_width(), with_weapon.get_width())
	var height := mini(without.get_height(), with_weapon.get_height())
	if width <= 0 or height <= 0:
		return 0
	var on_data := with_weapon.get_data()
	var off_data := without.get_data()
	var stride := on_data.size() / maxi(with_weapon.get_width() * with_weapon.get_height(), 1)
	var changed := 0
	for y in height:
		for x in width:
			var index := (y * with_weapon.get_width() + x) * stride
			var difference := 0
			for channel in mini(stride, 3):
				difference += absi(int(on_data[index + channel]) - int(off_data[index + channel]))
			if difference > 12:
				changed += 1
	return changed


## The showcase alone, 3x nearest-neighbour, so the weapon can be inspected
## without a 232x213 window. Written next to the other ui_shots frames.
func _shot_weapon_closeup(base_name: String, viewport: SubViewport) -> void:
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	if image == null:
		failures += 1
		print("SHOT_FAIL ", base_name)
		return
	image.resize(image.get_width() * 3, image.get_height() * 3, Image.INTERPOLATE_NEAREST)
	var directory := ProjectSettings.globalize_path("res://ui_shots")
	DirAccess.make_dir_recursive_absolute(directory)
	var suffix := "" if mobile else "_%s" % tag
	var path := "%s/%s%s.png" % [directory, base_name, suffix]
	var error := image.save_png(path)
	if error != OK:
		failures += 1
		print("SHOT_FAIL ", base_name, " ", error)
	else:
		print("SHOT ", base_name, " ", image.get_size(), " ", path)


func _check_cards() -> void:
	var wardrobe := lobby.get("player_menu_wardrobe") as Control
	var skins_grid := wardrobe.find_child("Grid_СКИНЫ", true, false) as GridContainer
	var weapons_grid := wardrobe.find_child("Grid_ОРУЖИЕ", true, false) as GridContainer
	_check(skins_grid != null and skins_grid.columns == 1,
		"skins grid has one column (got %d)" % [0 if skins_grid == null else skins_grid.columns])
	_check(weapons_grid != null and weapons_grid.columns == 1,
		"weapons grid has one column (got %d)" % [0 if weapons_grid == null else weapons_grid.columns])
	var cards := 0
	for card in _visible_cards():
		cards += 1
		var card_rect := card.get_global_rect()
		var grid := card.get_parent() as GridContainer
		var grid_width := 0.0 if grid == null else grid.get_global_rect().size.x
		print("CARD ", card.name, " rect=", card_rect, " grid_width=", grid_width)
		# Cards live in a scroll: vertical clipping at the scroll edge is normal,
		# horizontal overflow is not.
		var panel_rect := wardrobe.get_global_rect()
		_check(card_rect.position.x >= panel_rect.position.x - 1.0
			and card_rect.end.x <= panel_rect.end.x + 1.0,
			"card %s stays inside the wardrobe width" % card.name)
		# One column: the single card takes the whole grid width (a scrollbar
		# may sit to its right, the grid is already narrowed by it).
		_check(grid_width <= 0.0 or absf(card_rect.size.x - grid_width) <= 2.0,
			"card %s fills the one-column grid width (%.1f of %.1f)"
			% [card.name, card_rect.size.x, grid_width])
		var art := card.get_meta("inventory_art", null) as Control
		if art != null:
			var art_rect := art.get_global_rect()
			var height_share := art_rect.size.y / maxf(1.0, card_rect.size.y)
			var width_share := art_rect.size.x / maxf(1.0, card_rect.size.x)
			var aspect := art_rect.size.x / maxf(1.0, art_rect.size.y)
			print("ART ", card.name, " rect=", art_rect, " height_share=%.3f width_share=%.3f aspect=%.3f"
				% [height_share, width_share, aspect])
			_check(height_share >= ART_MIN_HEIGHT_SHARE,
				"card %s art fills at least %d%% of the card height (got %d%%)"
				% [card.name, int(ART_MIN_HEIGHT_SHARE * 100.0), int(round(height_share * 100.0))])
			_check(width_share <= ART_MAX_WIDTH_SHARE,
				"card %s keeps the row width for the text stack (art %d%%)"
				% [card.name, int(round(width_share * 100.0))])
			_check(card_rect.encloses(art_rect),
				"card %s art stays inside the card" % card.name)
			_check(aspect >= ART_ASPECT_MIN and aspect <= ART_ASPECT_MAX,
				"card %s art keeps a portrait thumb (aspect %.2f)" % [card.name, aspect])
		var button := card.get_meta("inventory_action", null) as Control
		var ribbon := card.get_meta("inventory_ribbon", null) as Control
		print("ACTIONS ", card.name, " button=", button != null and button.visible,
			" ribbon=", ribbon != null and ribbon.visible)
		var actions := int(button != null and button.visible) + int(ribbon != null and ribbon.visible)
		_check(actions == 1, "card %s has exactly one action (ribbon or button)" % card.name)
		var action := button if button != null and button.visible else ribbon
		if action != null:
			_check(card_rect.grow(1.0).encloses(action.get_global_rect()),
				"card %s action stays inside the card" % card.name)
		var name_label := card.find_child("Name", true, false) as Label
		if name_label != null and not name_label.text.strip_edges().is_empty():
			_check(name_label.text.ends_with("…") == false,
				"card %s name is not ellipsized" % card.name)
		for text_name in ["Name", "Meta"]:
			var text_label := card.find_child(text_name, true, false) as Label
			if text_label == null:
				continue
			# clip_text zeroes the label's own minimum, so measure the glyph run.
			var text_font := text_label.get_theme_font("font")
			var text_size := text_label.get_theme_font_size("font_size")
			var text_width := text_font.get_string_size(text_label.text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, text_size).x
			print("CARD_TEXT ", card.name, " ", text_name, " text=", text_label.text,
				" width=", text_width, " box=", text_label.size.x,
				" font=", text_size)
			# The rarity line must stay whole; a long item name is allowed to
			# ellipsize (that is what the 18 px mobile floor buys at this width).
			if text_name == "Meta":
				_check(text_width <= text_label.size.x + 1.0,
					"card %s %s fits its row without clipping (%.1f of %.1f)"
					% [card.name, text_name, text_width, text_label.size.x])
	_check(cards >= 4, "the wardrobe shows at least four cards (got %d)" % cards)
	var equipped_cards := 0
	for card in _visible_cards():
		var ribbon := card.get_meta("inventory_ribbon", null) as Control
		if ribbon != null and ribbon.visible:
			equipped_cards += 1
	_check(equipped_cards == 2, "one skin and one weapon carry the gold ribbon (got %d)" % equipped_cards)
	# Hover: the first visible card lifts by 2 % and swaps to the bright frame.
	var hover_card: PanelContainer = null
	for card in _visible_cards():
		if card.get_meta("inventory_ribbon", null) == null:
			continue
		hover_card = card
		break
	if hover_card != null:
		hover_card.mouse_entered.emit()
		for i in 10:
			await get_tree().process_frame
		_check(hover_card.scale.x > 1.01, "hover lifts the card (scale %.3f)" % hover_card.scale.x)
		var hover_style := hover_card.get_theme_stylebox("panel") as StyleBoxFlat
		_check(hover_style != null and hover_style.border_color.a > 0.5,
			"hover swaps to the brighter frame")
		hover_card.mouse_exited.emit()
		for i in 10:
			await get_tree().process_frame
		_check(hover_card.scale.x < 1.01, "mouse exit drops the card back")


func _check_shop_cards() -> void:
	var row := lobby.get("shop_cards_row") as Control
	var panel := lobby.get("shop_panel") as Control
	_check(row != null and panel != null, "shop row exists")
	if row == null or panel == null:
		return
	var cards := 0
	for child in row.get_children():
		if child is PanelContainer:
			cards += 1
			var card := child as Control
			_check(panel.get_global_rect().encloses(card.get_global_rect()),
				"shop card %s stays inside the panel" % card.name)
			var image := card.find_child("ShopCardImage", true, false) as Control
			_check(image != null and image.get_global_rect().size.x >= 0.8 * card.get_global_rect().size.x,
				"shop card %s art uses the card width" % card.name)
	_check(cards == 3, "shop row has three cards (got %d)" % cards)


func _visible_cards() -> Array[Control]:
	var result: Array[Control] = []
	var wardrobe := lobby.get("player_menu_wardrobe") as Control
	if wardrobe == null:
		return result
	for node in wardrobe.find_children("*", "PanelContainer", true, false):
		var card := node as PanelContainer
		if card.visible and card.has_meta("inventory_art"):
			result.append(card)
	return result


func _preview_weapon_model() -> String:
	var hero := lobby.get("preview_hero") as Node
	if hero == null:
		return ""
	var weapon = hero.get("weapon_instance")
	if weapon == null or not is_instance_valid(weapon):
		return ""
	return String((weapon as Node).scene_file_path)


func _preview_name_text() -> String:
	var label := lobby.get("preview_name_label") as Label
	return "" if label == null else label.text


func _preview_rarity_text() -> String:
	var label := lobby.get("preview_rarity_label") as Label
	return "" if label == null else label.text


func _preview_hash() -> int:
	await RenderingServer.frame_post_draw
	var viewport := lobby.get("preview_viewport") as SubViewport
	if viewport == null:
		return 0
	var image := viewport.get_texture().get_image()
	image.convert(Image.FORMAT_RGBA8)
	return hash(image.get_data())


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _shot(screen_name: String) -> void:
	for i in 2:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var image := get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [OUT_DIR, screen_name]
	var error := image.save_png(path)
	if error != OK:
		failures += 1
		print("SHOT_FAIL ", screen_name, " ", error)
	else:
		print("SHOT ", screen_name, " ", image.get_size(), " ", path)


## Bug 11 evidence frames, copied into the project so they can be opened at a
## stable path: ui_shots/preview_scale_<class>.png (mobile run keeps the plain
## name, the desktop run gets a `_desktop` suffix so it cannot overwrite them).
func _shot_named(base_name: String) -> void:
	for i in 2:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var directory := ProjectSettings.globalize_path("res://ui_shots")
	DirAccess.make_dir_recursive_absolute(directory)
	var image := get_viewport().get_texture().get_image()
	var suffix := "" if mobile else "_%s" % tag
	var path := "%s/%s%s.png" % [directory, base_name, suffix]
	var error := image.save_png(path)
	if error != OK:
		failures += 1
		print("SHOT_FAIL ", base_name, " ", error)
	else:
		print("SHOT ", base_name, image.get_size(), " ", path)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)
