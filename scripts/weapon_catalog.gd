extends RefCounted

## Weapon catalogue shared by the lobby and HeroUnit.
##
## No weapon is sold and no weapon is owned any more (owner's request,
## 03.12.2026): only skins are sold, the server rejects every weapon id, and a
## saved equipped weapon resets to 0 (the class default look) on load.
## Every record was retired: ids 1-9 were purchases, 10-13 were daily/weekly
## "Небесное оружие" prizes that `server/quests.go` no longer grants (the weekly
## prize is a flat 300 shards), id 6 was the external wooden mage staff (the
## mage now holds the rig's own `1H_Wand`), id 7 was a skin fallback blade (the
## barbarian skin now wears the axes its rig actually ships).
## ITEMS/ORDER stay as empty structures so the shared helpers below keep one
## shape for the lobby, HeroUnit and the probes.

const ITEMS := {}
const ORDER := []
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
