extends SceneTree

# Builds the shared KayKit animation library and baked weapon meshes for the
# dark-skin import (skeleton warriors / mage / rogue + light ranger).
#
# Source of the 76 clips: res://art/generated/warrior/rig.glb (KayKit Rig_Medium
# with 18 extra IK/control bones). The 23 deform bones are byte-identical in
# rest pose to the KayKit Skeleton_* / Ranger rigs, so the clips only need
# their node path rewritten and the control-bone tracks dropped.
#
# Run: godot_console --path . --headless --script tools/build_kaykit_assets.gd

const SRC_RIG := "res://art/generated/warrior/rig.glb"
const OUT_ANIM_DIR := "res://art/generated/kaykit_anim"
const OUT_MESH_DIR := "res://art/generated/kaykit_weapons"
const TARGET_SKELETON_PATH := "Visual/Rig_Medium/Skeleton3D"

const CORE_BONES := [
	"root", "hips", "spine", "chest",
	"upperarm.l", "lowerarm.l", "wrist.l", "hand.l", "handslot.l",
	"upperarm.r", "lowerarm.r", "wrist.r", "hand.r", "handslot.r",
	"head",
	"upperleg.l", "lowerleg.l", "foot.l", "toes.l",
	"upperleg.r", "lowerleg.r", "foot.r", "toes.r",
]

# Weapon meshes baked to .res so the character scenes can hold a plain
# MeshInstance3D named after hero.gd's gear slots (1H_Sword, Spike_Shield...).
const WEAPONS := {
	"blade": "res://assets/weapons/kaykit_skeletons/Skeleton_Blade.gltf",
	"axe": "res://assets/weapons/kaykit_skeletons/Skeleton_Axe.gltf",
	"crossbow": "res://assets/weapons/kaykit_skeletons/Skeleton_Crossbow.gltf",
	"staff": "res://assets/weapons/kaykit_skeletons/Skeleton_Staff.gltf",
	"shield_large_a": "res://assets/weapons/kaykit_skeletons/Skeleton_Shield_Large_A.gltf",
	"shield_large_b": "res://assets/weapons/kaykit_skeletons/Skeleton_Shield_Large_B.gltf",
	"shield_small_a": "res://assets/weapons/kaykit_skeletons/Skeleton_Shield_Small_A.gltf",
	"shield_small_b": "res://assets/weapons/kaykit_skeletons/Skeleton_Shield_Small_B.gltf",
	"quiver": "res://assets/weapons/kaykit_skeletons/Skeleton_Quiver.gltf",
	"arrow": "res://assets/weapons/kaykit_skeletons/Skeleton_Arrow.gltf",
	"bow": "res://assets/weapons/kaykit_adventurers/bow.gltf",
	"bow_string": "res://assets/weapons/kaykit_adventurers/bow_withString.gltf",
	"sword_1h": "res://assets/weapons/kaykit_adventurers/sword_1handed.gltf",
	"shield_round": "res://assets/weapons/kaykit_adventurers/shield_round.gltf",
	# Shop stock (fix/skel-gear): ready-made Adventurers pieces only. The
	# generated/legendary models stay retired.
	"sword_2h": "res://assets/weapons/kaykit_adventurers/sword_2handed.gltf",
	"axe_2h": "res://assets/weapons/kaykit_adventurers/axe_2handed.gltf",
	"crossbow_2h": "res://assets/weapons/kaykit_adventurers/crossbow_2handed.gltf",
	"staff_light": "res://assets/weapons/kaykit_adventurers/staff.gltf",
	"shield_spikes": "res://assets/weapons/kaykit_adventurers/shield_spikes.gltf",
	"shield_square": "res://assets/weapons/kaykit_adventurers/shield_square.gltf",
	"shield_badge": "res://assets/weapons/kaykit_adventurers/shield_badge.gltf",
	"shield_round_barbarian": "res://assets/weapons/kaykit_adventurers/shield_round_barbarian.gltf",
}


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_ANIM_DIR))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_MESH_DIR))
	var src := (load(SRC_RIG) as PackedScene).instantiate()
	var ap := src.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if ap == null:
		push_error("no AnimationPlayer in " + SRC_RIG)
		quit(1)
		return
	var names := ap.get_animation_list()
	print("source clips: ", names.size())

	var shared := _build_library(ap, false)
	var shared_path := OUT_ANIM_DIR + "/kaykit_shared.res"
	print("save shared: ", ResourceSaver.save(shared, shared_path), " -> ", shared_path)
	var ranger := _build_library(ap, true)
	var ranger_path := OUT_ANIM_DIR + "/kaykit_ranger.res"
	print("save ranger: ", ResourceSaver.save(ranger, ranger_path), " -> ", ranger_path)

	for key in WEAPONS.keys():
		var path := _bake_mesh(key, WEAPONS[key])
		print("mesh ", key, " -> ", path)
	src.free()
	quit()


func _build_library(ap: AnimationPlayer, bow_aliases: bool) -> AnimationLibrary:
	var lib := AnimationLibrary.new()
	var core := {}
	for b in CORE_BONES:
		core[b] = true
	var dropped := 0
	for name in ap.get_animation_list():
		var anim := (ap.get_animation(name) as Animation).duplicate(true) as Animation
		var remove: Array[int] = []
		for i in anim.get_track_count():
			var path := String(anim.track_get_path(i))
			var bone := path.substr(path.find(":") + 1)
			if not core.has(bone):
				remove.append(i)
				dropped += 1
				continue
			anim.track_set_path(i, NodePath(TARGET_SKELETON_PATH + ":" + bone))
		for i in range(remove.size() - 1, -1, -1):
			anim.remove_track(remove[i])
		lib.add_animation(name, anim)
	print("dropped non-deform tracks: ", dropped, " clips=", lib.get_animation_list().size())
	if bow_aliases:
		# The fairy class asks for 1H_Ranged_* clips; the ranger holds a bow, so
		# the class clips are aliased onto the two-handed bow animations.
		var aliases := {
			"1H_Ranged_Aiming": "2H_Ranged_Aiming",
			"1H_Ranged_Shoot": "2H_Ranged_Shoot",
			"1H_Ranged_Shooting": "2H_Ranged_Shooting",
			"1H_Ranged_Reload": "2H_Ranged_Reload",
		}
		for alias in aliases.keys():
			var source: String = aliases[alias]
			if lib.has_animation(source):
				lib.add_animation(alias, (lib.get_animation(source) as Animation).duplicate(true))
		print("ranger aliases: ", aliases.keys())
	return lib


func _bake_mesh(key: String, gltf_path: String) -> String:
	var packed := load(gltf_path) as PackedScene
	if packed == null:
		push_error("cannot load " + gltf_path)
		return ""
	var inst := packed.instantiate()
	var mesh: Mesh = null
	for node in inst.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			if mesh == null:
				mesh = mi.mesh
			else:
				# A couple of packs ship two mesh leaves (bow + string): merge
				# them into one ArrayMesh so the node keeps its gear name.
				mesh = _merge_meshes(mesh, mi.mesh)
	if mesh == null:
		push_error("no mesh in " + gltf_path)
		inst.free()
		return ""
	var out := OUT_MESH_DIR + "/" + key + ".res"
	ResourceSaver.save(mesh, out)
	inst.free()
	return out


func _merge_meshes(a: Mesh, b: Mesh) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in a.get_surface_count():
		st.append_from(a, i, Transform3D.IDENTITY)
	for i in b.get_surface_count():
		st.append_from(b, i, Transform3D.IDENTITY)
	return st.commit()
