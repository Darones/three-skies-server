extends RefCounted

## Bodies drawn by game.gd's real-world RemotePlayer warm (`_warm_remote_bodies`).
##
## A network guest builds one RemotePlayer per roster entry in its first frames.
## Its first draw links the body, gear, name tag, HP bar and shadow programs; on
## web Compatibility a link costs seconds, which is what froze the guest's first
## seconds of a fight. Each entry here is drawn once (hidden) before those bodies
## exist.
##
## skin 0 = the class body of that team: on team 1 that is the class's free Dark
## default (minion 5 / skeleton mage 7 / skeleton rogue 6). `weapon` / `shield`
## are the catalogue meshes hero.gd SKIN_FALLBACK_GEAR attaches when a rig ships
## no matching gear node (203 bow, 205/305 blade + large shield, 206/307 axe +
## small shield, 207 staff, 208 crossbow). Ordering matters: the most likely
## bodies come first, so a device that hits the warm budget still has them hot.
##
## Kept out of game.gd so tools/bot_skin_warmup_check.gd can validate the list
## without compiling game.gd (and its autoload references) in a bare SceneTree.
##
## `warm_bodies()` is the same pass for a host that has no match world yet (the
## battle loading card): it builds a hidden SubViewport with its own mini world
## and draws every entry there, `game = null`, warm peer ids 900000+.

const REMOTE_PLAYER_PATH := 'res://scripts/remote_player.gd'
## Mirrors game.gd BASE_POSITION_Z (the arena half-length) so the shadow pass
## stands a puppet at the same place a real fighter will. Duplicated on purpose:
## this file must stay loadable without game.gd.
const BASE_POSITION_Z := 28.0

const BODIES := [
	{"cls": 0, "team": 1, "skin": 5, "weapon": 206, "shield": 307},  # Dark minion
	{"cls": 2, "team": 1, "skin": 6, "weapon": 208, "shield": 0},    # Dark rogue
	{"cls": 1, "team": 1, "skin": 7, "weapon": 207, "shield": 0},    # Dark skeleton mage
	{"cls": 0, "team": 1, "skin": 4, "weapon": 205, "shield": 305},  # Skeleton-Warrior
	{"cls": 0, "team": 0, "skin": 0, "weapon": 0, "shield": 0},      # Light warrior
	{"cls": 1, "team": 0, "skin": 0, "weapon": 0, "shield": 0},      # Light mage
	{"cls": 2, "team": 0, "skin": 0, "weapon": 0, "shield": 0},      # Light archer
	{"cls": 2, "team": 0, "skin": 3, "weapon": 203, "shield": 0},    # Ranger bow
	{"cls": 0, "team": 0, "skin": 1, "weapon": 0, "shield": 0},      # Barbarian
	{"cls": 2, "team": 0, "skin": 2, "weapon": 0, "shield": 0},      # Huntress
]


## Draws one RemotePlayer per BODIES entry inside a temporary mini world on
## `host`, with no match scene and `game = null`. Used by the battle loading
## card, where the arena does not exist yet but the first guest's puppets must
## still link their programs before client_ready. Returns how many bodies were
## drawn; stops early at `budget_ms` or when the host leaves the tree.
##
## Per body, the same two passes as game.gd `_warm_remote_bodies`: first at
## y = -100 (body, fallback gear, name tag, HP bar), then the warm camera over a
## real spawn spot so the directional shadow pass links the depth program for a
## caster inside the light's range. Nothing is ever visible: the viewport is not
## shown and is freed at the end.
static func warm_bodies(host: Node, budget_ms: int) -> int:
	if host == null or not is_instance_valid(host) or not host.is_inside_tree():
		return 0
	var remote_script := load(REMOTE_PLAYER_PATH) as Script
	if remote_script == null:
		push_warning('RemoteWarmBodies: %s did not load' % REMOTE_PLAYER_PATH)
		return 0
	var tree := host.get_tree()
	if tree == null:
		return 0
	var started := Time.get_ticks_msec()
	var deadline := started + maxi(1000, budget_ms)
	var viewport := SubViewport.new()
	viewport.name = 'RemoteWarmBodiesViewport'
	viewport.size = Vector2i(192, 192)
	# No match world exists on the loading card, so the puppets get their own
	# tiny one. Small by design: a program link does not depend on resolution.
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	host.add_child(viewport)
	# A sun with shadows on is what makes the first real puppet's shadow link on
	# its first frame instead of mid-fight.
	var light := DirectionalLight3D.new()
	light.name = 'WarmSun'
	light.rotation_degrees = Vector3(-55.0, 35.0, 0.0)
	light.shadow_enabled = true
	viewport.add_child(light)
	var camera := Camera3D.new()
	camera.fov = 70.0
	camera.near = 0.1
	camera.far = 250.0
	camera.global_position = Vector3(0.0, -94.0, 8.0)
	viewport.add_child(camera)
	camera.look_at(Vector3(0.0, -100.0, 0.0), Vector3.UP)
	camera.current = true
	var origin := Vector3(0.0, -100.0, 0.0)
	var drawn := 0
	var truncated := false
	for _frame in 2:
		await tree.process_frame
	for body in BODIES:
		if not _warm_alive(host, viewport):
			break
		if Time.get_ticks_msec() > deadline:
			truncated = true
			break
		var cls := int(body.get('cls', 0))
		var team := clampi(int(body.get('team', 0)), 0, 1)
		var remote := remote_script.new() as Node3D
		if remote == null:
			continue
		var spawn := origin + Vector3(-2.0 + 2.0 * float(cls), 0.0, 0.0)
		remote.name = 'WarmRemoteBody%d' % drawn
		# `game` stays null: setup, _refresh_visibility and the HP bar all guard
		# it, and the puppet needs only the catalogue ids.
		viewport.add_child(remote)
		remote.call('setup', 900000 + drawn, {
			'name': 'Warm %d' % drawn,
			'class': cls,
			'team': team,
			'skin_id': int(body.get('skin', 0)),
			'weapon_id': int(body.get('weapon', 0)),
			'shield_id': int(body.get('shield', 0)),
			'bot': false,
			'alive': true,
			'has_state': true,
			'position': spawn,
			'rotation': 0.0,
		})
		remote.global_position = spawn
		# The fog rule would hide an enemy warm body's nickname and HP bar (no
		# ally within 10 m), so the tag would never be built. Warm ids are
		# exempt, but the refresh still has to be asked for once.
		remote.call('_refresh_visibility')
		for _frame in 3:
			await tree.process_frame
		camera.global_position = Vector3(0.0, 2.6, BASE_POSITION_Z - 7.6)
		camera.look_at(Vector3(0.0, 1.2, BASE_POSITION_Z - 0.6), Vector3.UP)
		var spot := _spot_for(team, cls)
		remote.global_position = Vector3(spot.x, 0.76, spot.z)
		remote.call('_refresh_visibility')
		for _frame in 2:
			await tree.process_frame
		remote.queue_free()
		await tree.process_frame
		camera.global_position = Vector3(0.0, -94.0, 8.0)
		camera.look_at(origin, Vector3.UP)
		drawn += 1
	if is_instance_valid(viewport):
		viewport.queue_free()
	print('[RemoteWarm] card bodies=%d/%d in %d ms%s' % [
		drawn, BODIES.size(), Time.get_ticks_msec() - started,
		' (budget hit)' if truncated else '',
	])
	return drawn


## Mirror of game.gd `network_spot_for` for the three slots of a team.
static func _spot_for(team: int, slot_index: int) -> Vector3:
	var slot := clampi(slot_index, 0, 2)
	var x: float = [-2.0, 0.0, 2.0][slot]
	var z := BASE_POSITION_Z - (1.5 if slot != 1 else 1.0)
	if team == 0:
		return Vector3(x, 0.76, z)
	return Vector3(-x, 0.76, -z)


static func _warm_alive(host: Node, viewport: Node) -> bool:
	return host != null and is_instance_valid(host) and host.is_inside_tree() \
		and viewport != null and is_instance_valid(viewport) and viewport.is_inside_tree()
