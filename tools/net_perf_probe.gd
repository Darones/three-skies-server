extends Node3D

## Network real-match perf probe (host or guest), measured on the real client.
##
## It connects to the real Go server, waits for the 30 s matchmaking countdown,
## then opens the real Main.tscn in network mode and measures frame time plus
## the main-thread network cost (_drain_packets, JSON.parse_string, the whole
## message handler), split by packet type. Run exactly one instance per process:
##
##   godot_console --path . tools/NetPerfProbe.tscn -- --role=host --tag=solo \
##     --ws=ws://127.0.0.1:8090/ws --pid=101 --name=Host --class=0 --team=0 \
##     --seconds=20 --out=C:/.../docs/qa-net-perf-2026-11-28/solo.json
##
##   ... --role=guest --pid=102 --name=Guest --class=1 --team=1 ...
##
## Start the host first, the guest 2-4 s later so they share one room. Bots fill
## the remaining slots, exactly like a live match. The probe never changes game
## rules: it only reads state and timing.

const MAIN_SCENE := "res://scenes/Main.tscn"
const HITCH_MS := 33.34
const BIG_HITCH_MS := 50.0

var role := "host"
var tag := "run"
var ws_url := "ws://127.0.0.1:8090/ws"
var player_name := "Probe"
var player_id := 101
var hero_class := 0
var team := 0
var target_size := Vector2i(1280, 720)
var force_mobile := false
var quality := ""
var no_vsync := true
var run_seconds := 20.0
var out_path := ""

var game: Node = null
var phase := "boot"
var connect_started_usec := 0
var connected_usec := 0
var match_start_usec := 0
var live_usec := 0
var frame_usec := 0
var frames: Array = []
var hitches: Array = []
var monitor_max: Dictionary = {}
var monitor_sum: Dictionary = {}
var monitor_count := 0
var last_drain_usec := 0
var last_parse_usec := 0
var last_handle_usec := 0
var lobby_rx := {}
var lobby_rx_seconds := 0.0
var scene_load_ms := 0.0
var scene_instantiate_ms := 0.0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--role="):
			role = arg.trim_prefix("--role=")
		elif arg.begins_with("--tag="):
			tag = arg.trim_prefix("--tag=")
		elif arg.begins_with("--ws="):
			ws_url = arg.trim_prefix("--ws=")
		elif arg.begins_with("--name="):
			player_name = arg.trim_prefix("--name=")
		elif arg.begins_with("--pid="):
			player_id = int(arg.trim_prefix("--pid="))
		elif arg.begins_with("--class="):
			hero_class = clampi(int(arg.trim_prefix("--class=")), 0, 2)
		elif arg.begins_with("--team="):
			team = clampi(int(arg.trim_prefix("--team=")), 0, 1)
		elif arg.begins_with("--layout="):
			var parts := arg.trim_prefix("--layout=").split("x")
			if parts.size() == 2:
				target_size = Vector2i(int(parts[0]), int(parts[1]))
		elif arg == "--mobile":
			force_mobile = true
		elif arg.begins_with("--quality="):
			quality = arg.trim_prefix("--quality=")
		elif arg == "--novsync":
			no_vsync = true
		elif arg == "--vsync":
			no_vsync = false
		elif arg.begins_with("--seconds="):
			run_seconds = maxf(5.0, float(arg.trim_prefix("--seconds=")))
		elif arg.begins_with("--out="):
			out_path = arg.trim_prefix("--out=")
		elif arg == "--dry":
			print("NET_PERF_DRY_OK role=%s class=%d" % [role, hero_class])
			get_tree().quit()
			return

	if force_mobile or target_size.x < 500:
		DeviceProfile.mobile_ui = true
		DeviceProfile.touch_controls = true
		get_tree().root.content_scale_size = Vector2i(960, 540)
	else:
		DeviceProfile.mobile_ui = false
		get_tree().root.content_scale_size = target_size
	if not quality.is_empty() and DeviceProfile.QUALITY_VALUES.has(quality):
		DeviceProfile.graphics_quality = quality
		DeviceProfile.quality_override = "" if quality != "full" else "full"
	DeviceProfile.apply_graphics_quality()
	DisplayServer.window_set_size(target_size)
	if no_vsync:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
	for _i in 3:
		await get_tree().process_frame
	await _run()


func _run() -> void:
	phase = "connect"
	connect_started_usec = Time.get_ticks_usec()
	NetworkManager.ws_url = ws_url
	NetworkManager.net_profile = true
	_net_reset()
	if not NetworkManager.connection_succeeded.is_connected(_on_connected):
		NetworkManager.connection_succeeded.connect(_on_connected)
	if not NetworkManager.match_started.is_connected(_on_match_started):
		NetworkManager.match_started.connect(_on_match_started)
	var error := NetworkManager.connect_to_server(hero_class, team, player_name, player_id)
	if error != OK:
		printerr("NET_PERF connect error=%d" % error)
		get_tree().quit(2)
		return
	var deadline := Time.get_ticks_usec() + 70_000_000
	while match_start_usec == 0 and Time.get_ticks_usec() < deadline:
		await get_tree().process_frame
	if match_start_usec == 0:
		printerr("NET_PERF no match_start (connected=%s)" % str(connected_usec > 0))
		get_tree().quit(3)
		return

	# Everything the lobby did before the fight: this is the "second human just
	# joined" window. The probe scene is idle, so these numbers are pure network.
	lobby_rx = _net_snapshot()
	lobby_rx_seconds = float(match_start_usec - maxi(connected_usec, connect_started_usec)) / 1_000_000.0

	phase = "scene_load"
	var load_started := Time.get_ticks_usec()
	var packed := load(MAIN_SCENE) as PackedScene
	scene_load_ms = float(Time.get_ticks_usec() - load_started) / 1000.0
	if packed == null:
		printerr("NET_PERF cannot load Main.tscn")
		get_tree().quit(4)
		return

	get_tree().set_meta("network_play", true)
	get_tree().set_meta("network_host", NetworkManager.is_host)
	get_tree().set_meta("network_room_id", NetworkManager.room_id)
	get_tree().set_meta("network_match_players", NetworkManager.match_players)
	get_tree().set_meta("selected_class", hero_class)
	get_tree().set_meta("selected_team", team)
	get_tree().set_meta("battle_prewarmed", true)
	get_tree().set_meta("network_probe", true)

	phase = "scene_instantiate"
	var instantiate_started := Time.get_ticks_usec()
	game = packed.instantiate()
	add_child(game)
	for _i in 2:
		await get_tree().process_frame
	scene_instantiate_ms = float(Time.get_ticks_usec() - instantiate_started) / 1000.0

	phase = "start_match"
	var live_deadline := Time.get_ticks_usec() + 45_000_000
	while String(game.get("state")) != "live" and Time.get_ticks_usec() < live_deadline:
		await get_tree().process_frame
	if String(game.get("state")) != "live":
		printerr("NET_PERF never reached live, state=%s" % String(game.get("state")))
		get_tree().quit(5)
		return
	live_usec = Time.get_ticks_usec()
	frame_usec = live_usec
	phase = "live"
	# Reset the cumulative counters at the live frame: the report separates the
	# lobby traffic above from the in-match traffic below.
	_net_reset()

	var end_usec := live_usec + int(run_seconds * 1_000_000.0)
	while Time.get_ticks_usec() < end_usec:
		await get_tree().process_frame

	_report()
	NetworkManager.net_profile = false
	await RenderingServer.frame_post_draw
	get_tree().quit()


func _on_connected() -> void:
	connected_usec = Time.get_ticks_usec()


func _on_match_started(_room_id: int, _host_id: int, _players: Array) -> void:
	if match_start_usec == 0:
		match_start_usec = Time.get_ticks_usec()


func _process(_delta: float) -> void:
	if phase != "live" or game == null:
		return
	var now := Time.get_ticks_usec()
	var frame_ms := float(now - frame_usec) / 1000.0
	frame_usec = now
	var elapsed_ms := float(now - live_usec) / 1000.0
	if elapsed_ms < 0.0:
		return

	var drain_usec := NetworkManager.net_drain_usec_total - last_drain_usec
	var parse_usec := NetworkManager.net_parse_usec_total - last_parse_usec
	var handle_usec := NetworkManager.net_handle_usec_total - last_handle_usec
	last_drain_usec = NetworkManager.net_drain_usec_total
	last_parse_usec = NetworkManager.net_parse_usec_total
	last_handle_usec = NetworkManager.net_handle_usec_total

	frames.append([
		snappedf(elapsed_ms, 1.0),
		snappedf(frame_ms, 0.01),
		snappedf(float(drain_usec) / 1000.0, 0.001),
		snappedf(float(parse_usec) / 1000.0, 0.001),
		snappedf(float(handle_usec) / 1000.0, 0.001),
	])
	if frame_ms >= HITCH_MS:
		hitches.append({
			"ms": snappedf(elapsed_ms, 1.0),
			"frame_ms": snappedf(frame_ms, 0.01),
			"drain_ms": snappedf(float(drain_usec) / 1000.0, 0.001),
			"parse_ms": snappedf(float(parse_usec) / 1000.0, 0.001),
			"handle_ms": snappedf(float(handle_usec) / 1000.0, 0.001),
			"remotes": _count_remotes(),
		})
	_collect_monitors()


func _collect_monitors() -> void:
	var values := {
		"nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"draws": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"primitives": Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		"physics_ms": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		"process_ms": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		"static_mb": Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
		"video_mb": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
	}
	for key in values.keys():
		var value := float(values[key])
		monitor_max[key] = maxf(float(monitor_max.get(key, 0.0)), value)
		monitor_sum[key] = float(monitor_sum.get(key, 0.0)) + value
	monitor_count += 1


func _count_remotes() -> int:
	if game == null or not is_instance_valid(game):
		return 0
	var remotes: Variant = game.get("remote_players")
	return (remotes as Dictionary).size() if remotes is Dictionary else 0


func _net_reset() -> void:
	NetworkManager.net_rx_count.clear()
	NetworkManager.net_rx_bytes.clear()
	NetworkManager.net_tx_count.clear()
	NetworkManager.net_tx_bytes.clear()
	NetworkManager.net_rx_messages = 0
	NetworkManager.net_rx_total_bytes = 0
	NetworkManager.net_tx_messages = 0
	NetworkManager.net_tx_total_bytes = 0
	NetworkManager.net_parse_usec_total = 0
	NetworkManager.net_parse_usec_max = 0
	NetworkManager.net_handle_usec_total = 0
	NetworkManager.net_handle_usec_max = 0
	NetworkManager.net_drain_usec_total = 0
	NetworkManager.net_drain_usec_max = 0
	NetworkManager.net_drain_calls = 0
	NetworkManager.net_drain_frames = 0
	last_drain_usec = 0
	last_parse_usec = 0
	last_handle_usec = 0


func _net_snapshot() -> Dictionary:
	var by_type := {}
	for key in NetworkManager.net_rx_count.keys():
		by_type[String(key)] = {
			"count": int(NetworkManager.net_rx_count.get(key, 0)),
			"bytes": int(NetworkManager.net_rx_bytes.get(key, 0)),
		}
	return {
		"messages": NetworkManager.net_rx_messages,
		"bytes": NetworkManager.net_rx_total_bytes,
		"by_type": by_type,
	}


func _net_tx_snapshot() -> Dictionary:
	var by_type := {}
	for key in NetworkManager.net_tx_count.keys():
		by_type[String(key)] = {
			"count": int(NetworkManager.net_tx_count.get(key, 0)),
			"bytes": int(NetworkManager.net_tx_bytes.get(key, 0)),
		}
	return {
		"messages": NetworkManager.net_tx_messages,
		"bytes": NetworkManager.net_tx_total_bytes,
		"by_type": by_type,
	}


func _window_stats(from_ms: float, to_ms: float) -> Dictionary:
	var values: Array[float] = []
	var drain_values: Array[float] = []
	var parse_values: Array[float] = []
	var handle_values: Array[float] = []
	for entry in frames:
		var at := float(entry[0])
		if at >= from_ms and at < to_ms:
			values.append(float(entry[1]))
			drain_values.append(float(entry[2]))
			parse_values.append(float(entry[3]))
			handle_values.append(float(entry[4]))
	if values.is_empty():
		return {}
	values.sort()
	drain_values.sort()
	parse_values.sort()
	handle_values.sort()
	var total := 0.0
	var spikes := 0
	var big_spikes := 0
	for value in values:
		total += value
		if value > HITCH_MS:
			spikes += 1
		if value > BIG_HITCH_MS:
			big_spikes += 1
	return {
		"frames": values.size(),
		"avg_ms": snappedf(total / float(values.size()), 0.01),
		"p50_ms": snappedf(values[int(float(values.size() - 1) * 0.50)], 0.01),
		"p95_ms": snappedf(values[mini(values.size() - 1, int(float(values.size()) * 0.95))], 0.01),
		"p99_ms": snappedf(values[mini(values.size() - 1, int(float(values.size()) * 0.99))], 0.01),
		"max_ms": snappedf(values[values.size() - 1], 0.01),
		"fps_avg": snappedf(1000.0 / maxf(0.01, total / float(values.size())), 0.1),
		"spikes_33": spikes,
		"spikes_50": big_spikes,
		"drain_ms_avg": snappedf(_sorted_avg(drain_values), 0.005),
		"drain_ms_max": snappedf(drain_values[drain_values.size() - 1], 0.005),
		"parse_ms_avg": snappedf(_sorted_avg(parse_values), 0.005),
		"parse_ms_max": snappedf(parse_values[parse_values.size() - 1], 0.005),
		"handle_ms_avg": snappedf(_sorted_avg(handle_values), 0.005),
		"handle_ms_max": snappedf(handle_values[handle_values.size() - 1], 0.005),
	}


func _sorted_avg(sorted_values: Array[float]) -> float:
	if sorted_values.is_empty():
		return 0.0
	var total := 0.0
	for value in sorted_values:
		total += value
	return total / float(sorted_values.size())


func _report() -> void:
	var monitors := {}
	for key in monitor_max.keys():
		monitors[key] = {
			"max": snappedf(float(monitor_max[key]), 0.01),
			"avg": snappedf(float(monitor_sum[key]) / float(maxi(1, monitor_count)), 0.01),
		}
	var remotes: Variant = game.get("remote_players") if game != null else {}
	var heroes: Variant = game.get("heroes") if game != null else []
	var bots: Variant = game.get("network_bots") if game != null else {}
	var bushes: Variant = game.get("bush_zones") if game != null else []
	var live_seconds := float(Time.get_ticks_usec() - live_usec) / 1_000_000.0
	var rx := _net_snapshot()
	var tx := _net_tx_snapshot()
	var report := {
		"role": role,
		"tag": tag,
		"scenario": "%s_%s" % [role, tag],
		"ws_url": ws_url,
		"window": [target_size.x, target_size.y],
		"mobile": DeviceProfile.mobile_ui,
		"quality": DeviceProfile.effective_quality(),
		"novsync": no_vsync,
		"os": OS.get_name(),
		"server_protocol": NetworkManager.server_protocol,
		"is_host": NetworkManager.is_host,
		"room_id": NetworkManager.room_id,
		"local_peer_id": NetworkManager.local_peer_id,
		"counts": {
			"heroes": (heroes as Array).size() if heroes is Array else 0,
			"network_bots": (bots as Dictionary).size() if bots is Dictionary else 0,
			"remote_players": (remotes as Dictionary).size() if remotes is Dictionary else 0,
			"bush_zones": (bushes as Array).size() if bushes is Array else 0,
		},
		"timings": {
			"connect_ms": snappedf(float(maxi(0, connected_usec - connect_started_usec)) / 1000.0, 0.1),
			"wait_for_match_ms": snappedf(float(maxi(0, match_start_usec - connect_started_usec)) / 1000.0, 0.1),
			"scene_load_ms": snappedf(scene_load_ms, 0.1),
			"scene_instantiate_ms": snappedf(scene_instantiate_ms, 0.1),
			"scene_to_live_ms": snappedf(float(live_usec - match_start_usec) / 1000.0, 0.1),
			"measured_seconds": snappedf(live_seconds, 0.01),
		},
		"lobby_net": _rate_dict(lobby_rx, lobby_rx_seconds),
		"live_net_rx": _rate_dict(rx, live_seconds),
		"live_net_tx": _rate_dict(tx, live_seconds),
		"net_totals": {
			"rx_messages": NetworkManager.net_rx_messages,
			"rx_bytes": NetworkManager.net_rx_total_bytes,
			"tx_messages": NetworkManager.net_tx_messages,
			"tx_bytes": NetworkManager.net_tx_total_bytes,
			"drain_calls": NetworkManager.net_drain_calls,
			"drain_frames": NetworkManager.net_drain_frames,
			"parse_usec_max": NetworkManager.net_parse_usec_max,
			"handle_usec_max": NetworkManager.net_handle_usec_max,
			"drain_usec_max": NetworkManager.net_drain_usec_max,
		},
		"frames": {
			"first_2s": _window_stats(0.0, 2000.0),
			"first_5s": _window_stats(0.0, 5000.0),
			"first_10s": _window_stats(0.0, 10000.0),
			"all": _window_stats(0.0, 1.0e9),
		},
		"monitors": monitors,
		"hitch_count": hitches.size(),
		"hitches": hitches.slice(0, 60),
	}
	var text := JSON.stringify(report, "  ")
	print("NET_PERF_JSON_BEGIN")
	print(text)
	print("NET_PERF_JSON_END")
	if not out_path.is_empty():
		DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
		var file := FileAccess.open(out_path, FileAccess.WRITE)
		if file != null:
			file.store_string(text)
			file.close()
			print("NET_PERF_SAVED ", out_path)


func _rate_dict(snapshot: Dictionary, seconds: float) -> Dictionary:
	var messages := int(snapshot.get("messages", 0))
	var bytes := int(snapshot.get("bytes", 0))
	var by_type: Dictionary = snapshot.get("by_type", {})
	var result := {
		"seconds": snappedf(seconds, 0.01),
		"messages": messages,
		"msgs_per_s": snappedf(float(messages) / maxf(seconds, 0.001), 0.1),
		"bytes": bytes,
		"kb_per_s": snappedf(float(bytes) / 1024.0 / maxf(seconds, 0.001), 0.01),
		"by_type": {},
	}
	var type_table := {}
	for key in by_type.keys():
		var entry: Dictionary = by_type[key]
		type_table[key] = {
			"count": int(entry.get("count", 0)),
			"msgs_per_s": snappedf(float(entry.get("count", 0)) / maxf(seconds, 0.001), 0.1),
			"bytes": int(entry.get("bytes", 0)),
			"kb_per_s": snappedf(float(entry.get("bytes", 0)) / 1024.0 / maxf(seconds, 0.001), 0.01),
			"avg_bytes": snappedf(float(entry.get("bytes", 0)) / maxf(float(entry.get("count", 1)), 1.0), 0.1),
		}
	result["by_type"] = type_table
	return result
