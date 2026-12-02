extends Node

## QA probe for the progressive WarmScheduler. Not part of the game flow.
##
## Native:
##   godot_console --path . tools/WarmSchedulerProbe.tscn -- --mode=lobby --lobby=60
##   godot_console --path . tools/WarmSchedulerProbe.tscn -- --mode=tutorial --lobby=60 --run=150
##   godot_console --path . tools/WarmSchedulerProbe.tscn -- --mode=battle --lobby=120 --run=120
##
## Web QA build (main scene = this probe):
##   ?mode=tutorial&lobby=60&run=150&hb=1
##
## The observer is added to the SceneTree root, so it survives every scene
## change: Lobby -> LoadingScreen -> Main. It prints frame p95/max and the
## scheduler report; on web the freeze CDP wrapper adds shader link blocks.

const LOBBY_SCENE := "res://scenes/Lobby.tscn"
const LOADING_SCENE := "res://scenes/LoadingScreen.tscn"

var mode := "lobby"
var lobby_seconds := 60.0
var run_seconds := 120.0


class Observer extends Node:
	const LOBBY_SCENE := "res://scenes/Lobby.tscn"
	const LOADING_SCENE := "res://scenes/LoadingScreen.tscn"

	var mode := "lobby"
	var lobby_seconds := 60.0
	var run_seconds := 120.0
	var lobby_started_usec := 0
	var switched_usec := 0
	var switched := false
	var finished := false
	var frames: Array[float] = []
	var lobby_frames: Array[float] = []
	var run_frames: Array[float] = []
	var live_frames: Array[float] = []
	var live_started_usec := 0
	var live_stalls_500 := 0
	var live_slow_100 := 0
	var live_slow_33 := 0
	var stalls_500 := 0
	var slow_100 := 0
	var slow_33 := 0
	var last_usec := 0
	var last_report := 0
	var scene_name := ""

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		name = "WarmSchedulerObserver"
		last_usec = Time.get_ticks_usec()

	func _process(_delta: float) -> void:
		if finished:
			return
		var now := Time.get_ticks_usec()
		if last_usec <= 0:
			last_usec = now
			return
		var ms := float(now - last_usec) / 1000.0
		last_usec = now
		if ms <= 0.0 or ms > 5000.0:
			return
		var tree := get_tree()
		var current := tree.current_scene
		if current == null:
			return
		var current_name := String(current.name)
		if current_name != scene_name:
			scene_name = current_name
			if current_name == "Lobby" and lobby_started_usec == 0:
				lobby_started_usec = now
				print("[WarmProbe] LOBBY_VISIBLE")
		if current_name == "Lobby" and lobby_started_usec > 0 and not switched:
			lobby_frames.append(ms)
			frames.append(ms)
			_count(ms)
			if now - last_report >= 15000000:
				last_report = now
				_print_progress("lobby")
			if now - lobby_started_usec >= int(lobby_seconds * 1000000.0):
				_print_progress("lobby_end")
				if mode == "lobby":
					_finish("lobby")
				else:
					_switch(tree, now)
			return
		if switched:
			run_frames.append(ms)
			frames.append(ms)
			_count(ms)
			if current_name == "Main" and live_started_usec == 0:
				var state_value: Variant = current.get("state")
				if String(state_value) == "live":
					live_started_usec = now
					print("[WarmProbe] LIVE time_to_live_s=%.1f" % [float(now - switched_usec) / 1000000.0])
			if live_started_usec > 0:
				live_frames.append(ms)
				if ms > 500.0:
					live_stalls_500 += 1
				if ms > 100.0:
					live_slow_100 += 1
				if ms > 33.0:
					live_slow_33 += 1
			if now - last_report >= 10000000:
				last_report = now
				_print_progress("run")
			if now - switched_usec >= int(run_seconds * 1000000.0):
				_finish("run")

	func _count(ms: float) -> void:
		if ms > 500.0:
			stalls_500 += 1
		if ms > 100.0:
			slow_100 += 1
		if ms > 33.0:
			slow_33 += 1

	func _switch(tree: SceneTree, now: int) -> void:
		switched = true
		switched_usec = now
		tree.set_meta("selected_class", 0)
		tree.set_meta("selected_team", 0)
		tree.set_meta("network_play", false)
		tree.set_meta("battle_prewarmed", false)
		if mode == "tutorial":
			tree.set_meta("tutorial_mode", true)
			tree.set_meta("warmup_pending", true)
		else:
			tree.set_meta("tutorial_mode", false)
			tree.set_meta("warmup_pending", false)
		print("[WarmProbe] SWITCH mode=%s after_lobby_s=%.1f" % [mode, float(now - lobby_started_usec) / 1000000.0])
		var error := tree.change_scene_to_file(LOADING_SCENE)
		if error != OK:
			print("[WarmProbe] SWITCH_FAILED ", error)

	func _print_progress(tag: String) -> void:
		var scheduler := get_node_or_null("/root/WarmScheduler")
		var report: Dictionary = {}
		if scheduler != null and scheduler.has_method("report"):
			report = scheduler.call("report")
		var calm_text := "n/a"
		var welcome_text := "n/a"
		var current := get_tree().current_scene
		if current != null and String(current.name) == "Lobby":
			calm_text = str(bool(current.call("_warm_scheduler_calm")))
			var blocker: Variant = current.call("_warm_scheduler_blocker")
			calm_text += "/" + String(blocker)
			var welcome: Variant = current.get("welcome_overlay")
			if welcome != null and is_instance_valid(welcome):
				welcome_text = str((welcome as CanvasItem).visible)
		print(
			"[WarmProbe] %s scene=%s lobby=%.1fs run=%.1fs frames=%d p95=%.1f max=%.1f >33=%d >100=%d >500=%d calm=%s welcome=%s sched=%s"
			% [
				tag, scene_name,
				float(Time.get_ticks_usec() - lobby_started_usec) / 1000000.0 if lobby_started_usec > 0 else 0.0,
				float(Time.get_ticks_usec() - switched_usec) / 1000000.0 if switched else 0.0,
				frames.size(), _pct(frames, 0.95), _max(frames), slow_33, slow_100, stalls_500,
				calm_text, welcome_text,
				JSON.stringify(report),
			]
		)

	func _finish(tag: String) -> void:
		if finished:
			return
		finished = true
		_print_progress("final_" + tag)
		print(
			"[WarmProbe] FINAL tag=%s scene=%s lobby_frames=%d p95=%.1f max=%.1f lobby_slow33=%d run_frames=%d run_p95=%.1f run_max=%.1f stalls500=%d slow100=%d live_s=%.1f live_frames=%d live_p95=%.1f live_max=%.1f live_over500=%d live_over100=%d live_over33=%d"
			% [
				tag, scene_name, lobby_frames.size(), _pct(lobby_frames, 0.95), _max(lobby_frames),
				slow_33, run_frames.size(), _pct(run_frames, 0.95), _max(run_frames), stalls_500, slow_100,
				float(live_started_usec - switched_usec) / 1000000.0 if live_started_usec > 0 and switched_usec > 0 else 0.0,
				live_frames.size(), _pct(live_frames, 0.95), _max(live_frames),
				live_stalls_500, live_slow_100, live_slow_33,
			]
		)
		get_tree().quit(0)

	func _pct(values: Array, ratio: float) -> float:
		if values.is_empty():
			return 0.0
		var sorted := values.duplicate()
		sorted.sort()
		var index := int(ceil(ratio * float(sorted.size()))) - 1
		return float(sorted[clampi(index, 0, sorted.size() - 1)])

	func _max(values: Array) -> float:
		var top := 0.0
		for value in values:
			top = maxf(top, float(value))
		return top


func _ready() -> void:
	_parse_args()
	print("[WarmProbe] START mode=%s lobby=%.1fs run=%.1fs web=%s" % [mode, lobby_seconds, run_seconds, str(OS.has_feature("web"))])
	# QA: a fresh user profile would show the Welcome card and the lobby calm
	# gate would (correctly) keep the warm off for the whole probe.
	var meta := get_node_or_null("/root/MetaProgression")
	if meta != null:
		meta.set("welcome_seen", true)
	var observer := Observer.new()
	observer.mode = mode
	observer.lobby_seconds = lobby_seconds
	observer.run_seconds = run_seconds
	get_tree().root.add_child.call_deferred(observer)
	for _index in 3:
		await get_tree().process_frame
	var error := get_tree().change_scene_to_file(LOBBY_SCENE)
	if error != OK:
		print("[WarmProbe] LOBBY_FAILED ", error)
		get_tree().quit(1)


func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--mode="):
			mode = arg.trim_prefix("--mode=")
		elif arg.begins_with("--lobby="):
			lobby_seconds = float(arg.trim_prefix("--lobby="))
		elif arg.begins_with("--run="):
			run_seconds = float(arg.trim_prefix("--run="))
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		var web_mode := String(JavaScriptBridge.eval("new URLSearchParams(location.search).get('mode') || ''", true))
		if not web_mode.is_empty() and web_mode != "null":
			mode = web_mode
		var web_lobby := String(JavaScriptBridge.eval("new URLSearchParams(location.search).get('lobby') || ''", true))
		if not web_lobby.is_empty() and web_lobby != "null":
			lobby_seconds = float(web_lobby)
		var web_run := String(JavaScriptBridge.eval("new URLSearchParams(location.search).get('run') || ''", true))
		if not web_run.is_empty() and web_run != "null":
			run_seconds = float(web_run)
