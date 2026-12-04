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
## Class names for the subtitle under a skin card («Скин Света · Лучник» uses
## the class, while HERO_NAMES keeps the base character's own name).
const HERO_CLASS_NAMES := ["Воин", "Маг", "Лучник"]
## Header above the 3D showcase: always the class, never the skin. Caps lock so
## it reads as a category, not as the hero's name.
const HERO_CLASS_TITLES := ["ВОИН", "МАГ", "СТРЕЛОК"]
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
# Showcase backdrop: a deep blue night instead of a black plate. The two flat
# stops are drawn as 2D layers behind the transparent 3D viewport.
const PREVIEW_BG_TOP := Color("16233a")
const PREVIEW_BG_MID := Color("0b1422")
const PREVIEW_BG_BOTTOM := Color("05080f")
const RARITY_COLORS := {
	"Обычное": Color(0.62, 0.68, 0.78),
	"Редкое": Color(1.0, 0.55, 0.4),
	"Легендарное": Color(1.0, 0.82, 0.42),
	"Небесное": Color(0.55, 0.85, 1.0),
	"Скин": Color(0.8, 0.55, 1.0),
}
# Card meta line is one short word: the long rarity would ellipsize on 844x390.
const SHORT_RARITY := {
	"Обычное": "Обычное",
	"Редкое": "Редкое",
	"Легендарное": "Легенда",
	"Небесное": "Небесное",
	"Скин": "Скин",
}
# Full names that do not fit a 2-column inventory card; the tooltip keeps the
# original. Skins already ship their own short_name in SkinCatalog.
const SHORT_ITEM_NAMES := {
	"Клинок Небесного Осколка": "Клинок",
	"Топор Небесного Осколка": "Топор",
	"Тяжёлый арбалет": "Арбалет",
	"Двуручное оружие": "Двуручный",
	"Посох волшебника": "Посох",
	"Кристальный посох": "Кристалл",
}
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
# The standard mage now holds the rig's built-in 1H_Wand, so its card uses the
# wand art instead of the retired wooden staff render.
const GEAR_WOODEN_STAFF_ICON: Texture2D = preload("res://ui/icons/gear_wand.png")
## Weapon card art ships as a 512x512 render with the model somewhere in the
## middle, and a thin staff (the retired ids 6/11) was rendered almost edge-on:
## 31x450 px of dark wood. Fitted into the 72x86 wardrobe thumb that is a ~5 px
## line on a #04060a plate — the card read as an empty square ("у оружия нет
## иконки"). Card art goes through `_weapon_card_icon()`: when the catalogue
## icon is that thin it renders the weapon model itself at 3/4 and caches it, so
## every class has a readable thumb. The class base weapons are rig meshes with
## hand-drawn art (gear_1h_sword / gear_wand / gear_1h_crossbow), already legible.
const WEAPON_ICON_MIN_THUMB_WIDTH := 9.0
const WEAPON_ICON_MIN_THUMB_HEIGHT := 86.0
const WEAPON_ICON_RENDER_SIZE := 256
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
var card_class_labels: Array[Label] = []
var card_footers: Array[Panel] = []
var card_footer_heights: Array[float] = []
var card_portrait_materials: Array[ShaderMaterial] = []
var cards: Array[Control] = []
var avatar: TextureRect
var profile_avatar_frame: PanelContainer
var profile_name_label: Label
var profile_name_holder: Control
var profile_level_label: Label
var profile_xp_label: Label
var profile_xp_row: Control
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
var info_message_scroll: ScrollContainer
var info_ok_button: Button
var shard_amount_label: Label
var play_button: Button
var profile_button: Button
var _profile_fonts: Dictionary = {}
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
var shop_last_card_size := Vector2.ZERO
var _shop_refresh_queued := false
var nickname_line_edit: LineEdit
var menu_shard_label: Label
var menu_balance_gutter: Control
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
## Side of the showcase stand. The wardrobe previews one battle side at a time:
## a click on another hero/side only moves the stand, a second click equips.
var preview_side := SkinCatalog.SIDE_LIGHT
## Side the lobby showcase (the centre hero card, avatar, profile line) shows.
## "" keeps the old behaviour: the look the player equipped last. The wardrobe
## hands its stand's side over when it closes, so the lobby card matches it.
var lobby_side := ""
var preview_weapon_signature := ""
var preview_skin_signature := ""
var preview_render_generation := 0
var preview_stage: Control
var preview_refit_queued := false
var preview_round_material: ShaderMaterial
var preview_name_label: Label
var preview_rarity_label: Label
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
var default_skin_name: Label
var default_skin_meta: Label
var default_skin_status: Label
var default_skin_button: Button
var default_weapon_card: PanelContainer
var default_weapon_icon: TextureRect
var default_weapon_name_label: Label
var default_weapon_status: Label
var default_weapon_button: Button
var skins_inventory_grid: GridContainer
var weapons_inventory_grid: GridContainer
# Weapon card art resolved at runtime (see `_weapon_card_icon`). Keyed by
# "<item id>:<class>" so the class-specific "Стандарт" thumb cannot collide with
# a catalogue id; the pending set keeps one render per key alive.
var weapon_icon_cache: Dictionary = {}
var weapon_icon_pending: Dictionary = {}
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
var moderation_ban_reason_scroll: ScrollContainer
var moderation_warning_overlay: ColorRect
var moderation_warning_reason_label: Label
var moderation_warning_reason_scroll: ScrollContainer
var moderation_warning_ok_button: Button


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		# Re-layout is a one-off burst of work; never stack a warm draw on it.
		WarmScheduler.pause(0.8)
		call_deferred("_layout_lobby_layout")


func _exit_tree() -> void:
	WarmScheduler.leave_scene(self)


func _enter_warm_scheduler() -> void:
	if not is_inside_tree():
		return
	WarmScheduler.enter_scene(self, "lobby", _warm_scheduler_calm)


## The lobby is "calm" when no overlay that owns input is on screen. Warming
## behind the welcome card or an open shop/inventory would fight the UI for the
## frame, which is exactly what the scheduler's calm gate exists to avoid.
func _warm_scheduler_calm() -> bool:
	return _warm_scheduler_blocker().is_empty()


func _warm_scheduler_blocker() -> String:
	var overlays := {
		"welcome": welcome_overlay,
		"shop": shard_shop_overlay,
		"topup": topup_panel,
		"rules": rules_panel,
		"settings": settings_panel,
		"inventory": player_menu_overlay,
		"quests": daily_quests_overlay,
		"nickname": nickname_popup_overlay,
		"report": report_overlay,
		"rename": rename_confirm_overlay,
		"info": info_overlay,
		"auth": vk_auth_overlay,
	}
	for key in overlays.keys():
		var overlay: Variant = overlays[key]
		if overlay != null and is_instance_valid(overlay) and (overlay as CanvasItem).visible:
			return String(key)
	return ""


func _ready() -> void:
	randomize()
	font = UI_FONT
	if MetaProgression.player_nickname.is_empty():
		MetaProgression.player_nickname = _load_player_nickname()
	selected_class = _load_selection()
	lobby_side = _load_selected_side()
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
	if not NetworkManager.match_resume_failed.is_connected(_on_match_resume_failed):
		NetworkManager.match_resume_failed.connect(_on_match_resume_failed)
	if not AppFocus.focus_changed.is_connected(_on_app_focus_changed):
		AppFocus.focus_changed.connect(_on_app_focus_changed)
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
			elif _is_pikabu_platform():
				# Pikabu identity is signed by the page and applied by
				# MetaProgression through the bridge event. Registering a guest
				# here only creates "Игрок NNNN" that the platform profile then
				# has to replace (after an account reset this is exactly the
				# wrong nickname the player sees). Wait for the bridge.
				_show_pikabu_auth_waiting()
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
	# First web entry: one loader bar. The HTML splash with its progress bar
	# stays on top of the canvas until this scene has drawn a frame (see
	# tools/web_export.py, TS_BOOT_SINGLE_BAR).
	_notify_web_lobby_ready.call_deferred()
	# Progressive battle warm: starts after the lobby's first own frame, so the
	# warm never owns the frame that shows the lobby. It survives scene changes
	# (autoload), so the tutorial and the match search continue where it stopped.
	call_deferred("_enter_warm_scheduler")
	if DeviceProfile.edit_mode and DeviceProfile.auto_battle:
		_editor_start_battle()
	elif DeviceProfile.edit_mode and DeviceProfile.edit_screen == "inventory":
		_editor_open_inventory()
	elif DeviceProfile.edit_mode and DeviceProfile.edit_screen == "shop":
		_editor_open_shop()


## Tells the HTML loader that the lobby's first frame is on screen. The splash
## overlay with the single progress bar fades out only now, so the player never
## sees the engine boot splash (a second loader) or a bare canvas while the
## engine initializes. No-op outside the web build.
func _notify_web_lobby_ready() -> void:
	if not OS.has_feature("web") or not Engine.has_singleton("JavaScriptBridge"):
		return
	# One process frame for the deferred layout and the first draw of the scene,
	# then the end of that frame's draw.
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	JavaScriptBridge.eval("window.__tsGameReady && window.__tsGameReady()", true)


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
	config.set_value("profile", "selected_side", lobby_side)
	var error := config.save(SAVE_PATH)
	if error != OK:
		push_error("Не удалось сохранить выбор героя: %s" % error_string(error))
	get_tree().set_meta("selected_class", selected_class)


## Side the lobby showcase was left on ("" = never chosen, follow last equipped).
func _load_selected_side() -> String:
	var config := ConfigFile.new()
	if config.load(SAVE_PATH) != OK:
		return ""
	var side := String(config.get_value("profile", "selected_side", ""))
	if side != SkinCatalog.SIDE_LIGHT and side != SkinCatalog.SIDE_DARK:
		return ""
	return side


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
		# Task 20 asked for the logo to sit over «ИГРАТЬ» on the phone as well
		# as on the desktop. The phone case is the baked 844x390 rect
		# (ui_layout.json, x 46.5 = the play button's centre) - see there.
		# On the desktop the button is the bottom-left column (28..328) and the
		# header row above it belongs to the profile card (28..388, 18..134):
		# centred on the button (x 178) the 316.8 px wide logo lies on the card
		# (-308 x -116 px overlap), and moving it down below the card pushes
		# the hero row (its top is logo.bottom + 18, _layout_hero_cards) from
		# 504 to 368 px. So the desktop logo stays the centred screen header;
		# ProfileCardProbe prints the measured deviation as LOGO_CENTER.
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
	# One source of truth for the profile card metrics: the card must fit
	# nick -> level -> bar -> XP from top to bottom at every scale (30.11.2026).
	var mobile := DeviceProfile.mobile_ui
	# Phone text was one step small on the owner's 1168x540 canvas: the nick,
	# the class/level line and the XP caption go up (task 18), and the card
	# keeps 78 design px (ui_layout.json) because the four rows still fit with
	# slack once _profile_font() pins the line boxes to Philosopher.
	var nick_font_size := 22 if mobile else 24
	var level_font_size := 18 if mobile else 17
	var xp_font_size := 15
	var bar_height := 7.0 if mobile else 12.0
	profile_button = Button.new()
	profile_button.name = "PlayerProfile"
	if mobile:
		profile_button.anchor_left = 0.02
		profile_button.anchor_top = 0.025
		profile_button.anchor_right = 0.265
		profile_button.anchor_bottom = 0.16
	else:
		# Desktop layout (approved mock): fixed card under the logo, 360x116.
		profile_button.anchor_left = 0.0
		profile_button.anchor_top = 0.0
		profile_button.anchor_right = 0.0
		profile_button.anchor_bottom = 0.0
		profile_button.offset_left = 28.0
		profile_button.offset_top = 18.0
		profile_button.offset_right = 388.0
		profile_button.offset_bottom = 134.0
	profile_button.focus_mode = Control.FOCUS_NONE
	profile_button.tooltip_text = "Игрок"
	profile_button.add_theme_stylebox_override("normal", _profile_card_style(false))
	profile_button.add_theme_stylebox_override("hover", _profile_card_style(true))
	profile_button.add_theme_stylebox_override("pressed", _profile_card_style(true))
	profile_button.add_theme_stylebox_override("disabled", _profile_card_style(false))
	profile_button.pressed.connect(_open_player_menu)
	add_child(profile_button)
	# The card resizes on rotate/window resize: refit the nick line box.
	profile_button.resized.connect(_fit_profile_name_holder)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 8 if mobile else 12)
	margin.add_theme_constant_override("margin_right", 8 if mobile else 12)
	margin.add_theme_constant_override("margin_top", 6 if mobile else 8)
	margin.add_theme_constant_override("margin_bottom", 6 if mobile else 8)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	profile_button.add_child(margin)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8 if mobile else 13)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(row)

	# Portrait frame: the 2D skin card (SkinCatalog.card) is 384x512 portrait
	# art, so the frame keeps the card ratio instead of cropping it into a
	# square. The frame keeps the plate and rounded corners but no outline
	# (26.11.2026 request).
	profile_avatar_frame = PanelContainer.new()
	profile_avatar_frame.name = "AvatarFrame"
	profile_avatar_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Portrait ratio (384x512 = 3:4) at a size the row can afford: the frame
	# stays shorter than the text stack, so it never grows the card.
	profile_avatar_frame.custom_minimum_size = (
		Vector2(48, 64) if mobile else Vector2(66, 88)
	)
	profile_avatar_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var avatar_frame_style := _panel_style_borderless(Color(0.08, 0.1, 0.15))
	# Task 19: the portrait fills the frame edge to edge, no mat, no letterbox.
	# The rounded corners come from the mask shader on the image itself
	# (card_portrait.gdshader discards outside the corner radius), so the art
	# is clipped to the frame's rounded shape instead of being inset by it.
	avatar_frame_style.set_corner_radius_all(10)
	avatar_frame_style.content_margin_left = 0.0
	avatar_frame_style.content_margin_right = 0.0
	avatar_frame_style.content_margin_top = 0.0
	avatar_frame_style.content_margin_bottom = 0.0
	profile_avatar_frame.add_theme_stylebox_override("panel", avatar_frame_style)
	row.add_child(profile_avatar_frame)
	var avatar_stack := Control.new()
	avatar_stack.name = "AvatarStack"
	avatar_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	profile_avatar_frame.add_child(avatar_stack)
	avatar = TextureRect.new()
	avatar.name = "PlayerAvatar"
	avatar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	avatar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	avatar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	avatar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var avatar_mask := ShaderMaterial.new()
	avatar_mask.shader = load("res://shaders/card_portrait.gdshader") as Shader
	avatar_mask.set_shader_parameter(
		"rect_size", profile_avatar_frame.custom_minimum_size
	)
	avatar_mask.set_shader_parameter("corner_px", 10.0)
	avatar.material = avatar_mask
	avatar.resized.connect(_update_profile_avatar_mask)
	avatar_stack.add_child(avatar)

	var info := VBoxContainer.new()
	info.name = "ProfileInfo"
	info.add_theme_constant_override("separation", 2 if mobile else 1)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# The four rows sit centred against the portrait: the card is taller than the
	# text stack, and top-packing left a visible empty band at the bottom.
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(info)
	# A 32-character platform nick used to widen the label and push the card
	# layout. The label lives in a clipping holder, so its minimum size cannot
	# grow the profile card; it trims with an ellipsis and keeps the full nick
	# in the tooltip.
	# Holder height is derived from the real font line box (+2 px), never from
	# a hardcoded number, so the nick cannot be cut at the top or bottom.
	profile_name_holder = Control.new()
	profile_name_holder.name = "ProfileNameHolder"
	profile_name_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	profile_name_holder.clip_contents = true
	profile_name_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(profile_name_holder)
	profile_name_label = _profile_label("Игрок", nick_font_size, PALE)
	profile_name_label.name = "ProfileName"
	profile_name_label.add_theme_font_size_override("font_size", nick_font_size)
	profile_name_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	profile_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	profile_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	profile_name_label.clip_text = true
	profile_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	profile_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	profile_name_holder.add_child(profile_name_label)
	_fit_profile_name_holder()
	profile_name_holder.resized.connect(_fit_profile_name_holder)
	profile_level_label = _profile_label("Уровень 1", level_font_size, Color(0.7, 0.75, 0.84))
	profile_level_label.name = "ProfileLevel"
	profile_level_label.add_theme_font_size_override("font_size", level_font_size)
	profile_level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	info.add_child(profile_level_label)
	experience_bar = ProgressBar.new()
	experience_bar.name = "ExperienceBar"
	experience_bar.custom_minimum_size = Vector2(0, bar_height)
	experience_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	experience_bar.min_value = 0
	experience_bar.max_value = 1000
	experience_bar.value = 0
	experience_bar.show_percentage = false
	var experience_bg := StyleBoxFlat.new()
	experience_bg.bg_color = Color(0.08, 0.09, 0.13)
	experience_bg.set_corner_radius_all(int(bar_height * 0.45))
	experience_bg.set_border_width_all(1)
	experience_bg.border_color = Color(0.62, 0.72, 0.9, 0.85)
	var experience_fill := StyleBoxFlat.new()
	experience_fill.bg_color = Color(0.46, 0.74, 1.0)
	experience_fill.set_corner_radius_all(maxi(2, int(bar_height * 0.45) - 1))
	experience_bar.add_theme_stylebox_override("background", experience_bg)
	experience_bar.add_theme_stylebox_override("fill", experience_fill)
	info.add_child(experience_bar)

	# XP caption lives UNDER the bar on every platform: "До уровня: N XP".
	profile_xp_row = HBoxContainer.new()
	profile_xp_row.name = "ProfileXpRow"
	profile_xp_row.add_theme_constant_override("separation", 4)
	profile_xp_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	profile_xp_row.visible = true
	profile_xp_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(profile_xp_row)
	profile_xp_label = _profile_label("", xp_font_size, Color(0.62, 0.7, 0.82))
	profile_xp_label.name = "ProfileXp"
	profile_xp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	profile_xp_label.add_theme_font_size_override("font_size", xp_font_size)
	profile_xp_label.clip_text = false
	profile_xp_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	profile_xp_row.add_child(profile_xp_label)
	profile_xp_row.add_child(_shard_icon(12 if mobile else 14))


## A profile-card label: Philosopher at an exact px size, with the line box
## pinned back to Philosopher's own metrics (see _profile_font).
func _profile_label(text: String, font_size: int, color: Color) -> Label:
	var label := _make_label(text, font_size, color)
	label.add_theme_font_override("font", _profile_font(font_size))
	label.add_theme_font_size_override("font_size", font_size)
	return label


## Philosopher carries a symbol fallback chain (UiFonts) whose line box is much
## taller than Philosopher's own: NotoSansSymbols2 reports 1.75x at the same
## size, so a 21 px nick got a 37 px line box and the card rows did not fit.
## This keeps the fallbacks for glyph coverage but pins ascent/descent to the
## plain Philosopher file, so the card rows are exactly as tall as the text.
func _profile_font(font_size: int) -> Font:
	if _profile_fonts.has(font_size):
		return _profile_fonts[font_size]
	if font == null:
		return null
	var variation := FontVariation.new()
	variation.base_font = font
	var plain := ResourceLoader.load(
		"res://assets/fonts/Philosopher-Regular.ttf", "FontFile",
		ResourceLoader.CACHE_MODE_IGNORE
	) as FontFile
	if plain != null:
		variation.spacing_top = -maxi(
			0, int(roundf(font.get_ascent(font_size) - plain.get_ascent(font_size)))
		)
		variation.spacing_bottom = -maxi(
			0, int(roundf(font.get_descent(font_size) - plain.get_descent(font_size)))
		)
	_profile_fonts[font_size] = variation
	return variation


## Keeps the nick line box exactly as tall as the rendered font line (+2 px).## Called after the label exists and on every card resize (rotate, window
## resize), so a mobile 21 px nick is never cut top or bottom.
func _fit_profile_name_holder() -> void:
	if profile_name_holder == null or profile_name_label == null:
		return
	if not is_instance_valid(profile_name_holder) or not is_instance_valid(profile_name_label):
		return
	var name_font := profile_name_label.get_theme_font("font")
	if name_font == null:
		name_font = font
	if name_font == null:
		return
	var name_size := profile_name_label.get_theme_font_size("font_size")
	var target := name_font.get_height(name_size) + 2.0
	if absf(profile_name_holder.custom_minimum_size.y - target) > 0.5:
		profile_name_holder.custom_minimum_size = Vector2(
			profile_name_holder.custom_minimum_size.x, target
		)


## Keeps the avatar's rounded-corner mask in sync with the real frame size:
## the shader clips in pixel space, so a stale rect_size showed square corners
## (or ate the art) after a rotate or a resize.
func _update_profile_avatar_mask() -> void:
	if avatar == null or not is_instance_valid(avatar):
		return
	var material := avatar.material as ShaderMaterial
	if material == null:
		return
	var avatar_size := avatar.get_rect().size
	if avatar_size.x < 1.0 or avatar_size.y < 1.0:
		return
	material.set_shader_parameter("rect_size", avatar_size)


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
	_layout_settings_button()
	_layout_hero_cards()


## Вариант 1: левая колонка, левый край 28, блок 300.
## PLAY 300x56, ОБУЧЕНИЕ 300x44 (зазор 10), ниже ПРАВИЛА 246x44 (левый
## край 28 — та же колонка, что ИГРАТЬ/ОБУЧЕНИЕ) + справа от них шестерёнка
## 44x44 (зазор 10). Низ ряда = H-24, блок прижат к нижнему краю.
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
	var rules_w := block_w - side_h - gap
	if rules_button != null and is_instance_valid(rules_button):
		rules_button.anchor_left = 0.0
		rules_button.anchor_right = 0.0
		rules_button.anchor_top = 0.0
		rules_button.anchor_bottom = 0.0
		rules_button.offset_left = left
		rules_button.offset_right = left + rules_w
		rules_button.offset_top = side_top
		rules_button.offset_bottom = side_top + side_h
		rules_button.custom_minimum_size = Vector2(rules_w, side_h)
	if settings_button != null and is_instance_valid(settings_button):
		# Тот же ряд, что и «ПРАВИЛА»: справа от них, зазор 10, внутри блока 300.
		settings_button.anchor_left = 0.0
		settings_button.anchor_right = 0.0
		settings_button.anchor_top = 0.0
		settings_button.anchor_bottom = 0.0
		settings_button.offset_left = left + rules_w + gap
		settings_button.offset_right = left + block_w
		settings_button.offset_top = side_top
		settings_button.offset_bottom = side_top + side_h
		settings_button.custom_minimum_size = Vector2(side_h, side_h)
		var gear_icon := settings_button.get_node_or_null("GearIcon") as Control
		if gear_icon != null:
			gear_icon.offset_left = 10.0
			gear_icon.offset_top = 10.0
			gear_icon.offset_right = -10.0
			gear_icon.offset_bottom = -10.0


## Шестерёнка настроек сидит справа от «ПРАВИЛ»: зазор 10 px, по центру их
## высоты. Если справа места не хватает — прижимается к правому краю с
## отступом 8 px и не вылезает за вьюпорт. Место в левой колонке (низ)
## остаётся только на случай, когда «ПРАВИЛ» нет или они скрыты. Размер
## кнопки не меняется, мобильный макет из ui_layout.json не переопределяется.
func _layout_settings_button() -> void:
	if settings_button == null or not is_instance_valid(settings_button):
		return
	if DeviceProfile.mobile_ui:
		return
	var viewport := get_viewport_rect().size
	if viewport.x <= 0.0 or viewport.y <= 0.0:
		return
	var gap := 10.0
	var edge := 8.0
	var side := settings_button.custom_minimum_size.x
	if side <= 0.0:
		side = 44.0
	var left := 28.0
	var center_y := viewport.y - 24.0 - side * 0.5
	var has_rules := rules_button != null and is_instance_valid(rules_button) \
			and rules_button.is_visible_in_tree()
	if has_rules:
		# Anchors/offsets читаем напрямую: после _layout_action_buttons()
		# get_global_rect() обновится только к следующему кадру.
		var parent_size := rules_button.get_parent_area_size()
		var rules_left := rules_button.offset_left \
				+ rules_button.anchor_left * parent_size.x
		var rules_right := rules_button.offset_right \
				+ rules_button.anchor_right * parent_size.x
		var rules_top := rules_button.offset_top \
				+ rules_button.anchor_top * parent_size.y
		var rules_bottom := rules_button.offset_bottom \
				+ rules_button.anchor_bottom * parent_size.y
		if rules_right > rules_left:
			left = rules_right + gap
			center_y = (rules_top + rules_bottom) * 0.5
	if left + side > viewport.x - edge:
		left = viewport.x - edge - side
	left = maxf(left, edge)
	center_y = clampf(center_y, edge + side * 0.5, viewport.y - edge - side * 0.5)
	settings_button.anchor_left = 0.0
	settings_button.anchor_top = 0.0
	settings_button.anchor_right = 0.0
	settings_button.anchor_bottom = 0.0
	settings_button.offset_left = left
	settings_button.offset_right = left + side
	settings_button.offset_top = center_y - side * 0.5
	settings_button.offset_bottom = center_y + side * 0.5
	var gear_icon := settings_button.get_node_or_null("GearIcon") as Control
	if gear_icon != null:
		gear_icon.offset_left = 10.0
		gear_icon.offset_top = 10.0
		gear_icon.offset_right = -10.0
		gear_icon.offset_bottom = -10.0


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
				if index < card_footer_heights.size():
					footer_h = card_footer_heights[index]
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
	# The panel must fit two lines of text: the fallback font chain makes each
	# line ~1.5x its font size, so 0.14 of a 540 px canvas clipped «Магазин».
	button.anchor_bottom = 0.175 if DeviceProfile.mobile_ui else 0.14
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_stylebox_override("normal", _action_style(false, false))
	button.add_theme_stylebox_override("hover", _action_style(false, true))
	button.add_theme_stylebox_override("pressed", _action_style(false, true))
	button.pressed.connect(_open_shard_shop)
	add_child(button)

	# Two centred lines inside a 57 px plate (lobby.shard_shop in
	# ui_layout.json). Philosopher's symbol fallback chain reports a 1.75x line
	# box (22 px -> 38 px), so a plain _make_label would need 65 px for the pair
	# and clip «Магазин»; _profile_label keeps the same glyphs but pins the line
	# box to Philosopher's own metrics.
	var content := VBoxContainer.new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_theme_constant_override("separation", 1)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(content)
	var balance_row := HBoxContainer.new()
	balance_row.alignment = BoxContainer.ALIGNMENT_CENTER
	balance_row.add_theme_constant_override("separation", 6)
	shard_amount_label = _profile_label(str(MetaProgression.sky_shards), 22, Color(0.43, 0.84, 1.0))
	balance_row.add_child(shard_amount_label)
	balance_row.add_child(_shard_icon(22 if DeviceProfile.mobile_ui else 24))
	content.add_child(balance_row)
	content.add_child(_profile_label("Магазин", 15, Color(0.72, 0.77, 0.86)))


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
		# A 1440x734 desktop has the height for 3:4 art at ~310 px wide; give
		# the shop the vertical room instead of a small plate in the middle.
		shop_panel.anchor_left = 0.06
		shop_panel.anchor_top = 0.03
		shop_panel.anchor_right = 0.94
		shop_panel.anchor_bottom = 0.97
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

	# Заголовок «МАГАЗИН» стоит ровно по центру панели по горизонтали.
	# Строка — [пустая ячейка][заголовок][правая группа]. Ячейка слева
	# повторяет ширину правой группы (баланс + «КУПИТЬ ОСКОЛКИ» + крестик),
	# а заголовок растягивается между ними, поэтому его центр = центр строки
	# = центр панели. Ширина ячейки подтягивается по факту, чтобы заголовок
	# не съезжал при смене числа осколков.
	var header := HBoxContainer.new()
	header.name = "ShopHeader"
	header.add_theme_constant_override("separation", 8)
	layout.add_child(header)
	var header_spacer := Control.new()
	header_spacer.name = "ShopHeaderSpacer"
	header_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(header_spacer)
	var title := _make_label("МАГАЗИН", 22 if mobile else 28, GOLD)
	title.name = "ShopTitle"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.add_child(title)
	var header_right := HBoxContainer.new()
	header_right.name = "ShopHeaderRight"
	header_right.alignment = BoxContainer.ALIGNMENT_END
	header_right.add_theme_constant_override("separation", 8)
	header.add_child(header_right)
	var balance_row := HBoxContainer.new()
	balance_row.alignment = BoxContainer.ALIGNMENT_CENTER
	balance_row.add_theme_constant_override("separation", 6)
	shop_balance_label = _make_label(str(MetaProgression.sky_shards), 20 if mobile else 24, Color(0.43, 0.84, 1.0))
	balance_row.add_child(shop_balance_label)
	balance_row.add_child(_shard_icon(20 if mobile else 26))
	header_right.add_child(balance_row)
	shop_balance_row = balance_row
	var topup_button := _make_action_button("КУПИТЬ ОСКОЛКИ", true)
	topup_button.name = "TopupButton"
	# 200 px (было 230) — запас по ширине, чтобы центрированный заголовок
	# помещался в строку на 1168x540 вместе с балансом и крестиком.
	topup_button.custom_minimum_size = Vector2(170, 38) if mobile else Vector2(200, 46)
	topup_button.add_theme_font_size_override("font_size", _fs(13) if mobile else _fs(16))
	topup_button.pressed.connect(_open_topup_panel)
	header_right.add_child(topup_button)
	shop_topup_button = topup_button
	var close_button := _make_action_button("×", false)
	close_button.custom_minimum_size = Vector2(38, 38) if mobile else Vector2(46, 46)
	close_button.add_theme_font_size_override("font_size", _fs(20) if mobile else _fs(24))
	close_button.pressed.connect(_close_shard_shop)
	header_right.add_child(close_button)
	shop_close_button = close_button
	var sync_header_spacer := func() -> void:
		header_spacer.custom_minimum_size.x = header_right.get_combined_minimum_size().x
	sync_header_spacer.call()
	header_right.resized.connect(sync_header_spacer)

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
		# A hero tab with nothing to sell (the mage has no skins and weapons are
		# no longer sold) is hidden instead of opening an empty shop.
		tab_button.visible = _shop_tab_has_items(i)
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
	shop_cards_row.alignment = BoxContainer.ALIGNMENT_CENTER
	shop_cards_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shop_cards_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	shop_cards_row.add_theme_constant_override("separation", 6 if mobile else 10)
	cards_area.add_child(shop_cards_row)
	shop_cards_row.resized.connect(_on_shop_cards_resized)
	var right_button := _make_action_button("›", false)
	right_button.custom_minimum_size = Vector2(28, 28) if mobile else Vector2(34, 34)
	right_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	right_button.add_theme_font_size_override("font_size", _fs(18) if mobile else _fs(20))
	right_button.pressed.connect(_change_shop_page.bind(1))
	cards_area.add_child(right_button)

	shop_page_label = _make_label("1 / 1", 12 if mobile else 14, Color(0.62, 0.68, 0.78))
	layout.add_child(shop_page_label)
	shop_hint_label = _make_label("Скины надеваются в инвентаре", 11 if mobile else 15, Color(0.6, 0.66, 0.76))
	# The big cards need the row: the hint repeated what the inventory shows.
	shop_hint_label.visible = false
	layout.add_child(shop_hint_label)

	_build_topup_panel()
	# Keep the buy-shards entry point visible as a placeholder until payments are live.
	shop_topup_button.visible = true
	_refresh_shop()


func _shop_items_for(hero_index: int) -> Array:
	var hero_class := int(SHOP_HERO_TABS[hero_index]["class"])
	var shop_skin := _shop_skin_id_for_class(hero_class)
	var items: Array = []
	# Weapons and shields are back in the shop, so the lobby reads the catalogue
	# records as-is (name / price / kind / owner / icon). A record without a kind
	# is a plain weapon; a shield carries "shield" in its kind. Only the gear the
	# tab's body can actually wear is offered: no crossbow for the Ranger.
	for weapon_id in WeaponCatalog.item_ids_for_class_and_skin(hero_class, shop_skin):
		var item := WeaponCatalog.get_item(weapon_id)
		var card_art := String(item.get("card", ""))
		var icon: Texture2D = _weapon_card_icon(weapon_id)
		if icon == null and not card_art.is_empty():
			icon = load(card_art) as Texture2D
		if icon == null and item.has("icon") and not String(item["icon"]).is_empty():
			icon = load(String(item["icon"])) as Texture2D
		items.append({
			"type": "weapon",
			# The merged gear catalogue is the only source of ids: kind, owner,
			# title, icon and unlock id are read from the record, never guessed.
			"kind": String(item.get("kind", item.get("category", "weapon"))),
			"id": weapon_id,
			"unlock_id": int(item.get("unlock_id", weapon_id)),
			"name": String(item.get("name", "")),
			"price": int(item.get("price", 0)),
			"icon": icon,
			"card": card_art,
			"label": String(item.get("label", "")),
			"title": String(item.get("shop_title", item.get("title", ""))),
			"side": String(item.get("side", "")),
			"class": hero_class,
			"rarity": String(item.get("rarity", "Оружие")),
			# Card label approved by the owner: «Оружие · Воин Света»,
			# «Щит · Воин Тьмы», ...
			"kind_label": String(item.get("owner", "")),
			"owner": String(item.get("owner", "")),
			"description": String(item.get("description", "")),
			"weapon_slot": String(item.get("weapon_slot", "")),
		})
	for skin in SkinCatalog.items_for_class(hero_class):
		items.append({
			"type": "skin",
			"kind": "skin",
			"id": int(skin["id"]),
			"unlock_id": SkinCatalog.unlock_id(int(skin["id"])),
			"name": String(skin["name"]),
			"price": int(skin["price"]),
			"icon": load(String(skin["icon"])) as Texture2D,
			"card": String(skin.get("card", "")),
			"tier": String(skin.get("tier", "")),
			"label": String(skin.get("label", "")),
			"title": SkinCatalog.shop_title(int(skin["id"])),
			"side": String(skin.get("side", "")),
			"class": hero_class,
			"side_note": SkinCatalog.side_note(int(skin["id"])),
			"rarity": String(skin.get("rarity", "Скин")),
			"description": String(skin.get("description", "")),
		})
	return items


## One line under the art, exactly as the owner reads it: «Скин воина тьмы»,
## «Оружие · Воин Света», «Щит · Воин Тьмы». Catalogue text wins when the
## other agent supplies it; otherwise the label is derived from class + side.
func _shop_item_label(item: Dictionary) -> String:
	var title := String(item.get("title", "")).strip_edges()
	if not title.is_empty():
		return title
	var label := String(item.get("label", "")).strip_edges()
	if not label.is_empty():
		return label
	# Gear records carry the owner-approved wording with the side already in it
	# («Оружие · Воин Света», «Щит · Владелец»), so it beats the derived guess.
	var owner_label := String(item.get("owner", item.get("kind_label", ""))).strip_edges()
	if not owner_label.is_empty():
		return owner_label
	if String(item.get("type", "")) == "skin":
		var skin := SkinCatalog.get_item(int(item.get("id", 0)))
		if not skin.is_empty():
			return SkinCatalog.shop_title(int(skin["id"]))
		return String(item.get("name", "Скин"))
	var kind := String(item.get("kind", "")).to_lower()
	var noun := "Щит" if kind.contains("shield") or kind.contains("щит") else "Оружие"
	var class_word := ""
	var hero_class := int(item.get("class", -1))
	if hero_class >= 0 and hero_class < 3:
		class_word = String(["Воин", "Маг", "Лучник"][hero_class])
	var side := String(item.get("side", "")).to_lower()
	var side_word := ""
	if side in ["light", "свет", "света", "0"]:
		side_word = "Света"
	elif side in ["dark", "тьма", "тьмы", "1"]:
		side_word = "Тьмы"
	if side_word.is_empty():
		return noun if class_word.is_empty() else "%s · %s" % [noun, class_word]
	if class_word.is_empty():
		return "%s · %s" % [noun, side_word]
	return "%s · %s %s" % [noun, class_word, side_word]


## Skins are tall cards, weapons are icons on the same plate: 3 in a row on a
## desktop, 2 on a phone. Phone columns keep the art big enough to read. The
## column count follows the real device profile only: a narrow browser window on
## a desktop must not halve the row.
func _shop_columns() -> int:
	return 2 if DeviceProfile.mobile_ui else 3


func _shop_page_count() -> int:
	return maxi(1, ceili(float(_shop_items_for(shop_selected_hero).size())
		/ float(_shop_columns())))


func _shop_tab_has_items(index: int) -> bool:
	return not _shop_items_for(index).is_empty()


func _select_shop_hero(index: int) -> void:
	if index == shop_selected_hero:
		return
	var clamped := clampi(index, 0, SHOP_HERO_TABS.size() - 1)
	# Hidden empty tabs stay unreachable from code as well as from the UI.
	if not _shop_tab_has_items(clamped):
		return
	shop_selected_hero = clamped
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
	# A catalogue record may carry its own unlock id (skins reuse the weapons
	# array as 100 + id); fall back to the item id when it does not.
	var unlock_id := int(item.get("unlock_id", item["id"]))
	return unlock_id in MetaProgression.unlocked_weapons


func _refresh_shop() -> void:
	if shop_balance_label != null:
		shop_balance_label.text = str(MetaProgression.sky_shards)
	if shop_cards_row == null or shop_hero_buttons.is_empty():
		return
	# If the selected hero has nothing for sale, land on the first tab that
	# does, so the shop never opens on an empty page.
	if not _shop_tab_has_items(shop_selected_hero):
		for i in range(SHOP_HERO_TABS.size()):
			if _shop_tab_has_items(i):
				shop_selected_hero = i
				shop_page = 0
				break
	for i in range(shop_hero_buttons.size()):
		_style_shop_tab(shop_hero_buttons[i], i == shop_selected_hero)
	for child in shop_cards_row.get_children():
		shop_cards_row.remove_child(child)
		child.queue_free()
	var items := _shop_items_for(shop_selected_hero)
	var columns := _shop_columns()
	var page_count := _shop_page_count()
	shop_page = clampi(shop_page, 0, page_count - 1)
	var start := shop_page * columns
	shop_last_card_size = _shop_card_metrics()
	if items.is_empty():
		# The row itself is ALIGNMENT_CENTER, so a lone card must shrink and let
		# the box centre it. An EXPAND_FILL card (or trailing spacers) eats the
		# free space on the right and pushes everything to the left edge.
		var empty_card := PanelContainer.new()
		empty_card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		empty_card.add_theme_stylebox_override("panel", _panel_style(Color(0.3, 0.36, 0.48, 0.6), Color(0.055, 0.07, 0.105, 0.9)))
		var empty_label := _make_label("Для этого героя товаров пока нет", 16, Color(0.6, 0.66, 0.76))
		empty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		empty_card.add_child(empty_label)
		shop_cards_row.add_child(empty_card)
	else:
		for i in range(start, mini(items.size(), start + columns)):
			var shop_card := _make_shop_card(items[i])
			if String(items[i]["type"]) == "weapon":
				var shop_class := int(SHOP_HERO_TABS[shop_selected_hero]["class"])
				shop_card.set_meta("weapon_icon_key",
					_weapon_icon_key(int(items[i]["id"]), shop_class))
			shop_cards_row.add_child(shop_card)
		# No trailing SIZE_EXPAND_FILL spacers: the HBox is ALIGNMENT_CENTER and
		# centres the group by itself. Spacers would take all free space on the
		# right, which is exactly what pinned a short page to the left.
	if shop_page_label != null:
		shop_page_label.text = "%d / %d" % [shop_page + 1, page_count]


## Card size for the current shop row: one size for every item type. The art
## is a 3:4 plate on the full card width, so the width is limited by the row
## height as well as by the column share.
func _shop_card_metrics() -> Vector2:
	var mobile := DeviceProfile.mobile_ui
	var columns := _shop_columns()
	var gap := 6.0 if mobile else 10.0
	var sep := 4.0 if mobile else 6.0
	var label_h := 20.0 if mobile else 22.0
	var button_h := 34.0 if mobile else 40.0
	var fixed := 12.0 + sep * 2.0 + label_h + button_h
	var view := get_viewport_rect().size
	var outer_h := view.y * (0.98 if mobile else 0.82)
	var panel_w := view.x * (0.96 if mobile else 0.78)
	if shop_panel != null and is_instance_valid(shop_panel):
		# Size from the ANCHORED panel box, never from the measured one: a card
		# that reports a larger minimum grows the panel, and the next rebuild
		# would size the cards from that grown height — a ratchet up to the
		# 460 px clamp. Same rule as loading_screen.gd::_layout_roster.
		var anchored_h := (shop_panel.anchor_bottom - shop_panel.anchor_top) * view.y
		if anchored_h > 40.0:
			outer_h = anchored_h
		var anchored_w := (shop_panel.anchor_right - shop_panel.anchor_left) * view.x
		if anchored_w > 80.0:
			panel_w = anchored_w
	var area_w := 0.0
	var area_h := 0.0
	if shop_cards_area != null and is_instance_valid(shop_cards_area) \
			and shop_panel != null and is_instance_valid(shop_panel) \
			and shop_cards_row != null and is_instance_valid(shop_cards_row):
		var area_rect := shop_cards_area.get_global_rect()
		var panel_top := shop_panel.get_global_rect().position.y
		var page_h := 0.0
		if shop_page_label != null:
			page_h = shop_page_label.size.y
		var margin_bottom := 6.0 if mobile else 12.0
		var layout_gap := 6.0 if mobile else 10.0
		area_w = minf(shop_cards_row.size.x, panel_w - (2.0 * 28.0 + 40.0))
		# Measure the chrome from the nodes (the fallback font line boxes are
		# taller than their font size), then keep the page row inside the panel.
		area_h = outer_h - (area_rect.position.y - panel_top) - page_h \
			- layout_gap - margin_bottom
	if area_w < 80.0 or area_h < 80.0:
		area_w = panel_w - (2.0 * 28.0 + 40.0)
		area_h = outer_h - (12.0 if mobile else 24.0) - 3.0 * (6.0 if mobile else 10.0) \
			- (38.0 if mobile else 46.0) - (46.0 if mobile else 58.0) - 32.0
	var by_width := (area_w - gap * float(columns - 1)) / float(columns)
	var by_height := maxf(70.0, area_h - fixed) * 0.75
	var width := minf(by_width, by_height) * 0.97
	width = clampf(width, 110.0, 460.0)
	return Vector2(width, width / 0.75 + fixed)


## Re-fit the cards when the window changes size: a phone rotation or a resized
## desktop must not leave the row with the previous card size.
func _on_shop_cards_resized() -> void:
	if _shop_refresh_queued:
		return
	_shop_refresh_queued = true
	await get_tree().process_frame
	_shop_refresh_queued = false
	var metrics := _shop_card_metrics()
	if absf(metrics.x - shop_last_card_size.x) > 1.0 \
			or absf(metrics.y - shop_last_card_size.y) > 1.0:
		_refresh_shop()


func _make_shop_card(item: Dictionary) -> Control:
	var mobile := DeviceProfile.mobile_ui
	var is_skin := String(item["type"]) == "skin"
	var metrics := _shop_card_metrics()
	var card := PanelContainer.new()
	card.name = "ShopCard_%s%d" % [String(item["type"]), int(item["id"])]
	card.custom_minimum_size = metrics
	card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# A 1 px frame in the item's rarity colour keeps the plate from reading as
	# a plain dark rectangle. The art still owns the card.
	var card_fill := Color(0.075, 0.055, 0.12, 0.98) if is_skin else Color(0.055, 0.07, 0.105, 0.98)
	var rarity_name := String(item.get("rarity", "Оружие"))
	var rarity_color: Color = RARITY_COLORS.get("Скин" if is_skin else rarity_name, Color(0.62, 0.68, 0.78))
	var card_style := _panel_style(Color(rarity_color.r, rarity_color.g, rarity_color.b, 0.55), card_fill)
	card_style.set_corner_radius_all(12)
	card_style.set_content_margin_all(0)
	var card_hover_style := _panel_style(Color(1.0, 0.88, 0.56, 0.92), Color(0.09, 0.115, 0.17, 0.99))
	card_hover_style.set_corner_radius_all(12)
	card_hover_style.set_content_margin_all(0)
	card.add_theme_stylebox_override("panel", card_style)
	card.set_meta("style_normal", card_style)
	card.set_meta("style_hover", card_hover_style)
	_wire_card_hover(card)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 6)
	margin.add_theme_constant_override("margin_right", 6)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	card.add_child(margin)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 4 if mobile else 6)
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(content)

	# One 3:4 art plate on the full card width for every item type: skins use
	# their ui/skins card, weapons and shields their catalogue icon centred on
	# the same plate. Nothing letterboxes into a thin strip any more.
	var art_w := maxf(60.0, metrics.x - 12.0)
	var art_h := art_w / 0.75
	var preview_stack := Panel.new()
	preview_stack.name = "ShopCardImage"
	preview_stack.custom_minimum_size = Vector2(0, art_h)
	preview_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_stack.clip_contents = true
	preview_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var art_style := _panel_style(Color(0.02, 0.026, 0.045, 1.0), Color(0.02, 0.026, 0.045, 1.0))
	art_style.set_corner_radius_all(9)
	art_style.set_content_margin_all(3)
	preview_stack.add_theme_stylebox_override("panel", art_style)
	content.add_child(preview_stack)
	var preview := TextureRect.new()
	preview.name = "ShopCardImageTexture"
	preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	preview.offset_left = 3.0
	preview.offset_top = 3.0
	preview.offset_right = -3.0
	preview.offset_bottom = -3.0
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED if is_skin \
		else TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card_image := String(item.get("card", ""))
	if not card_image.is_empty():
		preview.texture = load(card_image) as Texture2D
	if preview.texture == null and item.get("icon") != null:
		preview.texture = item["icon"] as Texture2D
	preview_stack.add_child(preview)

	# ONE line under the art: «Скин воина тьмы», «Оружие · Воин Света»,
	# «Щит · Воин Тьмы». No side notes, no rarity rows, no second caption: the
	# price lives in the buy button, so every card keeps the same height.
	var skin_tier := String(item.get("tier", ""))
	var title_color := Color(1.0, 0.82, 0.44) if (is_skin and skin_tier == "Свет") \
		else (Color(0.78, 0.55, 1.0) if is_skin else Color(0.92, 0.85, 0.68))
	var title_size := 12 if mobile else 15
	var title := _make_label(_shop_item_label(item), title_size, title_color)
	title.name = "ShopSkinLabel"
	# Same pinned line box as the buy button: the symbol fallback chain would
	# otherwise add ~12 px and two cards on one page would end up different
	# heights.
	title.add_theme_font_override("font", _profile_font(title_size))
	title.add_theme_font_size_override("font_size", title_size)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.clip_text = true
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.custom_minimum_size.y = 20.0 if mobile else 22.0
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(title)

	var owned := _shop_item_owned(item)
	var purchase_id := int(item.get("unlock_id", item["id"]))
	var pending := MetaProgression.is_purchase_pending("weapon", purchase_id)
	var affordable := MetaProgression.sky_shards >= int(item["price"])
	var profile_ready := MetaProgression.profile_loaded
	var price := int(item["price"])
	var button_text := "Куплено" if owned else ("Покупка..." if pending
		else ("Загрузка..." if not profile_ready else "Купить"))
	if not owned and not pending and profile_ready and price > 0:
		# The price lives in the button: «Купить · 5000 ⬥», one shard glyph,
		# never the word «осколков».
		button_text = "Купить · %d" % price
	var buy_button := _make_action_button("", not owned and affordable and profile_ready)
	buy_button.name = "ShopBuy_%s%d" % [String(item["type"]), int(item["id"])]
	buy_button.custom_minimum_size = Vector2(0, 34 if mobile else 40)
	buy_button.disabled = owned or pending or not profile_ready
	_set_shop_button_content(buy_button, button_text,
		price if not owned and not pending else 0,
		Color(0.55, 0.6, 0.7) if owned else Color(0.99, 0.91, 0.74))
	buy_button.pressed.connect(_on_shop_item_pressed.bind(item))
	content.add_child(buy_button)
	return card


## Button caption with the real shard icon after the price. A plain Button text
## cannot do that: the ⬥ glyph comes from the symbol fallback font whose line box
## is 1.5x taller, which made two cards on one page different heights.
func _set_shop_button_content(button: Button, text: String, price: int, color: Color) -> void:
	for child in button.get_children():
		button.remove_child(child)
		child.queue_free()
	var font_size := 13 if DeviceProfile.mobile_ui else 17
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 4)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(row)
	var label := _make_label(text, font_size, color)
	label.add_theme_font_override("font", _profile_font(font_size))
	label.add_theme_font_size_override("font_size", font_size)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(label)
	if price > 0:
		var shard := _shard_icon(14 if DeviceProfile.mobile_ui else 16)
		shard.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		shard.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(shard)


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
		# Осколки площадки зачисляет сервер: панель перечитывает профиль, а
		# баланс в шапке магазина обновляем на каждое обновление профиля.
		if not MetaProgression.profile_updated.is_connected(_refresh_shop_balance):
			MetaProgression.profile_updated.connect(_refresh_shop_balance)
		# Standalone hides the slider/price/pay rows; a fixed 500x360 card
		# then showed a big empty box. Size the card to its visible content
		# and keep it centred in both the standalone and VK/OK variants.
		_fit_topup_panel.call_deferred()


func _refresh_shop_balance() -> void:
	if shop_balance_label != null:
		shop_balance_label.text = str(MetaProgression.sky_shards)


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


func _open_shard_shop(from_inventory: bool = false) -> void:
	# The inventory is a full-screen modal on z=30; a shop opened from the
	# lobby strip behind it would land at z=20, invisible but eating clicks.
	# The inventory's own «locked item» buttons pass from_inventory=true.
	if not from_inventory and _inventory_is_open():
		return
	shard_shop_overlay.visible = true
	_close_topup_panel()
	_refresh_shop()


## True while the inventory modal covers the lobby (see _build_player_menu).
func _inventory_is_open() -> bool:
	return player_menu_overlay != null and player_menu_overlay.visible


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
	# The card is centred on the phone canvas: a long message scrolls inside a
	# capped box instead of pushing the frame over the top and bottom edges.
	info_message_scroll = ScrollContainer.new()
	info_message_scroll.name = "InfoMessageScroll"
	info_message_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	info_message_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_message_scroll.add_child(info_message_label)
	content.add_child(info_message_scroll)
	info_ok_button = _make_action_button("Хорошо", true)
	info_ok_button.focus_mode = Control.FOCUS_ALL
	info_ok_button.custom_minimum_size = Vector2(210, 46)
	info_ok_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	info_ok_button.add_theme_font_size_override("font_size", _fs(17))
	info_ok_button.pressed.connect(_hide_info_popup)
	content.add_child(info_ok_button)


## Sizes the scroll that holds a popup message. The box follows the wrapped
## text up to ~40% of the screen, then scrolls: a long server reason can never
## grow the centred card past the phone canvas.
func _fit_popup_scroll(scroll: ScrollContainer, label: Label) -> void:
	if scroll == null or label == null:
		return
	if not is_instance_valid(scroll) or not is_instance_valid(label):
		return
	var text := label.text.strip_edges()
	if not scroll.is_inside_tree() or text.is_empty():
		scroll.custom_minimum_size.y = 0.0
		return
	var view := get_viewport_rect().size
	var width := label.custom_minimum_size.x
	if width <= 0.0:
		width = maxf(240.0, view.x * 0.5)
	var font := label.get_theme_font("font")
	var font_size := label.get_theme_font_size("font_size")
	var text_size := font.get_multiline_string_size(
		label.text,
		HORIZONTAL_ALIGNMENT_CENTER,
		width,
		font_size,
		-1,
		TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
	)
	# The reason box takes at most ~30% of the screen (max 216 px): with the
	# title, hint and button of the card that keeps every popup inside the
	# 540 px phone canvas while the full reason stays readable by scrolling.
	var cap := clampf(view.y * 0.30, 96.0, 216.0)
	scroll.custom_minimum_size.y = minf(text_size.y + 4.0, cap)
	scroll.scroll_vertical = 0


func _hide_info_popup() -> void:
	if info_overlay != null:
		info_overlay.visible = false


func _show_info(message: String, title: String = "Небесные осколки") -> void:
	if info_overlay == null:
		return
	info_title_label.text = title
	info_message_label.text = message
	_fit_popup_scroll(info_message_scroll, info_message_label)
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
	# Reason text is server-owned and unbounded: keep it inside a capped,
	# scrollable box so the card never outgrows the 540px phone canvas.
	moderation_warning_reason_scroll = ScrollContainer.new()
	moderation_warning_reason_scroll.name = "WarningReasonScroll"
	moderation_warning_reason_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	moderation_warning_reason_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	moderation_warning_reason_scroll.add_child(moderation_warning_reason_label)
	warning_content.add_child(moderation_warning_reason_scroll)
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
	moderation_ban_reason_scroll = ScrollContainer.new()
	moderation_ban_reason_scroll.name = "BanReasonScroll"
	moderation_ban_reason_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	moderation_ban_reason_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	moderation_ban_reason_scroll.add_child(moderation_ban_reason_label)
	ban_content.add_child(moderation_ban_reason_scroll)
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
	_fit_popup_scroll(moderation_ban_reason_scroll, moderation_ban_reason_label)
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
	_fit_popup_scroll(moderation_warning_reason_scroll, moderation_warning_reason_label)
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


## Pikabu has no sign-in screen of its own: the page wrapper signs the identity
## and the bridge forwards it, so the lobby waits instead of registering a guest.
func _is_pikabu_platform() -> bool:
	if PlatformBridge == null:
		return false
	return PlatformBridge.platform == PlatformBridge.Platform.PIKABU


## True while the platform sign-in card covers the lobby (VK/OK waiting, or the
## Pikabu bridge wait). The welcome card must not stack over it.
func _platform_auth_card_visible() -> bool:
	if vk_auth_overlay == null or not vk_auth_overlay.visible:
		return false
	return _is_platform_auth() or _is_pikabu_platform()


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


## After an account reset (or a signed-out wrapper) Pikabu reports no signed
## identity. The lobby waits for the bridge's profile instead of registering a
## guest; the button re-opens the platform sign-in through the wrapper.
func _show_pikabu_auth_waiting() -> void:
	if vk_auth_overlay == null:
		return
	vk_auth_overlay.visible = true
	vk_auth_status_label.text = "Проверяем вход через Пикабу…"
	vk_auth_status_label.add_theme_color_override("font_color", PALE)
	vk_auth_retry_button.visible = true
	vk_auth_retry_button.text = "Войти"


func _show_pikabu_auth_failed() -> void:
	if vk_auth_overlay == null:
		return
	vk_auth_overlay.visible = true
	vk_auth_status_label.text = "Пикабу не подтвердил вход. Нажми «Войти» или перезапусти игру на Пикабу."
	vk_auth_status_label.add_theme_color_override("font_color", Color(1.0, 0.62, 0.55))
	vk_auth_retry_button.visible = true
	vk_auth_retry_button.text = "Войти"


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
	if _is_pikabu_platform():
		# Pikabu has no VK/OK adapter: the wrapper owns the sign-in dialog and
		# its identity poll reports the account back to MetaProgression.
		_show_pikabu_auth_waiting()
		if PlatformBridge != null:
			PlatformBridge.open_auth()
		return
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
	var preview_skin := _preview_skin_id()
	# Показываем только оружие текущего героя: воину мечи/топоры, фее луки,
	# магу посохи. У каждого класса три предмета разной редкости. Only gear
	# authored for the body on the stand is sold: the Ranger gets no crossbow.
	var shop_weapons: Array[int] = WeaponCatalog.item_ids_for_class_and_skin(
		selected_class, preview_skin
	)
	var inventory_weapons: Array[int] = []
	for weapon_id in WeaponCatalog.all_item_ids_for_class(selected_class):
		# Only what the hero on the stand can actually wear: the Minion's
		# wardrobe must not offer the Barbarian's shield (and the reverse).
		if not (int(weapon_id) in MetaProgression.unlocked_weapons):
			continue
		if WeaponCatalog.fits_skin(int(weapon_id), preview_skin):
			inventory_weapons.append(int(weapon_id))
	for weapon_id in weapon_cards.keys():
		var shop_card := weapon_cards[weapon_id] as Control
		if shop_card != null:
			shop_card.visible = int(weapon_id) in shop_weapons
	for weapon_id in weapon_inventory_cards.keys():
		var inventory_card := weapon_inventory_cards[weapon_id] as Control
		if inventory_card != null:
			# The inventory is a wardrobe, not a second shop: only owned items
			# that fit the skin currently on the stand.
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
	var equipped_weapon := MetaProgression.get_equipped_weapon(hero_key)
	var equipped_shield := MetaProgression.get_equipped_shield(hero_key)
	for weapon_id in weapon_inventory_statuses.keys():
		var status_label := weapon_inventory_statuses[weapon_id] as Label
		var owned: bool = weapon_id in MetaProgression.unlocked_weapons
		var card_item := WeaponCatalog.get_item(int(weapon_id))
		var is_shield := String(card_item.get("kind", "weapon")) == "shield"
		var equipped: bool = owned and (equipped_shield if is_shield else equipped_weapon) == int(weapon_id)
		var ribbon := status_label.get_parent() as Control
		if ribbon != null:
			ribbon.visible = equipped
		status_label.text = "Надето"
		var button := weapon_inventory_buttons.get(weapon_id) as Button
		if button != null:
			button.text = "Надеть"
			button.visible = owned and not equipped
			button.disabled = false
		_apply_inventory_card_state(weapon_inventory_cards.get(weapon_id) as PanelContainer, equipped, owned)
	# A worn item that does not fit the skin on the stand is hidden and ignored:
	# the body then shows the skin's own gear, so the «Стандарт» row is active.
	var weapon_on_stand := 0
	if equipped_weapon != 0 and WeaponCatalog.fits_skin(equipped_weapon, preview_skin):
		weapon_on_stand = equipped_weapon
	var shield_on_stand := 0
	if equipped_shield != 0 and WeaponCatalog.fits_skin(equipped_shield, preview_skin):
		shield_on_stand = equipped_shield
	var default_active := weapon_on_stand == 0 and shield_on_stand == 0
	if default_weapon_icon != null:
		default_weapon_icon.texture = _weapon_card_icon(0)
		if default_weapon_card != null:
			default_weapon_card.set_meta("weapon_icon_key", _weapon_icon_key(0, selected_class))
	if default_weapon_status != null:
		default_weapon_status.text = "Надето"
		var default_weapon_ribbon := default_weapon_status.get_parent() as Control
		if default_weapon_ribbon != null:
			default_weapon_ribbon.visible = default_active
	if default_weapon_button != null:
		default_weapon_button.text = "Надеть"
		default_weapon_button.visible = not default_active
		default_weapon_button.disabled = false
	_apply_inventory_card_state(default_weapon_card, default_active, true)
	var allowed_skins: Array[int] = []
	for skin in SkinCatalog.wardrobe_items_for_class(selected_class):
		var skin_id := int(skin["id"])
		if MetaProgression.is_skin_unlocked(skin_id):
			allowed_skins.append(skin_id)
	for skin_id in skin_inventory_cards.keys():
		var skin_card := skin_inventory_cards[skin_id] as Control
		if skin_card != null:
			skin_card.visible = int(skin_id) in allowed_skins
	# Two slots per class: a skin card is "Надето" when its own side's slot
	# resolves to it AND that side is the one on the stand. A worn skin of the
	# other side stays one click away as «Выбрать»: the first click moves the
	# showcase, never the equipment.
	var equipped_light := MetaProgression.get_equipped_skin(hero_key, SkinCatalog.SIDE_LIGHT)
	var equipped_dark := MetaProgression.get_equipped_skin(hero_key, SkinCatalog.SIDE_DARK)
	for skin_id in skin_inventory_statuses.keys():
		var skin_status := skin_inventory_statuses[skin_id] as Label
		var skin_owned := MetaProgression.is_skin_unlocked(int(skin_id))
		var skin_side := SkinCatalog.side_of(int(skin_id))
		var slot_skin := equipped_dark if skin_side == SkinCatalog.SIDE_DARK else equipped_light
		var worn_on_side := SkinCatalog.effective_skin_id(
			slot_skin,
			1 if skin_side == SkinCatalog.SIDE_DARK else 0,
			selected_class
		)
		var side_on_stand := skin_side == preview_side
		var skin_active := skin_owned and side_on_stand and worn_on_side == int(skin_id)
		# The card of the skin currently on the stand keeps the gold frame even
		# when the click only selected it: that is what «Выбрать» just did.
		var on_stand := skin_owned and int(skin_id) == preview_skin
		skin_status.text = "Надето"
		var skin_ribbon := skin_status.get_parent() as Control
		if skin_ribbon != null:
			skin_ribbon.visible = skin_active
		var skin_button := skin_inventory_buttons.get(skin_id) as Button
		if skin_button != null:
			skin_button.text = "Надеть" if side_on_stand else "Выбрать"
			skin_button.visible = skin_owned and not skin_active
			skin_button.disabled = false
		_apply_inventory_card_state(skin_inventory_cards.get(skin_id) as PanelContainer, on_stand, skin_owned)
	# «Стандарт» is the Light slot's base body, so it follows the Light side.
	var light_on_stand := preview_side == SkinCatalog.SIDE_LIGHT
	var default_skin_active := light_on_stand and preview_skin == 0
	if default_skin_icon != null:
		default_skin_icon.texture = load("res://assets/ui/heroes/%s" % ["warrior_face.webp", "mage_face.webp", "archer_face.webp"][selected_class]) as Texture2D
	if default_skin_name != null:
		default_skin_name.text = HERO_NAMES[selected_class]
	if default_skin_meta != null:
		default_skin_meta.text = "СВЕТ"
	if default_skin_status != null:
		default_skin_status.text = "Надето"
		var default_skin_ribbon := default_skin_status.get_parent() as Control
		if default_skin_ribbon != null:
			default_skin_ribbon.visible = default_skin_active
	if default_skin_button != null:
		default_skin_button.text = "Надеть" if light_on_stand else "Выбрать"
		default_skin_button.visible = not default_skin_active
		default_skin_button.disabled = false
	_apply_inventory_card_state(default_skin_card, default_skin_active, true)
	_update_inventory_sections()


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
	# The signed Pikabu profile landed: the bridge wait card has done its job.
	if _is_pikabu_platform() and vk_auth_overlay != null and vk_auth_overlay.visible:
		vk_auth_overlay.visible = false
	if nickname_line_edit != null and _is_pikabu_platform():
		nickname_line_edit.text = MetaProgression.player_nickname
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
	if _is_pikabu_platform() and vk_auth_overlay != null and vk_auth_overlay.visible:
		# The bridge wait card is already covering the lobby: report the failure
		# on it instead of leaving "Проверяем вход" up forever.
		_show_pikabu_auth_failed()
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
	if _platform_auth_card_visible():
		# The VK/OK waiting card (or the Pikabu bridge wait) already covers the
		# lobby during auth.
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
	if _hold_for_pikabu_identity():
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


# --- Inventory cards -------------------------------------------------------
# One row of the wardrobe: a 3:4 art thumb on the left, the name and rarity in
# the middle, and exactly one compact action on the right (a gold «Надето»
# ribbon when equipped, a «Надеть» button otherwise). One card per line: the
# wardrobe column is narrow on a phone (1168x540), two per line squeezed the
# name into ellipsis and stretched the button into a full-width bar.

func _make_inventory_section(parent: VBoxContainer, title: String) -> GridContainer:
	var header := HBoxContainer.new()
	header.name = "Section%s" % title
	header.add_theme_constant_override("separation", 6)
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var accent := ColorRect.new()
	accent.custom_minimum_size = Vector2(12, 2)
	accent.color = Color(GOLD.r, GOLD.g, GOLD.b, 0.75)
	accent.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(accent)
	var label := _make_label(title, 11, GOLD)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(label)
	var line := ColorRect.new()
	line.custom_minimum_size = Vector2(0, 1)
	line.color = Color(GOLD.r, GOLD.g, GOLD.b, 0.16)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(line)
	parent.add_child(header)
	var grid := GridContainer.new()
	grid.name = "Grid_%s" % title
	# Exactly one item per row: a card is a full-width row (thumb + text +
	# action), not a tile.
	grid.columns = 1
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	# The header travels with its grid so an empty section (e.g. «ОРУЖИЕ» with
	# nothing owned) can hide completely instead of leaving a dead title.
	grid.set_meta("section_header", header)
	parent.add_child(grid)
	return grid


## Hide a whole inventory section when it has no visible card, so the wardrobe
## never shows a heading over empty space.
func _update_inventory_sections() -> void:
	for grid in [skins_inventory_grid, weapons_inventory_grid]:
		if grid == null or not is_instance_valid(grid):
			continue
		var visible_cards := 0
		var only_default_weapon := true
		for child in grid.get_children():
			if child is Control and (child as Control).visible:
				visible_cards += 1
				if child != default_weapon_card:
					only_default_weapon = false
		var header := grid.get_meta("section_header", null) as Control
		var show_section := visible_cards > 0
		# «ОРУЖИЕ» with nothing but the standard look takes space and reads as an
		# empty section on a phone: hide it until a real item is owned or worn.
		if grid == weapons_inventory_grid and only_default_weapon:
			var hero_key: String = ["warrior", "mage", "fairy"][selected_class]
			if MetaProgression.get_equipped_weapon(hero_key) == 0:
				show_section = false
		grid.visible = show_section
		if header != null:
			header.visible = show_section


func _make_inventory_card(
	node_name: String, art: Texture2D, title: String, meta: String, rarity_color: Color
) -> Dictionary:
	var mobile := DeviceProfile.mobile_ui
	var art_size := Vector2(48, 64) if mobile else Vector2(72, 86)
	# «Выбрать» is two letters wider than «Надеть»; on a phone the 72 px pill
	# clipped it, so the wardrobe action gets its own mobile width.
	var action_size := Vector2(88, 30) if mobile else Vector2(96, 32)
	var card := PanelContainer.new()
	card.name = node_name
	# Fixed row height: the thumb plus the 6+6 px card margins. Every card in the
	# wardrobe is the same height, so the column reads as a list, not a mosaic.
	# The width has no floor of its own: the column decides it, otherwise a
	# narrow wardrobe (1168x540 phone) is pushed out of its panel.
	card.custom_minimum_size = Vector2(0, int(art_size.y) + 12)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.clip_contents = false
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	card.add_theme_stylebox_override("panel", _inventory_card_style(false, false))
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 6)
	margin.add_theme_constant_override("margin_right", 6)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	card.add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	margin.add_child(row)

	var art_frame := PanelContainer.new()
	art_frame.name = "Art"
	art_frame.custom_minimum_size = art_size
	art_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	art_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_frame.add_theme_stylebox_override("panel", _inventory_art_style(rarity_color))
	row.add_child(art_frame)
	var image := TextureRect.new()
	image.name = "Thumb"
	image.texture = art
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_frame.add_child(image)

	var text_col := VBoxContainer.new()
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	text_col.add_theme_constant_override("separation", 1)
	row.add_child(text_col)
	var name_label := _make_label(title, 18 if mobile else 14, PALE)
	name_label.name = "Name"
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.add_child(name_label)
	var meta_row := HBoxContainer.new()
	meta_row.add_theme_constant_override("separation", 3)
	meta_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.add_child(meta_row)
	var gem := _make_rarity_gem(rarity_color, 10.0)
	meta_row.add_child(gem)
	var meta_label := _make_label(meta, 16 if mobile else 12, Color(rarity_color.r, rarity_color.g, rarity_color.b, 0.92))
	meta_label.name = "Meta"
	meta_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	meta_label.clip_text = true
	meta_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	meta_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meta_row.add_child(meta_label)

	# The action lives on the row, not under the text: a compact pill on the
	# right edge, vertically centred against the thumb.
	var ribbon := PanelContainer.new()
	ribbon.name = "EquippedRibbon"
	ribbon.visible = false
	ribbon.custom_minimum_size = action_size
	ribbon.size_flags_horizontal = Control.SIZE_SHRINK_END
	ribbon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ribbon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ribbon.add_theme_stylebox_override("panel", _inventory_ribbon_style())
	row.add_child(ribbon)
	var status := _make_label("Надето", 15 if mobile else 11, GOLD)
	status.name = "Status"
	ribbon.add_child(status)

	var button := _make_action_button("Надеть", false)
	button.name = "Action"
	button.custom_minimum_size = action_size
	button.size_flags_horizontal = Control.SIZE_SHRINK_END
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.add_theme_font_size_override("font_size", 16 if mobile else 12)
	_apply_compact_action_style(button, action_size)
	row.add_child(button)

	_wire_card_hover(card)
	card.set_meta("inventory_action", button)
	card.set_meta("inventory_ribbon", ribbon)
	card.set_meta("inventory_art", art_frame)
	return {
		"card": card,
		"image": image,
		"name": name_label,
		"meta": meta_label,
		"gem": gem,
		"button": button,
		"status": status,
		"ribbon": ribbon,
	}


## The wardrobe action keeps the secondary plate but trims the 8 px vertical
## content margins: an 18 px line (the mobile floor) fits a 30 px pill without
## the button growing taller than the thumbnail beside it.
func _apply_compact_action_style(button: Button, _action_size: Vector2) -> void:
	for state in ["normal", "hover", "pressed"]:
		var style := _action_style(false, state != "normal")
		style.content_margin_left = 8.0
		style.content_margin_right = 8.0
		style.content_margin_top = 3.0
		style.content_margin_bottom = 3.0
		button.add_theme_stylebox_override(state, style)


func _inventory_card_style(equipped: bool, hovered: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.12, 0.175, 0.99) if hovered else Color(0.052, 0.07, 0.108, 0.97)
	# Thin gold everywhere, a solid 2 px gold plus a soft glow for the worn item.
	style.border_color = Color(GOLD.r, GOLD.g, GOLD.b, 0.9) if equipped else Color(GOLD.r, GOLD.g, GOLD.b, 0.3)
	if hovered:
		style.border_color = Color(1.0, 0.88, 0.56, 1.0) if equipped else Color(GOLD.r, GOLD.g, GOLD.b, 0.62)
	style.set_border_width_all(2 if equipped else 1)
	style.set_corner_radius_all(10)
	style.content_margin_left = 0.0
	style.content_margin_right = 0.0
	style.content_margin_top = 0.0
	style.content_margin_bottom = 0.0
	if equipped:
		style.shadow_color = Color(GOLD.r, GOLD.g, GOLD.b, 0.2)
		style.shadow_size = 5
	return style


func _inventory_art_style(rarity_color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.015, 0.024, 0.04, 1.0)
	style.border_color = Color(rarity_color.r, rarity_color.g, rarity_color.b, 0.35)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 4.0
	style.content_margin_right = 4.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	return style


## Card art for a weapon: the catalogue icon, unless it is unreadable at thumb
## size (see WEAPON_ICON_MIN_THUMB_WIDTH). Then the weapon model is rendered at
## 3/4 once and cached, and the catalogue icon stays as the placeholder until the
## render lands. `weapon_id <= 0` is the class's base weapon, which has no
## catalogue entry of its own.
func _weapon_card_icon(weapon_id: int) -> Texture2D:
	var hero_class := clampi(selected_class, 0, 2)
	var cache_key := _weapon_icon_key(weapon_id, hero_class)
	if weapon_icon_cache.has(cache_key):
		return weapon_icon_cache[cache_key] as Texture2D
	var source: Texture2D = null
	if weapon_id <= 0:
		source = [GEAR_1H_SWORD_ICON, GEAR_WOODEN_STAFF_ICON, GEAR_1H_CROSSBOW_ICON][hero_class]
	else:
		var item := WeaponCatalog.get_item(weapon_id)
		if item.is_empty():
			return null
		source = WeaponCatalog.icon_for(weapon_id)
		if source == null:
			source = load(String(item.get("icon", ""))) as Texture2D
	if not _weapon_icon_reads(source):
		# Too thin (or empty) to be recognised in a thumb: ask for a render of the
		# real model. Returns immediately; `_apply_weapon_icon_textures()` swaps
		# the art in when it is ready.
		weapon_icon_cache[cache_key] = source
		_queue_weapon_icon_render(weapon_id, hero_class, cache_key)
		return source
	weapon_icon_cache[cache_key] = source
	return source


func _weapon_icon_key(weapon_id: int, hero_class: int) -> String:
	if weapon_id > 0:
		return "%d:0" % weapon_id
	return "0:%d" % clampi(hero_class, 0, 2)


## Would the player see a weapon in this icon at wardrobe thumb size? The art is
## drawn with STRETCH_KEEP_ASPECT_CENTERED into a 72x86 (48x64 mobile) frame, so
## the visible width is the content width scaled by the frame height. A 512-wide
## canvas with 31 px of content gives 5 px — a black square in practice.
func _weapon_icon_reads(texture: Texture2D) -> bool:
	if texture == null:
		return false
	var image := texture.get_image()
	if image == null:
		return true
	if image.is_empty():
		return false
	var used := image.get_used_rect()
	if used.size.x <= 0 or used.size.y <= 0:
		return false
	var fitted_width := float(used.size.x) * WEAPON_ICON_MIN_THUMB_HEIGHT / float(used.size.y)
	return fitted_width >= WEAPON_ICON_MIN_THUMB_WIDTH


## The model to render for an unreadable card: the catalogue model. The class
## base weapons are rig meshes with no standalone file, so they render nothing.
func _weapon_icon_model_path(weapon_id: int, hero_class: int) -> String:
	if weapon_id <= 0:
		return ""
	return String(WeaponCatalog.get_item(weapon_id).get("model", ""))


func _queue_weapon_icon_render(weapon_id: int, hero_class: int, cache_key: String) -> void:
	if weapon_icon_pending.has(cache_key):
		return
	var model_path := _weapon_icon_model_path(weapon_id, hero_class)
	if model_path.is_empty():
		return
	weapon_icon_pending[cache_key] = true
	_render_weapon_icon(model_path, cache_key)


## Renders one weapon into a transparent square at a 3/4 angle, framed by its own
## silhouette: the same look as the hand-made shop icons, but generated, so a card
## can never be empty. Runs in its own SubViewport world and frees it afterwards.
func _render_weapon_icon(model_path: String, cache_key: String) -> void:
	var packed := load(model_path) as PackedScene
	if packed == null:
		weapon_icon_pending.erase(cache_key)
		return
	var viewport := SubViewport.new()
	viewport.name = "WeaponIconRender"
	viewport.size = Vector2i(WEAPON_ICON_RENDER_SIZE, WEAPON_ICON_RENDER_SIZE)
	viewport.transparent_bg = true
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_2X
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	var holder := Node3D.new()
	viewport.add_child(holder)
	var weapon := packed.instantiate() as Node3D
	holder.add_child(weapon)
	var environment := Environment.new()
	environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.62, 0.7, 0.85)
	environment.ambient_light_energy = 0.95
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.environment = environment
	viewport.add_child(world)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-34.0, 28.0, 0.0)
	key.light_energy = 1.6
	viewport.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-8.0, -138.0, 0.0)
	fill.light_energy = 0.75
	fill.light_color = Color(0.7, 0.82, 1.0)
	viewport.add_child(fill)
	var camera := Camera3D.new()
	camera.fov = 30.0
	camera.near = 0.01
	camera.far = 60.0
	viewport.add_child(camera)
	camera.current = true
	# The AABB exists before the first draw; wait a frame so the imported meshes
	# are bound, then turn the model's longest axis up-right like a shop icon.
	await get_tree().process_frame
	var aabb := _weapon_model_aabb(weapon)
	var center := aabb.get_center()
	holder.position = -center
	var axis := _preview_weapon_long_axis(weapon)
	if axis == Vector3.ZERO:
		axis = Vector3.UP
	var target := Vector3(0.5, 0.86, 0.0).normalized()
	var turn := axis.cross(target)
	if turn.length() > 0.001:
		holder.basis = Basis(turn.normalized(), axis.angle_to(target))
	var radius := maxf(aabb.size.length() * 0.5, 0.05)
	var distance := radius / tan(deg_to_rad(15.0)) * 1.42
	camera.look_at_from_position(Vector3(0.0, 0.0, distance), Vector3.ZERO, Vector3.UP)
	for _frame in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image: Image = null
	if is_instance_valid(viewport):
		image = viewport.get_texture().get_image() if viewport.get_texture() != null else null
	if is_instance_valid(viewport):
		viewport.queue_free()
	weapon_icon_pending.erase(cache_key)
	if image == null or image.is_empty():
		return
	image.convert(Image.FORMAT_RGBA8)
	# A long thin prop is still a thin line at 5 % of the frame: keep the head
	# (crystal / blade / guard) and the shaft under it, so the thumb shows what
	# the item is instead of a thread across an empty plate.
	if _weapon_icon_wants_head_crop(image):
		var head := _weapon_icon_head_crop(image)
		if head != null:
			image = head
	weapon_icon_cache[cache_key] = ImageTexture.create_from_image(image)
	_apply_weapon_icon_textures()


## True when the render is a long, thin diagonal: a staff covers a few percent of
## its own bounding box, while an axe or a bow fills a third of it. Only the thin
## ones trade their silhouette for a head zoom.
func _weapon_icon_wants_head_crop(image: Image) -> bool:
	var used := image.get_used_rect()
	if used.size.x < 8 or used.size.y < 8:
		return false
	var region := image.get_region(used)
	if region == null:
		return false
	region.convert(Image.FORMAT_RGBA8)
	var opaque := 0
	for y in region.get_height():
		for x in region.get_width():
			if region.get_pixel(x, y).a > 0.05:
				opaque += 1
	var coverage := float(opaque) / float(maxi(used.size.x * used.size.y, 1))
	return coverage < 0.10


## Square around the top end of the silhouette (the blade/head, because the model
## is always turned up-right), centred on the pixels of the top band.
func _weapon_icon_head_crop(image: Image) -> Image:
	var used := image.get_used_rect()
	var side := clampi(int(float(maxi(used.size.x, used.size.y)) * 0.62), 8,
		mini(image.get_width(), image.get_height()))
	var band := maxi(4, int(used.size.y * 0.3))
	var agent := image.get_region(Rect2i(used.position, Vector2i(used.size.x, band)))
	var centre := Vector2(used.get_center().x, used.position.y + band * 0.5)
	if agent != null:
		agent.convert(Image.FORMAT_RGBA8)
		var sum := 0.0
		var weight := 0
		for y in agent.get_height():
			for x in agent.get_width():
				if agent.get_pixel(x, y).a > 0.05:
					sum += float(x)
					weight += 1
		if weight > 0:
			centre.x = used.position.x + sum / float(weight)
	var origin := Vector2i(
		clampi(int(centre.x - side * 0.5), 0, image.get_width() - side),
		clampi(int(centre.y - side * 0.5), 0, image.get_height() - side))
	return image.get_region(Rect2i(origin, Vector2i(side, side)))


## Smallest box that holds every mesh of a model, in world space.
func _weapon_model_aabb(node: Node3D) -> AABB:
	var result := AABB()
	var first := true
	for child in node.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		if mesh == null or mesh.mesh == null:
			continue
		var box: AABB = mesh.global_transform * mesh.mesh.get_aabb()
		if first:
			result = box
			first = false
		else:
			result = result.merge(box)
	return result


## Pushes a freshly rendered icon into whatever cards are on screen. Cards carry
## the icon key, so nothing has to be rebuilt (and no scroll position is lost).
func _apply_weapon_icon_textures() -> void:
	if default_weapon_icon != null and is_instance_valid(default_weapon_icon):
		var key := String(default_weapon_card.get_meta("weapon_icon_key", "")) \
			if default_weapon_card != null else ""
		if weapon_icon_cache.has(key):
			default_weapon_icon.texture = weapon_icon_cache[key] as Texture2D
	for container in [player_menu_wardrobe, shop_cards_row]:
		if container == null or not is_instance_valid(container):
			continue
		for card in container.find_children("*", "PanelContainer", true, false):
			var icon_key := String(card.get_meta("weapon_icon_key", ""))
			if icon_key.is_empty() or not weapon_icon_cache.has(icon_key):
				continue
			var thumb := card.find_child("Thumb", true, false) as TextureRect
			if thumb == null:
				thumb = card.find_child("ShopCardImageTexture", true, false) as TextureRect
			if thumb != null:
				thumb.texture = weapon_icon_cache[icon_key] as Texture2D


func _inventory_ribbon_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(GOLD.r, GOLD.g, GOLD.b, 0.15)
	style.border_color = Color(GOLD.r, GOLD.g, GOLD.b, 0.7)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 1.0
	style.content_margin_bottom = 1.0
	return style


func _rarity_color(rarity: String) -> Color:
	return RARITY_COLORS.get(rarity, Color(0.62, 0.68, 0.78))


## Applies the owned/equipped look to one wardrobe card. Keeps the hover pair
## (normal/hover) on the card so the pointer can swap them without rebuilding.
func _apply_inventory_card_state(card: PanelContainer, equipped: bool, owned: bool) -> void:
	if card == null:
		return
	var normal := _inventory_card_style(equipped, false)
	var hovered := _inventory_card_style(equipped, true)
	card.set_meta("style_normal", normal)
	card.set_meta("style_hover", hovered)
	card.add_theme_stylebox_override("panel", normal)
	card.modulate = Color.WHITE if owned or equipped else Color(0.72, 0.76, 0.84, 1.0)


## 120 ms hover lift on desktop, press-in on touch. Layout is untouched: only
## the control transform scales, and the pivot is recentred on every resize.
func _wire_card_hover(card: Control) -> void:
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	card.resized.connect(_update_card_pivot.bind(card))
	card.mouse_entered.connect(_set_card_hover.bind(card, true))
	card.mouse_exited.connect(_on_card_mouse_exited.bind(card))
	card.gui_input.connect(_on_card_gui_input.bind(card))


func _update_card_pivot(card: Control) -> void:
	if is_instance_valid(card):
		card.pivot_offset = card.size * 0.5


func _set_card_hover(card: Control, hovered: bool) -> void:
	if not is_instance_valid(card) or not card.is_visible_in_tree():
		return
	if hovered and card.has_meta("style_hover"):
		card.add_theme_stylebox_override("panel", card.get_meta("style_hover"))
	elif not hovered and card.has_meta("style_normal"):
		card.add_theme_stylebox_override("panel", card.get_meta("style_normal"))
	_set_card_scale(card, 1.02 if hovered else 1.0)


func _on_card_mouse_exited(card: Control) -> void:
	# Moving onto the card's own button emits mouse_exited on the panel; only
	# drop the lift when the pointer really left the card rect.
	await get_tree().process_frame
	if not is_instance_valid(card) or not card.is_visible_in_tree():
		return
	if card.get_global_rect().grow(2.0).has_point(get_viewport().get_mouse_position()):
		return
	_set_card_hover(card, false)


func _on_card_gui_input(event: InputEvent, card: Control) -> void:
	if not DeviceProfile.mobile_ui:
		return
	if event is InputEventScreenTouch or event is InputEventMouseButton:
		var pressed := bool(event.get("pressed"))
		_set_card_scale(card, 0.985 if pressed else 1.0)


func _set_card_scale(card: Control, target: float) -> void:
	if not is_instance_valid(card):
		return
	if card.has_meta("scale_tween"):
		var running := card.get_meta("scale_tween") as Tween
		if running != null and running.is_valid():
			running.kill()
	var tween := create_tween().bind_node(card)
	tween.tween_property(card, "scale", Vector2.ONE * target, 0.12) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	card.set_meta("scale_tween", tween)


# --- Showcase 2D layers ----------------------------------------------------

## #16233A at the top fading to #05080F at the bottom, with a slightly colder
## middle so the gradient never looks like a flat print.
func _preview_backdrop_texture() -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	gradient.colors = PackedColorArray([PREVIEW_BG_TOP, PREVIEW_BG_MID, PREVIEW_BG_BOTTOM])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_LINEAR
	texture.fill_from = Vector2(0.1, 0.0)
	texture.fill_to = Vector2(0.1, 1.0)
	texture.width = 64
	texture.height = 128
	return texture


## Soft light pool behind the character's feet. It is an ellipse because the
## texture is stretched to the portrait frame; the bottom edge sits off-frame.
func _preview_pool_texture() -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.34, 0.7, 1.0])
	gradient.colors = PackedColorArray([
		Color(0.32, 0.5, 0.8, 0.34),
		Color(0.24, 0.4, 0.68, 0.2),
		Color(0.12, 0.24, 0.44, 0.07),
		Color(0.0, 0.0, 0.0, 0.0),
	])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.92)
	texture.fill_to = Vector2(1.0, 0.92)
	texture.width = 128
	texture.height = 128
	return texture


func _preview_riser_texture() -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.62, 1.0])
	gradient.colors = PackedColorArray([
		Color(0.75, 0.8, 0.9),
		Color(0.5, 0.56, 0.68),
		Color(0.28, 0.33, 0.42),
	])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = 128
	texture.height = 128
	return texture


## Full-height vertical fade used to blend the scroll edge into the panel.
func _vertical_fade_texture(top_color: Color) -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.86, 1.0])
	gradient.colors = PackedColorArray([
		Color(top_color.r, top_color.g, top_color.b, 0.0),
		Color(top_color.r, top_color.g, top_color.b, 0.18),
		Color(top_color.r, top_color.g, top_color.b, 0.96),
	])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_LINEAR
	texture.fill_from = Vector2(0.0, 0.0)
	texture.fill_to = Vector2(0.0, 1.0)
	texture.width = 8
	texture.height = 256
	return texture
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = 128
	texture.height = 128
	return texture


func _preview_vignette_texture() -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.72, 1.0])
	gradient.colors = PackedColorArray([
		Color(0.0, 0.0, 0.0, 0.0),
		Color(0.0, 0.0, 0.0, 0.0),
		Color(0.004, 0.008, 0.016, 0.5),
	])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 1.0)
	texture.width = 128
	texture.height = 128
	return texture


func _on_preview_stage_resized() -> void:
	if preview_round_material != null and preview_stage != null:
		preview_round_material.set_shader_parameter("rect_size", preview_stage.size)
	# The camera distance depends on the portrait aspect: reframe, then render.
	_frame_preview_camera()
	_mark_preview_dirty()
	# The SubViewport takes its new size one frame after this Control, and the fit
	# projects through that camera: fit again once the window really has it.
	if not preview_refit_queued:
		preview_refit_queued = true
		_refit_preview_after_layout()


func _refit_preview_after_layout() -> void:
	await get_tree().process_frame
	preview_refit_queued = false
	if not is_instance_valid(self) or preview_hero == null or not is_instance_valid(preview_hero):
		return
	_frame_preview_camera()
	var moved := _fit_preview_hero_to_frame()
	# The fit rescales the hero, and the in-hand offset is stored in world units:
	# without a re-seat the grip drifts away from the palm by the scale ratio
	# (a 19 % fit on the warrior moves a staff several centimetres). Idempotent.
	if _snap_preview_weapon_to_hand():
		moved = true
	if moved:
		_mark_preview_dirty()


func _build_player_menu() -> void:
	player_menu_overlay = ColorRect.new()
	player_menu_overlay.name = "PlayerMenuOverlay"
	player_menu_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	player_menu_overlay.color = Color(0.005, 0.008, 0.018, 0.86)
	# A full-screen modal: it must eat clicks, otherwise the lobby strip
	# (МАГАЗИН/ПРАВИЛА/шестерёнка) stays clickable through the inventory and
	# opens a panel under it (shop z=20 < inventory z=30).
	player_menu_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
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
	var title := _make_label("ИНВЕНТАРЬ", 25, GOLD)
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

	# A real box container, not hand-placed anchors: the three columns can no
	# longer grow into each other when a minimum width is bigger than its share
	# (that is what pushed «СКИНЫ» over the showcase on a 1168x540 phone).
	var columns := HBoxContainer.new()
	columns.name = "PlayerMenuColumns"
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 8 if DeviceProfile.mobile_ui else 12)
	columns.mouse_filter = Control.MOUSE_FILTER_PASS
	layout.add_child(columns)

	var profile_panel := PanelContainer.new()
	profile_panel.name = "PlayerMenuProfile"
	_place_inventory_column(profile_panel, 1.45, 300 if DeviceProfile.mobile_ui else 320)
	profile_panel.clip_contents = true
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
	# Balance: one quiet line right under the title. The nickname lives in the
	# lobby header now, so the inventory only shows the shards the player owns.
	var balance_row := HBoxContainer.new()
	balance_row.name = "MenuBalanceRow"
	# Centered as one block (icon + text) across the profile column, so the line
	# reads as a caption and does not shift when the shard count grows.
	balance_row.alignment = BoxContainer.ALIGNMENT_CENTER
	balance_row.add_theme_constant_override("separation", 6)
	profile_content.add_child(balance_row)
	# The scroll viewport is one scrollbar narrower than the column, so a centred
	# row would sit half a scrollbar left of the column's centre line. This
	# invisible leading gutter takes the scrollbar width back.
	var balance_gutter := Control.new()
	balance_gutter.name = "MenuBalanceGutter"
	balance_gutter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	balance_gutter.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	balance_row.add_child(balance_gutter)
	menu_balance_gutter = balance_gutter
	balance_row.resized.connect(_fit_menu_balance_gutter)
	profile_scroll.resized.connect(_fit_menu_balance_gutter)
	profile_scroll.get_v_scroll_bar().visibility_changed.connect(_fit_menu_balance_gutter)
	var balance_icon := _shard_icon(22 if DeviceProfile.mobile_ui else 20)
	balance_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	balance_row.add_child(balance_icon)
	menu_shard_label = _make_label("Баланс: 0", 22 if DeviceProfile.mobile_ui else 20, Color(0.43, 0.84, 1.0))
	menu_shard_label.name = "MenuShardLabel"
	menu_shard_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	menu_shard_label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	balance_row.add_child(menu_shard_label)
	var profile_divider := ColorRect.new()
	profile_divider.custom_minimum_size = Vector2(0, 1)
	profile_divider.color = Color(GOLD.r, GOLD.g, GOLD.b, 0.32)
	profile_content.add_child(profile_divider)
	menu_level_label = _make_label("Уровень 1", 19, PALE)
	menu_level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	profile_content.add_child(menu_level_label)
	# «Сменить ник» was lost when the nick moved to the lobby header, which
	# left _open_nickname_popup() unreachable. The inventory is the player's
	# control panel, so the button lives here and is visible on every platform:
	# a VK/OK account can rename through the server as well (the platform nick
	# is only the first one).
	var nickname_button := _make_action_button("Сменить ник", false)
	nickname_button.name = "NicknameChangeButton"
	nickname_button.custom_minimum_size = Vector2(0, 38)
	nickname_button.add_theme_font_size_override("font_size", _fs(14))
	nickname_button.pressed.connect(_open_nickname_popup)
	profile_content.add_child(nickname_button)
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
	_place_inventory_column(hero_panel, 1.0, 230 if DeviceProfile.mobile_ui else 280)
	hero_panel.clip_contents = true
	hero_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.57, 0.48, 0.31, 0.8), Color(0.025, 0.032, 0.05, 0.98)))
	columns.add_child(hero_panel)
	player_menu_hero = hero_panel
	var hero_content := VBoxContainer.new()
	hero_content.add_theme_constant_override("separation", 6)
	hero_panel.add_child(hero_content)
	var hero_selector := HBoxContainer.new()
	hero_selector.name = "HeroSelector"
	hero_selector.alignment = BoxContainer.ALIGNMENT_CENTER
	hero_selector.add_theme_constant_override("separation", 8)
	hero_content.add_child(hero_selector)
	var previous_hero_button := _make_action_button("<", false)
	previous_hero_button.name = "PreviousHeroButton"
	previous_hero_button.custom_minimum_size = Vector2(36, 36) if DeviceProfile.mobile_ui else Vector2(46, 40)
	previous_hero_button.add_theme_font_size_override("font_size", _fs(18) if DeviceProfile.mobile_ui else _fs(22))
	_apply_compact_action_style(previous_hero_button, previous_hero_button.custom_minimum_size)
	previous_hero_button.pressed.connect(_cycle_selected_hero.bind(-1))
	hero_selector.add_child(previous_hero_button)
	menu_hero_name_label = _make_label("ВОИН", 20, PALE)
	menu_hero_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hero_selector.add_child(menu_hero_name_label)
	var next_hero_button := _make_action_button(">", false)
	next_hero_button.name = "NextHeroButton"
	next_hero_button.custom_minimum_size = Vector2(36, 36) if DeviceProfile.mobile_ui else Vector2(46, 40)
	next_hero_button.add_theme_font_size_override("font_size", _fs(18) if DeviceProfile.mobile_ui else _fs(22))
	_apply_compact_action_style(next_hero_button, next_hero_button.custom_minimum_size)
	next_hero_button.pressed.connect(_cycle_selected_hero.bind(1))
	hero_selector.add_child(next_hero_button)
	var portrait_frame := PanelContainer.new()
	portrait_frame.name = "HeroPreviewFrame"
	portrait_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var portrait_style := _panel_style(Color(0.95, 0.76, 0.38, 0.42), Color(0.02, 0.03, 0.05, 1.0))
	portrait_style.set_corner_radius_all(12)
	portrait_style.set_content_margin_all(2)
	portrait_frame.add_theme_stylebox_override("panel", portrait_style)
	hero_content.add_child(portrait_frame)
	var portrait_content := VBoxContainer.new()
	portrait_content.add_theme_constant_override("separation", 0)
	portrait_frame.add_child(portrait_content)

	# 2D backdrop layers (gradient, light pool, vignette) sit behind the
	# transparent SubViewport. All of them share one rounded-corner material, so
	# the 3D window never shows square corners inside the gold frame.
	preview_stage = Control.new()
	preview_stage.name = "HeroPreviewStage"
	preview_stage.custom_minimum_size = Vector2(0, 210 if DeviceProfile.mobile_ui else 300)
	preview_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait_content.add_child(preview_stage)
	preview_round_material = ShaderMaterial.new()
	preview_round_material.shader = load("res://shaders/card_portrait.gdshader") as Shader
	preview_round_material.set_shader_parameter("rect_size", Vector2(330.0, 440.0))
	preview_round_material.set_shader_parameter("corner_px", 9.0)
	var backdrop := TextureRect.new()
	backdrop.name = "PreviewBackdrop"
	backdrop.texture = _preview_backdrop_texture()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_SCALE
	backdrop.material = preview_round_material
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_stage.add_child(backdrop)
	var pool := TextureRect.new()
	pool.name = "PreviewLightPool"
	pool.texture = _preview_pool_texture()
	pool.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pool.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pool.stretch_mode = TextureRect.STRETCH_SCALE
	pool.material = preview_round_material
	pool.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_stage.add_child(pool)
	var preview_container := SubViewportContainer.new()
	preview_container.name = "SelectedHeroPreview"
	preview_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	preview_container.stretch = true
	preview_container.material = preview_round_material
	preview_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_stage.add_child(preview_container)
	var vignette := TextureRect.new()
	vignette.name = "PreviewVignette"
	vignette.texture = _preview_vignette_texture()
	vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vignette.stretch_mode = TextureRect.STRETCH_SCALE
	vignette.material = preview_round_material
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_stage.add_child(vignette)
	preview_stage.resized.connect(_on_preview_stage_resized)

	# Caption under the showcase: the equipped skin (or the base look) and its
	# rarity. One line each, no extra buttons.
	var caption_divider := ColorRect.new()
	caption_divider.name = "PreviewCaptionDivider"
	caption_divider.custom_minimum_size = Vector2(0, 1)
	caption_divider.color = Color(GOLD.r, GOLD.g, GOLD.b, 0.22)
	portrait_content.add_child(caption_divider)
	var caption := VBoxContainer.new()
	caption.name = "HeroPreviewCaption"
	caption.add_theme_constant_override("separation", 0)
	var caption_margin := MarginContainer.new()
	caption_margin.add_theme_constant_override("margin_left", 6)
	caption_margin.add_theme_constant_override("margin_right", 6)
	caption_margin.add_theme_constant_override("margin_top", 3)
	caption_margin.add_theme_constant_override("margin_bottom", 2)
	caption_margin.add_child(caption)
	portrait_content.add_child(caption_margin)
	preview_name_label = _make_label("Воин", 15, PALE)
	preview_name_label.name = "PreviewSkinName"
	preview_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	preview_name_label.clip_text = true
	preview_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	preview_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.add_child(preview_name_label)
	preview_rarity_label = _make_label("СВЕТ", 11, GOLD)
	preview_rarity_label.name = "PreviewSkinRarity"
	preview_rarity_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	preview_rarity_label.clip_text = true
	preview_rarity_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	preview_rarity_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_rarity_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.add_child(preview_rarity_label)

	preview_viewport = SubViewport.new()
	preview_viewport.name = "HeroPreviewViewport"
	preview_viewport.own_world_3d = true
	preview_viewport.transparent_bg = true
	preview_viewport.msaa_3d = Viewport.MSAA_2X
	# The preview is a static posed model. Render it once per change instead of
	# re-rendering the whole mini-scene every frame (phone heat in the lobby).
	preview_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	preview_container.add_child(preview_viewport)
	preview_root = Node3D.new()
	preview_root.name = "PreviewRoot"
	preview_viewport.add_child(preview_root)
	_build_hero_preview_stage()

	var wardrobe_panel := PanelContainer.new()
	wardrobe_panel.name = "PlayerMenuWardrobe"
	_place_inventory_column(wardrobe_panel, 1.15, 240 if DeviceProfile.mobile_ui else 280)
	wardrobe_panel.clip_contents = true
	wardrobe_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.4, 0.48, 0.63, 0.8), Color(0.045, 0.055, 0.085, 0.97)))
	columns.add_child(wardrobe_panel)
	player_menu_wardrobe = wardrobe_panel
	var wardrobe_content := VBoxContainer.new()
	wardrobe_content.add_theme_constant_override("separation", 6)
	wardrobe_panel.add_child(wardrobe_content)
	inventory_scroll = TOUCH_SCROLL.new()
	inventory_scroll.name = "InventoryScroll"
	inventory_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inventory_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# A couple of pixels of gutter around the grid: the hover lift grows the
	# card by 2 % and must not be cut by the scroll rect.
	var inventory_margin := MarginContainer.new()
	inventory_margin.name = "InventoryMargin"
	inventory_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inventory_margin.add_theme_constant_override("margin_left", 3)
	inventory_margin.add_theme_constant_override("margin_right", 3)
	inventory_margin.add_theme_constant_override("margin_top", 4)
	inventory_margin.add_theme_constant_override("margin_bottom", 14)
	var inventory_sections := VBoxContainer.new()
	inventory_sections.name = "InventorySections"
	inventory_sections.add_theme_constant_override("separation", 8)
	inventory_margin.add_child(inventory_sections)
	inventory_scroll.add_child(inventory_margin)
	wardrobe_content.add_child(inventory_scroll)
	if DeviceProfile.mobile_ui:
		# Short phone screens cut the third card row at the scroll edge; fade it
		# into the panel so the cut reads as "scroll for more", not as a bug.
		var bottom_fade := TextureRect.new()
		bottom_fade.name = "InventoryBottomFade"
		bottom_fade.texture = _vertical_fade_texture(Color(0.045, 0.055, 0.085, 1.0))
		bottom_fade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bottom_fade.stretch_mode = TextureRect.STRETCH_SCALE
		bottom_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		wardrobe_panel.add_child(bottom_fade)
	# Two separate sections: skins first (the preview above shows them), then
	# weapons. Two columns on every layout keep each card readable and whole.
	skins_inventory_grid = _make_inventory_section(inventory_sections, "СКИНЫ")
	weapons_inventory_grid = _make_inventory_section(inventory_sections, "ОРУЖИЕ")
	var skins_grid := skins_inventory_grid
	var weapons_grid := weapons_inventory_grid
	# Скины: базовый образ класса + классовые скины. The title is the base
	# body's name («Маг»), the second line its side, like the showcase caption.
	var default_skin_entry := _make_inventory_card(
		"DefaultSkinCard", null, HERO_NAMES[selected_class], "СВЕТ", Color(0.62, 0.68, 0.78)
	)
	skins_grid.add_child(default_skin_entry["card"])
	default_skin_card = default_skin_entry["card"]
	default_skin_icon = default_skin_entry["image"]
	default_skin_name = default_skin_entry["name"]
	default_skin_meta = default_skin_entry["meta"]
	default_skin_status = default_skin_entry["status"]
	default_skin_button = default_skin_entry["button"]
	default_skin_button.pressed.connect(_on_default_skin_pressed)
	for skin_id in SkinCatalog.wardrobe_ids():
		var skin_item := SkinCatalog.get_item(int(skin_id))
		if skin_item.is_empty():
			continue
		var skin_id_int := int(skin_id)
		var skin_art_path := String(skin_item.get("card", skin_item.get("icon", "")))
		# Name on the first line, side on the second — the same two lines as the
		# showcase caption, so a card never reads «Легенда» where the side goes.
		var skin_dark := String(skin_item.get("side", "")) == SkinCatalog.SIDE_DARK
		var skin_meta := "ТЬМА" if skin_dark else "СВЕТ"
		var skin_meta_color: Color = Color(0.78, 0.55, 1.0) if skin_dark else RARITY_COLORS.get("Скин", GOLD)
		var skin_entry := _make_inventory_card(
			"SkinCard%d" % skin_id_int,
			load(skin_art_path) as Texture2D,
			String(skin_item["name"]),
			skin_meta,
			skin_meta_color
		)
		var skin_card: PanelContainer = skin_entry["card"]
		skins_grid.add_child(skin_card)
		var skin_button: Button = skin_entry["button"]
		skin_button.name = "SkinInventoryButton%d" % skin_id_int
		skin_button.pressed.connect(_on_inventory_skin_pressed.bind(skin_id_int))
		skin_inventory_statuses[skin_id_int] = skin_entry["status"]
		skin_inventory_buttons[skin_id_int] = skin_button
		skin_inventory_cards[skin_id_int] = skin_card
		skin_card.tooltip_text = String(skin_item["name"])
	# Оружие: стандартное + купленные классовые предметы.
	var default_weapon_entry := _make_inventory_card(
		"DefaultWeaponCard", _weapon_card_icon(0), "Стандарт", "Базовое", Color(0.62, 0.68, 0.78)
	)
	default_weapon_entry["card"].set_meta("weapon_icon_key", _weapon_icon_key(0, selected_class))
	weapons_grid.add_child(default_weapon_entry["card"])
	default_weapon_card = default_weapon_entry["card"]
	default_weapon_icon = default_weapon_entry["image"]
	default_weapon_status = default_weapon_entry["status"]
	default_weapon_button = default_weapon_entry["button"]
	default_weapon_button.pressed.connect(_on_default_weapon_pressed)
	for item_id in WeaponCatalog.ORDER:
		var weapon_id := int(item_id)
		var weapon_item := WeaponCatalog.get_item(weapon_id)
		if weapon_item.is_empty():
			continue
		var weapon_name_full := String(weapon_item["name"])
		var weapon_entry := _make_inventory_card(
			"LegendaryWeapon%d" % weapon_id,
			_weapon_card_icon(weapon_id),
			String(SHORT_ITEM_NAMES.get(weapon_name_full, weapon_name_full)),
			String(SHORT_RARITY.get(String(weapon_item.get("rarity", "")), weapon_item.get("rarity", "Оружие"))),
			_rarity_color(String(weapon_item.get("rarity", "")))
		)
		var weapon_card: PanelContainer = weapon_entry["card"]
		weapon_card.set_meta("weapon_icon_key", _weapon_icon_key(weapon_id, selected_class))
		weapons_grid.add_child(weapon_card)
		var weapon_button: Button = weapon_entry["button"]
		weapon_button.name = "WeaponInventoryButton%d" % weapon_id
		weapon_button.pressed.connect(_on_inventory_weapon_pressed.bind(weapon_id))
		weapon_inventory_statuses[weapon_id] = weapon_entry["status"]
		weapon_inventory_buttons[weapon_id] = weapon_button
		weapon_inventory_cards[weapon_id] = weapon_card
		weapon_card.tooltip_text = weapon_name_full
	# Крылья временно убраны из инвентаря.
	_finish_player_menu_layout()
	_refresh_player_menu()


func _place_inventory_column(panel: PanelContainer, ratio: float, min_width: float) -> void:
	# Column width is a share of the free row plus a floor, so a narrow phone
	# shortens the columns instead of stacking one on top of the next.
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = ratio
	panel.custom_minimum_size = Vector2(min_width, 0)


func _finish_player_menu_layout() -> void:
	# Keep the report and close buttons in the inventory header. The old code
	# reparented them to the full-screen overlay with hand-made offsets, which
	# made them drift outside the panel on different aspect ratios. The shop
	# keeps its buttons in the header; do the same here.
	return


func _build_hero_preview_stage() -> void:
	if preview_root == null:
		return
	# Keep the ambient low (0.34): the warm key, cold fill and teal rim should do
	# the modelling, not a flat ambient wash.
	var environment := Environment.new()
	environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.56, 0.67, 0.9)
	environment.ambient_light_energy = 0.34
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = 1.04
	var world := WorldEnvironment.new()
	world.name = "PreviewEnvironment"
	world.environment = environment
	preview_root.add_child(world)

	# Warm key from the front-left. Shadows stay off: the micro-scene (a 0.6 m
	# plinth, a 1.7 m hero) makes the directional shadow map produce acne on the
	# face, hat and shoulder plates however the bias is tuned, and the preview
	# already has a baked contact shadow on the riser (`preview_contact_shadow`).
	var key := DirectionalLight3D.new()
	key.name = "PreviewKeyLight"
	key.light_color = Color(1.0, 0.87, 0.68)
	key.light_energy = 1.9
	key.rotation_degrees = Vector3(-44.0, -34.0, 0.0)
	key.shadow_enabled = false
	preview_root.add_child(key)
	# Cold fill from the front-right keeps the dark side readable.
	var fill := DirectionalLight3D.new()
	fill.name = "PreviewFillLight"
	fill.light_color = Color(0.52, 0.7, 1.0)
	fill.light_energy = 0.8
	fill.rotation_degrees = Vector3(-14.0, 64.0, 0.0)
	preview_root.add_child(fill)
	# Teal rim from behind separates the silhouette from the blue backdrop.
	var rim := DirectionalLight3D.new()
	rim.name = "PreviewRimLight"
	rim.light_color = Color(0.4, 0.86, 0.88)
	rim.light_energy = 1.15
	rim.rotation_degrees = Vector3(-8.0, 170.0, 0.0)
	preview_root.add_child(rim)

	# Additive ground pool: no rim, no edge, it dissolves into the gradient.
	var pool := MeshInstance3D.new()
	pool.name = "PreviewLightPool3D"
	var pool_mesh := PlaneMesh.new()
	pool_mesh.size = Vector2(7.5, 7.5)
	pool.mesh = pool_mesh
	pool.position.y = -0.004
	var pool_material := ShaderMaterial.new()
	pool_material.shader = load("res://shaders/soft_ground_glow.gdshader") as Shader
	pool_material.set_shader_parameter("glow_color", Color(0.2, 0.33, 0.62, 0.45))
	pool_material.set_shader_parameter("intensity", 0.5)
	pool_material.set_shader_parameter("ring_bias", 0.0)
	pool_material.set_shader_parameter("inner_fade", 0.5)
	pool_material.set_shader_parameter("pulse_speed", 0.0)
	pool_material.set_shader_parameter("pulse_amount", 0.0)
	pool.material_override = pool_material
	preview_root.add_child(pool)

	# Small riser with a gold rim instead of the old wide grey pancake.
	var riser := MeshInstance3D.new()
	riser.name = "PreviewRiser"
	var riser_mesh := CylinderMesh.new()
	riser_mesh.top_radius = 0.58
	riser_mesh.bottom_radius = 0.64
	riser_mesh.height = 0.05
	riser_mesh.radial_segments = 48
	riser_mesh.rings = 1
	riser.mesh = riser_mesh
	riser.position.y = 0.0
	var riser_material := StandardMaterial3D.new()
	riser_material.albedo_color = Color(0.17, 0.21, 0.29)
	riser_material.albedo_texture = _preview_riser_texture()
	riser_material.roughness = 0.85
	riser_material.metallic = 0.0
	riser.material_override = riser_material
	preview_root.add_child(riser)
	var gold_rim := MeshInstance3D.new()
	gold_rim.name = "PreviewGoldRim"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.568
	torus.outer_radius = 0.592
	torus.rings = 64
	torus.ring_segments = 8
	gold_rim.mesh = torus
	gold_rim.position.y = 0.026
	var gold_material := StandardMaterial3D.new()
	gold_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gold_material.albedo_color = Color(0.95, 0.76, 0.38)
	gold_rim.material_override = gold_material
	preview_root.add_child(gold_rim)

	# Soft contact shadow on the riser. The flat box is 2 mm thick, so it never
	# z-fights a zero-thickness quad against the plinth, and the multiply blend
	# works on low/medium where the arena has no real shadows.
	var contact := MeshInstance3D.new()
	contact.name = "PreviewContactShadow"
	var contact_mesh := BoxMesh.new()
	contact_mesh.size = Vector3(0.82, 0.002, 0.82)
	contact.mesh = contact_mesh
	contact.position.y = 0.0265
	var contact_material := ShaderMaterial.new()
	# blend_mul darkens the plinth without touching its alpha, so the shadow
	# survives the transparent SubViewport on every renderer. The shader is
	# warmed with the arena shaders in warmup_flow.gd.
	var contact_shader := load("res://shaders/preview_contact_shadow.gdshader") as Shader
	contact_material.shader = contact_shader
	contact_material.set_shader_parameter("strength", 0.6)
	contact_material.set_shader_parameter("inner", 0.12)
	contact_material.set_shader_parameter("outer", 0.95)
	contact.material_override = contact_material
	preview_root.add_child(contact)

	preview_camera = Camera3D.new()
	preview_camera.name = "PreviewCamera"
	preview_camera.fov = 29.0
	preview_camera.near = 0.05
	preview_camera.far = 20.0
	preview_camera.look_at_from_position(Vector3(0.0, 1.15, 4.8), Vector3(0.0, 1.0, 0.0), Vector3.UP)
	preview_root.add_child(preview_camera)
	preview_camera.current = true


## 0 = Light, 1 = Dark. `HeroUnit.setup` and `SkinCatalog.effective_skin_id`
## both take the team number, while the wardrobe stores the side string.
func _preview_team() -> int:
	return 1 if preview_side == SkinCatalog.SIDE_DARK else 0


## The body the stand shows: the chosen side's slot of the selected class,
## resolved through the same side rule the battle uses. 0 = that side's base rig.
func _preview_skin_id() -> int:
	var character_key := WeaponCatalog.class_key(selected_class)
	if character_key.is_empty():
		return 0
	return SkinCatalog.effective_skin_id(
		MetaProgression.get_equipped_skin(character_key, preview_side),
		_preview_team(),
		selected_class
	)


## The body the lobby showcase wears: the side the wardrobe was left on when it
## handed one over, otherwise the look the player equipped last (old behaviour).
## Battle never calls this: it asks for the slot its team wears.
func _lobby_skin_id() -> int:
	var character_key := WeaponCatalog.class_key(selected_class)
	if character_key.is_empty():
		return 0
	if lobby_side.is_empty():
		return MetaProgression.get_equipped_skin(character_key)
	return SkinCatalog.effective_skin_id(
		MetaProgression.get_equipped_skin(character_key, lobby_side),
		1 if lobby_side == SkinCatalog.SIDE_DARK else 0,
		selected_class
	)


## Follow the class change: the stand starts on the side of the skin the player
## equipped last for that hero (0 / Light skins -> Light).
func _sync_preview_side() -> void:
	var character_key := WeaponCatalog.class_key(selected_class)
	if character_key.is_empty():
		preview_side = SkinCatalog.SIDE_LIGHT
		return
	preview_side = SkinCatalog.side_of(MetaProgression.get_equipped_skin(character_key))


## The body a shop tab sells for. The tab can be a different hero than the one
## on the stand, so `_preview_skin_id()` would read the wrong class: use the
## skin equipped for that hero and the side that skin belongs to.
func _shop_skin_id_for_class(hero_class: int) -> int:
	var character_key := WeaponCatalog.class_key(hero_class)
	if character_key.is_empty():
		return 0
	var equipped := MetaProgression.get_equipped_skin(character_key)
	var team := 1 if SkinCatalog.side_of(equipped) == SkinCatalog.SIDE_DARK else 0
	return SkinCatalog.effective_skin_id(equipped, team, hero_class)


func _refresh_hero_preview() -> void:
	if preview_root == null:
		return
	var character_key: String = ["warrior", "mage", "fairy"][selected_class]
	var skin_id := _preview_skin_id()
	var signature := "%d:%d:%d:%d" % [
		selected_class, _preview_team(),
		MetaProgression.get_equipped_weapon(character_key), skin_id,
	]
	var skin_signature := "%d:%d:%d" % [selected_class, _preview_team(), skin_id]
	_refresh_preview_caption(skin_id)
	if preview_hero != null and is_instance_valid(preview_hero) and preview_class == selected_class and preview_skin_signature == skin_signature:
		# Same model/skin, only the weapon changed. Re-applying the gear is much
		# cheaper than freeing and reloading the whole rig (legendary equip
		# used to hitch for about a second).
		preview_weapon_signature = signature
		preview_hero.refresh_equipped_gear()
		_pose_preview_held_weapon()
		_frame_preview_camera()
		_fit_preview_hero_to_frame()
		_snap_preview_weapon_to_hand()
		_mark_preview_dirty()
		_keep_preview_gear_above_plinth()
		return
	preview_class = selected_class
	preview_weapon_signature = signature
	preview_skin_signature = skin_signature
	if preview_hero != null and is_instance_valid(preview_hero):
		preview_hero.queue_free()
	preview_hero = HeroUnit.new()
	preview_root.add_child(preview_hero)
	# The body is read inside setup(), so the side's skin must be set first.
	preview_hero.preview_skin_id = skin_id
	preview_hero.setup(null, selected_class, _preview_team(), false)
	preview_hero.set_physics_process(false)
	preview_hero.set_preview_mode(true)
	# Feet rest on the riser (top at y = +0.025).
	preview_hero.position = Vector3(0.0, 0.025, 0.0)
	# 3/4 turn: the model faces the camera but the sword hand comes forward.
	preview_hero.visual.rotation.y = PI - deg_to_rad(26.0)
	var preview_scale := float([1.0, 0.8, 0.78][selected_class])
	preview_hero.scale = Vector3.ONE * preview_scale
	preview_hero.pose_preview_idle()
	preview_hero.health_back.visible = false
	preview_hero.health_fill.visible = false
	preview_hero.health_label.visible = false
	preview_hero.name_label.visible = false
	var ring := preview_hero.visual.get_node_or_null("TeamRing")
	if ring != null:
		ring.visible = false
	_pose_preview_held_weapon()
	# Camera first (it no longer depends on the hero), then fit the rig to that
	# fixed frame and seat it on the plinth. Flipping heroes keeps both.
	_frame_preview_camera()
	_fit_preview_hero_to_frame()
	_snap_preview_weapon_to_hand()
	_mark_preview_dirty()
	_keep_preview_gear_above_plinth()


## The neutral `Idle` clip hangs both arms. On the showcase plinth that made the
## huntress's crossbow sink through the podium (1H -0.14, 2H -0.31 against a
## plinth top of +0.025) and turned the mage's staff across the chest instead of
## showing it like its card. The preview holds a class combat clip — the same
## grip players see in a match: ranged aim for the huntress, the raised-staff
## cast for the mage. The mage has to cast: held upright next to the body the
## staff's tip crossed the wide hat brim. Bows sit in the off hand and keep the
## neutral pose.
func _pose_preview_held_weapon() -> void:
	if preview_hero == null or not is_instance_valid(preview_hero):
		return
	var clip := ""
	var hold := 0.45
	match selected_class:
		1:
			clip = "Spellcast_Raise"
			hold = 0.2
		2:
			if MetaProgression.get_equipped_weapon("fairy") >= 4:
				return
			clip = "1H_Ranged_Aiming"
		_:
			return
	var player := preview_hero.anim_player
	if player == null or not is_instance_valid(player) or not player.has_animation(clip):
		return
	player.play(clip)
	var anim := player.get_animation(clip)
	var length := 0.9
	if anim != null:
		length = maxf(anim.length, 0.01)
	player.seek(clampf(hold, 0.0, maxf(length - 0.05, 0.0)), true)
	player.pause()
	preview_hero.current_anim = "idle"


const PREVIEW_PLINTH_TOP := 0.025
const PREVIEW_GEAR_CLEARANCE := 0.02
## Showcase hold. The catalogue rotation is tuned for the match camera behind the
## hero; the inventory camera looks at the front, and there an axe blade lands on
## the face while a staff shaft points at the lens (its cross-section is a gold
## blob in the fist). The preview therefore aims the model's long axis up and
## *outward from the body* — the direction from the hero's centre to the grip —
## so the silhouette leaves the head instead of crossing it, and tilts it this
## far from vertical so a held prop reads as a 3/4 view rather than a stick.
const PREVIEW_WEAPON_TILT_DEG := 34.0
## Small lean toward the lens so the weapon is not perfectly flat: it keeps the
## lit side visible without shrinking the silhouette.
const PREVIEW_WEAPON_LEAN_TO_CAMERA := 0.10
## On-screen height the weapon should take in the showcase (share of the frame):
## the catalogue scale factors differ 3x (staff 0.62, bow 1.43) and the old hold
## left the standard mage staff at 59 px, which read as "no weapon".
const PREVIEW_WEAPON_HEIGHT_SHARE := 0.60
const PREVIEW_WEAPON_MIN_SCALE := 0.85
const PREVIEW_WEAPON_MAX_SCALE := 1.85
## The weapon must stay this many pixels inside the showcase frame: a tip that
## leaves the window reads as a cropped model.
const PREVIEW_WEAPON_FRAME_MARGIN := 6.0

## Showcase portrait (bug 11). The camera frames a *fixed reference body*, never
## the current hero's bounds: before this, the camera height came from the live
## bounds, so the barbarian filled 83 % of the window, the mage 86 % and the
## winged huntress 107 % (cropped, 40 px lower feet), and every hero flip made
## the stand "jump". Measured body heights at the old preview scales: warrior
## 2.12 m (barbarian skin), mage 1.89 m, huntress 1.68 m; the widest silhouette
## is the huntress with her wings (1.90 m). The reference is the tallest body
## plus a little head-room, so a legendary staff tip still fits above the head.
const PREVIEW_REF_BODY_HEIGHT := 2.12
const PREVIEW_REF_BODY_WIDTH := 2.05
## Share of the showcase window the body silhouette takes (weapon excluded).
## The leftover is split as head/foot air by the 7° camera pitch.
const PREVIEW_BODY_SHARE := 0.78
## Row the bottom of the silhouette lands on, as a share of the window height
## below the plinth-centre row. The lowest *visible* pixel is a boot toe, not the
## plinth centre, and the classes touch the plinth at +0.22, -0.20 and +0.24 m
## (their silhouettes end ~3 px apart through this camera). Aligning the pixel
## row with a ≤1.5 cm world nudge is what keeps the feet from stepping up and
## down when the player flips heroes; 3 % is the measured offset of the natural
## bottom below the plinth centre at both showcase aspects.
const PREVIEW_BOTTOM_BIAS := 0.03
## Vertices sampled per surface while measuring the silhouette. The heaviest rig
## is ~9.4k vertices; a cap keeps a hero flip cheap without losing the extremes.
const PREVIEW_MEASURE_VERTICES := 3000
## A narrow window can run out of width before it runs out of height; the fit
## then stops growing the hero instead of cutting the wings off.
const PREVIEW_BODY_WIDTH_SHARE := 0.92


## The skeleton pose of `pose_preview_idle` reaches the bone attachments a frame
## later, so the first measure can still see the bind pose. Measure again once
## the pose is on screen, then:
##  * built-in gear that sinks is tilted about its grip (never translated);
##  * an external model is snapped into the palm — the catalogue offset is tuned
##    for the combat hand, and a showcase clip bends the wrist, so the shaft can
##    hang beside the fist;
##  * a model still under the plinth is raised as a last resort.
## Preview only.
func _keep_preview_gear_above_plinth() -> void:
	var ready: bool = await _await_preview_pose(2)
	if not ready:
		return
	var moved := _clear_preview_gear_floor()
	# The gear tilt moves bone-attached meshes, so the silhouette can settle a
	# centimetre lower than the first fit measured: reframe (the stage may have
	# been resized since), then re-fit and re-seat here.
	_frame_preview_camera()
	if _fit_preview_hero_to_frame():
		moved = true
	# The showcase clip reaches bone-attached meshes (the mage's robe hem and hat)
	# a few frames after `seek()`; measure once more so the frame holds the posed
	# silhouette and not the still one.
	ready = await _await_preview_pose(2)
	if not ready:
		return
	if _fit_preview_hero_to_frame():
		moved = true
	# The weapon goes last: it follows the hand, which the fit just moved.
	if _pose_preview_weapon_for_showcase():
		moved = true
	if _pose_preview_builtin_weapon_for_showcase():
		moved = true
	if _snap_preview_weapon_to_hand():
		moved = true
	if _size_preview_weapon_for_showcase():
		moved = true
	# Scaling is about the model origin, which the snap had put in the palm; snap
	# once more so a catalogue offset cannot slide the grip out of the fist.
	if _snap_preview_weapon_to_hand():
		moved = true
	preview_hero.call("_update_weapon_transform")
	if _lift_external_weapon_above_plinth():
		moved = true
	if not moved:
		return
	_mark_preview_dirty()


## Showcase hold for the model in the hand (bug: the weapon "did not display" in
## the inventory). Two things went wrong in the portrait: the catalogue rotation
## is tuned for the match camera *behind* the hero, so from the front an axe blade
## landed on the face and a staff shaft pointed at the lens (cross-section = a
## small gold blob in the fist), and the catalogue scale factors differ 3x, which
## left the standard mage staff 59 px tall. The silhouette fit and the camera
## deliberately measure the body without the weapon, so nothing else corrects it.
##
## This aims the model's long axis up and *outward from the body* — the screen
## direction from the hero's centre to the grip — tilted PREVIEW_WEAPON_TILT_DEG
## from vertical and leaning slightly toward the lens. The weapon keeps hanging on
## the same hand bone: only its orientation about the grip changes. Preview only;
## every gear refresh resets the turn and a match never sees it.
func _pose_preview_weapon_for_showcase() -> bool:
	if preview_hero == null or not is_instance_valid(preview_hero) or preview_camera == null:
		return false
	var weapon := preview_hero.weapon_instance as Node3D
	if weapon == null or not is_instance_valid(weapon) or not weapon.visible:
		return false
	# Measure from the catalogue orientation, never from the previous turn, so
	# repeated fits and refits converge instead of accumulating rotation.
	var changed := preview_hero.weapon_preview_turn != Basis.IDENTITY
	preview_hero.weapon_preview_turn = Basis.IDENTITY
	preview_hero.call("_update_weapon_transform")
	var axes := _preview_weapon_axes(weapon)
	var local_axis: Vector3 = axes.get("long", Vector3.ZERO)
	if local_axis == Vector3.ZERO:
		return changed
	var direction := (weapon.global_transform.basis * local_axis).normalized()
	var grip := weapon.global_position
	var target := _showcase_weapon_direction(grip, direction)
	var turn := direction.cross(target)
	if turn.length() > 0.0001:
		var aligned := Basis(turn.normalized(), direction.angle_to(target))
		preview_hero.weapon_preview_turn = aligned
		preview_hero.call("_update_weapon_transform")
		var aligned_area := _preview_weapon_screen_rect(weapon).get_area()
		# A blade or a bow is flat: the turn above only fixes the long axis, so the
		# prop can still show its edge (the battle axe read as a white pennant).
		# Try the flat-face roll too and keep whichever pose fills the frame more:
		# on some models (the short bow) rolling makes the silhouette smaller.
		var wide_world := (weapon.global_transform.basis
			* (axes.get("wide", Vector3.ZERO) as Vector3)).normalized()
		var rolled := _showcase_weapon_roll(aligned, target, wide_world)
		preview_hero.weapon_preview_turn = rolled
		preview_hero.call("_update_weapon_transform")
		var rolled_area := _preview_weapon_screen_rect(weapon).get_area()
		if rolled_area <= aligned_area * 1.10:
			preview_hero.weapon_preview_turn = aligned
	preview_hero.call("_update_weapon_transform")
	return true


## Where the weapon should point in the showcase: up, tilted away from the body
## (the hand is off-centre, so "away" is the sign of the grip's screen x against
## the hero's) and a touch toward the camera.
func _showcase_weapon_direction(grip: Vector3, current_axis: Vector3) -> Vector3:
	var camera_basis := preview_camera.global_transform.basis
	var up := camera_basis.y.normalized()
	var right := camera_basis.x.normalized()
	var forward := -camera_basis.z.normalized()
	var hero_centre := preview_hero.global_transform.origin + Vector3(0.0, 1.0, 0.0)
	var grip_screen := preview_camera.unproject_position(grip)
	var hero_screen := preview_camera.unproject_position(hero_centre)
	var outward_sign := 1.0 if grip_screen.x >= hero_screen.x else -1.0
	var outward := right * outward_sign
	# If the hand is almost dead-centre, tilt to the side the weapon already
	# leans to so the turn stays the smallest one.
	if absf(grip_screen.x - hero_screen.x) < 4.0:
		if current_axis.dot(right) < 0.0:
			outward = -right
	return (up * cos(deg_to_rad(PREVIEW_WEAPON_TILT_DEG))
		+ outward * sin(deg_to_rad(PREVIEW_WEAPON_TILT_DEG))
		+ forward * PREVIEW_WEAPON_LEAN_TO_CAMERA).normalized()


## Built-in rig weapons (the warrior's sword/axe, the huntress's crossbow) are
## not catalogue models: they are meshes the character rig ships, parented to the
## hand bone. The same showcase problem applies — the stock hold points the blade
## straight out to the side and half of it leaves the portrait — so they get the
## same turn, applied about the palm (the bone origin), which keeps the hilt in
## the fist. The original transform is cached, so re-entering the wardrobe does
## not accumulate rotation. Preview only.
func _pose_preview_builtin_weapon_for_showcase() -> bool:
	if preview_hero == null or not is_instance_valid(preview_hero) or preview_camera == null:
		return false
	var gear := preview_hero.weapon_attachment as Node3D
	if gear == null or not is_instance_valid(gear) or not gear.visible:
		return false
	if gear == preview_hero.weapon_instance:
		return false
	if not gear.has_meta("preview_base_global"):
		gear.set_meta("preview_base_global", gear.global_transform)
	var base: Transform3D = gear.get_meta("preview_base_global")
	var hand := gear.get_parent() as Node3D
	if hand == null:
		return false
	var palm := hand.global_position
	var axes := _preview_weapon_axes(gear)
	var axis: Vector3 = axes.get("long", Vector3.ZERO)
	if axis == Vector3.ZERO:
		return false
	var direction := (base.basis * axis).normalized()
	var target := _showcase_weapon_direction(palm, direction)
	var rotation := Basis.IDENTITY
	var turn := direction.cross(target)
	if turn.length() > 0.0001:
		rotation = Basis(turn.normalized(), direction.angle_to(target))
		var wide_world := (base.basis * (axes.get("wide", Vector3.ZERO) as Vector3)).normalized()
		var aligned := rotation
		var rolled := _showcase_weapon_roll(aligned, target, wide_world)
		gear.global_transform = _rotate_about(base, palm, aligned)
		var aligned_area := _preview_weapon_screen_rect(gear).get_area()
		gear.global_transform = _rotate_about(base, palm, rolled)
		var rolled_area := _preview_weapon_screen_rect(gear).get_area()
		if rolled_area > aligned_area * 1.10:
			rotation = rolled
		else:
			rotation = aligned
	gear.global_transform = _rotate_about(base, palm, rotation)
	return true


## Roll about the weapon's own long axis so its widest cross direction (blade
## width, bow arc) lies in the screen plane: a flat prop shown edge-on reads as a
## stick even when its silhouette is big enough. `wide_world` is that direction in
## world space *before* the turn; the roll is applied on top of `aligned`.
func _showcase_weapon_roll(aligned: Basis, target: Vector3, wide_world: Vector3) -> Basis:
	if wide_world == Vector3.ZERO:
		return aligned
	var forward := -preview_camera.global_transform.basis.z.normalized()
	var flat_target := target.cross(forward)
	if flat_target.length() < 0.05:
		return aligned
	flat_target = flat_target.normalized()
	var wide_after := (aligned * wide_world).normalized()
	var roll := atan2(wide_after.cross(flat_target).dot(target), wide_after.dot(flat_target))
	return Basis(target, roll) * aligned


## Sizes the held model so it reads in the portrait: grows it until it covers
## PREVIEW_WEAPON_HEIGHT_SHARE of the frame, but never past the frame edge and
## never past PREVIEW_WEAPON_MAX_SCALE (a legendary greatsword would otherwise
## swallow the hero). The grip stays on the palm: the scale is about the model
## origin, which `_snap_preview_weapon_to_hand` has just put in the hand.
func _size_preview_weapon_for_showcase() -> bool:
	if preview_hero == null or not is_instance_valid(preview_hero) or preview_camera == null:
		return false
	var weapon := preview_hero.weapon_instance as Node3D
	if weapon == null or not is_instance_valid(weapon) or not weapon.visible:
		return false
	var frame := Vector2(_preview_frame_width_px(), _preview_frame_height_px())
	if frame.x < 8.0 or frame.y < 8.0:
		return false
	# Always start from the catalogue scale: the loop has to converge to the same
	# size every time the wardrobe is reopened, not drift pass after pass.
	preview_hero.weapon_preview_scale = 1.0
	preview_hero.call("_update_weapon_transform")
	var scale := 1.0
	var floor_y := PREVIEW_PLINTH_TOP + PREVIEW_GEAR_CLEARANCE
	var changed := false
	for _pass in 8:
		var rect := _preview_weapon_screen_rect(weapon)
		if rect.size.y < 1.0:
			break
		var fits := rect.position.x >= PREVIEW_WEAPON_FRAME_MARGIN \
			and rect.position.y >= PREVIEW_WEAPON_FRAME_MARGIN \
			and rect.end.x <= frame.x - PREVIEW_WEAPON_FRAME_MARGIN \
			and rect.end.y <= frame.y - PREVIEW_WEAPON_FRAME_MARGIN
		var factor := 1.0
		# A prop that grows through the plinth would be lifted out of the hand by
		# `_lift_external_weapon_above_plinth`; shrink it instead, so the grip
		# stays on the palm.
		if _preview_weapon_shaft_min_y(weapon) < floor_y:
			factor = 0.88
		elif not fits:
			factor = 0.9
		else:
			var share := rect.size.y / frame.y
			if share < PREVIEW_WEAPON_HEIGHT_SHARE:
				factor = minf(PREVIEW_WEAPON_HEIGHT_SHARE / maxf(share, 0.01), 1.12)
		if absf(factor - 1.0) < 0.02:
			break
		scale = clampf(scale * factor, PREVIEW_WEAPON_MIN_SCALE, PREVIEW_WEAPON_MAX_SCALE)
		preview_hero.weapon_preview_scale = scale
		preview_hero.call("_update_weapon_transform")
		changed = true
	return changed


func _preview_weapon_screen_rect(weapon: Node3D) -> Rect2:
	var left := INF
	var top := INF
	var right := -INF
	var bottom := -INF
	var found := false
	var nodes: Array = []
	if weapon is MeshInstance3D:
		nodes.append(weapon)
	nodes.append_array(weapon.find_children("*", "MeshInstance3D", true, false))
	for node in nodes:
		var mesh := node as MeshInstance3D
		if mesh == null or mesh.mesh == null or not mesh.visible:
			continue
		var mesh_name := String(mesh.name)
		if mesh_name.contains("Glow") or mesh_name.contains("Halo"):
			continue
		var xform := mesh.global_transform
		for surface in mesh.mesh.get_surface_count():
			var arrays: Array = mesh.mesh.surface_get_arrays(surface)
			if arrays.size() <= Mesh.ARRAY_VERTEX:
				continue
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var step := maxi(1, vertices.size() / 2000)
			for index in range(0, vertices.size(), step):
				var world: Vector3 = xform * vertices[index]
				if preview_camera.is_position_behind(world):
					continue
				var screen := preview_camera.unproject_position(world)
				left = minf(left, screen.x)
				top = minf(top, screen.y)
				right = maxf(right, screen.x)
				bottom = maxf(bottom, screen.y)
				found = true
	if not found:
		return Rect2()
	return Rect2(Vector2(left, top), Vector2(right - left, bottom - top))


## Longest axis of the held model, in the weapon root's own space: the first
## principal component of its vertices. A staff is curved and a blade is offset
## from the grip, so the AABB is a bad guide (the old staff model measured almost
## square in its own box); PCA follows the shaft. Works for catalogue GLBs and
## scene models alike and does not trust a tuned rotation.
func _preview_weapon_long_axis(weapon: Node3D) -> Vector3:
	return _preview_weapon_axes(weapon).get("long", Vector3.ZERO)


## The two widest directions of the model in its own space: x = long axis (the
## shaft / blade length), y = the widest direction across it (the blade width, the
## bow's arc). The showcase needs both: the long axis goes up-and-out and the
## cross axis is turned to face the camera, otherwise a flat axe shows its edge
## and reads as a flag. z is the thin direction.
func _preview_weapon_axes(weapon: Node3D) -> Dictionary:
	var to_weapon := weapon.global_transform.affine_inverse()
	var points := PackedVector3Array()
	var nodes: Array = []
	# A built-in rig weapon is a MeshInstance3D itself, and `find_children` never
	# returns the root.
	if weapon is MeshInstance3D:
		nodes.append(weapon)
	nodes.append_array(weapon.find_children("*", "MeshInstance3D", true, false))
	for node in nodes:
		var mesh := node as MeshInstance3D
		if mesh == null or mesh.mesh == null:
			continue
		# Glow orbs/halos sit outside the model and must not define its axis.
		var mesh_name := String(mesh.name)
		if mesh_name.contains("Glow") or mesh_name.contains("Halo"):
			continue
		var xform := to_weapon * mesh.global_transform
		for surface in mesh.mesh.get_surface_count():
			var arrays: Array = mesh.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var step := maxi(1, vertices.size() / 2500)
			for index in range(0, vertices.size(), step):
				points.append(xform * vertices[index])
	if points.size() < 8:
		return {}
	var center := Vector3.ZERO
	for point in points:
		center += point
	center /= float(points.size())
	var xx := 0.0
	var xy := 0.0
	var xz := 0.0
	var yy := 0.0
	var yz := 0.0
	var zz := 0.0
	for point in points:
		var d := point - center
		xx += d.x * d.x
		xy += d.x * d.y
		xz += d.x * d.z
		yy += d.y * d.y
		yz += d.y * d.z
		zz += d.z * d.z
	# Seed with the longest box side so power iteration never lands on a
	# secondary (radial) component of a round shaft.
	var seed := Vector3.RIGHT
	if yy >= xx and yy >= zz:
		seed = Vector3.UP
	elif zz >= xx:
		seed = Vector3.BACK
	var axis := seed
	for _iteration in 24:
		var next := Vector3(
			xx * axis.x + xy * axis.y + xz * axis.z,
			xy * axis.x + yy * axis.y + yz * axis.z,
			xz * axis.x + yz * axis.y + zz * axis.z)
		if next.length() < 0.00001:
			return {}
		axis = next.normalized()
	var length := sqrt(maxf(xx * axis.x * axis.x + 2.0 * xy * axis.x * axis.y
		+ 2.0 * xz * axis.x * axis.z + yy * axis.y * axis.y
		+ 2.0 * yz * axis.y * axis.z + zz * axis.z * axis.z, 0.0))
	# Under ~2 cm of spread the model has no meaningful axis (a ring, an orb).
	if length < 0.02:
		return {}
	# Second component: the same matrix with the long axis removed, seeded across
	# it. That is the blade width / bow arc, the direction to face the camera.
	var wide_seed := Vector3.UP
	if absf(wide_seed.dot(axis)) > 0.9:
		wide_seed = Vector3.RIGHT
	wide_seed = (wide_seed - axis * wide_seed.dot(axis)).normalized()
	var wide := wide_seed
	for _iteration in 24:
		var full := Vector3(
			xx * wide.x + xy * wide.y + xz * wide.z,
			xy * wide.x + yy * wide.y + yz * wide.z,
			xz * wide.x + yz * wide.y + zz * wide.z)
		var next := full - axis * full.dot(axis)
		if next.length() < 0.00001:
			break
		wide = next.normalized()
	return {"long": axis, "wide": wide}


func _await_preview_pose(frames: int) -> bool:
	for _i in frames:
		await get_tree().process_frame
		if not is_instance_valid(self) or preview_hero == null or not is_instance_valid(preview_hero):
			return false
	return true


## Snaps the nearest shaft point to the hand bone, so the preview always reads
## as «held». Nothing is written back to the catalogue or the live hero: only the
## preview instance's world offset changes, and it is reset from the catalogue on
## every gear refresh.
func _snap_preview_weapon_to_hand() -> bool:
	if preview_hero == null or not is_instance_valid(preview_hero):
		return false
	var weapon := preview_hero.weapon_instance as Node3D
	if weapon == null or not is_instance_valid(weapon) or not weapon.visible:
		return false
	var skeleton := preview_hero.weapon_skeleton
	var bone_index := preview_hero.weapon_bone_index
	if skeleton == null or not is_instance_valid(skeleton) or bone_index < 0:
		return false
	var palm := (skeleton.global_transform * skeleton.get_bone_global_pose(bone_index)).origin
	var moved := false
	# Two passes: the nearest point moves with the model, and a dense scan is
	# cheap for a single prop (a few thousand vertices) on an equip.
	for _pass in 2:
		var closest = _preview_weapon_closest_point(weapon, palm)
		if closest == null:
			break
		var delta: Vector3 = palm - (closest as Vector3)
		if delta.length() < 0.005:
			break
		preview_hero.weapon_world_offset += delta
		preview_hero.call("_update_weapon_transform")
		moved = true
	return moved


func _preview_weapon_closest_point(weapon: Node3D, point: Vector3):
	var best := Vector3.ZERO
	var best_distance := 1.0e20
	var found := false
	for node in weapon.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh == null or mesh.mesh == null:
			continue
		# Glow orbs/halos are decorative helpers, not the shaft.
		var mesh_name := String(mesh.name)
		if mesh_name.contains("Glow") or mesh_name.contains("Halo"):
			continue
		var xform := mesh.global_transform
		for surface in mesh.mesh.get_surface_count():
			var arrays: Array = mesh.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var step := maxi(1, vertices.size() / 8000)
			for i in range(0, vertices.size(), step):
				var world: Vector3 = xform * vertices[i]
				var distance := world.distance_squared_to(point)
				if distance < best_distance:
					best_distance = distance
					best = world
					found = true
	return best if found else null


func _lift_external_weapon_above_plinth() -> bool:
	if preview_hero == null or not is_instance_valid(preview_hero):
		return false
	var weapon := preview_hero.weapon_instance
	if weapon == null or not is_instance_valid(weapon) or not weapon.visible:
		return false
	var floor_y := PREVIEW_PLINTH_TOP + PREVIEW_GEAR_CLEARANCE
	var weapon_min := _preview_weapon_shaft_min_y(weapon)
	if weapon_min >= floor_y:
		return false
	preview_hero.weapon_world_offset.y += floor_y - weapon_min
	preview_hero.call("_update_weapon_transform")
	return true


func _clear_preview_gear_floor() -> bool:
	if preview_hero == null or not is_instance_valid(preview_hero):
		return false
	var floor_y := PREVIEW_PLINTH_TOP + PREVIEW_GEAR_CLEARANCE
	var moved := false
	for gear_name in preview_hero.gear_nodes.keys():
		var gear := preview_hero.gear_nodes[gear_name] as MeshInstance3D
		if gear == null or not is_instance_valid(gear) or not gear.visible:
			continue
		var base := gear.global_transform
		var box: AABB = base * gear.get_aabb()
		if box.position.y >= floor_y:
			continue
		var pivot := base.origin
		# Horizontal axis perpendicular to the direction the model hangs in:
		# the shortest tilt that lifts the lowest bound over the plinth.
		var low := Vector3(box.get_center().x, box.position.y, box.get_center().z)
		var hang := low - pivot
		var axis := Vector3.UP.cross(Vector3(hang.x, 0.0, hang.z))
		if axis.length() < 0.0001:
			axis = Vector3.RIGHT
		axis = axis.normalized()
		var tilt := 0.0
		for step_deg in range(5, 126, 5):
			for direction in [1.0, -1.0]:
				var candidate := _tilt_about(base, pivot, axis, deg_to_rad(step_deg * direction))
				if (candidate * gear.get_aabb()).position.y >= floor_y:
					tilt = step_deg * direction
					break
			if tilt != 0.0:
				break
		if tilt == 0.0:
			# Cannot be tilted clear (e.g. the grip itself is under the plinth):
			# raise it by the remaining amount instead.
			gear.global_position.y += floor_y - box.position.y
		else:
			gear.global_transform = _tilt_about(base, pivot, axis, deg_to_rad(tilt))
		moved = true
	return moved


func _preview_weapon_shaft_min_y(weapon: Node3D) -> float:
	# Real vertices, not `get_aabb()`: a long diagonal staff has a much larger
	# rotated-box bound than the model, and the inflated box used to lift the
	# staff out of the palm.
	var result := 999.0
	for node in weapon.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh == null or mesh.mesh == null:
			continue
		# The tip glow orb/halo sits outside the model and must not lift it.
		var mesh_name := String(mesh.name)
		if mesh_name.contains("Glow") or mesh_name.contains("Halo"):
			continue
		var xform := mesh.global_transform
		for surface in mesh.mesh.get_surface_count():
			var arrays: Array = mesh.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var step := maxi(1, vertices.size() / 4000)
			for i in range(0, vertices.size(), step):
				result = minf(result, (xform * vertices[i]).y)
	return result


func _tilt_about(base: Transform3D, pivot: Vector3, axis: Vector3, angle: float) -> Transform3D:
	return _rotate_about(base, pivot, Basis(axis, angle))


func _rotate_about(base: Transform3D, pivot: Vector3, turn: Basis) -> Transform3D:
	return Transform3D(turn * base.basis, pivot + turn * (base.origin - pivot))


## Bottom caption, two lines only: the skin on the stand (catalogue name) and
## the side it fights for. The class is the header above the showcase, so it is
## never repeated here — and no «Базовый», «Стандартный вид» or «Дефолт тьмы».
## The side comes from the body actually shown (skin 0 is the Light base rig),
## so line two can never contradict the model.
func _refresh_preview_caption(skin_id: int) -> void:
	if preview_name_label == null or preview_rarity_label == null:
		return
	var dark := SkinCatalog.side_of(skin_id) == SkinCatalog.SIDE_DARK
	preview_name_label.text = _skin_display_name(skin_id)
	preview_rarity_label.text = "ТЬМА" if dark else "СВЕТ"
	preview_rarity_label.add_theme_color_override("font_color",
		Color(0.78, 0.55, 1.0) if dark else GOLD)


## The look's name for the caption: the catalogue `name` of the skin, or the
## class's own base body name (skin 0 / unknown) — «Воин», «Маг», «Охотница».
func _skin_display_name(skin_id: int) -> String:
	var skin := SkinCatalog.get_item(skin_id)
	if not skin.is_empty():
		return String(skin.get("name", skin.get("short_name", "")))
	return HERO_NAMES[selected_class]


## Frames the fixed reference body (bug 11): the camera only depends on the
## showcase aspect and never on the hero currently on the stand, so flipping
## Warrior / Mage / Huntress moves nothing. The body fills PREVIEW_BODY_SHARE of
## the window height; the width is sized for the widest silhouette (wings) with
## air on both sides. FOV stays 29°.
func _frame_preview_camera() -> void:
	if preview_camera == null:
		return
	# Before the first layout the stage has no size; use a portrait estimate and
	# let _on_preview_stage_resized reframe once the real rect exists.
	var aspect := 0.78
	if preview_stage != null and preview_stage.size.x > 1.0 and preview_stage.size.y > 1.0:
		aspect = preview_stage.size.x / preview_stage.size.y
	var fov := deg_to_rad(preview_camera.fov)
	var vertical := PREVIEW_REF_BODY_HEIGHT / PREVIEW_BODY_SHARE
	# Never let the widest silhouette (huntress wings) touch the frame sides.
	var horizontal_need := PREVIEW_REF_BODY_WIDTH * 1.06
	var horizontal := vertical * maxf(aspect, 0.2)
	if horizontal < horizontal_need:
		vertical = horizontal_need / maxf(aspect, 0.2)
	var distance := (vertical * 0.5) / tan(fov * 0.5)
	# Centre of the reference body on the stand, with the same 1.5 % lift the old
	# bounds-based focus used, so the head/foot air split feels unchanged.
	var focus := Vector3(0.0, PREVIEW_PLINTH_TOP + PREVIEW_REF_BODY_HEIGHT * 0.5
		+ PREVIEW_REF_BODY_HEIGHT * 0.015, 0.0)
	var camera_position := focus + Vector3(0.0, distance * tan(deg_to_rad(7.0)), distance)
	preview_camera.look_at_from_position(camera_position, focus, Vector3.UP)


## Bug 11: one scale for every class and skin. Measures the *real* body
## silhouette — bind-pose vertices of the visible meshes, the weapon in hand
## excluded — because the AABB of a rotated wide hat (mage) or wing (huntress)
## inflates by up to 0.3 m; that is why the mage ended up 15 % shorter than the
## warrior inside the same frame. The silhouette is scaled until it covers
## PREVIEW_BODY_SHARE of the window height, then seated so its lowest vertex
## rests on the plinth. Two passes: the first is exact for an orthographic
## camera, the second removes the leftover perspective difference (every
## silhouette sits at its own depth). Idempotent, so the stage `resized` signal
## can call it again.
func _fit_preview_hero_to_frame() -> bool:
	if preview_hero == null or not is_instance_valid(preview_hero):
		return false
	var window_height := _preview_frame_height_px()
	var window_width := _preview_frame_width_px()
	if window_height < 8.0 or window_width < 8.0:
		return false
	var target_height := window_height * PREVIEW_BODY_SHARE
	var max_width := window_width * PREVIEW_BODY_WIDTH_SHARE
	var changed := false
	var measured := _preview_body_silhouette()
	for _pass in 2:
		if measured.is_empty():
			break
		var rect: Rect2 = measured["rect"]
		if rect.size.y < 1.0:
			break
		var correction := target_height / rect.size.y
		# A narrow window can run out of width before height: stop growing
		# instead of cutting the huntress's wings off.
		if rect.size.x > 1.0:
			correction = minf(correction, max_width / rect.size.x)
		if absf(correction - 1.0) <= 0.004:
			break
		var current := maxf(preview_hero.scale.y, 0.05)
		preview_hero.scale = Vector3.ONE * current * clampf(correction, 0.5, 2.0)
		changed = true
		measured = _preview_body_silhouette()
	# Feet on the plinth: the lowest real vertex is lifted/dropped onto the riser
	# surface (`Spellcast_Raise` had the mage's robe hem 8 mm through it). Then
	# align the projected bottom row: the boots are at different depths (a
	# huntress foot 0.2 m in front of the warrior's), so the pitched camera alone
	# ends the silhouettes ~3 px apart. The nudge that closes that is ~1.5 cm —
	# invisible on the riser — and the feet stop changing rows between classes.
	if measured.is_empty():
		return changed
	var min_y: float = measured["min_y"]
	var rect: Rect2 = measured["rect"]
	var lowest: Vector3 = measured["lowest"]
	var per_meter := absf(preview_camera.unproject_position(lowest + Vector3.UP).y
		- preview_camera.unproject_position(lowest).y)
	var applied := PREVIEW_PLINTH_TOP - min_y
	var bottom_row := rect.end.y - applied * per_meter
	if per_meter > 0.5:
		var plinth_row := preview_camera.unproject_position(
			Vector3(0.0, PREVIEW_PLINTH_TOP, 0.0)).y
		var target_row := plinth_row + window_height * PREVIEW_BOTTOM_BIAS
		var delta_px := target_row - bottom_row
		if absf(delta_px) > 0.25:
			applied -= clampf(delta_px / per_meter, -0.03, 0.03)
	if absf(applied) > 0.0005:
		preview_hero.position.y += applied
		changed = true
	return changed


func _preview_frame_height_px() -> float:
	# The camera projects into the SubViewport, so that size is the pixel space
	# the target row and the silhouette share; the stage is the fallback before
	# the first layout.
	if preview_viewport != null and preview_viewport.size.y > 8:
		return float(preview_viewport.size.y)
	if preview_stage != null and preview_stage.size.y > 8.0:
		return preview_stage.size.y
	return 0.0


func _preview_frame_width_px() -> float:
	if preview_viewport != null and preview_viewport.size.x > 8:
		return float(preview_viewport.size.x)
	if preview_stage != null and preview_stage.size.x > 8.0:
		return preview_stage.size.x
	return 0.0


## Screen rect of the body silhouette plus its lowest world vertex, measured
## from mesh vertices (sampled for the heaviest rigs). The weapon in hand is
## skipped, so a longer legendary model never changes the showcase scale.
## Returns {} while the rig is not ready.
func _preview_body_silhouette() -> Dictionary:
	var result := {}
	if preview_camera == null or preview_hero == null or not is_instance_valid(preview_hero):
		return result
	var skip: Array[Node] = []
	var weapon := preview_hero.weapon_instance as Node
	if weapon != null and is_instance_valid(weapon):
		skip.append(weapon)
	var attachment := preview_hero.weapon_attachment as Node
	if attachment != null and is_instance_valid(attachment):
		skip.append(attachment)
	# The showcase scales the prop to read in the portrait, so the whole weapon
	# subtree has to stay out of the body measurement: a 2x staff would otherwise
	# make the stand believe the hero grew.
	var skipped_meshes: Array[Node] = []
	for root in skip:
		if root is MeshInstance3D:
			skipped_meshes.append(root)
		skipped_meshes.append_array(root.find_children("*", "MeshInstance3D", true, false))
	var top := INF
	var bottom := -INF
	var left := INF
	var right := -INF
	var min_y := INF
	var lowest := Vector3.ZERO
	for node in preview_hero.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh == null or mesh.mesh == null or not mesh.visible or skipped_meshes.has(mesh):
			continue
		var xform := mesh.global_transform
		for surface in mesh.mesh.get_surface_count():
			var arrays: Array = mesh.mesh.surface_get_arrays(surface)
			if arrays.size() <= Mesh.ARRAY_VERTEX:
				continue
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var step := maxi(1, vertices.size() / PREVIEW_MEASURE_VERTICES)
			for index in range(0, vertices.size(), step):
				var world: Vector3 = xform * vertices[index]
				min_y = minf(min_y, world.y)
				if preview_camera.is_position_behind(world):
					continue
				var point := preview_camera.unproject_position(world)
				if point.y > bottom:
					bottom = point.y
					lowest = world
				top = minf(top, point.y)
				left = minf(left, point.x)
				right = maxf(right, point.x)
	if top == INF or min_y == INF:
		return result
	result["rect"] = Rect2(Vector2(left, top), Vector2(right - left, bottom - top))
	result["min_y"] = min_y
	result["lowest"] = lowest
	return result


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
	MetaProgression.set_equipped_shield(character_key, 0)
	_refresh_weapon_shop()
	_refresh_player_menu()


func _on_default_skin_pressed() -> void:
	# The «Стандарт» card is the Light slot's default body. A click while the
	# stand shows the Dark side only moves the showcase to Light; the next click
	# equips the base body.
	if preview_side != SkinCatalog.SIDE_LIGHT:
		preview_side = SkinCatalog.SIDE_LIGHT
		_save_selection()
		_refresh_selection()
		return
	var character_key: String = ["warrior", "mage", "fairy"][selected_class]
	MetaProgression.set_equipped_skin(character_key, 0, SkinCatalog.SIDE_LIGHT)
	_refresh_hero_cards()
	_refresh_avatar()
	_refresh_weapon_shop()
	_refresh_player_menu()


func _on_inventory_skin_pressed(skin_id: int) -> void:
	if not MetaProgression.is_skin_unlocked(skin_id):
		_open_shard_shop(true)
		return
	var skin := SkinCatalog.get_item(skin_id)
	if skin.is_empty():
		return
	var skin_class := int(skin["class"])
	var skin_side := SkinCatalog.side_of(skin_id)
	var character_key := WeaponCatalog.class_key(skin_class)
	if character_key.is_empty():
		return
	# The wardrobe is a showcase first: a click on another hero or another side
	# only moves the stand there. A click on the hero already on the stand (and
	# not yet wearing this skin) equips it.
	if skin_class != selected_class or skin_side != preview_side:
		selected_class = skin_class
		preview_side = skin_side
		_save_selection()
		_refresh_selection()
		return
	# Each skin owns its side's slot: a Light card equips Light, a Dark card
	# equips Dark, so a class can wear both at once.
	MetaProgression.set_equipped_skin(character_key, skin_id, skin_side)
	_refresh_hero_cards()
	_refresh_avatar()
	_refresh_weapon_shop()
	_refresh_player_menu()


func _on_inventory_weapon_pressed(weapon_id: int) -> void:
	if not weapon_id in MetaProgression.unlocked_weapons:
		_open_shard_shop(true)
		return
	# Only items the hero on the stand can wear are on screen; a stale click
	# (the stand changed under the pointer) must not equip an invisible item.
	if not WeaponCatalog.fits_skin(weapon_id, _preview_skin_id()):
		return
	var weapon_character := _weapon_character_key(weapon_id)
	if weapon_character.is_empty():
		return
	if WeaponCatalog.is_shield(weapon_id):
		MetaProgression.set_equipped_shield(weapon_character, weapon_id)
	else:
		MetaProgression.set_equipped_weapon(weapon_character, weapon_id)
	_refresh_weapon_shop()
	_refresh_player_menu()


func _on_inventory_wing_pressed(wing_id: int) -> void:
	if not wing_id in MetaProgression.unlocked_wings:
		_open_shard_shop(true)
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
	if nickname_popup_status_label != null:
		nickname_popup_status_label.text = message
		nickname_popup_status_label.add_theme_color_override("font_color", color)


func _open_player_menu() -> void:
	# Open on the look the player actually wears (last equipped skin of the
	# selected hero, or the side the lobby was left showing); the wardrobe can
	# then browse either side from there.
	if lobby_side.is_empty():
		_sync_preview_side()
	else:
		preview_side = lobby_side
	_refresh_player_menu()
	# The wardrobe action labels depend on the side on the stand («Надеть» vs
	# «Выбрать»), so they must be rebuilt for the synced side as well.
	_refresh_weapon_shop()
	player_menu_overlay.visible = true
	# The preview only renders on change; make sure it draws once after the
	# overlay actually becomes visible.
	_mark_preview_dirty()
	if MetaProgression.player_id <= 0:
		_retry_registration()


func _retry_registration() -> void:
	if MetaProgression.player_id > 0:
		return
	if _hold_for_pikabu_identity():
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
	# The wardrobe stand is the choice: the lobby hero card follows it.
	lobby_side = preview_side
	_refresh_selection()
	_save_selection()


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


## True when a guest registration must be postponed: on Pikabu the signed bridge
## is the identity source, so the lobby shows its wait card instead of creating
## "Игрок NNNN" that the platform profile would have to replace.
func _hold_for_pikabu_identity() -> bool:
	if not _is_pikabu_platform() or MetaProgression.player_id > 0:
		return false
	_show_pikabu_auth_waiting()
	return true


## True when a Pikabu platform profile is already the current identity: a guest
## registration that answers later must not move the saved id/nickname back to
## the guest row (the "Игрок NNNN" regression after an account reset).
func _pikabu_platform_owns_profile(registered_player_id: int) -> bool:
	if not _is_pikabu_platform():
		return false
	return (
		MetaProgression.player_id > 0
		and MetaProgression.player_id != registered_player_id
		and not MetaProgression.session_token.is_empty()
	)


func _on_registration_completed(success: bool, registered_player_id: int) -> void:
	if success and registered_player_id > 0:
		if _pikabu_platform_owns_profile(registered_player_id):
			# The signed Pikabu account landed while a guest registration was
			# still in flight. That guest row must not overwrite the platform
			# id/nickname that the server profile just applied.
			return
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
	if nickname_popup_status_label == null:
		return
	if pending_nickname.is_empty() and MetaProgression.player_nickname.begins_with("Игрок ") and guest_attempts < 3 and not _is_pikabu_platform():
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
	# The class/base character name: the level line and the standard look keep
	# saying «Воин»/«Маг»/«Охотница» even when a cosmetic skin is on.
	return HERO_NAMES[selected_class]


## The equipped skin's catalogue name, or "" for the base look. The hero card
## uses it so a Ranger is not labelled «Охотница». Pass a skin id to name that
## exact look (the inventory header follows its stand); with no argument it
## names the lobby showcase body. Side is never mixed in here.
func _equipped_skin_display_name(skin_id := -1) -> String:
	var resolved := _lobby_skin_id() if skin_id < 0 else skin_id
	var skin := SkinCatalog.get_item(resolved)
	if skin.is_empty():
		return ""
	return String(skin.get("name", skin.get("short_name", "")))


## Keeps the balance line on the profile column's centre line. The row spans the
## scroll content, which is narrower than the panel when the scrollbar is out
## (8 px at 1168x540), so the centred group is pushed half of that to the left.
## The leading gutter buys the difference back; it is invisible, and it keeps
## working if the scrollbar hides or the column changes width.
func _fit_menu_balance_gutter() -> void:
	if not is_instance_valid(menu_balance_gutter) or player_menu_profile == null:
		return
	var row := menu_balance_gutter.get_parent() as HBoxContainer
	if row == null:
		return
	var shift := player_menu_profile.get_global_rect().get_center().x \
		- row.get_global_rect().get_center().x
	# A gutter child also carries one row separation in front of it.
	var width := maxf(0.0, shift * 2.0 - float(row.get_theme_constant("separation")))
	if is_equal_approx(menu_balance_gutter.custom_minimum_size.x, width):
		return
	menu_balance_gutter.custom_minimum_size.x = width


func _refresh_player_menu() -> void:
	if preview_root == null:
		return
	if menu_shard_label != null:
		menu_shard_label.text = "Баланс: %d" % MetaProgression.sky_shards
	var character_key: String = ["warrior", "mage", "fairy"][selected_class]
	var character_level := int(MetaProgression.char_levels.get(character_key, 1))
	var character_xp := int(MetaProgression.char_xps.get(character_key, 0))
	# The header above the showcase is always the class; the skin is named in
	# the caption under it.
	menu_hero_name_label.text = HERO_CLASS_TITLES[selected_class]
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
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var icon := TextureRect.new()
		icon.texture = SKILL_ICONS[selected_class][index]
		icon.custom_minimum_size = Vector2(28, 28)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(icon)
		var text_box := VBoxContainer.new()
		text_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text_box.add_theme_constant_override("separation", 0)
		# «Название · N с · урон X» — one line, wrapped instead of clipped when the
		# profile column is narrow.
		var line_text := HeroUnit.skill_line(selected_class, index)
		var title := _make_label(line_text, 16, PALE)
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text_box.add_child(title)
		var effect := String(abilities[index].get("effect", "")).strip_edges()
		var tooltip := String(descriptions[index])
		if not effect.is_empty():
			tooltip += "\n" + effect
		row.tooltip_text = tooltip
		title.tooltip_text = tooltip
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
		key_label.custom_minimum_size = Vector2(120, 24)
		key_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		grid.add_child(key_label)
		var value_label := _make_label(String(row[1]), 16, PALE)
		value_label.custom_minimum_size = Vector2(64, 24)
		value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		grid.add_child(value_label)
	stats_box.add_child(grid)


func _cycle_selected_hero(direction: int) -> void:
	selected_class = wrapi(selected_class + direction, 0, HERO_NAMES.size())
	_sync_preview_side()
	lobby_side = preview_side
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
	var footer_height := 56.0 if is_center else 48.0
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
	var class_size := 12 if is_center else (10 if DeviceProfile.mobile_ui else 9)
	var footer_box := VBoxContainer.new()
	footer_box.name = "HeroFooterBox%d" % slot
	footer_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	footer_box.offset_left = 4.0
	footer_box.offset_right = -4.0
	footer_box.offset_top = 1.0
	footer_box.offset_bottom = -1.0
	footer_box.alignment = BoxContainer.ALIGNMENT_CENTER
	footer_box.add_theme_constant_override("separation", 0)
	footer_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_child(footer_box)

	var name_label := _make_label("", name_size, PALE)
	name_label.name = "HeroName%d" % slot
	# Pin the line box to Philosopher's own metrics: the symbol fallback chain
	# reports ~2.6x, which is what pushed the class line under the footer edge.
	name_label.add_theme_font_override("font", _profile_font(name_size))
	name_label.add_theme_font_size_override("font_size", name_size)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.clip_text = true
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer_box.add_child(name_label)

	# Subtitle: the hero class under an equipped skin's name ("Рейнджер" over
	# "Лучник"); hidden on the base look, where the title is the character name.
	var class_label := _make_label("", class_size, Color(0.62, 0.68, 0.78))
	class_label.name = "HeroClass%d" % slot
	class_label.add_theme_font_override("font", _profile_font(class_size))
	class_label.add_theme_font_size_override("font_size", class_size)
	class_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	class_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	class_label.clip_text = true
	class_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	class_label.visible = false
	footer_box.add_child(class_label)

	# The footer must hold BOTH lines: the class line used to sit half under the
	# card's bottom frame on the phone («Варвар / Воин»). Measure the two labels
	# instead of guessing a fixed plate height.
	var needed_footer := name_label.get_combined_minimum_size().y \
		+ class_label.get_combined_minimum_size().y + 8.0
	if needed_footer > footer_height:
		footer_height = needed_footer
		footer.offset_top = -(inset + footer_height)
		portrait_frame.offset_bottom = -(footer_height + inset)
		portrait_material.set_shader_parameter(
			"rect_size", Vector2(card_width - 6.0, card_height - footer_height - inset - 3.0))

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
	card_class_labels.append(class_label)
	card_footers.append(footer)
	card_footer_heights.append(footer_height)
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
	if _inventory_is_open():
		return
	if rules_panel != null:
		rules_panel.call("open")


func _close_rules() -> void:
	if rules_panel != null:
		rules_panel.call("close")


func _open_settings() -> void:
	if _inventory_is_open():
		return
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
	_refresh_hero_cards()
	_refresh_avatar()
	_refresh_player_profile()
	_refresh_player_menu()
	_refresh_weapon_shop()


## Every hero card follows the equipped skin: the skin's own name over its class
## («Рейнджер» / «Лучник») and the skin's 2D card art instead of the class key
## art. The base look keeps the character name and the class key art.
func _refresh_hero_cards() -> void:
	if cards.is_empty() or card_images.size() < 3 or card_class_labels.size() < 3:
		return
	var keys := ["warrior", "mage", "fairy"]
	for slot in range(mini(3, slot_classes.size())):
		var hero_class := int(slot_classes[slot])
		var character_key: String = keys[hero_class]
		# The centre card is the lobby showcase: it follows the side the
		# wardrobe was left on. The side cards keep the last equipped look.
		var equipped := (
			_lobby_skin_id() if slot == 1
			else MetaProgression.get_equipped_skin(character_key)
		)
		var skin := SkinCatalog.get_item(equipped)
		var art := load(HERO_CARD_ART[hero_class]) as Texture2D
		if not skin.is_empty():
			var card_path := String(skin.get("card", skin.get("icon", "")))
			var skin_art := load(card_path) as Texture2D
			if skin_art != null:
				art = skin_art
		card_images[slot].texture = art
		var class_label := card_class_labels[slot]
		if not skin.is_empty():
			card_names[slot].text = String(skin.get("short_name", skin.get("name", "")))
			class_label.text = HERO_CLASS_NAMES[hero_class]
			class_label.visible = true
		else:
			card_names[slot].text = HERO_NAMES[hero_class]
			class_label.text = ""
			class_label.visible = false


func _refresh_avatar() -> void:	# The lobby avatar shows the same 2D skin card the shop sells
	# (SkinCatalog.card), not the small square icon and never the 3D model, so
	# the chosen skin is visible everywhere outside the match.
	if avatar == null or not is_instance_valid(avatar):
		return
	var skin := SkinCatalog.get_item(_lobby_skin_id())
	var source: Texture2D = null
	if not skin.is_empty():
		var face_path := String(skin.get("face", ""))
		if not face_path.is_empty():
			source = load(face_path) as Texture2D
		if source == null:
			var card_path := String(skin.get("card", ""))
			if not card_path.is_empty():
				source = load(card_path) as Texture2D
		if source == null:
			var icon_path := String(skin.get("icon", ""))
			if not icon_path.is_empty():
				source = load(icon_path) as Texture2D
	if source == null:
		source = load(HERO_FACE[selected_class]) as Texture2D
	if source != null:
		avatar.texture = source
	# Task 19: every portrait covers the frame edge to edge (centre crop, no
	# letterbox), whatever its aspect; the shader rounds the corners.
	avatar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED


func _refresh_player_profile() -> void:
	if profile_name_label == null or profile_level_label == null:
		return
	_refresh_avatar()
	_refresh_hero_cards()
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
	if profile_name_holder != null and is_instance_valid(profile_name_holder):
		profile_name_holder.tooltip_text = ""
	# The nick may have been renamed: re-derive the line box so nothing clips.
	_fit_profile_name_holder()
	var profile_hero := _equipped_skin_display_name()
	if profile_hero.is_empty():
		profile_hero = _hero_display_name()
	profile_level_label.text = '%s · Уровень %d' % [profile_hero, character_level]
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
	if profile_xp_row != null and is_instance_valid(profile_xp_row):
		profile_xp_row.visible = true
	if profile_xp_label != null:
		if character_level >= MetaProgression.MAX_CHARACTER_LEVEL:
			profile_xp_label.text = "Максимальный уровень"
		else:
			var next_level_xp := MetaProgression.get_xp_for_next_level(character_key)
			var remaining := maxi(0, next_level_xp - character_xp)
			var reward := MetaProgression.get_shard_reward_for_level(character_level + 1)
			# Same caption on phone and desktop: "До уровня: N XP" + shard icon.
			profile_xp_label.text = "До уровня: %d XP" % remaining
			profile_xp_label.tooltip_text = "Награда за уровень: %d осколков" % reward
	if MetaProgression.consume_level_up_for(character_key):
		profile_level_label.add_theme_color_override('font_color', GOLD)
		profile_level_label.add_theme_color_override('font_shadow_color', Color(1.0, 0.68, 0.12, 0.95))
		profile_level_label.add_theme_constant_override('shadow_offset_x', 0)
		profile_level_label.add_theme_constant_override('shadow_offset_y', 0)
		# Scale from the centre, otherwise the gold line grows right/down.
		profile_level_label.pivot_offset = profile_level_label.size * 0.5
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
	level_up_banner.pivot_offset = level_up_banner.size * 0.5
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
	_sync_preview_side()
	lobby_side = preview_side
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
	if NetworkManager.is_reconnecting() or NetworkManager.has_resume_slot():
		# Сервер ещё держит слот: возврат в бой ведёт NetworkManager.
		_set_play_status("ПЕРЕПОДКЛЮЧЕНИЕ...", true)
		return
	_reset_network_button()


## Возврат из фона. Если сеть восстанавливается — держим кнопку занятой,
## чтобы игрок не запустил второй поиск поверх переподключения.
func _on_app_focus_changed(hidden: bool) -> void:
	if hidden or not is_inside_tree():
		return
	if NetworkManager.is_reconnecting():
		_set_play_status("ПЕРЕПОДКЛЮЧЕНИЕ...", true)
		return
	if play_button != null and is_instance_valid(play_button) and play_button.text == "ПЕРЕПОДКЛЮЧЕНИЕ...":
		if NetworkManager.is_server_connected():
			_set_play_status("ПОИСК ИГРЫ...", true)
		else:
			_set_play_status("ИГРАТЬ", false)


## Слот истёк, пока приложение было свёрнуто: бой не возобновится.
func _on_match_resume_failed(_reason: String) -> void:
	if not is_inside_tree():
		return
	_reset_network_button()
	_show_info("Матч завершён: соединение с сервером не восстановилось.")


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


## Rarity marker drawn as a real diamond. Philosopher has no diamond glyph, so
## a text diamond rendered as a tofu square; two rotated ColorRects (soft glow
## + solid core) read cleanly from 9 to 12 px and never depend on font coverage.
func _make_rarity_gem(color: Color, size: float) -> Control:
	var px := maxf(size, 10.0)
	if DeviceProfile.mobile_ui:
		px = maxf(px, 12.0)
	var gem := Control.new()
	gem.name = "RarityGem"
	gem.custom_minimum_size = Vector2(px, px)
	gem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gem.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	gem.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_add_gem_diamond(gem, px, 0.74, Color(color.r, color.g, color.b, 0.22), "Glow")
	_add_gem_diamond(gem, px, 0.56, color, "Core")
	return gem


func _add_gem_diamond(gem: Control, box: float, ratio: float, color: Color, node_name: String) -> void:
	var diamond := ColorRect.new()
	diamond.name = node_name
	diamond.color = color
	diamond.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var side := box * ratio
	diamond.size = Vector2(side, side)
	diamond.position = Vector2((box - side) * 0.5, (box - side) * 0.5)
	diamond.pivot_offset = Vector2(side, side) * 0.5
	diamond.rotation = PI * 0.25
	gem.add_child(diamond)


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
