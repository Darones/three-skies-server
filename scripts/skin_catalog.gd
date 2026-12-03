extends RefCounted

## Cosmetic hero skins. Unlocks are stored in the existing server weapons
## array as 100 + skin_id (101..107), so no DB migration is needed.

# NOTE: warrior_barbarian/rig.glb ships only axes (1H_Axe, 1H_Axe_Offhand,
# 2H_Axe), Barbarian_Round_Shield and a Mug, so the barbarian skin asks for
# exactly those gear slots. Nothing falls back to a catalogue blade any more:
# the weapon catalogue is empty (no weapon is sold or owned).
const ITEMS := {
	1: {
		"id": 1, "class": 0, "name": "Варвар", "short_name": "Варвар",
		"rarity": "Скин", "tier": "Легенда", "price": 5000,
		"label": "Скин Легенды · Воин",
		"card": "res://ui/skins/barbarian_legend.webp",
		"icon": "res://ui/icons/skin_barbarian.png",
		"model": "res://art/generated/warrior_barbarian/character.tscn",
		"default_gear": ["1H_Axe", "Barbarian_Round_Shield"],
		"legendary_gear": ["2H_Axe"],
		"weapon_slot": "1H_Axe",
		"description": "Меховая шапка и ярость севера, в руках — верный меч.",
	},
	2: {
		"id": 2, "class": 2, "name": "Охотница в капюшоне", "short_name": "Охотница",
		"rarity": "Скин", "tier": "Легенда", "price": 5000,
		"label": "Скин Легенды · Лучник",
		"card": "res://ui/skins/hunter_legend.webp",
		"icon": "res://ui/icons/skin_archer_hood.png",
		"model": "res://art/generated/fairy_hooded/character.tscn",
		"default_gear": ["1H_Crossbow"],
		"legendary_gear": ["2H_Crossbow"],
		"weapon_slot": "1H_Crossbow",
		"description": "Лесной капюшон и тёмный плащ.",
	},
	# KayKit pack (feat/dark-skins). The imported scenes already carry their own
	# weapon mesh on handslot.l/r, named after the hero.gd gear slot; the skin
	# therefore repeats that slot in default_gear so `_apply_gear_selection`
	# keeps it visible. `fit_scale` normalises the pack's 2.17 m rig down to the
	# base warrior's in-game size (hero.gd::_fit_model measures 0.626 for it).
	3: {
		"id": 3, "class": 2, "name": "Рейнджер", "short_name": "Рейнджер",
		"rarity": "Скин", "tier": "Свет", "price": 5000,
		"label": "Скин Света · Лучник",
		"card": "res://ui/skins/skin_3.webp",
		"face": "res://ui/skins/face_3.webp",
		"icon": "res://assets/ui/heroes/archer_face.webp",
		"model": "res://art/generated/ranger/character.tscn",
		"default_gear": ["Bow"],
		"legendary_gear": ["Bow"],
		"weapon_slot": "Bow",
		"native_weapon": true,
		"fit_scale": 0.626,
		"description": "Светлый следопыт KayKit: лук, колчан и точный выстрел.",
	},
	4: {
		"id": 4, "class": 0, "name": "Скелет-воин", "short_name": "Скелет-воин",
		"rarity": "Скин", "tier": "Тьма", "price": 5000,
		"label": "Скин Тьмы · Воин",
		"card": "res://ui/skins/skin_4.webp",
		"face": "res://ui/skins/face_4.webp",
		"icon": "res://assets/ui/heroes/warrior_face.webp",
		"model": "res://art/generated/skeleton_warrior/character.tscn",
		"default_gear": ["1H_Sword", "Spike_Shield"],
		"legendary_gear": ["1H_Sword", "Spike_Shield"],
		"weapon_slot": "1H_Sword",
		"native_weapon": true,
		"fit_scale": 0.626,
		"description": "Рогатый шлем, тяжёлый клинок и большой щит.",
	},
	5: {
		"id": 5, "class": 0, "name": "Скелет-миньон", "short_name": "Миньон",
		"rarity": "Скин", "tier": "Тьма", "price": 1500,
		"label": "Скин Тьмы · Воин",
		"card": "res://ui/skins/skin_5.webp",
		"face": "res://ui/skins/face_5.webp",
		"icon": "res://assets/ui/heroes/warrior_face.webp",
		"model": "res://art/generated/skeleton_minion/character.tscn",
		"default_gear": ["1H_Sword", "Spike_Shield"],
		"legendary_gear": ["1H_Sword", "Spike_Shield"],
		"weapon_slot": "1H_Sword",
		"native_weapon": true,
		"fit_scale": 0.626,
		"description": "Мелкий скелет с топором и лёгким щитом.",
	},
	6: {
		"id": 6, "class": 2, "name": "Скелет-разбойник", "short_name": "Скелет-разбойник",
		"rarity": "Скин", "tier": "Тьма", "price": 5000,
		"label": "Скин Тьмы · Лучник",
		"card": "res://ui/skins/skin_6.webp",
		"face": "res://ui/skins/face_6.webp",
		"icon": "res://assets/ui/heroes/archer_face.webp",
		"model": "res://art/generated/skeleton_rogue/character.tscn",
		"default_gear": ["1H_Crossbow"],
		"legendary_gear": ["1H_Crossbow"],
		"weapon_slot": "1H_Crossbow",
		"native_weapon": true,
		"fit_scale": 0.626,
		"description": "Капюшон, арбалет и тёмные кости.",
	},
	7: {
		"id": 7, "class": 1, "name": "Скелет-маг", "short_name": "Скелет-маг",
		"rarity": "Скин", "tier": "Тьма", "price": 5000,
		"label": "Скин Тьмы · Маг",
		"card": "res://ui/skins/skin_7.webp",
		"face": "res://ui/skins/face_7.webp",
		"icon": "res://assets/ui/heroes/mage_face.webp",
		"model": "res://art/generated/skeleton_mage/character.tscn",
		"default_gear": ["1H_Wand"],
		"legendary_gear": ["1H_Wand"],
		"weapon_slot": "1H_Wand",
		"native_weapon": true,
		"fit_scale": 0.626,
		"description": "Костяной посох и багровая мантия.",
	},
}

const ORDER := [1, 2, 3, 4, 5, 6, 7]
const UNLOCK_BASE := 100


static func get_item(skin_id: int) -> Dictionary:
	return ITEMS.get(skin_id, {})


static func is_unlock_id(item_id: int) -> bool:
	# Server-side skins live in the weapons array as 100 + skin_id.
	return item_id - UNLOCK_BASE in ITEMS


static func items_for_class(hero_class: int) -> Array:
	var result: Array = []
	for skin_id in ORDER:
		if int(ITEMS[skin_id]["class"]) == hero_class:
			result.append(ITEMS[skin_id])
	return result


static func unlock_id(skin_id: int) -> int:
	return UNLOCK_BASE + skin_id
