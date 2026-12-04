extends RefCounted

## Weapon and shield catalogue shared by the lobby, HeroUnit and the server.
##
## Owner schema (03.12.2026, fix/skel-gear): only ready-made weapon meshes from
## the two KayKit packs are sold. Every retired generated/legendary model stays
## out. Ids live in their own ranges so they never collide with the retired
## 1..17 ids or with skin unlock ids (100 + skin):
##   200..208  weapons, 1000 shards
##   300..308  shields, 500 shards
##
## `class` is the hero class the item is sold to. `skins` lists the hero skin ids
## the item is worn with: the base light body is 0, the free Dark defaults are
## 5/7/6 (minion / skeleton mage / skeleton rogue) and 4 is the bought
## Skeleton-Warrior. `owner` is the card label the owner approved.

const ITEMS := {
	# --- Adventurers (light) weapons -------------------------------------
	200: {
		"id": 200, "class": 0, "name": "Двуручный меч", "kind": "weapon",
		"owner": "Оружие · Воин Света", "price": 1000,
		"rarity": "Оружие", "skins": [0, 1], "two_handed": true,
		"hand": "handslot.r", "mesh": "res://art/generated/kaykit_weapons/sword_2h.res",
		"icon": "res://ui/shop/weapons/gear_2h_sword_shop.png",
		"description": "Рыцарский двуручный меч из пака Adventurers.",
	},
	201: {
		"id": 201, "class": 0, "name": "Двуручный топор", "kind": "weapon",
		"owner": "Оружие · Варвар (Воин Света)", "price": 1000,
		"rarity": "Оружие", "skins": [1], "two_handed": true,
		"hand": "handslot.r", "mesh": "res://art/generated/kaykit_weapons/axe_2h.res",
		"icon": "res://ui/shop/weapons/gear_2h_axe_shop.png",
		"description": "Тяжёлый топор варвара; виден только со скином Варвар.",
	},
	202: {
		"id": 202, "class": 2, "name": "Двуручный арбалет", "kind": "weapon",
		"owner": "Оружие · Лучник Света", "price": 1000,
		"rarity": "Оружие", "skins": [0, 2], "two_handed": true,
		"hand": "handslot.r", "mesh": "res://art/generated/kaykit_weapons/crossbow_2h.res",
		# Right-hand grip copied from the KayKit-authored crossbow node inside
		# the fairy rig (translation -0.1046/-0.0104/0, yaw +90): the stock is
		# baked along +Z, so without it the crossbow points across the hand.
		"position": Vector3(-0.104628, -0.010374, 0.0),
		"rotation": Vector3(0.0, 90.0, 0.0),
		"icon": "res://ui/shop/weapons/gear_2h_crossbow_shop.png",
		"description": "Тяжёлый арбалет из пака Adventurers.",
	},
	203: {
		"id": 203, "class": 2, "name": "Лук Рейнджера", "kind": "weapon",
		"owner": "Оружие · Рейнджер (Лучник Света)", "price": 1000,
		# Not sold: this is the Ranger's own bow and the fallback mesh the local
		# HeroUnit and RemotePlayer attach for skin 3 (hero.gd SKIN_FALLBACK_GEAR).
		"shop_enabled": false,
		"rarity": "Оружие", "skins": [3], "two_handed": true,
		"hand": "handslot.l", "mesh": "res://art/generated/kaykit_weapons/bow_string.res",
		"rotation": Vector3(0, 0, -90),
		"icon": "res://ui/shop/weapons/gear_bow_shop.png",
		"description": "Составной лук; держится в левой руке, тетиву тянет правая.",
	},
	204: {
		"id": 204, "class": 1, "name": "Посох мага", "kind": "weapon",
		"owner": "Оружие · Маг Света", "price": 1000,
		"rarity": "Оружие", "skins": [0], "two_handed": false,
		"hand": "handslot.r", "mesh": "res://art/generated/kaykit_weapons/staff_light.res",
		# Same right-hand grip as the skeleton staff: a bare identity under
		# `handslot.r` pushed the staff through the mage's hat and body.
		"position": Vector3(0.08, 0.05, 0.0),
		"rotation": Vector3(0.0, 0.0, 100.0),
		"icon": "res://ui/shop/weapons/gear_staff_shop.png",
		"description": "Посох из пака Adventurers.",
	},

	# --- Skeletons (dark) weapons ----------------------------------------
	205: {
		"id": 205, "class": 0, "name": "Костяной клинок", "kind": "weapon",
		"owner": "Оружие · Воин Тьмы", "price": 1000,
		"rarity": "Оружие", "skins": [4, 5], "two_handed": false,
		"hand": "handslot.r", "mesh": "res://art/generated/kaykit_weapons/blade.res",
		"icon": "res://ui/shop/weapons/gear_skel_blade_shop.png",
		"description": "Клинок скелетов; виден на Миньоне и Скелете-Воине.",
	},
	206: {
		"id": 206, "class": 0, "name": "Костяной топор", "kind": "weapon",
		"owner": "Оружие · Воин Тьмы", "price": 1000,
		"rarity": "Оружие", "skins": [4, 5], "two_handed": false,
		"hand": "handslot.r", "mesh": "res://art/generated/kaykit_weapons/axe.res",
		"icon": "res://ui/shop/weapons/gear_skel_axe_shop.png",
		"description": "Топор скелетов; виден на Миньоне и Скелете-Воине.",
	},
	207: {
		"id": 207, "class": 1, "name": "Костяной посох", "kind": "weapon",
		"owner": "Оружие · Маг Тьмы", "price": 1000,
		# Not sold: it is the same mesh the skeleton mage skin already ships
		# baked into its body, so a separate purchase duplicated the staff.
		"shop_enabled": false,
		"rarity": "Оружие", "skins": [7], "two_handed": false,
		"hand": "handslot.r", "mesh": "res://art/generated/kaykit_weapons/staff.res",
		"icon": "res://ui/shop/weapons/gear_skel_staff_shop.png",
		"description": "Посох Скелета-Мага.",
	},
	208: {
		"id": 208, "class": 2, "name": "Костяной арбалет", "kind": "weapon",
		"owner": "Оружие · Лучник Тьмы", "price": 1000,
		"rarity": "Оружие", "skins": [6], "two_handed": false,
		"hand": "handslot.r", "mesh": "res://art/generated/kaykit_weapons/crossbow.res",
		# Same right-hand grip as item 202 / the fairy rig's own crossbow: the
		# skeleton crossbow mesh is baked with its stock along +Z, and a bare
		# identity under `handslot.r` turned the weapon across the hand.
		"position": Vector3(-0.104628, -0.010374, 0.0),
		"rotation": Vector3(0.0, 90.0, 0.0),
		"icon": "res://ui/shop/weapons/gear_skel_crossbow_shop.png",
		"description": "Арбалет Скелета-Разбойника.",
	},

	# --- Adventurers (light) shields -------------------------------------
	300: {
		"id": 300, "class": 0, "name": "Круглый щит", "kind": "shield",
		"owner": "Щит · Воин Света", "price": 500,
		"rarity": "Щит", "skins": [0, 1],
		"hand": "handslot.l", "mesh": "res://art/generated/kaykit_weapons/shield_round.res",
		"icon": "res://ui/shop/weapons/gear_shield_round_shop.png",
		"description": "Круглый щит рыцаря.",
	},
	301: {
		"id": 301, "class": 0, "name": "Щит с шипами", "kind": "shield",
		"owner": "Щит · Воин Света", "price": 500,
		"rarity": "Щит", "skins": [0, 1],
		"hand": "handslot.l", "mesh": "res://art/generated/kaykit_weapons/shield_spikes.res",
		"icon": "res://ui/shop/weapons/gear_shield_spikes_shop.png",
		"description": "Щит с шипами из пака Adventurers.",
	},
	302: {
		"id": 302, "class": 0, "name": "Прямоугольный щит", "kind": "shield",
		"owner": "Щит · Воин Света", "price": 500,
		"rarity": "Щит", "skins": [0, 1],
		"hand": "handslot.l", "mesh": "res://art/generated/kaykit_weapons/shield_square.res",
		"icon": "res://ui/shop/weapons/gear_shield_square_shop.png",
		"description": "Прямоугольный щит рыцаря.",
	},
	303: {
		"id": 303, "class": 0, "name": "Щит с гербом", "kind": "shield",
		"owner": "Щит · Воин Света", "price": 500,
		"rarity": "Щит", "skins": [0, 1],
		"hand": "handslot.l", "mesh": "res://art/generated/kaykit_weapons/shield_badge.res",
		"icon": "res://ui/shop/weapons/gear_shield_badge_shop.png",
		"description": "Щит с гербом.",
	},
	304: {
		"id": 304, "class": 0, "name": "Круглый щит варвара", "kind": "shield",
		"owner": "Щит · Варвар (Воин Света)", "price": 500,
		"rarity": "Щит", "skins": [1],
		"hand": "handslot.l", "mesh": "res://art/generated/kaykit_weapons/shield_round_barbarian.res",
		"icon": "res://ui/shop/weapons/gear_shield_barbarian_shop.png",
		"description": "Щит варвара; виден только со скином Варвар.",
	},

	# --- Skeleton (dark) shields -----------------------------------------
	305: {
		"id": 305, "class": 0, "name": "Большой щит А", "kind": "shield",
		"owner": "Щит · Воин Тьмы", "price": 500,
		"rarity": "Щит", "skins": [4, 5],
		"hand": "handslot.l", "mesh": "res://art/generated/kaykit_weapons/shield_large_a.res",
		"icon": "res://ui/shop/weapons/gear_shield_skel_large_a_shop.png",
		"description": "Большой костяной щит.",
	},
	306: {
		"id": 306, "class": 0, "name": "Большой щит Б", "kind": "shield",
		"owner": "Щит · Воин Тьмы", "price": 500,
		"rarity": "Щит", "skins": [4, 5],
		"hand": "handslot.l", "mesh": "res://art/generated/kaykit_weapons/shield_large_b.res",
		"icon": "res://ui/shop/weapons/gear_shield_skel_large_b_shop.png",
		"description": "Большой костяной щит, второй вариант.",
	},
	307: {
		"id": 307, "class": 0, "name": "Малый щит А", "kind": "shield",
		"owner": "Щит · Воин Тьмы", "price": 500,
		"rarity": "Щит", "skins": [4, 5],
		"hand": "handslot.l", "mesh": "res://art/generated/kaykit_weapons/shield_small_a.res",
		"icon": "res://ui/shop/weapons/gear_shield_skel_small_a_shop.png",
		"description": "Малый костяной щит.",
	},
	308: {
		"id": 308, "class": 0, "name": "Малый щит Б", "kind": "shield",
		"owner": "Щит · Воин Тьмы", "price": 500,
		"rarity": "Щит", "skins": [4, 5],
		"hand": "handslot.l", "mesh": "res://art/generated/kaykit_weapons/shield_small_b.res",
		"icon": "res://ui/shop/weapons/gear_shield_skel_small_b_shop.png",
		"description": "Малый костяной щит, второй вариант.",
	},
}

## Ready-made meshes and card icons as hard dependencies. The exporter cannot
## see a `"mesh": "res://..."` string, and a build that dropped the meshes shows
## a hero with empty hands; preloading them is the fix.
const MESHES := {
	200: preload("res://art/generated/kaykit_weapons/sword_2h.res"),
	201: preload("res://art/generated/kaykit_weapons/axe_2h.res"),
	202: preload("res://art/generated/kaykit_weapons/crossbow_2h.res"),
	203: preload("res://art/generated/kaykit_weapons/bow_string.res"),
	204: preload("res://art/generated/kaykit_weapons/staff_light.res"),
	205: preload("res://art/generated/kaykit_weapons/blade.res"),
	206: preload("res://art/generated/kaykit_weapons/axe.res"),
	207: preload("res://art/generated/kaykit_weapons/staff.res"),
	208: preload("res://art/generated/kaykit_weapons/crossbow.res"),
	300: preload("res://art/generated/kaykit_weapons/shield_round.res"),
	301: preload("res://art/generated/kaykit_weapons/shield_spikes.res"),
	302: preload("res://art/generated/kaykit_weapons/shield_square.res"),
	303: preload("res://art/generated/kaykit_weapons/shield_badge.res"),
	304: preload("res://art/generated/kaykit_weapons/shield_round_barbarian.res"),
	305: preload("res://art/generated/kaykit_weapons/shield_large_a.res"),
	306: preload("res://art/generated/kaykit_weapons/shield_large_b.res"),
	307: preload("res://art/generated/kaykit_weapons/shield_small_a.res"),
	308: preload("res://art/generated/kaykit_weapons/shield_small_b.res"),
}
const ICONS := {
	200: preload("res://ui/shop/weapons/gear_2h_sword_shop.png"),
	201: preload("res://ui/shop/weapons/gear_2h_axe_shop.png"),
	202: preload("res://ui/shop/weapons/gear_2h_crossbow_shop.png"),
	203: preload("res://ui/shop/weapons/gear_bow_shop.png"),
	204: preload("res://ui/shop/weapons/gear_staff_shop.png"),
	205: preload("res://ui/shop/weapons/gear_skel_blade_shop.png"),
	206: preload("res://ui/shop/weapons/gear_skel_axe_shop.png"),
	207: preload("res://ui/shop/weapons/gear_skel_staff_shop.png"),
	208: preload("res://ui/shop/weapons/gear_skel_crossbow_shop.png"),
	300: preload("res://ui/shop/weapons/gear_shield_round_shop.png"),
	301: preload("res://ui/shop/weapons/gear_shield_spikes_shop.png"),
	302: preload("res://ui/shop/weapons/gear_shield_square_shop.png"),
	303: preload("res://ui/shop/weapons/gear_shield_badge_shop.png"),
	304: preload("res://ui/shop/weapons/gear_shield_barbarian_shop.png"),
	305: preload("res://ui/shop/weapons/gear_shield_skel_large_a_shop.png"),
	306: preload("res://ui/shop/weapons/gear_shield_skel_large_b_shop.png"),
	307: preload("res://ui/shop/weapons/gear_shield_skel_small_a_shop.png"),
	308: preload("res://ui/shop/weapons/gear_shield_skel_small_b_shop.png"),
}

const WEAPON_ORDER := [200, 201, 202, 203, 204, 205, 206, 207, 208]
const SHIELD_ORDER := [300, 301, 302, 303, 304, 305, 306, 307, 308]
const ORDER := [
	200, 201, 202, 203, 204, 205, 206, 207, 208,
	300, 301, 302, 303, 304, 305, 306, 307, 308,
]
const CLASS_KEYS := ["warrior", "mage", "fairy"]

# Local transform of the built-in fairy crossbows under handslot.l. Tuned in
# tools/WeaponTuner.tscn; the values are mirrored from the original right-hand
# attachment so the crossbow points forward in the left hand.
const CROSSBOW_TUNING := {
	"1H_Crossbow": {
		"position": Vector3(0.104628, -0.010374, 0.0),
		"rotation": Vector3(0.0, -90.0, 0.0),
		"roll": 0.0,
		"scale": 1.0,
	},
	"2H_Crossbow": {
		"position": Vector3(0.104628, -0.010374, 0.0),
		"rotation": Vector3(0.0, -90.0, 0.0),
		"roll": 0.0,
		"scale": 1.0,
	},
}


static func crossbow_tuning(mesh_name: String) -> Dictionary:
	return CROSSBOW_TUNING.get(mesh_name, {})


static func get_item(item_id: int) -> Dictionary:
	return ITEMS.get(item_id, {})


static func mesh_for(item_id: int) -> Mesh:
	return MESHES.get(int(item_id), null) as Mesh


static func icon_for(item_id: int) -> Texture2D:
	return ICONS.get(int(item_id), null) as Texture2D


static func is_shield(item_id: int) -> bool:
	return String(ITEMS.get(item_id, {}).get("kind", "")) == "shield"


static func items_for_class(hero_class: int) -> Array:
	var result: Array = []
	for item_id in ORDER:
		var item: Dictionary = ITEMS[item_id]
		if int(item["class"]) != hero_class:
			continue
		if not bool(item.get("shop_enabled", true)):
			continue
		result.append(item)
	return result


static func class_key(hero_class: int) -> String:
	if hero_class < 0 or hero_class >= CLASS_KEYS.size():
		return ""
	return String(CLASS_KEYS[hero_class])


static func item_ids_for_class(hero_class: int) -> Array[int]:
	var result: Array[int] = []
	for item_id in ORDER:
		var item: Dictionary = ITEMS[item_id]
		if int(item["class"]) != hero_class:
			continue
		if not bool(item.get("shop_enabled", true)):
			continue
		result.append(item_id)
	return result


## Shop ids for one class filtered by the body the buyer will wear: the Ranger
## (skin 3) only sees her own bow, never the heavy crossbow, and a light hero
## never sees skeleton gear. Retired/unsold records stay out via shop_enabled.
static func item_ids_for_class_and_skin(hero_class: int, skin_id: int) -> Array[int]:
	var result: Array[int] = []
	for item_id in ORDER:
		var item: Dictionary = ITEMS[item_id]
		if int(item["class"]) != hero_class:
			continue
		if not bool(item.get("shop_enabled", true)):
			continue
		if not fits_skin(item_id, skin_id):
			continue
		result.append(item_id)
	return result


static func all_item_ids_for_class(hero_class: int) -> Array[int]:
	var result: Array[int] = []
	for item_id in ORDER:
		var item: Dictionary = ITEMS[item_id]
		if int(item["class"]) != hero_class:
			continue
		result.append(item_id)
	return result


## True when `skin_id` is one of the skins this item was authored for. The base
## light body (0) only fits the light pack pieces; skeleton pieces need a Dark
## skeleton skin, so a light hero never waves a bone blade and vice versa.
static func fits_skin(item_id: int, skin_id: int) -> bool:
	var item := get_item(item_id)
	if item.is_empty():
		return false
	var skins: Array = item.get("skins", [])
	return int(skin_id) in skins


## Short "who wears it" note for the equip warning.
static func owner_note(item_id: int) -> String:
	var item := get_item(item_id)
	return String(item.get("owner", ""))
