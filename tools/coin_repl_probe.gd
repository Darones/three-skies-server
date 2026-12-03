extends Node3D

## Coin replication probe: two or three real clients against a local Go server.
##
## The host (first join) walks the fountain ring and collects coins with its
## local player and bots. A guest stays idle at spawn. Before the fix every
## client spawned its own coins, so the host's count dropped while the guest's
## stayed at GOLD_COIN_MAX_COUNT and the coin positions never matched. After
## the fix the guest renders the host's list: every host pickup removes one
## coin on the guest, and the pick counters are equal.
##
## Usage, one process per role:
##   godot_console --path . tools/CoinReplProbe.tscn -- --role=host \
##     --pid=201 --name=Host --class=0 --team=0 \
##     --ws=ws://127.0.0.1:8095/ws --seconds=20 --move-at=3 --out=...
##
## Report: NET_COIN_JSON_BEGIN/END + NET_COIN_RESULT line. See
## tools/run_coin_repl.ps1.

const MAIN_SCENE := "res://scenes/Main.tscn"
const SAMPLE_INTERVAL := 0.25
const ORBIT_INTERVAL := 0.5
const ORBIT_RADIUS := 5.6
# Stop collecting this long before the run ends so the last snapshot with the
# final pickups reaches every guest before it quits.
const DRAIN_MSEC := 1200

var role := "guest"
var ws_url := "ws://127.0.0.1:8095/ws"
var player_name := "CoinProbe"
var player_id := 201
var hero_class := 0
var team := 0
var run_seconds := 18.0
var move_at_seconds := 3.0
var guest_collect_at := 0.0
var out_path := ""
var tag := "run"
var target_size := Vector2i(800, 450)

var game: Node = null
var live_usec := 0
var match_started_usec := 0
var sample_timer := 0.0
var orbit_timer := 0.0
var orbit_angle := 0.0
var orbit_active := false
var samples: Array[Dictionary] = []
var last_count := -1
var count_drops := 0
var count_rises := 0
var max_count := 0
var checksum_start := 0.0
var checksum_end := 0.0
var fail_reasons: Array[String] = []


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
		elif arg.begins_with("--seconds="):
			run_seconds = maxf(8.0, float(arg.trim_prefix("--seconds=")))
		elif arg.begins_with("--move-at="):
			move_at_seconds = maxf(0.0, float(arg.trim_prefix("--move-at=")))
		elif arg.begins_with("--guest-collect-at="):
			guest_collect_at = maxf(0.0, float(arg.trim_prefix("--guest-collect-at=")))
		elif arg.begins_with("--out="):
			out_path = arg.trim_prefix("--out=")
		elif arg == "--dry":
			print("COIN_REPL_DRY_OK role=%s class=%d" % [role, hero_class])
			get_tree().quit()
			return

	if target_size.x < 500:
		DeviceProfile.mobile_ui = true
		DeviceProfile.touch_controls = true
	get_tree().root.content_scale_size = Vector2i(800, 450)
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
	var error := NetworkManager.connect_to_server(hero_class, team, player_name, player_id)
	if error != OK:
		printerr("COIN_REPL connect error=%d" % error)
		get_tree().quit(2)
		return
	var deadline := Time.get_ticks_usec() + 90_000_000
	while match_started_usec == 0 and Time.get_ticks_usec() < deadline:
		await get_tree().process_frame
	if match_started_usec == 0:
		printerr("COIN_REPL no match_start")
		get_tree().quit(3)
		return

	var packed := load(MAIN_SCENE) as PackedScene
	if packed == null:
		printerr("COIN_REPL cannot load Main.tscn")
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
	# LoadingScreen sends this in the real client. The probe skips that screen,
	# so without client_ready the server times the loading phase out, converts
	# every player to a late/bot slot and leaves room.hostID at 0 (no coin
	# authority at all).
	NetworkManager.send_client_ready()
	var live_deadline := Time.get_ticks_usec() + 45_000_000
	while String(game.get("state")) != "live" and Time.get_ticks_usec() < live_deadline:
		await get_tree().process_frame
	if String(game.get("state")) != "live":
		printerr("COIN_REPL never reached live state=%s" % String(game.get("state")))
		get_tree().quit(5)
		return
	live_usec = Time.get_ticks_usec()
	var coins: Array = game.get("gold_coins")
	max_count = maxi(max_count, coins.size())
	checksum_start = _checksum(coins)
	print("COIN_REPL live role=%s peer=%d host=%s coin_sync=%s players=%d" % [
		role, NetworkManager.local_peer_id, str(NetworkManager.is_host),
		str((NetworkManager.get("coin_sync") == true)), NetworkManager.match_players.size(),
	])
	if role == "host" and move_at_seconds > 0.0:
		orbit_active = true
	if role.begins_with("guest") and guest_collect_at > 0.0:
		pass
	await _loop()
	_report()
	NetworkManager.net_profile = false
	await RenderingServer.frame_post_draw
	get_tree().quit(0)


func _loop() -> void:
	var end_usec := live_usec + int(run_seconds * 1_000_000.0)
	var collect_at_usec := live_usec + int(guest_collect_at * 1_000_000.0)
	var active_end_usec := end_usec - DRAIN_MSEC * 1000
	while Time.get_ticks_usec() < end_usec:
		await get_tree().process_frame
		if Time.get_ticks_usec() >= active_end_usec:
			orbit_active = false
			continue
		if role.begins_with("guest") and guest_collect_at > 0.0 and not orbit_active and Time.get_ticks_usec() >= collect_at_usec:
			orbit_active = true
		if orbit_active:
			orbit_timer -= get_process_delta_time()
			if orbit_timer <= 0.0:
				orbit_timer = ORBIT_INTERVAL
				_orbit_player()


func _orbit_player() -> void:
	var fountain: Node3D = game.get("gold_fountain")
	var player = game.get("player")
	if fountain == null or not is_instance_valid(fountain):
		return
	if player == null or not is_instance_valid(player):
		return
	orbit_angle += 0.9
	(player as Node3D).global_position = fountain.global_position + Vector3(
		cos(orbit_angle) * ORBIT_RADIUS, 0.76, sin(orbit_angle) * ORBIT_RADIUS
	)


func _process(delta: float) -> void:
	if live_usec == 0 or game == null:
		return
	sample_timer -= delta
	if sample_timer > 0.0:
		return
	sample_timer = SAMPLE_INTERVAL
	_sample()


func _sample() -> void:
	var coins: Array = game.get("gold_coins")
	var count := coins.size()
	max_count = maxi(max_count, count)
	if last_count >= 0:
		if count < last_count:
			count_drops += last_count - count
		elif count > last_count:
			count_rises += count - last_count
	if last_count < 0:
		checksum_start = _checksum(coins)
	checksum_end = _checksum(coins)
	var player = game.get("player")
	var local_picked := 0
	if player != null and is_instance_valid(player):
		local_picked = int(player.get("match_coins_collected"))
	samples.append({
		"t": int(float(Time.get_ticks_usec() - live_usec) / 1000.0),
		"n": count,
		"cs": _checksum(coins),
		"rise": count_rises,
		"drop": count_drops,
		"picked": local_picked,
	})
	last_count = count


func _checksum(coins: Array) -> float:
	# Position fingerprint: equal only when both clients show the same coins
	# at the same coordinates. Rounded so JSON noise does not matter.
	var value := 0.0
	for coin in coins:
		if coin == null or not is_instance_valid(coin):
			continue
		var p: Vector3 = (coin as Node3D).global_position
		value += snappedf(p.x, 0.01) * 13.37 + snappedf(p.z, 0.01) * 7.77
	return snappedf(value, 0.01)


func _on_match_started(_room_id: int, _host_id: int, _players: Array) -> void:
	if match_started_usec == 0:
		match_started_usec = Time.get_ticks_usec()


func _report() -> void:
	var local_picked := 0
	var player = game.get("player")
	if player != null and is_instance_valid(player):
		local_picked = int(player.get("match_coins_collected"))
	var pickup_total: Variant = game.get("coin_pickup_total")
	var picks_received: Variant = game.get("coin_picks_received")
	var host_pickups := int(pickup_total) if pickup_total != null else -1
	var guest_picks := int(picks_received) if picks_received != null else -1
	if role == "host" and local_picked <= 0 and host_pickups <= 0:
		fail_reasons.append("host collected no coins: harness sanity failed")
	if role.begins_with("guest") and guest_collect_at > 0.0 and local_picked <= 0:
		fail_reasons.append("guest local player collected no coins after moving to the ring")

	var report := {
		"role": role,
		"tag": tag,
		"ws_url": ws_url,
		"is_host": NetworkManager.is_host,
		"local_peer_id": NetworkManager.local_peer_id,
		"coin_sync": (NetworkManager.get("coin_sync") == true),
		"run_seconds": run_seconds,
		"move_at_seconds": move_at_seconds,
		"guest_collect_at": guest_collect_at,
		"local_picked": local_picked,
		"host_pickup_total": host_pickups,
		"guest_picks_received": guest_picks,
		"count_drops": count_drops,
		"count_rises": count_rises,
		"max_count": max_count,
		"end_count": last_count,
		"checksum_start": checksum_start,
		"checksum_end": checksum_end,
		"rx_by_type": NetworkManager.net_rx_count.duplicate(),
		"tx_by_type": NetworkManager.net_tx_count.duplicate(),
		"samples": samples,
		"fail_reasons": fail_reasons,
	}
	print("NET_COIN_JSON_BEGIN")
	print(JSON.stringify(report, "  "))
	print("NET_COIN_JSON_END")
	var passed := fail_reasons.is_empty()
	print("NET_COIN_RESULT=%s role=%s host=%s sync=%s end_count=%d drops=%d picked=%d pick_total=%d picks_rx=%d checksum=%.2f" % [
		"PASS" if passed else "FAIL", role, str(NetworkManager.is_host),
		str((NetworkManager.get("coin_sync") == true)), last_count, count_drops, local_picked,
		host_pickups, guest_picks, checksum_end,
	])
	if not out_path.is_empty():
		DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
		var file := FileAccess.open(out_path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(report, "  "))
			file.close()
			print("NET_COIN_SAVED ", out_path)



