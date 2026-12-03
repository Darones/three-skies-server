extends RefCounted

## Weapon shop catalogue shared by the lobby and HeroUnit.
## IDs 1-3 are the old built-in legendary gear (kept, now with a glow).
## IDs 4-9 are external low-poly models attached to the hand bone.
## No weapon is sold any more (owner's request, 03.12.2026): every record keeps
## "shop_enabled": false and the server sells skins only, but ITEMS/ORDER stay
## intact so owned items still equip and show in the inventory.
## ID 5 (short bow, 100) was retired completely: it is gone from ITEMS, ORDER
## and the server price table. ID 13 still uses the same short_bow model.
## ID 6 is the mage's starter staff and must never be removed.

const ITEMS := {
	1: {
		"id": 1, "class": 0, "name": "Двуручное оружие",
		"rarity": "Легендарное", "price": 1500,
		"icon": "res://ui/shop/weapons/greatsword.png",
		"builtin": true, "glow": Color(0.68, 0.32, 1.0), "glow_energy": 1.6,
		"shop_enabled": false,
		"description": "Клинок, светящийся фиолетовым.",
	},
	2: {
		"id": 2, "class": 2, "name": "Тяжёлый арбалет",
		"rarity": "Легендарное", "price": 1500,
		"icon": "res://ui/shop/weapons/crossbow.png",
		"builtin": true, "glow": Color(0.62, 0.38, 1.0), "glow_energy": 1.5,
		"shop_enabled": false,
		"description": "Арбалет с фиолетовым сиянием.",
	},
	3: {
		"id": 3, "class": 1, "name": "Посох волшебника",
		"rarity": "Легендарное", "price": 1500,
		"icon": "res://ui/shop/weapons/staff.png",
		# staff.png is this exact model (twisted wood, gold bands, blue orb at the
		# top), so the legendary staff no longer borrows the rig's glowing blob.
		"builtin": false,
		"shop_enabled": false,
		"model": "res://assets/weapons/wizards_staff_low.glb",
		"hand": "handslot.r", "scale": 0.95,
		"rotation": Vector3(6.3, 78.3, -27.0), "offset": Vector3(0.0, 0.10, 0.0),
		"tip": Vector3(-0.214, 0.412, -0.443),
		"glow": Color(1.0, 0.82, 0.35), "glow_energy": 0.0, "tip_glow_energy": 0.85,
		"description": "Кованое дерево, золотые обручи и синий кристалл; светится тёплым золотом.",
	},
	4: {
		"id": 4, "class": 0, "name": "Боевой топор",
		"rarity": "Редкое", "price": 100,
		"icon": "res://ui/shop/weapons/battle_axe.png",
		"builtin": false,
		# Hidden from the shop on the owner's request; owned copies stay usable.
		"shop_enabled": false,
		"model": "res://addons/low_poly_rpg_items/models/battle_axe_model.glb",
		"hand": "handslot.r", "scale": 1.0,
		"rotation": Vector3(45.6, 27.7, 60.8), "offset": Vector3(0.0, 0.0, 0.05),
		"tip": Vector3(0.0, 0.5, 0.0), "roll": 90.0, "lean": 8.0,
		"glow": Color(0.0, 0.0, 0.0), "glow_energy": 0.0,
		"description": "Обычный боевой топор без свечения.",
	},
	6: {
		"id": 6, "class": 1, "name": "Посох ученика",
		"rarity": "Обычное", "price": 100,
		"icon": "res://ui/shop/weapons/staff_wizard.png",
		"builtin": false,
		# Hidden from the shop, but never removed: it is the mage's starter staff
		# look and owned copies must keep working.
		"shop_enabled": false,
		"model": "res://addons/low_poly_rpg_items/models/staff_wizard_model.glb",
		"hand": "handslot.r", "scale": 0.62,
		"rotation": Vector3(-35.6, 89.9, -3.8), "offset": Vector3(0.0, 0.0, 0.0),
		"tip": Vector3(0.0, 1.2, 0.0), "lean": 0.0,
		"glow": Color(0.0, 0.0, 0.0), "glow_energy": 0.0,
		"description": "Простая деревянная палка с маленьким кристаллом, без свечения.",
	},
	7: {
		"id": 7, "class": 0, "name": "Стальной меч",
		"rarity": "Редкое", "price": 400,
		"icon": "res://ui/shop/weapons/longsword.png",
		"builtin": false,
		# Hidden from the shop on the owner's request; owned copies stay usable.
		"shop_enabled": false,
		"model": "res://addons/low_poly_rpg_items/models/longsword_model.glb",
		"hand": "handslot.r", "scale": 1.0,
		"rotation": Vector3(45.6, 27.7, 60.8), "offset": Vector3(0.0, 0.0, 0.05),
		"tip": Vector3(0.0, 0.5, 0.0), "roll": 90.0, "lean": 6.0,
		"glow": Color(0.0, 0.0, 0.0), "glow_energy": 0.0,
		"description": "Чистая сталь без магии.",
	},
	8: {
		"id": 8, "class": 2, "name": "Эльфийский лук",
		"rarity": "Легендарное", "price": 800,
		"icon": "res://ui/shop/weapons/legendary_bow.png",
		"builtin": false,
		"shop_enabled": false,
		"model": "res://scenes/LegendaryBow.tscn",
		"hand": "handslot.l", "scale": 1.43,
		"rotation": Vector3(-47.4, 6.4, -3.39), "offset": Vector3(0.06, -0.02, -0.04),
		"tip": Vector3(0.0, 0.5, 0.0), "roll": -16.98,
		"glow": Color(0.62, 0.26, 1.0), "glow_energy": 1.2,
		"description": "Фиолетовое сияние эльфов.",
	},
	9: {
		"id": 9, "class": 1, "name": "Кристальный посох",
		"rarity": "Редкое", "price": 400,
		"icon": "res://ui/shop/weapons/crystal_staff.png",
		"builtin": false,
		"shop_enabled": false,
		# crystal_staff.png is the frozen finish of the same sculpture as id 3, so
		# both share the mesh and differ only by the golden head glow of id 3.
		# This one stays unlit, as its description promises.
		"model": "res://assets/weapons/wizards_staff_low.glb",
		"hand": "handslot.r", "scale": 0.95,
		"rotation": Vector3(6.3, 78.3, -27.0), "offset": Vector3(0.0, 0.10, 0.0),
		"tip": Vector3(-0.214, 0.412, -0.443),
		"glow": Color(0.0, 0.0, 0.0), "glow_energy": 0.0,
		"description": "Тяжёлый кристалл без свечения.",
	},
	# 10-12 — «Небесное оружие» первого приза ежедневок (выбор за 100).
	# 13 — лук охотницы из той же лестницы. В магазине их нет: shop_enabled
	# false, выдача только за недельную награду, поэтому свои модели и иконки
	# не нужны — берём ближайшие существующие и даём каждому свой цвет свечения.
	10: {
		"id": 10, "class": 0, "name": "Небесный меч",
		"rarity": "Небесное", "price": 100,
		"icon": "res://ui/shop/weapons/longsword.png",
		"builtin": false,
		"shop_enabled": false,
		"model": "res://addons/low_poly_rpg_items/models/longsword_model.glb",
		"hand": "handslot.r", "scale": 1.0,
		"rotation": Vector3(45.6, 27.7, 60.8), "offset": Vector3(0.0, 0.0, 0.05),
		"tip": Vector3(0.0, 0.5, 0.0), "roll": 90.0, "lean": 6.0,
		"glow": Color(0.45, 0.78, 1.0), "glow_energy": 1.5,
		"description": "Голубое небо по кромке клинка.",
	},
	11: {
		"id": 11, "class": 1, "name": "Небесный посох",
		"rarity": "Небесное", "price": 100,
		"icon": "res://ui/shop/weapons/staff_wizard.png",
		"builtin": false,
		"shop_enabled": false,
		"model": "res://addons/low_poly_rpg_items/models/staff_wizard_model.glb",
		"hand": "handslot.r", "scale": 0.62,
		"rotation": Vector3(-35.6, 89.9, -3.8), "offset": Vector3(0.0, 0.0, 0.0),
		"tip": Vector3(0.0, 1.2, 0.0), "lean": 0.0,
		"glow": Color(0.55, 0.95, 1.0), "glow_energy": 1.6,
		"description": "Ледяной кристалл и белый свет.",
	},
	12: {
		"id": 12, "class": 2, "name": "Небесный лук",
		"rarity": "Небесное", "price": 100,
		"icon": "res://ui/shop/weapons/legendary_bow.png",
		"builtin": false,
		"shop_enabled": false,
		"model": "res://scenes/LegendaryBow.tscn",
		"hand": "handslot.l", "scale": 1.43,
		"rotation": Vector3(-47.4, 6.4, -3.39), "offset": Vector3(0.06, -0.02, -0.04),
		"tip": Vector3(0.0, 0.5, 0.0), "roll": -16.98,
		"glow": Color(1.0, 0.9, 0.55), "glow_energy": 1.4,
		"description": "Золотое сияние вместо фиолетового.",
	},
	13: {
		"id": 13, "class": 2, "name": "Лук охотницы",
		"rarity": "Небесное", "price": 100,
		"icon": "res://ui/shop/weapons/short_bow.png",
		"builtin": false,
		"shop_enabled": false,
		"model": "res://addons/low_poly_rpg_items/models/short_bow_model.glb",
		"hand": "handslot.l", "scale": 1.0,
		"rotation": Vector3(-52.83, 9.05, -15.1), "offset": Vector3(-0.6, -0.05, -0.09),
		"tip": Vector3(0.0, 0.0, 0.5), "roll": -80.0,
		"glow": Color(0.45, 1.0, 0.7), "glow_energy": 1.5,
		"description": "Зелёный свет лесной охотницы.",
	},
	# 14-15 — «Осколки неба» в магазине: готовые GLB в реальном масштабе,
	# origin в рукояти. Свечение выключено: общий путь свечения красит один
	# материал на все 4 поверхности и теряет золото/кожу/кристалл модели.
	14: {
		"id": 14, "class": 0, "name": "Клинок Небесного Осколка",
		"rarity": "Легендарное", "price": 800,
		"icon": "res://ui/shop/weapons/legendary_sword.png",
		"builtin": false,
		"shop_enabled": false,
		"model": "res://assets/weapons/generated/legendary_sword.glb",
		"hand": "handslot.r", "scale": 1.0,
		"rotation": Vector3(75.10, -37.40, 38.52), "offset": Vector3(0.0, 0.0, 0.0),
		"tip": Vector3(0.0, 0.86, 0.0), "roll": 0.0, "lean": 0.0,
		"glow": Color(0.3, 0.95, 0.9), "glow_energy": 0.0,
		"description": "Сталь из небесного осколка и бирюза в рукояти.",
	},
	15: {
		"id": 15, "class": 1, "name": "Посох Небесного Осколка",
		"rarity": "Легендарное", "price": 800,
		"icon": "res://ui/shop/weapons/legendary_staff.png",
		"builtin": false,
		"shop_enabled": false,
		"model": "res://assets/weapons/generated/legendary_staff.glb",
		"hand": "handslot.r", "scale": 1.0,
		"rotation": Vector3(76.61, -32.02, 43.74), "offset": Vector3(0.0, 0.0, 0.0),
		"tip": Vector3(0.0, 0.96, 0.0), "lean": 0.0,
		"glow": Color(0.72, 0.42, 1.0), "glow_energy": 0.0,
		"description": "Аметистовое сердце в золотой короне посоха.",
	},
	# 16 — стандартный двуручный топор варвара из его rig.glb (2H_Axe).
	# Модель вырезана из ассета, высота 1.5 м, origin в середине рукояти.
	16: {
		"id": 16, "class": 0, "name": "Топор варвара",
		"rarity": "Редкое", "price": 500,
		"icon": "res://ui/shop/weapons/barbarian_axe.png",
		"builtin": false,
		"shop_enabled": false,
		"model": "res://assets/weapons/generated/barbarian_axe.glb",
		"hand": "handslot.r", "scale": 1.0,
		"rotation": Vector3(75.10, -37.40, 38.52), "offset": Vector3(0.0, 0.0, 0.0),
		"tip": Vector3(0.0, 1.18, 0.0), "roll": -45.0, "lean": 12.0,
		"glow": Color(0.0, 0.0, 0.0), "glow_energy": 0.0,
		"description": "Тяжёлая сталь и дубовая рукоять без свечения.",
	},
	# 17 — легендарный двулезвийный топор Воина, сгенерированный hy3d.
	# Высота 1.55 м, origin в середине хвата (33% от низа), 4 материала.
	17: {
		"id": 17, "class": 0, "name": "Топор Небесного Осколка",
		"rarity": "Легендарное", "price": 1500,
		"icon": "res://ui/shop/weapons/legendary_axe.png",
		"builtin": false,
		"shop_enabled": false,
		"model": "res://assets/weapons/generated/legendary_axe.glb",
		"hand": "handslot.r", "scale": 1.0,
		"rotation": Vector3(75.10, -37.40, 50.0), "offset": Vector3(0.0, 0.0, 0.0),
		"tip": Vector3(0.0, 1.0, 0.0), "roll": 0.0, "lean": 0.0,
		"glow": Color(0.3, 0.95, 0.9), "glow_energy": 0.0,
		"description": "Сталь небесного осколка, золото и бирюза в сердце.",
	},
}

const ORDER := [1, 2, 3, 4, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17]
const CLASS_KEYS := ["warrior", "mage", "fairy"]

# Local transform of the built-in fairy crossbows under handslot_l. Tuned in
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


static func all_item_ids_for_class(hero_class: int) -> Array[int]:
	var result: Array[int] = []
	for item_id in ORDER:
		var item: Dictionary = ITEMS[item_id]
		if int(item["class"]) != hero_class:
			continue
		result.append(item_id)
	return result
