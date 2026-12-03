extends Node

## AppFocus audio probe (headless).
##
## Run:
##   godot_console --headless --path . tools/AppFocusAudioProbe.tscn
##
## Guards the 2026-12-03 regression: two Master-mute owners (game.gd blur
## handler + AppFocus) restored a poisoned `is_bus_mute` snapshot and the sound
## stayed off after returning to the tab. Checks:
##   * game.gd no longer touches the Master bus;
##   * hide -> show mutes once and unmutes on return, immediately and after the
##     deferred pass;
##   * a late stale mute (same frame) is repaired by the deferred pass;
##   * volume slider at 0 keeps Master muted (that is the player's choice);
##   * overlay pause/resume follows the same single-owner rule.
##
## Prints PASS/FAIL, "APPFOCUS_AUDIO_CHECKS=n FAILURES=m" and exits 1 on FAIL.

const MASTER := "Master"

var checks := 0
var failures := 0
var bus := -1
var focus: Node = null
var saved_volume_db := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame

	bus = AudioServer.get_bus_index(MASTER)
	focus = get_node_or_null("/root/AppFocus")
	saved_volume_db = AudioServer.get_bus_volume_db(bus) if bus >= 0 else 0.0

	_check(focus != null, "AppFocus autoload is present")
	_check(bus >= 0, "Master bus exists")
	if focus == null or bus < 0:
		_finish()
		return

	_check_single_owner()

	# --- hide -> show (lobby and combat share this path) --------------------
	_set_volume(1.0, false)
	focus.call("_sync_hidden", true)
	_check(AudioServer.is_bus_mute(bus), "hidden: Master is muted")
	focus.call("_sync_hidden", false)
	_check(not AudioServer.is_bus_mute(bus), "returned: Master is unmuted at once")
	await _frames(3)
	_check(not AudioServer.is_bus_mute(bus), "returned: Master stays unmuted after the deferred pass")

	# --- a stale mute landing in the same frame is repaired -----------------
	focus.call("_unmute_master")
	AudioServer.set_bus_mute(bus, true)
	_check(AudioServer.is_bus_mute(bus), "stale mute applied after the immediate restore")
	await _frames(3)
	_check(not AudioServer.is_bus_mute(bus), "deferred pass repairs the stale mute")

	# --- player's volume slider at 0 ---------------------------------------
	_set_volume(0.0, true)
	focus.call("_sync_hidden", true)
	focus.call("_sync_hidden", false)
	await _frames(3)
	_check(AudioServer.is_bus_mute(bus), "volume 0: Master stays muted after returning")

	# --- overlay pause/resume ----------------------------------------------
	_set_volume(1.0, false)
	focus.call("pause_for_overlay", "probe")
	_check(AudioServer.is_bus_mute(bus), "overlay: Master is muted")
	focus.call("resume_after_overlay", "probe")
	_check(not AudioServer.is_bus_mute(bus), "overlay closed: Master is unmuted")
	await _frames(3)
	_check(not AudioServer.is_bus_mute(bus), "overlay closed: Master stays unmuted")

	_set_volume(saved_volume_db, false)
	_finish()


## game.gd must not be a second Master-mute owner; the snapshot that poisoned
## the restore must be gone from app_focus.gd.
func _check_single_owner() -> void:
	var game_source := _read_text("res://scripts/game.gd")
	_check(
		not game_source.contains("set_bus_mute"),
		"game.gd does not mute the Master bus"
	)
	_check(
		not game_source.contains("_mute_master_for_blur"),
		"game.gd has no blur mute helper"
	)
	var focus_source := _read_text("res://scripts/app_focus.gd")
	_check(
		not focus_source.contains("_master_mute_before"),
		"app_focus.gd no longer restores an is_bus_mute snapshot"
	)


func _read_text(path: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	return file.get_as_text()


func _set_volume(linear: float, mute: bool) -> void:
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(linear, 0.0001)))
	AudioServer.set_bus_mute(bus, mute)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _check(ok: bool, label: String) -> void:
	checks += 1
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _finish() -> void:
	print("APPFOCUS_AUDIO_CHECKS=%d FAILURES=%d" % [checks, failures])
	print("APPFOCUS_AUDIO_RESULT=", "FAIL" if failures > 0 else "PASS")
	get_tree().quit(1 if failures > 0 else 0)
