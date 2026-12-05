extends Node3D

const MATCH_LENGTH := 600.0
# Start-of-match cooldown stagger. Every hero used to have all three skills
# ready on the first live frame, so six heroes cast six ultimates in the same
# second: a VFX/shader spike exactly when the phone is still settling. Each
# hero instead starts with a deterministic, evenly spaced cooldown: 10 s
# between heroes, 3 s between his own skills (18 distinct casts, 0..56 s).
const START_CD_HERO_STEP := 10.0
const START_CD_SKILL_STEP := 3.0
# Respawn in normal and network matches is linear in the gold the player (or
# the bot) earned during the match: 0g -> 15s, 1000g -> 19s, 1500g -> 21s,
# 2000g+ -> 23s. Only the tutorial keeps the old flat pacing below.
const RESPAWN_BASE_SECONDS := 15.0
const RESPAWN_GOLD_DELAY_SECONDS := 8.0
const RESPAWN_GOLD_FULL := 2000.0
# Tutorial pacing (unchanged): 8s + 1s per 200 gold, capped at 16s.
const RESPAWN_TIME := 8.0
const RESPAWN_GOLD_STEP := 200
const RESPAWN_MAX_SECONDS := 16.0
const SHELL_WINDOW := 45.0
const SHELL_SPAWN_INTERVAL := 120.0
const SHELL_WARNING_TIME := 10.0
const CRYSTALS_TO_WIN := 3
const GROUND_CRYSTAL_LIFETIME := 30.0
const CRYSTAL_PICKUP_DELAY := 1.25
const CRYSTAL_PICKUP_RADIUS := 3.2
const CRYSTAL_DROP_SEARCH_RADII := [7.8, 9.0, 10.2, 11.4, 12.6]
const TEST_STARTING_GOLD := 0
const ARENA_SAFE_HALF_X := 52.0
const ARENA_SAFE_HALF_Z := 37.0
const DEATH_CAM_HALF_X := 50.0
const DEATH_CAM_HALF_Z := 35.0
const DEATH_CAM_MIN_HEIGHT := 4.0
const DEATH_CAM_MAX_HEIGHT := 55.0
const VISIBILITY_COLLISION_MASK := 3
const VISIBILITY_REFRESH_INTERVAL := 0.2
const VFX_POOL_SIZE := 10
const SHELL_BEAM_POOL_SIZE := 5
const PROJECTILE_POOL_SIZE := 24
const ROOT_SPIKE_POOL_SIZE := 24
# Lightning strikes were the biggest per-cast allocation: every mage storm or
# shell bolt built a Node3D, 26 segment meshes, 3 materials and 2 tweens. Six
# sets cover a full storm (one strike per enemy) and are reused forever.
const LIGHTNING_POOL_SIZE := 6
const LIGHTNING_SEGMENTS := 13
const LIGHTNING_BRANCHES := 3
const EARTHQUAKE_POOL_SIZE := 2
const EARTHQUAKE_REFERENCE_RADIUS := 8.0
const NUMBER_LABEL_PREALLOC := 32
const GOLD_COIN_INTERVAL := 1.0
const GOLD_COIN_MAX_COUNT := 30
const GOLD_COIN_PULL_RADIUS := 4.0
const TUTORIAL_COIN_PULL_RADIUS := 2.8
const GOLD_COIN_PULL_SPEED := 7.5
const GOLD_COIN_SPAWN_BASE_RADIUS := 6.4
const GOLD_COIN_SPAWN_EXTRA_RADIUS := 1.2
# Host-authoritative coins: the host broadcasts the full list 5 times a second
# (30 coins ≈ 1 KB, i.e. a few KB/s) and keeps the last pickups for 2 s so a
# lost snapshot still credits the guest. Guests only render this list.
const COIN_SYNC_INTERVAL := 0.2
const COIN_PICK_KEEP_MSEC := 2000
const COIN_PICK_LOG_MAX := 32
const SHOP_INTERACTION_POINT := Vector3(-40.0, 0.0, 0.0)
const BASE_POSITION_Z := 28.0
const BASE_DELIVERY_RADIUS := 6.0
const SHOP_INTERACTION_RADIUS := 5.0
const CRYSTAL_SCENE: PackedScene = preload("res://assets/props/sky_shard.glb")
# The shard is authored 0.985 m tall with its origin at the bottom; 1.0 keeps
# it inside the 0.8-1.0 m window and well under a hero (2.15 m).
const CRYSTAL_MODEL_SCALE := 1.0
# The pickup node floats 1.1 m over the ground with a +/-0.12 m bob. The old
# gem hung its bottom 0.572 m below the node; the shard is placed at -0.50 so
# its lowest point (1.1 - 0.12 - 0.50 = 0.48) still clears the altar disc top
# (0.445) and drop_crystal's landing y = 0.5 puts the bottom exactly on the
# floor instead of through it.
const CRYSTAL_MODEL_Y := -0.5
const CRYSTAL_EMISSION_COLOR := Color(0.16, 0.68, 1.0)
const BOT_NAME_PREFIX := "БОТ"
const SkinCatalog = preload("res://scripts/skin_catalog.gd")
const WeaponCatalog = preload("res://scripts/weapon_catalog.gd")
# Showcase bot skins: premium rigs per battle side and class (SkinCatalog ids).
# The host gives 1-2 bots per match one of these so a bot-filled lobby is not six
# copies of the same three base rigs. A skin is only assigned when its side
# matches the bot's team and its class matches the rig (the skin's own weapons
# and animation set stay valid). Light has no premium mage, so a Light mage bot
# keeps the plain body; Dark covers all three classes.
const BOT_PREMIUM_SKINS := {
	0: {0: 1, 2: 2},  # Light: Barbarian (warrior), Huntress (archer)
	# Dark: the bought Skeleton-Warrior upgrades the warrior bot; mage and
	# archer keep their free class defaults (7 / 6) via the side rule.
	1: {0: 4},
}
## Every body a match can show as a RemotePlayer — list lives in
## scripts/remote_warm_bodies.gd (see its header for why each entry exists).
const RemoteWarmBodies := preload("res://scripts/remote_warm_bodies.gd")
## Stop starting new warm bodies after this. A single web link can take seconds
## and cannot be interrupted, so this is a "do not keep going forever" guard, not
## a frame budget. Normal runs finish far below it.
const WARM_REMOTE_BUDGET_MS := 6000
const UI_FONT := preload("res://assets/fonts/Philosopher-Regular.ttf")
# First-clash assets. WarmupFlow draws them in its own World3D (separate
# environment/fog/shadow state), which was not enough on Compatibility: the
# first hit VFX and the first damage number still compiled their pipelines in
# the first clash frame (44-60 ms). These are drawn once in the REAL match
# world at _ready instead, while the class-select panel covers the screen.
const FIRST_CLASH_WARM_VFX := [
	"res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/hit/vfx_hit_01.tscn",
	"res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/hit/vfx_hit_02.tscn",
	"res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/big_impact/vfx_big_impact_01.tscn",
	"res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/big_impact/vfx_big_impact_02.tscn",
	"res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/impact/vfx_impact_01.tscn",
	"res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/impact/vfx_impact_02.tscn",
]
# Tutorial stages that must never share a frame with a warm draw: that is where
# the lesson casts its first skills, projectiles and the shell.
const TUTORIAL_COMBAT_STAGES := ["duel", "team_fight", "team_fight_final", "destroy_shell", "shell_prepare", "shell_telegraph"]
const CLOUD_WALL_SHADER: Shader = preload("res://shaders/cloud_wall.gdshader")
const FOG_OF_WAR_SHADER_PATH := "res://shaders/fog_of_war.gdshader"
const FOG_VIEW_RADIUS := 10.0
# Visual fog of war. Enemy visibility itself is scripted (_update_enemy_visibility
# hides enemies behind FOG_VIEW_RADIUS); the fog plane is the *look* of that rule:
# a black band that covers the floor where vision ends. The hole is fixed at
# FOG_VIEW_RADIUS with FOG_VISUAL_EDGE metres of soft border at every zoom level,
# so what the screen shows agrees with the 10 m rule the code applies.
# The old hole scaled with the camera distance, which made the visible border
# disagree with the 10 m nickname/enemy rule (and with the zoom).
const FOG_VISUAL_EDGE := 3.0
# Pure black at 0.82 still reads as grey over a lit floor; 0.95 is nearly solid
# and leaves just enough of the floor under it to feel like ground. Raise to
# 1.0 for a hard blackout, lower for the old soft look.
const FOG_OPACITY := 0.95
const FOG_COLOR := Color(0.0, 0.0, 0.0, 1.0)
# The plane lies on the floor. At 1.5 it cut through bushes (2.3 m tall), rocks
# and heroes with a hard horizontal line. It has to stay above the ground
# overlays, though: grass sits at ~0.08-0.12, the plaza at 0.15, stone pads at
# 0.16, plaza borders at 0.17 and the crystal-base rings at 0.24, so anything
# lower leaves bright discs (the plaza) inside the black fog. 0.28 clears all of
# them and still slices only the very bottom of a bush: bodies are hidden by the
# scripted 10 m rule anyway, so the visual fog only has to darken the ground.
const FOG_PLANE_HEIGHT := 0.28
# Landmarks farther than this are off screen anyway; keeping them out of the
# orb list leaves the slots for nearby teammates.
const FOG_LANDMARK_RANGE := 24.0
# A teammate only gets its own hole while it is really next to the player.
const FOG_ALLY_HOLE_RANGE := 11.0
# Damage numbers: outgoing (player -> enemy) is 1.37x the old 64 and warm gold;
# incoming stays red and smaller, so hits read at a glance on a phone.
const DAMAGE_NUMBER_OUT_SIZE := 88
const DAMAGE_NUMBER_OUT_CRIT_SIZE := 104
const DAMAGE_NUMBER_IN_SIZE := 52
const DAMAGE_NUMBER_IN_CRIT_SIZE := 58
const SHOP_STALL_SCENE: PackedScene = preload("res://assets/shop_stall/3d_4f92fe433b084100af7a1d7f_1790958942025.glb")
const TUTORIAL_CONTROLLER_SCRIPT: Script = preload("res://scripts/tutorial_controller.gd")
const REMOTE_PLAYER_SCRIPT: Script = preload("res://scripts/remote_player.gd")
const SHOP_ITEMS := [
	{"id": "life_amulet", "name": "Амулет Жизни", "effect": "+150 Max HP", "price": 400, "icon": 10},
	{"id": "revival_talisman", "name": "Талисман Возрождения", "effect": "+10 HP/сек реген", "price": 350, "icon": 2},
	{"id": "titan_shell", "name": "Панцирь Титана", "effect": "-15% входящего урона", "price": 350, "icon": 12},
	{"id": "power_glove", "name": "Перчатка Силы", "effect": "+25 к урону атаки", "price": 400, "icon": 0},
	{"id": "vampire_fang", "name": "Клык Вампира", "effect": "15% вампиризма", "price": 400, "icon": 4},
	{"id": "agility_mark", "name": "Знак Ловкости", "effect": "+20% скорости атаки", "price": 350, "icon": 15},
	{"id": "wind_boots", "name": "Сапоги Ветра", "effect": "+15% скорости бега", "price": 250, "icon": 11},
	{"id": "hourglass", "name": "Песочные Часы", "effect": "-15% КД скиллов", "price": 350, "icon": 6},
	{"id": "cleansing_charm", "name": "Оберег Очищения", "effect": "-20% времени станов", "price": 250, "icon": 3},
]

const SHOP_ITEM_TEXTURES := {
	"life_amulet": preload("res://assets/ui/shop/life_amulet.webp"),
	"revival_talisman": preload("res://assets/ui/shop/revival_talisman.webp"),
	"titan_shell": preload("res://assets/ui/shop/titan_shell.webp"),
	"power_glove": preload("res://assets/ui/shop/power_glove.webp"),
	"vampire_fang": preload("res://assets/ui/shop/vampire_fang.webp"),
	"agility_mark": preload("res://assets/ui/shop/agility_mark.webp"),
	"wind_boots": preload("res://assets/ui/shop/wind_boots.webp"),
	"hourglass": preload("res://assets/ui/shop/hourglass.webp"),
	"cleansing_charm": preload("res://assets/ui/shop/cleansing_charm.webp"),
}
const MUSIC_PATH := "res://audio/music/dread/6adcd384-a1c6-4d03-ab8f-2885c6220fd5_music_dark_fantasy_arena_battle_them__1793744175999.mp3"
const AMBIENT_PATH := "res://audio/ambient/arena_wind.ogg"
const SFX_PATHS := {
	"fairy_ult": "res://audio/sfx/fairy_blessing_free/sfx_magical_fairy_chime_bell_brig_.ogg",
	"hit": "res://audio/sfx/sword_hit.ogg",
	"magic": "res://audio/sfx/magic_burst.ogg",
	"thunder": "res://audio/sfx/shell_thunder.ogg",
	# The warrior horror-cry: the same clip the caster plays, so guests hear
	# "Крик ужаса" instead of the shell thunder that used to stand in for it.
	"warrior_ult": "res://audio/sfx/warrior_quake_ult.ogg",
	"coin_pickup": "res://audio/sfx/misc_coin_wallet.ogg",
	"shop_purchase": "res://assets/audio/Soundza_Game_SFX_Pack/pickups_powerups/coins_1.ogg",
	"shard_pickup": "res://audio/sfx/misc_shard_pickup.ogg",
	"shard_delivery": "res://audio/sfx/misc_shard_delivery.ogg",
	"death": "res://audio/sfx/death_soft_thud.ogg",
	"death_scream": "res://audio/sfx/fairy_death_scream.ogg",
	"respawn": "res://assets/audio/Soundza_Game_SFX_Pack/jingles_stingers/level_up_chime.ogg",
	"shell_hit": "res://audio/sfx/misc_shell_hit.ogg",
	"shell_destroyed": "res://audio/sfx/misc_shell_destroyed.ogg",
	"match_start": "res://audio/sfx/misc_start_kenney_hit_15.ogg",
	# Replicated combat sounds reuse the class assets HeroUnit already preloads.
	# They only register them in the game SFX pool so a guest can play the hit
	# or swing of a hero it does not simulate. No new audio files.
	"attack_warrior": "res://audio/sfx/warrior_attack_sword_01.ogg",
	"attack_mage": "res://audio/sfx/mage_ice_ball.ogg",
	"attack_fairy": "res://audio/sfx/fairy_bow_release_01.ogg",
	"impact_warrior": "res://audio/sfx/warrior_hit.ogg",
	"impact_mage": "res://audio/sfx/mage_hit.ogg",
	"impact_fairy": "res://audio/sfx/fairy_hit.ogg",
}

var camera: Camera3D
var hud: Node
var fog_of_war_plane: MeshInstance3D
var fog_of_war_material: ShaderMaterial
var fog_warm_frames := 0
var fog_hole_radius := -1.0
var heroes: Array[HeroUnit] = []
var player: HeroUnit = null
var shell: SkyShell = null
var shell_pool: SkyShell = null
var crystal_node: Node3D = null
var carrier = null
var crystal_carrier_node: Node3D = null
var crystal_intent_timer := 0.0
# One 64x64 soft-dot texture shared by every crystal rebuild (the carried
# halo billboards sample it); built lazily so a spawn never bakes it twice.
var _crystal_soft_texture: Texture2D = null

var state := "select"
var match_started := false
# Shared start instant of the new loading phase: a local Time.get_ticks_msec()
# deadline computed in loading_screen.gd from match_begin. The match scene is
# allowed to build behind the class-select panel, but the first live frame may
# not happen before it. 0 = no shared instant (tutorial, takeover); a solo
# match counts down locally instead (see start_match).
var network_start_local_ms := 0
# Server state of a late entry: the bot's live HP/position/attacks. Applied to
# the local hero right after spawn so the fight continues exactly there.
var network_takeover: Dictionary = {}
# Set by WarmupFlow before the tutorial scene load; the scene still creates its
# arena/HUD, but skips the expensive double warmup.
var battle_prewarmed := false
# The battle loading card drew the match-wide warms before client_ready: every
# roster body with its combat clips, the tinted hit scenes, number/stun labels,
# the pooled-VFX shaders and the flat match environment. Read once in _ready
# from the SceneTree meta (network matches only) and clear it there. When true,
# the match scene keeps only the real-world confirm warms instead of repeating
# the whole set inside the 5 s countdown.
var _card_warmed := false
# Real-world first-clash warm: VFX pipelines and the damage-number Label3D
# material only compile for the environment/lighting state actually used in
# the match. Runs once behind the class-select panel (see
# _warm_first_clash_world); start_match waits for it if the player is fast.
var _clash_warm_running := false
var _clash_warm_done := false
var first_clash_warm_ms := 0
# One heavy combat-world warm per match scene. start_match can be entered more
# than once (a second tap on a class card, a digit shortcut), and a second full
# pass would stall the match again for nothing. Also the latch that stops the
# warm from spawning anything once the fight is live (2026-11-29).
var _combat_warm_running := false
var _combat_warm_done := false
# Latched by _run_match_start_warms (the background half of start_match) once
# the combat-world warm, the first-clash VFX warm and the Huntress crit warm
# are finished. start_match draws the 5·4·3·2·1 countdown in parallel with
# those warms and only flips state to "live" after start_ms AND this flag, so
# the first live frame is never also a warm frame (2026-12-04).
var _start_warms_done := false
# RemotePlayer body warm (one puppet per skin a match can show). It also runs
# from game._ready for network clients, BEFORE the roster builds those puppets,
# so a guest's first RemotePlayers reuse linked programs instead of linking
# them in the frame they appear.
var _remote_warm_running := false
var _remote_warm_done := false
# Roster/state entries that arrived while the skin warm was drawing. Built as
# soon as the warm ends (see _drain_pending_remote_bodies).
var _remote_pending: Dictionary = {}
var _combat_warm_started_ms := 0
var match_time := MATCH_LENGTH
var time_up_announced := false
var match_end_reason := ""
var match_aborted := false
var score: Array[int] = [0, 0]
var p_kills := 0
var p_deaths := 0
var p_damage := 0.0
var p_crystals := 0
var p_shells_destroyed := 0
var gold := 0
var gold_earned_this_match := 0
var shop_open := false
var purchased_shop_items: Array[String] = []
var used_bot_callsigns: Array[String] = []
var gold_fountain: Node3D = null
var gold_coin_timer := GOLD_COIN_INTERVAL
var gold_coins: Array[Node3D] = []
var gold_coin_mesh: CylinderMesh = null
var gold_coin_material: StandardMaterial3D = null
# --- Host-authoritative fountain coins -------------------------------------
# The host assigns ids, spawns/pulls/removes coins and sends coin_state.
# A guest keeps the same ids as display-only nodes and never spawns locally.
var next_coin_id := 1
var coin_pickup_total := 0
var coin_picks_received := 0
var coin_sync_timer := 0.0
var coin_pick_log: Array[Dictionary] = []
var remote_coin_nodes: Dictionary = {}
var remote_coin_targets: Dictionary = {}
var _coin_pick_seq := 0
var _coin_seen_pick_keys: Dictionary = {}
var _coin_log := false
var _coin_state_sent := 0
var _coin_state_rx_logged := 0
# Mixed-version safety: a new guest can meet an old cached host that never
# sends coin_state. After 3 s without the first snapshot it falls back to the
# old local coins; the first real snapshot switches it back to the host list.
var coin_sync_ever := false
var coin_sync_fallback := false
var coin_sync_wait := 0.0
var shop_pending_item := ""
var shop_pending_timer := 0.0
var tutorial_mode := false
var tutorial_controller: Node = null
## True while game.gd's own tutorial model warm draws. The progressive scheduler
## stays out of that window so the tutorial never runs two warm viewports at once.
var _tutorial_asset_warm_running := false
## Rig scenes already drawn once in the REAL tutorial world (see
## _warm_rig_scenes). The pre-spawn warm and the welcome-card warm ask for the
## same bodies; a second draw would only spend frames, the programs are linked.
var _tutorial_rig_warmed: Dictionary = {}
## Tutorial first-cast warm (see _warm_tutorial_first_cast): the lesson skips the
## match-only combat/ clash warms, so the first skill, hit, projectile and number
## are linked here instead. `_done` latches it for the scene.
var _tutorial_cast_warm_running := false
var _tutorial_cast_warm_done := false
var _tutorial_cast_warm_vp: SubViewport = null
## Shell and fountain/shop views are warmed right before their lesson stages, in
## the calm beat the controller leaves between stages.
var _tutorial_shell_warm_running := false
var _tutorial_shell_warm_done := false
var _tutorial_view_warm_running := false
var tutorial_dummy: HeroUnit = null
var tutorial_bots: Array[HeroUnit] = []
var tutorial_arrow: MeshInstance3D = null
var tutorial_arrow_material: StandardMaterial3D = null
var tutorial_target_position := Vector3.ZERO
var tutorial_target_color := Color(1.0, 0.82, 0.32)
var tutorial_target_active := false
var tutorial_pulse_time := 0.0
var network_play := false
var network_host := false
var network_room_id := 0
var network_match_players: Array = []
var bot_difficulty := "normal"
var network_shutting_down := false
# Ждём возврата в бой после разрыва: матч не заканчиваем, пока NetworkManager
# пытается вернуть слот (сервер держит его ~60 с).
var match_resume_pending := false
var network_bots: Dictionary = {}
var remote_players: Dictionary = {}
var remote_root: Node3D = null
# --- Bot liveness heartbeat --------------------------------------------------
# Once per BOT_HEARTBEAT_INTERVAL seconds every bot prints one line with its
# AI state and the distance it actually covered: "the bots stood still after
# a player left" is then visible in the field log with numbers, per bot,
# on the host and on every guest.
const BOT_HEARTBEAT_INTERVAL := 2.0
var _bot_heartbeat_timer := 0.0
var _bot_heartbeat_positions: Dictionary = {}
# --- Host migration (server "host_changed") -------------------------------
# The new host has to turn every guest remote copy of a bot into a real bot.
# Building six hero models in the frame the signal arrives cost up to 620 ms on
# a phone browser (Chrome: "requestAnimationFrame handler took 620ms"). The
# roster is now adopted one hero per frame with an 8 ms budget per frame, and
# every phase prints its own cost as "[MIGRATE] step=... ms=...".
const MIGRATE_FRAME_BUDGET_USEC := 8000
var _migrate_trace: Array[Dictionary] = []
var _migrate_serial := 0
var _migration_active := false
var _bot_spawn_order: Array[int] = []
var _bot_spawn_pending: Dictionary = {}
var _bot_spawn_running := false
# --- Showcase bot skins ------------------------------------------------------
# bot_id -> SkinCatalog id for this match. Computed once from the frozen match
# roster (ids, classes, slots) plus the room id, then only read: every host and
# guest derives the same answer, so the value in each bot_states frame never
# flickers and a host migration cannot skin a different set of bots. Everything
# not in the plan (a mid-match replacement) is the plain body unless the server
# snapshot already carries an id.
var _bot_skin_plan: Dictionary = {}
var _bot_skin_plan_ready := false
# Arena/Bushes/BushZone_* Areas. HeroUnit uses their body_entered signal;
# RemotePlayer has no body, so game.gd tests the synced position instead.
var bush_zones: Array[Area3D] = []
var shell_phase := "idle"
var shell_cycle_timer := SHELL_SPAWN_INTERVAL
var shell_timer := SHELL_SPAWN_INTERVAL
var shell_window := SHELL_WINDOW
var shell_stuck_timer := 0.0
var shell_hold_timer := 0.0
var shell_death_event_seen := false
var shell_spawn_id := 0
var shell_last_boundary := 0
var shell_audit := false
# --- QA: network sound replication (2026-12-03) -----------------------------
# Enabled only with `--sfx-net-log`. One [SFX-QA] line per audible combat event,
# so a 2-3 client headless run can count what the host and each guest really
# hear instead of trusting the call graph. Off in production.
var _sfx_qa := false
var sudden_death_shell_spawned := false
var shell_trace_timer := 0.0
var shell_echo_phase := ""
var shell_echo_alive := false
var crystal_state := "none"
var crystal_timer := 0.0
var pickup_delay := 0.0
var sudden_death := false
var player_won := false
var result_text := ""
var last_announce := ""

var projectiles: Array = []
# Victim-side hit feedback: event key -> last emit time (msec). The network
# layer already drops stale hp ticks, this just guards a literal double emit.
var _victim_hit_fx_guard: Dictionary = {}
# Replicated impact sound: event key -> last play time (msec). One damage packet
# is one impact, but a stale duplicate must not double the sound.
var _net_hit_sfx_guard: Dictionary = {}
var burst_pool: Array[Dictionary] = []
var ring_pool: Array[Dictionary] = []
var root_spike_pool: Array[Dictionary] = []
var shell_beam_pool: Array[Dictionary] = []
var projectile_pool: Array[Dictionary] = []
var lightning_pool: Array[Dictionary] = []
var earthquake_pool: Array[Dictionary] = []
var gold_coin_pool: Array[Node3D] = []
## Active damage/heal number animations. Replaces one Tween + one lambda per
## number in dense fights (20-40 per second around the fountain).
var number_label_animations: Array[Dictionary] = []
var _pools_ready := false
var projectile_mesh: SphereMesh
var projectile_bolt_mesh: BoxMesh
var shake_amount := 0.0
var earthquake_timer := 0.0
var earthquake_intensity := 0.0
var select_angle := 0.6
var camera_pos := Vector3.ZERO
var camera_distance := 16.0
var visibility_refresh_timer := 0.0
var net_debug_timer := 0.0
var shell_sync_timer := 0.0
var last_deny_msec := 0
# Refusals are aggregated: one `[NET] denied reason=... xN` line per second,
# instead of one line per denied packet (the field log had dozens a second).
# The counts are what proves the retry gate works.
var deny_log_counts: Dictionary = {}
var deny_log_last_msec := 0
var death_camera_active := false
var death_camera_last_distance := 16.0
var zoom_speed := 1.0
var min_zoom_distance := 12.0
var max_zoom_distance := 42.0

# --- TEMP freeze instrumentation (2026-12-02) -------------------------------
# Enabled only with --hb / THREE_SKIES_HB. Read-only: prints one [HB] line per
# second, one [HB] SLOW line per frame above 500 ms and the phase that owned
# it, so a field freeze names the function instead of just "the tab froze".
var debug_hb := false
var debug_phase := "boot"
var _hb_last_usec := 0
var _hb_frames := 0
var _hb_seconds := 0.0
var _hb_max_ms := 0.0
var _hb_slow_frames := 0
var _hb_total_ms := 0.0

var music: AudioStreamPlayer
var ambient: AudioStreamPlayer
var sfx_streams := {}
var sfx_players: Array[AudioStreamPlayer] = []
var sfx_index := 0


func _ready() -> void:
	randomize()
	shell_audit = OS.get_cmdline_user_args().has("--shell-audit")
	_sfx_qa = OS.get_cmdline_user_args().has("--sfx-net-log")
	debug_hb = _hb_requested()
	_coin_log = OS.get_cmdline_user_args().has("--coin-log") or OS.has_environment("THREE_SKIES_COIN_LOG")
	tutorial_mode = bool(get_tree().get_meta("tutorial_mode", false))
	network_play = bool(get_tree().get_meta("network_play", false))
	network_host = bool(get_tree().get_meta("network_host", false))
	network_room_id = int(get_tree().get_meta("network_room_id", 0))
	var configured_players: Variant = get_tree().get_meta("network_match_players", [])
	if network_play and not NetworkManager.match_players.is_empty():
		# NetworkManager owns the live roster: a player_takeover that landed
		# while this scene was still opening must win over the older meta copy.
		configured_players = NetworkManager.match_players
	network_match_players = configured_players if configured_players is Array else []
	network_start_local_ms = int(get_tree().get_meta("network_start_local_ms", 0))
	var configured_takeover: Variant = get_tree().get_meta("network_takeover", {})
	network_takeover = configured_takeover if configured_takeover is Dictionary else {}
	# One-shot metas: a later scene reload must never inherit a stale start
	# instant or a takeover from the previous match.
	get_tree().set_meta("network_start_local_ms", 0)
	get_tree().set_meta("network_takeover", {})
	bot_difficulty = "easy" if tutorial_mode else (NetworkManager.bot_difficulty if network_play else "normal")
	battle_prewarmed = bool(get_tree().get_meta("battle_prewarmed", false))
	if battle_prewarmed:
		get_tree().set_meta("battle_prewarmed", false)
	# One-shot, like the other handoff metas: only a network match runs the
	# battle loading card, and a later solo/tutorial scene must not inherit a
	# stale "warmed" flag from the previous room.
	_card_warmed = network_play and bool(get_tree().get_meta("battle_card_warmed", false))
	get_tree().set_meta("battle_card_warmed", false)
	camera = get_node_or_null("Camera3D") as Camera3D
	if camera == null:
		camera = Camera3D.new()
		camera.name = "Camera3D"
		add_child(camera)
	camera.fov = 46.0
	# The camera is moved in _process, not by physics; keep it out of the
	# physics interpolation used for the world.
	camera.physics_interpolation_mode = Node3D.PHYSICS_INTERPOLATION_MODE_OFF
	camera_distance = DeviceProfile.camera_distance
	min_zoom_distance = DeviceProfile.min_zoom_distance
	max_zoom_distance = DeviceProfile.max_zoom_distance
	camera_pos = camera.global_position
	# The scene used to open everything in one Main._ready frame: arena, decor,
	# VFX pools and HUD. That single frame was 350-390 ms (several seconds on a
	# phone) and owned the main thread long enough that the browser could not
	# start the match audio. The three blocks below are independent, so the two
	# boundaries between them get their own frame; the arena itself stays in one
	# piece on purpose, because on the Compatibility renderer a first draw per
	# piece costs more compile frames than one bigger setup frame.
	if get_node_or_null("Arena") == null:
		var arena := Node3D.new()
		arena.name = "Arena"
		add_child(arena)
		ArenaKit.build(arena)
	var arena_root := get_node_or_null("Arena") as Node3D
	if arena_root != null:
		ArenaKit.ensure_perimeter_ridge(arena_root)
		ArenaKit.ensure_arena_features(arena_root)
		_soften_baked_base_rings()
	_create_base_shield_domes()
	_create_fog_of_war()
	_create_shop_stall()
	_create_gold_fountain()
	# Apply the low-quality budget before the first drawn frame: the match used
	# to render one high-quality frame (glow/fog/shadows) before this call and
	# then re-link the low variants. The warmup flow does the same before its
	# first draw, so both see one environment. The call after the ambient decor
	# below catches lights added later.
	_apply_mobile_quality()
	# Start the first-clash warm here, not at the end of _ready: its assets are
	# spread over timers, so it can finish while the pools and the HUD are still
	# being built. Skipped when the battle card already drew the same set (hit
	# scenes, numbers, stun, pooled VFX) in the matching flat environment.
	if not tutorial_mode and not _card_warmed:
		_start_first_clash_warm()
	await get_tree().process_frame
	if arena_root != null:
		await _create_ambient_decor(arena_root)
	_apply_mobile_quality()
	_setup_audio()
	await get_tree().process_frame
	_prepare_effect_pools()
	await get_tree().process_frame
	hud = preload("res://scripts/hud.gd").new()
	hud.name = "HUD"
	hud.game = self
	add_child(hud)
	await get_tree().process_frame
	var bushes_root := get_node_or_null("Arena/Bushes")
	if bushes_root != null:
		for bush_node in bushes_root.get_children():
			if bush_node is Area3D:
				var bush := bush_node as Area3D
				bush_zones.append(bush)
				bush.body_entered.connect(_on_bush_body_entered.bind(bush))
				bush.body_exited.connect(_on_bush_body_exited.bind(bush))
	if not battle_prewarmed and (DeviceProfile.mobile_ui or OS.has_feature("web")):
		await _warm_battle_world()
	if get_tree().has_meta("selected_class"):
		var selected_class := int(get_tree().get_meta("selected_class"))
		if selected_class >= 0 and selected_class <= 2:
			var selected_team := clampi(int(get_tree().get_meta("selected_team", get_meta("selected_team", 0))), 0, 1)
			call_deferred("start_match", selected_class, selected_team)
	if network_play:
		_setup_network_play()
	if OS.get_cmdline_user_args().has("--shop-preview"):
		hud.call("set_shop_open", true)


func _warm_battle_world() -> void:
	# Render the real arena through a tiny SubViewport sharing the battle
	# World3D. This compiles the arena materials and uploads their textures
	# before the player reaches the center, so the first clash does not hitch.
	var warm_viewport := SubViewport.new()
	warm_viewport.name = "BattleWarmupViewport"
	warm_viewport.size = Vector2i(160, 160)
	warm_viewport.own_world_3d = false
	warm_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(warm_viewport)
	var warm_camera := Camera3D.new()
	warm_camera.fov = 70.0
	warm_camera.near = 0.1
	warm_camera.far = 250.0
	warm_camera.position = Vector3(0.0, 70.0, 10.0)
	warm_viewport.add_child(warm_camera)
	warm_camera.look_at(Vector3(0.0, 0.0, 0.0), Vector3.UP)
	warm_camera.current = true
	for _frame in 3:
		await get_tree().process_frame
	if is_instance_valid(warm_viewport):
		warm_viewport.queue_free()
	await get_tree().process_frame


func _warm_combat_world() -> void:
	# Real-World3D warm of the whole combat set. WarmupFlow draws the arena and
	# the rigs in its own world (no match fog, base lights, shell light or the
	# fountain), so on Compatibility the match still linked new variants on the
	# first hit, the shell spawn and the first visit to the fountain. Everything
	# here is drawn through the real Main.tscn world at y=-100, behind the
	# class-select panel, before state becomes "live".
	#
	# It is a match-only warm. The tutorial never starts it: its welcome card is
	# on screen while the lesson runs, so the always-updating second viewport
	# and the spawned rigs/props/VFX shared the main thread with live gameplay
	# and took the web tutorial to 2 FPS (2026-11-29).
	if not is_inside_tree():
		return
	if state == "live" or tutorial_mode:
		return
	# At most one heavy pass per match scene.
	if _combat_warm_running or _combat_warm_done:
		return
	_combat_warm_running = true
	_combat_warm_started_ms = Time.get_ticks_msec()
	# Serialize with _warm_first_clash_world: both show/hide the pooled nodes.
	var gate := Time.get_ticks_msec() + 1800
	while _clash_warm_running and not _clash_warm_done and Time.get_ticks_msec() < gate:
		await get_tree().process_frame
		if not is_inside_tree():
			_combat_warm_running = false
			return
	var warm_viewport := SubViewport.new()
	warm_viewport.name = "CombatWarmupViewport"
	warm_viewport.size = Vector2i(320, 180)
	warm_viewport.own_world_3d = false
	warm_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(warm_viewport)
	var warm_camera := Camera3D.new()
	warm_camera.fov = 78.0
	warm_camera.near = 0.1
	warm_camera.far = 250.0
	warm_camera.position = Vector3(0.0, 48.0, 0.1)
	warm_viewport.add_child(warm_camera)
	warm_camera.look_at(Vector3(0.0, 1.0, 0.0), Vector3.UP)
	warm_camera.current = true
	for _frame in 3:
		await get_tree().process_frame

	# 1. Heroes already exist (start_match spawned them before this call):
	# draw both spawn clusters with their weapons, weapon glows, rings, lights
	# and health bars. This is the set that used to compile on the first live
	# frame; WarmupFlow only warms bare class rigs.
	await _warm_spawn_views(warm_camera)
	if _warm_aborted(warm_camera):
		_finish_combat_warm(warm_viewport)
		return
	# 2. The fountain: well, gold bars/nuggets, coin stacks and the fountain
	# OmniLight only become visible when the camera reaches that corner.
	await _warm_fountain_view(warm_camera)

	# 3. Pooled VFX. The off-screen camera draws them at y = -100 without
	# touching the fight.
	warm_camera.global_position = Vector3(0.0, -94.0, 8.0)
	warm_camera.look_at(Vector3(0.0, -100.0, 0.0), Vector3.UP)
	var vfx_paths := [
		"res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/hit/vfx_hit_01.tscn",
		"res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/hit/vfx_hit_02.tscn",
		"res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/big_impact/vfx_big_impact_01.tscn",
		"res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/big_impact/vfx_big_impact_02.tscn",
		"res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/impact/vfx_impact_01.tscn",
		"res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/impact/vfx_impact_02.tscn",
	]
	for path in vfx_paths:
		if _warm_aborted(warm_camera):
			break
		var packed := load(path) as PackedScene
		if packed == null:
			continue
		var effect := packed.instantiate() as Node3D
		if effect == null:
			continue
		add_child(effect)
		effect.global_position = Vector3(0.0, -100.0, 0.0)
		effect.visible = true
		# The scene may ship with emission off. The particle *process* shader is
		# linked by the first simulation step, not by the draw, so a silent scene
		# warmed nothing and the first real burst still blocked the main thread
		# for ~2.3 s on the Compatibility renderer (web).
		_warm_particles(effect)
		for _frame in 3:
			await get_tree().process_frame
		effect.queue_free()
		await get_tree().process_frame

	# 4. Shell, crystal, coins, blessing rune, crit ring, damage numbers and
	# the remote-player rigs. Each one used to compile its material at its
	# first in-match appearance (shell at 6:00, crystal at shell death...).
	await _warm_gameplay_props(warm_camera)
	_finish_combat_warm(warm_viewport)
	await get_tree().process_frame


## Fast half of the combat warm for a match whose battle loading card already
## drew the match-wide set (every roster body + clips, the tinted hit scenes,
## number/stun labels, pooled-VFX shaders, the flat match environment). Only
## what cannot exist outside the real Main scene is confirmed here: the spawned
## heroes with their weapons/lights, the fountain corner, the two most common
## hit scenes and the shell/crystal materials. Keeps the 5 s countdown clean
## instead of the old 5-7 s heavy pass (2026-12-04 regression fix).
func _warm_combat_confirm() -> void:
	if not is_inside_tree() or state == "live" or tutorial_mode:
		return
	if _combat_warm_running or _combat_warm_done:
		return
	_combat_warm_running = true
	_combat_warm_started_ms = Time.get_ticks_msec()
	var warm_viewport := SubViewport.new()
	warm_viewport.name = "CombatConfirmViewport"
	warm_viewport.size = Vector2i(320, 180)
	warm_viewport.own_world_3d = false
	warm_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(warm_viewport)
	var warm_camera := Camera3D.new()
	warm_camera.fov = 78.0
	warm_camera.near = 0.1
	warm_camera.far = 250.0
	warm_camera.position = Vector3(0.0, 48.0, 0.1)
	warm_viewport.add_child(warm_camera)
	warm_camera.look_at(Vector3(0.0, 1.0, 0.0), Vector3.UP)
	warm_camera.current = true
	for _frame in 3:
		await get_tree().process_frame
	await _warm_spawn_views(warm_camera)
	if _warm_aborted(warm_camera):
		_finish_combat_warm(warm_viewport)
		return
	# The player's own rig attacks first and always: its combat clips live on a
	# per-instance AnimationPlayer the card's RemotePlayer puppets cannot warm.
	# Three frames, once (the five other fighters are covered on the card).
	if player != null and is_instance_valid(player) and player.has_method("warm_combat_clips"):
		await player.call("warm_combat_clips")
	if _warm_aborted(warm_camera):
		_finish_combat_warm(warm_viewport)
		return
	await _warm_fountain_view(warm_camera)
	if _warm_aborted(warm_camera):
		_finish_combat_warm(warm_viewport)
		return
	# The two most common hit scenes, in the real world instead of the card's
	# mini world. `_warm_first_clash_vfx` (one scene, called from the countdown
	# before) was the same draw and is gone.
	warm_camera.global_position = Vector3(0.0, -94.0, 8.0)
	warm_camera.look_at(Vector3(0.0, -100.0, 0.0), Vector3.UP)
	for path in FIRST_CLASH_WARM_VFX.slice(0, 2):
		if _warm_aborted(warm_camera):
			break
		var packed := load(path) as PackedScene
		if packed == null:
			continue
		var effect := packed.instantiate() as Node3D
		if effect == null:
			continue
		add_child(effect)
		effect.global_position = Vector3(0.0, -100.0, 0.0)
		effect.visible = true
		_warm_particles(effect)
		for _frame in 3:
			await get_tree().process_frame
		effect.queue_free()
		await get_tree().process_frame
	await _warm_gameplay_props(warm_camera, true)
	_finish_combat_warm(warm_viewport)
	await get_tree().process_frame


## True once the fight is live or the warm camera is gone. Every warm step
## checks this after its await: a warm that keeps spawning rigs, props and VFX
## while the player fights shares the main thread with the match and turns web
## gameplay into a slideshow (2026-11-29).
func _warm_aborted(camera: Camera3D) -> bool:
	return state == "live" or not _alive_warm(camera)


## Shared tail of the combat-world warm: drop its viewport and latch it so the
## same match scene never runs a second heavy pass.
func _finish_combat_warm(warm_viewport: SubViewport) -> void:
	if is_instance_valid(warm_viewport):
		warm_viewport.queue_free()
	_combat_warm_running = false
	_combat_warm_done = true
	if _combat_warm_started_ms > 0:
		print("[CombatWarm] real-world combat warm done in %d ms" % (
			Time.get_ticks_msec() - _combat_warm_started_ms
		))


## Both base spawn clusters with the real heroes and their weapons.
func _warm_spawn_views(camera: Camera3D) -> void:
	var views := [
		[Vector3(0.0, 2.6, BASE_POSITION_Z - 7.6), Vector3(0.0, 1.2, BASE_POSITION_Z - 0.6)],
		[Vector3(0.0, 2.6, -BASE_POSITION_Z + 7.6), Vector3(0.0, 1.2, -BASE_POSITION_Z + 0.6)],
	]
	for view in views:
		if _warm_aborted(camera):
			return
		camera.global_position = view[0]
		camera.look_at(view[1], Vector3.UP)
		for _frame in 2:
			await get_tree().process_frame
		if _warm_aborted(camera):
			return


## The fountain corner: the props and the OmniLight that lights them.
func _warm_fountain_view(camera: Camera3D) -> void:
	if gold_fountain == null or not is_instance_valid(gold_fountain) or _warm_aborted(camera):
		return
	var center := gold_fountain.global_position
	camera.global_position = center + Vector3(-7.0, 3.8, 7.0)
	camera.look_at(center + Vector3(0.0, 1.1, 0.0), Vector3.UP)
	for _frame in 2:
		await get_tree().process_frame
	if _warm_aborted(camera):
		return


## Everything that is spawned on demand during a match but is not one of the
## six hit scenes: shell, shard, coin, blessing, crit ring, numbers, remotes.
## `confirm_only` stops after the shell/coin/shard blocks: those are the real
## match nodes with materials no other world can build. The rest (rune, rings,
## clips, numbers, pools, remotes) is drawn by the battle card in the matching
## environment when `_card_warmed` is set.
func _warm_gameplay_props(camera: Camera3D, confirm_only := false) -> void:
	if _warm_aborted(camera):
		return
	_prepare_crystal_node()
	var origin := Vector3(0.0, -100.0, 0.0)
	camera.global_position = Vector3(0.0, -94.0, 8.0)
	camera.look_at(Vector3(0.0, -100.0, 0.0), Vector3.UP)

	# Shell: model, aura torus, health-bar shader and its Label3D "ОБОЛОЧКА",
	# lit by the shell's own OmniLight exactly like the 6:00 spawn.
	if shell_pool != null and is_instance_valid(shell_pool) and not shell_pool.alive:
		var parked := shell_pool.global_position
		shell_pool.global_position = origin
		shell_pool.visible = true
		shell_pool.scale = Vector3.ONE
		if shell_pool.health_fill != null:
			shell_pool.health_fill.visible = true
		for _frame in 3:
			await get_tree().process_frame
		shell_pool.visible = false
		shell_pool.global_position = parked
		if _warm_aborted(camera):
			return

	# Gold coin: the shared mesh/material used by all 30 fountain coins.
	if _ensure_gold_coin_assets():
		var coin := _new_gold_coin()
		coin.global_position = origin + Vector3(1.6, 0.0, 0.0)
		coin.visible = true
		for _frame in 2:
			await get_tree().process_frame
		coin.queue_free()
		if _warm_aborted(camera):
			return

	# Shard/crystal with its emissive material copy, OmniLight and ground glow.
	var crystal := crystal_node
	var crystal_was_visible := crystal != null and is_instance_valid(crystal) and crystal.visible
	var crystal_parked := Vector3.ZERO
	if crystal != null and is_instance_valid(crystal):
		crystal_parked = crystal.global_position
		crystal.global_position = origin + Vector3(-1.8, 0.0, 0.0)
		crystal.visible = true
		# Carry halo: built lazily on the first pickup (its own additive mesh and
		# pulse), so draw it once here instead of when a player grabs the shard.
		_update_crystal_carry_glow(true)
		for _frame in 2:
			await get_tree().process_frame
		_update_crystal_carry_glow(false)
		crystal.visible = crystal_was_visible
		crystal.global_position = crystal_parked
		if _warm_aborted(camera):
			return

	if confirm_only:
		return

	# Golden Blessing rune (shared material in FxUtils) + its omni glow.
	var rune := FxUtils.blessing_rune(2.8)
	rune.position = origin + Vector3(0.0, 0.12, 0.0)
	add_child(rune)
	var rune_light: OmniLight3D = null
	if not DeviceProfile.mobile_ui:
		rune_light = OmniLight3D.new()
		rune_light.light_color = Color(1.0, 0.72, 0.2)
		rune_light.light_energy = 2.2
		rune_light.omni_range = 4.0
		rune_light.position = origin + Vector3(0.0, 0.6, 0.0)
		add_child(rune_light)
	for _frame in 2:
		await get_tree().process_frame
	rune.queue_free()
	if rune_light != null:
		rune_light.queue_free()
	if _warm_aborted(camera):
		return

	# CriticalBuffRing: FxUtils ShaderMaterial built on the first `crit_buff`
	# cast, per hero (bots cast it too). Draw one frame for every fighter.
	var ring_heroes: Array = []
	for hero in heroes:
		if not is_live_hero(hero) or not hero.has_method("_set_crit_buff_ring"):
			continue
		hero.call("_set_crit_buff_ring", true)
		ring_heroes.append(hero)
	if ring_heroes.is_empty() and player != null and is_instance_valid(player) and player.has_method("_set_crit_buff_ring"):
		player.call("_set_crit_buff_ring", true)
		ring_heroes.append(player)
	for _frame in 1:
		await get_tree().process_frame
	for hero in ring_heroes:
		if hero != null and is_instance_valid(hero):
			hero.call("_set_crit_buff_ring", false)
	if _warm_aborted(camera):
		return

	# Mage LightningStorm ring (ult): FxUtils' soft-ground ShaderMaterial is built
	# on the first storm cast. Draw it on a mage fighter, then leave it hidden.
	var storm_hero: Node3D = null
	for hero in heroes:
		if is_live_hero(hero) and int(hero.hero_class) == HeroUnit.Cls.MAGE:
			storm_hero = hero
			break
	if storm_hero != null and storm_hero.has_method("_set_lightning_storm_ring"):
		storm_hero.call("_set_lightning_storm_ring", true)
		for _frame in 2:
			await get_tree().process_frame
		storm_hero.call("_set_lightning_storm_ring", false)
	if _warm_aborted(camera):
		return

	# Huntress crit channel, bots included. The player-only `warm_crit_cast_visuals`
	# (run later in _run_match_start_warms) never covered a bot's bow, so the
	# first bot crit still built tinted materials and sparks inside the clash.
	for hero in heroes:
		if not is_live_hero(hero) or int(hero.hero_class) != HeroUnit.Cls.FAIRY:
			continue
		if not hero.has_method("warm_crit_cast_visuals_non_player"):
			continue
		await hero.call("warm_crit_cast_visuals_non_player")
		if _warm_aborted(camera):
			return

	# Combat clips on every fighter: WarmupFlow only ever plays the first idle
	# clip, so attack / shot / run / death were evaluated first in the fight.
	for hero in heroes:
		if not is_live_hero(hero) or not hero.has_method("warm_combat_clips"):
			continue
		await hero.call("warm_combat_clips")
		if _warm_aborted(camera):
			return

	# Damage / heal / crit / shell number sizes. All pool labels, the same
	# font/outline/billboard flags used in the fight.
	var number_sizes := [DAMAGE_NUMBER_IN_SIZE, DAMAGE_NUMBER_IN_CRIT_SIZE, 64, 76, DAMAGE_NUMBER_OUT_SIZE, DAMAGE_NUMBER_OUT_CRIT_SIZE, 56]
	var probes: Array[Label3D] = []
	for index in number_sizes.size():
		var label := _acquire_number_label()
		label.text = "0123456789"
		label.font_size = int(number_sizes[index])
		label.modulate = Color(1.0, 0.85, 0.34)
		label.outline_modulate = Color(0.05, 0.03, 0.08, 0.9)
		label.global_position = origin + Vector3(-3.0 + float(index), 0.0, 0.0)
		label.visible = true
		probes.append(label)
	for _frame in 2:
		await get_tree().process_frame
	for label in probes:
		_release_number_label(label)
	if _warm_aborted(camera):
		return

	# Pooled hit spark and stun ring. The first real auto hit links their
	# additive billboard particle programs on the web Compatibility renderer
	# (~5 s measured); they are pool nodes, so nothing else warms them.
	burst(origin + Vector3(0.0, 1.0, 0.0), Color(1.0, 0.8, 0.4), 10)
	ring_fx(origin, Color(1.0, 0.8, 0.4), 1.5)
	# Pooled projectile, both meshes: the fairy bot fires the box "bolt" mesh and
	# the warrior a sphere. Nothing draws a projectile before the first shot.
	var bolt_probe: MeshInstance3D = null
	for entry in projectile_pool:
		var projectile_node := entry.get("node") as MeshInstance3D
		if projectile_node == null or projectile_bolt_mesh == null:
			continue
		projectile_node.mesh = projectile_bolt_mesh
		projectile_node.global_position = origin + Vector3(2.4, 0.0, 0.0)
		projectile_node.visible = true
		bolt_probe = projectile_node
		break
	for _frame in 3:
		await get_tree().process_frame
	for entry in burst_pool:
		var burst_node := entry.get("node") as CPUParticles3D
		if burst_node != null:
			burst_node.emitting = false
			burst_node.visible = false
	if bolt_probe != null and is_instance_valid(bolt_probe):
		bolt_probe.visible = false
		bolt_probe.mesh = projectile_mesh
	if _warm_aborted(camera):
		return

	# A RemotePlayer of every skin a match can show: the puppet rig, the gear it
	# falls back to and the 2D name/HP tag that a second human brings into the
	# match. It owns its own viewport, so a network client can run it before the
	# roster is built (see _setup_network_play).
	await _warm_remote_bodies()


## Draws one RemotePlayer puppet per entry of RemoteWarmBodies.BODIES in the real
## match world: first at y = -100 (body, gear, tag, HP bar), then with the warm
## camera over a real spawn point, so the directional shadow pass links the
## depth program for a caster inside the light's shadow range too.
##
## The old pass drew only three puppets with `team = class % 2`, so the Dark
## minion (5) and skeleton rogue (6) were never drawn in the real world: half of
## every roster linked its body and fallback gear on the first fight frame.
func _warm_remote_bodies() -> void:
	if _remote_warm_done:
		return
	if _remote_warm_running:
		# Another caller (start_match) owns the pass: wait for it instead of
		# drawing a second set of puppets next to it.
		var gate := Time.get_ticks_msec() + WARM_REMOTE_BUDGET_MS + 4000
		while _remote_warm_running and not _remote_warm_done and Time.get_ticks_msec() < gate:
			await get_tree().process_frame
			if not is_inside_tree():
				return
		return
	if state == "live" or tutorial_mode or not is_inside_tree():
		return
	_remote_warm_running = true
	var started := Time.get_ticks_msec()
	var deadline := started + WARM_REMOTE_BUDGET_MS
	var warm_viewport := SubViewport.new()
	warm_viewport.name = "RemoteWarmViewport"
	warm_viewport.size = Vector2i(192, 192)
	warm_viewport.own_world_3d = false
	warm_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(warm_viewport)
	var camera := Camera3D.new()
	camera.fov = 70.0
	camera.near = 0.1
	camera.far = 250.0
	camera.global_position = Vector3(0.0, -94.0, 8.0)
	warm_viewport.add_child(camera)
	camera.look_at(Vector3(0.0, -100.0, 0.0), Vector3.UP)
	camera.current = true
	# Warm-only render layer (1-based index 20, bit 19). A warm puppet goes on
	# it, so the warm camera below draws and links it while the player's camera
	# skips it; hiding the body with `visible` instead made the pass draw
	# nothing and the fight froze again. `camera` here is the warm viewport
	# camera, so the player's one is read through `self.camera`.
	var main_camera: Camera3D = self.camera
	var main_cull_mask := -1
	if main_camera != null and is_instance_valid(main_camera):
		main_cull_mask = main_camera.cull_mask
		main_camera.set_cull_mask_value(20, false)
	camera.set_cull_mask_value(20, true)
	var origin := Vector3(0.0, -100.0, 0.0)
	var drawn := 0
	var truncated := false
	for _frame in 2:
		await get_tree().process_frame
	for body in RemoteWarmBodies.BODIES:
		if state == "live" or not _alive_warm(camera):
			break
		if Time.get_ticks_msec() > deadline:
			truncated = true
			break
		var cls := int(body.get("cls", 0))
		var team := clampi(int(body.get("team", 0)), 0, 1)
		var remote := REMOTE_PLAYER_SCRIPT.new() as Node3D
		if remote == null:
			continue
		var spawn := origin + Vector3(-2.0 + 2.0 * float(cls), 0.0, 0.0)
		remote.name = "WarmRemoteBody%d" % drawn
		remote.set("game", self)
		add_child(remote)
		remote.call("setup", 900000 + drawn, {
			"name": "Warm %d" % drawn,
			"class": cls,
			"team": team,
			"skin_id": int(body.get("skin", 0)),
			"weapon_id": int(body.get("weapon", 0)),
			"shield_id": int(body.get("shield", 0)),
			"bot": false,
			"alive": true,
			"has_state": true,
			"position": spawn,
			"rotation": 0.0,
		})
		remote.global_position = spawn
		# Every visual of the puppet (body, held gear, blob shadow) goes on the
		# warm-only layer before the first draw: the main camera has that bit
		# cleared for the whole pass, the warm camera has it set. The mask is
		# exclusive (bit 19 = layer 20, layer 1 dropped): masks are OR-ed, so a
		# mesh left on layer 1 would still be drawn by the player's camera.
		for visual in remote.find_children("*", "VisualInstance3D", true, false):
			(visual as VisualInstance3D).layers = 1 << 19
		# The fog rule would hide an enemy warm body's nickname and HP bar (the
		# body is at y=-100, no ally within 10 m). RemotePlayer._refresh_visibility
		# exempts warm ids; call it once so the tag is built for this draw (the 2D
		# tag itself stays hidden until live).
		remote.call("_refresh_visibility")
		for _frame in 3:
			await get_tree().process_frame
		# Attack / shot / run / death on this rig: the warm only draws idle, so a
		# puppet's first real attack would evaluate those tracks mid-fight.
		if Time.get_ticks_msec() <= deadline:
			await remote.call("warm_combat_clips")
		# Shadow pass: Godot only links the depth/shadow variant for a caster
		# inside the light's shadow range and in front of a camera. At y=-100 the
		# body is out of the light's frustum, so the first real hero's shadow
		# still linked two programs mid-fight (~5 s on the web Compatibility
		# renderer). Move the WARM camera (not the puppet) over a real spawn spot
		# and draw the same body there for two frames: the shadow links through
		# this hidden viewport and the player never sees a duplicate doll.
		camera.global_position = Vector3(0.0, 2.6, BASE_POSITION_Z - 7.6)
		camera.look_at(Vector3(0.0, 1.2, BASE_POSITION_Z - 0.6), Vector3.UP)
		var spot: Vector3 = network_spot_for(team, cls)
		remote.global_position = Vector3(spot.x, 0.76, spot.z)
		remote.call("_refresh_visibility")
		for _frame in 2:
			await get_tree().process_frame
		remote.queue_free()
		await get_tree().process_frame
		camera.global_position = Vector3(0.0, -94.0, 8.0)
		camera.look_at(origin, Vector3.UP)
		drawn += 1
	# The pass is over (or was cut short by the budget/live gate): give the
	# player's camera its cull mask back before the warm viewport goes away.
	if main_cull_mask >= 0 and main_camera != null and is_instance_valid(main_camera):
		main_camera.cull_mask = main_cull_mask
	if is_instance_valid(warm_viewport):
		warm_viewport.queue_free()
	_remote_warm_done = true
	_remote_warm_running = false
	# Bodies that arrived during the warm are built now, with every program hot.
	_drain_pending_remote_bodies()
	print("[RemoteWarm] bodies=%d/%d in %d ms%s" % [
		drawn, RemoteWarmBodies.BODIES.size(), Time.get_ticks_msec() - started,
		" (budget hit)" if truncated else "",
	])


## Builds the bodies that were held back while the warm owned the frame.
func _drain_pending_remote_bodies() -> void:
	if _remote_pending.is_empty():
		return
	var pending := _remote_pending
	_remote_pending = {}
	for player_id in pending.keys():
		_on_remote_player_joined(int(player_id), pending[player_id])


func _alive_warm(camera: Camera3D) -> bool:
	return is_inside_tree() and camera != null and is_instance_valid(camera)


## Starts every particle system inside a warm effect. A draw alone links the
## surface shader; the particle process/velocity programs are linked on the first
## simulation step, which is why the first real burst used to block the main
## thread (~2.3 s per program on the web Compatibility renderer).
func _warm_particles(effect: Node) -> void:
	if effect == null:
		return
	for particles in effect.find_children("*", "GPUParticles3D", true, false):
		(particles as GPUParticles3D).emitting = true
	for particles in effect.find_children("*", "CPUParticles3D", true, false):
		(particles as CPUParticles3D).emitting = true


func _warm_first_clash_vfx() -> void:
	# One main-world render of the cheap hit scene used by all mobile bot and
	# auto attacks. The class-select panel still covers the screen here, so
	# its one-time shader compile is hidden instead of freezing the clash.
	var warm_viewport := SubViewport.new()
	warm_viewport.name = "FirstClashWarmup"
	warm_viewport.size = Vector2i(128, 128)
	warm_viewport.own_world_3d = false
	warm_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(warm_viewport)
	var warm_camera := Camera3D.new()
	warm_camera.fov = 60.0
	warm_camera.near = 0.1
	warm_camera.far = 50.0
	warm_camera.position = Vector3(0.0, -94.0, 8.0)
	warm_viewport.add_child(warm_camera)
	warm_camera.look_at(Vector3(0.0, -100.0, 0.0), Vector3.UP)
	warm_camera.current = true
	var packed := load("res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/hit/vfx_hit_01.tscn") as PackedScene
	if packed != null:
		var effect := packed.instantiate() as Node3D
		if effect != null:
			add_child(effect)
			effect.global_position = Vector3(0.0, -100.0, 0.0)
			effect.visible = true
			_warm_particles(effect)
			for _frame in 3:
				await get_tree().process_frame
			effect.queue_free()
	if is_instance_valid(warm_viewport):
		warm_viewport.queue_free()
	await get_tree().process_frame


func _start_first_clash_warm() -> void:
	if _clash_warm_running or _clash_warm_done:
		return
	_clash_warm_running = true
	call_deferred("_warm_first_clash_world")


func _warm_first_clash_world() -> void:
	# One real-world draw of every first-clash asset. WarmupFlow already warms
	# these in a hidden viewport with its own World3D; on the Compatibility
	# renderer that was not the same pipeline state as the match (environment,
	# depth-test flag of the damage-number Label3D), so the first hit still
	# froze for 45-80 ms. Everything here is invisible from the match camera
	# (y = -100) and is freed before the match starts.
	#
	# A prewarmed phone/web session already drew the hit scenes in this same
	# renderer, but the E2E run shows the first real hit still compiles there
	# (123 ms frame right after "live"), so the pass stays; the per-effect timer
	# below is what keeps it from bunching into one stall.
	if _clash_warm_done:
		_clash_warm_running = false
		return
	if not is_inside_tree():
		_clash_warm_running = false
		return
	var started := Time.get_ticks_msec()
	var warm_viewport := SubViewport.new()
	warm_viewport.name = "FirstClashWarmViewport"
	warm_viewport.size = Vector2i(192, 192)
	warm_viewport.own_world_3d = false
	warm_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(warm_viewport)
	var warm_camera := Camera3D.new()
	warm_camera.fov = 70.0
	warm_camera.near = 0.1
	warm_camera.far = 60.0
	warm_camera.position = Vector3(0.0, -94.0, 8.0)
	warm_viewport.add_child(warm_camera)
	warm_camera.look_at(Vector3(0.0, -100.0, 0.0), Vector3.UP)
	warm_camera.current = true
	for _frame in 2:
		await get_tree().process_frame

	var warm_index := 0
	for path in FIRST_CLASH_WARM_VFX:
		# The match can go live while this runs (start_match no longer waits for
		# the warm). A further scene would then instantiate and compile inside the
		# first seconds of the fight, which is exactly what this warm exists to
		# prevent, so stop there: the first hit scene below is already warm and
		# the remaining ones belong to ultimates that come much later.
		if state == "live":
			break
		# One effect per quiet frame: six instantiates + draws in back-to-back
		# frames were a 50-80 ms stall each on a phone. The first (most common)
		# hit scene still runs immediately, so the match can reach "live" right
		# away; the rest fill in behind the class-select panel.
		if warm_index > 0:
			await get_tree().create_timer(0.15).timeout
		warm_index += 1
		var packed := load(path) as PackedScene
		if packed == null:
			continue
		var effect := packed.instantiate() as Node3D
		if effect == null:
			continue
		add_child(effect)
		effect.global_position = Vector3(0.0, -100.0, 0.0)
		effect.visible = true
		# Reproduce spawn_vfx(): tinted emission and a lit OmniLight compile the
		# same material/light variants as the real hit.
		for node in effect.find_children("*", "GeometryInstance3D", true, false):
			var material := node.get("material_override") as StandardMaterial3D
			if material != null:
				material.emission_enabled = true
				material.emission = Color.WHITE
				material.emission_energy_multiplier = 1.6
		for node in effect.find_children("*", "Light3D", true, false):
			var light := node as Light3D
			light.light_energy = 2.0
			light.light_color = Color(1.0, 0.8, 0.4)
		for node in effect.find_children("*", "GPUParticles3D", true, false):
			var particles := node as GPUParticles3D
			particles.emitting = true
		for node in effect.find_children("*", "CPUParticles3D", true, false):
			var particles := node as CPUParticles3D
			particles.emitting = true
		for node in effect.find_children("*", "AnimationPlayer", true, false):
			var anim := node as AnimationPlayer
			if anim.has_animation("main"):
				anim.play("main")
		for _frame in 2:
			await get_tree().process_frame
		effect.queue_free()
		await get_tree().process_frame

	# Damage / heal / crit numbers: the same Label3D configuration damage_number
	# and heal_number use. no_depth_test and outline_size are part of the
	# pipeline state, so the warm must match them exactly.
	for probe in [
		[DAMAGE_NUMBER_IN_SIZE, "0123456789"],
		[DAMAGE_NUMBER_IN_CRIT_SIZE, "0123456789"],
		[64, "0123456789"],
		[76, "0123456789"],
		[DAMAGE_NUMBER_OUT_SIZE, "0123456789"],
		[DAMAGE_NUMBER_OUT_CRIT_SIZE, "0123456789"],
		[56, "+0123456789"],
	]:
		var label := Label3D.new()
		label.text = String(probe[1])
		label.font = UI_FONT
		label.font_size = int(probe[0])
		label.pixel_size = 0.008
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.outline_size = 12
		label.outline_modulate = Color(0.05, 0.03, 0.08, 0.9)
		label.modulate = Color(1.0, 0.92, 0.65)
		add_child(label)
		label.global_position = Vector3(0.0, -100.0, 0.0)
		for _frame in 2:
			await get_tree().process_frame
		label.queue_free()
		await get_tree().process_frame

	# First stun paints a fallback-font Label3D plus the emissive torus ring
	# (hero.gd _build_stun_indicator).
	var stun_label := Label3D.new()
	stun_label.text = "СТАН"
	stun_label.font = ThemeDB.fallback_font
	stun_label.font_size = 44
	stun_label.pixel_size = 0.0055
	stun_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	stun_label.no_depth_test = true
	stun_label.outline_size = 12
	stun_label.outline_modulate = Color(0.0, 0.0, 0.0, 1.0)
	stun_label.modulate = Color(1.0, 0.82, 0.25)
	add_child(stun_label)
	stun_label.global_position = Vector3(0.0, -100.0, 0.0)
	var stun_ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.55
	torus.outer_radius = 0.72
	torus.rings = 24
	torus.ring_segments = 8
	stun_ring.mesh = torus
	var ring_material := StandardMaterial3D.new()
	ring_material.albedo_color = Color(1.0, 0.8, 0.25)
	ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_material.emission_enabled = true
	ring_material.emission = Color(1.0, 0.65, 0.15)
	ring_material.emission_energy_multiplier = 2.0
	stun_ring.material_override = ring_material
	add_child(stun_ring)
	stun_ring.global_position = Vector3(0.0, -100.0, 0.0)
	for _frame in 2:
		await get_tree().process_frame
	stun_label.queue_free()
	stun_ring.queue_free()
	await get_tree().process_frame

	# Ability/pool visuals: pooled bursts, rings, root spikes, shell beams,
	# projectiles and the per-cast lightning/crack meshes are all invisible
	# until the first skill, so their pipelines were never drawn. Show the real
	# pool nodes once at y=-100 (no gameplay state touched), then hide them.
	#
	# Only while the match is not live yet: the warm may now outlive "live"
	# (start_match no longer waits for it), and hiding a pool node that a real
	# skill is playing, or resetting the earthquake timer of a real ultimate,
	# would break the fight it is supposed to protect.
	# The pools are built later in _ready; the first-clash warm runs deferred
	# and may reach this point first. Wait for them (bounded) so the pooled
	# lightning/rings/beams actually get their one real-world draw here.
	var pools_deadline := Time.get_ticks_msec() + 3000
	while not _pools_ready and Time.get_ticks_msec() < pools_deadline:
		await get_tree().process_frame
		if not is_inside_tree():
			return
	if state == "live":
		_finish_first_clash_warm(warm_viewport, started)
		return
	for entry in burst_pool:
		var burst_node := entry["node"] as CPUParticles3D
		if burst_node == null:
			continue
		burst_node.global_position = Vector3(0.0, -100.0, 0.0)
		burst_node.visible = true
		burst_node.emitting = true
	for entry in ring_pool:
		var ring_node := entry["node"] as MeshInstance3D
		if ring_node != null:
			ring_node.global_position = Vector3(0.0, -100.0, 0.0)
			ring_node.visible = true
	for entry in root_spike_pool:
		var spike_node := entry["node"] as MeshInstance3D
		if spike_node != null:
			spike_node.global_position = Vector3(0.0, -100.0, 0.0)
			spike_node.visible = true
	for entry in shell_beam_pool:
		var beam_node := entry["node"] as MeshInstance3D
		if beam_node != null:
			beam_node.global_position = Vector3(0.0, -100.0, 0.0)
			beam_node.visible = true
	for entry in projectile_pool:
		var projectile_node := entry["node"] as MeshInstance3D
		if projectile_node != null:
			projectile_node.global_position = Vector3(0.0, -100.0, 0.0)
			projectile_node.visible = true
	# The two per-cast meshes that are built from scratch in the first ult.
	lightning_strike_fx(Vector3(0.0, -100.0, 0.0))
	earthquake_fx(Vector3(0.0, -100.0, 0.0), 1.0, 0.12)
	for _frame in 2:
		await get_tree().process_frame
	earthquake_timer = 0.0
	earthquake_intensity = 0.0
	for entry in burst_pool:
		var burst_node := entry["node"] as CPUParticles3D
		if burst_node != null:
			burst_node.emitting = false
			burst_node.visible = false
	for entry in ring_pool:
		var ring_node := entry["node"] as MeshInstance3D
		if ring_node != null:
			ring_node.visible = false
	for entry in root_spike_pool:
		var spike_node := entry["node"] as MeshInstance3D
		if spike_node != null:
			spike_node.visible = false
	for entry in shell_beam_pool:
		var beam_node := entry["node"] as MeshInstance3D
		if beam_node != null:
			beam_node.visible = false
	for entry in projectile_pool:
		var projectile_node := entry["node"] as MeshInstance3D
		if projectile_node != null:
			projectile_node.visible = false

	# The first kill feed row loads the dark faction icon and builds the light
	# cross texture lazily. Pre-cache both (HUD is untouched).
	if hud != null and is_instance_valid(hud):
		hud.call("_team_icon", 0)
		hud.call("_team_icon", 1)

	_finish_first_clash_warm(warm_viewport, started)


## Shared tail of the first-clash warm: drop the warm viewport, mark the warm
## done and report its cost.
func _finish_first_clash_warm(warm_viewport: SubViewport, started: int) -> void:
	if is_instance_valid(warm_viewport):
		warm_viewport.queue_free()
	_clash_warm_done = true
	_clash_warm_running = false
	first_clash_warm_ms = Time.get_ticks_msec() - started
	if CombatProfiler.enabled:
		print("[ClashWarm] real-world first-clash warm done in %d ms" % first_clash_warm_ms)


func _warm_tutorial_assets() -> void:
	# Runs deferred while the welcome card is on screen. The lesson's own bodies
	# come first now (the player's side skin + the three Dark defaults the bots
	# wear), then the duel Huntress, the Warrior skill ring, the Mage and the
	# ally Huntress. No HeroUnit, no heroes/tutorial_bots entry: only the real
	# rigs are rendered once off-screen, so the first spawn does not compile them.
	#
	# Light rigs plus the three Dark skins every tutorial bot wears, on purpose:
	# the heavy _warm_combat_world/_warm_first_clash_vfx passes are match-only.
	# Started from here they ran a second always-updating viewport of the real
	# world plus their rigs, props and VFX while the lesson was already live, and
	# the web tutorial dropped to 2 FPS (2026-11-29).
	if not tutorial_mode:
		return
	# One hidden viewport at a time: the first-cast warm owns the first seconds
	# of the run to the center, this model warm finishes the rest of the recess.
	# The wait is short on purpose: _warm_tutorial_rigs warmed the bodies that
	# are on screen first before the spawn, so this pass is the remainder.
	var cast_gate := Time.get_ticks_msec() + 2500
	while _tutorial_cast_warm_running and Time.get_ticks_msec() < cast_gate:
		await get_tree().process_frame
		if not is_inside_tree():
			return
	# Never draw next to the duel / a live fight.
	if _tutorial_warm_aborted():
		return
	_tutorial_asset_warm_running = true
	var started := Time.get_ticks_msec()
	var warm_team := int(player.team) if player != null and is_instance_valid(player) else 0
	await _warm_skin_models(_tutorial_skin_ids(warm_team))
	await _warm_class_models([HeroUnit.Cls.FAIRY, HeroUnit.Cls.WARRIOR])
	if not _tutorial_warm_aborted():
		if player != null and is_instance_valid(player):
			player.call("_set_crit_buff_ring", true)
			player.call("_set_crit_buff_ring", false)
		await _warm_class_models([HeroUnit.Cls.MAGE])
	_tutorial_asset_warm_running = false
	print("[Tutorial] warmup done ms=%d" % (Time.get_ticks_msec() - started))


## Tutorial first-cast warm. The lesson deliberately skips _warm_combat_world and
## _warm_first_clash_vfx (match-only: a second always-updating viewport next to a
## live lesson took the web tutorial to 2 FPS, 2026-11-29). On Compatibility that
## left the first skill, the first auto attack, the first projectile/root/beam
## and the first damage number to link their programs inside the duel (0.1-2.3 s
## each). This pass draws exactly that set in the REAL tutorial world
## (own_world_3d = false) at y = -100, UPDATE_ONCE, one asset per frame with a
## short gap, only while the player runs to the arena center, and it stops itself
## at the first combat stage.
func _warm_tutorial_first_cast() -> void:
	if not tutorial_mode or not is_inside_tree():
		return
	if _tutorial_cast_warm_running or _tutorial_cast_warm_done:
		return
	_tutorial_cast_warm_running = true
	var started := Time.get_ticks_msec()
	# The pools are built in _ready; a fast start can get here before that.
	var pools_deadline := Time.get_ticks_msec() + 1500
	while not _pools_ready and Time.get_ticks_msec() < pools_deadline:
		await get_tree().process_frame
		if not is_inside_tree():
			_tutorial_cast_warm_running = false
			return
	if _tutorial_warm_aborted():
		_tutorial_cast_warm_running = false
		return
	var origin := Vector3(0.0, -100.0, 0.0)
	var vp := SubViewport.new()
	vp.name = "TutorialCastWarmup"
	vp.size = Vector2i(128, 128)
	vp.own_world_3d = false
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(vp)
	_tutorial_cast_warm_vp = vp
	var warm_camera := Camera3D.new()
	warm_camera.fov = 70.0
	warm_camera.near = 0.1
	warm_camera.far = 60.0
	vp.add_child(warm_camera)
	warm_camera.global_position = Vector3(0.0, -94.0, 8.0)
	warm_camera.look_at(origin, Vector3.UP)
	warm_camera.current = true
	await _tutorial_warm_frame()

	# 1. The six hit scenes hero.spawn_vfx() picks from: the warrior's first
	# skill (hit_02), the fairy bot's bolt impact and every bigger hit.
	for path in FIRST_CLASH_WARM_VFX:
		if _tutorial_warm_aborted():
			break
		var packed := load(path) as PackedScene
		if packed == null:
			continue
		var effect := packed.instantiate() as Node3D
		if effect == null:
			continue
		add_child(effect)
		effect.global_position = origin
		effect.visible = true
		# A draw alone links the surface shader; the particle process program is
		# linked by the first simulation step (game.gd _warm_particles).
		_warm_particles(effect)
		# The exact state spawn_vfx() sets on a live hit: tinted emission, a lit
		# OmniLight and the authored `main` clip.
		for node in effect.find_children("*", "GeometryInstance3D", true, false):
			var material := node.get("material_override") as StandardMaterial3D
			if material != null:
				material.emission_enabled = true
				material.emission = Color.WHITE
				material.emission_energy_multiplier = 1.6
		for node in effect.find_children("*", "Light3D", true, false):
			var light := node as Light3D
			light.light_energy = 2.0
			light.light_color = Color(1.0, 0.8, 0.4)
		for node in effect.find_children("*", "AnimationPlayer", true, false):
			var anim := node as AnimationPlayer
			if anim.has_animation("main"):
				anim.play("main")
		await _tutorial_warm_frame()
		await _tutorial_warm_frame()
		effect.queue_free()
		await get_tree().process_frame
		await get_tree().create_timer(0.13).timeout

	# The duel can start mid-pass: stop here without latching, the fountain beat
	# calls this again and finishes the set in the next calm window.
	if _tutorial_warm_aborted():
		_abort_tutorial_cast_warm()
		return

	# 2. Pooled skill visuals: bursts, rings, root spikes, shell beams and
	# projectiles are invisible until the first cast, so nothing else draws them.
	if _pools_ready:
		for entry in burst_pool:
			var burst_node := entry.get("node") as CPUParticles3D
			if burst_node != null:
				burst_node.global_position = origin
				burst_node.visible = true
				burst_node.emitting = true
		for entry in ring_pool:
			var ring_node := entry.get("node") as MeshInstance3D
			if ring_node != null:
				ring_node.global_position = origin
				ring_node.visible = true
		for entry in root_spike_pool:
			var spike_node := entry.get("node") as MeshInstance3D
			if spike_node != null:
				spike_node.global_position = origin
				spike_node.visible = true
		for entry in shell_beam_pool:
			var beam_node := entry.get("node") as MeshInstance3D
			if beam_node != null:
				beam_node.global_position = origin
				beam_node.visible = true
		var bolt_drawn := false
		for entry in projectile_pool:
			var projectile_node := entry.get("node") as MeshInstance3D
			if projectile_node == null:
				continue
			# The fairy bot fires the box bolt mesh; the warrior a sphere.
			if not bolt_drawn and projectile_bolt_mesh != null:
				projectile_node.mesh = projectile_bolt_mesh
				bolt_drawn = true
			else:
				projectile_node.mesh = projectile_mesh
			projectile_node.global_position = origin + Vector3(0.5, 0.0, 0.0)
			projectile_node.visible = true
		await _tutorial_warm_frame()
		await _tutorial_warm_frame()
		for entry in burst_pool:
			var burst_node := entry.get("node") as CPUParticles3D
			if burst_node != null:
				burst_node.emitting = false
				burst_node.visible = false
		for entry in ring_pool:
			var ring_node := entry.get("node") as MeshInstance3D
			if ring_node != null:
				ring_node.visible = false
		for entry in root_spike_pool:
			var spike_node := entry.get("node") as MeshInstance3D
			if spike_node != null:
				spike_node.visible = false
		for entry in shell_beam_pool:
			var beam_node := entry.get("node") as MeshInstance3D
			if beam_node != null:
				beam_node.visible = false
		for entry in projectile_pool:
			var projectile_node := entry.get("node") as MeshInstance3D
			if projectile_node != null:
				projectile_node.visible = false
				projectile_node.mesh = projectile_mesh

	# 3. Damage/heal/shell numbers, the stun label and its emissive torus. Same
	# Label3D configuration damage_number/heal_number use (no_depth_test and
	# outline_size are part of the pipeline state).
	if not _tutorial_warm_aborted():
		var numbers: Array[Label3D] = []
		for probe in [
			[DAMAGE_NUMBER_IN_SIZE, "0123456789"],
			[DAMAGE_NUMBER_IN_CRIT_SIZE, "0123456789"],
			[DAMAGE_NUMBER_OUT_SIZE, "0123456789"],
			[DAMAGE_NUMBER_OUT_CRIT_SIZE, "0123456789"],
			[64, "0123456789"],
			[76, "0123456789"],
			[56, "+0123456789"],
		]:
			var label := Label3D.new()
			label.text = String(probe[1])
			label.font = UI_FONT
			label.font_size = int(probe[0])
			label.pixel_size = 0.008
			label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			label.no_depth_test = true
			label.outline_size = 12
			label.outline_modulate = Color(0.05, 0.03, 0.08, 0.9)
			label.modulate = Color(1.0, 0.92, 0.65)
			add_child(label)
			label.global_position = origin + Vector3(-3.0 + float(numbers.size()), 0.0, 0.0)
			numbers.append(label)
		var stun_label := Label3D.new()
		stun_label.text = "СТАН"
		stun_label.font = ThemeDB.fallback_font
		stun_label.font_size = 44
		stun_label.pixel_size = 0.0055
		stun_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		stun_label.no_depth_test = true
		stun_label.outline_size = 12
		stun_label.outline_modulate = Color(0.0, 0.0, 0.0, 1.0)
		stun_label.modulate = Color(1.0, 0.82, 0.25)
		add_child(stun_label)
		stun_label.global_position = origin
		var stun_ring := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 0.55
		torus.outer_radius = 0.72
		torus.rings = 24
		torus.ring_segments = 8
		stun_ring.mesh = torus
		var ring_material := StandardMaterial3D.new()
		ring_material.albedo_color = Color(1.0, 0.8, 0.25)
		ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring_material.emission_enabled = true
		ring_material.emission = Color(1.0, 0.65, 0.15)
		ring_material.emission_energy_multiplier = 2.0
		stun_ring.material_override = ring_material
		add_child(stun_ring)
		stun_ring.global_position = origin
		await _tutorial_warm_frame()
		await _tutorial_warm_frame()
		for label in numbers:
			label.queue_free()
		stun_label.queue_free()
		stun_ring.queue_free()
		await get_tree().process_frame

	# 4. Off-screen gameplay props the lesson shows later: the shard (tutorial
	# build: mesh only), the blessing rune and the crit-buff ground glow.
	if not _tutorial_warm_aborted():
		_prepare_crystal_node()
		var crystal := crystal_node
		if crystal != null and is_instance_valid(crystal):
			var crystal_was_visible := crystal.visible
			var crystal_parked := crystal.global_position
			crystal.global_position = origin + Vector3(-1.8, 0.0, 0.0)
			crystal.visible = true
			await _tutorial_warm_frame()
			await _tutorial_warm_frame()
			crystal.visible = crystal_was_visible
			crystal.global_position = crystal_parked
		var rune := FxUtils.blessing_rune(2.8)
		rune.position = origin + Vector3(0.0, 0.12, 0.0)
		add_child(rune)
		var crit_glow := FxUtils.soft_ground_glow(1.9, Color(1.0, 0.72, 0.2, 0.9), 0.0, 0.5)
		crit_glow.position = origin
		add_child(crit_glow)
		await _tutorial_warm_frame()
		await _tutorial_warm_frame()
		rune.queue_free()
		crit_glow.queue_free()
		await get_tree().process_frame

	# Everything above was drawn in the real world, so the progressive warm must
	# not repeat it later in the lesson or in the next match search.
	if _tutorial_warm_aborted():
		_abort_tutorial_cast_warm()
		return
	WarmScheduler.mark_bundle_done([
		"vfx:res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/hit/vfx_hit_01.tscn",
		"vfx:res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/hit/vfx_hit_02.tscn",
		"vfx:res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/big_impact/vfx_big_impact_01.tscn",
		"vfx:res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/big_impact/vfx_big_impact_02.tscn",
		"vfx:res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/impact/vfx_impact_01.tscn",
		"vfx:res://assets/hit_fx/BinbunVFX_Vol2/StylizedHitFX/effects/impact/vfx_impact_02.tscn",
		"probe:burst_particles", "probe:soft_ring", "probe:root_spike",
		"probe:shell_beam", "probe:projectile", "probe:stun_label",
		"probe:stun_ring", "probe:damage_in", "probe:crit_number",
		"probe:damage_58", "probe:damage_64", "probe:damage_76",
		"probe:damage_88", "probe:damage_104", "probe:heal_number",
		"probe:crystal", "probe:blessing_rune",
	])
	if _tutorial_cast_warm_vp != null and is_instance_valid(_tutorial_cast_warm_vp):
		_tutorial_cast_warm_vp.queue_free()
	_tutorial_cast_warm_vp = null
	_tutorial_cast_warm_running = false
	_tutorial_cast_warm_done = true
	print("[TutorialWarm] first-cast warm done ms=%d" % (Time.get_ticks_msec() - started))


## One UPDATE_ONCE draw of the hidden tutorial viewport. UPDATE_ONCE (not
## ALWAYS) keeps the warm to a single render per step: an always-updating second
## viewport shared the main thread with the live lesson (2026-11-29).
func _tutorial_warm_frame() -> void:
	if _tutorial_cast_warm_vp != null and is_instance_valid(_tutorial_cast_warm_vp):
		_tutorial_cast_warm_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await get_tree().process_frame


## True once the lesson reached a combat stage, finished or left the tree. Every
## tutorial warm step checks it after its await: the duel must never share a
## frame with a warm draw.
func _tutorial_warm_aborted() -> bool:
	if not tutorial_mode or not is_inside_tree():
		return true
	if tutorial_controller == null or not is_instance_valid(tutorial_controller):
		return false
	if bool(tutorial_controller.get("completed")):
		return true
	return String(tutorial_controller.get("stage")) in TUTORIAL_COMBAT_STAGES


## Drops the tutorial warm viewport without marking the pass done: an aborted
## first-cast warm may resume in the next calm stage (fountain, shop).
func _abort_tutorial_cast_warm() -> void:
	if _tutorial_cast_warm_vp != null and is_instance_valid(_tutorial_cast_warm_vp):
		_tutorial_cast_warm_vp.queue_free()
	_tutorial_cast_warm_vp = null
	_tutorial_cast_warm_running = false


## Shell visual warmed in the real tutorial world in the calm beat before the
## shell lesson: the shell is spawned only at the end of the lesson, so its
## model, aura torus, health-bar shader, "ОБОЛОЧКА" Label3D and OmniLight used to
## link their programs in the `destroy_shell` frame.
func _warm_tutorial_shell() -> void:
	if not tutorial_mode or not is_inside_tree():
		return
	if _tutorial_shell_warm_running or _tutorial_shell_warm_done:
		return
	var shell := shell_pool
	if shell == null or not is_instance_valid(shell) or shell.alive:
		return
	if _tutorial_warm_aborted():
		return
	_tutorial_shell_warm_running = true
	var parked := shell.global_position
	var origin := Vector3(0.0, -100.0, 0.0)
	shell.global_position = origin
	shell.visible = true
	shell.scale = Vector3.ONE
	if shell.health_fill != null:
		shell.health_fill.visible = true
	shell.call("_refresh_health_bar")
	var vp := SubViewport.new()
	vp.name = "TutorialShellWarmup"
	vp.size = Vector2i(160, 160)
	vp.own_world_3d = false
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(vp)
	var cam := Camera3D.new()
	cam.fov = 70.0
	cam.near = 0.1
	cam.far = 80.0
	vp.add_child(cam)
	cam.global_position = Vector3(0.0, -92.0, 9.0)
	cam.look_at(origin + Vector3(0.0, 1.4, 0.0), Vector3.UP)
	cam.current = true
	var completed := true
	for _frame in 3:
		if _tutorial_warm_aborted():
			completed = false
			break
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		await get_tree().process_frame
	if is_instance_valid(vp):
		vp.queue_free()
	# Never touch a shell that the lesson already activated while this ran.
	if not shell.alive:
		shell.call("deactivate")
		shell.global_position = parked
	_tutorial_shell_warm_running = false
	_tutorial_shell_warm_done = true
	if completed:
		WarmScheduler.mark_bundle_done(["probe:shell_label", "probe:shell_light"])
	print("[TutorialWarm] shell warm done=%s" % str(completed))


## Fountain corner or the shop stall drawn from the real camera spot in the calm
## beat before the lesson asks the player to walk there. The props (and the
## fountain's OmniLight / the stall model) normally only come into view when the
## player's camera reaches that corner; the hidden viewport draws them without
## moving or revealing anything in the live world.
func _warm_tutorial_view(which: String) -> void:
	if not tutorial_mode or not is_inside_tree() or _tutorial_view_warm_running:
		return
	var target: Node3D = null
	var offset := Vector3(-7.0, 3.8, 7.0)
	if which == "shop":
		target = get_node_or_null("Arena/Decor/ShopStall") as Node3D
		offset = Vector3(-6.0, 3.4, 6.0)
	else:
		target = gold_fountain
	if target == null or not is_instance_valid(target) or _tutorial_warm_aborted():
		return
	_tutorial_view_warm_running = true
	var vp := SubViewport.new()
	vp.name = "TutorialViewWarmup"
	vp.size = Vector2i(128, 128)
	vp.own_world_3d = false
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(vp)
	var cam := Camera3D.new()
	cam.fov = 70.0
	cam.near = 0.1
	cam.far = 120.0
	vp.add_child(cam)
	cam.global_position = target.global_position + offset
	cam.look_at(target.global_position + Vector3(0.0, 1.1, 0.0), Vector3.UP)
	cam.current = true
	for _frame in 2:
		if _tutorial_warm_aborted():
			break
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		await get_tree().process_frame
	if is_instance_valid(vp):
		vp.queue_free()
	_tutorial_view_warm_running = false



func _enter_tutorial_warm() -> void:
	if not tutorial_mode or not is_inside_tree():
		return
	WarmScheduler.enter_scene(self, "tutorial", _warm_scheduler_calm)


## Combat stages must never share the frame with a warm draw: the scheduler
## simply stops until the lesson is calm again (walking, coins, shop).
func _warm_scheduler_calm() -> bool:
	if not tutorial_mode:
		return false
	# Never run two hidden warm viewports at once: the scheduler waits for the
	# tutorial's own passes (asset models, first cast, shell, fountain/shop).
	if _tutorial_asset_warm_running or _tutorial_cast_warm_running or _tutorial_shell_warm_running or _tutorial_view_warm_running:
		return false
	if shop_open:
		return false
	if hud != null and is_instance_valid(hud):
		var pause_overlay: Variant = hud.get("pause_overlay")
		if pause_overlay is CanvasItem and (pause_overlay as CanvasItem).visible:
			return false
	if state != "live":
		return true
	if tutorial_controller != null and is_instance_valid(tutorial_controller):
		var stage := String(tutorial_controller.get("stage"))
		if stage in TUTORIAL_COMBAT_STAGES:
			return false
	return true


func _warm_class_models(classes: Array) -> void:
	var scenes: Array = []
	for cls in classes:
		var folder := ""
		match int(cls):
			HeroUnit.Cls.WARRIOR:
				folder = "res://art/generated/warrior"
			HeroUnit.Cls.MAGE:
				folder = "res://art/generated/mage"
			HeroUnit.Cls.FAIRY:
				folder = "res://art/generated/fairy"
		if folder.is_empty():
			continue
		var scene_path := folder + "/character.tscn"
		if not ResourceLoader.exists(scene_path):
			continue
		var packed := load(scene_path) as PackedScene
		if packed != null:
			scenes.append(packed)
	await _warm_rig_scenes(scenes)


## Dark-skin rigs the tutorial bots wear (SkinCatalog 5/6/7): the class warm
## above draws the Light rigs only, so the first bot spawn linked the skeleton
## body and its fallback gear inside the lesson.
func _warm_skin_models(skin_ids: Array) -> void:
	var scenes: Array = []
	for skin_id in skin_ids:
		var packed := SkinCatalog.model_scene(int(skin_id))
		if packed != null and not scenes.has(packed):
			scenes.append(packed)
	await _warm_rig_scenes(scenes)


## Skin ids the lesson's first bodies wear: the player's own Warrior side skin
## (a Light skin or 0 = the base human body; on the Dark side the bought
## Skeleton-Warrior or the free minion) and the three free Dark defaults every
## tutorial bot spawns with (5 minion, 6 rogue, 7 skeleton mage).
func _tutorial_skin_ids(team: int) -> Array:
	var ids: Array = []
	var worn := _tutorial_player_skin_id(team)
	if worn > 0:
		ids.append(worn)
	for skin_id in [
		SkinCatalog.default_skin_for_class(HeroUnit.Cls.WARRIOR),
		SkinCatalog.default_skin_for_class(HeroUnit.Cls.FAIRY),
		SkinCatalog.default_skin_for_class(HeroUnit.Cls.MAGE),
	]:
		if not ids.has(int(skin_id)):
			ids.append(int(skin_id))
	return ids


## The player's own Warrior body in this lesson: its side skin id, 0 = the base
## human class body. The same slot HeroUnit asks for, so the warm draws exactly
## what the first spawn will wear.
func _tutorial_player_skin_id(team: int) -> int:
	var key := WeaponCatalog.class_key(HeroUnit.Cls.WARRIOR)
	if key.is_empty():
		return 0
	var equipped := MetaProgression.get_equipped_skin(key, SkinCatalog.team_side(team))
	return SkinCatalog.effective_skin_id(equipped, team, HeroUnit.Cls.WARRIOR)


## Real-world warm of the ONE body the lesson shows first, called from start_match
## BEFORE the player exists. The loading-screen WarmupFlow drew its rigs in its
## own World3D, so the arena's fog/base-light variants were still cold and the
## first Barbarian spawn linked them mid-lesson. Deliberately one model: the
## lesson must still open at once. The skeleton defaults and the class rigs of
## stage 2/3 follow in _warm_tutorial_assets while the player walks to the center.
func _warm_tutorial_rigs(team: int) -> void:
	if not tutorial_mode or not is_inside_tree():
		return
	var worn := _tutorial_player_skin_id(team)
	_tutorial_asset_warm_running = true
	if worn > 0:
		await _warm_skin_models([worn])
	else:
		await _warm_class_models([HeroUnit.Cls.WARRIOR])
	_tutorial_asset_warm_running = false


## Draws each rig scene once at y = -100 through a hidden viewport. Shared by the
## class and the Dark-skin tutorial warms.
func _warm_rig_scenes(scenes: Array) -> void:
	if scenes.is_empty():
		return
	# One draw per body is enough: the pre-spawn pass and the welcome-card pass
	# ask for overlapping lists.
	var fresh: Array = []
	for packed in scenes:
		if packed == null:
			continue
		var key := _rig_scene_key(packed)
		if _tutorial_rig_warmed.has(key) or fresh.has(packed):
			continue
		fresh.append(packed)
	if fresh.is_empty():
		return
	var warm_viewport := SubViewport.new()
	warm_viewport.name = "TutorialClassWarmup"
	warm_viewport.size = Vector2i(192, 192)
	warm_viewport.own_world_3d = false
	warm_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(warm_viewport)
	var warm_camera := Camera3D.new()
	warm_camera.fov = 60.0
	warm_camera.near = 0.1
	warm_camera.far = 50.0
	warm_camera.position = Vector3(0.0, -94.0, 8.0)
	warm_viewport.add_child(warm_camera)
	warm_camera.look_at(Vector3(0.0, -100.0, 0.0), Vector3.UP)
	warm_camera.current = true
	for packed in fresh:
		var model := (packed as PackedScene).instantiate() as Node3D
		if model == null:
			continue
		add_child(model)
		model.global_position = Vector3(0.0, -100.0, 0.0)
		var anim: AnimationPlayer = null
		for node in model.find_children("*", "AnimationPlayer", true, false):
			anim = node as AnimationPlayer
			if anim != null:
				break
		if anim != null:
			var names := anim.get_animation_list()
			var pick := ""
			# Exact clip names: the rigs ship `Idle`, not `idle`. The old
			# lowercase list never matched, so every class warmed
			# `1H_Melee_Attack_Chop` (the first clip in the file) instead of the
			# idle pose.
			for wanted in ["Idle", "Walking_A", "Running_A", "1H_Melee_Attack_Chop", "2H_Melee_Attack_Slice", "1H_Ranged_Shoot", "Spellcast_Shoot"]:
				if names.has(wanted):
					pick = wanted
					break
			if pick.is_empty() and names.size() > 0:
				pick = names[0]
			if not pick.is_empty():
				anim.play(pick)
				anim.seek(0.05, true)
		for _frame in 2:
			await get_tree().process_frame
		_tutorial_rig_warmed[_rig_scene_key(packed)] = true
		model.queue_free()
		await get_tree().process_frame
	if is_instance_valid(warm_viewport):
		warm_viewport.queue_free()
	await get_tree().process_frame


## Stable key of a rig scene: its resource path, or the instance id for a
## PackedScene built in memory (a probe).
func _rig_scene_key(packed: Variant) -> String:
	var packed_scene := packed as PackedScene
	if packed_scene != null and not packed_scene.resource_path.is_empty():
		return String(packed_scene.resource_path)
	return str(packed.get_instance_id()) if packed is Object else str(packed)


func _apply_mobile_quality() -> void:
	var quality := DeviceProfile.effective_quality()
	var viewport := get_viewport()
	if viewport != null and quality != DeviceProfile.QUALITY_HIGH:
		viewport.msaa_3d = Viewport.MSAA_DISABLED
		viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	# Environment, sun/omni shadows and the low-quality light set live in
	# ArenaKit so the warmup flow applies exactly the same budget before its
	# first drawn frame. High quality returns immediately there.
	ArenaKit.apply_quality(self, quality)


func _soften_baked_base_rings() -> void:
	var base_configs := [
		{"name": "LightBase", "color": Color(0.55, 0.85, 1.0)},
		{"name": "DarkBase", "color": Color(0.68, 0.32, 1.0)},
	]
	for config in base_configs:
		var base := get_node_or_null("Arena/Bases/%s" % String(config["name"])) as Node3D
		if base == null:
			continue
		for child in base.get_children():
			if not child is MeshInstance3D:
				continue
			var mesh_instance := child as MeshInstance3D
			if mesh_instance.mesh is CylinderMesh:
				var cylinder := mesh_instance.mesh as CylinderMesh
				if cylinder.height < 0.5:
					var platform_material := StandardMaterial3D.new()
					var base_color: Color = config["color"]
					platform_material.albedo_color = Color(0.3, 0.32, 0.36).lerp(base_color, 0.15)
					platform_material.roughness = 0.9
					mesh_instance.material_override = platform_material
				else:
					mesh_instance.queue_free()
			elif mesh_instance.mesh is PrismMesh:
				mesh_instance.queue_free()
			elif mesh_instance.mesh is TorusMesh and mesh_instance.name != "TeamRing":
				mesh_instance.queue_free()
	# Центральный алтарь: опускаем диск, чтобы кольцо кристалла не пересекалось с полом.
	var altar_disc := get_node_or_null("Arena/Altar/AltarDisc") as MeshInstance3D
	if altar_disc != null:
		altar_disc.position.y -= 0.15


func _create_base_shield_domes() -> void:
	var shield_configs := [
		{"path": "Arena/Bases/LightBase", "color": Color(0.42, 0.72, 1.0, 0.012)},
		{"path": "Arena/Bases/DarkBase", "color": Color(0.72, 0.46, 0.92, 0.012)},
	]
	# LIGHT_RIM_USED is a separate shader program (~1-2 s of cold linking).
	# Low/medium never paid for it visibly, so the rim is only enabled on high.
	# The warmup flow follows the same rule, so neither side warms the variant
	# the other does not draw.
	var use_rim := DeviceProfile.effective_quality() == DeviceProfile.QUALITY_HIGH
	for shield_config in shield_configs:
		var base := get_node_or_null(String(shield_config["path"])) as Node3D
		if base == null or base.has_node("SpawnShieldDome"):
			continue
		var dome := MeshInstance3D.new()
		dome.name = "SpawnShieldDome"
		var sphere := SphereMesh.new()
		sphere.radius = 4.9
		sphere.height = 9.8
		sphere.radial_segments = 32
		sphere.rings = 16
		dome.mesh = sphere
		var material := StandardMaterial3D.new()
		material.albedo_color = shield_config["color"]
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.roughness = 0.9
		if use_rim:
			material.rim_enabled = true
			material.rim = 0.25
			material.rim_tint = 0.35
		dome.material_override = material
		dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		dome.position.y = 0.15
		base.add_child(dome)


func _create_floating_clouds() -> void:
	var arena := get_node_or_null("Arena") as Node3D
	if arena == null or arena.get_node_or_null("FloatingClouds") != null:
		return
	var clouds := Node3D.new()
	clouds.name = "FloatingClouds"
	arena.add_child(clouds)
	var cloud_material := ShaderMaterial.new()
	cloud_material.shader = CLOUD_WALL_SHADER
	cloud_material.set_shader_parameter("cloud_tint", Color(0.78, 0.9, 0.97, 0.18))
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segment_count := 72
	var ring_radius_x := 60.0
	var ring_radius_z := 44.0
	var wall_bottom := -16.0
	var wall_top := 4.0
	for index in segment_count:
		var u0 := float(index) / float(segment_count)
		var u1 := float(index + 1) / float(segment_count)
		var angle0 := TAU * u0
		var angle1 := TAU * u1
		var bottom0 := Vector3(cos(angle0) * ring_radius_x, wall_bottom, sin(angle0) * ring_radius_z)
		var bottom1 := Vector3(cos(angle1) * ring_radius_x, wall_bottom, sin(angle1) * ring_radius_z)
		var top0 := Vector3(bottom0.x, wall_top, bottom0.z)
		var top1 := Vector3(bottom1.x, wall_top, bottom1.z)
		surface.set_uv(Vector2(u0, 0.0))
		surface.add_vertex(bottom0)
		surface.set_uv(Vector2(u1, 0.0))
		surface.add_vertex(bottom1)
		surface.set_uv(Vector2(u1, 1.0))
		surface.add_vertex(top1)
		surface.set_uv(Vector2(u0, 0.0))
		surface.add_vertex(bottom0)
		surface.set_uv(Vector2(u1, 1.0))
		surface.add_vertex(top1)
		surface.set_uv(Vector2(u0, 1.0))
		surface.add_vertex(top0)
	var cloud_wall := MeshInstance3D.new()
	cloud_wall.name = "CloudWall"
	cloud_wall.mesh = surface.commit()
	cloud_wall.material_override = cloud_material
	cloud_wall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	clouds.add_child(cloud_wall)


func _create_shop_stall() -> void:
	var parent := get_node_or_null("Arena/Decor") as Node3D
	if parent == null:
		parent = get_node_or_null("Arena") as Node3D
	if parent == null or parent.get_node_or_null("ShopStall") != null:
		return

	var shop := Node3D.new()
	shop.name = "ShopStall"
	shop.position = SHOP_INTERACTION_POINT
	shop.rotation_degrees.y = 90.0
	parent.add_child(shop)

	var stall_model := SHOP_STALL_SCENE.instantiate() as Node3D
	stall_model.name = "MarketStallModel"
	shop.add_child(stall_model)
	var model_bounds := _model_aabb_local(stall_model)
	var model_scale := 4.0 / maxf(model_bounds.size.y, 0.01)
	stall_model.scale = Vector3.ONE * model_scale
	stall_model.position.y = -model_bounds.position.y * model_scale
	_disable_mesh_shadows(stall_model)
	_add_box_collision(shop, Vector3(4.6, 3.4, 3.6), "ShopCollision")
	var shop_obstacle := NavigationObstacle3D.new()
	shop_obstacle.name = "ShopNavObstacle"
	shop_obstacle.radius = 3.6
	shop_obstacle.height = 3.2
	shop.add_child(shop_obstacle)

	var sign := MeshInstance3D.new()
	sign.name = "ShopSign"
	var sign_mesh := BoxMesh.new()
	sign_mesh.size = Vector3(3.6, 0.82, 0.14)
	sign.mesh = sign_mesh
	var sign_material := StandardMaterial3D.new()
	sign_material.albedo_color = Color(0.18, 0.085, 0.045)
	sign_material.roughness = 0.9
	sign.material_override = sign_material
	sign.position = Vector3(0.0, 3.0, 2.25)
	sign.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shop.add_child(sign)
	var title := Label3D.new()
	title.name = "ShopTitle"
	title.font = UI_FONT
	title.text = "МАГАЗИН"
	title.position = Vector3(0.0, 3.0, 2.34)
	title.font_size = 80
	title.pixel_size = 0.006
	title.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	title.modulate = Color(1.0, 0.82, 0.48)
	title.outline_size = 9
	title.outline_modulate = Color(0.045, 0.03, 0.02, 0.95)
	title.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shop.add_child(title)

	_add_kaykit_prop(shop, ArenaKit.KAYKIT_CRATES_SCENE, Vector3(-2.6, 0.0, -1.5), 0.7, 18.0)
	_add_kaykit_prop(shop, ArenaKit.KAYKIT_CRATES_SCENE, Vector3(2.7, 0.0, -1.3), 0.55, -24.0)
	_add_kaykit_prop(shop, ArenaKit.KAYKIT_BARREL_SCENE, Vector3(2.5, 0.0, 1.4), 0.65, 0.0)
	_add_kaykit_prop(shop, ArenaKit.KAYKIT_WOOD_LOGS_SCENE, Vector3(-2.8, 0.0, 1.5), 0.75, 90.0)
	_add_kaykit_prop(shop, ArenaKit.KAYKIT_TEXTILES_SCENE, Vector3(0.0, 0.6, -1.9), 0.9, 0.0)
	_add_kaykit_prop(shop, ArenaKit.KAYKIT_POT_SCENE, Vector3(2.9, 0.0, 0.3), 0.65, 0.0)

	var light := OmniLight3D.new()
	light.name = "ShopWarmLight"
	light.light_color = Color(1.0, 0.78, 0.46)
	light.light_energy = 1.4
	light.omni_range = 9.0
	light.position = Vector3(0.0, 3.0, 0.0)
	shop.add_child(light)


func _disable_mesh_shadows(node: Node) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for child in node.get_children():
		_disable_mesh_shadows(child)

func _add_box_collision(parent: Node3D, size: Vector3, collision_name: String) -> void:
	var body := StaticBody3D.new()
	body.name = collision_name
	body.collision_layer = 1
	body.collision_mask = 1
	var collision_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	collision_shape.shape = box
	collision_shape.position = Vector3(0.0, size.y * 0.5, 0.0)
	body.add_child(collision_shape)
	parent.add_child(body)


func _model_aabb_local(root: Node3D) -> AABB:
	var result := AABB()
	var found := false
	var inverse := root.global_transform.affine_inverse()
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var current: Node = stack.pop_back()
		if current is MeshInstance3D and (current as MeshInstance3D).mesh != null:
			var mesh_instance := current as MeshInstance3D
			var box := inverse * mesh_instance.global_transform * mesh_instance.get_aabb()
			result = box if not found else result.merge(box)
			found = true
		for child in current.get_children():
			stack.append(child)
	return result


func _add_kaykit_prop(parent: Node3D, scene: PackedScene, pos: Vector3, scale_factor: float, rot_y: float) -> Node3D:
	if scene == null:
		return null
	var node := scene.instantiate() as Node3D
	if node == null:
		return null
	node.position = pos
	node.rotation_degrees.y = rot_y
	node.scale = Vector3.ONE * scale_factor
	parent.add_child(node)
	_disable_mesh_shadows(node)
	return node


func _create_ambient_decor(arena_root: Node3D) -> void:
	if tutorial_mode:
		# Обучение: ambient-моты (6 систем GPUParticles3D) висят вокруг героя
		# розово-белыми пузырями и стоят дороже всего остального декора.
		return
	if arena_root.get_node_or_null("AmbientDecor") != null:
		return
	var decor := Node3D.new()
	decor.name = "AmbientDecor"
	arena_root.add_child(decor)
	_create_fireflies(decor, Vector3(37.0, 0.0, 0.0), 5.0, Color(1.0, 0.85, 0.45))
	_create_fireflies(decor, Vector3(0.0, 0.0, 0.0), 4.5, Color(0.55, 0.85, 1.0))
	_create_fireflies(decor, Vector3(0.0, 0.0, 10.0), 3.5, Color(0.5, 0.8, 1.0))
	# Six GPUParticles3D cost ~12 ms each to set up; hand the frame back
	# halfway so the scene open never blocks the browser audio thread for long.
	await get_tree().process_frame
	_create_fireflies(decor, Vector3(0.0, 0.0, -10.0), 3.5, Color(0.75, 0.55, 1.0))
	_create_fireflies(decor, Vector3(-24.0, 0.0, 12.0), 3.0, Color(1.0, 0.8, 0.4))
	_create_fireflies(decor, Vector3(24.0, 0.0, -12.0), 3.0, Color(0.7, 0.6, 1.0))


func _create_fireflies(parent: Node3D, position: Vector3, radius: float, color: Color) -> void:
	var particles := GPUParticles3D.new()
	particles.name = "Fireflies"
	particles.amount = 20
	particles.lifetime = 6.0
	particles.preprocess = 4.0
	particles.position = position + Vector3(0.0, 1.6, 0.0)
	particles.visibility_aabb = AABB(Vector3(-radius, -2.0, -radius), Vector3(radius * 2.0, 4.0, radius * 2.0))
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = radius
	process.direction = Vector3.UP
	process.spread = 180.0
	process.initial_velocity_min = 0.05
	process.initial_velocity_max = 0.25
	process.gravity = Vector3(0.0, 0.02, 0.0)
	process.scale_min = 0.6
	process.scale_max = 1.3
	particles.process_material = process
	var dot := SphereMesh.new()
	dot.radius = 0.05
	dot.height = 0.1
	dot.radial_segments = 6
	dot.rings = 3
	dot.material = StandardMaterial3D.new()
	var dot_material := dot.material as StandardMaterial3D
	dot_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dot_material.albedo_color = color
	dot_material.emission_enabled = true
	dot_material.emission = color
	dot_material.emission_energy_multiplier = 2.0
	particles.draw_pass_1 = dot
	parent.add_child(particles)


func _create_gold_fountain() -> void:
	var parent := get_node_or_null("Arena/Decor") as Node3D
	if parent == null:
		parent = get_node_or_null("Arena") as Node3D
	if parent == null or parent.get_node_or_null("GoldFountain") != null:
		return

	gold_fountain = Node3D.new()
	gold_fountain.name = "GoldFountain"
	gold_fountain.position = Vector3(37.0, 0.0, 0.0)
	parent.add_child(gold_fountain)

	var well_model := ArenaKit.KAYKIT_WELL_SCENE.instantiate() as Node3D
	if well_model != null:
		well_model.name = "StoneFountainModel"
		gold_fountain.add_child(well_model)
		var well_bounds := _model_aabb_local(well_model)
		var well_scale := 4.2 / maxf(well_bounds.size.y, 0.01)
		well_model.scale = Vector3.ONE * well_scale
		well_model.position.y = -well_bounds.position.y * well_scale
		_disable_mesh_shadows(well_model)
	else:
		_build_primitive_fountain(gold_fountain)
	_add_box_collision(gold_fountain, Vector3(3.4, 3.0, 3.4), "FountainCollision")
	var fountain_obstacle := NavigationObstacle3D.new()
	fountain_obstacle.name = "FountainNavObstacle"
	fountain_obstacle.radius = 3.2
	fountain_obstacle.height = 3.0
	gold_fountain.add_child(fountain_obstacle)

	_add_kaykit_prop(gold_fountain, ArenaKit.KAYKIT_GOLD_BARS_SCENE, Vector3(-1.4, 0.1, 1.4), 1.3, 22.0)
	_add_kaykit_prop(gold_fountain, ArenaKit.KAYKIT_GOLD_NUGGETS_SCENE, Vector3(1.5, 0.1, 1.2), 1.2, -18.0)
	for i in 4:
		var angle := TAU * float(i) / 4.0 + 0.4
		_add_kaykit_prop(gold_fountain, ArenaKit.KAYKIT_COIN_STACK_SCENE, Vector3(cos(angle) * 2.0, 0.1, sin(angle) * 2.0), 1.2, float(i) * 33.0)

	var fountain_light := OmniLight3D.new()
	fountain_light.name = "FountainGoldLight"
	fountain_light.light_color = Color(1.0, 0.78, 0.35)
	fountain_light.light_energy = 1.6
	fountain_light.omni_range = 8.0
	fountain_light.position = Vector3(0.0, 1.6, 0.0)
	gold_fountain.add_child(fountain_light)
	if not tutorial_mode:
		var fountain_glow := FxUtils.soft_ground_glow(6.0, Color(1.0, 0.82, 0.35, 0.35), 0.0, 0.2)
		fountain_glow.name = "FountainGlow"
		fountain_glow.position = Vector3(0.0, 0.2, 0.0)
		gold_fountain.add_child(fountain_glow)

	var title := Label3D.new()
	title.name = "FountainTitle"
	title.font = UI_FONT
	title.text = "Золотой колодец"
	title.position = Vector3(0.0, 4.9, 0.0)
	# The longer name ("Золотой колодец", 15 glyphs instead of 6) is set in a
	# smaller size so the billboard stays about as wide as the well base
	# instead of hanging far over the arena.
	title.font_size = 64
	title.pixel_size = 0.006
	title.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	title.modulate = Color(1.0, 0.84, 0.38)
	title.outline_size = 9
	title.outline_modulate = Color(0.045, 0.03, 0.02, 0.95)
	gold_fountain.add_child(title)


func _build_primitive_fountain(parent: Node3D) -> void:
	var gold_material := StandardMaterial3D.new()
	gold_material.albedo_color = Color(0.72, 0.47, 0.12)
	gold_material.metallic = 0.72
	gold_material.roughness = 0.28
	gold_material.emission_enabled = true
	gold_material.emission = Color(0.7, 0.38, 0.06)
	gold_material.emission_energy_multiplier = 0.35

	var stone_material := StandardMaterial3D.new()
	stone_material.albedo_color = Color(0.36, 0.35, 0.39)
	stone_material.roughness = 0.9

	var water_material := StandardMaterial3D.new()
	water_material.albedo_color = Color(0.08, 0.38, 0.48, 0.82)
	water_material.metallic = 0.28
	water_material.roughness = 0.18
	water_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	water_material.emission_enabled = true
	water_material.emission = Color(0.04, 0.26, 0.38)
	water_material.emission_energy_multiplier = 0.8

	var base := MeshInstance3D.new()
	base.name = "StoneBase"
	var base_mesh := CylinderMesh.new()
	base_mesh.top_radius = 1.35
	base_mesh.bottom_radius = 1.5
	base_mesh.height = 0.55
	base_mesh.radial_segments = 12
	base.mesh = base_mesh
	base.material_override = stone_material
	base.position.y = 0.28
	parent.add_child(base)

	var column := MeshInstance3D.new()
	column.name = "GoldColumn"
	var column_mesh := CylinderMesh.new()
	column_mesh.top_radius = 0.36
	column_mesh.bottom_radius = 0.58
	column_mesh.height = 1.45
	column_mesh.radial_segments = 10
	column.mesh = column_mesh
	column.material_override = gold_material
	column.position.y = 1.25
	parent.add_child(column)

	var basin := MeshInstance3D.new()
	basin.name = "StoneBasin"
	var basin_mesh := CylinderMesh.new()
	basin_mesh.top_radius = 1.45
	basin_mesh.bottom_radius = 0.75
	basin_mesh.height = 0.55
	basin_mesh.radial_segments = 12
	basin.mesh = basin_mesh
	basin.material_override = stone_material
	basin.position.y = 2.12
	parent.add_child(basin)

	var rim := MeshInstance3D.new()
	rim.name = "GoldBasinRim"
	var rim_mesh := TorusMesh.new()
	rim_mesh.inner_radius = 1.23
	rim_mesh.outer_radius = 1.5
	rim_mesh.rings = 24
	rim_mesh.ring_segments = 8
	rim.mesh = rim_mesh
	rim.material_override = gold_material
	rim.position.y = 2.42
	parent.add_child(rim)

	var water := MeshInstance3D.new()
	water.name = "BasinWater"
	var water_mesh := CylinderMesh.new()
	water_mesh.top_radius = 1.22
	water_mesh.bottom_radius = 1.22
	water_mesh.height = 0.04
	water_mesh.radial_segments = 16
	water.mesh = water_mesh
	water.material_override = water_material
	water.position.y = 2.34
	parent.add_child(water)



func _add_model_collision(parent: Node3D, model_root: Node3D, collision_name: String) -> void:
	var meshes: Array[MeshInstance3D] = []
	var stack: Array[Node] = [model_root]
	while not stack.is_empty():
		var current: Node = stack.pop_back()
		if current is MeshInstance3D and (current as MeshInstance3D).mesh != null:
			meshes.append(current as MeshInstance3D)
		for child in current.get_children():
			stack.append(child)

	for index in meshes.size():
		var mesh_instance := meshes[index]
		var mesh_parent := mesh_instance.get_parent() as Node3D
		if mesh_parent == null:
			mesh_parent = parent
		var body := StaticBody3D.new()
		body.name = "%s_%d" % [collision_name, index]
		body.collision_layer = 1
		body.collision_mask = 1
		var collision_shape := CollisionShape3D.new()
		collision_shape.shape = mesh_instance.mesh.create_trimesh_shape()
		body.add_child(collision_shape)
		mesh_parent.add_child(body)
		body.transform = mesh_instance.transform



func _spawn_gold_coin(gold_value: int = 1, tutorial_spawn: bool = false) -> void:
	if gold_fountain == null or not is_instance_valid(gold_fountain):
		return
	if not _ensure_gold_coin_assets():
		return
	var coin: MeshInstance3D = null
	if gold_coins.size() >= GOLD_COIN_MAX_COUNT:
		var oldest: Node3D = gold_coins.pop_front()
		if oldest is MeshInstance3D and is_instance_valid(oldest):
			coin = oldest as MeshInstance3D
	elif not gold_coin_pool.is_empty():
		coin = gold_coin_pool.pop_back() as MeshInstance3D
	if coin == null:
		coin = _new_gold_coin()
	coin.mesh = gold_coin_mesh
	coin.material_override = gold_coin_material
	coin.visible = true
	coin.scale = Vector3.ONE
	coin.rotation = Vector3.ZERO
	var coin_angle := randf_range(0.0, TAU)
	var coin_radius := (
		randf_range(5.0, 6.2)
		if tutorial_spawn
		else GOLD_COIN_SPAWN_BASE_RADIUS + randf_range(0.0, GOLD_COIN_SPAWN_EXTRA_RADIUS)
	)
	var coin_center: Vector3 = gold_fountain.global_position
	var spawn_position := coin_center + Vector3(cos(coin_angle) * coin_radius, 0.45, sin(coin_angle) * coin_radius)
	coin.global_position = clamp_to_arena(spawn_position)
	var coin_id := next_coin_id
	next_coin_id += 1
	coin.set_meta("coin_id", coin_id)
	coin.set_meta("gold_value", gold_value)
	coin.set_meta("tutorial", tutorial_spawn)
	if tutorial_spawn:
		coin.set_meta("settle", 0.5)
		coin.set_meta("age", 0.0)
		# Let the coin visibly fall to the ground instead of appearing under
		# the player's feet and being pulled instantly.
		coin.global_position.y = 1.0
	else:
		coin.set_meta("settle", 0.0)
		coin.set_meta("age", 0.0)
	gold_coins.append(coin)
	if _coin_log:
		print("[COIN] spawn id=%d x=%.2f z=%.2f count=%d value=%d" % [
			coin_id, coin.global_position.x, coin.global_position.z,
			gold_coins.size(), gold_value,
		])


func _update_gold_fountain(delta: float) -> void:
	# A dropped connection keeps the match (and the coin ledger) frozen until
	# the resume lands: no local pickups may be credited while the socket is
	# gone, or the returning client would come back with extra gold.
	if match_resume_pending:
		return
	# A guest never simulates coins: it renders the host's list and waits for
	# the host's pickup events. Offline play and the tutorial keep the local
	# path below unchanged.
	if _uses_remote_coins():
		_update_remote_coins(delta)
		return
	if not tutorial_mode:
		gold_coin_timer -= delta
		if gold_coin_timer <= 0.0:
			_spawn_gold_coin()
			gold_coin_timer = GOLD_COIN_INTERVAL

	for index in range(gold_coins.size() - 1, -1, -1):
		var coin := gold_coins[index]
		if not is_instance_valid(coin):
			gold_coins.remove_at(index)
			continue
		coin.rotation.y += delta * 2.0
		var tutorial_coin := bool(coin.get_meta("tutorial", false))
		if tutorial_coin:
			var settle := maxf(0.0, float(coin.get_meta("settle", 0.0)) - delta)
			coin.set_meta("settle", settle)
			if settle > 0.0:
				coin.global_position.y = 0.45 + 0.55 * (settle / 0.5)
				continue
			var age := float(coin.get_meta("age", 0.0)) + delta
			coin.set_meta("age", age)
			if age >= 8.0:
				_respawn_tutorial_coin(coin)
				continue
		var collector: Node3D = null
		var collector_hero: HeroUnit = null
		var collector_remote_id := 0
		# The fountain collision pushes the player about a metre away from its
		# centre. Keep the tutorial pull tighter than the 5-6.2m coin ring so
		# standing at the fountain cannot complete the task.
		var closest_distance := TUTORIAL_COIN_PULL_RADIUS if tutorial_coin else GOLD_COIN_PULL_RADIUS
		for hero in heroes:
			if not is_live_hero(hero) or hero.dead:
				continue
			# Player-only coins (the tutorial fountain task) are pulled to the
			# player alone; allies and enemies must not consume the lesson.
			# Regular fountain coins are for everyone, bots included.
			if coin_is_player_only(coin) and hero != player:
				continue
			var distance := Vector2(hero.global_position.x - coin.global_position.x, hero.global_position.z - coin.global_position.z).length()
			if distance < closest_distance:
				closest_distance = distance
				collector = hero
				collector_hero = hero
		# Guests do not simulate coins. The host pulls the coin to the guest's
		# real RemotePlayer position and removes it, so the pickup is decided by
		# one simulation for the whole room.
		if _coin_sync_enabled():
			for remote_id in remote_players.keys():
				var remote = remote_players[remote_id]
				if remote == null or not is_instance_valid(remote):
					continue
				if bool(remote.get("is_bot")) or bool(remote.get("dead")):
					continue
				var remote_distance := Vector2(
					(remote as Node3D).global_position.x - coin.global_position.x,
					(remote as Node3D).global_position.z - coin.global_position.z
				).length()
				if remote_distance < closest_distance:
					closest_distance = remote_distance
					collector = remote as Node3D
					collector_hero = null
					collector_remote_id = int(remote_id)
		if collector == null:
			continue
		var collector_target := collector.global_position + Vector3(0.0, 0.8, 0.0)
		coin.global_position = coin.global_position.move_toward(collector_target, GOLD_COIN_PULL_SPEED * delta)
		if coin.global_position.distance_to(collector_target) <= 0.75:
			var coin_value := int(coin.get_meta("gold_value", 1))
			var coin_id := int(coin.get_meta("coin_id", 0))
			_release_gold_coin(coin)
			gold_coins.remove_at(index)
			coin_pickup_total += 1
			var by_id := collector_remote_id
			if collector_hero != null:
				by_id = int(collector_hero.network_id)
				collector_hero.match_coins_collected += 1
				if collector_hero.is_player:
					by_id = int(NetworkManager.local_peer_id)
					play_sfx("coin_pickup", -10.0)
					award_gold(coin_value)
					if network_play and NetworkManager.server_protocol >= 4:
						NetworkManager.send_coin_pickup(coin_value)
					if tutorial_mode and tutorial_controller != null:
						tutorial_controller.call("on_coin_collected")
				else:
					collector_hero.bot_gold += coin_value
			# Guests receive this event in the next coin_state and credit their
			# own gold; the host only records it (one authority for the list).
			if _coin_sync_enabled():
				_record_coin_pick(coin_id, by_id, coin_value)
			if _coin_log:
				print("[COIN] pickup id=%d by=%d value=%d total=%d" % [
					coin_id, by_id, coin_value, coin_pickup_total,
				])


func _coin_sync_enabled() -> bool:
	return network_play and NetworkManager.coin_sync


func _uses_remote_coins() -> bool:
	return _coin_sync_enabled() and not network_host and not coin_sync_fallback


## Host: one pickup event. Kept for COIN_PICK_KEEP_MSEC so a dropped snapshot
## still credits a guest; the guest dedupes by (source host, by, id).
func _record_coin_pick(coin_id: int, by_id: int, value: int) -> void:
	_coin_pick_seq += 1
	coin_pick_log.append({
		"id": _coin_pick_seq,
		"coin": coin_id,
		"by": by_id,
		"value": value,
		"t": Time.get_ticks_msec(),
	})
	if coin_pick_log.size() > COIN_PICK_LOG_MAX:
		coin_pick_log.pop_front()


## Host: full snapshot to the server. Missing "coins"/"picks" means empty on
## the guest side, so an empty list correctly clears every displayed coin.
func _send_coin_state() -> void:
	var coins: Array = []
	for coin in gold_coins:
		if coin == null or not is_instance_valid(coin) or not coin.visible:
			continue
		var coin_id := int(coin.get_meta("coin_id", 0))
		if coin_id <= 0:
			continue
		coins.append({
			"id": coin_id,
			"x": snappedf(coin.global_position.x, 0.01),
			"z": snappedf(coin.global_position.z, 0.01),
			"value": clampi(int(coin.get_meta("gold_value", 1)), 1, 5),
		})
	var now := Time.get_ticks_msec()
	var picks: Array = []
	for entry in coin_pick_log:
		if now - int(entry.get("t", 0)) > COIN_PICK_KEEP_MSEC:
			continue
		picks.append({
			"id": int(entry.get("id", 0)),
			"by": int(entry.get("by", 0)),
			"value": int(entry.get("value", 1)),
		})
	NetworkManager.send_coin_state(coins, picks)
	if _coin_log and _coin_state_sent < 3:
		_coin_state_sent += 1
		print("[COIN] state tx n=%d picks=%d host=%s live=%s" % [
			coins.size(), picks.size(), str(network_host), str(state),
		])


func _on_coin_state_received(coins: Array, picks: Array, source_id: int) -> void:
	if _coin_log and _coin_state_rx_logged < 3:
		_coin_state_rx_logged += 1
		print("[COIN] state rx n=%d picks=%d src=%d state=%s remote=%s" % [
			coins.size(), picks.size(), source_id, str(state), str(_uses_remote_coins()),
		])
	if not _coin_sync_enabled() or network_host or state != "live":
		return
	var first_snapshot := not coin_sync_ever
	coin_sync_ever = true
	coin_sync_wait = 0.0
	if coin_sync_fallback:
		# A new host started sending after the old-host fallback: drop the
		# local coins before applying the authoritative list.
		coin_sync_fallback = false
		_clear_local_coins_for_remote()
		if _coin_log:
			print("[COIN] sync recovered from local fallback")
	if first_snapshot and _coin_log:
		print("[COIN] sync first snapshot src=%d n=%d" % [source_id, coins.size()])
	_apply_remote_coin_state(coins)
	_apply_remote_coin_picks(picks, source_id)


func _clear_local_coins_for_remote() -> void:
	for coin in gold_coins:
		if coin != null and is_instance_valid(coin):
			_release_gold_coin(coin)
	gold_coins.clear()
	remote_coin_nodes.clear()
	remote_coin_targets.clear()


func _apply_remote_coin_state(coins: Array) -> void:
	var seen: Dictionary = {}
	for entry in coins:
		if not entry is Dictionary:
			continue
		var coin_id := int(entry.get("id", 0))
		if coin_id <= 0:
			continue
		var x := float(entry.get("x", 0.0))
		var z := float(entry.get("z", 0.0))
		if not is_finite(x) or not is_finite(z):
			continue
		var target := Vector3(x, 0.45, z)
		var node := remote_coin_nodes.get(coin_id) as MeshInstance3D
		if node == null or not is_instance_valid(node):
			node = _acquire_gold_coin_node()
			if node == null:
				continue
			remote_coin_nodes[coin_id] = node
			node.global_position = target
			if _coin_log:
				print("[COIN] view spawn id=%d x=%.2f z=%.2f" % [coin_id, x, z])
		node.set_meta("coin_id", coin_id)
		node.set_meta("gold_value", clampi(int(entry.get("value", 1)), 1, 5))
		node.set_meta("tutorial", false)
		remote_coin_targets[coin_id] = target
		node.visible = true
		seen[coin_id] = true
	for coin_id in remote_coin_nodes.keys():
		if seen.has(coin_id):
			continue
		var node := remote_coin_nodes.get(coin_id) as Node3D
		remote_coin_nodes.erase(coin_id)
		remote_coin_targets.erase(coin_id)
		if node != null and is_instance_valid(node):
			_release_gold_coin(node)
		if _coin_log:
			print("[COIN] view remove id=%d" % int(coin_id))
	gold_coins.clear()
	for coin_id in remote_coin_nodes.keys():
		var node := remote_coin_nodes.get(coin_id) as Node3D
		if node != null and is_instance_valid(node):
			gold_coins.append(node)


func _update_remote_coins(delta: float) -> void:
	for coin_id in remote_coin_nodes.keys():
		var node := remote_coin_nodes.get(coin_id) as Node3D
		if node == null or not is_instance_valid(node):
			remote_coin_nodes.erase(coin_id)
			remote_coin_targets.erase(coin_id)
			continue
		node.rotation.y += delta * 2.0
		var target: Vector3 = remote_coin_targets.get(coin_id, node.global_position)
		# The host sends 5 snapshots a second; a short interpolation hides the
		# step when a bot pulls a coin and keeps the guest view smooth.
		node.global_position = node.global_position.lerp(target, 1.0 - exp(-12.0 * delta))


func _apply_remote_coin_picks(picks: Array, source_id: int) -> void:
	var local_id := int(NetworkManager.local_peer_id)
	for entry in picks:
		if not entry is Dictionary:
			continue
		var pick_id := int(entry.get("id", 0))
		var by_id := int(entry.get("by", 0))
		var value := clampi(int(entry.get("value", 1)), 1, 5)
		if pick_id <= 0 or by_id == 0:
			continue
		var key := "%d:%d:%d" % [source_id, by_id, pick_id]
		if _coin_seen_pick_keys.has(key):
			continue
		_coin_seen_pick_keys[key] = true
		while _coin_seen_pick_keys.size() > 512:
			_coin_seen_pick_keys.erase(_coin_seen_pick_keys.keys()[0])
		coin_picks_received += 1
		if by_id != local_id:
			continue
		if player != null and is_instance_valid(player):
			player.match_coins_collected += 1
		play_sfx("coin_pickup", -10.0)
		award_gold(value)
		if NetworkManager.server_protocol >= 4:
			NetworkManager.send_coin_pickup(value)
		if _coin_log:
			print("[COIN] pickup id=%d by=%d value=%d credited=1 total=%d" % [
				pick_id, by_id, value, coin_picks_received,
			])


func _acquire_gold_coin_node() -> MeshInstance3D:
	if not _ensure_gold_coin_assets():
		return null
	var coin: MeshInstance3D = null
	if not gold_coin_pool.is_empty():
		coin = gold_coin_pool.pop_back() as MeshInstance3D
	if coin == null:
		coin = _new_gold_coin()
	coin.mesh = gold_coin_mesh
	coin.material_override = gold_coin_material
	coin.visible = true
	coin.scale = Vector3.ONE
	coin.rotation = Vector3.ZERO
	return coin


func _respawn_tutorial_coin(coin: Node3D) -> void:
	if coin == null or not is_instance_valid(coin) or gold_fountain == null or not is_instance_valid(gold_fountain):
		return
	var angle := randf_range(0.0, TAU)
	var radius := randf_range(5.0, 6.2)
	coin.global_position = clamp_to_arena(
		gold_fountain.global_position + Vector3(cos(angle) * radius, 1.0, sin(angle) * radius)
	)
	coin.set_meta("settle", 0.5)
	coin.set_meta("age", 0.0)


func spawn_tutorial_coins(count: int, gold_value: int) -> void:
	if not tutorial_mode or gold_fountain == null or not is_instance_valid(gold_fountain):
		return
	for _index in maxi(0, count):
		_spawn_gold_coin(gold_value, true)


func spawn_tutorial_coin(gold_value: int) -> void:
	spawn_tutorial_coins(1, gold_value)


func tutorial_coins_on_ground() -> int:
	var count := 0
	for coin in gold_coins:
		if coin != null and is_instance_valid(coin) and bool(coin.get_meta("tutorial", false)):
			count += 1
	return count


func is_hero_near_shop(hero: HeroUnit) -> bool:
	if hero == null or not is_instance_valid(hero):
		return false
	var hero_position := Vector2(hero.global_position.x, hero.global_position.z)
	var shop_point := Vector2(SHOP_INTERACTION_POINT.x, SHOP_INTERACTION_POINT.z)
	return hero_position.distance_to(shop_point) <= SHOP_INTERACTION_RADIUS


func _setup_audio() -> void:
	music = AudioStreamPlayer.new()
	music.name = "Music"
	var stream := load(MUSIC_PATH) as AudioStream
	if stream != null:
		# The battle theme is 72 s. Without loop it ended before the match
		# started and the arena was silent. Loop it and restart on live.
		if stream is AudioStreamMP3:
			(stream as AudioStreamMP3).loop = true
		elif stream is AudioStreamWAV:
			var wav := stream as AudioStreamWAV
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wav.loop_begin = 0
			wav.loop_end = int(wav.get_length() * float(wav.mix_rate))
		elif stream is AudioStreamOggVorbis:
			(stream as AudioStreamOggVorbis).loop = true
		music.stream = stream
		music.volume_db = -8.0
		add_child(music)
		music.play()
	ambient = AudioStreamPlayer.new()
	ambient.name = "Ambient"
	var ambient_stream := load(AMBIENT_PATH) as AudioStream
	if ambient_stream != null:
		if ambient_stream is AudioStreamMP3:
			(ambient_stream as AudioStreamMP3).loop = true
		elif ambient_stream is AudioStreamWAV:
			var wav_stream := ambient_stream as AudioStreamWAV
			wav_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wav_stream.loop_begin = 0
			wav_stream.loop_end = int(wav_stream.get_length() * float(wav_stream.mix_rate))
		elif ambient_stream is AudioStreamOggVorbis:
			(ambient_stream as AudioStreamOggVorbis).loop = true
		ambient.stream = ambient_stream
		ambient.volume_db = -18.0
		add_child(ambient)
		ambient.play()
	for key in SFX_PATHS.keys():
		var s := load(SFX_PATHS[key]) as AudioStream
		if s != null:
			sfx_streams[key] = s
	for i in 8:
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		p.max_polyphony = 1
		add_child(p)
		sfx_players.append(p)


func _prepare_effect_pools() -> void:
	shell_pool = SkyShell.new()
	shell_pool.name = "Shell"
	add_child(shell_pool)
	shell_pool.setup(self)
	shell_pool.deactivate()

	var burst_texture := _create_soft_particle_texture()
	var burst_fade := _create_burst_fade_gradient()
	var burst_amounts := [3, 10, 14, 16, 18, 20, 28, 34, 44, 60]
	for amount in burst_amounts:
		var particles := CPUParticles3D.new()
		particles.name = "PooledBurst%d" % int(amount)
		particles.amount = int(amount)
		particles.lifetime = 0.6
		particles.one_shot = true
		particles.explosiveness = 0.95
		particles.direction = Vector3(0.0, 1.0, 0.0)
		particles.spread = 180.0
		particles.initial_velocity_min = 3.0
		particles.initial_velocity_max = 8.0
		particles.gravity = Vector3(0.0, -14.0, 0.0)
		particles.scale_amount_min = 0.4
		particles.scale_amount_max = 1.0
		var quad := QuadMesh.new()
		quad.size = Vector2(0.28, 0.28)
		particles.mesh = quad
		particles.color_ramp = burst_fade
		var material := StandardMaterial3D.new()
		material.albedo_texture = burst_texture
		material.emission_texture = burst_texture
		material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.emission_enabled = true
		material.emission_energy_multiplier = 1.35
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		material.vertex_color_use_as_albedo = true
		particles.material_override = material
		particles.emitting = false
		particles.visible = false
		add_child(particles)
		burst_pool.append({"node": particles, "material": material, "count": int(amount), "busy": false, "remaining": 0.0})

	for index in VFX_POOL_SIZE:
		var ring := FxUtils.soft_ground_glow(1.0, Color.WHITE, 0.75, 0.7, 0.35)
		ring.name = "PooledRing%d" % index
		ring.visible = false
		add_child(ring)
		var material := ring.material_override as ShaderMaterial
		ring_pool.append({"node": ring, "material": material, "busy": false, "elapsed": 0.0, "duration": 0.0, "start_scale": Vector3.ONE, "target_scale": Vector3.ONE, "fade": false, "alpha": 0.8})

	var root_mesh := CylinderMesh.new()
	root_mesh.top_radius = 0.0
	root_mesh.bottom_radius = 0.22
	root_mesh.height = 1.0
	root_mesh.radial_segments = 6
	for index in ROOT_SPIKE_POOL_SIZE:
		var spike := MeshInstance3D.new()
		spike.name = "PooledRootSpike%d" % index
		spike.mesh = root_mesh
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.25, 0.85, 0.46, 1.0)
		material.emission_enabled = true
		material.emission = Color(0.12, 0.62, 0.3)
		material.emission_energy_multiplier = 1.4
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		spike.material_override = material
		spike.visible = false
		add_child(spike)
		root_spike_pool.append({"node": spike, "material": material, "busy": false, "elapsed": 0.0, "duration": 0.0, "position": Vector3.ZERO, "height": 0.0, "color": Color.WHITE})

	var beam_mesh := CylinderMesh.new()
	beam_mesh.top_radius = 0.22
	beam_mesh.bottom_radius = 0.5
	beam_mesh.height = 16.0
	beam_mesh.radial_segments = 8
	for index in SHELL_BEAM_POOL_SIZE:
		var beam := MeshInstance3D.new()
		beam.name = "PooledShellBeam%d" % index
		beam.mesh = beam_mesh
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.85, 0.7, 1.0, 0.95)
		material.emission_enabled = true
		material.emission = Color(0.8, 0.6, 1.0)
		material.emission_energy_multiplier = 4.0
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		beam.material_override = material
		beam.visible = false
		add_child(beam)
		shell_beam_pool.append({"node": beam, "material": material, "busy": false, "remaining": 0.0})

	projectile_mesh = SphereMesh.new()
	projectile_mesh.radius = 0.18
	projectile_mesh.height = 0.36
	projectile_mesh.radial_segments = 6
	projectile_mesh.rings = 3
	projectile_bolt_mesh = BoxMesh.new()
	projectile_bolt_mesh.size = Vector3(0.07, 0.07, 0.55)
	for index in PROJECTILE_POOL_SIZE:
		var projectile := MeshInstance3D.new()
		projectile.name = "PooledProjectile%d" % index
		projectile.mesh = projectile_mesh
		var material := StandardMaterial3D.new()
		material.emission_enabled = true
		material.emission_energy_multiplier = 3.0
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		projectile.material_override = material
		projectile.visible = false
		add_child(projectile)
		projectile_pool.append({"node": projectile, "material": material, "busy": false})

	_build_lightning_pool()
	_build_earthquake_pool()
	_prepare_gold_coin_pool()
	_prepare_crystal_node()
	_preallocate_number_labels()
	_pools_ready = true


## Six reusable lightning sets. Each set owns its materials (so two strikes with
## different colours cannot repaint each other) but shares the meshes.
func _build_lightning_pool() -> void:
	var bolt_mesh := CylinderMesh.new()
	bolt_mesh.top_radius = 1.0
	bolt_mesh.bottom_radius = 1.0
	bolt_mesh.height = 1.0
	bolt_mesh.radial_segments = 4
	var flash_mesh := SphereMesh.new()
	flash_mesh.radius = 0.55
	flash_mesh.height = 1.1
	flash_mesh.radial_segments = 8
	flash_mesh.rings = 4
	for index in LIGHTNING_POOL_SIZE:
		var root := Node3D.new()
		root.name = "PooledLightning%d" % index
		root.visible = false
		add_child(root)
		var core_material := StandardMaterial3D.new()
		core_material.emission_enabled = true
		core_material.emission_energy_multiplier = 5.5
		core_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		core_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		core_material.no_depth_test = true
		var halo_material := StandardMaterial3D.new()
		halo_material.emission_enabled = true
		halo_material.emission_energy_multiplier = 2.0
		halo_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		halo_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		halo_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		halo_material.no_depth_test = true
		var flash_material := StandardMaterial3D.new()
		flash_material.emission_enabled = true
		flash_material.emission_energy_multiplier = 4.5
		flash_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		flash_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		flash_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		flash_material.no_depth_test = true
		var segments: Array[MeshInstance3D] = []
		for _slot in (LIGHTNING_SEGMENTS + LIGHTNING_BRANCHES) * 2:
			var segment := MeshInstance3D.new()
			segment.mesh = bolt_mesh
			segment.material_override = core_material if _slot % 2 == 0 else halo_material
			segment.visible = false
			root.add_child(segment)
			segments.append(segment)
		var flash := MeshInstance3D.new()
		flash.mesh = flash_mesh
		flash.material_override = flash_material
		flash.visible = false
		root.add_child(flash)
		var light := OmniLight3D.new()
		light.light_color = Color(0.55, 0.85, 1.0)
		light.light_energy = 7.0
		light.omni_range = 11.0
		light.visible = false
		root.add_child(light)
		lightning_pool.append({
			"root": root,
			"core_material": core_material,
			"halo_material": halo_material,
			"flash_material": flash_material,
			"segments": segments,
			"flash": flash,
			"light": light,
			"busy": false,
			"remaining": 0.0,
		})


## Two reusable earthquake crack decals. The mesh + material used to be built
## with SurfaceTool on every warrior ultimate, inside the fight.
func _build_earthquake_pool() -> void:
	for index in EARTHQUAKE_POOL_SIZE:
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.12, 0.065, 0.025, 0.95)
		material.emission_enabled = true
		material.emission = Color(0.65, 0.24, 0.035)
		material.emission_energy_multiplier = 1.8
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		for crack_index in range(12):
			var angle := TAU * float(crack_index) / 12.0 + randf_range(-0.12, 0.12)
			var direction := Vector3(cos(angle), 0.0, sin(angle))
			var perpendicular := Vector3(-direction.z, 0.0, direction.x)
			for section in range(5):
				var start_t := 0.08 + float(section) * 0.17
				var end_t := minf(0.96, start_t + 0.15)
				var start_point := direction * EARTHQUAKE_REFERENCE_RADIUS * start_t + perpendicular * randf_range(-0.16, 0.16)
				var end_point := direction * EARTHQUAKE_REFERENCE_RADIUS * end_t + perpendicular * randf_range(-0.16, 0.16)
				var start_width := lerpf(0.075, 0.025, start_t)
				var end_width := lerpf(0.075, 0.025, end_t)
				var start_left := start_point + perpendicular * start_width
				var start_right := start_point - perpendicular * start_width
				var end_left := end_point + perpendicular * end_width
				var end_right := end_point - perpendicular * end_width
				surface.add_vertex(start_left)
				surface.add_vertex(start_right)
				surface.add_vertex(end_left)
				surface.add_vertex(end_left)
				surface.add_vertex(start_right)
				surface.add_vertex(end_right)
		surface.set_material(material)
		var cracks := MeshInstance3D.new()
		cracks.name = "PooledEarthquake%d" % index
		cracks.mesh = surface.commit()
		cracks.material_override = material
		cracks.visible = false
		add_child(cracks)
		earthquake_pool.append({
			"node": cracks,
			"material": material,
			"busy": false,
			"remaining": 0.0,
			"duration": 1.0,
		})


func _ensure_gold_coin_assets() -> bool:
	if gold_coin_mesh == null:
		gold_coin_mesh = CylinderMesh.new()
		gold_coin_mesh.top_radius = 0.22
		gold_coin_mesh.bottom_radius = 0.22
		gold_coin_mesh.height = 0.075
		gold_coin_mesh.radial_segments = 12
	if gold_coin_material == null:
		gold_coin_material = StandardMaterial3D.new()
		gold_coin_material.albedo_color = Color(1.0, 0.68, 0.12)
		gold_coin_material.metallic = 0.78
		gold_coin_material.roughness = 0.22
		gold_coin_material.emission_enabled = true
		gold_coin_material.emission = Color(1.0, 0.48, 0.04)
		gold_coin_material.emission_energy_multiplier = 0.8
	return gold_coin_mesh != null and gold_coin_material != null


func _new_gold_coin() -> MeshInstance3D:
	var coin := MeshInstance3D.new()
	coin.name = "GoldCoin"
	coin.mesh = gold_coin_mesh
	coin.material_override = gold_coin_material
	coin.visible = false
	add_child(coin)
	return coin


## 30 coins live on the ground at the fountain for the whole match; the old
## code created one node per second and queue_free'd the oldest, which is pure
## GC churn in the busiest area of the arena.
func _prepare_gold_coin_pool() -> void:
	if not _ensure_gold_coin_assets():
		return
	for _index in GOLD_COIN_MAX_COUNT:
		gold_coin_pool.append(_new_gold_coin())


func _release_gold_coin(coin: Node3D) -> void:
	if coin == null or not is_instance_valid(coin):
		return
	coin.visible = false
	coin.set_meta("tutorial", false)
	if gold_coin_pool.size() < GOLD_COIN_MAX_COUNT:
		gold_coin_pool.append(coin)
	else:
		coin.queue_free()


## Built once at match start: the crystal used to be assembled (glb + emissive
## material copy + light + soft-glow ShaderMaterial) on every shell death.
func _prepare_crystal_node() -> void:
	if crystal_node != null and is_instance_valid(crystal_node):
		return
	crystal_node = _build_crystal_node()
	crystal_node.visible = false


func _build_crystal_node() -> Node3D:
	var c := Node3D.new()
	c.name = "Crystal"
	add_child(c)
	var crystal_visual := CRYSTAL_SCENE.instantiate() as Node3D
	crystal_visual.name = "CrystalModel"
	crystal_visual.scale = Vector3.ONE * CRYSTAL_MODEL_SCALE
	crystal_visual.position.y = CRYSTAL_MODEL_Y
	_apply_crystal_emission(crystal_visual)
	c.add_child(crystal_visual)
	# Обучение: ни света, ни ореола, ни кольца — сам меш осколка остаётся
	# видимым (эмиссия материала), чтобы его можно было взять.
	if tutorial_mode:
		return c
	var light := OmniLight3D.new()
	light.light_color = Color(0.6, 0.9, 1.0)
	light.light_energy = 3.0
	light.omni_range = 9.0
	c.add_child(light)
	var ring := FxUtils.soft_ground_glow(2.6, Color(0.7, 0.95, 1.0, 0.55), 0.35, 0.42)
	ring.name = "CrystalRing"
	ring.position.y = -0.6
	c.add_child(ring)
	c.add_child(_build_crystal_carry_glow())
	return c


## Carried-shard halo: two additive billboards (a wide blue one and a tight
## white one) around the mesh, hidden until somebody carries the shard. Two
## quads and one generated 64x64 texture: no light, no particles, no shader of
## its own, so it costs nothing on the Compatibility renderer the web build
## uses. The pulse (0.8-1.2) is applied in _update_crystal_carry_glow().
func _build_crystal_carry_glow() -> Node3D:
	var glow := Node3D.new()
	glow.name = "CarryGlow"
	# Centre of the shard mesh: the model spans CRYSTAL_MODEL_Y .. +0.485.
	glow.position.y = CRYSTAL_MODEL_Y + 0.5
	if _crystal_soft_texture == null:
		_crystal_soft_texture = _create_soft_particle_texture()
	var texture := _crystal_soft_texture
	var layers := [
		["HaloBlue", 1.6, Color(0.16, 0.55, 1.0, 0.6)],
		["HaloWhite", 0.75, Color(0.9, 0.97, 1.0, 0.55)],
	]
	for layer in layers:
		var quad := QuadMesh.new()
		quad.size = Vector2(float(layer[1]), float(layer[1]))
		var halo := MeshInstance3D.new()
		halo.name = String(layer[0])
		halo.mesh = quad
		halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		# Keep the node scale so the pulse actually changes the halo size.
		material.billboard_keep_scale = true
		material.no_depth_test = false
		material.render_priority = 2
		material.albedo_texture = texture
		material.albedo_color = layer[2]
		halo.material_override = material
		glow.add_child(halo)
	glow.visible = false
	return glow


## Turns the carried halo on/off and runs its 0.8-1.2 pulse. Called from both
## crystal update paths (local simulation and the server-driven one).
func _update_crystal_carry_glow(carried: bool) -> void:
	if crystal_node == null or not is_instance_valid(crystal_node):
		return
	var glow := crystal_node.get_node_or_null("CarryGlow") as Node3D
	if glow == null:
		return
	if glow.visible != carried:
		glow.visible = carried
	if not carried:
		return
	# ~1.4 s period, 0.8-1.2 of the authored size.
	var pulse := 1.0 + 0.2 * sin(float(Time.get_ticks_msec()) * 0.0045)
	glow.scale = Vector3.ONE * pulse


func _preallocate_number_labels() -> void:
	for _index in NUMBER_LABEL_PREALLOC:
		var label := Label3D.new()
		label.font = UI_FONT
		label.pixel_size = 0.008
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.outline_size = 12
		label.visible = false
		add_child(label)
		number_label_pool.append(label)


func _create_soft_particle_texture() -> Texture2D:
	var image := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in range(64):
		for x in range(64):
			var uv := Vector2(x, y) / 63.0 * 2.0 - Vector2.ONE
			var radius := uv.length()
			var alpha := pow(maxf(1.0 - radius * radius, 0.0), 3.0)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	return ImageTexture.create_from_image(image)


func _create_burst_fade_gradient() -> Gradient:
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1.0, 1.0, 1.0, 0.0))
	gradient.add_point(0.14, Color(1.0, 1.0, 1.0, 1.0))
	gradient.add_point(0.66, Color(1.0, 1.0, 1.0, 0.72))
	gradient.set_color(3, Color(1.0, 1.0, 1.0, 0.0))
	return gradient


func _update_effect_pools(delta: float) -> void:
	for index in burst_pool.size():
		var entry: Dictionary = burst_pool[index]
		if not bool(entry["busy"]):
			continue
		entry["remaining"] = float(entry["remaining"]) - delta
		if float(entry["remaining"]) <= 0.0:
			var particles := entry["node"] as CPUParticles3D
			particles.emitting = false
			particles.visible = false
			entry["busy"] = false
		burst_pool[index] = entry

	for index in ring_pool.size():
		var entry: Dictionary = ring_pool[index]
		if not bool(entry["busy"]):
			continue
		entry["elapsed"] = float(entry["elapsed"]) + delta
		var duration := maxf(float(entry["duration"]), 0.001)
		var progress := clampf(float(entry["elapsed"]) / duration, 0.0, 1.0)
		var ring := entry["node"] as MeshInstance3D
		var material := entry["material"] as ShaderMaterial
		var start_scale: Vector3 = entry["start_scale"]
		var target_scale: Vector3 = entry["target_scale"]
		ring.scale = start_scale.lerp(target_scale, progress)
		if bool(entry["fade"]) and material != null:
			material.set_shader_parameter("intensity", float(entry["alpha"]) * (1.0 - progress))
		if progress >= 1.0:
			ring.visible = false
			entry["busy"] = false
		ring_pool[index] = entry

	for index in root_spike_pool.size():
		var entry: Dictionary = root_spike_pool[index]
		if not bool(entry["busy"]):
			continue
		entry["elapsed"] = float(entry["elapsed"]) + delta
		var duration := maxf(float(entry["duration"]), 0.001)
		var progress := clampf(float(entry["elapsed"]) / duration, 0.0, 1.0)
		var rise := clampf(progress / 0.22, 0.0, 1.0)
		var height := float(entry["height"])
		var spike := entry["node"] as MeshInstance3D
		var material := entry["material"] as StandardMaterial3D
		var spike_position: Vector3 = entry["position"]
		spike.global_position = spike_position + Vector3.UP * height * rise * 0.5
		spike.scale = Vector3(1.0, height * rise, 1.0)
		var tint: Color = entry["color"]
		if progress > 0.58:
			tint.a = 1.0 - clampf((progress - 0.58) / 0.42, 0.0, 1.0)
		material.albedo_color = tint
		material.emission_energy_multiplier = 1.4 * tint.a
		if progress >= 1.0:
			spike.visible = false
			spike.scale = Vector3.ONE
			entry["busy"] = false
		root_spike_pool[index] = entry

	for index in shell_beam_pool.size():
		var entry: Dictionary = shell_beam_pool[index]
		if not bool(entry["busy"]):
			continue
		entry["remaining"] = float(entry["remaining"]) - delta
		var beam := entry["node"] as MeshInstance3D
		var material := entry["material"] as StandardMaterial3D
		var tint := material.albedo_color
		tint.a = 0.95 * clampf(float(entry["remaining"]) / 0.35, 0.0, 1.0)
		material.albedo_color = tint
		if float(entry["remaining"]) <= 0.0:
			beam.visible = false
			entry["busy"] = false
		shell_beam_pool[index] = entry

	_update_lightning_pool(delta)
	_update_earthquake_pool(delta)
	_update_number_labels(delta)


func _update_lightning_pool(delta: float) -> void:
	for index in lightning_pool.size():
		var entry: Dictionary = lightning_pool[index]
		if not bool(entry["busy"]):
			continue
		entry["remaining"] = float(entry["remaining"]) - delta
		var remaining := float(entry["remaining"])
		var progress := clampf(1.0 - remaining / 0.45, 0.0, 1.0)
		var light := entry["light"] as OmniLight3D
		light.light_energy = 7.0 * (1.0 - progress)
		var flash := entry["flash"] as MeshInstance3D
		flash.scale = Vector3.ONE * (1.0 + 1.4 * progress)
		var flash_material := entry["flash_material"] as StandardMaterial3D
		var tint := flash_material.albedo_color
		tint.a = 0.75 * (1.0 - progress)
		flash_material.albedo_color = tint
		if remaining <= 0.0:
			var root := entry["root"] as Node3D
			root.visible = false
			for segment in entry["segments"]:
				(segment as MeshInstance3D).visible = false
			flash.visible = false
			light.visible = false
			entry["busy"] = false
		lightning_pool[index] = entry


func _update_earthquake_pool(delta: float) -> void:
	for index in earthquake_pool.size():
		var entry: Dictionary = earthquake_pool[index]
		if not bool(entry["busy"]):
			continue
		entry["remaining"] = float(entry["remaining"]) - delta
		var duration := maxf(float(entry["duration"]), 0.001)
		var progress := clampf(1.0 - float(entry["remaining"]) / duration, 0.0, 1.0)
		var material := entry["material"] as StandardMaterial3D
		var tint := material.albedo_color
		tint.a = 0.95 * (1.0 - progress)
		material.albedo_color = tint
		material.emission_energy_multiplier = 1.8 * (1.0 - progress)
		if float(entry["remaining"]) <= 0.0:
			(entry["node"] as MeshInstance3D).visible = false
			entry["busy"] = false
		earthquake_pool[index] = entry


func _update_number_labels(delta: float) -> void:
	for index in range(number_label_animations.size() - 1, -1, -1):
		var entry: Dictionary = number_label_animations[index]
		var label := entry["label"] as Label3D
		if label == null or not is_instance_valid(label):
			number_label_animations.remove_at(index)
			continue
		entry["elapsed"] = float(entry["elapsed"]) + delta
		var duration := maxf(float(entry["duration"]), 0.001)
		var progress := clampf(float(entry["elapsed"]) / duration, 0.0, 1.0)
		var from: Vector3 = entry["from"]
		var to: Vector3 = entry["to"]
		label.global_position = from.lerp(to, progress)
		if bool(entry.get("pop", false)):
			label.scale = Vector3.ONE * lerpf(1.18, 1.0, clampf(float(entry["elapsed"]) / 0.18, 0.0, 1.0))
		var fade_start := float(entry.get("fade_start", 0.0))
		if progress >= fade_start:
			var fade := clampf((progress - fade_start) / maxf(0.001, 1.0 - fade_start), 0.0, 1.0)
			var tint := label.modulate
			tint.a = 1.0 - fade
			label.modulate = tint
		if progress >= 1.0:
			number_label_animations.remove_at(index)
			_release_number_label(label)


func _animate_number_label(label: Label3D, target: Vector3, duration: float, fade_start: float, pop: bool) -> void:
	number_label_animations.append({
		"label": label,
		"from": label.global_position,
		"to": target,
		"duration": maxf(duration, 0.05),
		"elapsed": 0.0,
		"fade_start": fade_start,
		"pop": pop,
	})


func _acquire_burst(requested_count: int) -> Dictionary:
	var selected_index := -1
	var best_difference := INF
	for index in burst_pool.size():
		var entry: Dictionary = burst_pool[index]
		if bool(entry["busy"]):
			continue
		var difference := absf(float(entry["count"]) - float(requested_count))
		if difference < best_difference:
			best_difference = difference
			selected_index = index
	if selected_index < 0:
		return {}
	var selected: Dictionary = burst_pool[selected_index]
	selected["busy"] = true
	selected["remaining"] = 1.2
	burst_pool[selected_index] = selected
	return selected


func _activate_ring(pos: Vector3, color: Color, duration: float, start_scale: Vector3, target_scale: Vector3, fade: bool, alpha: float) -> void:
	for index in ring_pool.size():
		var entry: Dictionary = ring_pool[index]
		if bool(entry["busy"]):
			continue
		var ring := entry["node"] as MeshInstance3D
		var material := entry["material"] as ShaderMaterial
		var tint := color
		tint.a = alpha
		if material != null:
			material.set_shader_parameter("glow_color", tint)
			material.set_shader_parameter("intensity", alpha)
		ring.global_position = pos
		ring.scale = start_scale
		ring.visible = true
		entry["busy"] = true
		entry["elapsed"] = 0.0
		entry["duration"] = duration
		entry["start_scale"] = start_scale
		entry["target_scale"] = target_scale
		entry["fade"] = fade
		entry["alpha"] = alpha
		ring_pool[index] = entry
		return


func _acquire_lightning_set() -> Dictionary:
	for index in lightning_pool.size():
		var entry: Dictionary = lightning_pool[index]
		if bool(entry["busy"]):
			continue
		entry["busy"] = true
		lightning_pool[index] = entry
		return entry
	return {}


func lightning_strike_fx(target: Vector3, bolt_color := Color(0.55, 0.85, 1.0), source: Variant = null) -> void:
	if not _tutorial_fx_allowed(source):
		return
	var entry := _acquire_lightning_set()
	if entry.is_empty():
		return
	var root := entry["root"] as Node3D
	var core_material := entry["core_material"] as StandardMaterial3D
	var halo_material := entry["halo_material"] as StandardMaterial3D
	var flash_material := entry["flash_material"] as StandardMaterial3D
	core_material.albedo_color = bolt_color
	core_material.emission = bolt_color
	halo_material.albedo_color = Color(bolt_color.r, bolt_color.g, bolt_color.b, 0.22)
	halo_material.emission = bolt_color
	flash_material.albedo_color = Color(bolt_color.r, bolt_color.g, bolt_color.b, 0.75)
	flash_material.emission = bolt_color
	var segments: Array = entry["segments"]
	var used := 0
	var start := target + Vector3(randf_range(-1.2, 1.2), 15.0, randf_range(-1.2, 1.2))
	var current := start
	var bolts := 11
	for i in range(bolts):
		var t := float(i + 1) / float(bolts)
		var next := start.lerp(target, t) + Vector3(randf_range(-0.8, 0.8), 0.0, randf_range(-0.8, 0.8)) * (1.0 - t * 0.65)
		if i == bolts - 1:
			next = target
		_place_lightning_segment(segments, used, current, next, 0.05)
		used += 1
		if i == 4 or i == 7:
			var branch_end := current + Vector3(randf_range(-1.6, 1.6), -randf_range(0.8, 1.8), randf_range(-1.6, 1.6))
			_place_lightning_segment(segments, used, current, branch_end, 0.032)
			used += 1
		current = next
	for slot in range(used, (LIGHTNING_SEGMENTS + LIGHTNING_BRANCHES)):
		(segments[slot * 2] as MeshInstance3D).visible = false
		(segments[slot * 2 + 1] as MeshInstance3D).visible = false
	var flash := entry["flash"] as MeshInstance3D
	flash.position = target + Vector3(0.0, 0.7, 0.0)
	flash.scale = Vector3.ONE
	flash.visible = true
	var light := entry["light"] as OmniLight3D
	light.global_position = target + Vector3(0.0, 1.4, 0.0)
	light.light_color = bolt_color
	light.light_energy = 7.0
	light.visible = true
	root.visible = true
	entry["remaining"] = 0.45
	entry["busy"] = true
	burst(target + Vector3(0.0, 0.5, 0.0), bolt_color, 22, source)
	_activate_ring(Vector3(target.x, 0.22, target.z), bolt_color, 0.38, Vector3.ONE * 0.35, Vector3.ONE * 3.2, true, 0.85)


## Places one pooled core/halo pair. The set owns the nodes and materials; only
## the transforms change per cast, like the old per-cast code did.
func _place_lightning_segment(segments: Array, slot: int, from: Vector3, to: Vector3, thickness: float) -> void:
	if slot * 2 + 1 >= segments.size():
		return
	var diff := to - from
	var length := diff.length()
	if length < 0.001:
		return
	var y_axis := diff.normalized()
	var x_axis := y_axis.cross(Vector3.UP)
	if x_axis.length() < 0.01:
		x_axis = y_axis.cross(Vector3.RIGHT)
	x_axis = x_axis.normalized()
	var z_axis := x_axis.cross(y_axis).normalized()
	var center := (from + to) * 0.5
	var core := segments[slot * 2] as MeshInstance3D
	core.transform = Transform3D(Basis(x_axis * thickness, y_axis * length, z_axis * thickness), center)
	core.visible = true
	var halo := segments[slot * 2 + 1] as MeshInstance3D
	var halo_radius := thickness * 3.4
	halo.transform = Transform3D(Basis(x_axis * halo_radius, y_axis * length, z_axis * halo_radius), center)
	halo.visible = true


func _activate_shell_beam(pos: Vector3, beam_color := Color(0.85, 0.7, 1.0, 0.95), source: Variant = null) -> void:
	if not _tutorial_fx_allowed(source):
		return
	for index in shell_beam_pool.size():
		var entry: Dictionary = shell_beam_pool[index]
		if bool(entry["busy"]):
			continue
		var beam := entry["node"] as MeshInstance3D
		var material := entry["material"] as StandardMaterial3D
		material.albedo_color = beam_color
		material.emission = Color(beam_color.r, beam_color.g, beam_color.b)
		beam.global_position = pos + Vector3(0.0, 8.0, 0.0)
		beam.scale = Vector3.ONE
		beam.visible = true
		entry["busy"] = true
		entry["remaining"] = 0.35
		shell_beam_pool[index] = entry
		return


func _acquire_projectile() -> MeshInstance3D:
	for index in projectile_pool.size():
		var entry: Dictionary = projectile_pool[index]
		if bool(entry["busy"]):
			continue
		entry["busy"] = true
		projectile_pool[index] = entry
		return entry["node"] as MeshInstance3D
	return null


func _release_projectile(node: Node3D, pooled: bool) -> void:
	if not pooled:
		node.queue_free()
		return
	node.visible = false
	for index in projectile_pool.size():
		var entry: Dictionary = projectile_pool[index]
		if entry["node"] == node:
			entry["busy"] = false
			projectile_pool[index] = entry
			return


func play_sfx(key: String, volume_db := -4.0, pitch := 1.0) -> void:
	if not sfx_streams.has(key) or sfx_players.is_empty():
		return
	var profiler_start := Time.get_ticks_usec() if CombatProfiler.enabled else 0
	for offset in range(sfx_players.size()):
		var index := (sfx_index + offset) % sfx_players.size()
		var player := sfx_players[index]
		if player.is_playing():
			continue
		player.stream = sfx_streams[key]
		player.volume_db = volume_db
		player.pitch_scale = pitch
		player.play()
		if CombatProfiler.enabled:
			CombatProfiler.mark("sfx", "%s %.1fms" % [key, (Time.get_ticks_usec() - profiler_start) / 1000.0])
		sfx_index = (index + 1) % sfx_players.size()
		return


## QA-only audible-event log. Off unless `--sfx-net-log` is passed. Local calls
## name the event that a client heard from its own simulation (`via=local`),
## replicated calls pass `via=net`, so the runner can tell "the host heard it
## because it simulated it" from "the guest heard it because the server told it".
func sfx_qa_log(event: String, source_id := 0, target_id := 0, via := "local") -> void:
	if not _sfx_qa:
		return
	var wall_msec := int(Time.get_unix_time_from_system() * 1000.0)
	print("[SFX-QA] role=%s event=%s src=%d target=%d via=%s wall=%d t=%d" % [
		"host" if network_host else "guest", event, source_id, target_id, via,
		wall_msec, Time.get_ticks_msec(),
	])


## Plays a combat sound that another client simulated. The stream comes from
## the existing SFX pool and the existing class assets, so a guest hears the
## same swing/impact as the owner without a new asset or channel. `event_name`
## is the stable category for the [SFX-QA] log (hit, swing, death, ...), while
## `stream_key` selects the class variant.
func play_net_sfx(stream_key: String, volume_db: float, source_id: int, target_id: int, event_name: String) -> void:
	# A replicated sound is a 2D pooled stream, so it would otherwise play at the
	# same level for a fight 40 m away. Attenuate by the real distance between
	# the source puppet and the listener's camera: 0 m keeps the full volume,
	# 26 m is ~-24 dB (the clamp floor), and a missing source keeps it as is.
	var played_db := volume_db
	var source_node := _node_for_network_id(source_id)
	if source_node != null and is_instance_valid(source_node) \
			and camera != null and is_instance_valid(camera):
		var distance := source_node.global_position.distance_to(camera.global_position)
		played_db += linear_to_db(clampf(1.0 - distance / 26.0, 0.06, 1.0))
	play_sfx(stream_key, played_db)
	sfx_qa_log(event_name, source_id, target_id, "net")


func _impact_sfx_key(hero_class: int) -> String:
	match hero_class:
		1:
			return "impact_mage"
		2:
			return "impact_fairy"
		_:
			return "impact_warrior"


func _impact_sfx_volume(hero_class: int) -> float:
	# Mirrors HeroUnit._play_class_hit_sfx exactly; the mix is unchanged.
	return -8.0 if hero_class == 1 else -7.0


func _attack_sfx_key(hero_class: int) -> String:
	match hero_class:
		1:
			return "attack_mage"
		2:
			return "attack_fairy"
		_:
			return "attack_warrior"


func _attack_sfx_volume(hero_class: int) -> float:
	match hero_class:
		0:
			return -5.0
		1:
			return -7.0
		2:
			return -6.0
		_:
			return -6.0


## Replicated cast sound. The attack packet names the skill, so a guest plays the
## closest sound already in the SFX pool instead of staying silent. No new
## assets: these are the caster's class/ability keys (or "magic"/"thunder").
func _remote_cast_sfx_key(skill: String) -> String:
	match skill:
		"fear_ult":
			# The warrior's horror cry, exactly what the caster hears. It used
			# to map to "thunder" (the shell sound) on every other client.
			return "warrior_ult"
		"ult_lightning_storm":
			return "thunder"
		"golden_blessing", "heal", "crit_buff":
			return "fairy_ult"
		"stun_shot", "crit_shot":
			return "attack_fairy"
		"shadow_assassin", "root":
			return "magic"
		"stun", "fairy_ult":
			# Impact tags, not casts: the hit sound already plays from the
			# damage packet, and a cast sound here would double it.
			return ""
		_:
			return "magic"


func _remote_cast_sfx_volume(skill: String) -> float:
	# Guests stack several replicated casts in one frame (three allies casting,
	# the storm re-sounding the same name), so every level here sits ~6 dB below
	# the caster's own mix. The old -4 dB thunder clipped the Master bus.
	match skill:
		"fear_ult":
			# The caster's own cry is -7 dB; this keeps it 6 dB under that.
			return -13.0
		"ult_lightning_storm":
			# Same level as the local storm tick (mage_storm_tick plays -16 dB)
			# instead of the -4 dB that drowned out every other sound.
			return -16.0
		"golden_blessing":
			return -10.0
		"heal", "crit_buff":
			return -15.0
		_:
			return -13.0


## Server slot -> spawn row index. Light team (0) reads slots 0..2 left to
## right; the dark team is mirrored, so slot 3 is the dark-side counterpart of
## the light slot 0 point and slot 5 of light slot 2 (server/ws.go lays both
## teams out with x = ((slot%3)-1)*2).
func _network_spot_index(team: int, slot: int) -> int:
	var idx := posmod(slot, 3)
	return idx if team == 0 else 2 - idx


## Spawn point for a server slot 0..5. Same six points start_match uses.
func network_spot_for(team: int, slot: int) -> Vector3:
	var light_spots: Array[Vector3] = [Vector3(-2.0, 0.76, BASE_POSITION_Z - 1.5), Vector3(0.0, 0.76, BASE_POSITION_Z - 1.0), Vector3(2.0, 0.76, BASE_POSITION_Z - 1.5)]
	var dark_spots: Array[Vector3] = [Vector3(2.0, 0.76, -BASE_POSITION_Z + 1.5), Vector3(0.0, 0.76, -BASE_POSITION_Z + 1.0), Vector3(-2.0, 0.76, -BASE_POSITION_Z + 1.5)]
	var spots: Array[Vector3] = light_spots if clampi(team, 0, 1) == 0 else dark_spots
	return spots[_network_spot_index(clampi(team, 0, 1), slot)]


## Slot of the local player in the match_start roster, or -1 when the server
## does not send slots (old build).
func _network_local_slot() -> int:
	var local_id := int(NetworkManager.local_peer_id)
	if local_id <= 0:
		return -1
	for entry in network_match_players:
		if entry is Dictionary and int(entry.get("id", 0)) == local_id:
			return int(entry.get("slot", -1))
	return -1


func _network_local_spawn_spot(team: int, fallback: Vector3) -> Vector3:
	var slot := _network_local_slot()
	if slot >= 0:
		return network_spot_for(team, slot)
	return fallback


## Slots already taken by humans in the roster, so a bot can never be placed
## on a teammate even if the server sends a duplicate slot.
func _network_occupied_slots() -> Dictionary:
	var used := {}
	for entry in network_match_players:
		if entry is Dictionary and not bool(entry.get("bot", false)):
			var slot := int(entry.get("slot", -1))
			if slot >= 0:
				used[slot] = true
	return used


func _first_free_network_slot(team: int, used_slots: Dictionary) -> int:
	for index in 3:
		var slot: int = index if team == 0 else index + 3
		if not used_slots.has(slot):
			return slot
	return -1


## One bot's spawn point. The server slot (0..5) is unique per match, so it is
## used as-is; a duplicate slot picks the first free team spot, and an old
## server without slots (or an unknown id) keeps the legacy round-robin order.
func _network_bot_spot(entry: Dictionary, next_index: Array, used_slots: Dictionary) -> Vector3:
	var bot_team := clampi(int(entry.get("team", 0)), 0, 1)
	var slot := int(entry.get("slot", -1))
	if slot < 0:
		# Old server: bot ids are -slot-1 (see wsBot ids in server/ws.go).
		slot = -int(entry.get("id", 0)) - 1
	if slot >= 0 and slot < 6:
		if used_slots.has(slot):
			slot = _first_free_network_slot(bot_team, used_slots)
		if slot >= 0:
			used_slots[slot] = true
			return network_spot_for(bot_team, slot)
	# No usable slot at all: legacy per-team order, only ever hit by old data.
	var fallback_index: int = mini(int(next_index[bot_team]), 2)
	next_index[bot_team] = fallback_index + 1
	var fallback_slot: int = fallback_index if bot_team == 0 else fallback_index + 3
	return network_spot_for(bot_team, fallback_slot)


func start_match(player_class: int, requested_team: int = -1) -> void:
	if state != "select" or match_started:
		return
	if tutorial_mode:
		# The tutorial always teaches the Warrior; the lobby class choice is
		# intentionally ignored here. Normal matches are untouched.
		player_class = HeroUnit.Cls.WARRIOR
		get_tree().set_meta("selected_class", HeroUnit.Cls.WARRIOR)
	match_started = true
	state = "starting"
	# Shared start instant, computed FIRST, before any spawn or warm. Every
	# client was given the same wall-clock instant by match_begin. A solo match
	# gets the same 5 s locally. A takeover gets the remaining server window (or
	# a full local one), so a late player also sees the digits; only the
	# tutorial keeps start_ms == 0, straight to live. This has to be known
	# before the warms so
	# the countdown can be drawn while they run (they used to be awaited first
	# and ate the whole window: left was already 0 and the digits never showed).
	var start_ms := 0
	if tutorial_mode:
		start_ms = 0
	elif network_play and network_start_local_ms > 0:
		start_ms = network_start_local_ms
		# The scene built after match_begin (arena, decor, audio, pools, HUD,
		# spawns) can eat 2-5 s of the server's 5.5 s window, so the countdown
		# started with ~0-1 s left and showed "1" instead of 5 4 3 2 1. When
		# that much of the window is already gone, run a local catch-up
		# countdown instead: the hero stands on the spawn under the base shield
		# in state "starting", so nothing can hurt it and the server's live
		# start only ever arrives after the digits.
		if start_ms - Time.get_ticks_msec() < 4000:
			start_ms = Time.get_ticks_msec() + 5000
	elif not network_play:
		start_ms = Time.get_ticks_msec() + 5000
	Stats.track("match_start", {
		"class": ["warrior", "mage", "fairy"][clampi(player_class, 0, 2)],
		"network": network_play,
		"tutorial": tutorial_mode,
		"bot_difficulty": bot_difficulty,
		"novice": MetaProgression.novice,
		"matches_played": MetaProgression.matches_played,
	})
	p_kills = 0
	p_deaths = 0
	p_damage = 0.0
	p_crystals = 0
	p_shells_destroyed = 0
	match_end_reason = ""
	match_aborted = false
	match_resume_pending = false
	time_up_announced = false
	gold_earned_this_match = 0
	gold = 0 if tutorial_mode else TEST_STARTING_GOLD
	death_camera_active = false
	shop_open = false
	purchased_shop_items.clear()
	used_bot_callsigns.clear()
	network_bots.clear()
	_bot_heartbeat_positions.clear()
	_bot_heartbeat_timer = 0.0
	_reset_bot_skin_plan()
	if network_play:
		NetworkManager.clear_bots()
	var player_team := requested_team
	if network_play:
		# The server balances teams and puts the real team in match_start. The
		# requested team is only a preference; using it here put the local hero
		# on a different side than every guest saw, and the side skin (and the
		# search card) disagreed with the battle body.
		player_team = clampi(int(NetworkManager.assigned_team), 0, 1)
	elif player_team < 0:
		player_team = int(get_tree().get_meta("selected_team", get_meta("selected_team", 0)))
	player_team = clampi(player_team, 0, 1)
	var classes: Array[int] = [HeroUnit.Cls.WARRIOR, HeroUnit.Cls.MAGE, HeroUnit.Cls.FAIRY]
	var ally_classes: Array[int] = []
	for c in classes:
		if c != player_class:
			ally_classes.append(c)
	var light_spots: Array[Vector3] = [network_spot_for(0, 0), network_spot_for(0, 1), network_spot_for(0, 2)]
	# The dark array keeps its original visual order (+2, 0, -2): solo matches
	# index it by ally/enemy number, network slots come from network_spot_for().
	var dark_spots: Array[Vector3] = [network_spot_for(1, 5), network_spot_for(1, 4), network_spot_for(1, 3)]
	var own_spots: Array[Vector3] = light_spots if player_team == 0 else dark_spots
	var enemy_spots: Array[Vector3] = dark_spots if player_team == 0 else light_spots
	var enemy_team := 1 - player_team
	var player_spot := own_spots[0]
	if network_play:
		player_spot = _network_local_spawn_spot(player_team, own_spots[0])
	var player_slot := player_team * 3
	if network_play:
		var local_slot := _network_local_slot()
		if local_slot >= 0:
			player_slot = local_slot
	if tutorial_mode:
		# Warm the bodies the lesson shows first in the REAL tutorial world
		# BEFORE they exist: the loading-screen WarmupFlow drew its rigs in its
		# own World3D, so the arena fog/base-light variants still linked on the
		# first Barbarian/skeleton spawn (visible freezes in the lesson).
		# Same pattern as _warm_rig_scenes: own_world_3d = false, y = -100.
		await _warm_tutorial_rigs(player_team)
	player = _spawn_hero(player_class, player_team, true, player_spot, "normal", 0, player_slot)
	if network_play and not network_takeover.is_empty():
		_apply_network_takeover_state(player)
	if DeviceProfile.mobile_ui:
		await get_tree().process_frame
	if not tutorial_mode:
		if network_play:
			if network_host:
				await _spawn_network_bots()
		else:
			var ai_index := 1
			for c in ally_classes:
				_spawn_hero(c, player_team, false, own_spots[mini(ai_index, 2)], "normal", 0, player_team * 3 + ai_index)
				ai_index += 1
				if DeviceProfile.mobile_ui:
					await get_tree().process_frame
			for i in classes.size():
				_spawn_hero(classes[i], enemy_team, false, enemy_spots[mini(i, 2)], "normal", 0, enemy_team * 3 + i)
				if DeviceProfile.mobile_ui:
					await get_tree().process_frame
	# Heroes are already spawned (so nothing waits on this for the player to
	# exist). Everything that used to be awaited right here — the tail of the
	# clash warm, the heavy combat-world warm, the first-clash VFX warm and the
	# Huntress crit warm — now runs in the BACKGROUND (see
	# _run_match_start_warms), in parallel with the countdown below. Awaiting
	# them inline is what broke the countdown: on web they took ~5-7 s, the
	# server's 5.5 s window (matchBeginDelay) had already passed by the time the
	# loop started, left was 0 and 5·4·3·2·1 was never drawn — the player saw
	# the warm's flying bars and then "В БОЙ!".
	#
	# state stays "starting" until BOTH start_ms has passed AND _start_warms_done
	# is set, so the warms abort on "live" exactly as before and the first live
	# frame never shares a frame with a warm compile.
	var crit_warmer: Node = player if player_class == HeroUnit.Cls.FAIRY else null
	_run_match_start_warms(crit_warmer)
	# Pre-fight countdown: the same digits at the same instant for every player,
	# drawn while the warms run behind them. A solo match gets the same
	# countdown locally. Only the tutorial keeps start_ms == 0: no countdown,
	# straight to live (but still after the warms, as before).
	if start_ms > 0:
		if hud != null:
			hud.hide_class_select()
		var hold_cap_ms := 0
		var now_ms := Time.get_ticks_msec()
		while now_ms < start_ms or not _start_warms_done:
			if now_ms >= start_ms:
				# A slow warm holds the last digit ("1") instead of showing a
				# "0". The cap is a safety net only: a warm coroutine that died
				# on a script error must never leave the match stuck in
				# "starting" forever (going live aborts the rest of the warm).
				if hold_cap_ms == 0:
					hold_cap_ms = now_ms + 12000
				elif now_ms >= hold_cap_ms:
					push_warning("[MatchStart] start warms did not finish, going live")
					break
			var left := int(ceil((start_ms - now_ms) / 1000.0))
			if hud != null:
				hud.show_countdown(clampi(left, 1, 5))
			await get_tree().process_frame
			now_ms = Time.get_ticks_msec()
		if hud != null:
			hud.show_fight()
	else:
		# No countdown (tutorial, takeover): the first live frame still waits for
		# the warms, exactly as the inline awaits used to.
		while not _start_warms_done:
			await get_tree().process_frame
	state = "live"
	if network_play:
		_setup_network_play()
	if music != null and is_instance_valid(music):
		# Start the battle loop from the beginning, not from the class-select
		# time; otherwise a long lobby eats most of the track.
		music.play()
	match_time = MATCH_LENGTH
	if network_play and not network_takeover.is_empty():
		var takeover_left := int(network_takeover.get('match_time_left_ms', -1))
		if takeover_left >= 0:
			match_time = maxf(0.0, float(takeover_left) / 1000.0)
	shell_phase = "idle"
	shell_last_boundary = 0
	shell_cycle_timer = SHELL_SPAWN_INTERVAL
	shell_timer = SHELL_SPAWN_INTERVAL
	shell_hold_timer = 0.0
	shell_death_event_seen = false
	shell_trace_timer = 0.0
	shell_echo_phase = ""
	shell_echo_alive = false
	sudden_death_shell_spawned = false
	if not tutorial_mode:
		play_sfx("match_start", -4.0)
	if hud != null:
		hud.hide_class_select()
		if tutorial_mode:
			tutorial_controller = TUTORIAL_CONTROLLER_SCRIPT.new()
			tutorial_controller.name = "TutorialController"
			tutorial_controller.set("game", self)
			add_child(tutorial_controller)
			if not hud.is_connected("tutorial_skip_requested", Callable(tutorial_controller, "request_skip")):
				hud.connect("tutorial_skip_requested", Callable(tutorial_controller, "request_skip"))
			hud.call("set_tutorial_skip_visible", true)
			tutorial_controller.call("begin")
			# Progressive warm continues in the lesson: the match-search flow
			# already warmed the big set, this finishes the remaining probes in
			# the calm walking stages. It is an autoload, so the queue survives
			# back to the lobby and into the next battle.
			call_deferred("_enter_tutorial_warm")
			# First cast/hit/projectile warm in the real world while the player
			# runs to the arena center (the match-only combat/clash warms never
			# run in the lesson). See _warm_tutorial_first_cast.
			call_deferred("_warm_tutorial_first_cast")
			# Warm during the welcome card, not before it: the card is already
			# on screen and the player still has to run to the arena center
			# before the duel starts. Also after a successful loading-screen
			# prewarm: that flow drew its rigs in its own World3D, so the
			# lesson's real-world variants were still cold.
			call_deferred("_warm_tutorial_assets")
		else:
			announce("Бой за осколки!", Color(1.0, 0.86, 0.55), 2.6)


## Background half of start_match: the warms that used to be awaited inline
## between the spawns and the countdown. It is called without await from
## start_match, so it runs in parallel with the visible 5·4·3·2·1 countdown and
## latches _start_warms_done when the last warm returns. start_match only flips
## state to "live" after start_ms AND that flag.
##
## Order is unchanged from the inline version: give the _ready clash warm a
## 400 ms head start (both passes show the same pooled props, never in the same
## frame), then the combat-world warm, then the Huntress crit visuals. Each of
## those aborts itself as soon as state becomes "live" (_warm_aborted /
## _warm_remote_bodies gate), which is why start_match holds "starting" until
## this returns.
##
## A match whose battle loading card finished (`_card_warmed`) already drew the
## bodies, clips, hit scenes, labels, pooled VFX and the flat environment before
## client_ready. It only runs the real-scene confirm, so the countdown is a clean
## 5 s sync instead of a 5-7 s warm; solo and tutorial keep the full pass.
func _run_match_start_warms(crit_warmer: Node) -> void:
	_start_warms_done = false
	var clash_warm_deadline := Time.get_ticks_msec() + 400
	while _clash_warm_running and not _clash_warm_done and Time.get_ticks_msec() < clash_warm_deadline:
		await get_tree().process_frame
	if not tutorial_mode and not _combat_warm_done:
		if _card_warmed:
			# Confirm the freshly spawned heroes, the fountain corner, two hit
			# scenes and the shell/shard in the REAL match world. Everything
			# else was drawn on the card.
			print("[MatchStart] battle card warmed: confirm-only combat warm")
			await _warm_combat_confirm()
		else:
			# Warm the freshly spawned hero models, both spawn clusters, the
			# fountain, the shell, the shard, the blessing and every hit VFX in
			# the REAL match world. This is the set that used to compile on the
			# first live frame / first shell spawn / first fountain visit.
			# `_warm_first_clash_vfx` is not repeated: the _ready first-clash
			# warm (or the card) already draws that hit scene.
			await _warm_combat_world()
	if crit_warmer != null and is_instance_valid(crit_warmer) and crit_warmer.has_method("warm_crit_cast_visuals"):
		# The Huntress crit channel tints the equipped bow and spawns additive
		# sparks. Those pipelines would compile on the player's first skill
		# press (20-60 ms on Forward+, 300-400 ms on Compatibility), so draw
		# them once now, before the countdown ends. Kept here even with a warmed
		# card: the tinted copy is per equipped weapon and only exists on the
		# real hero (2 frames, measured cheap).
		await crit_warmer.call("warm_crit_cast_visuals")
	_start_warms_done = true


## Deterministic showcase-skin plan for the match. Computed once from the frozen
## match roster (bot ids, classes, teams) and the room id; all are identical on
## every client, so the host, all guests and a promoted host after migration
## agree on which bots wear skins. 1 or 2 bots receive a premium skin of their
## own class AND their own side, preferably one per side; the rest get the side
## default (0 on Light, the free minion on Dark). Never called per frame and
## never re-rolled mid-match.
func _ensure_bot_skin_plan() -> void:
	if _bot_skin_plan_ready:
		return
	_bot_skin_plan.clear()
	var entries: Array = []
	var ids: Array[int] = []
	for entry in network_match_players:
		if not entry is Dictionary or not bool(entry.get("bot", false)):
			continue
		var bot_id := int(entry.get("id", 0))
		if bot_id >= 0:
			continue
		ids.append(bot_id)
		entries.append(entry)
	if entries.is_empty():
		# The roster is not here yet (a body arrived before match_start): leave
		# the plan unbuilt so the next call can still assign skins.
		return
	_bot_skin_plan_ready = true
	ids.sort()
	var seed := 17
	for bot_id in ids:
		seed = (seed * 131 + absi(bot_id) * 7) % 1000003
	seed = (seed * 131 + absi(NetworkManager.room_id)) % 1000003
	var premium_count := 1 + (seed % 2)
	# Order candidates by a stable per-bot hash instead of roster order: the
	# same two bots win on every client regardless of how the array arrived.
	var order: Array = []
	for entry in entries:
		var bot_id := int(entry.get("id", 0))
		var bot_class := clampi(int(entry.get("class", 0)), 0, 2)
		var bot_team := clampi(int(entry.get("team", 0)), 0, 1)
		order.append({
			"id": bot_id,
			"class": bot_class,
			"team": bot_team,
			"key": (seed + absi(bot_id) * 7919) % 1000003,
		})
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["key"]) < int(b["key"]))
	var used_skins: Array[int] = []
	# Pass 1: one premium bot per side (order of the sides is seed-stable).
	# A side with no class that has a premium skin is skipped; pass 2 then
	# fills the remaining slot from either side, still never cross-side.
	var side_order: Array[int] = []
	if seed % 2 == 0:
		side_order.append(0)
		side_order.append(1)
	else:
		side_order.append(1)
		side_order.append(0)
	for bot_team in side_order:
		if _bot_skin_plan.size() >= premium_count:
			break
		_assign_side_premium(bot_team, order, used_skins)
	if _bot_skin_plan.size() < premium_count:
		for item in order:
			if _bot_skin_plan.size() >= premium_count:
				break
			_try_assign_premium(item, used_skins)
	if not _bot_skin_plan.is_empty():
		print("[BOT] skin plan n=%d bots=%d premium=%d plan=%s" % [
			_bot_skin_plan.size(), entries.size(), premium_count,
			str(_bot_skin_plan),
		])


## First bot of `bot_team` (in the stable hash order) whose class has a premium
## skin for that side. Another bot of the same side is the fallback when the
## first candidate's class has none.
func _assign_side_premium(bot_team: int, order: Array, used_skins: Array[int]) -> bool:
	for item in order:
		if int(item["team"]) != bot_team:
			continue
		if _try_assign_premium(item, used_skins):
			return true
	return false


func _try_assign_premium(item: Dictionary, used_skins: Array[int]) -> bool:
	var bot_id := int(item["id"])
	if _bot_skin_plan.has(bot_id):
		return false
	var bot_team := int(item["team"])
	var bot_class := int(item["class"])
	var side_skins: Dictionary = BOT_PREMIUM_SKINS.get(bot_team, {})
	var skin_id := int(side_skins.get(bot_class, 0))
	if skin_id <= 0 or used_skins.has(skin_id):
		return false
	# Belt and braces: the catalogue's side is the only source of truth.
	if SkinCatalog.effective_skin_id(skin_id, bot_team, bot_class) != skin_id:
		return false
	_bot_skin_plan[bot_id] = skin_id
	used_skins.append(skin_id)
	return true


func _reset_bot_skin_plan() -> void:
	_bot_skin_plan.clear()
	_bot_skin_plan_ready = false


## Skin for one bot. A snapshot that already carries an id (a host-migration
## adoption or a replacement bot) wins; otherwise the deterministic match plan
## is used. The side rule is applied last: a skin from the other side becomes
## the side default (0 on Light, the free minion on Dark), never a cross-side body.
func _bot_skin_for(bot_id: int, info: Dictionary) -> int:
	var bot_team := clampi(int(info.get("team", 0)), 0, 1)
	var carried := int(info.get("skin_id", 0))
	var bot_class := clampi(int(info.get("class", 0)), 0, 2)
	if carried > 0:
		return SkinCatalog.effective_skin_id(carried, bot_team, bot_class)
	_ensure_bot_skin_plan()
	return SkinCatalog.effective_skin_id(int(_bot_skin_plan.get(bot_id, 0)), bot_team, bot_class)


func _spawn_network_bots() -> void:
	_ensure_bot_skin_plan()
	var next_index := [0, 0]
	var used_slots := _network_occupied_slots()
	for entry in network_match_players:
		if not entry is Dictionary or not bool(entry.get("bot", false)):
			continue
		var bot_team := clampi(int(entry.get("team", 0)), 0, 1)
		var bot_class := clampi(int(entry.get("class", 0)), 0, 2)
		var pos := _network_bot_spot(entry, next_index, used_slots)
		var bot_id := int(entry.get("id", 0))
		var bot := _spawn_hero(
			bot_class, bot_team, false, pos, bot_difficulty, _bot_skin_for(bot_id, entry),
			int(entry.get("slot", -bot_id - 1))
		)
		bot.network_id = bot_id
		bot.set_display_name(network_bot_name(entry))
		if int(bot.bot_skin_id) > 0:
			print("[BOT] skin id=%d class=%d skin=%d" % [
				bot_id, bot_class, int(bot.bot_skin_id),
			])
		network_bots[bot.network_id] = bot
		NetworkManager.register_bot(bot)
		if DeviceProfile.mobile_ui:
			# Five hero models in one frame were the visible hitch at the very
			# start of a network match. Spread them over frames behind the
			# class-select panel.
			await get_tree().process_frame


## Late entry: the server's bot played this slot while the scene was loading.
## The local hero takes its live HP, position, attack damage and cooldowns, so
## the takeover is a continuation and not a fresh spawn.
func _apply_network_takeover_state(hero: HeroUnit) -> void:
	if hero == null or not is_instance_valid(hero):
		return
	var slot := int(network_takeover.get('slot', -1))
	if slot < 0:
		slot = _network_local_slot()
	if slot >= 0:
		hero.team = clampi(slot / 3, 0, 1)
	# The body was built with the spawn team; a takeover slot can differ.
	hero.refresh_side_skin()
	if network_takeover.has('x') or network_takeover.has('z'):
		hero.global_position = Vector3(
			float(network_takeover.get('x', hero.global_position.x)),
			float(network_takeover.get('y', hero.global_position.y)),
			float(network_takeover.get('z', hero.global_position.z))
		)
		hero.rotation.y = float(network_takeover.get('rotation', hero.rotation.y))
	var max_hp := float(network_takeover.get('max_hp', hero.max_health))
	var hp := float(network_takeover.get('hp', hero.health))
	if max_hp > 0.0:
		hero.max_health = max_hp
	var damage := float(network_takeover.get('attack_damage', hero.attack_damage))
	if damage > 0.0:
		hero.attack_damage = damage
	hero.apply_network_sync(hp, max_hp, bool(network_takeover.get('alive', true)))
	hero._update_health_display()
	print('[NET] takeover applied slot=%d hp=%.0f/%.0f pos=(%.1f, %.1f)' % [
		slot, hero.health, hero.max_health, hero.global_position.x, hero.global_position.z,
	])


## Deterministic start-of-match cooldown for one ability. Slots are battle
## slots (team * 3 + index), so the six heroes never share a start value and
## the first cast of a match is never a synchronized volley.
func initial_ability_cd(slot: int, skill_index: int) -> float:
	return float(posmod(slot, 6)) * START_CD_HERO_STEP + float(skill_index) * START_CD_SKILL_STEP


func _spawn_hero(cls: int, team: int, is_player: bool, pos: Vector3, difficulty := "normal", skin_id := 0, start_slot := -1) -> HeroUnit:
	var h := HeroUnit.new()
	h.name = ("Player" if is_player else "%s_%d_%d" % [HeroUnit.CLASS_DATA[cls]["name"], team, heroes.size()])
	add_child(h)
	h.bot_difficulty = difficulty
	# Before setup(): it builds the visual, so the skin has to be known first.
	# Players ignore this (their skin comes from MetaProgression). A bot only
	# wears a skin of its own side; the host plan already obeys that, this is
	# the last gate for a snapshot or a hand-made call.
	h.bot_skin_id = SkinCatalog.effective_skin_id(skin_id, team, cls) if not is_player else 0
	h.setup(self, cls, team, is_player)
	if not tutorial_mode and state == "starting" and network_takeover.is_empty():
		# Staggered start cooldowns (see initial_ability_cd). A takeover, a
		# tutorial spawn and a mid-match bot replacement keep zero.
		var key := start_slot if start_slot >= 0 else h.team * 3 + h.hero_class
		for i in 3:
			h.ability_cds[i] = initial_ability_cd(key, i)
	if is_player:
		var nickname := MetaProgression.player_nickname.strip_edges()
		if not nickname.is_empty():
			h.set_display_name(nickname)
	else:
		h.set_display_name(_next_bot_callsign())
	h.global_position = pos
	h.rotation.y = 0.0 if team == 0 else PI
	heroes.append(h)
	return h


## Bots are shown as "БОТ 1234" everywhere (name plate, kill feed, scoreboard,
## results) - the same label the matchmaking search shows. Nicknames like
## "Искра" are never used in a battle.
func _next_bot_callsign() -> String:
	for _attempt in 64:
		var number := randi_range(1000, 9999)
		var callsign := "%s %04d" % [BOT_NAME_PREFIX, number]
		if not used_bot_callsigns.has(callsign):
			used_bot_callsigns.append(callsign)
			return callsign
	var fallback := "%s %04d" % [BOT_NAME_PREFIX, 1000 + used_bot_callsigns.size()]
	used_bot_callsigns.append(fallback)
	return fallback


## Accepts the server/search name and returns the name to display, or "" when a
## fresh local callsign must be generated. "БОТ 0421" is kept as "БОТ 0421"
## (one prefix, one number), "Игрок 3" and empty names are dropped.
func normalize_bot_name(raw: String) -> String:
	var value := raw.strip_edges()
	if value.is_empty():
		return ""
	var upper := value.to_upper()
	if upper.begins_with(BOT_NAME_PREFIX) or upper.begins_with("BOT"):
		var digits := ""
		for index in value.length():
			var character := value[index]
			if character >= "0" and character <= "9":
				digits += character
		if digits.length() >= 3:
			return "%s %s" % [BOT_NAME_PREFIX, digits.substr(0, 4)]
		return value
	if upper.begins_with("ИГРОК") or upper.begins_with("ПУТНИК"):
		return ""
	return value


## True for the server's battle callsign format ("БОТ 1234" / "BOT 1234").
func is_bot_callsign(name_text: String) -> bool:
	var parts := name_text.strip_edges().split(" ", false)
	if parts.size() != 2:
		return false
	var upper := String(parts[0]).to_upper()
	if upper != BOT_NAME_PREFIX and upper != "BOT":
		return false
	var digits := String(parts[1])
	if digits.length() != 4:
		return false
	for index in digits.length():
		if digits[index] < "0" or digits[index] > "9":
			return false
	return true


## Callsign for a bot that arrived without a proper one. Deterministic on the
## server bot id (-1..-8) so the host and every guest show the same name.
func bot_callsign_for_id(bot_id: int) -> String:
	var seed_id := absi(bot_id) if bot_id != 0 else 1
	var callsign := "%s %04d" % [BOT_NAME_PREFIX, 1000 + (seed_id * 1237) % 9000]
	if not callsign in used_bot_callsigns:
		used_bot_callsigns.append(callsign)
	return callsign


## The one place a bot's name is decided. A bot never wears a human nickname:
## when a player leaves, the server replaces his slot with a bot that keeps his
## name, and after a host change that bot used to be drawn as
## "БОТ Евгений Мартынов" right on top of the players. Battle bots are always
## "БОТ 1234"; a human nickname gets a callsign derived from the bot id.
func network_bot_name(info: Dictionary) -> String:
	var bot_id := int(info.get("id", 0))
	var raw := normalize_bot_name(String(info.get("name", "")))
	if not raw.is_empty() and is_bot_callsign(raw) and not _name_is_live_human(raw):
		return raw
	return bot_callsign_for_id(bot_id)


## A nickname that belongs to somebody who is still playing right now. Bots must
## not borrow it, and a live player must never be merged into a bot slot.
func _name_is_live_human(name_text: String) -> bool:
	var clean := name_text.strip_edges()
	if clean.is_empty():
		return false
	if player != null and is_instance_valid(player) and String(player.display_name).strip_edges() == clean:
		return true
	for remote in remote_players.values():
		if remote == null or not is_instance_valid(remote):
			continue
		# Node.get() takes one argument: the two-arg Dictionary form aborted
		# this whole helper mid-loop (SCRIPT ERROR "Expected 1 argument(s)")
		# whenever a guest puppet still existed, so the bot silently kept the
		# nickname of somebody who is still playing.
		if bool(remote.get("is_bot")):
			continue
		if String(remote.display_name).strip_edges() == clean:
			return true
	return false


## A network id that belongs to a human who is still in the match. Roster
## entries for these are never turned into a bot body.
func _is_live_human_id(peer_id: int) -> bool:
	if peer_id <= 0:
		# Server bot ids are negative: a bot id is never a human.
		return false
	if NetworkManager.local_peer_id != 0 and peer_id == NetworkManager.local_peer_id:
		return true
	var remote = remote_players.get(peer_id)
	if remote != null and is_instance_valid(remote):
		# Same one-argument Node.get() as above: the old two-arg call aborted
		# the guard, which made every roster id look like "not a human".
		return not bool(remote.get("is_bot"))
	return false


func clamp_to_arena(position: Vector3) -> Vector3:
	var clamped_x := clampf(position.x, -ARENA_SAFE_HALF_X, ARENA_SAFE_HALF_X)
	var clamped_z := clampf(position.z, -ARENA_SAFE_HALF_Z, ARENA_SAFE_HALF_Z)
	return Vector3(clamped_x, position.y, clamped_z)


func get_shop_items() -> Array:
	return SHOP_ITEMS


func get_shop_item_texture(item_id: String) -> Texture2D:
	return SHOP_ITEM_TEXTURES.get(item_id, null) as Texture2D


func coin_is_player_only(coin: Node3D) -> bool:
	# The "tutorial" meta marks the player's personal coins spawned by the
	# tutorial fountain task. They may be pulled and picked up by the player
	# only; bots must neither seek nor collect them. Regular fountain coins
	# carry no such flag and are for everyone.
	return coin != null and is_instance_valid(coin) and bool(coin.get_meta("tutorial", false))


func nearest_gold_coin(from_position: Vector3, max_distance: float = INF) -> Node3D:
	# Bot coin seeking. Player-only coins (the tutorial lesson) are invisible
	# here so bots never chase gold they are not allowed to take, and
	# max_distance keeps the detour local instead of pulling bots across the
	# arena.
	var closest_coin: Node3D = null
	var closest_distance := INF
	var max_distance_squared := max_distance * max_distance
	for coin in gold_coins:
		if coin == null or not is_instance_valid(coin):
			continue
		if coin_is_player_only(coin):
			continue
		var distance := from_position.distance_squared_to(coin.global_position)
		if distance > max_distance_squared:
			continue
		if distance < closest_distance:
			closest_distance = distance
			closest_coin = coin
	return closest_coin


func bot_has_affordable_shop_item(bot: HeroUnit) -> bool:
	if bot == null or not is_instance_valid(bot):
		return false
	if bot.is_player and not bot.afk_active:
		return false
	var wallet := gold if bot.is_player else bot.bot_gold
	var purchased: Array = purchased_shop_items if bot.is_player else bot.bot_purchased_shop_items
	for item in SHOP_ITEMS:
		if String(item["id"]) not in purchased and wallet >= int(item["price"]):
			return true
	return false


func bot_shop_goal() -> Vector3:
	return clamp_to_arena(SHOP_INTERACTION_POINT + Vector3(3.0, 0.0, 0.0))


func purchase_bot_shop_item(bot: HeroUnit) -> bool:
	if state != "live" or bot == null or not is_instance_valid(bot) or bot.dead:
		return false
	if bot.is_player and not bot.afk_active:
		return false
	if not is_hero_near_shop(bot):
		return false
	for item in SHOP_ITEMS:
		var item_id := String(item["id"])
		var price := int(item["price"])
		if bot.is_player:
			if item_id in purchased_shop_items or gold < price:
				continue
			if buy_item(item_id, true):
				return true
		else:
			if item_id in bot.bot_purchased_shop_items or bot.bot_gold < price:
				continue
			if not bot.apply_shop_item(item_id):
				return false
			bot.bot_gold -= price
			bot.match_gold_spent += price
			bot.bot_purchased_shop_items.append(item_id)
			return true
	return false


func award_gold(amount: int) -> void:
	if amount <= 0:
		return
	gold += amount
	gold_earned_this_match += amount
	if hud != null:
		hud.update_gold()
		if shop_open:
			hud.update_shop()


func respawn_delay_for(hero: HeroUnit) -> float:
	if tutorial_mode:
		# Tutorial keeps its old pacing; its bots never respawn at all.
		if hero != player:
			return RESPAWN_TIME
		var bonus_seconds := floori(float(gold_earned_this_match) / float(RESPAWN_GOLD_STEP))
		return minf(RESPAWN_MAX_SECONDS, RESPAWN_TIME + float(bonus_seconds))
	var earned := match_gold_earned_for(hero)
	var share := clampf(float(earned) / RESPAWN_GOLD_FULL, 0.0, 1.0)
	return RESPAWN_BASE_SECONDS + RESPAWN_GOLD_DELAY_SECONDS * share


## Gold the hero earned this match, spent or not. Bots track no separate
## "earned" counter, but bot_gold only ever grows by rewards and shrinks by
## shop purchases that also add to match_gold_spent, so wallet + spent is exact.
func match_gold_earned_for(hero: HeroUnit) -> int:
	if hero == null or not is_instance_valid(hero):
		return 0
	if hero == player:
		return maxi(0, gold_earned_this_match)
	return maxi(0, int(hero.bot_gold) + int(hero.match_gold_spent))


func set_shop_open(open: bool) -> void:
	var next_state := open and state == "live" and player != null and not player.dead
	if shop_open == next_state:
		return
	shop_open = next_state
	if hud != null:
		hud.set_shop_open(shop_open)


func is_shop_item_available(item_id: String) -> bool:
	if not tutorial_mode or tutorial_controller == null:
		return true
	return bool(tutorial_controller.call("can_buy_item", item_id))


func buy_item(item_id: String, from_afk := false) -> bool:
	if player == null or item_id in purchased_shop_items:
		return false
	if not shop_open and not from_afk:
		return false
	if from_afk and (state != "live" or not player.afk_active or not is_hero_near_shop(player)):
		return false
	if tutorial_mode and (tutorial_controller == null or not bool(tutorial_controller.call("can_buy_item", item_id))):
		return false
	for item in SHOP_ITEMS:
		if String(item["id"]) != item_id:
			continue
		var price := int(item["price"])
		if gold < price:
			return false
		if network_play and NetworkManager.server_protocol >= 4:
			# The server owns the match wallet and the purchase validation; the
			# item is applied only after shop_purchase confirms it.
			if not shop_pending_item.is_empty():
				return false
			shop_pending_item = item_id
			shop_pending_timer = 3.0
			NetworkManager.send_buy_item(item_id)
			return true
		if not player.apply_shop_item(item_id):
			return false
		gold -= price
		player.match_gold_spent += price
		purchased_shop_items.append(item_id)
		if hud != null:
			hud.update_gold()
			hud.update_shop()
		play_sfx("shop_purchase", -7.0)
		if tutorial_mode and tutorial_controller != null:
			tutorial_controller.call("on_shop_item_bought", item_id)
		return true
	return false


func _process(delta: float) -> void:
	_hb_tick(delta)
	if not deny_log_counts.is_empty():
		_flush_deny_log()
	_update_effect_pools(delta)
	_update_tutorial_arrow(delta)
	if state == "select":
		select_angle += delta * 0.12
		var focus := Vector3(0.0, 1.5, 0.0)
		var target_pos := focus + Vector3(cos(select_angle) * 27.0, 21.0, sin(select_angle) * 27.0)
		camera_pos = camera_pos.lerp(target_pos, 1.0 - exp(-3.0 * delta))
		camera.global_position = camera_pos
		camera.look_at(focus, Vector3.UP)
	else:
		_update_camera(delta)
	_update_fog_of_war()
	if network_play and network_host and NetworkManager.server_protocol >= 2 and state == "live" and not NetworkManager.is_focus_hidden():
		shell_sync_timer += delta
		if shell_sync_timer >= 0.1:
			shell_sync_timer = 0.0
			var shell_alive := shell != null and is_instance_valid(shell) and shell.alive
			var shell_pos := Vector3(0.0, 0.45, 0.0)
			if shell_alive:
				shell_pos = shell.global_position
			NetworkManager.send_shell_state(shell_alive, shell_pos.x, shell_pos.y, shell_pos.z, shell_phase, shell_timer, shell_spawn_id)
	if _coin_sync_enabled() and network_host and state == "live" and not NetworkManager.is_focus_hidden():
		coin_sync_timer += delta
		if coin_sync_timer >= COIN_SYNC_INTERVAL:
			coin_sync_timer = 0.0
			_send_coin_state()
	if _coin_sync_enabled() and not network_host and state == "live" and not coin_sync_ever:
		coin_sync_wait += delta
		if coin_sync_wait >= 3.0:
			coin_sync_fallback = true
			if _coin_log:
				print("[COIN] no host snapshots for 3 s -> local fallback")
	if network_play and state == "live":
		_update_bot_heartbeat(delta)
	if not shop_pending_item.is_empty() and state == "live":
		shop_pending_timer -= delta
		if shop_pending_timer <= 0.0:
			shop_pending_item = ""
			announce("Сервер не подтвердил покупку", Color(1.0, 0.62, 0.4), 1.8)
	if network_play and CombatProfiler.enabled and state == "live":
		net_debug_timer += delta
		if net_debug_timer >= 1.0:
			net_debug_timer = 0.0
			var parts: Array[String] = []
			if player != null and is_instance_valid(player):
				parts.append("L:%d hp=%.0f/%.0f sync=%.0f dead=%s" % [
					NetworkManager.local_peer_id, player.health, player.max_health,
					player.last_server_hp, str(player.dead)
				])
			for remote_id in remote_players.keys():
				var remote = remote_players[remote_id]
				if remote != null and is_instance_valid(remote):
					parts.append("R:%d hp=%.0f/%.0f dead=%s" % [
						int(remote_id), remote.health, remote.max_health, str(remote.dead)
					])
			if network_host:
				for bot_id in network_bots.keys():
					var bot = network_bots[bot_id]
					if bot != null and is_instance_valid(bot):
						parts.append("B:%d hp=%.0f/%.0f dead=%s" % [
							int(bot_id), bot.health, bot.max_health, str(bot.dead)
						])
			if shell != null and is_instance_valid(shell):
				parts.append("S hp=%.0f/%.0f alive=%s" % [
					shell.health, shell.max_health, str(shell.alive)
				])
			print("[HP] host=%s room=%d %s" % [str(network_host), network_room_id, " | ".join(parts)])

	if state == "live":
		if tutorial_mode:
			if tutorial_controller != null:
				tutorial_controller.call("process", delta)
				if tutorial_controller.get("stage") == "collect_coins":
					_update_gold_fountain(delta)
		else:
			_update_match(delta)
		if state == "live":
			if not tutorial_mode:
				_update_gold_fountain(delta)
			visibility_refresh_timer -= delta
			if visibility_refresh_timer <= 0.0:
				_update_enemy_visibility()
				visibility_refresh_timer = VISIBILITY_REFRESH_INTERVAL
			if not remote_players.is_empty():
				_update_remote_bush_visibility()

	_update_projectiles(delta)
	if earthquake_timer > 0.0:
		earthquake_timer = maxf(0.0, earthquake_timer - delta)
		shake(earthquake_intensity)
	_update_shake(delta)
	_update_crystal(delta)


func _hb_requested() -> bool:
	if OS.get_cmdline_user_args().has("--hb") or OS.has_environment("THREE_SKIES_HB"):
		return true
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		var query := String(JavaScriptBridge.eval("window.location.search", true))
		return query.contains("hb=1")
	return false


## Reads the frame clock only. `delta` is the real time the previous frame took,
## so a freeze shows up here as a huge delta on the frame that finally returns.
func _hb_tick(delta: float) -> void:
	if not debug_hb:
		return
	var frame_ms := delta * 1000.0
	_hb_frames += 1
	_hb_total_ms += frame_ms
	_hb_max_ms = maxf(_hb_max_ms, frame_ms)
	if frame_ms >= 500.0:
		_hb_slow_frames += 1
		print("[HB] SLOW frame=%d ms=%.0f phase=%s state=%s bots=%d remotes=%d nodes=%d" % [
			_hb_frames, frame_ms, debug_phase, state, network_bots.size(),
			remote_players.size(), get_child_count(),
		])
	if _hb_last_usec > 0:
		var wall_ms := float(Time.get_ticks_usec() - _hb_last_usec) / 1000.0
		if wall_ms >= 2000.0 and frame_ms < wall_ms * 0.5:
			# The frame reported a small delta but the wall clock jumped: the
			# engine was busy outside _process (physics, loading, the main loop).
			print("[HB] STALL_OUTSIDE_PROCESS wall_ms=%.0f phase=%s state=%s" % [
				wall_ms, debug_phase, state,
			])
	_hb_last_usec = Time.get_ticks_usec()
	_hb_seconds += delta
	if _hb_seconds >= 1.0:
		_hb_seconds = 0.0
		print("[HB] frame=%d ms=%.1f avg=%.1f max=%.1f slow=%d state=%s phase=%s bots=%d remotes=%d nodes=%d" % [
			_hb_frames, frame_ms, _hb_total_ms / float(maxi(_hb_frames, 1)),
			_hb_max_ms, _hb_slow_frames, state, debug_phase, network_bots.size(),
			remote_players.size(), get_child_count(),
		])
		_hb_total_ms = 0.0
		_hb_frames = 0


func _create_fog_of_war() -> void:
	if tutorial_mode:
		# The tutorial is a guided, always-lit duel: fog would only hide the
		# dummy the step asks the player to hit.
		return
	var arena := get_node_or_null("Arena") as Node3D
	if arena == null or arena.get_node_or_null("FogOfWar") != null:
		return
	var fog_shader := load(FOG_OF_WAR_SHADER_PATH) as Shader
	if fog_shader == null:
		return

	fog_of_war_plane = MeshInstance3D.new()
	fog_of_war_plane.name = "FogOfWar"
	var plane_mesh := PlaneMesh.new()
	plane_mesh.size = Vector2(ARENA_SAFE_HALF_X * 2.0, ARENA_SAFE_HALF_Z * 2.0)
	fog_of_war_plane.mesh = plane_mesh
	fog_of_war_plane.position = Vector3(0.0, FOG_PLANE_HEIGHT, 0.0)
	fog_of_war_plane.visible = false
	# One unshaded transparent pass, no shadow and no GI: the same shader runs
	# on low/mobile and on the Compatibility renderer, it is not a high-only
	# extra.
	fog_of_war_plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fog_of_war_plane.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	fog_of_war_material = ShaderMaterial.new()
	fog_of_war_material.shader = fog_shader
	fog_of_war_material.set_shader_parameter("view_radius", FOG_VIEW_RADIUS)
	fog_of_war_material.set_shader_parameter("edge_softness", FOG_VISUAL_EDGE)
	fog_of_war_material.set_shader_parameter("fog_opacity", FOG_OPACITY)
	fog_of_war_material.set_shader_parameter("fog_color", FOG_COLOR)
	fog_of_war_material.set_shader_parameter("arena_half_extent", Vector2(ARENA_SAFE_HALF_X, ARENA_SAFE_HALF_Z))
	fog_of_war_plane.material_override = fog_of_war_material
	arena.add_child(fog_of_war_plane)
	# Two frames while the class-select panel still covers the screen compile
	# the fog pipeline, so the first live frame does not pay for it.
	fog_warm_frames = 2


func _update_fog_of_war() -> void:
	if fog_of_war_plane == null or fog_of_war_material == null:
		return
	if fog_warm_frames > 0:
		fog_warm_frames -= 1
		fog_of_war_plane.visible = true
		if fog_warm_frames == 0:
			fog_of_war_plane.visible = state == "live"
		return
	if state != "live" or player == null or not is_instance_valid(player):
		fog_of_war_plane.visible = false
		return
	# Dead: the camera pans away from the corpse to watch the fight, so a fog
	# centred on the corpse would black out the whole arena.
	fog_of_war_plane.visible = not player.dead
	if player.dead:
		return

	var vision_points := _fog_vision_points()
	# Fixed 10 m hole + soft border: independent of camera_distance/zoom so the
	# visible border never disagrees with the enemy-visibility rule.
	if not is_equal_approx(FOG_VIEW_RADIUS, fog_hole_radius):
		fog_hole_radius = FOG_VIEW_RADIUS
		fog_of_war_material.set_shader_parameter("view_radius", FOG_VIEW_RADIUS)
		fog_of_war_material.set_shader_parameter("edge_softness", FOG_VISUAL_EDGE)
	var primary_position := player.global_position
	var ally_position_1 := Vector3(100000.0, 0.0, 100000.0)
	var ally_position_2 := Vector3(100000.0, 0.0, 100000.0)
	if not vision_points.is_empty():
		primary_position = vision_points[0]
	if vision_points.size() > 1:
		ally_position_1 = vision_points[1]
	if vision_points.size() > 2:
		ally_position_2 = vision_points[2]
	fog_of_war_material.set_shader_parameter("player_position", primary_position)
	fog_of_war_material.set_shader_parameter("ally_position_1", ally_position_1)
	fog_of_war_material.set_shader_parameter("ally_position_2", ally_position_2)
	fog_of_war_material.set_shader_parameter("vision_count", vision_points.size())


## Vision holes for the fog plane, most important first: the player, the shard,
## the nearest base, then teammates standing right next to the player. The shard
## and the bases are the match landmarks and must never be swallowed by the fog.
## Only close teammates get a hole: a hole around a distant ally painted random
## bright patches into the distance and made the fog look broken.
func _fog_vision_points() -> Array[Vector3]:
	var points: Array[Vector3] = []
	points.append(player.global_position)
	var player_position := player.global_position
	if crystal_node != null and is_instance_valid(crystal_node):
		var crystal_position := crystal_node.global_position
		if Vector2(crystal_position.x - player_position.x, crystal_position.z - player_position.z).length() <= FOG_LANDMARK_RANGE:
			points.append(crystal_position)
	var base_center := Vector3(0.0, 0.0, BASE_POSITION_Z if player_position.z >= 0.0 else -BASE_POSITION_Z)
	if Vector2(base_center.x - player_position.x, base_center.z - player_position.z).length() <= FOG_LANDMARK_RANGE:
		points.append(base_center)
	if points.size() >= 3:
		return points
	var nearest: Array[Vector3] = []
	var nearest_distances: Array[float] = []
	for ally in heroes:
		if not is_live_hero(ally) or ally == player or ally.dead:
			continue
		if ally.team != player.team:
			continue
		var ally_position := ally.global_position
		var distance := Vector2(ally_position.x - player_position.x, ally_position.z - player_position.z).length()
		if distance > FOG_ALLY_HOLE_RANGE:
			continue
		nearest.append(ally_position)
		nearest_distances.append(distance)
	while points.size() < 3 and not nearest.is_empty():
		var best_index := 0
		for index in range(1, nearest.size()):
			if nearest_distances[index] < nearest_distances[best_index]:
				best_index = index
		points.append(nearest[best_index])
		nearest.remove_at(best_index)
		nearest_distances.remove_at(best_index)
	return points


func _clamp_death_camera(position: Vector3) -> Vector3:
	return Vector3(
		clampf(position.x, -DEATH_CAM_HALF_X, DEATH_CAM_HALF_X),
		clampf(position.y, DEATH_CAM_MIN_HEIGHT, DEATH_CAM_MAX_HEIGHT),
		clampf(position.z, -DEATH_CAM_HALF_Z, DEATH_CAM_HALF_Z)
	)


func _update_camera(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		return

	if player.dead:
		if not death_camera_active:
			death_camera_active = true
			camera_pos = camera.global_position
			death_camera_last_distance = camera_distance
			var camera_hint := "Наблюдение: свайп — камера" if _uses_touch_controls() else "Наблюдение: WASD — камера, колесико — зум"
			announce(camera_hint, Color(0.82, 0.9, 1.0), 4.0)

		if not is_equal_approx(camera_distance, death_camera_last_distance):
			var zoom_delta := camera_distance - death_camera_last_distance
			camera.global_position -= -camera.global_transform.basis.z * zoom_delta
			camera_pos = camera.global_position
			death_camera_last_distance = camera_distance
		var pan_input := Vector2.ZERO
		if Input.is_action_pressed("move_left") or Input.is_action_pressed("move_left_2") or Input.is_key_pressed(KEY_LEFT):
			pan_input.x -= 1.0
		if Input.is_action_pressed("move_right") or Input.is_action_pressed("move_right_2") or Input.is_key_pressed(KEY_RIGHT):
			pan_input.x += 1.0
		if Input.is_action_pressed("move_forward") or Input.is_action_pressed("move_forward_2") or Input.is_key_pressed(KEY_UP):
			pan_input.y += 1.0
		if Input.is_action_pressed("move_back") or Input.is_action_pressed("move_back_2") or Input.is_key_pressed(KEY_DOWN):
			pan_input.y -= 1.0

		if pan_input.length_squared() > 0.0:
			pan_input = pan_input.normalized()
			var team_orientation := 1.0 if player.team == 0 else -1.0
			var pan_direction := Vector3(pan_input.x * team_orientation, 0.0, -pan_input.y * team_orientation)
			camera_pos = camera.global_position + pan_direction * 16.0 * delta
			camera.global_position = camera_pos

		# камера наблюдателя не должна уезжать за арену
		camera_pos = _clamp_death_camera(camera.global_position)
		camera.global_position = camera_pos
		return

	death_camera_active = false
	var focus := player.get_global_transform_interpolated().origin + Vector3(0.0, 1.0, 0.0)
	var camera_side := 1.0 if player.team == 0 else -1.0
	# Previous angle was approximately 33 degrees: Vector3(0.0, 13.0, 20.0 * camera_side).
	var camera_axis := Vector3(0.0, 20.0, 20.0 * camera_side).normalized()
	var target_pos := focus + camera_axis * camera_distance
	camera_pos = camera_pos.lerp(target_pos, 1.0 - exp(-5.0 * delta))
	camera.global_position = camera_pos
	camera.look_at(focus, Vector3.UP)


func _update_enemy_visibility() -> void:
	if player == null or not is_instance_valid(player):
		return
	var excluded_rids: Array[RID] = []
	var vision_allies: Array[HeroUnit] = []
	# Node3D view of the same allies, plus human teammates, so RemotePlayer
	# targets can be checked without breaking the HeroUnit-typed API.
	var vision_ally_nodes: Array[Node3D] = []
	var local_team := int(player.team)
	for hero in heroes:
		if is_live_hero(hero):
			excluded_rids.append(hero.get_rid())
			if hero.team == player.team and not hero.dead:
				vision_allies.append(hero)
				vision_ally_nodes.append(hero)
	for remote in remote_players.values():
		if remote == null or not is_instance_valid(remote):
			continue
		if int(remote.get("team")) == local_team and not bool(remote.get("dead")):
			vision_ally_nodes.append(remote as Node3D)
	var space_state := get_world_3d().direct_space_state
	for hero in heroes:
		if not is_live_hero(hero):
			continue
		if hero == player or hero.team == player.team or hero.dead:
			hero.set_occluded_from_player(false)
			continue
		var seen_by_team := false
		var target_position := hero.global_position + Vector3(0.0, 1.15, 0.0)
		for ally in vision_allies:
			if not hero.is_within_view_distance(ally, FOG_VIEW_RADIUS) or hero.is_hidden_from(ally):
				continue
			if _has_clear_vision(space_state, ally.global_position + Vector3(0.0, 1.15, 0.0), target_position, excluded_rids):
				seen_by_team = true
				break
		hero.set_occluded_from_player(not seen_by_team)
	# Remote players (human guests and host bots puppeted on a guest) follow the
	# exact same rule: 10 m from any living teammate, not in a bush relative to
	# that teammate, and a clear line of sight. RemotePlayer then hides its body,
	# nickname and HP bar.
	for remote in remote_players.values():
		if remote == null or not is_instance_valid(remote):
			continue
		if int(remote.get("team")) == local_team or bool(remote.get("dead")):
			remote.call("set_occluded_from_player", false)
			continue
		var remote_node := remote as Node3D
		if remote_node == null:
			continue
		var remote_seen := false
		var remote_target_position := remote_node.global_position + Vector3(0.0, 1.15, 0.0)
		for ally in vision_ally_nodes:
			if not _within_view_distance(remote_node, ally, FOG_VIEW_RADIUS):
				continue
			if bool(remote.call("is_hidden_from", ally)):
				continue
			if _has_clear_vision(space_state, ally.global_position + Vector3(0.0, 1.15, 0.0), remote_target_position, excluded_rids):
				remote_seen = true
				break
		remote.call("set_occluded_from_player", not remote_seen)


func _within_view_distance(target: Node3D, observer: Node3D, view_radius: float) -> bool:
	if target == null or observer == null or not is_instance_valid(target) or not is_instance_valid(observer):
		return false
	var offset := Vector2(target.global_position.x - observer.global_position.x, target.global_position.z - observer.global_position.z)
	return offset.length_squared() <= view_radius * view_radius


func _has_clear_vision(space_state: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, excluded_rids: Array[RID]) -> bool:
	var ignore: Array[RID] = excluded_rids.duplicate()
	for _attempt in 4:
		var ray := PhysicsRayQueryParameters3D.create(from, to, VISIBILITY_COLLISION_MASK, ignore)
		ray.collide_with_areas = false
		ray.collide_with_bodies = true
		var hit := space_state.intersect_ray(ray)
		if hit.is_empty():
			return true
		var collider := hit.get("collider") as Node
		if collider == null or not _is_small_vision_blocker(collider):
			return false
		ignore.append(collider.get_rid())
	return false


func _is_small_vision_blocker(node: Node) -> bool:
	var node_name := String(node.name)
	if node_name == "CrystalCollision" or node_name == "ShellNavBlocker":
		return true
	if node_name == "PillarCollision":
		# Columns in the centre and at the bases must not turn heroes
		# invisible; standing behind them gave free stealth.
		return true
	var parent := node.get_parent()
	return parent != null and String(parent.name) == "Decor"

func _update_shake(delta: float) -> void:
	shake_amount = maxf(0.0, shake_amount - delta * 2.2)
	if shake_amount > 0.01:
		camera.h_offset = randf_range(-1.0, 1.0) * shake_amount * 0.5
		camera.v_offset = randf_range(-1.0, 1.0) * shake_amount * 0.5
	else:
		camera.h_offset = 0.0
		camera.v_offset = 0.0


func _update_match(delta: float) -> void:
	if debug_hb:
		debug_phase = "match"
	if tutorial_mode:
		return
	if sudden_death:
		match_time = 0.0
	else:
		match_time = maxf(0.0, match_time - delta)
		if match_time <= 0.0:
			if network_play:
				# Сетевой матч завершает только сервер. Локальный таймер
				# может убежать вперёд из-за загрузки/реконнекта; если он
				# обрывал бой, игрок видел конец матча без причины.
				if not time_up_announced:
					time_up_announced = true
					announce("Время вышло — ждём результат сервера", Color(1.0, 0.75, 0.35), 3.0)
			elif score[0] == score[1]:
				sudden_death = true
				announce("Решающий осколок!", Color(1.0, 0.75, 0.35), 3.0)
			else:
				match_end_reason = "Время вышло"
				end_match(score[0] > score[1])
				return

	if network_play and not network_host and NetworkManager.server_protocol >= 2:
		# The host simulates the shell; the guest only renders the server
		# state. No local spawn, timer or shell AI on the guest.
		pass
	else:
		if sudden_death:
			# A tie at 10:00 must be decided by a shard, not by two silent
			# minutes and a coin flip. Spawn one decisive shell; the server
			# ends the match on the next delivery (handleCrystalDeliver).
			if not sudden_death_shell_spawned:
				sudden_death_shell_spawned = true
				if shell == null or not is_instance_valid(shell) or not shell.alive:
					_shell_log("sudden_death_spawn")
					_spawn_shell()
			return
		if shell_hold_timer > 0.0:
			# The server said "not alive". Wait for the shell_destroyed event:
			# a real death keeps the fixed 2/4/6/8 schedule; a refused spawn
			# waits for the next normal interval instead of an early 5 s shell.
			shell_hold_timer -= delta
			if shell_hold_timer <= 0.0 and not shell_death_event_seen:
				shell_cycle_timer = SHELL_SPAWN_INTERVAL
				shell_timer = shell_cycle_timer
		else:
			# The schedule is the server match clock, not the local scene
			# clock. On web the Game scene can load 30-90 s after match_start;
			# a free-running 120 s timer then spawned the first shell at 3:30
			# instead of 2:00, and the player never saw it.
			var elapsed := maxf(0.0, float(MATCH_LENGTH) - match_time)
			var boundary_index := floori(elapsed / float(SHELL_SPAWN_INTERVAL))
			var next_boundary := ceilf(maxf(elapsed, 0.001) / float(SHELL_SPAWN_INTERVAL)) * float(SHELL_SPAWN_INTERVAL)
			shell_cycle_timer = maxf(0.0, next_boundary - elapsed)
			shell_timer = shell_cycle_timer
			var since_boundary := elapsed - float(boundary_index) * float(SHELL_SPAWN_INTERVAL)
			if shell_audit:
				shell_trace_timer += delta
				if shell_trace_timer >= 5.0:
					shell_trace_timer = 0.0
					print("[SHELL-TRACE] t=%.1f phase=%s cycle=%.1f window=%.1f hold=%.1f last_boundary=%d boundary=%d since=%.1f crystal=%s shell=%s" % [
						elapsed, shell_phase, shell_cycle_timer, shell_window, shell_hold_timer,
						shell_last_boundary, boundary_index, since_boundary, crystal_state,
						"none" if shell == null or not is_instance_valid(shell) else ("alive" if shell.alive else "dead"),
					])
			if shell_phase == "idle" and boundary_index > shell_last_boundary and since_boundary < SHELL_WINDOW and match_time > 0.0:
				# The scene loaded after the boundary but the 45 s shell window
				# is still open: show the shell the player expected at 2/4/6/8.
				shell_last_boundary = boundary_index
				_spawn_shell()
			if shell_phase == "idle" and shell_cycle_timer <= SHELL_WARNING_TIME:
				shell_phase = "warning"
				announce("Оболочка пробуждается — 10 секунд!", Color(0.78, 0.6, 1.0), 2.4)
			if shell_phase == "warning":
				if boundary_index > shell_last_boundary:
					shell_last_boundary = boundary_index
					if match_time > 0.0:
						_spawn_shell()
					else:
						shell_phase = "idle"
			elif shell_phase == "active":
				shell_window -= delta
				if shell_window <= 0.0 and shell != null and is_instance_valid(shell) and shell.alive:
					shell.despawn()
					shell = null
					shell_phase = "idle"
					announce("Оболочка ушла в тень", Color(0.7, 0.7, 0.8), 1.6)
				if shell == null or not is_instance_valid(shell) or not shell.alive:
					# Safety net: a refused spawn or a missed destroy event must
					# not freeze the cycle in "active" forever.
					shell_stuck_timer += delta
					if shell_stuck_timer >= 3.0:
						shell_stuck_timer = 0.0
						shell_phase = "idle"
						shell_window = SHELL_WINDOW
						shell_last_boundary = boundary_index
						shell_cycle_timer = SHELL_SPAWN_INTERVAL
						shell_timer = shell_cycle_timer
				else:
					shell_stuck_timer = 0.0


func _shell_log(tag: String) -> void:
	if not shell_audit:
		return
	print("[SHELL-AUDIT] %s t=%.1f phase=%s cycle=%.1f hold=%.1f spawn_id=%d crystal=%s" % [
		tag, float(MATCH_LENGTH) - match_time, shell_phase, shell_cycle_timer,
		shell_hold_timer, shell_spawn_id, crystal_state,
	])


func _spawn_shell() -> void:
	if CombatProfiler.enabled:
		CombatProfiler.mark("shell", "spawn")
	shell_spawn_id += 1
	_shell_log("spawn")
	var s := shell_pool
	if s == null or not is_instance_valid(s):
		s = SkyShell.new()
		s.name = "Shell"
		add_child(s)
		s.setup(self)
		shell_pool = s
	if tutorial_mode:
		s.max_health = 1000.0
	var shell_y := 0.16 if tutorial_mode else 0.45
	s.activate(self, Vector3(0.0, shell_y, 0.0))
	shell = s
	shell_phase = "active"
	shell_window = SHELL_WINDOW
	shell_cycle_timer = SHELL_SPAWN_INTERVAL
	shell_timer = shell_cycle_timer
	shell_hold_timer = 0.0
	shell_death_event_seen = false
	announce("Оболочка здесь", Color(0.85, 0.62, 1.0), 2.6)
	play_sfx("thunder", -3.0)
	shake(0.6)
	burst(Vector3(0.0, shell_y + 1.2, 0.0), Color(0.8, 0.5, 1.0), 44)
	ring_fx(Vector3(0.0, shell_y + 0.05, 0.0), Color(0.8, 0.5, 1.0), 8.0)


func on_shell_died(s: SkyShell, source: Node = null) -> void:
	if s != shell:
		return
	_shell_log("died")
	if source == player and not tutorial_mode:
		p_shells_destroyed += 1
	if not tutorial_mode and source is HeroUnit:
		(source as HeroUnit).match_shells += 1
	if not tutorial_mode and player != null and source is HeroUnit and (source as HeroUnit).team == player.team:
		award_gold(100)
	if not tutorial_mode and source is HeroUnit and not (source as HeroUnit).is_player:
		(source as HeroUnit).bot_gold += 100
	var pos := s.global_position
	var vfx_host := source as HeroUnit
	if vfx_host == null or not is_instance_valid(vfx_host):
		vfx_host = player
	if vfx_host != null and is_instance_valid(vfx_host):
		vfx_host.spawn_vfx_silent(HeroUnit.VFX_BIG_IMPACT_02_SCENE, pos, 1.8)
	burst(pos, Color(0.75, 0.9, 1.0), 60, vfx_host)
	ring_fx(Vector3(pos.x, 0.25, pos.z), Color(0.8, 0.95, 1.0), 9.0, vfx_host)
	play_sfx("shell_destroyed", -3.0)
	shake(0.8)
	if network_play and NetworkManager.server_protocol >= 3:
		# The server owns the crystal and broadcasts crystal_state.
		pass
	else:
		spawn_crystal(pos, true)
	if not network_play or NetworkManager.server_protocol < 3 or crystal_state == "none":
		# In server-owned mode the shard is created only when no other shard is
		# active. Do not promise a shard that the server did not create.
		announce("Оболочка пала! Осколок свободен", Color(0.8, 0.95, 1.0), 2.4)
	else:
		announce("Оболочка пала!", Color(0.8, 0.95, 1.0), 2.4)
	s.retire(0.5)
	shell = null
	shell_phase = "idle"
	if network_play and NetworkManager.server_protocol < 3:
		var event_team := 0
		if source is HeroUnit:
			event_team = (source as HeroUnit).team
		elif player != null and is_instance_valid(player):
			event_team = player.team
		NetworkManager.send_match_event("shell_destroyed", event_team)
	if tutorial_mode and tutorial_controller != null:
		tutorial_controller.call("on_shell_destroyed")


func spawn_crystal(pos: Vector3, spawn_on_pedestal := false) -> void:
	if carrier != null and is_instance_valid(carrier):
		_set_carrier_state(carrier, false)
	var c := crystal_node
	if c == null or not is_instance_valid(c):
		c = _build_crystal_node()
		crystal_node = c
	c.visible = true
	c.scale = Vector3.ONE
	var ring := c.get_node_or_null("CrystalRing") as MeshInstance3D
	var drop_position := Vector3.ZERO if spawn_on_pedestal else _find_crystal_drop_position(pos)
	c.global_position = Vector3(drop_position.x, 1.3, drop_position.z)
	if ring != null:
		ring.position.y = 0.02 - c.global_position.y
	c.set_meta("spin", 0.0)
	crystal_state = "ground"
	crystal_timer = 0.0
	pickup_delay = CRYSTAL_PICKUP_DELAY
	carrier = null
	_update_crystal_carry_glow(false)


## The old gem was a single-material model, so one blue emissive copy could
## override it wholesale. The shard ships three authored materials (gold,
## dark blue, cyan); override each surface separately and only lift the two
## crystal surfaces, otherwise the gold trim would turn into a blue blob.
func _apply_crystal_emission(node: Node) -> void:
	if node is MeshInstance3D:
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.mesh != null:
			for surface in mesh_instance.mesh.get_surface_count():
				var source_material := mesh_instance.get_active_material(surface) as StandardMaterial3D
				var crystal_material := StandardMaterial3D.new()
				if source_material != null:
					crystal_material = source_material.duplicate() as StandardMaterial3D
				else:
					crystal_material.albedo_color = Color(0.45, 0.82, 1.0)
					crystal_material.emission_enabled = true
					crystal_material.emission = CRYSTAL_EMISSION_COLOR
					crystal_material.emission_energy_multiplier = 1.8
				if crystal_material.emission_enabled:
					crystal_material.emission_energy_multiplier *= 1.5
				else:
					# Gold: keep the authored metal, add only a whisper of warm
					# glow so the trim still reads inside the fog.
					crystal_material.emission_enabled = true
					crystal_material.emission = Color(1.0, 0.78, 0.42)
					crystal_material.emission_energy_multiplier = 0.2
				mesh_instance.set_surface_override_material(surface, crystal_material)
	for child in node.get_children():
		_apply_crystal_emission(child)


func _find_crystal_drop_position(origin: Vector3) -> Vector3:
	var best_position := Vector3(0.0, 0.0, 12.0)
	var best_clearance := -1.0
	var angle_offset := randf_range(0.0, TAU)
	for radius in CRYSTAL_DROP_SEARCH_RADII:
		for index in range(16):
			var angle := angle_offset + TAU * float(index) / 16.0
			var candidate := clamp_to_arena(Vector3(
				origin.x + cos(angle) * radius,
				0.0,
				origin.z + sin(angle) * radius
			))
			if not _is_crystal_drop_position_clear(candidate):
				continue
			var nearest_hero_distance := INF
			for hero in heroes:
				if not is_live_hero(hero) or hero.dead:
					continue
				var hero_position := Vector2(hero.global_position.x, hero.global_position.z)
				var candidate_position := Vector2(candidate.x, candidate.z)
				nearest_hero_distance = minf(nearest_hero_distance, candidate_position.distance_to(hero_position))
			if nearest_hero_distance > best_clearance:
				best_clearance = nearest_hero_distance
				best_position = candidate
			if nearest_hero_distance >= 2.4:
				return candidate
	return best_position


func _is_crystal_drop_position_clear(candidate: Vector3) -> bool:
	var point := Vector2(candidate.x, candidate.z)
	if point.length() < 7.6:
		return false
	var bushes := get_node_or_null("Arena/Bushes")
	if bushes != null:
		for bush in bushes.get_children():
			if bush is Area3D:
				var bush_position := Vector2(bush.global_position.x, bush.global_position.z)
				# 3.4 * 1.5: кусты выросли, их зона укрытия тоже.
				if point.distance_to(bush_position) < 5.1:
					return false
	for root_path in ["Arena/Altar", "Arena/Ruins", "Arena/Bases", "Arena/Decor"]:
		var obstacle_root := get_node_or_null(root_path) as Node3D
		if obstacle_root == null:
			continue
		for obstacle in obstacle_root.get_children():
			if not obstacle is Node3D:
				continue
			var obstacle_node := obstacle as Node3D
			var clearance_radius := _decoration_footprint_radius(obstacle_node) + 1.2
			if point.distance_to(Vector2(obstacle_node.global_position.x, obstacle_node.global_position.z)) < clearance_radius:
				return false
	return true


func _decoration_footprint_radius(root: Node3D) -> float:
	var radius := 0.0
	var root_inverse := root.global_transform.affine_inverse()
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var current: Node = stack.pop_back()
		if current is MeshInstance3D:
			var mesh_instance := current as MeshInstance3D
			if mesh_instance.mesh != null:
				var local_position: Vector3 = root_inverse * mesh_instance.global_position
				var bounds := mesh_instance.mesh.get_aabb()
				var horizontal_scale := maxf(absf(mesh_instance.scale.x), absf(mesh_instance.scale.z))
				var extent := maxf(bounds.size.x, bounds.size.z) * horizontal_scale * 0.5
				radius = maxf(radius, Vector2(local_position.x, local_position.z).length() + extent)
		for child in current.get_children():
			stack.append(child)
	var root_scale := maxf(absf(root.scale.x), absf(root.scale.z))
	return radius * root_scale


func _update_crystal(delta: float) -> void:
	if network_play and NetworkManager.server_protocol >= 3:
		_update_network_crystal(delta)
		return
	if crystal_node == null or not is_instance_valid(crystal_node):
		return
	if crystal_state == "ground":
		crystal_timer += delta
		pickup_delay = maxf(0.0, pickup_delay - delta)
		crystal_node.rotation.y += delta * 1.8
		crystal_node.position.y = 1.1 + sin(crystal_timer * 2.4) * 0.12
		_update_crystal_carry_glow(false)
		if crystal_timer >= GROUND_CRYSTAL_LIFETIME:
			var expired_position := crystal_node.global_position
			crystal_node.queue_free()
			crystal_node = null
			crystal_state = "none"
			carrier = null
			pickup_delay = 0.0
			burst(expired_position, Color(0.7, 0.9, 1.0), 18)
			return
		if crystal_timer > 35.0:
			crystal_node.global_position = Vector3(0.0, 1.1, 0.0)
			var altar_ring := crystal_node.get_node_or_null("CrystalRing") as MeshInstance3D
			if altar_ring != null:
				altar_ring.position = Vector3(0.0, 0.02 - crystal_node.global_position.y, 0.0)
				altar_ring.scale = Vector3.ONE
			crystal_timer = 0.0
			announce("Осколок вернулся к алтарю", Color(0.75, 0.9, 1.0), 1.8)
		if state == "live" and pickup_delay <= 0.0:
			_try_pickup()
	elif crystal_state == "carried" and carrier != null and is_instance_valid(carrier):
		crystal_node.global_position = carrier.global_position + Vector3(0.0, 2.9, 0.0)
		var carry_ring := crystal_node.get_node_or_null("CrystalRing") as MeshInstance3D
		if carry_ring != null:
			carry_ring.global_position = Vector3(carrier.global_position.x, 0.08, carrier.global_position.z)
			carry_ring.scale = Vector3(1.7, 1.0, 1.7)
		if not is_instance_valid(crystal_node):
			crystal_state = "none"
			carrier.carrying = false
			carrier = null
		crystal_node.rotation.y += delta * 2.4
		_update_crystal_carry_glow(true)
		var base_z := BASE_POSITION_Z if carrier.team == 0 else -BASE_POSITION_Z
		if Vector2(carrier.global_position.x, carrier.global_position.z - base_z).length() < BASE_DELIVERY_RADIUS:
			_deliver(carrier)


func _update_network_crystal(delta: float) -> void:
	crystal_intent_timer = maxf(0.0, crystal_intent_timer - delta)
	if crystal_node == null or not is_instance_valid(crystal_node):
		return
	if crystal_state == "ground":
		crystal_timer += delta
		crystal_node.rotation.y += delta * 1.8
		crystal_node.position.y = 1.1 + sin(crystal_timer * 2.4) * 0.12
		_update_crystal_carry_glow(false)
		if crystal_intent_timer > 0.0 or state != "live":
			return
		var crystal_pos := Vector2(crystal_node.global_position.x, crystal_node.global_position.z)
		if player != null and is_instance_valid(player) and not player.dead:
			if Vector2(player.global_position.x, player.global_position.z).distance_to(crystal_pos) <= CRYSTAL_PICKUP_RADIUS:
				NetworkManager.send_crystal_pickup()
				crystal_intent_timer = 0.6
				return
		if network_host:
			for bot_id in network_bots.keys():
				var bot = network_bots[bot_id]
				if bot == null or not is_instance_valid(bot) or bot.dead:
					continue
				if Vector2(bot.global_position.x, bot.global_position.z).distance_to(crystal_pos) <= CRYSTAL_PICKUP_RADIUS:
					NetworkManager.send_crystal_pickup(int(bot_id))
					crystal_intent_timer = 0.6
					return
	elif crystal_state == "carried" and crystal_carrier_node != null and is_instance_valid(crystal_carrier_node):
		crystal_node.global_position = crystal_carrier_node.global_position + Vector3(0.0, 2.9, 0.0)
		var carry_ring := crystal_node.get_node_or_null("CrystalRing") as MeshInstance3D
		if carry_ring != null:
			carry_ring.global_position = Vector3(crystal_carrier_node.global_position.x, 0.08, crystal_carrier_node.global_position.z)
			carry_ring.scale = Vector3(1.7, 1.0, 1.7)
		crystal_node.rotation.y += delta * 2.4
		_update_crystal_carry_glow(true)
		if crystal_intent_timer > 0.0 or state != "live":
			return
		var source_id := _network_carrier_source_id()
		if source_id == 0:
			return
		var carrier_team := int(crystal_carrier_node.get("team"))
		var base_z := BASE_POSITION_Z if carrier_team == 0 else -BASE_POSITION_Z
		if Vector2(crystal_carrier_node.global_position.x, crystal_carrier_node.global_position.z - base_z).length() < BASE_DELIVERY_RADIUS:
			NetworkManager.send_crystal_deliver(source_id)
			crystal_intent_timer = 0.7


func _network_carrier_source_id() -> int:
	if crystal_carrier_node == null or not is_instance_valid(crystal_carrier_node):
		return 0
	if player != null and is_instance_valid(player) and crystal_carrier_node == player:
		return NetworkManager.local_peer_id
	if network_host and crystal_carrier_node is HeroUnit:
		var bot_id := int(crystal_carrier_node.get("network_id"))
		if bot_id < 0:
			return bot_id
	return 0


func _set_carrier_state(node: Node3D, value: bool) -> void:
	if node == null or not is_instance_valid(node):
		return
	var current = node.get("carrying")
	if current != null:
		node.set("carrying", value)


func _clear_network_carrier() -> void:
	if crystal_carrier_node != null and is_instance_valid(crystal_carrier_node):
		_set_carrier_state(crystal_carrier_node, false)
	crystal_carrier_node = null
	carrier = null


func _network_combatant(player_id: int) -> Node:
	if network_bots.has(player_id):
		return network_bots[player_id]
	if remote_players.has(player_id):
		return remote_players[player_id]
	return null


func _node_for_network_id(player_id: int) -> Node3D:
	if player_id == 0:
		return null
	if player_id == NetworkManager.local_peer_id:
		return player
	if network_bots.has(player_id):
		return network_bots[player_id] as Node3D
	if remote_players.has(player_id):
		return remote_players[player_id] as Node3D
	return null


func _on_crystal_state_received(state: Dictionary) -> void:
	if not network_play or NetworkManager.server_protocol < 3:
		return
	var state_name := String(state.get("state", "none"))
	var x := float(state.get("x", 0.0))
	var y := float(state.get("y", 0.5))
	var z := float(state.get("z", 0.0))
	var carrier_id := int(state.get("carrier_id", 0))
	var delivered_node := crystal_carrier_node
	var was_carried := crystal_state == "carried"
	_clear_network_carrier()
	if state_name == "none" or state_name == "delivered":
		crystal_state = "none"
		if was_carried and NetworkManager.server_protocol < 4:
			_legacy_award_delivery(delivered_node)
		if crystal_node != null and is_instance_valid(crystal_node):
			crystal_node.queue_free()
			crystal_node = null
		return
	if state_name == "ground":
		crystal_state = "ground"
		if crystal_node == null or not is_instance_valid(crystal_node):
			spawn_crystal(Vector3(x, y, z), true)
		_show_crystal_node()
		_update_crystal_carry_glow(false)
		crystal_node.global_position = Vector3(x, 1.3, z)
		crystal_timer = 0.0
		pickup_delay = 0.0
		return
	if state_name == "carried":
		var node := _node_for_network_id(carrier_id)
		# spawn_crystal() resets crystal_state to "ground" and clears the
		# carrier, so create the node first and only then bind the carrier.
		if crystal_node == null or not is_instance_valid(crystal_node):
			spawn_crystal(node.global_position if node != null else Vector3(x, y, z), true)
		_show_crystal_node()
		crystal_state = "carried"
		crystal_carrier_node = node
		carrier = node
		if node != null:
			_set_carrier_state(node, true)
		crystal_node.global_position = (node.global_position if node != null else Vector3(x, y, z)) + Vector3(0.0, 2.9, 0.0)
		_update_crystal_carry_glow(true)


## The crystal node is built once at match start with visible = false and is
## only shown by spawn_crystal(). The server-driven path used to just move that
## node, so the FIRST shard of an online match stayed invisible the whole time
## (on the altar and in the carrier's hands); later shards looked fine only
## because a delivery frees the node and the next state rebuilds it through
## spawn_crystal(). Reproduced in qa/ShardProbe.tscn: prebuilt visible=false,
## state "ground" -> visible=false, state "carried" -> visible=false, while the
## rebuilt node after a delivery -> visible=true.
func _show_crystal_node() -> void:
	if crystal_node == null or not is_instance_valid(crystal_node):
		return
	if not crystal_node.visible:
		crystal_node.visible = true
	crystal_node.scale = Vector3.ONE


func _legacy_award_delivery(node: Node3D) -> void:
	# Protocol 3 servers do not send the shard_delivered event; infer the
	# delivery from the crystal state transition instead.
	if node == null or not is_instance_valid(node):
		return
	var team := int(node.get("team"))
	var source_id := 0
	if node == player:
		source_id = NetworkManager.local_peer_id
	elif network_host and node is HeroUnit:
		var bot_id := int(node.get("network_id"))
		if bot_id < 0:
			source_id = bot_id
	_award_network_delivery(team, source_id)


func _award_network_delivery(team: int, source_id: int) -> void:
	# Gold is a local match reward; the server event says who delivered.
	if player == null or not is_instance_valid(player):
		return
	if team == player.team:
		if NetworkManager.server_protocol < 4:
			award_gold(100)
		else:
			gold_earned_this_match += 100
		play_sfx("shard_delivery", -5.0)
	if source_id == NetworkManager.local_peer_id:
		p_crystals += 1
		player.match_crystals += 1
	elif source_id < 0:
		var bot = _network_combatant(source_id)
		if bot != null and is_instance_valid(bot):
			bot.match_crystals += 1
			if network_host and bot is HeroUnit:
				bot.bot_gold += 100
	elif source_id > 0 and remote_players.has(source_id):
		var remote = remote_players[source_id]
		if remote != null and is_instance_valid(remote):
			remote.match_crystals += 1


func _try_pickup() -> void:
	var best: HeroUnit = null
	var best_d := CRYSTAL_PICKUP_RADIUS
	for h in heroes:
		if not is_live_hero(h) or h.dead or h.carrying:
			continue
		# The tutorial must end with the player carrying the shard; an ally bot
		# taking it would consume the only shell and stall the lesson.
		if tutorial_mode and h != player:
			continue
		var d := Vector2(h.global_position.x, h.global_position.z).distance_to(
			Vector2(crystal_node.global_position.x, crystal_node.global_position.z)
		)
		if d < best_d:
			best_d = d
			best = h
	if best != null:
		best.carrying = true
		carrier = best
		crystal_state = "carried"
		play_sfx("shard_pickup", -6.0)
		if best == player:
			announce("Осколок у тебя! Неси на базу", Color(0.75, 1.0, 0.85), 2.0)
		else:
			announce("%s несёт осколок %s" % [best.display_name, "к свету" if best.team == 0 else "во тьму"], Color(0.85, 0.85, 0.95), 1.6)


func _deliver(h: HeroUnit) -> void:
	if network_play and NetworkManager.server_protocol >= 3:
		return
	if tutorial_mode:
		h.carrying = false
		carrier = null
		crystal_state = "none"
		if crystal_node != null and is_instance_valid(crystal_node):
			burst(crystal_node.global_position, Color(0.7, 0.95, 1.0), 40)
			crystal_node.queue_free()
			crystal_node = null
		play_sfx("shard_delivery", -5.0)
		if tutorial_controller != null:
			tutorial_controller.call("on_delivery")
		return
	h.carrying = false
	h.match_crystals += 1
	# Начисляем очко сразу на клиенте: сервер подтвердит его, но не сможет
	# обнулить счёт, если ответ потеряется или задержится.
	score[h.team] += 1
	if player != null and h.team == player.team:
		award_gold(100)
	if not h.is_player:
		h.bot_gold += 100
	if h == player:
		p_crystals += 1
	carrier = null
	crystal_state = "none"
	if crystal_node != null and is_instance_valid(crystal_node):
		burst(crystal_node.global_position, Color(0.7, 0.95, 1.0), 40)
		crystal_node.queue_free()
		crystal_node = null
	play_sfx("shard_delivery", -5.0)
	var team_name := "Свет" if h.team == 0 else "Тьма"
	announce("Осколок на базе: %s  %d : %d" % [team_name, score[0], score[1]], Color(1.0, 0.9, 0.6), 2.6)
	if network_play:
		print("[SCORE] deliver team=", h.team, " ws=", NetworkManager.state, " assigned=", NetworkManager.assigned_team)
		NetworkManager.send_match_event("shard_delivered", h.team)
		shell_phase = "idle"
		# Счёт на клиенте — только отображение. Третье очко подтверждает
		# сервер через match_finished; локальный счёт не обрывает бой.
		if score[h.team] >= CRYSTALS_TO_WIN:
			announce("Осколки: %d : %d — ждём подтверждение сервера" % [score[0], score[1]], Color(1.0, 0.9, 0.6), 2.0)
	elif sudden_death or score[h.team] >= CRYSTALS_TO_WIN:
		match_end_reason = "Решающий осколок" if sudden_death else "Осколки"
		end_match(h.team == 0)
	else:
		shell_phase = "idle"


func drop_crystal(pos: Vector3) -> void:
	if network_play and NetworkManager.server_protocol >= 3:
		return
	if crystal_node == null or not is_instance_valid(crystal_node):
		return
	crystal_state = "ground"
	crystal_timer = 0.0
	pickup_delay = 0.5
	carrier = null
	crystal_node.global_position = Vector3(pos.x, 0.5, pos.z)
	var ring := crystal_node.get_node_or_null("CrystalRing") as MeshInstance3D
	if ring != null:
		ring.position = Vector3(0.0, 0.02 - crystal_node.global_position.y, 0.0)
		ring.scale = Vector3.ONE


func on_hero_died(h: HeroUnit) -> void:
	sfx_qa_log("death", h.network_id, 0, "local")
	burst(h.global_position + Vector3(0.0, 1.0, 0.0), Color(1.0, 0.45, 0.4), 22)
	h.spawn_vfx_silent(HeroUnit.VFX_GOLDEN_SCENE, h.global_position + Vector3(0.0, 0.4, 0.0), 1.2)
	play_sfx("death", -3.0)
	if h == player:
		var death_pitch := 1.0
		match h.hero_class:
			HeroUnit.Cls.WARRIOR:
				death_pitch = 0.7
			HeroUnit.Cls.MAGE:
				death_pitch = 0.85
		play_sfx("death_scream", -7.0, death_pitch)
		p_deaths += 1
		if network_play:
			NetworkManager.send_death()
	h.match_deaths += 1
	if tutorial_mode and tutorial_controller != null:
		tutorial_controller.call("on_tutorial_hero_died", h)
	if h == carrier or h.carrying:
		drop_crystal(h.global_position)
		announce("Осколок выбит!", Color(1.0, 0.7, 0.4), 1.8)
	if h == player:
		announce("Ты пал. Возрождение через %d" % int(ceil(h.respawn_timer)), Color(1.0, 0.5, 0.45), 2.2)


func record_hero_damage(target: HeroUnit, source: Node, damage: float, killed: bool) -> void:
	if source is HeroUnit:
		var source_hero := source as HeroUnit
		source_hero.match_damage_dealt += maxf(damage, 0.0)
		if killed and target.team != source_hero.team:
			source_hero.match_kills += 1
	if source is HeroUnit and killed and target.team != (source as HeroUnit).team and not (source as HeroUnit).is_player:
		(source as HeroUnit).bot_gold += 50
	if killed and source is HeroUnit and target.team != (source as HeroUnit).team and hud != null:
		hud.call("show_kill_feed", (source as HeroUnit).display_name, target.display_name, (source as HeroUnit).team, target.team)
	if player == null or source != player or target == player or target.team == player.team or damage <= 0.0:
		return
	p_damage += damage
	if killed:
		p_kills += 1
		award_gold(50)
		announce("Ты убил %s  +50 золота" % target.display_name, Color(1.0, 0.85, 0.35), 1.8)


func on_hero_respawned(h: HeroUnit) -> void:
	if h == player:
		death_camera_active = false
		play_sfx("respawn", -6.0)
		if network_play:
			var visual_rotation := h.global_rotation.y
			if h.visual != null:
				visual_rotation = h.visual.global_rotation.y
			NetworkManager.send_respawn(h.global_position, visual_rotation)
			NetworkManager.send_stats(h.max_health, h.health, h.attack_damage)
	burst(h.global_position + Vector3(0.0, 0.6, 0.0), Color(0.6, 0.9, 1.0), 18)


func end_match(team_zero_won: bool) -> void:
	if state != "live":
		return
	state = "over"
	if network_play:
		NetworkManager.unregister_local_player()
	set_shop_open(false)
	var player_team := 0
	if player != null and is_instance_valid(player):
		player_team = player.team
	player_won = team_zero_won if player_team == 0 else not team_zero_won
	var player_place := _get_player_place()
	var player_is_mvp := _is_player_mvp()
	result_text = "ПОБЕДА" if player_won else "ПОРАЖЕНИЕ"
	if match_aborted:
		# A server-side disconnect must not be recorded as a defeat in stats.
		result_text = "МАТЧ ПРЕРВАН"
	if match_end_reason.is_empty():
		match_end_reason = "Матч завершён"
	var stats_class := "unknown"
	if player != null and is_instance_valid(player):
		stats_class = ["warrior", "mage", "fairy"][clampi(int(player.hero_class), 0, 2)]
	Stats.track("match_end", {
		"result": result_text,
		"score": "%d:%d" % [score[0], score[1]],
		"reason": match_end_reason,
		"class": stats_class,
		"network": network_play,
		"bot_difficulty": bot_difficulty,
		"novice": MetaProgression.novice,
		"matches_played": MetaProgression.matches_played,
	})
	get_tree().set_meta("last_match_won", player_won)
	get_tree().set_meta("last_match_aborted", match_aborted)
	get_tree().set_meta("last_match_reason", match_end_reason)
	get_tree().set_meta("last_match_score", score.duplicate())
	get_tree().set_meta("last_match_team", player_team)
	get_tree().set_meta("last_match_place", player_place)
	get_tree().set_meta("last_match_is_mvp", player_is_mvp)
	# The results screen runs after Main.tscn is freed (and the WS disconnected),
	# so keep the room id here: the reward claim must still know the match.
	get_tree().set_meta("last_match_room", network_room_id if network_play else 0)
	get_tree().set_meta("last_match_stats", {
		"p_kills": p_kills,
		"p_deaths": p_deaths,
		"p_damage": p_damage,
		"p_crystals": p_crystals,
		"p_shells_destroyed": p_shells_destroyed,
		"p_coins_collected": player.match_coins_collected if player != null else 0,
		"p_gold_earned": gold_earned_this_match,
		"p_gold_spent": player.match_gold_spent if player != null else 0,
	})
	var players_table: Array = []
	for h in heroes:
		if not is_live_hero(h):
			continue
		players_table.append({
			"name": h.display_name,
			"team": h.team,
			"class": h.hero_class,
			"skin_id": int(h._equipped_skin_id()),
			"kills": h.match_kills,
			"deaths": h.match_deaths,
			"damage": int(h.match_damage_dealt),
			"crystals": h.match_crystals,
			"is_player": h.is_player,
			"is_bot": not h.is_player,
		})
	for remote in remote_players.values():
		if remote == null or not is_instance_valid(remote):
			continue
		var remote_skin := int(remote.skin_id)
		if remote.has_method("worn_skin_id"):
			remote_skin = int(remote.call("worn_skin_id"))
		players_table.append({
			"name": remote.display_name,
			"team": remote.team,
			"class": remote.hero_class,
			"skin_id": remote_skin,
			"kills": remote.match_kills,
			"deaths": remote.match_deaths,
			"damage": int(remote.match_damage_dealt),
			"crystals": remote.match_crystals,
			"is_player": false,
			"is_bot": bool(remote.is_bot),
		})
	get_tree().set_meta("last_match_players", players_table)
	if player != null and is_instance_valid(player):
		get_tree().set_meta("selected_class", player.hero_class)
		player.is_player = false
	announce("%s · %s" % [result_text, match_end_reason], Color(0.85, 1.0, 0.7) if player_won else Color(1.0, 0.5, 0.45), 6.0)
	var transition_timer := get_tree().create_timer(2.8)
	transition_timer.timeout.connect(_open_results_screen)


func _hero_performance_score(hero: HeroUnit) -> float:
	return float(hero.match_kills) * 3.0 \
		+ hero.match_damage_dealt / 100.0 \
		+ float(hero.match_shells) * 2.0 \
		+ float(hero.match_crystals) * 3.0 \
		+ float(hero.match_coins_collected) * 0.1 \
		+ float(hero.match_gold_spent) * 0.02


func _remote_performance_score(remote: Node) -> float:
	return float(remote.get("match_kills")) * 3.0 \
		+ float(remote.get("match_damage_dealt")) / 100.0 \
		+ float(remote.get("match_shells")) * 2.0 \
		+ float(remote.get("match_crystals")) * 3.0


func _get_player_place() -> int:
	if player == null or not is_instance_valid(player):
		return 4
	var player_team := int(player.team)
	var player_score := _hero_performance_score(player)
	var enemies_ahead := 0
	var teammates_ahead := 0
	for hero in heroes:
		if not is_live_hero(hero) or hero == player:
			continue
		if int(hero.team) == player_team:
			if _hero_performance_score(hero) > player_score:
				teammates_ahead += 1
		elif not player_won:
			# A losing team always ranks below the winners, so the player's
			# place is not "2nd" after a 1:3 defeat just because of damage.
			enemies_ahead += 1
	for remote in remote_players.values():
		if remote == null or not is_instance_valid(remote):
			continue
		if int(remote.get("team")) == player_team:
			if _remote_performance_score(remote) > player_score:
				teammates_ahead += 1
		elif not player_won:
			enemies_ahead += 1
	return enemies_ahead + teammates_ahead + 1


func _is_player_mvp() -> bool:
	if player == null or not is_instance_valid(player):
		return false
	var player_score := _hero_performance_score(player)
	for hero in heroes:
		if not is_live_hero(hero) or hero == player:
			continue
		if _hero_performance_score(hero) >= player_score:
			return false
	for remote in remote_players.values():
		if remote == null or not is_instance_valid(remote):
			continue
		if _remote_performance_score(remote) >= player_score:
			return false
	return true


func _open_results_screen() -> void:
	if state != "over":
		return
	var error := get_tree().change_scene_to_file("res://scenes/ResultsScreen.tscn")
	if error != OK:
		push_error("Failed to open ResultsScreen: %s" % error_string(error))


func _uses_touch_controls() -> bool:
	return DeviceProfile.touch_controls


func announce(text: String, color: Color, duration := 2.0) -> void:
	last_announce = text
	if hud != null:
		hud.show_announcement(text, color, duration)


func network_attack_target(from_position: Vector3, team: int, max_dist: float, facing: Vector3, skip: Callable = Callable()) -> Node3D:
	var best: Node3D = null
	var best_distance := max_dist
	for remote in remote_players.values():
		if remote == null or not is_instance_valid(remote) or remote.dead or remote.team == team:
			continue
		if skip.is_valid() and bool(skip.call(remote)):
			continue
		var offset: Vector3 = remote.global_position - from_position
		offset.y = 0.0
		var distance := offset.length()
		if distance <= 0.01 or distance > max_dist:
			continue
		if facing.length_squared() > 0.01 and facing.normalized().dot(offset.normalized()) < 0.707:
			continue
		if distance < best_distance:
			best_distance = distance
			best = remote
	return best


func network_nearest_enemy(from_position: Vector3, team: int, max_dist: float, skip: Callable = Callable()) -> Node3D:
	var best: Node3D = null
	var best_distance := max_dist
	for remote in remote_players.values():
		if remote == null or not is_instance_valid(remote) or remote.dead or remote.team == team:
			continue
		if skip.is_valid() and bool(skip.call(remote)):
			continue
		var distance := from_position.distance_to(remote.global_position)
		if distance < best_distance:
			best_distance = distance
			best = remote
	return best


## Target id -> live node. The server speaks in ids; the client's refusal
## memory (NetworkManager) needs a position to measure the server's range.
func network_actor_by_id(target_id: int) -> Node3D:
	if target_id == 0:
		return null
	if player != null and is_instance_valid(player) and int(player.network_id) == target_id:
		return player
	var remote = remote_players.get(target_id)
	if remote != null and is_instance_valid(remote):
		return remote as Node3D
	var bot = network_bots.get(target_id)
	if bot != null and is_instance_valid(bot):
		return bot as Node3D
	for h in heroes:
		if is_live_hero(h) and int(h.network_id) == target_id:
			return h
	return null


func network_enemies_in_radius(center: Vector3, radius: float, team: int) -> Array[Node3D]:
	var result: Array[Node3D] = []
	for remote in remote_players.values():
		if remote == null or not is_instance_valid(remote) or remote.dead or remote.team == team:
			continue
		if center.distance_to(remote.global_position) <= radius:
			result.append(remote)
	return result


func network_allies_in_radius(center: Vector3, radius: float, team: int) -> Array[Node3D]:
	var result: Array[Node3D] = []
	for remote in remote_players.values():
		if remote == null or not is_instance_valid(remote) or remote.dead or remote.team != team:
			continue
		if center.distance_to(remote.global_position) <= radius:
			result.append(remote)
	return result


## A `heroes` entry that can still be dereferenced this frame. queue_free()
## leaves the object valid until the end of the frame, so `is_instance_valid`
## alone is not enough: a demoted host frees its bots while they are still in
## `heroes`, and enemies_of() then crashed on `team` of a freed body.
func is_live_hero(h: Variant) -> bool:
	if h == null or not is_instance_valid(h):
		return false
	return not (h as Node).is_queued_for_deletion()


func enemies_of(team: int, observer: HeroUnit = null) -> Array[HeroUnit]:
	var out: Array[HeroUnit] = []
	for h in heroes:
		if not is_live_hero(h) or h.team == team or h.dead:
			continue
		if observer != null and h.is_hidden_from(observer):
			continue
		out.append(h)
	return out


func nearest_enemy(from: Vector3, team: int, max_dist: float, observer: HeroUnit = null) -> HeroUnit:
	var best: HeroUnit = null
	var best_d := max_dist
	for h in heroes:
		if not is_live_hero(h) or h.team == team or h.dead:
			continue
		if observer != null and h.is_hidden_from(observer):
			continue
		var d := from.distance_to(h.global_position)
		if d < best_d:
			best_d = d
			best = h
	return best


func enemies_in_radius(center: Vector3, radius: float, team: int, observer: HeroUnit = null) -> Array[HeroUnit]:
	var nearby: Array[HeroUnit] = []
	for enemy in enemies_of(team, observer):
		if enemy.global_position.distance_to(center) <= radius:
			nearby.append(enemy)
	return nearby


func enemy_within(pos: Vector3, team: int, radius: float) -> bool:
	# Used by the bush stealth: an enemy this close reveals the hidden hero.
	var limit := radius * radius
	for h in heroes:
		if not is_live_hero(h) or h.team == team or h.dead:
			continue
		if pos.distance_squared_to(h.global_position) <= limit:
			return true
	for remote in remote_players.values():
		if remote == null or not is_instance_valid(remote):
			continue
		if int(remote.get("team")) == team or bool(remote.get("dead")):
			continue
		if pos.distance_squared_to((remote as Node3D).global_position) <= limit:
			return true
	return false


func _on_bush_body_entered(body: Node3D, bush: Area3D) -> void:
	if body is HeroUnit:
		(body as HeroUnit).set_bush_presence(bush, true)


func _on_bush_body_exited(body: Node3D, bush: Area3D) -> void:
	if body is HeroUnit:
		(body as HeroUnit).set_bush_presence(bush, false)


func bush_zone_at(pos: Vector3) -> Area3D:
	# XZ test against each StealthRange sphere. The vertical component is
	# ignored on purpose: a hero at y=0.76 and a bush centre at y=1.5 are the
	# same spot on the ground; only the arena footprint matters.
	for zone in bush_zones:
		if zone == null or not is_instance_valid(zone):
			continue
		var shape_node := zone.get_node_or_null("StealthRange") as CollisionShape3D
		if shape_node != null and shape_node.shape is SphereShape3D:
			var radius := (shape_node.shape as SphereShape3D).radius
			var center := shape_node.global_position
			var offset := Vector2(pos.x - center.x, pos.z - center.z)
			if offset.length_squared() <= radius * radius:
				return zone
		else:
			var flat := Vector2(pos.x - zone.global_position.x, pos.z - zone.global_position.z)
			if flat.length_squared() <= 16.0:
				return zone
	return null


func _update_remote_bush_visibility() -> void:
	# Remote players (human guests and host bots on a guest) never enter the
	# bush Areas: they are Node3D puppets without a body. Their synced position
	# is tested every frame, then RemotePlayer hides the name, the HP bar and
	# half-fades the model exactly like HeroUnit does.
	if state != "live":
		return
	for remote in remote_players.values():
		if remote == null or not is_instance_valid(remote):
			continue
		if bool(remote.get("dead")):
			remote.call("set_bush_presence", null, false)
			remote.call("set_bush_hidden", false)
			continue
		var remote_position := (remote as Node3D).global_position
		var zone := bush_zone_at(remote_position)
		remote.call("set_bush_presence", zone, zone != null)
		remote.call("set_bush_hidden", bool(remote.call("is_bush_concealed")))


func set_tutorial_target(world_position: Vector3, color: Color) -> void:
	tutorial_target_position = world_position
	tutorial_target_color = color
	tutorial_target_active = true
	_ensure_tutorial_arrow()
	if tutorial_arrow_material != null:
		tutorial_arrow_material.albedo_color = color
		tutorial_arrow_material.emission = color
	if tutorial_arrow != null:
		tutorial_arrow.visible = true


func clear_tutorial_target() -> void:
	tutorial_target_active = false
	if tutorial_arrow != null and is_instance_valid(tutorial_arrow):
		tutorial_arrow.visible = false


func _ensure_tutorial_arrow() -> void:
	if tutorial_arrow != null and is_instance_valid(tutorial_arrow):
		return
	tutorial_arrow = MeshInstance3D.new()
	tutorial_arrow.name = "TutorialArrow"
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.22
	cone.height = 0.55
	cone.radial_segments = 16
	tutorial_arrow.mesh = cone
	tutorial_arrow.rotation.x = PI
	tutorial_arrow_material = StandardMaterial3D.new()
	tutorial_arrow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tutorial_arrow_material.albedo_color = Color(1.0, 0.82, 0.32)
	tutorial_arrow_material.emission_enabled = true
	tutorial_arrow_material.emission = Color(1.0, 0.82, 0.32)
	tutorial_arrow_material.emission_energy_multiplier = 2.2
	tutorial_arrow_material.no_depth_test = true
	tutorial_arrow_material.render_priority = 2
	tutorial_arrow.material_override = tutorial_arrow_material
	add_child(tutorial_arrow)


func _update_tutorial_arrow(delta: float) -> void:
	if tutorial_arrow == null or not is_instance_valid(tutorial_arrow):
		return
	if not tutorial_mode or not tutorial_target_active:
		tutorial_arrow.visible = false
		return
	tutorial_pulse_time += delta
	var pulse := 0.5 + 0.5 * sin(tutorial_pulse_time * 4.2)
	tutorial_arrow.visible = true
	tutorial_arrow.global_position = tutorial_target_position + Vector3(0.0, 2.6 + sin(tutorial_pulse_time * 2.4) * 0.18, 0.0)
	tutorial_arrow.rotation.y += delta * 1.8
	tutorial_arrow.scale = Vector3.ONE * (1.0 + pulse * 0.14)
	if tutorial_arrow_material != null:
		tutorial_arrow_material.emission_energy_multiplier = 1.4 + pulse * 2.0


func spawn_tutorial_bot(cls: int, team: int, pos: Vector3, difficulty := "easy", label := "") -> HeroUnit:
	var bot := _spawn_hero(cls, team, false, pos, difficulty)
	bot.name = "TutorialBot_%d" % tutorial_bots.size()
	bot.tutorial_spawn_grace = 1.5
	if not label.is_empty():
		bot.set_display_name(label)
	tutorial_bots.append(bot)
	return bot


func remove_tutorial_bot(bot: HeroUnit) -> void:
	# A killed tutorial bot disappears for good: it is removed from both the
	# match hero list and the controller's list, so no respawn timer or stage
	# cleanup can bring it back.
	if bot == null:
		return
	tutorial_bots.erase(bot)
	heroes.erase(bot)


func clear_tutorial_bots() -> void:
	if not tutorial_bots.is_empty():
		var keep: Array = []
		for projectile in projectiles:
			var source: Variant = projectile.get("source")
			if source != null and is_instance_valid(source) and source in tutorial_bots:
				_release_projectile(projectile["node"], bool(projectile.get("pooled", false)))
			else:
				keep.append(projectile)
		projectiles = keep
	for bot in tutorial_bots:
		if bot == null or not is_instance_valid(bot):
			continue
		heroes.erase(bot)
		bot.queue_free()
	tutorial_bots.clear()


func spawn_tutorial_dummy() -> void:
	if tutorial_dummy != null and is_instance_valid(tutorial_dummy):
		tutorial_dummy.max_health = 1000.0
		tutorial_dummy.health = 1000.0
		tutorial_dummy._update_health_display()
		return
	# Манекен сразу стоит в центре арены, а не появляется рядом с игроком.
	tutorial_dummy = _spawn_hero(HeroUnit.Cls.WARRIOR, 1 - player.team, false, Vector3(0.0, 0.15, 0.0))
	tutorial_dummy.name = "TrainingDummy"
	tutorial_dummy.set_display_name("Манекен")
	tutorial_dummy.tutorial_dummy = true
	tutorial_dummy.max_health = 1000.0
	tutorial_dummy.health = 1000.0
	tutorial_dummy.move_speed = 0.0
	tutorial_dummy.attack_damage = 0.0
	tutorial_dummy.set_physics_process(false)
	tutorial_dummy._update_health_display()


func remove_tutorial_dummy() -> void:
	if tutorial_dummy == null or not is_instance_valid(tutorial_dummy):
		return
	heroes.erase(tutorial_dummy)
	tutorial_dummy.queue_free()
	tutorial_dummy = null


func lowest_ally(from: Vector3, team: int, max_dist: float) -> HeroUnit:
	var best: HeroUnit = null
	var best_frac := 1.0
	for h in heroes:
		if not is_live_hero(h) or h.team != team or h.dead:
			continue
		if from.distance_to(h.global_position) > max_dist:
			continue
		var frac := h.health / h.max_health
		if frac < best_frac:
			best_frac = frac
			best = h
	return best


func alive_heroes_near(center: Vector3, radius: float) -> int:
	var count := 0
	for h in heroes:
		if not is_live_hero(h):
			continue
		if not h.dead and center.distance_to(h.global_position) <= radius:
			count += 1
	return count


func pick_shell_target() -> Node3D:
	var options: Array[Node3D] = []
	for h in heroes:
		if not is_live_hero(h):
			continue
		if not h.dead and h.global_position.distance_to(Vector3.ZERO) < 14.5:
			options.append(h)
	# Guests are RemotePlayers on the host; the shell must be able to hit them
	# too (their HP is server-owned, damage goes through world_damage).
	if network_play and network_host:
		for remote in remote_players.values():
			if remote != null and is_instance_valid(remote) and not remote.dead:
				if remote.global_position.distance_to(Vector3.ZERO) < 14.5:
					options.append(remote as Node3D)
	if options.is_empty():
		return null
	if carrier != null and is_instance_valid(carrier) and not bool(carrier.get("dead")) and randf() < 0.55:
		return carrier as Node3D
	return options[randi() % options.size()]


func aoe(center: Vector3, radius: float, amount: float, source_team: int, stun_time: float, hurt_shell: bool, source: HeroUnit = null, damage_type: String = "physical") -> void:
	var adjusted_amount := amount * (source.get_blessing_damage_multiplier() if source != null else 1.0)
	for h in enemies_of(source_team):
		if h.global_position.distance_to(center) <= radius:
			var hit_damage := source.roll_direct_damage(adjusted_amount) if source != null else adjusted_amount
			h.take_damage(hit_damage, source, damage_type)
			if stun_time > 0.0:
				h.stun(stun_time)
	if hurt_shell and shell != null and is_instance_valid(shell) and shell.alive:
		if shell.global_position.distance_to(center) <= radius + 1.0:
			var shell_damage := source.roll_direct_damage(adjusted_amount * 0.8) if source != null else adjusted_amount * 0.8
			shell.take_damage(shell_damage, source)


func heal_area(center: Vector3, radius: float, amount: float, team: int, max_targets: int, source: HeroUnit = null) -> void:
	var targets: Array[HeroUnit] = []
	for h in heroes:
		if not is_live_hero(h) or h.team != team or h.dead:
			continue
		if h.global_position.distance_to(center) <= radius and h.health < h.max_health:
			targets.append(h)
	targets.sort_custom(func(a, b): return a.health / a.max_health < b.health / b.max_health)
	var count := 0
	for h in targets:
		if count >= max_targets:
			break
		h.heal(amount)
		ring_fx(Vector3(h.global_position.x, 0.3, h.global_position.z), Color(0.58, 1.0, 0.7), 1.25, source)
		count += 1
	if source != null and source.is_player:
		for remote in network_allies_in_radius(center, radius, team):
			if count >= max_targets:
				break
			if remote.dead or remote.health >= remote.max_health:
				continue
			remote.receive_heal(amount, source)
			ring_fx(Vector3(remote.global_position.x, 0.3, remote.global_position.z), Color(0.58, 1.0, 0.7), 1.25, source)
			count += 1


func bless_team(team: int, duration: float, source: HeroUnit = null) -> void:
	# Allies are local heroes on the client that simulates them (the host's
	# bots) and RemotePlayer puppets everywhere else. Blessing only `heroes`
	# left every human ally unbuffed in a network match.
	for hero in heroes:
		if not is_live_hero(hero) or hero.team != team or hero.dead:
			continue
		hero.apply_blessing(duration, team)
	for remote in remote_players.values():
		if remote == null or not is_instance_valid(remote) or bool(remote.get("dead")):
			continue
		if int(remote.get("team")) != team:
			continue
		if remote.has_method("apply_blessing"):
			remote.call("apply_blessing", duration, team)
	if source == null or not is_instance_valid(source) or not network_play:
		return
	# Only the client that owns the caster broadcasts: its own player, or the
	# host that runs the bots. The server relays the buff to every other
	# client, where the ally applies it to its own HeroUnit.
	if not source.is_player and not network_host:
		return
	NetworkManager.send_blessing(duration, int(source.get("network_id")))


func spawn_projectile(from: Vector3, target: Node3D, damage: float, color: Color, source: HeroUnit, stun_time := 0.0, damage_type: String = "physical", effect_type: String = "", is_crit := false) -> void:
	if target == null or not is_instance_valid(target):
		return
	var profiler_start := Time.get_ticks_usec() if CombatProfiler.enabled else 0
	var node := _acquire_projectile()
	if node == null:
		return
	var is_bolt := source != null and source.hero_class == HeroUnit.Cls.FAIRY
	node.mesh = projectile_bolt_mesh if is_bolt else projectile_mesh
	var mat := node.material_override as StandardMaterial3D
	mat.albedo_color = color
	mat.emission = color
	node.visible = true
	node.global_position = from
	projectiles.append({
		"node": node,
		"target": target,
		"damage": damage,
		"color": color,
		"source": source,
		"stun": stun_time,
		"damage_type": damage_type,
		"effect_type": effect_type,
		"crit": is_crit,
		"bolt": is_bolt,
		"life": 2.5,
		"pooled": true,
	})
	if CombatProfiler.enabled:
		CombatProfiler.mark("projectile", "%.0f %.1fms" % [damage, (Time.get_ticks_usec() - profiler_start) / 1000.0])


func _update_projectiles(delta: float) -> void:
	var keep: Array = []
	for p in projectiles:
		var node: Node3D = p["node"]
		var target = p["target"]
		if not is_instance_valid(node):
			continue
		var source: Variant = p.get("source")
		if source != null and not is_instance_valid(source):
			# Tutorial bots are removed between stages; a projectile already in
			# flight must not call into the freed source.
			_release_projectile(node, bool(p.get("pooled", false)))
			continue
		p["life"] = float(p["life"]) - delta
		if bool(p.get("visual_only", false)):
			# Replicated cast projectile: it never applies damage (the hit is
			# server-owned and arrives as its own packet), it only has to fly in
			# the cast direction and pop at the end.
			if float(p["life"]) <= 0.0:
				burst(node.global_position, p["color"], 8)
				_release_projectile(node, true)
				continue
			var travel: Vector3 = p.get("dir", Vector3.FORWARD)
			node.global_position += travel * 26.0 * delta
			if bool(p.get("bolt", false)):
				node.look_at(node.global_position + travel, Vector3.UP)
			keep.append(p)
			continue
		if p["life"] <= 0.0:
			_release_projectile(node, bool(p.get("pooled", false)))
			continue
		if p.get("black_hole", false):
			var bh_dir: Vector3 = p.get("bh_dir", Vector3.FORWARD)
			node.global_position += bh_dir * 5.0 * delta
			for h in enemies_of(p["source"].team if p.has("source") else 0):
				if not h.dead and h.global_position.distance_to(node.global_position) <= float(p.get("radius", 3.5)):
					h.take_damage(float(p["damage"]) * delta * 0.5, p["source"], String(p.get("damage_type", "magic")))
			if randf() < 0.3:
				burst(node.global_position, p["color"], 3)
			keep.append(p)
			continue
		if not is_instance_valid(target) or (target is HeroUnit and (target as HeroUnit).dead):
			_release_projectile(node, bool(p.get("pooled", false)))
			continue
		var goal: Vector3 = target.global_position + Vector3(0.0, 1.1, 0.0)
		var to_goal: Vector3 = goal - node.global_position
		var dist := to_goal.length()
		if dist < 0.6:
			if target.has_method("take_damage"):
				if target is HeroUnit:
					(target as HeroUnit).take_damage(p["damage"], p["source"], String(p.get("damage_type", "physical")), String(p.get("effect_type", "auto")), bool(p.get("crit", false)))
				else:
					target.take_damage(p["damage"], p["source"], String(p.get("damage_type", "physical")), String(p.get("effect_type", "auto")))
				if not (target is SkyShell) and shell != null and is_instance_valid(shell) and shell.alive:
					if shell.global_position.distance_to(node.global_position) <= 1.8:
						shell.take_damage(float(p["damage"]) * 0.8, p["source"], String(p.get("damage_type", "physical")))
				var attack_source := p.get("source") as HeroUnit
				if attack_source != null:
					attack_source.spawn_attack_impact_vfx(target.global_position + Vector3(0.0, 0.9, 0.0), String(p.get("effect_type", "")))
				if float(p["stun"]) > 0.0 and target is HeroUnit:
					(target as HeroUnit).stun(float(p["stun"]))
			var effect_type := String(p.get("effect_type", ""))
			if effect_type == "root":
				root_snare_fx(target.global_position, Color(0.35, 0.92, 0.48), p.get("source"))
			elif effect_type == "stun":
				stun_impact_fx(target.global_position, p["color"], p.get("source"))
			burst(node.global_position, p["color"], 10, p.get("source"))
			if p.get("source") == null:
				play_sfx("magic", -8.0)
			_release_projectile(node, bool(p.get("pooled", false)))
			continue
		node.global_position += to_goal.normalized() * minf(dist, 26.0 * delta)
		if bool(p.get("bolt", false)):
			node.look_at(node.global_position + to_goal.normalized(), Vector3.UP)
		keep.append(p)
	projectiles = keep


## Visual-only projectile for a replicated cast. Damage is server-owned and
## arrives in its own packet, so this one only flies and pops: giving it a
## target would let an observer's client roll a second hit.
func spawn_remote_projectile_vfx(from: Vector3, direction: Vector3, palette: Dictionary, class_id: int, effect_type: String = "") -> void:
	var node := _acquire_projectile()
	if node == null:
		return
	var color: Color = palette.get("primary", Color(1.0, 0.8, 0.4))
	var is_bolt := clampi(class_id, 0, 2) == HeroUnit.Cls.FAIRY
	node.mesh = projectile_bolt_mesh if is_bolt else projectile_mesh
	var mat := node.material_override as StandardMaterial3D
	if mat != null:
		mat.albedo_color = color
		mat.emission = color
	node.visible = true
	node.global_position = from
	projectiles.append({
		"node": node,
		"target": null,
		"damage": 0.0,
		"color": color,
		"source": null,
		"stun": 0.0,
		"damage_type": "magic",
		"effect_type": effect_type,
		"crit": false,
		"bolt": is_bolt,
		"life": 1.2,
		"pooled": true,
		"visual_only": true,
		"dir": direction.normalized(),
	})


func melee_fx(_from: Vector3, to: Vector3, source: Variant = null) -> void:
	burst(to + Vector3(0.0, 1.0, 0.0), Color(1.0, 0.85, 0.5), 10, source)


func mage_storm_tick(mage: HeroUnit, radius: float, damage: float) -> void:
	if state != "live" or mage.dead:
		return
	play_sfx("thunder", -16.0)
	var struck := false
	for enemy in enemies_in_radius(mage.global_position, radius, mage.team, mage):
		lightning_strike_fx(enemy.global_position, Color(0.55, 0.85, 1.0), mage)
		struck = true
		_activate_shell_beam(enemy.global_position, Color(0.38, 0.82, 1.0, 0.95), mage)
		mage.spawn_ability_vfx(2, enemy.global_position + Vector3(0.0, 0.1, 0.0))
		var rolled_damage := mage.roll_ultimate_damage(damage)
		var rolled_crit := mage.last_ultimate_crit
		enemy.take_damage(mage._outgoing_damage(rolled_damage) * mage.get_blessing_damage_multiplier(), mage, "magic", "ult_lightning_storm", rolled_crit)
	if mage.is_player:
		for remote_enemy in network_enemies_in_radius(mage.global_position, radius, mage.team):
			lightning_strike_fx(remote_enemy.global_position, Color(0.55, 0.85, 1.0), mage)
			struck = true
			_activate_shell_beam(remote_enemy.global_position, Color(0.38, 0.82, 1.0, 0.95), mage)
			mage.spawn_ability_vfx(2, remote_enemy.global_position + Vector3(0.0, 0.1, 0.0))
			var network_damage := mage.roll_ultimate_damage(damage)
			var network_crit := mage.last_ultimate_crit
			remote_enemy.take_damage(mage._outgoing_damage(network_damage) * mage.get_blessing_damage_multiplier(), mage, "magic", "ult_lightning_storm", network_crit)
	if shell != null and is_instance_valid(shell) and shell.alive:
		if shell.global_position.distance_to(mage.global_position) <= radius:
			lightning_strike_fx(shell.global_position, Color(0.55, 0.85, 1.0), mage)
			_activate_shell_beam(shell.global_position, Color(0.38, 0.82, 1.0, 0.95), mage)
			var shell_damage := mage.roll_ultimate_damage(damage)
			var shell_crit := mage.last_ultimate_crit
			shell.take_damage(shell_damage * mage.get_blessing_damage_multiplier() * 0.8, mage, "magic", "ult_lightning_storm", shell_crit)
			struck = true
	if not struck:
		var angle := randf() * TAU
		var distance := randf_range(2.0, radius * 0.75)
		lightning_strike_fx(mage.global_position + Vector3(cos(angle) * distance, 0.0, sin(angle) * distance), Color(0.55, 0.85, 1.0), mage)


func shell_bolt(pos: Vector3, radius: float, damage: float) -> void:
	sfx_qa_log("shell_bolt", 0, 0, "local")
	play_sfx("thunder", -2.0)
	shake(0.7)
	lightning_strike_fx(pos, Color(0.85, 0.65, 1.0))
	_activate_shell_beam(pos)
	burst(pos + Vector3(0.0, 0.6, 0.0), Color(0.85, 0.65, 1.0), 34)
	ring_fx(Vector3(pos.x, 0.2, pos.z), Color(0.85, 0.65, 1.0), radius)
	for h in heroes:
		if not is_live_hero(h):
			continue
		if not h.dead and h.global_position.distance_to(pos) <= radius:
			if network_play and network_host and h == player:
				# The host's own HP is server-owned too: send the shell hit to
				# the server instead of applying it locally (sync rolled it back).
				NetworkManager.send_world_damage(NetworkManager.local_peer_id, damage)
			else:
				h.take_damage(damage, null, "magic")
				h.stun(1.0)
	if network_play and network_host:
		# Guests are RemotePlayers on the host: their HP is server-owned, so the
		# hit goes as a world_damage intent. The bolt VFX is relayed separately.
		for remote_id in remote_players.keys():
			var remote = remote_players[remote_id]
			if remote == null or not is_instance_valid(remote) or remote.dead:
				continue
			if remote.global_position.distance_to(pos) <= radius:
				NetworkManager.send_world_damage(int(remote_id), damage)
		NetworkManager.send_match_event_at("shell_bolt", pos.x, pos.z)


func telegraph(pos: Vector3, radius: float, duration: float, color := Color(1.0, 0.35, 0.55)) -> void:
	var start_scale := Vector3(radius, 1.0, radius)
	var target_scale := Vector3(radius * 1.15, 1.0, radius * 1.15)
	_activate_ring(Vector3(pos.x, 0.25, pos.z), color, duration, start_scale, target_scale, false, 0.9)


## Tutorial keeps its perf savings for bots, the dummy and the lesson target.
## Only the local player's own combat VFX run: the owner wants the lesson to
## read exactly like a real fight on the player's side.
func _tutorial_fx_allowed(source: Variant) -> bool:
	if not tutorial_mode:
		return true
	if source is HeroUnit:
		return (source as HeroUnit).is_player
	return false


func burst(pos: Vector3, color: Color, count := 16, source: Variant = null) -> void:
	if not _tutorial_fx_allowed(source):
		return
	var entry := _acquire_burst(count)
	if entry.is_empty():
		return
	var particles := entry["node"] as CPUParticles3D
	var material := entry["material"] as StandardMaterial3D
	material.albedo_color = color
	material.emission = color
	particles.global_position = pos
	particles.visible = true
	particles.emitting = false
	particles.restart()
	particles.emitting = true


func ring_fx(pos: Vector3, color: Color, radius: float, source: Variant = null) -> void:
	if not _tutorial_fx_allowed(source):
		return
	_activate_ring(Vector3(pos.x, 0.35, pos.z), color, 0.4, Vector3.ONE, Vector3(radius, 1.0, radius), true, 0.8)


func dash_fx(start_pos: Vector3, end_pos: Vector3, color: Color, source: Variant = null) -> void:
	if not _tutorial_fx_allowed(source):
		return
	burst(start_pos + Vector3(0.0, 0.9, 0.0), color, 20, source)
	burst(start_pos.lerp(end_pos, 0.5) + Vector3(0.0, 0.8, 0.0), color, 14, source)
	burst(end_pos + Vector3(0.0, 0.9, 0.0), color, 28, source)
	_activate_ring(Vector3(end_pos.x, 0.3, end_pos.z), color, 0.42, Vector3(0.35, 1.0, 0.35), Vector3(2.6, 1.0, 2.6), true, 0.9)


func earthquake_fx(center: Vector3, radius: float, duration: float, source: Variant = null) -> void:
	if not _tutorial_fx_allowed(source):
		return
	earthquake_timer = maxf(earthquake_timer, duration)
	earthquake_intensity = maxf(earthquake_intensity, 0.28)
	if player != null and is_instance_valid(player) and player.global_position.distance_to(center) <= radius + 5.0:
		shake(earthquake_intensity)
	var entry := _acquire_earthquake_set()
	if entry.is_empty():
		return
	var cracks := entry["node"] as MeshInstance3D
	var material := entry["material"] as StandardMaterial3D
	material.albedo_color = Color(0.12, 0.065, 0.025, 0.95)
	material.emission = Color(0.65, 0.24, 0.035)
	material.emission_energy_multiplier = 1.8
	cracks.global_position = Vector3(center.x, center.y + 0.055, center.z)
	var radius_scale := maxf(radius, 0.1) / EARTHQUAKE_REFERENCE_RADIUS
	cracks.scale = Vector3(radius_scale, 1.0, radius_scale)
	cracks.visible = true
	entry["remaining"] = maxf(duration, 0.05)
	entry["duration"] = maxf(duration, 0.05)
	earthquake_timer = maxf(earthquake_timer, duration)


func _acquire_earthquake_set() -> Dictionary:
	for index in earthquake_pool.size():
		var entry: Dictionary = earthquake_pool[index]
		if bool(entry["busy"]):
			continue
		entry["busy"] = true
		earthquake_pool[index] = entry
		return entry
	return {}


func golden_blessing_fx(center: Vector3, team: int, caster: HeroUnit) -> void:
	if not _tutorial_fx_allowed(caster):
		return
	var gold := Color(1.0, 0.78, 0.22)
	burst(center + Vector3(0.0, 1.0, 0.0), gold, 28, caster)
	_activate_ring(Vector3(center.x, 0.22, center.z), gold, 0.85, Vector3.ONE * 0.35, Vector3(4.5, 1.0, 4.5), true, 0.9)
	if caster != null and is_instance_valid(caster):
		caster.spawn_ability_vfx(2, center)
	for hero in heroes:
		if not is_live_hero(hero) or hero.dead or hero.team != team:
			continue
		var hero_position: Vector3 = hero.global_position
		burst(hero_position + Vector3(0.0, 1.25, 0.0), gold, 18, caster)
		_activate_ring(Vector3(hero_position.x, 0.24, hero_position.z), gold, 0.8, Vector3.ONE * 0.35, Vector3(2.8, 1.0, 2.8), true, 0.85)
		if caster != null and is_instance_valid(caster):
			caster.spawn_ability_vfx(2, hero_position)
	# Human allies are RemotePlayers on the caster's client; give them the same
	# arrival burst so the ultimate visibly reaches everyone it blessed.
	for remote in remote_players.values():
		if remote == null or not is_instance_valid(remote) or bool(remote.get("dead")):
			continue
		if int(remote.get("team")) != team:
			continue
		var remote_position: Vector3 = (remote as Node3D).global_position
		burst(remote_position + Vector3(0.0, 1.25, 0.0), gold, 18, caster)
		_activate_ring(Vector3(remote_position.x, 0.24, remote_position.z), gold, 0.8, Vector3.ONE * 0.35, Vector3(2.8, 1.0, 2.8), true, 0.85)
		if caster != null and is_instance_valid(caster):
			caster.spawn_ability_vfx(2, remote_position)


func fairy_ult_burst_fx(center: Vector3, radius: float, color: Color, source: Variant = null) -> void:
	if not _tutorial_fx_allowed(source):
		return
	var gold := Color(1.0, 0.82, 0.32)
	burst(center + Vector3(0.0, 1.0, 0.0), gold, 36, source)
	_activate_ring(Vector3(center.x, 0.22, center.z), color, 0.7, Vector3.ONE * 0.4, Vector3(radius * 0.9, 1.0, radius * 0.9), true, 0.95)
	_activate_ring(Vector3(center.x, 0.28, center.z), gold, 0.55, Vector3.ONE * 0.3, Vector3(radius * 0.6, 1.0, radius * 0.6), true, 0.8)
	shake(0.35)


func fear_pulse_fx(center: Vector3, radius: float, color: Color, source: Variant = null) -> void:
	if not _tutorial_fx_allowed(source):
		return
	burst(center + Vector3(0.0, 0.7, 0.0), color, 40, source)
	_activate_ring(Vector3(center.x, 0.28, center.z), color, 0.62, Vector3.ONE * 0.4, Vector3(radius, 1.0, radius), true, 0.9)
	_activate_ring(Vector3(center.x, 0.32, center.z), Color(1.0, 0.82, 0.55), 0.48, Vector3.ONE * 0.3, Vector3(radius * 0.72, 1.0, radius * 0.72), true, 0.75)


## Replicated cast VFX. The `attack` packet names only the skill: damage, stuns,
## heals and the blessing are server-owned and arrive in their own packets, so
## this function must never touch HP. It replays the visible part of
## HeroUnit.use_ability() at the caster's pose, so an enemy or a spectator sees
## what the caster sees instead of just a spark on the victim.
func spawn_remote_cast_vfx(attack_type: String, origin: Vector3, rotation_y: float, class_id: int, caster_team: int) -> void:
	var key := attack_type.to_lower()
	var palette := _remote_vfx_palette(class_id)
	var primary: Color = palette.get("primary", Color(1.0, 0.78, 0.4))
	var feet := origin
	var aim := _remote_cast_aim(origin, rotation_y, caster_team)
	# Same convention as HeroUnit._facing_direction(): forward is -basis.z, and
	# on the wire the packet carries visual.global_rotation.y.
	var forward := Vector3(-sin(rotation_y), 0.0, -cos(rotation_y))
	if forward.length_squared() < 0.01:
		forward = aim
	match key:
		"shadow_assassin":
			# The packet is sent after the blink, so it carries the landing
			# point; the trail is drawn back along the caster's facing.
			_spawn_remote_ability_scene(1, feet, class_id)
			dash_fx(feet - forward * 4.0, feet, primary)
		"crit_buff":
			_spawn_remote_ability_scene(1, feet + Vector3(0.0, 0.4, 0.0), class_id)
			ring_fx(feet, primary, 1.9)
			burst(feet, primary, 16)
		"crit_shot":
			# The bow tint during the channel stays caster-side; the flash marks
			# where the charged shot was released.
			_spawn_remote_ability_scene(2, feet + Vector3(0.0, 1.2, 0.0), class_id)
			burst(feet + Vector3(0.0, 1.2, 0.0), Color(1.0, 0.42, 0.32), 12)
			ring_fx(feet, Color(1.0, 0.42, 0.32), 1.6)
		"fear_ult":
			_spawn_remote_ability_scene(2, feet, class_id)
			fear_pulse_fx(feet, HeroUnit.WARRIOR_ULT_RADIUS, primary)
			earthquake_fx(feet, HeroUnit.WARRIOR_ULT_RADIUS, 1.5)
		"root":
			_spawn_remote_ability_scene(0, feet, class_id)
			burst(feet + Vector3(0.0, 1.2, 0.0), primary, 14)
			spawn_remote_projectile_vfx(feet + Vector3(0.0, 1.2, 0.0), aim, palette, class_id, "root")
		"heal":
			_spawn_remote_ability_scene(1, feet, class_id)
			burst(feet, Color(0.65, 1.0, 0.75), 18)
			_remote_heal_rings(feet, caster_team)
		"ult_lightning_storm":
			_spawn_remote_ability_scene(2, feet, class_id)
			burst(feet, Color(0.35, 0.78, 1.0), 28)
			ring_fx(feet, Color(0.35, 0.8, 1.0), HeroUnit.MAGE_STORM_RADIUS)
			# Every storm tick arrives as a damage packet; _victim_hit_fx() draws
			# the bolt on the victim, so this is only the opening of the storm.
		"stun_shot":
			_spawn_remote_ability_scene(0, feet, class_id)
			burst(feet, primary, 10)
			spawn_remote_projectile_vfx(feet + Vector3(0.0, 1.3, 0.0), aim, palette, class_id, "stun")
		"golden_blessing":
			_spawn_remote_ability_scene(2, feet, class_id)
			fairy_ult_burst_fx(feet, HeroUnit.FAIRY_ULT_RADIUS, primary)
			golden_blessing_fx(feet, caster_team, null)
		"stun", "fairy_ult":
			# Impact tags, not cast names: "stun" is the stun shot's projectile
			# effect type and "fairy_ult" the blessing's damage tag. The cast
			# itself was already drawn from the attack packet and the impact is
			# drawn on the victim by _victim_hit_fx(); a cast flash here would
			# fire on every damage echo.
			return
		_:
			# Unknown/renamed skill: a class-coloured cast flash instead of
			# silence, so a future ability still reads on a remote screen.
			_spawn_remote_ability_scene(0, feet, class_id)
			burst(feet + Vector3(0.0, 1.0, 0.0), primary, 14)
			ring_fx(feet, primary, 2.0)


## Heal cast: the local path rings every ally it healed; an observer does not
## know the heal rolls, so it rings the allies standing in the same radius.
func _remote_heal_rings(center: Vector3, caster_team: int) -> void:
	var heal_color := Color(0.58, 1.0, 0.7)
	ring_fx(center, heal_color, 3.0)
	for hero in heroes:
		if not is_live_hero(hero) or hero.dead or hero.team != caster_team:
			continue
		if center.distance_to(hero.global_position) > 10.0:
			continue
		var hero_position := hero.global_position
		ring_fx(Vector3(hero_position.x, 0.3, hero_position.z), heal_color, 1.25)
	for remote_ally in network_allies_in_radius(center, 10.0, caster_team):
		if remote_ally == null or not is_instance_valid(remote_ally):
			continue
		var ally_position: Vector3 = (remote_ally as Node3D).global_position
		ring_fx(Vector3(ally_position.x, 0.3, ally_position.z), heal_color, 1.25)


## Mirrors HeroUnit._vfx_palette for a class id, so a remote cast sparks in the
## caster's own palette instead of borrowing the local hero's.
func _remote_vfx_palette(class_id: int) -> Dictionary:
	match clampi(class_id, 0, 2):
		0:
			return {
				"primary": Color(1.0, 0.3, 0.16),
				"secondary": Color(1.0, 0.72, 0.24),
				"light": Color(1.0, 0.38, 0.12),
			}
		1:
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


## Where the replicated projectile should fly: the nearest enemy of the caster's
## team (a local hero, a host bot or another puppet), else the caster's facing.
## The attack packet has no target id (it is sent as 0), so this is a best read.
func _remote_cast_aim(origin: Vector3, rotation_y: float, caster_team: int) -> Vector3:
	# 14 m covers the longest ability range (Huntress 11 m) without aiming at
	# somebody the caster could not have targeted.
	var target: Node3D = nearest_enemy(origin, caster_team, 14.0)
	if target == null:
		target = network_nearest_enemy(origin, caster_team, 14.0)
	var aim := Vector3.ZERO
	if target != null and is_instance_valid(target):
		aim = target.global_position - origin
	aim.y = 0.0
	if aim.length_squared() < 0.01:
		aim = Vector3(-sin(rotation_y), 0.0, -cos(rotation_y))
	if aim.length_squared() < 0.01:
		aim = Vector3.FORWARD
	return aim.normalized()


## Same hit-scene family HeroUnit.spawn_ability_vfx uses, selected by class and
## ability slot. scene-based sparks are desktop-only: on a phone the pooled
## burst/ring above already reads as the cast and the particle budget is tight.
func _spawn_remote_ability_scene(index: int, pos: Vector3, class_id: int) -> void:
	# scene-based sparks are desktop-high only. On a phone AND in a browser (the
	# old gate was `mobile_ui` only, so a desktop web client instantiated a full
	# 5-11 particle scene for every remote cast) the pooled burst/ring that the
	# caller already spawns reads as the cast, and the particle budget is tight.
	if DeviceProfile.mobile_ui or DeviceProfile.is_web:
		return
	var scene: PackedScene = HeroUnit.VFX_HIT_SCENE
	match clampi(class_id, 0, 2):
		0:
			match index:
				0:
					scene = HeroUnit.VFX_HIT_02_SCENE
				1:
					scene = HeroUnit.VFX_LIGHTNING_SCENE
				_:
					scene = HeroUnit.VFX_BIG_IMPACT_SCENE
		1:
			match index:
				0:
					scene = HeroUnit.VFX_HIT_SCENE
				1:
					scene = HeroUnit.VFX_GOLDEN_SCENE
				_:
					scene = HeroUnit.VFX_LIGHTNING_SCENE
		_:
			match index:
				0:
					scene = HeroUnit.VFX_HIT_SCENE
				1:
					scene = HeroUnit.VFX_LIGHTNING_SCENE
				_:
					scene = HeroUnit.VFX_GOLDEN_SCENE
	if scene == null:
		return
	var effect := scene.instantiate()
	if effect == null or not (effect is Node3D):
		if effect != null:
			effect.queue_free()
		return
	var node := effect as Node3D
	add_child(node)
	node.global_position = pos + Vector3(0.0, 0.6, 0.0)
	var effect_scale := 1.15 if index <= 0 else (1.5 if index == 1 else 2.0)
	node.scale = Vector3.ONE * effect_scale
	var palette := _remote_vfx_palette(class_id)
	# VFXControllerBB exposes these; the guard keeps a different effect scene
	# from erroring on a missing property.
	if node.has_method("_set_shader_param"):
		node.set("one_shot", true)
		node.set("primary_color", palette["primary"])
		node.set("secondary_color", palette["secondary"])
		node.set("emission", 1.6)
		node.set("light_color", palette["primary"])
		node.set("light_energy", 2.0)
	# Casts are rare (cooldowns start at 8 s) and one_shot stops the animation,
	# so the node is freed on a timer instead of entering HeroUnit's VFX pool.
	if node.has_method("play"):
		node.call("play")
	get_tree().create_timer(1.6).timeout.connect(func() -> void:
		if is_instance_valid(node):
			node.queue_free()
	, CONNECT_ONE_SHOT)


func stun_impact_fx(pos: Vector3, color: Color, source: Variant = null) -> void:
	if not _tutorial_fx_allowed(source):
		return
	burst(pos + Vector3(0.0, 0.9, 0.0), color, 20, source)
	_activate_ring(Vector3(pos.x, 0.3, pos.z), color, 0.36, Vector3.ONE * 0.45, Vector3.ONE * 2.0, true, 0.9)
	_activate_ring(Vector3(pos.x, 0.34, pos.z), Color(0.85, 1.0, 0.72), 0.3, Vector3.ONE * 0.25, Vector3.ONE * 1.3, true, 0.9)


func root_snare_fx(pos: Vector3, color: Color, source: Variant = null) -> void:
	if not _tutorial_fx_allowed(source):
		return
	burst(pos + Vector3(0.0, 0.35, 0.0), color, 28, source)
	_activate_ring(Vector3(pos.x, 0.28, pos.z), color, 0.65, Vector3.ONE * 0.35, Vector3(2.8, 1.0, 2.8), true, 0.85)
	var activated := 0
	for index in root_spike_pool.size():
		var entry: Dictionary = root_spike_pool[index]
		if bool(entry["busy"]):
			continue
		var angle := TAU * float(activated) / 6.0 + randf_range(-0.12, 0.12)
		var spike_radius := randf_range(0.85, 1.45)
		var spike_position := Vector3(pos.x + cos(angle) * spike_radius, 0.0, pos.z + sin(angle) * spike_radius)
		var spike_height := randf_range(0.8, 1.45)
		var spike := entry["node"] as MeshInstance3D
		var material := entry["material"] as StandardMaterial3D
		material.albedo_color = color
		material.emission = color.darkened(0.2)
		material.emission_energy_multiplier = 1.4
		spike.visible = true
		spike.scale = Vector3(1.0, 0.01, 1.0)
		spike.rotation.y = angle
		spike.global_position = spike_position
		entry["busy"] = true
		entry["elapsed"] = 0.0
		entry["duration"] = 0.95
		entry["position"] = spike_position
		entry["height"] = spike_height
		entry["color"] = color
		root_spike_pool[index] = entry
		activated += 1
		if activated >= 6:
			break


var number_label_pool: Array[Label3D] = []


func _acquire_number_label() -> Label3D:
	while not number_label_pool.is_empty():
		var node = number_label_pool.pop_back()
		if node != null and is_instance_valid(node):
			node.visible = true
			node.modulate.a = 1.0
			node.scale = Vector3.ONE
			return node
	var label := Label3D.new()
	label.font = UI_FONT
	label.pixel_size = 0.008
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.outline_size = 12
	add_child(label)
	return label


func _release_number_label(label: Label3D) -> void:
	if not is_instance_valid(label):
		return
	label.visible = false
	label.modulate.a = 1.0
	label.scale = Vector3.ONE
	if number_label_pool.size() < 32:
		number_label_pool.append(label)
	else:
		label.queue_free()


func damage_number(pos: Vector3, amount: float, team: int, is_shell := false, is_crit := false) -> void:
	var profiler_start := Time.get_ticks_usec() if CombatProfiler.enabled else 0
	var label := _acquire_number_label()
	label.text = str(int(round(amount)))
	# Damage the local player deals to enemies is the number the player is
	# actually reading mid-fight: large, warm gold, thrown high and held longer.
	# Incoming damage is small and red so the two never get confused.
	var outgoing := player != null and is_instance_valid(player) and team != player.team
	var rise := 1.1
	var duration := 0.7
	if is_shell:
		label.font_size = 76 if is_crit else 64
		label.modulate = Color(0.85, 0.9, 1.0)
	elif outgoing:
		label.font_size = DAMAGE_NUMBER_OUT_CRIT_SIZE if is_crit else DAMAGE_NUMBER_OUT_SIZE
		label.modulate = Color(1.0, 0.72, 0.26) if is_crit else Color(1.0, 0.85, 0.34)
		rise = 2.1
		duration = 1.05
	elif is_crit:
		label.font_size = DAMAGE_NUMBER_IN_CRIT_SIZE
		label.modulate = Color(1.0, 0.3, 0.26)
		rise = 1.0
		duration = 0.62
	else:
		label.font_size = DAMAGE_NUMBER_IN_SIZE
		label.modulate = Color(1.0, 0.42, 0.36)
		rise = 0.85
		duration = 0.55
	label.outline_modulate = Color(0.05, 0.03, 0.08, 0.9)
	label.global_position = pos + Vector3(randf_range(-0.3, 0.3), 0.0, randf_range(-0.3, 0.3))
	var target := label.global_position + Vector3(0.0, rise, 0.0)
	# Animated by _update_number_labels: one array entry instead of a Tween per
	# number. Dense fights spawn dozens of numbers per second.
	label.scale = Vector3.ONE * (1.18 if outgoing else 1.0)
	_animate_number_label(label, target, duration, 0.45 if outgoing else 0.0, outgoing)
	if CombatProfiler.enabled:
		CombatProfiler.mark("number", "%.0f crit=%s %.1fms" % [amount, str(is_crit), (Time.get_ticks_usec() - profiler_start) / 1000.0])


func heal_number(pos: Vector3, amount: float) -> void:
	var label := _acquire_number_label()
	label.text = "+" + str(int(round(amount)))
	label.font_size = 56
	label.modulate = Color(0.6, 1.0, 0.7)
	label.outline_modulate = Color(0.03, 0.08, 0.05, 0.9)
	label.global_position = pos
	_animate_number_label(label, pos + Vector3(0.0, 1.0, 0.0), 0.7, 0.0, false)


func shake(amount: float) -> void:
	shake_amount = maxf(shake_amount, amount)


func _setup_network_play() -> void:
	if remote_root == null:
		remote_root = Node3D.new()
		remote_root.name = "RemotePlayers"
		add_child(remote_root)
	if not NetworkManager.remote_player_joined.is_connected(_on_remote_player_joined):
		NetworkManager.remote_player_joined.connect(_on_remote_player_joined)
	if not NetworkManager.remote_player_state.is_connected(_on_remote_player_state):
		NetworkManager.remote_player_state.connect(_on_remote_player_state)
	if not NetworkManager.remote_buff_updated.is_connected(_on_remote_buff_updated):
		NetworkManager.remote_buff_updated.connect(_on_remote_buff_updated)
	if not NetworkManager.remote_crit_updated.is_connected(_on_remote_crit_updated):
		NetworkManager.remote_crit_updated.connect(_on_remote_crit_updated)
	if not NetworkManager.remote_player_left.is_connected(_on_remote_player_left):
		NetworkManager.remote_player_left.connect(_on_remote_player_left)
	if not NetworkManager.remote_attack_received.is_connected(_on_remote_attack_received):
		NetworkManager.remote_attack_received.connect(_on_remote_attack_received)
	if not NetworkManager.remote_damage_received.is_connected(_on_remote_damage_received):
		NetworkManager.remote_damage_received.connect(_on_remote_damage_received)
	if not NetworkManager.remote_death_received.is_connected(_on_remote_death_received):
		NetworkManager.remote_death_received.connect(_on_remote_death_received)
	if not NetworkManager.remote_respawn_received.is_connected(_on_remote_respawn_received):
		NetworkManager.remote_respawn_received.connect(_on_remote_respawn_received)
	if not NetworkManager.remote_heal_received.is_connected(_on_remote_heal_received):
		NetworkManager.remote_heal_received.connect(_on_remote_heal_received)
	if not NetworkManager.remote_blessing_received.is_connected(_on_remote_blessing_received):
		NetworkManager.remote_blessing_received.connect(_on_remote_blessing_received)
	if not NetworkManager.remote_stats_updated.is_connected(_on_remote_stats_updated):
		NetworkManager.remote_stats_updated.connect(_on_remote_stats_updated)
	if not NetworkManager.bot_state_updated.is_connected(_on_bot_state_updated):
		NetworkManager.bot_state_updated.connect(_on_bot_state_updated)
	if not NetworkManager.shell_state_received.is_connected(_on_shell_state_received):
		NetworkManager.shell_state_received.connect(_on_shell_state_received)
	if not NetworkManager.shell_damage_received.is_connected(_on_shell_damage_received):
		NetworkManager.shell_damage_received.connect(_on_shell_damage_received)
	if not NetworkManager.crystal_state_received.is_connected(_on_crystal_state_received):
		NetworkManager.crystal_state_received.connect(_on_crystal_state_received)
	if not NetworkManager.bot_roster_received.is_connected(_on_bot_roster_received):
		NetworkManager.bot_roster_received.connect(_on_bot_roster_received)
	if not NetworkManager.player_takeover_received.is_connected(_on_player_takeover):
		NetworkManager.player_takeover_received.connect(_on_player_takeover)
	if not NetworkManager.host_changed.is_connected(_on_network_host_changed):
		NetworkManager.host_changed.connect(_on_network_host_changed)
	if not NetworkManager.gold_updated.is_connected(_on_gold_updated):
		NetworkManager.gold_updated.connect(_on_gold_updated)
	if not NetworkManager.shop_purchase_received.is_connected(_on_shop_purchase_received):
		NetworkManager.shop_purchase_received.connect(_on_shop_purchase_received)
	if NetworkManager.has_signal("attack_denied_sourced"):
		# The sourced form carries the server's source_id, so a refusal of
		# somebody else's cast (a host bot) can stay silent. Only this one is
		# connected: subscribing to the unsourced signal too would raise the
		# popup for every foreign intent before the sourced copy is seen.
		if not NetworkManager.attack_denied_sourced.is_connected(_on_attack_denied):
			NetworkManager.attack_denied_sourced.connect(_on_attack_denied)
	elif not NetworkManager.attack_denied.is_connected(_on_attack_denied):
		# Older NetworkManager: no source_id, every refusal counts as ours.
		NetworkManager.attack_denied.connect(_on_attack_denied)
	if not NetworkManager.sync_received.is_connected(_on_network_sync):
		NetworkManager.sync_received.connect(_on_network_sync)
	if not NetworkManager.match_time_sync.is_connected(_on_match_time_sync):
		NetworkManager.match_time_sync.connect(_on_match_time_sync)
	if not NetworkManager.match_score_updated.is_connected(_on_match_score_updated):
		NetworkManager.match_score_updated.connect(_on_match_score_updated)
	if not NetworkManager.match_event_received.is_connected(_on_match_event_received):
		NetworkManager.match_event_received.connect(_on_match_event_received)
	if not NetworkManager.coin_state_received.is_connected(_on_coin_state_received):
		NetworkManager.coin_state_received.connect(_on_coin_state_received)
	if not NetworkManager.match_finished.is_connected(_on_network_match_finished):
		NetworkManager.match_finished.connect(_on_network_match_finished)
	if not NetworkManager.disconnected.is_connected(_on_network_disconnected):
		NetworkManager.disconnected.connect(_on_network_disconnected)
	if not NetworkManager.match_resumed.is_connected(_on_network_match_resumed):
		NetworkManager.match_resumed.connect(_on_network_match_resumed)
	if not NetworkManager.match_resume_failed.is_connected(_on_network_match_resume_failed):
		NetworkManager.match_resume_failed.connect(_on_network_match_resume_failed)
	if player != null and is_instance_valid(player):
		NetworkManager.register_local_player(player)
		NetworkManager.send_stats(player.max_health, player.health, player.attack_damage)
	# A guest builds one RemotePlayer per roster entry right below. Its first
	# draw links the body/gear/tag/shadow programs; on the web Compatibility
	# renderer that was the 6-puppet freeze in the first seconds of the match.
	# Draw every skin a roster can show once (hidden) before those bodies exist,
	# so their first real draw reuses the linked programs. The local hero is
	# already registered above, so the server handshake is not delayed by it.
	# The battle loading card already drew the same bodies (with their combat
	# clips) before client_ready, so its pass is not repeated here.
	if state != "live" and not _remote_warm_done and not _card_warmed:
		# Web/mobile Compatibility is where a first draw links a program for
		# seconds; on desktop the pass still runs, inside start_match's warm.
		if DeviceProfile.mobile_ui or OS.has_feature("web"):
			await _warm_remote_bodies()
	var snapshot := NetworkManager.get_remote_snapshot()
	for player_id in snapshot.keys():
		_on_remote_player_joined(int(player_id), snapshot[player_id])
	if not NetworkManager.is_server_connected() and not NetworkManager.is_connecting():
		announce("Сетевой сервер недоступен — игра с ботами", Color(1.0, 0.72, 0.4), 3.0)


func _on_remote_player_joined(player_id: int, info: Dictionary) -> void:
	if debug_hb:
		debug_phase = "remote_join:%d" % player_id
	if not network_play or remote_root == null:
		return
	if player_id == 0:
		# No id, no body. A zero/absent roster id used to create
		# "RemotePlayer_0" with the invented nickname "Игрок 0" (warrior).
		# Negative ids are server bots and stay valid.
		print("[NET] remote join without id ignored name='%s'" % String(info.get("name", "")))
		return
	if player_id == NetworkManager.local_peer_id:
		return
	# While the real-world skin warm is still drawing its puppets, a body built
	# here would link its programs in the middle of that pass anyway. Hold it for
	# a moment and build it right after the warm (the newest snapshot wins, so a
	# held body still appears at its live position). Bounded by the warm itself.
	if _remote_warm_running and not _remote_warm_done:
		_remote_pending[player_id] = info
		return
	if remote_players.has(player_id):
		var existing = remote_players[player_id]
		if existing != null and is_instance_valid(existing):
			# The roster packet can arrive after a state packet built the body:
			# apply the nickname AND the class (the body is rebuilt if the class
			# changed), not just the name.
			if existing.has_method("apply_identity"):
				existing.apply_identity(info)
			else:
				existing.update_info(info)
			if info.has("alive") and not bool(info.get("alive", true)):
				existing.apply_network_death()
			if bool(info.get("has_state", false)):
				var existing_position: Vector3 = info.get("position", existing.global_position)
				existing.apply_state(existing_position, float(info.get("rotation", 0.0)))
		return
	var remote = REMOTE_PLAYER_SCRIPT.new()
	if remote == null:
		return
	remote.name = "RemotePlayer_%d" % player_id
	remote_root.add_child(remote)
	remote.game = self
	remote.setup(player_id, info)
	remote_players[player_id] = remote


func _on_remote_player_state(player_id: int, position: Vector3, rotation_y: float, animation := "") -> void:
	if debug_hb:
		debug_phase = "remote_state:%d" % player_id
	if not network_play or player_id <= 0:
		return
	var remote = remote_players.get(player_id)
	if remote == null or not is_instance_valid(remote):
		# The match scene did not see the join (it was still loading). Build the
		# body from the identity NetworkManager already synced: class -1 means
		# "not received yet" and shows a neutral placeholder, never a warrior.
		var known: Dictionary = NetworkManager.get_remote_info(player_id)
		_on_remote_player_joined(player_id, {
			"id": player_id,
			"name": String(known.get("name", "")),
			"name_known": bool(known.get("name_known", false)),
			"class": int(known.get("class", -1)),
			"class_known": bool(known.get("class_known", false)),
			"team": int(known.get("team", 0)),
			"bot": bool(known.get("bot", false)),
			"skin_id": int(known.get("skin_id", 0)),
			"dark_skin_id": int(known.get("dark_skin_id", 0)),
			"weapon_id": int(known.get("weapon_id", 0)),
			"shield_id": int(known.get("shield_id", 0)),
			"has_state": true,
			"position": position,
			"rotation": rotation_y,
		})
	else:
		remote.apply_state(position, rotation_y, animation)


## Remaining Golden Blessing from the server's state packet: repairs a lost
## `blessing` packet and covers a client that joined after the cast. Repeating
## it every 12 Hz is safe (the puppet only extends its timer/rune).
func _on_remote_buff_updated(player_id: int, remaining: float) -> void:
	if not network_play or remaining <= 0.0:
		return
	var remote = remote_players.get(player_id)
	if remote != null and is_instance_valid(remote) and remote.has_method("apply_blessing_until"):
		remote.call("apply_blessing_until", remaining)


## Remaining crit buff/channel from the state packet: keeps the puppet's ground
## ring visible while the owner has it (warrior Жажда крови, huntress 100% Крит).
func _on_remote_crit_updated(player_id: int, remaining: float) -> void:
	if not network_play or remaining <= 0.0:
		return
	var remote = remote_players.get(player_id)
	if remote != null and is_instance_valid(remote) and remote.has_method("apply_crit_buff_until"):
		remote.call("apply_crit_buff_until", remaining)


func _on_remote_player_left(player_id: int) -> void:
	var remote = remote_players.get(player_id)
	if remote != null and is_instance_valid(remote):
		remote.queue_free()
	remote_players.erase(player_id)


func _on_remote_attack_received(player_id: int, attack_type: String, _target_id: int) -> void:
	var remote = remote_players.get(player_id)
	if remote != null and is_instance_valid(remote):
		# The attack packet carries the caster's own pose at the moment of the
		# cast, which is fresher than the 12 Hz state snapshot (Shadow Dash moves
		# the caster 8 m instantly). Only the interpolation target is set, so the
		# puppet never pops.
		if int(NetworkManager.last_attack_source_id) == player_id and Time.get_ticks_msec() - int(NetworkManager.last_attack_msec) < 800:
			remote.call("apply_cast_pose", NetworkManager.last_attack_position, float(NetworkManager.last_attack_rotation))
		remote.play_attack(attack_type)


func _on_remote_damage_received(source_id: int, target_id: int, amount: float, skill: String, crit := false, stun := 0.0) -> void:
	if shell_audit and skill.to_lower() == "ult_lightning_storm":
		print("[DMG-AUDIT] source=%d target=%d amount=%.1f skill=%s" % [source_id, target_id, amount, skill])
	if CombatProfiler.enabled:
		print("[DMG] source=%d target=%d amount=%.0f skill=%s" % [source_id, target_id, amount, skill])
	var show_number := source_id == NetworkManager.local_peer_id or target_id == NetworkManager.local_peer_id
	if source_id < 0:
		var source_bot = remote_players.get(source_id)
		if source_bot != null and is_instance_valid(source_bot):
			# Damage echo: a named skill was already sounded by its attack
			# packet, so only an unheard basic swing may play here.
			source_bot.play_attack(skill, true)
	var target_team := -1
	var target_name := ""
	var killed := false
	var target_node: Node3D = null
	var target_bot = network_bots.get(target_id)
	if target_bot != null and is_instance_valid(target_bot):
		killed = target_bot.apply_network_damage(amount, show_number, crit)
		target_team = int(target_bot.team)
		target_name = String(target_bot.display_name)
		target_node = target_bot as Node3D
	elif target_id == NetworkManager.local_peer_id:
		if player != null and is_instance_valid(player):
			killed = player.apply_network_damage(amount, show_number, crit)
			target_team = int(player.team)
			target_name = String(player.display_name)
			target_node = player
	else:
		var remote = remote_players.get(target_id)
		if remote != null and is_instance_valid(remote):
			killed = remote.apply_network_damage(amount, show_number, crit)
			target_team = int(remote.team)
			target_name = String(remote.display_name)
			target_node = remote as Node3D
	# Stun is server-confirmed. Only the target's own client applies it to the
	# local hero; the host also applies it to its simulated bots.
	if stun > 0.0:
		if target_id == NetworkManager.local_peer_id:
			if player != null and is_instance_valid(player):
				player.stun(stun)
		elif network_bots.has(target_id):
			var stunned_bot = network_bots[target_id]
			if stunned_bot != null and is_instance_valid(stunned_bot):
				stunned_bot.stun(stun)
	# The attacker's client already played the impact VFX synchronously; this
	# echo is what lets the victim (and every observer) see the hit.
	_victim_hit_fx(source_id, target_node, skill, stun, amount)
	_net_hit_sfx(source_id, target_id, skill, amount)
	# Damage stats come from the confirmed hit; kills are credited once from
	# the server death packet (protocol 4), or from this hit on protocol 3.
	# Credit every participant, not only damage against the local player's
	# team: enemies attacking the host's bots also need stats on the results
	# screen.
	if source_id == NetworkManager.local_peer_id:
		if player != null and is_instance_valid(player) and target_team != int(player.team):
			player.match_damage_dealt += maxf(amount, 0.0)
			p_damage += maxf(amount, 0.0)
	elif source_id > 0 and remote_players.has(source_id):
		var source_remote = remote_players[source_id]
		if source_remote != null and is_instance_valid(source_remote) and target_team != int(source_remote.team):
			source_remote.match_damage_dealt += maxf(amount, 0.0)
			# Damage echo, not the cast: the attack packet already sounded the
			# skill, and the storm repeats the name on every tick.
			source_remote.play_attack(skill, true)
	elif source_id < 0:
		var source_bot = _network_combatant(source_id)
		if source_bot != null and is_instance_valid(source_bot) and int(source_bot.get("team")) != target_team:
			source_bot.match_damage_dealt += maxf(amount, 0.0)
	if killed and NetworkManager.server_protocol < 4:
		_credit_network_kill(source_id, target_name, target_team)


## True hit sound for every observer of a server-confirmed damage packet. In
## network play the owner never applied damage locally (the intent returned
## before HeroUnit._play_class_hit_sfx), so this is the only impact sound — it
## plays exactly once per client and never doubles the owner's swing.
func _net_hit_sfx(source_id: int, target_id: int, skill: String, amount: float) -> void:
	var now := Time.get_ticks_msec()
	var key := "%d|%d|%.1f|%s" % [source_id, target_id, maxf(amount, 0.0), skill]
	if now - int(_net_hit_sfx_guard.get(key, -100000)) < 120:
		return
	if _net_hit_sfx_guard.size() >= 96:
		_net_hit_sfx_guard.clear()
	_net_hit_sfx_guard[key] = now
	var hero_class := -1
	var source_node := _node_for_network_id(source_id)
	if source_node != null and is_instance_valid(source_node):
		hero_class = int(source_node.get("hero_class"))
	play_net_sfx(
		_impact_sfx_key(hero_class),
		_impact_sfx_volume(hero_class),
		source_id, target_id, "hit"
	)


## Cheap hit read for the player who was hit. One pooled 10-particle burst
## (same scene as the attacker's spark, no new node, no OmniLight) plus a short
## ground ring when the server also confirmed a stun. Skipped on the client that
## already played its own impact VFX, so a hit never renders twice at the source.
func _victim_hit_fx(source_id: int, target_node: Node3D, skill: String, stun: float, amount: float) -> void:
	if debug_hb:
		debug_phase = "hit_fx:%s" % skill
	if target_node == null or not is_instance_valid(target_node):
		return
	# Source-side duplicate guard: the client that owns the attacker already
	# spawned the impact at the moment of the hit, and the host simulated the
	# bot attack that this packet reports.
	if source_id == NetworkManager.local_peer_id:
		return
	if source_id < 0 and network_host:
		return
	# Event identity: the network layer keys hp by target+tick and never emits
	# two fresh packets for one hit; target + damage + skill is the visible id.
	var now := Time.get_ticks_msec()
	var key := "%d|%.1f|%s" % [target_node.get_instance_id(), maxf(amount, 0.0), skill]
	if now - int(_victim_hit_fx_guard.get(key, -100000)) < 120:
		return
	if _victim_hit_fx_guard.size() >= 64:
		_victim_hit_fx_guard.clear()
	_victim_hit_fx_guard[key] = now
	var color := _hit_fx_color(source_id, skill)
	var pos := target_node.global_position
	burst(pos + Vector3(0.0, 1.0, 0.0), color, 10)
	var skill_key := skill.to_lower()
	if skill_key == "ult_lightning_storm":
		# Every storm tick lands on a victim, so drawing the bolt here makes the
		# mage ultimate visible for everyone it hits, not only on the caster's
		# screen (the cast packet covers just the opening).
		lightning_strike_fx(pos, color)
	elif skill_key == "root":
		root_snare_fx(pos, Color(0.35, 0.92, 0.48))
	elif skill_key == "stun" or skill_key == "stun_shot":
		stun_impact_fx(pos, color)
	if stun > 0.0:
		ring_fx(pos, color, 1.5)


## Skill tint for the victim spark: the source hero's class palette when the
## attacker is known, otherwise a warm default. No extra materials are built.
func _hit_fx_color(source_id: int, skill: String) -> Color:
	var source_node := _node_for_network_id(source_id)
	if source_node != null and is_instance_valid(source_node):
		if source_node is HeroUnit:
			var palette := (source_node as HeroUnit)._vfx_palette()
			return palette.get("primary", Color(1.0, 0.72, 0.3))
		var class_id := clampi(int(source_node.get("hero_class")), 0, 2)
		match class_id:
			0:
				return Color(1.0, 0.78, 0.4)
			1:
				return Color(0.6, 0.95, 1.0)
			_:
				return Color(0.72, 0.95, 0.55)
	var lowered := skill.to_lower()
	if lowered.contains("lightning") or lowered.contains("storm"):
		return Color(0.6, 0.95, 1.0)
	if lowered.contains("stun") or lowered.contains("root"):
		return Color(0.72, 0.95, 0.55)
	return Color(1.0, 0.72, 0.3)


func _credit_network_kill(source_id: int, victim_name: String, victim_team: int) -> void:
	if source_id == NetworkManager.local_peer_id:
		if player != null and is_instance_valid(player) and victim_team != int(player.team):
			p_kills += 1
			player.match_kills += 1
			if NetworkManager.server_protocol < 4:
				award_gold(50)
			else:
				# The server credits the wallet and sends `gold`; only track stats.
				gold_earned_this_match += 50
			announce("Ты убил %s  +50 золота" % victim_name, Color(1.0, 0.85, 0.35), 1.8)
	elif source_id < 0:
		var killer_bot = _network_combatant(source_id)
		if killer_bot != null and is_instance_valid(killer_bot) and victim_team != int(killer_bot.get("team")):
			killer_bot.match_kills += 1
			if network_host and killer_bot is HeroUnit:
				killer_bot.bot_gold += 50
	elif source_id > 0 and remote_players.has(source_id):
		var killer_remote = remote_players[source_id]
		if killer_remote != null and is_instance_valid(killer_remote) and victim_team != int(killer_remote.team):
			killer_remote.match_kills += 1
	if source_id != 0 and hud != null:
		var killer_node := _node_for_network_id(source_id)
		var killer_name := "?"
		var killer_team := -1
		if killer_node != null:
			killer_name = String(killer_node.get("display_name"))
			killer_team = int(killer_node.get("team"))
		hud.call("show_kill_feed", killer_name, victim_name, killer_team, victim_team)


func _on_remote_death_received(player_id: int, source_id: int = 0) -> void:
	var victim_name := ""
	var victim_team := -1
	if player_id == NetworkManager.local_peer_id:
		if player != null and is_instance_valid(player):
			victim_name = String(player.display_name)
			victim_team = int(player.team)
			player.apply_network_sync(0.0, player.max_health, false)
	elif network_bots.has(player_id):
		var bot = network_bots[player_id]
		if bot != null and is_instance_valid(bot):
			victim_name = String(bot.display_name)
			victim_team = int(bot.team)
			bot.apply_network_damage(bot.health, false)
	elif remote_players.has(player_id):
		var remote = remote_players[player_id]
		if remote != null and is_instance_valid(remote):
			victim_name = String(remote.display_name)
			victim_team = int(remote.team)
			remote.apply_network_death()
	if victim_team < 0:
		return
	if NetworkManager.server_protocol >= 4:
		_credit_network_kill(source_id, victim_name, victim_team)


func _on_remote_respawn_received(player_id: int, position: Vector3, rotation_y: float) -> void:
	if player_id == NetworkManager.local_peer_id:
		return
	var remote = remote_players.get(player_id)
	if remote != null and is_instance_valid(remote):
		remote.apply_network_respawn(position, rotation_y)


## The fairy's Golden Blessing is client-simulated, so the caster's client
## sends a `blessing` packet and the server relays it to every other client.
## Each client applies it to the heroes it simulates (its own player and, on
## the host, the bots of that team) plus the RemotePlayer puppets, exactly the
## same team-wide rules bless_team uses locally. No HP state is involved, so
## there is no echo to reconcile.
func _on_remote_blessing_received(source_id: int, team: int, duration: float) -> void:
	if source_id == NetworkManager.local_peer_id:
		return
	bless_team(team, duration)


func _on_remote_heal_received(source_id: int, target_id: int, amount: float) -> void:
	# The healer's own client already applied the heal locally for remote
	# allies (receive_heal), so the echo would double the HP and the +N. Bots
	# and the local player are different: their heal was only sent, never
	# applied locally, so the echo is the only place the HP and +N happen.
	if source_id == NetworkManager.local_peer_id:
		if target_id == NetworkManager.local_peer_id:
			if player != null and is_instance_valid(player):
				player.apply_network_heal(amount)
				NetworkManager.send_stats(player.max_health, player.health, player.attack_damage)
			return
		var local_bot = network_bots.get(target_id)
		if local_bot != null and is_instance_valid(local_bot):
			local_bot.apply_network_heal(amount)
		return
	if target_id == NetworkManager.local_peer_id:
		if player != null and is_instance_valid(player):
			player.apply_network_heal(amount)
			NetworkManager.send_stats(player.max_health, player.health, player.attack_damage)
		return
	var bot = network_bots.get(target_id)
	if bot != null and is_instance_valid(bot):
		bot.apply_network_heal(amount)
		return
	var remote = remote_players.get(target_id)
	if remote != null and is_instance_valid(remote):
		remote.apply_network_heal(amount)


func _on_remote_stats_updated(player_id: int, max_hp: float, hp: float, attack_damage: float) -> void:
	if debug_hb:
		debug_phase = "stats:%d" % player_id
	var remote = remote_players.get(player_id)
	if remote != null and is_instance_valid(remote):
		remote.apply_stats(max_hp, hp, attack_damage)


func _on_bot_state_updated(bot_id: int, info: Dictionary) -> void:
	if debug_hb:
		debug_phase = "bot_state:%d" % bot_id
	if not network_play:
		return
	var buff := maxf(float(info.get("buff", 0.0)), 0.0)
	var crit := maxf(float(info.get("crit", info.get("crit_buff", 0.0))), 0.0)
	if network_host:
		if NetworkManager.server_protocol < 2:
			return
		var bot = network_bots.get(bot_id)
		if bot == null or not is_instance_valid(bot):
			return
		# Repair path for the host too: a lost `blessing` packet used to leave
		# the host's own bots unbuffed. apply_blessing_until only extends.
		if buff > 0.0 and bot.has_method("apply_blessing_until"):
			bot.call("apply_blessing_until", buff)
		if crit > 0.0 and bot.has_method("apply_crit_buff_until"):
			bot.call("apply_crit_buff_until", crit)
		var max_hp := maxf(float(info.get("max_hp", bot.max_health)), 1.0)
		var hp := clampf(float(info.get("hp", bot.health)), 0.0, max_hp)
		var alive := bool(info.get("alive", true))
		bot.max_health = max_hp
		if not alive:
			if bot.network_respawn_grace > 0.0:
				# A snapshot from before the host respawned the bot. The server
				# restores it after the host reports alive; killing it here
				# produced the "respawn and die instantly" loop.
				return
			if not bot.dead:
				bot.apply_network_damage(bot.health, false)
			return
		if bot.dead:
			bot._respawn()
			if hp <= 0.0:
				hp = max_hp
		if hp > bot.health and bot.seconds_since_damage < 0.6:
			# A snapshot created just before the server confirmed our hit can
			# arrive after the damage packet. Hold the confirmed value briefly.
			hp = bot.health
		bot.health = hp
		bot._update_health_display()
		return
	var remote = remote_players.get(bot_id)
	if remote == null or not is_instance_valid(remote):
		_on_remote_player_joined(bot_id, info)
		remote = remote_players.get(bot_id)
	if remote != null and is_instance_valid(remote):
		remote.apply_bot_state(info)
		# Bot buffs travel in the snapshot: the puppet shows the rune even when
		# the one-shot `blessing` packet was lost or the client joined later.
		if buff > 0.0 and remote.has_method("apply_blessing_until"):
			remote.call("apply_blessing_until", buff)
		if crit > 0.0 and remote.has_method("apply_crit_buff_until"):
			remote.call("apply_crit_buff_until", crit)


func _on_shell_state_received(state: Dictionary) -> void:
	if not network_play or NetworkManager.server_protocol < 2 or state.is_empty():
		return
	var state_spawn_id := int(state.get("spawn_id", 0))
	if shell_spawn_id > 0 and state_spawn_id < shell_spawn_id:
		# Packets from the previous shell can arrive right after a new spawn
		# (death echo, despawn echo). A stale "alive=false" without a spawn id
		# (id 0) is the usual cause of "explosion, then the shell is gone".
		return
	if state_spawn_id > 0:
		shell_spawn_id = maxi(shell_spawn_id, state_spawn_id)
	var alive := bool(state.get("alive", false))
	var hp := float(state.get("hp", 0.0))
	var max_hp := maxf(float(state.get("max_hp", 1000.0)), 1.0)
	var x := float(state.get("x", 0.0))
	var y := float(state.get("y", 0.45))
	var z := float(state.get("z", 0.0))
	if shell_audit:
		var echo_phase := String(state.get("phase", "idle"))
		if echo_phase != shell_echo_phase or alive != shell_echo_alive:
			print("[SHELL-ECHO] alive=%s phase=%s local_phase=%s spawn=%d local_spawn=%d" % [
				str(alive), echo_phase, shell_phase, state_spawn_id, shell_spawn_id,
			])
			shell_echo_phase = echo_phase
			shell_echo_alive = alive
	if not network_host:
		# The host owns the 2/4/6/8 schedule and its own shell timer. Taking
		# them from the server echo (a 100 ms old copy of the host's own
		# packet) can flip the phase around a spawn and skip a cycle. Only the
		# server-authoritative HP and alive flag are applied below.
		shell_phase = String(state.get("phase", "idle"))
		shell_timer = float(state.get("timer", 0.0))
	if network_host:
		if shell == null or not is_instance_valid(shell):
			return
		if not alive:
			var was_alive := shell.alive
			shell.alive = false
			shell.visible = false
			shell.health = 0.0
			shell._refresh_health_bar()
			if was_alive and shell_phase == "active":
				# Could be a real death or a refused spawn. Wait for the
				# shell_destroyed event: a real death keeps the fixed
				# 2/4/6/8 schedule, only a refusal retries in 5 s.
				shell_phase = "idle"
				shell_window = SHELL_WINDOW
				shell_hold_timer = 0.5
				shell_death_event_seen = false
				_shell_log("state_dead")
			if shell.has_method("deactivate"):
				shell.deactivate()
			return
		shell.alive = true
		shell.visible = true
		shell.max_health = max_hp
		shell.health = clampf(hp, 0.0, max_hp)
		shell._refresh_health_bar()
		return
	if alive:
		_ensure_remote_shell(Vector3(x, y, z), hp, max_hp)
	elif shell != null and is_instance_valid(shell):
		shell.alive = false
		shell.visible = false
		shell.health = 0.0
		# SkyShell only disables its collision in deactivate(); without this
		# the guest kept an invisible solid cylinder in the arena centre.
		if shell.has_method("deactivate"):
			shell.deactivate()
		else:
			shell.collision_layer = 0
			shell.collision_mask = 0
		shell._refresh_health_bar()


func _ensure_remote_shell(pos: Vector3, hp: float, max_hp: float) -> void:
	if shell == null or not is_instance_valid(shell):
		var s := SkyShell.new()
		s.name = "RemoteShell"
		add_child(s)
		s.setup(self)
		s.activate(self, pos)
		s.set_physics_process(false)
		shell = s
	elif not shell.alive:
		# deactivate() disabled the collision shape; a new cycle must restore
		# it or the guest walks through the shell.
		shell.activate(self, pos)
		shell.set_physics_process(false)
	shell.alive = true
	shell.visible = true
	shell.max_health = max_hp
	shell.health = clampf(hp, 0.0, max_hp)
	shell.global_position = pos
	shell.set_physics_process(false)
	shell._refresh_health_bar()


func _on_shell_destroyed_network(team: int = -1, source_id: int = 0, spawn_id: int = 0) -> void:
	if state != "live" or NetworkManager.server_protocol < 2:
		return
	if spawn_id > 0 and shell_spawn_id > 0 and spawn_id < shell_spawn_id:
		# A late "destroyed" from the previous shell must not kill the new one.
		return
	if spawn_id > 0:
		shell_spawn_id = maxi(shell_spawn_id, spawn_id)
	# The server owns the shell kill and reports who landed it.
	if not tutorial_mode and player != null and is_instance_valid(player) and team == player.team:
		if NetworkManager.server_protocol < 4:
			award_gold(100)
		else:
			gold_earned_this_match += 100
	if source_id != 0 and source_id == NetworkManager.local_peer_id:
		p_shells_destroyed += 1
		if player != null and is_instance_valid(player):
			player.match_shells += 1
	elif source_id < 0 and network_host:
		var killer_bot = network_bots.get(source_id)
		if killer_bot != null and is_instance_valid(killer_bot):
			killer_bot.bot_gold += 100
			killer_bot.match_shells += 1
	elif source_id > 0 and remote_players.has(source_id):
		var killer_remote = remote_players[source_id]
		if killer_remote != null and is_instance_valid(killer_remote):
			killer_remote.match_shells += 1
	if shell != null and is_instance_valid(shell):
		# The server event is the only "destroyed" signal; a normal despawn
		# only hides the shell and must not create a crystal.
		on_shell_died(shell, null)
	shell_death_event_seen = true
	shell_hold_timer = 0.0
	shell_phase = "idle"
	shell_timer = SHELL_SPAWN_INTERVAL
	shell_window = SHELL_WINDOW
	_shell_log("event_destroyed")


func _on_shell_damage_received(amount: float, source_id: int) -> void:
	if NetworkManager.server_protocol < 2 or amount <= 0.0:
		return
	# The server broadcasts every accepted shell hit to the whole room, so
	# every client can play the same impact (network mode never applies shell
	# damage locally: SkyShell.take_damage returns after the intent).
	play_net_sfx("shell_hit", -4.0, source_id, 0, "shell_hit")
	if source_id != NetworkManager.local_peer_id:
		return
	if shell_audit:
		print("[SHELL-AUDIT] damage amount=%.0f source=%d" % [amount, source_id])
	if shell != null and is_instance_valid(shell):
		damage_number(shell.global_position + Vector3(0.0, 3.4, 0.0), amount, 1, true)


func _on_gold_updated(amount: int) -> void:
	if not network_play:
		return
	gold = maxi(0, amount)
	if hud != null:
		hud.update_gold()
		if shop_open:
			hud.update_shop()


func _on_shop_purchase_received(item_id: String, ok: bool, server_gold: int) -> void:
	if not network_play:
		return
	shop_pending_item = ""
	shop_pending_timer = 0.0
	gold = maxi(0, server_gold)
	if ok and player != null and is_instance_valid(player) and not item_id in purchased_shop_items:
		if player.apply_shop_item(item_id):
			for item in SHOP_ITEMS:
				if String(item["id"]) == item_id:
					player.match_gold_spent += int(item["price"])
					break
			purchased_shop_items.append(item_id)
			play_sfx("shop_purchase", -7.0)
		else:
			announce("Предмет недоступен", Color(1.0, 0.62, 0.4), 1.8)
	elif not ok:
		announce("Покупка не подтверждена: недостаточно золота", Color(1.0, 0.62, 0.4), 1.8)
	if hud != null:
		hud.update_gold()
		hud.update_shop()


func _on_network_host_changed(new_host_id: int) -> void:
	var handler_started := Time.get_ticks_usec()
	_migrate_trace.clear()
	network_host = NetworkManager.is_host
	print("[NET] host changed -> ", new_host_id, " local_host=", network_host)
	_migrate_log("signal.received host=%d local=%s" % [new_host_id, str(network_host)], handler_started)
	_handle_coin_host_change(network_host)
	if network_host:
		if state == "live":
			# Cheap by design: dropping the guest copy of the shell and moving
			# its schedule is a queue_free plus arithmetic. Everything that
			# builds nodes (bots) is deferred to _run_host_migration().
			var shell_started := Time.get_ticks_usec()
			_reset_shell_for_new_host()
			_migrate_log("shell.reset", shell_started)
		_run_host_migration()
	else:
		# The role moved away from this client (it was backgrounded or its
		# socket came back). Its local AI bodies must stop being simulated and
		# must not sit next to the new host's puppets with the same ids: the
		# server already rebroadcasts bot_states, so drop the local set and let
		# the remote copies appear. Without this the returned old host showed
		# two bodies per bot (local=3, remote=3, duplicates=3).
		_drop_local_bots_for_demotion()
	_migrate_log("handler.total", handler_started)


## A host change swaps coin ownership. A new host adopts the coins it already
## displays (their ids stay unique by continuing after the highest one); a
## former host drops its local list and waits for the new host's snapshot, so
## the room never renders two lists at once.
func _handle_coin_host_change(became_host: bool) -> void:
	if not _coin_sync_enabled():
		return
	coin_sync_fallback = false
	coin_sync_wait = 0.0
	coin_sync_timer = 0.0
	if became_host:
		var max_id := 0
		for coin in gold_coins:
			if coin != null and is_instance_valid(coin):
				max_id = maxi(max_id, int(coin.get_meta("coin_id", 0)))
		for coin_id in remote_coin_nodes.keys():
			max_id = maxi(max_id, int(coin_id))
		next_coin_id = max_id + 1
		remote_coin_nodes.clear()
		remote_coin_targets.clear()
		coin_pick_log.clear()
		_coin_pick_seq = 0
		_coin_state_sent = 0
		_coin_state_rx_logged = 0
		if _coin_log:
			print("[COIN] adopted host coins n=%d next_id=%d" % [gold_coins.size(), next_coin_id])
	else:
		for coin in gold_coins:
			if coin != null and is_instance_valid(coin):
				_release_gold_coin(coin)
		gold_coins.clear()
		remote_coin_nodes.clear()
		remote_coin_targets.clear()
		coin_sync_ever = false
		_coin_state_rx_logged = 0
		if _coin_log:
			print("[COIN] dropped host coins, waiting for the new host")


## Demotion half of a host migration. The bots this client used to simulate are
## owned by the new host now; keeping the local AI bodies alive next to the
## replicated puppets is the "old host returns with duplicate bots" tail. Drop
## them and the pending adoption queue, and clear the host registry so
## _send_bot_states cannot relay them either. Every list is cleaned BEFORE
## queue_free(): the node stays valid until the end of the frame and any scan
## that walks `heroes` in between (enemies_of in the AI target pick) crashed on
## it with "Invalid access ... 'team' on a base object of type 'previously
## freed'".
func _drop_local_bots_for_demotion() -> void:
	if not network_play or state != "live":
		return
	var dropped := 0
	for bot_id in network_bots.keys():
		var bot = network_bots.get(bot_id)
		if bot != null and is_instance_valid(bot):
			_retire_local_bot(bot)
			dropped += 1
		_bot_heartbeat_positions.erase(int(bot_id))
	network_bots.clear()
	NetworkManager.clear_bots()
	_bot_spawn_order.clear()
	_bot_spawn_pending.clear()
	_prune_freed_heroes()
	if dropped > 0:
		print("[MIGRATE] demoted, local bots dropped=%d" % dropped)


## Removes one locally simulated bot from every list that can be walked later
## and only then frees the node. A freed body left in `heroes` is the crash
## above; the spawn adoption queues and the heartbeat map must not keep the id
## either, or the next migration re-spawns a ghost.
func _retire_local_bot(bot: HeroUnit) -> void:
	if bot == null or not is_instance_valid(bot):
		return
	var bot_id := int(bot.network_id)
	# The body may be carrying the shard right now. Do not leave a vanished
	# carrier bound: after the role move the server owns the shard and the next
	# crystal_state rebinds it.
	if carrier == bot or crystal_carrier_node == bot:
		_clear_network_carrier()
		if is_instance_valid(bot):
			bot.carrying = false
	heroes.erase(bot)
	tutorial_bots.erase(bot)
	network_bots.erase(bot_id)
	_bot_spawn_order.erase(bot_id)
	_bot_spawn_pending.erase(bot_id)
	_bot_heartbeat_positions.erase(bot_id)
	for other in network_bots.values():
		if other != null and is_instance_valid(other):
			var target: Variant = other.get("ai_attack_target")
			if target == bot or target == null or not is_instance_valid(target):
				other.set("ai_attack_target", null)
	NetworkManager.unregister_bot(bot)
	bot.queue_free()


## Drops `heroes` entries whose node is already freed or waiting for the end of
## the frame. Cheap sweep, called at the migration boundaries so older leaks
## (a late-human takeover) cannot crash a radius or target scan.
func _prune_freed_heroes() -> void:
	for index in range(heroes.size() - 1, -1, -1):
		if not is_live_hero(heroes[index]):
			heroes.remove_at(index)


# We inherited the shell simulation: drop the guest copy and wait for the next
# fixed 2/4/6/8 boundary instead of restarting a 5 s cycle.
#
# The old code set `shell_last_boundary = boundary_index - 1` while the 45 s
# shell window was still open, so the late-load branch in _update_match spawned
# a shell on the very next frame. After a host change that produced a second
# full-HP shell 1-2 s after the previous one was killed (or reset a damaged
# live one to full HP), i.e. "the shell died and is full again, kill it twice".
# The server resets the spawn id on every host change, so the new spawn was
# always accepted. A new host now waits for the next boundary, as documented.
func _reset_shell_for_new_host() -> void:
	if shell != null and is_instance_valid(shell):
		shell.queue_free()
	shell = null
	shell_phase = "idle"
	shell_timer = 0.0
	shell_window = SHELL_WINDOW
	var wait_for_shell := 5.0
	if not sudden_death:
		var elapsed := maxf(0.0, float(MATCH_LENGTH) - match_time)
		var boundary_index := floori(elapsed / float(SHELL_SPAWN_INTERVAL))
		shell_last_boundary = boundary_index
		var next_boundary := ceilf(maxf(elapsed, 0.001) / float(SHELL_SPAWN_INTERVAL)) * float(SHELL_SPAWN_INTERVAL)
		wait_for_shell = maxf(0.0, next_boundary - elapsed)
	else:
		shell_last_boundary = floori(maxf(0.0, float(MATCH_LENGTH) - match_time) / float(SHELL_SPAWN_INTERVAL))
	shell_cycle_timer = wait_for_shell
	shell_timer = wait_for_shell
	shell_hold_timer = 0.0
	shell_death_event_seen = false
	_shell_log("host_changed")


## Phased part of the migration. Nothing here rebuilds the scene, the arena, the
## navmesh or a bot that already exists: it only re-owns what the server handed
## over. Each phase is separated by a frame so the renderer can present.
func _run_host_migration() -> void:
	_migrate_serial += 1
	var serial := _migrate_serial
	_migration_active = true
	var migration_started := Time.get_ticks_usec()
	var frame_started := Time.get_ticks_usec()
	await get_tree().process_frame
	_migrate_log("frame.yield", frame_started)
	if serial != _migrate_serial:
		_migration_active = false
		return
	# A roster that arrived with host_changed (server sends it right after) is
	# adopted here; the drain builds one hero model per frame. When the drop
	# came with a grace window there is NO roster - the server only moves the
	# role - so the known bots are adopted from this client's own state.
	var adopt_started := Time.get_ticks_usec()
	_queue_known_bots_for_adoption()
	await _await_bot_drain()
	_migrate_log("total.bots.adopt", adopt_started)
	_migration_active = false
	if serial != _migrate_serial:
		return
	# A promoted host keeps its own hero: re-apply the side rule in case the
	# resume/team assignment landed while the bots were being adopted.
	if player != null and is_instance_valid(player):
		player.refresh_side_skin()
	_migrate_log("total.migration bots=%d" % network_bots.size(), migration_started)


func _migrate_log(step: String, started_usec: int) -> int:
	var usec := Time.get_ticks_usec() - started_usec
	_migrate_trace.append({"step": step, "usec": usec})
	var overshoot := ""
	if usec >= MIGRATE_FRAME_BUDGET_USEC and not step.begins_with("total.") and not step.begins_with("frame."):
		# One synchronous step is above the ~8 ms per-frame budget. A hero
		# model is allowed to be (it cannot be split), anything else is a bug.
		overshoot = " OVER_BUDGET"
	print("[MIGRATE] step=%s ms=%.1f%s" % [step, float(usec) / 1000.0, overshoot])
	return usec


# The roster is a queue, not a loop: the list is only collected here, the
# heroes are built one per frame by _drain_bot_spawn_queue().
func _queue_bot_spawn(info: Dictionary) -> void:
	var bot_id := int(info.get("id", 0))
	if bot_id >= 0:
		return
	if network_bots.has(bot_id):
		var existing = network_bots[bot_id]
		if existing != null and is_instance_valid(existing):
			return
	if _bot_spawn_pending.has(bot_id):
		# A second roster during the drain refreshes the snapshot instead of
		# queuing the same hero twice.
		_bot_spawn_pending[bot_id] = info
		return
	_bot_spawn_pending[bot_id] = info
	_bot_spawn_order.append(bot_id)


## Bug fix (2026-12-01, "after one player drops, bots freeze for everyone"):
## when a dropped host's grace moves the role, the server sends host_changed
## alone - no bot_roster until the grace expires (up to 60 s). The old host
## was the only bot simulator, so for that whole window nobody moved the bots
## and every client watched them stand. The new host builds the adoption from
## what it already has: the match_start roster (id/class/team/slot), overlaid
## with the live puppet copy of each bot (position/rotation/HP) it was
## receiving at 12 Hz - including replacement bots that joined mid-match via
## bot_roster and never appear in the frozen match_start array. The drain then
## turns puppets into real AI bots one per frame, and _send_bot_states resumes
## from this host; a later bot_roster only adds the replacement for the
## dropped player's slot.
func _queue_known_bots_for_adoption() -> void:
	if debug_hb:
		debug_phase = "adopt_queue"
	if not network_host or not network_play:
		return
	_ensure_bot_skin_plan()
	var known: Dictionary = {}
	for entry in network_match_players:
		if entry is Dictionary and bool(entry.get("bot", false)):
			var bot_id := int(entry.get("id", 0))
			if bot_id < 0:
				known[bot_id] = (entry as Dictionary).duplicate(true)
	# Mid-match replacement bots live only in remote_players; the match_start
	# array never grows after the fight begins.
	for bot_id in remote_players.keys():
		var remote = remote_players.get(bot_id)
		if remote == null or not is_instance_valid(remote):
			continue
		if not bool(remote.get("is_bot")) and int(bot_id) >= 0:
			continue
		var puppet_info: Dictionary = known.get(int(bot_id), {})
		if puppet_info.is_empty():
			puppet_info = {"id": int(bot_id), "bot": true}
		puppet_info = puppet_info.duplicate(true)
		puppet_info["name"] = String(remote.get("display_name"))
		# Bots always arrive with a class; clamp so a missing one can never index
		# HeroUnit.CLASS_DATA with -1. Identity of human remotes is validated
		# separately and never reaches this adoption path.
		puppet_info["class"] = clampi(int(remote.get("hero_class")), 0, 2)
		puppet_info["team"] = int(remote.get("team"))
		var target_position: Vector3 = remote.get("target_position")
		puppet_info["x"] = target_position.x
		puppet_info["y"] = maxf(target_position.y, 0.76)
		puppet_info["z"] = target_position.z
		puppet_info["rotation"] = float(remote.get("target_rotation"))
		puppet_info["hp"] = maxf(float(remote.get("health")), 0.0)
		puppet_info["max_hp"] = maxf(float(remote.get("max_health")), 1.0)
		puppet_info["alive"] = not bool(remote.get("dead"))
		# The puppet was drawn with the old host's skin; carry it so the new
		# host's bot and every guest keep the same body across the migration.
		puppet_info["skin_id"] = int(remote.get("skin_id"))
		known[int(bot_id)] = puppet_info
	var queued := 0
	for bot_id in known.keys():
		if _is_live_human_id(int(bot_id)):
			continue
		if network_bots.has(bot_id):
			var existing = network_bots[bot_id]
			if existing != null and is_instance_valid(existing):
				continue
		var info: Dictionary = known[bot_id]
		if not info.has("x"):
			# Never saw a snapshot for this bot: the server slot is the only
			# correct spot, exactly like a fresh match_start spawn.
			var slot := int(info.get("slot", -1))
			var team := clampi(int(info.get("team", 0)), 0, 1)
			if slot >= 0:
				var spot: Vector3 = network_spot_for(team, slot)
				info["x"] = spot.x
				info["y"] = spot.y
				info["z"] = spot.z
				info["rotation"] = 0.0 if team == 0 else PI
		if not info.has("x"):
			continue
		_queue_bot_spawn(info)
		queued += 1
	if queued > 0:
		print("[MIGRATE] adoption from known state queued=%d bots=%d" % [queued, network_bots.size()])


## One line per bot every 2 s: which side simulates it, whether the AI body
## exists, and how far it actually moved since the previous line. Host bodies
## live in network_bots, guest copies are RemotePlayer puppets driven by the
## host's bot_states. A bot known to the match without a body prints ai=off:
## that is exactly the "everyone's bots stood still" report, with the id.
func _update_bot_heartbeat(delta: float) -> void:
	_bot_heartbeat_timer -= delta
	if _bot_heartbeat_timer > 0.0:
		return
	_bot_heartbeat_timer = BOT_HEARTBEAT_INTERVAL
	var known_ids: Array[int] = []
	for entry in network_match_players:
		if entry is Dictionary and bool(entry.get("bot", false)):
			var bot_id := int(entry.get("id", 0))
			if bot_id < 0 and not known_ids.has(bot_id):
				known_ids.append(bot_id)
	if network_host:
		for bot_id in network_bots.keys():
			if not known_ids.has(int(bot_id)):
				known_ids.append(int(bot_id))
		for bot_id in known_ids:
			var bot = network_bots.get(bot_id)
			if bot == null or not is_instance_valid(bot):
				print("[BOT] id=%d ai=off host=1 moved=0.00m" % bot_id)
				_bot_heartbeat_positions.erase(bot_id)
				continue
			var position: Vector3 = bot.global_position
			var moved := _bot_heartbeat_moved(bot_id, position)
			var suffix := " dead=1" if bool(bot.get("dead")) else ""
			print("[BOT] id=%d ai=on host=1 moved=%.2fm%s" % [bot_id, moved, suffix])
		# Replacement bots adopted mid-match are covered by network_bots above;
		# a roster id that never got a body is the freeze, printed as ai=off.
	else:
		for bot_id in remote_players.keys():
			var remote = remote_players.get(bot_id)
			if remote == null or not is_instance_valid(remote):
				continue
			if int(bot_id) >= 0 and not bool(remote.get("is_bot")):
				continue
			if not known_ids.has(int(bot_id)):
				known_ids.append(int(bot_id))
		for bot_id in known_ids:
			var remote = remote_players.get(bot_id)
			if remote == null or not is_instance_valid(remote):
				print("[BOT] id=%d ai=off host=0 moved=0.00m" % bot_id)
				_bot_heartbeat_positions.erase(bot_id)
				continue
			var position: Vector3 = remote.global_position
			var moved := _bot_heartbeat_moved(bot_id, position)
			var suffix := " dead=1" if bool(remote.get("dead")) else ""
			print("[BOT] id=%d ai=on host=0 moved=%.2fm%s" % [bot_id, moved, suffix])


func _bot_heartbeat_moved(bot_id: int, position: Vector3) -> float:
	var previous: Variant = _bot_heartbeat_positions.get(bot_id, null)
	_bot_heartbeat_positions[bot_id] = position
	if previous is Vector3:
		return snappedf((previous as Vector3).distance_to(position), 0.01)
	return 0.0


func _drain_bot_spawn_queue() -> void:
	if _bot_spawn_running:
		return
	_bot_spawn_running = true
	var total_started := Time.get_ticks_usec()
	var spawned := 0
	var iterations := 0
	while not _bot_spawn_order.is_empty():
		iterations += 1
		if iterations > 64:
			# A roster can never be longer than six slots; a longer drain is a
			# loop that is not advancing. Drop the rest instead of freezing.
			print("[HB] DRAIN_GUARD iterations=%d pending=%d" % [
				iterations, _bot_spawn_order.size(),
			])
			print_stack()
			_bot_spawn_order.clear()
			_bot_spawn_pending.clear()
			break
		if debug_hb:
			debug_phase = "drain:%d/%d" % [iterations, _bot_spawn_order.size()]
		if not network_play or not network_host:
			# Left the match (or lost the host role) while the roster was being
			# adopted: drop the rest instead of building orphan heroes.
			_bot_spawn_order.clear()
			_bot_spawn_pending.clear()
			break
		var bot_id: int = _bot_spawn_order.pop_front()
		var info: Dictionary = _bot_spawn_pending.get(bot_id, {})
		_bot_spawn_pending.erase(bot_id)
		if info.is_empty():
			continue
		if network_bots.has(bot_id):
			var existing = network_bots[bot_id]
			if existing != null and is_instance_valid(existing):
				# Already owned by this host: only the owner flag changed.
				continue
		var spawn_started := Time.get_ticks_usec()
		var remote = remote_players.get(bot_id)
		if remote != null:
			_on_remote_player_left(bot_id)
		_spawn_network_bot_from_info(info)
		spawned += 1
		_migrate_log("bot.spawn id=%d" % bot_id, spawn_started)
		# One hero model per frame. Building it is the atomic unit and it can
		# never be split below the per-frame budget (6-10 ms here, tens of ms on
		# a phone), so the frame is always given back after one model. Six
		# models in one frame are what froze the tab for 620 ms.
		await get_tree().process_frame
	_bot_spawn_running = false
	_migrate_log("total.bot_drain n=%d" % spawned, total_started)


# Starts the queue (or joins the drain already running from the roster signal)
# and returns only when every queued bot is owned by this host.
func _await_bot_drain() -> void:
	_drain_bot_spawn_queue()
	while _bot_spawn_running:
		await get_tree().process_frame




func _on_bot_roster_received(bots: Array) -> void:
	if debug_hb:
		debug_phase = "roster:%d" % bots.size()
	if not network_play:
		return
	var roster_started := Time.get_ticks_usec()
	if network_host:
		# Queued, not spawned here: this signal arrives in the same frame as
		# host_changed, and six hero models in one frame froze the tab.
		var queued := 0
		for entry in bots:
			if not entry is Dictionary:
				continue
			var bot_id := int(entry.get("id", 0))
			if bot_id >= 0:
				continue
			if _is_live_human_id(bot_id):
				# A roster entry for somebody who is still playing: never put a
				# "БОТ <ник>" body next to a live player.
				continue
			if network_bots.has(bot_id):
				var existing = network_bots[bot_id]
				if existing != null and is_instance_valid(existing):
					continue
			_queue_bot_spawn(entry)
			queued += 1
		_migrate_log("roster.queue n=%d of=%d" % [queued, bots.size()], roster_started)
		if queued > 0 and not _migration_active:
			# Not migrating: adopt right away. During a migration the phased
			# coroutine owns the drain, so nothing is built in the signal frame.
			_drain_bot_spawn_queue()
	else:
		for entry in bots:
			if not entry is Dictionary:
				continue
			var bot_id := int(entry.get("id", 0))
			if bot_id >= 0:
				continue
			if not remote_players.has(bot_id):
				_on_remote_player_joined(bot_id, entry)
		_migrate_log("roster.remote n=%d" % bots.size(), roster_started)


## A late client took its bot back: drop the bot body (AI on the host, puppet on
## guests) and spawn the human at the exact point the bot was killed/stunned/
## standing, with the same HP the server copied into his client.
func _on_player_takeover(player_id: int, bot_id: int, info: Dictionary) -> void:
	if not network_play or player_id == NetworkManager.local_peer_id:
		return
	_apply_player_takeover_roster(player_id, bot_id, info)
	if network_bots.has(bot_id):
		_retire_local_bot(network_bots[bot_id])
	if remote_players.has(bot_id):
		_on_remote_player_left(bot_id)
	var existing = remote_players.get(player_id)
	if existing != null and is_instance_valid(existing):
		if existing.has_method("apply_identity"):
			existing.apply_identity(info)
		var position: Vector3 = info.get("position", existing.global_position)
		existing.apply_state(position, float(info.get("rotation", 0.0)))
		if existing.has_method("apply_stats"):
			existing.apply_stats(
				float(info.get("max_hp", 0.0)),
				float(info.get("hp", 0.0)),
				float(info.get("attack_damage", 0.0))
			)
		if not bool(info.get("alive", true)) and existing.has_method("apply_network_death"):
			existing.apply_network_death()
		return
	_on_remote_player_joined(player_id, info)
	print("[NET] takeover body player=%d bot=%d slot=%d" % [
		player_id, bot_id, int(info.get("slot", -1)),
	])


## Keep the local frozen roster in step with a takeover: the old bot row is
## replaced by the human row, so bot adoption and the heartbeat never treat a
## human-occupied slot as an AI body that vanished.
func _apply_player_takeover_roster(player_id: int, bot_id: int, info: Dictionary) -> void:
	var slot := int(info.get("slot", -1))
	for index in range(network_match_players.size()):
		var entry: Variant = network_match_players[index]
		if not entry is Dictionary:
			continue
		var entry_id := int(entry.get("id", 0))
		var entry_slot := int(entry.get("slot", -1))
		if entry_id != bot_id and not (slot >= 0 and entry_slot == slot and bool(entry.get("bot", false))):
			continue
		network_match_players[index] = {
			"id": player_id,
			"bot": false,
			"name": String(info.get("name", "")),
			"class": int(info.get("class", 0)),
			"team": int(info.get("team", 0)),
			"slot": slot,
			"max_hp": float(info.get("max_hp", 0.0)),
			"hp": float(info.get("hp", 0.0)),
			"attack_damage": float(info.get("attack_damage", 0.0)),
			"skin_id": int(info.get("skin_id", 0)),
			"dark_skin_id": int(info.get("dark_skin_id", 0)),
			"weapon_id": int(info.get("weapon_id", 0)),
			"shield_id": int(info.get("shield_id", 0)),
		}
		return



func _spawn_network_bot_from_info(info: Dictionary) -> HeroUnit:
	if debug_hb:
		debug_phase = "bot_spawn:%d" % int(info.get("id", 0))
	var bot_id := int(info.get("id", 0))
	var bot_class := clampi(int(info.get("class", 0)), 0, 2)
	var bot_team := clampi(int(info.get("team", 0)), 0, 1)
	var pos := Vector3(
		float(info.get("x", 0.0)),
		float(info.get("y", 0.76)),
		float(info.get("z", 0.0))
	)
	if pos.length_squared() < 0.01:
		pos = Vector3(0.0, 0.76, 28.0 if bot_team == 0 else -28.0)
	# Same difficulty as the match_start bots: an adopted/replacement bot
	# must not silently fall back to "normal" when the room plays easy/hard.
	# The skin comes from the snapshot first (a migration must keep the body the
	# match already showed) and from the deterministic plan otherwise.
	var bot := _spawn_hero(
		bot_class, bot_team, false, pos, bot_difficulty, _bot_skin_for(bot_id, info)
	)
	bot.network_id = bot_id
	bot.set_display_name(network_bot_name(info))
	if int(bot.bot_skin_id) > 0:
		print("[BOT] skin adopt id=%d class=%d skin=%d" % [
			bot_id, bot_class, int(bot.bot_skin_id),
		])
	var max_hp := maxf(float(info.get("max_hp", bot.max_health)), 1.0)
	bot.max_health = max_hp
	bot.health = clampf(float(info.get("hp", max_hp)), 1.0, max_hp)
	bot.attack_damage = maxf(float(info.get("attack_damage", bot.attack_damage)), 0.0)
	bot.rotation.y = float(info.get("rotation", 0.0))
	bot._update_health_display()
	network_bots[bot_id] = bot
	NetworkManager.register_bot(bot)
	return bot


func _on_attack_denied(target_id: int, skill: String, reason: String, source_id: int = -1) -> void:
	# Aggregated below: one line per reason per second, never one per packet.
	deny_log_counts[reason] = int(deny_log_counts.get(reason, 0)) + 1
	var player_alive := false
	if player != null and is_instance_valid(player):
		player_alive = not player.dead
	var auto_attack := skill.to_lower() == "auto"
	if not auto_attack:
		if player != null and is_instance_valid(player):
			# A refused hit never reached the server's cooldown table, so the
			# local one has to be cleared: otherwise the button stays dark for
			# the full cooldown of a cast that did nothing ("тык-тык-тык").
			if reason == "cooldown":
				player.resync_ability_cooldown(skill, 0.6)
			else:
				player.refund_ability_cooldown(skill)
	if reason == "invalid_target" or reason == "invalid_source":
		# The server does not know this target (dead, gone, other team): drop
		# it locally instead of aiming at a corpse for another round trip.
		_drop_attack_target(target_id if reason == "invalid_target" else 0)
		_drop_bot_attack_target(target_id)
	if auto_attack:
		# Auto attacks are corrected silently; the player did not press
		# anything, and "Удар не прошёл" on every latency correction was noise.
		return
	# Denials also arrive for intents this client does not own (the host casting
	# for its bots): those are somebody else's refused cast, so they must not
	# raise a popup on this screen. source_id names the sender; an unknown/
	# missing id (old server) still counts as ours and keeps the old behaviour.
	# Foreign denials are already counted into deny_log_counts above.
	if source_id > 0 and source_id != NetworkManager.local_peer_id:
		return
	var now := Time.get_ticks_msec()
	if now - last_deny_msec < 1200:
		return
	var text := ""
	match reason:
		"out_of_range":
			text = "Слишком далеко"
		"cooldown":
			text = "Перезарядка"
		"invalid_target":
			text = "Цель недоступна"
		"invalid_source":
			# The server resolved a source that is dead or unknown to it. The
			# player can still be alive on this screen (a respawn the server has
			# not accepted yet), so "Вы мертвы" was simply wrong.
			text = "Вы мертвы" if not player_alive else "Сервер не подтвердил каст"
		"invalid_skill":
			text = "Навык недоступен"
		"protected", "base_shield":
			text = "Цель под защитой"
	if text.is_empty():
		return
	last_deny_msec = now
	announce(text, Color(1.0, 0.72, 0.35), 0.9)


## The target the player is aiming at right now (crit shot channel). Dropping
## it here is what "снять цель" means for the player's own aim.
func _drop_attack_target(target_id: int) -> void:
	if player == null or not is_instance_valid(player):
		return
	var aim: Variant = player.get("crit_cast_target")
	if aim == null or not is_instance_valid(aim):
		return
	if target_id == 0 or _node_matches_network_id(aim, target_id):
		player.set("crit_cast_target", null)


func _drop_bot_attack_target(target_id: int) -> void:
	if target_id == 0:
		return
	for bot_id in network_bots.keys():
		var bot = network_bots[bot_id]
		if bot == null or not is_instance_valid(bot):
			continue
		var target: Variant = bot.get("ai_attack_target")
		if target != null and is_instance_valid(target) and _node_matches_network_id(target, target_id):
			bot.set("ai_attack_target", null)


func _node_matches_network_id(node: Node, target_id: int) -> bool:
	if "peer_id" in node and int(node.get("peer_id")) == target_id:
		return true
	if "network_id" in node and int(node.get("network_id")) == target_id:
		return true
	return false


## One `[NET] denied reason=... xN` line per second (all reasons on that line).
## The counts show the retry gate at work; the old per-packet line flooded the
## field log with dozens of lines a second.
func _flush_deny_log(force := false) -> void:
	if deny_log_counts.is_empty():
		return
	var now := Time.get_ticks_msec()
	if not force and now - deny_log_last_msec < 1000:
		return
	deny_log_last_msec = now
	var reasons: Array = deny_log_counts.keys()
	reasons.sort()
	var parts: Array[String] = []
	for reason in reasons:
		parts.append("reason=%s x%d" % [String(reason), int(deny_log_counts[reason])])
	print("[NET] denied %s" % " | ".join(parts))
	deny_log_counts.clear()


func _on_network_sync(hp: float, max_hp: float, alive: bool) -> void:
	if not network_play or player == null or not is_instance_valid(player):
		return
	player.apply_network_sync(hp, max_hp, alive)


func _on_match_time_sync(seconds: float) -> void:
	# Both devices must show the same clock. The server owns match time; only
	# correct a real drift so the local countdown stays smooth.
	if not network_play or state != "live":
		return
	var left := maxf(0.0, seconds)
	if absf(match_time - left) > 0.75:
		match_time = left
		time_up_announced = false


func _on_match_score_updated(score_0: int, score_1: int, server_sudden_death: bool) -> void:
	if not network_play or state != "live":
		return
	# Сервер может только увеличивать счёт: локальные доставки уже начислены.
	print("[SCORE] server=", score_0, ":", score_1, " local=", score[0], ":", score[1])
	# Сервер — единственный источник счёта. Раньше здесь стоял max(local,
	# server): оптимистичное локальное очко, которое сервер не подтвердил,
	# оставалось на экране и могло показать ложные 3 осколка.
	score[0] = score_0
	score[1] = score_1
	# Завершает сетевой матч только match_finished от сервера. Раньше
	# локальный max() мог набрать 3 осколка из рассинхрона и оборвать
	# бой, хотя на таймере оставалось ещё несколько минут.
	if server_sudden_death and not sudden_death:
		sudden_death = true
		announce("Решающий осколок!", Color(1.0, 0.75, 0.35), 3.0)


func _on_match_event_received(event: String, team: int, source_id: int, x := 0.0, z := 0.0, spawn_id := 0) -> void:
	if not network_play:
		return
	if event == "shell_destroyed" and NetworkManager.server_protocol >= 2:
		_on_shell_destroyed_network(team, source_id, spawn_id)
	elif event == "shard_delivered" and NetworkManager.server_protocol >= 4:
		_award_network_delivery(team, source_id)
	elif event == "shell_bolt":
		if not network_host:
			var bolt_pos := Vector3(x, 0.0, z)
			play_net_sfx("thunder", -2.0, source_id, 0, "shell_bolt")
			lightning_strike_fx(bolt_pos, Color(0.85, 0.65, 1.0))
			ring_fx(Vector3(bolt_pos.x, 0.2, bolt_pos.z), Color(0.85, 0.65, 1.0), 2.7)
			shake(0.35)
	elif event == "sudden_death" and not sudden_death:
		sudden_death = true
		announce("Решающий осколок!", Color(1.0, 0.75, 0.35), 3.0)


func _on_network_match_finished(winning_team: int) -> void:
	if not network_play or state != "live":
		return
	# Сетевой матч завершает только сервер. Локальный счёт — отображение,
	# он не должен переворачивать или обрывать результат.
	match_end_reason = "Матч завершён сервером"
	match String(NetworkManager.last_match_end_reason).to_lower():
		"score":
			match_end_reason = "Победили по осколкам"
		"time":
			match_end_reason = "Время вышло"
	end_match(winning_team == 0)


func _on_network_disconnected() -> void:
	if network_shutting_down or not network_play:
		return
	for remote in remote_players.values():
		if remote != null and is_instance_valid(remote):
			remote.queue_free()
	remote_players.clear()
	if state == "live" and NetworkManager.has_resume_slot():
		# Слот ещё жив (сервер держит его ~60 с): бой не завершаем, ждём
		# переподключения. Лестницу попыток ведёт NetworkManager.
		match_resume_pending = true
		announce("Связь потеряна — переподключаемся...", Color(1.0, 0.78, 0.42), 6.0)
		return
	announce("Соединение с сервером потеряно", Color(1.0, 0.55, 0.4), 3.0)
	# The server owns match_finished, so a dead socket means the result will
	# never arrive. Without this fallback the player stayed in a frozen match
	# forever (and a server restart did exactly that).
	if state == "live":
		match_aborted = true
		match_end_reason = "Соединение с сервером потеряно"
		end_match(score[0] > score[1])


func _on_network_match_resumed(payload: Dictionary) -> void:
	if not network_play:
		return
	match_resume_pending = false
	# The resume packet carries the current host. A host that dropped and came
	# back usually returns as a guest: without this the stale network_host=true
	# kept the old local coin list and the client ignored the new host's
	# coin_state, i.e. a second list on screen.
	var resumed_as_host := NetworkManager.is_host
	if resumed_as_host != network_host:
		network_host = resumed_as_host
		_handle_coin_host_change(network_host)
	else:
		coin_sync_timer = 0.0
	if state != "live" or player == null or not is_instance_valid(player):
		return
	var data := payload
	var nested: Variant = payload.get("player", null)
	if nested is Dictionary:
		data = (nested as Dictionary).duplicate(true)
		data["room_id"] = payload.get("room_id", NetworkManager.room_id)
	# Своё состояние берём у сервера: за время обрыва персонаж жил на нём.
	if int(data.get("room_id", network_room_id)) > 0:
		network_room_id = int(data.get("room_id", network_room_id))
	if data.has("team"):
		player.team = clampi(int(data.get("team", player.team)), 0, 1)
		# A resumed player can come back on the other side; the bought skin is
		# only legal on its own side, so rebuild the body if the answer changed.
		player.refresh_side_skin()
	if data.has("x") or data.has("position"):
		var server_position := Vector3(
			float(data.get("x", player.global_position.x)),
			float(data.get("y", player.global_position.y)),
			float(data.get("z", player.global_position.z))
		)
		var position_value: Variant = data.get("position", null)
		if position_value is Vector3:
			server_position = position_value
		elif position_value is Dictionary:
			server_position = Vector3(
				float(position_value.get("x", server_position.x)),
				float(position_value.get("y", server_position.y)),
				float(position_value.get("z", server_position.z))
			)
		player.global_position = server_position
		if data.has("rotation"):
			player.rotation.y = float(data.get("rotation", player.rotation.y))
	if data.has("hp"):
		player.apply_network_sync(
			float(data.get("hp", player.health)),
			float(data.get("max_hp", player.max_health)),
			bool(data.get("alive", true))
		)
	# Мост «клиент <-> сервер» пересоздан: заново отдаём ему героя и ботов.
	NetworkManager.register_local_player(player)
	for bot in network_bots.values():
		if bot != null and is_instance_valid(bot):
			NetworkManager.register_bot(bot)
	announce("Соединение восстановлено", Color(0.82, 1.0, 0.7), 2.5)


func _on_network_match_resume_failed(reason: String) -> void:
	if not network_play or not match_resume_pending:
		return
	match_resume_pending = false
	if state != "live":
		return
	# Слот истёк: матч для нас закончен, показываем итог и уходим в лобби.
	print("[GAME] match resume failed reason=", reason)
	match_aborted = true
	match_end_reason = "Матч завершён"
	end_match(score[0] > score[1])


func _exit_tree() -> void:
	WarmScheduler.leave_scene(self)
	if music != null and is_instance_valid(music):
		music.stop()
	if ambient != null and is_instance_valid(ambient):
		ambient.stop()
	if network_play:
		network_shutting_down = true
		NetworkManager.unregister_local_player()
		NetworkManager.clear_bots()
		NetworkManager.disconnect_from_server(false)
		var tree := get_tree()
		if tree != null:
			tree.set_meta("network_play", false)


func _unhandled_input(event: InputEvent) -> void:
	if state == "live" and player != null:
		if event is InputEventKey:
			if event.pressed and not event.echo:
				player.notify_player_input()
		elif event is InputEventMouseButton and event.pressed:
			player.notify_player_input()

	if event is InputEventMouseButton and event.pressed and (state == "live" or death_camera_active):
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			camera_distance = clampf(camera_distance - zoom_speed * 2.0, min_zoom_distance, max_zoom_distance)
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			camera_distance = clampf(camera_distance + zoom_speed * 2.0, min_zoom_distance, max_zoom_distance)
			get_viewport().set_input_as_handled()

	if event is InputEventKey and event.pressed and not event.echo:
		var digit_index := _digit_index_from_event(event)
		if state == "select":
			if digit_index >= 0:
				start_match(digit_index)
		elif state == "live" and player != null:
			var ability_index := _ability_index_from_event(event)
			if ability_index >= 0:
				player.use_ability(ability_index)


func _digit_index_from_event(event: InputEventKey) -> int:
	var key_codes := [KEY_1, KEY_2, KEY_3]
	var numpad_codes := [KEY_KP_1, KEY_KP_2, KEY_KP_3]
	for index in range(3):
		if event.keycode == key_codes[index] or event.physical_keycode == key_codes[index]:
			return index
		if event.keycode == numpad_codes[index] or event.physical_keycode == numpad_codes[index]:
			return index
	return -1


func _ability_index_from_event(event: InputEventKey) -> int:
	var actions := ["ability_1", "ability_2", "ability_3"]
	var numpad_codes := [KEY_KP_1, KEY_KP_2, KEY_KP_3]
	for index in range(actions.size()):
		if event.is_action_pressed(actions[index]):
			return index
		if event.keycode == numpad_codes[index] or event.physical_keycode == numpad_codes[index]:
			return index
	return -1


func objective_text() -> String:
	if state == "select":
		return "Выбери класс — 1 Воин · 2 Маг · 3 Охотница"
	if state == "over":
		return ""
	if crystal_state == "carried" and carrier != null and is_instance_valid(carrier):
		var who := "Ты несёшь осколок — на базу!" if carrier == player else "%s несёт осколок" % carrier.display_name
		return who
	if crystal_state == "ground":
		return "Осколок свободен — подбери его"
	match shell_phase:
		"warning":
			return "Оболочка пробуждается: %d" % int(ceil(shell_timer))
		"active":
			return "Разбей Оболочку: %d" % int(ceil(shell_window))
	return "Оболочка появится через %d" % int(ceil(shell_timer))


func debug_state() -> Dictionary:
	var info := {}
	info["state"] = state
	info["time"] = int(match_time)
	info["score"] = [score[0], score[1]]
	info["shell_phase"] = shell_phase
	info["shell_timer"] = int(ceil(shell_timer))
	info["shell_window"] = int(ceil(shell_window))
	info["crystal"] = crystal_state
	info["sudden_death"] = sudden_death
	var names: Array[String] = []
	for h in heroes:
		if not is_live_hero(h):
			continue
		names.append("%s t%d hp%d%s" % [h.display_name, h.team, int(h.health), " C" if h.carrying else ""])
	info["heroes"] = names
	if shell != null and is_instance_valid(shell):
		info["shell_hp"] = int(shell.health)
	return info
