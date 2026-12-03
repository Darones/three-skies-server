extends HeroUnit

## Probe-only subclass: runs the real hero.gd pipeline (`_load_model`,
## `_fit_model`, gear selection, idle clip) with a forced skin id, without
## reading MetaProgression. Not used by the game.

var forced_skin_id := 0


func _equipped_skin_id() -> int:
	return forced_skin_id


func _equipped_weapon_id() -> int:
	return 0
