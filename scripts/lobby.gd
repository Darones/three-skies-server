extends Control

const HERO_FACE := [
	"res://assets/ui/heroes/warrior_face.webp",
	"res://assets/ui/heroes/mage_face.webp",
	"res://assets/ui/heroes/archer_face.webp",
]
const HERO_CARD_ART := [
	"res://assets/ui/heroes/warrior_keyart.webp",
	"res://assets/ui/heroes/mage_keyart.webp",
	"res://assets/ui/heroes/archer_keyart.webp",
]
const HERO_NAMES := ["Воин", "Маг", "Охотница"]
const CLASS_FRAME_COLORS := {
	0: Color(0.95, 0.78, 0.36),
	1: Color(0.45, 0.78, 1.0),
	2: Color(0.55, 0.9, 0.5),
}
const SKILL_ICONS := [
	[
		preload("res://assets/ui/icon/128/004.png"),
		preload("res://assets/ui/icon/128/002.png"),
		preload("res://assets/ui/icon/128/009.png"),
	],
	[
		preload("res://assets/ui/icon/128/011.png"),
		preload("res://assets/ui/icon/128/008.png"),
		preload("res://assets/ui/icon/128/001.png"),
	],
	[
		preload("res://assets/ui/icon/128/003.png"),
		preload("res://assets/ui/icon/128/014.png"),
		preload("res://assets/ui/icon/128/005.png"),
	],
]
const SKILL_DESCRIPTIONS := [
	[
		"Рывок к цели и удар.",
		"Усиливает следующий удар.",
		"Урон и страх вокруг себя.",
	],
	[
		"Обездвиживает цель.",
		"Лечит союзников рядом.",
		"Молнии бьют по области.",
	],
	[
		"Стрела оглушает цель.",
		"Заряженный выстрел с критом.",
		"Бафф команде, взрыв и замедление.",
	],
]
const SAVE_PATH := "user://lobby.cfg"
# The platform bridge can swallow the sign-in promise (OK mobile webview does),
# so the entry screen stops waiting on its own and offers «Повторить». Desktop
# keeps the old, longer token budget: its bridge request may legitimately take
# longer than the short mobile identity-first path.
const VK_AUTH_TIMEOUT_MOBILE := 12.0
const VK_AUTH_TIMEOUT_DESKTOP := 60.0

const GOLD := Color(0.95, 0.76, 0.38)
const PALE := Color(0.9, 0.92, 0.98)
const UI_FONT := preload("res://assets/fonts/Philosopher-Regular.ttf")
const PORTRAIT_SHADER_CODE := """
shader_type canvas_item;

uniform vec2 rect_size = vec2(330.0, 442.0);
uniform float corner_px = 14.0;

float sd_rounded_box(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + vec2(r);
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec2 p = UV * rect_size - rect_size * 0.5;
	float d = sd_rounded_box(p, rect_size * 0.5, corner_px);
	if (d > 0.0) {
		discard;
	}
	COLOR = texture(TEXTURE, UV);
}
"""
const LOBBY_LOGO: Texture2D = preload("res://ui/logo.png")
const UI_CLICK_SOUND: AudioStream = preload("res://assets/audio/Soundza_Game_SFX_Pack/ui_menu/menu_selection_click.mp3")
const SHARD_TOPUP_SCENE := preload("res://scenes/ShardTopupPanel.tscn")
const RULES_PANEL_SCRIPT := preload("res://scripts/rules_panel.gd")
const SUPPORT_LINKS := preload("res://scripts/support_links.gd")
const WELCOME_OVERLAY_SCRIPT := preload("res://scripts/welcome_overlay.gd")
const SHARD_ICON: Texture2D = preload("res://ui/icons/sky_shard.png")
const SETTINGS_GEAR_ICON: Texture2D = preload("res://ui/icons/settings_gear.png")
const WeaponCatalog = preload("res://scripts/weapon_catalog.gd")
const SkinCatalog = preload("res://scripts/skin_catalog.gd")
const TOUCH_SCROLL := preload("res://scripts/touch_scroll.gd")
const DAILY_QUESTS_PANEL := preload("res://scripts/daily_quests_panel.gd")
const FEATURE_FLAGS := preload("res://scripts/feature_flags.gd")
const NICKNAME_CHANGE_COST := 100
# Гостевой ник: те же границы, что у сервера, плюс зарезервированные имена.
const GUEST_NICK_MIN_LENGTH := 3
const GUEST_NICK_MAX_LENGTH := 32
const GUEST_NICK_MAX_ATTEMPTS := 20
const GUEST_NICK_RESERVED := ["бот", "bot", "игрок", "администратор", "модератор"]
const GUEST_NICK_RESERVED_PREFIXES := ["бот", "bot"]
const SHOP_2H_SWORD_ICON: Texture2D = preload("res://ui/icons/legendary_greatsword.png")
const SHOP_WAND_ICON: Texture2D = preload("res://ui/icons/gear_wand.png")
const SHOP_STAFF_ICON: Texture2D = preload("res://ui/icons/legendary_staff.png")
const SHOP_2H_CROSSBOW_ICON: Texture2D = preload("res://assets/ui/shop/weapon_crossbow_2d.png")
const GEAR_1H_SWORD_ICON: Texture2D = preload("res://ui/icons/gear_1h_sword.png")
const GEAR_STAFF_ICON: Texture2D = preload("res://ui/icons/gear_staff.png")
const GEAR_1H_CROSSBOW_ICON: Texture2D = preload("res://ui/icons/gear_1h_crossbow.png")
const SHOP_HERO_TABS := [
	{"key": "fairy", "class": 2, "name": "Охотница", "portrait": "res://assets/ui/heroes/archer_face.webp"},
	{"key": "mage", "class": 1, "name": "Маг", "portrait": "res://assets/ui/heroes/mage_face.webp"},
	{"key": "warrior", "class": 0, "name": "Воин", "portrait": "res://assets/ui/heroes/warrior_face.webp"},
]
const SHOP_WING_ITEMS := []

var selected_class := 0
var slot_classes: Array[int] = [HeroUnit.Cls.MAGE, HeroUnit.Cls.WARRIOR, HeroUnit.Cls.FAIRY]
var card_images: Array[TextureRect] = []
var card_names: Array[Label] = []
var card_footers: Array[Panel] = []
var card_portrait_materials: Array[ShaderMaterial] = []
var cards: Array[Control] = []
var avatar: TextureRect
var profile_name_label: Label
var profile_level_label: Label
var profile_xp_label: Label
var experience_bar: ProgressBar
var font: FontFile
var shard_shop_overlay: ColorRect
var shop_panel: PanelContainer
var shop_cards_row: HBoxContainer
var shop_page_label: Label
var shop_balance_label: Label
var shop_hero_buttons: Array[Button] = []
var shop_selected_hero := 0
var shop_page := 0
var topup_panel: PanelContainer
var rules_panel: Control
var rules_button: Button
var info_overlay: ColorRect
var info_panel: PanelContainer
var info_title_label: Label
var info_message_label: Label
var info_ok_button: Button
var shard_amount_label: Label
var play_button: Button
var profile_button: Button
var shard_shop_button: Button
var settings_button: Button
var settings_panel: Control
var touch_keyboard: Control
var player_menu_overlay: ColorRect
var player_menu_panel: PanelContainer
var player_menu_profile: PanelContainer
var player_menu_hero: PanelContainer
var player_menu_wardrobe: PanelContainer
var player_menu_close_button: Button
var player_menu_report_button: Button
var shop_close_button: Button
var shop_topup_button: Button
var shop_tabs: HBoxContainer
var shop_cards_area: HBoxContainer
var shop_balance_row: HBoxContainer
var shop_hint_label: Label
var nickname_line_edit: LineEdit
var nickname_status_label: Label
var nickname_cost_label: Label
var menu_shard_label: Label
var rename_confirm_overlay: ColorRect
var rename_confirm_label: Label
var pending_rename_nickname := ""
var report_overlay: ColorRect
var report_nickname_edit: LineEdit
var report_reason_option: OptionButton
var report_status_label: Label
var report_submit_button: Button
var menu_hero_name_label: Label
var preview_viewport: SubViewport
var preview_root: Node3D
var preview_camera: Camera3D
var preview_hero: HeroUnit
var preview_class := -1
var preview_weapon_signature := ""
var preview_skin_signature := ""
var preview_render_generation := 0
var menu_level_label: Label
var menu_xp_bar: ProgressBar
var menu_xp_remaining_label: Label
var menu_next_reward_label: Label
var lobby_logo: TextureRect
var level_up_banner: PanelContainer
var level_up_banner_label: Label
var level_up_banner_tween: Tween
var wing_buttons: Dictionary = {}
var wing_cards: Array[PanelContainer] = []
var wing_inventory_cards: Dictionary = {}
var wing_inventory_statuses: Dictionary = {}
var wing_inventory_buttons: Dictionary = {}
var weapon_inventory_statuses: Dictionary = {}
var weapon_inventory_buttons: Dictionary = {}
var weapon_inventory_cards: Dictionary = {}
var skin_inventory_cards: Dictionary = {}
var skin_inventory_statuses: Dictionary = {}
var skin_inventory_buttons: Dictionary = {}
var default_skin_card: PanelContainer
var default_skin_icon: TextureRect
var default_skin_status: Label
var default_skin_button: Button
var default_weapon_card: PanelContainer
var default_weapon_icon: TextureRect
var default_weapon_name_label: Label
var default_weapon_status: Label
var default_weapon_button: Button
var nickname_display_label: Label
var nickname_change_button: Button
var vk_auth_overlay: ColorRect
var vk_auth_status_label: Label
var vk_auth_retry_button: Button
var vk_auth_in_progress := false
# Increments on every sign-in attempt. A late answer from an older attempt is
# dropped instead of overwriting the state of the current one.
var vk_auth_attempt := 0
var nickname_popup_overlay: ColorRect
var nickname_popup_status_label: Label
var nickname_popup_cost_label: Label
var nickname_popup_cost_icon: TextureRect
var nickname_cost_icon: TextureRect
var weapon_buttons: Dictionary = {}
var weapon_cards: Dictionary = {}
var weapon_status_labels: Array[Label] = []
var ui_click_player: AudioStreamPlayer
var tutorial_button: Button
var pending_nickname := ""
var _native_nick_installed := false
var _js_nick_changed_cb = null
var _js_nick_submit_cb = null
var guest_attempts := 0
var skills_info_box: VBoxContainer
var stats_box: VBoxContainer
var stats_tab := "all"
var stats_tab_buttons: Dictionary = {}
var welcome_overlay: WELCOME_OVERLAY_SCRIPT
var welcome_wait_token := 0
var daily_quests_panel: Control
var daily_quests_overlay: Control
var daily_quests_button: Button
var daily_quests_badge: Label
var inventory_scroll: ScrollContainer
var _daily_quests_saved_scroll := 0
var moderation_ban_overlay: ColorRect
var moderation_ban_reason_label: Label
var moderation_warning_overlay: ColorRect
var moderation_warning_reason_label: Label
var moderation_warning_ok_button: Button


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		call_deferred("_layout_lobby_layout")


func _ready() -> void:
	randomize()
	font = UI_FONT
	if MetaProgression.player_nickname.is_empty():
		MetaProgression.player_nickname = _load_player_nickname()
	selected_class = _load_selection()
	get_tree().set_meta("selected_class", selected_class)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--class="):
			selected_class = clampi(int(arg.trim_prefix("--class=")), 0, 2)
			get_tree().set_meta("selected_class", selected_class)
	_build_background()
	_build_header()
	_build_player_profile()
	_build_shard_shop_button()
	_build_hero_cards()
	_build_actions()
	_build_rules_button()
	_build_rules_panel()
	_build_shard_shop()
	_build_player_menu()
	_build_daily_quests()
	_build_nickname_popup()
	_build_rename_confirm()
	_build_report_form()
	_build_info_popup()
	_build_vk_auth_overlay()
	_build_level_up_banner()
	_build_welcome_overlay()
	_build_moderation_ui()
	_refresh_wing_shop()
	_refresh_weapon_shop()
	_refresh_selection()
	if not MetaProgression.purchase_updated.is_connected(_on_purchase_updated):
		MetaProgression.purchase_updated.connect(_on_purchase_updated)
	if not MetaProgression.profile_updated.is_connected(_on_profile_updated):
		MetaProgression.profile_updated.connect(_on_profile_updated)
	if not MetaProgression.profile_failed.is_connected(_on_profile_failed):
		MetaProgression.profile_failed.connect(_on_profile_failed)
	if not NetworkClient.registration_completed.is_connected(_on_registration_completed):
		NetworkClient.registration_completed.connect(_on_registration_completed)
	if not NetworkManager.connection_succeeded.is_connected(_on_network_connected):
		NetworkManager.connection_succeeded.connect(_on_network_connected)
	if not NetworkManager.connection_failed.is_connected(_on_network_failed):
		NetworkManager.connection_failed.connect(_on_network_failed)
	if not NetworkManager.match_started.is_connected(_on_network_match_started):
		NetworkManager.match_started.connect(_on_network_match_started)
	if not NetworkManager.disconnected.is_connected(_on_network_disconnected):
		NetworkManager.disconnected.connect(_on_network_disconnected)
	if not NetworkClient.rename_completed.is_connected(_on_rename_completed):
		NetworkClient.rename_completed.connect(_on_rename_completed)
	if not NetworkClient.report_completed.is_connected(_on_report_completed):
		NetworkClient.report_completed.connect(_on_report_completed)
	if not NetworkClient.account_ban_updated.is_connected(_on_account_ban_updated):
		NetworkClient.account_ban_updated.connect(_on_account_ban_updated)
	if not NetworkClient.warnings_updated.is_connected(_on_warnings_updated):
		NetworkClient.warnings_updated.connect(_on_warnings_updated)
	if _is_platform_auth():
		# VK/OK identity comes only from the platform and the server. Never
		# reuse a local/standalone player_id or register by nickname.
		_show_vk_auth_waiting()
		call_deferred("_start_vk_auth")
	else:
		if MetaProgression.player_id <= 0:
			var saved_player_id := _load_player_id()
			if saved_player_id > 0:
				MetaProgression.load_profile(saved_player_id)
			elif not MetaProgression.player_nickname.is_empty():
				MetaProgression.register_player(MetaProgression.player_nickname)
			else:
				MetaProgression.player_nickname = _generate_guest_nickname()
				MetaProgression.register_player(MetaProgression.player_nickname)
		else:
			# The lobby save is written on every registration/rename. If it differs
			# from the autoload cache, the player id was changed after the last meta
			# save; prefer it instead of silently loading the previous guest.
			var saved_player_id := _load_player_id()
			if saved_player_id > 0 and saved_player_id != MetaProgression.player_id:
				MetaProgression.player_id = saved_player_id
				MetaProgression.profile_loaded = false
			if not MetaProgression.profile_loaded:
				MetaProgression.load_profile(MetaProgression.player_id)
			else:
				# Returning from a match: the server has just updated
				# matches_played/novice, so refresh the profile instead of showing
				# the values from the previous lobby visit.
				MetaProgression.load_profile(MetaProgression.player_id)
	# New players get the welcome card while the profile request is in flight;
	# everyone else sees the lobby exactly as before.
	_refresh_welcome_overlay()
	_apply_moderation_state()
	_setup_ui_click_sound()
	_wire_ui_click_sounds(self)
	touch_keyboard = preload("res://scripts/touch_keyboard.gd").new()
	touch_keyboard.name = "TouchKeyboard"
	add_child(touch_keyboard)
	if OS.get_cmdline_user_args().has("--auto-play"):
		_auto_play_after_delay()
	if OS.get_cmdline_user_args().has("--auto-online"):
		_auto_online_after_delay()
	if OS.get_cmdline_user_args().has("--auto-tutorial") or DeviceProfile.auto_tutorial:
		_auto_tutorial_after_delay()
	if OS.get_cmdline_user_args().has("--shop-lobby-preview"):
		_open_shard_shop()
	if OS.get_cmdline_user_args().has("--settings-preview"):
		_open_settings()
	if OS.get_cmdline_user_args().has("--topup-preview"):
		_open_topup_panel()
	if bool(get_tree().get_meta("open_rules_on_lobby", false)):
		get_tree().set_meta("open_rules_on_lobby", false)
		call_deferred("_open_rules")
	_register_ui_layout()
	_layout_lobby_layout()
	call_deferred("_layout_lobby_layout")
	if DeviceProfile.edit_mode and DeviceProfile.auto_battle:
		_editor_start_battle()
	elif DeviceProfile.edit_mode and DeviceProfile.edit_screen == "inventory":
		_editor_open_inventory()
	elif DeviceProfile.edit_mode and DeviceProfile.edit_screen == "shop":
		_editor_open_shop()


func _register_ui_layout() -> void:
	UiLayout.register("lobby.logo", lobby_logo, "Логотип", "lobby")
	UiLayout.register("lobby.profile", profile_button, "Профиль игрока", "lobby")
	UiLayout.register("lobby.shard_shop", shard_shop_button, "Магазин осколков", "lobby")
	for slot in cards.size():
		UiLayout.register("lobby.hero_%d" % (slot + 1), cards[slot], "Карта героя %d" % (slot + 1), "lobby")
	UiLayout.register("lobby.play", play_button, "Кнопка «Играть»", "lobby")
	UiLayout.register("lobby.tutorial", tutorial_button, "Кнопка «Обучение»", "lobby")
	UiLayout.register("lobby.settings", settings_button, "Настройки", "lobby")
	UiLayout.register("lobby.rules", rules_button, "Кнопка «Правила»", "lobby")
	if player_menu_panel != null:
		UiLayout.register("inventory.panel", player_menu_panel, "Окно инвентаря", "inventory")
		UiLayout.register("inventory.profile", player_menu_profile, "Профиль", "inventory")
		UiLayout.register("inventory.hero", player_menu_hero, "Герой", "inventory")
		UiLayout.register("inventory.wardrobe", player_menu_wardrobe, "Оружие", "inventory")
		UiLayout.register("inventory.close", player_menu_close_button, "Закрыть инвентарь", "inventory")
		UiLayout.register("inventory.report", player_menu_report_button, "Пожаловаться", "inventory")
	if shop_panel != null:
		UiLayout.register("shop.panel", shop_panel, "Окно магазина", "shop")
		UiLayout.register("shop.tabs", shop_tabs, "Герои магазина", "shop")
		UiLayout.register("shop.cards", shop_cards_area, "Товары", "shop")
		UiLayout.register("shop.balance", shop_balance_row, "Баланс осколков", "shop")
		UiLayout.register("shop.close", shop_close_button, "Закрыть магазин", "shop")
		UiLayout.register("shop.topup", shop_topup_button, "Купить осколки", "shop")
		UiLayout.register("shop.page", shop_page_label, "Страница", "shop")
		UiLayout.register("shop.hint", shop_hint_label, "Подсказка", "shop")


func _editor_start_battle() -> void:
	# The editor reloads the page for the battle tab.  Skip the 15 second
	# match search so the HUD appears almost immediately.
	await get_tree().create_timer(0.8).timeout
	if not is_inside_tree():
		return
	_save_selection()
	get_tree().set_meta("tutorial_mode", false)
	get_tree().set_meta("network_play", false)
	get_tree().set_meta("warmup_pending", false)
	get_tree().set_meta("selected_class", selected_class)
	get_tree().set_meta("selected_team", 0)
	var error := get_tree().change_scene_to_file("res://scenes/Main.tscn")
	if error != OK:
		push_error("Не удалось открыть бой для редактора UI: %s" % error_string(error))


func _editor_open_inventory() -> void:
	await get_tree().create_timer(0.8).timeout
	if not is_inside_tree():
		return
	_open_player_menu()
	await get_tree().process_frame
	await get_tree().process_frame
	UiLayout.refresh_geometry()


func _editor_open_shop() -> void:
	await get_tree().create_timer(0.8).timeout
	if not is_inside_tree():
		return
	_open_shard_shop()
	await get_tree().process_frame
	await get_tree().process_frame
	UiLayout.refresh_geometry()


func _auto_play_after_delay() -> void:
	await get_tree().create_timer(1.0).timeout
	if is_inside_tree():
		_start_battle()


func _auto_online_after_delay() -> void:
	await get_tree().create_timer(1.5).timeout
	if is_inside_tree():
		_start_network_battle()


func _auto_tutorial_after_delay() -> void:
	await get_tree().create_timer(1.0).timeout
	if is_inside_tree():
		_start_tutorial()


func _setup_ui_click_sound() -> void:
	var tree_root := get_tree().root
	ui_click_player = tree_root.get_node_or_null("LobbyUIClickPlayer") as AudioStreamPlayer
	if ui_click_player != null:
		return
	ui_click_player = AudioStreamPlayer.new()
	ui_click_player.name = "LobbyUIClickPlayer"
	ui_click_player.stream = UI_CLICK_SOUND
	ui_click_player.bus = "Master"
	ui_click_player.volume_db = -12.0
	ui_click_player.max_polyphony = 1
	ui_click_player.process_mode = Node.PROCESS_MODE_ALWAYS
	tree_root.call_deferred("add_child", ui_click_player)


func _wire_ui_click_sounds(node: Node) -> void:
	for child in node.get_children():
		var button := child as Button
		if button != null and not button.button_down.is_connected(_play_ui_click):
			button.button_down.connect(_play_ui_click)
		_wire_ui_click_sounds(child)


func _play_ui_click() -> void:
	if ui_click_player != null and not ui_click_player.is_playing():
		ui_click_player.play()


func _load_selection() -> int:
	var config := ConfigFile.new()
	var error := config.load(SAVE_PATH)
	if error != OK:
		return HeroUnit.Cls.WARRIOR
	return clampi(int(config.get_value("profile", "selected_class", HeroUnit.Cls.WARRIOR)), 0, 2)


func _save_selection() -> void:
	var config := ConfigFile.new()
	config.load(SAVE_PATH)
	config.set_value("profile", "selected_class", selected_class)
	var error := config.save(SAVE_PATH)
	if error != OK:
		push_error("Не удалось сохранить выбор героя: %s" % error_string(error))
	get_tree().set_meta("selected_class", selected_class)


func _build_background() -> void:
	var gradient := Gradient.new()
	gradient.set_color(0, Color(0.035, 0.075, 0.135))
	gradient.set_color(1, Color(0.006, 0.01, 0.022))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 8
	texture.height = 256
	texture.fill_from = Vector2(0.0, 0.0)
	texture.fill_to = Vector2(0.0, 1.0)
	var background := TextureRect.new()
	background.name = "LobbyBackground"
	background.texture = texture
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_SCALE
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)

	var glow_gradient := Gradient.new()
	glow_gradient.set_color(0, Color(0.16, 0.36, 0.58, 0.5))
	glow_gradient.set_color(1, Color(0.16, 0.36, 0.58, 0.0))
	var glow_texture := GradientTexture2D.new()
	glow_texture.gradient = glow_gradient
	glow_texture.width = 512
	glow_texture.height = 512
	glow_texture.fill = GradientTexture2D.FILL_RADIAL
	glow_texture.fill_from = Vector2(0.5, 0.5)
	glow_texture.fill_to = Vector2(0.5, 0.0)
	var glow := TextureRect.new()
	glow.name = "LobbyGlow"
	glow.texture = glow_texture
	glow.anchor_left = 0.5
	glow.anchor_right = 0.5
	glow.anchor_top = 0.5
	glow.anchor_bottom = 0.5
	glow.offset_left = -520.0
	glow.offset_right = 520.0
	glow.offset_top = -360.0
	glow.offset_bottom = 360.0
	glow.stretch_mode = TextureRect.STRETCH_SCALE
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(glow)

func _build_header() -> void:
	lobby_logo = TextureRect.new()
	lobby_logo.name = "LobbyLogo"
	lobby_logo.texture = LOBBY_LOGO
	lobby_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	lobby_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	lobby_logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lobby_logo.anchor_left = 0.5
	lobby_logo.anchor_right = 0.5
	lobby_logo.anchor_top = 0.0
	lobby_logo.anchor_bottom = 0.0
	add_child(lobby_logo)
	_layout_lobby_logo()


func _layout_lobby_logo() -> void:
	if lobby_logo == null or lobby_logo.texture == null:
		return
	if UiLayout.has_override("lobby.logo"):
		return
	var viewport_size := get_viewport_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return
	var aspect_ratio := lobby_logo.texture.get_size().x / maxf(1.0, lobby_logo.texture.get_size().y)
	var display_width := 0.0
	var top := 10.0
	if DeviceProfile.mobile_ui:
		# The mobile logo keeps the baked rect / old formula: the phone layout
		# has no room for the desktop hero area.
		var card_top := viewport_size.y * 0.5 - 173.0
		var available_height := maxf(0.0, card_top - 16.0)
		var display_height := minf(available_height, minf(200.0, viewport_size.y * 0.44))
		display_width = minf(500.0, minf(viewport_size.x * 0.9, display_height * aspect_ratio))
		top = 8.0
	else:
		# Approved desktop layout: min(320, W*0.22), centre X, top 10.
		display_width = minf(320.0, viewport_size.x * 0.22)
	var display_height := display_width / aspect_ratio
	lobby_logo.anchor_left = 0.0
	lobby_logo.anchor_right = 0.0
	lobby_logo.anchor_top = 0.0
	lobby_logo.anchor_bottom = 0.0
	var left := (viewport_size.x - display_width) * 0.5
	lobby_logo.offset_left = left
	lobby_logo.offset_top = top
	lobby_logo.offset_right = left + display_width
	lobby_logo.offset_bottom = top + display_height


func _build_player_profile() -> void:
	profile_button = Button.new()
	profile_button.name = "PlayerProfile"
	if DeviceProfile.mobile_ui:
		profile_button.anchor_left = 0.02
		profile_button.anchor_top = 0.025
		profile_button.anchor_right = 0.265
		profile_button.anchor_bottom = 0.16
	else:
		# Desktop layout (approved mock): fixed card under the logo, 360x100.
		profile_button.anchor_left = 0.0
		profile_button.anchor_top = 0.0
		profile_button.anchor_right = 0.0
		profile_button.anchor_bottom = 0.0
		profile_button.offset_left = 28.0
		profile_button.offset_top = 18.0
		profile_button.offset_right = 388.0
		profile_button.offset_bottom = 118.0
	profile_button.focus_mode = Control.FOCUS_NONE
	profile_button.tooltip_text = "Игрок"
	profile_button.add_theme_stylebox_override("normal", _profile_card_style(false))
	profile_button.add_theme_stylebox_override("hover", _profile_card_style(true))
	profile_button.add_theme_stylebox_override("pressed", _profile_card_style(true))
	profile_button.add_theme_stylebox_override("disabled", _profile_card_style(false))
	profile_button.pressed.connect(_open_player_menu)
	add_child(profile_button)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	profile_button.add_child(margin)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 13)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(row)

	# Portrait frame: the 2D skin card (SkinCatalog.card) is 384x512 portrait
	# art, so the frame keeps the card ratio instead of cropping it into a
	# square. The frame keeps the plate and rounded corners but no outline
	# (26.11.2026 request).
	var avatar_frame := PanelContainer.new()
	avatar_frame.name = "AvatarFrame"
	avatar_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	avatar_frame.custom_minimum_size = Vector2(42, 56) if DeviceProfile.mobile_ui else Vector2(62, 82)
	avatar_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var avatar_frame_style := _panel_style_borderless(Color(0.08, 0.1, 0.15))
	# A thin mat around the art, not a frame: 3 px keeps the plate visible
	# behind the rounded corners without shrinking the portrait.
	avatar_frame_style.content_margin_left = 3.0
	avatar_frame_style.content_margin_right = 3.0
	avatar_frame_style.content_margin_top = 3.0
	avatar_frame_style.content_margin_bottom = 3.0
	avatar_frame.add_theme_stylebox_override("panel", avatar_frame_style)
	row.add_child(avatar_frame)
	var avatar_stack := Control.new()
	avatar_stack.name = "AvatarStack"
	avatar_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	avatar_frame.add_child(avatar_stack)
	avatar = TextureRect.new()
	avatar.name = "PlayerAvatar"
	avatar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	avatar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	avatar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	avatar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	avatar_stack.add_child(avatar)

	var info := VBoxContainer.new()
	info.name = "ProfileInfo"
	info.add_theme_constant_override("separation", 1)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(info)
	# A 32-character platform nick used to widen the label and push the card
	# layout. The label lives in a clipping holder, so its minimum size cannot
	# grow the profile card; it trims with an ellipsis and keeps the full nick
	# in the tooltip.
	var name_holder := Control.new()
	name_holder.name = "ProfileNameHolder"
	name_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_holder.custom_minimum_size = Vector2(0, _fs(24) + 4)
	name_holder.clip_contents = true
	name_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(name_holder)
	profile_name_label = _make_label("Игрок", 24, PALE)
	profile_name_label.name = "ProfileName"
	profile_name_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	profile_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	profile_name_label.clip_text = true
	profile_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	profile_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_holder.add_child(profile_name_label)
	profile_level_label = _make_label("Уровень 1", 16, Color(0.7, 0.75, 0.84))
	profile_level_label.name = "ProfileLevel"
	profile_level_label.add_theme_font_size_override("font_size", _fs(16))
	profile_level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	info.add_child(profile_level_label)
	experience_bar = ProgressBar.new()
	experience_bar.name = "ExperienceBar"
	experience_bar.custom_minimum_size = Vector2(0, 14)
	experience_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	experience_bar.min_value = 0
	experience_bar.max_value = 1000
	experience_bar.value = 0
	experience_bar.show_percentage = false
	var experience_bg := StyleBoxFlat.new()
	experience_bg.bg_color = Color(0.08, 0.09, 0.13)
	experience_bg.set_corner_radius_all(6)
	experience_bg.set_border_width_all(1)
	experience_bg.border_color = Color(0.62, 0.72, 0.9, 0.85)
	var experience_fill := StyleBoxFlat.new()
	experience_fill.bg_color = Color(0.46, 0.74, 1.0)
	experience_fill.set_corner_radius_all(5)
	experience_bar.add_theme_stylebox_override("background", experience_bg)
	experience_bar.add_theme_stylebox_override("fill", experience_fill)
	info.add_child(experience_bar)

	var xp_row := HBoxContainer.new()
	xp_row.name = "ProfileXpRow"
	xp_row.add_theme_constant_override("separation", 4)
	xp_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	xp_row.visible = not DeviceProfile.mobile_ui
	xp_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(xp_row)
	profile_xp_label = _make_label("", 11, Color(0.62, 0.7, 0.82))
	profile_xp_label.name = "ProfileXp"
	profile_xp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	profile_xp_label.add_theme_font_size_override("font_size", _fs(11))
	profile_xp_label.clip_text = false
	profile_xp_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	xp_row.add_child(profile_xp_label)
	xp_row.add_child(_shard_icon(14))


# ---------------------------------------------------------------------------
# Ежедневные задания


## Desktop: стол в лобби на месте старой плашки (x=28, top=122.4,
## width=min(380, W*0.27)). Mobile: оверлей z=42, который
## открывается жёлтой кнопкой из инвентаря.
## Выключено центральным флагом (модерация VK/OK): панели не создаются вовсе,
## поэтому обработчики ниже видят daily_quests_panel == null и выходят.
func _build_daily_quests() -> void:
	if not FEATURE_FLAGS.DAILY_QUESTS_UI_ENABLED:
		return
	daily_quests_panel = DAILY_QUESTS_PANEL.new() as Control
	if DeviceProfile.mobile_ui:
		daily_quests_panel.name = "DailyQuestsOverlay"
		daily_quests_panel.set("mode", DAILY_QUESTS_PANEL.MODE_OVERLAY)
		add_child(daily_quests_panel)
		daily_quests_overlay = daily_quests_panel
	else:
		daily_quests_panel.name = "DailyQuestsTable"
		daily_quests_panel.set("mode", DAILY_QUESTS_PANEL.MODE_INLINE)
		# Approved desktop layout: fixed left/top, width is computed in
		# _layout_daily_quests_table (min(380, W*0.27)).
		daily_quests_panel.anchor_left = 0.0
		daily_quests_panel.anchor_right = 0.0
		daily_quests_panel.anchor_top = 0.0
		daily_quests_panel.anchor_bottom = 0.0
		daily_quests_panel.offset_left = 28.0
		daily_quests_panel.offset_right = 408.0
		daily_quests_panel.offset_top = 122.4
		daily_quests_panel.offset_bottom = 170.4
		daily_quests_panel.z_index = 6
		add_child(daily_quests_panel)
		_layout_daily_quests_table()
		# Desktop menu: a centered overlay above the lobby (the inline table
		# itself has no reroll buttons, only the reward display).
		daily_quests_overlay = DAILY_QUESTS_PANEL.new() as Control
		daily_quests_overlay.name = "DailyQuestsOverlay"
		daily_quests_overlay.set("mode", DAILY_QUESTS_PANEL.MODE_OVERLAY)
		daily_quests_overlay.set("desktop_overlay", true)
		add_child(daily_quests_overlay)
	_connect_daily_quests_panel(daily_quests_panel, true)
	if daily_quests_overlay != daily_quests_panel:
		_connect_daily_quests_panel(daily_quests_overlay, false)
	var source := _daily_quests_source()
	if source != null:
		if source.has_signal("failed") and not source.is_connected("failed", Callable(self, "_on_daily_quest_failed")):
			source.connect("failed", Callable(self, "_on_daily_quest_failed"))
	_refresh_daily_quests()


func _connect_daily_quests_panel(panel: Control, is_inline: bool) -> void:
	panel.connect("reroll_requested", _on_daily_quest_reroll_requested)
	panel.connect("weekly_claim_requested", _on_daily_quest_weekly_claimed)
	panel.connect("closed", _on_daily_quests_overlay_closed)
	panel.connect("data_changed", _on_daily_quests_data_changed)
	if is_inline:
		panel.connect("open_requested", _open_daily_quests_overlay)
		if not panel.resized.is_connected(_on_daily_quests_panel_resized):
			panel.resized.connect(_on_daily_quests_panel_resized)


## Жёлтая кнопка «ЗАДАНИЯ» 235x48 сразу под `menu_level_label` в колонке
## профиля инвентаря. Бейдж 0/3 показывает выполненные задания дня.
## Выключено центральным флагом: ни кнопки, ни бейджа в инвентаре нет.
func _build_daily_quests_button(parent: VBoxContainer) -> void:
	if not FEATURE_FLAGS.DAILY_QUESTS_UI_ENABLED:
		return
	if not DeviceProfile.mobile_ui:
		return
	var scale := _mobile_design_scale()
	daily_quests_button = Button.new()
	daily_quests_button.name = "DailyQuestsButton"
	daily_quests_button.text = "ЗАДАНИЯ"
	daily_quests_button.focus_mode = Control.FOCUS_NONE
	daily_quests_button.custom_minimum_size = Vector2(235.0, 48.0) * scale
	daily_quests_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	daily_quests_button.add_theme_font_override("font", font)
	daily_quests_button.add_theme_font_size_override("font_size", _fs(18))
	daily_quests_button.add_theme_color_override("font_color", Color(0.16, 0.1, 0.02))
	daily_quests_button.add_theme_color_override("font_hover_color", Color(0.1, 0.06, 0.01))
	daily_quests_button.add_theme_color_override("font_pressed_color", Color(0.1, 0.06, 0.01))
	daily_quests_button.add_theme_stylebox_override("normal", _play_button_style(false, false))
	daily_quests_button.add_theme_stylebox_override("hover", _play_button_style(true, false))
	daily_quests_button.add_theme_stylebox_override("pressed", _play_button_style(true, false))
	daily_quests_button.pressed.connect(_open_daily_quests_overlay)
	parent.add_child(daily_quests_button)
	daily_quests_badge = _make_label("0/3", 18, Color(0.2, 0.12, 0.03))
	daily_quests_badge.name = "DailyQuestsBadge"
	daily_quests_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	daily_quests_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	daily_quests_button.add_child(daily_quests_badge)
	daily_quests_badge.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	daily_quests_badge.offset_left = 0.0
	daily_quests_badge.offset_right = -12.0
	daily_quests_badge.offset_top = 0.0
	daily_quests_badge.offset_bottom = 0.0
	daily_quests_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _open_daily_quests_overlay() -> void:
	if not FEATURE_FLAGS.DAILY_QUESTS_UI_ENABLED:
		return
	var target := daily_quests_overlay
	if target == null or not is_instance_valid(target):
		target = daily_quests_panel
	if target == null or not is_instance_valid(target):
		return
	if inventory_scroll != null and is_instance_valid(inventory_scroll):
		_daily_quests_saved_scroll = inventory_scroll.scroll_vertical
	# Карточки уже расставлены: панель центрируется по их группе.
	if not DeviceProfile.mobile_ui:
		_layout_hero_cards()
	_request_daily_quests()
	_refresh_daily_quests()
	if target.has_method("open_overlay"):
		target.call("open_overlay")


func _on_daily_quests_overlay_closed() -> void:
	# Оверлей рисовался поверх инвентаря: возвращаем ровно тот же скролл.
	_restore_inventory_scroll.call_deferred()


func _restore_inventory_scroll() -> void:
	if inventory_scroll == null or not is_instance_valid(inventory_scroll):
		return
	inventory_scroll.scroll_vertical = _daily_quests_saved_scroll


func _refresh_daily_quests() -> void:
	# Kill-switch: no panels exist while the flag is off, and this also keeps
	# every caller (profile refresh, welcome flow) from rebuilding anything.
	if not FEATURE_FLAGS.DAILY_QUESTS_UI_ENABLED:
		return
	if daily_quests_panel != null and is_instance_valid(daily_quests_panel):
		daily_quests_panel.call("refresh_from_source")
	if daily_quests_overlay != null and daily_quests_overlay != daily_quests_panel \
			and is_instance_valid(daily_quests_overlay):
		daily_quests_overlay.call("refresh_from_source")


func _on_daily_quests_data_changed(completed: int, total: int) -> void:
	if daily_quests_badge != null and is_instance_valid(daily_quests_badge):
		daily_quests_badge.text = "%d/%d" % [completed, total]
	call_deferred("_layout_daily_quests_table")
	call_deferred("_layout_action_buttons")


func _on_daily_quests_panel_resized() -> void:
	# Высоту стола задаёт _layout_daily_quests_table (tween панели гасится).
	call_deferred("_layout_daily_quests_table")
	call_deferred("_layout_action_buttons")


func _on_daily_quest_reroll_requested(slot: int) -> void:
	var source := _daily_quests_source()
	if source == null:
		return
	if source.has_method("reroll"):
		source.call("reroll", slot)
	elif source.has_method("request_reroll"):
		source.call("request_reroll", slot)


func _on_daily_quest_weekly_claimed(item_id: int) -> void:
	var source := _daily_quests_source()
	if source == null:
		return
	if source.has_method("claim_weekly"):
		source.call("claim_weekly", item_id)
	elif source.has_method("request_weekly_claim"):
		if item_id <= 0:
			source.call("request_weekly_claim")
		else:
			source.call("request_weekly_claim", item_id)


func _daily_quests_source() -> Node:
	return get_node_or_null("/root/DailyQuests")


## /profile даёт компактный daily-блок; полный /quests (строки, дни, замены)
## запрашивается, когда профиль уже есть на сервере.
func _request_daily_quests() -> void:
	# Kill-switch: while the UI is hidden the lobby makes no /quests request.
	if not FEATURE_FLAGS.DAILY_QUESTS_UI_ENABLED:
		return
	var source := _daily_quests_source()
	if source == null:
		return
	if source.has_method("on_lobby_entered"):
		source.call("on_lobby_entered")


func _on_daily_quest_failed(error: String) -> void:
	match error:
		"limit":
			_show_info("Замены на сегодня закончились. Бесплатная уже использована, платных больше нет.")
		"shards":
			_show_info("Не хватает осколков на замену.")
		"completed":
			_show_info("Выполненное задание заменить нельзя.")
		"not_claimable":
			_show_info("Недельная награда откроется, когда все 7 дней будут закрыты.")
		_:
			pass


func _mobile_design_scale() -> float:
	var viewport_size := get_viewport_rect().size
	if viewport_size.y <= 0.0:
		return 1.0
	return minf(viewport_size.x / 844.0, viewport_size.y / 390.0)


## Стол ежедневок: x=28, width=min(380, W*0.27). По вертикали — по центру
## между профилем и «ИГРАТЬ»: top = profile.bottom + max(24, свободное/2),
## но не ниже play.top - height - 24.
func _layout_daily_quests_table() -> void:
	if daily_quests_panel == null or not is_instance_valid(daily_quests_panel):
		return
	if DeviceProfile.mobile_ui:
		return
	var viewport_width := get_viewport_rect().size.x
	if viewport_width <= 0.0:
		return
	var width := 300.0
	daily_quests_panel.offset_left = 28.0
	daily_quests_panel.offset_right = 28.0 + width
	if profile_button == null or play_button == null:
		return
	var origin := get_global_rect().position
	var profile_bottom := profile_button.get_global_rect().end.y - origin.y
	var play_top := play_button.get_global_rect().position.y - origin.y
	var quest_count := 0
	var panel_quests: Variant = daily_quests_panel.get("quests")
	if panel_quests is Array:
		quest_count = (panel_quests as Array).size()
	var table_height := 48.0
	if daily_quests_panel.has_method("panel_height_for"):
		table_height = float(daily_quests_panel.call("panel_height_for", quest_count))
	else:
		table_height = daily_quests_panel.size.y
	table_height = clampf(table_height, 48.0, 246.0)
	var available := play_top - profile_bottom
	var gap := maxf(16.0, (available - table_height) * 0.5)
	var top := profile_bottom + gap
	var bottom := play_top - gap
	# Стол — единственный владелец высоты: гасим tween панели, чтобы он
	# не растянул offset_bottom на старую высоту.
	var running: Variant = daily_quests_panel.get("_tween")
	if running is Tween:
		var running_tween := running as Tween
		if running_tween.is_valid():
			running_tween.kill()
	daily_quests_panel.offset_top = top
	daily_quests_panel.offset_bottom = bottom
	daily_quests_panel.custom_minimum_size = Vector2(width, table_height)


## Общий layout одобренного макета 28.11.2026: логотип -> таблица ->
## кнопки -> карточки (карточки читают уже посчитанные rect'ы).
func _layout_lobby_layout() -> void:
	_layout_lobby_logo()
	_layout_daily_quests_table()
	_layout_action_buttons()
	_layout_hero_cards()


## Вариант 1: левая колонка, левый край 28, блок 300.
## PLAY 300x56, ОБУЧЕНИЕ 300x44 (зазор 10), ниже шестерёнка 44x44 +
## ПРАВИЛА 246x44. Низ шестерёнки = H-24, блок прижат к нижнему краю.
func _layout_action_buttons() -> void:
	if DeviceProfile.mobile_ui:
		# The phone buttons come from the baked mobile layout (ui_layout.json).
		return
	if play_button == null or tutorial_button == null:
		return
	var viewport_height := get_viewport_rect().size.y
	if viewport_height <= 0.0:
		return
	var left := 28.0
	var block_w := 300.0
	var play_h := 56.0
	var tutorial_h := 44.0
	var side_h := 44.0
	var gap := 10.0
	var gear_bottom := viewport_height - 24.0
	var gear_top := gear_bottom - side_h
	var tutorial_bottom := gear_top - gap
	var tutorial_top := tutorial_bottom - tutorial_h
	var play_bottom := tutorial_top - gap
	var play_top := play_bottom - play_h
	for button in [play_button, tutorial_button]:
		button.anchor_left = 0.0
		button.anchor_right = 0.0
		button.anchor_top = 0.0
		button.anchor_bottom = 0.0
	play_button.offset_left = left
	play_button.offset_right = left + block_w
	play_button.offset_top = play_top
	play_button.offset_bottom = play_bottom
	play_button.custom_minimum_size = Vector2(block_w, play_h)
	tutorial_button.offset_left = left
	tutorial_button.offset_right = left + block_w
	tutorial_button.offset_top = tutorial_top
	tutorial_button.offset_bottom = tutorial_bottom
	tutorial_button.custom_minimum_size = Vector2(block_w, tutorial_h)

	var side_top := tutorial_button.offset_bottom + gap
	if settings_button != null and is_instance_valid(settings_button):
		settings_button.anchor_left = 0.0
		settings_button.anchor_right = 0.0
		settings_button.anchor_top = 0.0
		settings_button.anchor_bottom = 0.0
		settings_button.offset_left = left
		settings_button.offset_right = left + side_h
		settings_button.offset_top = side_top
		settings_button.offset_bottom = side_top + side_h
		settings_button.custom_minimum_size = Vector2(side_h, side_h)
		var gear_icon := settings_button.get_node_or_null("GearIcon") as Control
		if gear_icon != null:
			gear_icon.offset_left = 10.0
			gear_icon.offset_top = 10.0
			gear_icon.offset_right = -10.0
			gear_icon.offset_bottom = -10.0
	if rules_button != null and is_instance_valid(rules_button):
		rules_button.anchor_left = 0.0
		rules_button.anchor_right = 0.0
		rules_button.anchor_top = 0.0
		rules_button.anchor_bottom = 0.0
		rules_button.offset_left = left + side_h + gap
		rules_button.offset_right = left + block_w
		rules_button.offset_top = side_top
		rules_button.offset_bottom = side_top + side_h
		rules_button.custom_minimum_size = Vector2(block_w - side_h - gap, side_h)


## Карточки героев.
##
## Крупный ряд: left = 352 (правее колонки профиля и кнопок 28..328),
## right = W - 28, top = логотип.bottom + 18 (и не выше магазина),
## bottom = H - 24. Ширины заполняют область
## (side + 1.15*side + side = area_w - 2*gap), центр = вся высота, бока = 75 %
## высоты центра. Группа начинается от левого края области, без центрирования.
##
## С включёнными ежедневками стол стоит в левой колонке, поэтому left
## сдвигается за него: max(table.right + 24, 352). Без стола остаётся 352 —
## карточки по-прежнему крупные и занимают всю ширину справа от кнопок;
## левая колонка (профиль сверху, кнопки снизу) не сдвигается.
func _layout_hero_cards() -> void:
	if DeviceProfile.mobile_ui:
		return
	if cards.size() < 3 or lobby_logo == null:
		return
	var viewport := get_viewport_rect().size
	if viewport.x <= 0.0 or viewport.y <= 0.0:
		return
	var area_left := 352.0
	if FEATURE_FLAGS.DAILY_QUESTS_UI_ENABLED \
			and daily_quests_panel != null and is_instance_valid(daily_quests_panel):
		area_left = maxf(daily_quests_panel.get_rect().end.x + 24.0, 352.0)
	var logo_bottom := lobby_logo.get_rect().end.y
	var shop_bottom := 0.0
	if shard_shop_button != null and is_instance_valid(shard_shop_button):
		shop_bottom = shard_shop_button.get_rect().end.y
	var area_right := viewport.x - 28.0
	var area_top := maxf(logo_bottom + 18.0, shop_bottom + 12.0)
	var area_bottom := viewport.y - 24.0
	var area_w := area_right - area_left
	var area_h := area_bottom - area_top
	if area_w <= 120.0 or area_h <= 120.0:
		return

	var center_h := area_h
	var side_h := center_h * 0.75
	var gap := maxf(12.0, viewport.x * 0.012)
	var available := area_w - 2.0 * gap
	if available <= 60.0:
		return
	# Ширины заполняют область: side + 1.15*side + side.
	var side_w := available / 3.15
	var center_w := side_w * 1.15

	var group_center_y := area_top + (area_h - center_h) * 0.5
	var side_y := area_top + (area_h - side_h) * 0.5
	var left_x := area_left
	var center_x := left_x + side_w + gap
	var right_x := center_x + center_w + gap
	var rects := [
		Rect2(Vector2(left_x, side_y), Vector2(side_w, side_h)),
		Rect2(Vector2(center_x, group_center_y), Vector2(center_w, center_h)),
		Rect2(Vector2(right_x, side_y), Vector2(side_w, side_h)),
	]
	for index in mini(cards.size(), 3):
		var card := cards[index] as Control
		if card == null or not is_instance_valid(card):
			continue
		var card_rect: Rect2 = rects[index]
		card.anchor_left = 0.0
		card.anchor_top = 0.0
		card.anchor_right = 0.0
		card.anchor_bottom = 0.0
		card.offset_left = card_rect.position.x
		card.offset_top = card_rect.position.y
		card.offset_right = card_rect.end.x
		card.offset_bottom = card_rect.end.y
		card.custom_minimum_size = Vector2.ZERO
		card.modulate = Color.WHITE
		if index < card_images.size():
			# Fill the wider cards: the portrait shader rounds the corners, so
			# covering (instead of letterboxing) keeps the art edge to edge.
			card_images[index].stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		if index < card_portrait_materials.size():
			var material := card_portrait_materials[index]
			if material != null:
				var footer_h := 46.0 if index == 1 else 38.0
				material.set_shader_parameter(
					"rect_size",
					Vector2(card_rect.size.x - 6.0, card_rect.size.y - footer_h - 8.0 - 3.0)
				)
	# Меню ежедневок над карточками: панель встаёт по центру группы карточек,
	# а не по центру экрана. Иначе её левый край уходил на левую карточку, а
	# правая оставалась снаружи — карточки выглядели по-разному.
	if daily_quests_overlay != null and daily_quests_overlay != daily_quests_panel \
			and is_instance_valid(daily_quests_overlay) \
			and daily_quests_overlay.has_method("set_desktop_center_x"):
		var center_card: Rect2 = rects[1]
		daily_quests_overlay.call(
			"set_desktop_center_x", center_card.position.x + center_card.size.x * 0.5
		)


func _build_shard_shop_button() -> void:
	shard_shop_button = Button.new()
	var button: Button = shard_shop_button
	button.name = "ShardShopButton"
	button.anchor_left = 0.77
	button.anchor_top = 0.025
	button.anchor_right = 0.98
	button.anchor_bottom = 0.14
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_stylebox_override("normal", _action_style(false, false))
	button.add_theme_stylebox_override("hover", _action_style(false, true))
	button.add_theme_stylebox_override("pressed", _action_style(false, true))
	button.pressed.connect(_open_shard_shop)
	add_child(button)

	var content := VBoxContainer.new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_theme_constant_override("separation", 0)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(content)
	var balance_row := HBoxContainer.new()
	balance_row.alignment = BoxContainer.ALIGNMENT_CENTER
	balance_row.add_theme_constant_override("separation", 6)
	shard_amount_label = _make_label(str(MetaProgression.sky_shards), 27, Color(0.43, 0.84, 1.0))
	balance_row.add_child(shard_amount_label)
	balance_row.add_child(_shard_icon(30))
	content.add_child(balance_row)
	content.add_child(_make_label("Магазин", 20 if DeviceProfile.mobile_ui else 16, Color(0.72, 0.77, 0.86)))


func _build_shard_shop() -> void:
	shard_shop_overlay = ColorRect.new()
	shard_shop_overlay.name = "ShardShopOverlay"
	shard_shop_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shard_shop_overlay.color = Color(0.005, 0.008, 0.018, 0.84)
	shard_shop_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	shard_shop_overlay.visible = false
	shard_shop_overlay.z_index = 20
	add_child(shard_shop_overlay)

	var mobile := DeviceProfile.mobile_ui
	shop_panel = PanelContainer.new()
	shop_panel.name = "ShardShopPanel"
	if mobile:
		shop_panel.anchor_left = 0.02
		shop_panel.anchor_top = 0.01
		shop_panel.anchor_right = 0.98
		shop_panel.anchor_bottom = 0.99
	else:
		shop_panel.anchor_left = 0.11
		shop_panel.anchor_top = 0.09
		shop_panel.anchor_right = 0.89
		shop_panel.anchor_bottom = 0.91
	shop_panel.add_theme_stylebox_override("panel", _panel_style_borderless(Color(0.035, 0.045, 0.07, 0.98)))
	shard_shop_overlay.add_child(shop_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 8 if mobile else 14)
	margin.add_theme_constant_override("margin_right", 8 if mobile else 14)
	margin.add_theme_constant_override("margin_top", 6 if mobile else 12)
	margin.add_theme_constant_override("margin_bottom", 6 if mobile else 12)
	shop_panel.add_child(margin)

	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 6 if mobile else 10)
	margin.add_child(layout)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	layout.add_child(header)
	var title := _make_label("МАГАЗИН", 22 if mobile else 28, GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	header.add_child(title)
	var balance_row := HBoxContainer.new()
	balance_row.alignment = BoxContainer.ALIGNMENT_CENTER
	balance_row.add_theme_constant_override("separation", 6)
	shop_balance_label = _make_label(str(MetaProgression.sky_shards), 20 if mobile else 24, Color(0.43, 0.84, 1.0))
	balance_row.add_child(shop_balance_label)
	balance_row.add_child(_shard_icon(20 if mobile else 26))
	header.add_child(balance_row)
	shop_balance_row = balance_row
	var topup_button := _make_action_button("КУПИТЬ ОСКОЛКИ", true)
	topup_button.name = "TopupButton"
	topup_button.custom_minimum_size = Vector2(170, 38) if mobile else Vector2(230, 46)
	topup_button.add_theme_font_size_override("font_size", _fs(13) if mobile else _fs(16))
	topup_button.pressed.connect(_open_topup_panel)
	header.add_child(topup_button)
	shop_topup_button = topup_button
	var close_button := _make_action_button("×", false)
	close_button.custom_minimum_size = Vector2(38, 38) if mobile else Vector2(46, 46)
	close_button.add_theme_font_size_override("font_size", _fs(20) if mobile else _fs(24))
	close_button.pressed.connect(_close_shard_shop)
	header.add_child(close_button)
	shop_close_button = close_button

	var tabs := HBoxContainer.new()
	tabs.name = "ShopHeroTabs"
	tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	tabs.add_theme_constant_override("separation", 10)
	layout.add_child(tabs)
	shop_tabs = tabs
	shop_hero_buttons.clear()
	for i in range(SHOP_HERO_TABS.size()):
		var tab: Dictionary = SHOP_HERO_TABS[i]
		var tab_button := Button.new()
		tab_button.name = "ShopHeroTab%s" % String(tab["key"])
		tab_button.text = String(tab["name"])
		tab_button.icon = load(String(tab["portrait"])) as Texture2D
		tab_button.expand_icon = true
		tab_button.custom_minimum_size = Vector2(150, 46) if mobile else Vector2(210, 58)
		tab_button.focus_mode = Control.FOCUS_NONE
		tab_button.add_theme_font_override("font", font)
		tab_button.add_theme_font_size_override("font_size", _fs(15) if mobile else _fs(18))
		tab_button.add_theme_constant_override("icon_max_width", 32 if mobile else 44)
		tab_button.pressed.connect(_select_shop_hero.bind(i))
		tabs.add_child(tab_button)
		shop_hero_buttons.append(tab_button)

	var cards_area := HBoxContainer.new()
	cards_area.name = "ShopCardsArea"
	cards_area.add_theme_constant_override("separation", 6 if mobile else 10)
	cards_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(cards_area)
	shop_cards_area = cards_area
	var left_button := _make_action_button("‹", false)
	left_button.custom_minimum_size = Vector2(28, 28) if mobile else Vector2(34, 34)
	left_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	left_button.add_theme_font_size_override("font_size", _fs(18) if mobile else _fs(20))
	left_button.pressed.connect(_change_shop_page.bind(-1))
	cards_area.add_child(left_button)
	shop_cards_row = HBoxContainer.new()
	shop_cards_row.name = "ShopCards"
	shop_cards_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shop_cards_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	shop_cards_row.add_theme_constant_override("separation", 6 if mobile else 10)
	cards_area.add_child(shop_cards_row)
	var right_button := _make_action_button("›", false)
	right_button.custom_minimum_size = Vector2(28, 28) if mobile else Vector2(34, 34)
	right_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	right_button.add_theme_font_size_override("font_size", _fs(18) if mobile else _fs(20))
	right_button.pressed.connect(_change_shop_page.bind(1))
	cards_area.add_child(right_button)

	shop_page_label = _make_label("1 / 1", 12 if mobile else 14, Color(0.62, 0.68, 0.78))
	layout.add_child(shop_page_label)
	shop_hint_label = _make_label("Оружие и скины надеваются в инвентаре", 11 if mobile else 15, Color(0.6, 0.66, 0.76))
	layout.add_child(shop_hint_label)

	_build_topup_panel()
	# Keep the buy-shards entry point visible as a placeholder until payments are live.
	shop_topup_button.visible = true
	_refresh_shop()


func _shop_items_for(hero_index: int) -> Array:
	var hero_class := int(SHOP_HERO_TABS[hero_index]["class"])
	var items: Array = []
	# Крылья временно убраны из игры — в магазине только оружие.
	for item in WeaponCatalog.items_for_class(hero_class):
		items.append({
			"type": "weapon",
			"id": int(item["id"]),
			"name": String(item["name"]),
			"price": int(item["price"]),
			"icon": load(String(item["icon"])) as Texture2D,
			"rarity": String(item.get("rarity", "Оружие")),
			"description": String(item.get("description", "")),
		})
	for skin in SkinCatalog.items_for_class(hero_class):
		items.append({
			"type": "skin",
			"id": int(skin["id"]),
			"unlock_id": SkinCatalog.unlock_id(int(skin["id"])),
			"name": String(skin["name"]),
			"price": int(skin["price"]),
			"icon": load(String(skin["icon"])) as Texture2D,
			"card": String(skin.get("card", "")),
			"tier": String(skin.get("tier", "")),
			"rarity": String(skin.get("rarity", "Скин")),
			"description": String(skin.get("description", "")),
		})
	return items


func _shop_page_count() -> int:
	return maxi(1, ceili(float(_shop_items_for(shop_selected_hero).size()) / 3.0))


func _select_shop_hero(index: int) -> void:
	if index == shop_selected_hero:
		return
	shop_selected_hero = clampi(index, 0, SHOP_HERO_TABS.size() - 1)
	shop_page = 0
	_refresh_shop()


func _change_shop_page(delta: int) -> void:
	shop_page = wrapi(shop_page + delta, 0, _shop_page_count())
	_refresh_shop()


func _style_shop_tab(button: Button, active: bool) -> void:
	var normal := _action_style(active, false)
	normal.bg_color = Color(0.18, 0.14, 0.08, 0.94) if active else Color(0.055, 0.07, 0.105, 0.92)
	normal.border_color = GOLD if active else Color(0.32, 0.38, 0.5, 0.7)
	var hovered := _action_style(active, true)
	hovered.bg_color = Color(0.24, 0.19, 0.1, 0.98) if active else Color(0.1, 0.13, 0.18, 0.98)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hovered)
	button.add_theme_stylebox_override("pressed", hovered)
	button.add_theme_color_override("font_color", GOLD if active else Color(0.72, 0.77, 0.87))


func _shop_item_owned(item: Dictionary) -> bool:
	if String(item["type"]) == "wing":
		return int(item["id"]) in MetaProgression.unlocked_wings
	if String(item["type"]) == "skin":
		return MetaProgression.is_skin_unlocked(int(item["id"]))
	return int(item["id"]) in MetaProgression.unlocked_weapons


func _refresh_shop() -> void:
	if shop_balance_label != null:
		shop_balance_label.text = str(MetaProgression.sky_shards)
	if shop_cards_row == null or shop_hero_buttons.is_empty():
		return
	for i in range(shop_hero_buttons.size()):
		_style_shop_tab(shop_hero_buttons[i], i == shop_selected_hero)
	for child in shop_cards_row.get_children():
		shop_cards_row.remove_child(child)
		child.queue_free()
	var items := _shop_items_for(shop_selected_hero)
	var page_count := _shop_page_count()
	shop_page = clampi(shop_page, 0, page_count - 1)
	var start := shop_page * 3
	var shown := 0
	if items.is_empty():
		var empty_card := PanelContainer.new()
		empty_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		empty_card.add_theme_stylebox_override("panel", _panel_style(Color(0.3, 0.36, 0.48, 0.6), Color(0.055, 0.07, 0.105, 0.9)))
		var empty_label := _make_label("Для этого героя товаров пока нет", 16, Color(0.6, 0.66, 0.76))
		empty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		empty_card.add_child(empty_label)
		shop_cards_row.add_child(empty_card)
		for i in range(2):
			var spacer := Control.new()
			spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			shop_cards_row.add_child(spacer)
	else:
		for i in range(start, mini(items.size(), start + 3)):
			shop_cards_row.add_child(_make_shop_card(items[i]))
			shown += 1
		for i in range(3 - shown):
			var spacer := Control.new()
			spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			shop_cards_row.add_child(spacer)
	if shop_page_label != null:
		shop_page_label.text = "%d / %d" % [shop_page + 1, page_count]


func _make_shop_card(item: Dictionary) -> Control:
	var mobile := DeviceProfile.mobile_ui
	# 1440x734 (logical 1412x720 with the project's canvas_items stretch) leaves
	# the three-card row only ~367 px: keep a compact image floor and tighter
	# vertical rhythm so the buy button always sits inside the card. Mobile and
	# tall desktops keep the original spacing.
	var compact_desktop := not mobile and get_viewport_rect().size.y < 820.0
	var is_legend_skin := String(item["type"]) == "skin" and not String(item.get("tier", "")).is_empty()
	var card := PanelContainer.new()
	card.name = "ShopCard_%s%d" % [String(item["type"]), int(item["id"])]
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# No outline on the cards (26.11.2026): the art is the frame. The legendary
	# skin still reads as legendary through its tier tag, purple type line and a
	# slightly purple plate.
	var card_fill := Color(0.075, 0.055, 0.12, 0.98) if is_legend_skin else Color(0.055, 0.07, 0.105, 0.98)
	card.add_theme_stylebox_override("panel", _panel_style_borderless(card_fill))
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 4 if mobile else (4 if compact_desktop else 6))
	card.add_child(content)

	# The image area takes every pixel the card has left after the name, price
	# and button. A skin card (SkinCatalog.card) is COVERED so the character
	# fills the whole width instead of sitting in a small letterboxed box; a
	# weapon icon is CENTERED and keeps its full outline, so it matches the skin
	# height without cropping or stretching.
	var card_image := String(item.get("card", ""))
	var preview_stack := Control.new()
	preview_stack.name = "ShopCardImage"
	preview_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_stack.custom_minimum_size = (
		Vector2(120, 96)
		if mobile
		else Vector2(190, 118 if compact_desktop else 150)
	)
	content.add_child(preview_stack)
	var preview := TextureRect.new()
	if not card_image.is_empty():
		preview.texture = load(card_image) as Texture2D
	elif item.has("icon"):
		preview.texture = item["icon"] as Texture2D
	else:
		preview.texture = load(String(item["preview"])) as Texture2D
	preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = (
		TextureRect.STRETCH_KEEP_ASPECT_COVERED
		if not card_image.is_empty()
		else TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	)
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_stack.add_child(preview)

	var name_label := _make_label(String(item["name"]), 15 if mobile else 19, PALE)
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.clip_text = true
	content.add_child(name_label)
	var rarity := String(item.get("rarity", "Оружие"))
	var type_name := "Крылья" if String(item["type"]) == "wing" else ("Скин" if String(item["type"]) == "skin" else "Оружие · %s" % rarity)
	var type_color := GOLD if rarity == "Легендарное" else (Color(0.8, 0.55, 1.0) if String(item["type"]) == "skin" else (Color(1.0, 0.55, 0.4) if rarity == "Редкое" else Color(0.62, 0.68, 0.78)))
	content.add_child(_make_label(type_name, 10 if mobile else 12, type_color))

	var price_row := HBoxContainer.new()
	price_row.alignment = BoxContainer.ALIGNMENT_CENTER
	price_row.add_theme_constant_override("separation", 6)
	price_row.add_child(_make_label(str(int(item["price"])), 13 if mobile else 16, Color(0.78, 0.84, 0.94)))
	price_row.add_child(_shard_icon(14 if mobile else 18))
	content.add_child(price_row)

	var owned := _shop_item_owned(item)
	var purchase_id := int(item.get("unlock_id", item["id"]))
	var pending := MetaProgression.is_purchase_pending("weapon", purchase_id)
	var affordable := MetaProgression.sky_shards >= int(item["price"])
	var profile_ready := MetaProgression.profile_loaded
	var button_text := "Куплено" if owned else ("Покупка..." if pending else ("Загрузка..." if not profile_ready else "Купить"))
	var buy_button := _make_action_button(button_text, not owned and affordable and profile_ready)
	buy_button.name = "ShopBuy_%s%d" % [String(item["type"]), int(item["id"])]
	buy_button.custom_minimum_size = Vector2(0, 32) if mobile else Vector2(0, 38 if compact_desktop else 40)
	buy_button.add_theme_font_size_override("font_size", _fs(13) if mobile else _fs(16))
	buy_button.disabled = owned or pending or not profile_ready
	buy_button.pressed.connect(_on_shop_item_pressed.bind(item))
	content.add_child(buy_button)
	if compact_desktop:
		# A few pixels of air below the button so the rounded card edge never
		# reads as a cropped button on short desktop windows.
		var bottom_pad := Control.new()
		bottom_pad.name = "ShopCardBottomPad"
		bottom_pad.custom_minimum_size = Vector2(0, 4)
		bottom_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_child(bottom_pad)
	return card


func _on_shop_item_pressed(item: Dictionary) -> void:
	if _shop_item_owned(item):
		return
	if not MetaProgression.profile_loaded:
		MetaProgression.load_profile(MetaProgression.player_id)
		return
	if int(item["price"]) > MetaProgression.sky_shards:
		if Platform.is_purchase_available():
			_open_topup_panel()
		else:
			_show_info("Недостаточно осколков. Их можно заработать в бою.")
		return
	var ok := false
	if String(item["type"]) == "wing":
		ok = MetaProgression.buy_wing(int(item["id"]), int(item["price"]))
	elif String(item["type"]) == "skin":
		ok = MetaProgression.buy_skin(int(item["id"]), int(item["price"]))
	else:
		ok = MetaProgression.buy_weapon(int(item["id"]), int(item["price"]))
	if ok:
		_refresh_shop()
		_refresh_wing_shop()
		_refresh_weapon_shop()
	else:
		_show_purchase_error()


func _show_purchase_error() -> void:
	if MetaProgression.player_id <= 0:
		_show_info("Сначала сохраните никнейм и дождитесь регистрации профиля.")
	elif not MetaProgression.profile_loaded:
		MetaProgression.load_profile(MetaProgression.player_id)
		_show_info("Загружаем профиль и баланс с сервера.")
	elif MetaProgression.pending_purchase_type != "":
		_show_info("Покупка уже обрабатывается.")
	else:
		_show_info("Покупку не удалось отправить.")


func _build_topup_panel() -> void:
	topup_panel = SHARD_TOPUP_SCENE.instantiate() as PanelContainer
	topup_panel.name = "ShardTopupPanel"
	topup_panel.visible = false
	topup_panel.z_index = 2
	topup_panel.set_anchors_preset(Control.PRESET_CENTER)
	topup_panel.offset_left = -250.0
	topup_panel.offset_right = 250.0
	topup_panel.offset_top = -180.0
	topup_panel.offset_bottom = 180.0
	shard_shop_overlay.add_child(topup_panel)


func _open_topup_panel() -> void:
	if topup_panel != null:
		topup_panel.visible = true
		topup_panel.call("refresh")
		# Standalone hides the slider/price/pay rows; a fixed 500x360 card
		# then showed a big empty box. Size the card to its visible content
		# and keep it centred in both the standalone and VK/OK variants.
		_fit_topup_panel.call_deferred()


func _fit_topup_panel() -> void:
	if topup_panel == null or not is_instance_valid(topup_panel):
		return
	var min_size := topup_panel.get_combined_minimum_size()
	var view := get_viewport_rect().size
	var width := minf(maxf(500.0, min_size.x), view.x * 0.92)
	var height := minf(maxf(150.0, min_size.y), view.y * 0.92)
	topup_panel.offset_left = -width * 0.5
	topup_panel.offset_right = width * 0.5
	topup_panel.offset_top = -height * 0.5
	topup_panel.offset_bottom = height * 0.5


func _close_topup_panel() -> void:
	if topup_panel != null:
		topup_panel.visible = false


func _open_shard_shop() -> void:
	shard_shop_overlay.visible = true
	_close_topup_panel()
	_refresh_shop()


func _close_shard_shop() -> void:
	_close_topup_panel()
	shard_shop_overlay.visible = false


func _build_info_popup() -> void:
	info_overlay = ColorRect.new()
	info_overlay.name = "InfoOverlay"
	info_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	info_overlay.color = Color(0.005, 0.008, 0.018, 0.82)
	info_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	info_overlay.visible = false
	info_overlay.z_index = 60
	add_child(info_overlay)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_overlay.add_child(center)
	info_panel = PanelContainer.new()
	info_panel.name = "InfoPanel"
	info_panel.custom_minimum_size = Vector2(560, 0)
	info_panel.add_theme_stylebox_override("panel", _panel_style(GOLD, Color(0.035, 0.045, 0.07, 0.98)))
	center.add_child(info_panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 34)
	margin.add_theme_constant_override("margin_right", 34)
	margin.add_theme_constant_override("margin_top", 26)
	margin.add_theme_constant_override("margin_bottom", 26)
	info_panel.add_child(margin)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 14)
	margin.add_child(content)
	var ornament := _make_label("*", 30, GOLD)
	ornament.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(ornament)
	info_title_label = _make_label("", 27, GOLD)
	info_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(info_title_label)
	info_message_label = _make_label("", 18, PALE)
	info_message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info_message_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	info_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_message_label.custom_minimum_size = Vector2(490, 0)
	content.add_child(info_message_label)
	info_ok_button = _make_action_button("Хорошо", true)
	info_ok_button.focus_mode = Control.FOCUS_ALL
	info_ok_button.custom_minimum_size = Vector2(210, 46)
	info_ok_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	info_ok_button.add_theme_font_size_override("font_size", _fs(17))
	info_ok_button.pressed.connect(_hide_info_popup)
	content.add_child(info_ok_button)


func _hide_info_popup() -> void:
	if info_overlay != null:
		info_overlay.visible = false


func _show_info(message: String, title: String = "Небесные осколки") -> void:
	if info_overlay == null:
		return
	info_title_label.text = title
	info_message_label.text = message
	info_overlay.visible = true
	info_ok_button.grab_focus()


## Moderation UI: the server owns the ban/warning state in NetworkClient, the
## lobby only presents it. The ban card sits above every other layer (Welcome
## included) and offers no Play/Tutorial/shop actions.
func _build_moderation_ui() -> void:
	moderation_warning_overlay = ColorRect.new()
	moderation_warning_overlay.name = "WarningOverlay"
	moderation_warning_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	moderation_warning_overlay.color = Color(0.005, 0.008, 0.018, 0.78)
	moderation_warning_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	moderation_warning_overlay.visible = false
	moderation_warning_overlay.z_index = 250
	add_child(moderation_warning_overlay)
	var warning_center := CenterContainer.new()
	warning_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	warning_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	moderation_warning_overlay.add_child(warning_center)
	var warning_panel := PanelContainer.new()
	warning_panel.name = "WarningPanel"
	warning_panel.custom_minimum_size = Vector2(360 if DeviceProfile.mobile_ui else 520, 0)
	warning_panel.add_theme_stylebox_override("panel", _panel_style(GOLD, Color(0.035, 0.045, 0.07, 0.99)))
	warning_center.add_child(warning_panel)
	var warning_margin := MarginContainer.new()
	warning_margin.add_theme_constant_override("margin_left", 26)
	warning_margin.add_theme_constant_override("margin_right", 26)
	warning_margin.add_theme_constant_override("margin_top", 22)
	warning_margin.add_theme_constant_override("margin_bottom", 22)
	warning_panel.add_child(warning_margin)
	var warning_content := VBoxContainer.new()
	warning_content.add_theme_constant_override("separation", 12)
	warning_margin.add_child(warning_content)
	var warning_ornament := _make_label("!", 32, GOLD)
	warning_ornament.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	warning_content.add_child(warning_ornament)
	var warning_title := _make_label("ПРЕДУПРЕЖДЕНИЕ", 27, GOLD)
	warning_title.name = "WarningTitle"
	warning_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	warning_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	warning_content.add_child(warning_title)
	moderation_warning_reason_label = _make_label("", 18, PALE)
	moderation_warning_reason_label.name = "WarningReason"
	moderation_warning_reason_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	moderation_warning_reason_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	moderation_warning_reason_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	moderation_warning_reason_label.custom_minimum_size = Vector2(300 if DeviceProfile.mobile_ui else 450, 0)
	warning_content.add_child(moderation_warning_reason_label)
	var warning_hint := _make_label("Игра остаётся доступной. Правила — в разделе «Правила».", 14, Color(0.62, 0.7, 0.82))
	warning_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	warning_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	warning_hint.custom_minimum_size = Vector2(300 if DeviceProfile.mobile_ui else 450, 0)
	warning_content.add_child(warning_hint)
	moderation_warning_ok_button = _make_action_button("Понятно", true)
	moderation_warning_ok_button.name = "WarningOk"
	moderation_warning_ok_button.focus_mode = Control.FOCUS_ALL
	moderation_warning_ok_button.custom_minimum_size = Vector2(210, 46)
	moderation_warning_ok_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	moderation_warning_ok_button.add_theme_font_size_override("font_size", _fs(17))
	moderation_warning_ok_button.pressed.connect(_hide_moderation_warning)
	warning_content.add_child(moderation_warning_ok_button)

	moderation_ban_overlay = ColorRect.new()
	moderation_ban_overlay.name = "BanOverlay"
	moderation_ban_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	moderation_ban_overlay.color = Color(0.02, 0.012, 0.02, 0.98)
	moderation_ban_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	moderation_ban_overlay.visible = false
	moderation_ban_overlay.z_index = 300
	add_child(moderation_ban_overlay)
	var ban_center := CenterContainer.new()
	ban_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ban_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	moderation_ban_overlay.add_child(ban_center)
	var ban_panel := PanelContainer.new()
	ban_panel.name = "BanPanel"
	ban_panel.custom_minimum_size = Vector2(360 if DeviceProfile.mobile_ui else 560, 0)
	ban_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.9, 0.42, 0.36), Color(0.075, 0.03, 0.04, 0.99)))
	ban_center.add_child(ban_panel)
	var ban_margin := MarginContainer.new()
	ban_margin.add_theme_constant_override("margin_left", 26)
	ban_margin.add_theme_constant_override("margin_right", 26)
	ban_margin.add_theme_constant_override("margin_top", 24)
	ban_margin.add_theme_constant_override("margin_bottom", 24)
	ban_panel.add_child(ban_margin)
	var ban_content := VBoxContainer.new()
	ban_content.add_theme_constant_override("separation", 14)
	ban_margin.add_child(ban_content)
	var ban_ornament := _make_label("!", 34, Color(0.96, 0.55, 0.48))
	ban_ornament.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ban_content.add_child(ban_ornament)
	var ban_title := _make_label("ДОСТУП ОГРАНИЧЕН", 28, Color(0.98, 0.64, 0.57))
	ban_title.name = "BanTitle"
	ban_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ban_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ban_content.add_child(ban_title)
	moderation_ban_reason_label = _make_label("", 18, PALE)
	moderation_ban_reason_label.name = "BanReason"
	moderation_ban_reason_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	moderation_ban_reason_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	moderation_ban_reason_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	moderation_ban_reason_label.custom_minimum_size = Vector2(300 if DeviceProfile.mobile_ui else 490, 0)
	ban_content.add_child(moderation_ban_reason_label)
	var ban_hint := _make_label("Если ограничение кажется ошибкой, напишите в поддержку.", 14, Color(0.62, 0.7, 0.82))
	ban_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ban_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ban_hint.custom_minimum_size = Vector2(300 if DeviceProfile.mobile_ui else 490, 0)
	ban_content.add_child(ban_hint)
	# Real contact instead of "напишите в поддержку" with no address: opens the
	# community group of the current platform, or the support e-mail.
	var ban_support_button := _make_action_button("Написать в поддержку", true)
	ban_support_button.name = "BanSupportButton"
	ban_support_button.custom_minimum_size = Vector2(0, 46)
	ban_support_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ban_support_button.add_theme_font_size_override("font_size", _fs(17))
	ban_support_button.pressed.connect(_open_support_link)
	ban_content.add_child(ban_support_button)


func _apply_moderation_state() -> void:
	if moderation_ban_overlay == null:
		return
	if NetworkClient.account_banned:
		_show_moderation_ban(NetworkClient.account_ban_reason)
	else:
		moderation_ban_overlay.visible = false
	if NetworkClient.warning_count > 0:
		# The profile request may have finished before the lobby connected its
		# signals; the stored fields are the same state the signal would carry.
		_handle_warning_update(NetworkClient.warning_count, NetworkClient.last_warning_reason, NetworkClient.last_warning_at)


func _on_account_ban_updated(banned: bool, reason: String) -> void:
	if banned:
		_show_moderation_ban(reason)
		return
	if moderation_ban_overlay != null:
		moderation_ban_overlay.visible = false
	if is_inside_tree():
		_refresh_welcome_overlay()


func _show_moderation_ban(reason: String) -> void:
	if moderation_ban_overlay == null:
		return
	_hide_moderation_warning()
	var clean := reason.strip_edges()
	if clean.is_empty():
		moderation_ban_reason_label.text = "Аккаунт ограничен модератором сервера."
	else:
		moderation_ban_reason_label.text = "Причина: " + clean
	moderation_ban_overlay.visible = true
	if _welcome_is_active():
		welcome_overlay.hide_overlay()
	if info_overlay != null:
		info_overlay.visible = false
	_close_touch_keyboard()


func _open_support_link() -> void:
	# A restricted player has no other way to ask for a review: open the
	# community of the current platform, or the support e-mail on standalone.
	SUPPORT_LINKS.open_url(SUPPORT_LINKS.support_url())


func _on_warnings_updated(count: int, reason: String, at: int) -> void:
	_handle_warning_update(count, reason, at)


## One card per new warning timestamp. A profile refresh re-emits the same
## warnings_updated payload, so the timestamp is remembered for the session
## (tree meta survives a lobby->match->lobby round trip).
func _handle_warning_update(count: int, reason: String, at: int) -> void:
	if moderation_warning_overlay == null or count <= 0:
		return
	# A ban outranks the warning; the warning is shown after an unban instead.
	if NetworkClient.account_banned:
		return
	var tree := get_tree()
	if at > 0:
		if int(tree.get_meta("moderation_warning_seen_at", 0)) == at:
			return
		tree.set_meta("moderation_warning_seen_at", at)
	else:
		if bool(tree.get_meta("moderation_generic_warning_shown", false)):
			return
		tree.set_meta("moderation_generic_warning_shown", true)
	_show_moderation_warning(reason, at)


func _show_moderation_warning(reason: String, at: int) -> void:
	if moderation_warning_overlay == null:
		return
	var clean := reason.strip_edges()
	if not clean.is_empty():
		moderation_warning_reason_label.text = "Причина: " + clean
	elif at > 0:
		moderation_warning_reason_label.text = "Модератор сделал замечание по правилам игры."
	else:
		moderation_warning_reason_label.text = "Есть замечание модератора по правилам игры."
	moderation_warning_overlay.visible = true
	if moderation_warning_ok_button != null:
		moderation_warning_ok_button.grab_focus()
	_close_touch_keyboard()


func _hide_moderation_warning() -> void:
	if moderation_warning_overlay != null:
		moderation_warning_overlay.visible = false


## The on-screen keyboard stacks at z=500; a moderation card must stay on top.
func _close_touch_keyboard() -> void:
	if touch_keyboard != null and is_instance_valid(touch_keyboard):
		touch_keyboard.call("close")


func is_moderation_ban_visible() -> bool:
	return moderation_ban_overlay != null and moderation_ban_overlay.visible


func is_moderation_warning_visible() -> bool:
	return moderation_warning_overlay != null and moderation_warning_overlay.visible


func _account_is_banned() -> bool:
	return NetworkClient.account_banned


func _is_vk_platform() -> bool:
	return Platform.platform_id == "vk"


func _is_ok_platform() -> bool:
	return Platform.platform_id == "ok"


func _is_platform_auth() -> bool:
	return _is_vk_platform() or _is_ok_platform()


func _build_welcome_overlay() -> void:
	welcome_overlay = WELCOME_OVERLAY_SCRIPT.new()
	welcome_overlay.name = "WelcomeOverlay"
	welcome_overlay.z_index = 200
	welcome_overlay.apply_play_styles(
		_play_button_style(false, false),
		_play_button_style(true, false),
		_play_button_style(true, false),
		_play_button_style(false, true)
	)
	welcome_overlay.play_pressed.connect(_on_welcome_play_pressed)
	welcome_overlay.retry_pressed.connect(_on_welcome_retry_pressed)
	add_child(welcome_overlay)


func _build_vk_auth_overlay() -> void:
	vk_auth_overlay = ColorRect.new()
	vk_auth_overlay.name = "VKAuthOverlay"
	vk_auth_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vk_auth_overlay.color = Color(0.005, 0.008, 0.018, 0.94)
	vk_auth_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	vk_auth_overlay.visible = false
	vk_auth_overlay.z_index = 70
	add_child(vk_auth_overlay)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vk_auth_overlay.add_child(center)
	var panel := PanelContainer.new()
	panel.name = "VKAuthPanel"
	panel.custom_minimum_size = Vector2(520 if not DeviceProfile.mobile_ui else 360, 0)
	panel.add_theme_stylebox_override("panel", _panel_style(GOLD, Color(0.035, 0.045, 0.07, 0.99)))
	center.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 30)
	margin.add_theme_constant_override("margin_right", 30)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	panel.add_child(margin)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 14)
	margin.add_child(content)
	var ornament := _make_label("*", 30, GOLD)
	ornament.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(ornament)
	var title := _make_label("ВХОД НА ПЛАТФОРМУ", 26, GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(title)
	vk_auth_status_label = _make_label("Получаем данные аккаунта платформы…", 18, PALE)
	vk_auth_status_label.name = "VKAuthStatus"
	vk_auth_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vk_auth_status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	vk_auth_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vk_auth_status_label.custom_minimum_size = Vector2(440 if not DeviceProfile.mobile_ui else 300, 70)
	content.add_child(vk_auth_status_label)
	var hint := _make_label("Профиль создаётся автоматически — регистрация по нику не нужна.", 14, Color(0.62, 0.7, 0.82))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size = Vector2(440 if not DeviceProfile.mobile_ui else 300, 0)
	content.add_child(hint)
	vk_auth_retry_button = _make_action_button("Повторить", true)
	vk_auth_retry_button.name = "VKAuthRetry"
	vk_auth_retry_button.custom_minimum_size = Vector2(210, 46)
	vk_auth_retry_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vk_auth_retry_button.add_theme_font_size_override("font_size", _fs(17))
	vk_auth_retry_button.visible = false
	vk_auth_retry_button.pressed.connect(_on_vk_auth_retry_pressed)
	content.add_child(vk_auth_retry_button)


func _show_vk_auth_waiting() -> void:
	if vk_auth_overlay == null:
		return
	vk_auth_overlay.visible = true
	vk_auth_status_label.text = "Проверяем вход через платформу…"
	vk_auth_status_label.add_theme_color_override("font_color", PALE)
	vk_auth_retry_button.visible = false


func _start_vk_auth() -> void:
	if not _is_platform_auth() or vk_auth_in_progress:
		return
	vk_auth_in_progress = true
	vk_auth_attempt += 1
	var attempt := vk_auth_attempt
	_show_vk_auth_waiting()
	# OK only: its bridge promise can hang forever and its adapter can be
	# aborted. VK keeps its own bounded waits and must not change.
	if _is_ok_platform():
		_run_vk_auth_watchdog(attempt)
	var authenticated: bool = await Platform.authenticate()
	# A watchdog timeout or a retry already moved on: the late answer belongs to
	# an abandoned attempt and must not reopen or override the screen.
	if attempt != vk_auth_attempt:
		# Except a late success: an authenticated player must not stay on
		# "platform did not answer". A running retry keeps its own outcome.
		if Platform.is_authenticated() and not vk_auth_in_progress:
			_on_vk_auth_success()
		return
	vk_auth_in_progress = false
	if authenticated:
		_on_vk_auth_success()
	else:
		_on_vk_auth_failed(Platform.get_auth_error())


## Guarantees the overlay never hangs on a bridge promise that never settles.
## The attempt number makes this a no-op once the player retried or signed in.
func _run_vk_auth_watchdog(attempt: int) -> void:
	if get_tree() == null:
		return
	var timeout := VK_AUTH_TIMEOUT_MOBILE if DeviceProfile.mobile_ui else VK_AUTH_TIMEOUT_DESKTOP
	await get_tree().create_timer(timeout).timeout
	if attempt != vk_auth_attempt or not vk_auth_in_progress:
		return
	vk_auth_attempt += 1
	vk_auth_in_progress = false
	Platform.abort_auth()
	_on_vk_auth_failed("ok_bridge_timeout")


func _on_vk_auth_retry_pressed() -> void:
	if vk_auth_in_progress:
		return
	# Drop whatever the previous attempt is still waiting for, so the new one
	# is not rejected by the adapter's "auth already in progress" guard.
	Platform.abort_auth()
	vk_auth_attempt += 1
	vk_auth_in_progress = false
	_start_vk_auth()


func _on_vk_auth_failed(error: String) -> void:
	if vk_auth_overlay == null:
		return
	var message := "Не удалось войти через платформу. Попробуй ещё раз."
	match error:
		"vk_bridge_unavailable", "ok_bridge_unavailable":
			message = "Нет связи с платформой. Открой игру заново и нажми «Повторить»."
		"ok_bridge_timeout":
			message = "Платформа не ответила. Нажми «Повторить»."
		"vk_missing_params":
			message = "Платформа не передала данные для входа. Перезапусти игру на платформе."
		"vk_invalid_auth", "ok_auth_denied", "invalid_ok_auth":
			message = "Платформа не подтвердила вход. Перезапусти игру на платформе."
		"vk_rate_limited":
			message = "Слишком много попыток входа. Подожди минуту и повтори."
		"vk_network_timeout", "vk_auth_failed", "ok_auth_failed":
			message = "Сервер не ответил. Проверь соединение и нажми «Повторить»."
		"vk_server_not_configured", "ok_app_id_not_configured", "ok_auth_not_configured":
			message = "Вход через платформу временно недоступен. Повтори позже."
	vk_auth_overlay.visible = true
	vk_auth_status_label.text = message
	vk_auth_status_label.add_theme_color_override("font_color", Color(1.0, 0.62, 0.55))
	vk_auth_retry_button.visible = true


func _on_vk_auth_success() -> void:
	if vk_auth_overlay != null:
		vk_auth_overlay.visible = false
	if nickname_line_edit != null:
		nickname_line_edit.text = MetaProgression.player_nickname
	_refresh_player_profile()
	_refresh_player_menu()
	_refresh_wing_shop()
	_refresh_weapon_shop()
	_refresh_selection()


func _show_purchase_success(purchase_type: String, item_id: int) -> void:
	var item_name := ""
	var skin_item := false
	if purchase_type == "weapon":
		if item_id >= SkinCatalog.UNLOCK_BASE:
			skin_item = true
			var skin := SkinCatalog.get_item(item_id - SkinCatalog.UNLOCK_BASE)
			if not skin.is_empty():
				item_name = String(skin["name"])
		else:
			var item := WeaponCatalog.get_item(item_id)
			if not item.is_empty():
				item_name = String(item["name"])
	elif purchase_type == "wing":
		for wing in SHOP_WING_ITEMS:
			if int(wing["id"]) == item_id:
				item_name = String(wing["name"])
				break
	if item_name.is_empty():
		item_name = "Предмет"
	var hint := "Скин можно надеть в инвентаре — герой сразу изменится." if skin_item else "Наденьте его в инвентаре — и оно сразу появится на герое."
	_show_info(
		"«%s» теперь ваш!\n\n%s" % [item_name, hint],
		"Поздравляем с покупкой!"
	)


func _on_wing_button_pressed(wing_id: int, price: int) -> void:
	if wing_id in MetaProgression.unlocked_wings:
		return
	if MetaProgression.buy_wing(wing_id, price):
		_refresh_wing_shop()
	else:
		if MetaProgression.player_id <= 0:
			_show_info("Сначала сохраните никнейм и дождитесь регистрации профиля.")
		elif not MetaProgression.profile_loaded:
			MetaProgression.load_profile(MetaProgression.player_id)
			_show_info("Загружаем профиль и баланс с сервера.")
		elif MetaProgression.pending_purchase_type != "":
			_show_info("Покупка уже обрабатывается.")
		else:
			_show_info("Покупку не удалось отправить.")


func _refresh_wing_shop() -> void:
	if shard_amount_label != null:
		shard_amount_label.text = str(MetaProgression.sky_shards)
	for wing_id in range(1, 5):
		if not wing_buttons.has(wing_id) or wing_cards.size() < wing_id:
			continue
		var button := wing_buttons[wing_id] as Button
		var card := wing_cards[wing_id - 1]
		var is_unlocked: bool = wing_id in MetaProgression.unlocked_wings
		var is_pending: bool = MetaProgression.is_purchase_pending("wing", wing_id)
		button.text = "Покупка..." if is_pending else ("Куплено" if is_unlocked else "Купить")
		button.disabled = is_unlocked or is_pending
		card.add_theme_stylebox_override("panel", _wing_card_style(is_unlocked))
	_refresh_shop()


func _on_weapon_button_pressed(weapon_id: int, price: int) -> void:
	if weapon_id in MetaProgression.unlocked_weapons:
		return
	if MetaProgression.buy_weapon(weapon_id, price):
		_refresh_weapon_shop()
	else:
		if MetaProgression.player_id <= 0:
			_show_info("Сначала сохраните никнейм и дождитесь регистрации профиля.")
		elif not MetaProgression.profile_loaded:
			MetaProgression.load_profile(MetaProgression.player_id)
			_show_info("Загружаем профиль и баланс с сервера.")
		elif MetaProgression.pending_purchase_type != "":
			_show_info("Покупка уже обрабатывается.")
		else:
			_show_info("Покупку не удалось отправить.")


func _weapon_character_key(weapon_id: int) -> String:
	var item := WeaponCatalog.get_item(weapon_id)
	if item.is_empty():
		return ""
	return WeaponCatalog.class_key(int(item["class"]))


func _refresh_weapon_shop() -> void:
	# Показываем только оружие текущего героя: воину мечи/топоры, фее луки,
	# магу посохи. У каждого класса три предмета разной редкости.
	var shop_weapons: Array[int] = WeaponCatalog.item_ids_for_class(selected_class)
	var inventory_weapons: Array[int] = []
	for weapon_id in WeaponCatalog.all_item_ids_for_class(selected_class):
		if int(weapon_id) in MetaProgression.unlocked_weapons:
			inventory_weapons.append(int(weapon_id))
	for weapon_id in weapon_cards.keys():
		var shop_card := weapon_cards[weapon_id] as Control
		if shop_card != null:
			shop_card.visible = int(weapon_id) in shop_weapons
	for weapon_id in weapon_inventory_cards.keys():
		var inventory_card := weapon_inventory_cards[weapon_id] as Control
		if inventory_card != null:
			# The inventory is a wardrobe, not a second shop: only owned items.
			inventory_card.visible = int(weapon_id) in inventory_weapons
	for weapon_id in weapon_buttons.keys():
		var button := weapon_buttons[weapon_id] as Button
		var card := weapon_cards[weapon_id] as PanelContainer
		var is_unlocked: bool = weapon_id in MetaProgression.unlocked_weapons
		var is_pending: bool = MetaProgression.is_purchase_pending("weapon", weapon_id)
		button.text = "Покупка..." if is_pending else ("Куплено" if is_unlocked else "Купить")
		button.disabled = is_unlocked or is_pending
		card.add_theme_stylebox_override("panel", _wing_card_style(is_unlocked))
	var hero_key: String = ["warrior", "mage", "fairy"][selected_class]
	var equipped_id := MetaProgression.get_equipped_weapon(hero_key)
	for weapon_id in weapon_inventory_statuses.keys():
		var status_label := weapon_inventory_statuses[weapon_id] as Label
		var owned: bool = weapon_id in MetaProgression.unlocked_weapons
		var equipped: bool = owned and equipped_id == int(weapon_id)
		status_label.text = "Надето" if equipped else ("Куплено" if owned else "В магазине")
		status_label.add_theme_color_override("font_color", GOLD if equipped else (Color(0.58, 0.9, 0.64) if owned else Color(0.62, 0.65, 0.72)))
		var button := weapon_inventory_buttons.get(weapon_id) as Button
		if button != null:
			button.text = "Надето" if equipped else ("Надеть" if owned else "В магазине")
			button.disabled = not owned or equipped
	var default_active := equipped_id == 0
	if default_weapon_icon != null:
		default_weapon_icon.texture = [GEAR_1H_SWORD_ICON, SHOP_WAND_ICON, GEAR_1H_CROSSBOW_ICON][selected_class]
	if default_weapon_status != null:
		default_weapon_status.text = "Надето" if default_active else "Стандартное"
		default_weapon_status.add_theme_color_override("font_color", Color(0.58, 0.9, 0.64) if default_active else Color(0.62, 0.65, 0.72))
	if default_weapon_button != null:
		default_weapon_button.text = "Надето" if default_active else "Надеть"
		default_weapon_button.disabled = default_active
	if default_weapon_card != null:
		default_weapon_card.add_theme_stylebox_override("panel", _wing_card_style(default_active))
	var allowed_skins: Array[int] = []
	for skin in SkinCatalog.items_for_class(selected_class):
		var skin_id := int(skin["id"])
		if MetaProgression.is_skin_unlocked(skin_id):
			allowed_skins.append(skin_id)
	for skin_id in skin_inventory_cards.keys():
		var skin_card := skin_inventory_cards[skin_id] as Control
		if skin_card != null:
			skin_card.visible = int(skin_id) in allowed_skins
	var equipped_skin := MetaProgression.get_equipped_skin(hero_key)
	for skin_id in skin_inventory_statuses.keys():
		var skin_status := skin_inventory_statuses[skin_id] as Label
		var skin_owned := MetaProgression.is_skin_unlocked(int(skin_id))
		var skin_active := skin_owned and equipped_skin == int(skin_id)
		skin_status.text = "Надето" if skin_active else ("Куплено" if skin_owned else "В магазине")
		skin_status.add_theme_color_override("font_color", GOLD if skin_active else (Color(0.58, 0.9, 0.64) if skin_owned else Color(0.62, 0.65, 0.72)))
		var skin_card_node := skin_inventory_cards.get(skin_id) as PanelContainer
		if skin_card_node != null:
			skin_card_node.add_theme_stylebox_override("panel", _wing_card_style(skin_active))
		var skin_button := skin_inventory_buttons.get(skin_id) as Button
		if skin_button != null:
			skin_button.text = "Надето" if skin_active else ("Надеть" if skin_owned else "В магазине")
			skin_button.disabled = not skin_owned or skin_active
	var default_skin_active := equipped_skin == 0
	if default_skin_icon != null:
		default_skin_icon.texture = load("res://assets/ui/heroes/%s" % ["warrior_face.webp", "mage_face.webp", "archer_face.webp"][selected_class]) as Texture2D
	if default_skin_status != null:
		default_skin_status.text = "Надето" if default_skin_active else "Стандартный"
		default_skin_status.add_theme_color_override("font_color", GOLD if default_skin_active else Color(0.62, 0.65, 0.72))
	if default_skin_button != null:
		default_skin_button.text = "Надето" if default_skin_active else "Надеть"
		default_skin_button.disabled = default_skin_active
	if default_skin_card != null:
		default_skin_card.add_theme_stylebox_override("panel", _wing_card_style(default_skin_active))


func _on_purchase_updated(success: bool, purchase_type: String, item_id: int, _new_shards: int) -> void:
	_refresh_shop()
	_refresh_wing_shop()
	_refresh_weapon_shop()
	_refresh_player_menu()
	if success:
		_show_purchase_success(purchase_type, item_id)
	else:
		var reason := NetworkClient.last_purchase_error.strip_edges()
		var display := reason
		match reason:
			"Not enough shards":
				display = "Недостаточно осколков."
			"Weapon already unlocked", "Wing already unlocked":
				display = "Этот предмет уже куплен."
			"Invalid purchase":
				display = "Сервер не принял цену. Обнови профиль и попробуй ещё раз."
			"Invalid JSON":
				display = "Ошибка запроса покупки."
			"Internal server error":
				display = "Ошибка сервера. Попробуй позже."
		if display.is_empty():
			display = "Сервер не подтвердил покупку. Проверь баланс и подключение."
		_show_info(display)
		# A retry after a lost response can report "already unlocked"; refresh
		# the profile so the UI shows the item as owned instead of stuck.
		if reason.contains("already unlocked") or reason.contains("уже"):
			MetaProgression.load_profile(MetaProgression.player_id)


func _on_profile_updated() -> void:
	# VK/OK profiles are identified by the platform on the server; never mirror
	# them into the standalone local player-id slot.
	if not _is_platform_auth() and MetaProgression.player_id > 0 and not MetaProgression.player_nickname.is_empty():
		_save_player_id(MetaProgression.player_id)
	_refresh_wing_shop()
	_refresh_weapon_shop()
	_refresh_player_profile()
	_refresh_player_menu()
	_refresh_daily_quests()
	_request_daily_quests()
	_refresh_welcome_overlay()


func _on_profile_failed() -> void:
	if _account_is_banned():
		# The ban card owns the screen; the Welcome error card must not stack over it.
		return
	if not _welcome_is_active() or not _welcome_is_candidate_pending():
		return
	if _is_platform_auth() and vk_auth_overlay != null and vk_auth_overlay.visible:
		return
	welcome_wait_token += 1
	welcome_overlay.show_error()


## The welcome card belongs to the real lobby scene. Probes and previews that
## embed Lobby.tscn keep the old lobby, so their screenshots stay valid.
func _welcome_overlay_enabled() -> bool:
	if OS.get_cmdline_user_args().has("--no-welcome"):
		return false
	if get_parent() == get_tree().root:
		return true
	return OS.get_cmdline_user_args().has("--welcome-preview")


func _welcome_overlay_ready() -> bool:
	return welcome_overlay != null and is_instance_valid(welcome_overlay)


func _welcome_is_active() -> bool:
	return _welcome_overlay_ready() and _welcome_overlay_enabled()


## The card is for a first launch only: profile loaded, no matches yet, tutorial
## untouched, and the device has not shown the card before.
func _should_welcome_player() -> bool:
	if not MetaProgression.profile_loaded:
		return false
	return _welcome_is_candidate_pending()


func _welcome_is_candidate_pending() -> bool:
	return (
		not MetaProgression.welcome_seen
		and MetaProgression.matches_played <= 0
		and not MetaProgression.tutorial_completed
		and not MetaProgression.tutorial_skipped
	)


func _refresh_welcome_overlay() -> void:
	if not _welcome_overlay_ready():
		return
	# A banned account never sees the Welcome card.
	if _account_is_banned():
		welcome_wait_token += 1
		welcome_overlay.hide_overlay()
		return
	welcome_wait_token += 1
	# Probes and --no-welcome must never end up with a dark card over the lobby.
	if not _welcome_overlay_enabled() or not _welcome_is_candidate_pending():
		welcome_overlay.hide_overlay()
		return
	if _should_welcome_player():
		welcome_overlay.show_welcome()
		return
	if _is_platform_auth() and vk_auth_overlay != null and vk_auth_overlay.visible:
		# The VK/OK waiting card already covers the lobby during auth.
		welcome_overlay.hide_overlay()
		return
	welcome_overlay.show_loading()
	_watch_welcome_loading()


## A profile request can fail without a signal when the response never comes;
## after a short wait the card offers "Повторить" instead of loading forever.
func _watch_welcome_loading() -> void:
	welcome_wait_token += 1
	var token := welcome_wait_token
	var timer := get_tree().create_timer(10.0)
	timer.timeout.connect(func() -> void:
		if not is_inside_tree() or token != welcome_wait_token:
			return
		if _welcome_is_active() and _welcome_is_candidate_pending() and not MetaProgression.profile_loaded:
			welcome_overlay.show_error()
	)


func _on_welcome_play_pressed() -> void:
	if not MetaProgression.profile_loaded:
		return
	welcome_wait_token += 1
	# The Welcome card only introduces the game: Play closes it and the
	# tutorial opens its own loading/warmup screen. No progress line here.
	if _welcome_is_active():
		welcome_overlay.hide_overlay()
	if _tutorial_completed() or _tutorial_skipped():
		return
	MetaProgression.mark_welcome_seen()
	_start_tutorial()


func _on_welcome_retry_pressed() -> void:
	if not _welcome_is_active():
		return
	welcome_overlay.show_loading()
	_watch_welcome_loading()
	_retry_profile_load()


func _retry_profile_load() -> void:
	if MetaProgression.player_id > 0:
		MetaProgression.load_profile(MetaProgression.player_id)
		return
	if MetaProgression.player_nickname.is_empty():
		MetaProgression.player_nickname = _generate_guest_nickname()
	MetaProgression.register_player(MetaProgression.player_nickname)


func _wing_card_style(is_owned: bool) -> StyleBoxFlat:
	if is_owned:
		var selected_style := _panel_style(Color(1.0, 0.82, 0.42, 1.0), Color(0.15, 0.115, 0.05, 0.98))
		selected_style.set_border_width_all(3)
		return selected_style
	return _panel_style(Color(0.38, 0.46, 0.62, 0.8), Color(0.055, 0.07, 0.105, 0.98))


func _build_player_menu() -> void:
	player_menu_overlay = ColorRect.new()
	player_menu_overlay.name = "PlayerMenuOverlay"
	player_menu_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	player_menu_overlay.color = Color(0.005, 0.008, 0.018, 0.86)
	player_menu_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	player_menu_overlay.visible = false
	player_menu_overlay.z_index = 30
	add_child(player_menu_overlay)

	var panel := PanelContainer.new()
	panel.name = "PlayerMenuPanel"
	panel.anchor_left = 0.045
	panel.anchor_top = 0.07
	panel.anchor_right = 0.955
	panel.anchor_bottom = 0.93
	panel.add_theme_stylebox_override("panel", _panel_style(Color(0.78, 0.62, 0.32), Color(0.035, 0.045, 0.07, 0.99)))
	player_menu_overlay.add_child(panel)
	player_menu_panel = panel
	panel.clip_contents = true

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	panel.add_child(margin)

	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 10)
	margin.add_child(layout)

	var header := HBoxContainer.new()
	layout.add_child(header)
	var title := _make_label("ИНВЕНТАРЬ · СКИНЫ", 25, GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var report_button := _make_action_button("Пожаловаться", false)
	report_button.name = "ReportPlayerButton"
	report_button.custom_minimum_size = Vector2(150, 44)
	report_button.add_theme_font_size_override("font_size", _fs(14))
	report_button.pressed.connect(_open_report_form)
	header.add_child(report_button)
	player_menu_report_button = report_button
	var close_button := _make_action_button("×", false)
	close_button.custom_minimum_size = Vector2(46, 44)
	close_button.add_theme_font_size_override("font_size", _fs(25))
	close_button.pressed.connect(_close_player_menu)
	header.add_child(close_button)
	player_menu_close_button = close_button

	var columns := Control.new()
	columns.name = "PlayerMenuColumns"
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.custom_minimum_size = Vector2(0, 300)
	columns.mouse_filter = Control.MOUSE_FILTER_PASS
	layout.add_child(columns)

	var profile_panel := PanelContainer.new()
	profile_panel.name = "PlayerMenuProfile"
	_place_inventory_column(profile_panel, 0.0, 0.35)
	profile_panel.custom_minimum_size = Vector2(250 if DeviceProfile.mobile_ui else 260, 0)
	profile_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.4, 0.48, 0.63, 0.8), Color(0.045, 0.055, 0.085, 0.97)))
	columns.add_child(profile_panel)
	player_menu_profile = profile_panel
	var profile_content := VBoxContainer.new()
	profile_content.add_theme_constant_override("separation", 6)
	profile_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var profile_scroll := TOUCH_SCROLL.new()
	profile_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	profile_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	profile_panel.add_child(profile_scroll)
	profile_scroll.add_child(profile_content)
	var profile_title := _make_label("ПРОФИЛЬ", 19, GOLD)
	profile_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	profile_content.add_child(profile_title)
	var nickname_row := HBoxContainer.new()
	nickname_row.add_theme_constant_override("separation", 6)
	profile_content.add_child(nickname_row)
	# The holder caps the label width: a long nick is ellipsized inside it and
	# the «Сменить ник» button keeps its fixed width on the right.
	var nickname_holder := Control.new()
	nickname_holder.name = "NicknameHolder"
	nickname_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nickname_holder.clip_contents = true
	nickname_holder.mouse_filter = Control.MOUSE_FILTER_PASS
	nickname_row.add_child(nickname_holder)
	nickname_display_label = _make_label(MetaProgression.player_nickname, 18, PALE)
	nickname_display_label.name = "NicknameDisplay"
	nickname_display_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	nickname_display_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	nickname_display_label.clip_text = true
	nickname_display_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nickname_display_label.mouse_filter = Control.MOUSE_FILTER_PASS
	nickname_display_label.tooltip_text = MetaProgression.player_nickname
	nickname_holder.add_child(nickname_display_label)
	nickname_change_button = _make_action_button("Сменить ник", false)
	nickname_change_button.name = "NicknameChangeButton"
	nickname_change_button.custom_minimum_size = Vector2(110, 40) if DeviceProfile.mobile_ui else Vector2(140, 42)
	nickname_change_button.add_theme_font_size_override("font_size", _fs(14))
	nickname_change_button.pressed.connect(_open_nickname_popup)
	nickname_change_button.visible = not _is_platform_auth()
	nickname_row.add_child(nickname_change_button)
	nickname_status_label = _make_label("", 15, Color(0.58, 0.9, 0.64))
	nickname_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	profile_content.add_child(nickname_status_label)
	var nickname_cost_row := HBoxContainer.new()
	nickname_cost_row.add_theme_constant_override("separation", 4)
	profile_content.add_child(nickname_cost_row)
	nickname_cost_label = _make_label("Ник: бесплатно", 18, Color(0.76, 0.8, 0.89))
	nickname_cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	nickname_cost_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	nickname_cost_row.add_child(nickname_cost_label)
	nickname_cost_icon = _shard_icon(20)
	nickname_cost_icon.visible = false
	nickname_cost_row.add_child(nickname_cost_icon)
	menu_shard_label = _make_label("Баланс: 0", 18, Color(0.43, 0.84, 1.0))
	menu_shard_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var cost_spacer := Control.new()
	cost_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nickname_cost_row.add_child(cost_spacer)
	nickname_cost_row.add_child(menu_shard_label)
	nickname_cost_row.add_child(_shard_icon(20))
	var profile_divider := ColorRect.new()
	profile_divider.custom_minimum_size = Vector2(0, 1)
	profile_divider.color = Color(GOLD.r, GOLD.g, GOLD.b, 0.32)
	profile_content.add_child(profile_divider)
	menu_level_label = _make_label("Уровень 1", 19, PALE)
	menu_level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	profile_content.add_child(menu_level_label)
	_build_daily_quests_button(profile_content)
	menu_xp_bar = ProgressBar.new()
	menu_xp_bar.name = "PlayerMenuExperienceBar"
	menu_xp_bar.custom_minimum_size = Vector2(0, 16)
	menu_xp_bar.min_value = 0
	menu_xp_bar.max_value = 1000
	menu_xp_bar.show_percentage = false
	var xp_background := StyleBoxFlat.new()
	xp_background.bg_color = Color(0.08, 0.09, 0.13)
	xp_background.set_corner_radius_all(6)
	xp_background.set_border_width_all(1)
	xp_background.border_color = Color(0.62, 0.72, 0.9, 0.85)
	var xp_fill := StyleBoxFlat.new()
	xp_fill.bg_color = Color(0.46, 0.74, 1.0)
	xp_fill.set_corner_radius_all(5)
	menu_xp_bar.add_theme_stylebox_override("background", xp_background)
	menu_xp_bar.add_theme_stylebox_override("fill", xp_fill)
	profile_content.add_child(menu_xp_bar)
	menu_xp_remaining_label = _make_label("До следующего уровня: 1000 XP", 16, Color(0.76, 0.8, 0.89))
	menu_xp_remaining_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	profile_content.add_child(menu_xp_remaining_label)
	var reward_row := HBoxContainer.new()
	reward_row.add_theme_constant_override("separation", 5)
	menu_next_reward_label = _make_label("Награда: 75", 16, Color(0.43, 0.84, 1.0))
	menu_next_reward_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	reward_row.add_child(menu_next_reward_label)
	reward_row.add_child(_shard_icon(18))
	profile_content.add_child(reward_row)
	var skills_title := _make_label("СКИЛЛЫ", 16, GOLD)
	skills_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	profile_content.add_child(skills_title)
	skills_info_box = VBoxContainer.new()
	skills_info_box.name = "SkillInfoBox"
	skills_info_box.add_theme_constant_override("separation", 4)
	profile_content.add_child(skills_info_box)
	var stats_title := _make_label("СТАТИСТИКА", 16, GOLD)
	stats_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	profile_content.add_child(stats_title)
	var stats_tabs := HBoxContainer.new()
	stats_tabs.add_theme_constant_override("separation", 4)
	profile_content.add_child(stats_tabs)
	var tab_defs := [["all", "Всё время"], ["last", "Последний бой"], ["session", "Сессия"]]
	if DeviceProfile.mobile_ui:
		tab_defs = [["all", "Всё"], ["last", "Последний"], ["session", "Сессия"]]
	for tab_def in tab_defs:
		var tab_button := _make_action_button(String(tab_def[1]), false)
		tab_button.custom_minimum_size = Vector2(0, 28)
		tab_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab_button.add_theme_font_size_override("font_size", _fs(12) if DeviceProfile.mobile_ui else _fs(13))
		tab_button.pressed.connect(_set_stats_tab.bind(String(tab_def[0])))
		stats_tabs.add_child(tab_button)
		stats_tab_buttons[String(tab_def[0])] = tab_button
	stats_box = VBoxContainer.new()
	stats_box.name = "PlayerStats"
	stats_box.add_theme_constant_override("separation", 2)
	profile_content.add_child(stats_box)

	var hero_panel := PanelContainer.new()
	hero_panel.name = "PlayerMenuHero"
	_place_inventory_column(hero_panel, 0.37, 0.63)
	hero_panel.custom_minimum_size = Vector2(240 if DeviceProfile.mobile_ui else 280, 0)
	hero_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.57, 0.48, 0.31, 0.8), Color(0.025, 0.032, 0.05, 0.98)))
	columns.add_child(hero_panel)
	player_menu_hero = hero_panel
	var hero_content := VBoxContainer.new()
	hero_content.add_theme_constant_override("separation", 8)
	hero_panel.add_child(hero_content)
	var hero_selector := HBoxContainer.new()
	hero_selector.name = "HeroSelector"
	hero_selector.alignment = BoxContainer.ALIGNMENT_CENTER
	hero_selector.add_theme_constant_override("separation", 8)
	hero_content.add_child(hero_selector)
	var previous_hero_button := _make_action_button("<", false)
	previous_hero_button.name = "PreviousHeroButton"
	previous_hero_button.custom_minimum_size = Vector2(36, 40) if DeviceProfile.mobile_ui else Vector2(46, 40)
	previous_hero_button.add_theme_font_size_override("font_size", _fs(18) if DeviceProfile.mobile_ui else _fs(22))
	previous_hero_button.pressed.connect(_cycle_selected_hero.bind(-1))
	hero_selector.add_child(previous_hero_button)
	menu_hero_name_label = _make_label("Воин", 20, PALE)
	menu_hero_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hero_selector.add_child(menu_hero_name_label)
	var next_hero_button := _make_action_button(">", false)
	next_hero_button.name = "NextHeroButton"
	next_hero_button.custom_minimum_size = Vector2(36, 40) if DeviceProfile.mobile_ui else Vector2(46, 40)
	next_hero_button.add_theme_font_size_override("font_size", _fs(18) if DeviceProfile.mobile_ui else _fs(22))
	next_hero_button.pressed.connect(_cycle_selected_hero.bind(1))
	hero_selector.add_child(next_hero_button)
	var portrait_frame := PanelContainer.new()
	portrait_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	portrait_frame.add_theme_stylebox_override("panel", _panel_style(Color(0.24, 0.27, 0.34), Color(0.01, 0.014, 0.025)))
	hero_content.add_child(portrait_frame)
	var preview_container := SubViewportContainer.new()
	preview_container.name = "SelectedHeroPreview"
	preview_container.custom_minimum_size = Vector2(0, 190 if DeviceProfile.mobile_ui else 280)
	preview_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_container.stretch = true
	preview_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait_frame.add_child(preview_container)
	preview_viewport = SubViewport.new()
	preview_viewport.name = "HeroPreviewViewport"
	preview_viewport.own_world_3d = true
	preview_viewport.transparent_bg = true
	# The preview is a static posed model. Render it once per change instead of
	# re-rendering the whole mini-scene every frame (phone heat in the lobby).
	preview_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	preview_container.add_child(preview_viewport)
	preview_container.resized.connect(_mark_preview_dirty)
	preview_root = Node3D.new()
	preview_root.name = "PreviewRoot"
	preview_viewport.add_child(preview_root)
	_build_hero_preview_stage()

	var wardrobe_panel := PanelContainer.new()
	wardrobe_panel.name = "PlayerMenuWardrobe"
	_place_inventory_column(wardrobe_panel, 0.65, 1.0)
	wardrobe_panel.custom_minimum_size = Vector2(260 if DeviceProfile.mobile_ui else 280, 0)
	wardrobe_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.4, 0.48, 0.63, 0.8), Color(0.045, 0.055, 0.085, 0.97)))
	columns.add_child(wardrobe_panel)
	player_menu_wardrobe = wardrobe_panel
	var wardrobe_content := VBoxContainer.new()
	wardrobe_content.add_theme_constant_override("separation", 9)
	wardrobe_panel.add_child(wardrobe_content)
	var inventory_tab := _make_action_button("ИНВЕНТАРЬ · СКИНЫ", true)
	inventory_tab.custom_minimum_size = Vector2(0, 42)
	inventory_tab.disabled = true
	wardrobe_content.add_child(inventory_tab)
	var inventory_grid := GridContainer.new()
	inventory_grid.name = "LegendaryWeaponInventory"
	inventory_grid.columns = 2 if DeviceProfile.mobile_ui else 3
	inventory_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inventory_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inventory_grid.add_theme_constant_override("h_separation", 8)
	inventory_grid.add_theme_constant_override("v_separation", 8)
	inventory_scroll = TOUCH_SCROLL.new()
	inventory_scroll.name = "InventoryScroll"
	inventory_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inventory_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# The last wardrobe row was clipped by the panel edge on 844x390; keep a
	# small bottom gutter inside the scroll so the row is reachable.
	var inventory_margin := MarginContainer.new()
	inventory_margin.name = "InventoryMargin"
	inventory_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inventory_margin.add_theme_constant_override("margin_top", 2)
	inventory_margin.add_theme_constant_override("margin_bottom", 14)
	inventory_margin.add_child(inventory_grid)
	inventory_scroll.add_child(inventory_margin)
	wardrobe_content.add_child(inventory_scroll)
	default_weapon_card = PanelContainer.new()
	default_weapon_card.name = "DefaultWeaponCard"
	default_weapon_card.custom_minimum_size = Vector2(110, 140)
	default_weapon_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	default_weapon_card.add_theme_stylebox_override("panel", _panel_style(Color(0.34, 0.37, 0.44), Color(0.065, 0.072, 0.09, 0.92)))
	inventory_grid.add_child(default_weapon_card)
	var default_content := VBoxContainer.new()
	default_content.add_theme_constant_override("separation", 5)
	default_weapon_card.add_child(default_content)
	default_weapon_icon = TextureRect.new()
	default_weapon_icon.texture = GEAR_1H_SWORD_ICON
	default_weapon_icon.custom_minimum_size = Vector2(0, 52)
	default_weapon_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	default_weapon_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	default_weapon_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	default_content.add_child(default_weapon_icon)
	default_weapon_name_label = _make_label("Стандартное оружие", 12, PALE)
	default_weapon_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	default_content.add_child(default_weapon_name_label)
	default_weapon_status = _make_label("Надето", 12, Color(0.58, 0.9, 0.64))
	default_content.add_child(default_weapon_status)
	default_weapon_button = _make_action_button("Надето", false)
	default_weapon_button.custom_minimum_size = Vector2(0, 28)
	default_weapon_button.add_theme_font_size_override("font_size", _fs(11))
	default_weapon_button.pressed.connect(_on_default_weapon_pressed)
	default_content.add_child(default_weapon_button)
	for item_id in WeaponCatalog.ORDER:
		var weapon_id := int(item_id)
		var weapon_item := WeaponCatalog.get_item(weapon_id)
		if weapon_item.is_empty():
			continue
		var weapon_card := PanelContainer.new()
		weapon_card.name = "LegendaryWeapon%d" % weapon_id
		weapon_card.custom_minimum_size = Vector2(110, 140)
		weapon_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		weapon_card.add_theme_stylebox_override("panel", _panel_style(Color(0.34, 0.37, 0.44), Color(0.065, 0.072, 0.09, 0.92)))
		inventory_grid.add_child(weapon_card)
		var weapon_content := VBoxContainer.new()
		weapon_content.add_theme_constant_override("separation", 5)
		weapon_card.add_child(weapon_content)
		var weapon_icon := TextureRect.new()
		weapon_icon.texture = load(String(weapon_item["icon"])) as Texture2D
		weapon_icon.custom_minimum_size = Vector2(0, 52)
		weapon_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		weapon_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		weapon_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		weapon_content.add_child(weapon_icon)
		var weapon_name := _make_label(String(weapon_item["name"]), 12, PALE)
		weapon_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		weapon_content.add_child(weapon_name)
		var weapon_status := _make_label("В магазине", 12, Color(0.62, 0.65, 0.72))
		weapon_content.add_child(weapon_status)
		var weapon_button := _make_action_button("Купить", false)
		weapon_button.name = "WeaponInventoryButton%d" % weapon_id
		weapon_button.custom_minimum_size = Vector2(0, 28)
		weapon_button.add_theme_font_size_override("font_size", _fs(11))
		weapon_button.pressed.connect(_on_inventory_weapon_pressed.bind(weapon_id))
		weapon_content.add_child(weapon_button)
		weapon_inventory_statuses[weapon_id] = weapon_status
		weapon_inventory_buttons[weapon_id] = weapon_button
		weapon_inventory_cards[weapon_id] = weapon_card
	# Скины: стандартный вид + классовые скины.
	default_skin_card = PanelContainer.new()
	default_skin_card.name = "DefaultSkinCard"
	default_skin_card.custom_minimum_size = Vector2(110, 140)
	default_skin_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	default_skin_card.add_theme_stylebox_override("panel", _panel_style(Color(0.4, 0.48, 0.63, 0.8), Color(0.065, 0.072, 0.09, 0.92)))
	inventory_grid.add_child(default_skin_card)
	var default_skin_content := VBoxContainer.new()
	default_skin_content.add_theme_constant_override("separation", 5)
	default_skin_card.add_child(default_skin_content)
	default_skin_icon = TextureRect.new()
	default_skin_icon.custom_minimum_size = Vector2(0, 52)
	default_skin_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	default_skin_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	default_skin_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	default_skin_content.add_child(default_skin_icon)
	var default_skin_name := _make_label("Стандартный вид", 12, PALE)
	default_skin_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	default_skin_content.add_child(default_skin_name)
	default_skin_status = _make_label("Надето", 12, GOLD)
	default_skin_content.add_child(default_skin_status)
	default_skin_button = _make_action_button("Надето", false)
	default_skin_button.custom_minimum_size = Vector2(0, 28)
	default_skin_button.add_theme_font_size_override("font_size", _fs(11))
	default_skin_button.pressed.connect(_on_default_skin_pressed)
	default_skin_content.add_child(default_skin_button)
	for skin_id in SkinCatalog.ORDER:
		var skin_item := SkinCatalog.get_item(int(skin_id))
		if skin_item.is_empty():
			continue
		var skin_card := PanelContainer.new()
		skin_card.name = "SkinCard%d" % int(skin_id)
		skin_card.custom_minimum_size = Vector2(110, 140)
		skin_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		skin_card.add_theme_stylebox_override("panel", _panel_style(Color(0.4, 0.48, 0.63, 0.8), Color(0.065, 0.072, 0.09, 0.92)))
		inventory_grid.add_child(skin_card)
		var skin_content := VBoxContainer.new()
		skin_content.add_theme_constant_override("separation", 5)
		skin_card.add_child(skin_content)
		var skin_icon := TextureRect.new()
		skin_icon.texture = load(String(skin_item["icon"])) as Texture2D
		skin_icon.custom_minimum_size = Vector2(0, 52)
		skin_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		skin_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		skin_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		skin_content.add_child(skin_icon)
		var skin_name := _make_label(String(skin_item["name"]), 12, PALE)
		skin_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		skin_content.add_child(skin_name)
		var skin_status := _make_label("В магазине", 12, Color(0.62, 0.65, 0.72))
		skin_content.add_child(skin_status)
		var skin_button := _make_action_button("Купить", false)
		skin_button.name = "SkinInventoryButton%d" % int(skin_id)
		skin_button.custom_minimum_size = Vector2(0, 28)
		skin_button.add_theme_font_size_override("font_size", _fs(11))
		skin_button.pressed.connect(_on_inventory_skin_pressed.bind(int(skin_id)))
		skin_content.add_child(skin_button)
		skin_inventory_statuses[int(skin_id)] = skin_status
		skin_inventory_buttons[int(skin_id)] = skin_button
		skin_inventory_cards[int(skin_id)] = skin_card
	# Скины держим сразу под стандартным оружием, чтобы не искать их внизу.
	if default_skin_card != null:
		inventory_grid.move_child(default_skin_card, 1)
	var skin_slot := 2
	for skin_key in SkinCatalog.ORDER:
		var skin_card_node := skin_inventory_cards.get(int(skin_key)) as Control
		if skin_card_node != null:
			inventory_grid.move_child(skin_card_node, skin_slot)
			skin_slot += 1
	# Крылья временно убраны из инвентаря.
	_finish_player_menu_layout()
	_refresh_player_menu()


func _place_inventory_column(panel: PanelContainer, left: float, right: float) -> void:
	panel.anchor_left = left
	panel.anchor_right = right
	panel.anchor_top = 0.0
	panel.anchor_bottom = 1.0
	panel.offset_left = 0.0
	panel.offset_top = 0.0
	panel.offset_right = 0.0
	panel.offset_bottom = 0.0


func _finish_player_menu_layout() -> void:
	# Keep the report and close buttons in the inventory header. The old code
	# reparented them to the full-screen overlay with hand-made offsets, which
	# made them drift outside the panel on different aspect ratios. The shop
	# keeps its buttons in the header; do the same here.
	return


func _build_hero_preview_stage() -> void:
	if preview_root == null:
		return
	var environment := Environment.new()
	environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.6, 0.68, 0.85)
	environment.ambient_light_energy = 0.7
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.environment = environment
	preview_root.add_child(world)
	var key := DirectionalLight3D.new()
	key.light_color = Color(1.0, 0.93, 0.8)
	key.light_energy = 1.7
	key.rotation_degrees = Vector3(-35.0, -30.0, 0.0)
	key.shadow_enabled = DeviceProfile.effective_quality() == DeviceProfile.QUALITY_HIGH
	preview_root.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.light_color = Color(0.5, 0.75, 1.0)
	rim.light_energy = 1.1
	rim.rotation_degrees = Vector3(-20.0, 150.0, 0.0)
	preview_root.add_child(rim)
	var ground := MeshInstance3D.new()
	var disk := CylinderMesh.new()
	disk.top_radius = 1.25
	disk.bottom_radius = 1.25
	disk.height = 0.03
	ground.mesh = disk
	ground.position.y = -0.02
	var ground_material := StandardMaterial3D.new()
	ground_material.albedo_color = Color(0.08, 0.09, 0.13)
	ground_material.roughness = 0.95
	ground.material_override = ground_material
	preview_root.add_child(ground)
	preview_camera = Camera3D.new()
	preview_camera.fov = 34.0
	preview_camera.look_at_from_position(Vector3(0.0, 1.15, 4.4), Vector3(0.0, 1.05, 0.0), Vector3.UP)
	preview_root.add_child(preview_camera)
	preview_camera.current = true


func _refresh_hero_preview() -> void:
	if preview_root == null:
		return
	var character_key: String = ["warrior", "mage", "fairy"][selected_class]
	var skin_id := MetaProgression.get_equipped_skin(character_key)
	var signature := "%d:%d:%d" % [selected_class, MetaProgression.get_equipped_weapon(character_key), skin_id]
	var skin_signature := "%d:%d" % [selected_class, skin_id]
	if preview_hero != null and is_instance_valid(preview_hero) and preview_class == selected_class and preview_skin_signature == skin_signature:
		# Same model/skin, only the weapon changed. Re-applying the gear is much
		# cheaper than freeing and reloading the whole rig (legendary equip
		# used to hitch for about a second).
		preview_weapon_signature = signature
		preview_hero.refresh_equipped_gear()
		_mark_preview_dirty()
		return
	preview_class = selected_class
	preview_weapon_signature = signature
	preview_skin_signature = skin_signature
	if preview_hero != null and is_instance_valid(preview_hero):
		preview_hero.queue_free()
	preview_hero = HeroUnit.new()
	preview_root.add_child(preview_hero)
	preview_hero.setup(null, selected_class, 0, false)
	preview_hero.set_physics_process(false)
	preview_hero.set_preview_mode(true)
	preview_hero.position = Vector3.ZERO
	preview_hero.visual.rotation.y = PI
	var preview_scale := float([1.0, 0.8, 0.78][selected_class])
	var preview_distance := float([4.4, 4.8, 4.6][selected_class])
	preview_hero.scale = Vector3.ONE * preview_scale
	if preview_camera != null:
		preview_camera.look_at_from_position(Vector3(0.0, 1.2, preview_distance + 0.6), Vector3(0.0, 0.95, 0.0), Vector3.UP)
	preview_hero.pose_preview_idle()
	preview_hero.health_back.visible = false
	preview_hero.health_fill.visible = false
	preview_hero.health_label.visible = false
	preview_hero.name_label.visible = false
	var ring := preview_hero.visual.get_node_or_null("TeamRing")
	if ring != null:
		ring.visible = false
	_mark_preview_dirty()


func _mark_preview_dirty() -> void:
	if preview_viewport == null or not is_instance_valid(preview_viewport):
		return
	# A one-shot render can happen before the skinned mesh has consumed the
	# idle pose, leaving the weapon floating next to a T-posed body. Render a
	# few frames while the pose and weapon transform settle, then go back to
	# the cheap one-shot mode.
	preview_render_generation += 1
	var generation := preview_render_generation
	preview_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_finish_preview_render(generation)


func _finish_preview_render(generation: int) -> void:
	for _i in 3:
		await get_tree().process_frame
	if generation != preview_render_generation:
		return
	if preview_viewport != null and is_instance_valid(preview_viewport):
		preview_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _build_wing_inventory_cards(_inventory_grid: GridContainer) -> void:
	return


func _refresh_wing_inventory() -> void:
	if wing_inventory_cards.is_empty():
		return
	var character_key: String = ["warrior", "mage", "fairy"][selected_class]
	var equipped := MetaProgression.get_equipped_wing(character_key)
	for wing_id in wing_inventory_cards.keys():
		var card := wing_inventory_cards[wing_id] as PanelContainer
		var status := wing_inventory_statuses[wing_id] as Label
		var button := wing_inventory_buttons[wing_id] as Button
		var owned: bool = wing_id in MetaProgression.unlocked_wings
		card.visible = owned
		if not owned:
			continue
		var is_equipped: bool = equipped == int(wing_id)
		status.text = "Надето" if is_equipped else "Куплено"
		status.add_theme_color_override("font_color", Color(0.58, 0.9, 0.64) if is_equipped else GOLD)
		button.text = "Снять" if is_equipped else "Надеть"
		button.disabled = false
		card.add_theme_stylebox_override("panel", _wing_card_style(is_equipped))


func _on_default_weapon_pressed() -> void:
	var character_key: String = ["warrior", "mage", "fairy"][selected_class]
	MetaProgression.set_equipped_weapon(character_key, 0)
	_refresh_weapon_shop()
	_refresh_player_menu()


func _on_default_skin_pressed() -> void:
	var character_key: String = ["warrior", "mage", "fairy"][selected_class]
	MetaProgression.set_equipped_skin(character_key, 0)
	_refresh_avatar()
	_refresh_weapon_shop()
	_refresh_player_menu()


func _on_inventory_skin_pressed(skin_id: int) -> void:
	if not MetaProgression.is_skin_unlocked(skin_id):
		_open_shard_shop()
		return
	var skin := SkinCatalog.get_item(skin_id)
	if skin.is_empty():
		return
	var character_key := WeaponCatalog.class_key(int(skin["class"]))
	if character_key.is_empty():
		return
	MetaProgression.set_equipped_skin(character_key, skin_id)
	_refresh_avatar()
	_refresh_weapon_shop()
	_refresh_player_menu()


func _on_inventory_weapon_pressed(weapon_id: int) -> void:
	if not weapon_id in MetaProgression.unlocked_weapons:
		_open_shard_shop()
		return
	var weapon_character := _weapon_character_key(weapon_id)
	if weapon_character.is_empty():
		return
	MetaProgression.set_equipped_weapon(weapon_character, weapon_id)
	_refresh_weapon_shop()
	_refresh_player_menu()


func _on_inventory_wing_pressed(wing_id: int) -> void:
	if not wing_id in MetaProgression.unlocked_wings:
		_open_shard_shop()
		return
	var character_key: String = ["warrior", "mage", "fairy"][selected_class]
	var is_equipped: bool = MetaProgression.get_equipped_wing(character_key) == wing_id
	MetaProgression.equip_wing(0 if is_equipped else wing_id, character_key)
	_refresh_wing_inventory()


func _build_nickname_popup() -> void:
	nickname_popup_overlay = ColorRect.new()
	nickname_popup_overlay.name = "NicknamePopupOverlay"
	nickname_popup_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	nickname_popup_overlay.color = Color(0.005, 0.008, 0.018, 0.82)
	nickname_popup_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	nickname_popup_overlay.visible = false
	nickname_popup_overlay.z_index = 38
	add_child(nickname_popup_overlay)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nickname_popup_overlay.add_child(center)
	var panel := PanelContainer.new()
	panel.name = "NicknamePopupPanel"
	panel.custom_minimum_size = Vector2(460, 0)
	panel.add_theme_stylebox_override("panel", _panel_style(GOLD, Color(0.035, 0.045, 0.07, 0.99)))
	center.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	panel.add_child(margin)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	margin.add_child(content)
	var header := HBoxContainer.new()
	content.add_child(header)
	var title := _make_label("СМЕНА НИКА", 22, GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close_button := _make_action_button("×", false)
	close_button.custom_minimum_size = Vector2(42, 40)
	close_button.add_theme_font_size_override("font_size", _fs(22))
	close_button.pressed.connect(_close_nickname_popup)
	header.add_child(close_button)
	var hint := _make_label("Никнейм видят все игроки. От 3 до 32 символов, без мата и ссылок.", 15, Color(0.76, 0.8, 0.89))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(hint)
	nickname_line_edit = LineEdit.new()
	nickname_line_edit.name = "NicknamePopupInput"
	nickname_line_edit.placeholder_text = "Введите никнейм"
	nickname_line_edit.max_length = 32
	nickname_line_edit.text = MetaProgression.player_nickname
	nickname_line_edit.custom_minimum_size = Vector2(0, 46)
	nickname_line_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nickname_line_edit.mouse_filter = Control.MOUSE_FILTER_STOP
	nickname_line_edit.focus_mode = Control.FOCUS_ALL
	nickname_line_edit.caret_blink = true
	nickname_line_edit.virtual_keyboard_enabled = false
	nickname_line_edit.add_theme_font_override("font", font)
	nickname_line_edit.add_theme_font_size_override("font_size", _fs(20))
	nickname_line_edit.text_submitted.connect(_on_nickname_submitted)
	nickname_line_edit.focus_entered.connect(_show_nickname_keyboard)
	nickname_line_edit.gui_input.connect(_on_nickname_input)
	content.add_child(nickname_line_edit)
	nickname_popup_status_label = _make_label("", 15, Color(0.58, 0.9, 0.64))
	nickname_popup_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	nickname_popup_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(nickname_popup_status_label)
	nickname_popup_cost_label = _make_label("", 14, Color(0.76, 0.8, 0.89))
	nickname_popup_cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	var popup_cost_row := HBoxContainer.new()
	popup_cost_row.add_theme_constant_override("separation", 5)
	popup_cost_row.add_child(nickname_popup_cost_label)
	nickname_popup_cost_icon = _shard_icon(22)
	popup_cost_row.add_child(nickname_popup_cost_icon)
	content.add_child(popup_cost_row)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_child(buttons)
	var cancel_button := _make_action_button("Отмена", false)
	cancel_button.custom_minimum_size = Vector2(150, 46)
	cancel_button.add_theme_font_size_override("font_size", _fs(17))
	cancel_button.pressed.connect(_close_nickname_popup)
	buttons.add_child(cancel_button)
	var save_button := _make_action_button("Сохранить", true)
	save_button.custom_minimum_size = Vector2(170, 46)
	save_button.add_theme_font_size_override("font_size", _fs(17))
	save_button.pressed.connect(_save_player_nickname)
	buttons.add_child(save_button)


func _open_nickname_popup() -> void:
	if _is_platform_auth():
		return
	if nickname_popup_overlay == null or nickname_line_edit == null:
		return
	nickname_line_edit.text = MetaProgression.player_nickname
	nickname_line_edit.caret_column = nickname_line_edit.text.length()
	nickname_popup_status_label.text = ""
	if MetaProgression.nickname_custom:
		nickname_popup_cost_label.text = "Смена ника стоит %d осколков" % NICKNAME_CHANGE_COST
		nickname_popup_cost_label.add_theme_color_override("font_color", Color(0.95, 0.76, 0.38))
		nickname_popup_cost_icon.visible = true
	else:
		nickname_popup_cost_label.text = "Первый ник — бесплатно"
		nickname_popup_cost_label.add_theme_color_override("font_color", Color(0.58, 0.9, 0.64))
		nickname_popup_cost_icon.visible = false
	nickname_popup_overlay.visible = true
	nickname_line_edit.call_deferred("grab_focus")
	# On web/VK the native keyboard often does not appear; our own keyboard
	# is used there, while the desktop keeps physical input.
	_show_nickname_keyboard()


func _on_nickname_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		_show_nickname_keyboard()
	elif event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
		_show_nickname_keyboard()


func _show_nickname_keyboard() -> void:
	if nickname_line_edit == null or not is_instance_valid(nickname_line_edit):
		return
	var needs_native_keyboard := DeviceProfile.mobile_ui or DeviceProfile.touch_controls or DisplayServer.is_touchscreen_available()
	if not needs_native_keyboard:
		# Desktop: the Godot LineEdit already receives physical keys. Do not
		# steal focus into the HTML input overlay, which looked like a freeze.
		_hide_native_nickname_input()
		nickname_line_edit.grab_focus()
		return
	# On the web the custom canvas keyboard is a last resort: VK webviews
	# have a real system keyboard. Focus a hidden HTML input; if the webview
	# refuses focus, fall back to the on-screen keyboard we ship.
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		if _open_native_nickname_input():
			if touch_keyboard != null:
				touch_keyboard.call("close")
			return
	if DeviceProfile.mobile_ui or DisplayServer.is_touchscreen_available():
		if touch_keyboard != null:
			touch_keyboard.call("open", nickname_line_edit, "СМЕНА НИКА", 32)
			return
	if not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		return
	nickname_line_edit.grab_focus()
	DisplayServer.virtual_keyboard_show(
		nickname_line_edit.text,
		Rect2(),
		DisplayServer.KEYBOARD_TYPE_DEFAULT,
		nickname_line_edit.max_length,
		nickname_line_edit.caret_column,
		nickname_line_edit.caret_column
	)


func _open_native_nickname_input() -> bool:
	var bridge := Engine.get_singleton("JavaScriptBridge")
	if not _native_nick_installed:
		var window = bridge.call("get_interface", "window")
		if window == null:
			return false
		_js_nick_changed_cb = bridge.call("create_callback", Callable(self, "_on_native_nick_changed"))
		_js_nick_submit_cb = bridge.call("create_callback", Callable(self, "_on_native_nick_submit"))
		window.__tsNickChanged = _js_nick_changed_cb
		window.__tsNickSubmit = _js_nick_submit_cb
		_native_nick_installed = true
	if nickname_line_edit != null:
		# Stop the canvas LineEdit from eating keys while the HTML input has
		# the native keyboard focus.
		nickname_line_edit.release_focus()
	var script := (
		"(function(){"
		+ "var wrap=document.getElementById('ts-native-wrap');"
		+ "if(!wrap){"
		+ "wrap=document.createElement('div');wrap.id='ts-native-wrap';"
		+ "wrap.style.position='fixed';wrap.style.left='50%';wrap.style.top='16%';"
		+ "wrap.style.transform='translateX(-50%)';wrap.style.display='flex';"
		+ "wrap.style.gap='8px';wrap.style.zIndex='999999';wrap.style.alignItems='center';"
		+ "document.body.appendChild(wrap);"
		+ "var inp=document.createElement('input');inp.id='ts-native-input';inp.type='text';"
		+ "inp.maxLength=" + str(nickname_line_edit.max_length) + ";"
		+ "inp.setAttribute('autocapitalize','off');inp.setAttribute('autocorrect','off');"
		+ "inp.setAttribute('spellcheck','false');inp.setAttribute('inputmode','text');"
		+ "inp.style.width='55vw';inp.style.height='46px';inp.style.fontSize='20px';"
		+ "inp.style.padding='8px 14px';inp.style.border='2px solid #f2c76e';"
		+ "inp.style.borderRadius='12px';inp.style.background='#141821';inp.style.color='#f4e6c8';"
		+ "inp.style.zIndex='999999';"
		+ "inp.addEventListener('input',function(){"
		+ "if(window.__tsNickChanged){window.__tsNickChanged(inp.value);}});"
		+ "inp.addEventListener('keydown',function(ev){"
		+ "if(ev.key==='Enter'){ev.preventDefault();"
		+ "if(window.__tsNickSubmit){window.__tsNickSubmit(inp.value);}}});"
		+ "wrap.appendChild(inp);"
		+ "var btn=document.createElement('button');btn.id='ts-native-done';btn.type='button';"
		+ "btn.textContent='Готово';btn.style.height='46px';btn.style.padding='0 16px';"
		+ "btn.style.fontSize='18px';btn.style.border='2px solid #f2c76e';"
		+ "btn.style.borderRadius='12px';btn.style.background='#f2c76e';"
		+ "btn.style.color='#141821';btn.style.zIndex='999999';"
		+ "btn.addEventListener('click',function(){"
		+ "if(window.__tsNickSubmit){window.__tsNickSubmit(inp.value);}});"
		+ "wrap.appendChild(btn);"
		+ "}"
		+ "var el=document.getElementById('ts-native-input');"
		+ "el.value=" + JSON.stringify(nickname_line_edit.text) + ";"
		+ "el.style.display='block';"
		+ "el.focus();"
		+ "try{el.select();}catch(e){}"
		+ "return document.activeElement===el?'ok':'blocked';"
		+ "})()"
	)
	var result := String(bridge.call("eval", script, true))
	if result != "ok":
		_hide_native_nickname_input()
		return false
	return true


func _on_native_nick_changed(args: Array) -> String:
	if nickname_line_edit != null and not args.is_empty():
		nickname_line_edit.text = String(args[0])
		nickname_line_edit.caret_column = nickname_line_edit.text.length()
	return ""


func _on_native_nick_submit(args: Array) -> String:
	if not args.is_empty():
		_on_native_nick_changed(args)
	var submitted := nickname_line_edit.text if nickname_line_edit != null else ""
	_hide_native_nickname_input()
	if touch_keyboard != null:
		touch_keyboard.call("close")
	# Let the webview finish hiding its keyboard/blurring the HTML input before
	# opening the Godot confirmation/rename UI. Submitting synchronously from the
	# DOM button handler froze the game on phones.
	_submit_native_nick_deferred(submitted)
	return ""


func _submit_native_nick_deferred(submitted: String) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_inside_tree():
		return
	_on_nickname_submitted(submitted)


func _hide_native_nickname_input() -> void:
	if not OS.has_feature("web") or not Engine.has_singleton("JavaScriptBridge"):
		return
	var bridge := Engine.get_singleton("JavaScriptBridge")
	bridge.call(
		"eval",
		"(function(){var wrap=document.getElementById('ts-native-wrap');if(wrap){wrap.style.display='none';}"
		+ "var el=document.getElementById('ts-native-input');if(el){el.blur();}})()",
		true
	)


func _close_nickname_popup() -> void:
	_hide_native_nickname_input()
	if touch_keyboard != null:
		touch_keyboard.call("close")
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		DisplayServer.virtual_keyboard_hide()
	if nickname_popup_overlay != null:
		nickname_popup_overlay.visible = false
	if nickname_line_edit != null:
		nickname_line_edit.release_focus()


func _on_nickname_submitted(_text: String) -> void:
	_save_player_nickname()


func _set_nickname_status(message: String, color: Color) -> void:
	if nickname_status_label != null:
		nickname_status_label.text = message
		nickname_status_label.add_theme_color_override("font_color", color)
	if nickname_popup_status_label != null:
		nickname_popup_status_label.text = message
		nickname_popup_status_label.add_theme_color_override("font_color", color)


func _open_player_menu() -> void:
	_refresh_player_menu()
	player_menu_overlay.visible = true
	# The preview only renders on change; make sure it draws once after the
	# overlay actually becomes visible.
	_mark_preview_dirty()
	if MetaProgression.player_id <= 0:
		_retry_registration()


func _retry_registration() -> void:
	if MetaProgression.player_id > 0:
		return
	if MetaProgression.player_nickname.is_empty():
		MetaProgression.player_nickname = _generate_guest_nickname()
	MetaProgression.register_player(MetaProgression.player_nickname)


# Возвращает текст ошибки для гостевого ника или "" если ник допустим.
# Общий и для поля ввода, и для автогенерации: одно место с правилами.
func _guest_nickname_error(nickname: String) -> String:
	var trimmed := nickname.strip_edges()
	if trimmed.length() < GUEST_NICK_MIN_LENGTH or trimmed.length() > GUEST_NICK_MAX_LENGTH:
		return "Введите от %d до %d символов." % [GUEST_NICK_MIN_LENGTH, GUEST_NICK_MAX_LENGTH]
	if ProfanityFilter.contains(trimmed):
		return "Ник содержит недопустимые слова."
	var lowered := trimmed.to_lower()
	for reserved in GUEST_NICK_RESERVED:
		if lowered == reserved:
			return "Этот ник зарезервирован."
	for prefix in GUEST_NICK_RESERVED_PREFIXES:
		# «БОТ», «БОТ 1», «BOT_1», «BOT-2», «БОТ1234» — выдать себя за бота
		# нельзя. «Ботаник» и «Bottle» разрешены: там после префикса буква.
		if not lowered.begins_with(prefix):
			continue
		var rest := lowered.substr(prefix.length())
		if rest.is_empty() or not _is_nick_letter(rest[0]):
			return "Ник не может начинаться с «БОТ»."
	return ""


# Буква (кириллица/латиница) — префикс «БОТ» режем только перед не-буквой.
static func _is_nick_letter(ch: String) -> bool:
	if ch.is_empty():
		return false
	var code := ch.unicode_at(0)
	return (code >= 0x430 and code <= 0x44F) or code == 0x451 or (code >= 0x61 and code <= 0x7A)


func _generate_guest_nickname() -> String:
	var candidate := "Игрок %04d" % randi_range(1000, 9999)
	for _attempt in GUEST_NICK_MAX_ATTEMPTS:
		candidate = "Игрок %04d" % randi_range(1000, 9999)
		if _guest_nickname_error(candidate).is_empty():
			break
	return candidate


func _close_player_menu() -> void:
	if daily_quests_overlay != null and daily_quests_overlay.has_method("close_overlay"):
		daily_quests_overlay.call("close_overlay")
	player_menu_overlay.visible = false
	_close_nickname_popup()


func _save_player_nickname() -> void:
	if nickname_line_edit == null:
		return
	var nickname := nickname_line_edit.text.strip_edges()
	if nickname.length() < 3 or nickname.length() > 32:
		_set_nickname_status("Введите от 3 до 32 символов.", Color(1.0, 0.48, 0.42))
		return
	if ProfanityFilter.contains(nickname):
		_set_nickname_status("Ник содержит недопустимые слова.", Color(1.0, 0.48, 0.42))
		return
	# VK/OK: ник приходит с платформы, гостевые ограничения не применяем.
	if not _is_platform_auth():
		var guest_error := _guest_nickname_error(nickname)
		if not guest_error.is_empty():
			_set_nickname_status(guest_error, Color(1.0, 0.48, 0.42))
			return
	if nickname == MetaProgression.player_nickname:
		_set_nickname_status("Ник не изменился.", Color(0.76, 0.8, 0.89))
		return
	if MetaProgression.player_id <= 0:
		pending_nickname = nickname
		MetaProgression.register_player(nickname)
		_set_nickname_status("Регистрируем профиль на сервере...", Color(0.58, 0.9, 0.64))
		return
	if MetaProgression.nickname_custom and MetaProgression.sky_shards < NICKNAME_CHANGE_COST:
		_set_nickname_status("Не хватает: %d" % NICKNAME_CHANGE_COST, Color(1.0, 0.48, 0.42))
		MetaProgression.load_profile(MetaProgression.player_id)
		return
	if MetaProgression.nickname_custom:
		_open_rename_confirm(nickname)
		return
	_perform_rename(nickname)


func _perform_rename(nickname: String) -> void:
	NetworkClient.rename_player(MetaProgression.player_id, nickname)
	_set_nickname_status("Сохраняем ник на сервере...", Color(0.58, 0.9, 0.64))


func _on_rename_completed(success: bool, nickname: String, error: String, charged: bool, cost: int, new_shards: int) -> void:
	if not is_inside_tree():
		return
	if success:
		MetaProgression.player_nickname = nickname
		MetaProgression.nickname_custom = true
		if charged:
			MetaProgression.sky_shards = maxi(0, new_shards)
		_save_player_id(MetaProgression.player_id)
		if nickname_line_edit != null:
			nickname_line_edit.text = nickname
		if charged:
			_set_nickname_status("Ник изменён. Списано %d." % cost, Color(0.58, 0.9, 0.64))
		else:
			_set_nickname_status("Ник сохранён.", Color(0.58, 0.9, 0.64))
		_close_nickname_popup()
		_refresh_player_profile()
		_refresh_player_menu()
		_refresh_wing_shop()
	else:
		if error == "Not enough shards":
			_set_nickname_status("Не хватает: %d" % NICKNAME_CHANGE_COST, Color(1.0, 0.48, 0.42))
			MetaProgression.load_profile(MetaProgression.player_id)
		else:
			_set_nickname_status("Не удалось: %s" % _localize_nickname_error(error), Color(1.0, 0.48, 0.42))


func _localize_nickname_error(error: String) -> String:
	match error:
		"Nickname already taken":
			return "этот ник уже занят, выбери другой."
		"Nickname must be 3 to 12 characters", "Nickname must be 3 to 32 characters":
			return "ник должен быть от 3 до 32 символов."
		"Nickname contains forbidden words":
			return "ник содержит недопустимые слова."
		"Player not found":
			return "профиль не найден, перезапусти игру."
		"Not enough shards":
			return "не хватает %d на смену ника." % NICKNAME_CHANGE_COST
		"Нет связи с сервером":
			return "сервер недоступен, попробуй позже."
		_:
			return error


func _load_player_id() -> int:
	var config := ConfigFile.new()
	if config.load(SAVE_PATH) != OK:
		return _web_storage_get_int("three_skies_player_id")
	return maxi(0, int(config.get_value("profile", "player_id", 0)))


func _load_player_nickname() -> String:
	var config := ConfigFile.new()
	if config.load(SAVE_PATH) != OK:
		return _web_storage_get("three_skies_nickname")
	return String(config.get_value("profile", "nickname", ""))


func _web_storage_get(key: String) -> String:
	if not OS.has_feature("web") or not Engine.has_singleton("JavaScriptBridge"):
		return ""
	var bridge := Engine.get_singleton("JavaScriptBridge")
	var value: Variant = bridge.call(
		"eval",
		"localStorage.getItem(%s)" % JSON.stringify(key),
		true
	)
	return String(value) if value != null else ""


func _web_storage_get_int(key: String) -> int:
	return maxi(0, int(_web_storage_get(key)))


func _web_storage_set(key: String, value: String) -> void:
	if not OS.has_feature("web") or not Engine.has_singleton("JavaScriptBridge"):
		return
	var bridge := Engine.get_singleton("JavaScriptBridge")
	bridge.call(
		"eval",
		"localStorage.setItem(%s, %s)" % [JSON.stringify(key), JSON.stringify(value)],
		true
	)


func _save_player_id(player_id: int) -> void:
	var config := ConfigFile.new()
	config.load(SAVE_PATH)
	config.set_value("profile", "player_id", player_id)
	config.set_value("profile", "nickname", MetaProgression.player_nickname)
	var error := config.save(SAVE_PATH)
	if error != OK:
		push_error("Не удалось сохранить ID профиля: %s" % error_string(error))
	_web_storage_set("three_skies_player_id", str(player_id))
	_web_storage_set("three_skies_nickname", MetaProgression.player_nickname)
	# Keep the autoload save in sync immediately; if the game is closed right
	# after a rename, the next launch must not load the old id/nickname.
	MetaProgression.player_id = player_id
	MetaProgression.persist_local()


func _on_registration_completed(success: bool, registered_player_id: int) -> void:
	if success and registered_player_id > 0:
		if not pending_nickname.is_empty():
			MetaProgression.player_nickname = pending_nickname
			pending_nickname = ""
		_save_player_id(registered_player_id)
		if nickname_line_edit != null:
			nickname_line_edit.text = MetaProgression.player_nickname
		_set_nickname_status("Профиль подключён.", Color(0.58, 0.9, 0.64))
		_close_nickname_popup()
		_refresh_player_menu()
		return
	if nickname_status_label == null:
		return
	if pending_nickname.is_empty() and MetaProgression.player_nickname.begins_with("Игрок ") and guest_attempts < 3:
		guest_attempts += 1
		MetaProgression.player_nickname = _generate_guest_nickname()
		MetaProgression.register_player(MetaProgression.player_nickname)
		_set_nickname_status("Пробуем другой временный ник...", Color(0.76, 0.8, 0.89))
		return
	_set_nickname_status("Регистрация не удалась: сервер недоступен или ник занят.", Color(1.0, 0.48, 0.42))


func _build_rename_confirm() -> void:
	rename_confirm_overlay = ColorRect.new()
	rename_confirm_overlay.name = "RenameConfirmOverlay"
	rename_confirm_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rename_confirm_overlay.color = Color(0.005, 0.008, 0.018, 0.78)
	rename_confirm_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	rename_confirm_overlay.visible = false
	rename_confirm_overlay.z_index = 40
	add_child(rename_confirm_overlay)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rename_confirm_overlay.add_child(center)
	var panel := PanelContainer.new()
	panel.name = "RenameConfirmPanel"
	panel.custom_minimum_size = Vector2(400, 0)
	panel.add_theme_stylebox_override("panel", _panel_style(GOLD, Color(0.035, 0.045, 0.07, 0.99)))
	center.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	panel.add_child(margin)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	margin.add_child(content)
	var title := _make_label("СМЕНА НИКА", 22, GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	content.add_child(title)
	rename_confirm_label = _make_label("", 17, PALE)
	rename_confirm_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	rename_confirm_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(rename_confirm_label)
	var cost_row := HBoxContainer.new()
	cost_row.add_theme_constant_override("separation", 8)
	cost_row.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_child(cost_row)
	cost_row.add_child(_shard_icon(30))
	var cost_label := _make_label(str(NICKNAME_CHANGE_COST), 22, Color(0.43, 0.84, 1.0))
	cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	cost_row.add_child(cost_label)
	var warning := _make_label("Спишутся сразу после подтверждения.", 13, Color(0.7, 0.74, 0.82))
	warning.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(warning)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_child(buttons)
	var cancel_button := _make_action_button("Отмена", false)
	cancel_button.custom_minimum_size = Vector2(150, 46)
	cancel_button.add_theme_font_size_override("font_size", _fs(17))
	cancel_button.pressed.connect(_close_rename_confirm)
	buttons.add_child(cancel_button)
	var confirm_button := _make_action_button("Сменить", true)
	confirm_button.custom_minimum_size = Vector2(150, 46)
	confirm_button.add_theme_font_size_override("font_size", _fs(17))
	confirm_button.pressed.connect(_confirm_rename)
	buttons.add_child(confirm_button)


func _open_rename_confirm(nickname: String) -> void:
	pending_rename_nickname = nickname
	rename_confirm_label.text = "Новый ник: «%s»" % nickname
	rename_confirm_overlay.visible = true


func _close_rename_confirm() -> void:
	pending_rename_nickname = ""
	if rename_confirm_overlay != null:
		rename_confirm_overlay.visible = false


func _confirm_rename() -> void:
	var nickname := pending_rename_nickname
	_close_rename_confirm()
	if not nickname.is_empty():
		_perform_rename(nickname)


func _build_report_form() -> void:
	report_overlay = ColorRect.new()
	report_overlay.name = "ReportFormOverlay"
	report_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	report_overlay.color = Color(0.005, 0.008, 0.018, 0.82)
	report_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	report_overlay.visible = false
	report_overlay.z_index = 45
	add_child(report_overlay)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	report_overlay.add_child(center)
	var panel := PanelContainer.new()
	panel.name = "ReportFormPanel"
	panel.custom_minimum_size = Vector2(460, 0)
	panel.add_theme_stylebox_override("panel", _panel_style(GOLD, Color(0.035, 0.045, 0.07, 0.99)))
	center.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	panel.add_child(margin)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	margin.add_child(content)
	var header := HBoxContainer.new()
	content.add_child(header)
	var title := _make_label("ПОЖАЛОВАТЬСЯ", 22, GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close_button := _make_action_button("×", false)
	close_button.custom_minimum_size = Vector2(42, 40)
	close_button.add_theme_font_size_override("font_size", _fs(22))
	close_button.pressed.connect(_close_report_form)
	header.add_child(close_button)
	var nickname_label := _make_label("Ник игрока", 15, PALE)
	nickname_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	content.add_child(nickname_label)
	report_nickname_edit = LineEdit.new()
	report_nickname_edit.name = "ReportNickname"
	report_nickname_edit.placeholder_text = "Ник (3–32 символов)"
	report_nickname_edit.max_length = 32
	report_nickname_edit.custom_minimum_size = Vector2(0, 42)
	report_nickname_edit.virtual_keyboard_enabled = false
	report_nickname_edit.add_theme_font_override("font", font)
	report_nickname_edit.gui_input.connect(_on_report_nickname_input)
	content.add_child(report_nickname_edit)
	var reason_label := _make_label("Причина", 15, PALE)
	reason_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	content.add_child(reason_label)
	report_reason_option = OptionButton.new()
	report_reason_option.name = "ReportReason"
	report_reason_option.custom_minimum_size = Vector2(0, 42)
	report_reason_option.add_theme_font_override("font", font)
	report_reason_option.add_theme_font_size_override("font_size", _fs(15))
	report_reason_option.add_item("Оскорбительный ник")
	report_reason_option.add_item("Читы / нечестная игра")
	report_reason_option.add_item("Другое")
	content.add_child(report_reason_option)
	report_status_label = _make_label("", 14, Color(0.76, 0.8, 0.89))
	report_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	report_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(report_status_label)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	content.add_child(buttons)
	var cancel_button := _make_action_button("Отмена", false)
	cancel_button.custom_minimum_size = Vector2(150, 46)
	cancel_button.add_theme_font_size_override("font_size", _fs(17))
	cancel_button.pressed.connect(_close_report_form)
	buttons.add_child(cancel_button)
	report_submit_button = _make_action_button("Отправить", true)
	report_submit_button.name = "ReportSubmit"
	report_submit_button.custom_minimum_size = Vector2(150, 46)
	report_submit_button.add_theme_font_size_override("font_size", _fs(17))
	report_submit_button.pressed.connect(_submit_report)
	buttons.add_child(report_submit_button)


func _open_report_form() -> void:
	report_nickname_edit.text = ""
	report_reason_option.select(0)
	report_status_label.text = ""
	report_status_label.add_theme_color_override("font_color", Color(0.76, 0.8, 0.89))
	report_submit_button.disabled = false
	report_overlay.visible = true
	_open_report_keyboard()


func _on_report_nickname_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		_open_report_keyboard()
	elif event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
		_open_report_keyboard()


func _open_report_keyboard() -> void:
	if report_nickname_edit == null or touch_keyboard == null:
		return
	if DeviceProfile.mobile_ui or DisplayServer.is_touchscreen_available():
		touch_keyboard.call("open", report_nickname_edit, "НИК ДЛЯ ЖАЛОБЫ", 32)
	elif DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		report_nickname_edit.grab_focus()
		DisplayServer.virtual_keyboard_show(
			report_nickname_edit.text,
			Rect2(),
			DisplayServer.KEYBOARD_TYPE_DEFAULT,
			32
		)


func _close_report_form() -> void:
	if touch_keyboard != null:
		touch_keyboard.call("close")
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		DisplayServer.virtual_keyboard_hide()
	if report_overlay != null:
		report_overlay.visible = false


func _submit_report() -> void:
	var nickname := report_nickname_edit.text.strip_edges()
	if nickname.length() < 3 or nickname.length() > 32:
		report_status_label.text = "Введите ник от 3 до 32 символов."
		report_status_label.add_theme_color_override("font_color", Color(1.0, 0.48, 0.42))
		return
	if nickname == MetaProgression.player_nickname:
		report_status_label.text = "Нельзя пожаловаться на себя."
		report_status_label.add_theme_color_override("font_color", Color(1.0, 0.48, 0.42))
		return
	var reason := report_reason_option.get_item_text(report_reason_option.selected)
	report_status_label.text = "Отправляем жалобу..."
	report_status_label.add_theme_color_override("font_color", Color(0.76, 0.8, 0.89))
	report_submit_button.disabled = true
	NetworkClient.report_player(MetaProgression.player_id, nickname, reason)


func _on_report_completed(success: bool, error: String) -> void:
	if report_submit_button != null:
		report_submit_button.disabled = false
	if report_status_label == null:
		return
	if success:
		report_status_label.text = "Жалоба отправлена. Спасибо!"
		report_status_label.add_theme_color_override("font_color", Color(0.58, 0.9, 0.64))
	else:
		report_status_label.text = "Не удалось: %s" % _localize_report_error(error)
		report_status_label.add_theme_color_override("font_color", Color(1.0, 0.48, 0.42))


func _localize_report_error(error: String) -> String:
	match error:
		"Too many reports":
			return "слишком много жалоб, попробуй позже."
		"Player not found":
			return "профиль не найден."
		"Нет связи с сервером":
			return "сервер недоступен, попробуй позже."
		_:
			return error


func _hero_display_name() -> String:
	# A skin is cosmetic; the profile and inventory title show the base class.
	return HERO_NAMES[selected_class]


func _refresh_player_menu() -> void:
	if preview_root == null:
		return
	if nickname_display_label != null:
		nickname_display_label.text = MetaProgression.player_nickname
		nickname_display_label.tooltip_text = MetaProgression.player_nickname
	if nickname_line_edit != null and nickname_popup_overlay != null and nickname_popup_overlay.visible and not nickname_line_edit.has_focus():
		nickname_line_edit.text = MetaProgression.player_nickname
	if nickname_cost_label != null:
		if _is_platform_auth():
			nickname_cost_label.text = "Ник из профиля платформы"
			nickname_cost_label.add_theme_color_override("font_color", Color(0.62, 0.7, 0.82))
			if nickname_cost_icon != null:
				nickname_cost_icon.visible = false
		elif MetaProgression.nickname_custom:
			nickname_cost_label.text = "Смена: %d" % NICKNAME_CHANGE_COST
			nickname_cost_label.add_theme_color_override("font_color", Color(0.95, 0.76, 0.38))
			if nickname_cost_icon != null:
				nickname_cost_icon.visible = true
		else:
			nickname_cost_label.text = "Ник: бесплатно"
			nickname_cost_label.add_theme_color_override("font_color", Color(0.58, 0.9, 0.64))
			if nickname_cost_icon != null:
				nickname_cost_icon.visible = false
	if menu_shard_label != null:
		menu_shard_label.text = "Баланс: %d" % MetaProgression.sky_shards
	var character_key: String = ["warrior", "mage", "fairy"][selected_class]
	var character_level := int(MetaProgression.char_levels.get(character_key, 1))
	var character_xp := int(MetaProgression.char_xps.get(character_key, 0))
	menu_hero_name_label.text = _hero_display_name()
	_refresh_hero_preview()
	menu_level_label.text = "Уровень %d — %s" % [character_level, _hero_display_name()]
	var max_xp := MetaProgression.get_xp_for_next_level(character_key)
	menu_xp_bar.max_value = max_xp
	menu_xp_bar.value = character_xp
	if character_level >= MetaProgression.MAX_CHARACTER_LEVEL:
		menu_xp_remaining_label.text = "До следующего уровня: максимальный уровень"
		menu_next_reward_label.text = "Награда: —"
	else:
		menu_xp_remaining_label.text = "До следующего уровня: %d XP" % maxi(0, max_xp - character_xp)
		menu_next_reward_label.text = "Награда: %d" % MetaProgression.get_shard_reward_for_level(character_level + 1)
	_refresh_skill_info()
	_refresh_stats()
	_refresh_wing_inventory()


func _refresh_skill_info() -> void:
	if skills_info_box == null:
		return
	for child in skills_info_box.get_children():
		skills_info_box.remove_child(child)
		child.queue_free()
	var abilities: Array = HeroUnit.CLASS_DATA[selected_class]["abilities"]
	var descriptions: Array = SKILL_DESCRIPTIONS[selected_class]
	for index in range(abilities.size()):
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var icon := TextureRect.new()
		icon.texture = SKILL_ICONS[selected_class][index]
		icon.custom_minimum_size = Vector2(28, 28)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(icon)
		var text_box := VBoxContainer.new()
		text_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text_box.add_theme_constant_override("separation", 0)
		var title := _make_label("%s · %d с" % [String(abilities[index]["name"]), int(abilities[index]["cd"])], 15, PALE)
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		title.clip_text = true
		text_box.add_child(title)
		row.tooltip_text = String(descriptions[index])
		row.add_child(text_box)
		skills_info_box.add_child(row)


func _set_stats_tab(tab: String) -> void:
	stats_tab = tab
	_refresh_stats()


func _refresh_stats() -> void:
	if stats_box == null:
		return
	for key in stats_tab_buttons:
		var tab_button: Button = stats_tab_buttons[key]
		tab_button.add_theme_color_override("font_color", GOLD if key == stats_tab else PALE)
	for child in stats_box.get_children():
		stats_box.remove_child(child)
		child.queue_free()
	var stats := MetaProgression.stats_for(stats_tab)
	var rows := [
		["Урон", str(int(stats.get("damage", 0)))],
		["Убийства", str(int(stats.get("kills", 0)))],
		["Опыт", str(int(stats.get("xp", 0)))],
	]
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 6)
	for row in rows:
		var key_label := _make_label(String(row[0]), 16, Color(0.7, 0.75, 0.84))
		key_label.custom_minimum_size = Vector2(150, 24)
		key_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		grid.add_child(key_label)
		var value_label := _make_label(String(row[1]), 16, PALE)
		value_label.custom_minimum_size = Vector2(80, 24)
		value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		grid.add_child(value_label)
	stats_box.add_child(grid)


func _cycle_selected_hero(direction: int) -> void:
	selected_class = wrapi(selected_class + direction, 0, HERO_NAMES.size())
	_save_selection()
	_refresh_selection()


func _build_hero_cards() -> void:
	_build_hero_card(0, false)
	_build_hero_card(1, true)
	_build_hero_card(2, false)


func _build_hero_card(slot: int, is_center: bool) -> void:
	var card := Button.new()
	card.focus_mode = Control.FOCUS_NONE
	# Арт всегда обрезается рамкой карточки.
	card.clip_contents = true
	if not is_center:
		card.pressed.connect(_on_side_card_pressed.bind(slot))

	card.name = "HeroCard%d" % slot
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.anchor_left = 0.5
	card.anchor_top = 0.5
	card.anchor_right = 0.5
	card.anchor_bottom = 0.5
	var card_width := 260.0 if is_center else (160.0 if DeviceProfile.mobile_ui else 200.0)
	var card_height := 400.0 if is_center else (250.0 if DeviceProfile.mobile_ui else 300.0)
	var footer_height := 46.0 if is_center else 38.0
	var frame_color: Color = CLASS_FRAME_COLORS.get(slot_classes[slot], GOLD)
	card.custom_minimum_size = Vector2(card_width, card_height)
	if not is_center:
		card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var mobile := DeviceProfile.mobile_ui
	if is_center:
		card.offset_left = -130.0
		card.offset_top = -180.0 if mobile else -140.0
		card.offset_right = 130.0
		card.offset_bottom = 220.0 if mobile else 260.0
		card.z_index = 2
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	else:
		var side_offset := (-310.0 if DeviceProfile.mobile_ui else -350.0) if slot == 0 else 150.0
		card.offset_left = side_offset
		card.offset_top = -170.0 if mobile else -180.0
		card.offset_right = side_offset + card_width
		card.offset_bottom = 80.0 if mobile else 120.0
		card.z_index = 1
	card.add_theme_stylebox_override("normal", _card_style(is_center, false, frame_color))
	card.add_theme_stylebox_override("hover", _card_style(is_center, not is_center, frame_color))
	card.add_theme_stylebox_override("pressed", _card_style(is_center, not is_center, frame_color))
	add_child(card)

	var inset := 8.0
	var portrait_frame := Control.new()
	portrait_frame.name = "PortraitClip"
	portrait_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Портрет внутри рамки: 3 px со всех сторон и над нижней плашкой.
	portrait_frame.offset_left = 3.0
	portrait_frame.offset_top = 3.0
	portrait_frame.offset_right = -3.0
	portrait_frame.offset_bottom = -(footer_height + inset)
	portrait_frame.clip_contents = true
	portrait_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(portrait_frame)

	var image := TextureRect.new()
	image.name = "HeroPortrait%d" % slot
	image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	image.offset_left = 0.0
	image.offset_top = 0.0
	image.offset_right = 0.0
	image.offset_bottom = 0.0
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var portrait_material := ShaderMaterial.new()
	var portrait_shader := Shader.new()
	portrait_shader.code = PORTRAIT_SHADER_CODE
	portrait_material.shader = portrait_shader
	portrait_material.set_shader_parameter(
		"rect_size", Vector2(card_width - 6.0, card_height - footer_height - inset - 3.0)
	)
	portrait_material.set_shader_parameter("corner_px", 16.0 if is_center else 12.0)
	image.material = portrait_material
	portrait_frame.add_child(image)

	# Затемнение боковых карточек: видимая чёрная вуаль только на портрете,
	# нижняя плашка с названием остаётся читаемой.
	var side_dim := ColorRect.new()
	side_dim.name = "SideDim"
	side_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	side_dim.color = Color(0.0, 0.0, 0.0, 0.24)
	side_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	side_dim.visible = not is_center and not DeviceProfile.mobile_ui
	portrait_frame.add_child(side_dim)

	var footer := Panel.new()
	footer.name = "HeroFooter%d" % slot
	footer.anchor_left = 0.0
	footer.anchor_top = 1.0
	footer.anchor_right = 1.0
	footer.anchor_bottom = 1.0
	footer.offset_left = inset
	footer.offset_top = -(inset + footer_height)
	footer.offset_right = -inset
	footer.offset_bottom = -inset
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_theme_stylebox_override("panel", _card_footer_style(frame_color))
	card.add_child(footer)

	var name_size := 22 if is_center else (20 if DeviceProfile.mobile_ui else 15)
	var name_label := _make_label("", name_size, PALE)
	name_label.name = "HeroName%d" % slot
	name_label.anchor_left = 0.0
	name_label.anchor_top = 0.0
	name_label.anchor_right = 1.0
	name_label.anchor_bottom = 1.0
	name_label.offset_left = 4.0
	name_label.offset_right = -4.0
	name_label.offset_top = 2.0
	name_label.offset_bottom = -2.0
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_child(name_label)

	var frame := Panel.new()
	frame.name = "CardFrame"
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.z_index = 3
	frame.add_theme_stylebox_override("panel", _card_frame_style(frame_color, is_center))
	card.add_child(frame)

	cards.append(card)
	card_images.append(image)
	card_names.append(name_label)
	card_footers.append(footer)
	card_portrait_materials.append(portrait_material)


func _build_actions() -> void:
	play_button = _make_action_button("ИГРАТЬ", true)
	play_button.name = "PlayButton"
	play_button.anchor_left = 1.0
	play_button.anchor_top = 1.0
	play_button.anchor_right = 1.0
	play_button.anchor_bottom = 1.0
	if DeviceProfile.mobile_ui:
		play_button.offset_left = -430.0
		play_button.offset_top = -180.0
		play_button.offset_right = -130.0
		play_button.offset_bottom = -108.0
		play_button.custom_minimum_size = Vector2(300.0, 72.0)
		play_button.add_theme_font_size_override("font_size", _fs(26))
	else:
		play_button.offset_left = 46.0
		play_button.offset_top = -220.0
		play_button.offset_right = 246.0
		play_button.offset_bottom = -164.0
		play_button.custom_minimum_size = Vector2(200.0, 56.0)
		play_button.add_theme_font_size_override("font_size", _fs(24))
	play_button.add_theme_color_override("font_color", Color(0.16, 0.1, 0.02))
	play_button.add_theme_color_override("font_hover_color", Color(0.1, 0.06, 0.01))
	play_button.add_theme_color_override("font_pressed_color", Color(0.1, 0.06, 0.01))
	play_button.add_theme_color_override("font_disabled_color", Color(0.2, 0.13, 0.03))
	play_button.add_theme_stylebox_override("normal", _play_button_style(false, false))
	play_button.add_theme_stylebox_override("hover", _play_button_style(true, false))
	play_button.add_theme_stylebox_override("pressed", _play_button_style(true, false))
	play_button.add_theme_stylebox_override("disabled", _play_button_style(false, true))
	play_button.pressed.connect(_on_play_pressed)
	add_child(play_button)

	tutorial_button = _make_action_button("ОБУЧЕНИЕ", false)
	tutorial_button.name = "TutorialButton"
	tutorial_button.anchor_left = 1.0
	tutorial_button.anchor_top = 1.0
	tutorial_button.anchor_right = 1.0
	tutorial_button.anchor_bottom = 1.0
	if DeviceProfile.mobile_ui:
		tutorial_button.offset_left = -430.0
		tutorial_button.offset_top = -100.0
		tutorial_button.offset_right = -130.0
		tutorial_button.offset_bottom = -28.0
		tutorial_button.custom_minimum_size = Vector2(300.0, 72.0)
		tutorial_button.add_theme_font_size_override("font_size", _fs(22))
	else:
		tutorial_button.offset_left = 46.0
		tutorial_button.offset_top = -154.0
		tutorial_button.offset_right = 226.0
		tutorial_button.offset_bottom = -112.0
		tutorial_button.custom_minimum_size = Vector2(180.0, 42.0)
		tutorial_button.add_theme_font_size_override("font_size", _fs(20))
	_apply_borderless_action_styles(tutorial_button)
	tutorial_button.pressed.connect(_start_tutorial)
	add_child(tutorial_button)
	_refresh_tutorial_button()
	_layout_action_buttons()

	settings_button = _make_action_button("", false)
	settings_button.name = "SettingsButton"
	settings_button.anchor_left = 0.0
	settings_button.anchor_top = 1.0
	settings_button.anchor_right = 0.0
	settings_button.anchor_bottom = 1.0
	settings_button.offset_left = 45.0
	settings_button.offset_top = -109.0
	settings_button.offset_right = 109.0
	settings_button.offset_bottom = -45.0
	settings_button.custom_minimum_size = Vector2(64.0, 64.0)
	settings_button.add_theme_stylebox_override("normal", _gear_button_style(false))
	settings_button.add_theme_stylebox_override("hover", _gear_button_style(true))
	settings_button.add_theme_stylebox_override("pressed", _gear_button_style(true))
	settings_button.pressed.connect(_open_settings)
	var gear_icon := TextureRect.new()
	gear_icon.name = "GearIcon"
	gear_icon.texture = SETTINGS_GEAR_ICON
	gear_icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gear_icon.offset_left = 17.0
	gear_icon.offset_top = 17.0
	gear_icon.offset_right = -17.0
	gear_icon.offset_bottom = -17.0
	gear_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	gear_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	gear_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	settings_button.add_child(gear_icon)
	add_child(settings_button)

	settings_panel = preload("res://scripts/settings_panel.gd").new() as Control
	settings_panel.name = "LobbySettingsPanel"
	settings_panel.visible = false
	settings_panel.z_index = 100
	settings_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	settings_panel.connect("back_requested", _close_settings)
	add_child(settings_panel)


func _gear_button_style(hovered: bool) -> StyleBoxFlat:
	var style := _action_style(false, hovered)
	style.set_border_width_all(0)
	style.set_corner_radius_all(32)
	return style


## Drops the outline of a secondary button while keeping its background and the
## hover/pressed brightening, so the pressed state is still readable.
func _apply_borderless_action_styles(button: Button) -> void:
	button.add_theme_stylebox_override("normal", _action_style_borderless(false))
	button.add_theme_stylebox_override("hover", _action_style_borderless(true))
	button.add_theme_stylebox_override("pressed", _action_style_borderless(true))


func _build_rules_button() -> void:
	rules_button = _make_action_button("ПРАВИЛА", false)
	rules_button.name = "RulesButton"
	rules_button.anchor_top = 1.0
	rules_button.anchor_bottom = 1.0
	if DeviceProfile.mobile_ui:
		# The mobile layout puts ИГРАТЬ/ОБУЧЕНИЕ in the lower-left corner.
		# Keep ПРАВИЛА on the opposite side so the buttons do not overlap.
		rules_button.anchor_left = 1.0
		rules_button.anchor_right = 1.0
		rules_button.offset_left = -150.0
		rules_button.offset_top = -62.0
		rules_button.offset_right = -20.0
		rules_button.offset_bottom = -12.0
	else:
		rules_button.anchor_left = 0.0
		rules_button.anchor_right = 0.0
		rules_button.offset_left = 120.0
		rules_button.offset_top = -100.0
		rules_button.offset_right = 260.0
		rules_button.offset_bottom = -46.0
	rules_button.custom_minimum_size = Vector2(140.0, 54.0)
	rules_button.add_theme_font_size_override("font_size", _fs(16))
	_apply_borderless_action_styles(rules_button)
	rules_button.pressed.connect(_open_rules)
	add_child(rules_button)


func _build_rules_panel() -> void:
	rules_panel = RULES_PANEL_SCRIPT.new() as Control
	rules_panel.name = "RulesPanel"
	rules_panel.z_index = 30
	rules_panel.visible = false
	rules_panel.connect("back_requested", _close_rules)
	add_child(rules_panel)


func _open_rules() -> void:
	if rules_panel != null:
		rules_panel.call("open")


func _close_rules() -> void:
	if rules_panel != null:
		rules_panel.call("close")


func _open_settings() -> void:
	settings_panel.visible = true


func _close_settings() -> void:
	settings_panel.visible = false


func _refresh_selection() -> void:
	var side_classes: Array[int] = []
	for hero_class in range(3):
		if hero_class != selected_class:
			side_classes.append(hero_class)
	slot_classes[0] = side_classes[0]
	slot_classes[1] = selected_class
	slot_classes[2] = side_classes[1]
	for slot in range(3):
		var hero_class: int = slot_classes[slot]
		var frame_color: Color = CLASS_FRAME_COLORS.get(hero_class, GOLD)
		var outline_color: Color = (
			GOLD if slot == 1 and not DeviceProfile.mobile_ui else frame_color
		)
		var texture := load(HERO_CARD_ART[hero_class]) as Texture2D
		card_images[slot].texture = texture
		card_names[slot].text = HERO_NAMES[hero_class]
		for style_name in ["normal", "hover", "pressed"]:
			cards[slot].add_theme_stylebox_override(style_name, _card_style(slot == 1, style_name != "normal", frame_color))
		card_footers[slot].add_theme_stylebox_override("panel", _card_footer_style(frame_color))
		var frame := cards[slot].get_node_or_null("CardFrame") as Panel
		if frame != null:
			frame.add_theme_stylebox_override("panel", _card_frame_style(outline_color, slot == 1))
		if slot == 1:
			card_images[slot].modulate = Color.WHITE
			card_names[slot].add_theme_color_override("font_color", GOLD)
		else:
			# Desktop already darkens the whole side card with modulate 0.65;
			# do not stack the old 0.62 portrait dim on top of it.
			card_images[slot].modulate = (
				Color.WHITE if not DeviceProfile.mobile_ui
				else Color(0.62, 0.65, 0.72, 1.0)
			)
			card_names[slot].add_theme_color_override("font_color", Color(0.72, 0.75, 0.82))
	_refresh_avatar()
	_refresh_player_profile()
	_refresh_player_menu()
	_refresh_weapon_shop()


func _refresh_avatar() -> void:
	# The lobby avatar shows the same 2D skin card the shop sells
	# (SkinCatalog.card), not the small square icon and never the 3D model, so
	# the chosen skin is visible everywhere outside the match.
	if avatar == null or not is_instance_valid(avatar):
		return
	var character_key: String = ["warrior", "mage", "fairy"][selected_class]
	var skin := SkinCatalog.get_item(MetaProgression.get_equipped_skin(character_key))
	var source: Texture2D = null
	var is_card_art := false
	if not skin.is_empty():
		var card_path := String(skin.get("card", ""))
		if not card_path.is_empty():
			source = load(card_path) as Texture2D
			is_card_art = source != null
		if source == null:
			var icon_path := String(skin.get("icon", ""))
			if not icon_path.is_empty():
				source = load(icon_path) as Texture2D
	if source == null:
		source = load(HERO_FACE[selected_class]) as Texture2D
	if source != null:
		avatar.texture = source
	# The portrait card fills the frame; the square default face stays whole and
	# is letterboxed instead of being cropped left and right.
	avatar.stretch_mode = (
		TextureRect.STRETCH_KEEP_ASPECT_COVERED if is_card_art
		else TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	)


func _refresh_player_profile() -> void:
	if profile_name_label == null or profile_level_label == null:
		return
	_refresh_avatar()
	var character_key: String = ['warrior', 'mage', 'fairy'][selected_class]
	var character_level := int(MetaProgression.char_levels.get(character_key, 1))
	var character_xp := int(MetaProgression.char_xps.get(character_key, 0))
	var nickname := MetaProgression.player_nickname.strip_edges()
	if nickname.is_empty():
		nickname = "Игрок"
	profile_name_label.text = nickname
	# Тултип живёт на всей кнопке профиля: дети кликов не принимают.
	profile_button.tooltip_text = nickname
	profile_name_label.tooltip_text = ""
	var name_holder := profile_name_label.get_parent()
	if name_holder is Control:
		(name_holder as Control).tooltip_text = ""
	profile_level_label.text = '%s · Уровень %d' % [_hero_display_name(), character_level]
	profile_name_label.add_theme_color_override('font_color', PALE)
	profile_level_label.add_theme_color_override('font_color', Color(0.7, 0.75, 0.84))
	profile_level_label.add_theme_color_override('font_shadow_color', Color(0.0, 0.0, 0.0, 0.7))
	profile_level_label.add_theme_constant_override('shadow_offset_x', 1)
	profile_level_label.add_theme_constant_override('shadow_offset_y', 2)
	profile_level_label.scale = Vector2.ONE
	experience_bar.max_value = MetaProgression.get_xp_for_next_level(character_key)
	var xp_gain := 0
	if MetaProgression.last_xp_gain > 0 and MetaProgression.last_xp_gain_character == character_key:
		xp_gain = MetaProgression.last_xp_gain
		MetaProgression.last_xp_gain = 0
	if xp_gain > 0 and character_xp >= xp_gain:
		experience_bar.value = character_xp - xp_gain
		var bar_tween := create_tween()
		bar_tween.tween_property(experience_bar, "value", float(character_xp), 1.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	else:
		experience_bar.value = character_xp
	if profile_xp_label != null:
		if character_level >= MetaProgression.MAX_CHARACTER_LEVEL:
			profile_xp_label.text = "Максимальный уровень"
		else:
			var next_level_xp := MetaProgression.get_xp_for_next_level(character_key)
			var remaining := maxi(0, next_level_xp - character_xp)
			var reward := MetaProgression.get_shard_reward_for_level(character_level + 1)
			if DeviceProfile.mobile_ui:
				profile_xp_label.text = "%d XP · %d" % [remaining, reward]
			else:
				profile_xp_label.text = "До уровня: %d XP · %d" % [remaining, reward]
	if MetaProgression.consume_level_up_for(character_key):
		profile_level_label.add_theme_color_override('font_color', GOLD)
		profile_level_label.add_theme_color_override('font_shadow_color', Color(1.0, 0.68, 0.12, 0.95))
		profile_level_label.add_theme_constant_override('shadow_offset_x', 0)
		profile_level_label.add_theme_constant_override('shadow_offset_y', 0)
		var level_up_tween := create_tween()
		level_up_tween.tween_property(profile_level_label, 'scale', Vector2(1.16, 1.16), 0.16)
		level_up_tween.tween_property(profile_level_label, 'scale', Vector2.ONE, 0.3)
		_play_level_up_feedback()


func _play_level_up_feedback() -> void:
	var player := AudioStreamPlayer.new()
	player.stream = preload("res://assets/audio/Soundza_Game_SFX_Pack/jingles_stingers/level_up_chime.mp3")
	player.volume_db = -1.0
	add_child(player)
	player.finished.connect(player.queue_free)
	player.play()
	var character_key: String = ['warrior', 'mage', 'fairy'][selected_class]
	_show_level_up_banner(int(MetaProgression.char_levels.get(character_key, 1)))
	if profile_xp_label == null or not is_instance_valid(profile_xp_label):
		return
	profile_xp_label.text = "* НОВЫЙ УРОВЕНЬ!"
	profile_xp_label.add_theme_color_override("font_color", GOLD)
	await get_tree().create_timer(2.6).timeout
	if is_instance_valid(profile_xp_label):
		_refresh_player_profile()


func _build_level_up_banner() -> void:
	level_up_banner = PanelContainer.new()
	level_up_banner.name = "LevelUpBanner"
	level_up_banner.anchor_left = 0.5
	level_up_banner.anchor_right = 0.5
	level_up_banner.anchor_top = 0.0
	level_up_banner.anchor_bottom = 0.0
	level_up_banner.offset_left = -340.0
	level_up_banner.offset_right = 340.0
	level_up_banner.offset_top = 86.0
	level_up_banner.offset_bottom = 184.0
	level_up_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	level_up_banner.z_index = 70
	level_up_banner.add_theme_stylebox_override(
		"panel",
		_panel_style(Color(1.0, 0.84, 0.44, 1.0), Color(0.035, 0.045, 0.07, 0.97))
	)
	level_up_banner_label = _make_label("", 28, GOLD)
	level_up_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	level_up_banner_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	level_up_banner.add_child(level_up_banner_label)
	level_up_banner.visible = false
	add_child(level_up_banner)


func _show_level_up_banner(character_level: int) -> void:
	if level_up_banner == null or not is_instance_valid(level_up_banner):
		return
	if level_up_banner_tween != null and level_up_banner_tween.is_running():
		level_up_banner_tween.kill()
	level_up_banner_label.text = "НОВЫЙ УРОВЕНЬ!\n%s · %d" % [HERO_NAMES[selected_class], character_level]
	level_up_banner.visible = true
	level_up_banner.modulate.a = 0.0
	level_up_banner.scale = Vector2(0.78, 0.78)
	level_up_banner.pivot_offset = Vector2(340.0, 49.0)
	level_up_banner_tween = create_tween()
	level_up_banner_tween.tween_property(level_up_banner, "modulate:a", 1.0, 0.18)
	level_up_banner_tween.parallel().tween_property(level_up_banner, "scale", Vector2.ONE, 0.38).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	level_up_banner_tween.tween_interval(2.6)
	level_up_banner_tween.tween_property(level_up_banner, "modulate:a", 0.0, 0.35)
	level_up_banner_tween.tween_callback(func() -> void:
		if level_up_banner != null and is_instance_valid(level_up_banner):
			level_up_banner.visible = false
	)


func _on_side_card_pressed(slot: int) -> void:
	selected_class = slot_classes[slot]
	_save_selection()
	_refresh_selection()


func _on_play_pressed() -> void:
	if _account_is_banned():
		_show_moderation_ban(NetworkClient.account_ban_reason)
		return
	if MetaProgression.player_id > 0 and not MetaProgression.profile_loaded:
		_show_info("Загружаем профиль. Попробуйте через секунду.")
		return
	if _should_force_tutorial():
		_start_tutorial()
		return
	_start_network_battle()


func _should_force_tutorial() -> bool:
	if _tutorial_completed() or _tutorial_skipped():
		return false
	# Existing profiles already know the game; only a truly new player gets the
	# mandatory tutorial. Server count wins once loaded, local stats are the
	# fallback while the profile request is in flight.
	return MetaProgression.known_matches() <= 0


func _start_network_battle() -> void:
	if NetworkManager.is_connecting():
		return
	_save_selection()
	get_tree().set_meta("tutorial_mode", false)
	get_tree().set_meta("network_play", true)
	get_tree().set_meta("warmup_pending", false)
	get_tree().set_meta("selected_class", selected_class)
	get_tree().set_meta("selected_team", 0)
	var error := get_tree().change_scene_to_file("res://scenes/LoadingScreen.tscn")
	if error != OK:
		get_tree().set_meta("network_play", false)
		_show_info("Не удалось открыть экран поиска.")


func _on_network_connected() -> void:
	if not is_inside_tree():
		return
	_set_play_status("ПОИСК ИГРЫ...", true)


func _on_network_match_started(room_id: int, _host_id: int, players: Array) -> void:
	if not is_inside_tree():
		return
	get_tree().set_meta("network_play", true)
	get_tree().set_meta("tutorial_mode", false)
	get_tree().set_meta("selected_class", NetworkManager.local_class)
	get_tree().set_meta("selected_team", NetworkManager.assigned_team)
	get_tree().set_meta("network_host", NetworkManager.is_host)
	get_tree().set_meta("network_room_id", room_id)
	get_tree().set_meta("network_match_players", players)
	if play_button != null:
		_set_play_status("МАТЧ НАЙДЕН", true)
	var error := get_tree().change_scene_to_file("res://scenes/Main.tscn")
	if error != OK:
		get_tree().set_meta("network_play", false)
		_reset_network_button()
		_show_info("Не удалось открыть арену.")


func _on_network_failed(reason: String) -> void:
	if not is_inside_tree():
		return
	get_tree().set_meta("network_play", false)
	_reset_network_button()
	_show_info("Не удалось подключиться к серверу: %s" % reason)


func _on_network_disconnected() -> void:
	_reset_network_button()


func _reset_network_button() -> void:
	_set_play_status("ИГРАТЬ", false)


func _set_play_status(text: String, disabled: bool) -> void:
	if play_button == null or not is_instance_valid(play_button):
		return
	play_button.text = text
	play_button.disabled = disabled


func _start_battle() -> void:
	_save_selection()
	if NetworkManager.is_connecting() or NetworkManager.is_server_connected():
		NetworkManager.disconnect_from_server(false)
	get_tree().set_meta("tutorial_mode", false)
	get_tree().set_meta("network_play", false)
	_record_normal_battle_started()
	get_tree().set_meta("warmup_pending", false)
	get_tree().set_meta("selected_class", selected_class)
	var selected_team := randi_range(0, 1)
	get_tree().set_meta("selected_team", selected_team)
	var error := get_tree().change_scene_to_file("res://scenes/LoadingScreen.tscn")
	if error != OK:
		push_error("Не удалось открыть экран загрузки: %s" % error_string(error))


func _start_tutorial() -> void:
	if tutorial_button == null or tutorial_button.disabled:
		return
	if _account_is_banned():
		_show_moderation_ban(NetworkClient.account_ban_reason)
		return
	DeviceProfile.auto_tutorial = false
	_save_selection()
	if NetworkManager.is_connecting() or NetworkManager.is_server_connected():
		NetworkManager.disconnect_from_server(false)
	get_tree().set_meta("selected_class", selected_class)
	get_tree().set_meta("selected_team", 0)
	get_tree().set_meta("tutorial_mode", true)
	get_tree().set_meta("network_play", false)
	# The tutorial now has its own loading screen: it runs WarmupFlow there and
	# switches to Main.tscn only after the warmup, so the first seconds of the
	# lesson never hitch.
	get_tree().set_meta("warmup_pending", true)
	get_tree().set_meta("battle_prewarmed", false)
	var error := get_tree().change_scene_to_file("res://scenes/LoadingScreen.tscn")
	if error != OK:
		push_error("Не удалось запустить обучение: %s" % error_string(error))


func _tutorial_battles_used() -> int:
	return MetaProgression.tutorial_battles_used


func _tutorial_completed() -> bool:
	return MetaProgression.tutorial_completed


func _tutorial_skipped() -> bool:
	return MetaProgression.tutorial_skipped


func _record_normal_battle_started() -> void:
	MetaProgression.tutorial_battles_used += 1
	MetaProgression.save_progress()
	_refresh_tutorial_button()


func _refresh_tutorial_button() -> void:
	if tutorial_button == null:
		return
	tutorial_button.text = "ОБУЧЕНИЕ"
	tutorial_button.disabled = false


func _make_action_button(text: String, primary: bool) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(190, 54)
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_override("font", font)
	button.add_theme_font_size_override("font_size", _fs(20))
	button.add_theme_color_override("font_color", GOLD if primary else PALE)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_stylebox_override("normal", _action_style(primary, false))
	button.add_theme_stylebox_override("hover", _action_style(primary, true))
	button.add_theme_stylebox_override("pressed", _action_style(primary, true))
	return button


func _action_style(primary: bool, hovered: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.18, 0.14, 0.08, 0.94) if primary else Color(0.07, 0.09, 0.13, 0.93)
	style.border_color = GOLD if primary else Color(0.46, 0.54, 0.69, 0.82)
	if hovered:
		style.bg_color = Color(0.27, 0.21, 0.11, 1.0) if primary else Color(0.12, 0.16, 0.22, 1.0)
		style.border_color = Color(1.0, 0.88, 0.58) if primary else Color(0.76, 0.84, 0.98)
	style.set_border_width_all(1)
	style.set_corner_radius_all(9)
	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	return style


## Borderless variant of the secondary button plate (26.11.2026): the dark
## background and the hover brightening stay, the 1 px outline goes away.
func _action_style_borderless(hovered: bool) -> StyleBoxFlat:
	var style := _action_style(false, hovered)
	style.set_border_width_all(0)
	return style


## Borderless plate for panels, cards and the avatar: keeps fill, radius and
## content margins, drops the outline so the art is the only thing framed.
func _panel_style_borderless(fill_color: Color) -> StyleBoxFlat:
	var style := _panel_style(Color(0.0, 0.0, 0.0, 0.0), fill_color)
	style.set_border_width_all(0)
	return style


func _play_button_style(hovered: bool, disabled: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	if disabled:
		style.bg_color = Color(0.55, 0.45, 0.2, 0.85)
		style.border_color = Color(0.76, 0.65, 0.35, 0.9)
	else:
		style.bg_color = Color(1.0, 0.8, 0.22) if not hovered else Color(1.0, 0.9, 0.42)
		style.border_color = Color(1.0, 0.94, 0.62)
	style.set_border_width_all(2)
	style.set_corner_radius_all(12)
	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	return style


func _card_style(is_center: bool, hovered: bool, frame_color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.045, 0.06, 0.09, 0.95) if is_center else Color(0.035, 0.045, 0.07, 0.85)
	if hovered and not is_center:
		style.bg_color = Color(0.075, 0.09, 0.13, 0.97)
	style.border_color = Color(frame_color.r, frame_color.g, frame_color.b, 1.0 if is_center else 0.5)
	if hovered and not is_center:
		style.border_color = frame_color
	style.set_border_width_all(0)
	style.set_corner_radius_all(16 if is_center else 12)
	style.content_margin_left = 0.0
	style.content_margin_right = 0.0
	style.content_margin_top = 0.0
	style.content_margin_bottom = 0.0
	return style


func _card_frame_style(frame_color: Color, is_center: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	style.border_color = frame_color
	style.set_border_width_all(2)
	style.set_corner_radius_all(16 if is_center else 12)
	style.content_margin_left = 0.0
	style.content_margin_right = 0.0
	style.content_margin_top = 0.0
	style.content_margin_bottom = 0.0
	return style


func _card_footer_style(frame_color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.02, 0.028, 0.05, 0.96)
	style.border_color = Color(frame_color.r, frame_color.g, frame_color.b, 0.9)
	style.border_width_top = 2
	style.set_corner_radius_all(10)
	style.content_margin_left = 6.0
	style.content_margin_right = 6.0
	style.content_margin_top = 2.0
	style.content_margin_bottom = 2.0
	return style


func _panel_style(border_color: Color, fill_color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill_color
	style.border_color = border_color
	style.set_border_width_all(1)
	style.set_corner_radius_all(10)
	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 10.0
	style.content_margin_bottom = 10.0
	return style


func _shard_icon(icon_size: int) -> TextureRect:
	var icon := TextureRect.new()
	icon.texture = SHARD_ICON
	icon.custom_minimum_size = Vector2(icon_size * 0.7, icon_size)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return icon


## Рамка всей карточки профиля: как у кнопки магазина, но 2 px и радиус 12.
func _profile_card_style(hovered: bool) -> StyleBoxFlat:
	var style := _action_style(false, hovered)
	style.set_border_width_all(2)
	style.set_corner_radius_all(12)
	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	return style


func _make_label(text: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", _fs(size))
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.7))
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 2)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _fs(size: int) -> int:
	if DeviceProfile.mobile_ui:
		return maxi(size, 18)
	return size
