class_name HeroUnit
extends CharacterBody3D

const WeaponCatalog = preload("res://scripts/weapon_catalog.gd")
const SkinCatalog = preload("res://scripts/skin_catalog.gd")

signal hero_died(hero: HeroUnit)

enum Cls { WARRIOR, MAGE, FAIRY }

const GRAVITY := 26.0
const BASE_POSITION_Z := 28.0
const HERO_OUTGOING_DAMAGE_MULTIPLIER := 2.0
const DIRECT_DAMAGE_MIN_MULTIPLIER := 0.75
const DIRECT_DAMAGE_MAX_MULTIPLIER := 1.25
const CRITICAL_CHANCE := 0.05
const CRITICAL_DAMAGE_MULTIPLIER := 2.0
# The storm ultimate rolls its own crit: one tick in ten hits for double.
# Auto attacks keep the 5% CRITICAL_CHANCE above.
const ULTIMATE_CRIT_CHANCE := 0.10
const HEALTH_BAR_FILL_WIDTH := 1.7
const GROUND_Y_OFFSET := 0.05
# --- Blob shadow (cheap fake shadow; real shadow maps are off for FPS). ---
# One shared material for every hero (player, bots, RemotePlayer puppets):
# 1 draw per hero, no shadow pass, no new shader variants beyond the single
# StandardMaterial3D below. The resting hero node sits at y ~= 0.13, the
# visible arena floor at 0.14, floor decals (PlazaBorder/AltarRing) at 0.17
# and the base discs at 0.18 (no collider of their own). +0.055 puts the quad
# at ~0.186: it shades the floor decals and stays visible on the base discs
# (5.8 mm above the disc top, reverse-Z keeps that flicker-free), floating
# only ~4.6 cm above the open floor — the same convention the blessing rune
# already uses (0.19). Depth-tested, so it never shines through the floor.
const BLOB_SHADOW_SIZE := 0.9
const BLOB_SHADOW_LOCAL_Y := 0.055
const BLOB_SHADOW_ALPHA := 0.35
const HEALTH_REGEN_PER_SECOND := 10.0
# A stationary tutorial duel target still turns towards a visible enemy, so
# its bolts are aimed at the player even from across the arena.
const STATIONARY_FACE_RANGE := 40.0
const BASE_REGEN_RADIUS := 6.5
const BASE_SHIELD_RADIUS := 4.9
# Респавн бота не должен совпадать с точкой, где стоит игрок на базе.
const BASE_RESPAWN_PLAYER_CLEARANCE := 2.6
const BASE_RESPAWN_RADIUS := 4.4
const BUSH_REVEAL_DURATION := 3.0
# Death presentation. `Death_A` is a 0.8 s drop-dead clip; hiding the body on
# its exact last frame made the death read as "the hero blinked out", so the
# fallen pose is held for another second. A respawn still overrides it.
const DEATH_POSE_HOLD_SECONDS := 1.0
# The server syncs HP/alive at 1 Hz. A sync that was already in flight when the
# death packet landed says alive=true and used to call _respawn() on the first
# frame of Death_A (hero stood up at the base, server still had them dead).
# Ignore alive=true for longer than one sync period after the death.
const DEATH_SYNC_LOCK_MSEC := 1500
# Only a body brushing the leaves reveals a hidden hero: an enemy 2 m away
# (about one character width) sees through the bush, 2.1 m does not.
const BUSH_PROXIMITY_REVEAL := 2.0
const BOT_MOVE_ACCELERATION := 14.0
const BOT_RETREAT_START_RATIO := 0.22
const BOT_RETREAT_END_RATIO := 0.4
# Fountain coins are free gold for bots too. 14 m is the "take what is under
# my feet" radius; the wider trip radius below is what sends a bot to the
# fountain on purpose. Player-only coins (the tutorial lesson) never come out
# of game.nearest_gold_coin, so the tutorial keeps its coins personal.
# Both coin radii are chosen only when no Shell is alive: a live Shell
# outranks gold and sends the bot to the Shell instead.
const BOT_COIN_SEEK_RADIUS := 14.0
# The gold fountain is the only coin source and it sits at x = 37, so a 14 m
# grab radius meant bots never walked there at all: the old fight-first rule
# always won first. This radius asks for the economy walk from anywhere in the
# arena without turning every distant enemy into a detour. It is the last
# errand before the enemy fight, and still loses to a live Shell.
const BOT_COIN_TRIP_RADIUS := 50.0
# Already inside a swing (melee range is 3.5 m): answer it instead of walking
# away. Farther enemies never outrank a coin or the Shell - auto-attack keeps
# firing while the bot walks to the coin and only the movement goal changes.
# This is the only check that sits above a live Shell on purpose: a bot must
# not walk through an enemy in its face on the way to the Shell.
const BOT_SELF_DEFENSE_RADIUS := 5.5
# A living enemy this close still cancels the "two allies dead" regroup, so a
# retreat never walks through a fight.
const BOT_ENGAGE_HOLD_RADIUS := 20.0
# Safety net for the field report "bots stand and do nothing": a bot with no
# attack target and no measurable movement for this long re-plans its goal
# immediately (fresh think tick + fresh navigation target). The cooldown keeps
# the net from spinning, and a second strike re-rolls the wander offset so the
# recalculated goal is not the same unreachable point again.
const BOT_STALL_RESCAN_SECONDS := 2.0
const BOT_STALL_RESCAN_COOLDOWN := 2.0
const BOT_STALL_MOVE_EPSILON := 0.02
# Last-resort patrol for a bot with no enemy, shard, shell or coin.
# It alternates between a point near the arena centre and a staging point
# outside the enemy base. The staging point used to be the enemy base +-4 m,
# i.e. exactly the respawn ring where every hit comes back `base_shield` and
# the bot just stood there looking at an immortal defender.
const BOT_PATROL_ARRIVE_RADIUS := 2.5
const BOT_PATROL_CENTER_RADIUS := 3.0
const BOT_PATROL_BASE_RADIUS := 4.0
const BOT_BASE_CAMP_MIN_RADIUS := 13.0
# The server mirrors damage/hp in botProfiles (server/ws.go). `normal` is the
# old behaviour and must stay exactly as it was.
const BOT_PROFILES := {
	# rookie/novice: battles 1-5 and 6-10 of a new player. The damage keys are
	# neutral here; the server applies the authoritative cut (×0.5 / ×0.75) to
	# the final bot hit. speed/ability_chance/react make the bot read as slow
	# and hesitant without changing the normal profile.
	"rookie": {
		"damage": 0.8, "hp": 1.0, "interval": 1.4, "cooldown": 1.6,
		"aggression_min": 0.15, "aggression_max": 0.45,
		"think_min": 0.35, "think_max": 0.65,
		"think_interval_min": 0.9, "think_interval_max": 1.4,
		"speed": 0.7, "ability_chance": 0.25, "react": 1.8,
	},
	"novice": {
		"damage": 0.8, "hp": 1.0, "interval": 1.25, "cooldown": 1.35,
		"aggression_min": 0.2, "aggression_max": 0.7,
		"think_min": 0.2, "think_max": 0.45,
		"think_interval_min": 0.75, "think_interval_max": 1.15,
		"speed": 0.85, "ability_chance": 0.55, "react": 1.3,
	},
	"easy": {
		"damage": 0.6, "hp": 0.8, "interval": 1.35, "cooldown": 1.5,
		"aggression_min": 0.2, "aggression_max": 0.5,
		"think_min": 0.2, "think_max": 0.5,
		"think_interval_min": 0.7, "think_interval_max": 1.1,
		"speed": 1.0, "ability_chance": 1.0, "react": 1.0,
	},
	"normal": {
		"damage": 0.8, "hp": 1.0, "interval": 1.15, "cooldown": 1.2,
		"aggression_min": 0.2, "aggression_max": 1.0,
		"think_min": 0.05, "think_max": 0.35,
		"think_interval_min": 0.55, "think_interval_max": 0.9,
		"speed": 1.0, "ability_chance": 1.0, "react": 1.0,
	},
	"hard": {
		"damage": 1.0, "hp": 1.1, "interval": 1.0, "cooldown": 1.0,
		"aggression_min": 0.6, "aggression_max": 1.0,
		"think_min": 0.02, "think_max": 0.2,
		"think_interval_min": 0.4, "think_interval_max": 0.7,
		"speed": 1.0, "ability_chance": 1.0, "react": 1.0,
	},
}
const AFK_TIMEOUT := 60.0
const UI_FONT := preload("res://assets/fonts/Philosopher-Regular.ttf")
const HEALTH_BAR_3D := preload("res://scripts/health_bar_3d.gd")
const WorldNameLayer := preload("res://scripts/world_name_layer.gd")
# Legacy 3D bar fill. The 3D quad is kept as a hidden compatibility node
# (lobby.gd and older probes hold health_back/health_fill); the visible bar is
# the 2D one inside the nickname and uses the nickname colour.
const HEALTH_FILL_COLOR := Color(0.36, 0.95, 0.52, 1.0)
# Name colours for the screen-space nickname and its health bar: one source for
# both, self/ally green, enemy red.
const NAME_COLOR_SELF := Color(0.74, 1.0, 0.72)
const NAME_COLOR_ALLY := Color(0.6, 1.0, 0.64)
const NAME_COLOR_ENEMY := Color(1.0, 0.46, 0.4)
# Nickname anchor above the feet. The 2D HP bar is a child of the nickname and
# sits a fixed 2 px under its text box.
const NAME_TAG_HEIGHT := 2.78
const WEAPON_MAGE_GLOW := Color(0.35, 0.78, 1.0)
const WEAPON_WARRIOR_GLOW := Color(1.0, 0.64, 0.24)
const WEAPON_FAIRY_GLOW := Color(0.55, 1.0, 0.62)
const WARRIOR_SWING_SOUNDS := [
	preload("res://audio/sfx/warrior_attack_sword_01.ogg"),
]
const WARRIOR_HIT_SOUNDS := [
	preload("res://audio/sfx/warrior_hit.ogg"),
]
const MAGE_ATTACK_SOUNDS := [
	preload("res://audio/sfx/mage_ice_ball.ogg"),
]
const MAGE_HIT_SOUNDS := [
	preload("res://audio/sfx/mage_hit.ogg"),
]
const FAIRY_ATTACK_SOUNDS := [
	preload("res://audio/sfx/fairy_bow_release_01.ogg"),
]
const FAIRY_HIT_SOUNDS := [
	preload("res://audio/sfx/fairy_hit.ogg"),
]
const WARRIOR_ULT_SOUND := [
	preload("res://audio/sfx/warrior_quake_ult.ogg"),
]
const VFX_HIT_SCENE: PackedScene = preload("res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/hit/vfx_hit_01.tscn")
const VFX_HIT_02_SCENE: PackedScene = preload("res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/hit/vfx_hit_02.tscn")
const VFX_BIG_IMPACT_SCENE: PackedScene = preload("res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/big_impact/vfx_big_impact_01.tscn")
const VFX_BIG_IMPACT_02_SCENE: PackedScene = preload("res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/big_impact/vfx_big_impact_02.tscn")
const VFX_LIGHTNING_SCENE: PackedScene = preload("res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/impact/vfx_impact_01.tscn")
const VFX_GOLDEN_SCENE: PackedScene = preload("res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/impact/vfx_impact_02.tscn")
const VFX_HIT_SOUND: AudioStream = preload("res://assets/audio/Soundza_Game_SFX_Pack/hits_impacts/deep_punch_impact.ogg")
const FOOTSTEP_SOUNDS := [
	preload("res://assets/audio/kenney_rpg/footstep_0.ogg"),
	preload("res://assets/audio/kenney_rpg/footstep_1.ogg"),
	preload("res://assets/audio/kenney_rpg/footstep_2.ogg"),
	preload("res://assets/audio/kenney_rpg/footstep_3.ogg"),
	preload("res://assets/audio/kenney_rpg/footstep_4.ogg"),
]
const ABILITY_SOUNDS := [
	[
		preload("res://audio/sfx/warrior_dash_shadow.ogg"),
		preload("res://audio/sfx/warrior_bloodthirst.ogg"),
		null,
	],
	[
		preload("res://audio/sfx/mage_root_vines_short.ogg"),
		preload("res://audio/sfx/mage_heal_chime.ogg"),
		preload("res://audio/sfx/mage_storm_ult.ogg"),
	],
	[
		preload("res://audio/sfx/fairy_stun_shot.ogg"),
		preload("res://audio/sfx/fairy_crit_draw_release.ogg"),
		preload("res://audio/sfx/fairy_blessing.ogg"),
	],
]
const VFX_BIG_IMPACT_SOUND: AudioStream = preload("res://assets/audio/Soundza_Game_SFX_Pack/explosions/fireball_explosion.ogg")
const VFX_LIGHTNING_SOUND: AudioStream = preload("res://assets/audio/Soundza_Game_SFX_Pack/magic/spell_2.ogg")
const VFX_GOLDEN_SOUND: AudioStream = preload("res://assets/audio/Soundza_Game_SFX_Pack/pickups_powerups/synth_power_up_ascending.ogg")
const MAGE_STORM_DURATION := 5.0
const MAGE_STORM_RADIUS := 10.0
const WARRIOR_ULT_RADIUS := 8.0
const FAIRY_ULT_RADIUS := 5.0
const FAIRY_ULT_DAMAGE := 75.0
const FAIRY_ULT_SLOW := 0.3
const FAIRY_ULT_SLOW_DURATION := 2.0
const MAGE_STORM_DAMAGE := 70.0
# Storm tick contract (option 5A): 70 base rolls 52.5-87.5 non-crit and
# 105-175 on the 10% x2 ultimate crit. The x2 outgoing hit (HERO_OUTGOING_*)
# puts a normal network tick at 105-175 and a crit at 210-350, so server/ws.go
# keeps classBaseDamage[1]=39, ult_lightning_storm multiplier 1.4 (=54.6) and
# clips the storm to mageUltDamageCap = 250.
const FAIRY_CRIT_CAST_TIME := 1.0
const FAIRY_CRIT_MULTIPLIER := 3.0
const CRIT_CAST_COLOR := Color(1.0, 0.16, 0.1)
# One cast of these sends one intent per target; a denial for one target must
# not refund the whole cast or the player could cast again while the server is
# still counting the cooldown.
const MULTI_TARGET_INTENT_SKILLS := ["fear_ult", "fairy_ult", "golden_blessing", "ult_lightning_storm"]

const CLASS_DATA := {
	Cls.WARRIOR: {
		"name": "Воин",
		"title": "Воин Света",
		"hp": 1050.0,
		"speed": 6.4,
		"range": 3.5,
		"damage": 44.0,
		"interval": 0.6,
		"attack_anim_time": 0.25,
		"ranged": false,
		"color": Color(1.0, 0.78, 0.4),
		"abilities": [
			{"name": "Теневой рывок", "cd": 8.0, "type": "shadow_assassin", "effect": "урон 88"},
			{"name": "Жажда крови", "cd": 10.0, "type": "crit_buff", "effect": "след. удар ×2"},
			{"name": "Крик ужаса", "cd": 37.5, "type": "fear_ult", "effect": "урон 120"},
		],
	},
	Cls.MAGE: {
		"name": "Маг",
		"title": "Маг-целитель",
		"hp": 1000.0,
		"speed": 5.9,
		"range": 9.0,
		"damage": 39.0,
		"interval": 1.0,
		"ranged": true,
		"color": Color(0.6, 0.95, 1.0),
		"abilities": [
			{"name": "Лозы", "cd": 10.0, "type": "root", "effect": "урон 40"},
			{"name": "Исцеление", "cd": 8.0, "type": "heal", "effect": "+100–300 HP"},
			{"name": "Грозовой шквал", "cd": 42.0, "type": "ult_lightning_storm", "effect": "урон 140/тик"},
		],
	},
	Cls.FAIRY: {
		"name": "Охотница",
		"title": "Охотница",
		"hp": 950.0,
		"speed": 4.5,
		"range": 11.0,
		"damage": 60.0,
		"interval": 0.75,
		"ranged": true,
		"color": Color(0.72, 0.95, 0.55),
		"abilities": [
			{"name": "Оглушающий выстрел", "cd": 12.0, "type": "stun_shot", "effect": "урон 80"},
			{"name": "100% Крит", "cd": 15.0, "type": "crit_shot", "effect": "урон 360"},
			{"name": "Золотое благословение", "cd": 36.0, "type": "golden_blessing", "effect": "урон 150"},
		],
	},
}

const GEAR_NAMES := [
	"1H_Sword", "1H_Sword_Offhand", "2H_Sword",
	"Badge_Shield", "Rectangle_Shield", "Round_Shield", "Spike_Shield",
	"1H_Wand", "2H_Staff", "Spellbook", "Spellbook_open",
	"1H_Crossbow", "2H_Crossbow", "Knife", "Knife_Offhand", "Throwable",
	"1H_Axe", "1H_Axe_Offhand", "2H_Axe", "Barbarian_Round_Shield", "Mug",
	# KayKit Ranger: the bow is its own gear-slot name, so the skin can show it
	# like a built-in weapon and a shop item can hide it.
	"Bow",
	# Skeleton-Rogue back prop (free Dark archer default).
	"Quiver",
]
const GEAR_DEFAULT := {
	Cls.WARRIOR: ["1H_Sword", "Spike_Shield"],
	Cls.MAGE: ["1H_Wand"],
	Cls.FAIRY: ["1H_Crossbow"],
}
const SHIELD_FALLBACK_ORDER := [
	"Barbarian_Round_Shield", "Spike_Shield", "Round_Shield",
	"Rectangle_Shield", "Badge_Shield",
]

# Exact clip names of the shared humanoid rig. A substring search for "idle"
# matched `2H_Melee_Idle` first (it sorts before `Idle`), so every hero stood in
# a two-handed melee stance; "attack" only ever matched `1H_Melee_Attack_Chop`.
# Strict per-class names are resolved in `_preferred_anim_names()`.
const ANIM_IDLE := "Idle"
const ANIM_IDLE_2H_MELEE := "2H_Melee_Idle"
const ANIM_MAGE_IDLE := "Spellcasting"
const ANIM_FAIRY_AIM := "1H_Ranged_Aiming"
const ANIM_FAIRY_SHOOT := "1H_Ranged_Shoot"
const ANIM_MAGE_SHOOT := "Spellcast_Shoot"
const ANIM_1H_ATTACK := "1H_Melee_Attack_Chop"
const ANIM_2H_ATTACKS := ["2H_Melee_Attack_Slice", "2H_Melee_Attack_Chop"]
const ANIM_FALLBACK_IDLE := "Idle_A"

var game: Node = null
var team := 0
var hero_class: int = Cls.WARRIOR
var is_player := false
var bot_difficulty := "normal"
var gear_nodes: Dictionary = {}
var network_id := 0
## Cosmetic skin for a host-simulated showcase bot. Set before setup(); 0 means
## the plain class rig. Player heroes never read it (they use MetaProgression),
## so a bot skin can never leak into the local player's outfit.
var bot_skin_id := 0
## Lobby showcase override. The wardrobe previews a side's slot without
## equipping it, so the stand must draw an explicit body: -1 keeps the normal
## MetaProgression lookup (last equipped skin), 0 is the base class body and a
## skin id is that skin on its own side. Set before setup(); battle heroes never
## read it (they are player/`game != null`).
var preview_skin_id := -1
var afk_active := false
var afk_idle_time := 0.0
var afk_label: Label3D = null
var display_name := ""

var max_health := 200.0
var health := 200.0
var last_server_hp := -1.0
var seconds_since_damage := 0.0
var move_speed := 6.0
var attack_range := 2.5
var attack_damage := 20.0
var attack_interval := 0.8
var attack_animation_duration := 0.45
var attack_speed_multiplier := 1.0
var bonus_regen_per_second := 0.0
var damage_reduction := 0.0
var lifesteal_fraction := 0.0
var cooldown_reduction := 0.0
var stun_duration_reduction := 0.0
var ranged := false

var carrying := false
var dead := false
# True from _die() until the Death_A clip (plus its hold) has played out. The
# body and the weapon must stay on screen for that whole time: hiding on the
# very last frame turned the fall into a teleport-out.
var death_anim_active := false
# Whether the body was actually on screen when the hero died. A death in the
# fog must not pop into view for the death clip.
var death_body_visible := false
# Time.get_ticks_msec() of the death. A 1 Hz server sync that was already in
# flight when the death packet arrived used to respawn the hero on frame one.
var dead_since_msec := 0
var tutorial_dummy := false
var tutorial_hold := false
var tutorial_stationary := false
var tutorial_spawn_grace := 0.0
var bot_gold := 0
var match_coins_collected := 0
var match_gold_spent := 0
var match_kills := 0
var match_deaths := 0
var match_damage_dealt := 0.0
var match_shells := 0
var match_crystals := 0
var bot_purchased_shop_items: Array[String] = []
var stun_timer := 0.0
var slow_timer := 0.0
var slow_factor := 0.0
var footstep_timer := 0.0
var footstep_player: AudioStreamPlayer
var ability_sfx_player: AudioStreamPlayer
var attack_cd := 0.0
var attack_anim_time := 0.0
var respawn_timer := 0.0
var network_respawn_grace := 0.0
var base_stand_timer := 0.0
var spawn_protection := 0.0
var base_heal_tick := 0.0
var ability_cds: Array[float] = [0.0, 0.0, 0.0]
var cast_flash := 0.0
var lightning_storm_timer := 0.0
var lightning_storm_tick_timer := 0.0
var lightning_storm_ring: MeshInstance3D
var crit_buff := false
var crit_buff_timer := 0.0
var crit_buff_multiplier := 2.0
var crit_buff_ring: MeshInstance3D = null
var crit_cast_timer := 0.0
var crit_cast_target: Node3D = null
# Prebuilt once per weapon: the tinted materials, the spark burst and the
# channel light are reused for every cast. Duplicating materials and building
# particles at cast time compiled shaders and cost 20-400 ms on the first
# casts (hundreds of ms on the Compatibility renderer).
var crit_cast_material_restores: Array = []
var crit_cast_particle_restores: Array = []
var crit_cast_particles: CPUParticles3D = null
var crit_cast_light: OmniLight3D = null
var crit_cast_visuals_ready := false
var crit_cast_visuals_warmed := false
## One-shot guard for warm_combat_clips(): the attack/shot/run/death tracks are
## evaluated once during the loading warm instead of on the first real swing.
var combat_clips_warmed := false
var blessing_timer := 0.0
var blessing_ring: Node3D = null
var blessing_rune: MeshInstance3D = null
var blessing_ground_timer := 0.0

var ai_goal := Vector3.ZERO
var navigation_agent: NavigationAgent3D = null
var navigation_target_set := false
var ai_think := 0.0
var ai_attack_target: Node3D = null
var ai_offset := Vector3.ZERO
var ai_retreating := false
var ai_kiting := false
var ai_aggression := 0.5
var ai_strafe_sign := 1.0
var ai_strafe_timer := 0.0
var ai_target_lock := 0.0
var ai_escort_angle := 0.0
var ai_hesitation := 0.0
var ai_stall_timer := 0.0
var ai_stall_rescan_cd := 0.0
var ai_stall_strikes := 0
var ai_stall_last_position := Vector3.INF
var ai_patrol_side := 0
var ai_regrouping := false
var seen_enemies: Dictionary = {}

var visual: Node3D
# Soft fake shadow under the feet (see make_blob_shadow). Child of `visual`,
# so death/respawn, fog occlusion and the bush fade all cover it for free.
var blob_shadow: MeshInstance3D = null
var model_fit_scale := 1.0
# Scene the current visual was built from ("" for the placeholder body). Probes
# and QA read this to prove which skin/body a hero really renders.
var model_path := ""
# Skin id the current visual was built with (0 = plain class body). Used by
# refresh_side_skin() to rebuild exactly once when the team changes the answer.
var _built_skin_id := -1
var anim_player: AnimationPlayer = null
var current_anim := ""
var two_handed_attack_index := -1
var weapon_attachment: Node3D = null
var weapon_instance: Node3D = null
var weapon_anim_player: AnimationPlayer = null
var weapon_skeleton: Skeleton3D = null
var weapon_bone_index: int = -1
var weapon_base_scale := 1.0
var weapon_rotation_offset := Vector3.ZERO
var weapon_world_offset := Vector3.ZERO
var weapon_roll := 0.0
var weapon_lean := 0.0
# Purchased gear (weapon and shield) is one list so a two-handed weapon, a
# one-handed weapon + shield and the bare class default all share the same
# per-frame bone follow. `weapon_instance` stays the weapon's entry for the
# lobby showcase and the cast position.
var external_gear: Array = []
var shield_instance: Node3D = null
var shield_attachment: Node3D = null
# Lobby showcase only: an extra world-space turn around the grip. The catalogue
# rotation is tuned for the match camera behind the hero; the inventory camera
# looks at the front, where a shaft can point straight at the lens and read as a
# blob. `lobby.gd::_pose_preview_weapon_for_showcase` sets this, every gear
# refresh resets it, and a match never touches it (identity).
var weapon_preview_turn := Basis.IDENTITY
# Lobby showcase only: a uniform scale about the grip, applied on top of the
# catalogue scale. The catalogue factors differ 3x (staff 0.62, bow 1.43) and the
# showcase camera is much closer than the match one, so lobby.gd sizes the prop
# to read in the portrait. Matches always see 1.0.
var weapon_preview_scale := 1.0
var combat_audio_players: Dictionary = {}
var health_back: MeshInstance3D
var health_fill: MeshInstance3D
var health_label: Label3D
# Screen-space nickname (see scripts/world_name_layer.gd). It lives in a shared
# CanvasLayer, not under this node, so it must not be treated as a child.
var name_label: Label
var name_is_player := false
var stun_label: Label3D
var stun_ring: MeshInstance3D
var name_plate: Sprite3D
var status_root: Node3D
var preview_mode := false
var occluded_from_player := false
var carry_light: OmniLight3D
var bush_zones: Array[Area3D] = []
var in_bush := false
var name_label_timer := 0.0
var bush_reveal_timer := 0.0
var bush_visual_hidden := false
# Set by roll_ultimate_damage: the caller (game.mage_storm_tick) forwards it
# to take_damage so the crit number and the network intent agree.
var last_ultimate_crit := false
var in_shop_zone := false
var shop_manual_dismissed := false


func setup(p_game: Node, p_class: int, p_team: int, p_player: bool) -> void:
	game = p_game
	hero_class = p_class
	team = p_team
	is_player = p_player
	var data: Dictionary = CLASS_DATA[hero_class]
	max_health = data["hp"]
	health = max_health
	move_speed = data["speed"]
	attack_range = data["range"]
	attack_damage = data["damage"]
	attack_interval = data["interval"]
	var profile := _bot_profile()
	if not is_player:
		attack_damage *= float(profile["damage"])
		attack_interval *= float(profile["interval"])
		max_health *= float(profile["hp"])
		health = max_health
		# Gentle mode: a rookie bot walks slower (and then accelerates via the
		# AI acceleration), so it is easier to outrun and to kite.
		move_speed *= float(profile.get("speed", 1.0))
		# характер: кто-то лезет первым, кто-то держится сзади
		ai_aggression = randf_range(float(profile["aggression_min"]), float(profile["aggression_max"]))
	attack_animation_duration = float(data.get("attack_anim_time", 0.45))
	ranged = data["ranged"]
	display_name = data["name"]
	ai_offset = Vector3(randf_range(-3.0, 3.0), 0.0, randf_range(-3.0, 3.0))
	ai_think = randf_range(float(profile["think_min"]), float(profile["think_max"]))
	ai_strafe_sign = -1.0 if randf() < 0.5 else 1.0
	ai_strafe_timer = randf_range(1.5, 3.0)
	ai_escort_angle = randf() * TAU
	ai_target_lock = 0.0
	ai_hesitation = 0.0
	if not is_player:
		navigation_agent = NavigationAgent3D.new()
		navigation_agent.name = "BotNavigationAgent"
		navigation_agent.path_desired_distance = 0.55
		navigation_agent.target_desired_distance = 0.8
		navigation_agent.avoidance_enabled = true
		navigation_agent.radius = 0.6
		add_child(navigation_agent)
	_build_body()
	_build_visual()
	footstep_player = AudioStreamPlayer.new()
	footstep_player.name = "Footsteps"
	footstep_player.max_polyphony = 1
	add_child(footstep_player)
	ability_sfx_player = AudioStreamPlayer.new()
	ability_sfx_player.name = "AbilitySfx"
	ability_sfx_player.max_polyphony = 1
	add_child(ability_sfx_player)
	_update_health_display()


func _find_skeleton(node: Node) -> Skeleton3D:
	if node == null:
		return null
	if node is Skeleton3D:
		return node as Skeleton3D
	for child in node.get_children():
		var found := _find_skeleton(child)
		if found != null:
			return found
	return null


func _update_weapon_transform() -> void:
	# Every external item follows its own hand bone every frame; built-in gear
	# is a child of a BoneAttachment3D and does not need this.
	for entry in external_gear:
		apply_gear_transform(entry, weapon_preview_turn, weapon_preview_scale)
		var instance := entry.get("instance") as Node3D
		if instance == null or not is_instance_valid(instance):
			continue
		# The weapon must disappear with the hero (death, bush stealth, fog), but
		# only after the death clip has played: a sword that vanishes a frame
		# before the body falls reads as a glitch.
		instance.visible = (not dead or death_anim_active) and (visual == null or visual.visible)


func _process(delta: float) -> void:
	# Health is drawn every rendered frame, not only on damage: regen, base
	# heal, server sync and respawn must all move the 3D bar immediately.
	# Keeping it in _process also covers heroes whose physics is paused
	# (tutorial hold/dummy) and dead heroes waiting for respawn.
	_update_health_display()
	_update_weapon_transform()
	if stun_label != null and is_instance_valid(stun_label):
		var stunned := stun_timer > 0.0 and not dead and (is_player or not occluded_from_player)
		stun_label.visible = stunned
		if stun_ring != null and is_instance_valid(stun_ring):
			stun_ring.visible = stunned
			if stunned:
				stun_ring.rotation.y += delta * 4.0
		if stunned:
			if stun_label.text != "СТАН":
				stun_label.text = "СТАН"
	name_label_timer -= delta
	if name_label_timer <= 0.0:
		name_label_timer = 0.25
		_update_name_visibility()


## Shared blob-shadow pool: one radial GradientTexture2D + one StandardMaterial3D
## for the whole process (mirrors FxUtils.blessing_rune_material). Every hero
## gets its own MeshInstance3D but overrides with this single material, so the
## blob adds one draw call and zero shader links after the first warm-up.
static var _blob_shadow_material: StandardMaterial3D = null


static func blob_shadow_material() -> StandardMaterial3D:
	if _blob_shadow_material != null:
		return _blob_shadow_material
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.35, 0.7, 1.0])
	gradient.colors = PackedColorArray([
		Color(0.0, 0.0, 0.0, 1.0),
		Color(0.0, 0.0, 0.0, 0.9),
		Color(0.0, 0.0, 0.0, 0.35),
		Color(0.0, 0.0, 0.0, 0.0),
	])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(0.5, 0.0)
	texture.width = 64
	texture.height = 64
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(0.0, 0.0, 0.0, BLOB_SHADOW_ALPHA)
	material.albedo_texture = texture
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = false
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	_blob_shadow_material = material
	return material


## One soft dark ellipse under a hero. Horizontal, never rotates with the
## model (the visual node only turns around Y), cast_shadow off, follows the
## hero through its parent so it costs nothing per frame.
static func make_blob_shadow() -> MeshInstance3D:
	var blob := MeshInstance3D.new()
	blob.name = "BlobShadow"
	var quad := QuadMesh.new()
	quad.size = Vector2(BLOB_SHADOW_SIZE, BLOB_SHADOW_SIZE)
	blob.mesh = quad
	blob.material_override = blob_shadow_material()
	blob.rotation_degrees.x = -90.0
	blob.position = Vector3(0.0, BLOB_SHADOW_LOCAL_Y, 0.0)
	blob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return blob


func _build_body() -> void:
	collision_layer = 1
	collision_mask = 1
	var col := CollisionShape3D.new()
	col.name = "Collision"
	var shape := CapsuleShape3D.new()
	shape.radius = 0.42
	shape.height = 1.7
	col.shape = shape
	col.position = Vector3(0.0, 0.85, 0.0)
	add_child(col)

	visual = Node3D.new()
	visual.name = "Visual"
	add_child(visual)

	status_root = Node3D.new()
	status_root.name = "StatusRoot"
	status_root.top_level = true
	add_child(status_root)

	var local_player: HeroUnit = game.get("player") as HeroUnit if game != null else null
	var is_ally := is_player or (local_player != null and local_player.team == team)
	var ring_color := Color(0.18, 1.0, 0.52) if is_ally else Color(1.0, 0.2, 0.16)
	var ring := FxUtils.soft_ground_glow(2.4, ring_color, 0.0, 0.42)
	ring.name = "TeamRing"
	ring.position = Vector3(0.0, GROUND_Y_OFFSET, 0.0)
	visual.add_child(ring)

	blob_shadow = make_blob_shadow()
	visual.add_child(blob_shadow)

	_build_health_bar()
	_build_health_label()
	_build_name_label()
	_build_stun_indicator()

	carry_light = null
	# Only the local player ever carries the shard. A bot/mate paid a third omni
	# light (an energy-0 light still takes a light slot in the render budget)
	# for a glow it can never show.
	if is_player and not DeviceProfile.mobile_ui and not _tutorial_effects_off():
		carry_light = OmniLight3D.new()
		carry_light.light_color = Color(0.7, 0.9, 1.0)
		carry_light.light_energy = 0.0
		carry_light.omni_range = 5.0
		carry_light.position = Vector3(0.0, 2.4, 0.0)
		add_child(carry_light)
	_build_combat_audio_players()


func _build_combat_audio_players() -> void:
	for channel in ["attack", "impact", "ultimate"]:
		var player := AudioStreamPlayer3D.new()
		player.name = "CombatAudio_%s" % channel.capitalize()
		player.bus = "Master"
		player.max_polyphony = 4
		player.max_distance = 30.0
		player.unit_size = 2.5
		player.volume_db = -6.0
		player.position = Vector3(0.0, 1.0, 0.0)
		add_child(player)
		combat_audio_players[channel] = player


func _play_footstep(volume_db := -24.0) -> void:
	if footstep_player == null or footstep_player.playing:
		return
	footstep_player.stream = FOOTSTEP_SOUNDS[randi_range(0, FOOTSTEP_SOUNDS.size() - 1)]
	footstep_player.volume_db = volume_db
	footstep_player.play()


func _play_ability_sfx(index: int) -> void:
	if not is_player or ability_sfx_player == null:
		return
	if hero_class < 0 or hero_class >= ABILITY_SOUNDS.size():
		return
	if index < 0 or index >= ABILITY_SOUNDS[hero_class].size():
		return
	var stream: AudioStream = ABILITY_SOUNDS[hero_class][index]
	if stream == null:
		return
	ability_sfx_player.stream = stream
	ability_sfx_player.volume_db = -3.0
	ability_sfx_player.play()


func _play_combat_sfx(channel: String, sounds: Array, volume_db: float) -> void:
	var player := combat_audio_players.get(channel) as AudioStreamPlayer3D
	if player == null or sounds.is_empty():
		return
	player.stream = sounds[randi_range(0, sounds.size() - 1)] as AudioStream
	player.volume_db = volume_db
	player.play()


func _play_class_attack_sfx() -> void:
	if game != null and game.has_method("sfx_qa_log"):
		game.call("sfx_qa_log", "swing", network_id, 0, "local")
	match hero_class:
		Cls.WARRIOR:
			_play_combat_sfx("attack", WARRIOR_SWING_SOUNDS, -5.0)
		Cls.MAGE:
			_play_combat_sfx("attack", MAGE_ATTACK_SOUNDS, -7.0)
		Cls.FAIRY:
			_play_combat_sfx("attack", FAIRY_ATTACK_SOUNDS, -6.0)


func _play_class_hit_sfx() -> void:
	if game != null and game.has_method("sfx_qa_log"):
		game.call("sfx_qa_log", "hit", network_id, 0, "local")
	match hero_class:
		Cls.WARRIOR:
			_play_combat_sfx("impact", WARRIOR_HIT_SOUNDS, -7.0)
		Cls.MAGE:
			_play_combat_sfx("impact", MAGE_HIT_SOUNDS, -8.0)
		Cls.FAIRY:
			_play_combat_sfx("impact", FAIRY_HIT_SOUNDS, -7.0)


func _vfx_palette() -> Dictionary:
	match hero_class:
		Cls.WARRIOR:
			return {
				"primary": Color(1.0, 0.3, 0.16),
				"secondary": Color(1.0, 0.72, 0.24),
				"light": Color(1.0, 0.38, 0.12),
			}
		Cls.MAGE:
			return {
				"primary": Color(0.28, 0.7, 1.0),
				"secondary": Color(0.78, 0.94, 1.0),
				"light": Color(0.3, 0.64, 1.0),
			}
		_:
			return {
				"primary": Color(0.68, 1.0, 0.42),
				"secondary": Color(1.0, 0.8, 0.28),
				"light": Color(0.78, 1.0, 0.45),
			}


## True when this build must spend the reduced VFX budget: a phone, a browser
## (desktop web included) or any quality preset below high. The old gate was
## `mobile_ui` only, so a desktop browser paid the full effect set (a light and
## 5-11 particle systems per hit) during a 3v3.
func _cheap_vfx_budget() -> bool:
	return (
		DeviceProfile.mobile_ui
		or DeviceProfile.is_web
		or DeviceProfile.effective_quality() != DeviceProfile.QUALITY_HIGH
	)


func _tutorial_effects_off() -> bool:
	# `game.get()` on a stub may return null; compare to true instead of
	# bool(null), which is not a valid constructor in GDScript.
	return game != null and is_instance_valid(game) and game.get("tutorial_mode") == true


func _tutorial_fx_suppressed() -> bool:
	# Tutorial keeps every decorative effect off, except the local player's own
	# combat VFX: the owner wants the lesson to read exactly like a real fight
	# on the player's side. Bots, the dummy and the lesson target stay silent.
	return _tutorial_effects_off() and not is_player


func spawn_attack_impact_vfx(pos: Vector3, effect_type: String = "") -> void:
	if _tutorial_fx_suppressed():
		return
	if effect_type == "root" or effect_type == "stun":
		spawn_ability_vfx(0, pos)
		return
	var scene := VFX_HIT_SCENE
	# Class-tinted hit scenes are for the local player only: six bots swapping
	# five scenes is the bulk of the scene count in a 3v3. Bots share hit_01,
	# whose particles _prepare_vfx already reduces.
	if is_player and not DeviceProfile.mobile_ui:
		match hero_class:
			Cls.MAGE:
				scene = VFX_GOLDEN_SCENE
			Cls.FAIRY:
				scene = VFX_HIT_02_SCENE
	var palette := _vfx_palette()
	spawn_vfx(scene, pos, 1.2, 1.3, 1.5, palette["primary"], palette["secondary"], palette["light"])


func spawn_ability_vfx(index: int, pos: Vector3) -> void:
	if _tutorial_fx_suppressed():
		return
	var scene: PackedScene = VFX_HIT_SCENE
	var effect_scale := 1.15
	var effect_emission := 1.4
	var effect_light := 1.5
	if not is_player:
		# Bot abilities are numerous and decorative: one cheap hit scene for the
		# whole field instead of six variant compiles at the first clash.
		spawn_vfx(scene, pos, effect_scale, effect_emission, effect_light, Color(1, 1, 1), Color(1, 0.8, 0.4), Color(1, 0.8, 0.4))
		return
	match hero_class:
		Cls.WARRIOR:
			match index:
				0:
					scene = VFX_HIT_02_SCENE
				1:
					scene = VFX_LIGHTNING_SCENE
					effect_scale = 1.5
					effect_emission = 1.8
					effect_light = 2.0
				_:
					scene = VFX_BIG_IMPACT_SCENE
					effect_scale = 2.0
					effect_emission = 1.8
					effect_light = 3.0
		Cls.MAGE:
			match index:
				0:
					scene = VFX_HIT_SCENE
				1:
					scene = VFX_GOLDEN_SCENE
					effect_scale = 1.5
					effect_emission = 1.8
					effect_light = 2.0
				_:
					scene = VFX_LIGHTNING_SCENE
					effect_scale = 2.0
					effect_emission = 1.8
					effect_light = 3.0
		Cls.FAIRY:
			match index:
				0:
					scene = VFX_HIT_SCENE
				1:
					scene = VFX_LIGHTNING_SCENE
					effect_scale = 1.5
					effect_emission = 1.8
					effect_light = 2.0
				_:
					scene = VFX_GOLDEN_SCENE
					effect_scale = 2.0
					effect_emission = 1.8
					effect_light = 1.2
	var palette := _vfx_palette()
	spawn_vfx(scene, pos, effect_scale, effect_emission, effect_light, palette["primary"], palette["secondary"], palette["light"])


static var _vfx_pool: Dictionary = {}

## Per-scene pool cap. A 3v3 melee keeps ~12 hit scenes in flight at once, so the
## old cap of 8 forced a fresh instantiate (scene load, shader link, particle
## buffers) on every further hit. 20 covers the busiest fight without growing
## without bound.
const VFX_POOL_LIMIT := 20


func _vfx_key(scene: PackedScene) -> String:
	var path := scene.resource_path
	return path if not path.is_empty() else str(scene)


func _acquire_vfx(scene: PackedScene) -> Node3D:
	var key := _vfx_key(scene)
	var pool: Array = _vfx_pool.get(key, [])
	while not pool.is_empty():
		var node = pool.pop_back()
		if node != null and is_instance_valid(node):
			return node as Node3D
	return scene.instantiate() as Node3D


func _prepare_vfx(effect: Node3D, _scene: PackedScene) -> void:
	if _cheap_vfx_budget():
		# Mobile GPUs and browsers choke on large particle bursts; halve the
		# count and simulate at 30 Hz, which is visually indistinguishable in
		# combat. Low quality cuts them further: this is the main GPU heat
		# source.
		var low_quality := DeviceProfile.effective_quality() == DeviceProfile.QUALITY_LOW
		var divisor := 4 if low_quality else 2
		var particle_fps := 20 if low_quality else 30
		for node in effect.find_children("*", "GPUParticles3D", true, false):
			var particles := node as GPUParticles3D
			particles.amount = maxi(4, particles.amount / divisor)
			particles.fixed_fps = particle_fps
		for node in effect.find_children("*", "CPUParticles3D", true, false):
			var particles := node as CPUParticles3D
			particles.amount = maxi(4, particles.amount / divisor)
			particles.fixed_fps = particle_fps
		for node in effect.find_children("*", "Light3D", true, false):
			(node as Light3D).visible = false
	effect.set_meta("vfx_geo", effect.find_children("*", "GeometryInstance3D"))
	effect.set_meta("vfx_lights", effect.find_children("*", "Light3D"))
	effect.set_meta("vfx_particles", effect.find_children("*", "GPUParticles3D") + effect.find_children("*", "CPUParticles3D"))
	var audio_player := effect.find_child("AudioStreamPlayer3D", true, false) as AudioStreamPlayer3D
	if audio_player != null:
		audio_player.max_polyphony = 1
		audio_player.max_distance = 30.0
		audio_player.unit_size = 2.5
		audio_player.volume_db = -6.0
		audio_player.bus = "Master"
	effect.set_meta("vfx_audio", audio_player)
	effect.set_meta("vfx_anim", effect.find_child("AnimationPlayer", true, false) as AnimationPlayer)
	effect.set_meta("vfx_ready", true)


func _release_vfx(effect: Node3D, key: String) -> void:
	if not is_instance_valid(effect):
		return
	effect.visible = false
	var audio_player := effect.get_meta("vfx_audio", null) as AudioStreamPlayer3D
	if audio_player != null:
		audio_player.stop()
	for node in effect.get_meta("vfx_particles", []):
		if is_instance_valid(node):
			if node is GPUParticles3D:
				(node as GPUParticles3D).emitting = false
			elif node is CPUParticles3D:
				(node as CPUParticles3D).emitting = false
	var pool: Array = _vfx_pool.get(key, [])
	if pool.size() < VFX_POOL_LIMIT:
		pool.append(effect)
		_vfx_pool[key] = pool
	else:
		# Full: keep the node that was just used (its programs are hot) and drop
		# the oldest pooled one instead of freeing this one, so the next acquire
		# still finds a ready scene rather than instantiating a new one.
		var oldest = pool.pop_front()
		pool.append(effect)
		_vfx_pool[key] = pool
		if oldest != null and oldest != effect and is_instance_valid(oldest):
			(oldest as Node3D).queue_free()


func spawn_vfx(
	vfx_scene: PackedScene,
	pos: Vector3,
	effect_scale: float = 1.6,
	effect_emission: float = 1.6,
	effect_light_energy: float = 2.0,
	primary_tint: Color = Color(1.0, 1.0, 1.0),
	secondary_tint: Color = Color(1.0, 0.8, 0.4),
	light_tint: Color = Color(1.0, 0.8, 0.4),
	play_vfx_audio: bool = true
) -> void:
	if vfx_scene == null:
		return
	if _tutorial_fx_suppressed():
		# Tutorial: bots, the dummy and the lesson target spawn no VFX at all.
		return
	var profiler_start := Time.get_ticks_usec() if CombatProfiler.enabled else 0
	var key := _vfx_key(vfx_scene)
	var effect := _acquire_vfx(vfx_scene)
	if effect == null:
		return
	var effect_parent: Node = game if game != null and is_instance_valid(game) else get_tree().current_scene
	if effect_parent == null:
		effect.free()
		return
	if effect.get_parent() == null:
		effect_parent.add_child(effect)
	elif effect.get_parent() != effect_parent:
		effect.reparent(effect_parent)
	if not bool(effect.get_meta("vfx_ready", false)):
		_prepare_vfx(effect, vfx_scene)
	var effect_position := pos
	effect_position.y += 0.6
	effect.visible = true
	effect.process_mode = Node.PROCESS_MODE_INHERIT
	effect.global_position = effect_position
	effect.scale = Vector3.ONE * effect_scale
	# Apply emission to GeometryInstance3D nodes that have StandardMaterial3D
	for child in effect.get_meta("vfx_geo", []):
		if not is_instance_valid(child):
			continue
		var mat := child.get("material_override") as StandardMaterial3D
		if mat != null:
			# The material comes from the shared VFX scene: duplicate it once per
			# instance before tinting, or every hero recolours the same resource.
			if not bool(child.get_meta("vfx_own_material", false)):
				mat = mat.duplicate() as StandardMaterial3D
				child.set("material_override", mat)
				child.set_meta("vfx_own_material", true)
			mat.emission_enabled = true
			mat.emission = primary_tint
			mat.emission_energy_multiplier = effect_emission
	# Apply light properties only to Light3D nodes
	for child in effect.get_meta("vfx_lights", []):
		var light := child as Light3D
		if light != null and light.visible:
			light.light_energy = effect_light_energy
			light.light_color = light_tint
	var audio_player := effect.get_meta("vfx_audio", null) as AudioStreamPlayer3D
	if audio_player != null:
		if play_vfx_audio:
			var mapped_stream := _vfx_audio_for_scene(vfx_scene)
			if mapped_stream != null:
				audio_player.stream = mapped_stream
		else:
			audio_player.stop()
			audio_player.stream = null
	# Apply custom script properties only if the effect node supports them
	if effect.has_method("_set_vfx_params"):
		effect.call("_set_vfx_params", primary_tint, secondary_tint, effect_emission)
	var animation_player := effect.get_meta("vfx_anim", null) as AnimationPlayer
	var lifetime := 1.0
	if animation_player != null and animation_player.has_animation("main"):
		lifetime = maxf(animation_player.get_animation("main").length, 0.6) + 0.25
	if animation_player != null and animation_player.has_animation("main"):
		animation_player.stop()
		animation_player.speed_scale = 1.0
		animation_player.play("main")
		animation_player.seek(0.0, true)
	elif effect.has_method("play"):
		effect.call("play")
	else:
		effect.queue_free()
		return
	for node in effect.get_meta("vfx_particles", []):
		if not is_instance_valid(node):
			continue
		if node is GPUParticles3D:
			var gp := node as GPUParticles3D
			gp.emitting = false
			gp.restart()
			gp.emitting = true
		elif node is CPUParticles3D:
			var cp := node as CPUParticles3D
			cp.emitting = false
			cp.restart()
			cp.emitting = true
	if audio_player != null and audio_player.stream != null:
		audio_player.stop()
		audio_player.play()
	var token := Time.get_ticks_msec() + randi()
	effect.set_meta("vfx_token", token)
	get_tree().create_timer(lifetime).timeout.connect(func() -> void:
		if is_instance_valid(effect) and int(effect.get_meta("vfx_token", 0)) == token:
			_release_vfx(effect, key)
	, CONNECT_ONE_SHOT)
	if CombatProfiler.enabled:
		CombatProfiler.mark("vfx", "%s %.1fms" % [vfx_scene.resource_path.get_file(), (Time.get_ticks_usec() - profiler_start) / 1000.0])


func spawn_vfx_silent(vfx_scene: PackedScene, pos: Vector3, effect_scale: float = 1.6) -> void:
	var palette := _vfx_palette()
	spawn_vfx(vfx_scene, pos, effect_scale, 1.6, 2.0, palette.primary, palette.secondary, palette.light, false)


func _vfx_audio_for_scene(vfx_scene: PackedScene) -> AudioStream:
	if vfx_scene == VFX_HIT_SCENE or vfx_scene == VFX_HIT_02_SCENE:
		return VFX_HIT_SOUND
	if vfx_scene == VFX_BIG_IMPACT_SCENE or vfx_scene == VFX_BIG_IMPACT_02_SCENE:
		return VFX_BIG_IMPACT_SOUND
	if vfx_scene == VFX_LIGHTNING_SCENE:
		return VFX_LIGHTNING_SOUND
	if vfx_scene == VFX_GOLDEN_SCENE:
		return VFX_GOLDEN_SOUND
	return null


func _build_health_bar() -> void:
	# Hidden compatibility node: lobby.gd hides preview_hero.health_back and
	# older probes read health_back/health_fill, so the field must stay a real
	# MeshInstance3D. The bar the player sees is the 2D one inside NameTag.
	health_back = HEALTH_BAR_3D.create(HEALTH_BAR_FILL_WIDTH, 0.16, HEALTH_FILL_COLOR, 2.55)
	health_back.name = "HealthBar3D"
	status_root.add_child(health_back)
	# One mesh draws background, fill and frame. Keep the old field as an
	# alias so all visibility code works unchanged.
	health_fill = health_back
	health_back.visible = false


func _build_health_label() -> void:
	health_label = status_root.get_node_or_null("HealthLabel") as Label3D
	if health_label == null:
		health_label = Label3D.new()
		health_label.name = "HealthLabel"
		status_root.add_child(health_label)
	health_label.font = UI_FONT
	health_label.position = Vector3(0.0, 2.56, 0.0)
	health_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	health_label.no_depth_test = true
	health_label.font_size = 34
	health_label.pixel_size = 0.0045
	health_label.outline_size = 6
	health_label.outline_modulate = Color(0.02, 0.03, 0.05, 0.96)
	health_label.modulate = Color(0.95, 1.0, 0.97, 0.98)
	# The player asked for a readable name and bar, not floating HP digits.
	health_label.text = ""
	health_label.visible = false


func _build_name_label() -> void:
	# Ник — 2D-надпись над головой (screen-space), а не Label3D: 3D-текст
	# проходил через 3D-конвейер и на низком качестве (scaling_3d_scale 0.5)
	# мылился. Канвасный Label рисуется в полном разрешении при любом q.
	name_plate = null
	name_is_player = is_player
	var name_camera: Camera3D = null
	if game != null and is_instance_valid(game):
		name_camera = game.get("camera") as Camera3D
	name_label = WorldNameLayer.create_label(self, NAME_TAG_HEIGHT, name_camera)
	name_label.name = "NameLabel"
	# Цвет и видимость решает _update_name_visibility() на первом же кадре:
	# при setup() локальный игрок ещё не назначен, иначе враг мигнул бы зелёным.
	name_label.visible = false
	_refresh_name_text()
	_update_name_color()


func _name_tag_text() -> String:
	# Боты подписаны как «БОТ <номер>». Готовое имя приходит из game/server
	# (_next_bot_callsign, normalize_bot_name): префикс не дублируем и своих
	# кличек не придумываем.
	var text := display_name.strip_edges()
	if text.is_empty():
		return ""
	# A live player is never labelled as a bot. `name_is_player` is captured at
	# build time and `is_player` can change later (end of match), so either one
	# is enough to keep the nickname clean.
	if is_player or name_is_player or tutorial_dummy:
		return text
	var upper := text.to_upper()
	if upper.begins_with("БОТ") or upper.begins_with("BOT"):
		return text
	return "БОТ %s" % text


func _refresh_name_text() -> void:
	if name_label == null or not is_instance_valid(name_label):
		return
	var wanted := _name_tag_text()
	if name_label.text != wanted:
		name_label.text = wanted


func _build_stun_indicator() -> void:
	# A clear stun marker above the head and a glowing ring at the feet:
	# on phones the old stun was invisible, players could not tell why they
	# stopped moving and casting.
	stun_label = Label3D.new()
	stun_label.name = "StunLabel"
	stun_label.font = ThemeDB.fallback_font
	stun_label.font_size = 44
	stun_label.pixel_size = 0.0055
	stun_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	stun_label.no_depth_test = true
	stun_label.modulate = Color(1.0, 0.82, 0.25)
	stun_label.outline_size = 12
	stun_label.outline_modulate = Color(0.0, 0.0, 0.0, 1.0)
	stun_label.position = Vector3(0.0, 3.55, 0.0)
	stun_label.visible = false
	status_root.add_child(stun_label)

	var torus := TorusMesh.new()
	torus.inner_radius = 0.55
	torus.outer_radius = 0.72
	torus.rings = 24
	torus.ring_segments = 8
	stun_ring = MeshInstance3D.new()
	stun_ring.name = "StunRing"
	stun_ring.mesh = torus
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(1.0, 0.8, 0.25)
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.emission_enabled = true
	material.emission = Color(1.0, 0.65, 0.15)
	material.emission_energy_multiplier = 2.0
	stun_ring.material_override = material
	stun_ring.position = Vector3(0.0, GROUND_Y_OFFSET + 0.06, 0.0)
	stun_ring.rotation_degrees.x = 90.0
	stun_ring.visible = false
	status_root.add_child(stun_ring)


func set_display_name(value: String) -> void:
	var trimmed := value.strip_edges()
	if trimmed.is_empty():
		return
	display_name = trimmed
	_refresh_name_text()


func set_preview_mode(enabled: bool) -> void:
	# Lobby/inventory preview: a clean model with no floating name, plate or
	# health bar above its head.
	preview_mode = enabled
	if blob_shadow != null and is_instance_valid(blob_shadow):
		# The lobby showcase has its own plinth + contact shadow; a battle blob
		# would double-shadow the preview model.
		blob_shadow.visible = not enabled
	if not enabled:
		_update_health_display()
		return
	if name_label != null and is_instance_valid(name_label):
		name_label.visible = false
		if name_label.has_method("set_health_visible"):
			name_label.call("set_health_visible", false)
	if name_plate != null and is_instance_valid(name_plate):
		name_plate.visible = false
	if health_back != null and is_instance_valid(health_back):
		health_back.visible = false
	if health_fill != null and is_instance_valid(health_fill):
		health_fill.visible = false
	if health_label != null and is_instance_valid(health_label):
		health_label.visible = false
	if carry_light != null and is_instance_valid(carry_light):
		carry_light.visible = false


func _keep_fairy_crossbows_right_hand(model: Node) -> void:
	# `1H_Ranged_Aiming`/`1H_Ranged_Shoot` animate `handslot_r` as the shooting
	# hand, and that is where the rig authors both crossbows. They used to be
	# re-parented to `handslot_l` with a mirrored grip: the crossbow then left
	# the aiming hand and, because `2H_Melee_Idle` (the wrong idle clip) hangs
	# the arms lower, its stock sank through the floor. Keep them on the right
	# hand; only a scene that still ships them on the left is moved back, using
	# the mirror of WeaponCatalog.CROSSBOW_TUNING as the right-hand grip.
	if hero_class != Cls.FAIRY:
		return
	var right_hand := model.find_child("handslot_r", true, false) as BoneAttachment3D
	if right_hand == null:
		return
	for gear_name in ["1H_Crossbow", "2H_Crossbow"]:
		if right_hand.get_node_or_null(gear_name) != null:
			continue
		var gear := model.find_child(gear_name, true, false) as MeshInstance3D
		if gear == null:
			continue
		var parent := gear.get_parent()
		if parent != null:
			parent.remove_child(gear)
		right_hand.add_child(gear)
		var tuning := WeaponCatalog.crossbow_tuning(gear_name)
		if not tuning.is_empty():
			gear.transform = _mirror_crossbow_tuning(tuning)


func _mirror_crossbow_tuning(tuning: Dictionary) -> Transform3D:
	# CROSSBOW_TUNING stores the left-hand grip (position.x and yaw +90). The
	# right-hand grip is its mirror: negated X and negated yaw/roll.
	var offset: Vector3 = tuning.get("position", Vector3.ZERO)
	var rotation: Vector3 = tuning.get("rotation", Vector3.ZERO)
	var basis := Basis.from_euler(Vector3(
		deg_to_rad(rotation.x),
		deg_to_rad(-rotation.y),
		deg_to_rad(rotation.z)
	))
	var roll := float(tuning.get("roll", 0.0))
	if absf(roll) > 0.01:
		basis = basis * Basis(Vector3.UP, deg_to_rad(-roll))
	basis = basis.scaled(Vector3.ONE * float(tuning.get("scale", 1.0)))
	return Transform3D(basis, Vector3(-offset.x, offset.y, offset.z))


func _build_visual() -> void:
	_built_skin_id = _equipped_skin_id()
	var model := _load_model()
	if model != null:
		gear_nodes.clear()
		for child in model.find_children("*", "MeshInstance3D", true, false):
			var mesh_node := child as MeshInstance3D
			var mesh_name := String(mesh_node.name)
			if mesh_name in GEAR_NAMES:
				gear_nodes[mesh_name] = mesh_node
				mesh_node.visible = false
		var holder := Node3D.new()
		holder.name = "Model"
		holder.add_child(model)
		holder.rotation.y = 0.0
		visual.add_child(holder)
		_fit_model(holder)
		_keep_fairy_crossbows_right_hand(model)
		anim_player = _find_animation_player(holder)
		_apply_gear_selection()
		_play_anim("idle")
		return
	_build_placeholder()


func _load_model() -> Node3D:
	model_path = ""
	var scene_path := ""
	var skin_id := _equipped_skin_id()
	if skin_id > 0:
		var skin_scene := SkinCatalog.model_scene(skin_id)
		if skin_scene != null:
			model_path = String(SkinCatalog.get_item(skin_id).get("model", ""))
			return skin_scene.instantiate() as Node3D
		var skin := SkinCatalog.get_item(skin_id)
		if not skin.is_empty():
			scene_path = String(skin.get("model", ""))
	if scene_path.is_empty():
		var folder := ""
		match hero_class:
			Cls.WARRIOR:
				folder = "res://art/generated/warrior"
			Cls.MAGE:
				folder = "res://art/generated/mage"
			Cls.FAIRY:
				folder = "res://art/generated/fairy"
		if folder.is_empty():
			return null
		# Explicit path first: exported builds remap .tscn to .scn + .tscn.remap,
		# so directory scans for "*.tscn" find nothing and fall back to capsules.
		scene_path = folder + "/character.tscn"
		if not ResourceLoader.exists(scene_path):
			scene_path = _find_model_scene(folder)
	if scene_path.is_empty():
		return null
	model_path = scene_path
	var packed := load(scene_path) as PackedScene
	if packed == null:
		return null
	var node := packed.instantiate() as Node3D
	return node


func _find_model_scene(folder: String) -> String:
	var dir := DirAccess.open(folder)
	if dir == null:
		return ""
	var files := dir.get_files()
	# Prefer a character scene, then any scene, then a rigged glb.
	for suffix in [".tscn", ".scn", ".tscn.remap"]:
		for file in files:
			var lower := file.to_lower()
			if lower.contains("character") and lower.ends_with(suffix):
				return folder + "/" + _strip_remap(file)
	for suffix in [".tscn", ".scn", ".tscn.remap"]:
		for file in files:
			if file.to_lower().ends_with(suffix):
				return folder + "/" + _strip_remap(file)
	for file in files:
		if file.to_lower().ends_with(".glb"):
			return folder + "/" + file
	return ""


func _strip_remap(file: String) -> String:
	# Load the original resource path; loading "*.remap" itself does not work.
	return file.trim_suffix(".remap")


func _fit_model(holder: Node3D) -> void:
	model_fit_scale = fit_body_holder(holder)


## Body height every hero and every skin is normalised to, in metres: the base
## warrior's in-game body height. Measured on body meshes only (a staff tip, a
## bow or a shield never counts), so a skeleton, a ranger and the base classes
## stand the same height in combat regardless of their source rig scale.
const HERO_BODY_HEIGHT := 1.65


## Scales `holder` (the node the character model lives in, scale 1) so its body
## AABB is HERO_BODY_HEIGHT tall and its feet sit at y = 0. Returns the factor.
static func fit_body_holder(holder: Node3D) -> float:
	var body := model_body_aabb(holder)
	if body.size.y <= 0.01:
		body = model_body_aabb(holder, true)
		if body.size.y <= 0.01:
			return 1.0
	var factor := HERO_BODY_HEIGHT / body.size.y
	holder.scale = Vector3.ONE * factor
	holder.position.y = -body.position.y * factor
	return factor


## AABB of the model's body meshes in `root` local space. Meshes parented to a
## BoneAttachment3D (held weapons, shields, staffs, hats) follow the skeleton
## and are skipped unless `include_gear` is set: they must never decide how tall
## the body is or where the feet are.
static func model_body_aabb(root: Node3D, include_gear := false) -> AABB:
	return _model_body_box(root, root.global_transform.affine_inverse(), include_gear)


## Same box in world space, i.e. after the fitted holder scale: this is the
## height a player actually sees. Probes use it to compare in-game sizes.
static func model_body_world_aabb(root: Node3D, include_gear := false) -> AABB:
	return _model_body_box(root, Transform3D.IDENTITY, include_gear)


static func _model_body_box(root: Node3D, to_space: Transform3D, include_gear: bool) -> AABB:
	var result := AABB()
	var first := true
	for child in root.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := child as MeshInstance3D
		if mesh_instance == null or mesh_instance.mesh == null:
			continue
		if not include_gear and is_bone_attachment_mesh(mesh_instance):
			continue
		var box: AABB = (to_space * mesh_instance.global_transform) * mesh_instance.mesh.get_aabb()
		if first:
			result = box
			first = false
		else:
			result = result.merge(box)
	return result


## True for weapon/armour meshes parented to a BoneAttachment3D (hands, head):
## they follow the skeleton and must not inflate the body floor measurement.
static func is_bone_attachment_mesh(node: Node) -> bool:
	var parent := node.get_parent()
	while parent != null:
		if parent is BoneAttachment3D:
			return true
		parent = parent.get_parent()
	return false


func _find_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for c in node.get_children():
		var found := _find_animation_player(c)
		if found != null:
			return found
	return null


## Fallback gear for a rig scene that was compiled without hand meshes (a stale
## exported `character.tscn` showed every skeleton with empty hands). Item ids
## from WeaponCatalog: weapon + shield for the free defaults, the bought
## Skeleton-Warrior, and the Ranger's bow (whose scene loses its `Bow` node in
## the exported build too).
const SKIN_FALLBACK_GEAR := {
	3: [203, 0],    # Ranger: bow (left hand, grip matches the scene's own Bow)
	4: [205, 305],  # Skeleton-Warrior: blade + large shield
	5: [206, 307],  # Minion: axe + small shield
	6: [208, 0],    # Skeleton-Rogue: crossbow, no shield
	7: [207, 0],    # Skeleton-Mage: staff, no shield
}


func _apply_gear_selection() -> void:
	_clear_external_weapon()
	var skin_id := _equipped_skin_id()
	if gear_nodes.is_empty():
		# A rig-only scene (the exported build shipped one): rebuild the gear
		# the skin expects from the catalogue meshes instead of leaving the
		# hands empty.
		_attach_skin_fallback_gear(skin_id)
		return
	var weapon_id := _equipped_weapon_id()
	var shield_id := _equipped_shield_id()
	var weapon_item := WeaponCatalog.get_item(weapon_id)
	var weapon_fits := (
		not weapon_item.is_empty()
		and String(weapon_item.get("kind", "weapon")) == "weapon"
		and WeaponCatalog.fits_skin(weapon_id, skin_id)
	)
	var shield_item := WeaponCatalog.get_item(shield_id)
	var shield_fits := (
		not shield_item.is_empty()
		and String(shield_item.get("kind", "")) == "shield"
		and WeaponCatalog.fits_skin(shield_id, skin_id)
	)
	var two_handed := weapon_fits and bool(weapon_item.get("two_handed", false))
	if two_handed:
		# A two-handed grip leaves no arm for the shield.
		shield_fits = false
	var selected := _selected_gear(weapon_id)
	if weapon_fits:
		selected = _without_weapon_gear(selected)
	if shield_fits or two_handed:
		selected = _without_shield_gear(selected)
	# Only meshes this rig really has may be shown: a skin can list the stock
	# `1H_Sword`/`Spike_Shield` while its own rig ships axes and a round shield.
	var shown := _resolved_gear_names(selected)
	for gear_name in gear_nodes.keys():
		var gear_node := gear_nodes[gear_name] as MeshInstance3D
		if gear_node != null and is_instance_valid(gear_node):
			gear_node.visible = String(gear_name) in shown
	weapon_attachment = null
	if weapon_fits:
		# Purchased melee/ranged weapon: the ready-made mesh hangs on the hand
		# bone and replaces the rig's own weapon.
		_attach_purchased_gear(weapon_id, true)
	elif not shown.is_empty():
		weapon_attachment = gear_nodes.get(String(shown[0])) as Node3D
	if shield_fits:
		_attach_purchased_gear(shield_id, false)


## Removes the rig's own weapon meshes while keeping shields, the quiver and
## cosmetics (a mug, a spellbook, a hat) that are not the held weapon.
func _without_weapon_gear(selected: Array) -> Array:
	var filtered: Array = []
	for gear_name in selected:
		var name := String(gear_name)
		if not _is_weapon_gear_name(name):
			filtered.append(name)
	return filtered


func _without_shield_gear(selected: Array) -> Array:
	var filtered: Array = []
	for gear_name in selected:
		if not String(gear_name).ends_with("_Shield"):
			filtered.append(gear_name)
	return filtered


func _is_weapon_gear_name(gear_name: String) -> bool:
	return is_held_weapon_slot(gear_name)


## Rebuilds the held gear from ready-made meshes when the rig scene has no
## gear nodes at all. Player purchases win over the skin's own default.
func _attach_skin_fallback_gear(skin_id: int) -> void:
	var fallback: Array = SKIN_FALLBACK_GEAR.get(int(skin_id), [])
	if fallback.is_empty():
		return
	var weapon_id := _equipped_weapon_id()
	var shield_id := _equipped_shield_id()
	var use_weapon := 0
	if WeaponCatalog.fits_skin(weapon_id, skin_id) and not WeaponCatalog.is_shield(weapon_id):
		use_weapon = weapon_id
	else:
		use_weapon = int(fallback[0])
	var use_shield := 0
	if fallback.size() > 1 and int(fallback[1]) > 0:
		use_shield = int(fallback[1])
	if WeaponCatalog.fits_skin(shield_id, skin_id) and WeaponCatalog.is_shield(shield_id):
		use_shield = shield_id
	if use_weapon > 0:
		_attach_purchased_gear(use_weapon, true)
		if bool(WeaponCatalog.get_item(use_weapon).get("two_handed", false)):
			use_shield = 0
	if use_shield > 0:
		_attach_purchased_gear(use_shield, false)


func _resolved_gear_names(selected: Array) -> Array:
	# Keeps the meshes the rig actually ships and swaps a missing shield for the
	# shield this rig has, so a barbarian is never left without one.
	var resolved: Array = []
	for gear_name in selected:
		var name := String(gear_name)
		if gear_nodes.has(name):
			if name not in resolved:
				resolved.append(name)
			continue
		if not name.ends_with("_Shield"):
			continue
		for candidate in SHIELD_FALLBACK_ORDER:
			if gear_nodes.has(candidate):
				if candidate not in resolved:
					resolved.append(candidate)
				break
	return resolved


func _uses_external_model(weapon_id: int) -> bool:
	# Catalogue items with a baked Mesh replace the rig meshes and hang on the
	# hand bone.
	var item := WeaponCatalog.get_item(weapon_id)
	if item.is_empty() or bool(item.get("builtin", false)):
		return false
	return not String(item.get("mesh", "")).is_empty()


func _equipped_weapon_id() -> int:
	if not (is_player or preview_mode or game == null):
		# Bots keep the plain class gear: the shop item is the player's trophy.
		return 0
	var character_key := WeaponCatalog.class_key(hero_class)
	if character_key.is_empty():
		return 0
	return MetaProgression.get_equipped_weapon(character_key)


func _equipped_shield_id() -> int:
	if not (is_player or preview_mode or game == null):
		return 0
	var character_key := WeaponCatalog.class_key(hero_class)
	if character_key.is_empty():
		return 0
	return MetaProgression.get_equipped_shield(character_key)


func _equipped_skin_id() -> int:
	if not is_player and bot_skin_id > 0:
		# Host-side showcase bot: the host assigned this id for the match, but
		# enforce the side rule again so a stale/edited snapshot can never put a
		# Light skin on a Dark bot (or the reverse).
		return SkinCatalog.effective_skin_id(bot_skin_id, team, hero_class)
	if preview_skin_id >= 0 and not is_player and game == null:
		# Lobby wardrobe stand: the chosen side's slot, even when that slot is
		# empty (0) or the other side's skin is still "last equipped".
		return preview_skin_id
	if not (is_player or preview_mode or game == null):
		return 0
	var character_key := WeaponCatalog.class_key(hero_class)
	if character_key.is_empty():
		return 0
	var skin_id := MetaProgression.get_equipped_skin(character_key)
	# In battle a bought skin is only worn on its own side; everywhere else
	# (lobby preview, inventory, shop) the primary look stays visible. The two
	# slots are per class: Light wears `skin_id`, Dark wears `dark_skin_id`
	# (0 on either slot means that side's default body).
	if is_player and not preview_mode and game != null:
		var side := SkinCatalog.team_side(team)
		var side_skin := MetaProgression.get_equipped_skin(character_key, side)
		return SkinCatalog.effective_skin_id(side_skin, team, hero_class)
	return skin_id


## Rebuild the body when a team assignment/resume changes which skin is legal.
## Returns true only when the visual was rebuilt; safe to call every time a
## team is set (a matching skin is a no-op, so no flicker on a normal spawn).
func refresh_side_skin() -> bool:
	if _built_skin_id < 0:
		return false
	if _equipped_skin_id() == _built_skin_id:
		return false
	_rebuild_visual()
	return true


func _rebuild_visual() -> void:
	if visual == null:
		return
	# Remove every body holder by name: a rebuild must never leave the previous
	# Model (and its weapons) next to the new one.
	for child in visual.get_children():
		var child_name := String(child.name)
		if child_name == "Model" or child_name == "PlaceholderBody":
			visual.remove_child(child)
			child.queue_free()
	gear_nodes.clear()
	anim_player = null
	_build_visual()


## A skin whose scene already ships its weapon mesh (KayKit skeletons, Ranger)
## keeps that mesh because its `default_gear` names the slot already in the rig.
func _selected_gear(_weapon_id: int) -> Array:
	var skin_id := _equipped_skin_id()
	if SkinCatalog.get_item(skin_id).size() > 0:
		return SkinCatalog.gear_for(skin_id, hero_class)
	return GEAR_DEFAULT.get(hero_class, [])


## Builds a catalogue mesh and hangs it on the item's hand bone. Shared with
## RemotePlayer so another client draws exactly the weapon/shield its owner
## bought. `parent` receives the instance (the hero and the puppet both add it
## to themselves, outside the fitted model holder, so the fit scale never
## touches the prop twice). Returns the per-frame entry; {} when the item, its
## mesh or the hand bone is missing.
static func attach_catalogue_gear(
	parent: Node3D, skeleton: Skeleton3D, item_id: int, as_weapon: bool
) -> Dictionary:
	if parent == null or skeleton == null:
		return {}
	var item := WeaponCatalog.get_item(item_id)
	if item.is_empty():
		return {}
	var mesh := WeaponCatalog.mesh_for(item_id)
	if mesh == null:
		push_warning("Gear mesh missing: %s" % String(item.get("mesh", "")))
		return {}
	var bone_name := String(item.get("hand", "handslot.r"))
	var bone_index := -1
	for i in range(skeleton.get_bone_count()):
		if String(skeleton.get_bone_name(i)) == bone_name:
			bone_index = i
			break
	if bone_index < 0:
		push_warning("Gear hand bone missing: %s" % bone_name)
		return {}
	var instance := MeshInstance3D.new()
	instance.name = ("Shop" if as_weapon else "ShopShield") + String(item.get("name", ""))
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(instance)
	disable_gear_collisions(instance)
	var entry := {
		"instance": instance,
		"skeleton": skeleton,
		"bone_index": bone_index,
		"position": item.get("position", Vector3.ZERO),
		"rotation": item.get("rotation", Vector3.ZERO),
		"roll": float(item.get("roll", 0.0)),
		"lean": float(item.get("lean", 0.0)),
		"scale": float(item.get("scale", 1.0)),
		"weapon": as_weapon,
	}
	apply_gear_transform(entry)
	return entry


## The per-frame part of the hand-bone follow. `preview_turn` and
## `preview_scale` are the lobby showcase extras; a match and a remote puppet
## pass the identity and 1.0.
static func apply_gear_transform(
	entry: Dictionary, preview_turn := Basis.IDENTITY, preview_scale := 1.0
) -> void:
	var instance := entry.get("instance") as Node3D
	var skeleton := entry.get("skeleton") as Skeleton3D
	var bone_index := int(entry.get("bone_index", -1))
	if instance == null or not is_instance_valid(instance) or skeleton == null \
			or not is_instance_valid(skeleton) or bone_index < 0:
		return
	var bone_world := skeleton.global_transform * skeleton.get_bone_global_pose(bone_index)
	# Local hand-axis placement: the same transform a BoneAttachment3D
	# would apply to a mesh authored for the KayKit rig.
	var rotation: Vector3 = entry.get("rotation", Vector3.ZERO)
	var local_basis := Basis.from_euler(Vector3(
		deg_to_rad(rotation.x), deg_to_rad(rotation.y), deg_to_rad(rotation.z)
	))
	if absf(float(entry.get("roll", 0.0))) > 0.01:
		local_basis = local_basis * Basis(Vector3.UP, deg_to_rad(float(entry.get("roll", 0.0))))
	if absf(float(entry.get("lean", 0.0))) > 0.01:
		local_basis = Basis(Vector3.BACK, deg_to_rad(float(entry.get("lean", 0.0)))) * local_basis
	var basis := bone_world.basis.orthonormalized() * local_basis
	var local_position: Vector3 = entry.get("position", Vector3.ZERO)
	var origin := bone_world.origin + bone_world.basis * local_position
	if bool(entry.get("weapon", false)) and preview_turn != Basis.IDENTITY:
		# Showcase readability turn, applied in world space around the grip.
		basis = preview_turn * basis
	var item_scale := float(entry.get("scale", 1.0))
	if bool(entry.get("weapon", false)):
		item_scale *= preview_scale
	instance.global_transform = Transform3D(basis.scaled(Vector3.ONE * item_scale), origin)


static func disable_gear_collisions(node: Node) -> void:
	if node is CollisionObject3D:
		var collision_object := node as CollisionObject3D
		collision_object.collision_layer = 0
		collision_object.collision_mask = 0
	for child in node.get_children():
		disable_gear_collisions(child)


static func find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for child in node.get_children():
		var found := find_skeleton(child)
		if found != null:
			return found
	return null


## Rig slots a held weapon owns. Shared with RemotePlayer's gear selection.
static func is_held_weapon_slot(gear_name: String) -> bool:
	if gear_name.ends_with("_Shield") or gear_name == "Quiver" or gear_name == "Mug":
		return false
	if gear_name.begins_with("Spellbook"):
		return false
	return gear_name in GEAR_NAMES


func _attach_purchased_gear(item_id: int, as_weapon: bool) -> void:
	var item := WeaponCatalog.get_item(item_id)
	if item.is_empty():
		return
	var skeleton := _find_skeleton_node(self)
	var entry := attach_catalogue_gear(self, skeleton, item_id, as_weapon)
	if entry.is_empty():
		return
	var instance := entry["instance"] as MeshInstance3D
	var bone_index := int(entry["bone_index"])
	external_gear.append(entry)
	if as_weapon:
		weapon_instance = instance
		weapon_skeleton = skeleton
		weapon_bone_index = bone_index
		weapon_base_scale = float(item.get("scale", 1.0))
		weapon_rotation_offset = item.get("rotation", Vector3.ZERO)
		weapon_world_offset = item.get("position", Vector3.ZERO)
		weapon_roll = float(item.get("roll", 0.0))
		weapon_lean = float(item.get("lean", 0.0))
		weapon_preview_turn = Basis.IDENTITY
		weapon_preview_scale = 1.0
		weapon_anim_player = null
		weapon_attachment = instance
	else:
		shield_instance = instance
		shield_attachment = instance
	_update_weapon_transform()


func _apply_external_weapon_glow(weapon: Node3D, item: Dictionary) -> void:
	var energy := float(item.get("glow_energy", 0.0))
	# `tip_glow_energy` lights only the head of the weapon: a staff keeps its own
	# wood, gold and crystal instead of one emission colour over every surface.
	var tip_energy := float(item.get("tip_glow_energy", 0.0))
	if energy <= 0.0 and tip_energy <= 0.0:
		return
	var tint: Color = item.get("glow", Color.WHITE)
	var tip: Vector3 = item.get("tip", Vector3.ZERO)
	# The legendary bow scene already carries its own glow shader.
	if String(item.get("model", "")).ends_with("LegendaryBow.tscn"):
		_add_weapon_glow_orb(weapon, "ShopTipGlow", tip, 0.05, tint, maxf(energy, tip_energy))
		return
	if energy > 0.0:
		for child in weapon.find_children("*", "MeshInstance3D", true, false):
			var mesh_node := child as MeshInstance3D
			if mesh_node == null:
				continue
			var source := mesh_node.get_active_material(0)
			if source == null:
				continue
			var material := source.duplicate() as StandardMaterial3D
			if material == null:
				continue
			material.emission_enabled = true
			material.emission = tint
			material.emission_energy_multiplier = energy
			mesh_node.material_override = material
	if tip_energy <= 0.0:
		tip_energy = energy
	_add_weapon_glow_orb(weapon, "ShopTipGlow", tip, 0.06, tint, tip_energy)
	_add_weapon_glow_halo(weapon, "ShopTipHalo", tip, 0.26, tint, 0.38)


func _clear_external_weapon() -> void:
	for entry in external_gear:
		var instance := entry.get("instance") as Node3D
		if instance != null and is_instance_valid(instance):
			instance.queue_free()
	external_gear.clear()
	weapon_instance = null
	weapon_skeleton = null
	weapon_bone_index = -1
	weapon_anim_player = null
	weapon_roll = 0.0
	weapon_lean = 0.0
	weapon_preview_turn = Basis.IDENTITY
	weapon_preview_scale = 1.0
	shield_instance = null
	shield_attachment = null
	# The crit cast visuals live on the weapon, so a new weapon needs new ones.
	crit_cast_visuals_ready = false
	crit_cast_material_restores.clear()
	crit_cast_particle_restores.clear()
	crit_cast_particles = null
	crit_cast_light = null


func _find_skeleton_node(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for child in node.get_children():
		var found := _find_skeleton_node(child)
		if found != null:
			return found
	return null


func _add_weapon_effects(weapon: Node3D) -> void:
	if weapon.get_node_or_null("WeaponEffects") != null:
		return
	var effects := Node3D.new()
	effects.name = "WeaponEffects"
	weapon.add_child(effects)
	match hero_class:
		Cls.MAGE:
			var staff_tip := Vector3(0.0, 1.18, 0.0)
			_add_weapon_glow_orb(effects, "StaffTipGlow", staff_tip, 0.09, WEAPON_MAGE_GLOW, 2.4)
			_add_weapon_glow_halo(effects, "StaffTipHalo", staff_tip, 0.42, WEAPON_MAGE_GLOW, 0.40)
			_add_weapon_sparks(effects, "ArcaneSparks", staff_tip, 12, 0.32, Vector3(0.0, 0.18, 0.0), WEAPON_MAGE_GLOW, CPUParticles3D.EMISSION_SHAPE_SPHERE, Vector3(0.04, 0.04, 0.04))
			_add_weapon_light(effects, staff_tip, WEAPON_MAGE_GLOW, 0.65, 2.4)
		Cls.WARRIOR:
			_add_weapon_glow_orb(effects, "SwordTipGlow", Vector3(0.0, 0.93, 0.0), 0.05, WEAPON_WARRIOR_GLOW, 2.2)
			_add_weapon_glow_halo(effects, "SwordTipHalo", Vector3(0.0, 0.93, 0.0), 0.24, WEAPON_WARRIOR_GLOW, 0.35)
			_add_weapon_blade_glow(effects, WEAPON_WARRIOR_GLOW)
			_add_weapon_sparks(effects, "BladeSparks", Vector3(0.0, 0.54, 0.0), 12, 0.38, Vector3(0.0, -0.9, 0.0), WEAPON_WARRIOR_GLOW, CPUParticles3D.EMISSION_SHAPE_BOX, Vector3(0.022, 0.36, 0.07))
			_add_weapon_glow_orb(effects, "SwordHiltGlow", Vector3(0.0, 0.0, 0.0), 0.022, WEAPON_WARRIOR_GLOW, 1.4)
			_add_weapon_light(effects, Vector3(0.0, 0.45, 0.0), WEAPON_WARRIOR_GLOW, 0.35, 1.9)
		Cls.FAIRY:
			var bow_center := Vector3(0.0, 0.0, -0.02)
			_add_weapon_glow_orb(effects, "BowGlow", bow_center, 0.028, WEAPON_FAIRY_GLOW, 1.6)
			_add_weapon_glow_halo(effects, "BowHalo", bow_center, 0.15, WEAPON_FAIRY_GLOW, 0.24)
			_add_weapon_sparks(effects, "BowSparks", bow_center, 7, 0.24, Vector3(0.0, 0.2, 0.0), WEAPON_FAIRY_GLOW, CPUParticles3D.EMISSION_SHAPE_SPHERE, Vector3(0.035, 0.035, 0.035))


func _add_weapon_glow_orb(parent: Node3D, node_name: String, at: Vector3, radius: float, color: Color, energy: float) -> void:
	var orb := MeshInstance3D.new()
	orb.name = node_name
	orb.position = at
	orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	orb.visibility_range_end = 18.0
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	sphere.radial_segments = 8
	sphere.rings = 4
	orb.mesh = sphere
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(color.r, color.g, color.b, 0.92)
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = energy
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.disable_receive_shadows = true
	orb.material_override = material
	parent.add_child(orb)


func _add_weapon_glow_halo(parent: Node3D, node_name: String, at: Vector3, size: float, color: Color, alpha: float) -> void:
	var halo := MeshInstance3D.new()
	halo.name = node_name
	halo.position = at
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	halo.visibility_range_end = 18.0
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	halo.mesh = quad
	var material := StandardMaterial3D.new()
	material.albedo_texture = _weapon_glow_texture()
	material.albedo_color = Color(color.r, color.g, color.b, alpha)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.disable_receive_shadows = true
	halo.material_override = material
	parent.add_child(halo)


func _add_weapon_blade_glow(parent: Node3D, color: Color) -> void:
	for side in [-1.0, 1.0]:
		var strip := MeshInstance3D.new()
		strip.name = "BladeGlow"
		strip.position = Vector3(0.03 * side, 0.55, 0.0)
		strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		strip.visibility_range_end = 18.0
		var blade := CylinderMesh.new()
		blade.top_radius = 0.012
		blade.bottom_radius = 0.02
		blade.height = 0.75
		blade.radial_segments = 4
		strip.mesh = blade
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(color.r, color.g, color.b, 0.55)
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = 1.8
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		material.disable_receive_shadows = true
		strip.material_override = material
		parent.add_child(strip)

		var sheen := MeshInstance3D.new()
		sheen.name = "BladeSheen"
		sheen.position = Vector3(0.028 * side, 0.55, 0.0)
		sheen.rotation_degrees = Vector3(0.0, 90.0, 0.0)
		sheen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sheen.visibility_range_end = 18.0
		var sheen_quad := QuadMesh.new()
		sheen_quad.size = Vector2(0.16, 0.80)
		sheen.mesh = sheen_quad
		var sheen_material := StandardMaterial3D.new()
		sheen_material.albedo_texture = _weapon_glow_texture()
		sheen_material.albedo_color = Color(color.r, color.g, color.b, 0.18)
		sheen_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sheen_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		sheen_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sheen_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		sheen_material.disable_receive_shadows = true
		sheen.material_override = sheen_material
		parent.add_child(sheen)


func _add_weapon_sparks(parent: Node3D, node_name: String, at: Vector3, amount: int, speed: float, gravity: Vector3, color: Color, emission_shape: CPUParticles3D.EmissionShape, extents: Vector3) -> void:
	var particles := CPUParticles3D.new()
	particles.name = node_name
	particles.position = at
	# Low quality halves the always-on weapon sparkle, which every hero
	# carries for the whole match.
	var low_quality := DeviceProfile.effective_quality() == DeviceProfile.QUALITY_LOW
	particles.amount = maxi(3, amount / 2) if low_quality else amount
	particles.lifetime = 0.65
	particles.fixed_fps = 20 if low_quality else 30
	particles.local_coords = false
	particles.preprocess = 0.45
	particles.visibility_range_end = 18.0
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.direction = Vector3(0.0, 1.0, 0.0)
	particles.spread = 35.0
	particles.initial_velocity_min = speed * 0.5
	particles.initial_velocity_max = speed
	particles.gravity = gravity
	particles.scale_amount_min = 0.55
	particles.scale_amount_max = 1.0
	particles.color = color
	particles.color_ramp = _weapon_spark_fade()
	particles.emission_shape = emission_shape
	if emission_shape == CPUParticles3D.EMISSION_SHAPE_SPHERE:
		particles.emission_sphere_radius = maxf(extents.x, 0.01)
	elif emission_shape == CPUParticles3D.EMISSION_SHAPE_BOX:
		particles.emission_box_extents = extents
	var quad := QuadMesh.new()
	quad.size = Vector2(0.055, 0.055)
	particles.mesh = quad
	var material := StandardMaterial3D.new()
	material.albedo_texture = _weapon_glow_texture()
	material.albedo_color = Color.WHITE
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.vertex_color_use_as_albedo = true
	material.disable_receive_shadows = true
	particles.material_override = material
	particles.emitting = true
	parent.add_child(particles)


func _add_weapon_light(parent: Node3D, at: Vector3, color: Color, energy: float, light_range: float) -> void:
	# Decorative weapon lights are the most expensive per-hero addition on
	# mobile WebGL; the glow meshes already sell the effect.
	if DeviceProfile.mobile_ui or _tutorial_effects_off():
		# Постоянный свет оружия — не эффект скилла: в обучении бюджет света
		# остаётся 2 статических, даже у игрока.
		return
	var light := OmniLight3D.new()
	light.name = "WeaponLight"
	light.position = at
	light.light_color = color
	light.light_energy = energy
	light.omni_range = light_range
	light.shadow_enabled = false
	light.distance_fade_enabled = true
	light.distance_fade_begin = 10.0
	light.distance_fade_length = 6.0
	parent.add_child(light)


func _weapon_spark_fade() -> Gradient:
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1.0, 1.0, 1.0, 0.0))
	gradient.add_point(0.18, Color(1.0, 1.0, 1.0, 0.95))
	gradient.set_color(gradient.get_point_count() - 1, Color(1.0, 1.0, 1.0, 0.0))
	return gradient


static var _weapon_glow_tex: Texture2D = null


func _weapon_glow_texture() -> Texture2D:
	if _weapon_glow_tex != null:
		return _weapon_glow_tex
	var image := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			var uv := Vector2(float(x), float(y)) / 31.0 * 2.0 - Vector2.ONE
			var alpha := pow(maxf(1.0 - uv.length_squared(), 0.0), 2.0)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	_weapon_glow_tex = ImageTexture.create_from_image(image)
	return _weapon_glow_tex


func _disable_weapon_collisions(node: Node) -> void:
	disable_gear_collisions(node)


func _play_weapon_attack_animation() -> void:
	if weapon_anim_player == null or not is_instance_valid(weapon_anim_player):
		return
	var desired_animation := "shoot" if hero_class == Cls.FAIRY else "swing"
	for animation_name in weapon_anim_player.get_animation_list():
		var candidate := String(animation_name)
		var lowered := candidate.to_lower()
		if lowered == desired_animation or lowered.ends_with("/" + desired_animation):
			weapon_anim_player.play(candidate)
			return


func _uses_two_handed_weapon() -> bool:
	# A purchased two-handed item wins over the skin's default grip.
	var weapon_id := _equipped_weapon_id()
	var item := WeaponCatalog.get_item(weapon_id)
	if not item.is_empty() and WeaponCatalog.fits_skin(weapon_id, _equipped_skin_id()):
		return bool(item.get("two_handed", false))
	# Otherwise the gear list encodes the choice: any class or skin that lists a
	# `2H_*` slot in its gear keeps the two-handed stance.
	for gear_name in _selected_gear(weapon_id):
		if String(gear_name).begins_with("2H_"):
			return true
	return false


func _preferred_anim_names(key: String) -> Array:
	# Exact names for the states where the old substring search picked the
	# wrong clip. Everything else keeps the "contains" fallback in
	# `_resolve_anim()`, so unknown rigs still animate.
	match key:
		"idle":
			# The lobby preview keeps the approved `Idle` pose for all three
			# classes; only the live mage stands in its combat casting loop.
			if hero_class == Cls.MAGE and not preview_mode:
				return [ANIM_MAGE_IDLE, ANIM_IDLE]
			if _uses_two_handed_weapon():
				# `Idle` first; `2H_Melee_Idle` is only a fallback for a rig
				# that has no plain `Idle` clip.
				return [ANIM_IDLE, ANIM_IDLE_2H_MELEE]
			return [ANIM_IDLE]
		"walk":
			return ["Walking_A"]
		"run":
			return ["Running_A"]
		"attack":
			if hero_class == Cls.WARRIOR and _uses_two_handed_weapon():
				two_handed_attack_index = (two_handed_attack_index + 1) % ANIM_2H_ATTACKS.size()
				return [ANIM_2H_ATTACKS[two_handed_attack_index]]
			return [ANIM_1H_ATTACK]
		"aim":
			if hero_class == Cls.FAIRY:
				return [ANIM_FAIRY_AIM]
			return [ANIM_MAGE_SHOOT, "Spellcast_Raise"]
		"cast":
			# The Huntress raises her crossbow for an ability instead of
			# channelling a spell; mage/warrior keep the old fallback clip.
			if hero_class == Cls.FAIRY:
				return [ANIM_FAIRY_AIM]
			return []
		"1h_ranged_shoot":
			return [ANIM_FAIRY_SHOOT]
		"spellcast_shoot":
			return [ANIM_MAGE_SHOOT]
		"death":
			return ["Death_A"]
	return []


func _resolve_anim(key: String) -> String:
	if anim_player == null:
		return ""
	for wanted in _preferred_anim_names(key):
		var exact := String(wanted)
		if anim_player.has_animation(exact):
			return exact
	for animation_name in anim_player.get_animation_list():
		if String(animation_name).to_lower().contains(key):
			return String(animation_name)
	return ""


func _play_anim(key: String, restart: bool = false) -> void:
	if anim_player == null:
		return
	# The clip identity alone is not enough: a one-shot clip (attack, shot,
	# death) leaves `current_anim` pointing at itself after it ends, and any
	# clip whose loop mode was broken stops in frame 0. Both cases must
	# re-play, otherwise the body freezes until the next state change.
	if not restart and current_anim == key and anim_player.is_playing():
		return
	anim_player.speed_scale = 1.0
	var target := _resolve_anim(key)
	if target == "":
		return
	var anim := anim_player.get_animation(target)
	if anim:
		if key in ["idle", "run", "walk", "aim"]:
			anim.loop_mode = Animation.LOOP_LINEAR
		else:
			anim.loop_mode = Animation.LOOP_NONE
	current_anim = key
	anim_player.play(target)


func _build_placeholder() -> void:
	var body := MeshInstance3D.new()
	body.name = "PlaceholderBody"
	var mesh := CapsuleMesh.new()
	mesh.radius = 0.42
	mesh.height = 1.6
	body.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = CLASS_DATA[hero_class]["color"]
	body.material_override = mat
	body.position = Vector3(0.0, 0.9, 0.0)
	visual.add_child(body)


func _physics_process(delta: float) -> void:
	if status_root != null and is_instance_valid(status_root):
		status_root.global_position = global_position
	_update_blessing(delta)
	if game != null and bool(game.get("tutorial_mode")) and String(game.get("state")) == "tutorial_complete":
		velocity = Vector3.ZERO
		return
	if dead:
		_update_shop_proximity(delta)
		respawn_timer -= delta
		if respawn_timer <= 0.0:
			_respawn()
		return
	if game != null and String(game.get("state")) == "starting":
		# Pre-fight countdown: no walking, no chase, no ability cooldown tick.
		# Freezing here keeps the staggered start cooldowns intact and stops
		# the bots from leaving the spawn before the "В БОЙ!" frame.
		velocity = Vector3.ZERO
		_play_anim("idle")
		return
	if tutorial_hold and not is_player:
		# Tutorial waves wait for the controller's release signal: no chase,
		# no auto-attack, no walking through the arena before the lesson starts.
		tutorial_spawn_grace = maxf(0.0, tutorial_spawn_grace - delta)
		velocity = Vector3.ZERO
		_play_anim("idle")
		return
	if not is_player:
		tutorial_spawn_grace = maxf(0.0, tutorial_spawn_grace - delta)

	_push_out_of_enemy_base()

	network_respawn_grace = maxf(0.0, network_respawn_grace - delta)
	spawn_protection = maxf(0.0, spawn_protection - delta)
	if _is_at_own_base():
		base_stand_timer += delta
		if base_stand_timer >= 3.0 and health < max_health:
			health = minf(max_health, health + 100.0 * delta)
			base_heal_tick += delta
			if base_heal_tick >= 0.1:
				base_heal_tick = 0.0
				_update_health_display()
	else:
		base_stand_timer = 0.0
		base_heal_tick = 0.0
		# Spawn protection only works while the hero stays on the base.
		spawn_protection = 0.0
	seconds_since_damage = minf(5.0, seconds_since_damage + delta)
	_update_afk(delta)
	_update_shop_proximity(delta)
	bush_reveal_timer = maxf(0.0, bush_reveal_timer - delta)
	_refresh_bush_visibility()
	if not _is_at_own_base() and seconds_since_damage >= 5.0 and health < max_health and not (game != null and bool(game.get("network_play")) and NetworkManager.server_protocol >= 2 and not is_player and int(network_id) < 0):
		var regen_multiplier := network_regen_multiplier()
		health = minf(max_health, health + (HEALTH_REGEN_PER_SECOND + bonus_regen_per_second) * regen_multiplier * delta)

	stun_timer = maxf(0.0, stun_timer - delta)
	slow_timer = maxf(0.0, slow_timer - delta)
	if slow_timer <= 0.0:
		slow_factor = 0.0
	var tutorial_base_block := false
	if game != null and bool(game.get("tutorial_mode")) and not is_player and not tutorial_hold and tutorial_spawn_grace <= 0.0:
		# Tutorial rules: a bot that is inside its own base after the short
		# spawn grace must walk out and cannot attack from there. This applies
		# to allies and enemies; the player is not restricted.
		tutorial_base_block = _is_at_own_base()
	attack_cd = maxf(0.0, attack_cd - delta)
	cast_flash = maxf(0.0, cast_flash - delta)
	attack_anim_time = maxf(0.0, attack_anim_time - delta)
	crit_buff_timer = maxf(0.0, crit_buff_timer - delta)
	if crit_buff_timer <= 0.0:
		crit_buff = false
		if crit_buff_ring != null:
			crit_buff_ring.visible = false
	for i in ability_cds.size():
		ability_cds[i] = maxf(0.0, ability_cds[i] - delta)

	var channeling_crit := crit_cast_timer > 0.0
	if channeling_crit:
		crit_cast_timer = maxf(0.0, crit_cast_timer - delta)
		_aim_crit_cast(delta)
		_update_crit_cast_visuals()
		if crit_cast_timer <= 0.0:
			_release_crit_shot()
		elif current_anim != "cast" or (anim_player != null and not anim_player.is_playing()):
			_play_anim("cast", true)
	var channeling_storm := lightning_storm_timer > 0.0
	if channeling_storm:
		lightning_storm_timer = maxf(0.0, lightning_storm_timer - delta)
		lightning_storm_tick_timer -= delta
		if lightning_storm_tick_timer <= 0.0 and game != null:
			game.mage_storm_tick(self, MAGE_STORM_RADIUS, MAGE_STORM_DAMAGE)
			lightning_storm_tick_timer += 1.0
		if lightning_storm_timer <= 0.0 and lightning_storm_ring != null:
			lightning_storm_ring.visible = false
		if current_anim != "cast" or (anim_player != null and not anim_player.is_playing()):
			_play_anim("cast", true)

	var dir := Vector3.ZERO
	if not channeling_storm and not channeling_crit and stun_timer <= 0.0:
		if is_player and not afk_active:
			dir = _player_dir()
		elif tutorial_stationary and not is_player:
			# Duel target: stands still, turns to the player and shoots.
			dir = Vector3.ZERO
			_face_nearest_enemy(delta)
		else:
			dir = _ai_dir(delta)
		if tutorial_base_block:
			var to_center := Vector3.ZERO - global_position
			to_center.y = 0.0
			if to_center.length_squared() > 0.01:
				dir = to_center.normalized()
		var tutorial_controller := game.get("tutorial_controller") as Node if game != null else null
		var training_abilities := game != null and bool(game.get("tutorial_mode")) and tutorial_controller != null and String(tutorial_controller.get("stage")) == "abilities"
		if not training_abilities and not tutorial_base_block:
			_try_auto_attack(dir)

	var speed := move_speed * (0.5 if carrying else 1.0) * (1.0 - (slow_factor if slow_timer > 0.0 else 0.0))
	var target_v := dir * speed
	if channeling_storm or channeling_crit:
		velocity.x = 0.0
		velocity.z = 0.0
	else:
		var movement_acceleration := BOT_MOVE_ACCELERATION if (not is_player or afk_active) else 40.0
		velocity.x = move_toward(velocity.x, target_v.x, movement_acceleration * delta)
		velocity.z = move_toward(velocity.z, target_v.z, movement_acceleration * delta)
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	else:
		velocity.y = -0.2
	move_and_slide()
	if not dead and is_on_floor() and dir.length_squared() > 0.01:
		footstep_timer -= delta
		if footstep_timer <= 0.0:
			footstep_timer = clampf(2.4 / maxf(move_speed, 1.0), 0.24, 0.5)
			if is_player:
				_play_footstep(-24.0)
			elif game.player != null and is_instance_valid(game.player) and team != game.player.team:
				var listener_distance := global_position.distance_to(game.player.global_position)
				if listener_distance < 14.0:
					_play_footstep(lerpf(-30.0, -12.0, 1.0 - listener_distance / 14.0))
	else:
		footstep_timer = 0.0
	if game != null and game.has_method("clamp_to_arena"):
		var bounded_position: Vector3 = game.clamp_to_arena(global_position)
		if absf(bounded_position.x - global_position.x) > 0.001:
			velocity.x = 0.0
		if absf(bounded_position.z - global_position.z) > 0.001:
			velocity.z = 0.0
		global_position = bounded_position

	if dir.length_squared() > 0.01:
		_face(dir, delta)
	if global_position.y < -8.0:
		global_position = _base_spawn_position() + Vector3(0.0, 0.76, 0.0)
		velocity = Vector3.ZERO

	_update_look(delta)


func _player_dir() -> Vector3:
	var x := 0.0
	var y := 0.0
	if Input.is_action_pressed("move_left") or Input.is_action_pressed("move_left_2") or Input.is_key_pressed(KEY_LEFT):
		x -= 1.0
	if Input.is_action_pressed("move_right") or Input.is_action_pressed("move_right_2") or Input.is_key_pressed(KEY_RIGHT):
		x += 1.0
	if Input.is_action_pressed("move_forward") or Input.is_action_pressed("move_forward_2") or Input.is_key_pressed(KEY_UP):
		y += 1.0
	if Input.is_action_pressed("move_back") or Input.is_action_pressed("move_back_2") or Input.is_key_pressed(KEY_DOWN):
		y -= 1.0
	var input := Vector2(x, y)
	if input.length() < 0.1:
		return Vector3.ZERO
	input = input.normalized()
	var cam: Camera3D = game.camera if game != null else null
	if cam == null:
		return Vector3.ZERO
	var fwd := -cam.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var right := cam.global_transform.basis.x
	right.y = 0.0
	right = right.normalized()
	var dir := right * input.x + fwd * input.y
	return dir.normalized()


func _has_movement_input() -> bool:
	return (
		Input.is_action_pressed("move_left")
		or Input.is_action_pressed("move_left_2")
		or Input.is_key_pressed(KEY_LEFT)
		or Input.is_action_pressed("move_right")
		or Input.is_action_pressed("move_right_2")
		or Input.is_key_pressed(KEY_RIGHT)
		or Input.is_action_pressed("move_forward")
		or Input.is_action_pressed("move_forward_2")
		or Input.is_key_pressed(KEY_UP)
		or Input.is_action_pressed("move_back")
		or Input.is_action_pressed("move_back_2")
		or Input.is_key_pressed(KEY_DOWN)
	)


func notify_player_input() -> void:
	if not is_player or dead:
		return
	afk_idle_time = 0.0
	if afk_active:
		_set_afk(false)


func _update_afk(delta: float) -> void:
	if not is_player or dead:
		return
	if game == null or String(game.get("state")) != "live" or bool(game.get("tutorial_mode")):
		return
	if afk_active:
		if _has_movement_input():
			notify_player_input()
		return
	if _has_movement_input():
		afk_idle_time = 0.0
		return
	afk_idle_time += delta
	if afk_idle_time >= AFK_TIMEOUT:
		_set_afk(true)


func _set_afk(enabled: bool) -> void:
	if afk_active == enabled:
		return
	afk_active = enabled
	ai_attack_target = null
	ai_retreating = false
	ai_kiting = false
	navigation_target_set = false
	if enabled:
		afk_idle_time = AFK_TIMEOUT
		ai_think = 0.0
		ai_strafe_timer = 0.0
		_ensure_navigation_agent()
		_ensure_afk_label()
		if afk_label != null:
			afk_label.visible = not dead
		if game != null:
			if game.has_method("set_shop_open"):
				game.call("set_shop_open", false)
			if game.has_method("announce"):
				game.call("announce", "AFK: управление передано ИИ", Color(1.0, 0.76, 0.32), 3.0)
		print("[AFK] Игрок неактивен %d секунд — управление передано ИИ." % int(AFK_TIMEOUT))
	else:
		afk_idle_time = 0.0
		velocity.x = 0.0
		velocity.z = 0.0
		if afk_label != null:
			afk_label.visible = false
		if game != null and game.has_method("announce"):
			game.call("announce", "С возвращением! Управление снова у тебя", Color(0.74, 1.0, 0.78), 2.8)
		print("[AFK] Игрок снова активен — управление возвращено.")


func _ensure_navigation_agent() -> void:
	if navigation_agent != null:
		return
	navigation_agent = NavigationAgent3D.new()
	navigation_agent.name = "AfkNavigationAgent"
	navigation_agent.path_desired_distance = 0.55
	navigation_agent.target_desired_distance = 0.8
	navigation_agent.avoidance_enabled = true
	navigation_agent.radius = 0.6
	add_child(navigation_agent)


func _ensure_afk_label() -> void:
	if afk_label != null:
		return
	afk_label = Label3D.new()
	afk_label.name = "AfkLabel"
	afk_label.text = "AFK · ИИ"
	afk_label.font = UI_FONT
	afk_label.font_size = 34
	afk_label.pixel_size = 0.0048
	afk_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	afk_label.no_depth_test = true
	afk_label.modulate = Color(1.0, 0.74, 0.3, 1.0)
	afk_label.outline_size = 7
	afk_label.outline_modulate = Color(0.06, 0.03, 0.01, 0.95)
	afk_label.position = Vector3(0.0, 3.55, 0.0)
	afk_label.visible = false
	add_child(afk_label)


func release_tutorial_hold() -> void:
	tutorial_hold = false
	ai_think = 0.0
	navigation_target_set = false


func reset_for_tutorial_stage() -> void:
	if not is_player:
		return
	ability_cds.fill(0.0)
	if crit_cast_timer > 0.0:
		crit_cast_timer = 0.0
		crit_cast_target = null
		_stop_crit_cast_visuals()
	health = max_health
	seconds_since_damage = 0.0
	_update_health_display()


func _bot_profile() -> Dictionary:
	return BOT_PROFILES.get(bot_difficulty, BOT_PROFILES["normal"])


func _bot_ability_cooldown_multiplier() -> float:
	if is_player:
		return 1.0
	return float(_bot_profile()["cooldown"])


func _bot_damage_multiplier() -> float:
	if is_player:
		return 1.0
	return float(_bot_profile()["damage"])


func _bot_think_interval() -> float:
	var profile := _bot_profile()
	return randf_range(float(profile["think_interval_min"]), float(profile["think_interval_max"]))


func _ai_dir(delta: float) -> Vector3:
	ai_think -= delta
	ai_strafe_timer -= delta
	ai_target_lock = maxf(0.0, ai_target_lock - delta)
	ai_hesitation = maxf(0.0, ai_hesitation - delta)
	if ai_strafe_timer <= 0.0:
		ai_strafe_timer = randf_range(1.5, 3.0)
		ai_strafe_sign *= -1.0
	_update_ai_stall(delta)
	if ai_think <= 0.0:
		# Humans do not re-plan ten times per second. A slower think tick and
		# the occasional hesitation make the bots read as players, not as
		# perfect pathfinding agents.
		ai_think = _bot_think_interval()
		if ai_hesitation <= 0.0:
			_update_seen_enemies()
			_ai_pick_goal()
			# A zero goal means "no plan", not "stand still": the only real
			# place at (0, 0) is the arena centre, and even that is represented
			# by a small patrol offset. If any branch ever leaves the goal
			# unset, fall back to a destination that is guaranteed to move.
			if ai_goal.length_squared() < 0.0001:
				ai_goal = _ai_fallback_goal()
			ai_goal = game.clamp_to_arena(ai_goal)
			if navigation_agent != null:
				var current_target := navigation_agent.target_position
				var moved := Vector2(current_target.x - ai_goal.x, current_target.z - ai_goal.z).length()
				if not navigation_target_set or moved > 1.2:
					navigation_agent.target_position = Vector3(ai_goal.x, global_position.y, ai_goal.z)
					navigation_target_set = true
			if not carrying:
				_ai_abilities()
		else:
			ai_hesitation = maxf(0.0, ai_hesitation - ai_think)
	if carrying:
		var base_goal := _base_position()
		ai_goal = base_goal
		if navigation_agent != null:
			var current_target := navigation_agent.target_position
			var target_delta := Vector2(current_target.x - base_goal.x, current_target.z - base_goal.z)
			if not navigation_target_set or target_delta.length_squared() > 0.25:
				navigation_agent.target_position = Vector3(base_goal.x, global_position.y, base_goal.z)
				navigation_target_set = true
	var to_goal := ai_goal - global_position
	to_goal.y = 0.0
	if navigation_agent != null and navigation_target_set:
		var path_position := navigation_agent.get_next_path_position()
		var path_direction := path_position - global_position
		path_direction.y = 0.0
		if path_direction.length_squared() > 0.04:
			to_goal = path_direction
		else:
			to_goal = Vector3.ZERO
	var dist := to_goal.length()
	var dir := Vector3.ZERO
	if dist > 0.12:
		dir = to_goal / dist
	var enemy := ai_attack_target
	if not carrying and enemy != null and is_instance_valid(enemy):
		var away := global_position - enemy.global_position
		away.y = 0.0
		var d := away.length()
		if d > 0.1 and ranged:
			if not ai_kiting and d < attack_range * 0.72:
				ai_kiting = true
			elif ai_kiting and d > attack_range * 0.9:
				ai_kiting = false
			if ai_kiting:
				var strafe := Vector3(-away.z, 0.0, away.x).normalized() * ai_strafe_sign
				dir = away.normalized() * 0.2 + strafe * 0.8
	var sep := Vector3.ZERO
	if game != null and game.has_method("heroes"):
		for other in game.heroes:
			if other == null or not is_instance_valid(other) or other.is_queued_for_deletion():
				continue
			if other == self or other.dead or other.team != team:
				continue
			var delta_pos: Vector3 = global_position - other.global_position
			delta_pos.y = 0.0
			var dd := delta_pos.length()
			if dd > 0.01 and dd < 1.35:
				sep += delta_pos.normalized() * (1.35 - dd)
	if carrying and dir.length_squared() > 0.01:
		sep = sep.slide(dir.normalized())
	# The fountain and the shop are round obstacles that the baked navmesh
	# sometimes misses (they are created after the bake). A small steering
	# repulsion keeps bots from pushing into them; skip it when the goal is
	# the shop itself.
	var obstacle_centers: Array[Vector3] = [Vector3(37.0, 0.0, 0.0), Vector3(-40.0, 0.0, 0.0)]
	for obstacle_center in obstacle_centers:
		var away_obstacle: Vector3 = global_position - obstacle_center
		away_obstacle.y = 0.0
		var obstacle_dist: float = away_obstacle.length()
		if obstacle_dist < 0.01:
			continue
		var goal_from_center: Vector3 = ai_goal - obstacle_center
		goal_from_center.y = 0.0
		# A coin on the far side of the fountain used to disable the repulsion
		# below, so the bot walked straight at the wall and stuck there. Inside
		# the steering ring, slide along the tangent toward the goal instead:
		# the bot circles the fountain and still picks the coin up.
		if obstacle_dist < 5.2 and goal_from_center.dot(-away_obstacle) > 0.0:
			var tangent := Vector3(-away_obstacle.z, 0.0, away_obstacle.x).normalized()
			if tangent.dot(goal_from_center) < 0.0:
				tangent = -tangent
			dir = tangent + away_obstacle.normalized() * 0.25
			continue
		# Skip the radial repulsion when the goal is the obstacle itself (shop).
		if ai_goal.distance_to(obstacle_center) < 6.0:
			continue
		if obstacle_dist < 5.2:
			dir += away_obstacle.normalized() * (1.0 - obstacle_dist / 5.2) * 0.9
	dir += sep * 0.35
	if stun_timer > 0.0:
		return Vector3.ZERO
	return dir.normalized() if dir.length() > 0.01 else Vector3.ZERO


## Safety net for the "bots stand and do nothing" report. A bot that holds no
## attack target and has not moved measurable distance for
## BOT_STALL_RESCAN_SECONDS re-plans right away instead of waiting for the
## next think tick: the forced rescan also re-feeds the navigation agent,
## which covers the case where its path collapsed to the bot's own position
## (`to_goal = Vector3.ZERO` in _ai_dir) and the goal itself never changed.
## The rescan cooldown bounds the rate (no spinning), and a second consecutive
## strike re-rolls the wander offset so the new approach point is not the same
## unreachable spot. Fighting, kiting, retreating or merely walking bots never
## trigger this: movement or a live target resets the timer every frame.
func _update_ai_stall(delta: float) -> void:
	ai_stall_rescan_cd = maxf(0.0, ai_stall_rescan_cd - delta)
	var has_target := ai_attack_target != null and is_instance_valid(ai_attack_target)
	var frame_move := global_position.distance_to(ai_stall_last_position)
	ai_stall_last_position = global_position
	if has_target or frame_move > BOT_STALL_MOVE_EPSILON:
		ai_stall_timer = 0.0
		ai_stall_strikes = 0
		return
	if _ai_holding_position():
		# Retreating at the base or regrouping for dead allies is a deliberate
		# stop. It is not the "no plan" stall this watchdog exists for.
		ai_stall_timer = 0.0
		return
	ai_stall_timer += delta
	if ai_stall_timer < BOT_STALL_RESCAN_SECONDS or ai_stall_rescan_cd > 0.0:
		return
	ai_stall_timer = 0.0
	ai_stall_rescan_cd = BOT_STALL_RESCAN_COOLDOWN
	var old_goal := ai_goal
	var had_goal := old_goal.length_squared() > 0.0001
	ai_think = 0.0
	ai_hesitation = 0.0
	navigation_target_set = false
	ai_kiting = false
	ai_target_lock = 0.0
	ai_stall_strikes += 1
	if ai_stall_strikes >= 2:
		ai_offset = Vector3(randf_range(-4.0, 4.0), 0.0, randf_range(-4.0, 4.0))
		ai_stall_strikes = 0
	# The same frame re-plans through _ai_pick_goal(); this only guarantees a
	# usable destination if some branch would still leave the goal unset.
	if not had_goal:
		ai_goal = _ai_fallback_goal()
		if navigation_agent != null:
			navigation_agent.target_position = Vector3(ai_goal.x, global_position.y, ai_goal.z)
			navigation_target_set = true
		# Log only the "no plan" case: a bot standing at a valid goal (a coin,
		# the shard, its own base while retreating) is not the field bug, and
		# rescans around the crystal pedestal used to fill the log.
		print("[BOT-STALL] %s forced rescan: no target, no movement for %.0f s, goal=(%.1f, %.1f) -> (%.1f, %.1f)" % [
			display_name, BOT_STALL_RESCAN_SECONDS, old_goal.x, old_goal.z, ai_goal.x, ai_goal.z,
		])


func _ai_holding_position() -> bool:
	if carrying:
		return false
	if ai_regrouping:
		return true
	if _is_at_own_base():
		# Retreat, regroup and the post-death walk back all use the base goal.
		# Standing on it while the next think tick has not replaced it yet is
		# deliberate, not the zero-goal freeze.
		var base_z := BASE_POSITION_Z if team == 0 else -BASE_POSITION_Z
		return Vector2(ai_goal.x, ai_goal.z - base_z).length() < 8.0
	return false


func _ai_abilities() -> void:
	if dead or stun_timer > 0.0:
		return
	if game == null:
		return
	# Gentle mode: a rookie usually skips the whole decision (and therefore
	# every skill), a novice skips it less often.
	if not is_player and randf() > float(_bot_profile().get("ability_chance", 1.0)):
		return
	var enemy: HeroUnit = _nearest_attackable(global_position, 13.0, false) as HeroUnit
	var dist := global_position.distance_to(enemy.global_position) if enemy != null else 99.0
	var shell_target: SkyShell = game.shell
	var near_shell: bool = shell_target != null and is_instance_valid(shell_target) and shell_target.alive and global_position.distance_to(shell_target.global_position) < 8.0
	match hero_class:
		Cls.WARRIOR:
			if enemy != null and dist < 3.2 and ability_ready(1):
				use_ability(1, false)
			elif enemy != null and dist > 2.5 and ability_ready(0):
				use_ability(0, false)
			elif near_shell and ability_ready(2) and game.shell != null and game.shell.health < game.shell.max_health * 0.5:
				use_ability(2, false)
		Cls.MAGE:
			var ally: HeroUnit = game.lowest_ally(global_position, team, 12.0)
			if ally != null and ally.health < ally.max_health * 0.62 and ability_ready(1):
				use_ability(1, false)
			elif enemy != null and dist < 7.0 and ability_ready(0):
				use_ability(0, false)
			elif near_shell and ability_ready(2) and game.shell != null and game.shell.health < game.shell.max_health * 0.4:
				use_ability(2, false)
		Cls.FAIRY:
			if enemy != null and dist < 14.0 and ability_ready(0):
				use_ability(0, false)
			elif enemy != null and dist < 10.0 and ability_ready(1):
				use_ability(1, false)
			elif near_shell and ability_ready(2) and game.shell != null and game.shell.health < game.shell.max_health * 0.45:
				use_ability(2, false)


func _update_seen_enemies() -> void:
	if game == null:
		return
	var now := Time.get_ticks_msec()
	for h in game.heroes:
		if h == null or not is_instance_valid(h) or h.is_queued_for_deletion():
			continue
		if h.team == team or h.dead:
			continue
		if global_position.distance_to(h.global_position) > 10.0:
			continue
		if h.is_hidden_from(self):
			continue
		seen_enemies[h.get_instance_id()] = {"pos": h.global_position, "at": now}
	for key in seen_enemies.keys():
		var entry: Dictionary = seen_enemies[key]
		if now - int(entry.get("at", 0)) > 4000:
			seen_enemies.erase(key)


func _bush_search_point() -> Vector3:
	# A bot only searches a bush if it actually saw the enemy enter it from
	# within 10 m. No memory, no search: otherwise bots would "feel" players.
	if game == null or seen_enemies.is_empty():
		return Vector3.ZERO
	var now := Time.get_ticks_msec()
	var best := Vector3.ZERO
	var best_age := 2500
	for key in seen_enemies.keys():
		var entry: Dictionary = seen_enemies[key]
		var age := now - int(entry.get("at", 0))
		if age > best_age:
			continue
		var pos: Vector3 = entry.get("pos", Vector3.ZERO)
		if global_position.distance_to(pos) > 14.0:
			continue
		best = pos
		best_age = age
	return best


func _escort_threat(carrier_node: Node3D) -> HeroUnit:
	# The closest visible enemy around the carrier. Enemies that already
	# target the carrier are treated as a bigger threat.
	if game == null or carrier_node == null:
		return null
	var best: HeroUnit = null
	var best_score := 14.0
	for h in game.heroes:
		var enemy := h as HeroUnit
		if enemy == null or enemy == self or enemy.team == team or enemy.dead or not is_instance_valid(enemy) or enemy.is_queued_for_deletion():
			continue
		if enemy.is_hidden_from(self):
			continue
		if _blocked_attack_node(enemy):
			# An escort does not chase a defender standing under its own base
			# shield either.
			continue
		var d: float = enemy.global_position.distance_to(carrier_node.global_position)
		if d > 14.0:
			continue
		var score: float = d
		if enemy.ai_attack_target == carrier_node:
			score -= 5.0
		if score < best_score:
			best_score = score
			best = enemy
	return best


func _ai_pick_target() -> Node3D:
	if game == null:
		return null
	# 1. враг с осколком — главная цель
	var carrier_node = game.get("carrier")
	if carrier_node != null and is_instance_valid(carrier_node) and bool(carrier_node.get("carrying")):
		var carrier_hidden := carrier_node is HeroUnit and (carrier_node as HeroUnit).is_hidden_from(self)
		if not carrier_hidden and int(carrier_node.get("team")) != team and global_position.distance_to(carrier_node.global_position) < 34.0 and not _blocked_attack_node(carrier_node):
			return carrier_node
	# 2. тяжело раненый враг рядом
	var weakest: HeroUnit = null
	var weakest_ratio := 1.0
	for other in game.heroes:
		if other == self or not is_instance_valid(other) or other.is_queued_for_deletion() or other.dead or other.team == team:
			continue
		if other.is_hidden_from(self):
			continue
		if _blocked_attack_node(other):
			# Under its own base shield or inside a refusal window: picking it
			# only makes the bot run at somebody it cannot hit.
			continue
		if global_position.distance_to(other.global_position) > 24.0:
			continue
		var ratio := float(other.health) / maxf(float(other.max_health), 1.0)
		if ratio < weakest_ratio:
			weakest_ratio = ratio
			weakest = other
	if weakest != null and weakest_ratio < 0.45:
		return weakest
	# 3. ближайший (с тем же фильтром щита/отказов, что и у автоатаки)
	var engage_radius := lerpf(18.0, 34.0, ai_aggression)
	var local_enemy: HeroUnit = _nearest_attackable(global_position, engage_radius, false)
	if local_enemy != null:
		return local_enemy
	if game.has_method("network_nearest_enemy"):
		return game.call("network_nearest_enemy", global_position, team, 30.0, Callable(self, "_blocked_attack_node"))
	return null


func _ai_pick_goal() -> void:
	if game == null:
		ai_goal = Vector3.ZERO
		return
	ai_regrouping = false
	var retreat_start := lerpf(0.35, 0.15, ai_aggression)
	var retreat_end := lerpf(0.55, 0.35, ai_aggression)
	if not ai_retreating and health <= max_health * retreat_start:
		ai_retreating = true
	elif ai_retreating and health >= max_health * retreat_end:
		ai_retreating = false
	# A living enemy this close outranks every errand below: regroup, coin,
	# shard, shell, shop. The old order let a bot walk home or farm the
	# fountain with a fight two metres away.
	var near_enemy: HeroUnit = _nearest_attackable(global_position, BOT_ENGAGE_HOLD_RADIUS, false)
	# двое союзников мертвы — отходим к базе и собираемся (если боя рядом нет)
	var dead_allies := 0
	for ally in game.heroes:
		if ally != self and is_instance_valid(ally) and not ally.is_queued_for_deletion() and ally.team == team and ally.dead:
			dead_allies += 1
	if dead_allies >= 2 and not carrying and near_enemy == null:
		ai_regrouping = true
		ai_goal = _base_position()
		return
	var target: Node3D = _ai_pick_target()
	var previous_target = ai_attack_target
	# A target that stepped onto its own base shield (or that the server just
	# refused) cannot be hurt right now: keeping it through the hysteresis is
	# what parked bots on the enemy respawn ring staring at an immortal body.
	var previous_ok: bool = (
		previous_target != null
		and is_instance_valid(previous_target)
		and "team" in previous_target
		and not bool(previous_target.get("dead"))
		and int(previous_target.get("team")) != team
		and not _blocked_attack_node(previous_target)
	)
	if previous_ok:
		var previous_distance := global_position.distance_to(previous_target.global_position)
		var new_distance := global_position.distance_to(target.global_position) if target != null else INF
		if previous_distance < 30.0 and previous_distance <= new_distance * 1.18:
			target = previous_target
	# Humans need a moment to switch targets. Keep the old target for a short
	# reaction window instead of snapping to the mathematically best one.
	if ai_target_lock > 0.0 and previous_ok:
		target = previous_target
	# The same shield rule for the freshly picked target: a bot that walks at a
	# shielded defender only sends intents the server answers with
	# `base_shield`.
	if target != null and (not is_instance_valid(target) or bool(target.get("dead")) or _blocked_attack_node(target)):
		target = null
	if target != previous_target:
		ai_target_lock = randf_range(0.3, 0.7) * float(_bot_profile().get("react", 1.0))
	ai_attack_target = target
	if carrying:
		ai_goal = _base_position()
		return
	var crystal_carrier = game.get("carrier")
	if crystal_carrier != null and is_instance_valid(crystal_carrier) and bool(crystal_carrier.get("carrying")):
		var carrier_team := int(crystal_carrier.get("team"))
		if carrier_team == team and crystal_carrier != self:
			# Escort: stay with the carrier and jump on whoever threatens
			# them. No coin farming or shop detours while the shard moves.
			var threat := _escort_threat(crystal_carrier)
			if threat != null:
				ai_attack_target = threat
				var carrier_pos: Vector3 = (crystal_carrier as Node3D).global_position
				var intercept: Vector3 = threat.global_position
				var from_carrier: Vector3 = intercept - carrier_pos
				from_carrier.y = 0.0
				if from_carrier.length() > 11.0:
					intercept = carrier_pos + from_carrier.normalized() * 11.0
				ai_goal = intercept
			else:
				ai_attack_target = _nearest_attackable(crystal_carrier.global_position, 8.0, true)
				var escort_point: Vector3 = (crystal_carrier as Node3D).global_position + Vector3(
					cos(ai_escort_angle) * 5.5,
					0.0,
					sin(ai_escort_angle) * 5.5
				)
				ai_goal = game.clamp_to_arena(escort_point) if game.has_method("clamp_to_arena") else escort_point
		elif carrier_team != team:
			if _blocked_attack_node(crystal_carrier):
				# The enemy carrier reached its base dome: the shard is safe
				# there and every hit is refused. Hold the ring outside the
				# shield instead of hugging it for a body that cannot be hurt.
				ai_attack_target = null
				ai_goal = _combat_goal(crystal_carrier)
				return
			if crystal_carrier is HeroUnit:
				var enemy_carrier := crystal_carrier as HeroUnit
				if enemy_carrier.is_hidden_from(self):
					ai_attack_target = null
					ai_goal = _base_position()
					return
				ai_attack_target = enemy_carrier
			ai_goal = crystal_carrier.global_position
		return
	if ai_retreating:
		ai_goal = _base_position()
		return
	# The owner's rule: a live Shell first (the whole team must go and hit it),
	# then coins at the gold fountain, then a fight. Only an enemy already
	# inside swing range interrupts the errand; auto-attack keeps firing at
	# anything in attack range, so walking past a distant enemy no longer means
	# dropping the fight entirely.
	var close_threat: Node3D = _nearest_attackable(global_position, BOT_SELF_DEFENSE_RADIUS, false)
	if close_threat != null:
		ai_attack_target = close_threat
		ai_goal = _combat_goal(close_threat)
		return
	# A live Shell outranks gold: the window is short and a bot picking coins at
	# the fountain is a bot not damaging the Shell.
	var shell: SkyShell = game.shell
	if shell != null and is_instance_valid(shell) and shell.alive:
		ai_goal = _shell_approach_point(shell)
		return
	var nearby_coin: Node3D = game.nearest_gold_coin(global_position, BOT_COIN_SEEK_RADIUS)
	if nearby_coin != null:
		ai_goal = nearby_coin.global_position
		return
	var crystal_node: Node3D = game.crystal_node
	if game.crystal_state == "ground" and crystal_node != null and is_instance_valid(crystal_node):
		ai_goal = _crystal_approach_point(crystal_node)
		return
	if game.bot_has_affordable_shop_item(self):
		if game.is_hero_near_shop(self):
			game.purchase_bot_shop_item(self)
		if game.bot_has_affordable_shop_item(self):
			ai_goal = game.bot_shop_goal()
			return
	# The fountain is the only coin source and it sits at x = 37: the old 14 m
	# grab radius never reached it, and the 20 m fight gate always won first.
	# This is the walk that puts bots back on the fountain between Shell
	# windows. When both teams do it they meet there and self-defence above
	# turns the meeting into a fight.
	var coin: Node3D = game.nearest_gold_coin(global_position, BOT_COIN_TRIP_RADIUS)
	if coin != null:
		ai_goal = coin.global_position
		return
	if target != null:
		ai_goal = _combat_goal(target)
		return
	if not carrying:
		var search_point := _bush_search_point()
		if search_point != Vector3.ZERO:
			ai_goal = search_point
			ai_attack_target = null
			return
	# No enemy, no shard, no shell, no coin and nothing worth buying: standing
	# on the old zero goal is how bots froze at the base while the enemy team
	# was elsewhere. Always hand out a real patrol destination.
	ai_goal = _ai_fallback_goal()


## Last-resort destination for a bot with nothing to fight or collect. It never
## returns Vector3.ZERO: that value means "no plan", and every bot that reached
## it simply stopped (the `[BOT-STALL] ... goal=(0.0, 0.0)` field report).
## The patrol alternates between a point near the arena centre and a staging
## point outside the enemy base. Both points are offset by `ai_offset`, so they
## are never exactly (0, 0), and arriving at one flips the side for the next
## leg - a bot with no objective keeps moving across the map instead of parking
## on the spot.
func _ai_fallback_goal() -> Vector3:
	if game == null:
		return Vector3.ZERO
	var shell: SkyShell = game.shell
	if shell != null and is_instance_valid(shell) and shell.alive:
		return _shell_approach_point(shell)
	var nearby_coin: Node3D = game.nearest_gold_coin(global_position, BOT_COIN_SEEK_RADIUS)
	if nearby_coin != null:
		return nearby_coin.global_position
	var flat_position := Vector3(global_position.x, 0.0, global_position.z)
	var center_point := Vector3.ZERO + ai_offset.limit_length(BOT_PATROL_CENTER_RADIUS)
	var enemy_base := Vector3(0.0, 0.0, -BASE_POSITION_Z if team == 0 else BASE_POSITION_Z)
	# Stage outside the enemy dome instead of on its respawn ring: a bot
	# standing inside BASE_SHIELD_RADIUS can only look at an immortal defender
	# and every attack intent comes back `base_shield`.
	var toward_center := Vector3.ZERO - enemy_base
	toward_center.y = 0.0
	var base_point := enemy_base + toward_center.normalized() * BOT_BASE_CAMP_MIN_RADIUS
	base_point += ai_offset.limit_length(BOT_PATROL_BASE_RADIUS)
	var base_offset := base_point - enemy_base
	base_offset.y = 0.0
	if base_offset.length() < BOT_BASE_CAMP_MIN_RADIUS:
		base_point = enemy_base + base_offset.normalized() * BOT_BASE_CAMP_MIN_RADIUS
	if game.has_method("clamp_to_arena"):
		center_point = game.clamp_to_arena(center_point)
		base_point = game.clamp_to_arena(base_point)
	var point := center_point if ai_patrol_side == 0 else base_point
	var flat_point := Vector3(point.x, 0.0, point.z)
	if flat_position.distance_to(flat_point) <= BOT_PATROL_ARRIVE_RADIUS:
		# Arrived: turn around, so the next leg is not a zero-length goal.
		ai_patrol_side = 1 - ai_patrol_side
		point = center_point if ai_patrol_side == 0 else base_point
	return point


## Where a bot stands to fight `target`. The approach point stays on the target
## plus a small spread: `ai_offset` is +-4 m, which for a melee hero (range 3.5)
## parked the bot next to its enemy but outside the swing forever.
func _combat_goal(target: Node3D) -> Vector3:
	var goal: Vector3 = target.global_position
	var enemy_base := Vector3(0.0, 0.0, -BASE_POSITION_Z if team == 0 else BASE_POSITION_Z)
	var from_base := goal - enemy_base
	from_base.y = 0.0
	if from_base.length() < 9.0:
		# Exactly on the base centre has no direction to normalize. Push the
		# holding point toward the arena centre so it never collapses onto the
		# shield dome itself.
		if from_base.length_squared() < 0.01:
			from_base = (Vector3.ZERO - enemy_base)
			from_base.y = 0.0
		goal = enemy_base + from_base.normalized() * 9.0
	return goal + ai_offset.limit_length(maxf(attack_range * 0.5, 0.8))


func _base_position() -> Vector3:
	return _base_spawn_position()


func _shell_approach_point(shell: SkyShell) -> Vector3:
	var spread := Vector2(ai_offset.x, ai_offset.z)
	var angle := atan2(spread.y, spread.x)
	if spread.length_squared() < 0.01:
		var from_shell := global_position - shell.global_position
		from_shell.y = 0.0
		angle = atan2(from_shell.z, from_shell.x)
	var approach_radius := maxf(3.0, attack_range * 0.8)
	var approach := shell.global_position + Vector3(cos(angle), 0.0, sin(angle)) * approach_radius
	approach.y = global_position.y
	if game != null and game.has_method("clamp_to_arena"):
		approach = game.clamp_to_arena(approach)
	if navigation_agent != null:
		var nav_map := navigation_agent.get_navigation_map()
		if nav_map.is_valid():
			var snapped_point := NavigationServer3D.map_get_closest_point(nav_map, approach)
			if snapped_point != Vector3.ZERO:
				approach = Vector3(snapped_point.x, global_position.y, snapped_point.z)
	return approach


func _crystal_approach_point(crystal: Node3D) -> Vector3:
	var approach_direction := Vector2(ai_offset.x, ai_offset.z)
	if approach_direction.length_squared() < 0.01:
		approach_direction = Vector2(global_position.x - crystal.global_position.x, global_position.z - crystal.global_position.z)
	if approach_direction.length_squared() < 0.01:
		approach_direction = Vector2.RIGHT
	approach_direction = approach_direction.normalized()
	var approach := crystal.global_position + Vector3(approach_direction.x, 0.0, approach_direction.y) * 2.4
	approach.y = global_position.y
	if navigation_agent != null:
		var nav_map := navigation_agent.get_navigation_map()
		if nav_map.is_valid():
			var snapped_point := NavigationServer3D.map_get_closest_point(nav_map, approach)
			if Vector2(snapped_point.x - crystal.global_position.x, snapped_point.z - crystal.global_position.z).length() <= 3.0:
				approach = Vector3(snapped_point.x, global_position.y, snapped_point.z)
	return approach


func _base_spawn_position() -> Vector3:
	var base_z := BASE_POSITION_Z if team == 0 else -BASE_POSITION_Z
	# Spread the respawn: three heroes spawning on one point looked like a
	# pile of bodies and let one enemy cleave the whole team.
	var safe_x := clampf(ai_offset.x, -3.0, 3.0)
	var safe_z := base_z + clampf(ai_offset.z, -1.5, 1.5)
	var spawn_position := _clamp_spawn_position(Vector3(safe_x, 0.0, safe_z))
	if not is_player:
		# Bots keep their own base, but never materialise inside a hero already
		# standing there (usually the player). The player's own respawn point is
		# deliberately untouched.
		spawn_position = _avoid_heroes_at_base(spawn_position, Vector3(0.0, 0.0, base_z))
	return spawn_position


func _clamp_spawn_position(position: Vector3) -> Vector3:
	return game.clamp_to_arena(position) if game != null and game.has_method("clamp_to_arena") else position


func _avoid_heroes_at_base(spawn_position: Vector3, base_center: Vector3) -> Vector3:
	var blockers := _base_hero_points()
	if blockers.is_empty():
		return spawn_position
	var spawn_point := Vector2(spawn_position.x, spawn_position.z)
	if _nearest_point_distance(spawn_point, blockers) >= BASE_RESPAWN_PLAYER_CLEARANCE:
		return spawn_position
	var base_point := Vector2(base_center.x, base_center.z)
	var best := spawn_position
	var best_score := INF
	var fallback := spawn_position
	var fallback_clearance := _nearest_point_distance(spawn_point, blockers)
	# Deterministic "step aside" search: stay on our base, keep the full
	# clearance from every hero on it, and land as close as possible to the
	# original spread point.
	for step in 24:
		var angle := TAU * float(step) / 24.0
		var direction := Vector2(cos(angle), sin(angle))
		for radius in [BASE_RESPAWN_PLAYER_CLEARANCE, BASE_RESPAWN_PLAYER_CLEARANCE + 0.6, BASE_RESPAWN_RADIUS]:
			for blocker in blockers:
				var candidate_point: Vector2 = blocker + direction * float(radius)
				if candidate_point.distance_to(base_point) > BASE_RESPAWN_RADIUS:
					continue
				var candidate := _clamp_spawn_position(Vector3(candidate_point.x, spawn_position.y, candidate_point.y))
				var candidate_point_clamped := Vector2(candidate.x, candidate.z)
				var clearance := _nearest_point_distance(candidate_point_clamped, blockers)
				if clearance < BASE_RESPAWN_PLAYER_CLEARANCE - 0.05:
					if clearance > fallback_clearance:
						fallback_clearance = clearance
						fallback = candidate
					continue
				var score := candidate_point_clamped.distance_to(spawn_point)
				if score < best_score:
					best_score = score
					best = candidate
	if best_score < INF:
		return best
	return fallback


func _base_hero_points() -> Array[Vector2]:
	var points: Array[Vector2] = []
	if game == null:
		return points
	var local_player: HeroUnit = game.player
	if local_player != null and is_instance_valid(local_player) and local_player != self and not local_player.dead:
		points.append(Vector2(local_player.global_position.x, local_player.global_position.z))
	var remotes = game.get("remote_players")
	if remotes is Dictionary:
		for remote in remotes.values():
			if remote == null or not is_instance_valid(remote):
				continue
			if bool(remote.get("dead")):
				continue
			var remote_position: Vector3 = remote.global_position
			points.append(Vector2(remote_position.x, remote_position.z))
	return points


func _nearest_point_distance(point: Vector2, points: Array[Vector2]) -> float:
	var nearest := INF
	for other in points:
		nearest = minf(nearest, point.distance_to(other))
	return nearest


func _push_out_of_enemy_base() -> void:
	# The spawn dome is a safe zone: enemies can no longer stand inside it
	# and kill heroes the moment they respawn (the 1:40 respawn-kill bug).
	if game == null or dead:
		return
	var enemy_base_z := -BASE_POSITION_Z if team == 0 else BASE_POSITION_Z
	var center := Vector3(0.0, 0.0, enemy_base_z)
	var offset := global_position - center
	offset.y = 0.0
	var dist := offset.length()
	var limit := BASE_SHIELD_RADIUS + 0.8
	if dist >= limit:
		return
	if dist < 0.05:
		offset = Vector3(0.0, 0.0, 1.0)
	var outside := center + offset.normalized() * limit
	global_position = Vector3(outside.x, global_position.y, outside.z)
	velocity = Vector3.ZERO


func _face_nearest_enemy(_delta: float) -> void:
	# Used by the stationary tutorial duel target: it never walks, so it must
	# keep the player in front of its crossbow (the rifle/aim animation reads
	# the body rotation even though target picking no longer filters by facing).
	if game == null:
		return
	var target: HeroUnit = game.nearest_enemy(global_position, team, STATIONARY_FACE_RANGE, self)
	if target == null:
		return
	var to_target := target.global_position - global_position
	to_target.y = 0.0
	if to_target.length_squared() < 0.001:
		return
	_face(to_target.normalized(), _delta)


func _try_auto_attack(movement_direction: Vector3) -> void:
	if attack_cd > 0.0:
		return
	# Ambush: while hidden in a bush the hero does not auto-attack, otherwise
	# every bush instantly revealed the player. Skills still work and reveal.
	if _is_bush_stealthed():
		return
	if game == null:
		return
	var target := _attack_target()
	if target == null:
		return
	var d := global_position.distance_to(target.global_position)
	if d > attack_range:
		return
	var target_direction := target.global_position - global_position
	target_direction.y = 0.0
	if target_direction.length_squared() < 0.001:
		return
	target_direction = target_direction.normalized()
	# Turn to the target instead of dropping it. A bot standing next to its
	# enemy spends most of the fight with that enemy behind its back (75% of
	# in-range samples had dot < 0), and the old "not in front, do not shoot"
	# line meant it never attacked at all. `_face` only rotates the visual, so a
	# moving hero still runs wherever it steered.
	# The player never turns here: rotating would hide the facing cone from
	# `_attack_target` after the first shot (it would always look at the enemy).
	if not is_player or afk_active:
		_face(target_direction, 1.0)
		var planar_velocity := Vector3(velocity.x, 0.0, velocity.z)
		var moving := movement_direction.length_squared() > 0.01 or planar_velocity.length() > 0.65
		if not moving:
			_face(target_direction, 1.0)
	_break_bush_stealth()
	attack_cd = attack_interval / attack_speed_multiplier
	attack_anim_time = attack_animation_duration
	if is_player and game != null and bool(game.get("network_play")):
		var network_target_id := int(target.peer_id) if "peer_id" in target else 0
		NetworkManager.send_attack("auto", network_target_id)
	if hero_class == Cls.MAGE:
		_play_anim("spellcast_shoot", true)
	elif hero_class == Cls.FAIRY:
		_play_anim("1h_ranged_shoot", true)
	else:
		_play_anim("attack", true)
	_play_weapon_attack_animation()
	_play_class_attack_sfx()
	var guaranteed_crit_multiplier := crit_buff_multiplier if crit_buff else 1.0
	var crit_attack := crit_buff
	var damage := roll_direct_damage(attack_damage * get_blessing_damage_multiplier(), guaranteed_crit_multiplier)
	if not crit_attack and damage > attack_damage * get_blessing_damage_multiplier() * 1.4:
		crit_attack = true
	if crit_buff:
		crit_buff = false
		crit_buff_timer = 0.0
		crit_buff_multiplier = 2.0
		if crit_buff_ring != null:
			crit_buff_ring.visible = false
	if CombatProfiler.enabled:
		CombatProfiler.mark("attack", "%s %.0f" % [display_name, damage])
	if ranged:
		var color: Color = CLASS_DATA[hero_class]["color"]
		game.spawn_projectile(global_position + Vector3(0.0, 1.2, 0.0), target, damage, color, self, 0.0, "physical", "", crit_attack)
		# No muzzle cast-VFX on auto attacks: every ranged shot used to spawn a
		# second scene on top of the projectile, roughly doubling the scene count
		# in a 3v3 melee. The impact scene (game.gd projectile hit) still reads.
	else:
		if target is HeroUnit:
			(target as HeroUnit).take_damage(damage, self, "physical", "auto", crit_attack)
		else:
			target.take_damage(damage, self, "physical", "auto", crit_attack)
		spawn_attack_impact_vfx(target.global_position + Vector3(0.0, 0.9, 0.0))
		game.melee_fx(global_position + Vector3(0.0, 1.0, 0.0), target.global_position, self)


func _attack_target() -> Node3D:
	if game == null:
		return null
	var best_enemy: HeroUnit = null
	var best_health := INF
	var best_distance := INF
	var attackable_enemies: Array = game.enemies_of(team, self)
	for candidate in attackable_enemies:
		var enemy := candidate as HeroUnit
		if enemy == null:
			continue
		# Fog of war: an enemy the local team cannot see (behind a well, out of
		# sight) must not be auto-attacked. Bots keep the old behaviour.
		if is_player and not enemy.is_visible_to_player(self):
			continue
		if _blocked_attack_node(enemy):
			# A shielded or just-refused target: skip it and hit somebody else
			# instead of firing an intent the server will deny.
			continue
		var distance := global_position.distance_to(enemy.global_position)
		if distance > attack_range:
			continue
		# Facing gate for the player only: auto-fire must not shoot a target
		# behind its back. Bots keep turning to the target in `_try_auto_attack`
		# (the old cone was the "bot stands next to me and never attacks" bug).
		if is_player and not afk_active:
			var to_target := enemy.global_position - global_position
			to_target.y = 0.0
			if to_target.length_squared() > 0.001 and _facing_direction().dot(to_target.normalized()) < 0.707:
				continue
		if enemy.health < best_health or (is_equal_approx(enemy.health, best_health) and distance < best_distance):
			best_enemy = enemy
			best_health = enemy.health
			best_distance = distance
	if best_enemy != null:
		return best_enemy
	if game.has_method("network_attack_target"):
		# Real facing for the player so the same 90-degree cone applies to
		# remote enemies; bots keep Vector3.ZERO (no cone, they turn on fire).
		var cone_facing := _facing_direction() if is_player and not afk_active else Vector3.ZERO
		var network_target: Node3D = game.call("network_attack_target", global_position, team, attack_range, cone_facing, Callable(self, "_blocked_attack_node"))
		# Same fog rule for remote enemies: the server-side list has no fog
		# filter, and both HeroUnit and RemotePlayer expose the flag.
		if network_target != null and is_player and bool(network_target.get("occluded_from_player")):
			network_target = null
		if network_target != null:
			return network_target
	var shell_target: SkyShell = game.shell
	if shell_target != null and is_instance_valid(shell_target) and shell_target.alive:
		var direction_to_shell := shell_target.global_position - global_position
		direction_to_shell.y = 0.0
		if global_position.distance_to(shell_target.global_position) <= attack_range:
			# Bots turn to the Shell in _try_auto_attack, exactly like they turn
			# to a hero. The old facing gate made a bot that arrived at its
			# approach point with the Shell behind it stand still forever: the
			# target never came back, so it never faced it and never swung.
			if not is_player or _facing_direction().dot(direction_to_shell.normalized()) >= 0.707:
				return shell_target
	return null

func _face(dir: Vector3, _delta: float) -> void:
	if dir.length_squared() < 0.001:
		return
	var local_dir := global_transform.basis.inverse() * dir
	local_dir.y = 0.0
	if local_dir.length_squared() < 0.001:
		return
	var target_y := atan2(local_dir.x, local_dir.z) + PI
	visual.rotation.y = target_y


func _facing_direction() -> Vector3:
	var direction := -visual.global_transform.basis.z
	direction.y = 0.0
	return direction.normalized()


func _update_look(_delta: float) -> void:
	if health_fill == null:
		return
	if lightning_storm_timer > 0.0:
		if current_anim != "cast" or (anim_player != null and not anim_player.is_playing()):
			_play_anim("cast", true)
		return
	if crit_cast_timer > 0.0:
		# The Huntress crit shot is a real aim channel, not a spell cast.
		if current_anim != "aim" or (anim_player != null and not anim_player.is_playing()):
			_play_anim("aim", true)
		return
	if carry_light != null:
		carry_light.light_energy = 2.0 if carrying else 0.0
		# An empty omni light is still a light in the budget: hide it entirely
		# instead of keeping a zero-energy node around.
		carry_light.visible = carrying
	if dead:
		return
	# Fog hides an enemy body on this client, but the host still reports the
	# bot's `current_anim` to every guest. Keeping the locomotion choice inside
	# the `visual.visible` gate froze a hidden bot on "idle", so its guest
	# puppet stood still while the host bot ran. Pick the clip for every body:
	# a hidden mesh costs one AnimationPlayer update, an out-of-sync puppet is
	# a gameplay-visible bug.
	var horizontal := Vector2(velocity.x, velocity.z).length()
	if horizontal > move_speed * 0.55:
		_play_anim("run")
	elif horizontal > 0.4:
		_play_anim("walk")
	elif attack_anim_time <= 0.0:
		_play_anim("idle")


func set_bush_presence(zone: Area3D, inside: bool) -> void:
	if inside:
		if not bush_zones.has(zone):
			bush_zones.append(zone)
	else:
		bush_zones.erase(zone)
	in_bush = not bush_zones.is_empty()
	_refresh_bush_visibility()


func _break_bush_stealth() -> void:
	if not in_bush:
		return
	bush_reveal_timer = BUSH_REVEAL_DURATION
	seconds_since_damage = 0.0
	_refresh_bush_visibility()


func _is_offensive_ability(ability_type: String) -> bool:
	return ability_type in ["shadow_assassin", "fear_ult", "root", "ult_lightning_storm", "stun_shot", "crit_shot"]


func _is_bush_stealthed() -> bool:
	if not in_bush or bush_reveal_timer > 0.0:
		return false
	# An enemy two or three bodies away sees through the leaves. The hidden
	# player is revealed and auto-attack works again.
	if game != null and game.has_method("enemy_within"):
		if bool(game.call("enemy_within", global_position, team, BUSH_PROXIMITY_REVEAL)):
			return false
	return true


func network_regen_multiplier() -> float:
	# The server needs the same multiplier as the local regen, otherwise it
	# heals at the base rate and every authoritative sync lowers the HP bar.
	var multiplier := 1.0
	if _is_bush_stealthed():
		multiplier = 2.0
	if blessing_timer > 0.0:
		multiplier *= 2.0
	return multiplier


func pose_preview_idle(pose_time := 0.6) -> void:
	# The lobby preview renders once; without an explicit pose it captured the
	# bind/T-pose and the hand-held weapon looked detached. Play the exact
	# `Idle` clip (never `2H_Melee_Idle`, which the old substring search
	# returned), hold a frame in the first third of the loop and let
	# lobby.gd apply its approved 28 degree turn on top.
	if anim_player == null:
		return
	var target := ""
	for wanted in [ANIM_IDLE, ANIM_FALLBACK_IDLE, ANIM_IDLE_2H_MELEE]:
		if anim_player.has_animation(wanted):
			target = wanted
			break
	if target.is_empty():
		target = _resolve_anim("idle")
	if target.is_empty():
		return
	var length := 1.0
	var anim := anim_player.get_animation(target)
	if anim != null:
		anim.loop_mode = Animation.LOOP_LINEAR
		length = maxf(anim.length, 0.01)
	anim_player.play(target)
	var hold := clampf(pose_time, 0.3, minf(0.6, maxf(length - 0.05, 0.3)))
	anim_player.seek(hold, true)
	anim_player.pause()
	current_anim = "idle"
	_update_weapon_transform()


func refresh_equipped_gear() -> void:
	# Reuse the preview rig when only the weapon changes. Reloading the whole
	# character model on every legendary equip caused a ~1 s inventory hitch.
	_apply_gear_selection()
	pose_preview_idle()


## Lobby showcase only: replace the built-in gear with one catalogue weapon
## model so the hand always matches the card art. Optional `glow` re-applies a
## custom emission instead of the item's own (id 3 used to paint the whole staff
## gold/red). Never used in a match: the hero is rebuilt for the arena.
func preview_show_weapon_model(model_id: int, glow := Color.TRANSPARENT, glow_energy := 0.0) -> void:
	_clear_external_weapon()
	for gear_name in gear_nodes.keys():
		var gear := gear_nodes[gear_name] as MeshInstance3D
		if gear != null and is_instance_valid(gear):
			gear.visible = false
			gear.material_override = null
	weapon_attachment = null
	_attach_purchased_gear(model_id, true)
	if weapon_instance == null or not is_instance_valid(weapon_instance):
		return
	weapon_attachment = weapon_instance
	for node in weapon_instance.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh == null:
			continue
		mesh.material_override = null
		if glow.a <= 0.0 or glow_energy <= 0.0:
			continue
		var source := mesh.get_active_material(0)
		if source is StandardMaterial3D:
			var material := (source as StandardMaterial3D).duplicate() as StandardMaterial3D
			material.emission_enabled = true
			material.emission = glow
			material.emission_energy_multiplier = glow_energy
			mesh.material_override = material
	pose_preview_idle()


func _is_at_own_base() -> bool:
	var base_z := BASE_POSITION_Z if team == 0 else -BASE_POSITION_Z
	return Vector2(global_position.x, global_position.z - base_z).length() <= BASE_REGEN_RADIUS


func _is_under_base_shield() -> bool:
	var base_z := BASE_POSITION_Z if team == 0 else -BASE_POSITION_Z
	return Vector2(global_position.x, global_position.z - base_z).length() <= BASE_SHIELD_RADIUS


## Mirrors the server's underBaseShield() for any node (a remote puppet, a bot):
## a defender standing on their own base cannot be damaged, so an intent aimed
## there only comes back as `base_shield`.
func _node_under_base_shield(node: Node3D) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	# The shell and other non-hero bodies have no team. Reading .team there
	# returned null and int(null) raised a SCRIPT ERROR on every target probe.
	var team_value: Variant = node.get("team")
	if team_value == null:
		return false
	var node_team := int(team_value)
	var base_z := BASE_POSITION_Z if node_team == 0 else -BASE_POSITION_Z
	var pos := node.global_position
	return Vector2(pos.x, pos.z - base_z).length() <= BASE_SHIELD_RADIUS


## True when attacking this node can only waste a packet right now: under its
## base shield, or inside the local ignore window after a refusal.
func _blocked_attack_node(node: Node3D) -> bool:
	if node == null or not is_instance_valid(node):
		return true
	if _node_under_base_shield(node):
		return true
	return NetworkManager.attack_target_ignored(_node_network_id(node))


## Nearest enemy the server will actually accept: local bodies first, then the
## remote puppets, with the same shield/refusal filter.
func _nearest_attackable(from: Vector3, radius: float, include_network := true) -> Node3D:
	if game == null:
		return null
	var best: HeroUnit = null
	var best_d := radius
	for candidate in game.enemies_of(team, self):
		var enemy := candidate as HeroUnit
		if enemy == null or _blocked_attack_node(enemy):
			continue
		var d := from.distance_to(enemy.global_position)
		if d < best_d:
			best_d = d
			best = enemy
	if best != null:
		return best
	if include_network and game.has_method("network_nearest_enemy"):
		return game.call("network_nearest_enemy", from, team, radius, Callable(self, "_blocked_attack_node"))
	return null


func _update_shop_proximity(_delta: float) -> void:
	if not is_player or afk_active or game == null:
		return
	if dead or game.state != "live":
		game.set_shop_open(false)
		return
	var near_shop: bool = bool(game.call("is_hero_near_shop", self))
	if near_shop != in_shop_zone:
		set_shop_zone_presence(near_shop)
	if not in_shop_zone:
		game.set_shop_open(false)
		return
	if bool(game.get("tutorial_mode")):
		var tutorial_controller := game.get("tutorial_controller") as Node
		if tutorial_controller == null or String(tutorial_controller.get("stage")) != "buy_item":
			game.set_shop_open(false)
			return
	if shop_manual_dismissed:
		game.set_shop_open(false)
		return
	game.set_shop_open(seconds_since_damage >= 5.0)


func set_shop_zone_presence(inside: bool) -> void:
	if inside and not in_shop_zone:
		shop_manual_dismissed = false
	elif not inside:
		shop_manual_dismissed = false
	in_shop_zone = inside
	if inside:
		return
	if is_player and game != null:
		game.set_shop_open(false)


func dismiss_shop() -> void:
	shop_manual_dismissed = true
	if is_player and game != null:
		game.set_shop_open(false)


## One colour source for the nickname and its HP bar: self/ally green, enemy red.
func _name_tag_color() -> Color:
	if name_is_player:
		return NAME_COLOR_SELF
	var local_team := -1
	if game != null and is_instance_valid(game) and game.player != null and is_instance_valid(game.player):
		local_team = int(game.player.team)
	if local_team < 0 or team == local_team:
		return NAME_COLOR_ALLY
	return NAME_COLOR_ENEMY


## Pushes the current health and team colour into the 2D bar that lives inside
## the screen-space nickname. Safe no-op for a bare Label.
func _refresh_name_health_bar() -> void:
	if name_label == null or not is_instance_valid(name_label):
		return
	if not name_label.has_method("set_health"):
		return
	var displayed_max := maxi(1, roundi(max_health))
	var displayed_health := clampi(roundi(health), 0, displayed_max)
	var hp_ratio := float(displayed_health) / float(displayed_max)
	name_label.call("set_health", hp_ratio, _name_tag_color())
	# The bar is a child of the nickname: it is drawn exactly while the name is
	# drawn (bush stealth, fog, distance, preview), and only a dead hero loses it.
	name_label.call("set_health_visible", name_label.visible and not dead)


func _update_name_color() -> void:
	var text_color := _name_tag_color()
	if name_label != null and is_instance_valid(name_label):
		# Red enemy names and green ally names, both with a black outline.
		if name_label.get_theme_color("font_color") != text_color:
			name_label.add_theme_color_override("font_color", text_color)
	if health_fill != null and is_instance_valid(health_fill):
		var fill_mat := health_fill.material_override as ShaderMaterial
		if fill_mat != null:
			# The hidden 3D quad mirrors the same colour, so anything that still
			# inspects it sees the team, not a stale green.
			if fill_mat.get_shader_parameter("fill_color") != text_color:
				fill_mat.set_shader_parameter("fill_color", text_color)
	_refresh_name_health_bar()


func _update_name_visibility() -> void:
	_update_name_color()
	_refresh_name_text()
	if preview_mode:
		if name_label != null and is_instance_valid(name_label):
			name_label.visible = false
		if name_plate != null:
			name_plate.visible = false
		_refresh_name_health_bar()
		return
	if name_label == null or not is_instance_valid(name_label) or game == null or not is_instance_valid(game):
		return
	if is_player:
		name_label.visible = true
		if name_plate != null:
			name_plate.visible = true
		_refresh_name_health_bar()
		return
	var player_team := -1
	if game.player != null and is_instance_valid(game.player):
		player_team = int(game.player.team)
	if team == player_team:
		# Ник союзника тоже прячется в кустах, как точка на миникарте:
		# свой ник игрока виден всегда (ветка is_player выше).
		var show_ally_name := not _is_bush_stealthed()
		name_label.visible = show_ally_name
		if name_plate != null:
			name_plate.visible = show_ally_name
		if blessing_rune != null and is_instance_valid(blessing_rune):
			blessing_rune.visible = true
		_refresh_name_health_bar()
		return
	# враг: скрываем ник и баф в тумане и в кустах
	var visible_to_enemy := not _is_bush_stealthed()
	if visible_to_enemy:
		var nearest := 9999.0
		for other in game.heroes:
			if other == null or not is_instance_valid(other) or other.is_queued_for_deletion() or other.team != player_team or other.dead:
				continue
			nearest = minf(nearest, global_position.distance_to(other.global_position))
		# Same 10 m as the body (game.gd FOG_VIEW_RADIUS): nickname and HP bar
		# appear only where the enemy itself appears.
		visible_to_enemy = nearest <= 10.0
	name_label.visible = visible_to_enemy
	if name_plate != null:
		name_plate.visible = visible_to_enemy
	if blessing_rune != null and is_instance_valid(blessing_rune):
		blessing_rune.visible = visible_to_enemy
	_refresh_name_health_bar()


func _refresh_bush_visibility() -> void:
	var hidden_now := _is_bush_stealthed()
	if hidden_now == bush_visual_hidden:
		return
	bush_visual_hidden = hidden_now
	var stack: Array[Node] = []
	if visual != null:
		stack.append(visual)
	while not stack.is_empty():
		var current: Node = stack.pop_back()
		if current is GeometryInstance3D:
			(current as GeometryInstance3D).transparency = 0.5 if hidden_now else 0.0
		for child in current.get_children():
			stack.append(child)
	if health_label != null:
		health_label.visible = _health_bar_visible()
	if health_back != null:
		health_back.visible = false
	if health_fill != null and health_fill != health_back:
		health_fill.visible = false
	_refresh_name_health_bar()


func _health_bar_visible() -> bool:
	return not preview_mode and not dead and not occluded_from_player


func is_hidden_from(observer: HeroUnit) -> bool:
	if carrying:
		# The shard carrier is the match objective: always visible.
		return false
	if not _is_bush_stealthed() or observer == null or observer.team == team:
		return false
	for zone in bush_zones:
		if observer.bush_zones.has(zone):
			return false
	return true


func set_occluded_from_player(occluded: bool) -> void:
	if occluded_from_player == occluded:
		return
	occluded_from_player = occluded
	if visual != null:
		# Fog must not cut a death that is still playing: the body stays on
		# screen until the Death_A clip and its hold are over, and a hero who
		# died out of sight stays out of sight.
		var show_death := death_anim_active and death_body_visible
		visual.visible = (not dead or show_death) and not occluded_from_player
	_update_health_display()


func is_within_view_distance(observer: HeroUnit, view_radius: float) -> bool:
	if observer == null or not is_instance_valid(observer):
		return false
	var offset := Vector2(global_position.x - observer.global_position.x, global_position.z - observer.global_position.z)
	return offset.length_squared() <= view_radius * view_radius


func is_visible_to_player(_observer: HeroUnit) -> bool:
	return not dead and not occluded_from_player

func _update_health_display() -> void:
	var displayed_max := maxi(1, roundi(max_health))
	var displayed_health := clampi(roundi(health), 0, displayed_max)
	var hp_ratio := float(displayed_health) / float(displayed_max)
	if health_label != null:
		health_label.text = ""
		health_label.visible = false
	# Legacy 3D quad: the node stays alive for lobby.gd and old probes but is
	# never drawn; the visible bar is the 2D one inside the nickname.
	if health_back != null:
		HEALTH_BAR_3D.set_fill(health_back, hp_ratio)
		health_back.visible = false
	if health_fill != null and health_fill != health_back:
		health_fill.visible = false
	_refresh_name_health_bar()




func apply_network_damage(amount: float, show_number := true, is_crit := false) -> bool:
	if dead:
		return false
	if amount > 0.0 and spawn_protection > 0.0 and _is_at_own_base():
		return false
	if is_player and amount > 0.0:
		Haptics.vibrate(50)
	health = clampf(health - maxf(amount, 0.0), 0.0, max_health)
	seconds_since_damage = 0.0
	base_stand_timer = 0.0
	_break_bush_stealth()
	_update_health_display()
	if is_player and game != null and game.hud != null:
		game.hud.call("flash_damage", clampf(0.22 + maxf(amount, 0.0) / 260.0, 0.22, 0.6))
	if show_number and game != null and game.has_method("damage_number"):
		game.call("damage_number", global_position + Vector3(0.0, 2.0, 0.0), amount, team, false, is_crit)
	if health <= 0.0:
		_die()
		return true
	return false


func apply_network_heal(amount: float) -> void:
	if dead:
		return
	health = clampf(health + maxf(amount, 0.0), 0.0, max_health)
	_update_health_display()
	if game != null and game.has_method("heal_number"):
		game.call("heal_number", global_position + Vector3(0.0, 2.2, 0.0), amount)


func apply_network_sync(hp: float, max_hp: float, alive: bool) -> void:
	# Authoritative correction from the server. Fixes the case where a damage
	# or death packet was dropped: the player kept running while the server
	# already considered them dead, so every attack was rejected.
	if not is_player:
		return
	last_server_hp = hp
	if max_hp > 0.0:
		max_health = max_hp
	if not alive:
		if not dead:
			health = 0.0
			_update_health_display()
			_die()
		return
	if dead:
		# A 1 Hz sync that was already in flight when the death packet landed
		# still says alive=true. Respawning on it cut Death_A on its first
		# frame (the hero stood at the base while the server had them dead),
		# so a fresh death ignores the alive flag for one sync period.
		if Time.get_ticks_msec() - dead_since_msec < DEATH_SYNC_LOCK_MSEC:
			return
		_respawn()
	# The server owns HP in network play. Apply the value in both directions:
	# a higher value means local regen lagged behind, a lower one means a
	# damage packet was not displayed yet. Never keep a local HP that the
	# server does not know about.
	var server_hp := clampf(hp, 0.0, max_health)
	if not is_equal_approx(server_hp, health):
		health = server_hp
		_update_health_display()


func _spawn_damage_number(amount: float, source: Node) -> void:
	if game == null or not is_instance_valid(game):
		return
	var label := Label3D.new()
	label.text = str(int(round(amount)))
	label.font_size = 64
	label.pixel_size = 0.0055
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.outline_size = 8
	label.outline_modulate = Color(0.0, 0.0, 0.0, 0.85)
	label.modulate = Color(1.0, 0.86, 0.42) if source is HeroUnit else Color(0.82, 0.92, 1.0)
	label.position = global_position + Vector3(randf_range(-0.35, 0.35), 2.1, randf_range(-0.35, 0.35))
	game.add_child(label)
	var tween := label.create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "position:y", label.position.y + 1.3, 0.8)
	tween.tween_property(label, "modulate:a", 0.0, 0.8).set_delay(0.3)
	tween.chain().tween_callback(label.queue_free)


func take_damage(amount: float, source: Node = null, damage_type: String = "physical", _skill: String = "", is_crit := false) -> void:
	if CombatProfiler.enabled:
		CombatProfiler.mark("hit", "%s -> %s %.0f" % [str(source.name) if source != null else "?", display_name, amount])
	if dead:
		return
	if amount > 0.0 and spawn_protection > 0.0 and _is_at_own_base():
		return
	if _is_under_base_shield():
		# The server's base shield is absolute. Checking it before the network
		# branches is what stops the client from sending an intent per hit at a
		# defender standing at their base (every one came back base_shield).
		return
	if is_player and game != null and bool(game.get("network_play")) and source is HeroUnit:
		var network_source := source as HeroUnit
		# A host-simulated bot hitting the host player must go through the
		# server. Applying it locally left the server at full HP, so the
		# other player saw the host as immortal after every bot fight.
		if not network_source.is_player and int(network_source.network_id) < 0:
			var network_skill := _skill if not _skill.is_empty() else "auto"
			var intent_damage := amount * HERO_OUTGOING_DAMAGE_MULTIPLIER
			NetworkManager.send_attack_intent(NetworkManager.local_peer_id, network_skill, int(network_source.network_id), intent_damage, is_crit)
			return
	if game != null and bool(game.get("network_play")) and NetworkManager.server_protocol >= 2 and not is_player and int(network_id) < 0:
		# The host moves the bot, but the server owns its HP. Every local hit
		# becomes an intent; the server applies it and broadcasts the result.
		if source is HeroUnit:
			var source_hero := source as HeroUnit
			var source_id := int(source_hero.network_id)
			if source_id == 0 and source_hero.is_player:
				source_id = NetworkManager.local_peer_id
			if source_id != 0:
				var source_skill := _skill if not _skill.is_empty() else "auto"
				var intent_damage := amount * HERO_OUTGOING_DAMAGE_MULTIPLIER
				NetworkManager.send_attack_intent(network_id, source_skill, source_id, intent_damage, is_crit)
				return
		NetworkManager.send_bot_damage(network_id, amount)
		return
	if game != null and bool(game.get("tutorial_mode")):
		var tutorial_ally: bool = not is_player and game.player != null and is_instance_valid(game.player) and team == game.player.team
		if is_player or tutorial_ally:
			if amount <= 0.0:
				return
			# Tutorial rule: every hit costs exactly 10 HP, but neither the
			# player nor an ally can die. HP floors at 1 and the HUD shows the
			# real value; healing at the base and from items still works.
			health = maxf(1.0, health - 10.0)
			seconds_since_damage = 0.0
			base_stand_timer = 0.0
			_update_health_display()
			if is_player:
				Haptics.vibrate(50)
				if game.hud != null:
					game.hud.call("flash_damage", 0.3)
			if game.has_method("damage_number"):
				game.damage_number(global_position + Vector3(0.0, 2.0, 0.0), 10.0, team, false, false)
			if source is HeroUnit:
				(source as HeroUnit).on_damage_dealt(10.0)
			return
		if tutorial_dummy:
			var dummy_source_multiplier := HERO_OUTGOING_DAMAGE_MULTIPLIER if source is HeroUnit else 1.0
			health = maxf(1.0, health - maxf(amount, 0.0) * dummy_source_multiplier)
			_update_health_display()
			return
	if amount > 0.0:
		seconds_since_damage = 0.0
		base_stand_timer = 0.0
		_break_bush_stealth()
		if is_player and game != null:
			shop_manual_dismissed = false
			game.set_shop_open(false)
	var reduction := damage_reduction if damage_type == "physical" else 0.0
	var source_multiplier := HERO_OUTGOING_DAMAGE_MULTIPLIER if source is HeroUnit else 1.0
	var final_damage := maxf(amount, 0.0) * source_multiplier * (1.0 - reduction)
	if is_player and final_damage > 0.0:
		Haptics.vibrate(50)
	var applied_damage := minf(final_damage, health)
	health = clampf(health - final_damage, 0.0, max_health)
	_update_health_display()
	if applied_damage >= 1.0:
		# One number per hit; the old extra label doubled every damage popup.
		if is_player and game != null and game.hud != null:
			game.hud.call("flash_damage", clampf(0.22 + applied_damage / 260.0, 0.22, 0.6))
	if game != null and game.has_method("record_hero_damage"):
		game.record_hero_damage(self, source, applied_damage, health <= 0.0)
	if game != null and game.has_method("damage_number"):
		var show_number: bool = game.player == null or source == game.player or self == game.player
		if show_number:
			game.damage_number(global_position + Vector3(0.0, 2.0, 0.0), applied_damage, team, false, is_crit)
	if source is HeroUnit:
		var source_hero := source as HeroUnit
		if applied_damage > 0.0:
			source_hero._play_class_hit_sfx()
		(source as HeroUnit).on_damage_dealt(applied_damage)
	if health <= 0.0:
		_die()


func heal(amount: float) -> void:
	if dead:
		return
	if is_player and game != null and bool(game.get("network_play")) and NetworkManager.server_protocol >= 4:
		# Self-heal is server-owned: send it and let the echo apply the HP.
		NetworkManager.send_heal(NetworkManager.local_peer_id, amount)
		return
	if game != null and bool(game.get("network_play")) and NetworkManager.server_protocol >= 2 and not is_player and int(network_id) < 0:
		NetworkManager.send_heal(network_id, amount)
		return
	health = clampf(health + maxf(amount, 0.0), 0.0, max_health)
	_update_health_display()
	if game != null and game.has_method("heal_number"):
		game.heal_number(global_position + Vector3(0.0, 2.2, 0.0), amount)
	if is_player and game != null and bool(game.get("network_play")):
		NetworkManager.send_stats(max_health, health, attack_damage)


func on_damage_dealt(amount: float) -> void:
	if amount > 0.0 and lifesteal_fraction > 0.0:
		heal(amount * lifesteal_fraction)


func apply_shop_item(item_id: String) -> bool:
	match item_id:
		"life_amulet":
			max_health += 150.0
			health = minf(max_health, health + 150.0)
		"revival_talisman":
			bonus_regen_per_second += 10.0
		"titan_shell":
			damage_reduction = minf(0.85, damage_reduction + 0.15)
		"power_glove":
			attack_damage += 25.0
		"vampire_fang":
			lifesteal_fraction += 0.15
		"agility_mark":
			attack_speed_multiplier *= 1.2
		"wind_boots":
			move_speed *= 1.15
		"hourglass":
			cooldown_reduction = minf(0.85, cooldown_reduction + 0.15)
		"cleansing_charm":
			stun_duration_reduction = minf(0.85, stun_duration_reduction + 0.2)
		_:
			return false
	_update_health_display()
	if is_player and game != null and bool(game.get("network_play")):
		NetworkManager.send_stats(max_health, health, attack_damage)
	return true


func stun(duration: float) -> void:
	if dead:
		return
	stun_timer = maxf(stun_timer, maxf(0.0, duration) * (1.0 - stun_duration_reduction))


func apply_slow(factor: float, duration: float) -> void:
	if dead or duration <= 0.0:
		return
	if slow_timer <= 0.0 or factor >= slow_factor:
		slow_factor = clampf(factor, 0.0, 0.8)
	slow_timer = maxf(slow_timer, duration)


func _die() -> void:
	dead = true
	if is_player:
		Haptics.vibrate(200)
	lightning_storm_timer = 0.0
	lightning_storm_tick_timer = 0.0
	if lightning_storm_ring != null:
		lightning_storm_ring.visible = false
	crit_cast_timer = 0.0
	crit_cast_target = null
	_stop_crit_cast_visuals()
	var tutorial_one_shot := game != null and bool(game.get("tutorial_mode")) and not is_player
	if tutorial_one_shot:
		# Tutorial bots spawn once per stage: no respawn timer, no new body.
		respawn_timer = 1.0e9
	else:
		respawn_timer = game.respawn_delay_for(self) if game != null and game.has_method("respawn_delay_for") else 8.0
	velocity = Vector3.ZERO
	carrying = false
	stun_timer = 0.0
	slow_timer = 0.0
	slow_factor = 0.0
	set_collision_layer_value(1, false)
	set_collision_mask_value(1, false)
	death_anim_active = true
	death_body_visible = visual != null and visual.visible
	dead_since_msec = Time.get_ticks_msec()
	_play_anim("death", true)
	print("[DEATH] player=%d anim=%s t=%.3f" % [
		_death_peer_id(), _death_anim_name(), Time.get_ticks_msec() / 1000.0])
	_hide_after_death()
	if health_label != null:
		health_label.visible = false
	if afk_label != null:
		afk_label.visible = false
	bush_zones.clear()
	in_bush = false
	set_shop_zone_presence(false)
	_refresh_bush_visibility()
	# Dead: the 2D bar inside the nickname hides, the hidden 3D node stays hidden.
	_update_health_display()
	if game != null:
		game.on_hero_died(self)
	hero_died.emit(self)
	if tutorial_one_shot:
		if game != null and game.has_method("remove_tutorial_bot"):
			game.remove_tutorial_bot(self)
		await get_tree().create_timer(0.8).timeout
		if is_inside_tree():
			queue_free()


## Peer id used by the [DEATH] log. Bots carry a negative server id, the local
## hero has 0, so network play logs the real peer id instead of "player=0".
func _death_peer_id() -> int:
	if network_id != 0:
		return network_id
	if is_player and game != null and bool(game.get("network_play")):
		return NetworkManager.local_peer_id
	return 0


## Clip actually handed to the AnimationPlayer ("" when the rig has none).
func _death_anim_name() -> String:
	if anim_player == null:
		return ""
	return String(anim_player.current_animation)


func _hide_after_death() -> void:
	var clip_length := 0.0
	if anim_player != null and anim_player.current_animation != "":
		clip_length = maxf(anim_player.current_animation_length, 0.8)
	# A rig without Death_A keeps the old 3 s window (2.0 + the hold).
	var delay := (clip_length if clip_length > 0.0 else 2.0) + DEATH_POSE_HOLD_SECONDS
	await get_tree().create_timer(delay).timeout
	if not is_inside_tree():
		return
	death_anim_active = false
	# A respawn that already happened (or a tutorial bot freed above) owns the
	# body now: never hide a living hero.
	if dead and visual != null and is_instance_valid(visual):
		visual.visible = false


func _respawn() -> void:
	dead = false
	death_anim_active = false
	health = max_health
	seconds_since_damage = 0.0
	base_stand_timer = 0.0
	base_heal_tick = 0.0
	spawn_protection = 5.0
	# The server needs up to 1.5 s to accept the host's "alive" bot state.
	# During that window its old alive=false snapshots used to kill the bot
	# again, producing an endless respawn/die loop at the base.
	network_respawn_grace = 2.0
	_update_health_display()
	global_position = _base_spawn_position() + Vector3(0.0, 0.76, 0.0)
	velocity = Vector3.ZERO
	set_collision_layer_value(1, true)
	set_collision_mask_value(1, true)
	visual.visible = not occluded_from_player
	current_anim = ""
	# _update_health_display() above already turned the 2D nickname bar back on
	# (dead is false now); the hidden 3D quad must never be shown again.
	if health_label != null:
		health_label.visible = _health_bar_visible()
	if afk_label != null:
		afk_label.visible = afk_active
	if game != null:
		game.on_hero_respawned(self)


## Target for a projectile ability. The cast is refused without it instead of
## burning the cooldown on a projectile that can never be fired.
func _projectile_ability_target(ability_type: String) -> Node3D:
	if game == null:
		return null
	var radius := 14.0 if ability_type == "stun_shot" else 10.0
	var from := global_position
	if ability_type == "root":
		from = global_position + Vector3(0.0, 1.2, 0.0)
	var target: Node3D = _nearest_attackable(from, radius)
	return target


## Short, non-blocking reason for a press that cannot work. The old code was
## silent, which read as "the skill is broken" instead of "there is no target".
func _announce_cast_problem(text: String) -> void:
	if game != null and game.has_method("announce"):
		game.call("announce", text, Color(1.0, 0.72, 0.35), 0.9)


## One line per player cast attempt. The field log has to answer "почему стан
## не сработал с первого раза" without a debugger attached.
func _log_cast(skill: String, target_id: int, denied: String, index: int) -> void:
	var local_cd := -1.0
	if index >= 0 and index < ability_cds.size():
		local_cd = ability_cds[index]
	print("[CAST] skill=%s target=%d denied=%s local_cd=%.2f" % [skill, target_id, denied, local_cd])


func _node_network_id(node: Node) -> int:
	if node == null or not is_instance_valid(node):
		return 0
	if node is HeroUnit:
		return int((node as HeroUnit).network_id)
	if "peer_id" in node:
		return int(node.get("peer_id"))
	return 0


## Ability index for the skill name the server reports. A stun shot lands as
## "stun" (the projectile's effect type), the fairy ult as "fairy_ult".
func ability_index_for_skill(skill: String) -> int:
	var key := skill.to_lower()
	for index in range(3):
		var ability_type := String(CLASS_DATA[hero_class]["abilities"][index]["type"])
		match ability_type:
			"stun_shot":
				if key == "stun" or key == "stun_shot":
					return index
			"golden_blessing":
				if key == "fairy_ult" or key == "golden_blessing":
					return index
			_:
				if key == ability_type:
					return index
	return -1


func cooldown_for_skill(skill: String) -> float:
	var index := ability_index_for_skill(skill)
	if index < 0:
		return -1.0
	return ability_cds[index]


## How much later than the press the server's confirmed hit can arrive: cast
## channel + projectile flight (26 m/s) + packet round trip. The client waits
## that long on top of the cooldown instead of coming back early and being
## refused.
func _network_cd_guard(ability_type: String) -> float:
	match ability_type:
		"crit_shot":
			return 1.6
		"stun_shot", "root":
			return 0.8
		"shadow_assassin":
			return 0.4
		_:
			return 0.3


func is_multi_target_intent_skill(skill: String) -> bool:
	return MULTI_TARGET_INTENT_SKILLS.has(skill.to_lower())


## The server refused the hit, so it never recorded the cooldown: clear the
## local one or the next press does nothing for the full 12 s.
func refund_ability_cooldown(skill: String) -> bool:
	var index := ability_index_for_skill(skill)
	if index < 0 or is_multi_target_intent_skill(skill):
		return false
	ability_cds[index] = 0.0
	return true


## The server genuinely is still cooling down: do not refund, just make sure the
## local button waits at least as long as the server does.
func resync_ability_cooldown(skill: String, seconds: float) -> void:
	var index := ability_index_for_skill(skill)
	if index < 0 or seconds <= 0.0:
		return
	ability_cds[index] = maxf(ability_cds[index], seconds)


func use_ability(index: int, manual := true) -> bool:
	if CombatProfiler.enabled:
		CombatProfiler.mark("ability", "%s %d" % [display_name, index])
	if is_player and manual:
		notify_player_input()
	if index < 0 or index >= 3:
		return false
	if dead or stun_timer > 0.0 or lightning_storm_timer > 0.0:
		if is_player and manual:
			_log_cast(String(CLASS_DATA[hero_class]["abilities"][index]["type"]), 0, "stunned" if stun_timer > 0.0 else "dead", index)
		return false
	if ability_cds[index] > 0.0:
		if is_player and manual:
			_log_cast(String(CLASS_DATA[hero_class]["abilities"][index]["type"]), 0, "local_cooldown", index)
		return false
	if crit_cast_timer > 0.0:
		if is_player and manual:
			_log_cast(String(CLASS_DATA[hero_class]["abilities"][index]["type"]), 0, "channeling", index)
		return false
	if game == null:
		return false
	if bool(game.get("tutorial_mode")) and is_player:
		var tutorial_controller := game.get("tutorial_controller") as Node
		if tutorial_controller == null or not bool(tutorial_controller.call("can_use_ability", index)):
			_log_cast(String(CLASS_DATA[hero_class]["abilities"][index]["type"]), 0, "tutorial_stage", index)
			return false
	var data: Dictionary = CLASS_DATA[hero_class]["abilities"][index]
	var ability_type := String(data["type"])
	# A projectile skill with nothing in range used to spend the whole 12 s
	# cooldown and play only a burst at the caster: the first press vanished
	# silently and every next press was refused. Resolve the target first and
	# refuse the cast instead of burning it.
	var cast_target: Node3D = null
	if ability_type == "stun_shot" or ability_type == "root":
		cast_target = _projectile_ability_target(ability_type)
		if cast_target == null:
			if is_player and manual:
				_announce_cast_problem("Нет цели в радиусе")
				_log_cast(ability_type, 0, "no_target", index)
			return false
	if _is_offensive_ability(ability_type):
		_break_bush_stealth()
	var bot_cooldown_multiplier := _bot_ability_cooldown_multiplier()
	ability_cds[index] = float(data["cd"]) * (1.0 - cooldown_reduction) * bot_cooldown_multiplier
	if is_player and manual and bool(game.get("network_play")):
		# The server starts the ability cooldown when the confirmed hit lands,
		# the client when the button is pressed. Without this guard the button
		# came back ~0.5 s before the server accepted the skill again, so the
		# press right at the end of the cooldown was refused as "cooldown".
		ability_cds[index] += _network_cd_guard(ability_type)
	cast_flash = 0.35
	_play_anim("cast")
	var color: Color = CLASS_DATA[hero_class]["color"]
	var origin := global_position
	match ability_type:
		"shadow_assassin":
			var target: Node3D = game.nearest_enemy(origin, team, 8.0, self)
			if not is_player:
				# A bot must not blink onto a defender standing under its own
				# base shield: the damage is refused and the bot is left inside
				# the dome, which reads as "bots camp the respawn".
				target = _nearest_attackable(origin, 8.0, false)
			if target == null and is_player and game.has_method("network_nearest_enemy"):
				target = game.call("network_nearest_enemy", origin, team, 8.0)
			if target == null:
				ability_cds[index] = 0.0
				if is_player and manual:
					_announce_cast_problem("Нет цели в радиусе")
					_log_cast(ability_type, 0, "no_target", index)
				return false
			var offset := global_position - target.global_position
			offset.y = 0.0
			if offset.length_squared() < 0.001:
				offset = -_facing_direction()
			global_position = game.clamp_to_arena(target.global_position + offset.normalized() * 1.2)
			if not is_player:
				# The landing point may still clip the enemy dome. Step back
				# outside it so the follow-up swings are not all refused.
				_push_out_of_enemy_base()
			var hit_position := global_position
			target.take_damage(roll_direct_damage(attack_damage * get_blessing_damage_multiplier()), self, "physical", "shadow_assassin")
			if target.has_method("stun"):
				target.stun(1.0)
			spawn_ability_vfx(0, target.global_position)
			game.dash_fx(origin, hit_position, color, self)
			_damage_shell_in_radius(hit_position, 3.0, attack_damage)
		"crit_shot":
			var crit_target := _crit_shot_target()
			if crit_target == null:
				ability_cds[index] = 0.0
				if is_player and manual:
					_announce_cast_problem("Нет цели в радиусе")
					_log_cast(ability_type, 0, "no_target", index)
				return false
			crit_cast_target = crit_target
			crit_cast_timer = FAIRY_CRIT_CAST_TIME
			velocity.x = 0.0
			velocity.z = 0.0
			_begin_crit_cast_visuals()
			game.burst(origin + Vector3(0.0, 1.2, 0.0), CRIT_CAST_COLOR, 12, self)
		"crit_buff":
			crit_buff = true
			crit_buff_timer = 3.0
			crit_buff_multiplier = 3.0 if hero_class == Cls.FAIRY else 2.0
			_set_crit_buff_ring(true)
			spawn_ability_vfx(1, origin + Vector3(0.0, 0.4, 0.0))
			game.burst(origin, color, 16, self)
		"fear_ult":
			_play_combat_sfx("ultimate", WARRIOR_ULT_SOUND, -7.0)
			spawn_ability_vfx(2, origin)
			for enemy in game.enemies_in_radius(origin, WARRIOR_ULT_RADIUS, team, self):
				enemy.take_damage(roll_direct_damage(_outgoing_damage(60.0) * get_blessing_damage_multiplier()), self, "magic")
				enemy.stun(1.5)
			if is_player and game.has_method("network_enemies_in_radius"):
				for remote_enemy in game.call("network_enemies_in_radius", origin, WARRIOR_ULT_RADIUS, team):
					if remote_enemy == null or not is_instance_valid(remote_enemy):
						continue
					remote_enemy.take_damage(roll_direct_damage(_outgoing_damage(60.0) * get_blessing_damage_multiplier()), self, "magic", "fear_ult")
					if remote_enemy.has_method("stun"):
						remote_enemy.stun(1.5)
			game.fear_pulse_fx(origin, WARRIOR_ULT_RADIUS, color, self)
			game.earthquake_fx(origin, WARRIOR_ULT_RADIUS, 1.5, self)
			_damage_shell_in_radius(origin, WARRIOR_ULT_RADIUS, 60.0)
		"root":
			var proj_pos := origin + Vector3(0.0, 1.2, 0.0)
			if cast_target != null:
				game.spawn_projectile(proj_pos, cast_target, roll_direct_damage(_outgoing_damage(20.0) * get_blessing_damage_multiplier()), color, self, 2.0, "magic", "root")
			game.burst(proj_pos, color, 14, self)
		"heal":
			spawn_ability_vfx(1, origin)
			game.heal_area(origin, 10.0, float(randi_range(100, 300)), team, 6, self)
			game.burst(origin, Color(0.65, 1.0, 0.75), 18, self)
		"ult_lightning_storm":
			lightning_storm_timer = MAGE_STORM_DURATION
			lightning_storm_tick_timer = 1.0
			velocity = Vector3.ZERO
			_set_lightning_storm_ring(true)
			game.burst(origin, Color(0.35, 0.78, 1.0), 28, self)
		"stun_shot":
			if cast_target != null:
				game.spawn_projectile(origin + Vector3(0.0, 1.3, 0.0), cast_target, roll_direct_damage(_outgoing_damage(40.0) * get_blessing_damage_multiplier()), color, self, 1.5, "physical", "stun")
			game.burst(origin, color, 10, self)
		"golden_blessing":
			game.bless_team(team, float(data["cd"]), self)
			game.golden_blessing_fx(origin, team, self)
			for enemy in game.enemies_in_radius(origin, FAIRY_ULT_RADIUS, team, self):
				enemy.take_damage(roll_direct_damage(_outgoing_damage(FAIRY_ULT_DAMAGE) * get_blessing_damage_multiplier()), self, "magic", "fairy_ult")
				enemy.apply_slow(FAIRY_ULT_SLOW, FAIRY_ULT_SLOW_DURATION)
			if is_player and game.has_method("network_enemies_in_radius"):
				for remote_enemy in game.call("network_enemies_in_radius", origin, FAIRY_ULT_RADIUS, team):
					if remote_enemy == null or not is_instance_valid(remote_enemy):
						continue
					remote_enemy.take_damage(roll_direct_damage(_outgoing_damage(FAIRY_ULT_DAMAGE) * get_blessing_damage_multiplier()), self, "magic", "fairy_ult")
					if remote_enemy.has_method("apply_slow"):
						remote_enemy.apply_slow(FAIRY_ULT_SLOW, FAIRY_ULT_SLOW_DURATION)
			game.fairy_ult_burst_fx(origin, FAIRY_ULT_RADIUS, color, self)
			_damage_shell_in_radius(origin, FAIRY_ULT_RADIUS, FAIRY_ULT_DAMAGE)
	if is_player and manual:
		_play_ability_sfx(index)
	if is_player and manual and game != null and bool(game.get("network_play")):
		NetworkManager.send_attack(ability_type)
	elif not is_player and network_id < 0 and game != null and bool(game.get("network_play")) and bool(game.get("network_host")):
		# The host simulates the bots; a guest needs a packet to replay the
		# cast (heal / golden_blessing / crit_buff / crit_shot). Negative
		# source id: the bot's network id. Guests never send for enemy bots.
		NetworkManager.send_attack(ability_type, 0, network_id)
	if is_player and manual:
		_log_cast(ability_type, _node_network_id(cast_target), "none", index)
	if bool(game.get("tutorial_mode")) and is_player:
		var tutorial_controller := game.get("tutorial_controller") as Node
		if tutorial_controller != null:
			tutorial_controller.call("on_ability_used", index)
	return true


func _set_lightning_storm_ring(active: bool) -> void:
	if active and _tutorial_fx_suppressed():
		if lightning_storm_ring != null and is_instance_valid(lightning_storm_ring):
			lightning_storm_ring.visible = false
		return
	if lightning_storm_ring == null:
		lightning_storm_ring = FxUtils.soft_ground_glow(MAGE_STORM_RADIUS * 2.0, Color(0.35, 0.8, 1.0, 0.75), 0.9, 0.55, 0.35)
		lightning_storm_ring.name = "LightningStormRange"
		lightning_storm_ring.position.y = 0.06
		add_child(lightning_storm_ring)
	lightning_storm_ring.visible = active


func _set_crit_buff_ring(active: bool) -> void:
	if _tutorial_fx_suppressed():
		if crit_buff_ring != null and is_instance_valid(crit_buff_ring):
			crit_buff_ring.visible = false
		return
	if crit_buff_ring == null:
		var ring_color := Color(1.0, 0.28, 0.2) if hero_class == Cls.WARRIOR else Color(0.72, 1.0, 0.35)
		crit_buff_ring = FxUtils.soft_ground_glow(1.9, Color(ring_color.r, ring_color.g, ring_color.b, 0.9), 0.0, 0.5)
		crit_buff_ring.name = "CriticalBuffRing"
		crit_buff_ring.position.y = GROUND_Y_OFFSET
		visual.add_child(crit_buff_ring)
	crit_buff_ring.visible = active


func _damage_shell_in_radius(center: Vector3, radius: float, amount: float) -> void:
	if game == null:
		return
	var target := game.shell as SkyShell
	if target == null or not is_instance_valid(target) or not target.alive:
		return
	if target.global_position.distance_to(center) > radius:
		return
	target.take_damage(roll_direct_damage(amount * get_blessing_damage_multiplier()), self)


func _crit_shot_target() -> Node3D:
	if game == null:
		return null
	var enemy: Node3D = _nearest_attackable(global_position, attack_range, is_player)
	if enemy != null:
		return enemy
	var shell_target: SkyShell = game.shell
	if shell_target != null and is_instance_valid(shell_target) and shell_target.alive:
		if global_position.distance_to(shell_target.global_position) <= attack_range:
			return shell_target
	return null


func _aim_crit_cast(delta: float) -> void:
	if crit_cast_target == null or not is_instance_valid(crit_cast_target):
		crit_cast_target = _crit_shot_target()
	if crit_cast_target == null:
		return
	var aim := crit_cast_target.global_position - global_position
	aim.y = 0.0
	if aim.length_squared() > 0.001:
		_face(aim.normalized(), delta)


func _begin_crit_cast_visuals() -> void:
	_stop_crit_cast_visuals()
	if not _prepare_crit_cast_visuals():
		return
	# The bow's own sparkle pauses for the channel: the red crit sparks
	# replace it, and both would otherwise double the particle load.
	crit_cast_particle_restores.clear()
	for child in weapon_instance.find_children("*", "CPUParticles3D", true, false):
		var existing := child as CPUParticles3D
		if existing == null or existing == crit_cast_particles:
			continue
		crit_cast_particle_restores.append({"node": existing, "emitting": existing.emitting})
		existing.emitting = false
	_set_crit_cast_visuals_active(true)


func _prepare_crit_cast_visuals() -> bool:
	# Builds the tinted materials and the spark/light nodes once. The tinted
	# copies live for the whole weapon lifetime, so a cast only swaps them in.
	if weapon_instance == null or not is_instance_valid(weapon_instance):
		return false
	if crit_cast_visuals_ready and is_instance_valid(crit_cast_particles):
		return true
	crit_cast_visuals_ready = false
	crit_cast_material_restores.clear()
	for child in weapon_instance.find_children("*", "MeshInstance3D", true, false):
		var mesh_node := child as MeshInstance3D
		if mesh_node == null or mesh_node.mesh == null:
			continue
		if mesh_node.material_override is StandardMaterial3D:
			var original := mesh_node.material_override as StandardMaterial3D
			var override_tint := original.duplicate() as StandardMaterial3D
			if override_tint == null:
				continue
			_apply_crit_cast_material(override_tint)
			crit_cast_material_restores.append({
				"node": mesh_node,
				"surface": -1,
				"original": original,
				"tinted": override_tint,
			})
			continue
		for surface in range(mesh_node.mesh.get_surface_count()):
			var active := mesh_node.get_active_material(surface)
			if active is StandardMaterial3D:
				var tinted := (active as StandardMaterial3D).duplicate() as StandardMaterial3D
				if tinted == null:
					continue
				_apply_crit_cast_material(tinted)
				crit_cast_material_restores.append({
					"node": mesh_node,
					"surface": surface,
					# Keep the surface override the model already had: the
					# legendary bow ships its own shader per surface and the
					# old restore wiped it after the first cast.
					"original": mesh_node.get_surface_override_material(surface),
					"tinted": tinted,
				})
	_build_crit_cast_particles()
	crit_cast_light = null
	if not DeviceProfile.mobile_ui:
		var light := OmniLight3D.new()
		light.name = "CritCastLight"
		light.position = Vector3(0.0, 0.0, 0.18)
		light.light_color = CRIT_CAST_COLOR
		light.light_energy = 1.7
		light.omni_range = 3.2
		light.shadow_enabled = false
		light.visible = false
		weapon_instance.add_child(light)
		crit_cast_light = light
	crit_cast_visuals_ready = true
	return true


func _apply_crit_cast_material(material: StandardMaterial3D) -> void:
	material.emission_enabled = true
	material.emission = CRIT_CAST_COLOR
	material.emission_energy_multiplier = 2.2


func _build_crit_cast_particles() -> void:
	if crit_cast_particles != null and is_instance_valid(crit_cast_particles):
		return
	var particles := CPUParticles3D.new()
	particles.name = "CritCastSparks"
	particles.position = Vector3(0.0, 0.0, 0.38)
	particles.amount = 26
	particles.lifetime = 0.5
	particles.fixed_fps = 30
	particles.local_coords = true
	particles.preprocess = 0.25
	particles.visibility_range_end = 18.0
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.direction = Vector3(0.0, 0.0, -1.0)
	particles.spread = 180.0
	particles.initial_velocity_min = 0.2
	particles.initial_velocity_max = 0.65
	particles.radial_accel_min = -2.6
	particles.radial_accel_max = -1.8
	particles.damping_min = 0.3
	particles.damping_max = 0.8
	particles.gravity = Vector3.ZERO
	particles.scale_amount_min = 0.6
	particles.scale_amount_max = 1.2
	particles.color = CRIT_CAST_COLOR
	particles.color_ramp = _weapon_spark_fade()
	particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	particles.emission_sphere_radius = 0.16
	var quad := QuadMesh.new()
	quad.size = Vector2(0.06, 0.06)
	particles.mesh = quad
	var material := StandardMaterial3D.new()
	material.albedo_texture = _weapon_glow_texture()
	material.albedo_color = Color.WHITE
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.vertex_color_use_as_albedo = true
	material.disable_receive_shadows = true
	particles.material_override = material
	particles.emitting = false
	particles.visible = false
	weapon_instance.add_child(particles)
	crit_cast_particles = particles


func _set_crit_cast_visuals_active(active: bool) -> void:
	if active and _tutorial_fx_suppressed():
		return
	for entry in crit_cast_material_restores:
		var mesh_node := entry["node"] as MeshInstance3D
		if mesh_node == null or not is_instance_valid(mesh_node):
			continue
		var surface := int(entry["surface"])
		if surface < 0:
			mesh_node.material_override = entry["tinted"] if active else entry["original"]
		else:
			mesh_node.set_surface_override_material(surface, entry["tinted"] if active else entry["original"])
	if crit_cast_particles != null and is_instance_valid(crit_cast_particles):
		crit_cast_particles.visible = active
		if active:
			crit_cast_particles.restart()
			crit_cast_particles.emitting = true
		else:
			crit_cast_particles.emitting = false
	if crit_cast_light != null and is_instance_valid(crit_cast_light):
		crit_cast_light.visible = active


func _update_crit_cast_visuals() -> void:
	var energy := 2.0 + sin(float(Time.get_ticks_msec()) * 0.02) * 0.8
	for entry in crit_cast_material_restores:
		var material := entry["tinted"] as StandardMaterial3D
		if material != null:
			material.emission_energy_multiplier = energy
	if crit_cast_light != null and is_instance_valid(crit_cast_light):
		crit_cast_light.light_energy = 1.1 + energy * 0.5


func _stop_crit_cast_visuals() -> void:
	_set_crit_cast_visuals_active(false)
	for entry in crit_cast_particle_restores:
		var existing := entry["node"] as CPUParticles3D
		if existing != null and is_instance_valid(existing):
			existing.emitting = bool(entry["emitting"])
	crit_cast_particle_restores.clear()


func warm_crit_cast_visuals() -> void:
	# Draw the tinted bow and the additive sparks once while the class-select
	# panel still covers the arena. Without this the first Huntress crit cast
	# compiles those pipelines mid-fight: ~20-60 ms on Forward+, 300-400 ms on
	# the Compatibility renderer used by the web build.
	if crit_cast_visuals_warmed or not is_player:
		return
	await _warm_crit_cast_visuals_once()


## Same pass for a bot or a mate (RemotePlayer is warmed elsewhere): the host
## runs their crit channel too, and its tinted weapon materials, sparks and
## ground ring would otherwise compile on the first bot cast inside the clash.
func warm_crit_cast_visuals_non_player() -> void:
	if crit_cast_visuals_warmed or is_player or hero_class != Cls.FAIRY:
		return
	await _warm_crit_cast_visuals_once()


func _warm_crit_cast_visuals_once() -> void:
	if weapon_instance == null or not is_instance_valid(weapon_instance):
		return
	if not _prepare_crit_cast_visuals():
		return
	# The crit channel also paints the ground buff ring (FxUtils ShaderMaterial,
	# created on the first crit). Draw it here so it is not built mid-fight.
	_set_crit_buff_ring(true)
	_begin_crit_cast_visuals()
	_update_crit_cast_visuals()
	for _frame in 2:
		await get_tree().process_frame
	_set_crit_buff_ring(false)
	_stop_crit_cast_visuals()
	crit_cast_visuals_warmed = true


## One frame per combat clip on a real rig. WarmupFlow only ever plays the first
## idle/walk clip, so the attack, shot, run and death tracks were evaluated for
## the first time in the middle of the fight.
func warm_combat_clips() -> void:
	if anim_player == null or combat_clips_warmed:
		return
	if not is_instance_valid(anim_player):
		return
	combat_clips_warmed = true
	var attack_key := "attack"
	match hero_class:
		Cls.MAGE:
			attack_key = "spellcast_shoot"
		Cls.FAIRY:
			attack_key = "1h_ranged_shoot"
	for clip in [attack_key, "run", "death"]:
		var target := _resolve_anim(String(clip))
		if target.is_empty():
			continue
		# Do NOT touch loop_mode here. `anim_player` plays from the shared
		# preloaded AnimationLibrary (kaykit_shared.res / kaykit_ranger.res), so
		# writing LOOP_NONE on `Running_A` once turned the run cycle into a
		# one-shot for EVERY body on that rig - only the instance that warmed
		# last still ran, the rest froze in the first frame. The warm only needs
		# one evaluated frame, so the clip is played exactly as the library
		# ships it; `_play_anim()` sets the loop mode it needs at play time.
		anim_player.play(target)
		await get_tree().process_frame
	_play_anim("idle", true)


func _release_crit_shot() -> void:
	crit_cast_timer = 0.0
	var target := crit_cast_target
	crit_cast_target = null
	_stop_crit_cast_visuals()
	if game == null:
		return
	if target == null or not is_instance_valid(target) or (target is HeroUnit and (target as HeroUnit).dead):
		target = _crit_shot_target()
	if target == null:
		return
	var aim := target.global_position - global_position
	aim.y = 0.0
	if aim.length_squared() > 0.001:
		_face(aim.normalized(), 1.0)
	attack_cd = attack_interval / attack_speed_multiplier
	attack_anim_time = attack_animation_duration
	_play_anim("1h_ranged_shoot", true)
	_play_weapon_attack_animation()
	_play_class_attack_sfx()
	var color: Color = CLASS_DATA[hero_class]["color"]
	var damage := roll_direct_damage(attack_damage * get_blessing_damage_multiplier(), FAIRY_CRIT_MULTIPLIER)
	game.spawn_projectile(global_position + Vector3(0.0, 1.2, 0.0), target, damage, color, self, 0.0, "physical", "", true)
	var cast_position := global_position + Vector3(0.0, 0.6, 0.0)
	if weapon_attachment != null and is_instance_valid(weapon_attachment):
		cast_position = weapon_attachment.global_position - Vector3(0.0, 0.6, 0.0)
	cast_position += _facing_direction() * 0.35
	spawn_vfx_silent(VFX_HIT_02_SCENE, cast_position, 0.5)
	game.burst(cast_position, CRIT_CAST_COLOR, 10, self)


func roll_direct_damage(amount: float, guaranteed_crit_multiplier: float = 1.0) -> float:
	if amount <= 0.0:
		return 0.0
	var rolled_damage := amount * randf_range(DIRECT_DAMAGE_MIN_MULTIPLIER, DIRECT_DAMAGE_MAX_MULTIPLIER)
	if guaranteed_crit_multiplier > 1.0:
		return rolled_damage * guaranteed_crit_multiplier
	if randf() < CRITICAL_CHANCE:
		return rolled_damage * CRITICAL_DAMAGE_MULTIPLIER
	return rolled_damage


func roll_ultimate_damage(amount: float) -> float:
	# Used by the mage storm only. 10% crit on top of the usual 0.75-1.25
	# spread; last_ultimate_crit tells the caller to pass is_crit on.
	var rolled := maxf(amount, 0.0) * randf_range(DIRECT_DAMAGE_MIN_MULTIPLIER, DIRECT_DAMAGE_MAX_MULTIPLIER)
	last_ultimate_crit = randf() < ULTIMATE_CRIT_CHANCE
	if last_ultimate_crit:
		rolled *= CRITICAL_DAMAGE_MULTIPLIER
	return rolled


func _outgoing_damage(amount: float) -> float:
	return amount * _bot_damage_multiplier() if not is_player else amount


func ability_data(index: int) -> Dictionary:
	return CLASS_DATA[hero_class]["abilities"][index]


# One line per ability for the inventory skill list: `name · cooldown · effect`.
#
# `effect` is what the player actually sees happen, in HP:
#   * damage is the nominal hit: cast_ability() rolls the base value and
#     take_damage() doubles it for every HeroUnit source
#     (HERO_OUTGOING_DAMAGE_MULTIPLIER), so Лозы (20 base) reads «урон 40»;
#   * the storm hits once a second for MAGE_STORM_DURATION 5 s, each tick
#     MAGE_STORM_DAMAGE 70 × 2 = 140 HP;
#   * heal is the randi_range(100, 300) roll of the mage heal;
#   * Жажда крови deals no damage itself, it doubles the next hit.
static func skill_line(hero_class: int, index: int) -> String:
	var abilities: Array = CLASS_DATA[hero_class]["abilities"]
	if index < 0 or index >= abilities.size():
		return ""
	var data: Dictionary = abilities[index]
	return "%s · %d с · %s" % [
		String(data["name"]),
		int(data["cd"]),
		String(data.get("effect", "")),
	]


func get_blessing_damage_multiplier() -> float:
	return 1.1 if blessing_timer > 0.0 else 1.0


## Remaining Golden Blessing seconds (0 = no buff). The value travels in the
## network state/bot snapshots so an ally's rune can be repaired from it.
func blessing_remaining() -> float:
	return maxf(blessing_timer, 0.0)


## Network repair path: the server repeats the team's remaining buff on every
## state/bot snapshot. Idempotent: it only extends the timer and creates the
## rune when it is missing, so a lost `blessing` packet or a late join still
## shows the buff instead of stacking a second rune.
func apply_blessing_until(remaining: float) -> void:
	if remaining <= 0.0:
		return
	apply_blessing(remaining)


## Remaining crit-buff/crit-channel seconds ("Жажда крови" 3 s, "100% Крит"
## aim channel). Relayed in state/bot snapshots so a puppet can draw the same
## ground ring its owner sees.
func crit_buff_remaining() -> float:
	return maxf(crit_buff_timer, crit_cast_timer)


func apply_blessing(duration: float, source_team: int = -1) -> void:
	if dead or duration <= 0.0:
		return
	if source_team >= 0 and team != source_team:
		return
	blessing_timer = maxf(blessing_timer, duration)
	if _tutorial_fx_suppressed():
		# Бафф работает как в бою; ореол рисуем только игроку.
		return
	if blessing_ring != null and is_instance_valid(blessing_ring):
		return
	var root := Node3D.new()
	root.name = "GoldenBlessingRing"
	root.position = Vector3(0.0, 0.05, 0.0)
	if not DeviceProfile.mobile_ui:
		var glow := OmniLight3D.new()
		glow.name = "Glow"
		glow.light_color = Color(1.0, 0.72, 0.2)
		glow.light_energy = 2.2
		glow.omni_range = 4.0
		glow.position = Vector3(0.0, 0.6, 0.0)
		root.add_child(glow)
	var rune := FxUtils.blessing_rune(2.8)
	rune.name = "BlessingRune"
	rune.position = Vector3(0.0, 0.12, 0.0)
	root.add_child(rune)
	blessing_rune = rune
	add_child(root)
	blessing_ring = root
	blessing_ground_timer = 0.0
	_snap_blessing_to_ground()


func _update_blessing(delta: float) -> void:
	if blessing_timer <= 0.0:
		return
	blessing_timer = maxf(0.0, blessing_timer - delta)
	if blessing_ring != null and is_instance_valid(blessing_ring):
		blessing_ground_timer -= delta
		if blessing_ground_timer <= 0.0:
			blessing_ground_timer = 0.25
			_snap_blessing_to_ground()
		blessing_ring.scale = Vector3.ONE
	if blessing_rune != null and is_instance_valid(blessing_rune):
		blessing_rune.rotation.y += delta * 0.35
	if blessing_timer == 0.0 and blessing_ring != null:
		blessing_ring.queue_free()
		blessing_ring = null
		blessing_rune = null
		blessing_ground_timer = 0.0


func _snap_blessing_to_ground() -> void:
	if blessing_ring == null or not is_instance_valid(blessing_ring):
		return
	var target_y := global_position.y + 0.05
	if is_inside_tree():
		var space := get_world_3d().direct_space_state
		var query := PhysicsRayQueryParameters3D.create(
			global_position + Vector3(0.0, 3.0, 0.0),
			global_position + Vector3(0.0, -3.0, 0.0),
			0xFFFFFFFF,
			[get_rid()]
		)
		var hit := space.intersect_ray(query)
		if not hit.is_empty():
			target_y = float(hit["position"].y) + 0.06
	blessing_ring.global_position = Vector3(global_position.x, target_y, global_position.z)


func ability_ready(index: int) -> bool:
	return ability_cds[index] <= 0.01
