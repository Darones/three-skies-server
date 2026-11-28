extends Node3D

## Network spawn probe (client side).
##
## The server sends a unique slot 0..5 per match_start entry (server/ws.go):
## slots 0..2 are the light team, 3..5 the dark team. Checks that
##   * game.network_spot_for() maps slots 0..5 to six unique points on the
##     correct side, at least 2 m apart;
##   * a 1v1 (humans 0,3; bots 1,2,4,5) and a 2v2 roster (humans 0,1,3,4;
##     bots 2,5) leave no bot within 1.5 m of a human or another bot, on the
##     host spawn path and on the guest path (RemotePlayer slot spawn);
##   * host and guest compute identical coordinates for the same roster;
##   * an old server without slots still spawns (id fallback), without a crash.
##
## Prints NETWORK_SPAWN checks pass=N fail=M and NETWORK_SPAWN_RESULT=PASS|FAIL,
## exits non-zero when anything diverges.

const GAME := preload("res://scripts/game.gd")
const REMOTE_PLAYER := preload("res://scripts/remote_player.gd")
const MIN_SPOT_DISTANCE := 2.0
const MIN_BOT_DISTANCE := 1.5

var checks := 0
var failures := 0
var nm: Node = NetworkManager
var game_node: Node3D = null
var remote_serial := 0


func _ready() -> void:
	# The pure spawn helpers only; the match scene itself is never built.
	game_node = GAME.new()
	game_node.name = "ProbeGame"

	_case_spot_table()
	_case_roster("1v1", _roster_1v1(), 100, 0, 103)
	_case_roster("2v2", _roster_2v2(), 100, 0, 103)
	_case_legacy_fallback()

	var passed := checks - failures
	print("NETWORK_SPAWN checks pass=%d fail=%d" % [passed, failures])
	print("NETWORK_SPAWN_RESULT=%s" % ("PASS" if failures == 0 else "FAIL"))
	game_node.free()
	get_tree().quit(1 if failures > 0 else 0)


func _human(player_id: int, team: int, cls: int, slot: int) -> Dictionary:
	return {
		"id": player_id, "bot": false, "name": "H%d" % player_id,
		"class": cls, "team": team, "slot": slot,
		"hp": 1000.0, "max_hp": 1000.0, "attack_damage": 40.0, "alive": true,
	}


func _bot(slot: int, team: int, cls: int) -> Dictionary:
	return {
		"id": -slot - 1, "bot": true, "name": "БОТ %04d" % (1000 + slot),
		"class": cls, "team": team, "slot": slot,
		"hp": 900.0, "max_hp": 900.0, "attack_damage": 30.0, "alive": true,
	}


func _roster_1v1() -> Array:
	return [
		_human(100, 0, 0, 0), _bot(1, 0, 1), _bot(2, 0, 2),
		_human(103, 1, 0, 3), _bot(4, 1, 1), _bot(5, 1, 2),
	]


func _roster_2v2() -> Array:
	return [
		_human(100, 0, 0, 0), _human(101, 0, 1, 1), _bot(2, 0, 2),
		_human(103, 1, 0, 3), _human(104, 1, 1, 4), _bot(5, 1, 2),
	]


func _case_spot_table() -> void:
	print("--- network_spot_for slots 0..5 ---")
	var expected := [
		Vector3(-2.0, 0.76, 26.5),
		Vector3(0.0, 0.76, 27.0),
		Vector3(2.0, 0.76, 26.5),
		Vector3(-2.0, 0.76, -26.5),
		Vector3(0.0, 0.76, -27.0),
		Vector3(2.0, 0.76, -26.5),
	]
	var points: Array[Vector3] = []
	var unique := {}
	var team_ok := true
	for slot in 6:
		var team := int(slot / 3.0)
		var point: Vector3 = game_node.network_spot_for(team, slot)
		points.append(point)
		unique[point] = true
		_check(point.is_equal_approx(expected[slot]), "slot %d -> %s" % [slot, str(point)])
		if (point.z > 0.0) != (team == 0):
			team_ok = false
	_check(team_ok, "slots 0..2 spawn on the light side, 3..5 on the dark side")
	_check(unique.size() == 6, "six slots give six unique points (got %d)" % unique.size())

	var min_distance := INF
	for i in points.size():
		for j in range(i + 1, points.size()):
			min_distance = minf(min_distance, points[i].distance_to(points[j]))
	_check(min_distance >= MIN_SPOT_DISTANCE, "closest two slots are %.2f m apart (>= %.1f m)" % [min_distance, MIN_SPOT_DISTANCE])

	var mirror_ok := true
	for slot in range(3, 6):
		var light: Vector3 = points[slot - 3]
		# Dark slots sit on the same x as their light slot and on the mirrored
		# z side; the dark spot array itself is ordered the other way round.
		if not is_equal_approx(points[slot].x, light.x) or not is_equal_approx(points[slot].z, -light.z):
			mirror_ok = false
	_check(mirror_ok, "dark slots 3..5 mirror light slots 0..2 in z")


func _case_roster(label: String, roster: Array, host_id: int, host_slot: int, guest_id: int) -> void:
	print("--- %s roster ---" % label)
	var host := _host_spawn_map(roster, host_id, host_slot)
	_check(host.size() == roster.size(), "%s host spawns %d of %d entries" % [label, host.size(), roster.size()])
	_validate_roster("%s host" % label, roster, host)

	var guest := _guest_spawn_map(roster, host_id, guest_id)
	_check(guest.size() == roster.size(), "%s guest spawns %d of %d entries" % [label, guest.size(), roster.size()])
	_validate_roster("%s guest" % label, roster, guest)

	var parity_ok := true
	var worst := 0.0
	for slot in host.keys():
		if not guest.has(slot):
			parity_ok = false
			continue
		var host_point: Vector3 = host[slot]
		var guest_point: Vector3 = guest[slot]
		worst = maxf(worst, host_point.distance_to(guest_point))
		if not host_point.is_equal_approx(guest_point):
			parity_ok = false
	_check(parity_ok, "%s host and guest coordinates match (worst %.3f m)" % [label, worst])


## Host path: local hero by slot + RemotePlayer teammates by slot + bots by slot.
func _host_spawn_map(roster: Array, host_id: int, host_slot: int) -> Dictionary:
	_feed_welcome(host_id)
	_feed_match_start(host_id, roster)
	game_node.network_match_players = roster
	var positions := {}
	var team := int(host_slot / 3.0)
	var fallback: Vector3 = game_node.network_spot_for(team, 0 if team == 0 else 5)
	positions[host_slot] = game_node._network_local_spawn_spot(team, fallback)
	for spawn in _remote_spawns():
		positions[int(spawn["slot"])] = spawn["pos"]
	var next_index := [0, 0]
	var used_slots: Dictionary = game_node._network_occupied_slots()
	for entry in roster:
		if bool(entry.get("bot", false)):
			positions[int(entry.get("slot", -1))] = game_node._network_bot_spot(entry, next_index, used_slots)
	return positions


## Guest path: local hero by slot + every other roster entry as a RemotePlayer
## built by NetworkManager's match_start info (slot spawn, no forced position).
func _guest_spawn_map(roster: Array, host_id: int, guest_id: int) -> Dictionary:
	_feed_welcome(guest_id)
	_feed_match_start(host_id, roster)
	game_node.network_match_players = roster
	var positions := {}
	var local_slot: int = game_node._network_local_slot()
	if local_slot >= 0:
		var team := int(local_slot / 3.0)
		var fallback: Vector3 = game_node.network_spot_for(team, 0 if team == 0 else 5)
		positions[local_slot] = game_node._network_local_spawn_spot(team, fallback)
	for spawn in _remote_spawns():
		positions[int(spawn["slot"])] = spawn["pos"]
	return positions


func _feed_welcome(local_id: int) -> void:
	nm._handle_message(JSON.stringify({"type": "welcome", "id": local_id, "protocol": 4}))


func _feed_match_start(host_id: int, roster: Array) -> void:
	nm._handle_message(JSON.stringify({
		"type": "match_start",
		"room_id": 1,
		"host_id": host_id,
		"bot_difficulty": "normal",
		"match_players": roster,
	}))


## Instantiates a RemotePlayer for every current NetworkManager remote entry and
## reads its spawn position, exactly like game._setup_network_play() does.
func _remote_spawns() -> Array:
	var spawns := []
	var infos: Dictionary = nm.remote_players.duplicate()
	for player_id in infos.keys():
		var info: Dictionary = infos[player_id]
		remote_serial += 1
		var remote := REMOTE_PLAYER.new()
		remote.name = "ProbeRemote_%d_%d" % [int(player_id), remote_serial]
		add_child(remote)
		remote.set_process(false)
		remote.game = game_node
		remote.setup(int(player_id), info)
		spawns.append({"slot": int(info.get("slot", -1)), "pos": remote.global_position})
		remote.queue_free()
	return spawns


func _validate_roster(label: String, roster: Array, positions: Dictionary) -> void:
	var human_slots: Array[int] = []
	var bot_slots: Array[int] = []
	for entry in roster:
		var slot := int(entry.get("slot", -1))
		if bool(entry.get("bot", false)):
			bot_slots.append(slot)
		else:
			human_slots.append(slot)
	var side_ok := true
	for slot in positions.keys():
		var team := int(int(slot) / 3.0)
		var point: Vector3 = positions[slot]
		if (point.z > 0.0) != (team == 0):
			side_ok = false
	_check(side_ok, "%s: every spawn is on its own team's side" % label)

	var nearest := INF
	for bot_slot in bot_slots:
		var bot_point: Vector3 = positions[bot_slot]
		for human_slot in human_slots:
			nearest = minf(nearest, bot_point.distance_to(positions[human_slot]))
		for other_bot in bot_slots:
			if other_bot == bot_slot:
				continue
			nearest = minf(nearest, bot_point.distance_to(positions[other_bot]))
	_check(nearest >= MIN_BOT_DISTANCE, "%s: closest bot stands %.2f m from a human/bot (>= %.1f m)" % [label, nearest, MIN_BOT_DISTANCE])


func _case_legacy_fallback() -> void:
	print("--- legacy server (no slot) ---")
	var roster := []
	for entry in _roster_1v1():
		var copy: Dictionary = entry.duplicate(true)
		copy.erase("slot")
		roster.append(copy)

	_feed_welcome(100)
	_feed_match_start(100, roster)
	game_node.network_match_players = roster
	_check(game_node._network_local_slot() == -1, "legacy roster has no local slot")

	var fallback: Vector3 = game_node.network_spot_for(0, 0)
	var local_spot: Vector3 = game_node._network_local_spawn_spot(0, fallback)
	_check(local_spot.is_equal_approx(fallback), "legacy local spawn falls back to own_spots[0]")

	var next_index := [0, 0]
	var used_slots: Dictionary = game_node._network_occupied_slots()
	var bot_positions: Array[Vector3] = []
	for entry in roster:
		if bool(entry.get("bot", false)):
			bot_positions.append(game_node._network_bot_spot(entry, next_index, used_slots))
	var bot_finite := not bot_positions.is_empty()
	for point in bot_positions:
		bot_finite = bot_finite and point.is_finite()
	_check(bot_positions.size() == 4 and bot_finite, "legacy bots spawn from ids (4 finite spots)")

	var odd_entry := {"id": 0, "bot": true, "team": 0, "class": 0}
	var odd_spot: Vector3 = game_node._network_bot_spot(odd_entry, next_index, used_slots)
	_check(odd_spot.is_finite(), "unknown legacy bot id uses the old round-robin order")

	# Same roster seen by a guest: every other entry becomes a RemotePlayer
	# with slot -1, which keeps the old (0, +-28) fallback.
	_feed_welcome(103)
	_feed_match_start(100, roster)
	var spawns := _remote_spawns()
	var all_finite := spawns.size() == 5
	for spawn in spawns:
		all_finite = all_finite and (spawn["pos"] as Vector3).is_finite()
	_check(all_finite, "legacy guest spawns its 5 remotes without a slot")
	_check(not spawns.is_empty() and int(spawns[0]["slot"]) == -1, "legacy guest info carries slot -1")


func _check(condition: bool, label: String) -> void:
	checks += 1
	if condition:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)
