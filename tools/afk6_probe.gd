extends Node3D

## AFK 6x6 battle probe (2026-12-02, test-only harness).
##
## Six real headless clients join one room, pick different classes and never
## touch an input: after AFK_TIMEOUT (60 s) each local hero hands control to the
## AI. The probe drives the real Main.tscn and measures, per client:
##   - frame max / p95 / >=500 ms / watchdog hang (>5 s without a main tick);
##   - [AFK] hero movement and stuck-at-zero spans;
##   - damage packets (AFK heroes vs server bots) and deaths;
##   - crystal carrier timeline (owner change without a death);
##   - local coin pickups and gold;
##   - roster identity: name + class + model of every remote body;
##   - focus-hidden freeze (stop sending, socket stays open) and hard drop.
##
## Run one process per player:
##   godot_console --headless --path . tools/Afk6Probe.tscn -- \
##     --role=AFK1 --pid=101 --name=AFK1 --class=0 --team=0 \
##     --ws=ws://127.0.0.1:8091/ws --seconds=300 --hb --out=...json
##
## Harness options added for the release gate (2026-12-03):
##   --pace=<fps>      Sleep after every frame so the loop runs at real time.
##                     Godot's own --fixed-fps disables real-time sync, so a
##                     fixed 60 Hz step needs this to keep 300 s of match equal
##                     to 300 s of wall clock. Defaults to the --fixed-fps value
##                     when that engine flag is present, 0 (off) otherwise.
##   --freeze-mode=    hidden  - hidden-tab test without pausing the tree (old
##                     behaviour: only NetworkManager stops processing).
##                     pause   - real backgrounded tab: focus hidden + tree
##                     paused (no frames, no bot AI, no packets), socket alive.
##   --freeze-for=<s>  With pause: resume after N seconds (a tab that comes
##                     back). 0 keeps the client frozen until the runner kills
##                     it, so it writes no JSON.
##
## Frame times are measured on the wall clock (Time.get_ticks_usec), which is
## what a player feels and what stays meaningful under a fixed engine delta.
##
## This file is a test harness only; it does not change game code.

const MAIN_SCENE := "res://scenes/Main.tscn"
const SAMPLE_INTERVAL := 0.5
const MOVE_HEARTBEAT_INTERVAL := 2.0
const MOVE_ZERO_MSEC := 5000
const IDENTITY_INTERVAL_MSEC := 5000
const MAX_ATTACK_LOGS := 80

var role := "AFK1"
var ws_url := "ws://127.0.0.1:8091/ws"
var player_name := "AFK1"
var player_id := 101
var hero_class := 0
var team := 0
var run_seconds := 300.0
var freeze_at := 0.0
var drop_at := 0.0
var out_path := ""
var tag := "run"
var freeze_mode := "hidden"
var freeze_for_seconds := 0.0
var pace_fps := -1.0
var send_ready := false

var game: Node = null
var match_started_usec := 0
var live_usec := 0
var _done := false
var _finish_reason := ""
var _match_finished_at_msec := -1

# Frame accounting (main thread writes, watchdog thread reads only these ints).
var frame_count := 0
var frame_times: Array = []
var max_frame_ms := 0.0
var max_frame_at_msec := 0
var slow_frames := 0
var slow_frames_100 := 0
var stall_frames := 0
var last_tick_msec := 0
var _last_frame_usec := 0
var _pace_next_usec := 0

var _watchdog: Thread = null
var hang_max_ms := 0
var hang_events := 0
var _last_hang_print_msec := 0

# Sampling.
var _sample_timer := 0.0
var _move_timer := 0.0
var _identity_timer := 0.0

# AFK / coins / crystal.
var afk_reported := false
var afk_at_msec := -1
var last_coins := 0
var last_gold := 0
var last_crystal_sig := ""
var last_carrier_id := 0
var last_carrier_state := "none"
var crystal_timeline: Array = []
var crystal_owner_changes_without_death := 0

# Movement heartbeats: id -> position, id -> msec of last real move.
var move_prev: Dictionary = {}
var move_last_moved: Dictionary = {}
var move_zero_reported: Dictionary = {}

# Identity.
var roster: Dictionary = {}
var ident_reported: Dictionary = {}

# Combat.
var dmg_events := 0
var dmg_bot_to_human := 0
var dmg_human_to_human := 0
var dmg_on_me := 0
var dmg_by_me := 0
var dmg_from_sources: Dictionary = {}
var dmg_to_targets: Dictionary = {}
var attack_logs := 0
var attack_intent_events := 0
var remote_attack_events := 0
var death_logs: Array = []
var death_ids: Dictionary = {}
var local_dead_last := false

# Network / harness actions.
var disconnect_count := 0
var host_changes: Array = []
var resume_failed := ""
var denied_counts: Dictionary = {}
var frozen := false
var dropped := false
var freeze_at_msec := -1
var drop_at_msec := -1
var freeze_start_msec := -1
var freeze_end_msec := -1
var tx_at_end := 0
var rx_at_end := 0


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
			run_seconds = maxf(30.0, float(arg.trim_prefix("--seconds=")))
		elif arg.begins_with("--freeze-at="):
			freeze_at = maxf(0.0, float(arg.trim_prefix("--freeze-at=")))
		elif arg.begins_with("--drop-at="):
			drop_at = maxf(0.0, float(arg.trim_prefix("--drop-at=")))
		elif arg.begins_with("--freeze-mode="):
			freeze_mode = arg.trim_prefix("--freeze-mode=").strip_edges()
		elif arg.begins_with("--freeze-for="):
			freeze_for_seconds = maxf(0.0, float(arg.trim_prefix("--freeze-for=")))
		elif arg.begins_with("--pace="):
			pace_fps = maxf(0.0, float(arg.trim_prefix("--pace=")))
		elif arg == "--ready":
			send_ready = true
		elif arg.begins_with("--out="):
			out_path = arg.trim_prefix("--out=")

	if pace_fps < 0.0:
		# A fixed engine step without real-time sync runs the match many times
		# faster than wall clock; pace to the same rate unless told otherwise.
		pace_fps = float(_engine_fixed_fps())
	if freeze_at > 0.0:
		freeze_at_msec = int(freeze_at * 1000.0)
	if drop_at > 0.0:
		drop_at_msec = int(drop_at * 1000.0)

	get_tree().root.content_scale_size = Vector2i(960, 540)
	var headless := DisplayServer.get_name() == "headless"
	if not headless:
		DisplayServer.window_set_size(Vector2i(960, 540))
	if DeviceProfile.QUALITY_VALUES.has("low"):
		DeviceProfile.graphics_quality = "low"
		DeviceProfile.quality_override = ""
	DeviceProfile.apply_graphics_quality()
	if pace_fps > 0.0:
		# --fixed-fps holds delta at a constant step and disables the engine's
		# own frame delay, so _pace() below is the wall-clock limiter. Keeping
		# max_fps at 0 makes sure the engine does not add a second delay on top.
		Engine.max_fps = 0
	else:
		Engine.max_fps = 30
	# The probe must keep ticking while the tree is paused for the freeze, so
	# the paused engine keeps its frame budget instead of spinning.
	process_mode = Node.PROCESS_MODE_ALWAYS
	for _i in 3:
		await get_tree().process_frame
	_start_watchdog()
	await _run()


func _start_watchdog() -> void:
	last_tick_msec = Time.get_ticks_msec()
	_watchdog = Thread.new()
	_watchdog.start(_watchdog_loop)


## Arms when the main thread has not ticked for 5 s. A hang is printed once a
## second while it lasts, then RECOVERED, so the log alone proves the stall.
func _watchdog_loop() -> void:
	var warned := false
	while not _done:
		OS.delay_msec(200)
		if _done:
			return
		if live_usec == 0:
			continue
		var stale := Time.get_ticks_msec() - last_tick_msec
		if stale >= 5000:
			hang_max_ms = maxi(hang_max_ms, stale)
			hang_events += 1
			var now := Time.get_ticks_msec()
			if not warned or now - _last_hang_print_msec >= 1000:
				_last_hang_print_msec = now
				var phase := "?"
				if game != null and is_instance_valid(game):
					phase = String(game.get("debug_phase"))
				print("[HB] WATCHDOG HANG stale_ms=%d phase=%s role=%s" % [stale, phase, role])
			warned = true
		elif warned:
			print("[HB] WATCHDOG RECOVERED stale_ms=%d role=%s" % [stale, role])
			warned = false


func _run() -> void:
	NetworkManager.ws_url = ws_url
	NetworkManager.net_profile = true
	_connect_signal(NetworkManager.match_started, _on_match_started)
	_connect_signal(NetworkManager.match_finished, _on_match_finished)
	_connect_signal(NetworkManager.disconnected, _on_disconnected)
	_connect_signal(NetworkManager.connection_failed, _on_connection_failed)
	_connect_signal(NetworkManager.host_changed, _on_host_changed)
	_connect_signal(NetworkManager.match_resume_failed, _on_resume_failed)
	_connect_signal(NetworkManager.remote_damage_received, _on_remote_damage)
	_connect_signal(NetworkManager.remote_death_received, _on_remote_death)
	_connect_signal(NetworkManager.remote_attack_received, _on_remote_attack)
	_connect_signal(NetworkManager.attack_denied, _on_attack_denied)

	var error := NetworkManager.connect_to_server(hero_class, team, player_name, player_id)
	if error != OK:
		printerr("AFK6 connect error=%d" % error)
		_finish("connect_error")
		return
	var deadline := Time.get_ticks_usec() + 90_000_000
	while match_started_usec == 0 and Time.get_ticks_usec() < deadline:
		await get_tree().process_frame
	if match_started_usec == 0:
		printerr("AFK6 no match_start role=%s" % role)
		_finish("no_match_start")
		return

	var packed := load(MAIN_SCENE) as PackedScene
	if packed == null:
		printerr("AFK6 cannot load Main.tscn")
		_finish("no_main_scene")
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
	# The probe itself is PROCESS_MODE_ALWAYS so it keeps pacing during the
	# freeze; the game must stay pausable, otherwise it inherits ALWAYS and the
	# "backgrounded tab" freeze would not stop the match at all.
	game.process_mode = Node.PROCESS_MODE_PAUSABLE
	if send_ready:
		# What the loading screen does when its warmup and threaded load finish:
		# without it the server keeps the slot "loading" for 10 s, replaces the
		# human with a bot and only a later takeover brings him back.
		NetworkManager.send_client_ready()
		print("[NET] client_ready sent role=%s" % role)
	var live_deadline := Time.get_ticks_usec() + 60_000_000
	while String(game.get("state")) != "live" and Time.get_ticks_usec() < live_deadline:
		await get_tree().process_frame
	if String(game.get("state")) != "live":
		printerr("AFK6 never reached live role=%s state=%s" % [role, String(game.get("state"))])
		_finish("never_live")
		return
	live_usec = Time.get_ticks_usec()
	print("AFK6 live role=%s name=%s class=%d pid=%d peer=%d host=%s players=%d room=%d" % [
		role, player_name, hero_class, player_id, NetworkManager.local_peer_id,
		str(NetworkManager.is_host), NetworkManager.match_players.size(), NetworkManager.room_id,
	])

	var end_usec := live_usec + int(run_seconds * 1_000_000.0)
	while Time.get_ticks_usec() < end_usec:
		await get_tree().process_frame
		if _done:
			return
		var at_msec := _live_msec()
		if freeze_at_msec >= 0 and not frozen and at_msec >= freeze_at_msec:
			await _freeze_client(at_msec)
		if drop_at_msec >= 0 and not dropped and at_msec >= drop_at_msec:
			_drop_client(at_msec)
		if _match_finished_at_msec >= 0 and at_msec >= _match_finished_at_msec + 5000:
			_finish("match_finished")
			return
	_finish("elapsed")


func _freeze_client(at_msec: int) -> void:
	frozen = true
	freeze_start_msec = at_msec
	var frames_at_freeze := frame_count
	# Same path as a hidden web tab: the focus gate stops application traffic
	# and the socket stays open (the "hung background tab" production report).
	NetworkManager.set("_focus_hidden", true)
	NetworkManager.call("_on_app_focus_changed", true)
	print("[NET] freeze begin role=%s at=%dms mode=%s for=%.1fs host=%s frames=%d (focus hidden, socket kept)" % [
		role, at_msec, freeze_mode, freeze_for_seconds, str(NetworkManager.is_host), frames_at_freeze,
	])
	if freeze_mode == "pause":
		# A real backgrounded tab: no game frame, no bot AI, no application
		# packet. The probe itself stays alive only to keep pacing (it is
		# PROCESS_MODE_ALWAYS), so the paused engine does not spin at full
		# speed and the 10 s timer below means 10 s of wall clock.
		get_tree().paused = true
		if freeze_for_seconds <= 0.0:
			return
		await get_tree().create_timer(freeze_for_seconds, true, false, true).timeout
		get_tree().paused = false
		_last_frame_usec = 0
		_pace_next_usec = 0
		NetworkManager.call("_on_app_focus_changed", false)
		freeze_end_msec = _live_msec()
		print("[NET] freeze end role=%s at=%dms frames=%d (frames and packets resume)" % [
			role, freeze_end_msec, frame_count,
		])
		return
	# Legacy hidden mode: the page keeps drawing, only application packets stop.
	NetworkManager.set_process(false)


func _drop_client(at_msec: int) -> void:
	dropped = true
	NetworkManager.set("_focus_hidden", true)
	var socket: Variant = NetworkManager.get("socket")
	if socket != null and socket is WebSocketPeer:
		(socket as WebSocketPeer).close()
	NetworkManager.set_process(false)
	print("[NET] hard drop role=%s at=%dms (socket closed, no reconnect)" % [role, at_msec])


func _process(delta: float) -> void:
	if _done:
		return
	last_tick_msec = Time.get_ticks_msec()
	_pace()
	if get_tree().paused:
		# Intentional freeze: keep the wall-clock cadence, count no game frame.
		return
	if live_usec == 0:
		return
	var now_usec := Time.get_ticks_usec()
	if _last_frame_usec == 0:
		_last_frame_usec = now_usec
	var ms := float(now_usec - _last_frame_usec) / 1000.0
	_last_frame_usec = now_usec
	frame_count += 1
	frame_times.append(ms)
	if ms > max_frame_ms:
		max_frame_ms = ms
		max_frame_at_msec = _live_msec()
	if ms >= 500.0:
		slow_frames += 1
		print("[HB] PROBE_SLOW frame=%d ms=%.0f at=+%dms phase=%s role=%s" % [
			frame_count, ms, max_frame_at_msec,
			String(game.get("debug_phase")) if game != null and is_instance_valid(game) else "?",
			role,
		])
	if ms >= 100.0:
		slow_frames_100 += 1
	if ms >= 2000.0:
		stall_frames += 1

	_sample_timer -= delta
	if _sample_timer <= 0.0:
		_sample_timer = SAMPLE_INTERVAL
		_sample(at_msec_float())


## The wall-clock cadence comes from Engine.max_fps (set from --pace), while
## --fixed-fps keeps delta at a constant step: 60 frames per wall second and
## 1/60 s of game time per frame stay 1:1 without a manual sleep.
## Wall-clock limiter for the fixed engine step. --fixed-fps disables Godot's
## own frame delay and Engine.max_fps is ignored in that mode, so without this
## a 300 s match runs many times faster than wall time (a 10 s freeze timer
## would elapse in under a second). Sleeps in 1 ms chunks and busy-waits the
## last millisecond: Windows' timer granularity makes one big delay_usec
## oversleep by up to a full tick, which would halve the frame rate.
func _pace() -> void:
	if pace_fps <= 0.0:
		return
	var now_usec := Time.get_ticks_usec()
	if _pace_next_usec == 0 or now_usec - _pace_next_usec > 500_000:
		_pace_next_usec = now_usec
	_pace_next_usec += int(1_000_000.0 / pace_fps)
	var remaining := _pace_next_usec - Time.get_ticks_usec()
	while remaining > 1000:
		OS.delay_msec(1)
		remaining = _pace_next_usec - Time.get_ticks_usec()
	while remaining > 0:
		remaining = _pace_next_usec - Time.get_ticks_usec()


func _engine_fixed_fps() -> int:
	var args := OS.get_cmdline_args()
	for i in args.size():
		var arg := String(args[i])
		if arg == "--fixed-fps" and i + 1 < args.size():
			return int(args[i + 1])
		if arg.begins_with("--fixed-fps="):
			return int(arg.trim_prefix("--fixed-fps="))
	return 0


func _sample(at_msec: int) -> void:
	if game == null or not is_instance_valid(game):
		return
	var player: Variant = game.get("player")
	if player != null and is_instance_valid(player):
		var afk := bool(player.get("afk_active"))
		if afk and not afk_reported:
			afk_reported = true
			afk_at_msec = at_msec
			print("[AFK] probe role=%s active=1 at=%dms" % [role, at_msec])
		var coins := int(player.get("match_coins_collected"))
		if coins > last_coins:
			last_coins = coins
			var gold_now := int(game.get("gold"))
			print("[COIN] probe role=%s total=%d gold=%d at=%dms" % [
				role, coins, gold_now, at_msec,
			])
		var gold := int(game.get("gold"))
		if gold > last_gold:
			last_gold = gold
		var dead := bool(player.get("dead"))
		if dead and not local_dead_last:
			death_logs.append({"id": NetworkManager.local_peer_id, "name": String(player.get("display_name")), "at_msec": at_msec, "local": true})
			death_ids[NetworkManager.local_peer_id] = at_msec
			print("[DEATH] probe role=%s local id=%d at=%dms" % [role, NetworkManager.local_peer_id, at_msec])
		local_dead_last = dead

	_move_timer -= SAMPLE_INTERVAL
	if _move_timer <= 0.0:
		_move_timer = MOVE_HEARTBEAT_INTERVAL
		_move_heartbeat(at_msec)

	_identity_timer -= SAMPLE_INTERVAL
	if _identity_timer <= 0.0:
		_identity_timer = float(IDENTITY_INTERVAL_MSEC) / 1000.0
		_check_identity(at_msec)

	_sample_crystal(at_msec)
	if at_msec % 10000 < 600:
		print("[HB] probe role=%s frame=%d max_ms=%.0f slow=%d state=%s phase=%s host=%s afk=%s coins=%d" % [
			role, frame_count, max_frame_ms, slow_frames,
			String(game.get("state")),
			String(game.get("debug_phase")),
			str(NetworkManager.is_host), str(afk_reported), last_coins,
		])


func _move_heartbeat(at_msec: int) -> void:
	var bodies := {}
	var player: Variant = game.get("player")
	if player != null and is_instance_valid(player):
		bodies[NetworkManager.local_peer_id] = player
	var remotes: Variant = game.get("remote_players")
	if remotes is Dictionary:
		for id in (remotes as Dictionary).keys():
			var node = (remotes as Dictionary).get(id)
			if node != null and is_instance_valid(node):
				bodies[int(id)] = node
	var bots: Variant = game.get("network_bots")
	if bots is Dictionary:
		for id in (bots as Dictionary).keys():
			var node = (bots as Dictionary).get(id)
			if node != null and is_instance_valid(node):
				bodies[int(id)] = node
	for id in bodies.keys():
		var node: Node3D = bodies[id]
		var position: Vector3 = node.global_position
		var body_name := _display_name(node)
		var is_bot := int(id) < 0
		var moved := 0.0
		if move_prev.has(id):
			moved = (move_prev[id] as Vector3).distance_to(position)
		move_prev[id] = position
		if moved >= 0.10:
			move_last_moved[id] = at_msec
			move_zero_reported.erase(id)
		elif not move_last_moved.has(id):
			move_last_moved[id] = at_msec
		print("[AFK] moved id=%d name=%s moved=%.2fm team=%d bot=%d at=%dms" % [
			int(id), body_name, moved, _team_of(node), 1 if is_bot else 0, at_msec,
		])
		var still_for := at_msec - int(move_last_moved.get(id, at_msec))
		if still_for >= MOVE_ZERO_MSEC:
			var last_report := int(move_zero_reported.get(id, -100000))
			if at_msec - last_report >= MOVE_ZERO_MSEC:
				move_zero_reported[id] = at_msec
				print("[AFK] moved=0 id=%d name=%s for=%dms team=%d bot=%d at=%dms" % [
					int(id), body_name, still_for, _team_of(node), 1 if is_bot else 0, at_msec,
				])


func _sample_crystal(at_msec: int) -> void:
	var state := String(game.get("crystal_state"))
	var carrier: Variant = game.get("carrier")
	var cid := 0
	var cname := ""
	if carrier != null and is_instance_valid(carrier):
		cid = _entity_id(carrier)
		cname = _display_name(carrier)
	var sig := "%s|%d" % [state, cid]
	if sig != last_crystal_sig:
		last_crystal_sig = sig
		crystal_timeline.append({"state": state, "carrier_id": cid, "carrier_name": cname, "at_msec": at_msec})
		print("[CRYSTAL] probe role=%s state=%s carrier_id=%d carrier_name=%s at=%dms" % [
			role, state, cid, cname, at_msec,
		])
		if state == "carried" and last_carrier_state == "carried" and cid != last_carrier_id and last_carrier_id != 0:
			if not death_ids.has(last_carrier_id):
				crystal_owner_changes_without_death += 1
				print("[CRYSTAL] probe OWNER_CHANGE_WITHOUT_DEATH role=%s from=%d to=%d at=%dms" % [
					role, last_carrier_id, cid, at_msec,
				])
		last_carrier_id = cid
		last_carrier_state = state


func _check_identity(at_msec: int) -> void:
	if roster.is_empty():
		return
	var remotes: Variant = game.get("remote_players")
	for id in roster.keys():
		var entry: Dictionary = roster[id]
		var rname := String(entry.get("name", ""))
		var rclass := int(entry.get("class", -1))
		if int(id) == NetworkManager.local_peer_id:
			# The local body shows the profile nickname, not the join name the
			# server put in the roster; only remote bodies are compared.
			continue
		if remotes is Dictionary and (remotes as Dictionary).has(int(id)):
			var remote = (remotes as Dictionary).get(int(id))
			if remote != null and is_instance_valid(remote):
				var body_class := int(remote.get("hero_class")) if bool(remote.get("class_known")) else -1
				var model := String(remote.get("model_path"))
				_compare_identity(int(id), rname, rclass, String(remote.get("display_name")), body_class, model, at_msec)


func _compare_identity(id: int, roster_name: String, roster_class: int, body_name: String, body_class: int, model: String, at_msec: int) -> void:
	var key := "%d" % id
	if body_class < 0:
		return
	if not ident_reported.has(key):
		ident_reported[key] = true
		print("[IDENT] probe role=%s id=%d roster_name=%s roster_class=%d body_name=%s body_class=%d model=%s at=%dms" % [
			role, id, roster_name, roster_class, body_name, body_class, model, at_msec,
		])
	var bad_name := body_name.strip_edges().is_empty() or body_name.begins_with("Игрок ") or body_name.begins_with("Player ")
	if body_name != roster_name or body_class != roster_class or bad_name:
		var mismatch_key := "mismatch_%d" % id
		if not ident_reported.has(mismatch_key):
			ident_reported[mismatch_key] = true
			print("[IDENT] probe MISMATCH role=%s id=%d roster_name=%s/%d body_name=%s/%d bad_name=%s at=%dms" % [
				role, id, roster_name, roster_class, body_name, body_class, str(bad_name), at_msec,
			])


func _on_match_started(_room_id: int, _host_id: int, players: Array) -> void:
	if match_started_usec == 0:
		match_started_usec = Time.get_ticks_usec()
	roster.clear()
	print("[ROSTER] probe role=%s count=%d" % [role, players.size()])
	for entry in players:
		if entry is Dictionary:
			var id := int((entry as Dictionary).get("id", 0))
			roster[id] = (entry as Dictionary).duplicate(true)
			print("[ROSTER] probe role=%s id=%d bot=%s name=%s class=%d team=%d slot=%d" % [
				role, id, str(bool((entry as Dictionary).get("bot", false))),
				String((entry as Dictionary).get("name", "")),
				int((entry as Dictionary).get("class", -1)),
				int((entry as Dictionary).get("team", -1)),
				int((entry as Dictionary).get("slot", -1)),
			])


func _on_match_finished(winning_team: int) -> void:
	_match_finished_at_msec = _live_msec()
	print("[SCORE] probe role=%s match_finished winning_team=%d at=%dms" % [role, winning_team, _match_finished_at_msec])


func _on_disconnected() -> void:
	disconnect_count += 1
	print("[NET] probe disconnected role=%s count=%d at=%dms" % [role, disconnect_count, _live_msec()])


func _on_connection_failed(reason: String) -> void:
	print("[NET] probe connection_failed role=%s reason=%s at=%dms" % [role, reason, _live_msec()])


func _on_host_changed(new_host_id: int) -> void:
	host_changes.append({"new_host_id": new_host_id, "at_msec": _live_msec(), "local_host": NetworkManager.is_host})
	print("[MIGRATE] probe role=%s host_changed new_host=%d local_host=%s at=%dms" % [
		role, new_host_id, str(NetworkManager.is_host), _live_msec(),
	])


func _on_resume_failed(reason: String) -> void:
	resume_failed = reason
	print("[NET] probe resume_failed role=%s reason=%s at=%dms" % [role, reason, _live_msec()])


func _on_attack_denied(target_id: int, skill: String, reason: String) -> void:
	denied_counts[reason] = int(denied_counts.get(reason, 0)) + 1
	print("[NET] attack_denied role=%s target=%d skill=%s reason=%s at=%dms" % [
		role, target_id, skill, reason, _live_msec(),
	])


func _on_remote_damage(source_id: int, target_id: int, amount: float, skill: String, _crit: bool, _stun: float) -> void:
	dmg_events += 1
	dmg_from_sources[source_id] = int(dmg_from_sources.get(source_id, 0)) + 1
	dmg_to_targets[target_id] = int(dmg_to_targets.get(target_id, 0)) + 1
	if source_id < 0 and target_id > 0:
		dmg_bot_to_human += 1
	if source_id > 0 and target_id > 0:
		dmg_human_to_human += 1
	if target_id == NetworkManager.local_peer_id:
		dmg_on_me += 1
	if source_id == NetworkManager.local_peer_id:
		dmg_by_me += 1
	if attack_logs < MAX_ATTACK_LOGS and (source_id < 0 or target_id == NetworkManager.local_peer_id):
		attack_logs += 1
		print("[ATTACK] probe role=%s source=%d target=%d amount=%.0f skill=%s at=%dms" % [
			role, source_id, target_id, amount, skill, _live_msec(),
		])


func _on_remote_attack(_player_id: int, _attack_type: String, _target_id: int) -> void:
	remote_attack_events += 1


func _on_remote_death(player_id_arg: int, source_id: int) -> void:
	if death_ids.has(player_id_arg):
		return
	death_ids[player_id_arg] = _live_msec()
	death_logs.append({"id": player_id_arg, "source_id": source_id, "at_msec": _live_msec()})
	print("[DEATH] probe role=%s remote id=%d source=%d at=%dms" % [
		role, player_id_arg, source_id, _live_msec(),
	])


func _finish(reason: String) -> void:
	if _done:
		return
	_finish_reason = reason
	_done = true
	if _watchdog != null and _watchdog.is_started():
		_watchdog.wait_to_finish()
	var sorted_frames := frame_times.duplicate()
	sorted_frames.sort()
	var p95 := 0.0
	if not sorted_frames.is_empty():
		p95 = float(sorted_frames[mini(int(float(sorted_frames.size() - 1) * 0.95), sorted_frames.size() - 1)])
	tx_at_end = NetworkManager.net_tx_messages
	rx_at_end = NetworkManager.net_rx_messages
	var report := {
		"role": role,
		"tag": tag,
		"name": player_name,
		"class": hero_class,
		"player_id": player_id,
		"ws_url": ws_url,
		"reason": reason,
		"live_msec": _live_msec(),
		"peer_id": NetworkManager.local_peer_id,
		"is_host_end": NetworkManager.is_host,
		"room_id": NetworkManager.room_id,
		"match_finished_at_msec": _match_finished_at_msec,
		"frames": frame_count,
		"max_frame_ms": snappedf(max_frame_ms, 0.1),
		"max_frame_at_msec": max_frame_at_msec,
		"p95_frame_ms": snappedf(p95, 0.1),
		"slow_frames_100": slow_frames_100,
		"slow_frames_500": slow_frames,
		"stall_frames_2000": stall_frames,
		"hang_max_ms": hang_max_ms,
		"hang_events": hang_events,
		"afk_at_msec": afk_at_msec,
		"coins_local": last_coins,
		"gold_local": last_gold,
		"dmg": {
			"events": dmg_events,
			"bot_to_human": dmg_bot_to_human,
			"human_to_human": dmg_human_to_human,
			"on_me": dmg_on_me,
			"by_me": dmg_by_me,
			"from_sources": dmg_from_sources,
			"to_targets": dmg_to_targets,
		},
		"deaths": death_logs,
		"crystal_timeline": crystal_timeline,
		"crystal_owner_changes_without_death": crystal_owner_changes_without_death,
		"net": {
			"disconnect_count": disconnect_count,
			"host_changes": host_changes,
			"resume_failed": resume_failed,
			"denied": denied_counts,
			"tx": tx_at_end,
			"rx": rx_at_end,
		},
		"frozen": frozen,
		"dropped": dropped,
		"freeze": {
			"mode": freeze_mode,
			"at_s": freeze_at,
			"for_s": freeze_for_seconds,
			"from_msec": freeze_start_msec,
			"to_msec": freeze_end_msec,
		},
		"pace_fps": pace_fps,
		"identity": ident_reported,
	}
	print("AFK6_JSON_BEGIN")
	print(JSON.stringify(report, "  "))
	print("AFK6_JSON_END")
	print("AFK6_RESULT role=%s reason=%s frames=%d max_ms=%.1f p95_ms=%.1f slow100=%d slow500=%d stall2000=%d hang_ms=%d afk_ms=%d coins=%d deaths=%d crystal_changes=%d" % [
		role, reason, frame_count, max_frame_ms, p95, slow_frames_100, slow_frames,
		stall_frames, hang_max_ms, afk_at_msec, last_coins, death_logs.size(), crystal_timeline.size(),
	])
	if not out_path.is_empty():
		DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
		var file := FileAccess.open(out_path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(report, "  "))
			file.close()
			print("AFK6_SAVED ", out_path)
	NetworkManager.net_profile = false
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit(0)


func _connect_signal(sig: Signal, callable: Callable) -> void:
	if not sig.is_connected(callable):
		sig.connect(callable)


func _live_msec() -> int:
	if live_usec == 0:
		return 0
	return int(float(Time.get_ticks_usec() - live_usec) / 1000.0)


func at_msec_float() -> int:
	return _live_msec()


func _entity_id(node: Variant) -> int:
	if node == null or not is_instance_valid(node):
		return 0
	if game != null and is_instance_valid(game) and node == game.get("player"):
		return NetworkManager.local_peer_id
	if node is Node and (node as Node).get("peer_id") != null:
		return int((node as Node).get("peer_id"))
	if node is Node and (node as Node).get("network_id") != null:
		return int((node as Node).get("network_id"))
	return 0


func _team_of(node: Variant) -> int:
	if node != null and is_instance_valid(node):
		var value: Variant = (node as Node).get("team")
		if value != null:
			return int(value)
	return -1


func _display_name(node: Variant) -> String:
	if node == null or not is_instance_valid(node):
		return ""
	var value: Variant = (node as Node).get("display_name")
	return String(value) if value != null else ""


func _on_connection_state_changed(_state: int) -> void:
	pass
