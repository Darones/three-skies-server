extends Node3D

## DIAGNOSTIC ONLY. Reproduces the field report "bots run to fight instead of
## collecting coins at the gold fountain, then attack / camp the enemy respawn
## where the target cannot be hurt".
##
##   godot_console --headless --path . tools/BotGoalProbe.tscn -- \
##     --seconds=90 --class=0 [--pin-player=1] [--lure=1] [--lure-seconds=8]
##     [--shell=1]
##
## Scenario: solo 3v3. The human is pinned on the own base (inside the shield),
## so the enemy team sees an immortal target at what is its "enemy base" - the
## exact report. For the first --lure-seconds the human stands 12 m outside the
## base so bots pick it as a target; then it is pinned on the base. That is the
## real field sequence (a bot fights the human, the human respawns) and it is
## what used to leave a bot permanently holding the respawn ring.
##
## Timing is frame based (physics frames / 60), not wall clock, so the numbers
## do not drift when the headless process is starved by other work. Do NOT add
## --fixed-fps: in this scene it throttles the run far below real time.
##
## Prints per-bot numbers and two JSON blocks:
##   BOTGOAL_SUMMARY  aggregate
##   BOTGOAL_BOTS     per-bot detail

const MAIN_SCENE := "res://scenes/Main.tscn"
const BASE_POSITION_Z := 28.0
const SAMPLE_SECONDS := 0.5
const STALL_WINDOW_SECONDS := 2.0
const MOVE_EPSILON := 0.02
const RESPAWN_CAMP_RADIUS := 12.0
const STALL_MOVE_EPSILON := 0.05
const FPS := 60.0

var game: Node = null
var player: HeroUnit = null
var heroes: Array = []
var stats: Dictionary = {}          # instance_id -> stats
var last_anim: Dictionary = {}      # instance_id -> previous attack_anim_time
var last_cds: Dictionary = {}       # instance_id -> Array[float] previous cooldowns
var live_frame := 0
var run_seconds := 90.0
var player_class := 0
var pin_player := true
var lure := true
var lure_seconds := 8.0
var solo := true
var keep_shell := true

var fountain_position := Vector3.ZERO
var coin_pickups_total := 0
var coins_world_max := 0
var shell_damage_total := 0.0
var shell_spawns := 0
var shell_hits_by_team := {0: 0, 1: 0}
var last_shell_health := -1.0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seconds="):
			run_seconds = maxf(10.0, float(arg.trim_prefix("--seconds=")))
		elif arg.begins_with("--class="):
			player_class = clampi(int(arg.trim_prefix("--class=")), 0, 2)
		elif arg.begins_with("--pin-player="):
			pin_player = arg.trim_prefix("--pin-player=") != "0"
		elif arg.begins_with("--lure="):
			lure = arg.trim_prefix("--lure=") != "0"
		elif arg.begins_with("--lure-seconds="):
			lure_seconds = maxf(0.0, float(arg.trim_prefix("--lure-seconds=")))
		elif arg.begins_with("--solo="):
			solo = arg.trim_prefix("--solo=") != "0"
		elif arg.begins_with("--shell="):
			keep_shell = arg.trim_prefix("--shell=") != "0"
	for _i in 3:
		await get_tree().process_frame
	await _run()


func _run() -> void:
	var packed := load(MAIN_SCENE) as PackedScene
	if packed == null:
		print("BOTGOAL: cannot load Main.tscn")
		get_tree().quit(2)
		return
	game = packed.instantiate()
	add_child(game)
	for _i in 12:
		await get_tree().process_frame
	if not game.has_method("start_match"):
		print("BOTGOAL: no start_match")
		get_tree().quit(3)
		return
	game.call("start_match", player_class, 0)
	var live_deadline := Time.get_ticks_msec() + 40_000
	while String(game.get("state")) != "live" and Time.get_ticks_msec() < live_deadline:
		await get_tree().process_frame
	if String(game.get("state")) != "live":
		print("BOTGOAL: never live, state=", game.get("state"))
		get_tree().quit(4)
		return
	live_frame = 0
	# Keep the match from ending under the probe.
	game.set("match_time", 99999.0)
	heroes = game.get("heroes")
	player = game.get("player") as HeroUnit
	if player == null or not is_instance_valid(player):
		print("BOTGOAL: no player")
		get_tree().quit(5)
		return
	var fountain: Node3D = game.get("gold_fountain") as Node3D
	if fountain != null and is_instance_valid(fountain):
		fountain_position = fountain.global_position
	print("BOTGOAL_START difficulty=%s heroes=%d fountain=(%.1f, %.1f) pin_player=%s lure=%s/s%.0f solo=%s keep_shell=%s" % [
		String(game.get("bot_difficulty")), heroes.size(), fountain_position.x, fountain_position.z,
		str(pin_player), str(lure), lure_seconds, str(solo), str(keep_shell),
	])
	var bot_count := 0
	for h in heroes:
		var hero := h as HeroUnit
		if hero == null:
			continue
		if bool(hero.get("is_player")):
			# The human is the pinned immortal target, not a bot: it must not
			# show up in the stall/attack numbers.
			continue
		bot_count += 1
		stats[hero.get_instance_id()] = {
			"name": String(hero.get("display_name")),
			"team": int(hero.get("team")),
			"class": int(hero.get("hero_class")),
			"last_pos": hero.global_position,
			"history": [],
			"moved": 0.0,
			"coins_start": int(hero.get("match_coins_collected")),
			"gold_start": int(hero.get("bot_gold")),
			"attacks": 0,
			"attacks_blocked": 0,
			"attacks_on_shell": 0,
			"casts": 0,
			"casts_at_shielded_target": 0,
			"blocked_target_seconds": 0.0,
			"enemy_base_seconds": 0.0,
			"respawn_ring_seconds": 0.0,
			"stalls": 0,
			"last_stall_print": -99.0,
			"goal_kinds": {},
			"death_samples": 0,
		}
		last_anim[hero.get_instance_id()] = 0.0
		last_cds[hero.get_instance_id()] = (hero.get("ability_cds") as Array).duplicate()
	var max_frames := int(run_seconds * FPS)
	var sample_every := int(SAMPLE_SECONDS * FPS)
	while live_frame < max_frames:
		if not is_inside_tree() or game == null or not is_instance_valid(game):
			break
		game.set("match_time", 99999.0)
		await get_tree().physics_frame
		live_frame += 1
		_keep_live()
		_pin_player()
		_hold_allies_dead()
		_maintain_shell()
		_track_step()
		if live_frame % sample_every == 0:
			_sample()
	print("BOTGOAL_BOTS=%d" % bot_count)
	_report()
	get_tree().quit(0)


func _pin_player() -> void:
	if not pin_player or player == null or not is_instance_valid(player):
		return
	var base_z := _own_base_z(player.team)
	var position_z := base_z
	if lure and _now() < lure_seconds:
		# 12 m outside the shield, toward the arena centre: visible and
		# attackable, so bots acquire this human as their target.
		position_z = base_z - 12.0 * signf(base_z)
	player.dead = false
	player.health = player.max_health
	player.spawn_protection = 5.0
	player.velocity = Vector3.ZERO
	player.global_position = Vector3(0.0, 0.76, position_z)
	player.call("_update_health_display")


func _keep_live() -> void:
	# A shard delivery ends the match and frees Main.tscn; the probe must keep
	# the same live world for its whole window. The shell below is never allowed
	# to die, so no shard spawns, but this guard still covers a stray end.
	if String(game.get("state")) != "live" and game.has_method("set"):
		game.set("state", "live")
		game.set("match_time", 99999.0)
		var timer: Variant = game.get("transition_timer")
		if timer is Timer and (timer as Timer).is_inside_tree():
			(timer as Timer).stop()


func _hold_allies_dead() -> void:
	if not solo or player == null or not is_instance_valid(player):
		return
	for h in heroes:
		var ally := h as HeroUnit
		if ally == null or ally == player or int(ally.team) != int(player.team):
			continue
		if not ally.dead:
			# Die away from the base dome (damage is refused there), then keep
			# the respawn timer parked so the enemy team has only the pinned
			# immortal human to look at - the field report's situation.
			ally.global_position = Vector3(2.0, 0.76, 0.0)
			ally.spawn_protection = 0.0
			ally.health = ally.max_health
			ally.take_damage(999999.0, null)
		ally.respawn_timer = 999.0


func _maintain_shell() -> void:
	if not keep_shell:
		return
	var shell: SkyShell = game.get("shell") as SkyShell
	if shell == null or not is_instance_valid(shell) or not shell.alive:
		# One shell for the whole run: letting it die spawns a shard and a
		# delivery can end the match under the probe.
		if shell_spawns > 0:
			return
		game.call("_spawn_shell")
		shell_spawns += 1
		last_shell_health = -1.0
		return
	var hp := float(shell.health)
	if last_shell_health >= 0.0 and hp < last_shell_health:
		shell_damage_total += last_shell_health - hp
	last_shell_health = hp
	# Top the shell up before it dies, so the run measures damage without a
	# shard/delivery detour.
	if hp < shell.max_health * 0.6:
		shell.health = shell.max_health
		shell._refresh_health_bar()
		last_shell_health = shell.health
	var coins: Array = game.get("gold_coins")
	coins_world_max = maxi(coins_world_max, coins.size())


func _track_step() -> void:
	if not is_inside_tree():
		return
	var t := _now()
	for h in heroes:
		if h == null or not is_instance_valid(h) or not h.is_inside_tree():
			continue
		var hero := h as HeroUnit
		if hero == null:
			continue
		var id := hero.get_instance_id()
		if not stats.has(id):
			continue
		var st: Dictionary = stats[id]
		var pos := hero.global_position
		var step := pos.distance_to(st["last_pos"])
		if step > MOVE_EPSILON:
			st["moved"] = float(st["moved"]) + step
		st["last_pos"] = pos
		var history: Array = st["history"]
		history.append({"t": t, "pos": pos})
		while history.size() > 0 and t - float(history[0]["t"]) > STALL_WINDOW_SECONDS:
			history.pop_front()
		var now_anim := float(hero.get("attack_anim_time"))
		var prev_anim := float(last_anim.get(id, 0.0))
		last_anim[id] = now_anim
		if now_anim > 0.02 and prev_anim <= 0.02:
			st["attacks"] = int(st["attacks"]) + 1
			var target: Variant = hero.call("_attack_target")
			var blocked := false
			if target != null and is_instance_valid(target):
				if "team" in target:
					blocked = bool(hero.call("_blocked_attack_node", target))
				if target is SkyShell:
					st["attacks_on_shell"] = int(st["attacks_on_shell"]) + 1
					shell_hits_by_team[int(hero.team)] = int(shell_hits_by_team.get(int(hero.team), 0)) + 1
			if blocked:
				st["attacks_blocked"] = int(st["attacks_blocked"]) + 1
		# A bot cast = an ability cooldown that jumped from short to long.
		var cds: Array = hero.get("ability_cds")
		var prev_cds: Array = last_cds.get(id, [])
		var cast_index := -1
		for i in mini(cds.size(), prev_cds.size()):
			if float(cds[i]) > float(prev_cds[i]) + 0.5:
				cast_index = i
				break
		last_cds[id] = cds.duplicate()
		if cast_index >= 0:
			st["casts"] = int(st["casts"]) + 1
			if _nearest_attackable_in_range(hero, 14.0) == null and _blocked_enemy_in_range(hero, 14.0) != null:
				st["casts_at_shielded_target"] = int(st["casts_at_shielded_target"]) + 1


func _nearest_attackable_in_range(hero: HeroUnit, radius: float) -> Node3D:
	return hero.call("_nearest_attackable", hero.global_position, radius, false) as Node3D


func _blocked_enemy_in_range(hero: HeroUnit, radius: float) -> Node3D:
	var best: Node3D = null
	var best_d := radius
	for candidate in game.enemies_of(hero.team, hero):
		var enemy := candidate as HeroUnit
		if enemy == null or not is_instance_valid(enemy) or enemy.dead:
			continue
		if not bool(hero.call("_blocked_attack_node", enemy)):
			continue
		var d: float = hero.global_position.distance_to(enemy.global_position)
		if d < best_d:
			best_d = d
			best = enemy
	return best


func _sample() -> void:
	var t := _now()
	for h in heroes:
		if h == null or not is_instance_valid(h):
			continue
		var hero := h as HeroUnit
		if hero == null:
			continue
		var id := hero.get_instance_id()
		if not stats.has(id):
			continue
		var st: Dictionary = stats[id]
		if bool(hero.get("dead")):
			st["death_samples"] = int(st["death_samples"]) + 1
			continue
		var goal: Vector3 = hero.get("ai_goal")
		var target: Variant = hero.get("ai_attack_target")
		var valid_target: bool = target != null and is_instance_valid(target) and not bool((target as Node).get("dead"))
		var blocked: bool = valid_target and "team" in (target as Node) and bool(hero.call("_blocked_attack_node", target))
		if blocked:
			st["blocked_target_seconds"] = float(st["blocked_target_seconds"]) + SAMPLE_SECONDS
		var enemy_base := Vector3(0.0, 0.0, _enemy_base_z(int(hero.team)))
		var flat_pos := Vector3(hero.global_position.x, 0.0, hero.global_position.z)
		var base_distance := flat_pos.distance_to(enemy_base)
		if base_distance < RESPAWN_CAMP_RADIUS:
			st["enemy_base_seconds"] = float(st["enemy_base_seconds"]) + SAMPLE_SECONDS
			if base_distance < 8.0:
				st["respawn_ring_seconds"] = float(st["respawn_ring_seconds"]) + SAMPLE_SECONDS
		var goal_kind := _goal_kind(hero, goal, target)
		var kinds: Dictionary = st["goal_kinds"]
		kinds[goal_kind] = int(kinds.get(goal_kind, 0)) + 1
		var moved_2s := _moved_in_window(st, t)
		var to_goal: float = Vector3(goal.x, 0.0, goal.z).distance_to(flat_pos)
		var attack_now: Variant = hero.call("_attack_target")
		var attacking: bool = attack_now != null and is_instance_valid(attack_now)
		var at_base := bool(hero.call("_is_at_own_base"))
		var base_goal: Vector3 = hero.call("_base_position")
		var holding_on_base := at_base and goal.distance_to(base_goal) < 3.0
		var intentional_stop := bool(hero.get("carrying")) or bool(hero.get("ai_regrouping")) or (bool(hero.get("ai_retreating")) and at_base) or holding_on_base
		if intentional_stop:
			st["last_intentional_t"] = t
		var intentional_recent: bool = t - float(st.get("last_intentional_t", -99.0)) < STALL_WINDOW_SECONDS
		if not valid_target and not attacking and not intentional_stop and not intentional_recent and to_goal > 1.2 and moved_2s < STALL_WINDOW_SECONDS * STALL_MOVE_EPSILON and t - float(st["last_stall_print"]) >= 2.0:
			st["last_stall_print"] = t
			st["stalls"] = int(st["stalls"]) + 1
			print("[GOALSTALL] t=%.0f %s team=%d goal=(%.1f, %.1f) kind=%s moved2s=%.2f blocked=%s" % [
				t, String(st["name"]), int(hero.team), goal.x, goal.z, goal_kind, moved_2s, str(blocked),
			])
		print("[GOALSAMPLE] t=%.0f %s team=%d goal=(%.1f, %.1f) kind=%s to_goal=%.1f moved2s=%.2f target=%s blocked=%s coins=%d dist_fountain=%.1f dist_enemy_base=%.1f" % [
			t, String(st["name"]), int(hero.team), goal.x, goal.z, goal_kind,
			Vector3(goal.x, 0.0, goal.z).distance_to(flat_pos), moved_2s,
			String((target as Node).get("display_name")) if valid_target and "display_name" in (target as Node) else ("shell" if valid_target else "none"),
			str(blocked), int(hero.get("match_coins_collected")),
			flat_pos.distance_to(fountain_position), base_distance,
		])


func _goal_kind(hero: HeroUnit, goal: Vector3, target: Variant) -> String:
	if bool(hero.get("carrying")):
		return "base_carry"
	if bool(hero.get("ai_retreating")):
		return "retreat"
	if bool(hero.get("ai_regrouping")):
		return "regroup"
	var flat_goal := Vector3(goal.x, 0.0, goal.z)
	if flat_goal.length_squared() < 0.0001:
		return "zero"
	if target != null and is_instance_valid(target):
		var target_pos: Vector3 = (target as Node3D).global_position
		if flat_goal.distance_to(Vector3(target_pos.x, 0.0, target_pos.z)) < 5.5:
			return "enemy"
	var coins: Array = game.get("gold_coins")
	for coin in coins:
		if coin == null or not is_instance_valid(coin):
			continue
		var coin_pos: Vector3 = (coin as Node3D).global_position
		if flat_goal.distance_to(Vector3(coin_pos.x, 0.0, coin_pos.z)) < 1.5:
			return "coin"
	var shell: Variant = game.get("shell")
	if shell != null and is_instance_valid(shell):
		var shell_pos: Vector3 = (shell as Node3D).global_position
		if flat_goal.distance_to(Vector3(shell_pos.x, 0.0, shell_pos.z)) < 6.0:
			return "shell"
	var crystal: Variant = game.get("crystal_node")
	if crystal != null and is_instance_valid(crystal):
		var crystal_pos: Vector3 = (crystal as Node3D).global_position
		if flat_goal.distance_to(Vector3(crystal_pos.x, 0.0, crystal_pos.z)) < 4.0:
			return "crystal"
	if flat_goal.distance_to(fountain_position) < 9.0:
		return "fountain"
	if flat_goal.distance_to(Vector3(0.0, 0.0, _enemy_base_z(int(hero.team)))) < RESPAWN_CAMP_RADIUS:
		return "enemy_base"
	if target != null and is_instance_valid(target):
		return "enemy_far"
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
	var total_coins := 0
	var total_gold := 0
	var total_attacks := 0
	var total_blocked := 0
	var total_shell_hits := 0
	var total_casts := 0
	var total_casts_shielded := 0
	var total_stalls := 0
	var total_blocked_seconds := 0.0
	var total_base_seconds := 0.0
	var total_ring_seconds := 0.0
	var per_bot := {}
	for h in heroes:
		if h == null or not is_instance_valid(h):
			continue
		var hero := h as HeroUnit
		if hero == null or not stats.has(hero.get_instance_id()):
			continue
		var st: Dictionary = stats[hero.get_instance_id()]
		st["coins"] = int(hero.get("match_coins_collected")) - int(st["coins_start"])
		st["gold"] = int(hero.get("bot_gold")) - int(st["gold_start"])
		total_coins += int(st["coins"])
		total_gold += int(st["gold"])
		total_attacks += int(st["attacks"])
		total_blocked += int(st["attacks_blocked"])
		total_shell_hits += int(st["attacks_on_shell"])
		total_casts += int(st["casts"])
		total_casts_shielded += int(st["casts_at_shielded_target"])
		total_stalls += int(st["stalls"])
		total_blocked_seconds += float(st["blocked_target_seconds"])
		total_base_seconds += float(st["enemy_base_seconds"])
		total_ring_seconds += float(st["respawn_ring_seconds"])
		per_bot["%s#%d" % [String(st["name"]), int(st["team"])]] = st
	coin_pickups_total = int(game.get("coin_pickup_total"))
	var summary := {
		"seconds": snappedf(seconds, 1.0),
		"pin_player": pin_player,
		"lure": lure,
		"coins_by_bots": total_coins,
		"coins_per_min": snappedf(float(total_coins) / maxf(seconds, 0.01) * 60.0, 1.0),
		"coins_picked_game": coin_pickups_total,
		"coins_world_max": coins_world_max,
		"bot_gold_total": total_gold,
		"attacks_total": total_attacks,
		"attacks_on_shielded_target": total_blocked,
		"attacks_on_shell": total_shell_hits,
		"casts_total": total_casts,
		"casts_at_shielded_target": total_casts_shielded,
		"shell_hits_by_team": shell_hits_by_team,
		"shell_damage": snappedf(shell_damage_total, 1.0),
		"shell_spawns": shell_spawns,
		"blocked_target_seconds_total": snappedf(total_blocked_seconds, 1.0),
		"enemy_base_seconds_total": snappedf(total_base_seconds, 1.0),
		"respawn_ring_seconds_total": snappedf(total_ring_seconds, 1.0),
		"stalls_total": total_stalls,
	}
	print("BOTGOAL_JSON_BEGIN")
	print(JSON.stringify(summary, "  "))
	print("BOTGOAL_JSON_END")
	print("BOTGOAL_BOTS_BEGIN")
	for key in per_bot.keys():
		var st: Dictionary = per_bot[key]
		var line := {
			"bot": key,
			"class": int(st["class"]),
			"moved": snappedf(float(st["moved"]), 1.0),
			"attacks": int(st["attacks"]),
			"attacks_on_shielded_target": int(st["attacks_blocked"]),
			"attacks_on_shell": int(st["attacks_on_shell"]),
			"casts": int(st["casts"]),
			"casts_at_shielded_target": int(st["casts_at_shielded_target"]),
			"coins": int(st.get("coins", 0)),
			"gold": int(st.get("gold", 0)),
			"blocked_target_seconds": snappedf(float(st["blocked_target_seconds"]), 1.0),
			"enemy_base_seconds": snappedf(float(st["enemy_base_seconds"]), 1.0),
			"respawn_ring_seconds": snappedf(float(st["respawn_ring_seconds"]), 1.0),
			"stalls": int(st["stalls"]),
			"goal_kinds": st["goal_kinds"],
		}
		print(JSON.stringify(line))
	print("BOTGOAL_BOTS_END")
	print("BOTGOAL_RESULT seconds=%.1f coins=%d coins_per_min=%.1f shell_damage=%.0f blocked_attacks=%d blocked_seconds=%.1f casts_at_shielded=%d enemy_base_seconds=%.1f ring_seconds=%.1f stalls=%d" % [
		seconds, total_coins, float(total_coins) / maxf(seconds, 0.01) * 60.0,
		shell_damage_total, total_blocked, total_blocked_seconds, total_casts_shielded,
		total_base_seconds, total_ring_seconds, total_stalls,
	])


func _own_base_z(team: int) -> float:
	return BASE_POSITION_Z if team == 0 else -BASE_POSITION_Z


func _enemy_base_z(team: int) -> float:
	return -BASE_POSITION_Z if team == 0 else BASE_POSITION_Z


func _now() -> float:
	return float(live_frame) / FPS
