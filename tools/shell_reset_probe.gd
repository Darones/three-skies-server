extends Node3D

## Shell reset reproduction probe ("Оболочка умирает и снова полная").
##
## Three real clients against a local Go server, exactly like a live match:
##   host   - joins FIRST (the room host, its local AI owns bots and the shell).
##            Also drives one hero into the shell and lands the killing blows.
##   guest1 - joins second, guest.
##   guest2 - joins third, guest.
##
## Every client samples the shell 10x/s and prints a line only when something
## changes: spawn id, alive flag, HP, max HP or phase. Server packets
## (shell_state / shell_damage / shell_destroyed) are timestamped too, so the
## report answers: HP before/after, death time, who saw the death first, and
## whether a full-HP shell came back in the same match.
##
## Run windowed (the match scene needs rendering), one process per role:
##   godot_console --path . tools/ShellResetProbe.tscn -- --role=host --pid=101 \
##     --ws=ws://127.0.0.1:8102/ws --warp --seconds=40 --out=...json
##
## --warp teleports the host's local match clock to the 2:00 shell boundary so
## the run does not wait two real minutes. The spawn still goes through the
## normal host schedule + server shell_state/shell_attack path.
##
## PASS: exactly one death is counted, exactly one shell_destroyed event is
## seen, no alive=false -> alive=true transition with full HP inside
## --watch-after seconds, and all three clients agree on the death time.

const MAIN_SCENE := "res://scenes/Main.tscn"
const SAMPLE_INTERVAL := 0.1

var role := "guest"
var ws_url := "ws://127.0.0.1:8102/ws"
var player_name := "ShellProbe"
var player_id := 201
var hero_class := 0
var team := 0
var run_seconds := 40.0
var watch_after_seconds := 12.0
var leave_after_death := -1.0
var leave_after_attack := -1.0
var freeze_after_attack := -1.0
var freeze_for := 4.0
var froze := false
var first_attack_usec := 0
var warp := false
var warp_active := false
var out_path := ""
var tag := "run"
var target_size := Vector2i(960, 540)

var game: Node = null
var live_usec := 0
var match_started_usec := 0
var sample_timer := 0.0
var last_signature := ""
var last_death_usec := 0
var death_seen := 0
var destroyed_events := 0
var full_after_death := 0
var respawn_after_death := 0
var refill_after_damage := 0
var seen_alive := false
var last_alive := false
var last_was_damaged := false
var max_echo_hp := 0.0
var attack_started := false
var attacks_sent := 0
var next_attack_at := 0.0
var done := false
var transitions: Array = []
var echoes: Array = []
var samples: Array = []
var fail_reasons: Array[String] = []


func _ready() -> void:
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
		elif arg.begins_with("--seconds="):
			run_seconds = maxf(12.0, float(arg.trim_prefix("--seconds=")))
		elif arg.begins_with("--watch-after="):
			watch_after_seconds = maxf(3.0, float(arg.trim_prefix("--watch-after=")))
		elif arg.begins_with("--leave-after-death="):
			leave_after_death = maxf(0.0, float(arg.trim_prefix("--leave-after-death=")))
		elif arg.begins_with("--leave-after-attack="):
			leave_after_attack = maxf(0.0, float(arg.trim_prefix("--leave-after-attack=")))
		elif arg.begins_with("--freeze-after-attack="):
			freeze_after_attack = maxf(0.0, float(arg.trim_prefix("--freeze-after-attack=")))
		elif arg.begins_with("--freeze-for="):
			freeze_for = maxf(1.0, float(arg.trim_prefix("--freeze-for=")))
		elif arg == "--warp":
			warp = true
		elif arg.begins_with("--out="):
			out_path = arg.trim_prefix("--out=")
		elif arg == "--dry":
			print("SHELL_RESET_DRY_OK role=%s class=%d" % [role, hero_class])
			get_tree().quit()
			return

	get_tree().root.content_scale_size = Vector2i(960, 540)
	if DeviceProfile.QUALITY_VALUES.has("low"):
		DeviceProfile.graphics_quality = "low"
		DeviceProfile.quality_override = ""
	DeviceProfile.apply_graphics_quality()
	DisplayServer.window_set_size(target_size)
	Engine.max_fps = 30
	for _i in 3:
		await get_tree().process_frame
	await _run()


func _run() -> void:
	NetworkManager.ws_url = ws_url
	if not NetworkManager.match_started.is_connected(_on_match_started):
		NetworkManager.match_started.connect(_on_match_started)
	if not NetworkManager.shell_state_received.is_connected(_on_shell_state):
		NetworkManager.shell_state_received.connect(_on_shell_state)
	if not NetworkManager.shell_damage_received.is_connected(_on_shell_damage):
		NetworkManager.shell_damage_received.connect(_on_shell_damage)
	if not NetworkManager.match_event_received.is_connected(_on_match_event):
		NetworkManager.match_event_received.connect(_on_match_event)
	if not NetworkManager.match_finished.is_connected(_on_match_finished):
		NetworkManager.match_finished.connect(_on_match_finished)
	var error := NetworkManager.connect_to_server(hero_class, team, player_name, player_id)
	if error != OK:
		printerr("SHELL_RESET connect error=%d" % error)
		get_tree().quit(2)
		return
	var deadline := Time.get_ticks_usec() + 90_000_000
	while match_started_usec == 0 and Time.get_ticks_usec() < deadline:
		await get_tree().process_frame
	if match_started_usec == 0:
		printerr("SHELL_RESET no match_start")
		get_tree().quit(3)
		return

	var packed := load(MAIN_SCENE) as PackedScene
	if packed == null:
		printerr("SHELL_RESET cannot load Main.tscn")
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
		printerr("SHELL_RESET never reached live state=%s" % String(game.get("state")))
		get_tree().quit(5)
		return
	live_usec = Time.get_ticks_usec()
	print("SHELL_RESET live role=%s peer=%d host=%s players=%d" % [
		role, NetworkManager.local_peer_id, str(NetworkManager.is_host),
		NetworkManager.match_players.size(),
	])
	if warp:
		# Freeze every local match clock at the first 2:00 shell boundary. The
		# host owns the schedule; the server accepts the spawn through the
		# normal shell_state relay and still owns the HP. Holding the clock is
		# deliberate: after a host change the new host re-evaluates the same
		# 45 s window it would see at 2:00-2:45 in a real match, instead of the
		# real clock (which would make the window look closed).
		warp_active = true
		print("SHELL_RESET warp match_time=480 (elapsed 120 s)")

	await _loop()
	_report()


func _loop() -> void:
	var end_usec := live_usec + int(run_seconds * 1_000_000.0)
	var death_deadline_usec := 0
	var attack_at_usec := live_usec + int(2.0 * 1_000_000.0)
	while Time.get_ticks_usec() < end_usec:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		if role == "host":
			if not attack_started and now >= attack_at_usec and int(game.get("shell_spawn_id")) > 0:
				attack_started = true
				next_attack_at = float(now) / 1_000_000.0
			if attack_started:
				_drive_attack(now)
		if last_death_usec > 0 and death_deadline_usec == 0:
			death_deadline_usec = last_death_usec + int(watch_after_seconds * 1_000_000.0)
		if role == "host" and leave_after_death >= 0.0 and last_death_usec > 0 \
				and now > last_death_usec + int(leave_after_death * 1_000_000.0):
			print("SHELL_RESET host leaves %.1fs after the death" % leave_after_death)
			break
		if role == "host" and leave_after_attack >= 0.0 and first_attack_usec > 0 \
				and now > first_attack_usec + int(leave_after_attack * 1_000_000.0):
			print("SHELL_RESET host leaves %.1fs after its first shell hit" % leave_after_attack)
			break
		if role == "host" and not froze and freeze_after_attack >= 0.0 and first_attack_usec > 0 \
				and now > first_attack_usec + int(freeze_after_attack * 1_000_000.0):
			froze = true
			await _freeze_page(freeze_for)
		if death_deadline_usec > 0 and now > death_deadline_usec:
			done = true
			break
	# Let the final sample flush.
	await get_tree().process_frame


func _drive_attack(now_usec: int) -> void:
	var shell = game.get("shell")
	var player = game.get("player")
	if shell == null or not is_instance_valid(shell) or not bool(shell.get("alive")):
		return
	if player == null or not is_instance_valid(player):
		return
	if bool(player.get("dead")):
		# Keep the harness hero in the fight; death is not what this probe tests.
		player.set("health", float(player.get("max_health")))
		player.set("dead", false)
		return
	# Stand next to the shell and wait for the server to see that position, or
	# the distance check in handleShellAttack rejects the intent.
	var target := Vector3(0.0, 0.76, 2.4)
	if (player as Node3D).global_position.distance_to(target) > 0.5:
		(player as Node3D).global_position = target
		return
	var seconds := float(now_usec) / 1_000_000.0
	if seconds < next_attack_at:
		return
	next_attack_at = seconds + 1.15
	attacks_sent += 1
	if first_attack_usec == 0:
		first_attack_usec = now_usec
	print("SHELL_RESET attack n=%d amount=800 spawn=%d" % [
		attacks_sent, int(game.get("shell_spawn_id")),
	])
	shell.call("take_damage", 800.0, player)


func _process(_delta: float) -> void:
	if live_usec == 0 or game == null:
		return
	if warp_active:
		game.set("match_time", 480.0)
	sample_timer -= _delta
	if sample_timer > 0.0:
		return
	sample_timer = SAMPLE_INTERVAL
	_sample()


## A visible host with a synchronous main-thread hitch (shader link, mobile
## wake-up): frames and packets stop while the socket stays open, exactly like
## the host-tab freeze that moves the host role through the server watchdog.
func _freeze_page(hold: float) -> void:
	print("SHELL_RESET freeze begin t=%dms for=%.1fs" % [_t_msec(), hold])
	NetworkManager.set_process(false)
	get_tree().paused = true
	await get_tree().create_timer(hold, true, false, true).timeout
	get_tree().paused = false
	NetworkManager.set_process(true)
	print("SHELL_RESET freeze end t=%dms host=%s" % [_t_msec(), str(NetworkManager.is_host)])


func _t_msec() -> int:
	return int(float(Time.get_ticks_usec() - live_usec) / 1000.0)


func _sample() -> void:
	var shell = game.get("shell")
	var alive := false
	var hp := 0.0
	var max_hp := 0.0
	var spawn_id := int(game.get("shell_spawn_id"))
	var phase := String(game.get("shell_phase"))
	var visible := false
	if shell != null and is_instance_valid(shell):
		alive = bool(shell.get("alive"))
		hp = float(shell.get("health"))
		max_hp = float(shell.get("max_health"))
		visible = bool(shell.get("visible"))
	var sig := "%s|%s|%d|%d|%d|%s|%s" % [
		str(alive), str(snappedf(hp, 1.0)), int(max_hp), spawn_id, int(visible),
		phase, str(shell == null),
	]
	if sig == last_signature:
		return
	last_signature = sig
	var at := _t_msec()
	var full := alive and hp >= max_hp - 0.5
	var transition := {
		"at_msec": at,
		"alive": alive,
		"hp": snappedf(hp, 1.0),
		"max_hp": max_hp,
		"spawn_id": spawn_id,
		"phase": phase,
		"visible": visible,
		"node": "none" if shell == null else String(shell.name),
	}
	transitions.append(transition)
	if samples.size() < 4000:
		samples.append([at, alive, snappedf(hp, 1.0), spawn_id, phase])
	print("SHELL_RESET state t=%dms role=%s host=%s spawn=%d alive=%s hp=%.0f/%.0f phase=%s visible=%s node=%s" % [
		at, role, str(NetworkManager.is_host), spawn_id, str(alive), hp, max_hp,
		phase, str(visible), transition["node"],
	])
	if not alive:
		if seen_alive and last_alive and death_seen == 0:
			death_seen = 1
			last_death_usec = Time.get_ticks_usec()
			print("SHELL_RESET death t=%dms role=%s host=%s spawn=%d hp=%.0f/%.0f" % [
				at, role, str(NetworkManager.is_host), spawn_id, hp, max_hp,
			])
	elif seen_alive and not last_alive and death_seen > 0:
		respawn_after_death += 1
		if full:
			full_after_death += 1
		print("SHELL_RESET RESURRECT t=%dms role=%s host=%s spawn=%d hp=%.0f/%.0f full=%s" % [
			at, role, str(NetworkManager.is_host), spawn_id, hp, max_hp, str(full),
		])
	if alive:
		if last_was_damaged and full and death_seen == 0:
			refill_after_damage += 1
			print("SHELL_RESET REFILL t=%dms role=%s host=%s spawn=%d hp=%.0f/%.0f (a damaged shell reset to full)" % [
				at, role, str(NetworkManager.is_host), spawn_id, hp, max_hp,
			])
		seen_alive = true
	last_was_damaged = alive and hp < max_hp - 0.5
	last_alive = alive


func _on_match_started(_room_id: int, _host_id: int, _players: Array) -> void:
	if match_started_usec == 0:
		match_started_usec = Time.get_ticks_usec()


func _on_shell_state(state: Dictionary) -> void:
	if live_usec == 0:
		return
	var at := _t_msec()
	var alive := bool(state.get("alive", false))
	var hp := float(state.get("hp", 0.0))
	var max_hp := float(state.get("max_hp", 0.0))
	var spawn_id := int(state.get("spawn_id", 0))
	max_echo_hp = maxf(max_echo_hp, hp)
	if echoes.size() < 6000:
		echoes.append([at, alive, snappedf(hp, 1.0), max_hp, spawn_id,
			String(state.get("phase", "")), snappedf(float(state.get("timer", 0.0)), 0.1)])
	print("SHELL_RESET echo t=%dms role=%s host=%s spawn=%d alive=%s hp=%.0f/%.0f phase=%s" % [
		at, role, str(NetworkManager.is_host), spawn_id, str(alive), hp, max_hp,
		String(state.get("phase", "")),
	])


func _on_shell_damage(amount: float, source_id: int) -> void:
	if live_usec == 0:
		return
	print("SHELL_RESET damage t=%dms role=%s source=%d amount=%.0f" % [
		_t_msec(), role, source_id, amount,
	])


func _on_match_event(event: String, team_id: int, source_id: int, _x := 0.0, _z := 0.0, spawn_id := 0) -> void:
	if live_usec == 0 or event != "shell_destroyed":
		return
	destroyed_events += 1
	print("SHELL_RESET destroyed_event t=%dms role=%s host=%s team=%d source=%d spawn=%d n=%d" % [
		_t_msec(), role, str(NetworkManager.is_host), team_id, source_id, spawn_id,
		destroyed_events,
	])


func _on_match_finished(_winning_team: int) -> void:
	if live_usec == 0:
		return
	print("SHELL_RESET match_finished t=%dms role=%s" % [_t_msec(), role])


func _report() -> void:
	var report := {
		"role": role,
		"tag": tag,
		"is_host": NetworkManager.is_host,
		"local_peer_id": NetworkManager.local_peer_id,
		"live_msec": _t_msec(),
		"warp": warp,
		"death_seen": death_seen,
		"destroyed_events": destroyed_events,
		"respawn_after_death": respawn_after_death,
		"full_after_death": full_after_death,
		"refill_after_damage": refill_after_damage,
		"max_echo_hp": max_echo_hp,
		"attacks_sent": attacks_sent,
		"transitions": transitions,
		"echoes": echoes,
		"fail_reasons": fail_reasons,
	}
	if death_seen == 0 and leave_after_attack < 0.0:
		fail_reasons.append("shell never died on this client")
	if full_after_death > 0:
		fail_reasons.append("%d full-HP shell(s) after the death" % full_after_death)
	if refill_after_damage > 0:
		fail_reasons.append("%d damaged shell(s) reset to full HP" % refill_after_damage)
	if destroyed_events > 1:
		fail_reasons.append("%d shell_destroyed events (want 1)" % destroyed_events)
	report["fail_reasons"] = fail_reasons
	print("SHELL_RESET_JSON_BEGIN")
	print(JSON.stringify(report, "  "))
	print("SHELL_RESET_JSON_END")
	print("SHELL_RESET_RESULT=%s role=%s deaths=%d events=%d resurrect_full=%d respawn=%d refills=%d attack_n=%d" % [
		"PASS" if fail_reasons.is_empty() else "FAIL", role, death_seen,
		destroyed_events, full_after_death, respawn_after_death, refill_after_damage,
		attacks_sent,
	])
	if not out_path.is_empty():
		DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
		var file := FileAccess.open(out_path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(report, "  "))
			file.close()
			print("SHELL_RESET_SAVED ", out_path)
	NetworkManager.net_profile = false
	await RenderingServer.frame_post_draw
	get_tree().quit(0 if fail_reasons.is_empty() else 1)
