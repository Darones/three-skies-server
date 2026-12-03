extends HeroUnit

## Probe-only subclass: lets DarkSkinProbe run the real hero.gd pipeline
## (gear selection, AnimationPlayer lookup, _play_anim) on a forced scene
## without touching SkinCatalog or MetaProgression. Not used by the game.

var forced_model_path := ""


func _load_model() -> Node3D:
	if forced_model_path != "":
		var packed := load(forced_model_path) as PackedScene
		if packed != null:
			return packed.instantiate() as Node3D
	return super._load_model()
