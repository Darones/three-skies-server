extends Node3D

## Fairy "Golden Blessing" (golden_blessing) probe.
##
## Covers the reported bug: the ultimate blessed only the local `heroes`
## (player + bots) and never allied RemotePlayers, and the buff never reached
## the ally's own client because the cast was not replicated.
##
## Checks:
##   * casting as the fairy blesses the local player, an allied bot and an
##     allied RemotePlayer (timer > 0, multiplier 1.1), never an enemy;
##   * the blessing timer decays through the same _update_blessing path the
##     game uses, and the multiplier returns to 1.0 when it expires;
##   * the ally's damage roll really scales by 1.1 and an auto attack spawns a
##     projectile with the blessed damage;
##   * NetworkManager parses a `blessing` message and emits the signal, and the
##     game handler applies it to local heroes + allied RemotePlayers.
##
## Run:
##   godot_console --headless --path . tools/FairyBlessingProbe.tscn
##
## A full second client is not started here; the network branch is checked by
## feeding the same `blessing` packet the Go server relays.

var checks := 0
var failures := 0
var game: Node = null
var player: HeroUnit = null
var ally_bot: HeroUnit = null
var enemy_bot: HeroUnit = null
var remote_ally: Node3D = null

const REMOTE_ID := 9101
const BLESSING_DURATION := 36.0


func _ready() -> void:
	var packed := load("res://scenes/Main.tscn") as PackedScene
	game = packed.instantiate()
	add_child(game)
	for _i in 14:
		await get_tree().process_frame
	game.call("start_match", HeroUnit.Cls.FAIRY, 0)
	var live_deadline := Time.get_ticks_msec() + 5000
	while String(game.get("state")) != "live" and Time.get_ticks_msec() < live_deadline:
		await get_tree().process_frame
	for _i in 6:
		await get_tree().process_frame
	player = game.get("player") as HeroUnit
	if player == null:
		print("FAIRY_BLESSING_RESULT=FAIL")
		print("FAIRY_BLESSING checks pass=0 fail=1")
		get_tree().quit(1)
		return

	print("FAIRY_BLESSING player_class=%d team=%d" % [int(player.hero_class), int(player.team)])
	await _stage_allies()
	await _case_cast()
	await _case_damage()
	await _case_timer_decay()
	await _case_network_apply()

	print("FAIRY_BLESSING checks pass=%d fail=%d" % [checks - failures, failures])
	print("FAIRY_BLESSING_RESULT=%s" % ("PASS" if failures == 0 else "FAIL"))
	get_tree().quit(1 if failures > 0 else 0)


func _stage_allies() -> void:
	ally_bot = _find_bot(true)
	enemy_bot = _find_bot(false)
	_check(ally_bot != null, "allied bot exists")
	_check(enemy_bot != null, "enemy bot exists")
	if ally_bot == null or enemy_bot == null:
		return
	_park([ally_bot, enemy_bot])
	player.global_position = Vector3(-2.0, 0.76, 24.0)
	ally_bot.global_position = player.global_position + Vector3(2.0, 0.0, 0.0)
	enemy_bot.global_position = Vector3(22.0, 0.76, -22.0)

	remote_ally = preload("res://scripts/remote_player.gd").new()
	remote_ally.name = "FairyBlessingRemoteAlly"
	game.add_child(remote_ally)
	remote_ally.game = game
	remote_ally.setup(REMOTE_ID, {
		"name": "RemoteAlly",
		"class": HeroUnit.Cls.WARRIOR,
		"team": player.team,
		"has_state": true,
		"position": player.global_position + Vector3(-2.0, 0.0, 0.0),
		"rotation": 0.0,
		"hp": 1050.0,
		"max_hp": 1050.0,
	})
	await get_tree().process_frame
	game.remote_players[REMOTE_ID] = remote_ally
	_reset_blessings()
	print("FAIRY_BLESSING staged ally_bot=%s remote=%s enemy=%s" % [
		ally_bot.name, remote_ally.name, enemy_bot.name
	])


func _case_cast() -> void:
	print("--- cast golden_blessing ---")
	_force_ready()
	_reset_blessings()
	var cast_ok := player.use_ability(2)
	_check(cast_ok, "player cast use_ability(2) returned true")
	_check(player.blessing_timer > 0.0, "local player blessed (timer %.1f)" % player.blessing_timer)
	_check(is_equal_approx(player.blessing_timer, BLESSING_DURATION), "blessing duration unchanged (36 s)")
	_check(float(player.get_blessing_damage_multiplier()) == 1.1, "local player multiplier 1.1")
	_check(ally_bot.blessing_timer > 0.0, "allied local bot blessed (timer %.1f)" % ally_bot.blessing_timer)
	_check(float(ally_bot.get_blessing_damage_multiplier()) == 1.1, "allied bot multiplier 1.1")
	var remote_has := remote_ally != null and is_instance_valid(remote_ally) and remote_ally.has_method("apply_blessing")
	_check(remote_has, "allied RemotePlayer supports blessing")
	if remote_has:
		var remote_timer := float(remote_ally.get("blessing_timer"))
		_check(remote_timer > 0.0, "allied RemotePlayer blessed (timer %.1f)" % remote_timer)
		_check(float(remote_ally.call("get_blessing_damage_multiplier")) == 1.1, "RemotePlayer multiplier 1.1")
	_check(enemy_bot.blessing_timer == 0.0, "enemy bot not blessed")
	_check(float(enemy_bot.get_blessing_damage_multiplier()) == 1.0, "enemy multiplier stays 1.0")


func _case_damage() -> void:
	print("--- ally damage while blessed ---")
	if ally_bot == null:
		return
	_check(float(ally_bot.get_blessing_damage_multiplier()) == 1.1, "damage check starts blessed")
	var base := ally_bot.attack_damage
	seed(2026)
	var blessed_sample := ally_bot.roll_direct_damage(base * ally_bot.get_blessing_damage_multiplier())
	seed(2026)
	var plain_sample := ally_bot.roll_direct_damage(base)
	_check(
		is_equal_approx(blessed_sample, plain_sample * 1.1),
		"same RNG roll is x1.1 (plain %.1f -> blessed %.1f)" % [plain_sample, blessed_sample]
	)

	# A real auto attack through _try_auto_attack: the projectile must carry the
	# blessed roll, and the attack must not silently fall back to the plain one.
	ally_bot.ranged = true
	ally_bot.attack_range = 8.0
	ally_bot.attack_cd = 0.0
	ally_bot.crit_buff = false
	ally_bot.crit_buff_timer = 0.0
	enemy_bot.health = enemy_bot.max_health
	enemy_bot.global_position = ally_bot.global_position + Vector3(0.0, 0.0, -5.0)
	ally_bot._face(enemy_bot.global_position - ally_bot.global_position, 1.0)
	var before: int = int(game.projectiles.size())
	seed(777)
	ally_bot._try_auto_attack(Vector3.ZERO)
	var spawned: bool = int(game.projectiles.size()) > before
	_check(spawned, "blessed ally auto attack spawned a projectile")
	if spawned:
		var projectile: Dictionary = game.projectiles[game.projectiles.size() - 1]
		var dealt := float(projectile.get("damage", 0.0))
		var low := base * 1.1 * 0.75 * 0.99
		var high := base * 1.1 * 1.25 * 2.0 * 1.01
		_check(dealt >= low and dealt <= high, "projectile damage %.1f is a blessed roll [%.1f..%.1f]" % [dealt, low, high])


func _case_timer_decay() -> void:
	print("--- blessing timer decay ---")
	if ally_bot == null:
		return
	ally_bot.blessing_timer = 0.4
	var before := ally_bot.blessing_timer
	ally_bot._update_blessing(0.25)
	_check(ally_bot.blessing_timer < before, "allied bot timer decreases (%.2f -> %.2f)" % [before, ally_bot.blessing_timer])
	_check(float(ally_bot.get_blessing_damage_multiplier()) == 1.1, "multiplier stays 1.1 while timer > 0")
	ally_bot._update_blessing(0.5)
	_check(ally_bot.blessing_timer == 0.0, "allied bot timer reaches 0")
	_check(float(ally_bot.get_blessing_damage_multiplier()) == 1.0, "multiplier back to 1.0 after expiry")
	_check(ally_bot.blessing_ring == null, "blessing ring freed after expiry")
	if remote_ally != null and is_instance_valid(remote_ally) and remote_ally.has_method("_update_blessing"):
		remote_ally.set("blessing_timer", 0.4)
		remote_ally.call("_update_blessing", 0.25)
		_check(float(remote_ally.get("blessing_timer")) > 0.0, "RemotePlayer timer decreases but stays > 0")
		remote_ally.call("_update_blessing", 0.5)
		_check(float(remote_ally.get("blessing_timer")) == 0.0, "RemotePlayer timer reaches 0")
		_check(float(remote_ally.call("get_blessing_damage_multiplier")) == 1.0, "RemotePlayer multiplier back to 1.0")


func _case_network_apply() -> void:
	print("--- network blessing packet ---")
	_reset_blessings()
	var parsed := [false]
	var seen_team := [-1]
	var seen_duration := [0.0]
	var listener := func(_source_id: int, team: int, duration: float) -> void:
		parsed[0] = true
		seen_team[0] = team
		seen_duration[0] = duration
	var has_signal := NetworkManager.has_signal("remote_blessing_received")
	_check(has_signal, "NetworkManager exposes remote_blessing_received")
	if has_signal:
		NetworkManager.remote_blessing_received.connect(listener)
		NetworkManager._handle_message(JSON.stringify({
			"type": "blessing",
			"source_id": 9001,
			"team": int(player.team),
			"duration": 12.0,
		}))
		NetworkManager.remote_blessing_received.disconnect(listener)
	_check(parsed[0], "NetworkManager parses the blessing packet")
	_check(seen_team[0] == int(player.team), "packet team is the caster team")
	_check(is_equal_approx(seen_duration[0], 12.0), "packet duration is preserved")

	var has_handler := game.has_method("_on_remote_blessing_received")
	_check(has_handler, "game handles remote blessing packets")
	if has_handler:
		game.call("_on_remote_blessing_received", 9001, int(player.team), 12.0)
		_check(player.blessing_timer > 0.0, "remote packet blesses the local player")
		_check(float(player.get_blessing_damage_multiplier()) == 1.1, "remote packet multiplier 1.1 on player")
		if ally_bot != null:
			_check(ally_bot.blessing_timer > 0.0, "remote packet blesses the local allied bot")
		if remote_ally != null and is_instance_valid(remote_ally) and remote_ally.has_method("get_blessing_damage_multiplier"):
			_check(float(remote_ally.call("get_blessing_damage_multiplier")) == 1.1, "remote packet blesses the allied RemotePlayer")
		if enemy_bot != null:
			_check(enemy_bot.blessing_timer == 0.0, "remote packet never blesses an enemy")
		# A packet for the other team must bless only that team's units (on the
		# host those are the enemy-team bots), never the local player.
		_reset_blessings()
		var other_team := 1 - int(player.team)
		game.call("_on_remote_blessing_received", 9002, other_team, 12.0)
		_check(player.blessing_timer == 0.0, "enemy-team packet does not bless the local player")
		if enemy_bot != null and int(enemy_bot.team) == other_team:
			_check(enemy_bot.blessing_timer > 0.0, "enemy-team packet blesses that team's bot (host simulation)")
		if remote_ally != null and is_instance_valid(remote_ally) and "blessing_timer" in remote_ally:
			_check(float(remote_ally.get("blessing_timer")) == 0.0, "enemy-team packet does not bless an allied RemotePlayer")


func _find_bot(ally: bool) -> HeroUnit:
	for hero in game.get("heroes"):
		var unit := hero as HeroUnit
		if unit == null or not is_instance_valid(unit) or unit.is_player or unit.dead:
			continue
		if ally and int(unit.team) == int(player.team):
			return unit
		if not ally and int(unit.team) != int(player.team):
			return unit
	return null


func _park(units: Array) -> void:
	for unit in units:
		if unit == null or not is_instance_valid(unit):
			continue
		unit.set_physics_process(false)
		unit.velocity = Vector3.ZERO
		unit.ai_attack_target = null


func _force_ready() -> void:
	if player == null:
		return
	player.dead = false
	player.health = player.max_health
	player.stun_timer = 0.0
	player.lightning_storm_timer = 0.0
	player.crit_cast_timer = 0.0
	player.attack_cd = 0.0
	var cds: Array = player.ability_cds
	for i in cds.size():
		cds[i] = 0.0


func _reset_blessings() -> void:
	for hero in game.get("heroes"):
		var unit := hero as HeroUnit
		if unit == null or not is_instance_valid(unit):
			continue
		unit.blessing_timer = 0.0
		if unit.blessing_ring != null and is_instance_valid(unit.blessing_ring):
			unit.blessing_ring.queue_free()
			unit.blessing_ring = null
			unit.blessing_rune = null
	if remote_ally != null and is_instance_valid(remote_ally):
		if remote_ally.has_method("clear_blessing"):
			remote_ally.call("clear_blessing")
		elif "blessing_timer" in remote_ally:
			remote_ally.set("blessing_timer", 0.0)


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("  [%s] %s" % ["PASS" if ok else "FAIL", label])
