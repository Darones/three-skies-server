extends Node3D

## Network sound replication probe.
##
## Three real clients against a local Go server, exactly like a live match:
##   host   - joins first, owns the bots/shell simulation.
##   guest1 - joins second, enemy team.
##   guest2 - joins third, same team as the host.
##
## After live the probe injects the events a 20 s bot fight cannot guarantee on
## demand, all through the production network paths:
##   * host spawns a real local shell (`_spawn_shell`) so every client gets
##     `shell_state` and the shell's 3.4 s strikes relay real `shell_bolt`
##     match_events;
##   * guest1 walks up to the shell and sends a real `shell_attack`, so the
##     server broadcasts `shell_damage` to every client;
##   * host kills one of its server-owned bots with `bot_damage`, so every
##     client receives the lethal `damage` + `death` packets.
## Bots fight on their own in between, which produces natural hit echoes.
##
## Run with `--sfx-net-log` in every client; game.gd then prints one
## `[SFX-QA] role=... event=...` line per audible combat event. See
## `tools/run_net_sfx.ps1` for the runner and counting.
##
##   godot_console --path . --fixed-fps 60 tools/NetSfxProbe.tscn -- \
##     --role=host --pid=201 --class=0 --team=0 --ws=ws://127.0.0.1:8096/ws \
##     --seconds=24 --sfx-net-log
##
## PASS is computed by the runner from the logs, not by this scene.

const MAIN_SCENE := "res://scenes/Main.tscn"

var role := "host"
var ws_url := "ws://127.0.0.1:8096/ws"
var player_name := "SfxHost"
var player_id := 201
var hero_class := 0
var team := 0
var run_seconds := 24.0
var inject := true
var target_size := Vector2i(960, 540)

var game: Node = null
var match_started_usec := 0
var live_usec := 0
var shell_seen := false


func _ready() -> void:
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
			run_seconds = maxf(10.0, float(arg.trim_prefix("--seconds=")))
		elif arg == "--no-inject":
			inject = false
		elif arg == "--dry":
			print("NET_SFX_DRY_OK role=%s peer=%d" % [role, player_id])
			get_tree().quit()
			return

	get_tree().root.content_scale_size = Vector2i(960, 540)
	if DeviceProfile.QUALITY_VALUES.has("low"):
		DeviceProfile.graphics_quality = "low"
		DeviceProfile.quality_override = ""
	DeviceProfile.apply_graphics_quality()
	DisplayServer.window_set_size(target_size)
	for _i in 3:
		await get_tree().process_frame
	await _run()


func _run() -> void:
	NetworkManager.ws_url = ws_url
	NetworkManager.net_profile = true
	if not NetworkManager.match_started.is_connected(_on_match_started):
		NetworkManager.match_started.connect(_on_match_started)
	if not NetworkManager.shell_state_received.is_connected(_on_shell_state):
		NetworkManager.shell_state_received.connect(_on_shell_state)
	var error := NetworkManager.connect_to_server(hero_class, team, player_name, player_id)
	if error != OK:
		printerr("NET_SFX connect error=%d" % error)
		get_tree().quit(2)
		return
	var deadline := Time.get_ticks_usec() + 90_000_000
	while match_started_usec == 0 and Time.get_ticks_usec() < deadline:
		await get_tree().process_frame
	if match_started_usec == 0:
		printerr("NET_SFX no match_start")
		get_tree().quit(3)
		return

	var packed := load(MAIN_SCENE) as PackedScene
	if packed == null:
		printerr("NET_SFX cannot load Main.tscn")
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
	# The real LoadingScreen acks the loaded battle scene before match_begin.
	# Without it the server keeps a bot in this human's slot, then takes the
	# slot over later and every host-simulated bot attack is "invalid_source".
	NetworkManager.send_client_ready()
	var live_deadline := Time.get_ticks_usec() + 45_000_000
	while String(game.get("state")) != "live" and Time.get_ticks_usec() < live_deadline:
		await get_tree().process_frame
	if String(game.get("state")) != "live":
		printerr("NET_SFX never reached live state=%s" % String(game.get("state")))
		get_tree().quit(5)
		return
	live_usec = Time.get_ticks_usec()
	print("NET_SFX live role=%s peer=%d host=%s players=%d" % [
		role, NetworkManager.local_peer_id, str(NetworkManager.is_host),
		NetworkManager.match_players.size(),
	])

	# Let the bot fight start and the first bot_states reach the guests.
	await get_tree().create_timer(2.0).timeout
	if inject:
		await _inject_events()

	var end_usec := live_usec + int(run_seconds * 1_000_000.0)
	while Time.get_ticks_usec() < end_usec:
		await get_tree().process_frame
	print("NET_SFX done role=%s peer=%d live_ms=%d" % [
		role, NetworkManager.local_peer_id,
		int(float(Time.get_ticks_usec() - live_usec) / 1000.0),
	])
	NetworkManager.net_profile = false
	await RenderingServer.frame_post_draw
	get_tree().quit(0)


func _inject_events() -> void:
	if NetworkManager.is_host:
		# A real local shell: its 10 Hz shell_state travels to the server, so
		# the guests get a live shell copy and subsequent bolt events.
		if game.get("shell") == null:
			game.call("_spawn_shell")
		print("NET_SFX injected=shell_spawn role=%s" % role)
		await get_tree().create_timer(1.0).timeout
		# A real host-side bolt: plays the host thunder locally and sends the
		# shell_bolt match_event to every guest through the server.
		game.call("shell_bolt", Vector3(0.0, 0.0, 4.0), 2.7, 44.0)
		print("NET_SFX injected=shell_bolt role=%s" % role)
		await get_tree().create_timer(0.5).timeout
		var bot_id := _first_live_bot_id()
		if bot_id != 0:
			# 100 + 100 + 800 + 800 kills a 1050 HP bot through the normal
			# host -> server -> broadcast damage/death path.
			for amount in [100.0, 100.0, 800.0, 800.0]:
				NetworkManager.send_bot_damage(bot_id, amount)
				await get_tree().create_timer(0.3).timeout
			print("NET_SFX injected=bot_death bot=%d role=%s" % [bot_id, role])
		return
	# Guests: wait for the host's shell copy, then hit it from melee range.
	var wait_deadline := Time.get_ticks_usec() + 15_000_000
	while not shell_seen and Time.get_ticks_usec() < wait_deadline:
		await get_tree().process_frame
	if not shell_seen:
		print("NET_SFX injected=no_shell role=%s" % role)
		return
	var player: Variant = game.get("player")
	if player is Node3D:
		(player as Node3D).global_position = Vector3(0.0, 0.76, 3.0)
	# Give the 12 Hz state tick time to put us in melee range on the server.
	await get_tree().create_timer(0.7).timeout
	NetworkManager.send_shell_attack(300.0, NetworkManager.local_peer_id)
	print("NET_SFX injected=shell_attack role=%s" % role)


func _first_live_bot_id() -> int:
	var bots: Variant = game.get("network_bots")
	if not (bots is Dictionary):
		return 0
	for bot_id in (bots as Dictionary).keys():
		var bot: Variant = (bots as Dictionary).get(bot_id)
		if bot != null and is_instance_valid(bot) and not bool(bot.get("dead")):
			return int(bot_id)
	return 0


func _on_match_started(_room_id: int, _host_id: int, _players: Array) -> void:
	if match_started_usec == 0:
		match_started_usec = Time.get_ticks_usec()


func _on_shell_state(state: Dictionary) -> void:
	if bool(state.get("alive", false)):
		shell_seen = true
