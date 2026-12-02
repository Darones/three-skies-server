extends Node

## Freeze reproduction probe (2026-12-02). One real client per process against a
## local Go server; three of these make a 3x3 match.
##
## Unlike net_left_probe, the game is opened as the CURRENT scene
## (change_scene_to_file), exactly like the live flow. That matters: when the
## match ends, game.gd replaces itself with ResultsScreen, and a probe that was
## the current scene would die with it instead of proving the results path.
## The Watcher lives on SceneTree.root, survives every scene change, and:
##   - prints the game's [HB] heartbeat (game.gd --hb) plus its own every 1 s;
##   - runs a WATCHDOG THREAD: no main-thread tick for 2.5 s prints
##     [HB] WATCHDOG HANG with the phase the game was last in;
##   - counts frames >= 500 ms / >= 2000 ms across Main AND ResultsScreen;
##   - optionally hard-quits at --kill-at=N seconds after live (host drop).
##
## Run (3 processes):
##   godot_console --path . tools/FreezeProbe.tscn -- --role=host --pid=101 \
##     --name=Host --class=0 --team=0 --ws=ws://127.0.0.1:8090/ws --seconds=180 --hb

const MAIN_SCENE := "res://scenes/Main.tscn"

var role := "guest"
var ws_url := "ws://127.0.0.1:8090/ws"
var player_name := "Probe"
var player_id := 101
var hero_class := 0
var team := 0
var run_seconds := 180.0
var kill_at := 0.0
var out_path := ""
var tag := "run"
var target_size := Vector2i(960, 540)

var watcher: Node = null
var match_started_usec := 0


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		# The web probe takes its role from the URL: /?role=ok&pid=102&...
		var query := String(JavaScriptBridge.eval("window.location.search", true))
		for pair in query.trim_prefix("?").split("&", false):
			var eq := pair.find("=")
			if eq > 0:
				args.append("--" + pair.substr(0, eq) + "=" + pair.substr(eq + 1).uri_decode())
	for arg in args:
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
		elif arg.begins_with("--kill-at="):
			kill_at = maxf(0.0, float(arg.trim_prefix("--kill-at=")))
		elif arg.begins_with("--out="):
			out_path = arg.trim_prefix("--out=")

	get_tree().root.content_scale_size = Vector2i(960, 540)
	if DeviceProfile.QUALITY_VALUES.has("low"):
		DeviceProfile.graphics_quality = "low"
		DeviceProfile.quality_override = ""
	DeviceProfile.apply_graphics_quality()
	DisplayServer.window_set_size(target_size)
	Engine.max_fps = 30
	for _i in 3:
		await get_tree().process_frame
	# The watcher is a child of root, not of this scene: change_scene_to_file
	# below frees this node, and the watcher has to outlive Main.
	watcher = Watcher.new()
	watcher.name = "FreezeWatcher"
	watcher.role = role
	watcher.hero_class = hero_class
	watcher.team = team
	watcher.run_seconds = run_seconds
	watcher.kill_at = kill_at
	watcher.out_path = out_path
	watcher.tag = tag
	get_tree().root.add_child(watcher)
	await get_tree().process_frame
	await _run()


func _run() -> void:
	NetworkManager.ws_url = ws_url
	NetworkManager.net_profile = true
	if not NetworkManager.match_started.is_connected(_on_match_started):
		NetworkManager.match_started.connect(_on_match_started)
	var error := NetworkManager.connect_to_server(hero_class, team, player_name, player_id)
	if error != OK:
		printerr("FREEZE connect error=%d" % error)
		watcher.finish(false, "connect_error")
		return
	var deadline := Time.get_ticks_usec() + 90_000_000
	while match_started_usec == 0 and Time.get_ticks_usec() < deadline:
		await get_tree().process_frame
	if match_started_usec == 0:
		printerr("FREEZE no match_start")
		watcher.finish(false, "no_match_start")
		return

	get_tree().set_meta("network_play", true)
	get_tree().set_meta("network_host", NetworkManager.is_host)
	get_tree().set_meta("network_room_id", NetworkManager.room_id)
	get_tree().set_meta("network_match_players", NetworkManager.match_players)
	get_tree().set_meta("battle_prewarmed", true)
	print("FREEZE opening Main role=%s peer=%d host=%s players=%d room=%d" % [
		role, NetworkManager.local_peer_id, str(NetworkManager.is_host),
		NetworkManager.match_players.size(), NetworkManager.room_id,
	])
	# Hands the run over to the watcher: this scene (and this coroutine) is
	# freed by the scene change.
	var change_error := get_tree().change_scene_to_file(MAIN_SCENE)
	if change_error != OK:
		printerr("FREEZE change_scene error=%d" % change_error)
		watcher.finish(false, "change_scene_error")


func _on_match_started(_room_id: int, _host_id: int, _players: Array) -> void:
	if match_started_usec == 0:
		match_started_usec = Time.get_ticks_usec()


## Lives on SceneTree.root for the whole run.
class Watcher extends Node:
	var role := "guest"
	var hero_class := 0
	var team := 0
	var run_seconds := 180.0
	var kill_at := 0.0
	var out_path := ""
	var tag := "run"

	var live_usec := 0
	var frame_count := 0
	var max_frame_ms := 0.0
	var max_frame_at_msec := 0
	var max_frame_scene := ""
	var slow_frames := 0
	var stall_frames := 0
	var last_tick_msec := 0
	var done := false
	var _watchdog: Thread = null
	var _sample_timer := 0.0
	var _last_scene := ""
	var _phase := "boot"
	var _select_ready_since := 0

	func _ready() -> void:
		process_priority = 900
		last_tick_msec = Time.get_ticks_msec()
		# The web build exports with threads disabled: a Thread here would print
		# an error and never run. The main-loop heartbeat is the signal there.
		if not OS.has_feature("web"):
			_watchdog = Thread.new()
			_watchdog.start(_watchdog_loop)

	func _watchdog_loop() -> void:
		while not done:
			OS.delay_msec(250)
			if done:
				return
			if live_usec == 0:
				continue
			var stale := Time.get_ticks_msec() - last_tick_msec
			if stale >= 2500:
				print("[HB] WATCHDOG HANG stale_ms=%d phase=%s role=%s" % [stale, _phase, role])

	func _scene_name() -> String:
		var scene := get_tree().current_scene
		return String(scene.name) if scene != null else "none"

	func _game_phase() -> String:
		var scene := get_tree().current_scene
		if scene == null:
			return "none"
		var value: Variant = scene.get("debug_phase")
		if value != null:
			return String(value)
		return String(scene.name)

	func _process(delta: float) -> void:
		if done:
			return
		last_tick_msec = Time.get_ticks_msec()
		var scene_name := _scene_name()
		if scene_name != _last_scene:
			_last_scene = scene_name
			print("[HB] SCENE -> %s (live=%.0fs)" % [
				scene_name, float(Time.get_ticks_usec() - live_usec) / 1_000_000.0 if live_usec > 0 else -1.0,
			])
		if live_usec == 0:
			var scene := get_tree().current_scene
			var state_value: Variant = scene.get("state") if scene != null else null
			# The live flow starts the match when the player picks a class on the
			# panel, long after Main._ready has built the arena/HUD/pools. Calling
			# it from _ready instead interleaves two coroutines and changes what
			# the warm pass has seen, so wait for the class-select state here.
			if state_value != null and String(state_value) == "select" and scene.get("hud") != null:
				if _select_ready_since == 0:
					_select_ready_since = Time.get_ticks_msec()
				elif Time.get_ticks_msec() - _select_ready_since >= 2000:
					_select_ready_since = -1
					print("FREEZE start_match class=%d team=%d (after Main._ready)" % [hero_class, team])
					scene.call("start_match", hero_class, team)
			if state_value != null and String(state_value) == "live":
				live_usec = Time.get_ticks_usec()
				print("FREEZE live role=%s peer=%d host=%s scene=%s" % [
					role, NetworkManager.local_peer_id, str(NetworkManager.is_host), scene_name,
				])
			return
		frame_count += 1
		var ms := delta * 1000.0
		if ms > max_frame_ms:
			max_frame_ms = ms
			max_frame_at_msec = int(float(Time.get_ticks_usec() - live_usec) / 1000.0)
			max_frame_scene = scene_name
		if ms >= 500.0:
			slow_frames += 1
			print("[HB] PROBE_SLOW frame=%d ms=%.0f at=+%dms scene=%s phase=%s" % [
				frame_count, ms, max_frame_at_msec, scene_name, _game_phase(),
			])
		if ms >= 2000.0:
			stall_frames += 1
		_phase = _game_phase()
		_sample_timer -= delta
		if _sample_timer <= 0.0:
			_sample_timer = 10.0
			print("[HB] probe frame=%d fps=%d max_ms=%.0f slow=%d scene=%s phase=%s host=%s" % [
				frame_count, Engine.get_frames_per_second(), max_frame_ms, slow_frames,
				scene_name, _phase, str(NetworkManager.is_host),
			])
		if kill_at > 0.0 and float(Time.get_ticks_usec() - live_usec) / 1_000_000.0 >= kill_at:
			print("FREEZE role=%s hard quit at live+%.1fs (host drop)" % [role, kill_at])
			NetworkManager.net_profile = false
			finish(true, "killed")
			return
		if float(Time.get_ticks_usec() - live_usec) / 1_000_000.0 >= run_seconds:
			finish(true, "elapsed")

	func finish(alive: bool, reason: String) -> void:
		if done:
			return
		done = true
		if _watchdog != null and _watchdog.is_started():
			_watchdog.wait_to_finish()
		var live_msec := int(float(Time.get_ticks_usec() - live_usec) / 1000.0) if live_usec > 0 else 0
		var report := {
			"role": role,
			"tag": tag,
			"reason": reason,
			"player_id": NetworkManager.local_peer_id,
			"is_host_end": NetworkManager.is_host,
			"live_msec": live_msec,
			"scene_end": _scene_name(),
			"frames": frame_count,
			"max_frame_ms": snappedf(max_frame_ms, 0.1),
			"max_frame_at_msec": max_frame_at_msec,
			"max_frame_scene": max_frame_scene,
			"slow_frames_500": slow_frames,
			"stall_frames_2000": stall_frames,
			"phase_end": _phase,
			"rx": NetworkManager.net_rx_count,
			"tx": NetworkManager.net_tx_count,
		}
		print("FREEZE_JSON_BEGIN")
		print(JSON.stringify(report, "  "))
		print("FREEZE_JSON_END")
		var passed := max_frame_ms < 500.0 and stall_frames == 0
		print("FREEZE_RESULT=%s role=%s max_frame_ms=%.0f slow=%d stalls=%d live=%.0fs scene=%s" % [
			"PASS" if passed else "FAIL", role, max_frame_ms, slow_frames, stall_frames,
			float(live_msec) / 1000.0, _scene_name(),
		])
		if not out_path.is_empty():
			DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
			var file := FileAccess.open(out_path, FileAccess.WRITE)
			if file != null:
				file.store_string(JSON.stringify(report, "  "))
				file.close()
				print("FREEZE_SAVED ", out_path)
		if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
			# The CDP runner reads the verdict and the last phase from the page.
			JavaScriptBridge.eval(
				"document.title = 'FREEZE %s %s'; try { localStorage.setItem('freeze_result', %s); } catch (e) {}" % [
					role, "PASS" if passed else "FAIL", JSON.stringify(JSON.stringify(report)),
				],
				true
			)
		NetworkManager.net_profile = false
		get_tree().quit(0 if passed else 1)
