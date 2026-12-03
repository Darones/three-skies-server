extends Node3D

## DIAGNOSTIC ONLY (2026-12-02). Reproduces the "bots stand at zero goal" bug
## offline: one AFK player + five AI heroes, no network.
##
##   godot_console --headless --path . tools/BotStallProbe.tscn -- \
##     --seconds=100 --class=0
##
## Prints, per bot: goal, goal kind (zero / enemy / coin / shell / crystal /
## base / wander), distance to the goal, nearest attackable enemy, whether a
## coin/shard/shell is available, movement over the last 2 s and a
## [STALLPROBE] line whenever a live bot has no target and no movement.

const MAIN_SCENE := "res://scenes/Main.tscn"
const SAMPLE_SECONDS := 0.5
const STALL_WINDOW_SECONDS := 2.0
const MOVE_EPSILON := 0.05

var game: Node = null
var run_seconds := 100.0
var player_class := 0
var afk_immediately := true

var heroes: Array = []
var stats: Dictionary = {}          # instance_id -> stats
var live_usec := 0
var sample_timer := 0.0
var last_anim: Dictionary = {}
var started_usec := 0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seconds="):
			run_seconds = maxf(10.0, float(arg.trim_prefix("--seconds=")))
		elif arg.begins_with("--class="):
			player_class = clampi(int(arg.trim_prefix("--class=")), 0, 2)
		elif arg.begins_with("--afk-immediately="):
			afk_immediately = arg.trim_prefix("--afk-immediately=") != "0"
	for _i in 3:
		await get_tree().process_frame
	await _run()


func _run() -> void:
	var packed := load(MAIN_SCENE) as PackedScene
	if packed == null:
		print("STALLPROBE: cannot load Main.tscn")
		get_tree().quit(2)
		return
	game = packed.instantiate()
	add_child(game)
	for _i in 12:
		await get_tree().process_frame
	if not game.has_method("start_match"):
		print("STALLPROBE: no start_match")
		get_tree().quit(3)
		return
	game.call("start_match", player_class, 0)
	var live_deadline := Time.get_ticks_msec() + 40_000
	while String(game.get("state")) != "live" and Time.get_ticks_msec() < live_deadline:
		await get_tree().process_frame
	if String(game.get("state")) != "live":
		print("STALLPROBE: never live, state=", game.get("state"))
		get_tree().quit(4)
		return
	live_usec = Time.get_ticks_msec()
	started_usec = live_usec
	# Keep the match alive: the real ResultsScreen replaces the whole scene and
	# would free this probe before it can report.
	game.set("match_time", 99999.0)
	heroes = game.get("heroes")
	var player: Node = game.get("player")
	if player != null and afk_immediately and player.has_method("_set_afk"):
		player.call("_set_afk", true)
	for h in heroes:
		stats[h.get_instance_id()] = {
			"name": String(h.get("display_name")),
			"team": int(h.get("team")),
			"is_player": bool(h.get("is_player")),
			"class": int(h.get("hero_class")),
			"moved": 0.0,
			"last_pos": h.global_position,
			"history": [],           # [{t, pos}] newest last, 2 s window
			"zero_goal_samples": 0,
			"no_goal_samples": 0,
			"target_samples": 0,
			"dead_samples": 0,
			"stalls": 0,
			"attacks": 0,
			"last_stall_print": -99.0,
			"goal_kinds": {},
		}
		last_anim[h.get_instance_id()] = 0.0
	print("STALLPROBE_START difficulty=%s heroes=%d afk_immediately=%s" % [
		String(game.get("bot_difficulty")), heroes.size(), str(afk_immediately),
	])
	while Time.get_ticks_msec() - started_usec < int(run_seconds * 1000.0):
		if not is_inside_tree() or game == null or not is_instance_valid(game):
			break
		game.set("match_time", 99999.0)
		await get_tree().physics_frame
		_track_step()
		sample_timer += get_physics_process_delta_time()
		if sample_timer >= SAMPLE_SECONDS:
			sample_timer = 0.0
			_sample()
	_report()
	get_tree().quit(0)


func _track_step() -> void:
	if not is_inside_tree():
		return
	var t := _now()
	for h in heroes:
		if h == null or not is_instance_valid(h) or not h.is_inside_tree():
			continue
		var id: int = h.get_instance_id()
		if not stats.has(id):
			continue
		var st: Dictionary = stats[id]
		var pos: Vector3 = h.global_position
		var delta: float = pos.distance_to(st["last_pos"])
		if delta > MOVE_EPSILON:
			st["moved"] = float(st["moved"]) + delta
		st["last_pos"] = pos
		var history: Array = st["history"]
		history.append({"t": t, "pos": pos})
		while history.size() > 0 and t - float(history[0]["t"]) > STALL_WINDOW_SECONDS:
			history.pop_front()
		var now_anim := float(h.get("attack_anim_time"))
		var prev_anim := float(last_anim.get(id, 0.0))
		last_anim[id] = now_anim
		if now_anim > 0.02 and prev_anim <= 0.02:
			st["attacks"] = int(st["attacks"]) + 1


func _sample() -> void:
	var t := _now()
	for h in heroes:
		if h == null or not is_instance_valid(h):
			continue
		var id: int = h.get_instance_id()
		if not stats.has(id):
			continue
		var st: Dictionary = stats[id]
		if bool(h.get("dead")):
			st["dead_samples"] = int(st["dead_samples"]) + 1
			continue
		var goal: Vector3 = h.get("ai_goal")
		var target: Variant = h.get("ai_attack_target")
		var valid_target := target != null and is_instance_valid(target) and not bool(target.get("dead"))
		if valid_target:
			st["target_samples"] = int(st["target_samples"]) + 1
		var goal_kind := _goal_kind(h, goal, target)
		var kinds: Dictionary = st["goal_kinds"]
		kinds[goal_kind] = int(kinds.get(goal_kind, 0)) + 1
		if goal.length_squared() < 0.0001:
			st["zero_goal_samples"] = int(st["zero_goal_samples"]) + 1
		if not valid_target and goal.length_squared() < 0.0001:
			st["no_goal_samples"] = int(st["no_goal_samples"]) + 1
		var flat_goal := Vector3(goal.x, 0.0, goal.z)
		var flat_pos := Vector3(h.global_position.x, 0.0, h.global_position.z)
		var to_goal := flat_goal.distance_to(flat_pos)
		var moved_2s := _moved_in_window(st, t)
		var near_attackable: Variant = h.call("_nearest_attackable", h.global_position, 34.0, false)
		var near_dist := -1.0
		if near_attackable != null and is_instance_valid(near_attackable):
			near_dist = h.global_position.distance_to((near_attackable as Node3D).global_position)
		var coin: Variant = game.call("nearest_gold_coin", h.global_position, 14.0)
		var crystal_node: Variant = game.get("crystal_node")
		var shell: Variant = game.get("shell")
		var carrying := bool(h.get("carrying"))
		var retreating := bool(h.get("ai_retreating"))
		var regrouping := bool(h.get("ai_regrouping"))
		var at_base := bool(h.call("_is_at_own_base"))
		var base_goal: Vector3 = h.call("_base_position")
		var holding_on_base := at_base and goal.distance_to(base_goal) < 3.0
		var intentional_stop := not carrying and (regrouping or (retreating and at_base) or holding_on_base)
		if intentional_stop:
			# A deliberate stop resets the freeze window: the bot was healing or
			# regrouping, and the 2 s that follow it are not a "no plan" stall.
			st["last_intentional_t"] = t
		var intentional_recent := t - float(st.get("last_intentional_t", -99.0)) < STALL_WINDOW_SECONDS
		var coin_s := "coin" if coin != null else "-"
		if not valid_target and not intentional_stop and not intentional_recent and moved_2s < STALL_WINDOW_SECONDS * MOVE_EPSILON and t - float(st["last_stall_print"]) >= 2.0:
			st["last_stall_print"] = t
			st["stalls"] = int(st["stalls"]) + 1
			print("[STALLPROBE] t=%.0f %s team=%d goal=(%.1f, %.1f) kind=%s to_goal=%.1f moved2s=%.2f target=none retreat=%s carry=%s crystal=%s shell=%s %s near_attackable=%.1f" % [
				t, String(st["name"]), int(st["team"]), goal.x, goal.z, goal_kind, to_goal, moved_2s,
				str(retreating), str(carrying), String(game.get("crystal_state")),
				str(shell != null and is_instance_valid(shell) and bool(shell.get("alive"))), coin_s, near_dist,
			])
		print("[SAMPLE] t=%.0f %s team=%d dead=0 goal=(%.1f, %.1f) kind=%s to_goal=%.1f moved2s=%.2f target=%s near_attackable=%.1f crystal=%s %s" % [
			t, String(st["name"]), int(st["team"]), goal.x, goal.z, goal_kind, to_goal, moved_2s,
			String(target.get("display_name")) if valid_target else "none", near_dist,
			String(game.get("crystal_state")), coin_s,
		])


func _goal_kind(h: Node, goal: Vector3, target: Variant) -> String:
	if bool(h.get("carrying")):
		return "base_carry"
	if bool(h.get("ai_retreating")):
		return "retreat"
	var flat_goal := Vector3(goal.x, 0.0, goal.z)
	if flat_goal.length_squared() < 0.0001:
		return "zero"
	if target != null and is_instance_valid(target):
		var tp: Vector3 = (target as Node3D).global_position
		if flat_goal.distance_to(Vector3(tp.x, 0.0, tp.z)) < 5.5:
			return "enemy"
	var coins: Array = game.get("gold_coins")
	for coin in coins:
		if coin == null or not is_instance_valid(coin):
			continue
		var cp: Vector3 = (coin as Node3D).global_position
		if flat_goal.distance_to(Vector3(cp.x, 0.0, cp.z)) < 1.5:
			return "coin"
	var crystal: Variant = game.get("crystal_node")
	if crystal != null and is_instance_valid(crystal):
		var cp: Vector3 = (crystal as Node3D).global_position
		if flat_goal.distance_to(Vector3(cp.x, 0.0, cp.z)) < 4.0:
			return "crystal"
	var shell: Variant = game.get("shell")
	if shell != null and is_instance_valid(shell):
		var sp: Vector3 = (shell as Node3D).global_position
		if flat_goal.distance_to(Vector3(sp.x, 0.0, sp.z)) < 6.0:
			return "shell"
	if target != null and is_instance_valid(target):
		return "enemy_far"
	var base_z := 28.0 if int(h.get("team")) == 0 else -28.0
	if Vector2(goal.x, goal.z - base_z).length() < 8.0:
		return "base"
	if flat_goal.length() < 12.0:
		return "center"
	return "wander"


func _moved_in_window(st: Dictionary, t: float) -> float:
	var history: Array = st["history"]
	if history.is_empty():
		return 0.0
	var oldest: Vector3 = history[0]["pos"]
	var newest: Vector3 = history[history.size() - 1]["pos"]
	if t - float(history[0]["t"]) < STALL_WINDOW_SECONDS * 0.75:
		return 999.0
	return Vector2(newest.x - oldest.x, newest.z - oldest.z).length()


func _report() -> void:
	var seconds := _now()
	print("STALLPROBE_SUMMARY seconds=%.1f" % seconds)
	for id in stats.keys():
		var st: Dictionary = stats[id]
		var samples: Dictionary = st["goal_kinds"]
		print("STALLPROBE_BOT name=%s team=%d player=%s class=%d moved=%.1fm attacks=%d zero_goal=%d no_goal=%d target_samples=%d dead=%d stalls=%d goals=%s" % [
			String(st["name"]), int(st["team"]), str(st["is_player"]), int(st["class"]),
			float(st["moved"]), int(st["attacks"]), int(st["zero_goal_samples"]), int(st["no_goal_samples"]),
			int(st["target_samples"]), int(st["dead_samples"]), int(st["stalls"]), str(samples),
		])
	print("STALLPROBE_END")


func _now() -> float:
	return float(Time.get_ticks_msec() - live_usec) / 1000.0
