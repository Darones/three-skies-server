extends SceneTree

## Static check that the assets a showcase bot needs are part of the lobby
## warmup, so the first skinned bot in the match never compiles textures or
## shaders in front of a player:
##   * SkinCatalog models 4 (skeleton warrior) and 6 (skeleton rogue) - and
##     every other catalog skin - are in WarmupFlow._hero_scene_paths();
##   * the KayKit weapon meshes the skins ship are in WarmupFlow.PROP_SCENES.
##
##   godot_console --headless --path . --script tools/bot_skin_warmup_check.gd

const SKIN_CATALOG := preload("res://scripts/skin_catalog.gd")
const WARMUP_FLOW := preload("res://scripts/warmup_flow.gd")
const WEAPON_CATALOG := preload("res://scripts/weapon_catalog.gd")
const REMOTE_WARM_BODIES := preload("res://scripts/remote_warm_bodies.gd")

# Meshes the two showcase bots render (see the imported character.tscn files).
const BOT_WEAPON_MESHES := [
	"res://art/generated/kaykit_weapons/blade.res",
	"res://art/generated/kaykit_weapons/shield_large_a.res",
	"res://art/generated/kaykit_weapons/crossbow.res",
]


func _init() -> void:
	var failures: Array[String] = []
	var flow := WARMUP_FLOW.new()
	if flow == null:
		failures.append("WarmupFlow did not instantiate")
		_finish(failures, {})
		return
	var hero_paths: Array = flow.call("_hero_scene_paths")
	var constants: Dictionary = flow.get_script().get_script_constant_map()
	flow.free()

	var props: Array = constants.get("PROP_SCENES", [])

	for skin_id in [4, 6]:
		var item: Dictionary = SKIN_CATALOG.get_item(skin_id)
		var model := String(item.get("model", ""))
		if model.is_empty():
			failures.append("skin %d has no model" % skin_id)
			continue
		if not hero_paths.has(model):
			failures.append("skin %d model missing from warmup: %s" % [skin_id, model])
		if not ResourceLoader.exists(model):
			failures.append("skin %d model does not exist: %s" % [skin_id, model])
		if not bool(item.get("native_weapon", false)):
			failures.append("skin %d is not a native-weapon skin" % skin_id)

	for mesh_path in BOT_WEAPON_MESHES:
		if not props.has(mesh_path):
			failures.append("weapon mesh missing from PROP_SCENES: %s" % mesh_path)
		if not ResourceLoader.exists(mesh_path):
			failures.append("weapon mesh does not exist: %s" % mesh_path)

	# Every catalogue skin is warmed, so a player's own skin also never links in
	# the middle of a fight (the brief only needs 4/6, the flow already does all;
	# WARDROBE_ORDER, because the free Dark defaults 5/6/7 are the roster's half).
	for skin_id in SKIN_CATALOG.WARDROBE_ORDER:
		var model := String((SKIN_CATALOG.get_item(int(skin_id)) as Dictionary).get("model", ""))
		if not model.is_empty() and not hero_paths.has(model):
			failures.append("catalogue skin %d model missing from warmup: %s" % [int(skin_id), model])

	var report := {
		"hero_paths": hero_paths.size(),
		"props": props.size(),
		"bot_skins": [4, 6],
		"weapon_meshes": BOT_WEAPON_MESHES,
	}
	# The match scene draws every skin a roster can show as a RemotePlayer puppet
	# in the real world (scripts/remote_warm_bodies.gd). A skin missing there
	# links its body/gear on the guest's first fight frame.
	var bodies: Array = REMOTE_WARM_BODIES.BODIES
	var worn: Array[int] = []
	for body in bodies:
		if not body is Dictionary:
			continue
		var skin_id := int(body.get("skin", 0))
		worn.append(skin_id)
		if skin_id <= 0:
			continue
		var item: Dictionary = SKIN_CATALOG.get_item(skin_id)
		if item.is_empty():
			failures.append("remote warm skin %d is not in the catalogue" % skin_id)
			continue
		if int(item.get("class", -1)) != int(body.get("cls", -2)):
			failures.append("remote warm skin %d is on class %d" % [skin_id, int(body.get("cls", -2))])
		for slot in ["weapon", "shield"]:
			var gear_id := int(body.get(slot, 0))
			if gear_id <= 0:
				continue
			if WEAPON_CATALOG.get_item(gear_id).is_empty():
				failures.append("remote warm skin %d has unknown %s %d" % [skin_id, slot, gear_id])
			elif not WEAPON_CATALOG.fits_skin(gear_id, skin_id):
				failures.append("remote warm skin %d cannot wear %s %d" % [skin_id, slot, gear_id])
	for skin_id in SKIN_CATALOG.WARDROBE_ORDER:
		if not worn.has(int(skin_id)):
			failures.append("skin %d has no RemotePlayer warm body" % int(skin_id))
	report["remote_bodies"] = bodies.size()
	report["remote_skins"] = worn
	_finish(failures, report)


func _finish(failures: Array[String], report: Dictionary) -> void:
	if failures.is_empty():
		print("BOT_SKIN_WARMUP_OK ", JSON.stringify(report))
		quit(0)
	else:
		print("BOT_SKIN_WARMUP_FAIL ", JSON.stringify(failures))
		quit(1)
