extends Node3D

## Showcase bot skins across real clients (3 processes + local Go server).
##
## Proves:
##   * the host and both guests see the SAME skin_id for the SAME bot id;
##   * exactly 1-2 bots wear a premium skin for the match;
##   * guests build the skinned body (skeleton scene + its native weapon) and
##     save a screenshot of it;
##   * after the host leaves and the role moves, the surviving clients keep the
##     same skin ids and a puppet is rebuilt without a duplicate Model holder;
##   * the worst frame around the first skinned body is recorded.
##
## Run windowed, one process per role (tools/run_bot_skin_net.ps1 starts them):
##   godot_console --fixed-fps 60 --path . tools/BotSkinNetProbe.tscn -- \
##     --role=guest --pid=202 --class=1 --team=1 --seconds=34 \
##     --ws=ws://127.0.0.1:8097/ws --out=...json

const MAIN_SCENE := "res://scenes/Main.tscn"
const SkinCatalog = preload("res://scripts/skin_catalog.gd")
const SAMPLE_INTERVAL := 0.5
const BEFORE_SECONDS := 10.0
const SHOT_BEFORE_SECONDS := 2.0
const SHOT_RETRY_INTERVAL := 0.75
const SHOT_RETRIES := 10
const SHOT_AFTER_SECONDS := 24.0
const AFTER_SECONDS := 26.0
const SKIN_APPEAR_WINDOW_SEC := 3.0

var role := "guest"
var ws_url := "ws://127.0.0.1:8097/ws"
var player_name := "Probe"
var player_id := 202
var hero_class := 1
var team := 1
var run_seconds := 34.0
var leave_at_seconds := 15.0
var out_path := ""
var tag := "run"
var target_size := Vector2i(960, 540)

var game: Node = null
var live_usec := 0
var match_started_usec := 0
var host_changed_usec := 0
var host_role_moves := 0
var is_host_after_migration := false

var sample_timer := 0.0
var before_skins: Dictionary = {}
var before_infos: Dictionary = {}
var after_skins: Dictionary = {}
var after_infos: Dictionary = {}
var final_skins: Dictionary = {}
var before_taken := false
var after_taken := false
var screenshots: Array = []
var screenshot_camera: Camera3D = null

# Frame timing around the first skinned body (the "first appearance" hitch).
var _last_frame_usec := 0
var _first_skin_usec := -1
var _first_skin_role_msec := -1
var _max_frame_all_ms := 0.0
var _max_frame_all_at_usec := 0
var _max_frame_skin_window_ms := 0.0
var _frames_skin_window := 0

var fail_reasons: Array[String] = []


func _ready() -> void:
	# Screenshots pause the tree for two frames so the game's fog/visibility
	# pass cannot hide the target between the camera placement and the draw.
	process_mode = Node.PROCESS_MODE_ALWAYS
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
		elif arg.begins_with("--leave-at="):
			leave_at_seconds = maxf(5.0, float(arg.trim_prefix("--leave-at=")))
		elif arg.begins_with("--out="):
			out_path = arg.trim_prefix("--out=")
		elif arg == "--dry":
			print("BOT_SKIN_NET_DRY_OK role=%s" % role)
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
	Engine.max_fps = 60
	for _i in 3:
		await get_tree().process_frame
	await _run()


func _run() -> void:
	NetworkManager.ws_url = ws_url
	if not NetworkManager.match_started.is_connected(_on_match_started):
		NetworkManager.match_started.connect(_on_match_started)
	if not NetworkManager.host_changed.is_connected(_on_host_changed):
		NetworkManager.host_changed.connect(_on_host_changed)
	var error := NetworkManager.connect_to_server(hero_class, team, player_name, player_id)
	if error != OK:
		printerr("BOT_SKIN_NET connect error=%d" % error)
		get_tree().quit(2)
		return
	var deadline := Time.get_ticks_usec() + 90_000_000
	while match_started_usec == 0 and Time.get_ticks_usec() < deadline:
		await get_tree().process_frame
	if match_started_usec == 0:
		printerr("BOT_SKIN_NET no match_start")
		get_tree().quit(3)
		return

	var packed := load(MAIN_SCENE) as PackedScene
	if packed == null:
		printerr("BOT_SKIN_NET cannot load Main.tscn")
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
		printerr("BOT_SKIN_NET never reached live state=%s" % String(game.get("state")))
		get_tree().quit(5)
		return

	live_usec = Time.get_ticks_usec()
	_last_frame_usec = live_usec
	print("BOT_SKIN_NET live role=%s peer=%d host=%s players=%d" % [
		role, NetworkManager.local_peer_id, str(NetworkManager.is_host),
		NetworkManager.match_players.size(),
	])

	if role == "host":
		await _host_loop()
	else:
		await _guest_loop()
	_report()
	_write_json()
	await RenderingServer.frame_post_draw
	get_tree().quit(0 if fail_reasons.is_empty() else 1)


func _host_loop() -> void:
	# The host owns the bot bodies; sample the same map the guests get from
	# bot_states before the deliberate quit.
	await _wait_until(BEFORE_SECONDS)
	_take_before()
	await _wait_until(leave_at_seconds)
	print("BOT_SKIN_NET host quitting at live+%.1fs (migration follows)" % leave_at_seconds)
	NetworkManager.net_profile = false


func _guest_loop() -> void:
	# Early in the live match every bot is at its spawn and alive; a single
	# premium bot that dies before the +10 snapshot must not cost the proof.
	# Retry a few times in case the first skinned body arrives a tick later.
	await _wait_until(SHOT_BEFORE_SECONDS)
	for attempt in SHOT_RETRIES:
		await _capture_skinned_bot("guest_before_migration")
		if not screenshots.is_empty():
			break
		await _wait_until(SHOT_BEFORE_SECONDS + SHOT_RETRY_INTERVAL * float(attempt + 1))
	await _wait_until(BEFORE_SECONDS)
	_take_before()
	await _wait_until(SHOT_AFTER_SECONDS)
	_take_after()
	await _capture_skinned_bot("guest_after_migration")
	await _wait_until(maxf(AFTER_SECONDS, run_seconds))


func _wait_until(seconds: float) -> void:
	var end_usec := live_usec + int(seconds * 1_000_000.0)
	while Time.get_ticks_usec() < end_usec:
		await get_tree().process_frame


func _process(_delta: float) -> void:
	if game == null or not is_instance_valid(game):
		return
	var now := Time.get_ticks_usec()
	# Frame cost is measured from scene creation, not from live: the host
	# builds its skinned bots during the loading phase (behind the class-select
	# panel), and a guest can receive the first bot_states before live too. That
	# first build is exactly the hitch this number exists for.
	if _last_frame_usec > 0:
		var frame_ms := float(now - _last_frame_usec) / 1000.0
		if frame_ms > _max_frame_all_ms:
			_max_frame_all_ms = frame_ms
			# Kept so the report can say WHERE the worst frame was: a negative
			# value is before "live" (scene build / warm), positive is in the fight.
			_max_frame_all_at_usec = now
		if _first_skin_usec >= 0 and now - _first_skin_usec <= int(SKIN_APPEAR_WINDOW_SEC * 1_000_000.0):
			_max_frame_skin_window_ms = maxf(_max_frame_skin_window_ms, frame_ms)
			_frames_skin_window += 1
	_last_frame_usec = now
	sample_timer -= _delta
	if sample_timer > 0.0:
		return
	sample_timer = SAMPLE_INTERVAL
	var skins := _skin_map()
	if _first_skin_usec < 0 and _premium_count(skins) > 0:
		_first_skin_usec = now
		_first_skin_role_msec = int(float(now - live_usec) / 1000.0) if live_usec > 0 else -1
		print("BOT_SKIN_NET first_skin role=%s live+%dms skins=%s" % [
			role, _first_skin_role_msec, str(skins),
		])


func _take_before() -> void:
	before_skins = _skin_map()
	before_infos = _body_infos()
	before_taken = true
	print("BOT_SKIN_NET before role=%s host=%s skins=%s premium=%d" % [
		role, str(NetworkManager.is_host), str(before_skins), _premium_count(before_skins),
	])


func _take_after() -> void:
	after_skins = _skin_map()
	after_infos = _body_infos()
	after_taken = true
	final_skins = after_skins
	is_host_after_migration = NetworkManager.is_host
	print("BOT_SKIN_NET after role=%s host=%s host_changed=%s skins=%s premium=%d dup=%s" % [
		role, str(NetworkManager.is_host), str(host_changed_usec > 0),
		str(after_skins), _premium_count(after_skins), str(_duplicate_ids()),
	])


## Bot id -> skin. Host bodies live in network_bots, guest puppets in
## remote_players; after a migration the same id moves from one to the other.
func _skin_map() -> Dictionary:
	var out: Dictionary = {}
	if game == null or not is_instance_valid(game):
		return out
	var bots: Dictionary = game.get("network_bots")
	for bot_id in bots.keys():
		var bot = bots.get(bot_id)
		if bot == null or not is_instance_valid(bot):
			continue
		out[int(bot_id)] = int(bot.get("bot_skin_id"))
	var remotes: Dictionary = game.get("remote_players")
	for bot_id in remotes.keys():
		if bots.has(bot_id):
			continue
		var remote = remotes.get(bot_id)
		if remote == null or not is_instance_valid(remote):
			continue
		if int(bot_id) >= 0 and not bool(remote.get("is_bot")):
			continue
		out[int(bot_id)] = int(remote.get("skin_id"))
	return out


func _body_infos() -> Dictionary:
	var out: Dictionary = {}
	var remotes: Dictionary = game.get("remote_players")
	for bot_id in remotes.keys():
		var remote = remotes.get(bot_id)
		if remote == null or not is_instance_valid(remote):
			continue
		if int(bot_id) >= 0 and not bool(remote.get("is_bot")):
			continue
		var holder_count := 0
		for child in remote.get_children():
			if String(child.name) == "Model" or String(child.name) == "PlaceholderBody":
				holder_count += 1
		out[int(bot_id)] = {
			"skin_id": int(remote.get("skin_id")),
			"model_path": String(remote.get("model_path")),
			"mesh_count": remote.find_children("*", "MeshInstance3D", true, false).size(),
			"model_holders": holder_count,
			"alive": not bool(remote.get("dead")),
		}
	return out


func _premium_count(skins: Dictionary) -> int:
	var count := 0
	for bot_id in skins.keys():
		var skin := int(skins[bot_id])
		# Skin 5 is the free Dark default minion, not a premium showcase skin.
		if skin > 0 and skin != SkinCatalog.DARK_DEFAULT_SKIN_ID:
			count += 1
	return count


func _duplicate_ids() -> Array:
	var local_ids: Array = []
	var remote_ids: Array = []
	var bots: Dictionary = game.get("network_bots")
	for bot_id in bots.keys():
		var bot = bots.get(bot_id)
		if bot != null and is_instance_valid(bot):
			local_ids.append(int(bot_id))
	var remotes: Dictionary = game.get("remote_players")
	for bot_id in remotes.keys():
		var remote = remotes.get(bot_id)
		if remote == null or not is_instance_valid(remote):
			continue
		if int(bot_id) < 0 or bool(remote.get("is_bot")):
			remote_ids.append(int(bot_id))
	var duplicates: Array = []
	for bot_id in local_ids:
		if remote_ids.has(bot_id):
			duplicates.append(int(bot_id))
	return duplicates


## Picks a skinned bot, makes its body visible for one frame (the fog rule can
## hide a distant enemy) and saves a close-up through a temporary camera.
## Prefers the skeleton warrior (skin 4) and the rogue (6): their blade/shield
## and crossbow are the most readable proof that the skin's native weapon came
## with the body.
func _capture_skinned_bot(shot_tag: String) -> void:
	if game == null:
		return
	var target: Node3D = null
	var target_id := 0
	var target_skin := 0
	var candidates: Array = []
	var bots: Dictionary = game.get("network_bots")
	for bot_id in bots.keys():
		var bot = bots.get(bot_id)
		if bot == null or not is_instance_valid(bot):
			continue
		var skin := int(bot.get("bot_skin_id"))
		if skin > 0:
			candidates.append({
				"node": bot, "id": int(bot_id), "skin": skin,
				"alive": not bool(bot.get("dead")),
			})
	var remotes: Dictionary = game.get("remote_players")
	for bot_id in remotes.keys():
		var remote = remotes.get(bot_id)
		if remote == null or not is_instance_valid(remote):
			continue
		var skin := int(remote.get("skin_id"))
		if skin > 0:
			candidates.append({
				"node": remote, "id": int(bot_id), "skin": skin,
				"alive": not bool(remote.get("dead")),
			})
	# A dead body is hidden after its death clip, so the camera would frame an
	# empty spot: pass 1 takes an alive bot of the preferred skin, pass 2 any
	# alive skinned bot. If everything is dead the shot is skipped, not faked.
	var chosen: Dictionary = {}
	for want_alive in [true, false]:
		for preferred in [4, 6, 7]:
			for candidate in candidates:
				if int(candidate["skin"]) != preferred:
					continue
				if want_alive and not bool(candidate["alive"]):
					continue
				chosen = candidate
				break
			if not chosen.is_empty():
				break
		if not chosen.is_empty():
			break
	if chosen.is_empty():
		print("BOT_SKIN_NET shot skipped role=%s tag=%s: no skinned bot" % [role, shot_tag])
		return
	target = chosen["node"] as Node3D
	target_id = int(chosen["id"])
	target_skin = int(chosen["skin"])
	if bool(target.get("dead")):
		print("BOT_SKIN_NET shot skipped role=%s tag=%s: skinned bot %d is dead" % [
			role, shot_tag, target_id,
		])
		return

	var had_occluded = bool(target.get("occluded_from_player"))
	target.set("occluded_from_player", false)
	if target.get("bush_hidden") != null:
		target.set("bush_hidden", false)
	if target.get("in_bush") != null:
		target.set("in_bush", false)
	if target.has_method("_refresh_visibility"):
		target.call("_refresh_visibility")

	if screenshot_camera == null:
		screenshot_camera = Camera3D.new()
		screenshot_camera.name = "BotSkinShotCamera"
		screenshot_camera.fov = 30.0
		screenshot_camera.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(screenshot_camera)
	# Freeze the match for the pair so game.gd's fog/visibility pass cannot
	# re-hide the target between the camera placement and the draw, and the bot
	# cannot walk out of the frame. The probe itself keeps running.
	get_tree().paused = true
	# RemotePlayer's rotation is the host's entity yaw (model -Z is forward).
	# Capture both sides once: the pair is the honest proof that the skin, its
	# weapon and the animation are on the body, whichever way the bot happened
	# to face this second. The report uses the side with the face.
	var forward := Vector3(0.0, 0.0, -1.0).rotated(Vector3.UP, target.rotation.y)
	for side in ["front", "back"]:
		var sign := 1.0 if side == "front" else -1.0
		screenshot_camera.global_position = target.global_position + forward * 5.2 * sign + Vector3(0.0, 1.9, 0.0)
		screenshot_camera.look_at(target.global_position + Vector3(0.0, 1.15, 0.0), Vector3.UP)
		screenshot_camera.current = true
		await get_tree().process_frame
		await get_tree().process_frame
		var active := get_viewport().get_camera_3d()
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		var dir := "res://docs/qa-botskins"
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
		var file_name := "%s_%s_skin%d_%s.png" % [shot_tag, role, target_skin, side]
		image.save_png(ProjectSettings.globalize_path(dir + "/" + file_name))
		screenshots.append({
			"file": file_name, "bot_id": target_id, "skin_id": target_skin, "side": side,
			"size": [image.get_width(), image.get_height()],
			"active_camera": String(active.name) if active != null else "<none>",
			"camera_pos": screenshot_camera.global_position,
			"target_pos": target.global_position,
			"target_yaw": target.rotation.y,
		})
		print("BOT_SKIN_NET shot role=%s tag=%s bot=%d skin=%d side=%s file=%s cam_active=%s" % [
			role, shot_tag, target_id, target_skin, side, file_name,
			String(active.name) if active != null else "<none>",
		])
	get_tree().paused = false
	target.set("occluded_from_player", had_occluded)
	var game_camera = game.get("camera")
	if game_camera is Camera3D and is_instance_valid(game_camera):
		(game_camera as Camera3D).current = true


func _report() -> void:
	if role == "host":
		if before_skins.is_empty():
			fail_reasons.append("host has no bot skins")
		if _premium_count(before_skins) < 1 or _premium_count(before_skins) > 2:
			fail_reasons.append("host premium count %d" % _premium_count(before_skins))
	else:
		if not before_taken:
			fail_reasons.append("before snapshot missing")
		if not after_taken:
			fail_reasons.append("after snapshot missing")
		if not _duplicate_ids().is_empty():
			fail_reasons.append("duplicate bot bodies %s" % str(_duplicate_ids()))
		for bot_id in after_infos.keys():
			var info: Dictionary = after_infos[bot_id]
			if int(info["skin_id"]) > 0 and int(info["model_holders"]) != 1:
				fail_reasons.append("bot %d holders %d" % [bot_id, int(info["model_holders"])])
		if role == "guest" and screenshots.is_empty():
			fail_reasons.append("no screenshot")
		if host_changed_usec == 0:
			fail_reasons.append("host_changed never seen")
	print("BOT_SKIN_NET_RESULT=%s role=%s failures=%s" % [
		"PASS" if fail_reasons.is_empty() else "FAIL", role, str(fail_reasons),
	])


func _write_json() -> void:
	if out_path.is_empty():
		return
	var payload := {
		"role": role,
		"tag": tag,
		"peer_id": player_id,
		"host": bool(NetworkManager.is_host),
		"host_changed": host_changed_usec > 0,
		"host_role_moves": host_role_moves,
		"is_host_after_migration": is_host_after_migration,
		"before": {"skins": before_skins, "infos": before_infos, "taken": before_taken},
		"after": {"skins": after_skins, "infos": after_infos, "taken": after_taken},
		"premium_before": _premium_count(before_skins),
		"premium_after": _premium_count(after_skins),
		"duplicates": _duplicate_ids(),
		"screenshots": screenshots,
		"first_skin_live_msec": _first_skin_role_msec,
		"max_frame_all_ms": snappedf(_max_frame_all_ms, 0.1),
		"max_frame_all_at_live_ms": snappedf(
			float(_max_frame_all_at_usec - live_usec) / 1000.0 if live_usec > 0 else -1.0, 1.0
		),
		"max_frame_skin_window_ms": snappedf(_max_frame_skin_window_ms, 0.1),
		"frames_skin_window": _frames_skin_window,
		"failures": fail_reasons,
	}
	var file := FileAccess.open(out_path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(payload, "  "))


func _on_match_started(_room_id: int, _host_id: int, _players: Array) -> void:
	if match_started_usec == 0:
		match_started_usec = Time.get_ticks_usec()


func _on_host_changed(_new_host_id: int) -> void:
	if live_usec == 0:
		return
	host_changed_usec = Time.get_ticks_usec()
	host_role_moves += 1
	print("BOT_SKIN_NET host_changed role=%s live+%dms host_now=%s" % [
		role, int(float(host_changed_usec - live_usec) / 1000.0), str(NetworkManager.is_host),
	])
