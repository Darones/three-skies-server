extends Node

## DIAGNOSTIC ONLY. Tutorial entry/exit/re-entry through the real lobby:
##  Lobby -> Play (new account must be forced into the tutorial) -> tutorial
##  LoadingScreen -> tutorial Main -> skip -> Lobby -> "ОБУЧЕНИЕ" -> tutorial
##  again. Records stages, flags and screenshots; changes nothing in game code.
##
##   godot_console --path . tools/TutorialEntryProbe.tscn -- --pid=2 --token=... \
##     --name=ЛавкаТест --out=res://docs/diag-cycle/tutorial_entry.json

const OUT_DIR := "res://docs/diag-cycle"

var player_id := 0
var token := ""
var player_name := "Probe"
var out_path := ""


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--pid="):
			player_id = int(arg.trim_prefix("--pid="))
		elif arg.begins_with("--token="):
			token = arg.trim_prefix("--token=")
		elif arg.begins_with("--name="):
			player_name = arg.trim_prefix("--name=")
		elif arg.begins_with("--out="):
			out_path = arg.trim_prefix("--out=")

	get_tree().root.content_scale_size = Vector2i(1440, 734)
	DisplayServer.window_set_size(Vector2i(1440, 734))
	Engine.max_fps = 30
	MetaProgression.player_id = player_id
	MetaProgression.session_token = token
	MetaProgression.player_nickname = player_name
	MetaProgression.profile_loaded = false
	NetworkClient.session_token = token

	var watcher := Watcher.new()
	watcher.name = "TutorialEntryWatcher"
	watcher.out_path = out_path
	await get_tree().process_frame
	get_tree().root.add_child(watcher)
	await get_tree().process_frame
	get_tree().change_scene_to_file.call_deferred("res://scenes/Lobby.tscn")


class Watcher extends Node:
	var out_path := ""
	var started_ms := 0
	var done := false
	var phase := "lobby"
	var failures: Array[String] = []
	var events: Array = []
	var shot_paths: Array[String] = []
	var lobby: Node = null
	var game: Node = null
	var first_seen_ms := 0
	var skip_saved := false
	var requires_force := false
	var steps: Dictionary = {}


	func _ready() -> void:
		started_ms = Time.get_ticks_msec()
		process_priority = 900


	func _process(_delta: float) -> void:
		if done:
			return
		if Time.get_ticks_msec() - started_ms > 240000:
			_check(false, "watchdog: tutorial entry did not finish")
			_finish()
			return
		var scene := get_tree().current_scene
		if scene == null:
			return
		var scene_name := String(scene.name)
		match phase:
			"lobby":
				if scene_name != "Lobby" or not MetaProgression.profile_loaded:
					return
				lobby = scene
				var play: Variant = lobby.get("play_button")
				var tutorial_button: Variant = lobby.get("tutorial_button")
				if not (play is Button) or not (tutorial_button is Button):
					return
				requires_force = lobby.call("_should_force_tutorial")
				steps["profile"] = {
					"matches_played": MetaProgression.matches_played,
					"known_matches": MetaProgression.known_matches(),
					"tutorial_completed": MetaProgression.tutorial_completed,
					"tutorial_skipped": MetaProgression.tutorial_skipped,
					"play_text": (play as Button).text,
					"tutorial_button_text": (tutorial_button as Button).text,
					"tutorial_button_disabled": (tutorial_button as Button).disabled,
					"should_force_tutorial": requires_force,
				}
				_check(requires_force, "new account: Play forces the tutorial")
				first_seen_ms = Time.get_ticks_msec()
				(play as Button).emit_signal("pressed")
				phase = "loading_first"
			"loading_first":
				if scene_name == "Main":
					_enter_tutorial(scene, "first")
			"tutorial_first":
				_tick_tutorial(scene, "first")
			"lobby_after_skip":
				if scene_name != "Lobby":
					return
				lobby = scene
				steps["after_skip"] = {
					"tutorial_completed": MetaProgression.tutorial_completed,
					"tutorial_skipped": MetaProgression.tutorial_skipped,
					"play_text": _play_text(scene),
				}
				_check(skip_saved, "skip flag stored in MetaProgression")
				_check(MetaProgression.tutorial_skipped, "lobby sees tutorial_skipped after return")
				var button: Variant = lobby.get("tutorial_button")
				if not (button is Button):
					_finish()
					return
				_check(not (button as Button).disabled, "ОБУЧЕНИЕ button enabled for a re-run")
				(button as Button).emit_signal("pressed")
				phase = "loading_second"
			"loading_second":
				if scene_name == "Main":
					_enter_tutorial(scene, "second")
			"tutorial_second":
				_tick_tutorial(scene, "second")


	func _enter_tutorial(scene: Node, run: String) -> void:
		game = scene
		phase = "tutorial_" + run
		_check(bool(get_tree().get_meta("tutorial_mode", false)), "%s launch: tutorial_mode is on" % run)
		await get_tree().process_frame
		await get_tree().process_frame
		var tutorial: Variant = game.get("tutorial_controller")
		var stage := String(tutorial.get("stage")) if tutorial != null else "<none>"
		steps[run + "_start"] = {
			"tutorial_mode": bool(get_tree().get_meta("tutorial_mode", false)),
			"stage": stage,
			"players": NetworkManager.match_players.size(),
			"network_play": bool(get_tree().get_meta("network_play", true)),
			"ms_since_press": Time.get_ticks_msec() - first_seen_ms,
		}
		_check(stage == "welcome" or stage == "reach_center", "%s tutorial starts at the first stage (%s)" % [run, stage])
		_check(not bool(get_tree().get_meta("network_play", true)), "%s tutorial is offline (no server match)" % run)
		await _save_shot("tutorial_" + run)


	func _tick_tutorial(_scene: Node, run: String) -> void:
		if game == null or not is_instance_valid(game):
			return
		var tutorial: Variant = game.get("tutorial_controller")
		if tutorial == null:
			return
		if run == "first":
			steps["first_skip_from_stage"] = String(tutorial.get("stage"))
			skip_saved = true
			tutorial.call("_skip_tutorial")
			phase = "lobby_after_skip"
			return
		# Second launch: the tutorial must run again from the beginning; leave
		# through the same return path without saving anything new.
		steps["second_stage"] = String(tutorial.get("stage"))
		_check(String(tutorial.get("stage")) == "welcome" or String(tutorial.get("stage")) == "reach_center",
			"second launch starts the tutorial from the first stage")
		_finish()


	func _play_text(scene: Node) -> String:
		var play: Variant = scene.get("play_button") if scene != null else null
		return (play as Button).text if play is Button else ""


	func _save_shot(label: String) -> void:
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		if image == null:
			return
		DirAccess.make_dir_recursive_absolute(OUT_DIR)
		var path := "%s/tutorial_%s.png" % [OUT_DIR, label]
		image.save_png(path)
		shot_paths.append(ProjectSettings.globalize_path(path))


	func _check(condition: bool, label: String) -> void:
		if condition:
			print("PASS: ", label)
		else:
			failures.append(label)
			print("FAIL: ", label)


	func _finish() -> void:
		if done:
			return
		done = true
		var summary := {
			"player_id": MetaProgression.player_id,
			"player_name": MetaProgression.player_nickname,
			"steps": steps,
			"failures": failures,
			"shots": shot_paths,
		}
		DirAccess.make_dir_recursive_absolute(OUT_DIR)
		var path := out_path if not out_path.is_empty() else OUT_DIR + "/tutorial_entry.json"
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(summary, "  "))
			file.close()
		print("TUTORIAL_ENTRY_RESULT=", JSON.stringify({
			"steps": steps, "failures": failures, "source": path,
		}))
		get_tree().quit(0 if failures.is_empty() else 1)
