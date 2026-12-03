extends Node3D

## Side-skin probe: a bought skin is visible in the lobby/shop on any side, but
## in battle it is worn only by its own side. The other side shows the plain
## class body.
##
## Local run (no args, windowed, real renderer):
##   godot_console --path . tools/SideSkinProbe.tscn
##   -> catalog rule, player path, bot plan, screenshots in docs/qa-sideskins/
##
## Network run (one process per role, tools/run_side_skin_net.ps1 starts them):
##   godot_console --fixed-fps 60 --path . tools/SideSkinProbe.tscn -- \
##     --role=guestA --pid=202 --class=1 --team=1 --seconds=34 \
##     --ws=ws://127.0.0.1:8097/ws --out=...json --tag=run1-guestA
##   -> host and guests agree on skin_id AND model_path for every bot, and no
##      bot wears a skin of the other side (before and after host migration).

const OUT_DIR := "res://docs/qa-sideskins"
const MAIN_SCENE := "res://scenes/Main.tscn"
const SkinCatalog = preload("res://scripts/skin_catalog.gd")
const WeaponCatalog = preload("res://scripts/weapon_catalog.gd")

const SAMPLE_INTERVAL := 0.5
const BEFORE_SECONDS := 10.0
const SHOT_BEFORE_SECONDS := 2.0
const SHOT_RETRY_INTERVAL := 0.75
const SHOT_RETRIES := 10
const SHOT_AFTER_SECONDS := 24.0
const AFTER_SECONDS := 26.0


## Minimal stand-in for game.gd in the local render checks: HeroUnit reads a few
## plain properties (`player`, `camera`, `tutorial_mode`) during setup.
class StubGame extends Node:
	var player: Node = null
	var camera: Node = null
	var hud: Node = null
	var heroes: Array = []
	var remote_players: Dictionary = {}
	var tutorial_mode := false
	var network_play := false
	var state := ""


var role := "local"
var ws_url := "ws://127.0.0.1:8097/ws"
var player_name := "SideProbe"
var player_id := 202
var hero_class := 1
var team := 1
var equipped_skin := 0
var run_seconds := 34.0
var leave_at_seconds := 15.0
var out_path := ""
var tag := "local"
var target_size := Vector2i(1280, 720)

var _failures: Array[String] = []
var _results: Dictionary = {}
var _cam: Camera3D = null
var _lineup: Array[HeroUnit] = []

# --- Network state -----------------------------------------------------------
var game: Node = null
var live_usec := 0
var match_started_usec := 0
var host_changed_usec := 0
var sample_timer := 0.0
var before_skins: Dictionary = {}
var before_models: Dictionary = {}
var before_teams: Dictionary = {}
var before_classes: Dictionary = {}
var before_infos: Dictionary = {}
var before_humans: Dictionary = {}
var before_roster: Array = []
var after_skins: Dictionary = {}
var after_models: Dictionary = {}
var after_teams: Dictionary = {}
var after_classes: Dictionary = {}
var after_infos: Dictionary = {}
var after_humans: Dictionary = {}
var after_roster: Array = []
var before_taken := false
var after_taken := false
var screenshots: Array = []
var screenshot_camera: Camera3D = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--role="):
			role = arg.trim_prefix("--role=")
		elif arg.begins_with("--tag="):
			tag = arg.trim_prefix("--tag=")
		elif arg.begins_with("--ws="):
			ws_url = arg.trim_prefix("--ws=")
		elif arg.begins_with("--pid="):
			player_id = int(arg.trim_prefix("--pid="))
		elif arg.begins_with("--name="):
			player_name = arg.trim_prefix("--name=")
		elif arg.begins_with("--class="):
			hero_class = clampi(int(arg.trim_prefix("--class=")), 0, 2)
		elif arg.begins_with("--team="):
			team = clampi(int(arg.trim_prefix("--team=")), 0, 1)
		elif arg.begins_with("--skin="):
			equipped_skin = maxi(0, int(arg.trim_prefix("--skin=")))
		elif arg.begins_with("--seconds="):
			run_seconds = maxf(12.0, float(arg.trim_prefix("--seconds=")))
		elif arg.begins_with("--leave-at="):
			leave_at_seconds = maxf(5.0, float(arg.trim_prefix("--leave-at=")))
		elif arg.begins_with("--out="):
			out_path = arg.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	if role == "host" or role == "guestA" or role == "guestB":
		await _run_network()
	else:
		await _run_local()


# =============================================================================
# Local probe (rule + render paths + bot plan + screenshots)
# =============================================================================

func _run_local() -> void:
	get_tree().root.content_scale_size = Vector2i(1280, 720)
	DisplayServer.window_set_size(target_size)
	_setup_world()
	for _i in 3:
		await get_tree().process_frame

	_check_catalog()
	await _check_player_sides()
	_check_bot_plan()
	await _shot("local_sides.png")
	await _check_minion_classes()
	await _shot("minion_classes.png")

	_results["failures"] = _failures
	_results["ok"] = _failures.is_empty()
	print("SIDE_SKIN_PROBE_RESULT=", "PASS" if bool(_results["ok"]) else "FAIL",
		" ", JSON.stringify(_results))
	_write_json(OUT_DIR + "/local.json")
	await RenderingServer.frame_post_draw
	get_tree().quit(0 if bool(_results["ok"]) else 1)


func _check_catalog() -> void:
	# 1 Barbarian / 2 Huntress / 3 Ranger are Light; 4/6/7 skeletons are Dark
	# premium; 5 Skeleton-Minion is the free Dark default.
	var light_ids: Array[int] = [1, 2, 3]
	var dark_ids: Array[int] = [4, 6, 7]
	for skin_id in light_ids:
		_expect(SkinCatalog.side_of(skin_id) == SkinCatalog.SIDE_LIGHT,
			"skin %d side %s != light" % [skin_id, SkinCatalog.side_of(skin_id)])
		_expect(SkinCatalog.effective_skin_id(skin_id, 0, int(SkinCatalog.get_item(skin_id)["class"])) == skin_id,
			"skin %d hidden on its own (light) side" % skin_id)
		_expect(SkinCatalog.effective_skin_id(skin_id, 1, int(SkinCatalog.get_item(skin_id)["class"]))
			== SkinCatalog.default_skin_for_class(int(SkinCatalog.get_item(skin_id)["class"])),
			"skin %d on dark did not fall back to its class default" % skin_id)
		_expect(SkinCatalog.side_note(skin_id) == "Виден за Свет",
			"skin %d side note %s" % [skin_id, SkinCatalog.side_note(skin_id)])
	for skin_id in dark_ids:
		_expect(SkinCatalog.side_of(skin_id) == SkinCatalog.SIDE_DARK,
			"skin %d side %s != dark" % [skin_id, SkinCatalog.side_of(skin_id)])
		_expect(SkinCatalog.effective_skin_id(skin_id, 1, int(SkinCatalog.get_item(skin_id)["class"])) == skin_id,
			"skin %d hidden on its own (dark) side" % skin_id)
		_expect(SkinCatalog.effective_skin_id(skin_id, 0, int(SkinCatalog.get_item(skin_id)["class"])) == 0,
			"skin %d leaked to the light side" % skin_id)
		var want_note := "Бесплатно · Дефолт Тьмы" if SkinCatalog.is_free(skin_id) else "Виден за Тьму"
		_expect(SkinCatalog.side_note(skin_id) == want_note,
			"skin %d side note %s" % [skin_id, SkinCatalog.side_note(skin_id)])
	_expect(SkinCatalog.DARK_DEFAULT_SKIN_ID == 5, "dark default is not skin 5")
	_expect(SkinCatalog.side_of(5) == SkinCatalog.SIDE_DARK, "minion 5 is not dark")
	_expect(SkinCatalog.effective_skin_id(5, 1, 0) == 5, "minion 5 hidden on dark")
	_expect(SkinCatalog.effective_skin_id(5, 0, 0) == 0, "minion 5 leaked to light")
	_expect(SkinCatalog.effective_skin_id(0, 0) == 0, "skin 0 on light != 0")
	_expect(SkinCatalog.effective_skin_id(0, 1, 0) == 5, "skin 0 warrior on dark != minion")
	_expect(SkinCatalog.effective_skin_id(0, 1, 1) == 7, "skin 0 mage on dark != skeleton mage")
	_expect(SkinCatalog.effective_skin_id(0, 1, 2) == 6, "skin 0 archer on dark != skeleton rogue")
	_expect(SkinCatalog.effective_skin_id(99, 0, 0) == 0, "unknown skin 99 on light != 0")
	_expect(SkinCatalog.effective_skin_id(99, 1, 0) == 5, "unknown skin 99 on dark != minion")
	_expect(SkinCatalog.side_note(5) == "Бесплатно · Дефолт Тьмы",
		"minion side note %s" % SkinCatalog.side_note(5))
	# The minion is the free Dark default, never a shop item.
	_expect(5 not in SkinCatalog.ORDER, "skin 5 must not be in ORDER/shop")
	_expect(SkinCatalog.ORDER.size() == 4, "ORDER has %d skins, want 4" % SkinCatalog.ORDER.size())
	_expect(int(SkinCatalog.get_item(5).get("price", -1)) == 0, "minion 5 price is not 0")
	_expect(bool(SkinCatalog.get_item(5).get("not_for_sale", false)), "minion 5 is not marked free")
	var shop_ids: Array[int] = []
	for skin in SkinCatalog.ORDER:
		shop_ids.append(int(skin))
	_expect(not shop_ids.has(5), "skin 5 still in the shop list")


func _check_player_sides() -> void:
	var stub := StubGame.new()
	stub.name = "GameStub"
	add_child(stub)

	# (a) Dark skin 4 in the Dark slot: on the Light side -> default warrior;
	# on Dark -> skeleton. The Light slot is cleared so the test does not depend
	# on whatever the local profile had in the other slot.
	MetaProgression.equipped_skins["warrior"] = 0
	MetaProgression.equipped_dark_skins["warrior"] = 4
	var dark_on_light := _make_player(stub, 0, 0, Vector3(-5.1, 0.0, 0.0), "DarkSkin4Light")
	var dark_on_dark := _make_player(stub, 0, 1, Vector3(-1.7, 0.0, 0.0), "DarkSkin4Dark")
	_expect(int(dark_on_light._equipped_skin_id()) == 0,
		"skin 4 on team 0 equipped=%d" % int(dark_on_light._equipped_skin_id()))
	_expect(not String(dark_on_light.model_path).ends_with("skeleton_warrior/character.tscn"),
		"skin 4 on team 0 rendered %s" % dark_on_light.model_path)
	_expect(String(dark_on_light.model_path).ends_with("warrior/character.tscn"),
		"skin 4 on team 0 is not the default warrior: %s" % dark_on_light.model_path)
	_expect(int(dark_on_dark._equipped_skin_id()) == 4,
		"skin 4 on team 1 equipped=%d" % int(dark_on_dark._equipped_skin_id()))
	_expect(String(dark_on_dark.model_path).ends_with("skeleton_warrior/character.tscn"),
		"skin 4 on team 1 rendered %s" % dark_on_dark.model_path)
	var dark_cases := {
		"dark_skin_4_team_0": _describe_hero(dark_on_light),
		"dark_skin_4_team_1": _describe_hero(dark_on_dark),
	}

	# (b) Light skin 1 in the Light slot: on the Dark side -> free minion; on
	# Light -> barbarian.
	MetaProgression.equipped_skins["warrior"] = 1
	MetaProgression.equipped_dark_skins["warrior"] = 0
	var light_on_dark := _make_player(stub, 0, 1, Vector3(1.7, 0.0, 0.0), "LightSkin1Dark")
	var light_on_light := _make_player(stub, 0, 0, Vector3(5.1, 0.0, 0.0), "LightSkin1Light")
	_expect(int(light_on_dark._equipped_skin_id()) == SkinCatalog.DARK_DEFAULT_SKIN_ID,
		"skin 1 on team 1 equipped=%d, want minion" % int(light_on_dark._equipped_skin_id()))
	_expect(String(light_on_dark.model_path).ends_with("skeleton_minion/character.tscn"),
		"skin 1 on team 1 rendered %s" % light_on_dark.model_path)
	_expect(int(light_on_light._equipped_skin_id()) == 1,
		"skin 1 on team 0 equipped=%d" % int(light_on_light._equipped_skin_id()))
	_expect(String(light_on_light.model_path).ends_with("warrior_barbarian/character.tscn"),
		"skin 1 on team 0 rendered %s" % light_on_light.model_path)
	var light_cases := {
		"light_skin_1_team_1": _describe_hero(light_on_dark),
		"light_skin_1_team_0": _describe_hero(light_on_light),
	}
	_lineup.append(dark_on_light)
	_lineup.append(dark_on_dark)
	_lineup.append(light_on_dark)
	_lineup.append(light_on_light)

	# Team assignment after the body exists (match_resumed / takeover path):
	# one rebuild, the old Model is gone, the new skin appears.
	var resuming := _make_player(stub, 0, 0, Vector3(0.0, -100.0, 0.0), "ResumeHero")
	MetaProgression.equipped_skins["warrior"] = 0
	MetaProgression.equipped_dark_skins["warrior"] = 4
	resuming.team = 1
	var rebuilt := resuming.refresh_side_skin()
	_expect(rebuilt, "refresh_side_skin did not rebuild after team 0 -> 1")
	_expect(int(resuming._built_skin_id) == 4,
		"resumed hero built skin %d != 4" % int(resuming._built_skin_id))
	_expect(String(resuming.model_path).ends_with("skeleton_warrior/character.tscn"),
		"resumed hero model %s" % resuming.model_path)
	_expect(_holder_count(resuming) == 1,
		"resumed hero has %d body holders" % _holder_count(resuming))
	resuming.team = 0
	_expect(resuming.refresh_side_skin(), "refresh_side_skin did not rebuild back to light")
	_expect(int(resuming._built_skin_id) == 0,
		"resumed hero kept skin %d on team 0" % int(resuming._built_skin_id))
	_expect(String(resuming.model_path).ends_with("warrior/character.tscn"),
		"resumed hero back model %s" % resuming.model_path)

	_results["player_cases"] = {
		"dark_skin_4_team_0": dark_cases["dark_skin_4_team_0"],
		"dark_skin_4_team_1": dark_cases["dark_skin_4_team_1"],
		"light_skin_1_team_1": light_cases["light_skin_1_team_1"],
		"light_skin_1_team_0": light_cases["light_skin_1_team_0"],
		"resume_rebuild_holders": _holder_count(resuming),
	}


## Dark default for all three classes: one minion body, class weapon and class
## animation set. The shot is the visual proof for the hand/head check.
func _check_minion_classes() -> void:
	# Clear the side-rule lineup so the minion shot frames only the minions.
	for hero in _lineup:
		if hero != null and is_instance_valid(hero):
			hero.global_position = Vector3(0.0, -100.0, 0.0)
	var stub := StubGame.new()
	stub.name = "MinionStub"
	add_child(stub)
	var expected_gear := {
		0: ["1H_Sword", "Spike_Shield"],
		1: ["1H_Wand"],
		2: ["1H_Crossbow", "Quiver"],
	}
	var expected_model := {
		0: "skeleton_minion/character.tscn",
		1: "skeleton_mage/character.tscn",
		2: "skeleton_rogue/character.tscn",
	}
	var cases: Dictionary = {}
	var x_positions := [-3.0, 0.0, 3.0]
	for hero_class in [0, 1, 2]:
		var minion := _make_bot(
			stub, int(hero_class), 1, 0,
			Vector3(float(x_positions[int(hero_class)]), 0.0, 0.0),
			"MinionClass%d" % int(hero_class)
		)
		var gear := _visible_gear_names(minion)
		var expected: Array = expected_gear[int(hero_class)]
		var want_skin := SkinCatalog.default_skin_for_class(int(hero_class))
		_expect(int(minion._equipped_skin_id()) == want_skin,
			"default class %d equipped=%d want=%d" % [
				hero_class, int(minion._equipped_skin_id()), want_skin])
		_expect(String(minion.model_path).ends_with(String(expected_model[int(hero_class)])),
			"default class %d model %s" % [hero_class, minion.model_path])
		for gear_name in expected:
			_expect(gear_name in gear, "minion class %d missing %s (has %s)" % [
				hero_class, gear_name, str(gear),
			])
		_expect(minion.weapon_attachment != null,
			"minion class %d has no weapon attachment" % hero_class)
		if minion.weapon_attachment != null:
			var hand := String(minion.weapon_attachment.get_parent().name)
			_expect(hand == "handslot_r",
				"minion class %d weapon hangs on %s, want handslot_r" % [hero_class, hand])
		if hero_class == 0:
			var shield := minion.gear_nodes.get("Spike_Shield") as Node3D
			_expect(shield != null and String(shield.get_parent().name) == "handslot_l",
				"minion warrior shield is not on handslot_l")
		var clearance := _weapon_head_clearance(minion)
		_expect(not bool(clearance.get("intersects", true)),
			"minion class %d weapon intersects the head: %s" % [hero_class, str(clearance)])
		_expect(minion.anim_player != null, "minion class %d has no AnimationPlayer" % hero_class)
		var attack_clip := String(minion._resolve_anim("attack"))
		_expect(not attack_clip.is_empty(),
			"minion class %d has no attack clip" % hero_class)
		cases["class_%d" % int(hero_class)] = {
			"model": String(minion.model_path),
			"skin": int(minion._equipped_skin_id()),
			"visible_gear": gear,
			"weapon_hand": String(minion.weapon_attachment.get_parent().name) if minion.weapon_attachment != null else "",
			"head_clearance": clearance,
			"attack_clip": attack_clip,
			"current_anim": String(minion.current_anim),
		}
	_results["minion_classes"] = cases


func _visible_gear_names(node: Node) -> Array:
	var names: Array = []
	for child in node.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		if mesh.visible and String(mesh.name) in HeroUnit.GEAR_NAMES:
			names.append(String(mesh.name))
	names.sort()
	return names


## Weapon geometry vs the head bone: catches a staff/crossbow that is held
## through the skull instead of beside it. An AABB is too coarse for a diagonal
## staff (it spans the head even when the mesh passes beside it), so this walks
## the real vertices and fails only when one comes closer than HEAD_CLEARANCE.
const HEAD_CLEARANCE := 0.10
func _weapon_head_clearance(hero: HeroUnit) -> Dictionary:
	var skeleton: Skeleton3D = null
	for node in hero.find_children("*", "Skeleton3D", true, false):
		skeleton = node as Skeleton3D
		break
	if skeleton == null or hero.weapon_attachment == null:
		return {"intersects": false, "reason": "no skeleton or weapon"}
	var head_index := skeleton.find_bone("head")
	if head_index < 0:
		return {"intersects": false, "reason": "no head bone"}
	var head_point: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(head_index).origin
	var weapon := hero.weapon_attachment as MeshInstance3D
	if weapon == null or weapon.mesh == null:
		return {"intersects": false, "reason": "no weapon mesh"}
	var min_distance := INF
	var mesh: Mesh = weapon.mesh
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		if arrays.size() <= Mesh.ARRAY_VERTEX:
			continue
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for vertex in vertices:
			var world_point: Vector3 = weapon.global_transform * vertex
			min_distance = minf(min_distance, world_point.distance_to(head_point))
	if min_distance == INF:
		return {"intersects": false, "reason": "no vertices"}
	return {
		"intersects": min_distance < HEAD_CLEARANCE,
		"min_distance": snappedf(min_distance, 0.001),
		"head": [snappedf(head_point.x, 0.01), snappedf(head_point.y, 0.01), snappedf(head_point.z, 0.01)],
	}


func _check_bot_plan() -> void:
	var roster: Array = [
		{"id": -101, "bot": true, "team": 0, "class": 0},
		{"id": -102, "bot": true, "team": 0, "class": 2},
		{"id": -103, "bot": true, "team": 0, "class": 1},
		{"id": -201, "bot": true, "team": 1, "class": 0},
		{"id": -202, "bot": true, "team": 1, "class": 2},
		{"id": -203, "bot": true, "team": 1, "class": 1},
	]
	NetworkManager.room_id = 777001
	var plan := _plan_for(roster)
	_results["bot_plan"] = plan
	_expect(plan.size() >= 1 and plan.size() <= 2, "premium bots %d, want 1..2" % plan.size())

	var teams: Dictionary = {}
	var classes: Dictionary = {}
	for entry in roster:
		teams[int(entry["id"])] = int(entry["team"])
		classes[int(entry["id"])] = int(entry["class"])
	for bot_id in plan.keys():
		var skin_id := int(plan[bot_id])
		var bot_team := int(teams.get(bot_id, -1))
		var bot_class := int(classes.get(bot_id, -1))
		_expect(SkinCatalog.side_of(skin_id) == SkinCatalog.team_side(bot_team),
			"bot %d team %d wears %d (%s)" % [bot_id, bot_team, skin_id, SkinCatalog.side_of(skin_id)])
		_expect(int(SkinCatalog.get_item(skin_id).get("class", -1)) == bot_class,
			"bot %d class %d wears skin %d of class %d" % [
				bot_id, bot_class, skin_id, int(SkinCatalog.get_item(skin_id).get("class", -1)),
			])
	if plan.size() == 2:
		var sides: Array[int] = []
		for bot_id in plan.keys():
			var side_team := int(teams.get(bot_id, 0))
			if side_team not in sides:
				sides.append(side_team)
		_expect(sides.size() == 2, "2 premium bots but both on side(s) %s" % str(sides))

	# Same roster + same room -> same plan; reversed roster must not matter.
	var reversed_roster: Array = roster.duplicate(true)
	reversed_roster.reverse()
	var plan_reversed := _plan_for(reversed_roster)
	_expect(str(plan) == str(plan_reversed),
		"plan changed with roster order: %s vs %s" % [str(plan), str(plan_reversed)])

	# (c) A dark skin offered to a light bot becomes 0, and its body is default.
	var game_script = load("res://scripts/game.gd")
	var plan_owner = game_script.new()
	plan_owner.network_match_players = roster
	plan_owner._ensure_bot_skin_plan()
	_expect(int(plan_owner._bot_skin_for(-101, {"skin_id": 4, "team": 0})) == 0,
		"dark skin 4 carried into a light bot was not zeroed")
	_expect(int(plan_owner._bot_skin_for(-201, {"skin_id": 1, "team": 1}))
		== SkinCatalog.DARK_DEFAULT_SKIN_ID,
		"light skin 1 carried into a dark bot did not fall back to the minion")
	_expect(int(plan_owner._bot_skin_for(-999, {"skin_id": 0, "team": 1}))
		== SkinCatalog.DARK_DEFAULT_SKIN_ID,
		"dark bot without a premium skin did not get the minion")
	_expect(int(plan_owner._bot_skin_for(-999, {"skin_id": 0, "team": 0})) == 0,
		"light bot without a premium skin did not stay human")
	plan_owner.free()

	var stub := StubGame.new()
	stub.name = "BotStub"
	add_child(stub)
	var wrong_side := _make_bot(stub, 0, 0, 4, Vector3(0.0, -100.0, 0.0), "WrongSideBot")
	_expect(int(wrong_side.bot_skin_id) == 0,
		"spawned light bot kept bot_skin_id=%d" % int(wrong_side.bot_skin_id))
	_expect(int(wrong_side._equipped_skin_id()) == 0,
		"light bot rendered skin %d" % int(wrong_side._equipped_skin_id()))
	_expect(String(wrong_side.model_path).ends_with("warrior/character.tscn"),
		"light bot with dark skin rendered %s" % wrong_side.model_path)
	var right_side := _make_bot(stub, 0, 1, 4, Vector3(0.0, -100.0, 0.0), "RightSideBot")
	_expect(int(right_side.bot_skin_id) == 4,
		"dark bot lost its own skin: %d" % int(right_side.bot_skin_id))
	_expect(String(right_side.model_path).ends_with("skeleton_warrior/character.tscn"),
		"dark bot with skin 4 rendered %s" % right_side.model_path)
	var dark_default := _make_bot(stub, 0, 1, 0, Vector3(0.0, -100.0, 0.0), "DarkDefaultBot")
	_expect(int(dark_default.bot_skin_id) == SkinCatalog.DARK_DEFAULT_SKIN_ID,
		"dark bot without a skin got bot_skin_id=%d" % int(dark_default.bot_skin_id))
	_expect(String(dark_default.model_path).ends_with("skeleton_minion/character.tscn"),
		"dark bot without a skin rendered %s" % dark_default.model_path)
	var light_default := _make_bot(stub, 0, 0, 0, Vector3(0.0, -100.0, 0.0), "LightDefaultBot")
	_expect(int(light_default.bot_skin_id) == 0,
		"light bot without a skin got bot_skin_id=%d" % int(light_default.bot_skin_id))
	_expect(String(light_default.model_path).ends_with("warrior/character.tscn"),
		"light bot without a skin rendered %s" % light_default.model_path)
	_results["wrong_side_bot"] = _describe_hero(wrong_side)
	_results["right_side_bot"] = _describe_hero(right_side)
	_results["dark_default_bot"] = _describe_hero(dark_default)
	_results["light_default_bot"] = _describe_hero(light_default)


func _plan_for(roster: Array) -> Dictionary:
	var game_script = load("res://scripts/game.gd")
	var probe_game = game_script.new()
	probe_game.network_match_players = roster.duplicate(true)
	probe_game._ensure_bot_skin_plan()
	var plan: Dictionary = (probe_game.get("_bot_skin_plan") as Dictionary).duplicate(true)
	probe_game.free()
	return plan


func _make_player(parent: Node, cls: int, team_id: int, pos: Vector3, node_name: String) -> HeroUnit:
	var hero := HeroUnit.new()
	hero.name = node_name
	parent.add_child(hero)
	hero.setup(parent, cls, team_id, true)
	hero.set_physics_process(false)
	hero.set_process(false)
	hero.global_position = pos
	hero.rotation.y = PI
	return hero


func _make_bot(parent: Node, cls: int, team_id: int, raw_skin: int, pos: Vector3, node_name: String) -> HeroUnit:
	var bot := HeroUnit.new()
	bot.name = node_name
	# Mirrors game.gd::_spawn_hero: the host-side skin is filtered by side
	# before setup() builds the body.
	bot.bot_skin_id = SkinCatalog.effective_skin_id(raw_skin, team_id, cls)
	parent.add_child(bot)
	bot.setup(parent, cls, team_id, false)
	bot.set_physics_process(false)
	bot.set_process(false)
	bot.global_position = pos
	bot.rotation.y = PI
	return bot


func _describe_hero(hero: HeroUnit) -> Dictionary:
	return {
		"team": int(hero.team),
		"equipped_skin": int(hero._equipped_skin_id()),
		"built_skin": int(hero._built_skin_id),
		"bot_skin_id": int(hero.bot_skin_id),
		"model_path": String(hero.model_path),
		"model_holders": _holder_count(hero),
		"anim": String(hero.current_anim),
	}


func _holder_count(node: Node) -> int:
	# HeroUnit keeps its body inside `visual`; RemotePlayer adds it directly.
	var root: Node = node
	var visual: Variant = node.get("visual")
	if visual is Node:
		root = visual as Node
	var count := 0
	for child in root.get_children():
		var child_name := String(child.name)
		if child_name == "Model" or child_name == "PlaceholderBody":
			count += 1
	return count


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
		print("SIDE_SKIN_FAIL: ", message)


func _setup_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.055, 0.065, 0.10)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.42, 0.46, 0.62)
	env.ambient_light_energy = 0.65
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var key := DirectionalLight3D.new()
	key.light_energy = 1.45
	key.light_color = Color(1.0, 0.95, 0.88)
	key.rotation_degrees = Vector3(-32.0, -40.0, 0.0)
	key.shadow_enabled = true
	add_child(key)

	var rim := OmniLight3D.new()
	rim.light_color = Color(0.55, 0.42, 1.0)
	rim.light_energy = 6.0
	rim.omni_range = 8.0
	rim.position = Vector3(-3.0, 2.0, -2.6)
	add_child(rim)

	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(18.0, 12.0)
	floor_mesh.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.12, 0.13, 0.18)
	mat.roughness = 0.95
	floor_mesh.material_override = mat
	add_child(floor_mesh)

	_cam = Camera3D.new()
	_cam.fov = 36.0
	add_child(_cam)
	_cam.position = Vector3(0.0, 1.9, 11.5)
	_cam.look_at(Vector3(0.0, 1.05, 0.0), Vector3.UP)
	_cam.current = true


func _shot(file_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png(ProjectSettings.globalize_path(OUT_DIR + "/" + file_name))
	if not _results.has("screenshots"):
		_results["screenshots"] = []
	(_results["screenshots"] as Array).append(file_name)


func _write_json(path: String) -> void:
	if path.is_empty():
		return
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(_results, "  "))


# =============================================================================
# Network probe (3 clients): same skins AND same models on host and guests,
# no bot on the wrong side, before and after host migration.
# =============================================================================

func _run_network() -> void:
	if target_size.x < 500:
		DeviceProfile.mobile_ui = true
		DeviceProfile.touch_controls = true
	get_tree().root.content_scale_size = Vector2i(960, 540)
	if DeviceProfile.QUALITY_VALUES.has("low"):
		DeviceProfile.graphics_quality = "low"
		DeviceProfile.quality_override = ""
	DeviceProfile.apply_graphics_quality()
	DisplayServer.window_set_size(target_size)
	Engine.max_fps = 60
	for _i in 3:
		await get_tree().process_frame

	NetworkManager.ws_url = ws_url
	# The probe can pretend the player owns a skin (a premium Dark skin on a
	# Dark client, or the same skin on a Light client to prove it falls back).
	var class_key := WeaponCatalog.class_key(hero_class)
	if not class_key.is_empty():
		# Two slots: the probe's `--skin` belongs to the slot its catalogue side
		# names, the other slot stays empty so the run is deterministic.
		var skin_side := SkinCatalog.side_of(equipped_skin)
		MetaProgression.equipped_skins[class_key] = equipped_skin if skin_side == SkinCatalog.SIDE_LIGHT else 0
		MetaProgression.equipped_dark_skins[class_key] = equipped_skin if skin_side == SkinCatalog.SIDE_DARK else 0
		MetaProgression.last_equipped_skins[class_key] = equipped_skin
	if not NetworkManager.match_started.is_connected(_on_match_started):
		NetworkManager.match_started.connect(_on_match_started)
	if not NetworkManager.host_changed.is_connected(_on_host_changed):
		NetworkManager.host_changed.connect(_on_host_changed)
	var error := NetworkManager.connect_to_server(hero_class, team, player_name, player_id)
	if error != OK:
		printerr("SIDE_SKIN_NET connect error=%d" % error)
		get_tree().quit(2)
		return
	var deadline := Time.get_ticks_usec() + 90_000_000
	while match_started_usec == 0 and Time.get_ticks_usec() < deadline:
		await get_tree().process_frame
	if match_started_usec == 0:
		printerr("SIDE_SKIN_NET no match_start")
		get_tree().quit(3)
		return

	var packed := load(MAIN_SCENE) as PackedScene
	if packed == null:
		printerr("SIDE_SKIN_NET cannot load Main.tscn")
		get_tree().quit(4)
		return
	get_tree().set_meta("network_play", true)
	get_tree().set_meta("network_host", NetworkManager.is_host)
	get_tree().set_meta("network_room_id", NetworkManager.room_id)
	get_tree().set_meta("network_match_players", NetworkManager.match_players)
	get_tree().set_meta("selected_class", hero_class)
	get_tree().set_meta("selected_team", team)
	get_tree().set_meta("battle_prewarmed", true)
	game = packed.instantiate()
	add_child(game)
	NetworkManager.send_client_ready()
	var live_deadline := Time.get_ticks_usec() + 45_000_000
	while String(game.get("state")) != "live" and Time.get_ticks_usec() < live_deadline:
		await get_tree().process_frame
	if String(game.get("state")) != "live":
		printerr("SIDE_SKIN_NET never reached live state=%s" % String(game.get("state")))
		get_tree().quit(5)
		return

	live_usec = Time.get_ticks_usec()
	print("SIDE_SKIN_NET live role=%s peer=%d host=%s players=%d" % [
		role, NetworkManager.local_peer_id, str(NetworkManager.is_host),
		NetworkManager.match_players.size(),
	])

	if role == "host":
		await _net_host_loop()
	else:
		await _net_guest_loop()
	_report_network()
	_write_json(out_path)
	await RenderingServer.frame_post_draw
	get_tree().quit(0 if _failures.is_empty() else 1)


func _net_host_loop() -> void:
	await _wait_until(BEFORE_SECONDS)
	_take_before()
	await _wait_until(leave_at_seconds)
	print("SIDE_SKIN_NET host quitting at live+%.1fs (migration follows)" % leave_at_seconds)
	NetworkManager.net_profile = false


func _net_guest_loop() -> void:
	await _wait_until(SHOT_BEFORE_SECONDS)
	for attempt in SHOT_RETRIES:
		await _capture_skinned_bot("guest_before_migration")
		if not screenshots.is_empty():
			break
		await _wait_until(SHOT_BEFORE_SECONDS + SHOT_RETRY_INTERVAL * float(attempt + 1))
	await _wait_until(BEFORE_SECONDS)
	_take_before()
	await _wait_until(SHOT_AFTER_SECONDS)
	_take_after()
	await _capture_skinned_bot("guest_after_migration")
	await _wait_until(maxf(AFTER_SECONDS, run_seconds))


func _wait_until(seconds: float) -> void:
	var end_usec := live_usec + int(seconds * 1_000_000.0)
	while Time.get_ticks_usec() < end_usec:
		await get_tree().process_frame


func _process(_delta: float) -> void:
	if role == "local" or game == null or not is_instance_valid(game):
		return
	sample_timer -= _delta
	if sample_timer > 0.0:
		return
	sample_timer = SAMPLE_INTERVAL


func _take_before() -> void:
	before_skins = _skin_map()
	before_models = _model_map()
	before_teams = _team_map()
	before_classes = _class_map()
	before_infos = _body_infos()
	before_humans = _human_skin_map()
	before_roster = _roster_rows()
	before_taken = true
	print("SIDE_SKIN_NET before role=%s host=%s skins=%s models=%s humans=%s roster=%s premium=%d" % [
		role, str(NetworkManager.is_host), str(before_skins), str(before_models),
		str(before_humans), str(before_roster), _premium_count(before_skins),
	])


func _take_after() -> void:
	after_skins = _skin_map()
	after_models = _model_map()
	after_teams = _team_map()
	after_classes = _class_map()
	after_infos = _body_infos()
	after_humans = _human_skin_map()
	after_roster = _roster_rows()
	after_taken = true
	print("SIDE_SKIN_NET after role=%s host=%s host_changed=%s skins=%s models=%s humans=%s premium=%d" % [
		role, str(NetworkManager.is_host), str(host_changed_usec > 0),
		str(after_skins), str(after_models), str(after_humans), _premium_count(after_skins),
	])


func _skin_map() -> Dictionary:
	var out: Dictionary = {}
	if game == null or not is_instance_valid(game):
		return out
	var bots: Dictionary = game.get("network_bots")
	for bot_id in bots.keys():
		var bot = bots.get(bot_id)
		if bot == null or not is_instance_valid(bot):
			continue
		out[int(bot_id)] = int(bot.get("bot_skin_id"))
	var remotes: Dictionary = game.get("remote_players")
	for bot_id in remotes.keys():
		if bots.has(bot_id):
			continue
		var remote = remotes.get(bot_id)
		if remote == null or not is_instance_valid(remote):
			continue
		if int(bot_id) >= 0 and not bool(remote.get("is_bot")):
			continue
		out[int(bot_id)] = int(remote.get("skin_id"))
	return out


## Actual body scene per bot: the host's HeroUnit.model_path and the guest's
## RemotePlayer.model_path. Comparing these maps is the proof that a guest does
## not merely get the same skin_id but renders the same model.
func _model_map() -> Dictionary:
	var out: Dictionary = {}
	if game == null or not is_instance_valid(game):
		return out
	var bots: Dictionary = game.get("network_bots")
	for bot_id in bots.keys():
		var bot = bots.get(bot_id)
		if bot == null or not is_instance_valid(bot):
			continue
		out[int(bot_id)] = String(bot.get("model_path"))
	var remotes: Dictionary = game.get("remote_players")
	for bot_id in remotes.keys():
		if bots.has(bot_id):
			continue
		var remote = remotes.get(bot_id)
		if remote == null or not is_instance_valid(remote):
			continue
		if int(bot_id) >= 0 and not bool(remote.get("is_bot")):
			continue
		out[int(bot_id)] = String(remote.get("model_path"))
	return out


func _human_skin_map() -> Dictionary:
	var out: Dictionary = {}
	if game == null or not is_instance_valid(game):
		return out
	var local_player = game.get("player")
	if local_player != null and is_instance_valid(local_player):
		out[int(NetworkManager.local_peer_id)] = int(local_player.call("_equipped_skin_id"))
	var remotes: Dictionary = game.get("remote_players")
	for player_id in remotes.keys():
		if int(player_id) <= 0:
			continue
		var remote = remotes.get(player_id)
		if remote == null or not is_instance_valid(remote):
			continue
		if bool(remote.get("is_bot")):
			continue
		out[int(player_id)] = int(remote.get("skin_id"))
	return out


## What the server relayed for the search/results cards: one row per roster
## player, with the raw id and the id the UI will draw for that player's team.
func _roster_rows() -> Array:
	var rows: Array = []
	for entry in NetworkManager.match_players:
		if not entry is Dictionary:
			continue
		var bot := bool(entry.get("bot", false))
		var team := clampi(int(entry.get("team", 0)), 0, 1)
		var raw_skin := clampi(int(entry.get("skin_id", 0)), 0, 7)
		rows.append({
			"id": int(entry.get("id", 0)),
			"bot": bot,
			"team": team,
			"class": clampi(int(entry.get("class", 0)), 0, 2),
			"skin_id": raw_skin,
			"effective_skin_id": SkinCatalog.effective_skin_id(raw_skin, team, int(entry.get("class", 0))),
		})
	return rows


func _team_map() -> Dictionary:
	var out: Dictionary = {}
	for entry in NetworkManager.match_players:
		if not entry is Dictionary or not bool(entry.get("bot", false)):
			continue
		out[int(entry.get("id", 0))] = clampi(int(entry.get("team", 0)), 0, 1)
	# A mid-match replacement bot (-1 in the after snapshot) is not in the
	# frozen match_start roster; its live puppet or adopted body knows the team.
	if game != null and is_instance_valid(game):
		var local_bots: Dictionary = game.get("network_bots")
		for bot_id in local_bots.keys():
			if out.has(int(bot_id)):
				continue
			var bot = local_bots.get(bot_id)
			if bot == null or not is_instance_valid(bot):
				continue
			out[int(bot_id)] = clampi(int(bot.get("team")), 0, 1)
		var remotes: Dictionary = game.get("remote_players")
		for bot_id in remotes.keys():
			if out.has(int(bot_id)):
				continue
			var remote = remotes.get(bot_id)
			if remote == null or not is_instance_valid(remote):
				continue
			out[int(bot_id)] = clampi(int(remote.get("team")), 0, 1)
	return out


func _class_map() -> Dictionary:
	var out: Dictionary = {}
	for entry in NetworkManager.match_players:
		if not entry is Dictionary or not bool(entry.get("bot", false)):
			continue
		out[int(entry.get("id", 0))] = clampi(int(entry.get("class", 0)), 0, 2)
	if game != null and is_instance_valid(game):
		var local_bots: Dictionary = game.get("network_bots")
		for bot_id in local_bots.keys():
			if out.has(int(bot_id)):
				continue
			var bot = local_bots.get(bot_id)
			if bot == null or not is_instance_valid(bot):
				continue
			out[int(bot_id)] = clampi(int(bot.get("hero_class")), 0, 2)
		var remotes: Dictionary = game.get("remote_players")
		for bot_id in remotes.keys():
			if out.has(int(bot_id)):
				continue
			var remote = remotes.get(bot_id)
			if remote == null or not is_instance_valid(remote):
				continue
			out[int(bot_id)] = clampi(int(remote.get("hero_class")), 0, 2)
	return out


func _body_infos() -> Dictionary:
	var out: Dictionary = {}
	var remotes: Dictionary = game.get("remote_players")
	for bot_id in remotes.keys():
		var remote = remotes.get(bot_id)
		if remote == null or not is_instance_valid(remote):
			continue
		if int(bot_id) >= 0 and not bool(remote.get("is_bot")):
			continue
		var holder_count := 0
		for child in remote.get_children():
			var child_name := String(child.name)
			if child_name == "Model" or child_name == "PlaceholderBody":
				holder_count += 1
		out[int(bot_id)] = {
			"skin_id": int(remote.get("skin_id")),
			"model_path": String(remote.get("model_path")),
			"model_holders": holder_count,
			"alive": not bool(remote.get("dead")),
		}
	return out


func _premium_count(skins: Dictionary) -> int:
	var count := 0
	for bot_id in skins.keys():
		var skin := int(skins[bot_id])
		# Skin 5 is the free Dark default minion, not a premium showcase skin.
		if skin > 0 and skin != SkinCatalog.DARK_DEFAULT_SKIN_ID:
			count += 1
	return count


func _default_model_for_class(hero_cls: int) -> String:
	match hero_cls:
		0:
			return "res://art/generated/warrior/character.tscn"
		1:
			return "res://art/generated/mage/character.tscn"
		2:
			return "res://art/generated/fairy/character.tscn"
	return ""


func _side_failures(skins: Dictionary, models: Dictionary, teams: Dictionary,
		classes: Dictionary, label: String) -> Array[String]:
	var problems: Array[String] = []
	for bot_id in skins.keys():
		var skin_id := int(skins[bot_id])
		var bot_team := int(teams.get(bot_id, -1))
		if bot_team < 0:
			problems.append("%s bot %d has no team" % [label, bot_id])
			continue
		if skin_id > 0:
			if SkinCatalog.side_of(skin_id) != SkinCatalog.team_side(bot_team):
				problems.append("%s bot %d team %d wears %s skin %d" % [
					label, bot_id, bot_team, SkinCatalog.side_of(skin_id), skin_id,
				])
			var expected := String(SkinCatalog.get_item(skin_id).get("model", ""))
			if models.has(bot_id) and String(models[bot_id]) != expected:
				problems.append("%s bot %d skin %d model %s != %s" % [
					label, bot_id, skin_id, String(models[bot_id]), expected,
				])
		else:
			if bot_team == 1:
				problems.append("%s dark bot %d has no minion (skin 0)" % [label, bot_id])
				continue
			var default_model := _default_model_for_class(int(classes.get(bot_id, 0)))
			if models.has(bot_id) and not String(models[bot_id]).is_empty() \
					and String(models[bot_id]) != default_model:
				problems.append("%s bot %d skin 0 model %s != %s" % [
					label, bot_id, String(models[bot_id]), default_model,
				])
	return problems


func _self_info() -> Dictionary:
	if game == null or not is_instance_valid(game):
		return {}
	var local_player = game.get("player")
	if local_player == null or not is_instance_valid(local_player):
		return {}
	var info := {
		"class": int(local_player.get("hero_class")),
		"team": int(local_player.get("team")),
		"skin": int(local_player.call("_equipped_skin_id")),
		"model": String(local_player.get("model_path")),
		"holders": _holder_count(local_player),
	}
	return info


func _model_for_skin_or_class(skin_id: int, hero_cls: int) -> String:
	if skin_id > 0:
		return String(SkinCatalog.get_item(skin_id).get("model", ""))
	return _default_model_for_class(hero_cls)


func _report_network() -> void:
	var self_info := _self_info()
	var actual_team := team
	if not self_info.is_empty():
		actual_team = int(self_info["team"])
	var expected_skin := SkinCatalog.effective_skin_id(equipped_skin, actual_team, hero_class)
	var expected_model := _model_for_skin_or_class(expected_skin, hero_class)
	_results["role"] = role
	_results["tag"] = tag
	_results["peer_id"] = player_id
	_results["host"] = bool(NetworkManager.is_host)
	_results["host_changed"] = host_changed_usec > 0
	_results["args"] = {
		"class": hero_class, "team": actual_team, "requested_team": team,
		"equipped_skin": equipped_skin,
		"expected_skin": expected_skin, "expected_model": expected_model,
	}
	_results["self"] = self_info
	if self_info.is_empty():
		_failures.append("no local player")
	else:
		if int(self_info["skin"]) != expected_skin:
			_failures.append("self skin %d != expected %d (equipped %d, team %d)" % [
				int(self_info["skin"]), expected_skin, equipped_skin, team,
			])
		if String(self_info["model"]) != expected_model:
			_failures.append("self model %s != expected %s" % [
				String(self_info["model"]), expected_model,
			])
		if int(self_info["holders"]) != 1:
			_failures.append("self body holders %d" % int(self_info["holders"]))
	_results["before"] = {
		"skins": before_skins, "models": before_models, "teams": before_teams,
		"classes": before_classes, "infos": before_infos, "taken": before_taken,
		"humans": before_humans, "roster": before_roster,
	}
	_results["after"] = {
		"skins": after_skins, "models": after_models, "teams": after_teams,
		"classes": after_classes, "infos": after_infos, "taken": after_taken,
		"humans": after_humans, "roster": after_roster,
	}
	_results["premium_before"] = _premium_count(before_skins)
	_results["premium_after"] = _premium_count(after_skins)
	_results["screenshots"] = screenshots

	if role == "host":
		if before_skins.is_empty():
			_failures.append("host has no bot skins")
		if _premium_count(before_skins) < 1 or _premium_count(before_skins) > 2:
			_failures.append("host premium count %d" % _premium_count(before_skins))
		_failures.append_array(_side_failures(
			before_skins, before_models, before_teams, before_classes, "host"))
	else:
		if not before_taken:
			_failures.append("before snapshot missing")
		if not after_taken:
			_failures.append("after snapshot missing")
		_failures.append_array(_side_failures(
			before_skins, before_models, before_teams, before_classes, "guest-before"))
		_failures.append_array(_side_failures(
			after_skins, after_models, after_teams, after_classes, "guest-after"))
		for row in before_roster:
			if bool(row.get("bot", false)):
				continue
			var human_id := int(row.get("id", 0))
			if not before_humans.has(human_id):
				continue
			if int(before_humans[human_id]) != int(row.get("effective_skin_id", 0)):
				_failures.append("player %d card skin %d != battle skin %d" % [
					human_id, int(row.get("effective_skin_id", 0)), int(before_humans[human_id]),
				])
		for bot_id in after_infos.keys():
			var info: Dictionary = after_infos[bot_id]
			if int(info["skin_id"]) > 0 and int(info["model_holders"]) != 1:
				_failures.append("bot %d holders %d" % [bot_id, int(info["model_holders"])])
		if screenshots.is_empty():
			_failures.append("no screenshot")
		if host_changed_usec == 0:
			_failures.append("host_changed never seen")

	_results["failures"] = _failures
	_results["ok"] = _failures.is_empty()
	print("SIDE_SKIN_NET_RESULT=%s role=%s failures=%s" % [
		"PASS" if _failures.is_empty() else "FAIL", role, str(_failures),
	])


func _capture_skinned_bot(shot_tag: String) -> void:
	if game == null:
		return
	var target: Node3D = null
	var target_id := 0
	var target_skin := 0
	var candidates: Array = []
	var bots: Dictionary = game.get("network_bots")
	for bot_id in bots.keys():
		var bot = bots.get(bot_id)
		if bot == null or not is_instance_valid(bot):
			continue
		var skin := int(bot.get("bot_skin_id"))
		if skin > 0:
			candidates.append({
				"node": bot, "id": int(bot_id), "skin": skin,
				"alive": not bool(bot.get("dead")),
			})
	var remotes: Dictionary = game.get("remote_players")
	for bot_id in remotes.keys():
		var remote = remotes.get(bot_id)
		if remote == null or not is_instance_valid(remote):
			continue
		var skin := int(remote.get("skin_id"))
		if skin > 0:
			candidates.append({
				"node": remote, "id": int(bot_id), "skin": skin,
				"alive": not bool(remote.get("dead")),
			})
	var chosen: Dictionary = {}
	for want_alive in [true, false]:
		for candidate in candidates:
			if want_alive and not bool(candidate["alive"]):
				continue
			chosen = candidate
			break
		if not chosen.is_empty():
			break
	if chosen.is_empty():
		print("SIDE_SKIN_NET shot skipped role=%s tag=%s: no skinned bot" % [role, shot_tag])
		return
	target = chosen["node"] as Node3D
	target_id = int(chosen["id"])
	target_skin = int(chosen["skin"])

	var had_occluded = bool(target.get("occluded_from_player"))
	target.set("occluded_from_player", false)
	if target.get("bush_hidden") != null:
		target.set("bush_hidden", false)
	if target.get("in_bush") != null:
		target.set("in_bush", false)
	if target.has_method("_refresh_visibility"):
		target.call("_refresh_visibility")

	if screenshot_camera == null:
		screenshot_camera = Camera3D.new()
		screenshot_camera.name = "SideSkinShotCamera"
		screenshot_camera.fov = 30.0
		screenshot_camera.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(screenshot_camera)
	get_tree().paused = true
	var forward := Vector3(0.0, 0.0, -1.0).rotated(Vector3.UP, target.rotation.y)
	for side in ["front", "back"]:
		var sign := 1.0 if side == "front" else -1.0
		screenshot_camera.global_position = target.global_position + forward * 5.2 * sign + Vector3(0.0, 1.9, 0.0)
		screenshot_camera.look_at(target.global_position + Vector3(0.0, 1.15, 0.0), Vector3.UP)
		screenshot_camera.current = true
		await get_tree().process_frame
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		var file_name := "net_%s_%s_bot%d_skin%d_%s.png" % [tag, role, target_id, target_skin, side]
		image.save_png(ProjectSettings.globalize_path(OUT_DIR + "/" + file_name))
		screenshots.append({
			"file": file_name, "bot_id": target_id, "skin_id": target_skin, "side": side,
			"size": [image.get_width(), image.get_height()],
		})
		print("SIDE_SKIN_NET shot role=%s tag=%s bot=%d skin=%d side=%s file=%s" % [
			role, shot_tag, target_id, target_skin, side, file_name,
		])
	get_tree().paused = false
	target.set("occluded_from_player", had_occluded)
	var game_camera = game.get("camera")
	if game_camera is Camera3D and is_instance_valid(game_camera):
		(game_camera as Camera3D).current = true


func _on_match_started(_room_id: int, _host_id: int, _players: Array) -> void:
	if match_started_usec == 0:
		match_started_usec = Time.get_ticks_usec()


func _on_host_changed(_new_host_id: int) -> void:
	if live_usec == 0:
		return
	host_changed_usec = Time.get_ticks_usec()
	print("SIDE_SKIN_NET host_changed role=%s live+%dms host_now=%s" % [
		role, int(float(host_changed_usec - live_usec) / 1000.0), str(NetworkManager.is_host),
	])
