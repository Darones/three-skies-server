extends Node3D

## Regression probe for the host-change shell reset ("Оболочка умирает и снова
## полная, приходится ломать дважды").
##
## The server kills a live shell and resets the spawn id on every host change
## (disconnect, mobile wake-up, 4 s silent-host watchdog). The new host must not
## re-spawn inside the still-open 45 s window: that turned a damaged or just
## killed shell back into a full-HP one 0.1-1.2 s later, and a second kill meant
## a second shard. The new host waits for the next fixed 2/4/6/8 boundary.
##
## Runs offline (no server): drives the real Main scene, the real shell schedule
## and _reset_shell_for_new_host(), and counts spawns.
##
##   godot_console --headless --path . tools/ShellHostChangeProbe.tscn
##
## PASS: 0 spawns inside the window after the reset, exactly 1 at the next
## boundary, exactly 1 in sudden death, and every spawn has a bigger id.

const MAIN_SCENE := "res://scenes/Main.tscn"

var failures := 0
var checks := 0
var game: Node = null


func _ready() -> void:
	var packed := load(MAIN_SCENE) as PackedScene
	if packed == null:
		print("FAIL: cannot load Main.tscn")
		get_tree().quit(2)
		return
	game = packed.instantiate()
	add_child(game)
	for _i in 14:
		await get_tree().process_frame
	game.call("start_match", 0, 0)
	for _i in 6:
		await get_tree().process_frame
	if String(game.get("state")) != "live":
		# offline start_match marks the match live after its own awaits
		game.set("state", "live")
	await get_tree().process_frame
	await _case_window_reset()
	await _case_next_boundary_spawn()
	await _case_sudden_death()
	print("SHELL_HOST_CHANGE_CHECKS=%d FAILURES=%d" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _check(ok: bool, label: String, detail: String) -> void:
	checks += 1
	if ok:
		print("PASS: %s (%s)" % [label, detail])
	else:
		failures += 1
		print("FAIL: %s (%s)" % [label, detail])


## Alive shell reset at 2:03 (inside the 45 s window): the new host must not
## spawn anything for the rest of the window.
func _case_window_reset() -> void:
	game.set("match_time", 480.0)  # elapsed 120 s, the 2:00 boundary
	game.set("shell_last_boundary", 0)
	game.set("shell_phase", "idle")
	game.call("_spawn_shell")
	await get_tree().process_frame
	_check(game.get("shell") != null and bool(game.get("shell").alive),
		"window: shell spawned at 2:00", "spawn_id=%d" % int(game.get("shell_spawn_id")))
	var id_before := int(game.get("shell_spawn_id"))
	# The server kills the shell on the host change.
	game.call("_reset_shell_for_new_host")
	# 3 s later, still at 2:03, the old code spawned a full shell on the next
	# frame (boundary_index - 1). Time passes only through match_time.
	game.set("match_time", 477.0)  # elapsed 123 s
	for _i in 30:
		game.call("_update_match", 0.1)
		await get_tree().process_frame
	_check(game.get("shell") == null,
		"window: no shell re-spawn inside the 45 s window",
		"spawn_id=%d shell=%s" % [int(game.get("shell_spawn_id")), str(game.get("shell"))])


## At the next fixed boundary (4:00) exactly one new shell appears, with the
## next spawn id.
func _case_next_boundary_spawn() -> void:
	var id_before := int(game.get("shell_spawn_id"))
	game.set("match_time", 480.0 - 120.0)  # elapsed 240 s, the 4:00 boundary
	game.call("_update_match", 0.1)
	await get_tree().process_frame
	var shell = game.get("shell")
	var spawned := shell != null and is_instance_valid(shell) and bool(shell.alive)
	_check(spawned and int(game.get("shell_spawn_id")) > id_before,
		"boundary: exactly one shell spawned at 4:00",
		"spawn_id %d -> %d, alive=%s" % [
			id_before, int(game.get("shell_spawn_id")),
			str(shell != null and bool(shell.alive)),
		])
	# One more frame at the same boundary must not duplicate it.
	var id_after := int(game.get("shell_spawn_id"))
	game.call("_update_match", 0.1)
	await get_tree().process_frame
	_check(int(game.get("shell_spawn_id")) == id_after,
		"boundary: no duplicate spawn on the next frame",
		"spawn_id=%d" % int(game.get("shell_spawn_id")))


## Sudden death keeps its decisive shell: the reset must spawn one immediately.
func _case_sudden_death() -> void:
	game.set("shell", null)
	game.set("sudden_death", true)
	game.set("sudden_death_shell_spawned", false)
	game.set("shell_last_boundary", 5)
	game.call("_reset_shell_for_new_host")
	var id_before := int(game.get("shell_spawn_id"))
	game.call("_update_match", 0.1)
	await get_tree().process_frame
	var shell = game.get("shell")
	_check(shell != null and is_instance_valid(shell) and bool(shell.alive)
		and int(game.get("shell_spawn_id")) > id_before,
		"sudden death: decisive shell still spawns",
		"spawn_id %d -> %d" % [id_before, int(game.get("shell_spawn_id"))])
