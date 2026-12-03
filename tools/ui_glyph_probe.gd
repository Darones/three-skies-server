extends Node3D

## UI glyph probe: every visible piece of text must only use glyphs the bundled
## Philosopher font actually contains, and the rarity marker must be a drawn
## diamond rather than a "◆" label.
##
##   godot_console --path . tools/UiGlyphProbe.tscn -- --layout=1440x734
##   godot_console --path . tools/UiGlyphProbe.tscn -- --layout=844x390 --mobile
##
## Walks the lobby, the shop for all three heroes (every page), the inventory,
## the rules panel and the settings panel. Prints one line per failure plus
## summaries:
##   UI_GLYPH checks pass=N fail=M
##   UI_GLYPH_RESULT=PASS|FAIL
## Screenshots land in user://ui_shots/glyph_<screen>_<tag>.png.

const SHOT_DIR := "user://ui_shots"
const SkinCatalog := preload("res://scripts/skin_catalog.gd")

var checks := 0
var failures := 0
var tag := "desktop"
var mobile := false
var lobby: Control


func _ready() -> void:
	var target := Vector2i(1440, 734)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--layout="):
			var parts := arg.trim_prefix("--layout=").split("x")
			if parts.size() == 2:
				target = Vector2i(int(parts[0]), int(parts[1]))
		elif arg == "--mobile":
			mobile = true
	if mobile or target.x < 500:
		mobile = true
		DeviceProfile.mobile_ui = true
		DeviceProfile.touch_controls = true
		get_tree().root.content_scale_size = Vector2i(960, 540)
	else:
		get_tree().root.content_scale_size = target
	DisplayServer.window_set_size(target)
	tag = "mobile" if mobile else "desktop"
	for i in 3:
		await get_tree().process_frame

	_seed_player()
	lobby = (load("res://scenes/Lobby.tscn") as PackedScene).instantiate() as Control
	add_child(lobby)
	for i in 20:
		await get_tree().process_frame
	MetaProgression.profile_loaded = true
	lobby.call("_refresh_shop")
	lobby.call("_refresh_player_menu")

	await _check_lobby()
	await _check_shop()
	await _check_inventory()
	await _check_rules()
	await _check_settings()

	print("UI_GLYPH checks pass=%d fail=%d" % [checks - failures, failures])
	print("UI_GLYPH_RESULT=%s" % ("PASS" if failures == 0 else "FAIL"))
	print("UI_GLYPH_DIR=", ProjectSettings.globalize_path(SHOT_DIR))
	get_tree().quit(1 if failures > 0 else 0)


func _seed_player() -> void:
	# Closed local port: the probe never touches the live server.
	NetworkClient.api_base_url = "http://127.0.0.1:9"
	MetaProgression.player_id = 424242
	MetaProgression.player_nickname = "Александр77"
	MetaProgression.nickname_custom = true
	MetaProgression.profile_loaded = true
	MetaProgression.sky_shards = 195321
	MetaProgression.account_level = 7
	MetaProgression.matches_played = 128
	MetaProgression.char_levels = {"warrior": 7, "mage": 5, "fairy": 4}
	MetaProgression.char_xps = {"warrior": 650, "mage": 210, "fairy": 0}
	# Every skin is owned (unlock ids 101..107), so the wardrobe cards render
	# their unlocked state; no weapon is sold or owned any more.
	var owned: Array = []
	for skin_id in SkinCatalog.ORDER:
		owned.append(SkinCatalog.unlock_id(int(skin_id)))
	MetaProgression.unlocked_weapons.assign(owned)
	MetaProgression.equipped_weapons = {"warrior": 0, "mage": 0, "fairy": 0}
	MetaProgression.equipped_skins = {"warrior": 1, "mage": 0, "fairy": 0}
	MetaProgression.stats_all = {
		"matches": 128, "wins": 77, "kills": 12345, "deaths": 3210,
		"damage": 1234567, "shells": 89, "crystals": 45,
		"xp": 9876543, "shards": 54321,
	}


func _check_lobby() -> void:
	for i in 6:
		await get_tree().process_frame
	_scan_text(lobby, "lobby")
	await _shot("lobby")


func _check_shop() -> void:
	lobby.call("_open_shard_shop")
	# Shop tabs: 0 = Охотница, 1 = Маг, 2 = Воин.
	var hero_keys := {2: "warrior", 1: "mage", 0: "fairy"}
	for hero in [2, 1, 0]:
		lobby.call("_select_shop_hero", hero)
		for i in 4:
			await get_tree().process_frame
		var hero_name := String(hero_keys[hero])
		var pages := int(lobby.call("_shop_page_count"))
		for page in pages:
			if page > 0:
				lobby.call("_change_shop_page", 1)
				for i in 3:
					await get_tree().process_frame
			var screen := "shop_%s_p%d" % [hero_name, page]
			_scan_text(lobby, screen)
			_check_rarity_gems(lobby, screen)
			_check_shop_card_gems(lobby, screen)
			if page == 0:
				await _shot("shop_" + hero_name)
				await _shot_gem_zoom("shop_" + hero_name)
		lobby.call("_change_shop_page", -pages)
	lobby.call("_close_shard_shop")
	for i in 3:
		await get_tree().process_frame


func _check_inventory() -> void:
	lobby.call("_open_player_menu")
	for i in 8:
		await get_tree().process_frame
	_scan_text(lobby, "inventory")
	_check_rarity_gems(lobby, "inventory")
	_check_inventory_card_gems(lobby)
	await _shot("inventory")
	await _shot_gem_zoom("inventory")
	var scroll := (lobby.get("player_menu_panel") as Control).find_child("InventoryScroll", true, false) as ScrollContainer
	if scroll != null:
		scroll.scroll_vertical = 100000
		for i in 6:
			await get_tree().process_frame
		_scan_text(lobby, "inventory_bottom")
		await _shot("inventory_bottom")
		scroll.scroll_vertical = 0
	lobby.call("_close_player_menu")
	for i in 3:
		await get_tree().process_frame


func _check_rules() -> void:
	lobby.call("_open_rules")
	for i in 8:
		await get_tree().process_frame
	await get_tree().create_timer(0.2).timeout
	_scan_text(lobby, "rules")
	await _shot("rules")
	var panel := lobby.get("rules_panel") as Control
	var scroll := panel.find_child("RulesScroll", true, false) as ScrollContainer if panel != null else null
	if scroll != null:
		scroll.scroll_vertical = 100000
		for i in 6:
			await get_tree().process_frame
		_scan_text(lobby, "rules_bottom")
		await _shot("rules_bottom")
		scroll.scroll_vertical = 0
	lobby.call("_close_rules")
	for i in 3:
		await get_tree().process_frame


func _check_settings() -> void:
	lobby.call("_open_settings")
	for i in 8:
		await get_tree().process_frame
	_scan_text(lobby, "settings")
	await _shot("settings")
	var panel := lobby.get("settings_panel") as Control
	var scroll := panel.find_child("SettingsScroll", true, false) as ScrollContainer if panel != null else null
	if scroll != null:
		scroll.scroll_vertical = 100000
		for i in 6:
			await get_tree().process_frame
		_scan_text(lobby, "settings_bottom")
		await _shot("settings_bottom")
		scroll.scroll_vertical = 0
	lobby.call("_close_settings")


## Walks every Control under `root` and checks every string a player can read:
## Label/RichTextLabel/Button text, OptionButton items and tooltips.
func _scan_text(root: Node, screen: String) -> void:
	var controls: Array[Control] = []
	_collect_controls(root, controls)
	for control in controls:
		if control is Label:
			_check_string((control as Label).text, "%s/%s" % [screen, control.name])
		if control is RichTextLabel:
			_check_string((control as RichTextLabel).text, "%s/%s" % [screen, control.name])
		if control is Button:
			var button := control as Button
			_check_string(button.text, "%s/%s" % [screen, control.name])
			if button is OptionButton:
				var option := button as OptionButton
				for i in option.get_item_count():
					_check_string(option.get_item_text(i), "%s/%s[%d]" % [screen, control.name, i])
		_check_string(control.tooltip_text, "%s/%s.tooltip" % [screen, control.name])


func _check_string(value: String, where: String) -> void:
	checks += 1
	if value.is_empty():
		return
	var seen: Array[int] = []
	for i in value.length():
		var code := value.unicode_at(i)
		if not _is_blocked(code) or seen.has(code):
			continue
		seen.append(code)
		failures += 1
		print("UI_GLYPH_FAIL %s U+%04X '%s' text='%s'" % [
			where, code, String.chr(code), value.substr(0, 48).replace("\n", " ")])


## Every rarity gem must be a drawn Control: two rotated ColorRects, no text.
func _check_rarity_gems(root: Node, screen: String) -> void:
	var gems: Array[Node] = []
	_collect_named(root, "RarityGem", gems)
	if gems.is_empty():
		failures += 1
		print("UI_GLYPH_FAIL %s no RarityGem found" % screen)
		return
	for node in gems:
		checks += 1
		var gem := node as Control
		if gem == null:
			failures += 1
			print("UI_GLYPH_FAIL %s RarityGem is not a Control" % screen)
			continue
		if gem is Label:
			failures += 1
			print("UI_GLYPH_FAIL %s RarityGem is still a Label text='%s'" % [
				screen, (gem as Label).text])
			continue
		var diamonds := 0
		for child in gem.get_children():
			if child is ColorRect:
				var rect := child as ColorRect
				if absf(rect.rotation - PI * 0.25) < 0.01 and rect.size.x > 1.0:
					diamonds += 1
		if diamonds < 1:
			failures += 1
			print("UI_GLYPH_FAIL %s RarityGem has no rotated ColorRect" % screen)


func _check_shop_card_gems(root: Node, screen: String) -> void:
	var cards: Array[Node] = []
	_collect_by_prefix(root, ["ShopCard_"], cards)
	if cards.is_empty():
		failures += 1
		print("UI_GLYPH_FAIL %s no ShopCard found" % screen)
		return
	for card in cards:
		checks += 1
		var gem := card.find_child("RarityGem", true, false)
		if gem != null and gem is Control:
			continue
		# Weapon cards are gone, so no shop card draws a rarity gem any more:
		# a skin card carries the compact caption (label + price) instead.
		if String(card.name).begins_with("ShopCard_skin"):
			var caption := card.find_child("ShopSkinLabel", true, false) as Label
			if caption != null and not caption.text.strip_edges().is_empty():
				continue
			failures += 1
			print("UI_GLYPH_FAIL %s %s skin card without a caption" % [screen, card.name])
			continue
		failures += 1
		print("UI_GLYPH_FAIL %s %s has no RarityGem" % [screen, card.name])


func _check_inventory_card_gems(root: Node) -> void:
	var cards: Array[Node] = []
	_collect_by_prefix(root, ["DefaultWeaponCard", "LegendaryWeapon", "DefaultSkinCard", "SkinCard"], cards)
	if cards.is_empty():
		failures += 1
		print("UI_GLYPH_FAIL inventory no inventory cards found")
		return
	for card in cards:
		checks += 1
		var gem := card.find_child("RarityGem", true, false)
		if gem == null or not (gem is Control):
			failures += 1
			print("UI_GLYPH_FAIL inventory %s has no RarityGem" % card.name)


func _is_blocked(code: int) -> bool:
	if code >= 0x2190 and code <= 0x21FF:
		return true
	if code >= 0x25A0 and code <= 0x25FF:
		return true
	if code >= 0x2600 and code <= 0x27BF:
		return true
	if code >= 0x2B00 and code <= 0x2BFF:
		return true
	if code >= 0x1F300 and code <= 0x1FFFF:
		return true
	# U+2212 minus, U+2699 gear, U+FE0F emoji selector.
	return code == 0x2212 or code == 0x2699 or code == 0xFE0F


func _collect_controls(node: Node, out: Array[Control]) -> void:
	if node is Control:
		out.append(node as Control)
	for child in node.get_children():
		_collect_controls(child, out)


func _collect_named(node: Node, wanted: String, out: Array[Node]) -> void:
	if node.name == wanted:
		out.append(node)
	for child in node.get_children():
		_collect_named(child, wanted, out)


func _collect_by_prefix(node: Node, prefixes: Array, out: Array[Node]) -> void:
	var node_name := String(node.name)
	for prefix in prefixes:
		if node_name.begins_with(String(prefix)):
			out.append(node)
			break
	for child in node.get_children():
		_collect_by_prefix(child, prefixes, out)


func _shot(screen: String) -> void:
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(SHOT_DIR)
	var image := get_viewport().get_texture().get_image()
	var path := "%s/glyph_%s_%s.png" % [SHOT_DIR, screen, tag]
	var error := image.save_png(path)
	if error != OK:
		failures += 1
		print("UI_GLYPH_FAIL shot %s %s" % [screen, error])
	else:
		print("UI_GLYPH_SHOT %s %s" % [screen, path])


## 4x crop around the first rarity gem so the diamond is easy to inspect.
func _shot_gem_zoom(screen: String) -> void:
	await RenderingServer.frame_post_draw
	var gems: Array[Node] = []
	_collect_named(lobby, "RarityGem", gems)
	for node in gems:
		var gem := node as Control
		if gem == null or not gem.is_visible_in_tree():
			continue
		var rect := gem.get_global_rect()
		if rect.size.x <= 0.0:
			continue
		var image := get_viewport().get_texture().get_image()
		# get_global_rect() is in logical canvas units; the captured image is in
		# window pixels. Scale by visible_rect so the crop is right on mobile too.
		var view := get_viewport().get_visible_rect().size
		var scale := Vector2(
			float(image.get_width()) / maxf(view.x, 1.0),
			float(image.get_height()) / maxf(view.y, 1.0)
		)
		var pad := 26
		var from := Vector2i(
			maxi(0, int(rect.position.x * scale.x) - pad),
			maxi(0, int(rect.position.y * scale.y) - pad)
		)
		var to := Vector2i(
			mini(image.get_width(), int(rect.end.x * scale.x) + pad),
			mini(image.get_height(), int(rect.end.y * scale.y) + pad)
		)
		if to.x <= from.x or to.y <= from.y:
			return
		var crop := image.get_region(Rect2i(from, to - from))
		crop.resize(crop.get_width() * 4, crop.get_height() * 4, Image.INTERPOLATE_NEAREST)
		var path := "%s/glyph_zoom_%s_%s.png" % [SHOT_DIR, screen, tag]
		if crop.save_png(path) == OK:
			print("UI_GLYPH_ZOOM %s rect=%s %s" % [screen, rect, path])
		return
