extends Node3D

## "One player left, bots froze for everyone" reproduction probe.
##
## Three real clients against a local Go server, exactly like a live match:
##   leaver  - joins FIRST (the server makes it the room host, so its local AI
##             owns every bot), runs the match and hard-quits at --leave-at
##             seconds after live. Its socket dies mid-match.
##   keeper  - joins second. The leaver's drop moves the host role here, so it
##             must adopt the bots and keep them walking.
##   guest   - joins third, stays a guest; its bot puppets must keep moving
##             via the keeper's bot_states.
##
## Run windowed (the match scene needs rendering), one process per role:
##   godot_console --path . tools/NetLeftProbe.tscn -- --role=keeper --pid=102 \
##     --ws=ws://127.0.0.1:8090/ws --leave-at=6 --seconds=22 --out=...json
##
## PASS per surviving client: bots moved > 1 m in the 5 s window right after
## host_changed (migration), > 1 m in the 5 s window after a late bot_roster
## (grace expiry / replacement bot), > 1 m before the drop (harness sanity),
## and tx <= 200 msg/s over the live span. See tools/run_net_left.ps1.

const MAIN_SCENE := "res://scenes/Main.tscn"
const SAMPLE_INTERVAL := 0.25
const WINDOW_MARGIN_MSEC := 500
const WINDOW_SPAN_MSEC := 5500
const MIN_MOVED_METERS := 1.0
const MAX_TX_PER_SECOND := 200.0

var role := "keeper"
var ws_url := "ws://127.0.0.1:8090/ws"
var player_name := "Probe"
var player_id := 101
var hero_class := 0
var team := 0
var leave_at_seconds := 6.0
var run_seconds := 22.0
var out_path := ""
var tag := "run"
var target_size := Vector2i(960, 540)

var game: Node = null
var live_usec := 0
var leaver_quit := false
# Signal timestamps in msec relative to live.
var host_changed_at_msec := -1
var roster_at_msec := -1
# Bot trajectories: id -> Array of [msec_from_live, Vector3].
var trajectories: Dictionary = {}
var sample_timer := 0.0
var fail_reasons: Array[String] = []
var match_started_usec := 0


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
		elif arg.begins_with("--leave-at="):
			leave_at_seconds = maxf(3.0, float(arg.trim_prefix("--leave-at=")))
		elif arg.begins_with("--seconds="):
			run_seconds = maxf(leave_at_seconds + 10.0, float(arg.trim_prefix("--seconds=")))
		elif arg.begins_with("--out="):
			out_path = arg.trim_prefix("--out=")
		elif arg == "--dry":
			print("NET_LEFT_DRY_OK role=%s class=%d" % [role, hero_class])
			get_tree().quit()
			return

	if target_size.x < 500:
		DeviceProfile.mobile_ui = true
		DeviceProfile.touch_controls = true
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
	NetworkManager.net_profile = true
	if not NetworkManager.match_started.is_connected(_on_match_started):
		NetworkManager.match_started.connect(_on_match_started)
	if not NetworkManager.host_changed.is_connected(_on_host_changed):
		NetworkManager.host_changed.connect(_on_host_changed)
	if not NetworkManager.bot_roster_received.is_connected(_on_bot_roster):
		NetworkManager.bot_roster_received.connect(_on_bot_roster)
	var error := NetworkManager.connect_to_server(hero_class, team, player_name, player_id)
	if error != OK:
		printerr("NET_LEFT connect error=%d" % error)
		get_tree().quit(2)
		return
	var deadline := Time.get_ticks_usec() + 90_000_000
	while match_started_usec == 0 and Time.get_ticks_usec() < deadline:
		await get_tree().process_frame
	if match_started_usec == 0:
		printerr("NET_LEFT no match_start")
		get_tree().quit(3)
		return

	var packed := load(MAIN_SCENE) as PackedScene
	if packed == null:
		printerr("NET_LEFT cannot load Main.tscn")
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
		printerr("NET_LEFT never reached live state=%s" % String(game.get("state")))
		get_tree().quit(5)
		return
	live_usec = Time.get_ticks_usec()
	print("NET_LEFT live role=%s peer=%d host=%s players=%d" % [
		role, NetworkManager.local_peer_id, str(NetworkManager.is_host),
		NetworkManager.match_players.size(),
	])
	if role == "leaver":
		await _leaver_loop()
		return
	await _survivor_loop()
	_report()


func _leaver_loop() -> void:
	# The host side until the drop: bots must already be walking, or the drop
	# test below proves nothing. Sample them like a survivor for the log.
	var quit_at_usec := live_usec + int(leave_at_seconds * 1_000_000.0)
	while Time.get_ticks_usec() < quit_at_usec:
		await get_tree().process_frame
	var moved := _window_moved(1000, int(leave_at_seconds * 1000.0) - 500)
	print("NET_LEFT leaver host_pre_drop_moved=%.2fm bots=%d" % [
		moved["max"], _bot_count(),
	])
	print("NET_LEFT leaver quitting (socket dies now)")
	NetworkManager.net_profile = false
	await RenderingServer.frame_post_draw
	get_tree().quit(0)


func _survivor_loop() -> void:
	var end_usec := live_usec + int(run_seconds * 1_000_000.0)
	while Time.get_ticks_usec() < end_usec:
		await get_tree().process_frame


func _process(delta: float) -> void:
	if live_usec == 0 or game == null:
		return
	sample_timer -= delta
	if sample_timer > 0.0:
		return
	sample_timer = SAMPLE_INTERVAL
	_sample_bots()


## One sample per bot per SAMPLE_INTERVAL. On the keeper the same bot id moves
## from a RemotePlayer puppet (guest view) to a local HeroUnit (adopted host
## view); the trajectory follows whichever side currently owns the body, so
## movement across the migration window stays comparable.
func _sample_bots() -> void:
	var bots: Variant = game.get("network_bots")
	var remotes: Variant = game.get("remote_players")
	var now_msec := int(float(Time.get_ticks_usec() - live_usec) / 1000.0)
	if bots is Dictionary and not (bots as Dictionary).is_empty():
		for bot_id in (bots as Dictionary).keys():
			var bot = (bots as Dictionary).get(bot_id)
			if bot == null or not is_instance_valid(bot):
				continue
			_record_sample(int(bot_id), (bot as Node3D).global_position, now_msec)
	if remotes is Dictionary:
		for bot_id in (remotes as Dictionary).keys():
			if bots is Dictionary and (bots as Dictionary).has(bot_id):
				continue
			var remote = (remotes as Dictionary).get(bot_id)
			if remote == null or not is_instance_valid(remote):
				continue
			if int(bot_id) >= 0 and not bool(remote.get("is_bot")):
				continue
			_record_sample(int(bot_id), (remote as Node3D).global_position, now_msec)


func _record_sample(bot_id: int, position: Vector3, now_msec: int) -> void:
	if not trajectories.has(bot_id):
		trajectories[bot_id] = []
	(trajectories[bot_id] as Array).append([now_msec, position])


func _bot_count() -> int:
	var bots: Variant = game.get("network_bots")
	return (bots as Dictionary).size() if bots is Dictionary else 0


## Distance a bot covered inside [from_msec, to_msec]: first sample inside
## the window against the last one. A bot adopted mid-window is measured from
## its first appearance, which is the honest number for "it kept walking".
func _window_moved(from_msec: int, to_msec: int) -> Dictionary:
	var per_bot := {}
	for bot_id in trajectories.keys():
		var samples: Array = trajectories[bot_id]
		var first: Vector3 = Vector3.INF
		var last: Vector3 = Vector3.INF
		for entry in samples:
			var at := int(entry[0])
			if at < from_msec or at > to_msec:
				continue
			if first == Vector3.INF:
				first = entry[1]
			last = entry[1]
		if first != Vector3.INF and last != Vector3.INF:
			per_bot[int(bot_id)] = snappedf(first.distance_to(last), 0.01)
	var values: Array[float] = []
	for bot_id in per_bot.keys():
		values.append(float(per_bot[bot_id]))
	values.sort()
	if values.is_empty():
		return {"count": 0, "max": 0.0, "min": 0.0, "median": 0.0, "per_bot": {}}
	return {
		"count": values.size(),
		"max": values[values.size() - 1],
		"min": values[0],
		"median": values[int(float(values.size() - 1) * 0.5)],
		"per_bot": per_bot,
	}


func _on_match_started(_room_id: int, _host_id: int, _players: Array) -> void:
	if match_started_usec == 0:
		match_started_usec = Time.get_ticks_usec()


func _on_host_changed(_new_host_id: int) -> void:
	if live_usec == 0:
		return
	var now_msec := int(float(Time.get_ticks_usec() - live_usec) / 1000.0)
	if host_changed_at_msec < 0:
		host_changed_at_msec = now_msec
		print("NET_LEFT host_changed at live+%dms new_host=%d local=%s" % [
			now_msec, _new_host_id, str(NetworkManager.is_host),
		])


func _on_bot_roster(_bots: Array) -> void:
	if live_usec == 0 or host_changed_at_msec < 0:
		return
	var now_msec := int(float(Time.get_ticks_usec() - live_usec) / 1000.0)
	if roster_at_msec < 0:
		roster_at_msec = now_msec
		print("NET_LEFT bot_roster at live+%dms (grace expired, replacement bot)" % now_msec)


func _report() -> void:
	var live_msec := int(float(Time.get_ticks_usec() - live_usec) / 1000.0)
	var pre_window := _window_moved(1000, int(leave_at_seconds * 1000.0) - 500)
	var migration := {"count": 0, "max": 0.0, "min": 0.0, "median": 0.0, "per_bot": {}}
	var roster := {"count": 0, "max": 0.0, "min": 0.0, "median": 0.0, "per_bot": {}}
	if host_changed_at_msec >= 0:
		migration = _window_moved(
			host_changed_at_msec + WINDOW_MARGIN_MSEC,
			host_changed_at_msec + WINDOW_SPAN_MSEC
		)
	if roster_at_msec >= 0:
		roster = _window_moved(
			roster_at_msec + WINDOW_MARGIN_MSEC,
			roster_at_msec + WINDOW_SPAN_MSEC
		)
	var tx_messages := NetworkManager.net_tx_messages
	var tx_per_second := float(tx_messages) / maxf(float(live_msec) / 1000.0, 0.001)
	var tx_by_type := {}
	for key in NetworkManager.net_tx_count.keys():
		tx_by_type[String(key)] = int(NetworkManager.net_tx_count.get(key, 0))

	if pre_window["max"] < MIN_MOVED_METERS:
		fail_reasons.append("pre-drop bots did not move (%.2fm) - harness sanity failed" % float(pre_window["max"]))
	if host_changed_at_msec < 0:
		fail_reasons.append("host_changed never arrived after the leaver quit")
	else:
		if migration["count"] == 0:
			fail_reasons.append("no bot bodies existed in the 5 s after host_changed")
		elif float(migration["max"]) < MIN_MOVED_METERS:
			fail_reasons.append("bots moved %.2fm in the 5 s after host_changed (need > 1 m)" % float(migration["max"]))
		if roster_at_msec >= 0 and float(roster["max"]) < MIN_MOVED_METERS:
			fail_reasons.append("bots moved %.2fm in the 5 s after the replacement roster (need > 1 m)" % float(roster["max"]))
	if tx_per_second > MAX_TX_PER_SECOND:
		fail_reasons.append("tx rate %.0f/s above the %d/s budget" % [tx_per_second, int(MAX_TX_PER_SECOND)])

	var report := {
		"role": role,
		"tag": tag,
		"ws_url": ws_url,
		"is_host": NetworkManager.is_host,
		"local_peer_id": NetworkManager.local_peer_id,
		"live_msec": live_msec,
		"host_changed_at_msec": host_changed_at_msec,
		"roster_at_msec": roster_at_msec,
		"bots_local_end": _bot_count(),
		"windows": {
			"pre_drop_moved": pre_window,
			"after_host_change_moved": migration,
			"after_roster_moved": roster,
		},
		"tx": {
			"messages": tx_messages,
			"per_second": snappedf(tx_per_second, 0.1),
			"by_type": tx_by_type,
		},
		"fail_reasons": fail_reasons,
	}
	print("NET_LEFT_JSON_BEGIN")
	print(JSON.stringify(report, "  "))
	print("NET_LEFT_JSON_END")
	var passed := fail_reasons.is_empty()
	print("NET_LEFT_RESULT=%s role=%s moved_migration=%.2fm moved_roster=%.2fm tx_per_s=%.1f" % [
		"PASS" if passed else "FAIL", role,
		float(migration["max"]), float(roster["max"]), tx_per_second,
	])
	if not out_path.is_empty():
		DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
		var file := FileAccess.open(out_path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(report, "  "))
			file.close()
			print("NET_LEFT_SAVED ", out_path)
	NetworkManager.net_profile = false
	await RenderingServer.frame_post_draw
	get_tree().quit(0 if passed else 1)
