extends PanelContainer

const GOLD := Color(0.95, 0.76, 0.38)
const PALE := Color(0.9, 0.92, 0.98)
const MUTED := Color(0.72, 0.77, 0.86)
const UI_FONT := preload("res://assets/fonts/Philosopher-Regular.ttf")
const SHARD_ICON: Texture2D = preload("res://ui/icons/sky_shard.png")

const MIN_SHARDS := 100
const MAX_SHARDS := 10000
const SHARD_STEP := 100
const GRANT_POLL_TIMEOUT := 90.0
const GRANT_POLL_STEP := 3.0
## A platform payment window that never answers used to leave «Оплатить»
## disabled forever: this is the local way back to a pressable button.
const BRIDGE_PAY_TIMEOUT := 30.0

## Автолоад моста площадки и его stage-1 провайдер. Пока провайдер локальный,
## покупка идёт прежним путём Platform.purchase, поэтому VK/OK не меняются.
const BRIDGE_NODE := "/root/PlatformBridge"
const NONE_PROVIDER := "bridge_none"
## Идентификаторы паков осколков на площадке; маппинг id -> осколки живёт на
## сервере (`shards_100` ... `shards_10000`).
const PRODUCT_PREFIX := "shards_"

## Единая розничная таблица паков (рубли) — как в каталоге Пикабу. Цена пака
## одинаковая на всех площадках, отличается только валюта витрины (см.
## `_price_amount`). Ключи — осколки, значения — рубли.
const PACK_PRICES_RUB := {
	100: 49,
	250: 79,
	500: 149,
	750: 219,
	1000: 249,
	2500: 590,
	5000: 990,
	7500: 1390,
	10000: 1790,
}
## 1 голос ВК ≈ 7 ₽: цена в голосах = ceil(рубли / 7), минимум 1 голос.
const RUB_PER_VOTE := 7.0

var shards_slider: HSlider
var amount_label: Label
var price_label: Label
var pay_button: Button
var hint_label: Label
var amount_row: HBoxContainer
var status_label: Label

## Каталог площадки: product_id -> {name, price (копейки), formatted}.
var _products: Dictionary = {}
## Осколки доступных паков площадки, по возрастанию; пусто = цены проекта.
var _pack_shards: Array = []
var _products_requested := false
## Витринная валюта для тестов и превью панели: "rub" / "votes" / "oki".
## Пусто — валюта определяется по мосту площадки и Platform.
var currency_override := ""

## Текущая покупка через мост (ждём purchase_finished).
var _pending_product := ""
var _pending_shards := 0
var _pending_before_shards := 0
## Расходуемые покупки, которые уже подтверждены сервером и закрыты на площадке.
var _consumed_products: Dictionary = {}


func _ready() -> void:
	_build()
	_connect_bridge()
	_update_availability()
	_update_display()
	# Один запрос каталога за сессию: панель создаётся вместе с лобби.
	_prefetch_products()


func refresh() -> void:
	# Called when the shop/top-up panel is opened, after VK/OK authentication.
	if not _pending_product.is_empty():
		# The panel was reopened while an old bridge purchase was still
		# pending: do not carry its disabled «Оплатить» into the new visit.
		_reset_bridge_pending()
	_prefetch_products()
	_update_availability()
	_update_display()


func _build() -> void:
	custom_minimum_size = Vector2(480, 0)
	add_theme_stylebox_override("panel", _panel_style())

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 22)
	add_child(margin)

	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 12)
	margin.add_child(layout)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	layout.add_child(header)

	var title := _make_label("ПОПОЛНЕНИЕ БАЛАНСА", 26, GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	header.add_child(title)

	var close_button := Button.new()
	close_button.name = "CloseButton"
	close_button.text = "×"
	close_button.custom_minimum_size = Vector2(42, 42)
	close_button.focus_mode = Control.FOCUS_NONE
	close_button.add_theme_font_override("font", UI_FONT)
	close_button.add_theme_font_size_override("font_size", _fs(24))
	close_button.add_theme_color_override("font_color", PALE)
	close_button.add_theme_color_override("font_hover_color", Color.WHITE)
	close_button.add_theme_stylebox_override("normal", _secondary_button_style(false))
	close_button.add_theme_stylebox_override("hover", _secondary_button_style(true))
	close_button.add_theme_stylebox_override("pressed", _secondary_button_style(true))
	close_button.pressed.connect(_on_close_pressed)
	header.add_child(close_button)

	var divider := ColorRect.new()
	divider.custom_minimum_size = Vector2(0, 1)
	divider.color = Color(GOLD.r, GOLD.g, GOLD.b, 0.35)
	layout.add_child(divider)

	hint_label = _make_label("Сколько нужно?", 15, MUTED)
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(hint_label)

	amount_label = _make_label("", 24, PALE)
	amount_label.name = "AmountLabel"
	amount_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	amount_row = HBoxContainer.new()
	amount_row.add_theme_constant_override("separation", 6)
	amount_row.add_child(amount_label)
	amount_row.add_child(_shard_icon(22))
	layout.add_child(amount_row)

	shards_slider = HSlider.new()
	shards_slider.name = "ShardsSlider"
	shards_slider.min_value = MIN_SHARDS
	shards_slider.max_value = MAX_SHARDS
	shards_slider.step = SHARD_STEP
	shards_slider.value = MIN_SHARDS
	shards_slider.custom_minimum_size = Vector2(0, 34)
	shards_slider.focus_mode = Control.FOCUS_NONE
	shards_slider.add_theme_stylebox_override("slider", _slider_style(Color(0.08, 0.1, 0.15)))
	shards_slider.add_theme_stylebox_override("grabber_area", _slider_style(Color(0.43, 0.74, 1.0, 0.82)))
	shards_slider.add_theme_stylebox_override("grabber_area_highlight", _slider_style(Color(0.62, 0.84, 1.0, 0.95)))
	shards_slider.value_changed.connect(_on_shards_changed)
	layout.add_child(shards_slider)

	price_label = _make_label("", 18, Color(0.43, 0.84, 1.0))
	price_label.name = "PriceLabel"
	price_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	layout.add_child(price_label)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 6)
	layout.add_child(spacer)

	pay_button = Button.new()
	pay_button.name = "PayButton"
	pay_button.custom_minimum_size = Vector2(0, 54)
	pay_button.focus_mode = Control.FOCUS_NONE
	pay_button.add_theme_font_override("font", UI_FONT)
	pay_button.add_theme_font_size_override("font_size", _fs(21))
	pay_button.add_theme_color_override("font_color", Color(0.18, 0.11, 0.02))
	pay_button.add_theme_color_override("font_hover_color", Color(0.12, 0.075, 0.01))
	pay_button.add_theme_color_override("font_pressed_color", Color(0.12, 0.075, 0.01))
	pay_button.add_theme_stylebox_override("normal", _pay_button_style(false))
	pay_button.add_theme_stylebox_override("hover", _pay_button_style(true))
	pay_button.add_theme_stylebox_override("pressed", _pay_button_style(true))
	pay_button.pressed.connect(_on_pay_pressed)
	layout.add_child(pay_button)

	status_label = _make_label("", 14, MUTED)
	status_label.name = "StatusLabel"
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.visible = false
	layout.add_child(status_label)


func _purchases_available() -> bool:
	return Platform.is_purchase_available() or _bridge_purchases_enabled()


func _update_availability() -> void:
	if shards_slider == null or pay_button == null:
		return
	var available := _purchases_available()
	hint_label.text = "Сколько нужно?" if available else "Пополнение недоступно в этой версии игры."
	shards_slider.visible = available
	amount_row.visible = available
	price_label.visible = available
	pay_button.visible = available
	# Never reopen the panel onto a stuck «Оплата...» button.
	pay_button.disabled = false
	status_label.visible = false


func _update_display() -> void:
	if shards_slider == null or amount_label == null or price_label == null or pay_button == null:
		return
	var shards := _current_shards()
	amount_label.text = str(shards)
	price_label.text = "Стоимость: " + _display_price(shards)
	# Название пака приходит из каталога площадки; пусто — прежняя подсказка.
	var pack_name := String(_product_for(shards).get("name", "")).strip_edges()
	if not pack_name.is_empty() and pay_button.visible:
		hint_label.text = "Набор: %s" % pack_name
	var payment_currency := _payment_currency_name()
	if payment_currency.is_empty():
		pay_button.text = "Оплатить"
	else:
		pay_button.text = "Оплатить %s" % payment_currency


func _on_shards_changed(_value: float) -> void:
	# Паки площадки приходят только теми наборами, что есть в каталоге, поэтому
	# ползунок прилипает к ближайшему доступному паку.
	if shards_slider != null and not _pack_shards.is_empty():
		var snapped := _nearest_pack(int(shards_slider.value))
		if snapped != int(shards_slider.value):
			shards_slider.set_value_no_signal(float(snapped))
	_update_display()


func _on_pay_pressed() -> void:
	if _bridge_purchases_enabled():
		_pay_via_bridge()
		return
	_pay_via_platform()


## Прежний путь покупки (адаптер площадки Platform + опрос баланса). Не менялся:
## используется, пока у моста локальный провайдер или платформа NONE.
func _pay_via_platform() -> void:
	if not Platform.is_purchase_available():
		_update_availability()
		return
	var shards := int(shards_slider.value)
	var price := _price_amount(shards)
	var sku := "shards_%d" % shards
	var before_shards := MetaProgression.sky_shards
	pay_button.disabled = true
	pay_button.text = "Оплата..."
	status_label.visible = false
	var result: Dictionary = await Platform.purchase(sku)
	pay_button.disabled = false
	_update_display()
	var success := bool(result.get("success", false))
	var error := String(result.get("error", ""))
	print("[Topup] sku=%s price=%d %s success=%s error=%s" % [
		sku,
		price,
		_price_currency_name(),
		success,
		error,
	])
	if success:
		_set_status("Платёж принят. Проверяем зачисление...", PALE)
	elif error.to_lower().contains("cancel"):
		_set_status("Оплата отменена.", Color(1.0, 0.62, 0.4))
		return
	else:
		# VK shows the order box while the server callback is still running and
		# can return success=false for a payment that later completes. Poll the
		# server profile instead of declaring the purchase failed.
		_set_status("Платёж обрабатывается. Проверяем зачисление...", PALE)
	await _wait_for_shards_grant(before_shards, shards)


# --- покупка через PlatformBridge -----------------------------------------


func _pay_via_bridge() -> void:
	var bridge := _bridge()
	if bridge == null or not _pending_product.is_empty():
		return
	var shards := _current_shards()
	var product_id := _bridge_product_id(shards)
	_pending_product = product_id
	_pending_shards = shards
	_pending_before_shards = MetaProgression.sky_shards
	pay_button.disabled = true
	pay_button.text = "Оплата..."
	_set_status("Открываем окно оплаты...", PALE)
	print("[Topup] bridge buy product=%s shards=%d" % [product_id, shards])
	bridge.call("buy", product_id, "")
	_watch_bridge_timeout(product_id)


## The platform window can stay silent (closed tab, lost callback): after
## BRIDGE_PAY_TIMEOUT the button comes back so the player can retry. A real
## purchase_finished clears _pending_product first, so this becomes a no-op.
func _watch_bridge_timeout(product_id: String) -> void:
	await get_tree().create_timer(BRIDGE_PAY_TIMEOUT).timeout
	if not is_inside_tree():
		return
	if _pending_product != product_id:
		return
	_reset_bridge_pending()
	print("[Topup] bridge timeout product=%s" % product_id)
	_set_status("Окно оплаты не ответило. Попробуйте ещё раз.", Color(1.0, 0.8, 0.4))


func _reset_bridge_pending() -> void:
	_pending_product = ""
	_pending_shards = 0
	_pending_before_shards = 0
	if pay_button != null:
		pay_button.disabled = false
	_update_display()


func _on_purchase_finished(success: bool, product_id: String, reason: String) -> void:
	if _pending_product.is_empty() or product_id != _pending_product:
		return
	var shards := _pending_shards
	var before_shards := _pending_before_shards
	_pending_product = ""
	_pending_shards = 0
	_pending_before_shards = 0
	pay_button.disabled = false
	_update_display()
	print("[Topup] bridge result product=%s shards=%d success=%s reason=%s" % [
		product_id, shards, success, reason,
	])
	if success:
		_set_status("Куплено. Проверяем зачисление...", PALE)
		await _confirm_bridge_grant(before_shards, shards, product_id)
		return
	var code := reason.strip_edges().to_upper()
	if code.contains("CANCEL"):
		_set_status("Оплата отменена.", Color(1.0, 0.62, 0.4))
		return
	if code == "TIMEOUT":
		# Платёж мог пройти: ответ площадки не дождались, сервер решает сам.
		_set_status("Платёж обрабатывается. Проверяем зачисление...", PALE)
		await _confirm_bridge_grant(before_shards, shards, product_id)
		return
	# Кнопка уже разблокирована выше: любая ошибка оставляет покупателя в панели.
	match code:
		"USER_UNAUTHORIZED":
			# Гость: площадка не даёт купить без входа, сразу открываем её окно.
			_set_status("Войдите в Пикабу, чтобы купить", Color(1.0, 0.8, 0.4))
			_request_bridge_auth()
		"INVALID_PRODUCT_ID":
			_set_status("Товар недоступен", Color(1.0, 0.62, 0.4))
		"UI_BUSY", "IN_PROGRESS":
			_set_status("Дождитесь закрытия другого окна", Color(1.0, 0.8, 0.4))
		_:
			_set_status("Ошибка оплаты. Попробуйте ещё раз.", Color(1.0, 0.62, 0.4))


## Сервер начисляет осколки сам (для Пикабу — серверная обвязка площадки),
## поэтому клиент только перечитывает профиль. Расходуемую покупку закрываем
## на площадке лишь после того, как баланс на сервере вырос.
func _confirm_bridge_grant(before_shards: int, expected: int, product_id: String) -> void:
	# Сервер мог ответить раньше, чем сигнал дошёл до панели.
	if MetaProgression.sky_shards >= before_shards + expected:
		_consume_bridge_purchase(product_id)
		_set_status("Куплено: +%d." % expected, PALE)
		return
	if MetaProgression.player_id <= 0:
		_set_status("Куплено: +%d. Баланс обновится после входа в профиль." % expected, PALE)
		return
	var deadline := Time.get_ticks_msec() + int(GRANT_POLL_TIMEOUT * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await get_tree().create_timer(GRANT_POLL_STEP).timeout
		if not is_inside_tree():
			return
		NetworkClient.load_player_profile(MetaProgression.player_id)
		await get_tree().create_timer(1.0).timeout
		if not is_inside_tree():
			return
		if MetaProgression.sky_shards >= before_shards + expected:
			_consume_bridge_purchase(product_id)
			_set_status("Куплено: +%d." % expected, PALE)
			return
	_set_status("Платёж ещё обрабатывается. Баланс обновится после подтверждения сервера.", Color(1.0, 0.8, 0.4))


## Осколки на Пикабу — расходуемый товар: после подтверждения сервера покупку
## нужно закрыть, иначе площадка выдаст её повторно. Повторно не отправляем.
func _consume_bridge_purchase(product_id: String) -> void:
	if _consumed_products.has(product_id):
		return
	var bridge := _bridge()
	if bridge == null or String(bridge.call("platform_name")) != "pikabu":
		return
	_consumed_products[product_id] = true
	bridge.call("consume_purchase", product_id)
	print("[Topup] consumed purchase %s" % product_id)


# --- каталог площадки ------------------------------------------------------


func _connect_bridge() -> void:
	var bridge := _bridge()
	if bridge == null or not bridge.has_signal("purchase_finished"):
		return
	if not bridge.purchase_finished.is_connected(_on_purchase_finished):
		bridge.purchase_finished.connect(_on_purchase_finished)


## Один запрос каталога за сессию. Пустой ответ (локальный провайдер, гость)
## оставляет цены проекта, как было до моста.
func _prefetch_products() -> void:
	if _products_requested:
		return
	var bridge := _bridge()
	if bridge == null or not bridge.has_method("get_products"):
		return
	if int(bridge.get("platform")) == 0:
		return
	_products_requested = true
	bridge.call("get_products", Callable(self, "_on_products"))


func _on_products(list: Array) -> void:
	var parsed: Dictionary = {}
	for entry in list:
		if not entry is Dictionary:
			continue
		var item: Dictionary = entry
		var id := String(item.get("id", "")).strip_edges()
		if id.is_empty():
			continue
		var price := int(item.get("price", 0))
		var formatted := String(item.get("formattedPrice",
			item.get("formatted_price", ""))).strip_edges()
		parsed[id] = {
			"name": String(item.get("name", "")).strip_edges(),
			"price": price,
			"formatted": formatted,
		}
	_products = parsed
	for product_id in _products.keys():
		var pack := _shards_of_product(String(product_id))
		if pack > 0 and pack not in _pack_shards:
			_pack_shards.append(pack)
	_pack_shards.sort()
	if _pack_shards.is_empty():
		shards_slider.min_value = MIN_SHARDS
		shards_slider.max_value = MAX_SHARDS
		shards_slider.step = SHARD_STEP
	else:
		# Ползунок ходит по реальным пакам каталога.
		shards_slider.min_value = float(_pack_shards[0])
		shards_slider.max_value = float(_pack_shards[-1])
		shards_slider.step = 1.0
		shards_slider.set_value_no_signal(float(_nearest_pack(_current_shards())))
	print("[Topup] bridge products=%d ids=%s packs=%s" % [
		_products.size(), _product_ids_text(), str(_pack_shards),
	])
	_update_availability()
	_update_display()


func _product_ids_text() -> String:
	var ids: Array = []
	for product_id in _products.keys():
		ids.append(String(product_id))
	ids.sort()
	return ",".join(ids)


func _current_shards() -> int:
	if shards_slider == null:
		return MIN_SHARDS
	var shards := int(shards_slider.value)
	if _pack_shards.is_empty():
		return shards
	return _nearest_pack(shards)


func _nearest_pack(shards: int) -> int:
	if _pack_shards.is_empty():
		return shards
	var best := int(_pack_shards[0])
	for pack in _pack_shards:
		if absi(int(pack) - shards) < absi(best - shards):
			best = int(pack)
	return best


func _bridge_product_id(shards: int) -> String:
	var wanted := PRODUCT_PREFIX + str(shards)
	if _products.is_empty() or _products.has(wanted):
		return wanted
	return PRODUCT_PREFIX + str(_nearest_pack(shards))


func _shards_of_product(product_id: String) -> int:
	var text := product_id.strip_edges()
	if not text.begins_with(PRODUCT_PREFIX):
		return 0
	var digits := text.substr(PRODUCT_PREFIX.length())
	if digits.is_empty() or not digits.is_valid_int():
		return 0
	return maxi(0, int(digits))


func _product_for(shards: int) -> Dictionary:
	if _products.is_empty():
		return {}
	var id := _bridge_product_id(shards)
	if _products.has(id):
		return _products[id]
	return {}


func _display_price(shards: int) -> String:
	var product := _product_for(shards)
	if not product.is_empty():
		# Цена каталога площадки главнее: владелец выставляет её в кабинете.
		var formatted := String(product.get("formatted", "")).strip_edges()
		if not formatted.is_empty():
			return formatted
		var kopecks := int(product.get("price", 0))
		if kopecks > 0:
			return "%d,%02d руб." % [kopecks / 100, kopecks % 100]
	# Таблица проекта, пока каталог не ответил.
	return _price_text(_price_amount(shards))


## Витринная валюта: "rub" (Пикабу и неизвестная площадка), "votes" (ВК),
## "oki" (ОК), "yandex".
func _store_currency() -> String:
	if not currency_override.is_empty():
		return currency_override
	var bridge := _bridge()
	if bridge != null and bridge.has_method("platform_name"):
		match String(bridge.call("platform_name")).strip_edges().to_lower():
			"pikabu":
				return "rub"
			"vk":
				return "votes"
			"ok":
				return "oki"
	match String(Platform.get_currency()).strip_edges().to_lower():
		"votes":
			return "votes"
		"oki":
			return "oki"
		"yandex":
			return "yandex"
	# Неизвестная площадка (standalone, редактор) — рубли.
	return "rub"


## Цена пака в валюте витрины: рубли по таблице, ВК — в голосах (÷7), ОК и
## Яндекс — 1:1 с рублём.
func _price_amount(shards: int) -> int:
	var rub := _rub_price(shards)
	match _store_currency():
		"votes":
			return maxi(1, int(ceil(float(rub) / RUB_PER_VOTE)))
		_:
			return maxi(1, rub)


## Рубли за пак из таблицы. Паков вне таблицы нет (слайдер снапает), но для
## запаса цена оценивается линейно от ближайшего пака.
func _rub_price(shards: int) -> int:
	var pack := _nearest_price_pack(shards)
	var rub := int(PACK_PRICES_RUB.get(pack, 0))
	if rub <= 0:
		return 1
	if pack == shards:
		return rub
	return maxi(1, int(round(float(rub) * float(shards) / float(pack))))


func _nearest_price_pack(shards: int) -> int:
	var best := 0
	for pack in PACK_PRICES_RUB.keys():
		if best == 0 or absi(int(pack) - shards) < absi(best - shards):
			best = int(pack)
	return best


func _bridge() -> Node:
	return get_node_or_null(NodePath(BRIDGE_NODE))


## Окно входа площадки: гость без аккаунта не может купить, но и не должен
## упираться в общую ошибку оплаты. Мост сам решает, что показать (VK/OK/Пикабу).
func _request_bridge_auth() -> void:
	var bridge := _bridge()
	if bridge == null or not bridge.has_method("open_auth"):
		return
	bridge.call("open_auth")


## Мост обслуживает покупку только с настоящим провайдером площадки: у stage-1
## провайдера `bridge_none` денежные вызовы отвечают «недоступно», и покупать
## нужно прежним путём, иначе VK/OK сломались бы.
func _bridge_purchases_enabled() -> bool:
	var bridge := _bridge()
	if bridge == null or not bridge.has_method("buy"):
		return false
	if int(bridge.get("platform")) == 0:
		return false
	return String(bridge.call("provider_name")) != NONE_PROVIDER


func _set_status(text: String, color: Color) -> void:
	status_label.visible = true
	status_label.text = text
	status_label.add_theme_color_override("font_color", color)


func _wait_for_shards_grant(before_shards: int, expected: int) -> void:
	if MetaProgression.player_id <= 0:
		return
	var deadline := Time.get_ticks_msec() + int(GRANT_POLL_TIMEOUT * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await get_tree().create_timer(GRANT_POLL_STEP).timeout
		if not is_inside_tree():
			return
		# Do not reset profile_loaded here: a lightweight server profile fetch
		# updates the balance without making the lobby look disconnected.
		NetworkClient.load_player_profile(MetaProgression.player_id)
		await get_tree().create_timer(1.0).timeout
		if MetaProgression.sky_shards >= before_shards + expected:
			_set_status("Осколки зачислены: +%d." % expected, PALE)
			return
	_set_status("Платёж ещё обрабатывается. Баланс обновится после подтверждения.", Color(1.0, 0.8, 0.4))


func _on_close_pressed() -> void:
	visible = false


func _price_text(price: int) -> String:
	match _store_currency():
		"votes":
			return "%d %s" % [price, _plural(price, "Голос", "Голоса", "Голосов")]
		"oki":
			return "%d ОК" % price
		"yandex":
			return "%d %s" % [price, _plural(price, "Ян", "Яна", "Янов")]
		_:
			return "%d ₽" % price


func _plural(value: int, one: String, few: String, many: String) -> String:
	var mod100 := value % 100
	if mod100 >= 11 and mod100 <= 14:
		return many
	match value % 10:
		1:
			return one
		2, 3, 4:
			return few
		_:
			return many


func _price_currency_name() -> String:
	match _store_currency():
		"votes":
			return "Голосов"
		"oki":
			return "ОКов"
		"yandex":
			return "Ян"
		_:
			return "₽"


func _payment_currency_name() -> String:
	match _store_currency():
		"votes":
			return "Голосами"
		"oki":
			return "ОКами"
		"yandex":
			return "Янами"
		_:
			return ""


func _shard_icon(icon_size: int) -> TextureRect:
	var icon := TextureRect.new()
	icon.texture = SHARD_ICON
	icon.custom_minimum_size = Vector2(icon_size * 0.7, icon_size)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return icon


func _make_label(text: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", UI_FONT)
	label.add_theme_font_size_override("font_size", _fs(size))
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.72))
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 2)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.035, 0.045, 0.07, 0.99)
	style.border_color = GOLD
	style.set_border_width_all(2)
	style.set_corner_radius_all(12)
	style.content_margin_left = 0.0
	style.content_margin_right = 0.0
	style.content_margin_top = 0.0
	style.content_margin_bottom = 0.0
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
	style.shadow_size = 18
	style.shadow_offset = Vector2(0.0, 6.0)
	return style


func _slider_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(5)
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	return style


func _pay_button_style(hovered: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1.0, 0.78, 0.25) if not hovered else Color(1.0, 0.86, 0.42)
	style.border_color = Color(1.0, 0.9, 0.55)
	style.set_border_width_all(1)
	style.set_corner_radius_all(9)
	style.content_margin_left = 14.0
	style.content_margin_right = 14.0
	style.content_margin_top = 10.0
	style.content_margin_bottom = 10.0
	return style


func _secondary_button_style(hovered: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.09, 0.13, 0.93) if not hovered else Color(0.12, 0.16, 0.22, 1.0)
	style.border_color = Color(0.46, 0.54, 0.69, 0.82) if not hovered else Color(0.76, 0.84, 0.98)
	style.set_border_width_all(1)
	style.set_corner_radius_all(9)
	return style


func _fs(size: int) -> int:
	if DeviceProfile.mobile_ui:
		return maxi(size, 18)
	return size
