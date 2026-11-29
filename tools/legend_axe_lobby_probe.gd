extends Node3D

## Lobby/inventory + shop-card proof for the generated legendary axe (item 17).
## Read-only: opens the real Lobby scene, equips 17 in memory, opens the player
## menu and the shard shop, then saves screenshots. No purchase, no network.

const OUT_DIR := "user://ui_shots"
var lobby: Control


func _ready() -> void:
	NetworkClient.api_base_url = "http://127.0.0.1:9"
	MetaProgression.player_id = 424242
	MetaProgression.player_nickname = "Александр77"
	MetaProgression.nickname_custom = true
	MetaProgression.profile_loaded = true
	MetaProgression.sky_shards = 5000
	MetaProgression.matches_played = 128
	MetaProgression.novice = false
	MetaProgression.char_levels = {"warrior": 7, "mage": 5, "fairy": 4}
	MetaProgression.unlocked_weapons.assign([1, 2, 3, 4, 5, 6, 7, 8, 9, 14, 15, 17, 101, 102])
	MetaProgression.equipped_weapons = {"warrior": 17, "mage": 15, "fairy": 5}
	MetaProgression.equipped_skins = {"warrior": 0, "mage": 0, "fairy": 0}

	DisplayServer.window_set_size(Vector2i(1600, 900))
	lobby = (load("res://scenes/Lobby.tscn") as PackedScene).instantiate() as Control
	add_child(lobby)
	for i in 20:
		await get_tree().process_frame

	# 1. Player menu / wardrobe with the axe equipped.
	lobby.set("selected_class", 0)
	lobby.call("_refresh_selection")
	if lobby.has_method("_refresh_hero_preview"):
		lobby.call("_refresh_hero_preview")
	for i in 3:
		await get_tree().process_frame
	lobby.call("_open_player_menu")
	for i in 10:
		await get_tree().process_frame
	if lobby.has_method("_refresh_hero_preview"):
		lobby.call("_refresh_hero_preview")
	for i in 6:
		await get_tree().process_frame
	await _shot("axe17_lobby_inventory")
	var preview = lobby.get("preview_hero")
	if preview != null:
		var weapon = preview.get("weapon_instance")
		print("LOBBY_PREVIEW_WEAPON ", weapon.name if weapon != null else "<none>",
			" equipped=", MetaProgression.get_equipped_weapon("warrior"))
		var meshes = preview.find_children("*", "MeshInstance3D", true, false)
		print("LOBBY_PREVIEW_MESHES ", meshes.size())
		for node in meshes:
			var mesh := node as MeshInstance3D
			if mesh.name.contains("LegendaryAxe"):
				print("LOBBY_AXE_MESH ", mesh.name, " aabb=", mesh.get_aabb())
	lobby.call("_close_player_menu")
	for i in 4:
		await get_tree().process_frame

	# 2. Shard shop, warrior tab, second page: cards 16, 17 and a skin.
	lobby.call("_open_shard_shop")
	for i in 6:
		await get_tree().process_frame
	lobby.call("_select_shop_hero", 2)
	for i in 4:
		await get_tree().process_frame
	lobby.call("_change_shop_page", 1)
	for i in 6:
		await get_tree().process_frame
	await _shot("axe17_shop_warrior_page2")

	var card := lobby.find_child("ShopCard_weapon17", true, false) as Control
	var button := lobby.find_child("ShopBuy_weapon17", true, false) as Button
	print("CARD17 ", card)
	if card != null:
		print("CARD17_RECT ", card.get_global_rect())
		print("CARD17_LABELS ", _labels_text(card))
		for node in card.find_children("*", "TextureRect", true, false):
			var tr := node as TextureRect
			if tr.texture != null:
				print("CARD17_TEXTURE ", tr.name, " path=", tr.texture.resource_path,
					" size=", tr.texture.get_size())
		var image := get_viewport().get_texture().get_image()
		var rect := Rect2i(Vector2i(card.get_global_rect().position), Vector2i(card.get_global_rect().size))
		rect = rect.intersection(Rect2i(Vector2i.ZERO, image.get_size()))
		var crop := image.get_region(rect)
		var crop_path := OUT_DIR + "/axe17_shop_card17.png"
		crop.save_png(crop_path)
		print("CARD17_CROP ", crop_path, " ", crop.get_size())
	if button != null:
		print("CARD17_BUTTON text=", button.text, " disabled=", button.disabled)
	var icon := load("res://ui/shop/weapons/legendary_axe.png") as Texture2D
	print("ICON17 ", icon, " size=", icon.get_size() if icon != null else Vector2i.ZERO)
	print("AXE17_LOBBY_PROBE_DONE")
	get_tree().quit()


func _labels_text(node: Node) -> Array:
	var texts: Array = []
	for child in node.get_children():
		if child is Label:
			texts.append((child as Label).text)
		texts.append_array(_labels_text(child))
	return texts


func _shot(screen_name: String) -> void:
	for i in 2:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var image := get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [OUT_DIR, screen_name]
	var error := image.save_png(path)
	print("SHOT ", screen_name, " ", image.get_size(), " ", path, " err=", error)
