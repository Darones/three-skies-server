extends Node3D

# Numeric death-animation probe (headless safe: no frame_post_draw await).
# Local hero: _die() must leave anim_player on Death_A, playing, model visible
# for at least 0.5 s, and the skeleton pose must really move (clip applied).
# RemotePlayer: apply_network_death() must do the same and stay visible.

const REMOTE_SCRIPT := preload("res://scripts/remote_player.gd")

var game: Node = null
var failures := 0
var _skel: Skeleton3D = null
var _bone := -1


func _check(label: String, ok: bool, detail: String) -> void:
	if ok:
		print("  ok   %s  %s" % [label, detail])
	else:
		failures += 1
		print("  FAIL %s  %s" % [label, detail])


func _anim_state(anim: AnimationPlayer) -> String:
	if anim == null:
		return "anim_player=<null>"
	return "clip=%s playing=%s pos=%.3f len=%.3f" % [
		anim.current_animation, str(anim.is_playing()),
		anim.current_animation_position, anim.current_animation_length,
	]


func _find_skeleton(root: Node) -> Skeleton3D:
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var current: Node = stack.pop_back()
		if current is Skeleton3D:
			return current as Skeleton3D
		for child in current.get_children():
			stack.append(child)
	return null


func _bone_y(skel: Skeleton3D, index: int) -> float:
	if skel == null or index < 0:
		return -999.0
	return (skel.global_transform * skel.get_bone_global_pose(index)).origin.y


## Bone that moves the most during the clip: proves the tracks are applied, not
## just the animation clock.
func _pick_moving_bone(skel: Skeleton3D, samples: Array) -> int:
	var best := -1
	var best_delta := 0.0
	for index in skel.get_bone_count():
		var values: Array[float] = []
		for sample in samples:
			values.append((sample as Array)[index] if index < (sample as Array).size() else 0.0)
		var delta := 0.0
		for i in range(1, values.size()):
			delta = maxf(delta, absf(values[i] - values[0]))
		if delta > best_delta:
			best_delta = delta
			best = index
	return best


func _snapshot(skel: Skeleton3D) -> Array:
	var out: Array = []
	if skel == null:
		return out
	for index in skel.get_bone_count():
		out.append((skel.global_transform * skel.get_bone_global_pose(index)).origin.y)
	return out


func _ready() -> void:
	game = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	add_child(game)
	for i in 12:
		await get_tree().process_frame
	game.call("start_match", HeroUnit.Cls.WARRIOR, 0)
	for i in 10:
		await get_tree().process_frame
	var player = game.get("player")
	if player == null:
		print("DEATH_ANIM_RESULT=FAIL no player")
		get_tree().quit(1)
		return

	var anim: AnimationPlayer = player.get("anim_player")
	_skel = _find_skeleton(player)
	print("[DEATH_PROBE] local BEFORE %s visual=%s skeleton=%s bones=%d" % [
		_anim_state(anim), str(player.get("visual").visible),
		str(_skel != null), (_skel.get_bone_count() if _skel != null else 0)])
	if anim != null:
		print("[DEATH_PROBE] anim root_node=%s resolves=%s" % [
			str(anim.root_node), str(anim.get_node_or_null(anim.root_node) != null)])

	var before := _snapshot(_skel)
	var t0 := Time.get_ticks_msec()
	# Death must win over an active stun and an attack swing: those states used
	# to own the AnimationPlayer and could swallow the death clip.
	player.call("stun", 5.0)
	player.call("_play_anim", "attack", true)
	await get_tree().process_frame
	player.call("_die")
	await get_tree().process_frame
	var after_1 := _snapshot(_skel)
	print("[DEATH_PROBE] local +1 frame %s visual=%s dead=%s" % [
		_anim_state(anim), str(player.get("visual").visible), str(player.get("dead"))])
	_check("local clip is Death_A", anim != null and anim.current_animation == "Death_A",
		"clip=%s" % (anim.current_animation if anim != null else "<null>"))
	_check("local anim playing", anim != null and anim.is_playing(), _anim_state(anim))
	_check("local visual visible at t=0", player.get("visual").visible,
		"visible=%s" % str(player.get("visual").visible))

	await get_tree().create_timer(0.5).timeout
	var after_half := _snapshot(_skel)
	print("[DEATH_PROBE] local +0.5s %s visual=%s dt=%dms" % [
		_anim_state(anim), str(player.get("visual").visible), Time.get_ticks_msec() - t0])
	_check("local visible at 0.5 s", player.get("visual").visible,
		"visible=%s" % str(player.get("visual").visible))
	_check("local clip advanced", anim != null and anim.current_animation_position > 0.05,
		"pos=%.3f" % (anim.current_animation_position if anim != null else -1.0))
	var moved := 0.0
	var moved_bone := -1
	var count := mini(mini(before.size(), after_1.size()), after_half.size())
	for index in count:
		var delta := maxf(absf(after_1[index] - before[index]), absf(after_half[index] - before[index]))
		if delta > moved:
			moved = delta
			moved_bone = index
	var bone_name := ""
	if _skel != null and moved_bone >= 0:
		bone_name = _skel.get_bone_name(moved_bone)
	_check("local skeleton pose moved", moved > 0.02,
		"bone=%s delta=%.3f m" % [bone_name, moved])

	# The 1 Hz server sync that was in flight when the death packet landed still
	# says alive=true. It must not respawn the hero mid-fall.
	player.call("apply_network_sync", player.get("max_health"), player.get("max_health"), true)
	await get_tree().process_frame
	print("[DEATH_PROBE] local after stale alive=true sync %s dead=%s" % [
		_anim_state(anim), str(player.get("dead"))])
	_check("stale alive=true sync keeps the hero dead",
		bool(player.get("dead")) and anim != null and anim.current_animation == "Death_A",
		"dead=%s clip=%s" % [str(player.get("dead")), anim.current_animation if anim != null else "<null>"])

	await get_tree().create_timer(1.0).timeout
	print("[DEATH_PROBE] local +1.5s %s visual=%s dead=%s" % [
		_anim_state(anim), str(player.get("visual").visible), str(player.get("dead"))])
	_check("local pose hold visible at 1.5 s", player.get("visual").visible,
		"visible=%s" % str(player.get("visual").visible))

	await get_tree().create_timer(0.8).timeout
	print("[DEATH_PROBE] local +2.3s visual=%s dead=%s" % [
		str(player.get("visual").visible), str(player.get("dead"))])
	_check("local corpse hidden after the hold", not player.get("visual").visible,
		"visible=%s" % str(player.get("visual").visible))

	# A real respawn after the lock must still work.
	player.call("apply_network_sync", player.get("max_health"), player.get("max_health"), true)
	await get_tree().process_frame
	print("[DEATH_PROBE] local after respawn sync dead=%s visual=%s" % [
		str(player.get("dead")), str(player.get("visual").visible)])
	_check("respawn after the lock restores the body",
		not bool(player.get("dead")) and player.get("visual").visible,
		"dead=%s visible=%s" % [str(player.get("dead")), str(player.get("visual").visible)])

	# ---- RemotePlayer (what a guest sees for the host and vice versa) ----
	var remote_root := Node3D.new()
	remote_root.name = "ProbeRemoteRoot"
	add_child(remote_root)
	var remote = REMOTE_SCRIPT.new()
	remote_root.add_child(remote)
	remote.game = game
	remote.setup(77, {
		"name": "Guest", "class": 0, "class_known": true, "team": 1,
		"hp": 1000.0, "max_hp": 1000.0, "alive": true,
	})
	for i in 4:
		await get_tree().process_frame
	var r_anim: AnimationPlayer = remote.get("_animation_player")
	var r_model: Node3D = remote.get("_model_root")
	var r_skel := _find_skeleton(remote)
	var r_before := _snapshot(r_skel)
	print("[DEATH_PROBE] remote BEFORE %s model_visible=%s skeleton=%s" % [
		_anim_state(r_anim), str(r_model != null and r_model.visible), str(r_skel != null)])
	var r0 := Time.get_ticks_msec()
	# Real network path: the same handler the NetworkManager signal calls.
	var remote_map: Dictionary = game.get("remote_players")
	remote_map[77] = remote
	game.call("_on_remote_death_received", 77, 1)
	await get_tree().process_frame
	print("[DEATH_PROBE] remote +1 frame %s model_visible=%s node_visible=%s dead=%s" % [
		_anim_state(r_anim), str(r_model != null and r_model.visible),
		str(remote.visible), str(remote.get("dead"))])
	_check("remote clip is Death_A", r_anim != null and r_anim.current_animation == "Death_A",
		"clip=%s" % (r_anim.current_animation if r_anim != null else "<null>"))
	_check("remote anim playing", r_anim != null and r_anim.is_playing(), _anim_state(r_anim))
	_check("remote model visible at t=0", r_model != null and r_model.visible,
		"model_visible=%s" % str(r_model != null and r_model.visible))

	await get_tree().create_timer(0.5).timeout
	var r_half := _snapshot(r_skel)
	print("[DEATH_PROBE] remote +0.5s %s model_visible=%s dt=%dms" % [
		_anim_state(r_anim), str(r_model != null and r_model.visible),
		Time.get_ticks_msec() - r0])
	_check("remote model visible at 0.5 s", r_model != null and r_model.visible,
		"model_visible=%s" % str(r_model != null and r_model.visible))
	var r_moved := 0.0
	var r_bone := -1
	var r_count := mini(r_before.size(), r_half.size())
	for index in r_count:
		var delta := absf(r_half[index] - r_before[index])
		if delta > r_moved:
			r_moved = delta
			r_bone = index
	_check("remote skeleton pose moved", r_moved > 0.02,
		"bone=%s delta=%.3f m" % [(_skel.get_bone_name(r_bone) if r_skel != null and r_bone >= 0 else ""), r_moved])

	await get_tree().create_timer(2.6).timeout
	print("[DEATH_PROBE] remote +3.1s %s model_visible=%s dead=%s" % [
		_anim_state(r_anim), str(r_model != null and r_model.visible), str(remote.get("dead"))])
	_check("remote corpse hidden after the hold", r_model != null and not r_model.visible,
		"model_visible=%s" % str(r_model != null and r_model.visible))

	# A respawn packet must bring the puppet back, body and idle clip included.
	game.call("_on_remote_respawn_received", 77, Vector3(0.0, 0.76, 0.0), 0.0)
	await get_tree().process_frame
	print("[DEATH_PROBE] remote after respawn %s model_visible=%s dead=%s" % [
		_anim_state(r_anim), str(r_model != null and r_model.visible), str(remote.get("dead"))])
	_check("remote respawn restores the body",
		not bool(remote.get("dead")) and r_model != null and r_model.visible
		and r_anim != null and r_anim.current_animation == "Idle",
		"dead=%s model_visible=%s clip=%s" % [
			str(remote.get("dead")), str(r_model != null and r_model.visible),
			r_anim.current_animation if r_anim != null else "<null>"])

	print("DEATH_ANIM_FAILURES=%d" % failures)
	print("DEATH_ANIM_RESULT=%s" % ("PASS" if failures == 0 else "FAIL"))
	get_tree().quit(0 if failures == 0 else 1)
