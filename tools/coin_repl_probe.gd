extends Node3D

## Coin replication probe, including host migration and reconnect.
##
## Modes:
##   replicate (default) - host collects, guests render the same list.
##   migrate            - the host drops its socket at live+drop_at and quits;
##                        the server moves the host role to the next player.
##                        The remaining clients must agree on the coin list and
##                        pickups must keep arriving from the new host.
##   reconnect          - same drop, but the old host stays alive and resumes
##                        during the grace window. After the resume it must be
##                        a guest with one list (no local duplicate) and its
##                        gold must not jump by the same coins twice.
##
## One process per role:
##   godot_console --path . --fixed-fps 60 tools/CoinReplProbe.tscn -- \
##     --mode=migrate --role=host --pid=201 --name=Host --class=0 --team=0 \
##     --ws=ws://127.0.0.1:8096/ws --seconds=24 --drop-at=8 --out=...
##
## Reports: NET_COIN_JSON_BEGIN/END, NET_COIN_RESULT and (for migration
## modes) COIN_MIGRATE_RESULT. See tools/run_coin_repl.ps1.

const MAIN_SCENE := "res://scenes/Main.tscn"
const SAMPLE_INTERVAL := 0.25
const ORBIT_INTERVAL := 0.5
const ORBIT_RADIUS := 5.6
const DRAIN_MSEC := 1200
# Migration modes stop motion, freeze the authority and compare the lists at a
# fixed moment before the end. The host then outlives the guests, so a host
# change caused by a guest quitting can never spoof the comparison.
const MIGRATION_MOVE_STOP_SEC := 2.0
const MIGRATION_FREEZE_SEC := 1.5
const MIGRATION_COMPARE_SEC := 1.0
const HOST_EXIT_GRACE_SEC := 1.5

var mode := "replicate"
var role := "guest"
var ws_url := "ws://127.0.0.1:8096/ws"
var player_name := "CoinProbe"
var player_id := 201
var hero_class := 0
var team := 0
var run_seconds := 18.0
var move_at_seconds := 3.0
var guest_collect_at := 0.0
var drop_at_seconds := 8.0
var out_path := ""
var tag := "run"
var target_size := Vector2i(800, 450)

var game: Node = null
var live_usec := 0
var match_started_usec := 0
var live_peer_id := 0
var sample_timer := 0.0
var orbit_timer := 0.0
var orbit_angle := 0.0
var orbit_active := false
var orbit_finished := false
var samples: Array[Dictionary] = []
var last_count := -1
var count_drops := 0
var count_rises := 0
var max_count := 0
var checksum_start := 0.0
var checksum_end := 0.0
var fail_reasons: Array[String] = []

# --- Host migration / reconnect state --------------------------------------
var drop_done := false
var drop_msec := -1
var ids_at_drop: Array[int] = []
var max_id_before_drop := 0
var gold_at_drop := 0
var became_host := false
var host_changed_msec := -1
var migrated_new_host_id := 0
var adopted_ids: Array[int] = []
var adopted_n := 0
var adopted_cs := 0.0
var next_id_at_adoption := 0
var picks_at_migration := 0
var ids_at_migration: Array[int] = []
var resumed_msec := -1
var resumed_ok := false
var resumed_peer_id := 0
var resumed_host_id := 0
var picks_at_resume := 0
var gold_at_resume := 0
var resumed_network_host := false
var resumed_view_count := 0
var resumed_remote_nodes := 0
var credit_after_resume_count := 0
var credit_after_resume_value := 0

# --- Network snapshot audit (independent of the game's display) ------------
var net_snapshot_count := 0
var net_dup_snapshots := 0
var net_sources: Dictionary = {}
var net_sources_after_migration: Dictionary = {}
var net_last: Dictionary = {}
var net_pick_count := 0
var net_credit_count := 0
var net_credit_value := 0
var net_pick_keys: Dictionary = {}
var net_after_migration_count := 0

# --- Fixed comparison moment ------------------------------------------------
var compare_done := false
var compare_msec := -1
var compare_n := 0
var compare_ids: Array[int] = []
var compare_cs := 0.0
var compare_dup := 0
var compare_dup_pos := 0
var compare_view_count := 0
var compare_remote_nodes := 0
var compare_network_host := false
var compare_became_host := false
var compare_gold := 0
var compare_picks_after := 0
var compare_host_pickups := 0
var compare_picks_rx := 0
var compare_credit_after_resume_value := 0

var freeze_done := false
var parked_done := false
var dup_sample_count := 0
var dup_total := 0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--mode="):
			mode = arg.trim_prefix("--mode=").to_lower()
		elif arg == "--migrate":
			mode = "migrate"
		elif arg == "--reconnect":
			mode = "reconnect"
		elif arg.begins_with("--role="):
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
		elif arg.begins_with("--move-at="):
			move_at_seconds = maxf(0.0, float(arg.trim_prefix("--move-at=")))
		elif arg.begins_with("--guest-collect-at="):
			guest_collect_at = maxf(0.0, float(arg.trim_prefix("--guest-collect-at=")))
		elif arg.begins_with("--drop-at="):
			drop_at_seconds = maxf(2.0, float(arg.trim_prefix("--drop-at=")))
		elif arg.begins_with("--out="):
			out_path = arg.trim_prefix("--out=")
		elif arg == "--dry":
			print("COIN_REPL_DRY_OK mode=%s role=%s class=%d" % [mode, role, hero_class])
			get_tree().quit()
			return
	if mode not in ["replicate", "migrate", "reconnect"]:
		mode = "replicate"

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
	if not NetworkManager.host_changed.is_connected(_on_host_changed):
		NetworkManager.host_changed.connect(_on_host_changed)
	if not NetworkManager.match_resumed.is_connected(_on_match_resumed):
		NetworkManager.match_resumed.connect(_on_match_resumed)
	if not NetworkManager.coin_state_received.is_connected(_on_coin_state_received):
		NetworkManager.coin_state_received.connect(_on_coin_state_received)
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
	# so without client_ready the server times the loading phase out and leaves
	# room.hostID at 0 (no coin authority at all).
	NetworkManager.send_client_ready()
	var live_deadline := Time.get_ticks_usec() + 45_000_000
	while String(game.get("state")) != "live" and Time.get_ticks_usec() < live_deadline:
		await get_tree().process_frame
	if String(game.get("state")) != "live":
		printerr("COIN_REPL never reached live state=%s" % String(game.get("state")))
		get_tree().quit(5)
		return
	live_usec = Time.get_ticks_usec()
	live_peer_id = NetworkManager.local_peer_id
	var coins: Array = game.get("gold_coins")
	max_count = maxi(max_count, coins.size())
	checksum_start = _checksum(coins)
	print("COIN_REPL live mode=%s role=%s peer=%d host=%s coin_sync=%s players=%d" % [
		mode, role, live_peer_id, str(NetworkManager.is_host),
		str((NetworkManager.get("coin_sync") == true)), NetworkManager.match_players.size(),
	])
	if role == "host" and move_at_seconds > 0.0:
		orbit_active = true
	await _loop()
	_report()
	NetworkManager.net_profile = false
	await RenderingServer.frame_post_draw
	get_tree().quit(0)


func _loop() -> void:
	var end_usec := live_usec + int(run_seconds * 1_000_000.0)
	var drop_usec := live_usec + int(drop_at_seconds * 1_000_000.0)
	var collect_at_usec := live_usec + int(guest_collect_at * 1_000_000.0)
	var migration := mode != "replicate"
	var active_end_usec := end_usec - (
		int(MIGRATION_MOVE_STOP_SEC * 1_000_000.0) if migration else DRAIN_MSEC * 1000
	)
	var freeze_at_usec := end_usec - int(MIGRATION_FREEZE_SEC * 1_000_000.0)
	var compare_at_usec := end_usec - int(MIGRATION_COMPARE_SEC * 1_000_000.0)
	while true:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		var guest_extended := false
		if migration:
			# Only the client that became host before the fixed comparison
			# outlives the others. The old host is a guest now and must exit
			# before the new host, or its shutdown would move the host role
			# back to the old host and spoof the final report.
			guest_extended = became_host and host_changed_msec >= 0 and host_changed_msec < (run_seconds - 1.0) * 1000.0
		else:
			guest_extended = role == "host"
		if now >= end_usec + (int(HOST_EXIT_GRACE_SEC * 1_000_000.0) if guest_extended else 0):
			break
		if migration and role == "host" and not drop_done:
			if now >= drop_usec - 1_000_000:
				_park_player()
				orbit_active = false
			if now >= drop_usec:
				_do_drop()
				if mode == "migrate":
					# Let the close frame leave before the process exits.
					await get_tree().create_timer(0.25).timeout
					return
		if now >= active_end_usec:
			if not parked_done:
				parked_done = true
				orbit_active = false
				orbit_finished = true
				if migration:
					_park_player()
		else:
			if role.begins_with("guest") and guest_collect_at > 0.0 and not orbit_finished and not orbit_active and now >= collect_at_usec:
				orbit_active = true
			if orbit_active:
				orbit_timer -= get_process_delta_time()
				if orbit_timer <= 0.0:
					orbit_timer = ORBIT_INTERVAL
					_orbit_player()
		if migration and not freeze_done and now >= freeze_at_usec:
			freeze_done = true
			if bool(game.get("network_host")):
				# Send one last snapshot of the exact list, then freeze the
				# authority. The guests compare against this list after it has
				# arrived; no pickup can happen between the send and the freeze.
				if game.has_method("_send_coin_state"):
					game.call("_send_coin_state")
				game.process_mode = Node.PROCESS_MODE_DISABLED
				print("[COIN-MIGRATE] authority frozen at t=%dms" % _msec())
		if migration and not compare_done and now >= compare_at_usec:
			_capture_compare()


func _msec() -> int:
	return int(float(Time.get_ticks_usec() - live_usec) / 1000.0)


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


func _park_player() -> void:
	if game == null or not is_instance_valid(game):
		return
	var player = game.get("player")
	if player == null or not is_instance_valid(player):
		return
	var base_z := 28.0 if team == 0 else -28.0
	(player as Node3D).global_position = Vector3(0.0, 0.76, base_z)


func _do_drop() -> void:
	if drop_done:
		return
	drop_done = true
	drop_msec = _msec()
	orbit_active = false
	_park_player()
	var coins: Array = game.get("gold_coins")
	ids_at_drop = _sorted_ids(coins)
	max_id_before_drop = _max_id(coins)
	gold_at_drop = int(game.get("gold"))
	print("[COIN-MIGRATE] drop mode=%s role=%s t=%dms peer=%d n=%d cs=%.2f ids=%s gold=%d" % [
		mode, role, drop_msec, int(NetworkManager.local_peer_id), ids_at_drop.size(),
		_checksum(coins), _ids_text(ids_at_drop), gold_at_drop,
	])
	var ws: Variant = NetworkManager.get("socket")
	if ws != null:
		ws.close()


func _process(delta: float) -> void:
	if live_usec == 0 or game == null or not is_instance_valid(game):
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
	var ids := _sorted_ids(coins)
	var dup := count - _unique_count(ids)
	var dup_pos := _duplicate_positions(coins)
	var cs := _checksum(coins)
	if last_count < 0:
		checksum_start = cs
	checksum_end = cs
	if dup > 0:
		dup_sample_count += 1
		dup_total += dup
	var player = game.get("player")
	var local_picked := 0
	if player != null and is_instance_valid(player):
		local_picked = int(player.get("match_coins_collected"))
	var picks_rx := int(game.get("coin_picks_received")) if game.get("coin_picks_received") != null else 0
	var host_picks := int(game.get("coin_pickup_total")) if game.get("coin_pickup_total") != null else 0
	samples.append({
		"t": _msec(),
		"n": count,
		"cs": cs,
		"ids": ids,
		"dup": dup,
		"dup_pos": dup_pos,
		"picked": local_picked,
		"picks_rx": picks_rx,
		"host_picks": host_picks,
		"gold": int(game.get("gold")),
		"host_now": bool(game.get("network_host")),
		"net_src": int(net_last.get("src", 0)),
		"net_n": int(net_last.get("n", 0)),
		"net_cs": float(net_last.get("cs", 0.0)),
	})
	last_count = count


func _capture_compare() -> void:
	compare_done = true
	compare_msec = _msec()
	var coins: Array = game.get("gold_coins")
	compare_ids = _sorted_ids(coins)
	compare_n = compare_ids.size()
	compare_cs = _checksum(coins)
	compare_dup = compare_n - _unique_count(compare_ids)
	compare_dup_pos = _duplicate_positions(coins)
	compare_view_count = coins.size()
	var remote_nodes: Variant = game.get("remote_coin_nodes")
	compare_remote_nodes = (remote_nodes as Dictionary).size() if remote_nodes is Dictionary else 0
	compare_network_host = bool(game.get("network_host"))
	compare_became_host = became_host
	compare_gold = int(game.get("gold"))
	compare_picks_after = _picks_after_migration()
	compare_host_pickups = int(game.get("coin_pickup_total")) if game.get("coin_pickup_total") != null else 0
	compare_picks_rx = int(game.get("coin_picks_received")) if game.get("coin_picks_received") != null else 0
	compare_credit_after_resume_value = credit_after_resume_value
	print("[COIN-MIGRATE] compare t=%dms role=%s n=%d cs=%.2f ids=%s dup=%d picks_after=%d gold=%d host_now=%s remote_nodes=%d" % [
		compare_msec, role, compare_n, compare_cs, _ids_text(compare_ids), compare_dup,
		compare_picks_after, compare_gold, str(compare_network_host), compare_remote_nodes,
	])


func _picks_after_migration() -> int:
	if game == null or not is_instance_valid(game):
		return 0
	if became_host:
		var total: Variant = game.get("coin_pickup_total")
		return (int(total) if total != null else 0) - picks_at_migration
	var received: Variant = game.get("coin_picks_received")
	var current := int(received) if received != null else 0
	if resumed_ok:
		return current - picks_at_resume
	return current - picks_at_migration


func _checksum(coins: Array) -> float:
	var value := 0.0
	for coin in coins:
		if coin == null or not is_instance_valid(coin):
			continue
		var p: Vector3 = (coin as Node3D).global_position
		value += snappedf(p.x, 0.01) * 13.37 + snappedf(p.z, 0.01) * 7.77
	return snappedf(value, 0.01)


func _checksum_entries(entries: Array) -> float:
	var value := 0.0
	for entry in entries:
		if not entry is Dictionary:
			continue
		value += snappedf(float(entry.get("x", 0.0)), 0.01) * 13.37
		value += snappedf(float(entry.get("z", 0.0)), 0.01) * 7.77
	return snappedf(value, 0.01)


func _sorted_ids(coins: Array) -> Array[int]:
	var ids: Array[int] = []
	for coin in coins:
		if coin == null or not is_instance_valid(coin):
			continue
		ids.append(int(coin.get_meta("coin_id", 0)))
	ids.sort()
	return ids


func _sorted_ids_entries(entries: Array) -> Array[int]:
	var ids: Array[int] = []
	for entry in entries:
		if entry is Dictionary:
			ids.append(int(entry.get("id", 0)))
	ids.sort()
	return ids


func _unique_count(ids: Array[int]) -> int:
	var seen: Dictionary = {}
	for id in ids:
		seen[id] = true
	return seen.size()


func _max_id(coins: Array) -> int:
	var value := 0
	for coin in coins:
		if coin != null and is_instance_valid(coin):
			value = maxi(value, int(coin.get_meta("coin_id", 0)))
	return value


func _max_id_from_values(ids: Array[int]) -> int:
	var value := 0
	for id in ids:
		value = maxi(value, int(id))
	return value


func _duplicate_positions(coins: Array) -> int:
	var seen: Dictionary = {}
	var duplicate := 0
	for coin in coins:
		if coin == null or not is_instance_valid(coin):
			continue
		var p: Vector3 = (coin as Node3D).global_position
		var key := "%d:%d" % [int(round(p.x * 100.0)), int(round(p.z * 100.0))]
		if seen.has(key):
			duplicate += 1
		else:
			seen[key] = true
	return duplicate


func _ids_text(ids: Array[int]) -> String:
	var parts: Array[String] = []
	for id in ids:
		parts.append(str(id))
	return ",".join(parts)


func _on_match_started(_room_id: int, _host_id: int, _players: Array) -> void:
	if match_started_usec == 0:
		match_started_usec = Time.get_ticks_usec()


func _on_host_changed(new_host_id: int) -> void:
	if live_usec == 0:
		return
	host_changed_msec = _msec()
	migrated_new_host_id = new_host_id
	picks_at_migration = int(game.get("coin_picks_received")) if game.get("coin_picks_received") != null else 0
	ids_at_migration = _sorted_ids(game.get("gold_coins"))
	if new_host_id == int(NetworkManager.local_peer_id):
		became_host = true
		call_deferred("_capture_adoption")
	print("[COIN-MIGRATE] host_changed t=%dms new=%d local=%d became_host=%s n=%d cs=%.2f" % [
		host_changed_msec, new_host_id, int(NetworkManager.local_peer_id), str(became_host),
		ids_at_migration.size(), _checksum(game.get("gold_coins")),
	])


func _capture_adoption() -> void:
	if game == null or not is_instance_valid(game):
		return
	var coins: Array = game.get("gold_coins")
	adopted_ids = _sorted_ids(coins)
	adopted_n = adopted_ids.size()
	adopted_cs = _checksum(coins)
	next_id_at_adoption = int(game.get("next_coin_id"))
	picks_at_migration = int(game.get("coin_pickup_total")) if game.get("coin_pickup_total") != null else 0
	print("[COIN-MIGRATE] adopted host t=%dms n=%d cs=%.2f ids=%s next_id=%d max_adopted=%d" % [
		_msec(), adopted_n, adopted_cs, _ids_text(adopted_ids), next_id_at_adoption,
		_max_id_from_values(adopted_ids),
	])


func _on_match_resumed(payload: Dictionary) -> void:
	if live_usec == 0:
		return
	resumed_msec = _msec()
	resumed_ok = true
	resumed_peer_id = int(NetworkManager.local_peer_id)
	resumed_host_id = int(NetworkManager.host_id)
	picks_at_resume = int(game.get("coin_picks_received")) if game.get("coin_picks_received") != null else 0
	gold_at_resume = int(game.get("gold"))
	call_deferred("_capture_resumed")
	print("[COIN-MIGRATE] resumed t=%dms peer=%d host_id=%d room=%d n=%d cs=%.2f gold=%d" % [
		resumed_msec, resumed_peer_id, resumed_host_id, int(payload.get("room_id", 0)),
		_sorted_ids(game.get("gold_coins")).size(), _checksum(game.get("gold_coins")), gold_at_resume,
	])


func _capture_resumed() -> void:
	if game == null or not is_instance_valid(game):
		return
	resumed_network_host = bool(game.get("network_host"))
	resumed_view_count = (game.get("gold_coins") as Array).size()
	var remote_nodes: Variant = game.get("remote_coin_nodes")
	resumed_remote_nodes = (remote_nodes as Dictionary).size() if remote_nodes is Dictionary else 0
	print("[COIN-MIGRATE] resumed state t=%dms host_now=%s view=%d remote_nodes=%d" % [
		_msec(), str(resumed_network_host), resumed_view_count, resumed_remote_nodes,
	])


func _on_coin_state_received(coins: Array, picks: Array, source_id: int) -> void:
	if live_usec == 0:
		return
	net_snapshot_count += 1
	net_sources[source_id] = int(net_sources.get(source_id, 0)) + 1
	var ids := _sorted_ids_entries(coins)
	var dup := ids.size() - _unique_count(ids)
	if dup > 0:
		net_dup_snapshots += 1
	var t := _msec()
	if (host_changed_msec >= 0 and t >= host_changed_msec) or (resumed_msec >= 0 and t >= resumed_msec):
		net_after_migration_count += 1
		net_sources_after_migration[source_id] = int(net_sources_after_migration.get(source_id, 0)) + 1
	net_last = {
		"t": t,
		"src": source_id,
		"n": ids.size(),
		"cs": _checksum_entries(coins),
		"dup": dup,
		"id_max": _max_id_from_values(ids),
	}
	for entry in picks:
		if not entry is Dictionary:
			continue
		var pick_id := int(entry.get("id", 0))
		var by_id := int(entry.get("by", 0))
		var value := clampi(int(entry.get("value", 1)), 1, 5)
		if pick_id <= 0 or by_id == 0:
			continue
		var key := "%d:%d:%d" % [source_id, by_id, pick_id]
		if net_pick_keys.has(key):
			continue
		net_pick_keys[key] = true
		net_pick_count += 1
		if by_id == int(NetworkManager.local_peer_id):
			net_credit_count += 1
			net_credit_value += value
			if resumed_msec >= 0:
				credit_after_resume_count += 1
				credit_after_resume_value += value


func _report() -> void:
	var local_picked := 0
	var player = game.get("player") if game != null and is_instance_valid(game) else null
	if player != null and is_instance_valid(player):
		local_picked = int(player.get("match_coins_collected"))
	var pickup_total: Variant = game.get("coin_pickup_total") if game != null and is_instance_valid(game) else null
	var picks_received: Variant = game.get("coin_picks_received") if game != null and is_instance_valid(game) else null
	var host_pickups := int(pickup_total) if pickup_total != null else -1
	var guest_picks := int(picks_received) if picks_received != null else -1
	var end_ids: Array[int] = []
	var end_n := 0
	var end_cs := 0.0
	var end_dup := 0
	var end_dup_pos := 0
	var end_view_count := 0
	var end_remote_nodes := 0
	var network_host_end := false
	var gold_end := 0
	if game != null and is_instance_valid(game):
		var coins: Array = game.get("gold_coins")
		end_ids = _sorted_ids(coins)
		end_n = end_ids.size()
		end_cs = _checksum(coins)
		end_dup = end_n - _unique_count(end_ids)
		end_dup_pos = _duplicate_positions(coins)
		end_view_count = coins.size()
		var remote_nodes: Variant = game.get("remote_coin_nodes")
		end_remote_nodes = (remote_nodes as Dictionary).size() if remote_nodes is Dictionary else 0
		network_host_end = bool(game.get("network_host"))
		gold_end = int(game.get("gold"))

	if mode == "replicate" and role == "host" and local_picked <= 0 and host_pickups <= 0:
		fail_reasons.append("host collected no coins: harness sanity failed")
	if mode == "replicate" and role.begins_with("guest") and guest_collect_at > 0.0 and local_picked <= 0:
		fail_reasons.append("guest local player collected no coins after moving to the ring")
	if mode != "replicate" and role == "host" and not drop_done:
		fail_reasons.append("host never dropped its socket")
	if mode == "reconnect" and role == "host" and not resumed_ok:
		fail_reasons.append("old host did not resume")
	if became_host:
		if next_id_at_adoption <= _max_id_from_values(adopted_ids):
			fail_reasons.append("new host did not continue coin ids (next=%d max=%d)" % [
				next_id_at_adoption, _max_id_from_values(adopted_ids),
			])
	if dup_sample_count > 0:
		fail_reasons.append("duplicate coin ids in %d samples (%d total)" % [dup_sample_count, dup_total])
	if net_dup_snapshots > 0:
		fail_reasons.append("duplicate coin ids in %d snapshots" % net_dup_snapshots)
	if mode == "reconnect" and role == "host" and resumed_ok and compare_network_host:
		fail_reasons.append("old host resumed but still thinks it is the host")

	var passed := fail_reasons.is_empty()
	var report := {
		"mode": mode,
		"role": role,
		"tag": tag,
		"ws_url": ws_url,
		"run_seconds": run_seconds,
		"move_at_seconds": move_at_seconds,
		"guest_collect_at": guest_collect_at,
		"drop_at_seconds": drop_at_seconds,
		"live_peer_id": live_peer_id,
		"local_peer_id": NetworkManager.local_peer_id,
		"coin_sync": (NetworkManager.get("coin_sync") == true),
		"is_host_end": NetworkManager.is_host,
		"network_host_end": network_host_end,
		"drop_done": drop_done,
		"drop_msec": drop_msec,
		"left_at_drop": mode == "migrate" and role == "host" and drop_done,
		"ids_at_drop": ids_at_drop,
		"max_id_before_drop": max_id_before_drop,
		"gold_at_drop": gold_at_drop,
		"became_host": became_host,
		"host_changed_msec": host_changed_msec,
		"migrated_new_host_id": migrated_new_host_id,
		"adopted_ids": adopted_ids,
		"adopted_n": adopted_n,
		"adopted_cs": adopted_cs,
		"next_id_at_adoption": next_id_at_adoption,
		"ids_at_migration": ids_at_migration,
		"picks_at_migration": picks_at_migration,
		"resumed_ok": resumed_ok,
		"resumed_msec": resumed_msec,
		"resumed_peer_id": resumed_peer_id,
		"resumed_host_id": resumed_host_id,
		"picks_at_resume": picks_at_resume,
		"gold_at_resume": gold_at_resume,
		"resumed_network_host": resumed_network_host,
		"resumed_view_count": resumed_view_count,
		"resumed_remote_nodes": resumed_remote_nodes,
		"credit_after_resume_count": credit_after_resume_count,
		"credit_after_resume_value": credit_after_resume_value,
		"net_snapshot_count": net_snapshot_count,
		"net_dup_snapshots": net_dup_snapshots,
		"net_sources": net_sources.duplicate(),
		"net_sources_after_migration": net_sources_after_migration.duplicate(),
		"net_last": net_last.duplicate(),
		"net_pick_count": net_pick_count,
		"net_credit_count": net_credit_count,
		"net_credit_value": net_credit_value,
		"net_after_migration_count": net_after_migration_count,
		"compare_done": compare_done,
		"compare_msec": compare_msec,
		"compare_n": compare_n,
		"compare_ids": compare_ids,
		"compare_cs": compare_cs,
		"compare_dup": compare_dup,
		"compare_dup_pos": compare_dup_pos,
		"compare_view_count": compare_view_count,
		"compare_remote_nodes": compare_remote_nodes,
		"compare_network_host": compare_network_host,
		"compare_became_host": compare_became_host,
		"compare_gold": compare_gold,
		"compare_picks_after": compare_picks_after,
		"compare_host_pickups": compare_host_pickups,
		"compare_picks_rx": compare_picks_rx,
		"compare_credit_after_resume_value": compare_credit_after_resume_value,
		"end_ids": end_ids,
		"end_n": end_n,
		"end_cs": end_cs,
		"end_dup": end_dup,
		"end_dup_pos": end_dup_pos,
		"end_view_count": end_view_count,
		"end_remote_nodes": end_remote_nodes,
		"gold_end": gold_end,
		"local_picked": local_picked,
		"host_pickup_total": host_pickups,
		"guest_picks_received": guest_picks,
		"dup_sample_count": dup_sample_count,
		"dup_total": dup_total,
		"count_drops": count_drops,
		"count_rises": count_rises,
		"max_count": max_count,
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
	if mode != "replicate":
		print("COIN_MIGRATE_RESULT role=%s mode=%s result=%s n=%d cs=%.2f ids=%s dup=%d picks_after=%d gold=%d host_now=%s resumed=%s left=%s" % [
			role, mode, "PASS" if passed else "FAIL", compare_n, compare_cs,
			_ids_text(compare_ids), compare_dup, compare_picks_after, compare_gold,
			str(compare_network_host), str(resumed_ok), str(mode == "migrate" and role == "host" and drop_done),
		])
	print("NET_COIN_RESULT=%s role=%s host=%s sync=%s end_count=%d drops=%d picked=%d pick_total=%d picks_rx=%d checksum=%.2f" % [
		"PASS" if passed else "FAIL", role, str(NetworkManager.is_host),
		str((NetworkManager.get("coin_sync") == true)), end_n, count_drops, local_picked,
		host_pickups, guest_picks, end_cs,
	])
	if not out_path.is_empty():
		DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
		var file := FileAccess.open(out_path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(report, "  "))
			file.close()
			print("NET_COIN_SAVED ", out_path)
