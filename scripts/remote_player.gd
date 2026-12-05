extends Node3D

const FONT: FontFile = preload("res://assets/fonts/Philosopher-Regular.ttf")
const WorldNameLayer := preload("res://scripts/world_name_layer.gd")
const SkinCatalog := preload("res://scripts/skin_catalog.gd")
const WeaponCatalog := preload("res://scripts/weapon_catalog.gd")
const BLESSING_RUNE_TEXTURE: Texture2D = preload("res://ui/fx/blessing_rune.png")
const MODEL_DIRS := [
	"res://art/generated/warrior",
	"res://art/generated/mage",
	"res://art/generated/fairy",
]
const CLASS_COLORS := [
	Color(1.0, 0.78, 0.4),
	Color(0.6, 0.95, 1.0),
	Color(0.72, 0.95, 0.55),
]
const CLASS_MAX_HP := [1050.0, 1000.0, 950.0]
const HEALTH_BAR_WIDTH := 1.7
const HEALTH_BAR_3D := preload("res://scripts/health_bar_3d.gd")
# Mirrors HeroUnit.BUSH_REVEAL_DURATION: attacking or taking a hit reveals
# the player for three seconds.
const BUSH_REVEAL_DURATION := 3.0
# Enemy nicknames/HP bars appear only within the same 10 m the vision rule and
# the fog plane use (game.gd FOG_VIEW_RADIUS, hero.gd enemy names). The timer
# only has to keep up with the fog refresh.
const NAME_VIEW_DISTANCE := 10.0
const NAME_REFRESH_INTERVAL := 0.2
# Attack types that are a basic swing rather than a named skill. They already
# show their impact through the victim spark; only named skills replay VFX.
const BASIC_ATTACK_TYPES := ["", "auto", "attack", "cast"]
# --- Smooth remote motion ----------------------------------------------------
# Remote puppets used to fight their own smoothing: the engine's physics
# interpolation plus an exponential lerp in _process, so every snapshot left a
# rubber-band tail and a burst of stale snapshots read as a teleport ("flying
# dolls"). The puppet now plays a snapshot buffer on a fixed delay: it renders
# INTERP_DELAY behind the newest sample and always moves between two real
# samples. The engine layer is off for this node (see setup()).
const INTERP_DELAY := 0.125
# How long a stalled link may keep the puppet moving on the last segment before
# it holds still (a guess longer than this is worse than a freeze).
const EXTRAP_MAX := 0.20
# Hard caps on how fast the puppet may close a gap or turn in one frame, so a
# late sample glides in instead of popping.
const MAX_CATCHUP_SPEED := 9.0
const MAX_TURN_RATE := 8.0
# A snapshot that jumps farther than this in (at least) 50 ms is not motion:
# a respawn/teleport the server did not flag. Implied speed 3.5 m / 0.05 s =
# 70 m/s, far above the fastest dash, so ordinary running never trips it.
const SNAP_DISTANCE := 3.5
# Even a stall (0.5 s of running = 3.5 m) may not teleport: the body glides the
# gap at MAX_CATCHUP_SPEED. Only a gap this large (a resumed tab, a reconnect)
# is snapped outright, because gliding 12 m would be worse than a pop.
const FAR_SNAP_DISTANCE := 12.0
# Eight 12 Hz samples cover the 125 ms delay plus a whole burst of backlog.
const SNAP_BUFFER_MAX := 8
# A bot snapshot repeats the host's clip string. When the host stopped
# updating the position (a hidden tab used to skip bot_states, a stalled link)
# the string still said "run" and the loop spun with nowhere to go: the puppet
# ran on the spot. Position wins over the label after this much stillness.
const RUN_IN_PLACE_MSEC := 280
# No snapshot at all for this long: the link stalled. Stop extrapolating on a
# guessed path and hold the last real sample, with the clip at idle.
const STALE_SNAPSHOT_SEC := 0.45
# Same silence measured on the wall clock for the idle timeout in _process
# (applies to human states and bot snapshots alike). Larger than the host's
# hidden-tab bot cadence (0.42 s) so a throttled-but-alive host never makes the
# puppet blink between idle and run.
const STILL_TIMEOUT_MSEC := 500

var peer_id := 0
var display_name := ""
## 0 = warrior, 1 = mage, 2 = fairy, -1 = not received yet. A missing class
## must never fall back to warrior: the body shows a neutral placeholder until
## the roster packet names the real one (then the model is rebuilt).
var hero_class := -1
var class_known := false
var team := 0
var health := 0.0
var max_health := 0.0
## True once the server sent a max_hp; a class change only recomputes HP while
## the class table is still the source.
var _max_hp_synced := false
var attack_damage := 0.0
var dead := false
# True from apply_network_death() until the Death_A clip (plus its hold) has
# played out. The body has to stay on screen for that whole time; before this
# flag the puppet hid itself on the death packet and the guest never saw a
# death animation at all.
var death_anim_active := false
# Whether the puppet was on screen when it died: a death in the fog must not
# pop into view for the clip.
var death_body_visible := false
var carrying := false
var is_bot := false
## Cosmetic skin the host assigned to this puppet (0 = plain class rig). The
## body is rebuilt in place when the value changes, so a host migration that
## carries a different id never leaves two Model holders or two weapons.
## For a human this is the Light slot; Dark wear `dark_skin_id`. Bot snapshots
## still carry one already-resolved id, so `apply_skin` keeps writing here.
var skin_id := 0
var dark_skin_id := 0
## Purchased gear ids copied from the owner's MetaProgression. 0 = the skin's
## own default. They are only honoured when the item fits the worn skin, so a
## forged packet cannot put a bone blade on a light hero.
var weapon_id := 0
var shield_id := 0
## Per-frame hand-bone entries (HeroUnit.attach_catalogue_gear shape).
var _gear_entries: Array = []
# Skin id the current body was built with, so a team change that swaps the
# slot (Light -> Dark) rebuilds exactly once.
var _built_skin_id := -1
var match_kills := 0
var match_deaths := 0
var match_damage_dealt := 0.0
var match_crystals := 0
var match_shells := 0
var game: Node = null
var target_position := Vector3.ZERO
var target_rotation := 0.0
var _has_target := false
# Snapshot buffer: [{t: seconds, p: Vector3, r: float}], oldest first.
var _snaps: Array = []
# Local frame clock in seconds (the sum of _process deltas). Stamp and playout
# use the same clock, so the buffer works whether the process runs at 30, 60 or
# 144 fps and never mixes wall-clock and frame time.
var _clock_t := 0.0
# Playout point, seconds on the same clock as the snapshot stamps.
var _render_t := 0.0
var _last_bot_animation := ""
# Replicated swing: the attack packet and the damage echo can both call
# play_attack() for one swing, so the sound is throttled instead of doubled.
var _last_attack_sfx_msec := 0
# Wall time of the last attack packet for this puppet. A damage echo that
# follows a real attack packet must not play the swing again (ranged travel).
var _last_attack_packet_msec := 0
# Replicated cast VFX dedupe: one cast produces the attack packet plus one
# damage echo per target, and both call play_attack(). The shortest skill
# cooldown is 8 s, so one second of dedupe can only merge one cast.
var _last_cast_vfx_msec := 0
var _last_cast_vfx_type := ""
var _move_anim := ""
var _last_state_msec := 0
# Wall time this puppet last stood still (0 while it moves). A "run" label that
# outlives RUN_IN_PLACE_MSEC of stillness is a stopped sender, not locomotion.
var _bot_still_since_msec := 0
var _attack_lock_msec := 0
var last_damage_msec := 0
var last_heal_msec := 0
var _name_label: Label = null
var _health_back: MeshInstance3D = null
var _health_fill: MeshInstance3D = null
var _model_root: Node3D = null
# Scene the current body was built from. Probes and the [NET] spawn log read
# it to prove that the model matches the synced class.
var model_path := ""
# Soft fake shadow under the feet (HeroUnit.make_blob_shadow pool).
var _blob_shadow: MeshInstance3D = null
var _animation_player: AnimationPlayer = null
# Bush stealth. Remote players have no physics body, so game.gd decides
# membership from the synced position and calls set_bush_presence().
var in_bush := false
var bush_zones: Array[Area3D] = []
var bush_reveal_timer := 0.0
var bush_hidden := false
var _bush_visual_hidden := false
var _bush_meshes: Array[MeshInstance3D] = []
# Distance/line-of-sight occlusion from the local team's viewpoint, driven by
# game.gd exactly like HeroUnit.occluded_from_player.
var occluded_from_player := false
var _name_refresh_timer := 0.0
var _placeholder_body: MeshInstance3D = null
# Golden Blessing state mirrored from the fairy's cast. RemotePlayer has no
# combat simulation of its own, but the buff must be visible (and readable by
# probes/UI) on every client, exactly like the local HeroUnit's blessing_timer.
var blessing_timer := 0.0
var _blessing_ring: Node3D = null
var _blessing_rune: MeshInstance3D = null
# Crit buff/channel ("Жажда крови", "100% Крит") mirrored from state/bot
# snapshots; the puppet draws the same ground ring the owner sees. Cosmetic.
var crit_buff_timer := 0.0
var _crit_buff_ring: MeshInstance3D = null


func setup(player_id: int, info: Dictionary) -> void:
	peer_id = player_id
	# Physics interpolation is on project-wide (project.godot). A puppet writes
	# its own smoothed global_position every frame, so the engine layer only
	# added a frame of drag on top of it and made every hard snap "stretch".
	physics_interpolation_mode = Node3D.PHYSICS_INTERPOLATION_MODE_OFF
	display_name = _safe_display_name(
		String(info.get("name", "")), player_id, bool(info.get("bot", false)) or player_id < 0
	)
	hero_class = clampi(int(info.get("class", -1)), -1, 2)
	if not bool(info.get("class_known", hero_class >= 0)):
		hero_class = -1
	class_known = hero_class >= 0
	if not class_known:
		print("[NET] remote class missing peer=%d (spawn: placeholder body)" % player_id)
	team = clampi(int(info.get("team", 0)), 0, 1)
	is_bot = bool(info.get("bot", false))
	skin_id = _catalogue_skin(int(info.get("skin_id", 0)))
	dark_skin_id = _catalogue_skin(int(info.get("dark_skin_id", 0)))
	weapon_id = _catalogue_gear(int(info.get("weapon_id", 0)))
	shield_id = _catalogue_gear(int(info.get("shield_id", 0)))
	# The spawn snapshot must NOT seed the bot animation: it is almost always
	# "run" (bots are already moving), and `apply_bot_state` plays a clip only
	# when the string changes. Seeded with "run", the body built as Idle by
	# `_play_idle` never got the first Running_A, so guests saw bots glide in
	# Idle forever. An empty seed lets the first real snapshot own the clip.
	_last_bot_animation = ""
	var synced_max_hp := float(info.get("max_hp", 0.0))
	_max_hp_synced = synced_max_hp > 0.0
	max_health = synced_max_hp if _max_hp_synced else _class_max_hp()
	var synced_hp := float(info.get("hp", 0.0))
	health = clampf(synced_hp if synced_hp > 0.0 else max_health, 0.0, max_health)
	attack_damage = maxf(float(info.get("attack_damage", 0.0)), 0.0)

	var spawn := Vector3(0.0, 0.76, 28.0 if team == 0 else -28.0)
	var spawn_rotation := 0.0
	var slot := int(info.get("slot", -1))
	var has_state := bool(info.get("has_state", false)) and info.get("position") is Vector3
	# Before the first state packet arrives, the server slot is the only
	# correct spot: the old fallback put every teammate on one line at
	# z = +-28 (and every guest bot at z = +-27.5), sometimes on the player.
	# A slot spawn is computed, never marked as has_state.
	if not has_state and slot >= 0 and game != null and is_instance_valid(game) and game.has_method("network_spot_for"):
		spawn = game.call("network_spot_for", team, slot)
		spawn_rotation = 0.0 if team == 0 else PI
	if has_state:
		spawn = info["position"]
		spawn_rotation = float(info.get("rotation", 0.0))
	_snap_to(spawn, spawn_rotation)

	_build_visual()
	# Same cheap fake shadow as HeroUnit, created before _collect_bush_meshes so
	# the bush fade covers it: one shared material from the static pool, direct
	# child of this node (unscaled, unlike the fitted model), hidden with the
	# body by _set_body_visible().
	_blob_shadow = HeroUnit.make_blob_shadow()
	add_child(_blob_shadow)
	_bush_meshes = _collect_bush_meshes(self)
	_build_name_label()
	_build_health_bar()
	# Warm-up bodies (peer ids 900000+) are not real peers and stay out of the
	# field log.
	if game != null and bool(game.get("network_play")) and peer_id < 900000:
		print("[NET] peer=%d class=%d name=%s model=%s" % [
			peer_id, hero_class, display_name,
			model_path if not model_path.is_empty() else "<placeholder>",
		])
	if not bool(info.get("alive", true)):
		apply_network_death()


func update_info(info: Dictionary) -> void:
	var raw_name := String(info.get("name", "")).strip_edges()
	if raw_name.is_empty():
		return
	var updated_name := _safe_display_name(
		raw_name, peer_id, is_bot or bool(info.get("bot", false)) or peer_id < 0
	)
	if not updated_name.is_empty() and updated_name != display_name:
		display_name = updated_name
		if _name_label != null and is_instance_valid(_name_label):
			_name_label.text = _name_tag_text()


## Identity upgrade for a body that already exists: the roster packet can arrive
## after the first state packet (no name) or after a stats packet (class 0), and
## previously only the nickname was applied. A class change rebuilds the model
## and the default weapon so a mage never keeps a warrior body.
func apply_identity(info: Dictionary) -> void:
	update_info(info)
	var team_changed := false
	if info.has("team"):
		var updated_team := clampi(int(info.get("team", team)), 0, 1)
		if updated_team != team:
			team = updated_team
			team_changed = true
			if _name_label != null and is_instance_valid(_name_label):
				_name_label.add_theme_color_override("font_color", _name_tag_color())
			_refresh_visibility()
	var skin_changed := false
	if team_changed:
		# The ids stay, but the slot the team wears can change (Light -> Dark).
		if _worn_skin_id() != _built_skin_id:
			skin_changed = true
	if info.has("skin_id"):
		var updated_skin := _catalogue_skin(int(info.get("skin_id", 0)))
		if updated_skin != skin_id:
			skin_id = updated_skin
			skin_changed = true
	if info.has("dark_skin_id"):
		var updated_dark := _catalogue_skin(int(info.get("dark_skin_id", 0)))
		if updated_dark != dark_skin_id:
			dark_skin_id = updated_dark
			skin_changed = true
	var gear_changed := false
	if info.has("weapon_id"):
		var updated_weapon := _catalogue_gear(int(info.get("weapon_id", 0)))
		if updated_weapon != weapon_id:
			weapon_id = updated_weapon
			gear_changed = true
	if info.has("shield_id"):
		var updated_shield := _catalogue_gear(int(info.get("shield_id", 0)))
		if updated_shield != shield_id:
			shield_id = updated_shield
			gear_changed = true
	if not info.has("class"):
		if skin_changed or gear_changed:
			_rebuild_visual()
		return
	var updated_class := clampi(int(info.get("class", -1)), -1, 2)
	if not bool(info.get("class_known", updated_class >= 0)):
		updated_class = -1
	if updated_class == hero_class:
		class_known = hero_class >= 0
		# Same class, new skin/gear: one rebuild is enough and it removes the
		# old Model holder before adding the new one, so the mesh count never
		# grows.
		if skin_changed or gear_changed:
			_rebuild_visual()
		return
	var previous_class := hero_class
	hero_class = updated_class
	class_known = hero_class >= 0
	if not _max_hp_synced:
		max_health = _class_max_hp()
		health = clampf(health, 0.0, max_health)
	_rebuild_visual()
	print("[NET] peer=%d class %d->%d name=%s model=%s" % [
		peer_id, previous_class, hero_class, display_name,
		model_path if not model_path.is_empty() else "<placeholder>",
	])
	_update_health_bar()


## Skin from a bot_states / bot_roster snapshot. The host already resolved the
## side, so the value is the worn skin; a human takeover packet replaces this
## body (and its two slots) wholesale. An unknown id falls back to the default
## body. A change rebuilds the body exactly once (the old Model holder and its
## weapons are removed from the tree before the new one is built).
func apply_skin(value: int) -> void:
	# Bot snapshots carry one already-resolved side id; store the effective id
	# exactly like the old single-slot contract (0 on Dark becomes the free
	# minion) so host migration and the bot probes keep reading a real id.
	var effective := SkinCatalog.effective_skin_id(_catalogue_skin(value), team, hero_class)
	if effective == skin_id and dark_skin_id == 0:
		return
	skin_id = effective
	dark_skin_id = 0
	if _model_root == null and _placeholder_body == null:
		# setup() has not built the body yet: it will read skin_id itself.
		return
	_rebuild_visual()
	if game != null and bool(game.get("network_play")) and peer_id < 900000:
		print("[NET] peer=%d skin=%d model=%s" % [
			peer_id, skin_id, model_path if not model_path.is_empty() else "<placeholder>",
		])


## Only catalogue ids are renderable. The side rule stays out of this helper:
## both slots are stored raw, and `_worn_skin_id()` picks one for the current
## team (a Light body on Light, the Dark slot on Dark, the class default when
## the slot is empty).
func _catalogue_skin(value: int) -> int:
	if value > 0 and SkinCatalog.get_item(value).is_empty():
		return 0
	return value


func _catalogue_gear(value: int) -> int:
	if value <= 0:
		return 0
	return value if not WeaponCatalog.get_item(value).is_empty() else 0


## The skin actually drawn: the slot for this team, passed through the same
## side rule the local HeroUnit uses. A legacy single id (old client/old server)
## still lands on the right body on both sides.
func _worn_skin_id() -> int:
	var chosen := skin_id
	if team == 1 and dark_skin_id > 0:
		chosen = dark_skin_id
	return SkinCatalog.effective_skin_id(chosen, team, hero_class)


## Public read for the results table and probes: the id this puppet renders.
func worn_skin_id() -> int:
	return _worn_skin_id()


func _class_max_hp() -> float:
	if not class_known or hero_class < 0 or hero_class >= CLASS_MAX_HP.size():
		return 1000.0
	return CLASS_MAX_HP[hero_class]


## Drops the current body (model or placeholder) and builds the one for the
## current class. The old nodes are removed immediately so they cannot be
## collected into the bush-fade list of the new model.
func _rebuild_visual() -> void:
	# Remove every body holder by name, not only the tracked one: a skin change
	# during host migration must never leave a second "Model" (and its weapons)
	# next to the new body. remove_child is immediate; queue_free alone would
	# keep the old meshes in the tree for the rest of the frame.
	_clear_gear()
	for child in get_children():
		if String(child.name) == "Model" or String(child.name) == "PlaceholderBody":
			remove_child(child)
			child.queue_free()
	_model_root = null
	_placeholder_body = null
	_animation_player = null
	model_path = ""
	_build_visual()
	_bush_meshes = _collect_bush_meshes(self)
	_refresh_visibility()


## Purchased gear lives outside the fitted model holder (it follows the hand
## bone in world space, exactly like HeroUnit), so it must be freed explicitly
## on every rebuild instead of riding the Model holder.
func _clear_gear() -> void:
	for entry in _gear_entries:
		var instance := entry.get("instance") as Node3D
		if instance != null and is_instance_valid(instance):
			# Remove now, not only queue_free: a fired node stays in the tree
			# until the frame ends and would show the old weapon for one frame.
			if instance.get_parent() != null:
				instance.get_parent().remove_child(instance)
			instance.queue_free()
	_gear_entries.clear()


## Display name for a remote entity. A human keeps his nickname; a bot is always
## shown with a battle callsign, because the server's roster can carry the name
## of the player whose slot the bot replaced ("БОТ Евгений Мартынов" was a live
## player's nickname on top of a bot). Mirrors game.gd::network_bot_name().
func _safe_display_name(raw: String, entity_id: int, for_bot: bool) -> String:
	var text := raw.strip_edges()
	if not for_bot:
		# Never invent "Игрок 0": a missing nickname means the roster packet has
		# not arrived yet. The label stays empty until it does (apply_identity).
		if text.is_empty():
			print("[NET] remote name missing peer=%d (waiting for roster)" % entity_id)
		return text
	if _is_bot_callsign(text):
		return text
	var seed_id := absi(entity_id) if entity_id != 0 else 1
	return "БОТ %04d" % (1000 + (seed_id * 1237) % 9000)


func _is_bot_callsign(name_text: String) -> bool:
	var parts := name_text.strip_edges().split(" ", false)
	if parts.size() != 2:
		return false
	var upper := String(parts[0]).to_upper()
	if upper != "БОТ" and upper != "BOT":
		return false
	var digits := String(parts[1])
	if digits.length() != 4:
		return false
	for index in digits.length():
		if digits[index] < "0" or digits[index] > "9":
			return false
	return true


func apply_stats(stats_max_hp: float, stats_hp: float, stats_attack_damage: float) -> void:
	if stats_max_hp > 0.0:
		max_health = stats_max_hp
		_max_hp_synced = true
	if not dead and stats_hp > 0.0:
		var applied := clampf(stats_hp, 0.0, max_health)
		var now := Time.get_ticks_msec()
		if applied > health and last_damage_msec > 0 and now - last_damage_msec < 600:
			# A state packet created just before the confirmed hit can arrive
			# after it. Hold the confirmed value briefly so the hit does not
			# visibly heal back; a real regen/heal after 600 ms still applies.
			applied = health
		elif applied < health and last_heal_msec > 0 and now - last_heal_msec < 600:
			# Mirror of the same race for heals: an older state packet must
			# not undo the +N that was just shown.
			applied = health
		health = applied
	attack_damage = maxf(stats_attack_damage, 0.0)
	_update_health_bar()


## Hard placement: the body is exactly at `position` and the buffer restarts
## from there. Used for the very first sample, a respawn and a gap too large to
## smooth (teleport). `reset_physics_interpolation()` tells the engine to drop
## the pose it was blending from, otherwise the next frame stretches from it.
func _snap_to(position: Vector3, rotation_y: float) -> void:
	global_position = position
	rotation.y = rotation_y
	target_position = position
	target_rotation = rotation_y
	_has_target = true
	_snaps.clear()
	_snaps.append({"t": _clock_t, "p": position, "r": rotation_y})
	_render_t = _clock_t - INTERP_DELAY
	reset_physics_interpolation()


## One sample for the playout buffer. The stamp is the frame clock, so two
## packets drained in the same frame (a state tick next to a cast pose) are
## separated by 1 ms and keep their order instead of being dropped.
func _push_snapshot(position: Vector3, rotation_y: float) -> void:
	if not _has_target or _snaps.is_empty():
		_snap_to(position, rotation_y)
		return
	var now := _clock_t
	var last: Dictionary = _snaps[_snaps.size() - 1]
	if now <= float(last["t"]):
		now = float(last["t"]) + 0.001
	# Teleport guard: a sample that moved farther than any hero can in the time
	# since the previous one is a real jump (respawn, host migration), not
	# motion, so it restarts the buffer. Sub-frame spacing is floored at 50 ms
	# so a state tick plus a cast pose in one frame cannot fake a jump.
	var sample_dt := maxf(now - float(last["t"]), 0.05)
	var last_p: Vector3 = last["p"]
	# SNAP_DISTANCE per 50 ms is 70 m/s: above any dash, so a state tick plus a
	# cast pose in one frame cannot fake a jump.
	if last_p.distance_to(position) > SNAP_DISTANCE * (sample_dt / 0.05):
		_snap_to(position, rotation_y)
		return
	_snaps.append({"t": now, "p": position, "r": rotation_y})
	target_position = position
	target_rotation = rotation_y
	while _snaps.size() > SNAP_BUFFER_MAX:
		_snaps.remove_at(0)


func apply_state(position: Vector3, rotation_y: float, animation := "") -> void:
	var previous := target_position
	var moved := previous.distance_to(position) if _has_target else 0.0
	_push_snapshot(position, rotation_y)
	var now := Time.get_ticks_msec()
	if now >= _attack_lock_msec:
		var wanted := String(animation).to_lower()
		if wanted == "idle" or wanted == "walk" or wanted == "run":
			# Humans now send their own locomotion clip in the state packet, and
			# it wins over the delta guess: two 12 Hz samples made a running ally
			# read as "walk" (or "idle" on a late packet) whenever the sample
			# spacing stretched.
			_last_state_msec = now
			if wanted != _move_anim:
				_move_anim = wanted
				if game != null and bool(game.get("shell_audit")):
					print("[RANIM] id=%d moved=%.2f anim=%s" % [peer_id, moved, wanted])
				_play_bot_animation(wanted)
			else:
				# The clip string did not change, but a one-shot (attack, death)
				# may have interrupted and ended it. Re-arm the loop instead of
				# leaving the puppet frozen in the last swing frame.
				_ensure_locomotion_playing()
		elif moved > 0.02:
			# Old server (no animation field) or a cast/attack clip, which is not
			# a locomotion state: keep the delta fallback so the puppet does not
			# slide in place between swings.
			_last_state_msec = now
			var desired := "run" if moved > 0.22 else "walk"
			if desired != _move_anim:
				_move_anim = desired
				if game != null and bool(game.get("shell_audit")):
					print("[RANIM] id=%d moved=%.2f anim=%s" % [peer_id, moved, desired])
				_play_bot_animation(desired)
		elif now - _last_state_msec > 220 and _move_anim != "idle":
			_move_anim = "idle"
			_play_bot_animation("idle")


func apply_bot_state(info: Dictionary) -> void:
	var now := Time.get_ticks_msec()
	# Both packet paths feed the same puppet, so they share one presence stamp:
	# the staleness checks in _ensure_locomotion_playing and _process read it.
	_last_state_msec = now
	# Skin first: a dead bot still has to respawn with the right body, and a
	# migration can change the id while it lies dead.
	if info.has("skin_id"):
		apply_skin(int(info.get("skin_id", 0)))
	var synced_max := maxf(float(info.get("max_hp", 0.0)), 0.0)
	if synced_max > 0.0:
		max_health = synced_max
		_max_hp_synced = true
	var synced_hp := maxf(float(info.get("hp", 0.0)), 0.0)
	if max_health > 0.0:
		synced_hp = clampf(synced_hp, 0.0, max_health)
	if CombatProfiler.enabled and absf(synced_hp - health) > 1.0:
		print("[BOTHP] id=%d snapshot=%.0f/%.0f current=%.0f/%.0f" % [peer_id, synced_hp, max_health, health, max_health])
	if synced_hp > health and Time.get_ticks_msec() - last_damage_msec < 600:
		# The host sends snapshots at 12 Hz. A snapshot created just before
		# the host applied our confirmed hit can arrive after the damage and
		# raise the bar again. Hold the confirmed damage briefly so the hit
		# is visible; real heals after 600 ms still apply.
		synced_hp = health
	attack_damage = maxf(float(info.get("attack_damage", attack_damage)), 0.0)
	var alive := bool(info.get("alive", synced_hp > 0.0))
	var position: Vector3 = info.get("position", target_position)
	var rotation_y := float(info.get("rotation", target_rotation))
	if not alive:
		health = 0.0
		if not dead:
			apply_network_death()
		_update_health_bar()
		return
	if dead:
		apply_network_respawn(position, rotation_y)
	health = synced_hp if synced_hp > 0.0 else max_health
	# Offset from the previous snapshot, measured before the buffer takes this
	# one. A repeating "run" label with no offset means the sender stopped.
	var moved := target_position.distance_to(position) if _has_target else 0.0
	if moved > 0.02:
		_bot_still_since_msec = 0
	elif _bot_still_since_msec == 0:
		_bot_still_since_msec = now
	_push_snapshot(position, rotation_y)
	_update_health_bar()
	var animation := String(info.get("animation", ""))
	var run_in_place := animation == "run" and _bot_still_since_msec != 0 \
		and now - _bot_still_since_msec >= RUN_IN_PLACE_MSEC
	if run_in_place:
		# The label says "run" but the body has not moved a millimetre for
		# RUN_IN_PLACE_MSEC: the clip has nowhere to travel, so stop the loop
		# instead of letting the puppet sprint on the spot. _last_bot_animation
		# stays "run" so the label is applied again the moment motion returns.
		if _move_anim != "idle":
			_move_anim = "idle"
			_play_bot_animation("idle")
	elif animation != _last_bot_animation:
		_last_bot_animation = animation
		_play_bot_animation(animation)
	elif _move_anim == "idle" and (animation == "run" or animation == "walk"):
		# Motion came back after the idle override above: re-arm the labelled
		# clip even though the string did not change.
		_move_anim = animation
		_play_bot_animation(animation)
	else:
		# Repeated identical snapshots still have to re-arm the locomotion when
		# a one-shot (swing, cast) ended on this puppet. The call is a no-op
		# while a clip is playing, so it never restarts a walk cycle.
		_ensure_locomotion_playing()
	apply_crit_buff_until(float(info.get("crit", 0.0)))


func _resolve_remote_anim(wanted: String) -> String:
	# Exact clip first. The old substring search for "idle" matched
	# `2H_Melee_Idle` (it sorts before `Idle`), so remote heroes stood in the
	# two-handed melee stance instead of the plain `Idle`.
	if _animation_player == null or wanted.is_empty():
		return ""
	if _animation_player.has_animation(wanted):
		return wanted
	match wanted:
		"idle":
			for candidate in ["Idle", "Idle_A"]:
				if _animation_player.has_animation(candidate):
					return candidate
		"walk":
			if _animation_player.has_animation("Walking_A"):
				return "Walking_A"
		"run":
			if _animation_player.has_animation("Running_A"):
				return "Running_A"
	for animation_name in _animation_player.get_animation_list():
		var lower := String(animation_name).to_lower()
		if lower == wanted.to_lower() or lower.contains(wanted.to_lower()):
			return String(animation_name)
	return ""


func _play_bot_animation(anim_name: String) -> void:
	if anim_name.is_empty() or dead:
		return
	if anim_name == "attack":
		# Bot snapshots do not carry an attack packet; this state is the swing
		# signal guests get. `auto` selects the class swing sound and marks the
		# swing as heard so the later damage echo cannot double it.
		play_attack("auto")
		return
	if anim_name == "cast":
		# Bot casts are silent on the simulating host too (abilities are not
		# played for non-player HeroUnits), so keep the clip but add no
		# guest-only sound. Human casts arrive through the attack packet.
		play_attack("cast", true)
		return
	if _animation_player == null:
		if game != null and bool(game.get("shell_audit")):
			print("[RANIM] no-player id=%d anim=%s" % [peer_id, anim_name])
		return
	var wanted := anim_name.to_lower()
	var target := _resolve_remote_anim(wanted)
	if target.is_empty():
		target = _resolve_remote_anim("idle")
	if target.is_empty():
		return
	if wanted in ["idle", "run", "walk"]:
		# Locomotion is the state `_ensure_locomotion_playing()` re-arms after a
		# one-shot, so remember it for every caller (bot snapshots and human
		# state packets alike).
		_move_anim = wanted
	var wanted_loop := Animation.LOOP_LINEAR if wanted in ["idle", "run", "walk"] else Animation.LOOP_NONE
	var anim := _animation_player.get_animation(target)
	if anim != null and anim.loop_mode != wanted_loop:
		# The clip lives in the shared preloaded library, so this write is seen
		# by every body of the rig. It is the mode this playback needs and the
		# value every body asks for, which is why it is safe here - unlike the
		# removed warm-up `LOOP_NONE` on `Running_A`.
		anim.loop_mode = wanted_loop
	if _animation_player.current_animation == target and _animation_player.is_playing():
		# Already in this clip: playing it again would seek back to frame 0 and
		# jerk the puppet mid-stride. This is the common case for the repeated
		# "run"/"idle" snapshots after a body rebuild.
		return
	_animation_player.play(target)
	if game != null and bool(game.get("shell_audit")):
		print("[RANIM] id=%d anim=%s clip=%s" % [peer_id, anim_name, target])


## Safety net for the puppet's locomotion. A one-shot clip (attack, cast) ends
## on its own: `AnimationPlayer.is_playing()` goes false and nothing re-issued
## the move clip, because the state/bot snapshot string did not change. The body
## then stood frozen in the last swing frame until the entity happened to send a
## different animation string. Re-arm the remembered locomotion clip as soon as
## no clip owns the puppet, never mid-swing.
func _ensure_locomotion_playing() -> void:
	if dead or death_anim_active:
		return
	if _animation_player == null or not is_instance_valid(_animation_player):
		return
	if Time.get_ticks_msec() < _attack_lock_msec:
		return
	if _animation_player.is_playing():
		return
	var wanted := _move_anim if not _move_anim.is_empty() else "idle"
	# A silent sender must not be re-armed onto the clip it last sent: with no
	# new samples the run/walk loop would restart forever while the body stands
	# still. Idle is the only honest clip for a link that stopped talking.
	if wanted != "idle" and _last_state_msec > 0 \
			and Time.get_ticks_msec() - _last_state_msec > STILL_TIMEOUT_MSEC:
		wanted = "idle"
	_play_bot_animation(wanted)


## One frame per combat clip on a warm puppet. The warm pass only ever draws
## idle, so attack / shot / run / death were evaluated for the first time in the
## fight. No sound and no cast VFX: this is a pipeline warm, not a cast.
func warm_combat_clips() -> void:
	if _animation_player == null or not is_instance_valid(_animation_player):
		return
	var wanted: Array[String] = []
	match hero_class:
		HeroUnit.Cls.MAGE:
			wanted = ["Spellcast_Shoot"]
		HeroUnit.Cls.FAIRY:
			wanted = ["1H_Ranged_Shoot"]
		_:
			wanted = ["1H_Melee_Attack_Chop"]
	wanted.append("Running_A")
	wanted.append("Death_A")
	for want in wanted:
		var target := _resolve_remote_anim(want)
		if target.is_empty():
			continue
		# No loop_mode write: the AnimationPlayer plays from the preloaded shared
		# library (`kaykit_shared.res` / `kaykit_ranger.res`), so LOOP_NONE on
		# `Running_A` hit every puppet of that rig at once and only the last
		# warmed body still ran. `_play_bot_animation()` sets the loop mode it
		# needs when it plays the clip.
		_animation_player.play(target)
		await get_tree().process_frame
	_play_bot_animation("idle")


func _process(delta: float) -> void:
	_clock_t += delta
	_update_gear_transforms()
	_update_blessing(delta)
	_update_crit_buff(delta)
	if bush_reveal_timer > 0.0:
		bush_reveal_timer = maxf(0.0, bush_reveal_timer - delta)
		if bush_reveal_timer <= 0.0:
			_refresh_bush_visuals()
	_name_refresh_timer -= delta
	if _name_refresh_timer <= 0.0:
		_name_refresh_timer = NAME_REFRESH_INTERVAL
		_refresh_visibility()
	# Per-frame insurance against a puppet stuck on an ended one-shot: the walk
	# and run loops must survive an attack / cast / death packet that came with
	# no follow-up locomotion string.
	_ensure_locomotion_playing()
	# A puppet has no local velocity: when the sender goes quiet the label never
	# changes again and a run/walk loop would spin on the spot forever. Time the
	# silence here, like the human path's missing-tick timeout, but never cut a
	# swing that is still playing.
	if not dead and not death_anim_active and _last_state_msec > 0 \
			and _move_anim != "" and _move_anim != "idle" \
			and Time.get_ticks_msec() >= _attack_lock_msec \
			and Time.get_ticks_msec() - _last_state_msec > STILL_TIMEOUT_MSEC:
		_move_anim = "idle"
		_play_bot_animation("idle")
	if dead or not _has_target:
		return
	_update_remote_motion(delta)


## Play the snapshot buffer INTERP_DELAY behind the newest sample. Two real
## samples bracket the playout point, so the body moves at the sender's real
## speed instead of chasing a target with an exponential tail; a late link
## extrapolates on the last segment (bounded) and then holds; a gap too large to
## be motion is a snap.
func _update_remote_motion(delta: float) -> void:
	if _snaps.is_empty():
		return
	var newest: Dictionary = _snaps[_snaps.size() - 1]
	if _clock_t - float(newest["t"]) > STALE_SNAPSHOT_SEC:
		# The link stalled: no sample for half a second. Do not carry the last
		# segment any further (a bounded guess still slides the doll along a
		# path nobody sent); glide back onto the last real sample and put the
		# clip to idle so the loop cannot run on the spot.
		if _move_anim != "idle" and Time.get_ticks_msec() >= _attack_lock_msec:
			_move_anim = "idle"
			_play_bot_animation("idle")
		var newest_p: Vector3 = newest["p"]
		var newest_r: float = newest["r"]
		if newest_p.distance_to(global_position) > FAR_SNAP_DISTANCE:
			_snap_to(newest_p, newest_r)
			return
		global_position = global_position.move_toward(newest_p, MAX_CATCHUP_SPEED * delta)
		var stale_turn := wrapf(newest_r - rotation.y, -PI, PI)
		rotation.y += clampf(stale_turn, -MAX_TURN_RATE * delta, MAX_TURN_RATE * delta)
		return
	_render_t = _clock_t - INTERP_DELAY
	var count := _snaps.size()
	var first: Dictionary = _snaps[0]
	var first_p: Vector3 = first["p"]
	var want_p: Vector3
	var want_r: float
	if _render_t <= float(first["t"]) or count < 2:
		want_p = first_p
		want_r = float(first["r"])
	else:
		# s0 = newest sample at or before the playout point.
		var idx := count - 1
		while idx > 0 and float(_snaps[idx]["t"]) > _render_t:
			idx -= 1
		var s0: Dictionary = _snaps[idx]
		var s0_p: Vector3 = s0["p"]
		if idx + 1 < count:
			var s1: Dictionary = _snaps[idx + 1]
			var s1_p: Vector3 = s1["p"]
			var span := maxf(float(s1["t"]) - float(s0["t"]), 0.001)
			var alpha := clampf((_render_t - float(s0["t"])) / span, 0.0, 1.0)
			want_p = s0_p.lerp(s1_p, alpha)
			want_r = lerp_angle(float(s0["r"]), float(s1["r"]), alpha)
		else:
			# Every sample is older than the playout point: the link stalled.
			# Carry the last segment for at most EXTRAP_MAX, then hold the last
			# real sample rather than inventing a longer path.
			var s_prev: Dictionary = _snaps[idx - 1]
			var s_prev_p: Vector3 = s_prev["p"]
			var span := maxf(float(s0["t"]) - float(s_prev["t"]), 0.001)
			var ahead := clampf(_render_t - float(s0["t"]), 0.0, EXTRAP_MAX)
			var velocity := (s0_p - s_prev_p) / span
			want_p = s0_p + velocity * ahead
			want_r = float(s0["r"])
	var gap := want_p.distance_to(global_position)
	if gap > FAR_SNAP_DISTANCE:
		_snap_to(want_p, want_r)
		return
	global_position = global_position.move_toward(want_p, MAX_CATCHUP_SPEED * delta)
	var turn := wrapf(want_r - rotation.y, -PI, PI)
	var turn_limit := MAX_TURN_RATE * delta
	rotation.y += clampf(turn, -turn_limit, turn_limit)
	# Keep a second of history (enough for one interpolation window) and drop
	# anything older, so the buffer cannot grow without bound.
	while _snaps.size() > 2 and float(_snaps[0]["t"]) < _render_t - 1.0:
		_snaps.remove_at(0)


func set_bush_presence(zone: Area3D, inside: bool) -> void:
	if zone == null:
		if bush_zones.is_empty():
			return
		bush_zones.clear()
	elif inside:
		if bush_zones.has(zone):
			return
		bush_zones.append(zone)
	else:
		if not bush_zones.has(zone):
			return
		bush_zones.erase(zone)
	in_bush = not bush_zones.is_empty()
	_refresh_bush_visuals()


func set_bush_hidden(hidden: bool) -> void:
	if bush_hidden == hidden:
		return
	bush_hidden = hidden
	_refresh_bush_visuals()


func is_bush_concealed() -> bool:
	# Same rules as HeroUnit._is_bush_stealthed(): a hit or a cast reveals for
	# three seconds, the shard carrier is always visible, and an enemy within
	# 2 m sees through the leaves.
	if dead or not in_bush or bush_reveal_timer > 0.0 or carrying:
		return false
	if game != null and game.has_method("enemy_within"):
		if bool(game.call("enemy_within", global_position, team, HeroUnit.BUSH_PROXIMITY_REVEAL)):
			return false
	return true


func _break_bush_stealth() -> void:
	if not in_bush:
		return
	bush_reveal_timer = BUSH_REVEAL_DURATION
	_refresh_bush_visuals()


func _refresh_bush_visuals() -> void:
	var hidden_now := bush_hidden and in_bush and bush_reveal_timer <= 0.0 and not dead
	if hidden_now == _bush_visual_hidden:
		return
	_bush_visual_hidden = hidden_now
	for mesh_instance in _bush_meshes:
		if mesh_instance != null and is_instance_valid(mesh_instance):
			mesh_instance.transparency = 0.5 if hidden_now else 0.0
	# Never touch the 3D quad here: it stays hidden for good. The 2D bar is a
	# child of the nickname, so this update hides/shows both at once.
	_refresh_visibility()


func _collect_bush_meshes(root: Node) -> Array[MeshInstance3D]:
	var found: Array[MeshInstance3D] = []
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var current: Node = stack.pop_back()
		if current is MeshInstance3D and current != _health_back and current != _health_fill:
			found.append(current as MeshInstance3D)
		for child in current.get_children():
			stack.append(child)
	return found


func _build_visual() -> void:
	_built_skin_id = _worn_skin_id()
	var model := _load_model()
	if model == null:
		_build_placeholder()
		return
	var holder := Node3D.new()
	holder.name = "Model"
	add_child(holder)
	holder.add_child(model)
	_model_root = holder
	_fit_model(holder)
	# After the fit: the hand-bone transform includes the body scale, exactly
	# like the local HeroUnit, so the purchased prop matches on every rig.
	_configure_gear(model)
	_play_idle(holder)


func _configure_gear(model: Node) -> void:
	# The rig ships every weapon mesh visible. Remote heroes must show only
	# the class default, otherwise the archer runs with daggers + crossbow.
	# A bot in a skin shows the skin's own gear instead (the skeleton warrior
	# keeps its blade + shield, the rogue its crossbow).
	var worn_skin := _worn_skin_id()
	var selected: Array = HeroUnit.GEAR_DEFAULT.get(hero_class, [])
	var skin := SkinCatalog.get_item(worn_skin) if worn_skin > 0 else {}
	if not skin.is_empty():
		selected = SkinCatalog.gear_for(worn_skin, hero_class)
	# Purchased gear follows the local hero's contract: only an item authored
	# for the worn skin is drawn, and a two-handed weapon leaves no shield arm.
	var weapon_item := WeaponCatalog.get_item(weapon_id)
	var weapon_fits := (
		not weapon_item.is_empty()
		and String(weapon_item.get("kind", "weapon")) == "weapon"
		and WeaponCatalog.fits_skin(weapon_id, worn_skin)
	)
	var shield_item := WeaponCatalog.get_item(shield_id)
	var shield_fits := (
		not shield_item.is_empty()
		and String(shield_item.get("kind", "")) == "shield"
		and WeaponCatalog.fits_skin(shield_id, worn_skin)
	)
	var two_handed := weapon_fits and bool(weapon_item.get("two_handed", false))
	if two_handed:
		shield_fits = false
	var shown_weapon := false
	var shown_shield := false
	for child in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		var mesh_name := String(mesh.name)
		if not mesh_name in HeroUnit.GEAR_NAMES:
			continue
		var shown := mesh_name in selected
		var is_weapon_mesh := HeroUnit.is_held_weapon_slot(mesh_name)
		var is_shield_mesh := mesh_name.ends_with("_Shield")
		if weapon_fits and is_weapon_mesh:
			shown = false
		if (shield_fits or two_handed) and is_shield_mesh:
			shown = false
		mesh.visible = shown
		if shown and is_weapon_mesh:
			shown_weapon = true
		if shown and is_shield_mesh:
			shown_shield = true
	var skeleton := HeroUnit.find_skeleton(model)
	if skeleton == null:
		return
	if weapon_fits:
		var weapon_entry := HeroUnit.attach_catalogue_gear(self, skeleton, weapon_id, true)
		if not weapon_entry.is_empty():
			_gear_entries.append(weapon_entry)
	if shield_fits:
		var shield_entry := HeroUnit.attach_catalogue_gear(self, skeleton, shield_id, false)
		if not shield_entry.is_empty():
			_gear_entries.append(shield_entry)
	# A rig scene exported without its hand meshes left the skeletons and the
	# Ranger empty-handed on the guest's screen (the host rebuilt them from the
	# catalogue, the puppet never did). Rebuild the worn skin's own gear exactly
	# like HeroUnit (hero.gd SKIN_FALLBACK_GEAR): each slot only when neither a
	# purchase nor the rig itself already fills it, weapon first, then a shield
	# unless that weapon is two-handed.
	var fallback: Array = HeroUnit.SKIN_FALLBACK_GEAR.get(worn_skin, [])
	if fallback.is_empty():
		return
	var fallback_weapon := int(fallback[0])
	var fallback_shield := int(fallback[1]) if fallback.size() > 1 else 0
	if not weapon_fits and not shown_weapon and fallback_weapon > 0:
		var fallback_entry := HeroUnit.attach_catalogue_gear(
			self, skeleton, fallback_weapon, true
		)
		if not fallback_entry.is_empty():
			_gear_entries.append(fallback_entry)
			if bool(WeaponCatalog.get_item(fallback_weapon).get("two_handed", false)):
				fallback_shield = 0
	if not shield_fits and not shown_shield and not two_handed and fallback_shield > 0:
		var fallback_shield_entry := HeroUnit.attach_catalogue_gear(
			self, skeleton, fallback_shield, false
		)
		if not fallback_shield_entry.is_empty():
			_gear_entries.append(fallback_shield_entry)


## Per-frame hand-bone follow for the purchased props (same math as HeroUnit).
func _update_gear_transforms() -> void:
	for entry in _gear_entries:
		HeroUnit.apply_gear_transform(entry)


func _load_model() -> Node3D:
	if not class_known or hero_class < 0 or hero_class >= MODEL_DIRS.size():
		# Unknown class: no warrior model. The neutral placeholder is shown
		# until the roster packet names the real class.
		model_path = ""
		return null
	var scene_path := ""
	var worn_skin := _worn_skin_id()
	var skin := SkinCatalog.get_item(worn_skin) if worn_skin > 0 else {}
	if not skin.is_empty():
		scene_path = String(skin.get("model", ""))
	if scene_path.is_empty():
		var folder: String = MODEL_DIRS[hero_class]
		# Exported builds remap .tscn to .scn + .tscn.remap, so scan-free
		# explicit path first and only fall back to a directory listing.
		scene_path = folder + "/character.tscn"
		if not ResourceLoader.exists(scene_path):
			scene_path = _find_model_scene(folder)
	if scene_path.is_empty():
		return null
	var packed := load(scene_path) as PackedScene
	if packed == null:
		return null
	model_path = scene_path
	return packed.instantiate() as Node3D


func _find_model_scene(folder: String) -> String:
	var directory := DirAccess.open(folder)
	if directory == null:
		return ""
	var files := directory.get_files()
	for suffix in [".tscn", ".scn", ".tscn.remap"]:
		for file in files:
			if file.to_lower().contains("character") and file.to_lower().ends_with(suffix):
				return folder + "/" + file.trim_suffix(".remap")
	for suffix in [".tscn", ".scn", ".tscn.remap"]:
		for file in files:
			if file.to_lower().ends_with(suffix):
				return folder + "/" + file.trim_suffix(".remap")
	for file in files:
		if file.to_lower().ends_with(".glb"):
			return folder + "/" + file
	return ""


func _fit_model(holder: Node3D) -> void:
	# Exactly the local hero's rule (HeroUnit.fit_body_holder): the puppet a
	# guest renders must be the same size as the body its owner sees, or a
	# skeleton looks like a different character on someone else's screen.
	HeroUnit.fit_body_holder(holder)


func _play_idle(holder: Node3D) -> void:
	_animation_player = _find_animation_player(holder)
	if _animation_player == null:
		return
	# Exact `Idle` through the shared resolver: the old loop picked
	# `2H_Melee_Idle` first and remote heroes stood in a melee stance.
	_move_anim = "idle"
	_play_bot_animation("idle")
	# A freshly built or respawned body starts on Idle. Forget the last network
	# animation so the next snapshot ("run"/"walk") is applied instead of being
	# swallowed as "no change" (that kept respawned bots in Idle for good).
	_last_bot_animation = ""


func _find_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for child in node.get_children():
		var found := _find_animation_player(child)
		if found != null:
			return found
	return null


func _build_placeholder() -> void:
	var body := MeshInstance3D.new()
	body.name = "PlaceholderBody"
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.42
	capsule.height = 1.6
	body.mesh = capsule
	body.position = Vector3(0.0, 0.9, 0.0)
	var material := StandardMaterial3D.new()
	material.albedo_color = CLASS_COLORS[hero_class] if class_known else Color(0.72, 0.72, 0.78)
	body.material_override = material
	add_child(body)
	_placeholder_body = body


func _build_name_label() -> void:
	# Screen-space nickname above the head: 2D canvas text stays sharp while
	# the 3D scene is rendered at 0.5 scale on low quality. The HP bar is a child
	# of this label (WorldNameLayer.NameTag), so the two can never separate.
	var name_camera: Camera3D = null
	if game != null and is_instance_valid(game):
		name_camera = game.get("camera") as Camera3D
	_name_label = WorldNameLayer.create_label(self, HeroUnit.NAME_TAG_HEIGHT, name_camera)
	_name_label.name = "NameLabel"
	_name_label.text = _name_tag_text()
	_name_label.add_theme_color_override("font_color", _name_tag_color())
	_update_health_bar()


func _name_tag_text() -> String:
	# Боты подписаны как «БОТ <номер>»; имя приходит с сервера в info["name"].
	# Готовый префикс не дублируем.
	var text := display_name.strip_edges()
	if text.is_empty():
		return ""
	if not is_bot:
		return text
	var upper := text.to_upper()
	if upper.begins_with("БОТ") or upper.begins_with("BOT"):
		return text
	return "БОТ %s" % text


func _set_name_visible(shown: bool) -> void:
	if _name_label != null and is_instance_valid(_name_label):
		_name_label.visible = shown
		if _name_label.has_method("set_health_visible"):
			# The bar is a child of the label and also hides in the bush/death
			# cases, so a later show/hide keeps both in the same state.
			_name_label.call("set_health_visible", shown and not dead)


## Hides the body, the nickname and the HP bar when the local team cannot see
## this player (10 m rule, bushes, line of sight), driven by game.gd like
## HeroUnit.set_occluded_from_player(). Death and bush fades keep priority.
func set_occluded_from_player(occluded: bool) -> void:
	if occluded_from_player == occluded:
		return
	occluded_from_player = occluded
	_refresh_visibility()


func is_within_view_distance(observer: Node3D, view_radius: float) -> bool:
	if observer == null or not is_instance_valid(observer):
		return false
	var offset := Vector2(global_position.x - observer.global_position.x, global_position.z - observer.global_position.z)
	return offset.length_squared() <= view_radius * view_radius


## Same contract as HeroUnit.is_hidden_from(): the shard carrier is the match
## objective and always visible, a teammate never counts as hidden, and an
## observer standing in the same bush sees through the leaves.
func is_hidden_from(observer: Node3D) -> bool:
	if carrying or observer == null or not is_instance_valid(observer):
		return false
	if not _is_bush_concealed_now():
		return false
	var observer_team: Variant = observer.get("team")
	if observer_team != null and int(observer_team) == team:
		return false
	var observer_zones: Variant = observer.get("bush_zones")
	if observer_zones is Array:
		var zones: Array = observer_zones
		for zone in bush_zones:
			if zones.has(zone):
				return false
	return true


func _is_bush_concealed_now() -> bool:
	# The bush state itself is computed by game.gd (RemotePlayer has no physics
	# body); this is the same test the visuals use, minus carrying/dead guards
	# that the caller already applied.
	return bush_hidden and in_bush and bush_reveal_timer <= 0.0 and not dead


## Single source of what the local player sees, mirroring
## HeroUnit._update_name_visibility(): death and distance occlusion hide the
## body; death, bushes and occlusion hide the nickname/HP bar; an enemy
## nickname also needs a living local-team member within NAME_VIEW_DISTANCE.
func _refresh_visibility() -> void:
	# A warm body (peer 900000+) is drawn once behind the class-select panel so
	# the first real remote player does not link its model, name tag and HP bar
	# programs in the middle of a fight. The fog rule below would hide the tag of
	# an enemy warm body (no ally within 10 m at y=-100), so the warm must skip it.
	var warm_body := peer_id >= 900000
	# Until the match is live a warm body's 2D nickname and HP bar must stay
	# hidden: they live in the shared CanvasLayer, so a warm draw on a real spawn
	# point made them flash during the countdown, and the warm id also skips the
	# "ally within 10 m" fog rule below. The 3D body itself keeps its normal
	# visibility: the warm camera has to draw it or its programs stay cold. The
	# player never sees it because game.gd puts every warm visual on the
	# warm-only render layer, which the main camera does not cull. Real remote
	# players (peer ids from the server) are never warm and keep the normal rules.
	var warm_hidden := warm_body and game != null and is_instance_valid(game) \
			and String(game.get("state")) != "live"
	# A dead puppet keeps its body only while Death_A plays (death_anim_active)
	# and only if it was on screen when it died; afterwards the corpse is hidden.
	var show_death := death_anim_active and death_body_visible
	var body_shown := (not dead or show_death) and not occluded_from_player
	_set_body_visible(body_shown)
	var name_shown := body_shown and not dead and not _bush_visual_hidden and not warm_hidden
	if name_shown and not warm_body and not _is_ally() and not _has_ally_within_view():
		name_shown = false
	_set_name_visible(name_shown)
	_update_health_bar()


func _set_body_visible(shown: bool) -> void:
	if _model_root != null and is_instance_valid(_model_root):
		_model_root.visible = shown
	elif _placeholder_body != null and is_instance_valid(_placeholder_body):
		_placeholder_body.visible = shown
	# Purchased gear is a sibling of the model (it follows the hand bone in
	# world space), so fog/bush/occlusion has to hide it explicitly or a
	# concealed enemy would keep a floating sword.
	for entry in _gear_entries:
		var instance := entry.get("instance") as Node3D
		if instance != null and is_instance_valid(instance):
			instance.visible = shown
	# The blob is a sibling of the model (unscaled by _fit_model), so fog/bush
	# occlusion has to hide it exactly like the body, or a concealed enemy
	# would keep a floating dark spot on the floor.
	if _blob_shadow != null and is_instance_valid(_blob_shadow):
		_blob_shadow.visible = shown
	# The blessing rune is a sibling of the model, so fog/bush occlusion has to
	# hide it explicitly or a concealed ally would glow through the leaves. It
	# also stays hidden while no blessing is active (the node is kept, not
	# rebuilt, see _update_blessing).
	if _blessing_ring != null and is_instance_valid(_blessing_ring):
		_blessing_ring.visible = shown and blessing_timer > 0.0
	# Same rule for the crit buff ring.
	if _crit_buff_ring != null and is_instance_valid(_crit_buff_ring):
		_crit_buff_ring.visible = shown and crit_buff_timer > 0.0


func _has_ally_within_view() -> bool:
	if game == null or not is_instance_valid(game):
		return false
	var player_node := game.get("player") as Node3D
	if player_node == null or not is_instance_valid(player_node):
		return false
	var local_team := int(player_node.get("team"))
	var origin := global_position
	var heroes: Variant = game.get("heroes")
	if heroes is Array:
		var hero_list: Array = heroes
		for other in hero_list:
			if _is_vision_ally(other, local_team, origin):
				return true
	var remotes: Variant = game.get("remote_players")
	if remotes is Dictionary:
		var remote_map: Dictionary = remotes
		for other in remote_map.values():
			if _is_vision_ally(other, local_team, origin):
				return true
	return false


func _is_vision_ally(other: Variant, local_team: int, origin: Vector3) -> bool:
	if other == null or not is_instance_valid(other) or other == self:
		return false
	var other_node := other as Node3D
	if other_node == null:
		return false
	if int(other.get("team")) != local_team or bool(other.get("dead")):
		return false
	var dx := other_node.global_position.x - origin.x
	var dz := other_node.global_position.z - origin.z
	return dx * dx + dz * dz <= NAME_VIEW_DISTANCE * NAME_VIEW_DISTANCE


func _is_ally() -> bool:
	if game != null and is_instance_valid(game) and game.player != null and is_instance_valid(game.player):
		return team == int(game.player.team)
	return team == int(NetworkManager.assigned_team)


## Same source as the nickname colour: ally/self green, enemy red.
func _name_tag_color() -> Color:
	return HeroUnit.NAME_COLOR_ALLY if _is_ally() else HeroUnit.NAME_COLOR_ENEMY


func _build_health_bar() -> void:
	# Hidden 3D compatibility quad: older probes and bush checks read
	# _health_back/_health_fill, so the node stays, but the visible bar is 2D.
	_health_back = HEALTH_BAR_3D.create(HEALTH_BAR_WIDTH, 0.16, HeroUnit.HEALTH_FILL_COLOR, 2.55)
	_health_back.name = "HealthBar3D"
	add_child(_health_back)
	_health_fill = _health_back
	_health_back.visible = false
	_update_health_bar()


func _is_under_base_shield() -> bool:
	var base_z := HeroUnit.BASE_POSITION_Z if team == 0 else -HeroUnit.BASE_POSITION_Z
	return Vector2(global_position.x, global_position.z - base_z).length() <= HeroUnit.BASE_SHIELD_RADIUS


func _update_health_bar() -> void:
	var ratio := clampf(health / max_health, 0.0, 1.0) if max_health > 0.0 else 0.0
	if _health_back != null and is_instance_valid(_health_back):
		HEALTH_BAR_3D.set_fill(_health_back, ratio)
		_health_back.visible = false
	if _health_fill != null and is_instance_valid(_health_fill) and _health_fill != _health_back:
		_health_fill.visible = false
	if _name_label != null and is_instance_valid(_name_label) and _name_label.has_method("set_health"):
		_name_label.call("set_health", ratio, _name_tag_color())
		# Same contract as HeroUnit._refresh_name_health_bar(): the bar lives in
		# the nickname, so it is drawn exactly while the nickname is drawn.
		_name_label.call("set_health_visible", _name_label.visible and not dead)


func take_damage(amount: float, source: Node = null, _damage_type := "physical", skill := "auto", is_crit := false) -> void:
	if dead:
		return
	if _is_under_base_shield():
		# Same hard rule as the server: a defender on their own base cannot be
		# hit, so the intent would only be denied.
		return
	if amount > 0.0:
		_break_bush_stealth()
	if source is HeroUnit and game != null and bool(game.get("network_play")):
		var source_id := int(source.get("network_id"))
		if source_id == 0 and bool(source.get("is_player")):
			source_id = NetworkManager.local_peer_id
		# Same contract as HeroUnit: the intent carries the final hit, so the
		# outgoing multiplier and the crit flag must be included.
		var intent_damage := amount * HeroUnit.HERO_OUTGOING_DAMAGE_MULTIPLIER
		if CombatProfiler.enabled:
			print("[HIT] remote id=%d amount=%.0f skill=%s source=%d" % [peer_id, intent_damage, skill, source_id])
		NetworkManager.send_attack_intent(peer_id, skill, source_id, intent_damage, is_crit)
		return
	var applied := minf(maxf(amount, 0.0), health)
	health = maxf(0.0, health - maxf(amount, 0.0))
	_update_health_bar()
	if game != null and game.has_method("damage_number"):
		game.call("damage_number", global_position + Vector3(0.0, 2.0, 0.0), applied, team)


func apply_network_damage(amount: float, show_number := true, is_crit := false) -> bool:
	if dead:
		return false
	if amount > 0.0:
		_break_bush_stealth()
	last_damage_msec = Time.get_ticks_msec()
	health = maxf(0.0, health - maxf(amount, 0.0))
	_update_health_bar()
	if show_number and game != null and game.has_method("damage_number"):
		game.call("damage_number", global_position + Vector3(0.0, 2.0, 0.0), amount, team, false, is_crit)
	if health <= 0.0:
		apply_network_death()
		return true
	return false


func receive_heal(amount: float, source: Node = null) -> void:
	if dead:
		return
	var applied := minf(maxf(amount, 0.0), max_health - health)
	if applied <= 0.0:
		return
	last_heal_msec = Time.get_ticks_msec()
	health = minf(max_health, health + applied)
	_update_health_bar()
	if game != null and game.has_method("heal_number"):
		game.call("heal_number", global_position + Vector3(0.0, 2.0, 0.0), applied)
	if source is HeroUnit and game != null and bool(game.get("network_play")):
		NetworkManager.send_heal(peer_id, applied)


func apply_network_heal(amount: float) -> void:
	if dead:
		return
	var applied := minf(maxf(amount, 0.0), max_health - health)
	if applied <= 0.0:
		return
	last_heal_msec = Time.get_ticks_msec()
	health = minf(max_health, health + applied)
	_update_health_bar()
	if game != null and game.has_method("heal_number"):
		game.call("heal_number", global_position + Vector3(0.0, 2.0, 0.0), applied)


func apply_network_death() -> void:
	if dead:
		return
	dead = true
	match_deaths += 1
	health = 0.0
	# A guest only sees the server death packet for a hero it does not
	# simulate; the owner heard its own on_hero_died. Same death_soft_thud,
	# no extra asset.
	if game != null and game.has_method("play_net_sfx"):
		game.call("play_net_sfx", "death", -3.0, peer_id, 0, "death")
	_update_health_bar()
	_set_name_visible(false)
	if game != null and game.has_method("burst"):
		game.call("burst", global_position + Vector3(0.0, 1.0, 0.0), Color(1.0, 0.45, 0.4), 20)
	# The body must NOT be hidden here: a guest has to see the host fall, and
	# the host has to see a guest fall. Play Death_A first, keep the model
	# visible for the clip plus a short hold, then let the corpse go.
	death_body_visible = not occluded_from_player and not _bush_visual_hidden
	var clip := _play_death_animation()
	print("[DEATH] player=%d anim=%s t=%.3f" % [peer_id, clip, Time.get_ticks_msec() / 1000.0])
	_refresh_visibility()
	_hide_after_death(clip)


## Death clip for the puppet. `_play_bot_animation` refuses to run once dead,
## so the death has to be played directly.
func _play_death_animation() -> String:
	if _animation_player == null:
		return ""
	var target := _resolve_remote_anim("Death_A")
	if target.is_empty():
		return ""
	var anim := _animation_player.get_animation(target)
	if anim != null:
		anim.loop_mode = Animation.LOOP_NONE
	_animation_player.speed_scale = 1.0
	_animation_player.play(target)
	_animation_player.seek(0.0, true)
	death_anim_active = true
	return target


func _hide_after_death(clip_name: String) -> void:
	var clip_length := 0.0
	if _animation_player != null and not clip_name.is_empty():
		clip_length = maxf(_animation_player.current_animation_length, 0.8)
	var delay := (clip_length if clip_length > 0.0 else 2.0) + HeroUnit.DEATH_POSE_HOLD_SECONDS
	await get_tree().create_timer(delay).timeout
	if not is_inside_tree():
		return
	death_anim_active = false
	# A respawn may have arrived while the clip was playing: it owns the body.
	if dead:
		_refresh_visibility()


func apply_network_respawn(position: Vector3, rotation_y: float) -> void:
	dead = false
	death_anim_active = false
	health = max_health
	last_damage_msec = 0
	last_heal_msec = 0
	# A respawn is a real teleport: snap and restart the playout buffer, so the
	# body does not glide back from the death spot.
	_snap_to(position, rotation_y)
	# A teleport is not "standing still": restart the stillness clock with the
	# buffer, or the first snapshot after respawn would read as run-in-place.
	_bot_still_since_msec = 0
	_last_state_msec = Time.get_ticks_msec()
	visible = true
	_refresh_visibility()
	if _model_root != null:
		_play_idle(_model_root)


## Golden Blessing (fairy ultimate). The buff is applied to every allied
## HeroUnit and RemotePlayer on the caster's client; the server relays a
## `blessing` packet so the ally's own client can apply it here too.
func apply_blessing(duration: float, source_team: int = -1) -> void:
	if dead or duration <= 0.0:
		return
	if source_team >= 0 and team != source_team:
		return
	blessing_timer = maxf(blessing_timer, duration)
	if _blessing_ring != null and is_instance_valid(_blessing_ring):
		# Keep the rune built: freeing and rebuilding it every blessing cycle
		# recreated the additive material and the omni light (a hitch per buff).
		_blessing_ring.visible = not occluded_from_player and not _bush_visual_hidden
		return
	var root := Node3D.new()
	root.name = "GoldenBlessingRing"
	# The puppet's origin is at its feet on the floor (y ~= 0.13), so the rune
	# sits just above the floor instead of -0.70 under it (invisible).
	root.position = Vector3(0.0, 0.055, 0.0)
	if not DeviceProfile.mobile_ui:
		var glow := OmniLight3D.new()
		glow.name = "Glow"
		glow.light_color = Color(1.0, 0.72, 0.2)
		glow.light_energy = 2.2
		glow.omni_range = 4.0
		glow.position = Vector3(0.0, 0.6, 0.0)
		root.add_child(glow)
	var rune := MeshInstance3D.new()
	rune.name = "BlessingRune"
	var rune_mesh := QuadMesh.new()
	rune_mesh.size = Vector2(2.8, 2.8)
	rune.mesh = rune_mesh
	var rune_material := StandardMaterial3D.new()
	rune_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rune_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rune_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	rune_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	rune_material.no_depth_test = false
	rune_material.render_priority = 2
	rune_material.albedo_texture = BLESSING_RUNE_TEXTURE
	rune_material.albedo_color = Color(1.0, 0.88, 0.48, 0.9)
	rune_material.emission_enabled = true
	rune_material.emission = Color(1.0, 0.68, 0.18)
	rune_material.emission_energy_multiplier = 1.5
	rune_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	rune.material_override = rune_material
	rune.rotation_degrees.x = -90.0
	rune.position = Vector3(0.0, 0.06, 0.0)
	rune.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(rune)
	add_child(root)
	_blessing_rune = rune
	_blessing_ring = root


func get_blessing_damage_multiplier() -> float:
	return 1.1 if blessing_timer > 0.0 else 1.0


## Remaining Golden Blessing seconds (0 = no buff), mirrored from the server's
## team deadline in state/bot snapshots.
func blessing_remaining() -> float:
	return maxf(blessing_timer, 0.0)


## Network repair path for a human ally's puppet: same rules as apply_blessing,
## idempotent, so repeating it at 12 Hz neither stacks the rune nor the timer.
func apply_blessing_until(remaining: float) -> void:
	if remaining <= 0.0:
		return
	apply_blessing(remaining)


## Crit buff/channel ring on the puppet ("Жажда крови", "100% Крит"). The
## owner reports the remaining seconds in state/bot snapshots; repeating it
## only extends the same ring.
func apply_crit_buff_until(remaining: float) -> void:
	if dead or remaining <= 0.0:
		return
	crit_buff_timer = maxf(crit_buff_timer, minf(remaining, 5.0))
	if _crit_buff_ring != null and is_instance_valid(_crit_buff_ring):
		_crit_buff_ring.visible = not occluded_from_player and not _bush_visual_hidden
		return
	var ring_color := Color(1.0, 0.28, 0.2) if hero_class == HeroUnit.Cls.WARRIOR else Color(0.72, 1.0, 0.35)
	_crit_buff_ring = FxUtils.soft_ground_glow(1.9, Color(ring_color.r, ring_color.g, ring_color.b, 0.9), 0.0, 0.5)
	_crit_buff_ring.name = "RemoteCriticalBuffRing"
	# Same convention as the blessing rune: just above the floor, not below it.
	_crit_buff_ring.position = Vector3(0.0, 0.055, 0.0)
	_crit_buff_ring.visible = not occluded_from_player and not _bush_visual_hidden
	add_child(_crit_buff_ring)


func _update_crit_buff(delta: float) -> void:
	if crit_buff_timer <= 0.0:
		return
	crit_buff_timer = maxf(0.0, crit_buff_timer - delta)
	if crit_buff_timer == 0.0 and _crit_buff_ring != null:
		# Hide, do not free: the ring is reused by the next crit buff instead of
		# building the FxUtils ShaderMaterial again.
		if is_instance_valid(_crit_buff_ring):
			_crit_buff_ring.visible = false


func _update_blessing(delta: float) -> void:
	if blessing_timer <= 0.0:
		return
	blessing_timer = maxf(0.0, blessing_timer - delta)
	if _blessing_rune != null and is_instance_valid(_blessing_rune):
		_blessing_rune.rotation.y += delta * 0.35
	if blessing_timer == 0.0 and _blessing_ring != null:
		# Same rule as the crit ring: keep the rune and its light for the next
		# blessing, hide them until then.
		if is_instance_valid(_blessing_ring):
			_blessing_ring.visible = false


func clear_blessing() -> void:
	blessing_timer = 0.0
	if _blessing_ring != null and is_instance_valid(_blessing_ring):
		_blessing_ring.visible = false


func play_attack(attack_type: String, from_damage_echo := false) -> void:
	if dead:
		return
	if from_damage_echo:
		# The damage echo may repeat an ability once per target, and a ranged
		# basic attack arrives after its attack packet. Sound it only when no
		# packet preceded it (a host-simulated bot's swing); a named skill is
		# never sounded from here (see _play_remote_attack_sfx).
		if Time.get_ticks_msec() - _last_attack_packet_msec > 900 and attack_type.to_lower() == "auto":
			_play_remote_attack_sfx(attack_type, true)
	else:
		_last_attack_packet_msec = Time.get_ticks_msec()
		_play_remote_attack_sfx(attack_type)
	_break_bush_stealth()
	_attack_lock_msec = Time.get_ticks_msec() + 450
	# Replicated cast VFX: the packet names the skill, so this puppet shows the
	# same effect its owner saw. The owner never reaches this path (the server
	# does not relay an attack back to its sender), so the local cast is never
	# doubled. The damage echo that follows is merged by the cast throttle.
	if not BASIC_ATTACK_TYPES.has(attack_type.to_lower()):
		_play_remote_cast_vfx(attack_type)
	if _animation_player != null and class_known:
		# Exact per-class combat clips: the mage fires `Spellcast_Shoot` and the
		# Huntress `1H_Ranged_Shoot`. The old `"spellcast"`/`"cast"` search
		# played the long Spellcast_Long channel instead of the shot.
		var preferred: Array[String] = []
		match hero_class:
			1:
				preferred = ["Spellcast_Shoot", "Spellcast_Raise", "spellcast", "cast"]
			2:
				preferred = ["1H_Ranged_Shoot", "1H_Ranged_Shooting", "ranged_shoot", "shoot"]
			_:
				preferred = ["1H_Melee_Attack_Chop", "1h_melee_attack", "attack", "cast"]
		var target := ""
		for want in preferred:
			target = _resolve_remote_anim(want)
			if not target.is_empty():
				break
		if not target.is_empty():
			var anim := _animation_player.get_animation(target)
			if anim != null:
				anim.loop_mode = Animation.LOOP_NONE
			_animation_player.play(target)
			return
	if _model_root != null:
		var base_scale := _model_root.scale
		var tween := create_tween()
		tween.tween_property(_model_root, "scale", base_scale * 1.06, 0.08)
		tween.tween_property(_model_root, "scale", base_scale, 0.12)


## Swing sound for a remote hero. In network play the owner's local HeroUnit
## played its own swing; guests never did because RemotePlayer is a puppet with
## no combat audio. The attack packet names the swing and the damage echo
## repeats it later, so one throttle covers both.
func _play_remote_attack_sfx(attack_type: String, from_damage_echo := false) -> void:
	if game == null or not game.has_method("play_net_sfx"):
		return
	var lowered := attack_type.to_lower()
	if not (lowered.is_empty() or lowered == "auto"):
		# A named ability is sounded once, by its attack packet. The damage echo
		# repeats the same skill name once per target and once per storm tick,
		# which made the thunder ultimate sound five times; the impact sound of
		# each hit still plays from _net_hit_sfx.
		if from_damage_echo:
			return
		# Named ability: play the cast sound the owner heard, from the same SFX
		# pool. Skills are rare, so the shared 220 ms throttle is enough.
		if not game.has_method("_remote_cast_sfx_key"):
			return
		var cast_key := String(game.call("_remote_cast_sfx_key", lowered))
		if cast_key.is_empty():
			return
		var cast_now := Time.get_ticks_msec()
		if cast_now - _last_attack_sfx_msec < 220:
			return
		_last_attack_sfx_msec = cast_now
		game.call("play_net_sfx", cast_key, float(game.call("_remote_cast_sfx_volume", lowered)), peer_id, 0, "cast")
		return
	var now := Time.get_ticks_msec()
	if now - _last_attack_sfx_msec < 220:
		return
	_last_attack_sfx_msec = now
	var key := String(game.call("_attack_sfx_key", hero_class))
	var volume := float(game.call("_attack_sfx_volume", hero_class))
	game.call("play_net_sfx", key, volume, peer_id, 0, "swing")


## Pose carried by an attack packet. Sent at the moment of the cast, it is
## fresher than the 12 Hz state snapshot (Shadow Dash moves the caster several
## metres in one frame). It joins the snapshot buffer as one more sample, so the
## puppet keeps gliding instead of popping.
func apply_cast_pose(position: Vector3, rotation_y: float) -> void:
	_push_snapshot(position, rotation_y)


## Replicated ability VFX. Only named skills reach this path; the game side
## replays the visible part of HeroUnit.use_ability() in the caster's palette
## and never touches HP, which stays server-owned.
func _play_remote_cast_vfx(attack_type: String) -> void:
	if game == null or not is_instance_valid(game):
		return
	if not game.has_method("spawn_remote_cast_vfx"):
		return
	var lowered := attack_type.to_lower()
	var now := Time.get_ticks_msec()
	if lowered == _last_cast_vfx_type and now - _last_cast_vfx_msec < _cast_vfx_dedupe_msec(lowered):
		return
	_last_cast_vfx_type = lowered
	_last_cast_vfx_msec = now
	var origin := target_position if _has_target else global_position
	var facing := target_rotation if _has_target else rotation.y
	game.call("spawn_remote_cast_vfx", lowered, origin, facing, hero_class, team)


## How long one cast owns the VFX slot. One cast produces the attack packet plus
## a damage echo per target (and the storm repeats its skill name on every
## 1 s tick), while the shortest cooldown is 8 s, so a long window can only ever
## merge duplicates of the same cast.
func _cast_vfx_dedupe_msec(skill: String) -> int:
	if skill == "ult_lightning_storm":
		return 8000
	return 3000


func stun(_duration: float) -> void:
	pass
