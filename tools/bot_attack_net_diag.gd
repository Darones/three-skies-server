extends Node3D

## DIAGNOSTIC ONLY (2026-12-02). No game code is modified.
## Two processes in one room against a local Go server (bot difficulty = easy
## for novice players, the field case). Both humans stand pinned in the same
## open spot, so every bot that decides to fight has a human right there.
##
##   godot_console --headless --path . tools/BotAttackNetDiag.tscn -- \
##     --role=host --pid=211 --name=HostA --class=0 --team=0 --seconds=60
##   godot_console --headless --path . tools/BotAttackNetDiag.tscn -- \
##     --role=guest --pid=212 --name=GuestB --class=0 --team=1 --seconds=60
##
## Host reports: every fired bot auto attack (who, target kind, distance),
## attack-denial reasons from the server, bot difficulty.
## Guest reports: HP drops (hits taken) and the same denial reasons.

const MAIN_SCENE := "res://scenes/Main.tscn"

var role := "host"
var ws_url := "ws://127.0.0.1:8090/ws"
var player_name := "NetDiag"
var player_id := 211
var hero_class := 0
var team := 0
var run_seconds := 60.0
var pin_position := Vector3(0.0, 0.76, 6.0)
var out_path := ""

var game: Node = null
var match_started_usec := 0
var live_usec := 0
var attacks: Array = []
var last_anim: Dictionary = {}
var denials: Dictionary = {}
var blocked_sends_start := 0
var hp_drops := 0
var hp_damage := 0.0
var last_hp := 0.0
var samples: Array = []
var next_sample := 0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--role="):
			role = arg.trim_prefix("--role=")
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
		elif arg.begins_with("--seconds="):
			run_seconds = maxf(10.0, float(arg.trim_prefix("--seconds=")))
		elif arg.begins_with("--pin-x="):
			pin_position.x = float(arg.trim_prefix("--pin-x="))
		elif arg.begins_with("--pin-z="):
			pin_position.z = float(arg.trim_prefix("--pin-z="))
		elif arg.begins_with("--out="):
			out_path = arg.trim_prefix("--out=")
	get_tree().root.content_scale_size = Vector2i(960, 540)
	for _i in 3:
		await get_tree().process_frame
	await _run()


func _run() -> void:
	NetworkManager.ws_url = ws_url
	NetworkManager.net_profile = true
	if not NetworkManager.match_started.is_connected(_on_match_started):
		NetworkManager.match_started.connect(_on_match_started)
	if not NetworkManager.attack_denied.is_connected(_on_attack_denied):
		NetworkManager.attack_denied.connect(_on_attack_denied)
	var error := NetworkManager.connect_to_server(hero_class, team, player_name, player_id)
	if error != OK:
		print("NETDIAG connect error=%d" % error)
		get_tree().quit(2)
		return
	var deadline := Time.get_ticks_msec() + 90_000
	while match_started_usec == 0 and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if match_started_usec == 0:
		print("NETDIAG no match_start")
		get_tree().quit(3)
		return

	var packed := load(MAIN_SCENE) as PackedScene
	if packed == null:
		print("NETDIAG cannot load Main.tscn")
		get_tree().quit(4)
		return
	get_tree().set_meta("network_play", true)
	get_tree().set_meta("network_host", NetworkManager.is_host)
	get_tree().set_meta("network_room_id", NetworkManager.room_id)
	get_tree().set_meta("network_match_players", NetworkManager.match_players)
	get_tree().set_meta("selected_class", hero_class)
	get_tree().set_meta("selected_team", int(NetworkManager.assigned_team))
	get_tree().set_meta("battle_prewarmed", true)
	game = packed.instantiate()
	add_child(game)
	var live_deadline := Time.get_ticks_msec() + 45_000
	while String(game.get("state")) != "live" and Time.get_ticks_msec() < live_deadline:
		await get_tree().process_frame
	if String(game.get("state")) != "live":
		print("NETDIAG never live state=%s" % String(game.get("state")))
		get_tree().quit(5)
		return
	live_usec = Time.get_ticks_msec()
	var player: Node3D = game.get("player")
	if player == null or not is_instance_valid(player):
		print("NETDIAG no player")
		get_tree().quit(6)
		return
	last_hp = float(player.get("health"))
	blocked_sends_start = int(NetworkManager.get("_deny_blocked_sends"))
	print("NETDIAG_LIVE role=%s peer=%d host=%s team=%d difficulty=%s bots=%d remotes=%d" % [
		role, NetworkManager.local_peer_id, str(NetworkManager.is_host), int(game.get("player").get("team")),
		String(game.get("bot_difficulty")), (game.get("network_bots") as Dictionary).size(),
		(game.get("remote_players") as Dictionary).size(),
	])
	next_sample = 0
	while Time.get_ticks_msec() - live_usec < int(run_seconds * 1000.0):
		await get_tree().physics_frame
		_pin(player)
		if role == "host":
			_track_bot_attacks(player)
		var elapsed := int(Time.get_ticks_msec() - live_usec)
		if elapsed >= next_sample:
			next_sample += 1000
			_sample()
	_report()


func _pin(player: Node3D) -> void:
	player.set("velocity", Vector3.ZERO)
	player.global_position = Vector3(pin_position.x, player.global_position.y, pin_position.z)
	var hp := float(player.get("health"))
	if hp < last_hp - 0.5:
		hp_drops += 1
		hp_damage += last_hp - hp
	last_hp = hp


func _track_bot_attacks(player: Node3D) -> void:
	var bots: Dictionary = game.get("network_bots")
	for bot_id in bots.keys():
		var bot: Node3D = bots[bot_id]
		if bot == null or not is_instance_valid(bot):
			continue
		var id: int = bot.get_instance_id()
		var now_anim: float = float(bot.get("attack_anim_time"))
		var prev_anim: float = float(last_anim.get(id, 0.0))
		last_anim[id] = now_anim
		if now_anim <= 0.02 or prev_anim > 0.02:
			continue
		var target: Variant = bot.call("_attack_target")
		var kind := "none"
		var name := ""
		var dist := -1.0
		if target != null and is_instance_valid(target):
			name = String(target.get("display_name")) if target.get("display_name") != null else String(target.name)
			dist = snappedf((bot as Node3D).global_position.distance_to((target as Node3D).global_position), 0.1)
			if target == player:
				kind = "self_human"
			elif target is HeroUnit:
				kind = "bot"
			else:
				kind = "remote_human"
		attacks.append({
			"t": snappedf(float(Time.get_ticks_msec() - live_usec) / 1000.0, 0.01),
			"bot": String(bot.get("display_name")),
			"bot_team": int(bot.get("team")),
			"class": int(bot.get("hero_class")),
			"kind": kind,
			"target": name,
			"dist": dist,
		})


func _sample() -> void:
	var line := {
		"t": int((Time.get_ticks_msec() - live_usec) / 1000),
		"denials": denials.duplicate(),
		"blocked_sends": int(NetworkManager.get("_deny_blocked_sends")) - blocked_sends_start,
	}
	if role == "host":
		var bots: Dictionary = game.get("network_bots")
		var rows: Array = []
		for bot_id in bots.keys():
			var bot: Node3D = bots[bot_id]
			if bot == null or not is_instance_valid(bot):
				continue
			rows.append({
				"n": String(bot.get("display_name")),
				"team": int(bot.get("team")),
				"goal": "%0.1f,%0.1f" % [float(bot.get("ai_goal").x), float(bot.get("ai_goal").z)],
				"ai_t": String(bot.get("ai_attack_target").get("display_name")) if bot.get("ai_attack_target") != null and is_instance_valid(bot.get("ai_attack_target")) else "none",
				"carry": bool(bot.get("carrying")),
				"dead": bool(bot.get("dead")),
			})
		line["bots"] = rows
	line["refusals"] = int(NetworkManager.get("_deny_ignore_until").size())
	samples.append(line)


func _on_match_started(_room_id: int, _host_id: int, _players: Array) -> void:
	if match_started_usec == 0:
		match_started_usec = Time.get_ticks_msec()


func _on_attack_denied(target_id: int, _skill: String, reason: String) -> void:
	var key := "%s" % reason
	denials[key] = int(denials.get(key, 0)) + 1
	if target_id == 0:
		denials["target0:%s" % reason] = int(denials.get("target0:%s" % reason, 0)) + 1


func _report() -> void:
	var seconds := float(Time.get_ticks_msec() - live_usec) / 1000.0
	var by_kind: Dictionary = {}
	for a in attacks:
		var key := String(a["kind"])
		by_kind[key] = int(by_kind.get(key, 0)) + 1
	var report := {
		"role": role,
		"peer": NetworkManager.local_peer_id,
		"host": NetworkManager.is_host,
		"team": int(game.get("player").get("team")) if game.get("player") != null else -1,
		"difficulty": String(game.get("bot_difficulty")),
		"seconds": snappedf(seconds, 0.1),
		"attacks_total": attacks.size(),
		"attacks_by_kind": by_kind,
		"attacks_per_min": snappedf(float(attacks.size()) / maxf(seconds, 0.01) * 60.0, 1.0),
		"denials": denials,
		"blocked_sends": int(NetworkManager.get("_deny_blocked_sends")) - blocked_sends_start,
		"hp_drops": hp_drops,
		"hp_damage": snappedf(hp_damage, 1.0),
	}
	print("NETDIAG_JSON_BEGIN")
	print(JSON.stringify(report, "  "))
	print("NETDIAG_JSON_END")
	print("NETDIAG_ATTACKS_BEGIN")
	for a in attacks:
		print(JSON.stringify(a))
	print("NETDIAG_ATTACKS_END")
	print("NETDIAG_SAMPLES_BEGIN")
	for s in samples:
		print(JSON.stringify(s))
	print("NETDIAG_SAMPLES_END")
	print("NETDIAG_RESULT role=%s difficulty=%s attacks=%d on_humans=%d errors=%d hp_drops=%d" % [
		role, String(game.get("bot_difficulty")), attacks.size(),
		int(by_kind.get("self_human", 0)) + int(by_kind.get("remote_human", 0)),
		int(denials.get("invalid_source", 0)) + int(denials.get("out_of_range", 0)) + int(denials.get("base_shield", 0)),
		hp_drops,
	])
	if not out_path.is_empty():
		var file := FileAccess.open(out_path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(report, "  "))
			file.close()
	NetworkManager.net_profile = false
	get_tree().quit(0)
