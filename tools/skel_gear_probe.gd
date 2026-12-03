extends Node3D

## Skeleton gear probe (fix/skel-gear).
##
## Shows the inventory showcase for every Dark class default (minion / skeleton
## mage / skeleton rogue) and the bought Skeleton-Warrior, then reports which
## gear meshes are visible, where their world AABB sits relative to the hand
## bones, and saves one screenshot per class. It also builds the real battle
## HeroUnit (team 1) to prove the same selection works in combat.
##
##   godot_console --path . tools/SkelGearProbe.tscn -- --layout=1440x734

const OUT_DIR := "res://docs/qa-skelgear"
const WeaponCatalog = preload("res://scripts/weapon_catalog.gd")
const SkinCatalog = preload("res://scripts/skin_catalog.gd")


## Minimal game stand-in: a real bot has game != null, so its own gear is the
## class default (the shop item is the player's trophy).
class StubGame extends Node:
	var player: Node = null
	var camera: Node = null
	var hud: Node = null
	var heroes: Array = []
	var remote_players: Dictionary = {}
	var tutorial_mode := false
	var network_play := false
	var shell_audit := false
	var state := ""
const CLASS_KEYS := ["warrior", "mage", "fairy"]
const CASES := [
	{"class": 0, "skin": 5, "tag": "minion"},
	{"class": 1, "skin": 7, "tag": "mage"},
	{"class": 2, "skin": 6, "tag": "rogue"},
	{"class": 0, "skin": 4, "tag": "warrior"},
]

var failures := 0
var lobby: Control
var shot_index := 0


func _ready() -> void:
	var target := Vector2i(1440, 734)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--layout="):
			var parts := arg.trim_prefix("--layout=").split("x")
			if parts.size() == 2:
				target = Vector2i(int(parts[0]), int(parts[1]))
	get_tree().root.content_scale_size = target
	DisplayServer.window_set_size(target)
	for i in 3:
		await get_tree().process_frame

	NetworkClient.api_base_url = "http://127.0.0.1:9"
	MetaProgression.player_id = 424242
	MetaProgression.player_nickname = "Александр77"
	MetaProgression.nickname_custom = true
	MetaProgression.profile_loaded = true
	MetaProgression.sky_shards = 100000
	MetaProgression.matches_played = 128
	MetaProgression.char_levels = {"warrior": 7, "mage": 5, "fairy": 4}
	MetaProgression.unlocked_weapons.assign([101, 102, 103, 104])
	MetaProgression.equipped_weapons = {"warrior": 0, "mage": 0, "fairy": 0}
	MetaProgression.equipped_skins = {"warrior": 0, "mage": 0, "fairy": 0}

	lobby = (load("res://scenes/Lobby.tscn") as PackedScene).instantiate() as Control
	add_child(lobby)
	for i in 20:
		await get_tree().process_frame
	lobby.call("_open_player_menu")
	for i in 20:
		await get_tree().process_frame

	for entry in CASES:
		var cls := int(entry["class"])
		var skin := int(entry["skin"])
		MetaProgression.equipped_skins[CLASS_KEYS[cls]] = skin
		lobby.set("selected_class", cls)
		lobby.call("_refresh_selection")
		lobby.call("_refresh_hero_preview")
		for i in 26:
			await get_tree().process_frame
		_report_preview(cls, skin, String(entry["tag"]))
		await _shot("%s_inventory" % String(entry["tag"]))
		await _report_battle(cls, skin, String(entry["tag"]))

	await _report_shop()
	await _report_bought_gear()
	await _report_remote_defaults()
	await _report_equip_buttons()
	await _report_rig_only_fallback()
	print("SKEL_GEAR_FAILURES=%d" % failures)
	print("SKEL_GEAR_DONE")
	get_tree().quit(1 if failures > 0 else 0)


## Shop: four skins + the approved pack weapons and shields, every card labelled.
func _report_shop() -> void:
	lobby.call("_close_player_menu")
	lobby.call("_open_shard_shop")
	for i in 18:
		await get_tree().process_frame
	print("SHOP_ITEMS_TOTAL=%d" % WeaponCatalog.ORDER.size())
	for hero_index in 3:
		lobby.call("_select_shop_hero", hero_index)
		for i in 10:
			await get_tree().process_frame
		var items: Array = lobby.call("_shop_items_for", hero_index)
		var skins := 0
		var weapons := 0
		var shields := 0
		for item in items:
			var entry: Dictionary = item
			if String(entry.get("type", "")) == "skin":
				skins += 1
				print("SHOP skin id=%d name=%s price=%d" % [
					int(entry.get("id", 0)), String(entry.get("name", "")), int(entry.get("price", 0))])
			else:
				var kind := String(entry.get("kind", "weapon"))
				if kind == "shield":
					shields += 1
				else:
					weapons += 1
				print("SHOP %s id=%d name=%s label=%s price=%d" % [
					kind, int(entry.get("id", 0)), String(entry.get("name", "")),
					String(entry.get("kind_label", "")), int(entry.get("price", 0))])
				if String(entry.get("kind_label", "")).is_empty():
					failures += 1
				if int(entry.get("price", 0)) <= 0:
					failures += 1
		var tab := lobby.get("SHOP_HERO_TABS")[hero_index] as Dictionary
		var tab_class := int(tab.get("class", -1))
		print("SHOP_TAB index=%d class=%d skins=%d weapons=%d shields=%d" % [
			hero_index, tab_class, skins, weapons, shields])
		if skins < 1 and tab_class != 1:
			failures += 1
		if tab_class == 0 and (weapons != 4 or shields != 9):
			failures += 1
		if tab_class == 1 and (weapons != 2 or shields != 0):
			failures += 1
		if tab_class == 2 and (weapons != 3 or shields != 0):
			failures += 1
		await _shot("shop_tab_%d" % hero_index)
	# 105/106/107 must be refused before any request leaves the client.
	for free_id in [105, 106, 107]:
		if MetaProgression.buy_weapon(int(free_id), 5000):
			failures += 1
			print("SHOP FREE SKIN ACCEPTED id=%d" % int(free_id))
	lobby.call("_close_shard_shop")
	for i in 6:
		await get_tree().process_frame


## Buy/equip the representative pack items and show them on the preview + battle.
func _report_bought_gear() -> void:
	lobby.call("_open_player_menu")
	for i in 16:
		await get_tree().process_frame
	var cases := [
		{"class": 0, "skin": 4, "weapon": 205, "shield": 305, "tag": "warrior_skel_blade"},
		{"class": 0, "skin": 1, "weapon": 201, "shield": 304, "tag": "barbarian_axe"},
		{"class": 0, "skin": 0, "weapon": 200, "shield": 301, "tag": "knight_2h"},
		{"class": 2, "skin": 3, "weapon": 203, "shield": 0, "tag": "ranger_bow"},
		{"class": 2, "skin": 6, "weapon": 208, "shield": 0, "tag": "rogue_crossbow"},
		{"class": 1, "skin": 7, "weapon": 207, "shield": 0, "tag": "mage_staff"},
	]
	for case in cases:
		var entry: Dictionary = case
		var cls := int(entry["class"])
		var skin := int(entry["skin"])
		var key: String = CLASS_KEYS[cls]
		MetaProgression.equipped_skins[key] = skin
		for id in [int(entry["weapon"]), int(entry["shield"])]:
			if int(id) > 0 and not (int(id) in MetaProgression.unlocked_weapons):
				MetaProgression.unlocked_weapons.append(int(id))
		MetaProgression.set_equipped_weapon(key, int(entry["weapon"]))
		MetaProgression.set_equipped_shield(key, int(entry["shield"]))
		lobby.set("selected_class", cls)
		lobby.call("_refresh_selection")
		lobby.call("_refresh_hero_preview")
		for i in 26:
			await get_tree().process_frame
		var hero := lobby.get("preview_hero") as Node3D
		var external := hero.get("external_gear") as Array
		var names: Array = []
		for gear in external:
			var gear_entry: Dictionary = gear
			var node := gear_entry.get("instance") as Node3D
			names.append("%s@%s" % [String(node.name), str(gear_entry.get("bone_index", -1))])
		print("BOUGHT tag=%s class=%d skin=%d weapon=%d shield=%d external=%s" % [
			String(entry["tag"]), cls, skin, int(entry["weapon"]), int(entry["shield"]), str(names)])
		var weapon_item := WeaponCatalog.get_item(int(entry["weapon"]))
		var two_handed := bool(weapon_item.get("two_handed", false))
		var expected_external := 1
		if int(entry["shield"]) > 0 and not two_handed:
			expected_external = 2
		if external.size() != expected_external:
			failures += 1
		await _shot("%s_preview" % String(entry["tag"]))


## A rig-only scene (the deployed build shipped these) must still get gear from
## the catalogue fallback instead of empty hands.
func _report_rig_only_fallback() -> void:
	var cases := [
		{"class": 0, "skin": 5, "rig": "res://art/generated/skeleton_minion/rig.glb"},
		{"class": 1, "skin": 7, "rig": "res://art/generated/skeleton_mage/rig.glb"},
		{"class": 2, "skin": 6, "rig": "res://art/generated/skeleton_rogue/rig.glb"},
	]
	var script = load("res://tools/dark_skin_hero_unit.gd")
	for case in cases:
		var entry: Dictionary = case
		var cls := int(entry["class"])
		var key: String = CLASS_KEYS[cls]
		MetaProgression.equipped_skins[key] = int(entry["skin"])
		MetaProgression.equipped_weapons[key] = 0
		MetaProgression.equipped_shields[key] = 0
		var hero: Node3D = script.new()
		hero.forced_model_path = String(entry["rig"])
		add_child(hero)
		hero.setup(null, cls, 1, true)
		hero.set_physics_process(false)
		for i in 6:
			await get_tree().process_frame
		var external := hero.get("external_gear") as Array
		var names: Array = []
		for gear in external:
			var gear_entry: Dictionary = gear
			names.append(String((gear_entry.get("instance") as Node).name))
		print("RIG_FALLBACK class=%d skin=%d gear_nodes=%d external=%s" % [
			cls, int(hero.get("_built_skin_id")), (hero.get("gear_nodes") as Dictionary).size(), str(names)])
		if external.is_empty():
			failures += 1
		await _shot("rig_only_fallback_%d" % cls)
		hero.queue_free()
		await get_tree().process_frame


## The wardrobe buttons must reach MetaProgression's weapon and shield slots.
func _report_equip_buttons() -> void:
	MetaProgression.unlocked_weapons.append(206)
	MetaProgression.unlocked_weapons.append(306)
	lobby.set("selected_class", 0)
	lobby.call("_refresh_selection")
	lobby.call("_refresh_player_menu")
	for i in 6:
		await get_tree().process_frame
	lobby.call("_on_inventory_weapon_pressed", 206)
	lobby.call("_on_inventory_weapon_pressed", 306)
	for i in 4:
		await get_tree().process_frame
	var weapon_ok := MetaProgression.get_equipped_weapon("warrior") == 206
	var shield_ok := MetaProgression.get_equipped_shield("warrior") == 306
	print("EQUIP_BUTTONS weapon=%s shield=%s" % [
		str(MetaProgression.get_equipped_weapon("warrior")),
		str(MetaProgression.get_equipped_shield("warrior"))])
	if not weapon_ok or not shield_ok:
		failures += 1


## Guests and host bots must show the same Dark default body + gear.
func _report_remote_defaults() -> void:
	var stub := StubGame.new()
	stub.name = "BotStub"
	add_child(stub)
	for cls in 3:
		var default_skin := SkinCatalog.default_skin_for_class(cls)
		var remote = load("res://scripts/remote_player.gd").new()
		add_child(remote)
		remote.game = null
		remote.setup(900000 + cls, {
			"id": 900000 + cls, "name": "БОТ 1234", "bot": true,
			"class": cls, "class_known": true, "team": 1,
			"hp": 950.0, "max_hp": 950.0, "skin_id": 0,
			"position": Vector3.ZERO, "has_state": false,
		})
		remote.set_process(false)
		for i in 4:
			await get_tree().process_frame
		var gear := _visible_gear_names(remote)
		print("REMOTE_DEFAULT class=%d skin=%d model=%s gear=%s" % [
			cls, int(remote.get("skin_id")), String(remote.get("model_path")).get_file(), str(gear)])
		if int(remote.get("skin_id")) != default_skin or gear.is_empty():
			failures += 1
		remote.queue_free()
		var bot := HeroUnit.new()
		add_child(bot)
		bot.bot_skin_id = default_skin
		bot.setup(stub, cls, 1, false)
		bot.set_physics_process(false)
		for i in 4:
			await get_tree().process_frame
		var bot_gear := _visible_gear_names(bot)
		print("BOT_DEFAULT class=%d skin=%d model=%s gear=%s gear_nodes=%d meshes=%s" % [
			cls, int(bot._equipped_skin_id()), String(bot.model_path), str(bot_gear), (bot.get("gear_nodes") as Dictionary).size(), str(_all_mesh_names(bot))])
		if int(bot._equipped_skin_id()) != default_skin or bot_gear.is_empty():
			failures += 1
		bot.queue_free()
		await get_tree().process_frame


func _all_mesh_names(node: Node) -> Array:
	var names: Array = []
	for child in node.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		if mesh != null and mesh.visible:
			names.append(String(mesh.name))
	return names


func _visible_gear_names(node: Node) -> Array:
	var names: Array = []
	var raw_gears = node.get("gear_nodes")
	var gears: Dictionary = raw_gears if raw_gears is Dictionary else {}
	if not gears.is_empty():
		for gear_name in gears.keys():
			var mesh := gears[gear_name] as MeshInstance3D
			if mesh != null and mesh.is_visible_in_tree():
				names.append(String(gear_name))
		return names
	# RemotePlayer keeps no gear map: every gear-named mesh lives in its body.
	for child in node.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		if mesh != null and mesh.is_visible_in_tree() and String(mesh.name) in HeroUnit.GEAR_NAMES:
			names.append(String(mesh.name))
	return names


func _report_preview(cls: int, skin: int, tag: String) -> void:
	var hero := lobby.get("preview_hero") as Node3D
	if hero == null:
		failures += 1
		print("SKEL %s: no preview hero" % tag)
		return
	var state := _gear_state(hero)
	print("SKEL preview tag=%s class=%d skin=%d gear=%s hand_ok=%s" % [
		tag, cls, skin, str(state["shown"]), str(state["hand_ok"])])
	if (state["shown"] as Array).is_empty():
		failures += 1
	if not bool(state["hand_ok"]):
		failures += 1


func _report_battle(cls: int, skin: int, tag: String) -> void:
	# Real battle path: team 1 (Dark), player-owned skin, game set so
	# _equipped_skin_id takes the side rule. game is a dummy script holder.
	var hero := HeroUnit.new()
	add_child(hero)
	hero.is_player = true
	hero.game = self
	hero.team = 1
	hero.setup(null, cls, 1, true)
	hero.set_physics_process(false)
	for i in 8:
		await get_tree().process_frame
	var state := _gear_state(hero)
	print("SKEL battle tag=%s class=%d skin=%d gear=%s hand_ok=%s model=%s" % [
		tag, cls, skin, str(state["shown"]), str(state["hand_ok"]), String(hero.model_path)])
	if (state["shown"] as Array).is_empty():
		failures += 1
	if not bool(state["hand_ok"]):
		failures += 1
	hero.queue_free()
	await get_tree().process_frame


func _gear_state(hero: Node3D) -> Dictionary:
	var gears := hero.get("gear_nodes") as Dictionary
	var shown: Array = []
	var meshes: Array = []
	for gear_name in gears.keys():
		var mesh := gears[gear_name] as MeshInstance3D
		if mesh != null and mesh.is_visible_in_tree():
			shown.append(String(gear_name))
			meshes.append(mesh)
	var skeleton: Skeleton3D = null
	for candidate in hero.find_children("*", "Skeleton3D", true, false):
		skeleton = candidate as Skeleton3D
		break
	var hand_ok := skeleton != null and not meshes.is_empty()
	if skeleton != null and not meshes.is_empty():
		var left: int = skeleton.find_bone("handslot.l")
		var right: int = skeleton.find_bone("handslot.r")
		var left_point: Vector3 = (skeleton.global_transform * skeleton.get_bone_global_pose(left)).origin if left >= 0 else Vector3.ZERO
		var right_point: Vector3 = (skeleton.global_transform * skeleton.get_bone_global_pose(right)).origin if right >= 0 else Vector3.ZERO
		for mesh in meshes:
			var box: AABB = mesh.global_transform * mesh.mesh.get_aabb()
			var gap := minf(_gap(right_point, box), _gap(left_point, box))
			if gap > 0.35:
				print("SKEL gear %s is %.2f m from both hands" % [String((mesh as Node).name), gap])
				hand_ok = false
	return {"shown": shown, "hand_ok": hand_ok}


func _gap(point: Vector3, box: AABB) -> float:
	var clamped := Vector3(
		clampf(point.x, box.position.x, box.position.x + box.size.x),
		clampf(point.y, box.position.y, box.position.y + box.size.y),
		clampf(point.z, box.position.z, box.position.z + box.size.z)
	)
	return clamped.distance_to(point)


func _shot(name: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [OUT_DIR, name]
	image.save_png(ProjectSettings.globalize_path(path))
	print("SKEL_SHOT=", ProjectSettings.globalize_path(path))
