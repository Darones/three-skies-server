extends Control

const BG: Texture2D = preload('res://assets/ui/loading_bg.png')
const LOGO: Texture2D = preload('res://ui/logo.png')
const WARRIOR: Texture2D = preload('res://assets/ui/heroes/warrior_face.webp')
const MAGE: Texture2D = preload('res://assets/ui/heroes/mage_face.webp')
const FAIRY: Texture2D = preload('res://assets/ui/heroes/archer_face.webp')
const MATCH_PATH := 'res://scenes/Main.tscn'
const WARMUP_FLOW_SCRIPT := preload('res://scripts/warmup_flow.gd')
## The battle warmup runs inside the match-search window. If the match is
## found earlier the transition waits for it, but never longer than this:
## after the budget the match starts without the warmup (game.gd falls back
## to its own first-frame warmup). WarmupFlow paces itself to ~21 s and stops
## at 28 s, so this budget is the real ceiling.
const WARMUP_BUDGET_SECONDS := 30.0
## Tutorial loading screen: a broken warmup must never leave the player here.
## WarmupFlow stops itself at 28 s; this is only the backstop for a stalled
## frame loop.
const TUTORIAL_WARMUP_TIMEOUT_SECONDS := 32.0
const SEARCH_SECONDS := 15.0
# Клиент ждёт сервер; сервер стартует комнату через 30 секунд после
# последнего вошедшего игрока, поэтому обратный отсчёт тоже 30.
const NETWORK_WAIT_SECONDS := 30.0
## A join rejected by the server never produces lobby_state or match_start.
## Without this budget the screen sat on "Подключаемся к серверу…" forever.
const NETWORK_JOIN_TIMEOUT_MSEC := 25000
## Threaded Main.tscn load. On web a request can stay THREAD_LOAD_IN_PROGRESS
## forever (cold cache, aborted fetch), so every wait loop needs its own
## deadline instead of awaiting process_frame indefinitely.
const MATCH_LOAD_TIMEOUT_MSEC := 30000
const SLOTS_PER_TEAM := 3
const SIMULATED_TARGET := 4
## Roster cards (lobby language): a dark plate with a 1 px team border, a small
## hero thumbnail on the left, the nickname and "Класс · Ур. N" on the right.
## An empty slot is the same plate, dimmed, with "Поиск..." inside.
const GHOST_SLOT_TEXT := 'Поиск...'
const CARD_IN_SECONDS := 0.22
const FONT: FontFile = preload('res://assets/fonts/Philosopher-Regular.ttf')
## Team headings are the only bold text on the screen: on the phone the thin
## violet "ТЬМА" 15 px label was unreadable on the dark plate (owner's shot).
const FONT_BOLD: FontFile = preload('res://assets/fonts/Philosopher-Bold.ttf')
const BATTLE_AUDIO := preload('res://scripts/audio_preloader.gd')
## How long the preloaded battle assets stay referenced after the match opens.
## Main._ready and start_match spawn the fighters in the first ~1.5 s; after
## that the match scene holds its own references and the extra ones only cost
## RAM. The keeper drops them on its own, so a cancelled match cannot leak.
const BATTLE_ASSET_KEEP_SECONDS := 8.0
## The battle card holds this long after Main.tscn is loaded and spends the time
## on what the first fight frame used to link: the remaining warm queue (dark
## skins, weapon/shield meshes, props, VFX), one RemotePlayer puppet per roster
## body with its attack/run/death clips, and the tinted hit scenes / numbers /
## stun / flat match environment. client_ready is sent when the hold ends, so
## the server's match_begin can no longer cut the warm to ~1 s (the card used to
## close before the remainder ran). The server's own ready window is 20 s
## (loadingReadyTimeout in server/ws.go); a full card pass is 10-12 s, so it
## still arrives in time. match_begin / a takeover still ends the hold at once.
const BATTLE_CARD_WARM_MIN_SECONDS := 10.0
const BATTLE_CARD_WARM_MAX_SECONDS := 12.0
const SkinCatalog = preload('res://scripts/skin_catalog.gd')
const RemoteWarmBodies := preload('res://scripts/remote_warm_bodies.gd')
## The tutorial loading card draws the Welcome key art: the three heroes on the
## podium start at ~42% of that 1376x768 image. With KEEP_ASPECT_COVERED on both
## supported canvases the band lands at ~0.41 of the screen, so the logo has to
## end above this line (the owner saw it sitting on the characters' heads).
const HERO_BAND_TOP_RATIO := 0.405
const HERO_BAND_ART_TOP := 322.0 / 768.0
const KEYART_SIZE := Vector2(1376.0, 768.0)
## Tutorial logo: 25% smaller than the old 2.4/2.0 and never taller than the free
## band under the top edge (0.381 of the canvas), so it keeps the same relation
## to the key art on every canvas: phone 960x540/1168x540, 1440x734, 1920x1080.
const TUTORIAL_LOGO_TOP_RATIO := 0.018
const TUTORIAL_LOGO_AIR_RATIO := 0.006
const LOGO_ASPECT := 1024.0 / 576.0
var team_slots: Array = [[], []]
class SpinnerRing extends Control:
	func _ready() -> void:
		custom_minimum_size = Vector2(26.0, 26.0)
		size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pivot_offset = size * 0.5
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		resized.connect(func() -> void: pivot_offset = size * 0.5)

	func _draw() -> void:
		var center := size * 0.5
		draw_arc(center, 9.0, 0.0, TAU * 0.72, 28, Color(0.62, 0.65, 0.72), 2.5, true)
		draw_circle(center + Vector2(9.0, 0.0), 2.5, Color(0.85, 0.75, 0.45))


var searching_spinners: Array[Control] = []
var progress_bar: ProgressBar
var search_label: Label
var connection_hint: Label
var tip_label: Label
var tip_caption_label: Label
var found_count_label: Label
## Top of the bottom progress block in screen pixels; the tip and the failure
## back button are stacked above it.
var progress_block_top := 0.0
var elapsed := 0.0
var next_player_time := 1.2
var simulated_players_added := 0
var tip_timer := 0.0
var tip_index := 0
var players: Array = []
var is_1v1 := false
var fill_with_bots := false
var no_network := false
var transition_started := false
var match_scene: PackedScene
var load_failed := false
var network_flow := false
var network_player_slots: Dictionary = {}
## Search request age and whether the server confirmed it with lobby_state /
## match_start. Used only by the join timeout above.
var network_flow_started_msec := 0
var network_join_confirmed := false
var back_button: Button
## Host-only "Начать бой (N/6)" button of an open test room.
var start_button: Button
## Re-enables the start button if the server never answers the command.
var start_retry_timer: Timer
## The screen currently shows the test-room waiting rows.
var test_room_waiting := false
## Humans in the test room, for the button label.
var test_room_count := 1
var wait_seconds_left := NETWORK_WAIT_SECONDS
var wait_countdown_active := false
# Battle warmup (WarmupFlow) state. The full arena/fighters/weapons/VFX pass
# runs while the search screen is visible, instead of at the start of Main.
var warmup_flow: Node = null
var warmup_active := false
var warmup_failed := false
var warmup_started_ms := 0
var warmup_budget_seconds := WARMUP_BUDGET_SECONDS
var warmup_panel: PanelContainer
var warmup_percent_label: Label
var warmup_stage_label: Label
var match_load_requested := false
# Battle loading phase (protocol 5): match_start opens the battle loading card,
# the screen finishes the warmup and the threaded Main load, sends client_ready
# and waits for the shared match_begin. match_begin never starts the fight
# before start_at_ms.
var battle_loading := false
var battle_ready_sent := false
var battle_ready_count := 0
var battle_ready_total := 1
var battle_begin_received := false
var battle_prepare_running := false
var battle_start_local_ms := 0
## Safety net for the loading phase: a room that never sends match_begin or
## match_takeover (server gone, match already finished) must not leave the
## player on a frozen card forever. The real budget is 10 s + start delay.
var battle_loading_started_ms := 0
const BATTLE_LOADING_TIMEOUT_MS := 45000
# Tutorial loading mode: owned by the tutorial (lobby sets tutorial_mode +
# warmup_pending), no match search, no network — warmup then Main.
var tutorial_mode := false
var tutorial_warmup_token := 0
var welcome_card: WelcomeOverlay
var title_label: Label
## Small line under the title: the private room key from the launch URL.
var room_code_label: Label
## Points at the VS badge (a Control, not a Label): the tutorial card hides it.
var versus_label: Control
var versus_badge: Control
var team_panels: Array[PanelContainer] = []
var team_heading_labels: Array[Label] = []
var team_count_labels: Array[Label] = []

## Holds the warmup's loaded resources through the scene switch (see
## BattleAssetKeeper). One keeper per transition.
var asset_keeper: Node = null


## Lives on the SceneTree root, so it survives `change_scene_to_packed`.
## ResourceLoader's cache is weak: a resource is dropped as soon as nothing
## references it, and the loading screen (and the warmup flow) are freed by the
## scene change. Without this the match re-read the fighter models from the pack
## in one ~320 ms spawn frame and the battle audio in its first frame.
class BattleAssetKeeper extends Node:
	var held: Array = []
	var keep_seconds := 8.0
	var started_ms := 0

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		started_ms = Time.get_ticks_msec()

	func _process(_delta: float) -> void:
		if Time.get_ticks_msec() - started_ms < int(keep_seconds * 1000.0):
			return
		held.clear()
		queue_free()

	func held_count() -> int:
		return held.size()

func _ready() -> void:
	randomize()
	network_flow = bool(get_tree().get_meta('network_play', false))
	tutorial_mode = bool(get_tree().get_meta('tutorial_mode', true))
	_build_screen()
	if network_flow:
		_update_private_room_indicator()
	# The roster cards are sized from the real panel height, so the first pass
	# has to wait for the anchors to resolve; every window resize redoes it.
	resized.connect(_on_screen_resized)
	_layout_roster.call_deferred()
	if tutorial_mode:
		if bool(get_tree().get_meta('warmup_pending', false)):
			_start_tutorial_warmup()
		else:
			# Direct tutorial entry without the tutorial loading flow (probes,
			# editor previews): keep the plain prefetch, never the search.
			_start_match_scene_loading()
			_add_vfx_preloader()
		return
	# WarmupFlow loads Main.tscn itself; a parallel threaded preload would be
	# a second full load of the same scene. Main is taken from the cache after
	# the warmup ends (see _start_match_scene_loading).
	_start_battle_warmup()
	if network_flow:
		_start_network_flow()
	else:
		_use_bot_fallback()
	# The title "ПОИСК МАТЧА" already says the search is running; the bottom
	# line stays empty until there is real state (countdown / match / error).
	tip_label.text = TIPS[0]


func _add_vfx_preloader() -> void:
	# Only the direct tutorial entry (no tutorial warmup) takes this path:
	# WarmupFlow runs its own VFX pass, so a second preloader would duplicate
	# the whole VFX/character warmup.
	if warmup_flow != null or warmup_active or find_child('VfxPreloader', true, false) != null:
		return
	var preloader := preload('res://scripts/vfx_preloader.gd').new()
	preloader.name = 'VfxPreloader'
	add_child(preloader)


func _start_battle_warmup() -> void:
	warmup_active = true
	warmup_started_ms = Time.get_ticks_msec()
	_build_warmup_status()
	warmup_flow = WARMUP_FLOW_SCRIPT.new()
	if warmup_flow == null or not warmup_flow.has_method('start'):
		warmup_active = false
		warmup_failed = true
		_start_match_scene_loading()
		return
	warmup_flow.name = 'WarmupFlow'
	add_child(warmup_flow)
	warmup_flow.progress_changed.connect(_on_battle_warmup_progress)
	warmup_flow.finished.connect(_on_battle_warmup_finished)
	warmup_flow.start()


func _build_warmup_status() -> void:
	warmup_panel = PanelContainer.new()
	warmup_panel.name = 'BattleWarmupStatus'
	# Hug the content in the free top-right corner: no overlap with the logo
	# (ends at 0.64) or the team panels; compact on a phone.
	warmup_panel.anchor_left = 0.975
	warmup_panel.anchor_right = 0.975
	warmup_panel.anchor_top = 0.02
	warmup_panel.anchor_bottom = 0.02
	warmup_panel.offset_left = 0.0
	warmup_panel.offset_right = 0.0
	warmup_panel.offset_top = 0.0
	warmup_panel.offset_bottom = 0.0
	warmup_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	warmup_panel.grow_vertical = Control.GROW_DIRECTION_END
	warmup_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	warmup_panel.add_theme_stylebox_override('panel', _warmup_style())
	add_child(warmup_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override('separation', 0)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	warmup_panel.add_child(column)
	warmup_percent_label = _make_label('Прогрев боя: 0%', 13, Color(1.0, 0.88, 0.6))
	warmup_percent_label.name = 'WarmupPercent'
	warmup_percent_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	column.add_child(warmup_percent_label)
	warmup_stage_label = _make_label('Подготовка', 11, Color(0.8, 0.85, 0.95))
	warmup_stage_label.name = 'WarmupStage'
	warmup_stage_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	column.add_child(warmup_stage_label)
	# The owner does not want the "Прогрев боя: N% / Бойцы и скины" chip on the
	# search screen. The node stays (hidden) only because probes read its text;
	# the warmup itself runs exactly as before.
	warmup_panel.visible = false


func _on_battle_warmup_progress(percent: float, elapsed: float, stage: String) -> void:
	if battle_loading:
		progress_bar.value = clampf(percent, 0.0, 100.0)
		if not battle_ready_sent:
			var battle_stage := stage.strip_edges()
			if battle_stage.is_empty():
				battle_stage = 'Подготовка боя'
			connection_hint.text = '%d%% · %s · %.1f с' % [
				int(round(percent)), battle_stage, maxf(0.0, elapsed)
			]
	if not is_instance_valid(warmup_percent_label):
		return
	warmup_percent_label.text = 'Прогрев боя: %d%%' % int(round(percent))
	warmup_stage_label.text = stage


func _on_battle_warmup_finished() -> void:
	if not warmup_active:
		return
	warmup_active = false
	var report: Dictionary = {}
	if warmup_flow != null and is_instance_valid(warmup_flow):
		report = warmup_flow.get('report') as Dictionary
		# Keep what the flow loaded: Main and the warmup instance are freed by
		# the scene change, and the loader cache is weak (see BattleAssetKeeper).
		_keep_battle_assets(warmup_flow.get('retained_resources'))
		warmup_flow.queue_free()
		warmup_flow = null
	warmup_failed = bool(report.get('failed', false))
	if warmup_failed:
		_mark_warmup_status('Прогрев боя: пропущен', 'Загружаем бой')
	else:
		# Main.tscn will skip its own expensive re-warm: everything the first
		# frame needs is hot in the resource/shader cache.
		get_tree().set_meta('battle_prewarmed', true)
		_mark_warmup_status('Прогрев боя: 100%', 'Готово')
	_start_match_scene_loading()


func _mark_warmup_status(percent_text: String, stage_text: String) -> void:
	if not is_instance_valid(warmup_percent_label):
		return
	warmup_percent_label.text = percent_text
	warmup_stage_label.text = stage_text


func _cancel_battle_warmup() -> void:
	warmup_active = false
	if warmup_flow != null and is_instance_valid(warmup_flow):
		# Whatever the flow already loaded is still worth keeping: the match is
		# opened right after a cancelled warmup on purpose.
		_keep_battle_assets(warmup_flow.get('retained_resources'))
		warmup_flow.queue_free()
		warmup_flow = null
	if is_instance_valid(warmup_panel):
		warmup_panel.visible = false


## Hands resources the warmup loaded to a node on the SceneTree root that
## outlives this screen. ResourceLoader's cache is a weak cache: the loading
## screen and the warmup flow are freed by `change_scene_to_packed`, so without
## this the match re-reads the fighter models (one ~320 ms frame: 118 + 93 + 86
## ms for the three classes) and the battle audio from the pack.
func _keep_battle_assets(resources: Variant) -> void:
	if not (resources is Array) or (resources as Array).is_empty():
		return
	# A/B hook for tools/BattleStartE2EProbe.tscn: the pre-fix behaviour, where
	# the loader cache drops everything with the loading screen.
	if OS.get_cmdline_user_args().has('--no-keep-battle-assets'):
		return
	var list: Array = resources as Array
	if asset_keeper != null and is_instance_valid(asset_keeper):
		var held: Array = asset_keeper.get('held') as Array
		for resource in list:
			if resource != null:
				held.append(resource)
		return
	var keeper := BattleAssetKeeper.new()
	keeper.name = 'BattleAssetKeeper'
	keeper.keep_seconds = BATTLE_ASSET_KEEP_SECONDS
	keeper.held = list.duplicate()
	get_tree().root.add_child(keeper)
	asset_keeper = keeper
	print('[LoadingScreen] battle assets kept=%d keep=%.0fs' % [keeper.held_count(), keeper.keep_seconds])


## Tutorial: the lesson has its own loading screen, opened by lobby.gd right
## after "Играть". No network search and no bot fallback here — only the real
## battle warmup, then Main.tscn (game.gd starts the lesson from the meta).
func _start_tutorial_warmup() -> void:
	_show_tutorial_card()
	warmup_active = true
	warmup_started_ms = Time.get_ticks_msec()
	warmup_flow = WARMUP_FLOW_SCRIPT.new()
	if warmup_flow == null or not warmup_flow.has_method('start'):
		warmup_active = false
		_open_tutorial_main()
		return
	warmup_flow.name = 'WarmupFlow'
	add_child(warmup_flow)
	warmup_flow.progress_changed.connect(_on_tutorial_warmup_progress)
	warmup_flow.finished.connect(_on_tutorial_warmup_finished)
	warmup_flow.start()
	# Hard watchdog: a driver hiccup must never leave the player on a frozen
	# loading screen. The normal flow finishes in ~20-22 s; the warmup itself
	# stops at 28 s, so this only catches a stalled frame loop.
	tutorial_warmup_token += 1
	var token := tutorial_warmup_token
	get_tree().create_timer(TUTORIAL_WARMUP_TIMEOUT_SECONDS).timeout.connect(func() -> void:
		if not is_inside_tree() or not warmup_active or token != tutorial_warmup_token:
			return
		_cancel_battle_warmup()
		_open_tutorial_main()
	)


## The lesson loads on the newcomer Welcome card: same key art, logo and legal
## line. Only the Play button is replaced by the warmup progress, which keeps
## the exact match-search bar position (same anchors as progress_bar).
func _show_tutorial_card() -> void:
	_show_loading_card('ЗАГРУЗКА ОБУЧЕНИЯ', false)
	connection_hint.text = '0% · Загрузка арены · 0.0 с'


## Shared loading card of the tutorial and the network battle loading phase:
## same art and logo, different title and status rows. show_ready adds the
## "Игроки готовы N/M" line above the bar.
func _show_loading_card(heading: String, show_ready: bool) -> void:
	welcome_card = WelcomeOverlay.new()
	welcome_card.name = 'TutorialWelcomeCard'
	# The card logo sits above the three heroes on the key art: it is 25%
	# smaller than before and the height cap is the free band under the top
	# edge, so it can never drop onto the characters (owner's screenshot).
	var view := get_viewport_rect().size
	var ratio := HERO_BAND_TOP_RATIO - TUTORIAL_LOGO_TOP_RATIO - TUTORIAL_LOGO_AIR_RATIO
	var band_height := maxf(1.0, view.y) * ratio
	var base_width := maxf(1.0, clampf(view.x * 0.22, 150.0, 300.0))
	# The cap decides the drawn size; the scale only has to reach it.
	welcome_card.logo_scale = band_height * LOGO_ASPECT / base_width
	welcome_card.logo_max_height_ratio = ratio
	add_child(welcome_card)
	welcome_card.show_warming()
	# "ЗАГРУЗКА ОБУЧЕНИЯ" / "ЗАГРУЗКА БОЯ" cards drop the logo too. This has to
	# come strictly after show_warming(), whose _apply_state() re-enables it.
	welcome_card.welcome_logo.visible = false
	# The search-screen bar is the progress line; the card's own block would
	# duplicate it in the Play button slot.
	welcome_card.warmup_box.visible = false
	welcome_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var background := get_node_or_null('LoadingBackground') as Control
	if background != null:
		background.visible = false
	var logo := get_node_or_null('GameLogo') as Control
	if logo != null:
		logo.visible = false
	if title_label != null:
		title_label.visible = false
	for panel_name in ['LightTeamPanel', 'DarkTeamPanel']:
		var panel := find_child(panel_name, true, false) as Control
		if panel != null:
			panel.visible = false
	if versus_label != null:
		versus_label.visible = false
	if tip_caption_label != null:
		tip_caption_label.visible = false
	if tip_label != null:
		tip_label.visible = false
	# The Welcome card sets z_index 200; keep the progress block above it.
	for node in [search_label, found_count_label, progress_bar, connection_hint]:
		node.z_index = 201
	search_label.text = heading
	search_label.add_theme_color_override('font_color', Color(1.0, 0.84, 0.53))
	# The percentage, stage and time share one line under the bar.
	found_count_label.text = ''
	found_count_label.visible = show_ready
	connection_hint.text = '0% · Подготовка боя · 0.0 с'
	progress_bar.value = 0.0
	# The "found" row is gone here, so the group closes up: heading, scale and
	# the percent line stay one block at the bottom edge.
	_layout_bottom_block()


func _on_tutorial_warmup_progress(percent: float, elapsed: float, stage: String) -> void:
	progress_bar.value = clampf(percent, 0.0, 100.0)
	var stage_text := stage.strip_edges()
	if stage_text.is_empty():
		stage_text = 'Подготовка'
	connection_hint.text = '%d%% · %s · %.1f с' % [
		int(round(percent)), stage_text, maxf(0.0, elapsed)
	]


func _on_tutorial_warmup_finished() -> void:
	if not warmup_active:
		return
	warmup_active = false
	tutorial_warmup_token += 1
	var report: Dictionary = {}
	if warmup_flow != null and is_instance_valid(warmup_flow):
		report = warmup_flow.get('report') as Dictionary
		_keep_battle_assets(warmup_flow.get('retained_resources'))
		warmup_flow.queue_free()
		warmup_flow = null
	warmup_failed = bool(report.get('failed', false))
	if warmup_failed:
		# A broken warmup must not trap the player here: Main opens without it
		# and game.gd runs its own tutorial warmup.
		connection_hint.text = 'Открываем обучение'
	else:
		# game.gd skips its own expensive tutorial warmup.
		get_tree().set_meta('battle_prewarmed', true)
		progress_bar.value = 100.0
		connection_hint.text = '100% · Готово'
	_open_tutorial_main()


func _open_tutorial_main() -> void:
	warmup_active = false
	get_tree().set_meta('warmup_pending', false)
	# No parallel preload was started: WarmupFlow already loaded Main.tscn,
	# so this opens from the warm resource cache.
	var error := get_tree().change_scene_to_file(MATCH_PATH)
	if error != OK:
		push_error('Could not open the tutorial scene: %s' % error_string(error))


## Waits for the warmup before switching to Main, but only up to the budget.
## Called after the match is found; the search screen keeps showing progress.
func _wait_for_battle_warmup() -> void:
	if not warmup_active:
		return
	if is_instance_valid(warmup_stage_label):
		warmup_stage_label.text = 'Матч найден · догреваем бой'
	while warmup_active:
		if not is_inside_tree():
			return
		if Time.get_ticks_msec() - warmup_started_ms > int(warmup_budget_seconds * 1000.0):
			# Do not hang the player on a warmup that is too slow: start the
			# match now and let game.gd do its own first-frame warmup.
			_cancel_battle_warmup()
			_start_match_scene_loading()
			return
		await get_tree().process_frame


func _start_network_flow() -> void:
	no_network = false
	fill_with_bots = true
	wait_seconds_left = NETWORK_WAIT_SECONDS
	network_flow_started_msec = Time.get_ticks_msec()
	network_join_confirmed = false
	# The countdown starts only when the server sends the lobby state, so it
	# is always the real time until the match starts.
	wait_countdown_active = false
	connection_hint.text = '\u041f\u043e\u0434\u043a\u043b\u044e\u0447\u0430\u0435\u043c\u0441\u044f \u043a \u0441\u0435\u0440\u0432\u0435\u0440\u0443...'
	if not NetworkManager.connection_succeeded.is_connected(_on_network_connected):
		NetworkManager.connection_succeeded.connect(_on_network_connected)
	if not NetworkManager.connection_failed.is_connected(_on_network_failed):
		NetworkManager.connection_failed.connect(_on_network_failed)
	if not NetworkManager.remote_player_joined.is_connected(_on_network_player_joined):
		NetworkManager.remote_player_joined.connect(_on_network_player_joined)
	if not NetworkManager.match_started.is_connected(_on_network_match_started):
		NetworkManager.match_started.connect(_on_network_match_started)
	if not NetworkManager.match_loading_progress.is_connected(_on_match_loading_progress):
		NetworkManager.match_loading_progress.connect(_on_match_loading_progress)
	if not NetworkManager.match_began.is_connected(_on_match_began):
		NetworkManager.match_began.connect(_on_match_began)
	if not NetworkManager.match_takeover_received.is_connected(_on_match_takeover):
		NetworkManager.match_takeover_received.connect(_on_match_takeover)
	if not NetworkManager.disconnected.is_connected(_on_battle_loading_disconnected):
		NetworkManager.disconnected.connect(_on_battle_loading_disconnected)
	if not NetworkManager.lobby_state_received.is_connected(_on_lobby_state):
		NetworkManager.lobby_state_received.connect(_on_lobby_state)
	var hero_class := clampi(int(get_tree().get_meta('selected_class', 0)), 0, 2)
	var error := NetworkManager.connect_to_server(
		hero_class,
		0,
		MetaProgression.player_nickname,
		MetaProgression.player_id
	)
	if error != OK:
		_on_network_failed('Не удалось начать подключение')


func _on_network_connected() -> void:
	if transition_started:
		return
	connection_hint.text = '\u041f\u043e\u0438\u0441\u043a \u0438\u0433\u0440\u043e\u043a\u043e\u0432...'
	if not network_player_slots.has(-1):
		for slot_index in range(SLOTS_PER_TEAM):
			if team_slots[0][slot_index]['state'] == 'searching':
				var local_class := clampi(int(get_tree().get_meta('selected_class', 0)), 0, 2)
				var local_name := MetaProgression.player_nickname
				if local_name.is_empty():
					local_name = 'Игрок'
				var local_key: String = ['warrior', 'mage', 'fairy'][local_class]
				# The slot is not assigned to a side yet: show the last look, the
				# same body the lobby showed before the search.
				var local_skin := MetaProgression.get_equipped_skin(local_key)
				var local_dark_skin := MetaProgression.get_equipped_skin(local_key, SkinCatalog.SIDE_DARK)
				_set_slot_entry(0, slot_index, local_name, local_class, false, local_skin, local_dark_skin)
				network_player_slots[-1] = true
				break


func _on_network_player_joined(player_id: int, info: Dictionary) -> void:
	if transition_started or network_player_slots.has(player_id):
		return
	var team := clampi(int(info.get('team', 0)), 0, 1)
	var slot_index := -1
	for index in range(SLOTS_PER_TEAM):
		if team_slots[team][index]['state'] == 'searching':
			slot_index = index
			break
	if slot_index < 0:
		for other_team in range(2):
			for index in range(SLOTS_PER_TEAM):
				if team_slots[other_team][index]['state'] == 'searching':
					team = other_team
					slot_index = index
					break
			if slot_index >= 0:
				break
	if slot_index < 0:
		return
	var class_index := clampi(int(info.get('class', 0)), 0, 2)
	var player_name := String(info.get('name', 'Игрок'))
	_set_slot_entry(
		team, slot_index, player_name, class_index, false,
		int(info.get('skin_id', 0)), int(info.get('dark_skin_id', 0))
	)
	network_player_slots[player_id] = true
	# Сервер перезапускает таймер ботов на каждом входе — держим
	# обратный отсчёт синхронным, иначе он врёт игроку.
	wait_seconds_left = NETWORK_WAIT_SECONDS
	wait_countdown_active = true


## "Тестовая комната: owner" / "… · открыта". The line is server-confirmed
## (test_room is only set from room_joined/lobby_state), so a launch URL alone
## can never make it appear. Empty when the room is not confirmed.
static func private_room_status_text(test_room: bool, code: String, open: bool) -> String:
	if not test_room:
		return ""
	if code.is_empty():
		return 'Тестовая комната'
	if open:
		return 'Тестовая комната: %s · открыта' % code
	return 'Тестовая комната: %s' % code


func _update_private_room_indicator() -> void:
	if room_code_label == null:
		return
	room_code_label.text = private_room_status_text(
		NetworkManager.test_room,
		NetworkManager.test_room_code,
		NetworkManager.test_room_open
	)
	room_code_label.visible = not room_code_label.text.is_empty()


func _on_lobby_state(players: Array, starts_in_ms: int) -> void:
	network_join_confirmed = true
	if transition_started or battle_loading:
		return
	_fill_lobby_slots(players)
	network_player_slots.clear()
	_update_private_room_indicator()
	if NetworkManager.test_room and NetworkManager.test_room_open:
		# The host starts the test room by hand: no countdown, no bot fill.
		wait_countdown_active = false
		_show_test_room_wait(players.size())
		return
	_hide_test_room_wait()
	wait_seconds_left = maxf(0.0, float(starts_in_ms) / 1000.0)
	wait_countdown_active = true
	if starts_in_ms <= 0:
		search_label.text = 'Бой начинается...'
	else:
		search_label.text = 'Бой начнётся через %d сек' % int(ceil(wait_seconds_left))


## Test room waiting state: the host sees the start button, everyone else sees
## "Ожидание хоста · N/6". Both count the real humans in the room.
func _show_test_room_wait(count: int) -> void:
	test_room_count = count
	test_room_waiting = true
	var host := NetworkManager.is_host
	if start_button != null and is_instance_valid(start_button):
		start_button.visible = host
		start_button.disabled = false
		start_button.text = 'НАЧАТЬ БОЙ (%d/6)' % count
	if host:
		search_label.text = 'Комната открыта · %d/6' % count
		connection_hint.text = 'Ждём игроков · боты доберут остальных'
	else:
		search_label.text = 'Ожидание хоста · %d/6' % count
		connection_hint.text = 'Хост начнёт бой, когда все соберутся'
	# The start button owns the tip slot; the tips would sit under it.
	_set_search_tips_visible(not host)


func _hide_test_room_wait() -> void:
	if start_button != null and is_instance_valid(start_button):
		start_button.visible = false
	if test_room_waiting:
		test_room_waiting = false
		# The room became ordinary (the host left): the countdown takes over.
		connection_hint.text = 'Ожидание игроков'
	_set_search_tips_visible(true)


func _set_search_tips_visible(visible_now: bool) -> void:
	if tip_caption_label != null and is_instance_valid(tip_caption_label):
		tip_caption_label.visible = visible_now
	if tip_label != null and is_instance_valid(tip_label):
		tip_label.visible = visible_now


func _on_start_test_room_pressed() -> void:
	if start_button == null or not is_instance_valid(start_button):
		return
	start_button.disabled = true
	start_button.text = 'НАЧИНАЕМ...'
	NetworkManager.request_test_room_start()
	# A lost or refused command must not leave the host without the button.
	# A child timer dies with the screen, so no callback outlives the scene.
	if start_retry_timer == null:
		start_retry_timer = Timer.new()
		start_retry_timer.one_shot = true
		start_retry_timer.wait_time = 5.0
		start_retry_timer.timeout.connect(_on_start_retry_timeout)
		add_child(start_retry_timer)
	start_retry_timer.start()


func _on_start_retry_timeout() -> void:
	if transition_started:
		return
	if start_button != null and is_instance_valid(start_button) and start_button.visible and start_button.disabled:
		start_button.disabled = false
		start_button.text = 'НАЧАТЬ БОЙ (%d/6)' % test_room_count


func _fill_lobby_slots(players: Array) -> void:
	for team_index in range(2):
		for slot_index in range(SLOTS_PER_TEAM):
			var slot: Dictionary = team_slots[team_index][slot_index]
			slot['state'] = 'searching'
			_apply_slot_visual(team_index, slot_index)
	var team_counts := [0, 0]
	for entry in players:
		if not entry is Dictionary:
			continue
		var team := clampi(int(entry.get('team', 0)), 0, 1)
		if team_counts[team] >= SLOTS_PER_TEAM:
			continue
		var slot_index: int = team_counts[team]
		team_counts[team] += 1
		var class_index := clampi(int(entry.get('class', 0)), 0, 2)
		var entry_name := String(entry.get('name', 'Игрок'))
		_set_slot_entry(
			team, slot_index, entry_name, class_index, bool(entry.get('bot', false)),
			int(entry.get('skin_id', 0)), int(entry.get('dark_skin_id', 0))
		)


func _on_network_match_started(room_id: int, _host_id: int, players: Array) -> void:
	network_join_confirmed = true
	if transition_started or battle_loading:
		return
	network_player_slots.clear()
	wait_countdown_active = false
	if start_button != null and is_instance_valid(start_button):
		start_button.visible = false
	get_tree().set_meta('network_play', true)
	get_tree().set_meta('tutorial_mode', false)
	get_tree().set_meta('selected_class', NetworkManager.local_class)
	get_tree().set_meta('selected_team', NetworkManager.assigned_team)
	get_tree().set_meta('network_host', NetworkManager.is_host)
	get_tree().set_meta('network_room_id', room_id)
	get_tree().set_meta('network_match_players', players)
	if NetworkManager.server_protocol < 5:
		# Legacy server: it starts the fight itself and has no match_begin.
		_legacy_network_transition(players)
		return
	# Battle loading phase: always show the loading card after match_start,
	# even when the warmup was already done on the search screen.
	battle_loading = true
	battle_begin_received = false
	battle_ready_sent = false
	battle_ready_count = 0
	battle_ready_total = maxi(1, players.size())
	battle_loading_started_ms = Time.get_ticks_msec()
	# A card pass from an earlier room must never tell the next match scene that
	# its warms are done. game.gd trusts this flag only for a network match.
	get_tree().set_meta('battle_card_warmed', false)
	_show_loading_card('ЗАГРУЗКА БОЯ', true)
	search_label.text = 'ЗАГРУЗКА БОЯ'
	if not warmup_active:
		# The search screen already finished the warmup: only the Main.tscn
		# handoff is left, so do not show a zero bar while it happens.
		progress_bar.value = 90.0
		connection_hint.text = '90% · Подготовка боя'
	_update_battle_loading_status()
	_prepare_battle_loading()


## Old server path (protocol < 5): the match starts on match_start, as before.
func _legacy_network_transition(players: Array) -> void:
	transition_started = true
	_fill_lobby_slots(players)
	_fill_open_slots_with_bots()
	progress_bar.value = 100.0
	found_count_label.text = '\u0421\u043e\u0441\u0442\u0430\u0432 \u0441\u043e\u0431\u0440\u0430\u043d: 6 / 6'
	search_label.text = '\u041c\u0430\u0442\u0447 \u043d\u0430\u0439\u0434\u0435\u043d!'
	connection_hint.text = '\u041a\u043e\u043c\u0430\u043d\u0434\u044b \u0433\u043e\u0442\u043e\u0432\u044b \u043a \u0431\u043e\u044e'
	_transition_when_ready()


## Finishes the warmup and the Main.tscn load behind the battle loading card,
## warms the rest of the match there, and only then announces readiness. The
## card stays until match_begin.
func _prepare_battle_loading() -> void:
	if battle_prepare_running:
		return
	battle_prepare_running = true
	# Let the card draw before the warmup finishes on a fast machine.
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_inside_tree() or transition_started:
		return
	await _wait_for_battle_warmup()
	if not is_inside_tree() or transition_started:
		return
	_start_match_scene_loading()
	var load_deadline := Time.get_ticks_msec() + MATCH_LOAD_TIMEOUT_MSEC
	while not load_failed and match_scene == null:
		_poll_match_scene_load()
		if load_failed or match_scene != null:
			break
		if transition_started:
			break
		if Time.get_ticks_msec() > load_deadline:
			# The threaded load never resolved: fail instead of awaiting forever.
			push_warning('Match scene load timed out')
			load_failed = true
			break
		await get_tree().process_frame
	if not is_inside_tree() or transition_started:
		return
	if load_failed:
		_on_network_failed('Не удалось загрузить бой')
		return
	if battle_begin_received and not battle_ready_sent:
		# The server already timed out on this client while the scene loaded.
		# Do not spend another 5-7 s warming: announce readiness now and let
		# match_takeover / the resent match_begin open the fight.
		_send_battle_ready()
		return
	# Warm on the card and only then announce readiness. Order matters: ready
	# first made the server answer match_begin at once, the card closed after
	# ~1 s and none of the remaining work below ever ran.
	await _warm_battle_card(BATTLE_CARD_WARM_MIN_SECONDS, BATTLE_CARD_WARM_MAX_SECONDS)
	if not is_inside_tree() or transition_started:
		return
	_send_battle_ready()
	# Either match_begin already arrived during the hold (server timeout, or the
	# room was ready early) or it comes now. Nothing is left to do: the card
	# stands on its last value until the match opens.


## Holds the battle card for min_sec..max_sec and spends the hold on the work
## that would otherwise land in the first fight frames:
##   * the WarmScheduler's remaining queue (the dark skins 5/6/7, their
##     weapon/shield meshes, props and VFX the search screen did not reach);
##   * one RemotePlayer puppet per RemoteWarmBodies.BODIES entry, drawn in a
##     hidden warm world (body, fallback gear, name tag, HP bar, attack/run/
##     death clips), plus the tinted hit scenes in the same flat match
##     environment.
## The scheduler advances one unit per frame on its own, so it runs under the
## puppet loop. min_sec is the floor the player sees; max_sec and match_begin
## cut the hold short, and a takeover mid-warm is honoured at the next frame.
##
## Only a pass that reaches its floor with the queue and every body finished
## raises `battle_card_warmed` on the SceneTree; game.gd then skips its copies
## of the same warms. A card cut short by match_begin leaves the old full warm
## in the match scene intact.
func _warm_battle_card(min_sec := 10.0, max_sec := 12.0) -> void:
	var started := Time.get_ticks_msec()
	var min_ms := int(min_sec * 1000.0)
	var max_ms := int(max_sec * 1000.0)
	_card_warm_progress(90.0, 'Прогрев боя…')
	var scheduler := get_node_or_null('/root/WarmScheduler')
	var scheduler_running := false
	if scheduler != null and scheduler.has_method('begin_remaining'):
		# Poll `is_remaining()` instead of awaiting the autoload: a coroutine
		# called through Object.call is not reliably awaitable (same contract
		# WarmupFlow uses). Its deadline is the card ceiling.
		scheduler_running = bool(scheduler.call(
			'begin_remaining',
			self,
			(started + max_ms) * 1000,
			Callable(self, '_on_card_warm_step')
		))
	var bodies_drawn := 0
	if not battle_begin_received and not transition_started:
		# The puppets are the brief's core: skins 5/6/7 plus their gear. Their
		# budget is what is left of the ceiling; the scheduler keeps running
		# meanwhile because it owns its one-unit-per-frame loop.
		var budget := maxi(1000, max_ms - (Time.get_ticks_msec() - started))
		bodies_drawn = int(await RemoteWarmBodies.warm_bodies(self, budget))
		_card_warm_progress(97.5, 'Прогрев кукол')
	# Floor: the card must not blink through on a fast machine. Break as soon as
	# the floor is reached with nothing left for the scheduler to do, and always
	# at the ceiling.
	while is_inside_tree() and not transition_started and not battle_begin_received:
		var elapsed := Time.get_ticks_msec() - started
		if elapsed >= max_ms:
			break
		if elapsed >= min_ms:
			if not scheduler_running or scheduler == null or not bool(scheduler.call('is_remaining')):
				break
		await get_tree().process_frame
	var queue_done := scheduler != null and (
		not scheduler_running or not bool(scheduler.call('is_remaining'))
	)
	if scheduler_running and scheduler != null and bool(scheduler.call('is_remaining')):
		# The hold ended before the queue did (ceiling, match_begin or a
		# takeover): stop the hidden draw now instead of leaving it running
		# behind the match.
		scheduler.call('leave_scene', self)
	_card_warm_progress(100.0, 'Прогрев боя 100%')
	# The scene is still instantiated at match_begin, so the flag must only be
	# raised for a card that finished on its own with the whole set drawn.
	if is_inside_tree() and not transition_started and not battle_begin_received \
			and queue_done \
			and bodies_drawn >= int(RemoteWarmBodies.BODIES.size()):
		get_tree().set_meta('battle_card_warmed', true)
		print('[LOAD] battle card warmed: bodies=%d queue=done' % bodies_drawn)


## Scheduler step callback for the card: the bar used to jump 90 -> 100 with no
## sign of work, so a long dark-skin step looked like a frozen screen.
func _on_card_warm_step(done: int, total: int) -> void:
	var ratio := float(done) / float(maxi(1, total))
	var value := 90.0 + 10.0 * ratio
	_card_warm_progress(value, 'Прогрев боя %d%%' % int(round(value)))


## Writes the card bar. `value` is the bar percent (90..100 on this card); it is
## never allowed to move backwards, so the scheduler's step ratio and the puppet
## stage cannot make the bar twitch.
func _card_warm_progress(value: float, hint: String) -> void:
	if progress_bar != null and is_instance_valid(progress_bar):
		progress_bar.value = maxf(progress_bar.value, clampf(value, 0.0, 100.0))
	if connection_hint != null and is_instance_valid(connection_hint) and not battle_ready_sent:
		connection_hint.text = hint


func _send_battle_ready() -> void:
	if battle_ready_sent or not network_flow:
		return
	battle_ready_sent = true
	NetworkManager.send_client_ready()
	print('[LOAD] ready sent')
	if progress_bar.value < 100.0:
		progress_bar.value = 100.0
	_update_battle_loading_status()


func _on_match_loading_progress(ready: int, total: int) -> void:
	battle_ready_count = maxi(0, ready)
	battle_ready_total = maxi(1, total)
	if battle_loading:
		_update_battle_loading_status()


func _update_battle_loading_status() -> void:
	if not battle_loading:
		return
	if found_count_label != null and is_instance_valid(found_count_label):
		found_count_label.visible = true
		found_count_label.text = 'Игроки готовы %d/%d' % [battle_ready_count, battle_ready_total]
	if not battle_ready_sent:
		return
	if battle_ready_count < battle_ready_total:
		connection_hint.text = 'Ожидание игроков…'
	else:
		connection_hint.text = 'Все готовы · бой начинается'


## Shared start: all ready clients open the match scene at once. game.gd holds
## the first live frame until this exact local instant, so network jitter does
## not turn into a staggered start.
func _on_match_began(start_at_ms: int, server_now_ms: int, players: Array) -> void:
	if not battle_loading or transition_started:
		return
	battle_begin_received = true
	if not battle_ready_sent:
		# The server timed out while this client was still loading. It keeps
		# this socket and the bot in its slot; match_takeover will open the
		# match the moment the preparation finishes.
		return
	var delay_ms := clampi(start_at_ms - server_now_ms, 0, 7000)
	battle_start_local_ms = Time.get_ticks_msec() + delay_ms
	print('[LOAD] begin at=%d start_at=%d' % [battle_start_local_ms, start_at_ms])
	get_tree().set_meta('network_start_local_ms', battle_start_local_ms)
	get_tree().set_meta('network_match_players', players)
	_open_match_scene()


## Late entry: the server gave this client back the bot that played its slot
## while the scene was loading. The state is applied to the local hero in
## game.gd, so HP, position and cooldowns continue instead of a fresh spawn.
func _on_match_takeover(payload: Dictionary) -> void:
	if not battle_loading or transition_started:
		return
	var slot := int(payload.get('slot', -1))
	if slot < 0:
		var takeover_bot := int(payload.get('bot_id', 0))
		if takeover_bot < 0:
			slot = -takeover_bot - 1
		else:
			slot = _slot_in_players(payload.get('match_players', []), NetworkManager.local_peer_id)
	print('[LOAD] takeover slot=%d' % slot)
	battle_ready_sent = true
	# A takeover used to open the match with no countdown at all, so the late
	# player was dropped straight into live play. The server now sends the
	# shared start instant with the takeover: keep the remaining window (clamped
	# to 1-7 s so clock skew cannot stretch or erase it), and without it fall
	# back to a full local countdown.
	var takeover_start_at := int(payload.get('start_at_ms', 0))
	var takeover_server_now := int(payload.get('server_now_ms', 0))
	if takeover_start_at > 0:
		var takeover_delay := clampi(takeover_start_at - takeover_server_now, 1000, 7000)
		battle_start_local_ms = Time.get_ticks_msec() + takeover_delay
	else:
		battle_start_local_ms = Time.get_ticks_msec() + 5000
	var players: Variant = payload.get('match_players', [])
	get_tree().set_meta('network_start_local_ms', battle_start_local_ms)
	get_tree().set_meta('network_takeover', payload)
	get_tree().set_meta('network_match_players', players if players is Array else [])
	get_tree().set_meta('selected_class', NetworkManager.local_class)
	get_tree().set_meta('selected_team', NetworkManager.assigned_team)
	get_tree().set_meta('network_host', NetworkManager.is_host)
	_open_match_scene()


func _slot_in_players(players: Variant, player_id: int) -> int:
	if not players is Array:
		return -1
	for entry in players:
		if entry is Dictionary and int(entry.get('id', 0)) == player_id:
			return int(entry.get('slot', -1))
	return -1


func _on_battle_loading_disconnected() -> void:
	if not network_flow or transition_started or not battle_loading:
		return
	_on_network_failed('Соединение с сервером потеряно')


## The scene is already loaded by the time ready is sent; change to it now.
## The shared start instant travels in the meta and is enforced by game.gd.
func _open_match_scene() -> void:
	if transition_started:
		return
	transition_started = true
	if match_scene != null:
		var result := get_tree().change_scene_to_packed(match_scene)
		if result != OK:
			push_error('Could not open match scene: %s' % error_string(result))
		return
	var fallback_result := get_tree().change_scene_to_file(MATCH_PATH)
	if fallback_result != OK:
		push_error('Could not open match scene: %s' % error_string(fallback_result))


func _on_network_failed(reason: String) -> void:
	if transition_started:
		return
	transition_started = true
	wait_countdown_active = false
	# A rejected/ignored join left the socket OPEN with no room. The next Play
	# reused that socket, sent no join and waited on "Подключаемся…" forever.
	# Close it here so the back button really returns to a clean lobby.
	NetworkManager.disconnect_from_server(false)
	# The player stays on the error screen; do not keep the hidden arena and
	# viewport alive behind it.
	_cancel_battle_warmup()
	search_label.text = '\u0421\u0435\u0440\u0432\u0435\u0440 \u043d\u0435\u0434\u043e\u0441\u0442\u0443\u043f\u0435\u043d'
	connection_hint.text = '\u041d\u0435 \u0443\u0434\u0430\u043b\u043e\u0441\u044c \u043f\u043e\u0434\u043a\u043b\u044e\u0447\u0438\u0442\u044c\u0441\u044f: %s' % reason
	for spinner in searching_spinners:
		if is_instance_valid(spinner):
			spinner.visible = false
	# The back button occupies the tip slot; the tip would otherwise be drawn
	# underneath it. Hide the optional tip rows on the failure state.
	if tip_caption_label != null:
		tip_caption_label.visible = false
	if tip_label != null:
		tip_label.visible = false
	# "Игроки найдены: 0 / 6" is meaningless here and the failure reason needs
	# the whole footer width: the stage line becomes one centred row.
	if found_count_label != null:
		found_count_label.visible = false
	_add_back_button()
	_layout_bottom_block()


func _add_back_button() -> void:
	if back_button != null:
		return
	back_button = Button.new()
	back_button.text = '\u0412 \u041b\u041e\u0411\u0411\u0418'
	back_button.custom_minimum_size = Vector2(200, 46)
	back_button.add_theme_font_override('font', FONT)
	back_button.add_theme_font_size_override('font_size', _fs(20))
	# Above the Welcome card (z_index 200) when the failure happens on the
	# battle loading card, invisible-but-present otherwise.
	back_button.z_index = 201
	back_button.pressed.connect(func() -> void: get_tree().change_scene_to_file('res://scenes/Lobby.tscn'))
	add_child(back_button)
	# Sits in the tip slot above the bottom progress group (see
	# _layout_back_button): the old 0.91/0.94 anchors landed on the scale now.
	_layout_back_button(maxf(1.0, get_viewport_rect().size.y))


## Host-only start control of an open test room. It shares the tip slot with
## the failure back button; only one of the two is ever visible.
func _add_start_button() -> void:
	if start_button != null:
		return
	start_button = Button.new()
	start_button.name = 'TestRoomStart'
	start_button.text = '\u041d\u0410\u0427\u0410\u0422\u042c \u0411\u041e\u0419 (1/6)'
	start_button.custom_minimum_size = Vector2(280, 46)
	start_button.mouse_filter = Control.MOUSE_FILTER_STOP
	start_button.add_theme_font_override('font', FONT_BOLD)
	start_button.add_theme_font_size_override('font_size', _fs(20))
	start_button.add_theme_color_override('font_color', Color(0.16, 0.1, 0.02))
	start_button.add_theme_color_override('font_hover_color', Color(0.1, 0.06, 0.01))
	start_button.add_theme_color_override('font_pressed_color', Color(0.1, 0.06, 0.01))
	start_button.add_theme_color_override('font_disabled_color', Color(0.32, 0.24, 0.1))
	start_button.add_theme_stylebox_override(
		'normal', _progress_style(Color(0.9, 0.7, 0.34), Color(1.0, 0.87, 0.58))
	)
	start_button.add_theme_stylebox_override(
		'hover', _progress_style(Color(0.98, 0.8, 0.44), Color(1.0, 0.92, 0.68))
	)
	start_button.add_theme_stylebox_override(
		'pressed', _progress_style(Color(0.8, 0.62, 0.28), Color(0.95, 0.8, 0.5))
	)
	start_button.add_theme_stylebox_override(
		'disabled', _progress_style(Color(0.35, 0.3, 0.2), Color(0.55, 0.48, 0.34))
	)
	start_button.visible = false
	start_button.pressed.connect(_on_start_test_room_pressed)
	add_child(start_button)
	_layout_start_button(maxf(1.0, get_viewport_rect().size.y))

func _process(delta: float) -> void:
	if transition_started:
		return
	if battle_loading:
		# The battle loading card only keeps the scene load alive; readiness
		# and the shared start instant are handled by the network signals.
		_poll_match_scene_load()
		if Time.get_ticks_msec() - battle_loading_started_ms > BATTLE_LOADING_TIMEOUT_MS:
			_on_network_failed('Бой не начался')
		return
	if tutorial_mode:
		# Tutorial loading: only WarmupFlow drives this screen — no search,
		# no countdown, no bot slots.
		_poll_match_scene_load()
		return
	if (
		network_flow
		and not network_join_confirmed
		and Time.get_ticks_msec() - network_flow_started_msec > NETWORK_JOIN_TIMEOUT_MSEC
	):
		# The join was rejected or silently lost: no lobby_state/match_start is
		# coming, so waiting longer can only leave the player on this screen.
		_on_network_failed('Сервер не ответил на запрос поиска')
		return
	if network_flow and wait_countdown_active:
		wait_seconds_left = maxf(0.0, wait_seconds_left - delta)
		var seconds_left := int(ceil(wait_seconds_left))
		if seconds_left > 0:
			search_label.text = 'Бой начнётся через %d сек' % seconds_left
		else:
			search_label.text = 'Бой начинается...'
			wait_countdown_active = false
	tip_timer += delta
	if tip_timer >= 10.0:
		tip_timer = 0.0
		_advance_tip()
	for spinner in searching_spinners:
		if is_instance_valid(spinner) and spinner.visible:
			spinner.rotation += delta * 4.5
	if not network_flow:
		elapsed = minf(elapsed + delta, SEARCH_SECONDS)
		if elapsed >= next_player_time and simulated_players_added < SIMULATED_TARGET:
			_add_simulated_player()
			next_player_time = elapsed + randf_range(1.0, 2.0)
		if elapsed >= SEARCH_SECONDS:
			_complete_match_search()
	_update_search_progress()
	_poll_match_scene_load()

func _start_match_scene_loading() -> void:
	if match_load_requested or match_scene != null or load_failed:
		return
	match_load_requested = true
	_prefetch_battle_audio()
	# WarmupFlow has already loaded Main.tscn once. If it is still in the
	# resource cache, take that PackedScene instead of reading the scene a
	# second time; otherwise load it now, sequentially — never in parallel
	# with the warmup. Only a warmup that failed before its first step leaves
	# the cache cold.
	if ResourceLoader.has_cached(MATCH_PATH):
		match_scene = load(MATCH_PATH) as PackedScene
		if match_scene == null:
			load_failed = true
		return
	var request_error := ResourceLoader.load_threaded_request(MATCH_PATH)
	if request_error != OK and request_error != ERR_BUSY:
		load_failed = true
	_poll_match_scene_load()

## Battle audio for the paths that skip WarmupFlow (direct tutorial entry,
## probes, editor previews). The warmup stage preloads and keeps the same list
## itself; here it is only requested, which already takes the read off the
## match's first frame.
func _prefetch_battle_audio() -> void:
	if warmup_flow != null or warmup_active:
		return
	for path in BATTLE_AUDIO.stream_paths():
		ResourceLoader.load_threaded_request(String(path))

func _poll_match_scene_load() -> void:
	# Nothing to poll until a threaded request exists: asking for the status
	# of a path that was never requested returns THREAD_LOAD_INVALID_RESOURCE
	# and would mark the load as failed.
	if not match_load_requested or match_scene != null or load_failed:
		return
	var status := ResourceLoader.load_threaded_get_status(MATCH_PATH)
	if status == ResourceLoader.THREAD_LOAD_LOADED:
		match_scene = ResourceLoader.load_threaded_get(MATCH_PATH) as PackedScene
		if match_scene == null:
			load_failed = true
	elif status == ResourceLoader.THREAD_LOAD_FAILED or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		load_failed = true

func _use_bot_fallback() -> void:
	no_network = true
	fill_with_bots = true
	if connection_hint != null:
		connection_hint.text = '\u0421\u0435\u0440\u0432\u0435\u0440 \u043d\u0435 \u0438\u0441\u043f\u043e\u043b\u044c\u0437\u0443\u0435\u0442\u0441\u044f - \u0438\u0433\u0440\u0430 \u0441 \u0431\u043e\u0442\u0430\u043c\u0438'

func _add_simulated_player() -> void:
	var counts := [_team_player_count(0), _team_player_count(1)]
	var team_index := 0 if counts[0] < counts[1] else 1
	if counts[0] == counts[1]:
		team_index = randi_range(0, 1)
	var available: Array[int] = []
	for index in range(SLOTS_PER_TEAM):
		if team_slots[team_index][index]['state'] == 'searching':
			available.append(index)
	if available.is_empty():
		team_index = 1 - team_index
		for index in range(SLOTS_PER_TEAM):
			if team_slots[team_index][index]['state'] == 'searching':
				available.append(index)
	if available.is_empty():
		return
	var slot_index: int = available.pick_random()
	_set_slot_player(team_index, slot_index, simulated_players_added + 1, randi_range(0, 2))
	simulated_players_added += 1

func _team_player_count(team_index: int) -> int:
	var count := 0
	for slot in team_slots[team_index]:
		if slot['state'] == 'player':
			count += 1
	return count

func _set_slot_player(team_index: int, slot_index: int, player_number: int, class_index: int) -> void:
	var slot: Dictionary = team_slots[team_index][slot_index]
	slot['state'] = 'player'
	slot['name'].text = '\u0418\u0433\u0440\u043e\u043a %04d' % player_number
	slot['portrait'].texture = _class_portrait(class_index)
	slot['class'].text = _slot_subtitle(class_index, false, 0)
	_apply_slot_visual(team_index, slot_index)

func _set_slot_entry(team_index: int, slot_index: int, player_name: String, class_index: int, is_bot: bool, skin_id := 0, dark_skin_id := 0) -> void:
	var slot: Dictionary = team_slots[team_index][slot_index]
	slot['state'] = 'bot' if is_bot else 'player'
	# Bot names already arrive as "БОТ 1234" from game/server: never stack a
	# second prefix ("БОТ · БОТ 1234"). Mirrors hero.gd.
	var slot_name := player_name
	if is_bot and not _has_bot_prefix(slot_name):
		slot_name = 'БОТ · ' + player_name
	slot['name'].text = slot_name
	# A skin card replaces the class face only when the skin is legal for the
	# slot's side. Two slots travel per player; the card uses the one for the
	# team the server placed this slot on. The side rule is applied here so a
	# Light card never shows a Dark skin.
	var slot_skin := dark_skin_id if team_index == 1 and dark_skin_id > 0 else skin_id
	var side_skin := SkinCatalog.effective_skin_id(int(slot_skin), team_index, class_index)
	slot['skin_id'] = side_skin
	slot['portrait'].texture = _skin_portrait(side_skin, class_index)
	var is_local := not is_bot and player_name == MetaProgression.player_nickname
	var level := _local_class_level(class_index) if is_local else 0
	slot['class'].text = _skin_subtitle(side_skin, class_index, is_bot, level)
	_apply_slot_visual(team_index, slot_index)


func _has_bot_prefix(name_text: String) -> bool:
	var upper := name_text.strip_edges().to_upper()
	return upper.begins_with('БОТ') or upper.begins_with('BOT')


func _class_portrait(index: int) -> Texture2D:
	match index:
		0: return WARRIOR
		1: return MAGE
		_: return FAIRY


## The skin's face when the slot wears a legal skin; the class face otherwise.
## The avatar frame is a square (KEEP_ASPECT_COVERED), so the tall 3:4 shop card
## (480x640) was cut into a torso. Same order as the lobby avatar
## (lobby.gd::_refresh_avatar): face -> card -> icon, then the class face.
func _skin_portrait(skin_id: int, class_index: int) -> Texture2D:
	var skin := SkinCatalog.get_item(skin_id)
	if skin.is_empty():
		return _class_portrait(class_index)
	var texture: Texture2D = null
	var face_path := String(skin.get('face', ''))
	if not face_path.is_empty():
		texture = load(face_path) as Texture2D
	if texture == null:
		var card_path := String(skin.get('card', ''))
		if not card_path.is_empty():
			texture = load(card_path) as Texture2D
	if texture == null:
		var icon_path := String(skin.get('icon', ''))
		if not icon_path.is_empty():
			texture = load(icon_path) as Texture2D
	return texture if texture != null else _class_portrait(class_index)


func _skin_subtitle(skin_id: int, class_index: int, is_bot: bool, level: int) -> String:
	var skin := SkinCatalog.get_item(skin_id)
	if not skin.is_empty():
		return String(skin.get('short_name', skin.get('name', _class_name(class_index))))
	return _slot_subtitle(class_index, is_bot, level)

func _class_name(index: int) -> String:
	match index:
		0: return '\u0412\u043e\u0438\u043d'
		1: return '\u041c\u0430\u0433'
		_: return '\u041e\u0445\u043e\u0442\u043d\u0438\u0446\u0430'

func _fill_open_slots_with_bots() -> void:
	for team_index in range(2):
		for slot_index in range(SLOTS_PER_TEAM):
			var slot: Dictionary = team_slots[team_index][slot_index]
			if slot['state'] != 'searching':
				continue
			var class_index := randi_range(0, 2)
			slot['state'] = 'bot'
			slot['name'].text = '\u0411\u041e\u0422 · \u0418\u0433\u0440\u043e\u043a %04d' % randi_range(1000, 9999)
			slot['portrait'].texture = _class_portrait(class_index)
			slot['class'].text = _slot_subtitle(class_index, true, 0)
			_apply_slot_visual(team_index, slot_index)

func _update_search_progress() -> void:
	var occupied := 0
	for team_index in range(2):
		for slot in team_slots[team_index]:
			if slot['state'] != 'searching':
				occupied += 1
	progress_bar.value = float(occupied) * 100.0 / 6.0
	found_count_label.text = '\u0418\u0433\u0440\u043e\u043a\u0438 \u043d\u0430\u0439\u0434\u0435\u043d\u044b: %d / 6' % occupied
	_update_team_counts()

func _complete_match_search() -> void:
	if transition_started:
		return
	transition_started = true
	_fill_open_slots_with_bots()
	progress_bar.value = 100.0
	found_count_label.text = '\u0421\u043e\u0441\u0442\u0430\u0432 \u0441\u043e\u0431\u0440\u0430\u043d: 6 / 6'
	search_label.text = '\u041c\u0430\u0442\u0447 \u043d\u0430\u0439\u0434\u0435\u043d!'
	connection_hint.text = '\u0418\u0433\u0440\u0430 \u0441 \u0431\u043e\u0442\u0430\u043c' if fill_with_bots or no_network else '\u041a\u043e\u043c\u0430\u043d\u0434\u044b \u0433\u043e\u0442\u043e\u0432\u044b \u043a \u0431\u043e\u044e'
	get_tree().set_meta('is_1v1', is_1v1)
	get_tree().set_meta('fill_with_bots', fill_with_bots or not is_1v1 or no_network)
	get_tree().set_meta('match_players', players)
	_transition_when_ready()

func _transition_when_ready() -> void:
	await get_tree().create_timer(1.1).timeout
	if not is_inside_tree():
		return
	# The match is already found; do not start it on a cold renderer. The
	# wait is bounded by warmup_budget_seconds so a slow device never hangs.
	await _wait_for_battle_warmup()
	if not is_inside_tree():
		return
	_start_match_scene_loading()
	var load_deadline := Time.get_ticks_msec() + MATCH_LOAD_TIMEOUT_MSEC
	while not load_failed and match_scene == null:
		_poll_match_scene_load()
		if load_failed or match_scene != null:
			break
		if not is_inside_tree():
			# Freed by a scene change from another path: stop waiting.
			return
		if Time.get_ticks_msec() > load_deadline:
			# Give up on the threaded load and fall through to the direct load
			# below, same as a failed threaded request.
			push_warning('Match scene load timed out')
			break
		await get_tree().process_frame
	if match_scene != null:
		var result := get_tree().change_scene_to_packed(match_scene)
		if result != OK:
			push_error('Could not open match scene: %s' % error_string(result))
	else:
		var fallback_result := get_tree().change_scene_to_file(MATCH_PATH)
		if fallback_result != OK:
			push_error('Could not open match scene: %s' % error_string(fallback_result))

func _advance_tip() -> void:
	tip_index = (tip_index + 1) % TIPS.size()
	var tween := create_tween()
	tween.tween_property(tip_label, 'modulate:a', 0.0, 0.16)
	tween.tween_callback(func() -> void: tip_label.text = TIPS[tip_index])
	tween.tween_property(tip_label, 'modulate:a', 1.0, 0.2)

func _build_screen() -> void:
	var background := TextureRect.new()
	background.name = 'LoadingBackground'
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.texture = BG
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	var shade := ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.015, 0.025, 0.055, 0.38)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	var logo := TextureRect.new()
	logo.name = 'GameLogo'
	logo.texture = LOGO
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	# The real rect is computed by _layout_header(): the logo takes the whole
	# free band above the title, which now sits on the column-heading row in
	# the gap between the two roster columns. These are only fallbacks.
	logo.anchor_left = 0.40
	logo.anchor_right = 0.60
	logo.anchor_top = 0.006
	logo.anchor_bottom = 0.20
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(logo)
	# The match-search screen carries no game logo (owner's request): the node
	# stays in the tree for _layout_header() and the probes, it is just hidden.
	logo.visible = false
	var mobile := DeviceProfile.mobile_ui
	var title := _make_label('\u041f\u041e\u0418\u0421\u041a \u041c\u0410\u0422\u0427\u0410', 22 if mobile else 25, Color(1.0, 0.84, 0.53))
	# Between the two column headings, centred in the free gap: the logo owns
	# the band above them (owner: logo as big as the band allows).
	title.anchor_left = 0.395
	title.anchor_right = 0.605
	title.anchor_top = 0.125 if mobile else 0.29
	title.anchor_bottom = 0.159 if mobile else 0.33
	add_child(title)
	title_label = title
	# Private room chip: a small corner line, so the owner never forgets which
	# key the launch URL put him in. Hidden unless the server confirmed one.
	room_code_label = _make_label('', 12 if mobile else 13, Color(0.72, 0.84, 1.0))
	room_code_label.name = 'RoomCode'
	room_code_label.anchor_left = 0.02
	room_code_label.anchor_right = 0.34
	room_code_label.anchor_top = 0.02
	room_code_label.anchor_bottom = 0.055
	room_code_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	room_code_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	room_code_label.visible = false
	add_child(room_code_label)
	_layout_header()
	_build_team_panel(0)
	_build_team_panel(1)
	_build_versus_badge()
	# The title above already names the screen: the big bottom line is a live
	# status only (countdown / match found / server error), never a second
	# "поиск матча" (owner: one source of information).
	search_label = _make_label('', 22 if mobile else 26, Color(1.0, 0.9, 0.7))
	search_label.anchor_left = 0.12
	search_label.anchor_right = 0.88
	# The whole progress group (heading, "found" line, scale and the
	# percent/stage line) is pinned to the bottom edge as one unit by
	# _layout_bottom_block(): the owner saw it hanging in the middle of the
	# phone screen. The values below are only the pre-layout fallback.
	search_label.anchor_top = 0.80
	search_label.anchor_bottom = 0.85
	add_child(search_label)
	found_count_label = _make_label('', 13 if mobile else 15, Color(0.88, 0.9, 0.98))
	found_count_label.anchor_left = 0.12
	found_count_label.anchor_right = 0.88
	found_count_label.anchor_top = 0.85
	found_count_label.anchor_bottom = 0.88
	# "Игроки найдены: N / 6" repeated the two "N/3" column counters and the
	# scale: one source is enough (owner: no duplicate text).
	found_count_label.visible = false
	add_child(found_count_label)
	progress_bar = ProgressBar.new()
	progress_bar.name = 'MatchProgress'
	progress_bar.anchor_left = 0.12
	progress_bar.anchor_right = 0.88
	progress_bar.anchor_top = 0.88
	progress_bar.anchor_bottom = 0.91
	progress_bar.max_value = 100.0
	progress_bar.show_percentage = false
	progress_bar.add_theme_stylebox_override('background', _progress_style(Color(0.025, 0.04, 0.075, 0.92), Color(0.72, 0.79, 0.9)))
	progress_bar.add_theme_stylebox_override('fill', _progress_style(Color(0.9, 0.7, 0.34), Color(1.0, 0.87, 0.58)))
	add_child(progress_bar)
	connection_hint = _make_label('\u041e\u0436\u0438\u0434\u0430\u043d\u0438\u0435 \u0438\u0433\u0440\u043e\u043a\u043e\u0432', 13 if mobile else 14, Color(0.78, 0.83, 0.93))
	connection_hint.anchor_left = 0.12
	connection_hint.anchor_right = 0.88
	connection_hint.anchor_top = 0.91
	connection_hint.anchor_bottom = 0.94
	add_child(connection_hint)
	# The useful tip sits above the progress group, so the scale can never
	# cover it: that is why the group could move all the way down.
	var caption := _make_label('\u041f\u041e\u041b\u0415\u0417\u041d\u042b\u0419 \u0421\u041e\u0412\u0415\u0422', 13 if mobile else 14, Color(1.0, 0.8, 0.42))
	caption.anchor_left = 0.12
	caption.anchor_right = 0.88
	caption.anchor_top = 0.72
	caption.anchor_bottom = 0.75
	add_child(caption)
	tip_caption_label = caption
	tip_label = _make_label(TIPS[0], 13 if mobile else 15, Color(0.96, 0.97, 1.0))
	tip_label.anchor_left = 0.08
	tip_label.anchor_right = 0.92
	tip_label.anchor_top = 0.75
	tip_label.anchor_bottom = 0.79
	tip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(tip_label)
	for team_index in range(2):
		for slot_index in range(SLOTS_PER_TEAM):
			_apply_slot_visual(team_index, slot_index)
	_add_start_button()
	_update_search_progress()
	_layout_bottom_block()

func _build_team_panel(team_index: int) -> void:
	var panel := PanelContainer.new()
	panel.name = 'LightTeamPanel' if team_index == 0 else 'DarkTeamPanel'
	_apply_team_panel_anchors(panel, team_index)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)
	panel.add_theme_stylebox_override('panel', _team_style(team_index, 12, 1.0))
	var layout := VBoxContainer.new()
	layout.name = 'TeamLayout'
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(layout)
	# Heading in the lobby language: an accent dash, the team name, a hairline
	# rule, then the slot counter in a small dim font.
	var heading_row := HBoxContainer.new()
	heading_row.name = 'TeamHeading'
	heading_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_child(heading_row)
	var accent := _team_accent(team_index)
	var dash := ColorRect.new()
	dash.name = 'HeadingDash'
	dash.color = accent
	dash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dash.custom_minimum_size = Vector2(18.0, 2.0)
	dash.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	heading_row.add_child(dash)
	var heading := _make_label(
		'\u0421\u0412\u0415\u0422' if team_index == 0 else '\u0422\u042c\u041c\u0410',
		15,
		_team_heading_color(team_index)
	)
	heading.name = 'TeamTitle'
	# Bold and bright: the thin violet "ТЬМА" on the dark plate was the worst
	# text on the screen (owner's shot).
	heading.add_theme_font_override('font', FONT_BOLD)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	heading_row.add_child(heading)
	var rule := ColorRect.new()
	rule.name = 'HeadingRule'
	rule.color = Color(accent.r, accent.g, accent.b, 0.26)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule.custom_minimum_size = Vector2(8.0, 1.0)
	rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rule.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	heading_row.add_child(rule)
	var count := _make_label('0/%d' % SLOTS_PER_TEAM, 14, Color(0.86, 0.89, 0.96, 0.8))
	count.name = 'TeamCount'
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	heading_row.add_child(count)
	team_panels.append(panel)
	team_heading_labels.append(heading)
	team_count_labels.append(count)
	team_slots[team_index] = []
	for slot_index in range(SLOTS_PER_TEAM):
		team_slots[team_index].append(_build_player_card(team_index, slot_index, layout))


func _build_versus_badge() -> void:
	# Small text badge between the columns — no medallion, no glow.
	var badge := PanelContainer.new()
	badge.name = 'VersusBadge'
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(badge)
	var label := _make_label('VS', 26, Color(1.0, 0.84, 0.53))
	label.name = 'VersusText'
	badge.add_child(label)
	versus_badge = badge
	# The tutorial card and the failure state hide `versus_label`.
	versus_label = badge


func _apply_team_panel_anchors(panel: PanelContainer, team_index: int) -> void:
	var mobile := DeviceProfile.mobile_ui
	# Mirrored columns: equal widths, equal outer margins, so the gap centre is
	# the screen centre and the VS badge lands exactly in the middle.
	panel.anchor_left = 0.035 if team_index == 0 else 0.605
	panel.anchor_right = 0.395 if team_index == 0 else 0.965
	# The phone roster starts higher than the desk one: its cards carry a face
	# and two text lines, and at 390 px tall the old 0.226 top left ~40 px per
	# card. The bottom stays at the tip-block line, the only free edge.
	panel.anchor_top = 0.125 if mobile else 0.29
	panel.anchor_bottom = 0.648 if mobile else 0.735


func _build_player_card(team_index: int, slot_index: int, parent: VBoxContainer) -> Dictionary:
	var card := PanelContainer.new()
	card.name = 'PlayerSlot_%d' % (slot_index + 1)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Containers never touch scale, so a card can pop in from 0.96 and keep its
	# slot: the pivot is refreshed whenever the card is re-measured.
	card.resized.connect(func() -> void: card.pivot_offset = card.size * 0.5)
	parent.add_child(card)

	var row := HBoxContainer.new()
	row.name = 'CardRow'
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(row)

	var avatar := PanelContainer.new()
	avatar.name = 'AvatarFrame'
	avatar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	avatar.clip_contents = true
	row.add_child(avatar)
	var portrait := TextureRect.new()
	portrait.name = 'ClassIcon'
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	portrait.visible = false
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	avatar.add_child(portrait)
	var spinner := SpinnerRing.new()
	avatar.add_child(spinner)
	searching_spinners.append(spinner)

	var column := VBoxContainer.new()
	column.name = 'CardText'
	column.add_theme_constant_override('separation', 0)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(column)
	var slot_name := _make_label('', 16, Color(0.96, 0.97, 1.0))
	slot_name.name = 'SlotName'
	slot_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	slot_name.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	slot_name.clip_text = true
	slot_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	slot_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# The project theme adds ~10 px of line spacing to every label; the roster
	# stacks two lines in one card, so it has to be dropped here.
	slot_name.add_theme_constant_override('line_spacing', 0)
	column.add_child(slot_name)
	var slot_class := _make_label('', 13, _team_accent_soft(team_index))
	slot_class.name = 'SlotClass'
	slot_class.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	slot_class.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	slot_class.clip_text = true
	slot_class.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	slot_class.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slot_class.add_theme_constant_override('line_spacing', 0)
	column.add_child(slot_class)

	return {
		'panel': card,
		'avatar': avatar,
		'portrait': portrait,
		'name': slot_name,
		'class': slot_class,
		'spinner': spinner,
		'state': 'searching',
	}


## Team palette. Light is the lobby gold with a cold-blue secondary; Dark is
## the violet-powder pair. Borders, dashes and the class line all come from
## here, so the two columns read as one palette.
func _team_accent(team_index: int) -> Color:
	return Color(1.0, 0.84, 0.53) if team_index == 0 else Color(0.70, 0.53, 1.0)


func _team_accent_soft(team_index: int) -> Color:
	return Color(0.74, 0.86, 1.0) if team_index == 0 else Color(0.84, 0.76, 1.0)


## Heading text colour: the team accent stays on the dash and the frame, the
## letters are lifted towards white so they read on the dark plate. Perceived
## lightness is 0.90 (СВЕТ) / 0.92 (ТЬМА) against a 0.039 plate: 10.7:1. The
## old violet was 0.63 (7.7:1) and looked dim at 14 px.
func _team_heading_color(team_index: int) -> Color:
	return Color(1.0, 0.90, 0.66) if team_index == 0 else Color(0.94, 0.89, 1.0)


func _team_card_bg(team_index: int) -> Color:
	return Color(0.043, 0.071, 0.125, 0.94) if team_index == 0 else Color(0.063, 0.094, 0.153, 0.94)


func _apply_slot_visual(team_index: int, slot_index: int) -> void:
	if team_index >= team_slots.size() or slot_index >= team_slots[team_index].size():
		return
	var slot: Dictionary = team_slots[team_index][slot_index]
	if not slot.has('panel'):
		return
	var card := slot['panel'] as PanelContainer
	var avatar := slot['avatar'] as PanelContainer
	var searching := String(slot['state']) == 'searching'
	card.add_theme_stylebox_override('panel', _card_style(team_index, not searching))
	avatar.add_theme_stylebox_override('panel', _avatar_style(team_index, not searching))
	(slot['portrait'] as TextureRect).visible = not searching
	(slot['spinner'] as Control).visible = searching
	(slot['class'] as Label).visible = not searching
	var name_label := slot['name'] as Label
	if searching:
		name_label.text = GHOST_SLOT_TEXT
		name_label.add_theme_font_size_override('font_size', _ghost_font())
		name_label.add_theme_color_override('font_color', Color(0.70, 0.76, 0.88, 0.72))
	else:
		var fonts := _roster_fonts()
		name_label.add_theme_font_size_override('font_size', fonts[0])
		name_label.add_theme_color_override('font_color', Color(0.96, 0.97, 1.0))
		_animate_card_in(card)
	_update_team_counts()


## A found player lands: fade in and a 0.96 → 1.0 pop, nothing else.
func _animate_card_in(card: Control) -> void:
	if not is_instance_valid(card):
		return
	card.pivot_offset = card.size * 0.5
	card.scale = Vector2(0.96, 0.96)
	card.modulate.a = 0.0
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(card, 'modulate:a', 1.0, CARD_IN_SECONDS).set_trans(Tween.TRANS_SINE)
	tween.tween_property(card, 'scale', Vector2.ONE, CARD_IN_SECONDS + 0.06).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _update_team_counts() -> void:
	for team_index in range(team_count_labels.size()):
		var label := team_count_labels[team_index]
		if not is_instance_valid(label) or team_index >= team_slots.size():
			continue
		var occupied := 0
		for slot in team_slots[team_index]:
			if String(slot['state']) != 'searching':
				occupied += 1
		label.text = '%d/%d' % [occupied, SLOTS_PER_TEAM]


func _slot_subtitle(class_index: int, is_bot: bool, level: int) -> String:
	var text := _class_name(class_index)
	if is_bot:
		return text + ' · \u0411\u041e\u0422'
	if level > 1:
		return text + ' · \u0423\u0440. %d' % level
	if level == 1:
		return text + ' · \u0412\u044b'
	return text


func _local_class_level(class_index: int) -> int:
	var keys := ['warrior', 'mage', 'fairy']
	if class_index < 0 or class_index >= keys.size():
		return 0
	return int(MetaProgression.char_levels.get(keys[class_index], 0))


## Screen-space band of the three heroes on the tutorial key art (KEEP_ASPECT_
## COVERED, same maths as TextureRect). The logo layout keeps its bottom above
## this line and tools/loading_ui_probe.gd checks it.
func hero_band_rect() -> Rect2:
	var view := get_viewport_rect().size
	var art_scale := maxf(view.x / KEYART_SIZE.x, view.y / KEYART_SIZE.y)
	var drawn := KEYART_SIZE * art_scale
	var origin := (view - drawn) * 0.5
	var top := origin.y + HERO_BAND_ART_TOP * drawn.y
	# The podium and the three characters span ~0.30..0.86 of the art width.
	var left := origin.x + 0.28 * drawn.x
	var width := 0.56 * drawn.x
	return Rect2(left, top, width, maxf(0.0, view.y - top))


## The progress group is one unit pinned to the bottom edge: heading, "found"
## line, scale and the percent/stage line. Every row is taller than its real
## line height (the bundled font is taller than the design size, and the phone
## clamps labels to 18 px), so nothing is clipped and the tip stays above the
## group instead of being covered by it.
func _layout_bottom_block() -> void:
	if progress_bar == null or search_label == null:
		return
	var view := get_viewport_rect().size
	if view.x <= 0.0 or view.y <= 0.0:
		return
	var h := view.y
	var mobile := DeviceProfile.mobile_ui
	var margin := clampf(h * 0.02, 8.0, 16.0)
	var gap := clampf(h * 0.009, 3.0, 6.0)
	var bar_h := clampf(h * (0.030 if mobile else 0.035), 12.0, 28.0)
	var bottom := h - margin
	# Footer row: "Игроки найдены: N / 6" on the left and the stage line on
	# the right in the match search; in the lesson the found row is gone and
	# the percent/stage line is centred under the scale.
	var show_found := found_count_label != null and found_count_label.visible
	var footer_h := _label_line_height(connection_hint, 18.0)
	if show_found:
		footer_h = maxf(footer_h, _label_line_height(found_count_label, 17.0))
	var footer_top := bottom - footer_h
	_apply_footer_alignment(show_found)
	_set_vertical_band(connection_hint, footer_top, bottom, h)
	if show_found:
		_set_vertical_band(found_count_label, footer_top, bottom, h)
	# Scale.
	var bar_top := footer_top - gap - bar_h
	_set_vertical_band(progress_bar, bar_top, bar_top + bar_h, h)
	# Heading: "Поиск игроков..." / "ЗАГРУЗКА ОБУЧЕНИЯ" / "Матч найден!".
	var cursor := bar_top - gap
	var head_h := _label_line_height(search_label, 24.0)
	_set_vertical_band(search_label, cursor - head_h, cursor, h)
	progress_block_top = cursor - head_h
	_layout_tip_block(gap, h)
	_layout_back_button(h)
	_layout_start_button(h)


## The footer row holds two labels or one: with the found count present it is
## left/right aligned, otherwise the stage line is centred under the scale.
func _apply_footer_alignment(show_found: bool) -> void:
	if found_count_label != null:
		found_count_label.anchor_left = 0.12
		found_count_label.anchor_right = 0.46
		found_count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	if connection_hint == null:
		return
	if show_found:
		connection_hint.anchor_left = 0.48
		connection_hint.anchor_right = 0.88
		connection_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	else:
		connection_hint.anchor_left = 0.12
		connection_hint.anchor_right = 0.88
		connection_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


## Tip above the progress group: caption, then the wrapped tip text. The block
## height is reserved for the longest tip at this width, so a tip change never
## makes the scale jump.
func _layout_tip_block(gap: float, h: float) -> void:
	if tip_label == null:
		return
	var tip_bottom := progress_block_top - gap
	var tip_h := _tip_block_height()
	_set_vertical_band(tip_label, tip_bottom - tip_h, tip_bottom, h)
	if tip_caption_label == null:
		return
	var cap_h := _label_line_height(tip_caption_label, 17.0)
	var cap_bottom := tip_bottom - tip_h - gap * 0.5
	_set_vertical_band(tip_caption_label, cap_bottom - cap_h, cap_bottom, h)


## Height of the tip label reserved for the widest TIPS entry (max two lines).
func _tip_block_height() -> float:
	var line_h := _label_line_height(tip_label, 18.0)
	var font := tip_label.get_theme_font('font')
	var font_size := tip_label.get_theme_font_size('font_size')
	var avail := maxf(
		1.0,
		(tip_label.anchor_right - tip_label.anchor_left) * get_viewport_rect().size.x - 8.0
	)
	var widest := 0.0
	for tip in TIPS:
		widest = maxf(widest, font.get_string_size(tip, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x)
	var lines := clampi(int(ceil(widest / avail)), 1, 2)
	return line_h * float(lines) + 2.0


## Real line height of a label: its font metrics, never below the design floor.
func _label_line_height(control: Control, floor_h: float) -> float:
	if control == null:
		return floor_h
	var measured := control.get_combined_minimum_size().y
	if control is Label:
		var font_size := (control as Label).get_theme_font_size('font_size')
		measured = maxf(measured, float(font_size) * 1.2)
	return maxf(measured, floor_h)


func _set_vertical_band(control: Control, top: float, bottom: float, h: float) -> void:
	if control == null:
		return
	control.anchor_top = top / h
	control.anchor_bottom = bottom / h
	control.offset_top = 0.0
	control.offset_bottom = 0.0


## Failure state: "В ЛОББИ" takes the tip slot above the progress group, centred
## in the gap between the two team columns.
func _layout_back_button(h: float) -> void:
	if back_button == null or not is_instance_valid(back_button):
		return
	var mobile := DeviceProfile.mobile_ui
	var width := 200.0 if mobile else 220.0
	var height := 46.0 if mobile else 56.0
	var bottom := maxf(height + 4.0, progress_block_top - 8.0)
	back_button.anchor_left = 0.5
	back_button.anchor_right = 0.5
	back_button.anchor_top = 0.0
	back_button.anchor_bottom = 0.0
	back_button.offset_left = -width * 0.5
	back_button.offset_right = width * 0.5
	back_button.offset_top = clampf(bottom - height, 0.0, h)
	back_button.offset_bottom = clampf(bottom, height, h)


## The start button uses the same slot as the failure back button.
func _layout_start_button(h: float) -> void:
	if start_button == null or not is_instance_valid(start_button):
		return
	var mobile := DeviceProfile.mobile_ui
	var width := 280.0 if mobile else 340.0
	var height := 46.0 if mobile else 56.0
	var bottom := maxf(height + 4.0, progress_block_top - 8.0)
	start_button.anchor_left = 0.5
	start_button.anchor_right = 0.5
	start_button.anchor_top = 0.0
	start_button.anchor_bottom = 0.0
	start_button.offset_left = -width * 0.5
	start_button.offset_right = width * 0.5
	start_button.offset_top = clampf(bottom - height, 0.0, h)
	start_button.offset_bottom = clampf(bottom, height, h)


## Logo band above the roster. The title moved down onto the column-heading row
## (centred in the free gap between the panels), so the logo can use the whole
## top band instead of a thin strip above the title: on 1168x540 it is
## 220x124 px instead of 146x82 (drawn size), and it never enters the columns,
## the title or the key-art hero band.
func _layout_header() -> void:
	var logo := get_node_or_null('GameLogo') as Control
	if logo == null or title_label == null:
		return
	var view := get_viewport_rect().size
	if view.x <= 0.0 or view.y <= 0.0:
		return
	var pad := float(maxi(6, int(round(12.0 * _ui_scale()))))
	# Same anchors as _apply_team_panel_anchors() / _build_screen() title.
	var columns_top := (0.125 if DeviceProfile.mobile_ui else 0.29) * view.y
	var gap_left := 0.395 * view.x
	var gap_right := 0.605 * view.x
	var title_h := _label_line_height(title_label, 22.0)
	var title_top := columns_top + pad
	title_label.anchor_left = gap_left / view.x
	title_label.anchor_right = gap_right / view.x
	_set_vertical_band(title_label, title_top, title_top + title_h, view.y)
	var top := clampf(view.y * 0.006, 2.0, 10.0)
	var air := maxf(3.0, view.y * 0.008)
	# Two options, the bigger one wins: inside the gap between the columns down
	# to the title row, or above the panels with the full screen width.
	var gap_bottom := title_top - air
	var wide_bottom := columns_top - air
	var gap_h := minf(gap_bottom - top, (gap_right - gap_left - air * 2.0) / LOGO_ASPECT)
	var wide_h := wide_bottom - top
	var logo_h := gap_h
	var band_bottom := gap_bottom
	if wide_h > gap_h:
		logo_h = wide_h
		band_bottom = wide_bottom
	if logo_h <= 0.0:
		return
	var logo_w := logo_h * LOGO_ASPECT
	# Centre it in its band (the phone fills it, the desktop keeps it balanced).
	top += (band_bottom - top - logo_h) * 0.5
	logo.anchor_left = (view.x - logo_w) * 0.5 / view.x
	logo.anchor_right = (view.x + logo_w) * 0.5 / view.x
	_set_vertical_band(logo, top, top + logo_h, view.y)


## Cards are sized from the real panel height, so the 390 px phone and the
## 734 px canvas get the same composition with different numbers.
func _on_screen_resized() -> void:
	_layout_header.call_deferred()
	_layout_roster.call_deferred()
	_layout_bottom_block.call_deferred()


func _layout_roster() -> void:
	if team_panels.size() < 2 or team_slots.size() < 2 or team_slots[1].is_empty():
		return
	var s := _ui_scale()
	var fonts := _roster_fonts()
	var name_font: int = fonts[0]
	var sub_font: int = fonts[1]
	var gap := maxi(3, int(round(6.0 * s)))
	var panel_pad := maxi(6, int(round(12.0 * s)))
	for team_index in range(2):
		var panel := team_panels[team_index]
		panel.add_theme_stylebox_override('panel', _team_style(team_index, panel_pad, s))
		var layout := panel.get_node_or_null('TeamLayout') as VBoxContainer
		if layout == null:
			continue
		layout.add_theme_constant_override('separation', gap)
		var heading_row := layout.get_node_or_null('TeamHeading') as HBoxContainer
		var heading_h := maxi(20, int(round(22.0 * s)))
		if team_index < team_heading_labels.size():
			# 16 px floor: "ТЬМА" at 14 px bold was still tight on the phone.
			team_heading_labels[team_index].add_theme_font_size_override('font_size', maxi(16, int(round(17.0 * s))))
		if team_index < team_count_labels.size():
			team_count_labels[team_index].add_theme_font_size_override('font_size', maxi(14, int(round(14.0 * s))))
		if heading_row != null:
			heading_row.add_theme_constant_override('separation', maxi(4, int(round(7.0 * s))))
			var dash := heading_row.get_node_or_null('HeadingDash') as ColorRect
			if dash != null:
				dash.custom_minimum_size = Vector2(maxf(12.0, 18.0 * s), 2.0)
			# The bundled label carries a tall fallback font, so its real minimum
			# height (not the 22 px design value) is what the heading occupies.
			var heading_label := heading_row.get_node_or_null('TeamTitle') as Label
			if heading_label != null:
				heading_h = maxi(heading_h, int(ceil(heading_label.get_combined_minimum_size().y)))
			heading_row.custom_minimum_size.y = float(heading_h)
		# Size the cards from the anchored panel height, never from the measured
		# one: a card that reports a larger minimum would grow the panel and the
		# next pass would size the cards from that grown height (a ratchet).
		var panel_h := (panel.anchor_bottom - panel.anchor_top) * get_viewport_rect().size.y
		var inner_h := panel_h - float(panel_pad) * 2.0
		var card_h := int(floor((inner_h - float(heading_h) - float(gap) * SLOTS_PER_TEAM) / float(SLOTS_PER_TEAM)))
		card_h = maxi(card_h, 38)
		# Phone cards carry a readable face: the old 40 px cap froze the avatar
		# at the same size on both phones ("пустые мелкие поля").
		var avatar_margin := maxi(6, int(round(9.0 * s)))
		var avatar_cap := maxi(40, int(round(64.0 * s)))
		if DeviceProfile.mobile_ui:
			avatar_margin = maxi(4, int(round(8.0 * s)))
			avatar_cap = maxi(48, int(round(96.0 * s)))
		var avatar := clampi(card_h - avatar_margin, 28, avatar_cap)
		# The desk plate stays at ~60% of the inner width (280 px floor on the
		# wide canvas), centred, so the empty right half under the nickname is
		# gone (owner: "бесполезно длинные"). The phone override below fills it.
		var panel_w := (panel.anchor_right - panel.anchor_left) * get_viewport_rect().size.x
		var inner_w := panel_w - float(panel_pad) * 2.0
		var card_w := inner_w * 0.60
		if DeviceProfile.mobile_ui:
			# The phone plate goes back to ~90% of the column: the roster is the
			# main content of the screen and the 60% plate read as a small field.
			card_w = clampf(inner_w * 0.90, 120.0, inner_w * 0.94)
		else:
			if get_viewport_rect().size.x >= 1000.0:
				card_w = maxf(card_w, minf(280.0, inner_w * 0.70))
			card_w = clampf(card_w, 120.0, inner_w * 0.70)
		var ghost_font := _ghost_font()
		# The fallback-augmented label is ~1.5x its design height, so the two text
		# lines are pulled together on the phone to keep the card compact.
		var text_sep := 0 if not DeviceProfile.mobile_ui else -maxi(5, int(round(10.0 * s)))
		for slot_index in range(SLOTS_PER_TEAM):
			var slot: Dictionary = team_slots[team_index][slot_index]
			var card := slot['panel'] as PanelContainer
			card.custom_minimum_size = Vector2(card_w, float(card_h))
			card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			(slot['avatar'] as PanelContainer).custom_minimum_size = Vector2(float(avatar), float(avatar))
			var searching := String(slot['state']) == 'searching'
			(slot['name'] as Label).add_theme_font_size_override('font_size', ghost_font if searching else name_font)
			(slot['class'] as Label).add_theme_font_size_override('font_size', sub_font)
			var row := card.get_node('CardRow') as HBoxContainer
			row.add_theme_constant_override('separation', maxi(5, int(round(8.0 * s))))
			var column := row.get_node('CardText') as VBoxContainer
			column.add_theme_constant_override('separation', text_sep)
	if versus_badge != null and is_instance_valid(versus_badge):
		if versus_badge.has_node('VersusText'):
			var vs_text := versus_badge.get_node('VersusText') as Label
			vs_text.add_theme_font_size_override('font_size', maxi(18, int(round(26.0 * s))))
		versus_badge.add_theme_stylebox_override('panel', _versus_style(s))
		versus_badge.reset_size()
		var left := team_panels[0]
		var right := team_panels[1]
		var gap_center := (left.position.x + left.size.x + right.position.x) * 0.5
		var mid_y := (left.position.y + left.size.y * 0.5 + right.position.y + right.size.y * 0.5) * 0.5
		versus_badge.position = Vector2(
			gap_center - versus_badge.size.x * 0.5,
			mid_y - versus_badge.size.y * 0.5
		)



## Name and class sizes per canvas: 1440x734 keeps the desk sizes, the phones
## get a readable roster: the nickname and the class line are driven by the
## viewport scale instead of the old 16/14 px floor on every phone.
func _roster_fonts() -> Array[int]:
	var s := _ui_scale()
	if DeviceProfile.mobile_ui:
		return [
			clampi(int(round(40.0 * s)), 21, 26),
			clampi(int(round(30.0 * s)), 17, 21),
		]
	var name_size := clampi(int(round(21.0 * s)), 16, 26)
	var sub_size := clampi(int(round(14.0 * s)), 14, 18)
	return [name_size, sub_size]


## "Поиск..." placeholder: on the phone it follows the nickname size, on the
## desk it keeps the old small ghost. Used by both the state change and the
## resize pass, so the size never falls back after a network update.
func _ghost_font() -> int:
	if DeviceProfile.mobile_ui:
		return int(_roster_fonts()[0])
	return maxi(14, int(round(15.0 * _ui_scale())))


## Lobby-compatible adaptive scale (lobby.gd::_ui_scale): 1440x734 = 1.0.
func _ui_scale() -> float:
	var viewport := get_viewport_rect().size
	if viewport.x <= 0.0 or viewport.y <= 0.0:
		return 1.0
	return clampf(minf(viewport.x / 1440.0, viewport.y / 734.0), 0.72, 1.35)


## The column frame: barely there, so the arena art stays visible.
func _team_style(team_index: int, pad: int, s: float) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	var accent := _team_accent(team_index)
	style.bg_color = Color(0.024, 0.039, 0.075, 0.30)
	style.border_color = Color(accent.r, accent.g, accent.b, 0.20)
	style.set_border_width_all(1)
	style.set_corner_radius_all(maxi(10, int(round(14.0 * s))))
	style.content_margin_left = float(pad)
	style.content_margin_right = float(pad)
	style.content_margin_top = float(pad)
	style.content_margin_bottom = float(pad)
	return style


## Player card: lobby plate. Dark blue-grey, 1 px team border, no shadow.
func _card_style(team_index: int, occupied: bool) -> StyleBoxFlat:
	var s := _ui_scale()
	var accent := _team_accent(team_index)
	var style := StyleBoxFlat.new()
	style.set_corner_radius_all(maxi(8, int(round(11.0 * s))))
	style.content_margin_left = float(maxi(4, int(round(6.0 * s))))
	style.content_margin_right = float(maxi(6, int(round(10.0 * s))))
	style.content_margin_top = float(maxi(3, int(round(5.0 * s))))
	style.content_margin_bottom = float(maxi(3, int(round(5.0 * s))))
	style.set_border_width_all(1)
	if occupied:
		style.bg_color = _team_card_bg(team_index)
		style.border_color = Color(accent.r, accent.g, accent.b, 0.62)
	else:
		# A switched-off plate: darker and flatter, the same silhouette.
		style.bg_color = Color(0.020, 0.028, 0.049, 0.80)
		style.border_color = Color(0.52, 0.60, 0.76, 0.18)
	return style


func _avatar_style(team_index: int, occupied: bool) -> StyleBoxFlat:
	var s := _ui_scale()
	var accent := _team_accent(team_index)
	var style := StyleBoxFlat.new()
	style.set_corner_radius_all(maxi(6, int(round(9.0 * s))))
	style.set_border_width_all(1)
	style.content_margin_left = 1.0
	style.content_margin_right = 1.0
	style.content_margin_top = 1.0
	style.content_margin_bottom = 1.0
	if occupied:
		style.bg_color = Color(0.06, 0.08, 0.12, 1.0)
		style.border_color = Color(accent.r, accent.g, accent.b, 0.45)
	else:
		style.bg_color = Color(0.035, 0.047, 0.078, 0.6)
		style.border_color = Color(0.52, 0.60, 0.76, 0.16)
	return style


func _versus_style(s: float) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.02, 0.03, 0.06, 0.62)
	style.border_color = Color(1.0, 0.84, 0.53, 0.35)
	style.set_border_width_all(1)
	style.set_corner_radius_all(maxi(6, int(round(8.0 * s))))
	style.content_margin_left = float(maxi(10, int(round(14.0 * s))))
	style.content_margin_right = style.content_margin_left
	style.content_margin_top = float(maxi(2, int(round(3.0 * s))))
	style.content_margin_bottom = style.content_margin_top
	return style



func _progress_style(fill_color: Color, border_color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill_color
	style.border_color = border_color
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	return style

func _warmup_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.02, 0.03, 0.06, 0.72)
	style.border_color = Color(0.9, 0.7, 0.34, 0.5)
	style.set_border_width_all(1)
	style.set_corner_radius_all(10)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	return style

func _make_label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override('font', FONT)
	label.add_theme_font_size_override('font_size', _fs(font_size))
	label.add_theme_color_override('font_color', color)
	label.add_theme_color_override('font_shadow_color', Color(0.01, 0.01, 0.02, 0.8))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label
const TIPS := [
	'\u0411\u0435\u0439\u0442\u0435 \u041e\u0431\u043e\u043b\u043e\u0447\u043a\u0443 \u0432\u043c\u0435\u0441\u0442\u0435! \u0427\u0435\u043c \u0431\u043e\u043b\u044c\u0448\u0435 \u0441\u043e\u044e\u0437\u043d\u0438\u043a\u043e\u0432 \u0440\u044f\u0434\u043e\u043c, \u0442\u0435\u043c \u043c\u0435\u043d\u044c\u0448\u0435 \u0443\u0440\u043e\u043d\u0430 \u043e\u0442 \u043c\u043e\u043b\u043d\u0438\u0439 \u043f\u043e\u043b\u0443\u0447\u0430\u0435\u0442 \u043a\u0430\u0436\u0434\u044b\u0439.',
	'\u041d\u043e\u0441\u0438\u043b\u044c\u0449\u0438\u043a \u041a\u0440\u0438\u0441\u0442\u0430\u043b\u043b\u0430 \u0434\u0432\u0438\u0433\u0430\u0435\u0442\u0441\u044f \u0432\u0434\u0432\u043e\u0435 \u043c\u0435\u0434\u043b\u0435\u043d\u043d\u0435\u0435. \u041f\u0440\u0438\u043a\u0440\u044b\u0432\u0430\u0439\u0442\u0435 \u0435\u0433\u043e!',
	'\u041e\u0445\u043e\u0442\u043d\u0438\u0446\u0430 \u0445\u0440\u0443\u043f\u043a\u0430\u044f, \u043d\u043e \u043d\u0430\u043d\u043e\u0441\u0438\u0442 \u043e\u0433\u0440\u043e\u043c\u043d\u044b\u0439 \u0443\u0440\u043e\u043d \u0441 \u0434\u0438\u0441\u0442\u0430\u043d\u0446\u0438\u0438. \u0412\u043e\u0438\u043d \u0434\u043e\u043b\u0436\u0435\u043d \u0437\u0430\u0449\u0438\u0449\u0430\u0442\u044c \u0435\u0451.',
	'\u0415\u0441\u043b\u0438 \u043d\u043e\u0441\u0438\u043b\u044c\u0449\u0438\u043a \u041a\u0440\u0438\u0441\u0442\u0430\u043b\u043b\u0430 \u043f\u043e\u0433\u0438\u0431\u043d\u0435\u0442, \u041a\u0440\u0438\u0441\u0442\u0430\u043b\u043b \u0443\u043f\u0430\u0434\u0435\u0442 \u043d\u0430 \u0437\u0435\u043c\u043b\u044e. \u0421\u043a\u043e\u0440\u0435\u0435 \u043f\u043e\u0434\u0431\u0435\u0440\u0438\u0442\u0435 \u0435\u0433\u043e!',
]



func _fs(size: int) -> int:
	if DeviceProfile.mobile_ui:
		return maxi(size, 18)
	return size
