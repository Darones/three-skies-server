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
## and draws every entry there, `game = null`, warm peer ids 900000+. The mini
## world now mirrors the environment the match actually renders (flat BG,
## colour ambient, no sky/reflection/glow/fog/shadow, ACES) and the same light
## set, and the pass also draws the attack/run/death clips of every puppet and
## the tinted first-clash scenes + number/stun labels. Those are the assets the
## match used to link on its first fight frame; the card draws them before
## client_ready, so Main only has to confirm the real arena.

const REMOTE_PLAYER_PATH := 'res://scripts/remote_player.gd'
## Mirrors game.gd BASE_POSITION_Z (the arena half-length) so the shadow pass
## stands a puppet at the same place a real fighter will. Duplicated on purpose:
## this file must stay loadable without game.gd.
const BASE_POSITION_Z := 28.0
## Number labels: the same round Label3D font that renders the damage/heal
## numbers. Mirrors game.gd UI_FONT.
const UI_FONT: FontFile = preload('res://assets/fonts/Philosopher-Regular.ttf')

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

## Mirrors game.gd FIRST_CLASH_WARM_VFX: the hit scenes that fire in the first
## seconds of a fight. The card draws them with the same tinted emission and lit
## OmniLight that spawn_vfx() sets; a rest-pose draw alone links neither variant.
const HIT_VFX := [
	"res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/hit/vfx_hit_01.tscn",
	"res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/hit/vfx_hit_02.tscn",
	"res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/big_impact/vfx_big_impact_01.tscn",
	"res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/big_impact/vfx_big_impact_02.tscn",
	"res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/impact/vfx_impact_01.tscn",
	"res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/impact/vfx_impact_02.tscn",
]

## [font_size, text] pairs, mirroring the Label3D sizes game.gd uses for
## incoming/outgoing damage, crits and the heal number.
const DAMAGE_LABELS := [
	[52, "0123456789"],
	[58, "0123456789"],
	[64, "0123456789"],
	[76, "0123456789"],
	[88, "0123456789"],
	[104, "0123456789"],
	[56, "+0123456789"],
]


## Draws one RemotePlayer per BODIES entry inside a temporary mini world on
## `host`, with no match scene and `game = null`. Used by the battle loading
## card, where the arena does not exist yet but the first guest's puppets must
## still link their programs before client_ready. Returns how many bodies were
## drawn; stops early at `budget_ms` or when the host leaves the tree.
##
## Per body, the same two passes as game.gd `_warm_remote_bodies`: first at
## y = -100 (body, fallback gear, name tag, HP bar), then the warm camera over a
## real spawn spot so the body is drawn under the arena's own base lights.
## Nothing is ever visible: the viewport is not shown and is freed at the end.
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
	_build_match_environment(viewport)
	_build_match_lights(viewport)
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
		# Attack / shot / run / death on this rig (remote_player.warm_combat_
		# clips): the warm otherwise only draws idle, so a puppet's first real
		# attack would evaluate those tracks mid-fight.
		if Time.get_ticks_msec() <= deadline:
			await remote.call('warm_combat_clips')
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
	# First-clash set, in the same flat environment the match renders: the six
	# hit scenes with the tinted emission and lit light of spawn_vfx(), the
	# number Label3D sizes and the stun label + torus.
	if not truncated and _warm_alive(host, viewport):
		await _warm_first_clash(host, viewport, camera, origin, deadline)
	if is_instance_valid(viewport):
		viewport.queue_free()
	print('[RemoteWarm] card bodies=%d/%d in %d ms%s' % [
		drawn, BODIES.size(), Time.get_ticks_msec() - started,
		' (budget hit)' if truncated else '',
	])
	return drawn


## The environment the match actually renders with. ArenaKit.build() runs
## _ensure_forest_lighting() and then apply_perf_look(); game.gd re-applies
## ArenaKit.apply_quality() before the first drawn frame, and apply_perf_look()
## is the last writer for every quality. So the fight ends up with the flat
## look below - no sky, no reflections, no glow, no fog, no shadows - and the
## card must draw exactly that. Values mirror scripts/arena_kit.gd on purpose:
## a "nicer" card with glow/fog/shadows would link variants the fight never
## draws (that was the 2026-11-29 first-frame stall).
static func _build_match_environment(viewport: Node) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.045, 0.06, 0.11)
	env.sky = null
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.52, 0.6, 0.74)
	env.ambient_light_energy = 0.4
	env.ambient_light_sky_contribution = 0.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.78
	env.tonemap_white = 1.4
	env.glow_enabled = false
	env.fog_enabled = false
	env.ssao_enabled = false
	env.ssil_enabled = false
	env.volumetric_fog_enabled = false
	var world_env := WorldEnvironment.new()
	world_env.name = 'WarmMatchEnvironment'
	world_env.environment = env
	viewport.add_child(world_env)


## The match light set: Sun + DarkFill, the four Stage omnis and the two base
## lights. All shadowless, exactly like apply_perf_look() leaves them. Light
## count is not part of the compiled variant (the light loop is a uniform
## array), but the types and the shadow flags are.
static func _build_match_lights(viewport: Node) -> void:
	var sun := DirectionalLight3D.new()
	sun.name = 'Sun'
	sun.rotation_degrees = Vector3(-52.0, 28.0, 0.0)
	sun.light_color = Color(1.0, 0.95, 0.88)
	sun.light_energy = 0.78
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 90.0
	sun.shadow_enabled = false
	viewport.add_child(sun)
	var dark_fill := DirectionalLight3D.new()
	dark_fill.name = 'DarkFill'
	dark_fill.rotation_degrees = Vector3(-26.0, 205.0, 0.0)
	dark_fill.light_color = Color(0.55, 0.42, 0.95)
	dark_fill.light_energy = 0.16
	dark_fill.shadow_enabled = false
	viewport.add_child(dark_fill)
	# [name, energy, attenuation, range, colour, position, visible]
	# apply_perf_look() keeps AltarGlow, WarmRim and the two base lights and
	# hides the half glows in every quality; mirror that so the card draws the
	# same light list the fight does.
	var omni_specs := [
		['AltarGlow', 2.0, 1.4, 20.0, Color(0.68, 0.45, 1.0), Vector3(0.0, 5.0, 0.0), true],
		['WarmRim', 1.2, 1.4, 26.0, Color(1.0, 0.82, 0.55), Vector3(-12.0, 6.0, -14.0), true],
		['LightHalfGlow', 1.15, 1.4, 22.0, Color(0.55, 0.78, 1.0), Vector3(0.0, 7.0, -9.0), false],
		['DarkHalfGlow', 1.3, 1.4, 22.0, Color(0.6, 0.34, 1.0), Vector3(0.0, 7.0, 9.0), false],
		['LightBaseGlow', 2.2, 1.0, 12.0, Color(0.55, 0.85, 1.0), Vector3(0.0, 2.4, BASE_POSITION_Z), true],
		['DarkBaseGlow', 2.2, 1.0, 12.0, Color(0.68, 0.32, 1.0), Vector3(0.0, 2.4, -BASE_POSITION_Z), true],
	]
	for spec in omni_specs:
		var light := OmniLight3D.new()
		light.name = String(spec[0])
		light.light_energy = float(spec[1])
		light.omni_attenuation = float(spec[2])
		light.omni_range = float(spec[3])
		light.light_color = spec[4]
		light.position = spec[5]
		light.visible = bool(spec[6])
		light.shadow_enabled = false
		viewport.add_child(light)


## Six hit scenes, the number labels and the stun pair, drawn once at y = -100.
## Mirrors game.gd `_warm_first_clash_world`; the tinted emission, the lit light
## energy and the particle/AnimationPlayer start are what link the spawn_vfx()
## variants, not the rest-pose draw.
static func _warm_first_clash(host: Node, viewport: Node, camera: Camera3D,
		origin: Vector3, deadline: int) -> void:
	camera.global_position = Vector3(0.0, -94.0, 8.0)
	camera.look_at(origin, Vector3.UP)
	var tree := host.get_tree()
	for path in HIT_VFX:
		if Time.get_ticks_msec() > deadline or not _warm_alive(host, viewport):
			return
		var packed := load(path) as PackedScene
		if packed == null:
			continue
		var effect := packed.instantiate() as Node3D
		if effect == null:
			continue
		viewport.add_child(effect)
		effect.global_position = origin
		effect.visible = true
		for node in effect.find_children('*', 'GeometryInstance3D', true, false):
			var material := node.get('material_override') as StandardMaterial3D
			if material != null:
				material.emission_enabled = true
				material.emission = Color.WHITE
				material.emission_energy_multiplier = 1.6
		for node in effect.find_children('*', 'Light3D', true, false):
			var light := node as Light3D
			light.light_energy = 2.0
			light.light_color = Color(1.0, 0.8, 0.4)
		for node in effect.find_children('*', 'GPUParticles3D', true, false):
			(node as GPUParticles3D).emitting = true
		for node in effect.find_children('*', 'CPUParticles3D', true, false):
			(node as CPUParticles3D).emitting = true
		for node in effect.find_children('*', 'AnimationPlayer', true, false):
			var anim := node as AnimationPlayer
			if anim.has_animation('main'):
				anim.play('main')
		for _frame in 2:
			await tree.process_frame
		effect.queue_free()
		await tree.process_frame
	# Damage / heal / crit numbers: the exact Label3D configuration
	# damage_number and heal_number use (no_depth_test and outline_size are part
	# of the pipeline state).
	for probe in DAMAGE_LABELS:
		if Time.get_ticks_msec() > deadline or not _warm_alive(host, viewport):
			return
		var label := Label3D.new()
		label.text = String(probe[1])
		label.font = UI_FONT
		label.font_size = int(probe[0])
		label.pixel_size = 0.008
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.outline_size = 12
		label.outline_modulate = Color(0.05, 0.03, 0.08, 0.9)
		label.modulate = Color(1.0, 0.92, 0.65)
		viewport.add_child(label)
		label.global_position = origin
		for _frame in 2:
			await tree.process_frame
		label.queue_free()
		await tree.process_frame
	# First stun paints a fallback-font Label3D plus the emissive torus ring
	# (hero.gd _build_stun_indicator).
	if Time.get_ticks_msec() > deadline or not _warm_alive(host, viewport):
		return
	var stun_label := Label3D.new()
	stun_label.text = 'СТАН'
	stun_label.font = ThemeDB.fallback_font
	stun_label.font_size = 44
	stun_label.pixel_size = 0.0055
	stun_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	stun_label.no_depth_test = true
	stun_label.outline_size = 12
	stun_label.outline_modulate = Color(0.0, 0.0, 0.0, 1.0)
	stun_label.modulate = Color(1.0, 0.82, 0.25)
	viewport.add_child(stun_label)
	stun_label.global_position = origin
	var stun_ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.55
	torus.outer_radius = 0.72
	torus.rings = 24
	torus.ring_segments = 8
	stun_ring.mesh = torus
	var ring_material := StandardMaterial3D.new()
	ring_material.albedo_color = Color(1.0, 0.8, 0.25)
	ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_material.emission_enabled = true
	ring_material.emission = Color(1.0, 0.65, 0.15)
	ring_material.emission_energy_multiplier = 2.0
	stun_ring.material_override = ring_material
	viewport.add_child(stun_ring)
	stun_ring.global_position = origin
	for _frame in 2:
		await tree.process_frame
	stun_label.queue_free()
	stun_ring.queue_free()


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
