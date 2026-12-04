extends Node

## Progressive battle-asset warmup for the lobby and the tutorial.
##
## WebGL (Compatibility) links a shader program synchronously on the first real
## draw. The whole battle set measured ~90 s of main-thread blocking on one
## machine, and the match-search warmup cannot fit all of it in its 21-28 s
## window. This autoload spends the time the player is already in the lobby or
## in the tutorial: one small draw unit per frame, with a frame budget and a
## back-off, so the variants are linked before the first fight instead of inside
## it.
##
## What it warms (the exact set the match needs) is read from the existing
## curated lists, never duplicated here:
##   * WarmupFlow: base fighters + every cosmetic skin, external weapons/props,
##     the Binbun hit VFX scenes, spatial/canvas shaders;
##   * game.gd: FIRST_CLASH_WARM_VFX;
##   * vfx_preloader.gd: the VFX scene list.
## On top of those scenes it builds the runtime-only probes (health bar shader,
## nickname/damage/stun labels, pooled bursts/rings/root spikes/beams/projectiles,
## lightning, earthquake, coin, crystal, blessing rune, emissive flash, weapon
## glow, crit sparks, blob shadow). A scene is split per mesh surface / particle
## system, so one draw is one shader program instead of a whole body.
##
## Pacing rules:
##   * exactly one unit is prepared per frame, never a second one;
##   * the frame is sampled by WALL clock (a web link blocks outside _process,
##     so `delta` under-reports it): >33 ms pauses the warm for 1.2-1.6 s;
##   * `Engine.get_frames_per_second() < 30` pauses too;
##   * the scene supplies a `calm` callable: lobby panels / tutorial combat turn
##     the warm off without touching the queue;
##   * every finished step is remembered in `_done`, an autoload field, so the
##     progress survives lobby -> tutorial -> lobby -> match search. WarmupFlow
##     and the match warm query `is_group_done()` and skip what is already hot.
##
## The hidden viewport is 192x192 and `own_world_3d = false` (same pattern as
## game.gd `_warm_class_models`): it shares the current scene's world and never
## changes what the player sees. On a world without an Environment (the lobby)
## a flat perf-look WorldEnvironment is added, matching ArenaKit.apply_perf_look.
##
## API used by the scenes:
##   WarmScheduler.enter_scene(self, "lobby", _warm_calm)
##   WarmScheduler.leave_scene(self)
##   WarmScheduler.is_group_done("hero:res://...")
##   WarmScheduler.mark_group_done("vfx:res://...")
##   WarmScheduler.mark_bundle_done([...])
##   WarmScheduler.has_progress() / report()

const FLOW_SCRIPT_PATH := "res://scripts/warmup_flow.gd"
const GAME_SCRIPT_PATH := "res://scripts/game.gd"
const PRELOADER_SCRIPT_PATH := "res://scripts/vfx_preloader.gd"
const SKIN_CATALOG := preload("res://scripts/skin_catalog.gd")
const HEALTH_BAR_3D := preload("res://scripts/health_bar_3d.gd")

const VIEWPORT_SIZE := Vector2i(192, 192)
const CANVAS_SIZE := Vector2i(32, 32)
const PROBE_ORIGIN := Vector3(0.0, -1000.0, 0.0)
## A frame above this is a visible hitch. The warm stops for a while and lets
## the scene catch up.
const SLOW_FRAME_MS := 33.0
## Every frame above this is logged: it is the acceptance boundary ("no stalls
## over 100 ms caused by the warm").
const STALL_FRAME_MS := 100.0
## The warm's own slice of a frame. One unit is prepared per frame regardless;
## this is the threshold above which the next frame is skipped.
const WARM_BUDGET_MS := 9.0
const SETTLE_MS := 1500
const BACKOFF_MS := 1200
const BACKOFF_LONG_MS := 1600
const REPORT_INTERVAL_MS := 15000
const SAMPLES_MAX := 4096
const TEXTURE_FALLBACK := "res://ui/fx/blessing_rune.png"
const UI_FONT := preload("res://assets/fonts/Philosopher-Regular.ttf")

var _steps: Array[Dictionary] = []
var _manifest_ready := false
var _step_index := 0
var _done: Dictionary = {}
var _failed: Dictionary = {}
var _units_drawn := 0
var _units_failed := 0
var _slow_frames := 0
var _stall_frames := 0
var _backoffs := 0
var _samples: Array[float] = []
var _overhead_samples: Array[float] = []
var _frames_warmed := 0
## Materials from the VFX scenes are kept for the session: freeing them releases
## the linked particle/shader programs and the next identical VFX material links
## them again (the measured 2.3 s duplicate blocks on the web). VFX materials
## carry only small particle textures, unlike fighter/weapon textures, so this
## does not grow the two-pass VRAM peak the way retaining whole scenes would.
var _retained_materials: Array[Resource] = []
var _retained_seen: Dictionary = {}

var _host: Node = null
var _mode := ""
var _calm := Callable()
var _generation := 0
var _loop_gen := 0
var _enabled := false
## True once a real scene (lobby/tutorial Main) handed the warm to the autoload.
## WarmupProbe and standalone flows never set it, so their search warm keeps the
## exact pre-scheduler behaviour and does not run a "remainder" of its own marks.
var _scene_active_seen := false

var _viewport: SubViewport
var _canvas: SubViewport
var _canvas_layer: Control
var _camera: Camera3D
var _holder: Node3D
var _warm_env: WorldEnvironment
var _key_light: DirectionalLight3D
var _fill_light: DirectionalLight3D

var _active: Dictionary = {}
var _needs_clear := false
var _measured_draw := false
var _last_frame_usec := 0
var _last_wall_ms := 0.0
var _baseline_ms := 16.7
var _pause_until_usec := 0
var _settle_until_usec := 0
var _started_usec := 0
var _last_report_usec := 0
var _last_step_name := ""
var _all_done_reported := false
var _verbose := false

## Match-search remainder mode: the WarmupFlow owns the screen and polls
## `is_remaining()` each frame instead of awaiting this autoload (a coroutine
## called through Object.call is not reliably awaitable).
var _remainder_active := false
var _remainder_deadline_usec := 0
var _remainder_on_step := Callable()
var _remainder_finished := 0
var _remainder_start_units := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_verbose = OS.get_cmdline_user_args().has("--warm-verbose")


func _exit_tree() -> void:
	_cleanup_viewport()


# --- public API -------------------------------------------------------------

## Starts the warm in `host` (the lobby Control or the tutorial Main). Re-entering
## with another scene replaces the old run; progress and the queue survive.
func enter_scene(host: Node, mode: String, calm := Callable()) -> void:
	if host == null or not is_instance_valid(host):
		return
	_ensure_manifest()
	if _host == host and _enabled and _mode == mode:
		_calm = calm
		return
	if _host != null:
		leave_scene(_host)
	_host = host
	_mode = mode
	_calm = calm
	_enabled = true
	_scene_active_seen = true
	_generation += 1
	_started_usec = Time.get_ticks_usec()
	_last_frame_usec = _started_usec
	_settle_until_usec = _started_usec + SETTLE_MS * 1000
	_pause_until_usec = _settle_until_usec
	_last_report_usec = _started_usec
	_all_done_reported = false
	_needs_clear = false
	_measured_draw = false
	_active.clear()
	_attach_viewport(host)
	print(
		"[WarmSched] ENTER mode=%s done=%d/%d units=%d remaining=%d"
		% [mode, _done_count(), _steps.size(), _units_drawn, _remaining_count()]
	)
	_run_loop(_generation)


## Stops the warm for this scene. `_done`/queue stay for the next `enter_scene`.
func leave_scene(host: Node = null) -> void:
	if host != null and _host != host:
		return
	if _remainder_active:
		_end_remaining()
		return
	if _host != null and _host.is_inside_tree():
		print(
			"[WarmSched] LEAVE mode=%s done=%d/%d units=%d p95=%.1f max=%.1f overhead_p95=%.1f overhead_max=%.1f slow=%d stall=%d"
			% [
				_mode, _done_count(), _steps.size(), _units_drawn,
				_percentile(0.95), _max_sample(),
				_percentile_of(_overhead_samples, 0.95), _max_of(_overhead_samples),
				_slow_frames, _stall_frames,
			]
		)
	_enabled = false
	_generation += 1
	_host = null
	_calm = Callable()
	_cleanup_viewport()


## Stops the warm for a short while (window resize, opening a heavy panel). The
## scene's calm callable remains the primary switch; this is the cheap extra.
func pause(seconds: float) -> void:
	if seconds <= 0.0:
		return
	_pause_until_usec = maxi(_pause_until_usec, Time.get_ticks_usec() + int(seconds * 1000000.0))


## True when a step (hero/prop/VFX/shader/probe) is fully warmed. External warms
## call this before repeating their work.
func is_group_done(id: String) -> bool:
	_ensure_manifest()
	return _done.has(id)


## True only when every id in the bundle is warm.
func is_bundle_done(ids: Array) -> bool:
	_ensure_manifest()
	if ids.is_empty():
		return false
	for id in ids:
		if not _done.has(String(id)):
			return false
	return true


## Marks a step warm (called by WarmupFlow/game after their own real-world pass).
func mark_group_done(id: String) -> void:
	_ensure_manifest()
	if id.is_empty() or _done.has(id):
		return
	_done[id] = true
	if _active.get("id", "") == id:
		_finish_active_step()
	if _all_done_reported == false and _remaining_count() == 0:
		_all_done_reported = true
		print("[WarmSched] ALL DONE done=%d units=%d" % [_done_count(), _units_drawn])


func mark_bundle_done(ids: Array) -> void:
	for id in ids:
		mark_group_done(String(id))


## A cheap check for the search flow: only continue the warm there if the player
## already started it in the lobby/tutorial. A direct probe/editor launch keeps
## the old search behaviour byte for byte.
func has_progress() -> bool:
	return _scene_active_seen


func report() -> Dictionary:
	return {
		"mode": _mode,
		"active": _host != null and is_instance_valid(_host),
		"steps_total": _steps.size(),
		"steps_done": _done_count(),
		"steps_failed": _failed.size(),
		"steps_remaining": _remaining_count(),
		"units_drawn": _units_drawn,
		"units_failed": _units_failed,
		"frames_warmed": _frames_warmed,
		"slow_frames": _slow_frames,
		"stall_frames_100ms": _stall_frames,
		"backoffs": _backoffs,
		"frame_p95_ms": snappedf(_percentile(0.95), 0.1),
		"frame_max_ms": snappedf(_max_sample(), 0.1),
		"overhead_p95_ms": snappedf(_percentile_of(_overhead_samples, 0.95), 0.1),
		"overhead_max_ms": snappedf(_max_of(_overhead_samples), 0.1),
		"baseline_ms": snappedf(_baseline_ms, 0.1),
		"samples": _samples.size(),
		"last_step": _last_step_name,
		"retained_vfx_materials": _retained_materials.size(),
	}


## Starts the remaining queue inside another host (the match-search WarmupFlow).
## The flow polls `is_remaining()` each frame; the scheduler keeps its own one
## unit per frame loop, so the loading screen stays responsive. Returns false
## when there is nothing to do.
func begin_remaining(owner: Node, deadline_usec: int, on_step := Callable()) -> bool:
	if owner == null or not is_instance_valid(owner) or not owner.is_inside_tree():
		return false
	if not has_progress() or _remaining_count() == 0:
		return false
	_ensure_manifest()
	_generation += 1
	_host = owner
	_mode = "search"
	_calm = Callable()
	_enabled = true
	_remainder_active = true
	_remainder_deadline_usec = deadline_usec
	_remainder_on_step = on_step
	_remainder_finished = 0
	_remainder_start_units = _units_drawn
	_attach_viewport(owner)
	# The flow's loading screen is already up; no settle delay is needed.
	_pause_until_usec = 0
	_settle_until_usec = 0
	_last_frame_usec = Time.get_ticks_usec()
	_needs_clear = false
	_measured_draw = false
	_run_loop(_generation)
	return true


func is_remaining() -> bool:
	return _remainder_active


func remaining_finished() -> int:
	return _remainder_finished


func _end_remaining() -> void:
	if not _remainder_active:
		return
	_remainder_active = false
	var finished := _remainder_finished
	var drawn := maxi(0, _units_drawn - _remainder_start_units)
	_remainder_on_step = Callable()
	_cleanup_viewport()
	_host = null
	_enabled = false
	_generation += 1
	print(
		"[WarmSched] SEARCH_REMAINDER finished=%d units=%d done=%d/%d"
		% [finished, drawn, _done_count(), _steps.size()]
	)


# --- manifest ---------------------------------------------------------------

func _ensure_manifest() -> void:
	if _manifest_ready:
		return
	_manifest_ready = true

	var flow_consts: Dictionary = (load(FLOW_SCRIPT_PATH) as GDScript).get_script_constant_map()
	var hero_scenes: Array = []
	for path in flow_consts.get("BASE_CHARACTER_SCENES", []):
		hero_scenes.append(String(path))
	# WARDROBE_ORDER, not ORDER: the three free Dark defaults (5/6/7) are half
	# of every roster and ORDER only lists the four sold skins.
	for skin_id in SKIN_CATALOG.WARDROBE_ORDER:
		var item: Dictionary = SKIN_CATALOG.get_item(int(skin_id))
		var model := String(item.get("model", ""))
		if not model.is_empty() and not hero_scenes.has(model):
			hero_scenes.append(model)

	var vfx_paths: Array = []
	var game_consts: Dictionary = (load(GAME_SCRIPT_PATH) as GDScript).get_script_constant_map()
	for path in game_consts.get("FIRST_CLASH_WARM_VFX", []):
		if not vfx_paths.has(String(path)):
			vfx_paths.append(String(path))
	var preloader_consts: Dictionary = (load(PRELOADER_SCRIPT_PATH) as GDScript).get_script_constant_map()
	for path in preloader_consts.get("SCENES", []):
		if not vfx_paths.has(String(path)):
			vfx_paths.append(String(path))

	# Priority: the foreign body first (its shader is the 10 s stall), then the
	# hit VFX that fire in the first seconds of a fight, then everything else.
	_add_probe("health_bar")
	_add_probe("name_label")
	_add_probe("damage_in")
	_add_probe("crit_number")
	_add_probe("blob_shadow")
	for path in hero_scenes:
		_add_scene_step("hero:" + String(path), String(path), "hero")
	for path in vfx_paths:
		# The preloader also lists the three character scenes; they are already
		# warmed as `hero:` steps. Warming them a second time as VFX was a
		# duplicate scene pass (and duplicated particle/standard links).
		if hero_scenes.has(String(path)):
			continue
		if String(path).ends_with(".tscn"):
			_add_scene_step("vfx:" + String(path), String(path), "vfx")
	_add_probe("stun_label")
	_add_probe("stun_ring")
	_add_probe("burst_particles")
	_add_probe("gpu_particles")
	_add_probe("soft_ring")
	_add_probe("root_spike")
	_add_probe("shell_beam")
	_add_probe("projectile")
	_add_probe("lightning")
	_add_probe("earthquake")
	_add_probe("fear_ring")
	_add_probe("fairy_ult_ring")
	_add_probe("crit_sparks")
	_add_probe("blessing_rune")
	_add_probe("weapon_glow")
	_add_probe("weapon_sparks")
	_add_probe("shell_label")
	_add_probe("shell_light")
	_add_probe("coin")
	_add_probe("crystal")
	_add_probe("emissive_flash")
	_add_probe("health_label")
	if _quality() == "high" or _quality() == "unknown":
		# Low/medium never draw the rim dome (game.gd applies the perf look).
		_add_probe("rim_material")
	for path in flow_consts.get("PROP_SCENES", []):
		_add_scene_step("prop:" + String(path), String(path), "prop")
	for path in flow_consts.get("SPATIAL_SHADERS", []):
		_add_shader_step("shader:" + String(path), String(path), false)
	for path in flow_consts.get("CANVAS_SHADERS", []):
		_add_shader_step("shader:" + String(path), String(path), true)
	# Damage-number sizes the game reconfigures per hit. The first label is
	# already above; these are the other font sizes/outlines actually used.
	for size in [58, 64, 76, 88, 104]:
		_add_probe("damage_%d" % int(size))
	_add_probe("heal_number")


func _add_probe(builder: String) -> void:
	_steps.append({
		"id": "probe:" + builder,
		"kind": "probe",
		"builder": builder,
		"label": builder,
	})


func _add_scene_step(id: String, path: String, kind: String) -> void:
	if not ResourceLoader.exists(path):
		return
	_steps.append({
		"id": id,
		"kind": "scene",
		"path": path,
		"label": kind,
	})


func _add_shader_step(id: String, path: String, canvas: bool) -> void:
	if not ResourceLoader.exists(path):
		return
	_steps.append({
		"id": id,
		"kind": "shader_canvas" if canvas else "shader_spatial",
		"path": path,
		"label": "canvas" if canvas else "spatial",
	})


# --- loop -------------------------------------------------------------------

func _run_loop(generation: int) -> void:
	if generation != _generation:
		return
	_loop_gen = generation
	while generation == _generation and _enabled:
		if _remainder_active:
			if Time.get_ticks_usec() >= _remainder_deadline_usec or _remaining_count() == 0:
				_end_remaining()
				return
		if _host == null or not is_instance_valid(_host) or not _host.is_inside_tree():
			if _remainder_active:
				_end_remaining()
			break
		await _host.get_tree().process_frame
		if generation != _generation or not _enabled:
			return
		if _host == null or not is_instance_valid(_host) or not _host.is_inside_tree():
			if _remainder_active:
				_end_remaining()
			break
		_sample_frame()
		if not _should_run():
			_cleanup_if_scene_changed()
			continue
		_advance_active()
		_maybe_report()
	if generation == _generation and _enabled and (_host == null or not is_instance_valid(_host) or not _host.is_inside_tree()):
		# The scene was freed without calling leave_scene (change_scene_to_*).
		_enabled = false
		_host = null
		_cleanup_viewport()


func _sample_frame() -> void:
	var now := Time.get_ticks_usec()
	if _last_frame_usec <= 0:
		_last_frame_usec = now
		return
	var wall_ms := float(now - _last_frame_usec) / 1000.0
	_last_frame_usec = now
	if wall_ms <= 0.0 or wall_ms > 2000.0:
		return
	_last_wall_ms = wall_ms
	if not _needs_clear:
		# Frames the warm did not draw in describe the scene's own baseline.
		_baseline_ms = lerpf(_baseline_ms, wall_ms, 0.05)
		return
	if _measured_draw:
		return
	_measured_draw = true
	_frames_warmed += 1
	_samples.append(wall_ms)
	if _samples.size() > SAMPLES_MAX:
		_samples.remove_at(0)
	var overhead_sample := maxf(0.0, wall_ms - _baseline_ms)
	_overhead_samples.append(overhead_sample)
	if _overhead_samples.size() > SAMPLES_MAX:
		_overhead_samples.remove_at(0)
	if wall_ms > STALL_FRAME_MS:
		_stall_frames += 1
		print(
			"[WarmSched] STALL ms=%.0f mode=%s step=%s done=%d/%d"
			% [wall_ms, _mode, _last_step_name, _done_count(), _steps.size()]
		)
	elif wall_ms > SLOW_FRAME_MS:
		_slow_frames += 1
	var overhead := wall_ms - _baseline_ms
	if wall_ms > STALL_FRAME_MS:
		_pause_until_usec = now + BACKOFF_LONG_MS * 1000
		_backoffs += 1
	elif overhead > WARM_BUDGET_MS:
		# This draw cost more than its slice. Give the scene a short break
		# before the next one; a 2.5 s link is not repeated back to back.
		_pause_until_usec = now + (BACKOFF_MS if wall_ms > SLOW_FRAME_MS else 400) * 1000
		_backoffs += 1


func _should_run() -> bool:
	if _host == null or not is_instance_valid(_host) or not _host.is_inside_tree():
		return false
	var now := Time.get_ticks_usec()
	if now < _pause_until_usec:
		return false
	if _calm.is_valid() and not bool(_calm.call()):
		return false
	var fps := Engine.get_frames_per_second()
	if fps > 0 and fps < 30 and (now - _started_usec) > 3000000:
		_pause_until_usec = now + BACKOFF_MS * 1000
		_backoffs += 1
		return false
	return true


func _advance_active() -> void:
	# The unit prepared two iterations ago was drawn; clear it before anything
	# else. This runs even after a calm/pause break, so no two units ever share
	# a frame.
	if _needs_clear:
		_clear_drawn_unit()
		_measured_draw = false
		_needs_clear = false
		if _active.is_empty():
			_start_next_step()
			return
	# The step was finished by an external mark_group_done() while it was running.
	if _active.is_empty():
		_start_next_step()
		return
	match String(_active.get("phase", "")):
		"load":
			_poll_scene_load()
		"units":
			_draw_next_unit()
		"probe_build":
			_build_active_probe()
		"canvas_build":
			_build_active_canvas_shader()


func _start_next_step() -> void:
	while _step_index < _steps.size():
		var step: Dictionary = _steps[_step_index]
		var id := String(step.get("id", ""))
		if _done.has(id) or _failed.has(id):
			_step_index += 1
			continue
		_last_step_name = id
		var kind := String(step.get("kind", ""))
		match kind:
			"scene":
				_start_scene_step(step)
			"shader_spatial", "shader_canvas":
				_active = {
					"id": id, "phase": "probe_build",
					"step": step, "probe": null, "started": Time.get_ticks_usec(),
				}
			"probe":
				_active = {
					"id": id, "phase": "probe_build",
					"step": step, "probe": null, "started": Time.get_ticks_usec(),
				}
			_:
				_mark_failed(id, "unknown kind")
		return
	if _all_done_reported == false and _remaining_count() == 0:
		_all_done_reported = true
		print(
			"[WarmSched] ALL DONE mode=%s done=%d units=%d p95=%.1f max=%.1f overhead_p95=%.1f overhead_max=%.1f"
			% [
				_mode, _done_count(), _units_drawn,
				_percentile(0.95), _max_sample(),
				_percentile_of(_overhead_samples, 0.95), _max_of(_overhead_samples),
			]
		)


func _start_scene_step(step: Dictionary) -> void:
	var path := String(step.get("path", ""))
	var error := ResourceLoader.load_threaded_request(path)
	if error != OK and error != ERR_BUSY:
		_active = {
			"id": String(step.get("id", "")), "phase": "load", "step": step,
			"path": path, "requested": false, "started": Time.get_ticks_usec(),
		}
		return
	_active = {
		"id": String(step.get("id", "")), "phase": "load", "step": step,
		"path": path, "requested": true, "started": Time.get_ticks_usec(),
	}


func _poll_scene_load() -> void:
	var path := String(_active.get("path", ""))
	var packed: Resource = null
	if bool(_active.get("requested", true)):
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			packed = ResourceLoader.load_threaded_get(path)
	else:
		packed = load(path)
	if packed is PackedScene:
		var instance := (packed as PackedScene).instantiate()
		if instance is Node3D:
			_prepare_scene_instance(instance as Node3D)
			return
		if instance != null:
			instance.queue_free()
	elif packed is Mesh:
		# Baked skin weapon/shield (.res from kaykit_weapons) and the quiver:
		# not a scene at all. Wrap it like WarmupFlow._warm_props does, so the
		# material and its texture are uploaded instead of the step failing.
		var mesh_instance := MeshInstance3D.new()
		mesh_instance.name = "WarmSceneMesh"
		mesh_instance.mesh = packed as Mesh
		_prepare_scene_instance(mesh_instance)
		return
	_mark_failed(String(_active.get("id", "")), "load")
	_clear_active_only()


func _prepare_scene_instance(instance: Node3D) -> void:
	if _holder == null or not is_instance_valid(_holder):
		instance.queue_free()
		_mark_failed(String(_active.get("id", "")), "no holder")
		_clear_active_only()
		return
	_holder.add_child(instance)
	instance.position = PROBE_ORIGIN
	instance.visible = true
	instance.force_update_transform()
	if String(_active.get("id", "")).begins_with("vfx:"):
		_retain_vfx_materials(instance)
	var units: Array = _collect_units(instance)
	_active["root"] = instance
	_active["units"] = units
	_active["index"] = 0
	_active["drawn_unit"] = {}
	_active["camera"] = _frame_camera_for_instance(instance, units)
	# Nothing may draw on the frame the scene enters: every unit is hidden
	# BEFORE the renderer sees it, then one unit per frame is revealed.
	_hide_all_units(units)
	_active["phase"] = "units" if not units.is_empty() else "finish"
	if units.is_empty():
		_finish_scene_active()


func _retain_vfx_materials(instance: Node3D) -> void:
	for node in instance.find_children("*", "GeometryInstance3D", true, false):
		var override: Variant = node.get("material_override")
		_retain_material(override)
		if node is GPUParticles3D:
			var particles := node as GPUParticles3D
			_retain_material(particles.process_material)
			if particles.draw_pass_1 != null:
				var pass_mesh := particles.draw_pass_1
				for surface in pass_mesh.get_surface_count():
					_retain_material(pass_mesh.surface_get_material(surface))
		elif node is CPUParticles3D:
			var particles := node as CPUParticles3D
			if particles.mesh != null:
				for surface in particles.mesh.get_surface_count():
					_retain_material(particles.mesh.surface_get_material(surface))
		elif node is MeshInstance3D:
			var mesh_instance := node as MeshInstance3D
			var mesh := mesh_instance.mesh
			if mesh == null:
				continue
			for surface in mesh.get_surface_count():
				_retain_material(mesh.surface_get_material(surface))
				_retain_material(mesh_instance.get_surface_override_material(surface))
	# The scene root itself can be a mesh.
	if instance is MeshInstance3D:
		var mesh_instance := instance as MeshInstance3D
		if mesh_instance.mesh != null:
			for surface in mesh_instance.mesh.get_surface_count():
				_retain_material(mesh_instance.mesh.surface_get_material(surface))


func _retain_material(resource: Variant) -> void:
	if not (resource is Material):
		return
	var material := resource as Material
	var key := material.get_instance_id()
	if _retained_seen.has(key):
		return
	_retained_seen[key] = true
	_retained_materials.append(material)


func _collect_units(instance: Node3D) -> Array:
	var units: Array = []
	for node in instance.find_children("*", "GeometryInstance3D", true, false):
		if node is Label3D:
			units.append({"type": "label", "node": node, "surface": -1})
		elif node is GPUParticles3D:
			units.append({"type": "gpu_particles", "node": node, "surface": -1})
		elif node is CPUParticles3D:
			units.append({"type": "cpu_particles", "node": node, "surface": -1})
		elif node is MultiMeshInstance3D:
			units.append({"type": "mesh", "node": node, "surface": -1})
		elif node is MeshInstance3D:
			var mesh_instance := node as MeshInstance3D
			var mesh := mesh_instance.mesh
			var surface_count := 1
			if mesh is ArrayMesh:
				surface_count = (mesh as ArrayMesh).get_surface_count()
			for surface in surface_count:
				units.append({"type": "mesh", "node": mesh_instance, "surface": surface if surface_count > 1 else -1})
	if instance is Label3D:
		units.append({"type": "label", "node": instance, "surface": -1})
	elif instance is MeshInstance3D:
		units.append({"type": "mesh", "node": instance, "surface": -1})
	return units


func _hide_all_units(units: Array) -> void:
	for unit in units:
		var node := unit.get("node") as Node3D
		if node == null or not is_instance_valid(node):
			continue
		node.visible = false
		if node is GPUParticles3D:
			(node as GPUParticles3D).emitting = false
		elif node is CPUParticles3D:
			(node as CPUParticles3D).emitting = false


func _draw_next_unit() -> void:
	var units: Array = _active.get("units", [])
	var index := int(_active.get("index", 0))
	if index >= units.size():
		_finish_scene_active()
		return
	var unit: Dictionary = units[index]
	var node := unit.get("node") as Node3D
	if node == null or not is_instance_valid(node):
		_units_failed += 1
		_active["index"] = index + 1
		return
	_focus_camera_for_unit(unit)
	_show_unit(unit)
	_active["drawn_unit"] = unit
	_needs_clear = true
	_measured_draw = false
	if _viewport != null and is_instance_valid(_viewport):
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _show_unit(unit: Dictionary) -> void:
	var node := unit.get("node") as Node3D
	if node == null or not is_instance_valid(node):
		return
	# The whole path to the effect root is made visible; siblings stay hidden
	# because `_hide_all_units` already turned their own nodes off.
	var instance := _active.get("root") as Node3D
	var parent := node.get_parent()
	while parent != null and parent != instance:
		if parent is Node3D:
			(parent as Node3D).visible = true
		parent = parent.get_parent()
	var unit_type := String(unit.get("type", ""))
	match unit_type:
		"mesh":
			_show_mesh_unit(unit)
		"gpu_particles":
			var particles := node as GPUParticles3D
			particles.visible = true
			particles.emitting = true
		"cpu_particles":
			var particles := node as CPUParticles3D
			particles.visible = true
			particles.emitting = true
		"label":
			node.visible = true
	node.visible = true


func _show_mesh_unit(unit: Dictionary) -> void:
	var mesh_instance := unit.get("node") as MeshInstance3D
	if mesh_instance == null or not is_instance_valid(mesh_instance):
		return
	var surface := int(unit.get("surface", -1))
	var mesh := mesh_instance.mesh
	if surface >= 0 and mesh is ArrayMesh and (mesh as ArrayMesh).get_surface_count() > 1:
		var original := mesh as ArrayMesh
		# Imported meshes with blend shapes can report a shape array that
		# `add_surface_from_arrays` rejects (Godot returns "p_blend_shapes.size()
		# != blend_shapes.size()" and adds no surface). Draw those whole: the
		# extra surfaces in one draw cost less than a broken split and the
		# variant is the same.
		if original.get_blend_shape_count() == 0:
			var single := _single_surface_mesh(original, surface)
			if single != null and single.get_surface_count() > 0:
				unit["original_mesh"] = original
				if mesh_instance.material_override == null:
					mesh_instance.set_surface_override_material(0, original.surface_get_material(surface))
					unit["surface_override_added"] = true
				mesh_instance.mesh = single
	mesh_instance.visible = true


func _clear_drawn_unit() -> void:
	var phase := String(_active.get("phase", ""))
	if phase == "probe_draw":
		var probe := _active.get("probe") as Node3D
		if probe != null and is_instance_valid(probe):
			probe.visible = false
			probe.free()
		_active["probe"] = null
		_units_drawn += 1
		_finish_active_step()
		return
	if phase == "canvas_draw":
		var rect := _active.get("probe") as Node
		if rect != null and is_instance_valid(rect):
			rect.free()
		_active["probe"] = null
		_units_drawn += 1
		_finish_active_step()
		return
	var unit: Dictionary = _active.get("drawn_unit", {})
	if unit.is_empty():
		return
	var node := unit.get("node") as Node3D
	if node != null and is_instance_valid(node):
		if node is MeshInstance3D:
			var mesh_instance := node as MeshInstance3D
			if unit.has("original_mesh"):
				mesh_instance.mesh = unit.get("original_mesh")
			if bool(unit.get("surface_override_added", false)):
				mesh_instance.set_surface_override_material(0, null)
		node.visible = false
		if node is GPUParticles3D:
			(node as GPUParticles3D).emitting = false
		elif node is CPUParticles3D:
			(node as CPUParticles3D).emitting = false
	_active["drawn_unit"] = {}
	var index := int(_active.get("index", 0))
	_active["index"] = index + 1
	_units_drawn += 1
	var units: Array = _active.get("units", [])
	if int(_active.get("index", 0)) >= units.size():
		_finish_scene_active()


func _finish_scene_active() -> void:
	_finish_active_step()


func _finish_active_step() -> void:
	if _active.is_empty():
		return
	var id := String(_active.get("id", ""))
	var root := _active.get("root") as Node
	if root != null and is_instance_valid(root):
		root.free()
	var probe := _active.get("probe") as Node
	if probe != null and is_instance_valid(probe):
		probe.free()
	_active.clear()
	_needs_clear = false
	_measured_draw = false
	if not id.is_empty():
		_done[id] = true
		_mark_covered_shader(id)
		_step_index += 1
		if _verbose:
			print("[WarmSched] STEP %s done units=%d" % [id, _units_drawn])
		if _remainder_active:
			_remainder_finished += 1
			if _remainder_on_step.is_valid():
				_remainder_on_step.call(_done_count(), _steps.size())
	if _all_done_reported == false and _remaining_count() == 0:
		_all_done_reported = true
		print(
			"[WarmSched] ALL DONE mode=%s done=%d units=%d p95=%.1f max=%.1f overhead_p95=%.1f overhead_max=%.1f"
			% [
				_mode, _done_count(), _units_drawn,
				_percentile(0.95), _max_sample(),
				_percentile_of(_overhead_samples, 0.95), _max_of(_overhead_samples),
			]
		)


func _clear_active_only() -> void:
	var root := _active.get("root") as Node
	if root != null and is_instance_valid(root):
		root.free()
	var probe := _active.get("probe") as Node
	if probe != null and is_instance_valid(probe):
		probe.free()
	_active.clear()
	_needs_clear = false
	_measured_draw = false


func _mark_failed(id: String, reason: String) -> void:
	if id.is_empty():
		return
	if not _failed.has(id):
		_failed[id] = reason
		push_warning("[WarmSched] step failed: %s (%s)" % [id, reason])
	_step_index += 1


# --- probes -----------------------------------------------------------------

## A probe that draws the real material already covers the plain shader step in
## the list (the default ShaderMaterial would be a duplicate draw).
func _mark_covered_shader(probe_id: String) -> void:
	match probe_id:
		"probe:health_bar":
			_done["shader:res://shaders/health_bar.gdshader"] = true
		"probe:soft_ring", "probe:fear_ring", "probe:fairy_ult_ring":
			_done["shader:res://shaders/soft_ground_glow.gdshader"] = true

func _build_active_probe() -> void:
	var step: Dictionary = _active.get("step", {})
	var id := String(step.get("id", ""))
	var probe: Node3D = null
	var kind := String(step.get("kind", ""))
	if kind == "shader_spatial":
		probe = _probe_shader(load(String(step.get("path", ""))) as Shader)
	elif kind == "shader_canvas":
		_active["phase"] = "canvas_build"
		_build_active_canvas_shader()
		return
	else:
		probe = _probe_for(String(step.get("builder", "")))
	if probe == null:
		_mark_failed(id, "probe builder")
		_clear_active_only()
		return
	if _holder == null or not is_instance_valid(_holder):
		probe.queue_free()
		_mark_failed(id, "no holder")
		_clear_active_only()
		return
	_holder.add_child(probe)
	probe.position = PROBE_ORIGIN
	probe.force_update_transform()
	_focus_camera_for_node(probe)
	_active["probe"] = probe
	_active["phase"] = "probe_draw"
	_needs_clear = true
	_measured_draw = false
	if _viewport != null and is_instance_valid(_viewport):
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _build_active_canvas_shader() -> void:
	var step: Dictionary = _active.get("step", {})
	var path := String(step.get("path", ""))
	var id := String(step.get("id", ""))
	var shader := load(path) as Shader
	if shader == null:
		_mark_failed(id, "shader")
		_clear_active_only()
		return
	if _canvas == null or not is_instance_valid(_canvas):
		_canvas = SubViewport.new()
		_canvas.name = "WarmSchedulerCanvas"
		_canvas.size = CANVAS_SIZE
		_canvas.transparent_bg = true
		_canvas.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_host.add_child(_canvas)
		_canvas_layer = Control.new()
		_canvas_layer.size = Vector2(CANVAS_SIZE)
		_canvas.add_child(_canvas_layer)
	var rect := ColorRect.new()
	rect.name = "WarmShaderRect"
	rect.color = Color(1.0, 0.7, 0.3, 0.9)
	rect.size = Vector2(CANVAS_SIZE)
	rect.position = Vector2.ZERO
	var material := ShaderMaterial.new()
	material.shader = shader
	rect.material = material
	_canvas_layer.add_child(rect)
	_active["probe"] = rect
	_active["phase"] = "canvas_draw"
	_needs_clear = true
	_measured_draw = false
	_canvas.render_target_update_mode = SubViewport.UPDATE_ONCE


func _probe_for(builder: String) -> Node3D:
	match builder:
		"health_bar":
			return HEALTH_BAR_3D.create(1.7, 0.16, Color(0.36, 0.95, 0.52, 1.0), 0.0)
		"health_label":
			return _probe_label(UI_FONT, 34, "1234", 6, Color(0.95, 1.0, 0.97, 0.98), false)
		"name_label":
			return _probe_label(ThemeDB.fallback_font, 56, "Северный Ветер", 10, Color.WHITE, false)
		"shell_label":
			return _probe_label(ThemeDB.fallback_font, 48, "ОБОЛОЧКА", 10, Color(0.95, 0.75, 1.0), true)
		"stun_label":
			return _probe_label(ThemeDB.fallback_font, 44, "СТАН", 12, Color(1.0, 0.82, 0.25), true)
		"damage_in":
			return _probe_label(UI_FONT, 52, "0123456789", 12, Color(1.0, 0.92, 0.65), true)
		"crit_number":
			return _probe_label(UI_FONT, 58, "0123456789", 12, Color(1.0, 0.9, 0.35), true)
		"damage_58":
			return _probe_label(UI_FONT, 58, "0123456789", 12, Color(1.0, 0.92, 0.65), true)
		"damage_64":
			return _probe_label(UI_FONT, 64, "0123456789", 12, Color(1.0, 0.92, 0.65), true)
		"damage_76":
			return _probe_label(UI_FONT, 76, "0123456789", 12, Color(1.0, 0.92, 0.65), true)
		"damage_88":
			return _probe_label(UI_FONT, 88, "0123456789", 12, Color(1.0, 0.92, 0.65), true)
		"damage_104":
			return _probe_label(UI_FONT, 104, "0123456789", 12, Color(1.0, 0.9, 0.35), true)
		"heal_number":
			return _probe_label(UI_FONT, 56, "+0123456789", 12, Color(0.62, 1.0, 0.7), true)
		"stun_ring":
			return _probe_stun_ring()
		"blob_shadow":
			return _probe_blob_shadow()
		"burst_particles":
			return _probe_burst()
		"gpu_particles":
			return _probe_gpu_particles()
		"soft_ring", "fear_ring", "fairy_ult_ring":
			return _probe_soft_ring()
		"root_spike":
			return _probe_root_spike()
		"shell_beam":
			return _probe_shell_beam()
		"projectile":
			return _probe_projectile()
		"lightning":
			return _probe_lightning()
		"earthquake":
			return _probe_earthquake()
		"crit_sparks":
			return _probe_crit_sparks()
		"blessing_rune":
			return FxUtils.blessing_rune(1.4)
		"weapon_glow":
			return _probe_weapon_glow()
		"weapon_sparks":
			return _probe_weapon_sparks()
		"coin":
			return _probe_coin()
		"crystal":
			return _probe_crystal()
		"emissive_flash":
			return _probe_emissive_flash()
		"shell_light":
			return _probe_shell_light()
		"rim_material":
			# Low/medium no longer draw the rim dome (game.gd): warming it there
			# would link a variant the match never uses.
			if _quality() == "high" or _quality() == "unknown":
				return _probe_rim()
			return null
	return null


func _probe_label(font: Font, size: int, text: String, outline: int, color: Color, no_depth: bool) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font = font
	label.font_size = size
	label.pixel_size = 0.008 if font == UI_FONT else 0.0055
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = no_depth
	label.outline_size = outline
	label.outline_modulate = Color(0.0, 0.0, 0.0, 0.9)
	label.modulate = color
	return label


func _probe_stun_ring() -> MeshInstance3D:
	var torus := TorusMesh.new()
	torus.inner_radius = 0.55
	torus.outer_radius = 0.72
	torus.rings = 24
	torus.ring_segments = 8
	var ring := MeshInstance3D.new()
	ring.mesh = torus
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(1.0, 0.8, 0.25)
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.emission_enabled = true
	material.emission = Color(1.0, 0.65, 0.15)
	material.emission_energy_multiplier = 2.0
	ring.material_override = material
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return ring


func _probe_blob_shadow() -> MeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.9, 0.9)
	var shadow := MeshInstance3D.new()
	shadow.mesh = quad
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.0, 0.0, 0.0, 0.35)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	shadow.material_override = material
	shadow.rotation_degrees.x = -90.0
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return shadow


func _probe_burst() -> CPUParticles3D:
	var particles := CPUParticles3D.new()
	particles.amount = 16
	particles.lifetime = 0.6
	particles.one_shot = true
	particles.explosiveness = 0.95
	particles.direction = Vector3(0.0, 1.0, 0.0)
	particles.spread = 180.0
	particles.initial_velocity_min = 3.0
	particles.initial_velocity_max = 8.0
	particles.gravity = Vector3(0.0, -14.0, 0.0)
	particles.scale_amount_min = 0.4
	particles.scale_amount_max = 1.0
	var quad := QuadMesh.new()
	quad.size = Vector2(0.28, 0.28)
	particles.mesh = quad
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1.0, 0.9, 0.6, 0.9))
	gradient.set_color(1, Color(1.0, 0.4, 0.1, 0.0))
	particles.color_ramp = gradient
	var material := StandardMaterial3D.new()
	material.albedo_texture = load(TEXTURE_FALLBACK) as Texture2D
	material.emission_texture = material.albedo_texture
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.emission_enabled = true
	material.emission_energy_multiplier = 1.35
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.vertex_color_use_as_albedo = true
	particles.material_override = material
	particles.emitting = false
	return particles


func _probe_gpu_particles() -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.amount = 12
	particles.lifetime = 1.0
	particles.preprocess = 0.2
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 1.0
	process.direction = Vector3.UP
	process.spread = 180.0
	process.initial_velocity_min = 0.05
	process.initial_velocity_max = 0.25
	particles.process_material = process
	var dot := SphereMesh.new()
	dot.radius = 0.05
	dot.height = 0.1
	dot.radial_segments = 6
	dot.rings = 3
	var dot_material := StandardMaterial3D.new()
	dot_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dot_material.albedo_color = Color(1.0, 0.85, 0.45)
	dot_material.emission_enabled = true
	dot_material.emission = Color(1.0, 0.85, 0.45)
	dot_material.emission_energy_multiplier = 2.0
	dot.material = dot_material
	particles.draw_pass_1 = dot
	particles.emitting = false
	return particles


func _probe_soft_ring() -> MeshInstance3D:
	return FxUtils.soft_ground_glow(2.4, Color(1.0, 0.5, 0.25, 0.7), 0.0, 0.42)


func _probe_root_spike() -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.0
	mesh.bottom_radius = 0.22
	mesh.height = 1.0
	mesh.radial_segments = 6
	var spike := MeshInstance3D.new()
	spike.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.25, 0.85, 0.46, 1.0)
	material.emission_enabled = true
	material.emission = Color(0.12, 0.62, 0.3)
	material.emission_energy_multiplier = 1.4
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	spike.material_override = material
	return spike


func _probe_shell_beam() -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.22
	mesh.bottom_radius = 0.5
	mesh.height = 16.0
	mesh.radial_segments = 8
	var beam := MeshInstance3D.new()
	beam.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.85, 0.7, 1.0, 0.95)
	material.emission_enabled = true
	material.emission = Color(0.8, 0.6, 1.0)
	material.emission_energy_multiplier = 4.0
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam.material_override = material
	return beam


func _probe_projectile() -> Node3D:
	var root := Node3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.18
	sphere.height = 0.36
	sphere.radial_segments = 6
	sphere.rings = 3
	var orb := MeshInstance3D.new()
	orb.mesh = sphere
	var material := StandardMaterial3D.new()
	material.emission_enabled = true
	material.emission_energy_multiplier = 3.0
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	orb.material_override = material
	root.add_child(orb)
	var bolt_mesh := BoxMesh.new()
	bolt_mesh.size = Vector3(0.07, 0.07, 0.55)
	var bolt := MeshInstance3D.new()
	bolt.mesh = bolt_mesh
	bolt.material_override = material
	root.add_child(bolt)
	return root


func _probe_lightning() -> Node3D:
	var root := Node3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 1.0
	mesh.bottom_radius = 1.0
	mesh.height = 1.0
	mesh.radial_segments = 4
	for index in 2:
		var core_material := StandardMaterial3D.new()
		core_material.emission_enabled = true
		core_material.emission_energy_multiplier = 5.5 if index == 0 else 2.0
		core_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		core_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		core_material.no_depth_test = true
		if index == 1:
			core_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		var segment := MeshInstance3D.new()
		segment.mesh = mesh
		segment.material_override = core_material
		segment.scale = Vector3(0.08, 3.0, 0.08)
		root.add_child(segment)
	var flash_mesh := SphereMesh.new()
	flash_mesh.radius = 0.55
	flash_mesh.height = 1.1
	flash_mesh.radial_segments = 8
	flash_mesh.rings = 4
	var flash_material := StandardMaterial3D.new()
	flash_material.emission_enabled = true
	flash_material.emission_energy_multiplier = 4.5
	flash_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flash_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	flash_material.no_depth_test = true
	var flash := MeshInstance3D.new()
	flash.mesh = flash_mesh
	flash.material_override = flash_material
	flash.position.y = 1.5
	root.add_child(flash)
	var light := OmniLight3D.new()
	light.light_color = Color(0.55, 0.85, 1.0)
	light.light_energy = 7.0
	light.omni_range = 11.0
	light.shadow_enabled = false
	root.add_child(light)
	return root


func _probe_earthquake() -> MeshInstance3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.12, 0.065, 0.025, 0.95)
	material.emission_enabled = true
	material.emission = Color(0.65, 0.24, 0.035)
	material.emission_energy_multiplier = 1.8
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for crack_index in range(12):
		var angle := TAU * float(crack_index) / 12.0
		var direction := Vector3(cos(angle), 0.0, sin(angle))
		var perpendicular := Vector3(-direction.z, 0.0, direction.x)
		for section in range(5):
			var start_t := 0.08 + float(section) * 0.17
			var end_t := minf(0.96, start_t + 0.15)
			var start_point := direction * start_t + perpendicular * 0.08
			var end_point := direction * end_t + perpendicular * 0.08
			var width := lerpf(0.075, 0.025, start_t)
			surface.add_vertex(start_point + perpendicular * width)
			surface.add_vertex(start_point - perpendicular * width)
			surface.add_vertex(end_point + perpendicular * width)
			surface.add_vertex(end_point + perpendicular * width)
			surface.add_vertex(start_point - perpendicular * width)
			surface.add_vertex(end_point - perpendicular * width)
	surface.set_material(material)
	var cracks := MeshInstance3D.new()
	cracks.mesh = surface.commit()
	cracks.material_override = material
	return cracks


func _probe_crit_sparks() -> CPUParticles3D:
	var particles := CPUParticles3D.new()
	particles.amount = 26
	particles.lifetime = 0.5
	particles.fixed_fps = 30
	particles.local_coords = true
	particles.preprocess = 0.25
	particles.direction = Vector3(0.0, 0.0, -1.0)
	particles.spread = 180.0
	particles.initial_velocity_min = 0.2
	particles.initial_velocity_max = 0.65
	particles.radial_accel_min = -2.6
	particles.radial_accel_max = -1.8
	particles.damping_min = 0.3
	particles.damping_max = 0.8
	particles.gravity = Vector3.ZERO
	particles.scale_amount_min = 0.6
	particles.scale_amount_max = 1.2
	particles.color = Color(1.0, 0.28, 0.2)
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1.0, 0.4, 0.2, 0.9))
	gradient.set_color(1, Color(1.0, 0.1, 0.05, 0.0))
	particles.color_ramp = gradient
	particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	particles.emission_sphere_radius = 0.16
	var quad := QuadMesh.new()
	quad.size = Vector2(0.06, 0.06)
	particles.mesh = quad
	var material := StandardMaterial3D.new()
	material.albedo_texture = load(TEXTURE_FALLBACK) as Texture2D
	material.albedo_color = Color.WHITE
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.vertex_color_use_as_albedo = true
	material.disable_receive_shadows = true
	particles.material_override = material
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.3, 0.2)
	light.light_energy = 1.7
	light.omni_range = 3.2
	light.shadow_enabled = false
	particles.add_child(light)
	return particles


func _probe_weapon_glow() -> MeshInstance3D:
	var quad := QuadMesh.new()
	var glow := MeshInstance3D.new()
	glow.mesh = quad
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.albedo_texture = load(TEXTURE_FALLBACK) as Texture2D
	material.albedo_color = Color(1.0, 0.85, 0.4, 0.9)
	material.emission_enabled = true
	material.emission = Color(1.0, 0.7, 0.25)
	material.emission_energy_multiplier = 1.8
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	glow.material_override = material
	glow.scale = Vector3(2.8, 2.8, 1.0)
	return glow


func _probe_weapon_sparks() -> CPUParticles3D:
	var particles := CPUParticles3D.new()
	particles.amount = 12
	particles.lifetime = 0.5
	particles.emitting = false
	particles.mesh = QuadMesh.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.albedo_color = Color(1.0, 0.8, 0.35, 0.9)
	material.emission_enabled = true
	material.emission = Color(1.0, 0.72, 0.25)
	particles.material_override = material
	return particles


func _probe_coin() -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.22
	mesh.bottom_radius = 0.22
	mesh.height = 0.075
	mesh.radial_segments = 12
	var coin := MeshInstance3D.new()
	coin.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(1.0, 0.68, 0.12)
	material.metallic = 0.78
	material.roughness = 0.22
	material.emission_enabled = true
	material.emission = Color(1.0, 0.48, 0.04)
	material.emission_energy_multiplier = 0.8
	coin.material_override = material
	return coin


func _probe_crystal() -> Node3D:
	var packed := load("res://assets/models/detail-crystal.glb") as PackedScene
	if packed == null:
		return null
	var crystal := packed.instantiate() as Node3D
	if crystal == null:
		return null
	for node in crystal.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if mesh_instance != null and mesh_instance.mesh != null:
			var material := StandardMaterial3D.new()
			material.roughness = 0.22
			material.metallic = 0.25
			material.emission_enabled = true
			material.emission = Color(0.16, 0.68, 1.0)
			material.emission_energy_multiplier = 1.8
			mesh_instance.material_override = material
	return crystal


func _probe_emissive_flash() -> MeshInstance3D:
	var probe := MeshInstance3D.new()
	probe.mesh = SphereMesh.new()
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(1.0, 0.95, 0.9)
	material.emission_enabled = true
	material.emission = Color.WHITE
	material.emission_energy_multiplier = 1.6
	probe.material_override = material
	return probe


func _probe_shell_light() -> Node3D:
	var root := Node3D.new()
	var bubble := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 1.2
	sphere.height = 2.4
	bubble.mesh = sphere
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.68, 0.35, 1.0, 0.35)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.emission_enabled = true
	material.emission = Color(0.68, 0.35, 1.0)
	material.emission_energy_multiplier = 1.2
	bubble.material_override = material
	root.add_child(bubble)
	var light := OmniLight3D.new()
	light.light_color = Color(0.68, 0.35, 1.0)
	light.light_energy = 3.5
	light.omni_range = 5.0
	light.shadow_enabled = false
	root.add_child(light)
	return root


func _probe_rim() -> MeshInstance3D:
	var dome := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 2.0
	sphere.height = 4.0
	dome.mesh = sphere
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.42, 0.72, 1.0, 0.012)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.roughness = 0.9
	material.rim_enabled = true
	material.rim = 0.25
	material.rim_tint = 0.35
	dome.material_override = material
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return dome


func _probe_shader(shader: Shader) -> Node3D:
	if shader == null:
		return null
	var quad := MeshInstance3D.new()
	var mesh := QuadMesh.new()
	mesh.size = Vector2(1.6, 1.6)
	quad.mesh = mesh
	var material := ShaderMaterial.new()
	material.shader = shader
	quad.material_override = material
	return quad


# --- viewport / camera ------------------------------------------------------

func _attach_viewport(host: Node) -> void:
	_cleanup_viewport()
	_viewport = SubViewport.new()
	_viewport.name = "WarmSchedulerViewport"
	_viewport.size = VIEWPORT_SIZE
	_viewport.own_world_3d = false
	_viewport.transparent_bg = false
	_viewport.msaa_3d = Viewport.MSAA_DISABLED
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	host.add_child(_viewport)
	_camera = Camera3D.new()
	_camera.name = "WarmSchedulerCamera"
	_camera.fov = 60.0
	_camera.near = 0.05
	_camera.far = 500.0
	_camera.position = PROBE_ORIGIN + Vector3(0.0, 1.0, 5.0)
	_viewport.add_child(_camera)
	_camera.look_at(PROBE_ORIGIN + Vector3(0.0, 1.0, 0.0), Vector3.UP)
	_camera.current = true
	_holder = Node3D.new()
	_holder.name = "WarmSchedulerHolder"
	_viewport.add_child(_holder)
	# The match renders with ArenaKit.apply_perf_look: flat BG, ambient color,
	# no glow/fog/sky/reflections and shadowless lights. The lobby's shared
	# World3D has no Environment at all, so a mesh drawn there would link a
	# different spatial variant than the match. Add the same flat environment
	# and key lights, but only when the shared world has none.
	var world := _viewport.find_world_3d()
	if world != null and world.environment == null:
		var env := Environment.new()
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.045, 0.06, 0.11)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.52, 0.6, 0.74)
		env.ambient_light_energy = 0.4
		env.ambient_light_sky_contribution = 0.0
		env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
		env.glow_enabled = false
		env.fog_enabled = false
		env.ssao_enabled = false
		env.ssil_enabled = false
		env.volumetric_fog_enabled = false
		env.tonemap_mode = Environment.TONE_MAPPER_ACES
		_warm_env = WorldEnvironment.new()
		_warm_env.name = "WarmSchedulerEnvironment"
		_warm_env.environment = env
		_viewport.add_child(_warm_env)
	_key_light = DirectionalLight3D.new()
	_key_light.name = "WarmSchedulerKey"
	_key_light.rotation_degrees = Vector3(-45.0, -30.0, 0.0)
	_key_light.light_energy = 1.0
	_key_light.shadow_enabled = false
	_viewport.add_child(_key_light)
	_fill_light = DirectionalLight3D.new()
	_fill_light.name = "WarmSchedulerFill"
	_fill_light.rotation_degrees = Vector3(-8.0, 138.0, 0.0)
	_fill_light.light_energy = 0.35
	_fill_light.light_color = Color(0.7, 0.82, 1.0)
	_fill_light.shadow_enabled = false
	_viewport.add_child(_fill_light)


func _cleanup_viewport() -> void:
	var root := _active.get("root") as Node
	if root != null and is_instance_valid(root):
		root.free()
	var probe := _active.get("probe") as Node
	if probe != null and is_instance_valid(probe):
		probe.free()
	_active.clear()
	_needs_clear = false
	_measured_draw = false
	if _viewport != null and is_instance_valid(_viewport):
		_viewport.free()
	_viewport = null
	_camera = null
	_holder = null
	_warm_env = null
	_key_light = null
	_fill_light = null
	if _canvas != null and is_instance_valid(_canvas):
		_canvas.free()
	_canvas = null
	_canvas_layer = null


func _cleanup_if_scene_changed() -> void:
	if _host == null or not is_instance_valid(_host) or not _host.is_inside_tree():
		_enabled = false
		_host = null
		_cleanup_viewport()


func _frame_camera_for_instance(instance: Node3D, units: Array) -> Dictionary:
	var box := AABB()
	var has_box := false
	for unit in units:
		var node := unit.get("node") as Node3D
		if node == null or not is_instance_valid(node) or not node is GeometryInstance3D:
			continue
		var geometry := node as GeometryInstance3D
		var local_box := geometry.get_aabb()
		if local_box.size == Vector3.ZERO:
			continue
		var world_box := node.global_transform * local_box
		if has_box:
			box = box.merge(world_box)
		else:
			box = world_box
			has_box = true
	if not has_box:
		return {"center": instance.global_position + Vector3(0.0, 1.0, 0.0), "distance": 4.0}
	var center := box.get_center()
	var radius := maxf(box.size.length() * 0.55, 0.6)
	var distance := radius / tan(deg_to_rad(_camera.fov * 0.5)) * 1.15
	return {"center": center, "distance": distance}


func _focus_camera_for_node(node: Node3D) -> void:
	var center := node.global_position + Vector3(0.0, 0.3, 0.0)
	var distance := 3.0
	if node is GeometryInstance3D:
		var box := (node as GeometryInstance3D).get_aabb()
		if box.size != Vector3.ZERO:
			var world_box := node.global_transform * box
			center = world_box.get_center()
			distance = maxf(world_box.size.length() * 0.55, 0.6) / tan(deg_to_rad(_camera.fov * 0.5)) * 1.15
	_aim_camera(center, distance)


func _focus_camera_for_unit(unit: Dictionary) -> void:
	var node := unit.get("node") as Node3D
	if node == null or not is_instance_valid(node):
		return
	if node is GeometryInstance3D:
		var geometry := node as GeometryInstance3D
		var box := geometry.get_aabb()
		if box.size != Vector3.ZERO:
			var world_box := node.global_transform * box
			var center := world_box.get_center()
			var distance := maxf(world_box.size.length() * 0.6, 0.6) / tan(deg_to_rad(_camera.fov * 0.5)) * 1.2
			_aim_camera(center, distance)
			return
	_aim_camera(node.global_position + Vector3(0.0, 0.2, 0.0), 3.0)


func _aim_camera(center: Vector3, distance: float) -> void:
	if _camera == null or not is_instance_valid(_camera):
		return
	var direction := Vector3(0.55, 0.35, 1.0).normalized()
	_camera.position = center + direction * maxf(distance, 1.0)
	_camera.look_at(center, Vector3.UP)


# --- reporting --------------------------------------------------------------

func _maybe_report() -> void:
	var now := Time.get_ticks_usec()
	if now - _last_report_usec < REPORT_INTERVAL_MS * 1000:
		return
	_last_report_usec = now
	print(
		"[WarmSched] PROGRESS mode=%s done=%d/%d units=%d remaining=%d p95=%.1f max=%.1f overhead_p95=%.1f overhead_max=%.1f slow=%d stall=%d backoff=%d"
		% [
			_mode, _done_count(), _steps.size(), _units_drawn, _remaining_count(),
			_percentile(0.95), _max_sample(),
			_percentile_of(_overhead_samples, 0.95), _max_of(_overhead_samples),
			_slow_frames, _stall_frames, _backoffs,
		]
	)


func _done_count() -> int:
	var count := 0
	for step in _steps:
		if _done.has(String(step.get("id", ""))):
			count += 1
	return count


func _remaining_count() -> int:
	return maxi(0, _steps.size() - _done_count() - _failed.size())


func _percentile(ratio: float) -> float:
	if _samples.is_empty():
		return 0.0
	var sorted := _samples.duplicate()
	sorted.sort()
	var index := int(ceil(ratio * float(sorted.size()))) - 1
	return float(sorted[clampi(index, 0, sorted.size() - 1)])


func _percentile_of(values: Array[float], ratio: float) -> float:
	if values.is_empty():
		return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	var index := int(ceil(ratio * float(sorted.size()))) - 1
	return float(sorted[clampi(index, 0, sorted.size() - 1)])


func _max_of(values: Array[float]) -> float:
	var top := 0.0
	for value in values:
		top = maxf(top, float(value))
	return top


func _max_sample() -> float:
	var max_value := 0.0
	for value in _samples:
		max_value = maxf(max_value, float(value))
	return max_value


func _quality() -> String:
	var profile := get_node_or_null("/root/DeviceProfile")
	if profile != null and profile.has_method("effective_quality"):
		return String(profile.call("effective_quality"))
	return "unknown"


# --- helpers ----------------------------------------------------------------

func _single_surface_mesh(mesh: ArrayMesh, surface: int) -> ArrayMesh:
	var arrays := mesh.surface_get_arrays(surface)
	if arrays.is_empty():
		return null
	var single := ArrayMesh.new()
	var blend_shapes := mesh.surface_get_blend_shape_arrays(surface)
	if blend_shapes.size() != mesh.get_blend_shape_count():
		return null
	single.add_surface_from_arrays(
		mesh.surface_get_primitive_type(surface),
		arrays,
		blend_shapes,
		{},
		mesh.surface_get_format(surface)
	)
	var material := mesh.surface_get_material(surface)
	if material != null:
		single.surface_set_material(0, material)
	return single
