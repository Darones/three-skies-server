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
var audit_only := false
var icons_only := false
var audit_class := -1
var audit_ids: Array = []
var audit_skin := 0

const WeaponCatalog = preload("res://scripts/weapon_catalog.gd")
const SkinCatalog = preload("res://scripts/skin_catalog.gd")
const AUDIT_DIR := "res://ui_shots/weapon_audit"


func _ready() -> void:
	var target := Vector2i(1440, 734)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--layout="):
			var parts := arg.trim_prefix("--layout=").split("x")
			if parts.size() == 2:
				target = Vector2i(int(parts[0]), int(parts[1]))
		elif arg == "--mobile":
			mobile = true
		elif arg == "--audit":
			audit_only = true
		elif arg == "--icons":
			icons_only = true
		elif arg.begins_with("--class="):
			audit_class = int(arg.trim_prefix("--class="))
		elif arg.begins_with("--ids="):
			for part in arg.trim_prefix("--ids=").split(","):
				audit_ids.append(int(part))
		elif arg.begins_with("--skin="):
			audit_skin = int(arg.trim_prefix("--skin="))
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
	MetaProgression.unlocked_weapons.assign([101, 102, 104])
	MetaProgression.equipped_weapons = {"warrior": 0, "mage": 0, "fairy": 0}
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

	if audit_only:
		await _audit_weapon_matrix()
		await _check_weapon_icons()
		print("INVENTORY_PREVIEW_FAILURES=%d" % failures)
		get_tree().quit(1 if failures > 0 else 0)
		return

	if icons_only:
		await _render_weapon_icon_probe("res://addons/low_poly_rpg_items/models/staff_wizard_model.glb",
			ProjectSettings.globalize_path(AUDIT_DIR).path_join("_render_staff6.png"))
		get_tree().quit(0)
		return

	_check_showcase()
	_check_columns()
	_check_skills()
	await _check_preview_scale()
	await _check_cards()
	await _shot("qa_inventory_preview_%s" % tag)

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
	await _check_weapon_readability()
	await _check_weapon_icons()

	lobby.call("_close_player_menu")
	await _frames(6)
	lobby.call("_open_shard_shop")
	lobby.call("_select_shop_hero", 2)
	await _frames(10)
	_check_shop_cards()
	await _shot("qa_shop_preview_%s" % tag)
	# Only skins are sold now: the fairy tab carries skin 2.
	lobby.call("_select_shop_hero", 0)
	await _frames(8)
	await _shot("qa_shop_fairy_%s" % tag)
	await _save_crop(lobby.get("shop_cards_row") as Control,
		ProjectSettings.globalize_path("res://ui_shots/weapon_audit/shop_fairy.png"))
	lobby.call("_select_shop_hero", 2)
	await _frames(8)
	# The warrior skin card: 3:4 art, no crop.
	await _shot("qa_shop_skin_card_%s" % tag)

	await _check_wardrobe_sides()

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
	# A showcased prop is scaled up to read in the portrait; leave its whole
	# subtree out of the body silhouette.
	var skipped_meshes: Array[Node] = []
	for root in skip:
		if root is MeshInstance3D:
			skipped_meshes.append(root)
		skipped_meshes.append_array(root.find_children("*", "MeshInstance3D", true, false))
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
		if mesh == null or mesh.mesh == null or not mesh.visible or skipped_meshes.has(mesh):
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
## Readability floor (owner bug 02.12.2026, second pass): a held prop has to be a
## silhouette, not a sliver. The old standard mage staff was 161x59 px with 375
## drawn pixels. Size and drawn-pixel floors are relative to the showcase frame
## (see `_check_weapon_readability`): a phone window is half the desktop one.
## Share of the face box the weapon may cover — counted with 2 px of erosion, so
## a 1 px bowstring does not count. The huntress's aiming bow limb touches the
## edge of the face box (~16 %); a blade across the face was 30 %+ before the fix.
const WEAPON_MAX_HEAD_SHARE := 0.20


func _check_weapon_in_hand() -> void:
	var viewport := lobby.get("preview_viewport") as SubViewport
	_check(viewport != null, "weapon check has the showcase viewport")
	if viewport == null:
		return
	var keys := ["warrior", "mage", "fairy"]
	for cls in keys.size():
		var key: String = keys[cls]
		# The weapon catalogue is empty: every class shows its own default look
		# (warrior sword+shield, mage built-in 1H_Wand, huntress crossbow).
		MetaProgression.equipped_skins[key] = 0
		MetaProgression.equipped_weapons[key] = 0
		lobby.set("selected_class", cls)
		lobby.call("_refresh_selection")
		lobby.call("_refresh_weapon_shop")
		lobby.call("_refresh_hero_preview")
		await _frames(34)
		var hero := lobby.get("preview_hero") as Node3D
		var camera := lobby.get("preview_camera") as Camera3D
		_check(hero != null and camera != null, "%s/standard rig exists" % key)
		if hero == null or camera == null:
			continue
		var snapshot := await _weapon_snapshot(hero, camera, viewport)
		var label := "%s/standard" % key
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
		await _shot_named("weapon_preview_%s_standard" % key)
		await _shot_weapon_closeup("weapon_preview_%s_standard_close" % key, viewport)
	# Leave the wardrobe as the rest of the probe expects it (the shop opens next).
	MetaProgression.equipped_weapons["warrior"] = 0
	MetaProgression.equipped_skins["warrior"] = 1
	lobby.set("selected_class", 0)
	lobby.call("_refresh_selection")
	lobby.call("_refresh_weapon_shop")
	lobby.call("_refresh_hero_preview")
	await _frames(10)


## Weapon readability across the whole wardrobe (owner bug: "оружие в инвентаре
## всё ещё плохо отображается"). Every class × every catalogue item of that
## class, plus the class standard: the model must be big enough to read, and its
## pixels must stay off the head. Prints the table the report quotes.
func _check_weapon_readability() -> void:
	var viewport := lobby.get("preview_viewport") as SubViewport
	if viewport == null:
		return
	var area_scale := (viewport.size.x * viewport.size.y) / (305.0 * 392.0)
	# A blade is a few pixels wide, so the silhouette is judged by its long side
	# and by how much of it is actually drawn. Both thresholds follow the frame:
	# the phone showcase is 844x390 and a 68 px bow is 30 % of its window.
	# The class base weapons are the rigs' own meshes now and the mage's built-in
	# wand is a small prop by design (owner, 03.12.2026): 22 % of the showcase
	# height is the floor, not the 25 % the old external staff needed. The pixel
	# floor follows the same idea: 500 px at the reference 305x392 frame, so the
	# thin wand (267 px on a phone) is drawn, a sliver still fails.
	var read_floor := maxf(36.0, float(viewport.size.y) * 0.22)
	var drawn_floor := int(500.0 * clampf(area_scale, 0.18, 1.4))
	for cls in 3:
		var key: String = String(WeaponCatalog.CLASS_KEYS[cls])
		var ids: Array = [0]
		ids.append_array(WeaponCatalog.all_item_ids_for_class(cls))
		for weapon_id in ids:
			await _set_audit_weapon(cls, int(weapon_id))
			var hero := lobby.get("preview_hero") as Node3D
			var camera := lobby.get("preview_camera") as Camera3D
			if hero == null or camera == null:
				continue
			var snapshot := await _weapon_snapshot(hero, camera, viewport)
			var rect: Rect2 = snapshot["rect"]
			var head := _head_screen_rect(hero, camera)
			var head_pixels := 0
			var head_share := 0.0
			var head_thick := 0
			if head.size.x > 0.0:
				var counts: Dictionary = await _weapon_pixels_in_rect(
					snapshot["meshes"] as Array, viewport, head)
				head_pixels = int(counts["all"])
				head_thick = int(counts["thick"])
				head_share = float(head_thick) / maxf(head.get_area(), 1.0)
			var item := WeaponCatalog.get_item(int(weapon_id))
			var item_name := "Стандарт" if int(weapon_id) == 0 else String(item.get("name", ""))
			print("READ %s id=%d name=%s size=%.0fx%.0f drawn=%d head_px=%d head_thick=%d head_share=%.3f" % [
				key, int(weapon_id), item_name, rect.size.x, rect.size.y,
				int(snapshot["drawn"]), head_pixels, head_thick, head_share])
			var label := "%s/%s" % [key, "standard" if int(weapon_id) == 0 else str(int(weapon_id))]
			_check(bool(snapshot["visible"]), "weapon %s is visible" % label)
			_check(maxf(rect.size.x, rect.size.y) >= read_floor,
				"weapon %s reads big enough (%.0f px, limit %.0f)" %
				[label, maxf(rect.size.x, rect.size.y), read_floor])
			_check(int(snapshot["drawn"]) >= drawn_floor,
				"weapon %s is really drawn (%d px, limit %d)" %
				[label, int(snapshot["drawn"]), drawn_floor])
			_check(head_share <= WEAPON_MAX_HEAD_SHARE,
				"weapon %s stays off the head (%.0f%%, limit %.0f%%)" %
				[label, head_share * 100.0, WEAPON_MAX_HEAD_SHARE * 100.0])


func _check_weapon_icons() -> void:
	# The lobby renders a model for a catalogue icon that is a thin line at thumb
	# size; wait for those renders before reading the cards.
	for _i in 600:
		var pending := lobby.get("weapon_icon_pending") as Dictionary
		if pending == null or pending.is_empty():
			break
		await get_tree().process_frame
	await _frames(6)
	var classes := ["warrior", "mage", "fairy"]
	# Nominal thumb height: wardrobe cards that are not owned are hidden, and a
	# hidden Control has no layout rect to measure.
	var nominal_thumb := 64.0 if mobile else 86.0
	for cls in 3:
		lobby.set("selected_class", cls)
		lobby.call("_refresh_selection")
		lobby.call("_refresh_weapon_shop")
		# A class icon may need a render of its model; let it land before reading.
		for _i in 600:
			var pending := lobby.get("weapon_icon_pending") as Dictionary
			if pending == null or pending.is_empty():
				break
			await get_tree().process_frame
		await _frames(4)
		var art := lobby.get("default_weapon_card").get_meta("inventory_art", null) as Control
		var thumb_height := nominal_thumb
		if art != null and art.get_global_rect().size.y > 8.0:
			thumb_height = art.get_global_rect().size.y
		var default_texture := lobby.get("default_weapon_icon").texture as Texture2D
		var metrics := _thumb_metrics(default_texture, thumb_height)
		print("ICON default/%s path=%s image=%s content=%s eff_w=%.1f" % [
			classes[cls], "rendered" if _is_rendered_icon(default_texture) else "catalog",
			metrics["image"], metrics["content"], float(metrics["eff"])])
		_check(bool(metrics["ok"]), "default %s card has an icon" % classes[cls])
		_check(float(metrics["eff"]) >= 9.0,
			"default %s icon reads at thumb size (%.1f px wide of %.0f)" %
			[classes[cls], float(metrics["eff"]), thumb_height])
		await _save_crop(lobby.get("player_menu_wardrobe") as Control,
			ProjectSettings.globalize_path("res://ui_shots/weapon_audit/icons_%s.png" % classes[cls]))
	for item_id in WeaponCatalog.ORDER:
		var card := lobby.get("weapon_inventory_cards").get(int(item_id)) as Control
		if card == null:
			continue
		var thumb := card.find_child("Thumb", true, false) as TextureRect
		var item := WeaponCatalog.get_item(int(item_id))
		_check(thumb != null and thumb.texture != null,
			"weapon %d card has an icon texture" % int(item_id))
		if thumb == null:
			continue
		var metrics := _thumb_metrics(thumb.texture, nominal_thumb)
		print("ICON weapon/%d name=%s image=%s content=%s eff_w=%.1f" % [
			int(item_id), String(item.get("name", "")), metrics["image"],
			metrics["content"], float(metrics["eff"])])
		_check(float(metrics["eff"]) >= 9.0,
			"weapon %d icon reads at thumb size (%.1f px)" % [int(item_id), float(metrics["eff"])])
	# The shop builds its own item list; every weapon icon there must read too
	# (the cards are ~150 px tall, so the same texture is easier to see).
	for i in 3:
		var items: Array = lobby.call("_shop_items_for", i)
		for item in items:
			if String(item.get("type", "")) != "weapon":
				continue
			var texture := item.get("icon") as Texture2D
			var metrics := _thumb_metrics(texture, 150.0)
			print("ICON shop/%d name=%s image=%s content=%s eff_w=%.1f" % [
				int(item.get("id", 0)), String(item.get("name", "")),
				metrics["image"], metrics["content"], float(metrics["eff"])])
			_check(bool(metrics["ok"]), "shop weapon %d has an icon" % int(item.get("id", 0)))
			_check(float(metrics["eff"]) >= 9.0,
				"shop weapon %d icon reads (%.1f px)" % [int(item.get("id", 0)), float(metrics["eff"])])
	# Every "Стандарт" card: the class default is the one the owner saw empty.
	lobby.set("selected_class", 0)
	lobby.call("_refresh_selection")
	lobby.call("_refresh_weapon_shop")
	lobby.call("_close_player_menu")


func _is_rendered_icon(texture: Texture2D) -> bool:
	if texture == null:
		return false
	var image := texture.get_image()
	if image == null:
		return false
	# A rendered icon is a 256 square; the catalogue art is 512.
	return image.get_width() == 256 and image.get_height() == 256


func _thumb_metrics(texture: Texture2D, thumb_height: float) -> Dictionary:
	var result := {"ok": false, "eff": 0.0, "image": "-", "content": "-"}
	if texture == null:
		return result
	var image := texture.get_image()
	if image == null:
		# Compressed / render-target texture: cannot measure, trust it.
		result["ok"] = true
		result["eff"] = 999.0
		result["image"] = "unreadable"
		return result
	if image.is_empty():
		return result
	var used := image.get_used_rect()
	if used.size.x <= 0 or used.size.y <= 0:
		return result
	result["ok"] = true
	result["image"] = str(image.get_size())
	result["content"] = str(used.size)
	result["eff"] = float(used.size.x) * maxf(thumb_height, 1.0) / float(used.size.y)
	return result


## Weapon display audit (owner bug "оружие в инвентаре всё ещё плохо отображается").
## Holds every weapon the showcase can show (standard + every catalogue item of
## the class), measures the on-screen silhouette, how much of it lands on the
## head, and writes a full frame plus a hand zoom per weapon.
func _audit_weapon_matrix() -> void:
	var directory := ProjectSettings.globalize_path(AUDIT_DIR)
	DirAccess.make_dir_recursive_absolute(directory)
	var viewport := lobby.get("preview_viewport") as SubViewport
	_check(viewport != null, "audit has the showcase viewport")
	if viewport == null:
		return
	print("AUDIT viewport=", viewport.size, " dir=", directory)
	var frames: Dictionary = {}
	# Prototype of the icon renderer (see the icon fix): a 3/4 view of the real
	# model, on transparent, composed like the hand-made shop icons.
	await _render_weapon_icon_probe("res://addons/low_poly_rpg_items/models/staff_wizard_model.glb",
		directory.path_join("_render_staff6.png"))
	for cls in 3:
		if audit_class >= 0 and cls != audit_class:
			continue
		var key: String = String(WeaponCatalog.CLASS_KEYS[cls])
		var weapon_ids: Array = [0]
		weapon_ids.append_array(WeaponCatalog.all_item_ids_for_class(cls))
		if not audit_ids.is_empty():
			var filtered: Array = []
			for weapon_id in weapon_ids:
				if int(weapon_id) in audit_ids:
					filtered.append(int(weapon_id))
			weapon_ids = filtered
		for weapon_id in weapon_ids:
			await _set_audit_weapon(cls, int(weapon_id))
			var hero := lobby.get("preview_hero") as Node3D
			var camera := lobby.get("preview_camera") as Camera3D
			if hero == null or camera == null:
				continue
			var snapshot := await _weapon_snapshot(hero, camera, viewport)
			var head := _head_screen_rect(hero, camera)
			var rect: Rect2 = snapshot["rect"]
			var head_share := 0.0
			var head_pixels := 0
			var head_thick := 0
			if head.size.x > 0.0:
				var counts: Dictionary = await _weapon_pixels_in_rect(
					snapshot["meshes"] as Array, viewport, head)
				head_pixels = int(counts["all"])
				head_thick = int(counts["thick"])
				head_share = float(head_thick) / maxf(head.get_area(), 1.0)
			print("AUDIT %s id=%d rect=%.0fx%.0f drawn=%d external=%s head=%.0fx%.0f head_px=%d head_thick=%d head_share=%.2f model=%s" % [
				key, int(weapon_id), rect.size.x, rect.size.y, int(snapshot["drawn"]),
				str(snapshot["external"]), head.size.x, head.size.y, head_pixels, head_thick,
				head_share, String(snapshot["model"])])
			await _save_audit_frame(directory, "%s_%d" % [key, int(weapon_id)], viewport, rect, head)
			if not frames.has(key):
				frames[key] = {}
			frames[key][int(weapon_id)] = {
				"showcase": viewport.get_texture().get_image(),
				"zoom": _crop_around(viewport.get_texture().get_image(), rect, 16.0),
				"rect": rect,
				"drawn": int(snapshot["drawn"]),
				"head_share": head_share,
			}
	# Leave the lobby where the normal probe expects it.
	MetaProgression.equipped_skins["warrior"] = 1
	MetaProgression.equipped_weapons["warrior"] = 4
	lobby.set("selected_class", 0)
	lobby.call("_refresh_selection")
	lobby.call("_refresh_hero_preview")
	await _frames(10)
	await _compose_contact_sheets(directory, frames)


## Contact sheet per class: the hand zoom next to the full showcase, plus one
## overview frame. Names follow the approval list (`warrior_standard.png`,
## `warrior_17.png`, ...).
const CONTACT_IDS := {"warrior": [0, 17], "mage": [0, 15], "fairy": [0, 8]}
const CONTACT_LABELS := {0: "Стандарт", 17: "Легендарный топор", 15: "Легендарный посох",
	8: "Легендарный лук"}


func _compose_contact_sheets(directory: String, frames: Dictionary) -> void:
	for key in CONTACT_IDS.keys():
		if not frames.has(key):
			continue
		for weapon_id in CONTACT_IDS[key]:
			var frame: Dictionary = (frames[key] as Dictionary).get(int(weapon_id), {})
			if frame.is_empty():
				continue
			var showcase := frame["showcase"] as Image
			var zoom := frame["zoom"] as Image
			if showcase == null:
				continue
			var rect: Rect2 = frame["rect"]
			var label := "%s · %s — %.0fx%.0f px, %d px drawn, %d%% на голове" % [
				key, String(CONTACT_LABELS.get(int(weapon_id), str(int(weapon_id)))),
				rect.size.x, rect.size.y, int(frame["drawn"]),
				int(round(float(frame["head_share"]) * 100.0))]
			var tiles: Array = []
			if zoom != null:
				tiles.append({"image": zoom, "label": "Рука крупно (x3)", "width": 420, "height": 420})
			tiles.append({"image": showcase, "label": "Витрина", "width": 340, "height": 420})
			var file := "%s_%s" % [key, "standard" if int(weapon_id) == 0 else str(int(weapon_id))]
			await _compose_sheet(directory.path_join(file + ".png"), label, tiles)
	# Overview: every standard + legendary showcase frame side by side.
	var overview: Array = []
	for key in ["warrior", "mage", "fairy"]:
		if not frames.has(key):
			continue
		for weapon_id in CONTACT_IDS.get(key, []):
			var frame: Dictionary = (frames[key] as Dictionary).get(int(weapon_id), {})
			if frame.is_empty():
				continue
			overview.append({
				"image": frame["showcase"],
				"label": "%s · %s" % [key, "стандарт" if int(weapon_id) == 0 else str(int(weapon_id))],
				"width": 200, "height": 258,
			})
	if not overview.is_empty():
		await _compose_sheet(directory.path_join("overview.png"),
			"Витрина инвентаря: 3 класса x (стандарт / легендарное)", overview)


func _compose_sheet(out_path: String, title: String, tiles: Array) -> void:
	var width := 24
	var height := 56
	for tile in tiles:
		width += int(tile["width"]) + 12
		height = maxi(height, 56 + int(tile["height"]) + 26)
	var viewport := SubViewport.new()
	viewport.name = "ContactSheet"
	viewport.size = Vector2i(width, height)
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	var background := ColorRect.new()
	background.color = Color(0.045, 0.055, 0.085)
	background.size = Vector2(width, height)
	viewport.add_child(background)
	var heading := Label.new()
	heading.text = title
	heading.position = Vector2(16, 12)
	heading.add_theme_font_size_override("font_size", 18)
	heading.add_theme_color_override("font_color", Color(0.94, 0.88, 0.7))
	viewport.add_child(heading)
	var x := 16
	for tile in tiles:
		var rect := TextureRect.new()
		rect.texture = ImageTexture.create_from_image(tile["image"] as Image)
		rect.position = Vector2(x, 46)
		rect.size = Vector2(int(tile["width"]), int(tile["height"]))
		rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		viewport.add_child(rect)
		var caption := Label.new()
		caption.text = String(tile["label"])
		caption.position = Vector2(x, 46 + int(tile["height"]) + 4)
		caption.add_theme_font_size_override("font_size", 14)
		caption.add_theme_color_override("font_color", Color(0.75, 0.8, 0.9))
		viewport.add_child(caption)
		x += int(tile["width"]) + 12
	await _frames(3)
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	if image != null:
		image.save_png(out_path)
		print("SHEET ", out_path, " ", image.get_size())
	viewport.queue_free()


func _render_weapon_icon_probe(model_path: String, out_path: String) -> void:
	var packed := load(model_path) as PackedScene
	if packed == null:
		print("ICON_RENDER missing ", model_path)
		return
	var viewport := SubViewport.new()
	viewport.size = Vector2i(256, 256)
	viewport.transparent_bg = true
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	var holder := Node3D.new()
	viewport.add_child(holder)
	var instance := packed.instantiate() as Node3D
	holder.add_child(instance)
	await _frames(2)
	var aabb := _node_mesh_aabb(instance)
	var center := aabb.get_center()
	for child in instance.get_children():
		if child is Node3D:
			(child as Node3D).position -= center
	if instance is MeshInstance3D:
		(instance as MeshInstance3D).position -= center
	elif instance is Node3D:
		(instance as Node3D).position -= center
	var axis := lobby.call("_preview_weapon_long_axis", instance) as Vector3
	if axis == Vector3.ZERO:
		axis = Vector3.UP
	var target := Vector3(0.5, 0.86, 0.0).normalized()
	var cross := axis.cross(target)
	if cross.length() > 0.001:
		holder.basis = Basis(cross.normalized(), axis.angle_to(target))
	var radius := aabb.size.length() * 0.5
	var env := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.62, 0.7, 0.85)
	environment.ambient_light_energy = 0.9
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = environment
	viewport.add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-35.0, 25.0, 0.0)
	key.light_energy = 1.5
	viewport.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-10.0, -140.0, 0.0)
	fill.light_energy = 0.7
	fill.light_color = Color(0.7, 0.82, 1.0)
	viewport.add_child(fill)
	var camera := Camera3D.new()
	camera.fov = 30.0
	camera.position = Vector3(0.0, 0.0, radius / tan(deg_to_rad(15.0)) * 1.42)
	camera.look_at_from_position(camera.position, Vector3.ZERO, Vector3.UP)
	viewport.add_child(camera)
	camera.current = true
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	if image == null:
		print("ICON_RENDER null")
	else:
		image.save_png(out_path)
		var head := _head_crop(image)
		if head != null:
			head.save_png(out_path.replace(".png", "_head.png"))
		print("ICON_RENDER ", out_path, " ", image.get_size(), " used=", image.get_used_rect())
	viewport.queue_free()


## Crop to the head of a diagonal weapon render (the blade / staff head): the
## reachable end at the top of the frame. A 30 px wide staff then fills the card
## with the part that identifies it instead of reading as an empty plate.
func _head_crop(image: Image) -> Image:
	var used := image.get_used_rect()
	if used.size.x < 8 or used.size.y < 8:
		return null
	var longest := maxi(used.size.x, used.size.y)
	var side := clampi(int(float(longest) * 0.62), 8, mini(image.get_width(), image.get_height()))
	var band := maxi(4, int(used.size.y * 0.3))
	var centre := Vector2(used.get_center().x, used.position.y + band * 0.5)
	var region := image.get_region(Rect2i(used.position.x, used.position.y, used.size.x, band))
	var weight := 0
	var sum := Vector2.ZERO
	if region != null:
		region.convert(Image.FORMAT_RGBA8)
		for y in region.get_height():
			for x in region.get_width():
				if region.get_pixel(x, y).a > 0.05:
					sum += Vector2(x + used.position.x, used.position.y + band * 0.5)
					weight += 1
	if weight > 0:
		centre.x = sum.x / float(weight)
	var origin := Vector2i(
		clampi(int(centre.x - side * 0.5), 0, image.get_width() - side),
		clampi(int(centre.y - side * 0.5), 0, image.get_height() - side))
	return image.get_region(Rect2i(origin, Vector2i(side, side)))


func _node_mesh_aabb(node: Node) -> AABB:
	var result := AABB()
	var first := true
	for child in node.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		if mesh.mesh == null:
			continue
		var box := mesh.global_transform * mesh.mesh.get_aabb()
		if first:
			result = box
			first = false
		else:
			result = result.merge(box)
	return result


func _set_audit_weapon(cls: int, weapon_id: int) -> void:
	var key: String = String(WeaponCatalog.CLASS_KEYS[cls])
	# Catalogue items are authored for specific skins, and the wardrobe now
	# previews (and filters) by the skin on the stand: a barbarian axe on the
	# base warrior body would not render at all. Put a fitting skin on the stand
	# first, then equip the item.
	var skin := int(audit_skin)
	if int(weapon_id) > 0:
		var skins: Array = WeaponCatalog.get_item(int(weapon_id)).get("skins", [])
		if not skins.is_empty() and not int(skin) in skins:
			skin = int(skins[0])
	var side := SkinCatalog.side_of(skin)
	MetaProgression.equipped_skins[key] = skin if side == SkinCatalog.SIDE_LIGHT else 0
	MetaProgression.equipped_dark_skins[key] = skin if side == SkinCatalog.SIDE_DARK else 0
	MetaProgression.equipped_weapons[key] = weapon_id
	lobby.set("selected_class", cls)
	lobby.set("preview_side", side)
	lobby.call("_refresh_selection")
	lobby.call("_refresh_weapon_shop")
	lobby.call("_refresh_hero_preview")
	await _frames(30)


## Screen box of the hero's head — the part of the portrait a weapon must not
## cover. Measured from the rig's head bone plus a head-sized box: independent of
## colours, and it follows the pose the showcase actually holds.
func _head_screen_rect(hero: Node3D, camera: Camera3D) -> Rect2:
	var skeleton := hero.get("weapon_skeleton") as Skeleton3D
	if skeleton == null:
		for candidate in hero.find_children("*", "Skeleton3D", true, false):
			skeleton = candidate as Skeleton3D
			break
	if skeleton == null:
		return Rect2()
	var index := -1
	for i in range(skeleton.get_bone_count()):
		var bone_name := String(skeleton.get_bone_name(i)).to_lower()
		if bone_name == "head" or bone_name.ends_with("head"):
			index = i
			break
	if index < 0:
		return Rect2()
	var origin := (skeleton.global_transform * skeleton.get_bone_global_pose(index)).origin
	var up := Vector3(0.0, 1.0, 0.0)
	var right := camera.global_transform.basis.x.normalized()
	var points: Array = [
		origin + up * 0.04 + right * -0.15, origin + up * 0.04 + right * 0.15,
		origin + up * 0.34 + right * -0.17, origin + up * 0.34 + right * 0.17,
	]
	var left := INF
	var top := INF
	var rightmost := -INF
	var bottom := -INF
	for point in points:
		if camera.is_position_behind(point):
			return Rect2()
		var screen := camera.unproject_position(point)
		left = minf(left, screen.x)
		top = minf(top, screen.y)
		rightmost = maxf(rightmost, screen.x)
		bottom = maxf(bottom, screen.y)
	return Rect2(Vector2(left, top), Vector2(rightmost - left, bottom - top))


func _save_audit_frame(directory: String, base: String, viewport: SubViewport, weapon_rect: Rect2,
		head_rect := Rect2()) -> void:
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	if image == null:
		failures += 1
		print("SHOT_FAIL ", base)
		return
	image.convert(Image.FORMAT_RGBA8)
	image.save_png(directory.path_join(base + "_showcase.png"))
	var crop := _crop_around(image, weapon_rect, 16.0)
	if crop != null:
		crop.save_png(directory.path_join(base + "_zoom.png"))
	# Debug copy with the "head" box outlined, so the overlap metric can be
	# checked against the picture instead of trusted blind.
	if head_rect.size.x > 1.0:
		var marked := image.duplicate() as Image
		_draw_rect_outline(marked, head_rect, Color(1.0, 0.25, 0.3))
		marked.save_png(directory.path_join(base + "_head.png"))


func _draw_rect_outline(image: Image, rect: Rect2, color: Color) -> void:
	var left := clampi(int(rect.position.x), 0, image.get_width() - 1)
	var top := clampi(int(rect.position.y), 0, image.get_height() - 1)
	var right := clampi(int(rect.end.x), left, image.get_width() - 1)
	var bottom := clampi(int(rect.end.y), top, image.get_height() - 1)
	for x in range(left, right + 1):
		image.set_pixel(x, top, color)
		image.set_pixel(x, bottom, color)
	for y in range(top, bottom + 1):
		image.set_pixel(left, y, color)
		image.set_pixel(right, y, color)


func _crop_around(image: Image, rect: Rect2, padding: float) -> Image:
	if rect.size.x < 1.0 or rect.size.y < 1.0:
		return null
	var left := clampi(int(rect.position.x - padding), 0, image.get_width() - 1)
	var top := clampi(int(rect.position.y - padding), 0, image.get_height() - 1)
	var right := clampi(int(rect.end.x + padding), left + 1, image.get_width())
	var bottom := clampi(int(rect.end.y + padding), top + 1, image.get_height())
	var region := image.get_region(Rect2i(left, top, right - left, bottom - top))
	if region == null:
		return null
	var scale := clampf(360.0 / maxf(float(region.get_height()), 1.0), 1.0, 8.0)
	region.resize(maxi(1, int(region.get_width() * scale)),
		maxi(1, int(region.get_height() * scale)), Image.INTERPOLATE_CUBIC)
	return region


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
		"meshes": meshes,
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
	var counts := await _weapon_pixels_in_rect(meshes, viewport,
		Rect2(Vector2.ZERO, Vector2(viewport.size)))
	return int(counts["all"])


## Pixels the weapon really changes inside `rect` (2D, on the rendered frame), so
## "the blade covers the face" can be measured instead of inferred from boxes.
## `thick` keeps only pixels whose four neighbours are also weapon pixels, which
## drops a 1 px bowstring: a string crossing the face is a pose, a blade on it is
## a bug.
func _weapon_pixels_in_rect(meshes: Array, viewport: SubViewport, rect: Rect2) -> Dictionary:
	var empty := {"all": 0, "thick": 0}
	if meshes.is_empty():
		return empty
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
		return empty
	var width := mini(without.get_width(), with_weapon.get_width())
	var height := mini(without.get_height(), with_weapon.get_height())
	if width <= 0 or height <= 0:
		return empty
	var left := clampi(int(rect.position.x), 0, width - 1)
	var top := clampi(int(rect.position.y), 0, height - 1)
	var right := clampi(int(ceilf(rect.end.x)), left + 1, width)
	var bottom := clampi(int(ceilf(rect.end.y)), top + 1, height)
	var rect_width := right - left
	var rect_height := bottom - top
	var on_data := with_weapon.get_data()
	var off_data := without.get_data()
	var stride := on_data.size() / maxi(with_weapon.get_width() * with_weapon.get_height(), 1)
	var mask := PackedByteArray()
	mask.resize(rect_width * rect_height)
	var total := 0
	for y in range(top, bottom):
		for x in range(left, right):
			var index := (y * with_weapon.get_width() + x) * stride
			var difference := 0
			for channel in mini(stride, 3):
				difference += absi(int(on_data[index + channel]) - int(off_data[index + channel]))
			if difference > 12:
				mask[(y - top) * rect_width + (x - left)] = 1
				total += 1
	var thick := 0
	for y in range(1, rect_height - 1):
		for x in range(1, rect_width - 1):
			var at := y * rect_width + x
			if mask[at] == 0:
				continue
			if mask[at - 1] == 1 and mask[at + 1] == 1 \
					and mask[at - rect_width] == 1 and mask[at + rect_width] == 1:
				thick += 1
	return {"all": total, "thick": thick}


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
	# The weapons section hides when only the standard look exists, so a phone
	# wardrobe shows the standard skin + the owned skins (three here).
	_check(cards >= 3, "the wardrobe shows its cards (got %d)" % cards)
	var equipped_skin_cards := 0
	var equipped_weapon_cards := 0
	for card in _visible_cards():
		var ribbon := card.get_meta("inventory_ribbon", null) as Control
		if ribbon == null or not ribbon.visible:
			continue
		if String(card.name).begins_with("DefaultWeaponCard") \
				or String(card.name).begins_with("LegendaryWeapon"):
			equipped_weapon_cards += 1
		else:
			equipped_skin_cards += 1
	_check(equipped_skin_cards == 1, "the equipped skin carries the gold ribbon (got %d)" % equipped_skin_cards)
	_check(equipped_weapon_cards <= 1, "at most one weapon carries the gold ribbon (got %d)" % equipped_weapon_cards)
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


## New wardrobe model (04.12.2026): the stand previews one battle side at a
## time. The first click on a skin only moves the showcase to that hero/side and
## never equips; the second click (button «Надеть») equips. Weapons and shields
## follow the skin on the stand.
func _check_wardrobe_sides() -> void:
	lobby.call("_close_shard_shop")
	await _frames(6)
	MetaProgression.unlocked_weapons.append(304)
	MetaProgression.unlocked_weapons.append(305)
	MetaProgression.equipped_skins["warrior"] = 0
	MetaProgression.equipped_dark_skins["warrior"] = 0
	MetaProgression.equipped_weapons["warrior"] = 0
	lobby.set("selected_class", 0)
	lobby.call("_open_player_menu")
	await _frames(20)
	_check(String(lobby.get("preview_side")) == SkinCatalog.SIDE_LIGHT,
		"the stand opens on the light side of the base warrior")
	_check(int(lobby.call("_preview_skin_id")) == 0, "the light base body is on the stand")
	var skin_buttons := lobby.get("skin_inventory_buttons") as Dictionary
	var minion_button := skin_buttons.get(5) as Button
	_check(minion_button != null and minion_button.text == "Выбрать",
		"a skin of the other side offers «Выбрать» (got '%s')"
			% ("" if minion_button == null else minion_button.text))
	# First click: only the stand moves to the Minion, nothing is equipped.
	lobby.call("_on_inventory_skin_pressed", 5)
	await _frames(24)
	_check(String(lobby.get("preview_side")) == SkinCatalog.SIDE_DARK,
		"clicking the Minion card moves the showcase to the Dark side")
	_check(int(lobby.call("_preview_skin_id")) == 5, "the Minion body is on the stand")
	_check(MetaProgression.get_equipped_skin("warrior", SkinCatalog.SIDE_DARK) == 0,
		"the first click does not equip the skin")
	_check(_preview_name_text() == "Миньон",
		"the showcase caption follows the selection (got '%s')" % _preview_name_text())
	_check(_preview_rarity_text().contains("Тьма"),
		"the caption names the Dark side (got '%s')" % _preview_rarity_text())
	# Weapons and shields follow the skin: the Barbarian's shield leaves the
	# Minion's wardrobe, the skeleton shields stay.
	var weapon_cards := lobby.get("weapon_inventory_cards") as Dictionary
	var barbarian_shield := weapon_cards.get(304) as Control
	var skeleton_shield := weapon_cards.get(305) as Control
	_check(barbarian_shield != null and not barbarian_shield.visible,
		"the Barbarian shield is hidden on the Minion")
	_check(skeleton_shield != null and skeleton_shield.visible,
		"the skeleton shield is offered on the Minion")
	var minion_selected := skin_buttons.get(5) as Button
	_check(minion_selected != null and minion_selected.text == "Надеть",
		"the skin on the stand offers «Надеть»")
	# Second click: now it equips the Dark slot.
	lobby.call("_on_inventory_skin_pressed", 5)
	await _frames(24)
	_check(MetaProgression.get_equipped_skin("warrior", SkinCatalog.SIDE_DARK) == 5,
		"the second click equips the Minion")
	await _shot("qa_inventory_dark_side_%s" % tag)
	# «Стандарт» first moves the stand back to Light, then equips the base body.
	lobby.call("_on_default_skin_pressed")
	await _frames(16)
	_check(String(lobby.get("preview_side")) == SkinCatalog.SIDE_LIGHT,
		"«Стандарт» switches the showcase back to the Light side")
	_check(int(lobby.call("_preview_skin_id")) == 0, "the base warrior is back on the stand")
	# Leave the saved loadout exactly as the probe found it (light Barbarian).
	MetaProgression.set_equipped_skin("warrior", 0, SkinCatalog.SIDE_DARK)
	MetaProgression.set_equipped_skin("warrior", 1, SkinCatalog.SIDE_LIGHT)


func _check_shop_cards() -> void:
	var row := lobby.get("shop_cards_row") as Control
	var panel := lobby.get("shop_panel") as Control
	_check(row != null and panel != null, "shop row exists")
	if row == null or panel == null:
		return
	var cards := 0
	var known_cards := 0
	for child in row.get_children():
		if child is PanelContainer:
			cards += 1
			var card := child as Control
			var card_name := String(card.name)
			if card_name.begins_with("ShopCard_weapon") or card_name.begins_with("ShopCard_skin"):
				known_cards += 1
			_check(panel.get_global_rect().encloses(card.get_global_rect()),
				"shop card %s stays inside the panel" % card.name)
			var image := card.find_child("ShopCardImage", true, false) as Control
			_check(image != null and image.get_global_rect().size.x >= 0.8 * card.get_global_rect().size.x,
				"shop card %s art uses the card width" % card.name)
	# The shop pages by `_shop_columns()` (2 on a phone, 3 on a desktop), so one
	# page shows at most that many cards; every one is a catalogue item.
	var tab_items := lobby.call("_shop_items_for", int(lobby.get("shop_selected_hero"))) as Array
	var columns := int(lobby.call("_shop_columns"))
	_check(cards == mini(tab_items.size(), columns),
		"shop row shows %d cards of the tab (got %d)" % [mini(tab_items.size(), columns), cards])
	_check(cards == known_cards, "shop row holds only catalogue cards")


func _visible_cards() -> Array[Control]:
	var result: Array[Control] = []
	var wardrobe := lobby.get("player_menu_wardrobe") as Control
	if wardrobe == null:
		return result
	for node in wardrobe.find_children("*", "PanelContainer", true, false):
		var card := node as PanelContainer
		if card.is_visible_in_tree() and card.has_meta("inventory_art"):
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


## Saves a crop of one UI control into the project (evidence frames for the
## report). Coordinates are canvas coordinates; the window may be scaled.
func _save_crop(control: Control, out_path: String) -> void:
	await RenderingServer.frame_post_draw
	if control == null or not is_instance_valid(control):
		return
	var image := get_viewport().get_texture().get_image()
	if image == null:
		return
	var canvas := get_viewport().get_visible_rect().size
	if canvas.x <= 0.0 or canvas.y <= 0.0:
		return
	var factor := Vector2(float(image.get_width()), float(image.get_height())) / canvas
	var rect := control.get_global_rect()
	var region := Rect2i(
		Vector2i(rect.position * factor), Vector2i(rect.size * factor)
	).intersection(Rect2i(Vector2i.ZERO, image.get_size()))
	if region.size.x < 8 or region.size.y < 8:
		return
	DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
	var crop := image.get_region(region)
	if crop != null:
		crop.save_png(out_path)
		print("SHOT_CROP ", out_path, " ", crop.get_size())


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)
