extends Node3D

## Profile card layout probe (30.11.2026).
##
## Scenario wrapper: tools/ProfileCardProbe.tscn
##
## The card is checked in the order the owner asked for, top to bottom:
##   1. nick            (ProfileName inside ProfileNameHolder, not cut)
##   2. "Воин · Уровень N"
##   3. XP bar
##   4. "До уровня: N XP" + shard icon (under the bar, visible on mobile too)
##
## Run (assertions, headless):
##   godot_console --path . --headless res://tools/ProfileCardProbe.tscn
##
## Run (frames, real window):
##   godot_console --path . res://tools/ProfileCardProbe.tscn -- --shots
##
## Phone mode uses the real game canvas (DeviceProfile.MOBILE_CONTENT_SCALE
## 960x540 with an 844x390 window), which is the true 1168x540 logical
## viewport of the owner's Chrome landscape phone. Desktop runs the baked
## 360x116 card from lobby.gd.
##
## Checks per size:
##   1. the nick label sits inside its holder (+-2 px) and the holder is
##      exactly font.get_height(size) + 2 tall;
##   2. the whole nick fits the holder width (no ellipsis for a real nick);
##   3. holder -> level -> bar -> xp_row stack in this order, no overlaps,
##      and the level line box is tall enough for its font;
##   4. every visible ProfileInfo child is inside the card (+-2 px);
##   5. xp_row is visible, carries "До уровня: N XP" and is the last child;
##   6. the XP bar has a positive max_value and is at least 6 px tall;
##   7. the level-up banner scales from its own centre;
##   8. the card does not intersect the lobby logo (16: the card used to cover
##      the top of the ice star) - the mobile 1168x540 canvas is the real one;
##   9. the logo is centred over «ИГРАТЬ» on the phone (<= 2 px) and never
##      touches the profile card, the hero cards, the shard-shop plate or the
##      play button (task 20, 01.12.2026). Frames: ui_shots/logo_center_*.png.
##
## Prints one SIZE line per window, a LOGO line per size (card vs logo,
## no intersection allowed) and PROFILE_CARD_FAILURES=N at the end.

const SIZES := [
	{"window": Vector2i(1170, 540), "mobile": false},
	{"window": Vector2i(1920, 920), "mobile": false},
	{"window": Vector2i(844, 390), "mobile": true},
	{"window": Vector2i(1168, 540), "mobile": true},
	{"window": Vector2i(1440, 734), "mobile": false},
]

const SHOTS := [
	{"window": Vector2i(1168, 540), "mobile": true},
	{"window": Vector2i(1440, 734), "mobile": false},
]

const SHOT_DIR := "user://ui_shots"

var failures := 0
var lobby: Control


func _ready() -> void:
	NetworkClient.api_base_url = "http://127.0.0.1:9"
	_seed_player()
	DeviceProfile.mobile_ui = false
	DeviceProfile.touch_controls = false
	get_tree().root.content_scale_size = Vector2i(1170, 540)
	get_window().size = Vector2i(1170, 540)
	for i in 3:
		await get_tree().process_frame

	if OS.get_cmdline_user_args().has("--shots"):
		await _run_shots()
	else:
		await _run_assertions()

	print("PROFILE_CARD_FAILURES=%d" % failures)
	print("PROFILE_CARD_DIR=", ProjectSettings.globalize_path(SHOT_DIR))
	get_tree().quit(1 if failures > 0 else 0)


func _run_assertions() -> void:
	for entry in SIZES:
		var window: Vector2i = entry["window"]
		var mobile: bool = entry["mobile"]
		_setup_mode(mobile, window)
		for i in 6:
			await get_tree().process_frame
		if not await _build_lobby():
			return
		_report(window, mobile)
		_check_level_up_banner()


func _run_shots() -> void:
	for entry in SHOTS:
		var window: Vector2i = entry["window"]
		var mobile: bool = entry["mobile"]
		_setup_mode(mobile, window)
		for i in 6:
			await get_tree().process_frame
		if not await _build_lobby():
			return
		_report(window, mobile)
		await _shot("%s/logo_center_%dx%d.png" % [SHOT_DIR, window.x, window.y])
		await _shot("%s/lobby16_%dx%d.png" % [SHOT_DIR, window.x, window.y])
		await _shot("%s/profile_after_%dx%d.png" % [SHOT_DIR, window.x, window.y])
		await _shot("%s/profile1819_%dx%d.png" % [SHOT_DIR, window.x, window.y])
		if mobile:
			# Requirement 5: the level-up path stays intact (gold line + banner
			# + "* НОВЫЙ УРОВЕНЬ!" caption under the bar).
			MetaProgression.just_leveled_up = true
			MetaProgression.just_leveled_up_character = "warrior"
			lobby.call("_refresh_player_profile")
			for i in 4:
				await get_tree().process_frame
			await _shot("%s/profile_levelup_%dx%d.png" % [SHOT_DIR, window.x, window.y])


## Applies the real mode for a size: mobile uses the phone canvas (960x540
## content scale) and the baked 844x390 layout, desktop uses lobby.gd's
## fixed card. UiLayout is re-armed by hand because the autoload already
## picked its mode when the probe started.
func _setup_mode(mobile: bool, window: Vector2i) -> void:
	DeviceProfile.mobile_ui = mobile
	DeviceProfile.touch_controls = mobile
	get_tree().root.content_scale_size = (
		DeviceProfile.MOBILE_CONTENT_SCALE if mobile else window
	)
	# DisplayServer.window_set_size is a no-op in the headless driver: the
	# window stayed square, so every middle-anchored control (the logo) was
	# measured on the wrong row. Setting the root window size makes the headless
	# viewport match the real one (960x540 content scale -> 1168x540 on phone).
	get_window().size = window
	UiLayout.web_mode = not mobile
	var overrides: Variant = UiLayout.get("_overrides")
	if overrides is Dictionary:
		(overrides as Dictionary).clear()
	var entries: Variant = UiLayout.get("_entries")
	if entries is Dictionary:
		for id in (entries as Dictionary).keys():
			UiLayout.call("_restore", id)
	UiLayout.call("_load_baked_layout")


func _build_lobby() -> bool:
	if lobby != null and is_instance_valid(lobby):
		remove_child(lobby)
		lobby.queue_free()
		lobby = null
		for i in 3:
			await get_tree().process_frame
	var packed := load("res://scenes/Lobby.tscn") as PackedScene
	if packed == null:
		failures += 1
		print("PROFILE_CARD lobby scene missing")
		return false
	lobby = packed.instantiate() as Control
	add_child(lobby)
	for i in 20:
		await get_tree().process_frame
	_hide_welcome()
	MetaProgression.profile_loaded = true
	# The card is rebuilt for every mode; refresh it once the layout exists
	# so the XP caption and the level line are the real strings.
	lobby.call("_refresh_player_profile")
	lobby.call("_layout_lobby_layout")
	UiLayout.call("refresh_geometry")
	for i in 6:
		await get_tree().process_frame
	return true


func _seed_player() -> void:
	MetaProgression.player_id = 424242
	MetaProgression.player_nickname = "Александр77"
	MetaProgression.nickname_custom = true
	MetaProgression.profile_loaded = true
	MetaProgression.char_levels = {"warrior": 7, "mage": 5, "fairy": 4}
	MetaProgression.char_xps = {"warrior": 650, "mage": 210, "fairy": 0}


func _hide_welcome() -> void:
	var welcome := lobby.get("welcome_overlay") as Node
	if welcome == null:
		return
	if welcome.has_method("hide_overlay"):
		welcome.call("hide_overlay")
	if welcome is CanvasItem:
		(welcome as CanvasItem).visible = false


func _report(window: Vector2i, mobile: bool) -> void:
	var card := lobby.get("profile_button") as Control
	var holder := lobby.get("profile_name_holder") as Control
	var label := lobby.get("profile_name_label") as Label
	var level := lobby.get("profile_level_label") as Label
	var bar := lobby.get("experience_bar") as ProgressBar
	var xp_row := lobby.get("profile_xp_row") as Control
	var xp_label := lobby.get("profile_xp_label") as Label
	if (
		card == null or holder == null or label == null or level == null
		or bar == null or xp_row == null or xp_label == null
	):
		failures += 1
		print(
			"SIZE %dx%d missing nodes card=%s holder=%s label=%s level=%s bar=%s xp_row=%s xp=%s"
			% [window.x, window.y, str(card), str(holder), str(label), str(level),
				str(bar), str(xp_row), str(xp_label)]
		)
		return
	var info := holder.get_parent() as Control
	var row := info.get_parent() as Control
	var margin := row.get_parent() as MarginContainer

	var rect_card := card.get_global_rect()
	var rect_holder := holder.get_global_rect()
	var rect_label := label.get_global_rect()
	var rect_level := level.get_global_rect()
	var rect_bar := bar.get_global_rect()
	var rect_xp := xp_row.get_global_rect()
	var rect_info := info.get_global_rect()

	var name_font := label.get_theme_font("font")
	var name_size := label.get_theme_font_size("font_size")
	var name_font_h := name_font.get_height(name_size) if name_font != null else 0.0
	var name_text_w := (
		name_font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, name_size).x
		if name_font != null else 0.0
	)
	var level_font := level.get_theme_font("font")
	var level_size := level.get_theme_font_size("font_size")
	var level_font_h := level_font.get_height(level_size) if level_font != null else 0.0
	var level_text_w := (
		level_font.get_string_size(level.text, HORIZONTAL_ALIGNMENT_LEFT, -1, level_size).x
		if level_font != null else 0.0
	)

	var inner_h := rect_card.size.y
	if margin != null:
		inner_h -= float(
			margin.get_theme_constant("margin_top") + margin.get_theme_constant("margin_bottom")
		)
	var content_h := rect_xp.end.y - rect_holder.position.y
	var viewport_size := get_viewport().get_visible_rect().size
	var design_scale := minf(viewport_size.x / 844.0, viewport_size.y / 390.0)

	# 1. Nick inside its holder (+-2 px) and holder = font line box + 2.
	_check(
		rect_label.position.x >= rect_holder.position.x - 2.0
			and rect_label.end.x <= rect_holder.end.x + 2.0
			and rect_label.position.y >= rect_holder.position.y - 2.0
			and rect_label.end.y <= rect_holder.end.y + 2.0,
		"[%s] nick label %s inside holder %s" % [_tag(mobile), rect_label, rect_holder]
	)
	_check(
		absf(rect_holder.size.y - (name_font_h + 2.0)) <= 1.5,
		"[%s] holder %.1f == font %.1f + 2" % [_tag(mobile), rect_holder.size.y, name_font_h]
	)
	# 2. The full nick fits: no ellipsis on a real nickname.
	_check(
		name_text_w <= rect_holder.size.x + 2.0,
		"[%s] nick '%s' width %.1f <= holder %.1f" % [
			_tag(mobile), label.text, name_text_w, rect_holder.size.x]
	)
	# 3. Level line is not vertically clipped and keeps its own line box.
	_check(
		rect_level.size.y >= level_font_h - 0.5,
		"[%s] level box %.1f >= font %.1f" % [_tag(mobile), rect_level.size.y, level_font_h]
	)
	_check(
		level_text_w <= rect_info.size.x + 2.0,
		"[%s] level '%s' width %.1f <= info %.1f" % [
			_tag(mobile), level.text, level_text_w, rect_info.size.x]
	)
	# 4. Top-to-bottom order: nick -> level -> bar -> xp, no overlaps.
	var order_ok := (
		rect_holder.end.y <= rect_level.position.y + 1.0
		and rect_level.end.y <= rect_bar.position.y + 1.0
		and rect_bar.end.y <= rect_xp.position.y + 1.0
	)
	_check(
		order_ok,
		"[%s] order holder.end %.1f <= level.top %.1f, level.end %.1f <= bar.top %.1f, bar.end %.1f <= xp.top %.1f"
		% [
			_tag(mobile), rect_holder.end.y, rect_level.position.y,
			rect_level.end.y, rect_bar.position.y, rect_bar.end.y, rect_xp.position.y]
	)
	# 5. XP row visible, correct caption and the last visible child.
	var last_visible: Control = null
	for child in info.get_children():
		if child is Control and (child as Control).is_visible_in_tree():
			last_visible = child as Control
	_check(last_visible == xp_row, "[%s] xp row is the last visible child" % _tag(mobile))
	_check(xp_row.is_visible_in_tree(), "[%s] xp row visible" % _tag(mobile))
	var xp_text_ok := (
		xp_label.text.begins_with("До уровня:")
		or xp_label.text == "Максимальный уровень"
		or xp_label.text.begins_with("*")
	)
	_check(xp_text_ok, "[%s] xp caption '%s'" % [_tag(mobile), xp_label.text])
	# 6. Every visible ProfileInfo child inside the card (+-2 px).
	var card_ok := true
	var card_detail := ""
	for child in info.get_children():
		if not (child is Control) or not (child as Control).is_visible_in_tree():
			continue
		if not rect_card.grow(2.0).encloses((child as Control).get_global_rect()):
			card_ok = false
			card_detail += "%s=%s " % [child.name, str((child as Control).get_global_rect())]
	_check(card_ok, "[%s] children inside card %s %s" % [_tag(mobile), rect_card, card_detail])
	# 7. Bar has progress and a readable height.
	_check(bar.max_value > 0.0, "[%s] bar max_value %.1f > 0" % [_tag(mobile), bar.max_value])
	_check(
		rect_bar.size.y >= 6.0,
		"[%s] bar height %.1f >= 6" % [_tag(mobile), rect_bar.size.y]
	)
	# 8. Content fits the card's inner height with a positive slack.
	_check(
		content_h <= inner_h + 1.0,
		"[%s] content %.1f <= inner %.1f" % [_tag(mobile), content_h, inner_h]
	)
	# 9. Task 19: the portrait covers the avatar frame edge to edge - its rect
	# equals the frame's inner rect (+-1 px), the frame has no mat, and the
	# texture is centre-cropped (KEEP_ASPECT_COVERED), so no empty fields.
	var frame := lobby.get("profile_avatar_frame") as Control
	var avatar := lobby.get("avatar") as TextureRect
	if frame == null or avatar == null:
		failures += 1
		print("[%s] FAIL: avatar frame/avatar missing" % _tag(mobile))
	else:
		var rect_frame := frame.get_global_rect()
		var rect_avatar := avatar.get_global_rect()
		var inner := rect_frame
		var panel_style := frame.get_theme_stylebox("panel") as StyleBox
		if panel_style != null:
			inner.position += Vector2(
				panel_style.get_margin(SIDE_LEFT), panel_style.get_margin(SIDE_TOP)
			)
			inner.size -= Vector2(
				panel_style.get_margin(SIDE_LEFT) + panel_style.get_margin(SIDE_RIGHT),
				panel_style.get_margin(SIDE_TOP) + panel_style.get_margin(SIDE_BOTTOM)
			)
		_check(
			rect_avatar.position.distance_to(inner.position) <= 1.0
				and rect_avatar.size.distance_to(inner.size) <= 1.0,
			"[%s] avatar %s == frame inner %s (no mat)" % [
				_tag(mobile), rect_avatar, inner]
		)
		# Task 19: no mat at all - the inner rect IS the frame rect, so the
		# picture reaches the frame's own rounded edge.
		_check(
			inner.size.distance_to(rect_frame.size) <= 1.0,
			"[%s] frame inner %s == frame %s (content margins 0)" % [
				_tag(mobile), inner.size, rect_frame.size]
		)
		_check(
			avatar.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_COVERED,
			"[%s] avatar stretch_mode %d == KEEP_ASPECT_COVERED" % [
				_tag(mobile), avatar.stretch_mode]
		)
		_check(avatar.texture != null, "[%s] avatar has a texture" % _tag(mobile))
		_check(
			rect_avatar.size.x >= 44.0 and rect_avatar.size.y >= 58.0,
			"[%s] avatar %.0fx%.0f big enough" % [
				_tag(mobile), rect_avatar.size.x, rect_avatar.size.y]
		)
		print("AVATAR %s frame=%s inner=%s avatar=%s tex=%s covered=%s gap_top=%.1f" % [
			_tag(mobile), rect_frame, inner, rect_avatar,
			str(avatar.texture.get_size()) if avatar.texture != null else "none",
			str(avatar.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_COVERED),
			inner.position.y - rect_avatar.position.y,
		])

	var logo := lobby.get("lobby_logo") as Control
	if logo == null:
		failures += 1
		print("[%s] FAIL: lobby logo node missing" % _tag(mobile))
		return
	var rect_logo := logo.get_global_rect()
	var overlap := rect_card.intersection(rect_logo)
	# 8. Task 16: the card must not lie on the logo at any size (the mobile
	# 1168x540 canvas used to cut ~20 px off the top of the ice star).
	_check(
		not rect_card.intersects(rect_logo),
		"[%s] card %s does not intersect logo %s (overlap %.1fx%.1f)" % [
			_tag(mobile), rect_card, rect_logo, overlap.size.x, overlap.size.y]
	)
	print("LOGO %s card=%s logo=%s gap_y=%.1f overlap=%.1fx%.1f art_overlap=%.1fx%.1f vp=%s" % [
		_tag(mobile), rect_card, rect_logo, rect_logo.position.y - rect_card.end.y,
		overlap.size.x, overlap.size.y,
		rect_card.intersection(_logo_art_rect()).size.x,
		rect_card.intersection(_logo_art_rect()).size.y,
		get_viewport().get_visible_rect().size,
	])
	_check_logo_center(mobile, rect_card, rect_logo)
	print(
		"SIZE %dx%d%s card=%.1fx%.1f inner=%.1f content=%.1f slack=%.1f nick_h=%.1f font_h=%.1f level_h=%.1f bar_h=%.1f xp_h=%.1f design_scale=%.4f" % [
			window.x, window.y, "" if not mobile else "(mobile)",
			rect_card.size.x, rect_card.size.y, inner_h, content_h, inner_h - content_h,
			rect_holder.size.y, name_font_h, rect_level.size.y, rect_bar.size.y,
			rect_xp.size.y, design_scale,
		]
	)


## 9. Task 20 (01.12.2026): the logo sits exactly over «ИГРАТЬ» on the phone
## (|logo centre X - play centre X| <= 2 px) and never touches the profile
## card, the hero cards, the shard-shop plate or the play button itself.
## Desktop keeps the header logo: the play button there is the bottom-left
## column, and the profile card owns the whole header row above it, so the
## deviation is only printed (see the note in the printout).
func _check_logo_center(mobile: bool, rect_card: Rect2, rect_logo: Rect2) -> void:
	var play := lobby.get("play_button") as Control
	if play == null:
		failures += 1
		print("[%s] FAIL: play button node missing" % _tag(mobile))
		return
	var rect_play := play.get_global_rect()
	var logo_center := rect_logo.position.x + rect_logo.size.x * 0.5
	var play_center := rect_play.position.x + rect_play.size.x * 0.5
	var deviation := absf(logo_center - play_center)
	if mobile:
		_check(
			deviation <= 2.0,
			"[mobile] logo centre %.1f == play centre %.1f (deviation %.1f <= 2)" % [
				logo_center, play_center, deviation]
		)
	else:
		print(
			"LOGO_CENTER desktop logo_centre=%.1f play_centre=%.1f deviation=%.1f"
			% [logo_center, play_center, deviation]
		)
	_check(
		rect_logo.end.y <= rect_play.position.y + 0.5,
		"[%s] logo bottom %.1f above play top %.1f" % [
			_tag(mobile), rect_logo.end.y, rect_play.position.y]
	)
	var blockers := {"profile": rect_card, "play": rect_play}
	var shop := lobby.get("shard_shop_button") as Control
	if shop != null:
		blockers["shard_shop"] = shop.get_global_rect()
	var heroes: Variant = lobby.get("cards")
	if heroes is Array:
		for i in mini((heroes as Array).size(), 3):
			var hero := (heroes as Array)[i] as Control
			if hero != null:
				blockers["hero_%d" % (i + 1)] = hero.get_global_rect()
	var hits := ""
	for key in blockers:
		var rect: Rect2 = blockers[key]
		if rect_logo.intersects(rect):
			hits += "%s=%s " % [key, str(rect_logo.intersection(rect))]
	_check(
		hits.is_empty(),
		"[%s] logo %s clear of profile/play/heroes/shop %s" % [
			_tag(mobile), rect_logo, hits]
	)


## The level-up banner must grow from its own centre, not to the right.
func _check_level_up_banner() -> void:
	var banner := lobby.get("level_up_banner") as Control
	if banner == null:
		failures += 1
		print("FAIL: level-up banner node missing")
		return
	lobby.call("_show_level_up_banner", 8)
	for i in 3:
		await get_tree().process_frame
	var pivot_ok := banner.pivot_offset.distance_to(banner.size * 0.5) <= 1.5
	_check(banner.visible, "level-up banner visible")
	_check(pivot_ok, "level-up banner pivot %s == centre %s" % [
		str(banner.pivot_offset), str(banner.size * 0.5)])
	banner.visible = false


func _logo_art_rect() -> Rect2:
	var logo := lobby.get("lobby_logo") as TextureRect
	if logo == null or logo.texture == null:
		return Rect2()
	var r := logo.get_global_rect()
	var tex := logo.texture.get_size()
	var aspect := tex.x / maxf(1.0, tex.y)
	var art := r
	if r.size.x / maxf(1.0, r.size.y) > aspect:
		art.size.x = r.size.y * aspect
	else:
		art.size.y = r.size.x / aspect
	art.position = r.position + (r.size - art.size) * 0.5
	return art


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(SHOT_DIR)
	var image := get_viewport().get_texture().get_image()
	var error := image.save_png(path)
	if error != OK:
		failures += 1
		print("SHOT_FAIL ", path, " ", error)
	else:
		print("SHOT ", image.get_size(), " ", path)


func _tag(mobile: bool) -> String:
	return "mobile" if mobile else "desktop"


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)
