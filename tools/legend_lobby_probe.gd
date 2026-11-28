extends Node3D

## Lobby/wardrobe shots with the new weapons actually equipped. The 3D hero in
## the player menu is the same HeroUnit path the lobby uses, including the
## WeaponCatalog hand attachment.

const OUT_DIR := "user://ui_shots"
var lobby: Control


func _ready() -> void:
	NetworkClient.api_base_url = "http://127.0.0.1:9"
	MetaProgression.player_id = 424242
	MetaProgression.player_nickname = "Александр77"
	MetaProgression.nickname_custom = true
	MetaProgression.profile_loaded = true
	MetaProgression.sky_shards = 195321
	MetaProgression.matches_played = 128
	MetaProgression.novice = false
	MetaProgression.char_levels = {"warrior": 7, "mage": 5, "fairy": 4}
	MetaProgression.unlocked_weapons.assign([1, 2, 3, 4, 5, 6, 7, 8, 9, 14, 15, 101, 102])

	DisplayServer.window_set_size(Vector2i(1600, 900))
	lobby = (load("res://scenes/Lobby.tscn") as PackedScene).instantiate() as Control
	add_child(lobby)
	for i in 20:
		await get_tree().process_frame

	await _show_hero(0, 14, "warrior")
	await _show_hero(1, 15, "mage")
	print("LEGEND_LOBBY_PROBE_DONE")
	get_tree().quit()


func _show_hero(hero_class: int, weapon_id: int, tag: String) -> void:
	var key: String = ["warrior", "mage", "fairy"][hero_class]
	MetaProgression.equipped_weapons[key] = weapon_id
	MetaProgression.equipped_skins[key] = 0
	lobby.set("selected_class", hero_class)
	lobby.call("_refresh_selection")
	if lobby.has_method("_refresh_hero_preview"):
		lobby.call("_refresh_hero_preview")
	for i in 3:
		await get_tree().process_frame
	lobby.call("_open_player_menu")
	for i in 6:
		await get_tree().process_frame
	if lobby.has_method("_refresh_hero_preview"):
		lobby.call("_refresh_hero_preview")
	for i in 6:
		await get_tree().process_frame
	await _shot("shop_new_lobby_%s_%d" % [tag, weapon_id])
	var preview = lobby.get("preview_hero")
	if preview != null:
		var weapon = preview.get("weapon_instance")
		print("LOBBY ", tag, " preview weapon=", weapon.name if weapon != null else "<none>",
			" equipped=", MetaProgression.get_equipped_weapon(key))
	lobby.call("_close_player_menu")
	for i in 4:
		await get_tree().process_frame


func _shot(screen_name: String) -> void:
	for i in 2:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var image := get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [OUT_DIR, screen_name]
	image.save_png(path)
	print("SHOT ", screen_name, " ", image.get_size(), " ", path)
