extends Node
## Площадочный страж фокуса: на web следит за видимостью вкладки, ставит игру
## на паузу и глушит Master-шину, пока страница скрыта (требование Пикабу/ВК/ОК).
##
## Скрытая вкладка:
##   - `get_tree().paused = true` (узлы PROCESS_MODE_ALWAYS продолжают жить);
##   - `AudioServer.set_bus_mute(Master, true)`.
## Этот узел — ЕДИНСТВЕННЫЙ владелец Master-mute: сцена боя свою шину не
## глушит, иначе два «глушителя» восстанавливают по очереди и звук остаётся
## выключенным навсегда (регрессия 2026-12-03).
## Возврат во вкладку: в лобби пауза снимается, в бою — нет: показываем штатное
## меню паузы (hud.gd) и ждём кнопку игрока. Онлайн-бой не морозим: сервер идёт
## дальше, замороженный клиент рассинхронизируется (так уже устроен hud.gd).
##
## Другие системы (реклама, окно авторизации, форма оплаты) используют
## `pause_for_overlay(reason)` / `resume_after_overlay(reason)`. Причины
## считаются, вложенные окна не снимают паузу раньше времени.
##
## На не-web отслеживание видимости выключено; API оверлеев работает всегда.

signal focus_changed(hidden: bool)

const MASTER_BUS := "Master"
const POLL_SECONDS := 1.0
## Ниже этой громкости «Общая громкость» считается выкрученной в ноль:
## settings_panel.gd ставит mute при значении <= 0.001, то есть -60 dB и тише.
const SILENT_VOLUME_DB := -60.0

var _web := false
var _bridge: Variant = null
var _js_cb: Variant = null

var _hidden := false
var _overlay_count := 0
var _overlay_reasons: Dictionary = {}

# Пауза, которую поставил именно этот узел: чужую (меню паузы боя) не снимаем.
var _own_pause := false
# Master заглушён именно нами (не снимок чужого состояния: снимок мог быть
# испорчен вторым «глушителем», из-за чего звук не возвращался).
var _own_mute := false

var _poll_accum := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_web = OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge")
	if _web:
		_install_web_watch()


func _process(delta: float) -> void:
	if not _web:
		return
	# Страховка: если событие visibilitychange потерялось, состояние всё равно
	# подтянется не позже чем через секунду.
	_poll_accum += delta
	if _poll_accum < POLL_SECONDS:
		return
	_poll_accum = 0.0
	_sync_hidden(_read_document_hidden())


# --- Публичный API ---------------------------------------------------------


## Ставит игру на паузу и глушит звук на время платформенного оверлея.
func pause_for_overlay(reason: String = "overlay") -> void:
	_overlay_count += 1
	_overlay_reasons[reason] = int(_overlay_reasons.get(reason, 0)) + 1
	_mute_master()
	_pause_if_allowed()


## Снимает одну причину паузы. Игра продолжается только после последней.
func resume_after_overlay(reason: String = "") -> void:
	if _overlay_count <= 0:
		return
	_overlay_count -= 1
	if not reason.is_empty():
		var left := int(_overlay_reasons.get(reason, 0)) - 1
		if left > 0:
			_overlay_reasons[reason] = left
		else:
			_overlay_reasons.erase(reason)
	if _overlay_count == 0 and not _hidden:
		_unmute_master()
		_clear_own_pause()


func is_hidden() -> bool:
	return _hidden


func has_overlay() -> bool:
	return _overlay_count > 0


func overlay_count() -> int:
	return _overlay_count


## Пауза стоит по нашей вине (страница скрыта или открыт оверлей).
func is_paused_by_focus() -> bool:
	return _hidden or _overlay_count > 0


# --- Видимость вкладки -----------------------------------------------------


func _install_web_watch() -> void:
	var bridge: Variant = Engine.get_singleton("JavaScriptBridge")
	if bridge == null:
		_web = false
		return
	_bridge = bridge
	var cb: Variant = bridge.call("create_callback", Callable(self, "_on_document_visibility"))
	if cb == null:
		# Без колбэка остаётся только опрос document.hidden в _process.
		_sync_hidden(_read_document_hidden())
		return
	_js_cb = cb
	var window: Variant = bridge.call("get_interface", "window")
	if window != null:
		# Переприсваивается на каждом старте: страница могла перезагрузить глобалы.
		window.__tsAppFocusCb = cb
	var script := """
		(function () {
			if (window.__tsAppFocusInstalled) { return '1'; }
			window.__tsAppFocusInstalled = true;
			document.addEventListener('visibilitychange', function () {
				try {
					if (window.__tsAppFocusCb) {
						window.__tsAppFocusCb(document.hidden ? 1 : 0);
					}
				} catch (e) {}
			});
			return '1';
		})()
	"""
	bridge.call("eval", script, true)
	_sync_hidden(_read_document_hidden())


func _read_document_hidden() -> bool:
	if _bridge == null:
		return false
	var raw: Variant = _bridge.call("eval", "document.hidden ? '1' : '0'", true)
	return String(raw).strip_edges() == "1"


func _on_document_visibility(args: Array) -> void:
	if args.is_empty():
		return
	var value: Variant = args[0]
	var hidden := false
	if value is bool:
		hidden = bool(value)
	elif value is float or value is int:
		hidden = float(value) >= 0.5
	elif value is String:
		var text := String(value).strip_edges().to_lower()
		hidden = text == "1" or text == "true"
	_sync_hidden(hidden)


func _sync_hidden(hidden: bool) -> void:
	if _hidden == hidden:
		return
	_hidden = hidden
	if _hidden:
		_mute_master()
		_pause_if_allowed()
	else:
		_resume_from_background()
	focus_changed.emit(_hidden)


# --- Пауза -----------------------------------------------------------------


func _pause_if_allowed() -> void:
	var tree := get_tree()
	if tree == null:
		return
	# Онлайн-бой не морозим: сервер продолжает матч, замороженный клиент
	# рассинхронизируется. Звук при этом всё равно выключен.
	if _is_online_match():
		return
	if tree.paused:
		return
	_own_pause = true
	tree.paused = true


func _resume_from_background() -> void:
	if is_paused_by_focus():
		return
	_unmute_master()
	var game := _combat_game()
	if game != null and _own_pause:
		if bool(game.get("network_play")):
			_clear_own_pause()
			return
		_open_combat_pause_ui(game)
		return
	_clear_own_pause()


func _clear_own_pause() -> void:
	if not _own_pause:
		return
	_own_pause = false
	var tree := get_tree()
	if tree != null and tree.paused:
		tree.paused = false


## Оставляет паузу и отдаёт её меню паузы боя: дальше снимает игрок кнопкой.
func _open_combat_pause_ui(game: Node) -> void:
	var hud: Variant = game.get("hud")
	if hud == null or not (hud is Node) or not is_instance_valid(hud):
		_clear_own_pause()
		return
	if not (hud as Node).has_method("_open_pause_menu"):
		_clear_own_pause()
		return
	var overlay: Variant = (hud as Node).get("pause_overlay")
	if overlay is CanvasItem and (overlay as CanvasItem).visible:
		# Меню уже открыто (игрок сам его оставил) — просто не снимаем паузу.
		_own_pause = false
		return
	(hud as Node).call("_open_pause_menu")
	var shown_overlay: Variant = (hud as Node).get("pause_overlay")
	var shown := shown_overlay is CanvasItem and (shown_overlay as CanvasItem).visible
	if shown:
		# Пауза осталась, но владелец теперь hud: он снимет её по кнопке.
		_own_pause = false
	else:
		# Меню не открылось (бой уже кончился) — иначе игрок остался бы заперт.
		_clear_own_pause()


func _combat_game() -> Node:
	var tree := get_tree()
	if tree == null:
		return null
	var current := tree.current_scene
	if current == null or not is_instance_valid(current):
		return null
	var hud: Variant = current.get("hud")
	if hud == null or not (hud is Node):
		return null
	return current


func _is_online_match() -> bool:
	var game := _combat_game()
	if game == null:
		return false
	return bool(game.get("network_play"))


# --- Звук ------------------------------------------------------------------


func _master_bus() -> int:
	return AudioServer.get_bus_index(MASTER_BUS)


func _mute_master() -> void:
	var bus := _master_bus()
	if bus < 0:
		return
	_own_mute = true
	AudioServer.set_bus_mute(bus, true)


func _unmute_master() -> void:
	_own_mute = false
	# Снимаем сразу: кадр возврата не должен остаться тихим. Отложенный проход
	# ниже страхует от события фокуса, пришедшего уже после visibilitychange.
	_apply_audio_restore()
	_run_audio_restore.call_deferred()


func _run_audio_restore() -> void:
	# Один короткий проход: к следующему кадру поздние события фокуса окна уже
	# пришли. Снимок is_bus_mute не возвращаем — он мог быть снят в момент,
	# когда шину уже заглушил кто-то другой.
	var tree := get_tree()
	if tree == null:
		return
	await tree.process_frame
	if _own_mute or is_paused_by_focus():
		return
	_apply_audio_restore()


func _apply_audio_restore() -> void:
	var bus := _master_bus()
	if bus < 0:
		return
	# Явный возврат звука. Mute остаётся только если игрок сам выкрутил
	# «Общую громкость» в ноль — тогда тишина и есть выбранное состояние.
	AudioServer.set_bus_mute(bus, _master_volume_is_zero(bus))


func _master_volume_is_zero(bus: int) -> bool:
	return AudioServer.get_bus_volume_db(bus) <= SILENT_VOLUME_DB
