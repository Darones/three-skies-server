extends Node3D

## Headless catalogue QA for the owner's shop changes (03.12.2026):
##   * id 5 «Короткий лук» is retired and must be gone everywhere;
##   * every weapon (1..17) stays in the game but is hidden from the shop;
##   * only skins remain for sale, and skins still use unlock ids 101/102;
##   * existing owners keep their weapons: _valid_weapon_id must not reset them;
##   * an old save with equipped_weapons.fairy = 5 falls back to 0.
##
##   godot_console --headless --path . tools/ShopCatalogProbe.tscn

const WeaponCatalog = preload("res://scripts/weapon_catalog.gd")
const SkinCatalog = preload("res://scripts/skin_catalog.gd")

var failures := 0


func _ready() -> void:
	# Never touch the live API from a probe: purchases below must fail locally.
	NetworkClient.api_base_url = "http://127.0.0.1:9"
	print("=== catalogue ===")
	_check(WeaponCatalog.get_item(5).is_empty(), "id 5 is gone from ITEMS")
	_check(not WeaponCatalog.ORDER.has(5), "id 5 is gone from ORDER")
	_check(WeaponCatalog.get_item(13) != null, "reward bow 13 stays in the catalogue")
	var bow13 := WeaponCatalog.get_item(13)
	_check(String(bow13.get("model", "")).ends_with("short_bow_model.glb"),
		"id 13 still uses the short_bow model")
	_check(String(bow13.get("icon", "")).ends_with("short_bow.png"),
		"id 13 still uses the short_bow icon")

	for weapon_id in WeaponCatalog.ORDER:
		var item := WeaponCatalog.get_item(int(weapon_id))
		_check(not item.is_empty(), "id %d stays in the catalogue" % int(weapon_id))
		_check(not bool(item.get("shop_enabled", true)),
			"id %d is hidden from the shop" % int(weapon_id))

	print("=== shop lists ===")
	for hero_class in [0, 1, 2]:
		var ids: Array = WeaponCatalog.item_ids_for_class(int(hero_class))
		print("class ", hero_class, " weapons=", ids)
		_check(ids.is_empty(), "class %d sells no weapons" % int(hero_class))
	var warrior_skins: Array = SkinCatalog.items_for_class(0)
	var mage_skins: Array = SkinCatalog.items_for_class(1)
	var fairy_skins: Array = SkinCatalog.items_for_class(2)
	print("skins warrior=", _skin_ids(warrior_skins), " mage=", _skin_ids(mage_skins),
		" fairy=", _skin_ids(fairy_skins))
	_check(_skin_ids(warrior_skins) == [1], "warrior still sells skin 1")
	_check(_skin_ids(fairy_skins) == [2], "fairy still sells skin 2")
	_check(mage_skins.is_empty(), "mage has no skins, so its shop tab is empty")
	_check(SkinCatalog.unlock_id(1) == 101 and SkinCatalog.unlock_id(2) == 102,
		"skins keep unlock ids 101 and 102")

	print("=== owned items still work ===")
	MetaProgression.unlocked_weapons = [4, 6, 7, 13]
	for case in [{ "key": "warrior", "id": 4 }, { "key": "warrior", "id": 7 },
			{ "key": "mage", "id": 6 }, { "key": "fairy", "id": 13 }]:
		var key := String(case["key"])
		var weapon_id := int(case["id"])
		MetaProgression.equipped_weapons = {"warrior": 0, "mage": 0, "fairy": 0}
		MetaProgression.equipped_weapons[key] = weapon_id
		_check(MetaProgression.get_equipped_weapon(key) == weapon_id,
			"owned id %d still equips for %s" % [weapon_id, key])

	print("=== old save rollback ===")
	MetaProgression.equipped_weapons = {"warrior": 0, "mage": 0, "fairy": 5}
	_check(MetaProgression.get_equipped_weapon("fairy") == 0,
		"equipped fairy 5 rolls back to the standard weapon")
	_check(MetaProgression._valid_weapon_id(5) == 0, "_valid_weapon_id rejects 5")
	_check(MetaProgression._valid_weapon_id(13) == 13, "_valid_weapon_id keeps 13")

	print("=== nothing weapon-like is offered ===")
	# The shop never offers these ids, so the client cannot start a purchase
	# from the UI; the server rejects them even if an id is posted manually.
	for weapon_id in [4, 5, 6, 7, 8, 17]:
		var found := false
		for hero_class in [0, 1, 2]:
			found = found or WeaponCatalog.item_ids_for_class(hero_class).has(int(weapon_id))
		_check(not found, "weapon %d is not in any shop list" % int(weapon_id))
	MetaProgression.player_id = 424242
	MetaProgression.profile_loaded = true
	MetaProgression.pending_purchase_type = ""
	MetaProgression.unlocked_weapons = []
	_check(not MetaProgression.buy_weapon(5, 100), "client refuses the retired weapon 5")
	MetaProgression.pending_purchase_type = ""
	MetaProgression.pending_purchase_id = 0
	_check(MetaProgression.buy_weapon(101, 5000), "client still sends the skin 101 purchase")
	MetaProgression.pending_purchase_type = ""
	MetaProgression.pending_purchase_id = 0
	_check(MetaProgression.buy_weapon(102, 5000), "client still sends the skin 102 purchase")

	print("=== shop UI (headless) ===")
	MetaProgression.pending_purchase_type = ""
	MetaProgression.pending_purchase_id = 0
	MetaProgression.unlocked_weapons = [1, 2, 3, 4, 6, 7, 8, 9, 13, 14, 15, 16, 17]
	MetaProgression.equipped_weapons = {"warrior": 7, "mage": 6, "fairy": 13}
	MetaProgression.sky_shards = 20000
	var lobby := (load("res://scenes/Lobby.tscn") as PackedScene).instantiate() as Control
	add_child(lobby)
	for i in 20:
		await get_tree().process_frame
	lobby.call("_open_shard_shop")
	for i in 6:
		await get_tree().process_frame
	for hero_index in [0, 1, 2]:
		lobby.call("_select_shop_hero", hero_index)
		for i in 4:
			await get_tree().process_frame
		_check(lobby.find_children("ShopCard_weapon*", "", true, false).is_empty(),
			"hero tab %d shows no weapon cards" % hero_index)
	var fairy_tab := lobby.find_child("ShopHeroTabfairy", true, false) as Button
	var mage_tab := lobby.find_child("ShopHeroTabmage", true, false) as Button
	var warrior_tab := lobby.find_child("ShopHeroTabwarrior", true, false) as Button
	_check(fairy_tab != null and fairy_tab.visible, "fairy tab stays visible")
	_check(warrior_tab != null and warrior_tab.visible, "warrior tab stays visible")
	_check(mage_tab != null and not mage_tab.visible, "empty mage tab is hidden")
	lobby.call("_select_shop_hero", 0)
	for i in 4:
		await get_tree().process_frame
	_check(lobby.find_child("ShopCard_skin2", true, false) != null,
		"fairy shop shows the skin 2 card")
	lobby.call("_select_shop_hero", 2)
	for i in 4:
		await get_tree().process_frame
	_check(lobby.find_child("ShopCard_skin1", true, false) != null,
		"warrior shop shows the skin 1 card")
	_check(lobby.find_children("ShopCard_weapon*", "", true, false).is_empty(),
		"warrior shop keeps zero weapon cards")

	print("SHOP_CATALOG_FAILURES=%d" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _skin_ids(items: Array) -> Array:
	var ids: Array = []
	for item in items:
		ids.append(int(item["id"]))
	return ids


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)
