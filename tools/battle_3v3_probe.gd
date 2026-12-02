extends Node

## End-to-end 3v3 probe (2026-12-03, test-only harness).
##
## Runs the real player flow against a live server: LoadingScreen (network
## search) -> battle loading card (protocol 5 ready/begin) -> Main -> live.
## A single human searches, the server fills the remaining slots with bots,
## and the probe measures that the fight really starts and bots play.
##
## The probe detaches itself from `current_scene` before switching scenes, so
## it survives LoadingScreen -> Main.
##
## Run:
##   $env:THREE_SKIES_WS_URL="ws://127.0.0.1:8095/ws"
##   godot_console --headless --path . tools/Battle3v3Probe.tscn -- \
##     --ws=ws://127.0.0.1:8095/ws --class=0 --seconds=25 --out=...json
##
## This file is a test harness only; it does not change game code.

const LOADING_SCENE := "res://scenes/LoadingScreen.tscn"
const OBSERVE_LIVE_SEC := 25.0
const SAMPLE_STEP := 0.5

var ws_url := "ws://127.0.0.1:8095/ws"
var hero_class := 0
var out_path := ""
var observe_sec := OBSERVE_LIVE_SEC

var _started_msec := 0
var _phase := "boot"
var _search_at_msec := 0
var _main_at_msec := 0
var _live_at_msec := 0
var _observe_left := 0.0
var _sample_left := 0.0
var _done := false

var _game: Node = null
var _prev_pos := {}
var _bot_moved := {}
var _max_frame_ms := 0.0
var _prev_usec := 0
var _frames := 0
var _state_seen := {}
var _loading_seen := false
var _loading_title := ""
var _failures: Array[String] = []
var _events: Array = []


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ws="):
			ws_url = arg.trim_prefix("--ws=")
		elif arg.begins_with("--class="):
			hero_class = clampi(int(arg.trim_prefix("--class=")), 0, 2)
		elif arg.begins_with("--seconds="):
			observe_sec = maxf(5.0, float(arg.trim_prefix("--seconds=")))
		elif arg.begins_with("--out="):
			out_path = arg.trim_prefix("--out=")
	var env_url := OS.get_environment("THREE_SKIES_WS_URL").strip_edges()
	if not env_url.is_empty():
		ws_url = env_url
	NetworkManager.ws_url = ws_url
	_started_msec = Time.get_ticks_msec()

	get_tree().set_meta("tutorial_mode", false)
	get_tree().set_meta("network_play", true)
	get_tree().set_meta("warmup_pending", false)
	get_tree().set_meta("selected_class", hero_class)
	get_tree().set_meta("selected_team", 0)
	get_tree().set_meta("fill_with_bots", false)
	_event("launch", "ws=" + ws_url)
	print("[B3V3] launch ws=%s class=%d" % [ws_url, hero_class])

	await get_tree().process_frame
	# Keep this node alive as a sibling of the scenes we switch through.
	get_tree().current_scene = null
	get_tree().change_scene_to_file(LOADING_SCENE)


func _process(_delta: float) -> void:
	if _done:
		return
	var now_usec := Time.get_ticks_usec()
	if _prev_usec > 0:
		_max_frame_ms = maxf(_max_frame_ms, float(now_usec - _prev_usec) / 1000.0)
	_prev_usec = now_usec
	_frames += 1

	if Time.get_ticks_msec() - _started_msec > 190000:
		_fail("timeout phase=" + _phase)
		_finish()
		return

	match _phase:
		"boot":
			var scene := get_tree().current_scene
			if scene != null and scene.name == "LoadingScreen":
				_phase = "search"
				_search_at_msec = Time.get_ticks_msec()
				_event("loading_screen", "")
		"search":
			_watch_loading()
			_watch_main()
		"starting":
			if _game_state() == "live":
				_on_live()
		"live":
			_observe(_delta)


func _watch_loading() -> void:
	var scene := get_tree().current_scene
	if scene == null or scene.name != "LoadingScreen":
		return
	for node in scene.find_children("*", "Label", true, false):
		var text := String((node as Label).text)
		if text.find("БОЯ") >= 0:
			if not _loading_seen:
				_loading_seen = true
				_loading_title = text
				_event("battle_loading_card", text)
				print("[B3V3] battle loading card: %s" % text)


func _watch_main() -> void:
	var scene := get_tree().current_scene
	if scene == null or scene.name != "Main":
		return
	_game = scene
	_main_at_msec = Time.get_ticks_msec()
	_phase = "starting"
	_event("main_open", "search_ms=%d" % (_main_at_msec - _search_at_msec))
	print("[B3V3] main open after %d ms" % (_main_at_msec - _search_at_msec))
	if _game_state() == "live":
		_on_live()


func _on_live() -> void:
	_live_at_msec = Time.get_ticks_msec()
	_observe_left = observe_sec
	_phase = "live"
	_event("live", "main_to_live_ms=%d" % (_live_at_msec - _main_at_msec))
	print("[B3V3] live after %d ms" % (_live_at_msec - _main_at_msec))


func _observe(delta: float) -> void:
	_observe_left -= delta
	_sample_left -= delta
	_state_seen[_game_state()] = true
	if _sample_left <= 0.0:
		_sample_left = SAMPLE_STEP
		_sample()
	if _observe_left <= 0.0:
		_finish()


func _sample() -> void:
	if _game == null or not is_instance_valid(_game):
		return
	var bots: Variant = _game.get("network_bots")
	var remotes: Variant = _game.get("remote_players")
	var bot_count := 0
	var teams := {}
	if bots is Dictionary:
		for id in (bots as Dictionary).keys():
			var node = (bots as Dictionary).get(id)
			if node == null or not is_instance_valid(node):
				continue
			bot_count += 1
			var pos: Vector3 = (node as Node3D).global_position
			var prev: Variant = _prev_pos.get(int(id))
			var total := float(_bot_moved.get(int(id), 0.0))
			if prev != null:
				total += (prev as Vector3).distance_to(pos)
			_prev_pos[int(id)] = pos
			_bot_moved[int(id)] = total
			var team: Variant = node.get("team")
			var team_key := int(team) if team != null else -1
			teams[team_key] = int(teams.get(team_key, 0)) + 1
	var remote_count := 0
	if remotes is Dictionary:
		remote_count = (remotes as Dictionary).size()
	print("[B3V3] sample state=%s bots=%d remotes=%d teams=%s max_ms=%.0f" % [
		_game_state(), bot_count, remote_count, str(teams), _max_frame_ms,
	])


func _game_state() -> String:
	if _game == null or not is_instance_valid(_game):
		return ""
	return String(_game.get("state"))


func _fail(reason: String) -> void:
	_failures.append(reason)
	print("[B3V3] FAIL %s" % reason)


func _event(kind: String, detail: String) -> void:
	_events.append({
		"kind": kind,
		"detail": detail,
		"at_ms": Time.get_ticks_msec() - _started_msec,
	})


func _finish() -> void:
	if _done:
		return
	_done = true
	var bots_moved := 0
	for id in _bot_moved.keys():
		if float(_bot_moved[id]) >= 1.0:
			bots_moved += 1
	if _live_at_msec == 0:
		_fail("never reached live (phase=%s)" % _phase)
	if _game_state() != "live" and _game_state() != "over":
		_fail("final state=%s" % _game_state())
	if not _loading_seen:
		_fail("battle loading card not seen")
	var bot_size := 0
	if _game != null and is_instance_valid(_game):
		var bots: Variant = _game.get("network_bots")
		if bots is Dictionary:
			bot_size = (bots as Dictionary).size()
	if bot_size < 1:
		_fail("no bots in the match")
	if bots_moved < 1:
		_fail("bots did not move")
	var summary := {
		"ws": ws_url,
		"class": hero_class,
		"search_ms": _search_at_msec - _started_msec,
		"battle_loading_card": _loading_seen,
		"loading_title": _loading_title,
		"main_after_search_ms": _main_at_msec - _search_at_msec if _main_at_msec > 0 else -1,
		"main_to_live_ms": _live_at_msec - _main_at_msec if _live_at_msec > 0 else -1,
		"live_observed_ms": int(Time.get_ticks_msec() - _live_at_msec) if _live_at_msec > 0 else -1,
		"bots": bot_size,
		"bots_moved": bots_moved,
		"bot_moved_total": _bot_moved,
		"max_frame_ms": snappedf(_max_frame_ms, 0.1),
		"frames": _frames,
		"states": _state_seen.keys(),
		"failures": _failures,
		"events": _events,
	}
	var text := JSON.stringify(summary)
	print("BATTLE3V3=", text)
	print("BATTLE3V3_FAILURES=%d" % _failures.size())
	if not out_path.is_empty():
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		if f != null:
			f.store_string(text)
			f.close()
	get_tree().quit(0)
