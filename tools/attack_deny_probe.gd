extends Node3D

## "The client hammers a target the server refuses" probe.
##
## One real client against a local Go server. The probe is the host, so it owns
## every bot. After the match is live it freezes the enemy bots and parks them
## on their own base (the server's base shield, radius 4.9, refuses every hit
## there), then keeps the player 6 m away with the mage's 11 m range.
##
##   phase A (control, --control seconds): one enemy bot stands OUTSIDE its
##     shield, the player must land real hits -> attack_intent > 0.
##   phase C (--deny-seconds): the server's copy of that bot stays on its base
##     while the client sees it outside (bot_states are paused), so the server
##     refuses with base_shield while local shield prediction cannot help. The
##     refusal memory alone must keep the intents to <= 2 in the window.
##   phase B (base, --seconds): the bot is parked under its shield on both
##     sides. With local shield prediction the client sends no intents there
##     at all (the old code sent one per attack tick, every one denied).
##
##   godot_console --headless --path . tools/AttackDenyProbe.tscn -- \
##     --ws=ws://127.0.0.1:8090/ws --seconds=10 --out=...json
##
## PASS: control_intents >= 1, deny_intents 1..2, base_intents <= 2, and at most
## 2 base_shield denials per window.

const MAIN_SCENE := "res://scenes/Main.tscn"
const PLAYER_Z := -24.0
const CONTROL_BOT_Z := -20.0
const BASE_CENTER_Z := -28.0
const MAX_BASE_INTENTS := 2

var ws_url := "ws://127.0.0.1:8090/ws"
var run_seconds := 10.0
var control_seconds := 4.0
var deny_seconds := 4.0
var out_path := ""
var player_name := "DenyProbe"
var player_id := 211
var hero_class := 2
var team := 0

var game: Node = null
var match_started_usec := 0
var live_usec := 0
var frozen_bots: Array = []
var control_bot: Node3D = null
var denied_by_reason: Dictionary = {}
var fail_reasons: Array[String] = []

var blocked_before := 0
var intents_control_start := 0
var intents_base_start := 0
var denied_base_start := 0
var control_intents := 0
var deny_intents := 0
var deny_shield_denials := 0
var intents_deny_start := 0
var denied_deny_start := 0
var base_intents := 0
var base_shield_denials := 0
var intents_total := 0
var blocked_after := 0
var _debug_timer := 1.0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ws="):
			ws_url = arg.trim_prefix("--ws=")
		elif arg.begins_with("--seconds="):
			run_seconds = maxf(2.0, float(arg.trim_prefix("--seconds=")))
		elif arg.begins_with("--control="):
			control_seconds = maxf(1.0, float(arg.trim_prefix("--control=")))
		elif arg.begins_with("--deny-seconds="):
			deny_seconds = maxf(1.0, float(arg.trim_prefix("--deny-seconds=")))
		elif arg.begins_with("--out="):
			out_path = arg.trim_prefix("--out=")
		elif arg.begins_with("--pid="):
			player_id = int(arg.trim_prefix("--pid="))
		elif arg == "--dry":
			print("ATTACK_DENY_DRY_OK")
			get_tree().quit()
			return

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
		printerr("ATTACK_DENY connect error=%d" % error)
		get_tree().quit(2)
		return
	var deadline := Time.get_ticks_usec() + 90_000_000
	while match_started_usec == 0 and Time.get_ticks_usec() < deadline:
		await get_tree().process_frame
	if match_started_usec == 0:
		printerr("ATTACK_DENY no match_start")
		get_tree().quit(3)
		return

	var packed := load(MAIN_SCENE) as PackedScene
	if packed == null:
		printerr("ATTACK_DENY cannot load Main.tscn")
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
	var live_deadline := Time.get_ticks_usec() + 45_000_000
	while String(game.get("state")) != "live" and Time.get_ticks_usec() < live_deadline:
		await get_tree().process_frame
	if String(game.get("state")) != "live":
		printerr("ATTACK_DENY never reached live state=%s" % String(game.get("state")))
		get_tree().quit(5)
		return
	live_usec = Time.get_ticks_usec()
	var player: Node3D = game.get("player")
	if player == null or not is_instance_valid(player):
		printerr("ATTACK_DENY no player")
		get_tree().quit(6)
		return
	if not _freeze_enemy_bots():
		printerr("ATTACK_DENY no enemy bots (is_host=%s bots=%d)" % [
			str(NetworkManager.is_host), (game.get("network_bots") as Dictionary).size(),
		])
		get_tree().quit(7)
		return
	print("ATTACK_DENY live peer=%d host=%s bots=%d frozen=%d" % [
		NetworkManager.local_peer_id, str(NetworkManager.is_host),
		(game.get("network_bots") as Dictionary).size(), frozen_bots.size(),
	])
	control_bot.global_position = Vector3(0.0, 0.76, CONTROL_BOT_Z)

	# Phase A: a real, hittable enemy just outside its base shield.
	blocked_before = NetworkManager._deny_blocked_sends
	intents_control_start = _intents_sent()
	var control_end := Time.get_ticks_usec() + int(control_seconds * 1_000_000.0)
	while Time.get_ticks_usec() < control_end:
		await get_tree().process_frame
	control_intents = _intents_sent() - intents_control_start

	# Phase C: the server keeps the bot on its base while the client sees it
	# outside the shield. Only the refusal memory can stop the retries here —
	# local shield prediction does not apply, and without the gate the client
	# sends one intent per attack tick.
	control_bot.global_position = Vector3(0.0, 0.76, BASE_CENTER_Z)
	control_bot.velocity = Vector3.ZERO
	var learn_end := Time.get_ticks_usec() + 600_000
	while Time.get_ticks_usec() < learn_end:
		await get_tree().process_frame
	control_bot.global_position = Vector3(0.0, 0.76, CONTROL_BOT_Z)
	NetworkManager.is_host = false
	intents_deny_start = _intents_sent()
	denied_deny_start = int(denied_by_reason.get("base_shield", 0))
	var deny_end := Time.get_ticks_usec() + int(deny_seconds * 1_000_000.0)
	while Time.get_ticks_usec() < deny_end:
		await get_tree().process_frame
	deny_intents = _intents_sent() - intents_deny_start
	deny_shield_denials = int(denied_by_reason.get("base_shield", 0)) - denied_deny_start
	NetworkManager.is_host = true
	control_bot.global_position = Vector3(0.0, 0.76, BASE_CENTER_Z)
	await get_tree().process_frame

	# Phase B: the same bot (and every other enemy) under its base shield.
	intents_base_start = _intents_sent()
	denied_base_start = int(denied_by_reason.get("base_shield", 0))
	var base_end := Time.get_ticks_usec() + int(run_seconds * 1_000_000.0)
	while Time.get_ticks_usec() < base_end:
		await get_tree().process_frame
	base_intents = _intents_sent() - intents_base_start
	base_shield_denials = int(denied_by_reason.get("base_shield", 0)) - denied_base_start
	intents_total = _intents_sent()
	blocked_after = NetworkManager._deny_blocked_sends
	_report()


## Freeze every enemy bot and park it on its own base. Frozen bots neither walk
## nor attack, so the only damage source left in the window is the player.
func _freeze_enemy_bots() -> bool:
	var bots: Dictionary = game.get("network_bots")
	for bot_id in bots.keys():
		var bot: Node3D = bots[bot_id]
		if bot == null or not is_instance_valid(bot):
			continue
		if int(bot.get("team")) == team:
			continue
		bot.set_physics_process(false)
		bot.velocity = Vector3.ZERO
		bot.global_position = Vector3(0.0, 0.76, BASE_CENTER_Z)
		frozen_bots.append(bot)
		if control_bot == null:
			control_bot = bot
	return control_bot != null


## Keep the player anchored and facing the enemy it is supposed to test: auto
## attack picks only targets in front of the hero.
func _process(_delta: float) -> void:
	if live_usec == 0 or game == null:
		return
	var player: Node3D = game.get("player")
	if player == null or not is_instance_valid(player):
		return
	player.velocity = Vector3.ZERO
	player.global_position = Vector3(0.0, player.global_position.y, PLAYER_Z)
	var aim := Vector3(0.0, 0.0, -1.0)
	if control_bot != null and is_instance_valid(control_bot):
		var to_bot := control_bot.global_position - player.global_position
		to_bot.y = 0.0
		if to_bot.length_squared() > 0.001:
			aim = to_bot.normalized()
	player.call("_face", aim, 1.0)
	_debug_timer -= _delta
	if _debug_timer <= 0.0:
		_debug_timer = 1.0
		var target: Variant = player.call("_attack_target")
		print("[PROBE] t=%.1f player.z=%.1f aim=(%.1f,%.1f) target=%s dist=%.1f cd=%.2f" % [
			float(Time.get_ticks_usec() - live_usec) / 1_000_000.0,
			player.global_position.z, aim.x, aim.z,
			str(target.name) if target != null else "none",
			player.global_position.distance_to(control_bot.global_position) if control_bot != null else -1.0,
			float(player.get("attack_cd")),
		])
	for bot in frozen_bots:
		if bot != null and is_instance_valid(bot):
			bot.velocity = Vector3.ZERO


func _intents_sent() -> int:
	return int(NetworkManager.net_tx_count.get("attack_intent", 0))


func _on_match_started(_room_id: int, _host_id: int, _players: Array) -> void:
	if match_started_usec == 0:
		match_started_usec = Time.get_ticks_usec()


func _on_attack_denied(_target_id: int, _skill: String, reason: String) -> void:
	denied_by_reason[reason] = int(denied_by_reason.get(reason, 0)) + 1


func _report() -> void:
	if control_intents < 1:
		fail_reasons.append("control phase sent %d intents (need >= 1): auto attack never fired" % control_intents)
	if deny_intents < 1:
		fail_reasons.append("denial phase sent %d intents (need >= 1): nothing reached the server" % deny_intents)
	if deny_intents > MAX_BASE_INTENTS:
		fail_reasons.append("denial phase sent %d intents at a server-refused target (max %d)" % [
			deny_intents, MAX_BASE_INTENTS,
		])
	if deny_shield_denials > MAX_BASE_INTENTS:
		fail_reasons.append("%d base_shield denials in the denial window (max %d)" % [
			deny_shield_denials, MAX_BASE_INTENTS,
		])
	if base_intents > MAX_BASE_INTENTS:
		fail_reasons.append("base phase sent %d intents (max %d) at a shielded target" % [
			base_intents, MAX_BASE_INTENTS,
		])
	if base_shield_denials > MAX_BASE_INTENTS:
		fail_reasons.append("%d base_shield denials in the base window (max %d)" % [
			base_shield_denials, MAX_BASE_INTENTS,
		])
	var report := {
		"ws_url": ws_url,
		"is_host": NetworkManager.is_host,
		"local_peer_id": NetworkManager.local_peer_id,
		"frozen_bots": frozen_bots.size(),
		"control_seconds": control_seconds,
		"deny_seconds": deny_seconds,
		"base_seconds": run_seconds,
		"control_intents": control_intents,
		"deny_intents": deny_intents,
		"deny_base_shield_denials": deny_shield_denials,
		"base_intents": base_intents,
		"base_shield_denials": base_shield_denials,
		"intents_total": intents_total,
		"blocked_sends": blocked_after - blocked_before,
		"denied_by_reason": denied_by_reason,
		"tx_by_type": NetworkManager.net_tx_count.duplicate(true),
		"fail_reasons": fail_reasons,
	}
	print("ATTACK_DENY_JSON_BEGIN")
	print(JSON.stringify(report, "  "))
	print("ATTACK_DENY_JSON_END")
	var result := "PASS" if fail_reasons.is_empty() else "FAIL"
	print("ATTACK_DENY_RESULT=%s control_intents=%d deny_intents=%d deny_denials=%d base_intents=%d base_shield_denials=%d blocked=%d" % [
		result, control_intents, deny_intents, deny_shield_denials, base_intents, base_shield_denials,
		blocked_after - blocked_before,
	])
	if not out_path.is_empty():
		var file := FileAccess.open(out_path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(report, "  "))
			file.close()
	get_tree().quit(0 if fail_reasons.is_empty() else 1)
