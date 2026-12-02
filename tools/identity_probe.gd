extends Node3D

## Identity probe (client side, three simulated clients in one process).
##
## Feeds each client the packets the real server sends (tools/fixtures/
## identity_probe.json was captured from server/ws.go with three sockets:
## host=warrior, guest1=mage, guest2=fairy) through NetworkManager and the real
## game.gd spawn handler, then checks that every client shows every human with
## the right peer_id, nickname, class and model.
##
## Extra orderings that used to lose identity:
##  * state before match_start (the roster arrives second);
##  * stats before state/match_start (stats carries class:0 and no name);
##  * a roster entry without an id (an old/broken server, must never become
##    RemotePlayer_0 "Игрок 0").
##
## Prints IDENTITY_PROBE pass=N fail=M and exits non-zero on a failure.

const NM_SCRIPT := preload("res://scripts/network_manager.gd")
const GAME := preload("res://scripts/game.gd")
const REMOTE_PLAYER := preload("res://scripts/remote_player.gd")
const FIXTURE_PATH := "res://tools/fixtures/identity_probe.json"
const CLASS_DIRS := ["warrior", "mage", "fairy"]

var checks := 0
var failures := 0
var roster: Array = []
var local_ids: Dictionary = {}


func _ready() -> void:
	var fixture: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE_PATH))
	if not fixture is Dictionary or fixture.is_empty():
		_fail("fixture %s missing or unreadable" % FIXTURE_PATH)
		_finish()
		return
	roster = _roster_from_fixture(fixture)
	if roster.is_empty():
		_fail("fixture has no match_start roster")
		_finish()
		return
	# Client name key -> its own peer id: the roster entry carrying that name.
	for client_name in fixture.keys():
		for entry in roster:
			if entry is Dictionary and String(entry.get("name", "")) == String(client_name):
				local_ids[String(client_name)] = int(entry.get("id", 0))

	print("--- real server capture, one simulated client per player ---")
	for client_name in fixture.keys():
		_real_client(String(client_name), fixture[client_name])

	print("--- adverse orderings ---")
	_state_before_roster("state-first")
	_stats_before_roster("stats-first")
	_player_joined_upgrade()
	_class_arrives_late()
	_roster_entry_without_id()
	_finish()


func _roster_from_fixture(fixture: Dictionary) -> Array:
	for client_name in fixture.keys():
		for message in fixture[client_name]:
			if String(message.get("type", "")) == "match_start":
				var players: Variant = message.get("match_players", [])
				return players if players is Array else []
	return []


func _real_client(client_name: String, messages: Array) -> void:
	var local_id := int(local_ids.get(client_name, 0))
	if local_id <= 0:
		_fail("%s: no own id in the roster" % client_name)
		return
	var ctx := _make_client(local_id)
	var host_id := 0
	for message in messages:
		if String(message.get("type", "")) == "match_start":
			host_id = int(message.get("host_id", 0))
		ctx["nm"]._handle_message(JSON.stringify(message))
	# The host simulates the bots itself (local hero bodies); only guests get
	# RemotePlayer puppets for them.
	_check_client("%s" % client_name, ctx, roster, local_id != host_id)
	_teardown(ctx)


func _state_before_roster(label: String) -> void:
	var ctx := _make_client(7)
	var mage := _human(8, 1, "ГостьМаг", 1, 3)
	var host := _human(9, 0, "ХостВоин", 0, 0)
	var bots := [_bot(-2, 0, 2, 1)]
	var scenario_roster := [host, mage] + bots
	# A 12 Hz state packet is the first thing a peer ever sends; it carries the
	# class but never the nickname.
	ctx["nm"]._handle_message(_state_json(mage))
	ctx["nm"]._handle_message(_state_json(host))
	ctx["nm"]._handle_message(_match_start_json(scenario_roster))
	_check_client(label, ctx, scenario_roster)
	_teardown(ctx)


func _stats_before_roster(label: String) -> void:
	var ctx := _make_client(7)
	var mage := _human(8, 1, "ГостьМаг", 1, 3)
	var host := _human(9, 0, "ХостВоин", 0, 0)
	var scenario_roster := [host, mage, _bot(-2, 0, 2, 1)]
	# wsOutgoing always marshals "class":0 and "team":0 on relay packets, and a
	# stats packet has no name. Creating a body from it is how a mage used to
	# appear as a warrior.
	ctx["nm"]._handle_message(_stats_json(8))
	ctx["nm"]._handle_message(_state_json(mage))
	ctx["nm"]._handle_message(_match_start_json(scenario_roster))
	_check_client(label, ctx, scenario_roster)
	_teardown(ctx)


func _player_joined_upgrade() -> void:
	# A `player_joined` packet arrives after the body exists: the identity path is
	# the same as match_start, but it goes through _upsert_remote.
	var ctx := _make_client(7)
	var mage := _human(8, 1, "ГостьМаг", 1, 3)
	var host := _human(9, 0, "ХостВоин", 0, 0)
	var scenario_roster := [host, mage]
	ctx["nm"]._handle_message(_state_json(mage))
	ctx["nm"]._handle_message(JSON.stringify({
		"type": "player_joined", "id": 8, "name": "ГостьМаг", "class": 1,
		"team": 1, "slot": 3, "max_hp": 1000.0, "hp": 1000.0,
	}))
	ctx["nm"]._handle_message(_match_start_json(scenario_roster))
	_check_client("player_joined", ctx, scenario_roster)
	_teardown(ctx)


func _class_arrives_late() -> void:
	# Old/odd server: the first state packet has no class at all. The body must
	# be a neutral placeholder, never a warrior, and must switch to the mage model
	# as soon as the roster names the class.
	var ctx := _make_client(7)
	var mage := _human(8, 1, "ГостьМаг", 1, 3)
	var host := _human(9, 0, "ХостВоин", 0, 0)
	var scenario_roster := [host, mage]
	var classless_state := JSON.stringify({
		"type": "state", "id": 8, "team": 1, "x": 1.0, "y": 0.76, "z": 20.0,
		"rotation": 0.0, "hp": 1000.0, "max_hp": 1000.0, "alive": true, "tick": 1,
	})
	ctx["nm"]._handle_message(classless_state)
	var early: Variant = ctx["game"].get("remote_players").get(8)
	if early == null or not is_instance_valid(early):
		_fail("class-late: peer 8 body missing after a class-less state")
	else:
		_check(int(early.hero_class) == -1 and not bool(early.class_known),
			"class-late: class-less state shows an unknown class (not warrior)")
		_check(String(early.get("model_path")).is_empty(),
			"class-late: class-less state has no class model")
	ctx["nm"]._handle_message(_match_start_json(scenario_roster))
	_check_client("class-late", ctx, scenario_roster)
	_teardown(ctx)


func _roster_entry_without_id() -> void:
	var ctx := _make_client(7)
	var broken := {"bot": false, "name": "", "class": 0, "team": 0, "slot": 3}
	ctx["nm"]._handle_message(_match_start_json([_human(9, 0, "ХостВоин", 0, 0), broken]))
	var ctx_remotes: Dictionary = ctx["game"].get("remote_players")
	_check(not ctx_remotes.has(0), "roster entry without id never becomes RemotePlayer_0")
	var bad_names := 0
	for remote in ctx_remotes.values():
		if String(remote.display_name).begins_with("Игрок 0") or int(remote.peer_id) <= 0:
			bad_names += 1
	_check(bad_names == 0, "no 'Игрок 0' name and no non-positive peer id (%d bad)" % bad_names)
	_teardown(ctx)


func _make_client(local_id: int) -> Dictionary:
	var nm: Node = NM_SCRIPT.new()
	nm.local_peer_id = local_id
	var game: Node = GAME.new()
	game.network_play = true
	var root := Node3D.new()
	root.name = "RemoteRoot_%d_%d" % [local_id, Time.get_ticks_usec()]
	add_child(root)
	game.remote_root = root
	nm.remote_player_joined.connect(Callable(game, "_on_remote_player_joined"))
	nm.remote_player_state.connect(Callable(game, "_on_remote_player_state"))
	return {"nm": nm, "game": game, "root": root}


func _teardown(ctx: Dictionary) -> void:
	var root: Node = ctx["root"]
	if is_instance_valid(root):
		root.queue_free()
	var game: Node = ctx["game"]
	if is_instance_valid(game):
		game.free()
	var nm: Node = ctx["nm"]
	if is_instance_valid(nm):
		nm.free()


func _check_client(label: String, ctx: Dictionary, expected: Array, include_bots := true) -> void:
	var remotes: Dictionary = ctx["game"].get("remote_players")
	var local_id := int(ctx["nm"].local_peer_id)
	print("   %s (local peer %d)" % [label, local_id])
	for entry in expected:
		if not entry is Dictionary:
			continue
		var peer := int(entry.get("id", 0))
		if peer == local_id:
			continue
		if bool(entry.get("bot", false)) and not include_bots:
			continue
		var remote: Variant = remotes.get(peer)
		if remote == null or not is_instance_valid(remote):
			_fail("%s: peer %d (%s) has no RemotePlayer" % [label, peer, entry.get("name", "")])
			continue
		var want_class := clampi(int(entry.get("class", 0)), 0, 2)
		var want_name := String(entry.get("name", ""))
		_check(int(remote.peer_id) == peer, "%s: peer %d keeps its id" % [label, peer])
		_check(bool(remote.get("class_known")),
			"%s: peer %d class is known" % [label, peer])
		_check(int(remote.hero_class) == want_class,
			"%s: peer %d class=%d (want %d %s)" % [label, peer, int(remote.hero_class), want_class, CLASS_DIRS[want_class]])
		_check(String(remote.display_name) == want_name,
			"%s: peer %d name='%s' (want '%s')" % [label, peer, remote.display_name, want_name])
		var model := String(remote.get("model_path"))
		_check(model.contains("/%s/" % CLASS_DIRS[want_class]),
			"%s: peer %d model=%s" % [label, peer, model if not model.is_empty() else "<placeholder>"])
		var visible_gear := _visible_gear(remote)
		var expected_gear: Array = HeroUnit.GEAR_DEFAULT.get(want_class, [])
		var gear_ok := visible_gear.size() == expected_gear.size()
		for gear_name in visible_gear:
			gear_ok = gear_ok and gear_name in expected_gear
		_check(gear_ok, "%s: peer %d gear=%s (want %s)" % [label, peer, str(visible_gear), str(expected_gear)])
		print("     peer=%-4d class=%d %-7s name=%-12s model=%s gear=%s" % [
			peer, int(remote.hero_class), CLASS_DIRS[clampi(int(remote.hero_class), 0, 2)],
			remote.display_name, model.get_file(), str(visible_gear),
		])
	# The opposite of "missing": nothing extra was invented.
	for remote_id in remotes.keys():
		var remote: Variant = remotes[remote_id]
		if remote == null or not is_instance_valid(remote):
			continue
		var peer := int(remote.get("peer_id"))
		_check(peer == int(remote_id), "%s: remote %s reports peer id %d" % [label, remote_id, peer])
		_check(peer != 0, "%s: no RemotePlayer with peer id 0 ('Игрок 0')" % label)
		_check(not String(remote.display_name).is_empty(), "%s: peer %d has a nickname" % [label, peer])
		_check(bool(remote.get("class_known")), "%s: peer %d never shows a guessed class" % [label, peer])


func _visible_gear(remote: Variant) -> Array:
	var found: Array = []
	var model_root: Variant = remote.get("_model_root")
	if model_root == null or not is_instance_valid(model_root):
		return found
	for node in (model_root as Node3D).find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh == null:
			continue
		var mesh_name := String(mesh.name)
		if mesh_name in HeroUnit.GEAR_NAMES and mesh.visible:
			found.append(mesh_name)
	return found


func _human(id: int, team: int, name_text: String, cls: int, slot: int) -> Dictionary:
	return {
		"id": id, "bot": false, "name": name_text, "class": cls, "team": team,
		"slot": slot, "max_hp": 1000.0, "hp": 1000.0, "attack_damage": 40.0, "alive": true,
	}


func _bot(id: int, team: int, cls: int, slot: int) -> Dictionary:
	return {
		"id": id, "bot": true, "name": "БОТ %04d" % (1000 + absi(id)), "class": cls,
		"team": team, "slot": slot, "max_hp": 900.0, "hp": 900.0,
		"attack_damage": 30.0, "alive": true,
	}


func _match_start_json(players: Array) -> String:
	return JSON.stringify({
		"type": "match_start", "room_id": 1, "host_id": 9,
		"bot_difficulty": "normal", "match_players": players,
	})


func _state_json(entry: Dictionary) -> String:
	return JSON.stringify({
		"type": "state", "id": int(entry.get("id", 0)), "class": int(entry.get("class", 0)),
		"team": int(entry.get("team", 0)), "x": 1.0, "y": 0.76, "z": 20.0,
		"rotation": 0.0, "hp": float(entry.get("hp", 1000.0)),
		"max_hp": float(entry.get("max_hp", 1000.0)), "alive": true, "tick": 1,
	})


func _stats_json(peer: int) -> String:
	# Exactly what wsOutgoing produces for a relayed stats packet: class and
	# team are present but never set by that handler.
	return JSON.stringify({
		"type": "stats", "id": peer, "class": 0, "team": 0,
		"max_hp": 1000.0, "hp": 1000.0, "attack_damage": 40.0, "tick": 2,
	})


func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		_fail(label)


func _fail(label: String) -> void:
	failures += 1
	print("FAIL: ", label)


func _finish() -> void:
	print("IDENTITY_PROBE pass=%d fail=%d" % [checks - failures, failures])
	print("IDENTITY_PROBE_RESULT=%s" % ("PASS" if failures == 0 else "FAIL"))
	get_tree().quit(1 if failures > 0 else 0)
