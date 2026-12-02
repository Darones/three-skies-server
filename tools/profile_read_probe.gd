extends Node

## DIAGNOSTIC ONLY. Boots the game's own autoloads, reads the local profile and
## the server profile for the given account, print both. Used to prove what a
## fresh client start sees (persistence check after a match).
##
##   godot_console --path . tools/ProfileReadProbe.tscn -- --pid=1 --token=... \
##     --name=ЦиклТест --out=res://docs/diag-cycle/profile_read.json

var player_id := 0
var token := ""
var player_name := ""
var out_path := ""


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--pid="):
			player_id = int(arg.trim_prefix("--pid="))
		elif arg.begins_with("--token="):
			token = arg.trim_prefix("--token=")
		elif arg.begins_with("--name="):
			player_name = arg.trim_prefix("--name=")
		elif arg.begins_with("--out="):
			out_path = arg.trim_prefix("--out=")

	var local_before := _snapshot("local_on_boot")
	var saved_id := int(MetaProgression.player_id)
	MetaProgression.player_id = player_id if player_id > 0 else saved_id
	MetaProgression.session_token = token if not token.is_empty() else MetaProgression.session_token
	NetworkClient.session_token = MetaProgression.session_token
	MetaProgression.profile_loaded = false
	var started := Time.get_ticks_msec()
	while not MetaProgression.profile_loaded and Time.get_ticks_msec() - started < 12000:
		await get_tree().process_frame
	var after := _snapshot("after_server_profile")
	after["saved_player_id_on_boot"] = saved_id
	after["local_before"] = local_before
	after["profile_loaded"] = MetaProgression.profile_loaded
	print("PROFILE_READ=", JSON.stringify(after))
	if not out_path.is_empty():
		var dir := out_path.get_base_dir()
		if not dir.is_empty():
			DirAccess.make_dir_recursive_absolute(dir)
		var file := FileAccess.open(out_path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(after, "  "))
			file.close()
	get_tree().quit(0)


func _snapshot(label: String) -> Dictionary:
	var stats: Dictionary = MetaProgression.stats_for("all")
	return {
		"label": label,
		"player_id": MetaProgression.player_id,
		"nickname": MetaProgression.player_nickname,
		"sky_shards": int(MetaProgression.sky_shards),
		"matches_played": int(MetaProgression.matches_played),
		"account_level": int(MetaProgression.account_level),
		"char_levels": MetaProgression.char_levels.duplicate(),
		"char_xps": MetaProgression.char_xps.duplicate(),
		"unlocked_weapons": MetaProgression.unlocked_weapons.duplicate(),
		"equipped_weapons": MetaProgression.equipped_weapons.duplicate(),
		"equipped_skins": MetaProgression.equipped_skins.duplicate(),
		"tutorial_completed": MetaProgression.tutorial_completed,
		"tutorial_skipped": MetaProgression.tutorial_skipped,
		"stats_all": stats.duplicate(),
	}
