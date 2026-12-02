extends Node

## DIAGNOSTIC ONLY. Full game cycle probe, read-only: it drives the real scenes
## (Lobby -> LoadingScreen -> Main -> ResultsScreen -> Lobby) against a local
## server and records what the player actually gets. It never edits game code,
## never changes balance and never writes game saves on its own (the game does,
## like a real session; the runner backs up/restores user://).
##
## Run:
##   $env:THREE_SKIES_WS_URL="ws://127.0.0.1:8091/ws"
##   $env:THREE_SKIES_API_BASE_URL="http://127.0.0.1:8091"
##   godot_console --path . tools/CycleProbe.tscn -- --pid=1 --token=... \
##     --name=ЦиклТест --class=0 --out=docs/diag-cycle/cycle.json --max-seconds=700
##
## Prints CYCLE_RESULT={...} once, then quits.

const OUT_DIR := "res://docs/diag-cycle"

var player_id := 0
var token := ""
var player_name := "Probe"
var hero_class := 0
var tag := "cycle"
var out_path := ""
var max_seconds := 700.0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--pid="):
			player_id = int(arg.trim_prefix("--pid="))
		elif arg.begins_with("--token="):
			token = arg.trim_prefix("--token=")
		elif arg.begins_with("--name="):
			player_name = arg.trim_prefix("--name=")
		elif arg.begins_with("--class="):
			hero_class = clampi(int(arg.trim_prefix("--class=")), 0, 2)
		elif arg.begins_with("--tag="):
			tag = arg.trim_prefix("--tag=")
		elif arg.begins_with("--out="):
			out_path = arg.trim_prefix("--out=")
		elif arg.begins_with("--max-seconds="):
			max_seconds = float(arg.trim_prefix("--max-seconds="))

	get_tree().root.content_scale_size = Vector2i(1440, 734)
	DisplayServer.window_set_size(Vector2i(1440, 734))
	Engine.max_fps = 30

	# The probe plays as an existing account: identity is injected before the
	# lobby boots, exactly like a returning player's local profile.
	MetaProgression.player_id = player_id
	MetaProgression.session_token = token
	MetaProgression.player_nickname = player_name
	MetaProgression.profile_loaded = false
	NetworkClient.session_token = token

	var watcher := Watcher.new()
	watcher.name = "CycleWatcher"
	watcher.tag = tag
	watcher.player_id = player_id
	watcher.player_name = player_name
	watcher.hero_class = hero_class
	watcher.out_path = out_path
	watcher.max_seconds = max_seconds
	# The root is still setting up children during this scene's _ready: wait a
	# frame, then the watcher can live next to the scene and survive every
	# change_scene_to_file below.
	await get_tree().process_frame
	get_tree().root.add_child(watcher)
	await get_tree().process_frame
	get_tree().change_scene_to_file.call_deferred("res://scenes/Lobby.tscn")


## Lives on the SceneTree root, so it survives every change_scene_to_file.
class Watcher extends Node:
	var tag := "cycle"
	var player_id := 0
	var player_name := "Probe"
	var hero_class := 0
	var out_path := ""
	var max_seconds := 700.0

	var started_ms := 0
	var done := false
	var phase := "boot"
	var events: Array = []
	var failures: Array[String] = []
	var baseline: Dictionary = {}
	var after_results: Dictionary = {}
	var after_lobby: Dictionary = {}
	var lobby: Node = null
	var loading: Node = null
	var game: Node = null
	var results: Node = null
	var play_pressed_ms := 0
	var main_open_ms := 0
	var live_ms := 0
	var results_ms := 0
	var bot_samples: Dictionary = {}
	var results_handled := false
	var sample_timer := 0.0
	var match_players := 0
	var match_bot_count := 0
	var match_start_payload: Dictionary = {}
	var snapshots: Array = []
	var shot_path := ""


	func _ready() -> void:
		process_priority = 900
		started_ms = Time.get_ticks_msec()


	func _process(delta: float) -> void:
		if done:
			return
		var now := Time.get_ticks_msec()
		if now - started_ms > int((max_seconds + 180.0) * 1000.0):
			_event("watchdog_timeout", "phase=%s" % phase)
			_finish()
			return
		var scene := get_tree().current_scene
		if scene == null:
			return
		var scene_name := String(scene.name)
		# The battle scene is freed the moment ResultsScreen opens, so the
		# switch must be noticed before anything touches `game` again.
		if (phase == "main" or phase == "first_live") and scene_name == "ResultsScreen":
			results = scene
			results_ms = Time.get_ticks_msec()
			phase = "results"
			_event("results_open", "live_seconds=%.1f" % (float(results_ms - live_ms) / 1000.0))
			return
		match phase:
			"boot":
				if scene_name == "Lobby":
					lobby = scene
					phase = "lobby"
					_event("lobby_open", "")
			"lobby":
				_tick_lobby(now)
			"loading":
				if scene_name == "LoadingScreen":
					loading = scene
					_tick_loading(now)
				elif scene_name == "Main":
					_enter_main(scene, now)
			"main":
				_tick_main(delta, now)
			"results":
				if scene_name == "ResultsScreen":
					_tick_results(scene, now)
			"back_lobby":
				if scene_name == "Lobby":
					after_lobby = _profile_snapshot()
					_event("back_in_lobby", "play=%s" % _play_text(scene))
					_finish()


	func _tick_lobby(now: int) -> void:
		if lobby == null or not is_instance_valid(lobby):
			return
		var play: Variant = lobby.get("play_button")
		if not (play is Button):
			return
		if not MetaProgression.profile_loaded:
			return
		baseline = _profile_snapshot()
		baseline["play_button"] = (play as Button).text
		_event("profile_ready", "id=%d shards=%d matches=%d" % [
			MetaProgression.player_id, int(MetaProgression.sky_shards),
			MetaProgression.known_matches(),
		])
		play_pressed_ms = now
		_event("play_pressed", (play as Button).text)
		lobby.call("_on_play_pressed")
		phase = "loading"


	func _tick_loading(now: int) -> void:
		if loading == null or not is_instance_valid(loading):
			return
		if phase != "loading":
			return
		# Stay here until the scene actually changes to Main (handled above).
		pass


	func _enter_main(scene: Node, now: int) -> void:
		game = scene
		main_open_ms = now
		phase = "main"
		match_players = NetworkManager.match_players.size()
		match_bot_count = 0
		for entry in NetworkManager.match_players:
			if entry is Dictionary and bool((entry as Dictionary).get("bot", false)):
				match_bot_count += 1
		_event("main_open", "players=%d bots=%d host=%s room=%d" % [
			match_players, match_bot_count, str(NetworkManager.is_host), NetworkManager.room_id,
		])
		if not NetworkManager.is_server_connected():
			failures.append("ws_not_connected_at_main")
		if match_players < 6:
			failures.append("match_players=%d (expected 6)" % match_players)


	func _tick_main(delta: float, now: int) -> void:
		if game == null or not is_instance_valid(game):
			return
		var state := String(game.get("state"))
		if state == "live" and live_ms == 0:
			live_ms = now
			_event("live", "after_main_ms=%d" % (now - main_open_ms))
		if live_ms == 0:
			return
		sample_timer -= delta
		if sample_timer <= 0.0:
			sample_timer = 1.0
			_sample_battle(now)
		var scene := get_tree().current_scene
		if scene != null and String(scene.name) == "ResultsScreen":
			results = scene
			results_ms = now
			phase = "results"
			_event("results_open", "live_seconds=%.1f" % (float(now - live_ms) / 1000.0))
			return
		if now - live_ms > int(max_seconds * 1000.0):
			_event("match_timeout", "state=%s match_time=%s" % [state, str(game.get("match_time"))])
			failures.append("match_not_finished_in_%ds" % int(max_seconds))
			_finish()


	func _sample_battle(now: int) -> void:
		var bots: Variant = game.get("network_bots")
		if bots is Dictionary:
			for bot_id in (bots as Dictionary).keys():
				var bot = (bots as Dictionary).get(bot_id)
				if bot == null or not is_instance_valid(bot):
					continue
				if not bot_samples.has(bot_id):
					bot_samples[bot_id] = []
				(bot_samples[bot_id] as Array).append([now, (bot as Node3D).global_position])
		var entry := {
			"t": snappedf(float(now - live_ms) / 1000.0, 1.0),
			"state": String(game.get("state")),
			"score": [int(game.get("score")[0]), int(game.get("score")[1])],
			"match_time": snappedf(float(game.get("match_time")), 1.0),
			"kills": int(game.get("p_kills")),
			"deaths": int(game.get("p_deaths")),
			"damage": snappedf(float(game.get("p_damage")), 1.0),
			"gold": int(game.get("gold")),
			"bots": (bots as Dictionary).size() if bots is Dictionary else 0,
			"remotes": (game.get("remote_players") as Dictionary).size() if game.get("remote_players") is Dictionary else 0,
		}
		if game.get("player") != null and is_instance_valid(game.get("player")):
			var player = game.get("player")
			entry["hp"] = snappedf(float(player.get("health")), 1.0)
			entry["max_hp"] = snappedf(float(player.get("max_health")), 1.0)
			entry["alive"] = bool(player.get("alive"))
		snapshots.append(entry)
		if snapshots.size() == 1:
			_event("first_sample", JSON.stringify(entry))
		if snapshots.size() % 30 == 0:
			_event("sample_30s", JSON.stringify(entry))


	func _bot_moved_meters() -> float:
		var total := 0.0
		for bot_id in bot_samples.keys():
			var samples: Array = bot_samples[bot_id]
			if samples.size() < 2:
				continue
			var first: Vector3 = samples[0][1]
			var last: Vector3 = samples[samples.size() - 1][1]
			total = maxf(total, first.distance_to(last))
		return snappedf(total, 0.01)


	func _tick_results(scene: Node, now: int) -> void:
		if results_handled:
			return
		results_handled = true
		after_results = _profile_snapshot()
		var labels := {}
		for node_name in ["ShardsValue", "XpValue", "ResultTitle"]:
			var found := scene.find_child(node_name, true, false)
			if found is Label:
				labels[node_name] = (found as Label).text
		after_results["labels"] = labels
		after_results["final_shards"] = int(scene.get("final_shards"))
		after_results["final_xp"] = int(scene.get("final_xp"))
		after_results["player_won"] = bool(scene.get("player_won"))
		after_results["server_match"] = bool(scene.get("server_match"))
		after_results["reward_room"] = int(scene.get("reward_room"))
		after_results["score"] = scene.get("score")
		await _save_shot("results")
		_event("results_state", JSON.stringify(after_results))
		# Give the reward request and the profile refresh time to settle.
		await get_tree().create_timer(6.0).timeout
		var button := scene.find_child("MenuButton", true, false) as Button
		if button == null:
			failures.append("results_menu_button_missing")
			_finish()
			return
		_event("lobby_button", button.text)
		button.emit_signal("pressed")
		phase = "back_lobby"
		after_results["after_settle"] = _profile_snapshot()


	func _play_text(scene: Node) -> String:
		if scene == null:
			return ""
		var play = scene.get("play_button")
		return (play as Button).text if play is Button else ""


	func _profile_snapshot() -> Dictionary:
		var stats: Dictionary = MetaProgression.stats_for("all")
		return {
			"player_id": MetaProgression.player_id,
			"nickname": MetaProgression.player_nickname,
			"sky_shards": int(MetaProgression.sky_shards),
			"matches_played": int(MetaProgression.matches_played),
			"known_matches": MetaProgression.known_matches(),
			"char_levels": MetaProgression.char_levels.duplicate(),
			"char_xps": MetaProgression.char_xps.duplicate(),
			"stats_all": stats.duplicate(),
			"tutorial_completed": MetaProgression.tutorial_completed,
			"tutorial_skipped": MetaProgression.tutorial_skipped,
			"profile_loaded": MetaProgression.profile_loaded,
		}


	func _save_shot(label: String) -> void:
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		if image == null:
			return
		DirAccess.make_dir_recursive_absolute(OUT_DIR)
		var path := "%s/%s_%s.png" % [OUT_DIR, tag, label]
		image.save_png(path)
		shot_path = ProjectSettings.globalize_path(path)


	func _event(kind: String, detail: String) -> void:
		events.append({
			"at_ms": Time.get_ticks_msec() - started_ms,
			"kind": kind,
			"detail": detail,
		})


	func _finish() -> void:
		if done:
			return
		done = true
		var summary := {
			"tag": tag,
			"player_id": player_id,
			"player_name": player_name,
			"class": hero_class,
			"phase": phase,
			"lobby_to_main_ms": main_open_ms - play_pressed_ms if main_open_ms > 0 and play_pressed_ms > 0 else -1,
			"main_to_live_ms": live_ms - main_open_ms if live_ms > 0 and main_open_ms > 0 else -1,
			"live_to_results_ms": results_ms - live_ms if results_ms > 0 and live_ms > 0 else -1,
			"match_players": match_players,
			"match_bot_count": match_bot_count,
			"bot_moved_meters": _bot_moved_meters(),
			"baseline": baseline,
			"after_results": after_results,
			"after_lobby": after_lobby,
			"snapshots": snapshots,
			"events": events,
			"failures": failures,
			"screenshot": shot_path,
		}
		DirAccess.make_dir_recursive_absolute(OUT_DIR)
		var path := out_path if not out_path.is_empty() else "%s/%s.json" % [OUT_DIR, tag]
		if path.begins_with("res://") or path.begins_with("user://"):
			DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(summary, "  "))
			file.close()
		var head := {
			"tag": tag,
			"phase": phase,
			"players": match_players,
			"bots": match_bot_count,
			"bot_moved_m": summary["bot_moved_meters"],
			"lobby_to_main_ms": summary["lobby_to_main_ms"],
			"main_to_live_ms": summary["main_to_live_ms"],
			"live_to_results_ms": summary["live_to_results_ms"],
			"failures": failures,
			"source": path,
		}
		print("CYCLE_RESULT=", JSON.stringify(head))
		NetworkManager.disconnect_from_server(false)
		await get_tree().create_timer(0.5).timeout
		get_tree().quit(0 if failures.is_empty() else 1)
