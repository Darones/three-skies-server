extends Node

## Loading/search screen probe.
##
## Covers the owner's 30.11–01.12 screenshots:
##  - the logo card of the tutorial loading screen: the "НЕБЕСНЫЕ ОСКОЛКИ"
##    logo must stay above the three heroes on the key-art podium;
##  - the match-search logo takes the whole free band above the columns (it is
##    no longer a thin strip) and still never touches the title or the panels;
##  - the pilot cards are compact plates of 60–70% of the column width, centred,
##    three equal rows (they used to stretch over the whole column);
##  - the team headings ("СВЕТ", "ТЬМА") are bright and bold enough to read on
##    the dark plate (checked by luminance, not by eye);
##  - one source of information: no total counter over the scale, no second
##    "поиск" line, no warmup chip, one countdown line;
##  - the progress group (heading, scale, percent/stage line) is pinned to the
##    bottom edge as one unit, at least 8 px from the bottom;
##  - no 12+ badge and no consent text on the match search.
##
## Run windowed (screenshots need a real renderer):
##   godot_console --path . tools/LoadingUiProbe.tscn
##   godot_console --path . tools/LoadingUiProbe.tscn -- --layout=1168x540 --mobile
##
## Shots: user://ui_shots/loading45_<WxH>.png (tutorial card),
##        loading45_search_<WxH>.png, loading45_failed_<WxH>.png, plus the
##        report copies ui_shots/search_<WxH>.png inside the project.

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


## Match search: badge/consent gone, big logo band, compact centred cards,
## readable column headings, one status line, block pinned to the bottom.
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
	var title := scene.get("title_label") as Label
	var bar := scene.get("progress_bar") as ProgressBar
	var heading := scene.get("search_label") as Label
	var found := scene.get("found_count_label") as Label
	var stage := scene.get("connection_hint") as Label
	var caption := scene.get("tip_caption_label") as Label
	var tip := scene.get("tip_label") as Label
	var warmup := scene.get("warmup_panel") as Control

	# Task 13: no "Прогрев боя: N% / Бойцы и скины" chip on the search screen.
	# The warmup itself is covered by tools/loading_warmup_probe.gd, which runs
	# the real bot-fallback search; this scene only proves the chip is hidden.
	_check(warmup == null or not warmup.visible, "чип «Прогрев боя» скрыт")
	if warmup != null:
		var warmup_rect := warmup.get_global_rect()
		_print_rect("search_warmup_chip", warmup_rect)
		_check(not warmup.is_visible_in_tree(), "чип прогрева не рисуется")

	if logo != null:
		var logo_rect := logo.get_global_rect()
		_print_rect("search_logo", logo_rect)
		_check(not logo_rect.intersects(hero_band), "логотип поиска не перекрывает героев")
		_check(screen.encloses(logo_rect), "логотип поиска на экране")
		# Task 11: the old strip was 146x82 on the phone, the new band is bigger
		# on every canvas; 17% of the width catches a regression to the strip.
		_check(
			logo_rect.size.x >= screen.size.x * 0.17,
			"логотип заметный (%.0f px = %.0f%% ширины)"
				% [logo_rect.size.x, 100.0 * logo_rect.size.x / screen.size.x]
		)
		if title != null:
			_print_rect("search_title", title.get_global_rect())
			_check(
				not logo_rect.intersects(title.get_global_rect()),
				"логотип не наезжает на «ПОИСК МАТЧА»"
			)
		for pair in [["header_logo_block", heading], ["header_logo_tip", caption], ["header_logo_tip_text", tip]]:
			var other := pair[1] as Control
			if other == null:
				continue
			_check(
				not logo_rect.intersects(other.get_global_rect()),
				"логотип поиска не пересекает %s" % String(pair[0])
			)
		for panel_name in ["LightTeamPanel", "DarkTeamPanel"]:
			var panel := scene.find_child(panel_name, true, false) as Control
			if panel == null:
				continue
			_check(
				not logo_rect.intersects(panel.get_global_rect()),
				"логотип не заходит на колонку %s" % panel_name
			)
	_check_block_at_bottom(screen, bar, stage, "поиск")

	# Task 15: one source of information — no total counter duplicating "0/3".
	_check(found == null or not found.visible, "счётчик «Игроки найдены» убран (дубль 0/3)")
	_check(heading != null and heading.text.strip_edges().is_empty(), "под заголовком нет второго «поиска»")
	_check_no_duplicate_text(scene)
	_check_roster_cards(screen, scene)
	_check_team_headings(scene)
	_check_versus_centered(screen, scene)
	await _check_skin_cards(scene)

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

	await _save_shot("loading45_search_%s.png" % tag, "ui_shots/search_%s.png" % tag)
	# Task 15: the countdown is drawn in one place only.
	scene.call("_on_lobby_state", [], 7000)
	for i in 3:
		await get_tree().process_frame
	_check_countdown_single(scene)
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


## A skin card replaces the class face and the class line says the skin's name.
## The roster below is the real lobby_state shape, with skin_id per player.
func _check_skin_cards(scene: Node) -> void:
	scene.call("_fill_lobby_slots", [
		{"id": 1, "name": "Рейнджер", "class": 2, "team": 0, "skin_id": 3, "bot": false},
		{"id": 2, "name": "Варвар", "class": 0, "team": 0, "skin_id": 1, "bot": false},
		{"id": 3, "name": "Светлый", "class": 1, "team": 0, "skin_id": 0, "bot": false},
		{"id": -4, "name": "Скелет-воин", "class": 0, "team": 1, "skin_id": 4, "bot": true},
		{"id": -5, "name": "Скелет-маг", "class": 1, "team": 1, "skin_id": 7, "bot": true},
		{"id": -6, "name": "Скелет-разбойник", "class": 2, "team": 1, "skin_id": 6, "bot": true},
	])
	for _i in 5:
		await get_tree().process_frame
	var checks := [
		# The square avatar frame must get the skin's FACE, not the tall 3:4
		# shop card (that one was centre-cropped to a torso).
		[0, 0, "face_3.webp", "Рейнджер"],
		[1, 0, "face_4.webp", "Скелет-воин"],
		[1, 1, "face_7.webp", "Скелет-маг"],
		[1, 2, "face_6.webp", "Скелет-разбойник"],
	]
	for check in checks:
		var team_index := int(check[0])
		var slot_index := int(check[1])
		var panel_name := "LightTeamPanel" if team_index == 0 else "DarkTeamPanel"
		var panel := scene.find_child(panel_name, true, false) as Control
		var card: Control = null
		if panel != null:
			card = panel.find_child("PlayerSlot_%d" % (slot_index + 1), true, false) as Control
		if card == null:
			_check(false, "%s: слот %d для карточки скина" % [panel_name, slot_index + 1])
			continue
		var portrait := card.find_child("ClassIcon", true, false) as TextureRect
		var class_label := card.find_child("SlotClass", true, false) as Label
		var path := portrait.texture.resource_path if portrait != null and portrait.texture != null else ""
		_check(path.ends_with(String(check[2])), "%s слот %d: арт скина (%s)" % [panel_name, slot_index + 1, path])
		_check(class_label != null and class_label.text.contains(String(check[3])),
			"%s слот %d: имя скина «%s» (текст %s)" % [
				panel_name, slot_index + 1, String(check[3]),
				class_label.text if class_label != null else "<none>",
			])
	await _save_shot("loading45_search_skins.png", "docs/qa-sideskins/search_skins.png")


## No two visible labels on the screen carry the same text (the ghost cards and
## the per-team counters are parts of the layout, not copies of a status).
func _check_no_duplicate_text(scene: Node) -> void:
	var seen: Dictionary = {}
	for node in scene.find_children("*", "Label", true, false):
		var label := node as Label
		if label == null or not label.is_visible_in_tree():
			continue
		var key := label.text.strip_edges().to_lower()
		if key.is_empty():
			continue
		if _inside(label, "PlayerSlot_") or label.name == "TeamCount":
			continue
		if seen.has(key):
			_check(false, "дубль текста «%s» (%s и %s)" % [label.text, seen[key], label.name])
			return
		seen[key] = label.name
	_check(true, "на экране нет дублей текста (%d уникальных)" % seen.size())


## The countdown appears in exactly one visible label.
func _check_countdown_single(scene: Node) -> void:
	var matches := 0
	for node in scene.find_children("*", "Label", true, false):
		var label := node as Label
		if label == null or not label.is_visible_in_tree():
			continue
		if label.text.to_lower().contains("начнётс") or label.text.to_lower().contains("начнетс"):
			matches += 1
	_check(matches == 1, "отсчёт «Бой начнётся…» ровно в одной строке (%d)" % matches)


func _inside(node: Node, prefix: String) -> bool:
	var current := node.get_parent()
	while current != null:
		if String(current.name).begins_with(prefix):
			return true
		current = current.get_parent()
	return false


## Task 14: slots are compact fixed-width plates, centred in their column, three
## equal rows that keep one height.
func _check_roster_cards(screen: Rect2, scene: Node) -> void:
	for team_index in range(2):
		var panel_name := "LightTeamPanel" if team_index == 0 else "DarkTeamPanel"
		var panel := scene.find_child(panel_name, true, false) as Control
		if panel == null:
			_check(false, "колонка %s построена" % panel_name)
			continue
		var panel_rect := panel.get_global_rect()
		var first := Rect2()
		for slot_index in range(3):
			var card := panel.find_child("PlayerSlot_%d" % (slot_index + 1), true, false) as Control
			if card == null:
				_check(false, "%s: карточка %d построена" % [panel_name, slot_index + 1])
				continue
			var rect := card.get_global_rect()
			_print_rect("%s_card_%d" % [panel_name, slot_index + 1], rect)
			_check(
				rect.size.x <= panel_rect.size.x * 0.70,
				"%s: карточка %d не шире 70%% колонки (%.0f из %.0f)"
					% [panel_name, slot_index + 1, rect.size.x, panel_rect.size.x]
			)
			var delta := absf(rect.get_center().x - panel_rect.get_center().x)
			_check(
				delta <= 2.0,
				"%s: карточка %d по центру колонки (сдвиг %.1f px)"
					% [panel_name, slot_index + 1, delta]
			)
			if screen.size.x >= 1100.0:
				_check(
					rect.size.x >= 280.0,
					"%s: карточка %d не уже 280 px (%.0f)" % [panel_name, slot_index + 1, rect.size.x]
				)
			if slot_index == 0:
				first = rect
			else:
				_check(
					absf(rect.size.x - first.size.x) <= 1.0 and absf(rect.size.y - first.size.y) <= 1.0,
					"%s: карточка %d одного размера с первой (%.0fx%.0f)"
						% [panel_name, slot_index + 1, rect.size.x, rect.size.y]
				)


## Task 12: the column headings read on the dark plate — bright text, bold, and
## a real luminance ratio against the panel colour.
func _check_team_headings(scene: Node) -> void:
	for team_index in range(2):
		var panel_name := "LightTeamPanel" if team_index == 0 else "DarkTeamPanel"
		var panel := scene.find_child(panel_name, true, false) as Control
		var heading: Label = null
		if panel != null:
			heading = panel.find_child("TeamTitle", true, false) as Label
		if heading == null:
			_check(false, "%s: заголовок колонки построен" % panel_name)
			continue
		var text_color := heading.get_theme_color("font_color")
		var plate := Color(0.024, 0.039, 0.075)
		if panel.has_theme_stylebox_override("panel"):
			var style := panel.get_theme_stylebox("panel") as StyleBoxFlat
			if style != null:
				plate = style.bg_color
		var text_luma := _perceived_luma(text_color)
		var plate_luma := _perceived_luma(plate)
		var ratio := (maxf(text_luma, plate_luma) + 0.05) / (minf(text_luma, plate_luma) + 0.05)
		print("LOADING_UI_CONTRAST %s text=(%.2f,%.2f,%.2f) luma=%.3f plate_luma=%.3f ratio=%.1f"
			% [panel_name, text_color.r, text_color.g, text_color.b, text_luma, plate_luma, ratio])
		_check(
			text_luma >= 0.80,
			"%s: текст «%s» светлый (luma %.2f)" % [panel_name, heading.text, text_luma]
		)
		_check(
			ratio >= 8.0,
			"%s: контраст «%s» к плашке %.1f:1" % [panel_name, heading.text, ratio]
		)
		_check(
			heading.get_theme_font("font").resource_path.to_lower().contains("bold"),
			"%s: заголовок жирный" % panel_name
		)


## The VS badge stays exactly in the middle of the screen after the cards shrank.
func _check_versus_centered(screen: Rect2, scene: Node) -> void:
	var versus := scene.get("versus_badge") as Control
	if versus == null:
		_check(false, "бейдж «VS» построен")
		return
	var rect := versus.get_global_rect()
	_print_rect("search_vs", rect)
	var delta := absf(rect.get_center().x - screen.size.x * 0.5)
	_check(delta <= 2.0, "«VS» по центру экрана (сдвиг %.1f px)" % delta)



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


func _save_shot(file_name: String, project_name := "") -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := ProjectSettings.globalize_path("user://ui_shots/%s" % file_name)
	image.save_png(path)
	print("LOADING_UI_SHOT=", path)
	if project_name.is_empty():
		return
	# A copy inside the project (ui_shots/…) for the owner's report.
	var project_path := ProjectSettings.globalize_path("res://%s" % project_name)
	DirAccess.make_dir_recursive_absolute(project_path.get_base_dir())
	image.save_png(project_path)
	print("LOADING_UI_SHOT_PROJECT=", project_path)


## Perceived lightness (0..1) of an sRGB colour: the number the owner's eye
## reads on a dark plate.
func _perceived_luma(color: Color) -> float:
	return 0.299 * color.r + 0.587 * color.g + 0.114 * color.b


func _print_rect(label: String, rect: Rect2) -> void:
	print("LOADING_UI_RECT %s=(%.1f,%.1f %.1fx%.1f) bottom=%.1f"
		% [label, rect.position.x, rect.position.y, rect.size.x, rect.size.y, rect.end.y])


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)
