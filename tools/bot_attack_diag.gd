extends Node3D

## DIAGNOSTIC ONLY (2026-12-02). Does not modify game code.
## Measures how often bots actually fire an auto attack and what they were
## doing instead: target choice, distance to the target, attack range, and
## whether the target was filtered as "blocked" (base shield / deny memory).
##
##   godot_console --headless --path . tools/BotAttackDiagProbe.tscn -- \
##     --seconds=30 --class=0

const MAIN_SCENE := "res://scenes/Main.tscn"

var game: Node = null
var run_seconds := 30.0
var player_class := 0
var forced_difficulty := ""
var pin_position := Vector3(0.0, 0.76, 10.0)

var bots: Dictionary = {}          # instance_id -> stats
var last_anim: Dictionary = {}     # instance_id -> previous attack_anim_time
var attack_log: Array = []         # every fired attack: t, who, target, dist, range
var sample_log: Array = []         # 1 Hz snapshot per bot
var player_hits := 0
var player_damage := 0.0
var last_player_hp := 0.0
var started_usec := 0
var next_sample_usec := 0
var live_usec := 0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seconds="):
			run_seconds = maxf(5.0, float(arg.trim_prefix("--seconds=")))
		elif arg.begins_with("--class="):
			player_class = clampi(int(arg.trim_prefix("--class=")), 0, 2)
		elif arg.begins_with("--difficulty="):
			forced_difficulty = arg.trim_prefix("--difficulty=").to_lower()
			if forced_difficulty not in ["easy", "normal", "hard"]:
				forced_difficulty = ""
		elif arg.begins_with("--pin-x="):
			pin_position.x = float(arg.trim_prefix("--pin-x="))
		elif arg.begins_with("--pin-z="):
			pin_position.z = float(arg.trim_prefix("--pin-z="))
	for _i in 3:
		await get_tree().process_frame
	await _run()


func _run() -> void:
	var packed := load(MAIN_SCENE) as PackedScene
	if packed == null:
		print("DIAG: cannot load Main.tscn")
		get_tree().quit(2)
		return
	game = packed.instantiate()
	add_child(game)
	for _i in 12:
		await get_tree().process_frame
	if not game.has_method("start_match"):
		print("DIAG: no start_match")
		get_tree().quit(3)
		return
	game.call("start_match", player_class, 0)
	var live_deadline := Time.get_ticks_msec() + 40_000
	while String(game.get("state")) != "live" and Time.get_ticks_msec() < live_deadline:
		await get_tree().process_frame
	if String(game.get("state")) != "live":
		print("DIAG: never live, state=", game.get("state"))
		get_tree().quit(4)
		return
	live_usec = Time.get_ticks_msec()
	var player: Node3D = game.get("player")
	if player == null or not is_instance_valid(player):
		print("DIAG: no player")
		get_tree().quit(5)
		return
	last_player_hp = float(player.get("health"))
	if not forced_difficulty.is_empty():
		# Probe-only: reproduce what HeroUnit.setup() does for another difficulty
		# (hero.gd:479-487) without touching the game files.
		var profile: Dictionary = HeroUnit.BOT_PROFILES[forced_difficulty]
		for h in game.get("heroes"):
			if h == player:
				continue
			var data: Dictionary = HeroUnit.CLASS_DATA[int(h.get("hero_class"))]
			h.set("bot_difficulty", forced_difficulty)
			h.set("attack_interval", float(data["interval"]) * float(profile["interval"]))
			h.set("attack_damage", float(data["damage"]) * float(profile["damage"]))
			h.set("max_health", float(data["hp"]) * float(profile["hp"]))
			h.set("health", float(h.get("max_health")) * float(profile["hp"]))
			h.set("ai_aggression", randf_range(float(profile["aggression_min"]), float(profile["aggression_max"])))
	var heroes: Array = game.get("heroes")
	print("DIAG_START difficulty=%s forced=%s heroes=%d player=%s" % [
		String(game.get("bot_difficulty")), forced_difficulty, heroes.size(), String(player.get("display_name")),
	])
	for h in heroes:
		if h == player:
			continue
		bots[h.get_instance_id()] = {
			"name": String(h.get("display_name")),
			"class": int(h.get("hero_class")),
			"team": int(h.get("team")),
			"attacks": 0,
			"range": float(h.get("attack_range")),
			"interval": float(h.get("attack_interval")),
			"ranged": bool(h.get("ranged")),
			"atk_on_player": 0,
			"no_target_samples": 0,
			"out_of_range_samples": 0,
			"blocked_target_samples": 0,
			"samples": 0,
		}

	started_usec = Time.get_ticks_msec()
	next_sample_usec = started_usec + 1_000
	while Time.get_ticks_msec() - started_usec < int(run_seconds * 1000.0):
		await get_tree().physics_frame
		_pin_player(player)
		_track_attacks(player)
		if Time.get_ticks_msec() >= next_sample_usec:
			next_sample_usec += 1_000
			_sample(player)
	_report()
	get_tree().quit(0)


## Keep the "human" standing in the open, alive, facing straight at the bots so
## that distance is the only variable left.
func _pin_player(player: Node3D) -> void:
	player.set("velocity", Vector3.ZERO)
	player.global_position = Vector3(pin_position.x, player.global_position.y, pin_position.z)
	var hp := float(player.get("health"))
	if hp < last_player_hp - 0.5:
		player_hits += 1
		player_damage += last_player_hp - hp
	last_player_hp = hp
	if hp < float(player.get("max_health")):
		player.set("health", float(player.get("max_health")))
		player.call("_update_health_display")
	player.call("_face", Vector3(0.0, 0.0, -1.0), 1.0)


## A fired auto attack is exactly the moment attack_anim_time is re-armed
## (hero.gd:2855); nothing else writes it.
func _track_attacks(player: Node3D) -> void:
	var t := float(Time.get_ticks_msec() - live_usec) / 1000.0
	for h in game.get("heroes"):
		if h == null or not is_instance_valid(h) or h == player:
			continue
		var id: int = h.get_instance_id()
		var now_anim := float(h.get("attack_anim_time"))
		var prev_anim := float(last_anim.get(id, 0.0))
		last_anim[id] = now_anim
		if now_anim <= 0.02 or prev_anim > 0.02:
			continue
		if not bots.has(id):
			continue
		var stats: Dictionary = bots[id]
		stats["attacks"] = int(stats["attacks"]) + 1
		var target: Variant = h.call("_attack_target")
		var target_name := "none"
		var dist := -1.0
		var is_player_target := false
		if target != null and is_instance_valid(target):
			target_name = String(target.get("display_name")) if target.get("display_name") != null else String(target.name)
			dist = h.global_position.distance_to((target as Node3D).global_position)
			is_player_target = target == player or ("team" in target and int(target.get("team")) != int(h.get("team")) and target is not HeroUnit)
		if is_player_target:
			stats["atk_on_player"] = int(stats["atk_on_player"]) + 1
		attack_log.append({
			"t": snappedf(t, 0.01),
			"who": String(stats["name"]),
			"team": int(h.get("team")),
			"target": target_name,
			"on_player": is_player_target,
			"dist": snappedf(dist, 0.1),
		})


func _sample(player: Node3D) -> void:
	for h in game.get("heroes"):
		if h == null or not is_instance_valid(h) or h == player:
			continue
		var id: int = h.get_instance_id()
		if not bots.has(id):
			continue
		var stats: Dictionary = bots[id]
		stats["samples"] = int(stats["samples"]) + 1
		var ai_target: Variant = h.get("ai_attack_target")
		var attack_target: Variant = h.call("_attack_target")
		var dist_to_player: float = h.global_position.distance_to(player.global_position)
		var blocked := bool(h.call("_blocked_attack_node", player))
		if attack_target == null:
			stats["no_target_samples"] = int(stats["no_target_samples"]) + 1
		else:
			var d: float = h.global_position.distance_to((attack_target as Node3D).global_position)
			if d > float(h.get("attack_range")):
				stats["out_of_range_samples"] = int(stats["out_of_range_samples"]) + 1
		if blocked:
			stats["blocked_target_samples"] = int(stats["blocked_target_samples"]) + 1
		var goal_kind := _goal_kind(h, ai_target)
		var to_p: Vector3 = player.global_position - h.global_position
		to_p.y = 0.0
		var facing_dot := -1.0
		if to_p.length_squared() > 0.01:
			facing_dot = float(h.call("_facing_direction").dot(to_p.normalized()))
		stats["goals"] = stats.get("goals", {})
		var goals: Dictionary = stats["goals"]
		goals[goal_kind] = int(goals.get(goal_kind, 0)) + 1
		sample_log.append({
			"t": int((Time.get_ticks_msec() - live_usec) / 1000),
			"who": String(stats["name"]),
			"team": int(h.get("team")),
			"goal_kind": goal_kind,
			"ai_target": String(ai_target.get("display_name")) if ai_target != null and is_instance_valid(ai_target) and "display_name" in ai_target else "none",
			"attack_target": String(attack_target.get("display_name")) if attack_target != null and is_instance_valid(attack_target) else "none",
			"dist_player": snappedf(dist_to_player, 0.1),
			"in_range_player": dist_to_player <= float(h.get("attack_range")),
			"dot_player": snappedf(facing_dot, 0.01),
			"player_dead": bool(player.get("dead")),
			"moving": Vector2(float(h.get("velocity").x), float(h.get("velocity").z)).length(),
			"dist_ai_target": snappedf(h.global_position.distance_to((ai_target as Node3D).global_position), 0.1) if ai_target != null and is_instance_valid(ai_target) else -1.0,
			"range": snappedf(float(h.get("attack_range")), 0.1),
			"cd": snappedf(float(h.get("attack_cd")), 0.2),
			"goal": "%0.1f,%0.1f" % [float(h.get("ai_goal").x), float(h.get("ai_goal").z)],
			"carry": bool(h.get("carrying")),
			"dead": bool(h.get("dead")),
			"player_blocked": blocked,
		})


func _goal_kind(h: Node, ai_target: Variant) -> String:
	# Which of _ai_pick_goal()'s branches produced the current goal.
	var goal: Vector3 = h.get("ai_goal")
	if bool(h.get("carrying")):
		return "base_carry"
	if h.get("ai_retreating"):
		return "retreat"
	if ai_target != null and is_instance_valid(ai_target):
		var goal_to_target := (ai_target as Node3D).global_position
		goal_to_target.y = 0.0
		var flat_goal := Vector3(goal.x, 0.0, goal.z)
		if flat_goal.distance_to(goal_to_target) < 5.5:
			return "enemy"
	var shop_point: Vector3 = Vector3(37.0, 0.0, 0.0)
	if game.has_method("bot_shop_goal"):
		shop_point = game.call("bot_shop_goal")
	if Vector3(goal.x, 0.0, goal.z).distance_to(Vector3(shop_point.x, 0.0, shop_point.z)) < 6.0:
		return "shop"
	var coins: Array = game.get("gold_coins")
	for coin in coins:
		if coin == null or not is_instance_valid(coin):
			continue
		if Vector3(goal.x, 0.0, goal.z).distance_to(Vector3((coin as Node3D).global_position.x, 0.0, (coin as Node3D).global_position.z)) < 1.5:
			return "coin"
	var crystal: Variant = game.get("crystal_node")
	if crystal != null and is_instance_valid(crystal):
		if Vector3(goal.x, 0.0, goal.z).distance_to(Vector3((crystal as Node3D).global_position.x, 0.0, (crystal as Node3D).global_position.z)) < 4.0:
			return "crystal"
	var shell: Variant = game.get("shell")
	if shell != null and is_instance_valid(shell):
		if Vector3(goal.x, 0.0, goal.z).distance_to(Vector3((shell as Node3D).global_position.x, 0.0, (shell as Node3D).global_position.z)) < 6.0:
			return "shell"
	if ai_target != null and is_instance_valid(ai_target):
		return "enemy_far"
	return "wander"


func _report() -> void:
	var seconds := float(Time.get_ticks_msec() - started_usec) / 1000.0
	print("DIAG_JSON_BEGIN")
	var summary := {
		"seconds": snappedf(seconds, 0.1),
		"difficulty": String(game.get("bot_difficulty")),
		"player_hits": player_hits,
		"player_damage": snappedf(player_damage, 1.0),
		"attacks_total": attack_log.size(),
		"bots": {},
	}
	for id in bots.keys():
		var stats: Dictionary = bots[id]
		var per_min := float(stats["attacks"]) / maxf(seconds, 0.01) * 60.0
		var key := "%s#%d" % [String(stats["name"]), int(stats["team"])]
		summary["bots"][key] = {
			"class": int(stats["class"]),
			"range": float(stats["range"]),
			"interval": snappedf(float(stats["interval"]), 0.01),
			"attacks": int(stats["attacks"]),
			"attacks_per_min": snappedf(per_min, 1.0),
			"attacks_on_player": int(stats["atk_on_player"]),
			"samples": int(stats["samples"]),
			"no_target_samples": int(stats["no_target_samples"]),
			"out_of_range_samples": int(stats["out_of_range_samples"]),
			"player_blocked_samples": int(stats["blocked_target_samples"]),
			"goals": stats.get("goals", {}),
		}
	print(JSON.stringify(summary, "  "))
	print("DIAG_JSON_END")
	print("DIAG_ATTACKS_BEGIN")
	for entry in attack_log:
		print(JSON.stringify(entry))
	print("DIAG_ATTACKS_END")
	print("DIAG_SAMPLES_BEGIN")
	for entry in sample_log:
		print(JSON.stringify(entry))
	print("DIAG_SAMPLES_END")
	print("DIAG_RESULT seconds=%.1f attacks=%d on_player=%d hits_on_player=%d" % [
		seconds, attack_log.size(), _count_on_player(), player_hits,
	])


func _count_on_player() -> int:
	var total := 0
	for entry in attack_log:
		if bool(entry.get("on_player", false)):
			total += 1
	return total
