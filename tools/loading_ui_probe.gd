extends Node

## Loading/search screen probe.
##
## Covers the owner's 30.11 screenshot (tasks 4-5):
##  - the logo card of the tutorial loading screen: the "НЕБЕСНЫЕ ОСКОЛКИ"
##    logo must stay above the three heroes on the key-art podium;
##  - the progress group (heading, scale, percent/stage line) must be pinned to
##    the bottom edge as one unit, at least 8 px from the bottom, and must never
##    cover the useful tip, the logo or the team columns;
##  - no 12+ badge and no consent text on the match search.
##
## Run windowed (screenshots need a real renderer):
##   godot_console --path . tools/LoadingUiProbe.tscn
##   godot_console --path . tools/LoadingUiProbe.tscn -- --layout=1168x540 --mobile
##
## Shots: user://ui_shots/loading45_<WxH>.png (tutorial card),
##        loading45_search_<WxH>.png, loading45_failed_<WxH>.png.

var failures := 0


func _ready() -> void:
	var target := Vector2i(1440, 734)
	var force_mobile := false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--layout="):
			var parts := arg.trim_prefix("--layout=").split("x")
			if parts.size() == 2:
				target = Vector2i(int(parts[0]), int(parts[1]))
		elif arg == "--mobile":
			force_mobile = true
	if force_mobile or target.x < 500:
		DeviceProfile.mobile_ui = true
		DeviceProfile.touch_controls = true
		# Match the real mobile UI canvas (DeviceProfile.MOBILE_CONTENT_SCALE);
		# using 844x390 as the canvas made the probe lie about the game.
		get_tree().root.content_scale_size = Vector2i(960, 540)
	else:
		get_tree().root.content_scale_size = target
	DisplayServer.window_set_size(target)
	for i in 3:
		await get_tree().process_frame
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://ui_shots"))
	var tag := "%dx%d" % [target.x, target.y]
	await _check_tutorial_loading(tag)
	await _check_match_search(tag)
	print("LOADING_UI_DIR=", ProjectSettings.globalize_path("user://ui_shots"))
	print("LOADING_UI_FAILURES=%d" % failures)
	get_tree().quit(1 if failures > 0 else 0)


## The tutorial loading screen is the Welcome key art with the big logo: this is
## the state the owner screenshotted with the logo on the heroes' heads.
func _check_tutorial_loading(tag: String) -> void:
	var screen := _screen_rect()
	var scene := (load("res://scenes/LoadingScreen.tscn") as PackedScene).instantiate()
	add_child(scene)
	for i in 4:
		await get_tree().process_frame
	scene.call("_show_tutorial_card")
	for i in 6:
		await get_tree().process_frame

	var card := scene.get("welcome_card") as Control
	var logo := card.get("welcome_logo") as TextureRect if card != null else null
	var hero_band: Rect2 = scene.call("hero_band_rect")
	var bar := scene.get("progress_bar") as ProgressBar
	var heading := scene.get("search_label") as Label
	var stage := scene.get("connection_hint") as Label

	_check(logo != null, "карточка обучения построена")
	if logo != null:
		var logo_rect := logo.get_global_rect()
		_print_rect("tutorial_logo", logo_rect)
		_check(not logo_rect.intersects(hero_band), "логотип не перекрывает моделей героев")
		_check(screen.encloses(logo_rect), "логотип целиком на экране")
		_check(
			logo_rect.size.x >= screen.size.x * 0.30,
			"логотип заметный (%.0f px = %.0f%% ширины)"
				% [logo_rect.size.x, 100.0 * logo_rect.size.x / screen.size.x]
		)
		_check(
			logo_rect.size.x <= screen.size.x * 0.45,
			"логотип не раздут (%.0f px = %.0f%% ширины)"
				% [logo_rect.size.x, 100.0 * logo_rect.size.x / screen.size.x]
		)
		if heading != null:
			_check(
				not logo_rect.intersects(heading.get_global_rect()),
				"логотип не наезжает на «ЗАГРУЗКА ОБУЧЕНИЯ»"
			)

	_check_block_at_bottom(screen, bar, stage, "обучение")
	if heading != null:
		_print_rect("tutorial_heading", heading.get_global_rect())
		_check(screen.encloses(heading.get_global_rect()), "«ЗАГРУЗКА ОБУЧЕНИЯ» на экране")
		if logo != null:
			_check(
				not heading.get_global_rect().intersects(logo.get_global_rect()),
				"блок подписей не пересекается с логотипом"
			)
		if bar != null:
			_check(
				not heading.get_global_rect().intersects(bar.get_global_rect()),
				"заголовок не пересекается со шкалой"
			)
	await _save_shot("loading45_%s.png" % tag)
	scene.queue_free()
	await get_tree().process_frame


## Match search: badge/consent gone, block pinned to the bottom, tip above it.
func _check_match_search(tag: String) -> void:
	var screen := _screen_rect()
	var scene := (load("res://scenes/LoadingScreen.tscn") as PackedScene).instantiate()
	add_child(scene)
	for i in 6:
		await get_tree().process_frame
	var badge := scene.find_child("AgeRatingBadge", true, false)
	var consent := scene.find_child("LegalConsent", true, false) as Label
	_check(badge == null, "12+ badge is not in the match search")
	_check(consent == null, "legal consent label is removed from the match search")

	var logo := scene.get_node_or_null("GameLogo") as Control
	var hero_band: Rect2 = scene.call("hero_band_rect")
	var bar := scene.get("progress_bar") as ProgressBar
	var heading := scene.get("search_label") as Label
	var found := scene.get("found_count_label") as Label
	var stage := scene.get("connection_hint") as Label
	var caption := scene.get("tip_caption_label") as Label
	var tip := scene.get("tip_label") as Label

	if logo != null:
		var logo_rect := logo.get_global_rect()
		_print_rect("search_logo", logo_rect)
		_check(not logo_rect.intersects(hero_band), "логотип поиска не перекрывает героев")
		_check(screen.encloses(logo_rect), "логотип поиска на экране")
		for pair in [["header_logo_block", heading], ["header_logo_tip", caption], ["header_logo_tip_text", tip]]:
			var other := pair[1] as Control
			if other == null:
				continue
			_check(
				not logo_rect.intersects(other.get_global_rect()),
				"логотип поиска не пересекает %s" % String(pair[0])
			)
	_check_block_at_bottom(screen, bar, stage, "поиск")

	if found != null:
		_print_rect("search_found", found.get_global_rect())
		_check(screen.encloses(found.get_global_rect()), "строка «Игроки найдены» на экране")
		if bar != null:
			_check(
				not found.get_global_rect().intersects(bar.get_global_rect()),
				"строка «Игроки найдены» не пересекает шкалу"
			)
	if caption != null:
		_print_rect("search_tip_caption", caption.get_global_rect())
		_check(screen.encloses(caption.get_global_rect()), "«ПОЛЕЗНЫЙ СОВЕТ» на экране")
	if tip != null:
		_print_rect("search_tip", tip.get_global_rect())
		_check(screen.encloses(tip.get_global_rect()), "совет целиком на экране")
		_check(tip.get_global_rect().size.y > 0.0, "совет имеет высоту")
		if bar != null:
			_check(
				not tip.get_global_rect().intersects(bar.get_global_rect()),
				"шкала не перекрывает полезный совет"
			)
		if heading != null:
			_check(
				not tip.get_global_rect().intersects(heading.get_global_rect()),
				"совет не наезжает на заголовок блока"
			)
		if caption != null:
			_check(
				not tip.get_global_rect().intersects(caption.get_global_rect()),
				"совет не наезжает на свою подпись"
			)
	# The tip block and the progress group must stay below the team columns.
	for panel_name in ["LightTeamPanel", "DarkTeamPanel"]:
		var panel := scene.find_child(panel_name, true, false) as Control
		if panel == null:
			continue
		var panel_rect := panel.get_global_rect()
		if caption != null:
			_check(
				not caption.get_global_rect().intersects(panel_rect),
				"%s не заходит на колонку команды" % panel_name
			)
		if bar != null:
			_check(
				not bar.get_global_rect().intersects(panel_rect),
				"шкала не заходит на колонку %s" % panel_name
			)

	await _save_shot("loading45_search_%s.png" % tag)
	# The failure state adds a "В ЛОББИ" button above the group: capture it too.
	scene.call("_on_network_failed", "Сервер недоступен")
	for i in 5:
		await get_tree().process_frame
	var back := scene.get("back_button") as Control
	if back != null:
		var back_rect := back.get_global_rect()
		_print_rect("failed_back", back_rect)
		_check(screen.encloses(back_rect), "кнопка «В ЛОББИ» на экране")
		if bar != null:
			_check(
				not back_rect.intersects(bar.get_global_rect()),
				"кнопка «В ЛОББИ» не пересекает шкалу"
			)
		if stage != null:
			_check(
				not back_rect.intersects(stage.get_global_rect()),
				"кнопка «В ЛОББИ» не пересекает строку стадии"
			)
	await _save_shot("loading45_failed_%s.png" % tag)
	scene.queue_free()
	await get_tree().process_frame


## Scale and the percent/stage line: both inside the screen with a real gutter
## at the bottom, above each other, never on the tip.
func _check_block_at_bottom(screen: Rect2, bar: ProgressBar, stage: Label, state: String) -> void:
	if bar == null or stage == null:
		_check(false, "блок прогресса построен (%s)" % state)
		return
	var bar_rect := bar.get_global_rect()
	var stage_rect := stage.get_global_rect()
	_print_rect("%s_bar" % state, bar_rect)
	_print_rect("%s_stage" % state, stage_rect)
	_check(screen.encloses(bar_rect), "шкала целиком на экране (%s)" % state)
	_check(screen.encloses(stage_rect), "строка процента/стадии на экране (%s)" % state)
	var bottom_gap := screen.size.y - stage_rect.end.y
	_check(
		bottom_gap >= 8.0,
		"строка процента/стадии с отступом от низа (%.1f px, %s)" % [bottom_gap, state]
	)
	var bar_bottom_gap := screen.size.y - bar_rect.end.y
	_check(
		bar_bottom_gap >= 8.0,
		"шкала с отступом от низа (%.1f px, %s)" % [bar_bottom_gap, state]
	)
	_check(
		not bar_rect.intersects(stage_rect),
		"шкала не пересекает строку процента/стадии (%s)" % state
	)
	_check(
		bar_rect.position.y > screen.size.y * 0.75,
		"блок прогресса опущен вниз (шкала на %.0f%% высоты, %s)"
			% [100.0 * bar_rect.position.y / screen.size.y, state]
	)


func _screen_rect() -> Rect2:
	return Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size)


func _save_shot(file_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := ProjectSettings.globalize_path("user://ui_shots/%s" % file_name)
	image.save_png(path)
	print("LOADING_UI_SHOT=", path)


func _print_rect(label: String, rect: Rect2) -> void:
	print("LOADING_UI_RECT %s=(%.1f,%.1f %.1fx%.1f) bottom=%.1f"
		% [label, rect.position.x, rect.position.y, rect.size.x, rect.size.y, rect.end.y])


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)
