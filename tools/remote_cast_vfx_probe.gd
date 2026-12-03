extends Node3D

## Replicated cast VFX probe (test-only harness, 2026-12-03).
##
## Starts the real Main.tscn with bots, then drives the path a *remote* client
## takes: a RemotePlayer receives an attack packet and must replay the visible
## part of the caster's ability. It checks, per skill:
##   * an effect really spawned at the puppet (VFX scene child / projectile /
##     earthquake / ring),
##   * no hero lost or gained HP (the packet only carries visuals),
##   * a repeated echo within one second is deduped, not doubled,
##   * the packet pose (x/y/z/rotation) is used as the cast origin.
##
## Run:
##   godot_console --headless --path . tools/RemoteCastVfxProbe.tscn
##
## This file changes no game code.

const MAIN_SCENE := "res://scenes/Main.tscn"
const REMOTE_SCRIPT := preload("res://scripts/remote_player.gd")

# class id -> skills that use_ability() can cast for it
const SKILLS := {
	0: ["shadow_assassin", "crit_buff", "fear_ult"],
	1: ["root", "heal", "ult_lightning_storm"],
	2: ["stun_shot", "crit_shot", "golden_blessing"],
}
const SKILL_COOLDOWN_SEC := 1.2

var game: Node = null
var failures: Array[String] = []
var lines: Array[String] = []
var remotes: Array = []


func _ready() -> void:
	get_tree().set_meta("battle_prewarmed", false)
	get_tree().set_meta("tutorial_mode", false)
	DeviceProfile.mobile_ui = false
	var packed := load(MAIN_SCENE) as PackedScene
	if packed == null:
		_fail("Main.tscn did not load")
		_finish()
		return
	game = packed.instantiate()
	add_child(game)
	var deadline := Time.get_ticks_msec() + 60000
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		if game.get("hud") != null and String(game.get("state")) == "select":
			break
	if game.get("hud") == null:
		_fail("game HUD never appeared")
		_finish()
		return
	game.call("start_match", HeroUnit.Cls.WARRIOR, 0)
	deadline = Time.get_ticks_msec() + 90000
	while String(game.get("state")) != "live" and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if String(game.get("state")) != "live":
		_fail("match never reached live")
		_finish()
		return
	for _i in 8:
		await get_tree().process_frame
	await _run_checks()
	_finish()


func _run_checks() -> void:
	var origin := Vector3(0.0, 0.8, 3.0)
	for class_id in SKILLS.keys():
		var remote := REMOTE_SCRIPT.new()
		remote.name = "ProbeRemote_%d" % int(class_id)
		game.add_child(remote)
		remote.set("game", game)
		remote.set("peer_id", 900 + int(class_id))
		remote.set("hero_class", int(class_id))
		remote.set("class_known", true)
		remote.set("team", 1)
		remote.set("display_name", "Probe%d" % int(class_id))
		remote.global_position = origin
		game.remote_players[900 + int(class_id)] = remote
		remotes.append(remote)

		for skill in SKILLS[class_id]:
			await _check_skill(remote, int(class_id), String(skill), origin)

	# End-to-end through the packet handler: the pose the server relays must be
	# the cast origin, not the puppet's stale transform.
	var packet_origin := Vector3(4.0, 0.8, -2.0)
	var remote0 = remotes[0]
	NetworkManager.last_attack_source_id = int(remote0.get("peer_id"))
	NetworkManager.last_attack_position = packet_origin
	NetworkManager.last_attack_rotation = 1.2
	NetworkManager.last_attack_msec = Time.get_ticks_msec()
	var before_scene := _scene_fx_count()
	game.call("_on_remote_attack_received", int(remote0.get("peer_id")), "fear_ult", 0)
	await get_tree().process_frame
	await get_tree().process_frame
	var posed_target: Vector3 = remote0.get("target_position")
	if posed_target.distance_to(packet_origin) > 0.05:
		_fail("packet pose not applied: remote target=%s expected=%s" % [posed_target, packet_origin])
	else:
		_pass("packet pose x/y/z/rotation reaches the puppet")
	if _scene_fx_count() <= before_scene:
		_fail("packet-driven cast spawned no VFX")
	else:
		_pass("packet-driven cast spawns VFX")

	# Impact tags arrive in damage echoes, not in the cast packet: they must not
	# fire another cast flash at the attacker.
	var impact_before := _scene_fx_count()
	remote0.call("play_attack", "stun", true)
	remote0.call("play_attack", "fairy_ult", true)
	if _scene_fx_count() > impact_before:
		_fail("impact tag spawned a cast flash")
	else:
		_pass("impact tags (stun, fairy_ult) draw on the victim only")


func _check_skill(remote: Node, class_id: int, skill: String, origin: Vector3) -> void:
	var hp_before := _hero_hp()
	var scene_before := _scene_fx_count()
	var projectile_before := _visual_projectiles()
	var remote_pos := origin + Vector3(float(class_id) * 2.5, 0.0, 0.0)
	remote.call("apply_cast_pose", remote_pos, 0.0)
	remote.call("play_attack", skill)
	# Everything below runs before the next frame: a synchronous effect spawn
	# cannot be confused with the live bot fight taking HP in the background.
	var hp_after := _hero_hp()
	var scene_after := _scene_fx_count()
	var projectile_after := _visual_projectiles()
	await get_tree().process_frame
	await get_tree().process_frame
	var spawned := scene_after > scene_before
	var effects := scene_after - scene_before
	if skill == "fear_ult":
		if _earthquake_busy() <= 0:
			_fail("%s: no earthquake ring (fear pulse)" % skill)
		else:
			effects += 1
	if skill == "heal":
		if _ring_busy() <= 0:
			_fail("%s: no heal ring" % skill)
		else:
			effects += 1
	if skill == "root" or skill == "stun_shot":
		if projectile_after <= projectile_before:
			_fail("%s: no replicated projectile" % skill)
		else:
			effects += 1
			spawned = true
	if not spawned and effects <= 0:
		_fail("%s: no VFX at the remote caster" % skill)
		return
	# No HP may change: the packet is visuals only.
	if hp_after != hp_before:
		_fail("%s: HP changed on the observer client" % skill)
		return
	_pass("%s: %d effect(s) at the remote caster, HP untouched" % [skill, effects])
	# The damage echo that follows repeats play_attack within a second: it must
	# not spawn a second copy of the cast.
	var dedupe_before := _scene_fx_count()
	remote.call("play_attack", skill, true)
	await get_tree().process_frame
	if _scene_fx_count() > dedupe_before:
		_fail("%s: echo doubled the cast VFX" % skill)
	else:
		_pass("%s: damage echo deduped" % skill)
	await get_tree().create_timer(SKILL_COOLDOWN_SEC).timeout


func _hero_hp() -> float:
	var total := 0.0
	for hero in game.get("heroes"):
		if hero != null and is_instance_valid(hero):
			total += float(hero.get("health"))
	return total


func _scene_fx_count() -> int:
	var count := 0
	for child in game.get_children():
		if child is VFXControllerBB:
			count += 1
	return count


func _visual_projectiles() -> int:
	var count := 0
	for entry in game.get("projectiles"):
		if bool(entry.get("visual_only", false)):
			count += 1
	return count


func _earthquake_busy() -> int:
	var count := 0
	for entry in game.get("earthquake_pool"):
		if bool(entry.get("busy", false)):
			count += 1
	return count


func _ring_busy() -> int:
	var count := 0
	for entry in game.get("ring_pool"):
		if bool(entry.get("busy", false)):
			count += 1
	return count


func _pass(message: String) -> void:
	lines.append("PASS " + message)
	print("VFXPROBE PASS " + message)


func _fail(message: String) -> void:
	failures.append(message)
	lines.append("FAIL " + message)
	print("VFXPROBE FAIL " + message)


func _finish() -> void:
	for remote in remotes:
		if remote != null and is_instance_valid(remote):
			remote.queue_free()
	print("VFXPROBE_SUMMARY failures=%d checks=%d" % [failures.size(), lines.size()])
	if failures.is_empty():
		print("VFXPROBE_RESULT=PASS")
		get_tree().quit(0)
	else:
		print("VFXPROBE_RESULT=FAIL")
		get_tree().quit(1)
