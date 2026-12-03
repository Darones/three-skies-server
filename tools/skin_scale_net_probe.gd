extends Node3D

## In-match skin scale probe: joins a real room, measures the body height of the
## local hero, every RemotePlayer puppet and every host-side bot, then freezes
## the match for one screenshot of the local hero next to a remote/bot body.
##
## One process per role (tools/run_skin_scale_net.ps1 starts three):
##   godot_console --fixed-fps 60 --path . tools/SkinScaleNetProbe.tscn -- \
##     --role=guestA --pid=202 --class=2 --team=1 --seconds=26 \
##     --ws=ws://127.0.0.1:8103/ws --out=...json
##
## PASS: every measured body is within TOLERANCE of the local hero's body, a
## screenshot exists, no SCRIPT ERROR in the log.

const MAIN_SCENE := "res://scenes/Main.tscn"
const TOLERANCE := 0.02
const SAMPLE_AFTER_LIVE := 5.0

var role := "guestA"
var ws_url := "ws://127.0.0.1:8103/ws"
var player_name := "ScaleProbe"
var player_id := 202
var hero_class := 0
var team := 0
var run_seconds := 26.0
var out_path := ""
var tag := "run"

var game: Node = null
var live_usec := 0
var match_started_usec := 0
var failures: Array[String] = []
var entries: Array = []
var screenshots: Array = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--role="):
			role = arg.trim_prefix("--role=")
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
			run_seconds = maxf(16.0, float(arg.trim_prefix("--seconds=")))
		elif arg.begins_with("--out="):
			out_path = arg.trim_prefix("--out=")
		elif arg.begins_with("--tag="):
			tag = arg.trim_prefix("--tag=")
		elif arg == "--dry":
			print("SKIN_SCALE_NET_DRY_OK role=%s" % role)
			get_tree().quit()
			return

	get_tree().root.content_scale_size = Vector2i(960, 540)
	DisplayServer.window_set_size(Vector2i(960, 540))
	Engine.max_fps = 60
	for _i in 3:
		await get_tree().process_frame
	await _run()


func _run() -> void:
	NetworkManager.ws_url = ws_url
	if not NetworkManager.match_started.is_connected(_on_match_started):
		NetworkManager.match_started.connect(_on_match_started)
	var error := NetworkManager.connect_to_server(hero_class, team, player_name, player_id)
	if error != OK:
		printerr("SKIN_SCALE_NET connect error=%d" % error)
		get_tree().quit(2)
		return
	var deadline := Time.get_ticks_usec() + 90_000_000
	while match_started_usec == 0 and Time.get_ticks_usec() < deadline:
		await get_tree().process_frame
	if match_started_usec == 0:
		printerr("SKIN_SCALE_NET no match_start")
		get_tree().quit(3)
		return
	var packed := load(MAIN_SCENE) as PackedScene
	if packed == null:
		printerr("SKIN_SCALE_NET cannot load Main.tscn")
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
		printerr("SKIN_SCALE_NET never reached live state=%s" % String(game.get("state")))
		get_tree().quit(5)
		return

	live_usec = Time.get_ticks_usec()
	print("SKIN_SCALE_NET live role=%s peer=%d host=%s players=%d" % [
		role, NetworkManager.local_peer_id, str(NetworkManager.is_host),
		NetworkManager.match_players.size(),
	])
	await _wait_until(SAMPLE_AFTER_LIVE)
	_measure()
	await _capture_pair()
	_report()
	_write_json()
	await RenderingServer.frame_post_draw
	get_tree().quit(0 if failures.is_empty() else 1)


func _wait_until(seconds: float) -> void:
	var end_usec := live_usec + int(seconds * 1_000_000.0)
	while Time.get_ticks_usec() < end_usec:
		await get_tree().process_frame


func _measure() -> void:
	var local := game.get("player") as Node3D
	var local_height := _body_height(local, "Visual/Model")
	if local_height <= 0.01:
		failures.append("local hero body not measured")
		return
	entries.append({
		"id": NetworkManager.local_peer_id, "who": "local", "skin": 0,
		"class": hero_class, "height": snappedf(local_height, 0.001),
	})
	var locals_seen := {local.get_instance_id(): true}

	var remotes: Dictionary = game.get("remote_players")
	for peer_id in remotes.keys():
		var remote = remotes.get(peer_id)
		if remote == null or not is_instance_valid(remote):
			continue
		var holder := remote.get_node_or_null("Model") as Node3D
		var height := _body_height(remote, "Model")
		if height <= 0.01:
			continue
		entries.append({
			"id": int(peer_id), "who": "remote", "skin": int(remote.get("skin_id")),
			"class": int(remote.get("hero_class")), "bot": bool(remote.get("is_bot")),
			"path": String(remote.get("model_path")),
			"height": snappedf(height, 0.001),
		})
		locals_seen[remote.get_instance_id()] = true

	var bots: Dictionary = game.get("network_bots")
	for bot_id in bots.keys():
		var bot = bots.get(bot_id)
		if bot == null or not is_instance_valid(bot):
			continue
		if locals_seen.has(bot.get_instance_id()):
			continue
		var height := _body_height(bot, "Visual/Model")
		if height <= 0.01:
			continue
		entries.append({
			"id": int(bot_id), "who": "bot", "skin": int(bot.get("bot_skin_id")),
			"class": int(bot.get("hero_class")),
			"height": snappedf(height, 0.001),
		})

	for entry in entries:
		var delta := float(entry["height"]) - local_height
		entry["delta"] = snappedf(delta, 0.001)
		print("SKIN_SCALE_NET body role=%s who=%s id=%s class=%s skin=%s height=%.3f delta=%+.3f" % [
			role, String(entry["who"]), str(entry["id"]), str(entry["class"]),
			str(entry.get("skin", 0)), float(entry["height"]), delta,
		])
		if absf(delta) > TOLERANCE:
			failures.append("%s %s height %.3f off by %+.3f" % [
				String(entry["who"]), str(entry["id"]), float(entry["height"]), delta])


## Local hero and the nearest visible remote/bot puppet side by side, frozen.
func _capture_pair() -> void:
	var local := game.get("player") as Node3D
	if local == null:
		failures.append("no local player for the shot")
		return
	var target: Node3D = null
	var target_skin := 0
	var candidates: Array = []
	var remotes: Dictionary = game.get("remote_players")
	for key in remotes.keys():
		var node = remotes.get(key)
		if node == null or not is_instance_valid(node) or node == local:
			continue
		if bool(node.get("dead")):
			continue
		candidates.append({
			"node": node, "dist": local.global_position.distance_to(node.global_position),
			"skin": int(node.get("skin_id")),
		})
	var bots: Dictionary = game.get("network_bots")
	for key in bots.keys():
		var node = bots.get(key)
		if node == null or not is_instance_valid(node) or node == local:
			continue
		if bool(node.get("dead")):
			continue
		candidates.append({
			"node": node, "dist": local.global_position.distance_to(node.global_position),
			"skin": int(node.get("bot_skin_id")),
		})
	# Nearest body that is not standing inside the local hero, a skinned one
	# first: the shot must show two separate silhouettes.
	candidates.sort_custom(func(a, b): return float(a["dist"]) < float(b["dist"]))
	var best := 1e9
	for candidate in candidates:
		if float(candidate["dist"]) < best:
			best = float(candidate["dist"])
	for candidate in candidates:
		if int(candidate["skin"]) > 0 and float(candidate["dist"]) >= 1.0 and float(candidate["dist"]) <= 12.0:
			target = candidate["node"]
			target_skin = int(candidate["skin"])
			break
	if target == null:
		for candidate in candidates:
			if float(candidate["dist"]) >= 1.0:
				target = candidate["node"]
				target_skin = int(candidate["skin"])
				break
	var moved := false
	if target == null and not candidates.is_empty():
		target = candidates[0]["node"]
		target_skin = int(candidates[0]["skin"])
		moved = true
	print("SKIN_SCALE_NET shot role=%s target=%s skin=%d nearest=%.2f" % [
		role, str(target.name) if target != null else "<none>", target_skin, best])
	if target == null:
		failures.append("no remote/bot body to frame")
		return

	# The arena spawn sits against hills and a wall, so a camera placed there
	# frames geometry instead of the pair. Stage the comparison frame on the open
	# arena floor: the numbers were measured before this, so the shot cannot
	# influence them, and the match itself keeps running around the pair.
	var stage := Vector3(0.0, local.global_position.y, 0.0)
	local.global_position = stage
	target.global_position = stage + Vector3(1.15, 0.0, 0.0)
	moved = true
	# Clear the stealth/fog state and let one or two live frames fade the bodies
	# back in: a hero standing in a spawn bush is alpha-faded, and freezing the
	# tree first would leave it invisible in the proof.
	for node in [local, target]:
		node.set("occluded_from_player", false)
		if node.get("bush_hidden") != null:
			node.set("bush_hidden", false)
		if node.get("in_bush") != null:
			node.set("in_bush", false)
		if node.has_method("_refresh_visibility"):
			node.call("_refresh_visibility")
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame

	# Freeze so fog/visibility and bot movement cannot change the frame between
	# the camera placement and the draw; the probe itself keeps running.
	get_tree().paused = true
	# The frozen tree no longer runs the game's own visibility pass: force both
	# bodies drawn so the proof cannot be an empty arena frame.
	if local.get("visual") is Node3D:
		(local.get("visual") as Node3D).visible = true
	if target.has_method("_set_body_visible"):
		target.call("_set_body_visible", true)

	var cam := Camera3D.new()
	cam.name = "SkinScaleShotCamera"
	cam.fov = 42.0
	cam.near = 0.05
	cam.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(cam)
	var mid := (local.global_position + target.global_position) * 0.5
	var span := local.global_position.distance_to(target.global_position)
	var side := (target.global_position - local.global_position).normalized().cross(Vector3.UP)
	if side.length() < 0.05:
		side = local.global_transform.basis.x
	side = side.normalized()
	# Keep the camera inside the arena: at a team spawn the outside choice sits
	# behind the spawn hill and frames the wall instead of the two bodies.
	if (mid + side * 6.0).length() > (mid - side * 6.0).length():
		side = -side
	var distance := clampf(span * 1.5 + 2.4, 4.2, 9.0)
	cam.global_position = mid + side * distance + Vector3(0.0, 1.35, 0.0)
	cam.look_at(mid + Vector3(0.0, 0.9, 0.0), Vector3.UP)
	cam.current = true
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var dir := "res://docs/qa-scale"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var file_name := "net_%s.png" % tag
	image.save_png(ProjectSettings.globalize_path(dir + "/" + file_name))
	screenshots.append({
		"file": file_name, "role": role,
		"local": local.global_position, "target": target.global_position,
		"distance": snappedf(span, 0.01), "target_skin": target_skin,
		"moved_for_shot": moved,
		"size": [image.get_width(), image.get_height()],
	})
	print("SKIN_SCALE_NET shot role=%s saved=%s" % [role, file_name])
	get_tree().paused = false
	cam.queue_free()
	var game_camera = game.get("camera")
	if game_camera is Camera3D and is_instance_valid(game_camera):
		(game_camera as Camera3D).current = true


func _body_height(root: Node3D, path: String) -> float:
	if root == null:
		return 0.0
	var holder := root.get_node_or_null(path) as Node3D
	if holder == null:
		return 0.0
	return HeroUnit.model_body_world_aabb(holder).size.y


func _report() -> void:
	var local_height := 0.0
	for entry in entries:
		if String(entry["who"]) == "local":
			local_height = float(entry["height"])
			break
	if entries.size() < 2:
		failures.append("nothing to compare with the local hero")
	print("SKIN_SCALE_NET_SUMMARY role=%s local=%.3f bodies=%d failures=%d" % [
		role, local_height, entries.size() - 1, failures.size()])
	print("SKIN_SCALE_NET_RESULT=%s role=%s failures=%s" % [
		"PASS" if failures.is_empty() else "FAIL", role, str(failures)])


func _write_json() -> void:
	if out_path.is_empty():
		return
	var payload := {
		"role": role,
		"tag": tag,
		"peer_id": player_id,
		"host": bool(NetworkManager.is_host),
		"tolerance": TOLERANCE,
		"entries": entries,
		"screenshots": screenshots,
		"failures": failures,
	}
	var file := FileAccess.open(out_path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(payload, "  "))
		file.close()


func _on_match_started(_room_id: int, _host_id: int, _players: Array) -> void:
	if match_started_usec == 0:
		match_started_usec = Time.get_ticks_usec()
