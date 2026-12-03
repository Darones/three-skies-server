extends RefCounted

## Cosmetic hero skins. Unlocks are stored in the existing server weapons
## array as 100 + skin_id (101..104), so no DB migration is needed.
##
## Every skin belongs to a battle side (`side`) and to one hero class. Light
## (team 0) wears a Light skin or the plain human class body. Dark (team 1)
## falls back to that class's free default: Skeleton-Minion (warrior),
## Skeleton-Mage (mage) or Skeleton-Rogue (archer). Only Skeleton-Warrior (4)
## is sold as the warrior upgrade; 5/6/7 are free defaults and stay out of the
## shop ORDER and the server price table.
const SIDE_LIGHT := "light"
const SIDE_DARK := "dark"
## Free Dark defaults, one per class. Not sold; they still live in the
## catalogue because the battle renderer, wardrobe and preview use them.
const DARK_DEFAULT_SKINS := {0: 5, 1: 7, 2: 6}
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
	# keeps it visible. No per-skin scale is stored any more: hero.gd
	# (`fit_body_holder`) measures the body AABB and normalises every skin to
	# HERO_BODY_HEIGHT, so the pack's tall rig and the base classes match.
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
		"description": "Рогатый шлем, тяжёлый клинок и большой щит.",
	},
	5: {
		"id": 5, "class": 0, "name": "Скелет-миньон", "short_name": "Миньон",
		"side": SIDE_DARK, "default_for_class": 0,
		"free": true, "not_for_sale": true,
		"rarity": "Скин", "tier": "Тьма", "price": 0,
		"label": "Дефолт Тьмы · Воин",
		"card": "res://ui/skins/skin_5.webp",
		"face": "res://ui/skins/face_5.webp",
		"icon": "res://assets/ui/heroes/warrior_face.webp",
		"model": "res://art/generated/skeleton_minion/character.tscn",
		"default_gear": ["1H_Sword", "Spike_Shield"],
		"legendary_gear": ["1H_Sword", "Spike_Shield"],
		"weapon_slot": "1H_Sword",
		"native_weapon": true,
		"description": "Бесплатный дефолт Тьмы для воина: топор и малый щит.",
	},
	6: {
		"id": 6, "class": 2, "name": "Скелет-разбойник", "short_name": "Скелет-разбойник",
		"side": SIDE_DARK, "default_for_class": 2,
		"free": true, "not_for_sale": true,
		"rarity": "Скин", "tier": "Тьма", "price": 0,
		"label": "Дефолт Тьмы · Лучник",
		"card": "res://ui/skins/skin_6.webp",
		"face": "res://ui/skins/face_6.webp",
		"icon": "res://assets/ui/heroes/archer_face.webp",
		"model": "res://art/generated/skeleton_rogue/character.tscn",
		"default_gear": ["1H_Crossbow", "Quiver"],
		"legendary_gear": ["1H_Crossbow", "Quiver"],
		"weapon_slot": "1H_Crossbow",
		"native_weapon": true,
		"description": "Бесплатный дефолт Тьмы для лучника: арбалет и колчан.",
	},
	7: {
		"id": 7, "class": 1, "name": "Скелет-маг", "short_name": "Скелет-маг",
		"side": SIDE_DARK, "default_for_class": 1,
		"free": true, "not_for_sale": true,
		"rarity": "Скин", "tier": "Тьма", "price": 0,
		"label": "Дефолт Тьмы · Маг",
		"card": "res://ui/skins/skin_7.webp",
		"face": "res://ui/skins/face_7.webp",
		"icon": "res://assets/ui/heroes/mage_face.webp",
		"model": "res://art/generated/skeleton_mage/character.tscn",
		"default_gear": ["1H_Wand"],
		"legendary_gear": ["1H_Wand"],
		"weapon_slot": "1H_Wand",
		"native_weapon": true,
		"description": "Бесплатный дефолт Тьмы для мага: костяной посох.",
	},
}

## Real scenes used by the renderer. A string path inside ITEMS is invisible
## to the exporter: the deployed PCK shipped the rig GLBs but neither the
## character.tscn files nor their baked weapon meshes, so every skeleton ran
## with empty hands. Preloading each scene here makes it (and its ext_resources:
## kaykit_anim + kaykit_weapons) a hard dependency of a script that is itself
## preloaded by the hero and lobby.
const MODEL_SCENES := {
	1: preload("res://art/generated/warrior_barbarian/character.tscn"),
	2: preload("res://art/generated/fairy_hooded/character.tscn"),
	3: preload("res://art/generated/ranger/character.tscn"),
	4: preload("res://art/generated/skeleton_warrior/character.tscn"),
	5: preload("res://art/generated/skeleton_minion/character.tscn"),
	6: preload("res://art/generated/skeleton_rogue/character.tscn"),
	7: preload("res://art/generated/skeleton_mage/character.tscn"),
}

const ORDER := [1, 2, 3, 4]
const WARDROBE_ORDER := [1, 2, 3, 4, 5, 6, 7]
const UNLOCK_BASE := 100


static func get_item(skin_id: int) -> Dictionary:
	return ITEMS.get(skin_id, {})


## Packed scene for a skin id (0 / unknown -> null, the caller falls back to the
## class body). Kept as the single place the renderer loads a skin body.
static func model_scene(skin_id: int) -> PackedScene:
	return MODEL_SCENES.get(int(skin_id), null) as PackedScene


static func is_unlock_id(item_id: int) -> bool:
	# Server-side skins live in the weapons array as 100 + skin_id.
	return item_id - UNLOCK_BASE in ITEMS


static func items_for_class(hero_class: int) -> Array:
	var result: Array = []
	for skin_id in ORDER:
		if int(ITEMS[skin_id]["class"]) == hero_class:
			result.append(ITEMS[skin_id])
	return result


## Everything the wardrobe may show for a class: the four sold skins plus the
## class's free Dark default (minion / skeleton mage / skeleton rogue).
static func wardrobe_items_for_class(hero_class: int) -> Array:
	var result: Array = []
	for skin_id in WARDROBE_ORDER:
		if int(ITEMS[skin_id]["class"]) == hero_class:
			result.append(ITEMS[skin_id])
	return result


static func wardrobe_ids() -> Array:
	return WARDROBE_ORDER.duplicate()


static func is_free(skin_id: int) -> bool:
	return bool(ITEMS.get(int(skin_id), {}).get("free", false))


static func is_sold(skin_id: int) -> bool:
	return int(skin_id) in ORDER


static func default_skin_for_class(hero_class: int) -> int:
	return int(DARK_DEFAULT_SKINS.get(int(hero_class), DARK_DEFAULT_SKIN_ID))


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


## The skin actually worn in battle. Light keeps a Light skin of its own class
## and otherwise shows the plain human class body (0). Dark keeps a Dark skin of
## its own class (the bought Skeleton-Warrior on warrior, or the free default)
## and otherwise shows the class default: minion / skeleton mage / skeleton
## rogue. A skin of another class never leaks onto this hero.
static func effective_skin_id(skin_id: int, team: int, hero_class: int = -1) -> int:
	var side := SIDE_DARK if int(team) == 1 else SIDE_LIGHT
	if skin_id > 0 and ITEMS.has(skin_id) and side_of(skin_id) == side:
		if hero_class < 0 or int(ITEMS[skin_id]["class"]) == int(hero_class):
			return skin_id
	if side == SIDE_DARK:
		if hero_class < 0:
			return DARK_DEFAULT_SKIN_ID
		return default_skin_for_class(hero_class)
	return 0


## True when this skin is the free Dark default of the given class. Used by the
## lobby to treat it as owned without a purchase.
static func is_default_for_class(skin_id: int, hero_class: int) -> bool:
	return int(skin_id) == default_skin_for_class(hero_class)


## Gear slots for a skin on a given class. The minion body is the warrior's free
## default now; `gear_by_class` stays as a compatibility fallback for older
## saves/probes that ask the minion for another class.
static func gear_for(skin_id: int, hero_class: int) -> Array:
	var skin := get_item(skin_id)
	if skin.is_empty():
		return []
	var by_class: Dictionary = skin.get("gear_by_class", {})
	if by_class.has(hero_class):
		return by_class[hero_class]
	return skin.get("default_gear", [])


static func side_note(skin_id: int) -> String:
	if is_free(skin_id):
		return "Бесплатно · Дефолт Тьмы"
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
