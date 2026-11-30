extends Control

signal back_requested

const SETTINGS_PATH := "user://settings.cfg"
const LEGACY_SETTINGS_PATH := "user://game_settings.cfg"
const UI_FONT := preload("res://assets/fonts/Philosopher-Regular.ttf")
# Support opens the community group of the current platform (VK or OK), with
# the support e-mail as the standalone fallback. See scripts/support_links.gd.
const SUPPORT_LINKS := preload("res://scripts/support_links.gd")
const CREDITS_SCRIPT = preload("res://credits/licenses.gd")
const CONTROL_BINDINGS := [
	{"action": "move_forward", "label": "Движение вперёд"},
	{"action": "move_back", "label": "Движение назад"},
	{"action": "move_left", "label": "Движение влево"},
	{"action": "move_right", "label": "Движение вправо"},
	{"action": "ability_1", "label": "Навык 1"},
	{"action": "ability_2", "label": "Навык 2"},
	{"action": "ability_3", "label": "Навык 3"},
]

# On/off rows. The stock CheckButton drew as a bare dot on the dark panel,
# so the FPS switch read as "nothing here". These colours drive the custom
# rows built by _make_toggle_row().
const TOGGLE_OFF_BORDER := Color(0.45, 0.55, 0.7)
const TOGGLE_ON_BORDER := Color(0.95, 0.76, 0.38)
const TOGGLE_TEXT_OFF := Color(0.84, 0.88, 0.96)
const TOGGLE_TEXT_ON := Color(1.0, 0.91, 0.63)
const TOGGLE_ROW_HEIGHT := 46.0

var mobile_layout := false
var volume_slider: HSlider
var vibration_toggle: Button
var fps_toggle: Button
var quality_buttons: Dictionary = {}
var current_volume := 1.0
var listening_action := ""
var binding_buttons: Dictionary = {}
var status_label: Label
var credits_overlay: ColorRect
var reset_dialog: ConfirmationDialog
var delete_dialog: ConfirmationDialog


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mobile_layout = DeviceProfile.mobile_ui
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	_build_panel()
	_load_settings()
	if not NetworkClient.account_deleted.is_connected(_on_account_deleted):
		NetworkClient.account_deleted.connect(_on_account_deleted)


func _build_panel() -> void:
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.005, 0.008, 0.018, 0.88)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var panel := PanelContainer.new()
	panel.name = "SettingsPanel"
	if mobile_layout:
		panel.anchor_left = 0.04
		panel.anchor_top = 0.06
		panel.anchor_right = 0.96
		panel.anchor_bottom = 0.94
	else:
		panel.set_anchors_preset(Control.PRESET_CENTER)
		panel.anchor_left = 0.5
		panel.anchor_top = 0.5
		panel.anchor_right = 0.5
		panel.anchor_bottom = 0.5
		panel.offset_left = -320.0
		panel.offset_top = -325.0
		panel.offset_right = 320.0
		panel.offset_bottom = 325.0
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.035, 0.045, 0.07, 0.99)
	panel_style.border_color = Color(0.78, 0.62, 0.32)
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(12)
	panel_style.content_margin_left = 18.0
	panel_style.content_margin_right = 18.0
	panel_style.content_margin_top = 14.0
	panel_style.content_margin_bottom = 14.0
	panel.add_theme_stylebox_override("panel", panel_style)
	add_child(panel)

	# Header, Back and the legal footer stay outside the scroll: on a 734 px
	# high desktop the eight key-binding rows used to push "Назад" and all
	# three footer links out of the visible area.
	var root := VBoxContainer.new()
	root.name = "SettingsRoot"
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", 10)
	panel.add_child(root)

	var scroll := ScrollContainer.new()
	scroll.name = "SettingsScroll"
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var layout := VBoxContainer.new()
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout.add_theme_constant_override("separation", 10)
	scroll.add_child(layout)

	var header := HBoxContainer.new()
	root.add_child(header)
	var title := _make_label("НАСТРОЙКИ", 28, Color(0.95, 0.76, 0.38))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	header.add_child(title)
	var back_button := _make_button("<-", false)
	back_button.custom_minimum_size = Vector2(48.0, 42.0)
	back_button.add_theme_font_size_override("font_size", _fs(22))
	back_button.pressed.connect(_on_back_pressed)
	header.add_child(back_button)
	root.add_child(scroll)

	layout.add_child(_make_label("ЗВУК", 17, Color(0.9, 0.92, 0.98)))
	var volume_row := HBoxContainer.new()
	volume_row.add_theme_constant_override("separation", 12)
	layout.add_child(volume_row)
	var volume_label := _make_label("Общая громкость", 15, Color(0.76, 0.8, 0.89))
	volume_label.custom_minimum_size = Vector2(160.0, 36.0)
	volume_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	volume_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	volume_row.add_child(volume_label)
	volume_slider = HSlider.new()
	volume_slider.name = "MasterVolume"
	volume_slider.min_value = 0.0
	volume_slider.max_value = 1.0
	volume_slider.step = 0.01
	volume_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	volume_slider.custom_minimum_size = Vector2(100.0, 36.0)
	volume_slider.value_changed.connect(_on_volume_changed)
	volume_row.add_child(volume_slider)

	layout.add_child(_make_label("ГРАФИКА", 17, Color(0.9, 0.92, 0.98)))
	var quality_row := HBoxContainer.new()
	quality_row.add_theme_constant_override("separation", 8)
	layout.add_child(quality_row)
	var quality_label := _make_label("Качество", 15, Color(0.76, 0.8, 0.89))
	quality_label.custom_minimum_size = Vector2(160.0, 36.0)
	quality_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	quality_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	quality_row.add_child(quality_label)
	for entry in [["low", "Низкое"], ["medium", "Среднее"], ["high", "Высокое"]]:
		var quality_button := _make_button(String(entry[1]), false)
		quality_button.name = "Quality_" + String(entry[0])
		quality_button.toggle_mode = true
		quality_button.custom_minimum_size = Vector2(0.0, 36.0)
		quality_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		quality_button.add_theme_font_size_override("font_size", _fs(15))
		quality_button.pressed.connect(_on_quality_selected.bind(String(entry[0])))
		quality_row.add_child(quality_button)
		quality_buttons[String(entry[0])] = quality_button

	# The "Показывать FPS" row is no longer shown: testing is over and the
	# switch was only ever used by the owner. The FPS counter itself stays
	# wired to DeviceProfile.show_fps (and the saved value is still loaded),
	# only the control is not created for either layout.
	var show_haptics := mobile_layout and not OS.has_feature("web")
	if show_haptics:
		vibration_toggle = _make_toggle_row("Вибрация", "VibrationToggle")
		vibration_toggle.toggled.connect(_on_vibration_toggled)
		layout.add_child(vibration_toggle)
		_refresh_toggle_visual(vibration_toggle, Haptics.is_enabled())
	elif not mobile_layout:
		layout.add_child(_make_label("УПРАВЛЕНИЕ · нажмите кнопку и задайте новую клавишу", 15, Color(0.9, 0.92, 0.98)))
		for binding in CONTROL_BINDINGS:
			_build_binding_row(layout, String(binding["action"]), String(binding["label"]))

	# Legal/support block. It lives inside the scroll on purpose: the header,
	# Back button and the danger footer must keep their height at 844x390.
	layout.add_child(_make_label("ИНФОРМАЦИЯ", 17, Color(0.9, 0.92, 0.98)))
	var support_button := _make_button("Поддержка / Сообщество", false)
	support_button.name = "SupportButton"
	support_button.custom_minimum_size = Vector2(0.0, 40.0)
	support_button.add_theme_font_size_override("font_size", _fs(16))
	support_button.pressed.connect(_open_support)
	layout.add_child(support_button)
	var support_contact := _make_label(_support_contact_text(), 13, Color(0.62, 0.7, 0.82))
	support_contact.name = "SupportContact"
	support_contact.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	support_contact.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(support_contact)

	status_label = _make_label("", 13, Color(0.76, 0.8, 0.89))
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	status_label.visible = false
	root.add_child(status_label)
	var close_button := _make_button("Назад", true)
	close_button.custom_minimum_size = Vector2(0.0, 46.0)
	close_button.pressed.connect(_on_back_pressed)
	root.add_child(close_button)

	# Footer: deliberately tiny and low-contrast so these rare actions are
	# not pressed by accident. Placed below the Back button. The red still
	# has to pass AA on the near-black panel: the old 0.86/0.24/0.22 sat at
	# ~4.4:1, so both destructive links are a step lighter (~5.5:1) while
	# staying clearly red against the pale body text.
	var footer := VBoxContainer.new()
	footer.name = "SettingsFooter"
	footer.add_theme_constant_override("separation", 2)
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	root.add_child(footer)
	var credits_link := _make_flat_link("Авторы и лицензии", Color(0.7, 0.76, 0.88), 16 if mobile_layout else 15)
	credits_link.name = "CreditsButton"
	credits_link.pressed.connect(_open_credits)
	footer.add_child(credits_link)
	var reset_link := _make_flat_link("Сбросить общий прогресс", Color(0.86, 0.4, 0.36), 16 if mobile_layout else 15)
	reset_link.name = "ResetProgressButton"
	reset_link.pressed.connect(_confirm_reset_progress)
	footer.add_child(reset_link)
	var delete_link := _make_flat_link("Удалить данные", Color(0.94, 0.33, 0.3), 16 if mobile_layout else 15)
	delete_link.name = "DeleteAccountButton"
	delete_link.pressed.connect(_confirm_delete_account)
	footer.add_child(delete_link)


func _build_binding_row(parent: VBoxContainer, action: String, label_text: String) -> void:
	var row := HBoxContainer.new()
	row.custom_minimum_size = Vector2(0.0, 34.0)
	row.add_theme_constant_override("separation", 12)
	parent.add_child(row)
	var label := _make_label(label_text, 14, Color(0.76, 0.8, 0.89))
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label)
	var button := _make_button("", false)
	button.name = "Binding_" + action
	button.custom_minimum_size = Vector2(170.0, 34.0)
	button.pressed.connect(_begin_rebind.bind(action))
	row.add_child(button)
	binding_buttons[action] = button
	_update_binding_button(action)


func _make_label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", UI_FONT)
	label.add_theme_font_size_override("font_size", _fs(font_size))
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _make_button(text: String, primary: bool) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_override("font", UI_FONT)
	button.add_theme_font_size_override("font_size", _fs(17))
	button.add_theme_color_override("font_color", Color(0.95, 0.76, 0.38) if primary else Color(0.9, 0.92, 0.98))
	button.add_theme_stylebox_override("normal", _button_style(primary, false))
	button.add_theme_stylebox_override("hover", _button_style(primary, true))
	button.add_theme_stylebox_override("pressed", _button_style(primary, true))
	return button


func _make_flat_link(text: String, color: Color, font_size: int) -> Button:
	var button := Button.new()
	button.text = text
	button.flat = true
	button.focus_mode = Control.FOCUS_NONE
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.add_theme_font_override("font", UI_FONT)
	button.add_theme_font_size_override("font_size", font_size)
	button.add_theme_color_override("font_color", color)
	button.add_theme_color_override("font_hover_color", color.lightened(0.25))
	button.add_theme_color_override("font_pressed_color", color)
	var empty := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		button.add_theme_stylebox_override(state, empty)
	return button


func _button_style(primary: bool, hovered: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.18, 0.14, 0.08, 0.94) if primary else Color(0.07, 0.09, 0.13, 0.93)
	style.border_color = Color(0.95, 0.76, 0.38) if primary else Color(0.46, 0.54, 0.69, 0.82)
	if hovered:
		style.bg_color = Color(0.27, 0.21, 0.11, 1.0) if primary else Color(0.12, 0.16, 0.22, 1.0)
		style.border_color = Color(1.0, 0.88, 0.58) if primary else Color(0.76, 0.84, 0.98)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	return style


func _make_toggle_row(label_text: String, node_name: String) -> Button:
	# A row that cannot be missed: 46 px tall, 2 px frame, the state spelled
	# out in the text and a compact pill switch with a knob on the right.
	var button := Button.new()
	button.name = node_name
	button.toggle_mode = true
	button.focus_mode = Control.FOCUS_NONE
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.custom_minimum_size = Vector2(0.0, TOGGLE_ROW_HEIGHT)
	button.add_theme_font_override("font", UI_FONT)
	button.add_theme_font_size_override("font_size", _fs(19))
	button.set_meta("toggle_label", label_text)

	var track := Panel.new()
	track.name = "SwitchTrack"
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	track.anchor_left = 1.0
	track.anchor_right = 1.0
	track.anchor_top = 0.5
	track.anchor_bottom = 0.5
	track.offset_left = -68.0
	track.offset_right = -16.0
	track.offset_top = -13.0
	track.offset_bottom = 13.0
	button.add_child(track)

	var knob := Panel.new()
	knob.name = "SwitchKnob"
	knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	track.add_child(knob)

	button.set_meta("toggle_track", track)
	button.set_meta("toggle_knob", knob)
	_refresh_toggle_visual(button, false)
	return button


func _refresh_toggle_visual(button: Button, enabled: bool) -> void:
	if button == null or not is_instance_valid(button):
		return
	# set_pressed_no_signal keeps this usable from _load_settings(): no signal,
	# no second save, but the row still shows the stored state.
	button.set_pressed_no_signal(enabled)
	var label_text := String(button.get_meta("toggle_label", "Переключатель"))
	button.text = "%s: %s" % [label_text, "ВКЛ" if enabled else "ВЫКЛ"]
	var text_color := TOGGLE_TEXT_ON if enabled else TOGGLE_TEXT_OFF
	button.add_theme_color_override("font_color", text_color)
	button.add_theme_color_override("font_pressed_color", text_color)
	button.add_theme_color_override("font_focus_color", text_color)
	button.add_theme_color_override("font_hover_color", text_color.lightened(0.14))
	button.add_theme_color_override("font_hover_pressed_color", text_color.lightened(0.14))
	# Every state gets the same border width and corner radius, so hover and
	# press only change the brightness - the row never jumps.
	button.add_theme_stylebox_override("normal", _toggle_style(enabled, false))
	button.add_theme_stylebox_override("hover", _toggle_style(enabled, true))
	button.add_theme_stylebox_override("pressed", _toggle_style(enabled, true))
	button.add_theme_stylebox_override("hover_pressed", _toggle_style(enabled, true))
	var track: Panel = button.get_meta("toggle_track", null)
	if track != null and is_instance_valid(track):
		track.add_theme_stylebox_override("panel", _toggle_track_style(enabled))
	var knob: Panel = button.get_meta("toggle_knob", null)
	if knob != null and is_instance_valid(knob):
		knob.add_theme_stylebox_override("panel", _toggle_knob_style(enabled))
		_place_toggle_knob(knob, enabled)


func _toggle_style(enabled: bool, hovered: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	if enabled:
		style.bg_color = Color(0.24, 0.19, 0.09, 1.0) if hovered else Color(0.16, 0.13, 0.07, 0.96)
	else:
		style.bg_color = Color(0.11, 0.14, 0.2, 1.0) if hovered else Color(0.06, 0.08, 0.13, 0.95)
	style.border_color = TOGGLE_ON_BORDER if enabled else TOGGLE_OFF_BORDER
	if hovered:
		style.border_color = style.border_color.lightened(0.2)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.content_margin_left = 14.0
	# Room for the 52 px switch plus its right margin, so the label never
	# runs under the pill at any width.
	style.content_margin_right = 82.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 6.0
	return style


func _toggle_track_style(enabled: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.3, 0.24, 0.1, 1.0) if enabled else Color(0.03, 0.05, 0.09, 1.0)
	style.border_color = TOGGLE_ON_BORDER if enabled else TOGGLE_OFF_BORDER
	style.set_border_width_all(2)
	style.set_corner_radius_all(13)
	return style


func _toggle_knob_style(enabled: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = TOGGLE_ON_BORDER if enabled else Color(0.7, 0.78, 0.9)
	style.set_corner_radius_all(9)
	return style


func _place_toggle_knob(knob: Control, enabled: bool) -> void:
	knob.anchor_top = 0.5
	knob.anchor_bottom = 0.5
	knob.offset_top = -9.0
	knob.offset_bottom = 9.0
	if enabled:
		knob.anchor_left = 1.0
		knob.anchor_right = 1.0
		knob.offset_left = -22.0
		knob.offset_right = -4.0
	else:
		knob.anchor_left = 0.0
		knob.anchor_right = 0.0
		knob.offset_left = 4.0
		knob.offset_right = 22.0


func _make_danger_button(text: String) -> Button:
	var button := _make_button(text, false)
	button.add_theme_color_override("font_color", Color(1.0, 0.56, 0.5))
	button.add_theme_color_override("font_hover_color", Color(1.0, 0.75, 0.7))
	button.add_theme_stylebox_override("normal", _danger_style(false))
	button.add_theme_stylebox_override("hover", _danger_style(true))
	button.add_theme_stylebox_override("pressed", _danger_style(true))
	return button


func _danger_style(hovered: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.18, 0.05, 0.06, 0.95) if not hovered else Color(0.3, 0.08, 0.09, 1.0)
	style.border_color = Color(0.85, 0.28, 0.24, 1.0) if not hovered else Color(1.0, 0.45, 0.38, 1.0)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	return style


func _text_edit_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.02, 0.025, 0.04, 0.96)
	style.border_color = Color(0.3, 0.36, 0.48, 0.8)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 10.0
	style.content_margin_right = 10.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	return style


func _open_credits() -> void:
	if credits_overlay == null:
		_build_credits_overlay()
	credits_overlay.visible = true


func _credits_text() -> String:
	var text := String(CREDITS_SCRIPT.TEXT)
	if Platform.platform_id != "ok":
		return text
	# OK moderation: the application must not show links to external sites.
	# Keep the author/license lines, drop raw http(s) URLs and any line that
	# consisted only of a URL.
	var regex := RegEx.new()
	regex.compile("https?://\\S+")
	var lines := PackedStringArray()
	for line in text.split("\n"):
		var cleaned := line
		for found in regex.search_all(line):
			cleaned = cleaned.replace(found.get_string(), "")
		cleaned = cleaned.strip_edges()
		if cleaned.is_empty() and not line.strip_edges().is_empty():
			continue
		lines.append(cleaned)
	return "\n".join(lines)


func _build_credits_overlay() -> void:
	credits_overlay = ColorRect.new()
	credits_overlay.name = "CreditsOverlay"
	credits_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	credits_overlay.color = Color(0.005, 0.008, 0.018, 0.92)
	credits_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	credits_overlay.z_index = 400
	add_child(credits_overlay)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	credits_overlay.add_child(center)
	var panel := PanelContainer.new()
	panel.name = "CreditsPanel"
	var view_size := get_viewport_rect().size
	panel.custom_minimum_size = Vector2(minf(760.0, view_size.x * 0.92), minf(600.0, view_size.y * 0.9))
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.035, 0.045, 0.07, 0.99)
	panel_style.border_color = Color(0.78, 0.62, 0.32)
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(12)
	panel_style.content_margin_left = 18.0
	panel_style.content_margin_right = 18.0
	panel_style.content_margin_top = 14.0
	panel_style.content_margin_bottom = 14.0
	panel.add_theme_stylebox_override("panel", panel_style)
	center.add_child(panel)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 10)
	panel.add_child(layout)
	var header := HBoxContainer.new()
	layout.add_child(header)
	var title := _make_label("АВТОРЫ И ЛИЦЕНЗИИ", 24, Color(0.95, 0.76, 0.38))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	header.add_child(title)
	var close_button := _make_button("×", false)
	close_button.custom_minimum_size = Vector2(44, 40)
	close_button.add_theme_font_size_override("font_size", _fs(22))
	close_button.pressed.connect(_close_credits)
	header.add_child(close_button)
	var text_edit := TextEdit.new()
	text_edit.name = "CreditsText"
	text_edit.text = _credits_text()
	text_edit.editable = false
	text_edit.custom_minimum_size = Vector2(0, 260 if mobile_layout else 460)
	text_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	text_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	text_edit.add_theme_font_override("font", UI_FONT)
	text_edit.add_theme_font_size_override("font_size", _fs(15))
	text_edit.add_theme_color_override("font_color", Color(0.88, 0.9, 0.96))
	text_edit.add_theme_stylebox_override("normal", _text_edit_style())
	layout.add_child(text_edit)
	var close_bottom := _make_button("Закрыть", true)
	close_bottom.custom_minimum_size = Vector2(0.0, 44.0)
	close_bottom.pressed.connect(_close_credits)
	layout.add_child(close_bottom)


func _close_credits() -> void:
	if credits_overlay != null:
		credits_overlay.visible = false


func _confirm_reset_progress() -> void:
	if reset_dialog != null and is_instance_valid(reset_dialog):
		reset_dialog.queue_free()
	reset_dialog = ConfirmationDialog.new()
	reset_dialog.title = "Сбросить общий прогресс?"
	reset_dialog.dialog_text = "Вы потеряете всё, что успели накопить: уровни, баланс, покупки, статистику и ник. Это действие нельзя отменить."
	reset_dialog.get_ok_button().text = "Сбросить"
	reset_dialog.get_cancel_button().text = "Отмена"
	reset_dialog.get_label().autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	reset_dialog.min_size = Vector2i(520, 0)
	reset_dialog.confirmed.connect(_reset_progress)
	add_child(reset_dialog)
	reset_dialog.popup_centered()


func _confirm_delete_account() -> void:
	if delete_dialog != null and is_instance_valid(delete_dialog):
		delete_dialog.queue_free()
	delete_dialog = ConfirmationDialog.new()
	delete_dialog.title = "Удалить данные?"
	delete_dialog.dialog_text = "Будут удалены профиль, осколки, покупки, прогресс и статистика. Это действие нельзя отменить."
	delete_dialog.get_ok_button().text = "Удалить"
	delete_dialog.get_cancel_button().text = "Отмена"
	delete_dialog.get_label().autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	delete_dialog.min_size = Vector2i(520, 0)
	delete_dialog.confirmed.connect(_delete_account_data)
	add_child(delete_dialog)
	delete_dialog.popup_centered()


func _delete_account_data() -> void:
	if MetaProgression.player_id <= 0:
		_reset_progress_local()
		return
	if status_label != null:
		_set_status("Удаляем данные...")
	NetworkClient.delete_account(MetaProgression.player_id)


func _on_account_deleted(success: bool, error: String) -> void:
	if success:
		_reset_progress_local()
		return
	if status_label != null:
		_set_status("Не удалось удалить данные: %s" % error)


func _clear_web_profile_storage() -> void:
	if not OS.has_feature("web") or not Engine.has_singleton("JavaScriptBridge"):
		return
	var bridge := Engine.get_singleton("JavaScriptBridge")
	bridge.call(
		"eval",
		"try{localStorage.removeItem('three_skies_player_id');localStorage.removeItem('three_skies_nickname');}catch(e){}",
		true
	)


func _reset_progress() -> void:
	# A reset must wipe the server profile too. Clearing only user:// made the
	# next profile request restore levels, shards and purchases. Delete the
	# server row first, then clear the local files and reload.
	if MetaProgression.player_id > 0:
		if status_label != null:
			_set_status("Удаляем профиль...")
		NetworkClient.delete_account(MetaProgression.player_id)
		return
	_reset_progress_local()


func _reset_progress_local() -> void:
	# The web mirror is separate from user://; without this the old player_id
	# and nickname came back after a reset and the profile failed to load.
	_clear_web_profile_storage()
	var dir := DirAccess.open("user://")
	if dir != null:
		for file in ["lobby.cfg", "stats.cfg", "tutorial.cfg", "tutorial_done.cfg", "meta_save.cfg", "loadout.cfg"]:
			if dir.file_exists(file):
				dir.remove(file)
	MetaProgression.reset_all()
	if OS.has_feature("web"):
		var script := """
		(function() {
			function reload() {
				var url = new URL(location.href);
				url.searchParams.set('reset', Date.now().toString());
				location.replace(url.toString());
			}
			var work = Promise.resolve();
			if ('caches' in window) {
				work = work.then(function() {
					return caches.keys().then(function(keys) {
						return Promise.all(keys.map(function(key) { return caches.delete(key); }));
					});
				});
			}
			if ('serviceWorker' in navigator) {
				work = work.then(function() {
					return navigator.serviceWorker.getRegistrations().then(function(registrations) {
						return Promise.all(registrations.map(function(registration) { return registration.unregister(); }));
					});
				});
			}
			work.then(reload).catch(reload);
		})();
		"""
		JavaScriptBridge.eval(script)
	else:
		# Always land in the lobby after a full wipe: the settings panel can
		# also be opened from a live match, and reloading Main would start a
		# match without a profile.
		get_tree().change_scene_to_file("res://scenes/Lobby.tscn")


func _load_settings() -> void:
	var config := _load_settings_config()
	var has_settings := not config.get_sections().is_empty()
	var saved_volume := float(config.get_value("audio", "master_volume", 1.0)) if has_settings else 1.0
	current_volume = clampf(saved_volume, 0.0, 1.0)
	volume_slider.set_value_no_signal(clampf(saved_volume, 0.0, 1.0))
	_apply_volume(saved_volume)
	if vibration_toggle != null:
		_refresh_toggle_visual(vibration_toggle, Haptics.is_enabled())
	_refresh_quality_buttons()
	if fps_toggle != null:
		_refresh_toggle_visual(fps_toggle, DeviceProfile.show_fps)
	if not mobile_layout and has_settings:
		for binding in CONTROL_BINDINGS:
			var action := String(binding["action"])
			if config.has_section_key("controls", action):
				_apply_binding(action, int(config.get_value("controls", action)))
		for binding in CONTROL_BINDINGS:
			_update_binding_button(String(binding["action"]))


func _load_settings_config() -> ConfigFile:
	var config := ConfigFile.new()
	var has_settings := config.load(SETTINGS_PATH) == OK
	var legacy := ConfigFile.new()
	var has_legacy := legacy.load(LEGACY_SETTINGS_PATH) == OK
	if not has_settings and has_legacy:
		for section in legacy.get_sections():
			for key in legacy.get_section_keys(section):
				config.set_value(section, key, legacy.get_value(section, key))
		has_settings = true
	elif has_settings and has_legacy:
		for section in legacy.get_sections():
			for key in legacy.get_section_keys(section):
				if not config.has_section_key(section, key):
					config.set_value(section, key, legacy.get_value(section, key))
					has_settings = true
	if has_settings:
		config.save(SETTINGS_PATH)
	return config


func _save_value(section: String, key: String, value: Variant) -> void:
	var config := ConfigFile.new()
	config.load(SETTINGS_PATH)
	config.set_value(section, key, value)
	config.save(SETTINGS_PATH)


func _on_volume_changed(value: float) -> void:
	current_volume = value
	_apply_volume(value)


func _apply_volume(value: float) -> void:
	var master_bus := AudioServer.get_bus_index("Master")
	if master_bus >= 0:
		AudioServer.set_bus_volume_db(master_bus, linear_to_db(maxf(value, 0.0001)))
		AudioServer.set_bus_mute(master_bus, value <= 0.001)


func _on_vibration_toggled(enabled: bool) -> void:
	_refresh_toggle_visual(vibration_toggle, enabled)
	Haptics.set_enabled(enabled)
	if enabled:
		Haptics.vibrate(35)


func _on_quality_selected(value: String) -> void:
	DeviceProfile.set_graphics_quality(value)
	_refresh_quality_buttons()
	if status_label != null:
		match value:
			DeviceProfile.QUALITY_LOW:
				_set_status("Графика: низкое качество — меньше нагрева.")
			DeviceProfile.QUALITY_MEDIUM:
				_set_status("Графика: среднее качество.")
			_:
				_set_status("Графика: высокое качество.")


func _refresh_quality_buttons() -> void:
	for value in quality_buttons:
		var button := quality_buttons[value] as Button
		if button == null or not is_instance_valid(button):
			continue
		var active := String(value) == DeviceProfile.graphics_quality
		button.set_pressed_no_signal(active)
		button.add_theme_color_override("font_color", Color(0.95, 0.76, 0.38) if active else Color(0.9, 0.92, 0.98))
		button.add_theme_stylebox_override("normal", _button_style(active, false))
		button.add_theme_stylebox_override("hover", _button_style(active, true))
		button.add_theme_stylebox_override("pressed", _button_style(active, false))


func _on_fps_toggled(enabled: bool) -> void:
	DeviceProfile.set_show_fps(enabled)
	_refresh_toggle_visual(fps_toggle, enabled)


func _begin_rebind(action: String) -> void:
	listening_action = action
	_set_status("Нажмите клавишу для действия… Esc — отмена")
	_update_binding_button(action)


func _input(event: InputEvent) -> void:
	if not visible or not (event is InputEventKey):
		return
	var key_event := event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return
	if key_event.keycode == KEY_ESCAPE or key_event.physical_keycode == KEY_ESCAPE:
		if credits_overlay != null and credits_overlay.visible:
			_close_credits()
			get_viewport().set_input_as_handled()
			return
		if listening_action.is_empty():
			_on_back_pressed()
		else:
			listening_action = ""
			_set_status("")
			_update_all_binding_buttons()
		get_viewport().set_input_as_handled()
		return
	if listening_action.is_empty():
		return
	var key_code := int(key_event.physical_keycode if key_event.physical_keycode != 0 else key_event.keycode)
	if key_code == 0:
		return
	var action := listening_action
	listening_action = ""
	_apply_binding(action, key_code)
	_save_value("controls", action, key_code)
	_set_status("Управление сохранено.")
	_update_all_binding_buttons()
	get_viewport().set_input_as_handled()


func _apply_binding(action: String, key_code: int) -> void:
	if not InputMap.has_action(action):
		return
	var key_event := InputEventKey.new()
	key_event.physical_keycode = key_code as Key
	InputMap.action_erase_events(action)
	InputMap.action_add_event(action, key_event)


func _update_binding_button(action: String) -> void:
	var button := binding_buttons.get(action) as Button
	if button == null:
		return
	if listening_action == action:
		button.text = "Нажмите клавишу…"
		return
	var key_code := 0
	for event in InputMap.action_get_events(action):
		if event is InputEventKey:
			var key_event := event as InputEventKey
			key_code = int(key_event.physical_keycode if key_event.physical_keycode != 0 else key_event.keycode)
			break
	button.text = OS.get_keycode_string(key_code) if key_code != 0 else "Не назначено"


func _update_all_binding_buttons() -> void:
	for binding in CONTROL_BINDINGS:
		_update_binding_button(String(binding["action"]))


func _set_status(text: String) -> void:
	if status_label == null:
		return
	status_label.text = text
	# An empty status row only steals height from the scroll area.
	status_label.visible = not text.strip_edges().is_empty()


func _open_support() -> void:
	_set_status("Открываем в браузере…")
	SUPPORT_LINKS.open_url(SUPPORT_LINKS.support_url())


func _support_contact_text() -> String:
	var text := "Поддержка: %s" % SUPPORT_LINKS.SUPPORT_EMAIL
	match Platform.platform_id:
		"vk":
			text += " · сообщество ВКонтакте"
		"ok":
			text += " · сообщество в Одноклассниках"
	return text


func _on_back_pressed() -> void:
	listening_action = ""
	_save_value("audio", "master_volume", current_volume)
	back_requested.emit()


func _fs(size: int) -> int:
	if DeviceProfile.mobile_ui:
		return maxi(size, 18)
	return size
