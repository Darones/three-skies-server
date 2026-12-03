extends RefCounted

## Cosmetic hero skins. Unlocks are stored in the existing server weapons
## array as 100 + skin_id (101..107), so no DB migration is needed.
##
## Every skin belongs to a battle side (`side`). A skin is only worn in a match
## on its own side. Light (team 0) falls back to the plain human class body;
## Dark (team 1) falls back to the free Skeleton-Minion (DARK_DEFAULT_SKIN_ID)
## built on the class's own weapons and animations. The lobby, inventory and
## shop never filter, so a bought skin is always visible in the showcase.
const SIDE_LIGHT := "light"
const SIDE_DARK := "dark"
## Free Dark-side default: Skeleton-Minion, shown for every Dark class when no
## Dark premium skin is equipped. Not sold (absent from ORDER and the server
## price table); the catalogue entry stays because the battle renderer uses it.
const DARK_DEFAULT_SKIN_ID := 5
const SIDE_NOTE := {
	SIDE_LIGHT: "Виден за Свет",
	SIDE_DARK: "Виден за Тьму",
}

# NOTE: warrior_barbarian/rig.glb ships only axes (1H_Axe, 1H_Axe_Offhand,
# 2H_Axe), Barbarian_Round_Shield and a Mug, so the barbarian skin asks for
# exactly those gear slots. Nothing falls back to a catalogue blade any more:
# the weapon catalogue is empty (no weapon is sold or owned).
const ITEMS := {
	1: {
		"id": 1, "class": 0, "name": "Варвар", "short_name": "Варвар",
		"side": SIDE_LIGHT,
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
		"side": SIDE_LIGHT,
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
		"side": SIDE_LIGHT,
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
		"side": SIDE_DARK,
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
		"side": SIDE_DARK,
		"free": true, "not_for_sale": true,
		"rarity": "Скин", "tier": "Тьма", "price": 0,
		"label": "Дефолт Тьмы · Миньон",
		"card": "res://ui/skins/skin_5.webp",
		"face": "res://ui/skins/face_5.webp",
		"icon": "res://assets/ui/heroes/warrior_face.webp",
		"model": "res://art/generated/skeleton_minion/character.tscn",
		"default_gear": ["1H_Sword", "Spike_Shield"],
		# The minion body is one rig for all three Dark classes; the class picks
		# its own weapon from the meshes the scene ships (axe+shield / staff /
		# crossbow), while HeroUnit keeps the class animation set.
		"gear_by_class": {
			0: ["1H_Sword", "Spike_Shield"],
			1: ["1H_Wand"],
			2: ["1H_Crossbow"],
		},
		"legendary_gear": ["1H_Sword", "Spike_Shield"],
		"weapon_slot": "1H_Sword",
		"native_weapon": true,
		"fit_scale": 0.626,
		"description": "Бесплатный дефолт Тьмы: мелкий скелет с оружием своего класса.",
	},
	6: {
		"id": 6, "class": 2, "name": "Скелет-разбойник", "short_name": "Скелет-разбойник",
		"side": SIDE_DARK,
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
		"side": SIDE_DARK,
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

const ORDER := [1, 2, 3, 4, 6, 7]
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


## Side a catalogue skin belongs to. Skin 0 is the default class body and counts
## as light: the base warrior/mage/archer are the Light roster's own rigs.
static func side_of(skin_id: int) -> String:
	if skin_id <= 0:
		return SIDE_LIGHT
	return String(ITEMS.get(skin_id, {}).get("side", SIDE_LIGHT))


static func team_side(team: int) -> String:
	return SIDE_DARK if int(team) == 1 else SIDE_LIGHT


## The skin actually worn in battle. Light keeps a Light skin and otherwise
## shows the plain human class body (0). Dark keeps a Dark skin and otherwise
## shows the free Skeleton-Minion, so every Dark hero has a dark body even with
## no purchase. Lobby/inventory/shop previews must not call this: they show the
## bought skin on any side.
static func effective_skin_id(skin_id: int, team: int) -> int:
	if int(team) == 1:
		if skin_id > 0 and ITEMS.has(skin_id) and side_of(skin_id) == SIDE_DARK:
			return skin_id
		return DARK_DEFAULT_SKIN_ID
	if skin_id > 0 and ITEMS.has(skin_id) and side_of(skin_id) == SIDE_LIGHT:
		return skin_id
	return 0


## Gear slots for a skin on a given class. The Dark default minion is one body
## shared by all three classes, so it carries a per-class weapon list.
static func gear_for(skin_id: int, hero_class: int) -> Array:
	var skin := get_item(skin_id)
	if skin.is_empty():
		return []
	var by_class: Dictionary = skin.get("gear_by_class", {})
	if by_class.has(hero_class):
		return by_class[hero_class]
	return skin.get("default_gear", [])


static func side_note(skin_id: int) -> String:
	if skin_id == DARK_DEFAULT_SKIN_ID:
		return "Бесплатный дефолт Тьмы"
	return String(SIDE_NOTE.get(side_of(skin_id), ""))


## One short shop title: side + class, no repeated tier/name line.
## 1 -> «Скин Воина Света», 4 -> «Скин Воина Тьмы», 6 -> «Скин Лучника Тьмы».
static func shop_title(skin_id: int) -> String:
	var item := get_item(skin_id)
	if item.is_empty():
		return ""
	var class_word := "Воина"
	match int(item.get("class", 0)):
		1:
			class_word = "Мага"
		2:
			class_word = "Лучника"
	var side_word := "Тьмы" if side_of(skin_id) == SIDE_DARK else "Света"
	return "Скин %s %s" % [class_word, side_word]
