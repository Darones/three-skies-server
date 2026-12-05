extends Node

const SkinCatalog = preload("res://scripts/skin_catalog.gd")
const WeaponCatalog = preload("res://scripts/weapon_catalog.gd")

signal connection_state_changed(state: int)
signal connection_succeeded
signal connection_failed(reason: String)
signal disconnected
signal welcome_received(player_id: int)
signal remote_player_joined(player_id: int, info: Dictionary)
signal remote_player_state(player_id: int, position: Vector3, rotation: float, animation: String)
signal remote_player_left(player_id: int)
signal remote_attack_received(player_id: int, attack_type: String, target_id: int)
signal remote_damage_received(source_id: int, target_id: int, amount: float, skill: String, crit: bool, stun: float)
signal remote_death_received(player_id: int, source_id: int)
signal remote_respawn_received(player_id: int, position: Vector3, rotation: float)
signal remote_heal_received(source_id: int, target_id: int, amount: float)
signal remote_blessing_received(source_id: int, team: int, duration: float)
# Remaining Golden Blessing seconds of a remote player's team, repeated by the
# server in its state packet. Repairs a lost blessing packet / late join.
signal remote_buff_updated(player_id: int, remaining: float)
# Remaining crit-buff/channel seconds of a remote player, repeated in the state
# packet so the puppet shows the ground ring.
signal remote_crit_updated(player_id: int, remaining: float)
signal remote_stats_updated(player_id: int, max_hp: float, hp: float, attack_damage: float)
signal bot_state_updated(bot_id: int, info: Dictionary)
signal bot_roster_received(bots: Array)
signal shell_state_received(shell: Dictionary)
signal shell_damage_received(amount: float, source_id: int)
signal crystal_state_received(crystal: Dictionary)
signal attack_denied(target_id: int, skill: String, reason: String)
# Same refusal, carrying the server's `source_id` (the attacker the server
# resolved). GDScript forbids default values on signal parameters, and every
# existing listener (game.gd, the probes) declares three, so the four-argument
# form lives on its own signal instead of breaking them.
signal attack_denied_sourced(target_id: int, skill: String, reason: String, source_id: int)
signal sync_received(hp: float, max_hp: float, alive: bool)
signal match_time_sync(seconds: float)
signal match_started(room_id: int, host_id: int, players: Array)
# Loading phase: match_start opens the battle loading screen, client_ready is
# the ack, match_loading counts it, match_begin carries the shared start instant.
# A client that finished after the start gets match_takeover and takes its bot.
signal match_loading_progress(ready: int, total: int)
signal match_began(start_at_ms: int, server_now_ms: int, players: Array)
signal match_takeover_received(payload: Dictionary)
signal player_takeover_received(player_id: int, bot_id: int, info: Dictionary)
signal lobby_state_received(players: Array, starts_in_ms: int)
signal match_finished(winning_team: int)
# Свернутая вкладка / уснувший телефон рвут WebSocket. Пока сервер держит слот
# (grace), клиент переподключается и просит вернуть его в тот же бой.
# match_resumed несёт то, что сервер знает о персонаже: room_id, team,
# position, rotation, hp/max_hp/alive. match_resume_failed — слот истёк или
# сеть не вернулась: бой закончен, игрок уходит в лобби.
signal match_resumed(payload: Dictionary)
signal match_resume_failed(reason: String)
signal match_score_updated(score_0: int, score_1: int, sudden_death: bool)
signal match_event_received(event: String, team: int, source_id: int, x: float, z: float, spawn_id: int)
signal host_changed(new_host_id: int)
signal gold_updated(amount: int)
signal shop_purchase_received(item_id: String, ok: bool, gold: int)
# Host-authoritative fountain coins: full list + the latest pickup events.
# source_id is the host peer that produced the snapshot; a host change resets
# the coin ids, so dedupe keys include it.
signal coin_state_received(coins: Array, picks: Array, source_id: int)

enum State { DISCONNECTED, CONNECTING, CONNECTED }

const DEFAULT_WS_URL := "wss://three-skies-server.relaxdev.ru/ws"
const CONNECT_TIMEOUT := 6.0
const SEND_INTERVAL := 1.0 / 12.0
# A hidden host tab keeps the wire quiet for its own hero, but the guests'
# bots are simulated here: silence froze them for as long as the tab stayed
# hidden. Bot snapshots keep flowing at ~2.5 Hz instead (12 Hz / 5 ticks).
const HIDDEN_BOT_INTERVAL := 0.4
# Reconnect ladder after the tab comes back (or the socket dies in a live
# match). Five attempts, 1/2/4/8/8 s. The server's grace window is 60 s, so a
# phone that slept for a few seconds still lands in its own match.
const RECONNECT_DELAYS := [1.0, 2.0, 4.0, 8.0, 8.0]
const MAX_RECONNECT_ATTEMPTS := 5
# Попытки реконнекта не ждут полный CONNECT_TIMEOUT: пока сеть мертва, каждая
# попытка иначе съедает 6 с и лестница выходит за grace-окно сервера.
const RECONNECT_CONNECT_TIMEOUT := 4.0
# How long we wait for the server's answer to the resume request after the
# socket is open again. Without one the match slot is considered lost.
const RESUME_TIMEOUT := 8.0
# A half-open socket (iOS keeps the tab "open" after sleep) reports OPEN but
# delivers nothing. In a live match the server sends `sync` every second, so
# eight silent seconds after a return is enough proof the link is dead.
const LIVENESS_SILENCE := 8.0
# --- Outgoing flow control ---------------------------------------------------
# "Buffer payload full! Dropping data" is Godot's PacketBuffer refusing a
# frame (websocket/packet_buffer.h). On the web export the JS onmessage
# callback pushes server packets into that buffer even while a hidden tab has
# the rAF-driven main loop stopped, so a 64 KB buffer is a few seconds of
# backlog; a desktop stall behaves the same through wslay. Two levers below:
# the buffer gets headroom for a whole grace window of backlog, and optional
# traffic stops instead of piling up when the link cannot drain it.
const INBOUND_BUFFER_BYTES := 1 << 20
const MAX_QUEUED_PACKETS := 16384
# Periodic state is optional: when the outgoing socket already holds this many
# bytes (slow link / server stall), a new sample would only queue behind them.
# Combat packets (intents, pickups, purchases) are never dropped.
const TX_BACKLOG_GUARD_BYTES := 32768
# Bot snapshots are the bulkiest periodic packet (one entry per bot). They get a
# smaller guard: a guest that sees no bot_states at all watches frozen bots, so
# it is better to drop a sample early than to hold the whole tick behind a link
# that is already behind. The local player's own state keeps the full guard.
const TX_BOT_STATES_GUARD_BYTES := 8192
# A single frame must not spend the whole budget on a long backlog: leftover
# packets wait for the next frame (they are drained in order, so nothing is lost).
const MAX_PACKETS_PER_FRAME := 64
# The same (target, skill, source) intent twice within this window is always a
# double-fired code path, never a real second hit: every attack_interval is
# >= 0.8 s and AoE ticks are 1 s apart.
const INTENT_DEDUPE_MSEC := 60
# --- Refusal memory (client side) -------------------------------------------
# A refused hit is a fact about the target, not a transient error. Without this
# memory the client kept hammering the same shielded / dead / out-of-range
# target every attack tick, and the field log filled with attack_denied lines.
# base_shield: the target cannot be hurt for a while — leave it alone and pick
# another one. invalid_target/source: the target is gone for this attempt.
const DENY_SHIELD_IGNORE_MSEC := 2500
const DENY_INVALID_IGNORE_MSEC := 3000
# cooldown: the server's table and ours disagree by less than half a second at
# most; do not repeat the exact same intent more often than this.
const DENY_COOLDOWN_HOLD_MSEC := 500
# out_of_range with an unknown target node: no range to measure, just wait.
const DENY_RANGE_HOLD_MSEC := 400
# Field heartbeat: outgoing rate plus the socket backlog, once per 5 s.
const TX_LOG_INTERVAL := 5.0

var state: int = State.DISCONNECTED
var ws_url := DEFAULT_WS_URL
var socket: WebSocketPeer = null
var local_peer_id := 0
var local_hero: Node3D = null
var local_bots: Array[Node3D] = []
var remote_players: Dictionary = {}
var room_id := 0
var host_id := 0
var assigned_team := 0
var local_class := 0
var is_host := false
var match_players: Array = []
var bot_difficulty := "normal"
var last_match_end_reason := ""
var server_protocol := 0
# Pose carried by the newest `attack` packet. The signal keeps its three
# arguments (probes and the damage echo rely on them); the replicated cast VFX
# reads the caster's own position/facing from here, because a blink moves the
# caster several metres in one frame and the 12 Hz state snapshot lags behind.
var last_attack_position := Vector3.ZERO
var last_attack_rotation := 0.0
var last_attack_msec := 0
var last_attack_source_id := 0
# Welcome capability flag: the server relays the host's coin list. Old servers
# omit it, and the client then keeps spawning coins locally as before.
var coin_sync := false
# Private room from the launch URL (?room=owner, optionally &open=1). Empty
# means ordinary matchmaking: the join packet is unchanged.
var private_room_code := ""
var private_room_open := false
# What the server confirmed about the room. The launch URL is only a request:
# with TEST_ROOM_CODES unset the server ignores it and these stay false, so the
# test-room label can never appear for a moderator.
var test_room := false
var test_room_code := ""
var test_room_open := false

var _pending_class := 0
var _pending_team := 0
var _pending_name := ""
var _pending_player_id := 0
var _connect_deadline_msec := 0
var _send_accumulator := 0.0
# Hidden-tab companion to _send_accumulator: counts whole send ticks while
# _focus_hidden is set and fires _send_bot_states() every HIDDEN_BOT_INTERVAL.
var _hidden_bot_accumulator := 0.0
# HP/alive revisions. Every HP-bearing server message carries a per-entity
# revision; state packets and damage/heal/death come from different server
# goroutines, so without this a stale packet could undo a confirmed hit or
# resurrect a corpse for a few frames.
var local_hp_tick := 0
var _bot_hp_ticks: Dictionary = {}
# Last score announced to the game; the 1 Hz sync re-sends the server score so
# a dropped match_score packet cannot leave the table wrong until the end.
var _last_score := Vector2i(-1, -1)
var _last_sudden_death := false
# Network profiling (tools/net_perf_probe.gd). Off by default: every counter is
# behind one bool check, so normal play pays nothing. When on, it records
# messages/bytes by type plus the time the main thread spends inside
# _drain_packets()/JSON.parse_string()/_handle_message(), which is exactly what
# a probe needs to separate CPU hitches from network latency.
var net_profile := false
var net_rx_count: Dictionary = {}
var net_rx_bytes: Dictionary = {}
var net_tx_count: Dictionary = {}
var net_tx_bytes: Dictionary = {}
var net_rx_messages := 0
var net_rx_total_bytes := 0
var net_tx_messages := 0
var net_tx_total_bytes := 0
var net_parse_usec_total := 0
var net_parse_usec_max := 0
var net_handle_usec_total := 0
var net_handle_usec_max := 0
var net_drain_usec_total := 0
var net_drain_usec_max := 0
var net_drain_calls := 0
var net_drain_frames := 0

# --- Reconnect / resume state ----------------------------------------------
# _match_live: сервер уже присылал match_start и не присылал match_finished.
# _resume_info: снимок матча, который нужен серверу, чтобы узнать свой слот.
var _match_live := false
var _resume_info: Dictionary = {}
# Одна активная попытка: пока _reconnect_active, второй лестницы не бывает.
var _reconnect_active := false
var _reconnect_attempt := 0
var _reconnect_at_msec := 0
var _reconnect_reason := ""
# После открытия сокета ждём подтверждения resume от сервера.
var _resume_pending := false
var _resume_deadline_msec := 0
# Сессия была живой и её надо вернуть (не путать с лобби, где сокета нет).
var _connection_expected := false
var _focus_hidden := false
var _last_rx_msec := 0
var _liveness_check_from_msec := 0
# --- Tx accounting (always on: two int increments per outgoing message) -----
var _tx_window_count := 0
var _tx_window_started_msec := 0
var _tx_dropped_backlog := 0
var _tx_dropped_hidden := 0
var _tx_deduped_intents := 0
var _last_intent_msec: Dictionary = {}
# --- Refusal memory ---------------------------------------------------------
# target_id -> msec until which this target is not attacked at all.
var _deny_ignore_until: Dictionary = {}
# "target|skill" -> msec until which this exact intent is not repeated.
var _deny_hold_until: Dictionary = {}
# target_id -> msec block when an out_of_range refusal is fresh.
var _deny_range_until: Dictionary = {}
# Diagnostics: sends suppressed locally, last reason/target for the probe.
var _deny_blocked_sends := 0
var _deny_blocked_last := ""


func _ready() -> void:
	# Лестница реконнекта должна тикать и при паузе дерева (меню паузы,
	# скрытая вкладка в лобби), иначе «Переподключение...» зависает.
	process_mode = Node.PROCESS_MODE_ALWAYS
	var env_url := OS.get_environment("THREE_SKIES_WS_URL").strip_edges()
	if not env_url.is_empty():
		ws_url = env_url
	else:
		var setting_url := String(ProjectSettings.get_setting("network/ws_url", DEFAULT_WS_URL)).strip_edges()
		ws_url = setting_url if not setting_url.is_empty() else DEFAULT_WS_URL
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		var bridge := Engine.get_singleton("JavaScriptBridge")
		var search := str(bridge.call("eval", "window.location.search", true))
		var ws_pos := search.find("ws=")
		if ws_pos >= 0:
			var override_url := search.substr(ws_pos + 3)
			var amp := override_url.find("&")
			if amp >= 0:
				override_url = override_url.substr(0, amp)
			override_url = override_url.uri_decode()
			if override_url.begins_with("ws://") or override_url.begins_with("wss://"):
				ws_url = override_url
		var hash := str(bridge.call("eval", "window.location.hash", true))
		_read_private_room_url(search, hash)
	if not private_room_code.is_empty():
		print("[NET] private room code=%s open=%s" % [private_room_code, str(private_room_open)])
	print("[NET] WebSocket URL: ", ws_url)
	# AppFocus — автолоад, объявленный в project.godot после NetworkManager:
	# на своём _ready() он ещё не в дереве, поэтому подписка отложена.
	call_deferred("_bind_app_focus")


func _bind_app_focus() -> void:
	var focus := get_node_or_null("/root/AppFocus")
	if focus == null or not is_instance_valid(focus):
		return
	if not focus.has_signal("focus_changed"):
		return
	if not focus.is_connected("focus_changed", Callable(self, "_on_app_focus_changed")):
		focus.connect("focus_changed", Callable(self, "_on_app_focus_changed"))


func _on_app_focus_changed(hidden: bool) -> void:
	_focus_hidden = hidden
	if hidden:
		# Своё соединение не рвём: платформа может его сохранить, а сервер
		# держит слот в grace-окне. Если ОС всё-таки закроет сокет, это
		# заметит _process и ждёт возврата во вкладку.
		print("[NET] focus hidden state=%d" % state)
		return
	print("[NET] focus visible state=%d" % state)
	_liveness_check_from_msec = Time.get_ticks_msec()
	if _connection_expected and state != State.CONNECTED:
		_start_reconnect("focus")


func is_server_connected() -> bool:
	return state == State.CONNECTED


func is_connecting() -> bool:
	return state == State.CONNECTING


## Идёт матч, который сервер ещё может вернуть (слот в grace-окне).
func has_resume_slot() -> bool:
	return _match_live and int(_resume_info.get("room_id", 0)) > 0


func is_reconnecting() -> bool:
	return _reconnect_active


## True while the tab/window is hidden (AppFocus). Optional traffic stops;
## the server keeps the slot through the grace window.
func is_focus_hidden() -> bool:
	return _focus_hidden


func is_resume_pending() -> bool:
	return _resume_pending


func match_live() -> bool:
	return _match_live


func connect_to_server(hero_class: int = 0, team: int = 0, player_name := "", player_id := 0) -> Error:
	# Identity is read by _send_join() when the socket opens, so it has to be
	# stored even if an earlier handshake is still in flight.
	_pending_class = clampi(hero_class, 0, 2)
	_pending_team = clampi(team, 0, 1)
	_pending_name = String(player_name).strip_edges()
	_pending_player_id = int(player_id)
	if state == State.CONNECTING:
		# A handshake is already running. Starting a second socket would only
		# compete with it; the screen gets connection_succeeded or
		# connection_failed from the attempt that is already in flight.
		return OK
	if state == State.CONNECTED:
		# The socket is open, but this call owns no join: the previous join was
		# rejected (already_in_match / invalid_session) and never cleared the
		# state. Returning OK here left the loading screen on "Подключаемся…"
		# forever, because no lobby_state or match_start was coming. Close the
		# stale socket and connect honestly from scratch.
		print("[NET] connect while CONNECTED, restarting socket")
		disconnect_from_server(false)

	local_peer_id = 0
	server_protocol = 0
	coin_sync = false
	local_bots.clear()
	remote_players.clear()
	match_players.clear()
	room_id = 0
	host_id = 0
	assigned_team = 0
	local_class = clampi(hero_class, 0, 2)
	is_host = false
	local_hp_tick = 0
	_bot_hp_ticks.clear()
	_last_score = Vector2i(-1, -1)
	_last_sudden_death = false

	_match_live = false
	_resume_info.clear()
	_reset_reconnect_state()
	test_room = false
	test_room_code = ""
	test_room_open = false

	_connection_expected = true
	var error := _open_socket()
	if error != OK:
		_connection_expected = false
		connection_failed.emit("Не удалось создать WebSocket-клиент.")
		return error
	print("[NET] Подключение к ", ws_url)
	return OK


## Создаёт новый WebSocketPeer и начинает рукопожатие. Общий путь для первого
## подключения и для попыток реконнекта: состояние матча здесь не трогается.
func _open_socket(handshake_timeout := CONNECT_TIMEOUT) -> Error:
	socket = WebSocketPeer.new()
	if "handshake_timeout" in socket:
		socket.handshake_timeout = handshake_timeout
	# Headroom for the inbound PacketBuffer (see INBOUND_BUFFER_BYTES): the
	# default 64 KB holds ~5 s of a live match's relay traffic, and a hidden
	# web tab drains nothing while JS keeps delivering.
	if socket.has_method("set_inbound_buffer_size"):
		socket.set_inbound_buffer_size(INBOUND_BUFFER_BYTES)
	if socket.has_method("set_max_queued_packets"):
		socket.set_max_queued_packets(MAX_QUEUED_PACKETS)
	var error := socket.connect_to_url(ws_url)
	if error != OK:
		socket = null
		state = State.DISCONNECTED
		connection_state_changed.emit(state)
		return error
	state = State.CONNECTING
	_connect_deadline_msec = Time.get_ticks_msec() + int(handshake_timeout * 1000.0)
	_send_accumulator = 0.0
	_hidden_bot_accumulator = 0.0
	connection_state_changed.emit(state)
	return OK


func disconnect_from_server(notify := true) -> void:
	var was_active := state != State.DISCONNECTED
	_reset_reconnect_state()
	_match_live = false
	_resume_info.clear()
	_connection_expected = false
	test_room = false
	test_room_code = ""
	test_room_open = false
	if socket != null:
		socket.close()
		socket = null
	state = State.DISCONNECTED
	local_peer_id = 0
	local_hero = null
	local_bots.clear()
	remote_players.clear()
	match_players.clear()
	room_id = 0
	host_id = 0
	assigned_team = 0
	local_class = 0
	is_host = false
	server_protocol = 0
	coin_sync = false
	local_hp_tick = 0
	_bot_hp_ticks.clear()
	_last_score = Vector2i(-1, -1)
	_last_sudden_death = false
	clear_attack_deny_state()
	if was_active:
		connection_state_changed.emit(state)
		if notify:
			disconnected.emit()


## Host command for a test room: bots fill every free slot and the match
## starts on the server. Ordinary rooms never send this.
func request_test_room_start() -> void:
	if state != State.CONNECTED or not test_room or not test_room_open or not is_host:
		return
	_send_json({"type": "start_room"})
	print("[NET] test room start requested room=", room_id)


## The battle scene is loaded and warmed: tell the server this client is ready
## for the shared match_begin. Safe to call once per match; the screen owns the
## bookkeeping and this is the only sender.
func send_client_ready() -> void:
	if state != State.CONNECTED:
		return
	_send_json({"type": "client_ready"})


## The server is the only authority on whether a test room exists: room_joined
## and lobby_state carry its confirmation. Without it the label and the start
## button stay hidden, even when the launch URL asked for a room.
func _apply_test_room(message: Dictionary) -> void:
	var confirmed := bool(message.get("test_room", false))
	test_room = confirmed
	if not confirmed:
		test_room_code = ""
		test_room_open = false
		return
	test_room_code = String(message.get("room_code", ""))
	test_room_open = bool(message.get("open_room", false))


func register_local_player(hero: Node3D) -> void:
	local_hero = hero


func unregister_local_player() -> void:
	local_hero = null


func register_bot(bot: Node3D) -> void:
	if bot == null or not is_instance_valid(bot):
		return
	if not local_bots.has(bot):
		local_bots.append(bot)


func clear_bots() -> void:
	local_bots.clear()


## Drop one bot from the host simulation list (a late human took it over).
func unregister_bot(bot: Node3D) -> void:
	local_bots.erase(bot)


func get_remote_snapshot() -> Dictionary:
	return remote_players.duplicate(true)


## Current identity of one peer ("name", "class", "class_known", "team", ...),
## or an empty dictionary. game.gd uses it when a state packet arrives for a
## peer the match scene never spawned (the client joined while the scene was
## still loading), so the body is built from synced identity, never from a
## hardcoded warrior/placeholder class.
func get_remote_info(player_id: int) -> Dictionary:
	if not remote_players.has(player_id):
		return {}
	return (remote_players[player_id] as Dictionary).duplicate(true)


## Remember a server refusal so the same dead end is not retried on every tick.
## The client used to attack a shielded or unreachable target dozens of times a
## second; every one of those cost a round trip and a denied packet.
func note_attack_denied(target_id: int, skill: String, reason: String, source_id := 0) -> void:
	var now := Time.get_ticks_msec()
	match reason:
		"base_shield", "protected":
			if target_id != 0:
				_deny_ignore_until[target_id] = now + DENY_SHIELD_IGNORE_MSEC
		"invalid_target":
			if target_id != 0:
				_deny_ignore_until[target_id] = now + DENY_INVALID_IGNORE_MSEC
		"invalid_source":
			# The refusal is about the attacker, not the target: the server
			# resolved a source that is dead or no longer in the room (a bot
			# killed a frame after it sent the intent). A target-wide ignore
			# here silenced auto attacks for *every* bot of the host for three
			# seconds, so one dead bot froze the whole fight. Scope the memo to
			# the source that was refused, and only when the caller knows it.
			if source_id != 0:
				_deny_hold_until[_source_intent_key(target_id, skill, source_id)] = now + DENY_INVALID_IGNORE_MSEC
		"cooldown":
			_deny_hold_until[_intent_key(target_id, skill)] = now + DENY_COOLDOWN_HOLD_MSEC
		"out_of_range":
			_remember_range_denial(target_id)
	_trim_deny_memory(now)


func _intent_key(target_id: int, skill: String) -> String:
	return "%d|%s" % [target_id, skill.to_lower()]


## One refused (target, skill, source) intent. Weapon skills and auto attacks
## from another bot on the same target stay allowed: the source is the part
## that was wrong.
func _source_intent_key(target_id: int, skill: String, source_id: int) -> String:
	return "%d|%s|%d" % [target_id, skill.to_lower(), source_id]


func _remember_range_denial(target_id: int) -> void:
	if target_id == 0:
		return
	# The server measured a distance it refused, but the numbers it saw may be
	# a few frames stale. Do not resend for a moment, and from now on require
	# the target to be inside the range the server itself allows.
	_deny_range_until[target_id] = Time.get_ticks_msec() + DENY_RANGE_HOLD_MSEC


## True while a target is under a local ignore window (base shield / gone).
func attack_target_ignored(target_id: int) -> bool:
	if target_id == 0:
		return false
	var until := int(_deny_ignore_until.get(target_id, 0))
	if until <= 0:
		return false
	if Time.get_ticks_msec() < until:
		return true
	_deny_ignore_until.erase(target_id)
	return false


func _distance_to_target(target_id: int) -> float:
	if target_id == 0 or local_hero == null or not is_instance_valid(local_hero):
		return -1.0
	var game: Variant = local_hero.get("game")
	if game == null or not is_instance_valid(game):
		return -1.0
	if not (game as Node).has_method("network_actor_by_id"):
		return -1.0
	var actor = (game as Node).call("network_actor_by_id", target_id)
	if actor == null or not is_instance_valid(actor) or not actor is Node3D:
		return -1.0
	return local_hero.global_position.distance_to((actor as Node3D).global_position)


## The server's own range table (maxAttackRange in ws.go + its 1.5 m tolerance).
## Sending an intent from clearly outside it only costs a denied packet.
func _local_attack_range(skill: String) -> float:
	var key := skill.to_lower()
	match key:
		"shadow_assassin":
			return 12.0
		"fear_ult":
			return 10.0
		"root":
			return 14.0
		"stun", "stun_shot":
			return 18.0
		"ult_lightning_storm":
			return 13.0
		"auto":
			pass
		_:
			return 14.0
	var base := 6.0
	if local_hero != null and is_instance_valid(local_hero):
		base = maxf(float(local_hero.get("attack_range")), 0.0)
	return base + 3.0


func _target_out_of_local_range(target_id: int, skill: String) -> bool:
	var distance := _distance_to_target(target_id)
	if distance < 0.0:
		return false
	# +2 m: the server accepts +1.5 m and its positions lag behind ours, so a
	# slightly tighter local line never drops a hit the server would take.
	return distance > _local_attack_range(skill) + 2.0


## Last line of defence before a packet leaves: a refused target must not cost
## another round trip until its window is over.
func _attack_send_blocked(target_id: int, skill: String, local_source := true) -> bool:
	var now := Time.get_ticks_msec()
	if attack_target_ignored(target_id):
		_deny_blocked_sends += 1
		_deny_blocked_last = "ignore:%d" % target_id
		return true
	# Source-scoped refusal (invalid_source): it only holds the caster it was
	# about. The local player's own intents name that caster (local_peer_id);
	# a host-simulated bot's do not, and they must not inherit another bot's
	# refusal anyway - that was the "one dead bot stops every bot" bug.
	if local_source and target_id != 0:
		var own_key := _source_intent_key(target_id, skill, local_peer_id)
		if _deny_hold_until.has(own_key):
			if int(_deny_hold_until[own_key]) > now:
				_deny_blocked_sends += 1
				_deny_blocked_last = "source:%s" % own_key
				return true
			_deny_hold_until.erase(own_key)
	if target_id != 0 and _deny_range_until.has(target_id):
		if int(_deny_range_until[target_id]) > now:
			_deny_blocked_sends += 1
			_deny_blocked_last = "range:%d" % target_id
			return true
		_deny_range_until.erase(target_id)
	if local_source and target_id != 0 and _target_out_of_local_range(target_id, skill):
		# The distance is measured from the local hero, so this check is only
		# valid for our own intents; a host-simulated bot's hit is measured
		# from the bot.
		_deny_blocked_sends += 1
		_deny_blocked_last = "range:%d" % target_id
		return true
	var key := _intent_key(target_id, skill)
	if _deny_hold_until.has(key):
		if int(_deny_hold_until[key]) > now:
			_deny_blocked_sends += 1
			_deny_blocked_last = "cooldown:%s" % key
			return true
		_deny_hold_until.erase(key)
	return false


func _trim_deny_memory(now: int) -> void:
	for target_id in _deny_ignore_until.keys():
		if int(_deny_ignore_until[target_id]) <= now:
			_deny_ignore_until.erase(target_id)
	for key in _deny_hold_until.keys():
		if int(_deny_hold_until[key]) <= now:
			_deny_hold_until.erase(key)
	for target_id in _deny_range_until.keys():
		if int(_deny_range_until[target_id]) <= now:
			_deny_range_until.erase(target_id)
	if _deny_ignore_until.size() > 128:
		_deny_ignore_until.clear()
	if _deny_hold_until.size() > 128:
		_deny_hold_until.clear()


## A new match means nothing about the previous one's target ids is true.
func clear_attack_deny_state() -> void:
	_deny_ignore_until.clear()
	_deny_hold_until.clear()
	_deny_range_until.clear()
	_deny_blocked_sends = 0
	_deny_blocked_last = ""


func send_attack_intent(target_id: int, skill: String, source_id: int = 0, amount := -1.0, crit := false) -> void:
	if state != State.CONNECTED or target_id == 0:
		return
	if _attack_send_blocked(target_id, skill, source_id == 0 or source_id == local_peer_id):
		return
	# One hit, one intent. The same (target, skill, source) inside
	# INTENT_DEDUPE_MSEC is a double-fired path (multi-target AoE hits differ
	# by target id), and every real repeat is >= 0.8 s apart.
	var dedupe_key := "%d|%s|%d" % [target_id, skill, source_id]
	var now := Time.get_ticks_msec()
	var previous := int(_last_intent_msec.get(dedupe_key, 0))
	if previous > 0 and now - previous < INTENT_DEDUPE_MSEC:
		_tx_deduped_intents += 1
		return
	_last_intent_msec[dedupe_key] = now
	if _last_intent_msec.size() > 128:
		_last_intent_msec.clear()
	var payload := {
		"type": "attack_intent",
		"target_id": target_id,
		"skill": skill,
	}
	if source_id != 0:
		payload["source_id"] = source_id
	if amount > 0.0:
		payload["amount"] = amount
	if crit:
		payload["crit"] = true
	_send_json(payload)


func send_coin_pickup(amount: int) -> void:
	if state != State.CONNECTED or amount <= 0:
		return
	_send_json({"type": "coin_pickup", "amount": amount})


## Host → server: the authoritative coin list and the latest pickups. The
## server relays it to the room's guests and never stores it.
func send_coin_state(coins: Array, picks: Array) -> void:
	if state != State.CONNECTED:
		return
	_send_json({"type": "coin_state", "coins": coins, "picks": picks})


func send_buy_item(item_id: String) -> void:
	if state != State.CONNECTED or item_id.is_empty():
		return
	_send_json({"type": "buy_item", "item_id": item_id})


func send_world_damage(target_id: int, amount: float, kind := "shell") -> void:
	if state != State.CONNECTED or target_id <= 0 or amount <= 0.0:
		return
	_send_json({
		"type": "world_damage",
		"target_id": target_id,
		"amount": amount,
		"kind": kind,
	})


func send_match_event_at(event: String, x: float, z: float) -> void:
	if state != State.CONNECTED or event.is_empty():
		return
	_send_json({
		"type": "match_event",
		"event": event,
		"x": x,
		"z": z,
	})


func send_match_event(event: String, team: int) -> void:
	if state != State.CONNECTED or event.is_empty():
		return
	_send_json({
		"type": "match_event",
		"event": event,
		"team": clampi(team, 0, 1),
	})


func send_attack(attack_type: String, target_id: int = 0, source_id: int = 0) -> void:
	if state != State.CONNECTED:
		return
	# A negative source is a host-owned bot cast event, not the local player's
	# intent: the player's cooldown/range denials do not apply to it.
	if source_id >= 0 and _attack_send_blocked(target_id, attack_type):
		return
	var payload := {
		"type": "attack",
		"attack_type": attack_type,
		"target_id": target_id,
	}
	# A negative source id is a bot the host simulates: guests need that cast
	# event to play the ability, and the pose must be the bot's, never the
	# host player's. The server validates that the host owns that bot.
	var source_node: Node3D = null
	if source_id < 0:
		payload["source_id"] = source_id
		for bot in local_bots:
			if bot != null and is_instance_valid(bot) and int(bot.get("network_id")) == source_id:
				source_node = bot
				break
	else:
		source_node = local_hero
	if source_node != null and is_instance_valid(source_node):
		var position := source_node.global_position
		payload["x"] = position.x
		payload["y"] = position.y
		payload["z"] = position.z
		var visual: Variant = source_node.get("visual")
		payload["rotation"] = (visual as Node3D).global_rotation.y if visual is Node3D else source_node.global_rotation.y
	_send_json(payload)


func send_heal(target_id: int, amount: float) -> void:
	if state != State.CONNECTED or target_id == 0 or amount <= 0.0:
		return
	_send_json({
		"type": "heal",
		"target_id": target_id,
		"amount": amount,
	})


func send_blessing(duration: float, source_id: int = 0) -> void:
	# Team is server-owned: the packet names the caster (the local player or a
	# host bot) and the server derives the team/validates the fairy class.
	if state != State.CONNECTED or duration <= 0.0:
		return
	var payload := {
		"type": "blessing",
		"duration": duration,
	}
	if source_id != 0:
		payload["source_id"] = source_id
	_send_json(payload)


func send_bot_damage(target_id: int, amount: float) -> void:
	if state != State.CONNECTED or target_id >= 0 or amount <= 0.0:
		return
	_send_json({
		"type": "bot_damage",
		"target_id": target_id,
		"amount": amount,
	})


func send_shell_state(alive: bool, x: float, y: float, z: float, phase: String, timer: float, spawn_id: int = 0) -> void:
	if state != State.CONNECTED:
		return
	_send_json({
		"type": "shell_state",
		"shell": {
			"alive": alive,
			"x": x,
			"y": y,
			"z": z,
			"phase": phase,
			"timer": timer,
			"spawn_id": spawn_id,
		},
	})


func send_shell_attack(amount: float, source_id: int = 0) -> void:
	if state != State.CONNECTED or amount <= 0.0:
		return
	var payload := {
		"type": "shell_attack",
		"amount": amount,
	}
	if source_id != 0:
		payload["source_id"] = source_id
	_send_json(payload)


func send_crystal_pickup(source_id: int = 0) -> void:
	if state != State.CONNECTED:
		return
	var payload := {"type": "crystal_pickup"}
	if source_id != 0:
		payload["source_id"] = source_id
	_send_json(payload)


func send_crystal_deliver(source_id: int = 0) -> void:
	if state != State.CONNECTED:
		return
	var payload := {"type": "crystal_deliver"}
	if source_id != 0:
		payload["source_id"] = source_id
	_send_json(payload)


func send_stats(max_hp: float, hp: float, attack_damage: float) -> void:
	if state != State.CONNECTED or max_hp <= 0.0:
		return
	_send_json({
		"type": "stats",
		"max_hp": max_hp,
		"hp": clampf(hp, 0.0, max_hp),
		"attack_damage": maxf(attack_damage, 0.0),
	})


func send_death() -> void:
	if state != State.CONNECTED:
		return
	_send_json({"type": "death"})


func send_respawn(position: Vector3, rotation_y: float) -> void:
	if state != State.CONNECTED:
		return
	_send_json({
		"type": "respawn",
		"x": position.x,
		"y": position.y,
		"z": position.z,
		"rotation": rotation_y,
	})


# --- Реконнект и возврат в матч --------------------------------------------


func _reset_reconnect_state() -> void:
	_reconnect_active = false
	_reconnect_attempt = 0
	_reconnect_at_msec = 0
	_reconnect_reason = ""
	_resume_pending = false
	_resume_deadline_msec = 0


## Начинает лестницу переподключений (1/2/4/8/8 с, не больше 5 попыток).
## Повторный вызов во время активной лестницы ничего не делает. force=true
## закрывает даже «OPEN» сокет — так лечится полуживое соединение.
func _start_reconnect(reason: String, force := false) -> void:
	if _reconnect_active:
		return
	if not force and state == State.CONNECTED and socket != null and socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		return
	if socket != null:
		# Полуживой сокет или зависшее рукопожатие: закрываем и начинаем заново.
		socket.close()
		socket = null
		state = State.DISCONNECTED
		connection_state_changed.emit(state)
	_reconnect_active = true
	_reconnect_attempt = 0
	_reconnect_reason = reason
	_resume_pending = has_resume_slot()
	if _resume_pending:
		print("[NET] reconnect armed for room=%d reason=%s" % [int(_resume_info.get("room_id", 0)), reason])
	_schedule_reconnect_attempt()


func _schedule_reconnect_attempt() -> void:
	if not _reconnect_active:
		return
	if _reconnect_attempt >= MAX_RECONNECT_ATTEMPTS:
		_give_up_reconnect()
		return
	var index := mini(_reconnect_attempt, RECONNECT_DELAYS.size() - 1)
	var delay: float = float(RECONNECT_DELAYS[index])
	_reconnect_at_msec = Time.get_ticks_msec() + int(delay * 1000.0)
	print("[NET] reconnect scheduled attempt=%d delay=%.0fs reason=%s" % [_reconnect_attempt + 1, delay, _reconnect_reason])


func _tick_reconnect() -> void:
	var now := Time.get_ticks_msec()
	# Полуживой сокет после сна телефона: OPEN, но тишина в эфире.
	if _liveness_check_from_msec > 0 and _match_live and not _reconnect_active:
		var check_from := _liveness_check_from_msec
		if state == State.CONNECTED and now - check_from >= int(LIVENESS_SILENCE * 1000.0):
			_liveness_check_from_msec = 0
			# Сервер в бою присылает sync раз в секунду: 8 секунд тишины после
			# возврата — это мёртвый, но всё ещё «OPEN» сокет.
			if _last_rx_msec < check_from:
				print("[NET] link silent, forcing reconnect")
				_start_reconnect("silent", true)
	if _reconnect_active:
		if _resume_pending and state == State.CONNECTED:
			if now >= _resume_deadline_msec:
				_handle_resume_failed("timeout")
			return
		if state == State.CONNECTING or socket != null:
			return
		if now < _reconnect_at_msec:
			return
		_reconnect_attempt += 1
		print("[NET] reconnect attempt=%d" % _reconnect_attempt)
		var error := _open_socket(RECONNECT_CONNECT_TIMEOUT)
		if error != OK:
			_schedule_reconnect_attempt()


func _give_up_reconnect() -> void:
	var was_resuming := _resume_pending or has_resume_slot()
	print("[NET] reconnect failed attempts=%d resuming=%s" % [_reconnect_attempt, str(was_resuming)])
	_reconnect_active = false
	_reconnect_attempt = 0
	_resume_pending = false
	if was_resuming:
		_match_live = false
		_resume_info.clear()
		match_resume_failed.emit("offline")
	else:
		_connection_expected = false
		connection_failed.emit("Не удалось восстановить соединение.")


func _process(delta: float) -> void:
	_tick_reconnect()
	if socket == null:
		return

	socket.poll()
	var ready_state := socket.get_ready_state()
	if ready_state == WebSocketPeer.STATE_OPEN:
		if state != State.CONNECTED:
			state = State.CONNECTED
			_connection_expected = true
			_send_join()
			if _reconnect_active:
				if _resume_pending:
					_resume_deadline_msec = Time.get_ticks_msec() + int(RESUME_TIMEOUT * 1000.0)
					print("[NET] reconnected, waiting resume room=%d" % int(_resume_info.get("room_id", 0)))
				else:
					_reconnect_active = false
					_reconnect_attempt = 0
					print("[NET] reconnected (no match)")
			connection_state_changed.emit(state)
			connection_succeeded.emit()
			print("[NET] Подключено")
		_drain_packets()
		_send_periodic_states(delta)
		_tx_heartbeat()
		return

	if ready_state == WebSocketPeer.STATE_CLOSED:
		var was_connected := state == State.CONNECTED
		var was_connecting := state == State.CONNECTING
		var reason := ""
		if socket != null:
			reason = socket.get_close_reason()
		socket = null
		state = State.DISCONNECTED
		local_peer_id = 0
		# Боты хоста переживают короткий разрыв: после resume сервер снова
		# получит их через _send_bot_states, а пересоздавать модели дорого.
		if not has_resume_slot():
			local_bots.clear()
		remote_players.clear()
		local_hp_tick = 0
		_bot_hp_ticks.clear()
		_last_score = Vector2i(-1, -1)
		_last_sudden_death = false
		connection_state_changed.emit(state)
		if _reconnect_active:
			# Предыдущая попытка закрылась: следующая ступень лестницы.
			_schedule_reconnect_attempt()
			return
		if was_connected:
			disconnected.emit()
			_connection_expected = has_resume_slot()
			if _connection_expected:
				# Игрок в бою: сервер держит слот. Пока вкладка скрыта — не
				# тратим попытки, лестница начнётся по возврату во вкладку.
				if not _focus_hidden:
					_start_reconnect("closed")
		elif was_connecting:
			_connection_expected = false
			connection_failed.emit(reason if not reason.is_empty() else "Сервер недоступен.")
		return

	if state == State.CONNECTING and Time.get_ticks_msec() >= _connect_deadline_msec:
		if socket != null:
			socket.close()
		socket = null
		state = State.DISCONNECTED
		connection_state_changed.emit(state)
		if _reconnect_active:
			_schedule_reconnect_attempt()
		else:
			_connection_expected = false
			connection_failed.emit("Таймаут подключения к серверу.")


## Reads the private-room launch parameters. `?room=owner` fixes the room key,
## `&open=1` makes that room take code-less joins first. An invalid key is
## dropped here, so the server only ever sees a safe one.
func _read_private_room_url(search: String, hash: String) -> void:
	var raw := _url_query_param(search, "room")
	if raw.is_empty():
		raw = _url_query_param(hash, "room")
	private_room_code = sanitize_private_room_code(raw)
	if not raw.is_empty() and private_room_code.is_empty():
		push_warning("[NET] private room code ignored: %s" % raw)
		return
	if private_room_code.is_empty():
		return
	var open_raw := _url_query_param(search, "open").to_lower()
	if open_raw.is_empty():
		open_raw = _url_query_param(hash, "open").to_lower()
	private_room_open = open_raw == "1" or open_raw == "true"


## One parameter out of "a=1&b=2" (query or hash, with or without ?/#).
func _url_query_param(source: String, param_name: String) -> String:
	var text := source.strip_edges().trim_prefix("?").trim_prefix("#")
	var question := text.find("?")
	if question >= 0:
		text = text.substr(question + 1)
	var prefix := param_name + "="
	for pair in text.split("&", false):
		if pair.begins_with(prefix):
			return pair.substr(prefix.length()).uri_decode().strip_edges()
	return ""


## A room key is lowercase ASCII [a-z0-9_-], at most 32 chars. Anything else
## is a typo, not a room: dropping it keeps the URL from steering matchmaking.
static func sanitize_private_room_code(raw: String) -> String:
	var code := raw.strip_edges().to_lower()
	if code.length() > 32:
		return ""
	for index in code.length():
		if not "abcdefghijklmnopqrstuvwxyz0123456789_-".contains(code[index]):
			return ""
	return code


## The join packet, built separately so probes can check it without a socket.
func _build_join_payload() -> Dictionary:
	var payload := {
		"type": "join",
		"name": _pending_name if not _pending_name.is_empty() else "Игрок",
		"class": _pending_class,
		"class_name": ["warrior", "mage", "fairy"][_pending_class],
		"team": _pending_team,
		"player_id": _pending_player_id,
	}
	# The cosmetics travel with the join so every client's search/results card
	# and every battle puppet can show them. Two skin slots per class: `skin_id`
	# is the Light look, `dark_skin_id` the Dark one (each 0 = that side's
	# default body). A fresh join has no assigned side yet (the server balances
	# teams), so both slots are sent raw; the renderer applies the side rule.
	var join_skin := 0
	var join_dark_skin := 0
	var join_weapon := 0
	var join_shield := 0
	var join_key := WeaponCatalog.class_key(_pending_class)
	if not join_key.is_empty():
		join_skin = MetaProgression.get_equipped_skin(join_key, SkinCatalog.SIDE_LIGHT)
		join_dark_skin = MetaProgression.get_equipped_skin(join_key, SkinCatalog.SIDE_DARK)
		join_weapon = MetaProgression.get_equipped_weapon(join_key)
		join_shield = MetaProgression.get_equipped_shield(join_key)
	payload["skin_id"] = join_skin
	payload["dark_skin_id"] = join_dark_skin
	payload["weapon_id"] = join_weapon
	payload["shield_id"] = join_shield
	if not NetworkClient.session_token.is_empty():
		payload["token"] = NetworkClient.session_token
	# Extra keys are ignored by an older server, so a private room never
	# breaks the ordinary join path.
	if not private_room_code.is_empty():
		payload["room"] = private_room_code
		if private_room_open:
			payload["open"] = true
	if _resume_pending and not _resume_info.is_empty():
		# Просим сервер вернуть нас в тот же бой, а не в очередь матчмейкинга.
		# Старый сервер лишние поля просто проигнорирует.
		var resume_room := int(_resume_info.get("room_id", 0))
		payload["resume"] = true
		payload["room_id"] = resume_room
		payload["peer_id"] = int(_resume_info.get("peer_id", 0))
		payload["team"] = int(_resume_info.get("team", _pending_team))
		payload["class"] = int(_resume_info.get("class", _pending_class))
		payload["class_name"] = ["warrior", "mage", "fairy"][clampi(int(payload["class"]), 0, 2)]
		var resume_key := WeaponCatalog.class_key(clampi(int(payload["class"]), 0, 2))
		var resume_team := clampi(int(payload["team"]), 0, 1)
		var resume_skin := MetaProgression.get_equipped_skin(resume_key, SkinCatalog.SIDE_LIGHT) if not resume_key.is_empty() else 0
		var resume_dark_skin := MetaProgression.get_equipped_skin(resume_key, SkinCatalog.SIDE_DARK) if not resume_key.is_empty() else 0
		# `skin_id` stays the single id an older server understands, resolved for
		# the slot the returned team wears. New servers/clients also get the raw
		# two slots and the gear.
		payload["skin_id"] = SkinCatalog.effective_skin_id(
			resume_dark_skin if resume_team == 1 and resume_dark_skin > 0 else resume_skin,
			resume_team,
			clampi(int(payload["class"]), 0, 2)
		)
		payload["dark_skin_id"] = resume_dark_skin
		payload["weapon_id"] = MetaProgression.get_equipped_weapon(resume_key) if not resume_key.is_empty() else 0
		payload["shield_id"] = MetaProgression.get_equipped_shield(resume_key) if not resume_key.is_empty() else 0
		print("[NET] resume request room=%d peer=%d" % [resume_room, int(payload["peer_id"])])
	return payload


func _send_join() -> void:
	if not private_room_code.is_empty():
		print("[NET] join room=%s open=%s" % [private_room_code, str(private_room_open)])
	_send_json(_build_join_payload())


## One periodic tick (12 Hz): the local player's state and, on the host, every
## bot's snapshot go out in the same frame. Both are "optional" traffic for
## _send_json: a hidden tab or a backlog on the wire skips the whole tick
## instead of queueing behind a link that cannot drain it. Combat packets are
## unaffected. A hidden tab is the one exception: the host still owns the bots
## the guests render, so their snapshots keep going out at HIDDEN_BOT_INTERVAL
## while only the local hero's own state is dropped.
func _send_periodic_states(delta: float) -> void:
	_send_accumulator += delta
	if _send_accumulator < SEND_INTERVAL:
		return
	_send_accumulator -= SEND_INTERVAL
	# A long frame (or a resumed tab) must not turn into a burst of catch-up
	# ticks: the cadence stays one sample per interval, the leftovers are dropped.
	if _send_accumulator < 0.0:
		_send_accumulator = 0.0
	if _focus_hidden:
		# A frame delta is not a reliable clock while the tab is hidden, so the
		# lower cadence is counted in whole 12 Hz ticks: five ticks = 0.4 s.
		_tx_dropped_hidden += 1
		_hidden_bot_accumulator += SEND_INTERVAL
		if _hidden_bot_accumulator + 0.0001 < HIDDEN_BOT_INTERVAL:
			return
		_hidden_bot_accumulator = 0.0
		_send_bot_states()
		return
	_hidden_bot_accumulator = 0.0
	_send_local_state()
	_send_bot_states()


func _send_local_state() -> void:
	if local_hero == null or not is_instance_valid(local_hero):
		return
	if local_hero.get("dead") == true:
		return
	var position := local_hero.global_position
	var rotation_y := local_hero.global_rotation.y
	var visual: Variant = local_hero.get("visual")
	if visual is Node3D:
		rotation_y = (visual as Node3D).global_rotation.y
	var regen_multiplier := 1.0
	if local_hero.has_method("network_regen_multiplier"):
		regen_multiplier = maxf(1.0, float(local_hero.call("network_regen_multiplier")))
	_send_json({
		"type": "state",
		"x": position.x,
		"y": position.y,
		"z": position.z,
		"rotation": rotation_y,
		"regen": regen_multiplier,
		# The owner is the only one who knows the real locomotion clip. Without
		# it every guest guessed run/walk from the 12 Hz position delta.
		"animation": String(local_hero.get("current_anim")),
		"crit_buff": float(local_hero.call("crit_buff_remaining")) if local_hero.has_method("crit_buff_remaining") else 0.0,
	}, true)


func _send_bot_states() -> void:
	if not is_host or local_bots.is_empty():
		return
	var bots: Array = []
	for bot in local_bots:
		if bot == null or not is_instance_valid(bot):
			continue
		var bot_id := int(bot.get("network_id"))
		if bot_id == 0:
			continue
		var position: Vector3 = bot.global_position
		var rotation_y: float = bot.global_rotation.y
		var visual: Variant = bot.get("visual")
		if visual is Node3D:
			rotation_y = (visual as Node3D).global_rotation.y
		bots.append({
			"id": bot_id,
			"x": snappedf(position.x, 0.01),
			"y": snappedf(position.y, 0.01),
			"z": snappedf(position.z, 0.01),
			"rotation": snappedf(rotation_y, 0.01),
			"max_hp": maxf(float(bot.get("max_health")), 0.0),
			"hp": maxf(float(bot.get("health")), 0.0),
			"attack_damage": maxf(float(bot.get("attack_damage")), 0.0),
			"alive": not bool(bot.get("dead")),
			"animation": String(bot.get("current_anim")),
			"crit_buff": float(bot.call("crit_buff_remaining")) if bot.has_method("crit_buff_remaining") else 0.0,
			# Cosmetic showcase skin assigned by this host; the server bounds it
			# and relays it to every guest and to a later host after migration.
			"skin_id": int(bot.get("bot_skin_id")),
		})
	if bots.is_empty():
		return
	_send_json({
		"type": "bot_states",
		"bots": bots,
	}, true, TX_BOT_STATES_GUARD_BYTES)


## Everything the server relays goes through here. `optional` marks periodic
## state traffic (the 12 Hz tick above already skips hidden tabs): it yields
## to a wire backlog so the buffer stays for the packets that matter. All
## other types are delivered unconditionally. `backlog_guard` lets a bulky
## optional type (bot_states) yield earlier than the default.
func _send_json(message: Dictionary, optional := false, backlog_guard := TX_BACKLOG_GUARD_BYTES) -> void:
	if socket == null or socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	if optional:
		if socket.get_current_outbound_buffered_amount() >= backlog_guard:
			_tx_dropped_backlog += 1
			return
	var text := JSON.stringify(message)
	if net_profile:
		var message_type := String(message.get("type", "?"))
		net_tx_count[message_type] = int(net_tx_count.get(message_type, 0)) + 1
		net_tx_bytes[message_type] = int(net_tx_bytes.get(message_type, 0)) + text.to_utf8_buffer().size()
		net_tx_messages += 1
		net_tx_total_bytes += text.to_utf8_buffer().size()
	_tx_window_count += 1
	socket.send_text(text)


## Field heartbeat: one line per TX_LOG_INTERVAL with the real wire rate and
## the backlog. "dropped" lines mean flow control (a stalled link or a hidden
## tab), not lost combat packets.
func _tx_heartbeat() -> void:
	var now := Time.get_ticks_msec()
	if _tx_window_started_msec == 0:
		_tx_window_started_msec = now
		return
	var elapsed := float(now - _tx_window_started_msec) / 1000.0
	if elapsed < TX_LOG_INTERVAL:
		return
	var buffered := 0
	if socket != null and socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		buffered = socket.get_current_outbound_buffered_amount()
	print("[NET] tx rate=%d/s buffered=%d dropped_backlog=%d dropped_hidden=%d deduped=%d" % [
		int(round(float(_tx_window_count) / maxf(elapsed, 0.001))),
		buffered,
		_tx_dropped_backlog,
		_tx_dropped_hidden,
		_tx_deduped_intents,
	])
	_tx_window_count = 0
	_tx_dropped_backlog = 0
	_tx_dropped_hidden = 0
	_tx_deduped_intents = 0
	_tx_window_started_msec = now


func _drain_packets() -> void:
	var drain_started := Time.get_ticks_usec()
	var drained := 0
	# One state snapshot per player per frame. A long backlog (a stalled link,
	# a hidden tab) used to apply a dozen old snapshots back to back, and the
	# puppet "flew" over the whole path of stale samples in one frame. Only the
	# newest sample is worth anything now; everything else is handled in order.
	var states: Dictionary = {}
	var state_bytes: Dictionary = {}
	while socket != null and socket.get_available_packet_count() > 0:
		if drained >= MAX_PACKETS_PER_FRAME:
			break
		var packet := socket.get_packet()
		drained += 1
		var text := packet.get_string_from_utf8()
		if text.find("\"type\":\"state\"") >= 0 or text.find("\"type\": \"state\"") >= 0:
			var parsed: Variant = JSON.parse_string(text)
			var state_id := int(parsed.get("id", 0)) if parsed is Dictionary else 0
			states[state_id] = text
			if net_profile:
				state_bytes[state_id] = packet.size()
			continue
		_handle_message(text, packet.size() if net_profile else 0)
	for state_id in states:
		_handle_message(String(states[state_id]), int(state_bytes.get(state_id, 0)))
	var drain_usec := Time.get_ticks_usec() - drain_started
	if net_profile:
		net_drain_usec_total += drain_usec
		net_drain_usec_max = maxi(net_drain_usec_max, drain_usec)
		net_drain_calls += 1
		if socket != null and socket.get_available_packet_count() > 0:
			net_drain_frames += 1
	# TEMP freeze instrumentation: one frame that drains a long backlog is
	# reported with its size, so the field log shows the burst, not a hang.
	if drain_usec >= 200_000:
		print("[NET] DRAIN_BURST packets=%d ms=%.0f" % [drained, float(drain_usec) / 1000.0])


func _handle_message(text: String, net_packet_bytes := 0) -> void:
	_last_rx_msec = Time.get_ticks_msec()
	var handle_started := Time.get_ticks_usec() if net_profile else 0
	var parse_started := Time.get_ticks_usec() if net_profile else 0
	var parsed: Variant = JSON.parse_string(text)
	if net_profile:
		var parse_usec := Time.get_ticks_usec() - parse_started
		net_parse_usec_total += parse_usec
		net_parse_usec_max = maxi(net_parse_usec_max, parse_usec)
	if not parsed is Dictionary:
		return
	var message: Dictionary = parsed
	if net_profile:
		var message_type := String(message.get("type", "?"))
		net_rx_count[message_type] = int(net_rx_count.get(message_type, 0)) + 1
		net_rx_bytes[message_type] = int(net_rx_bytes.get(message_type, 0)) + net_packet_bytes
		net_rx_messages += 1
		net_rx_total_bytes += net_packet_bytes
	var handler_started := Time.get_ticks_usec()
	match String(message.get("type", "")):
		"welcome":
			_handle_welcome(message)
		"error":
			_handle_server_error(message)
		"player_joined":
			_upsert_remote(message, true)
		"state":
			_handle_state(message)
		"player_left":
			_handle_player_left(message)
		"attack":
			_handle_attack(message)
		"damage":
			_handle_damage(message)
		"heal":
			_handle_heal(message)
		"blessing":
			_handle_blessing(message)
		"stats":
			_handle_stats(message)
		"death":
			_handle_death(message)
		"respawn":
			_handle_respawn(message)
		"room_joined":
			_handle_room_joined(message)
		"match_start":
			_handle_match_start(message)
		"match_loading":
			match_loading_progress.emit(
				int(message.get("ready", 0)),
				int(message.get("ready_total", 0))
			)
		"match_begin":
			_handle_match_begin(message)
		"match_takeover":
			_handle_match_takeover(message)
		"player_takeover":
			_handle_player_takeover(message)
		"resume_ok", "resumed", "match_resume":
			_handle_resume_ok(message)
		"resume_failed", "resume_denied":
			_handle_resume_failed(String(message.get("reason", "expired")))
		"lobby_state":
			if _resume_pending:
				# Сервер поставил нас в очередь, а не в наш бой: слот истёк.
				_handle_resume_failed("slot_expired")
			_apply_test_room(message)
			var lobby_players: Variant = message.get("match_players", [])
			lobby_state_received.emit(
				lobby_players if lobby_players is Array else [],
				int(message.get("starts_in_ms", 0))
			)
		"match_score":
			_emit_match_score(
				int(message.get("score_0", 0)),
				int(message.get("score_1", 0)),
				bool(message.get("sudden_death", false))
			)
		"gold":
			gold_updated.emit(int(message.get("gold", 0)))
		"shop_purchase":
			shop_purchase_received.emit(
				String(message.get("item_id", "")),
				bool(message.get("ok", false)),
				int(message.get("gold", 0))
			)
		"match_event":
			match_event_received.emit(
				String(message.get("event", "")),
				int(message.get("team", 0)),
				int(message.get("source_id", 0)),
				float(message.get("x", 0.0)),
				float(message.get("z", 0.0)),
				int(message.get("shell_spawn_id", 0))
			)
		"coin_state":
			# Missing "coins"/"picks" is a valid empty list: the server omits
			# empty slices, and an empty snapshot must clear the guest's coins.
			var synced_coins: Variant = message.get("coins", [])
			var synced_picks: Variant = message.get("picks", [])
			coin_state_received.emit(
				synced_coins if synced_coins is Array else [],
				synced_picks if synced_picks is Array else [],
				int(message.get("source_id", 0))
			)
		"match_finished":
			if message.has("score_0") or message.has("score_1"):
				_emit_match_score(
					int(message.get("score_0", 0)),
					int(message.get("score_1", 0)),
					bool(message.get("sudden_death", false))
				)
			last_match_end_reason = String(message.get("reason", ""))
			# Матч закончился: возвращать игрока уже некуда.
			_match_live = false
			_resume_info.clear()
			_resume_pending = false
			match_finished.emit(int(message.get("winning_team", 0)))
		"bot_states":
			_handle_bot_states(message)
		"bot_roster":
			_handle_bot_roster(message)
		"shell_state":
			var shell_state: Variant = message.get("shell", {})
			if shell_state is Dictionary:
				shell_state_received.emit(shell_state)
		"shell_damage":
			shell_damage_received.emit(
				float(message.get("amount", 0.0)),
				int(message.get("source_id", 0))
			)
		"crystal_state":
			var crystal_state: Variant = message.get("crystal", {})
			if crystal_state is Dictionary:
				crystal_state_received.emit(crystal_state)
		"crystal_sync":
			# 1 Hz repair copy of the server's shard state; heals a dropped
			# pickup/drop/deliver packet. Same payload as crystal_state.
			var synced_crystal: Variant = message.get("crystal", {})
			if synced_crystal is Dictionary:
				crystal_state_received.emit(synced_crystal)
		"attack_denied":
			var denied_target := int(message.get("target_id", 0))
			var denied_skill := String(message.get("skill", ""))
			var denied_reason := String(message.get("reason", "denied"))
			# Newer servers name the attacker they refused. Without it an
			# "invalid_source" refusal was memoised for the whole target and
			# silenced every bot of the host for three seconds; the memo is
			# scoped to the refused source when it is known. Old servers omit
			# the field, hence the 0 fallback.
			var denied_source := int(message.get("source_id", 0))
			note_attack_denied(denied_target, denied_skill, denied_reason, denied_source)
			attack_denied.emit(denied_target, denied_skill, denied_reason)
			attack_denied_sourced.emit(denied_target, denied_skill, denied_reason, denied_source)
		"sync":
			var sync_tick := int(message.get("tick", 0))
			if _tick_is_fresh(local_hp_tick, sync_tick):
				local_hp_tick = maxi(local_hp_tick, sync_tick)
				sync_received.emit(
					float(message.get("hp", 0.0)),
					float(message.get("max_hp", 0.0)),
					bool(message.get("alive", true))
				)
			if message.has("tick") or message.has("score_0") or message.has("score_1"):
				# Only revisioned (new) servers repeat the score in the sync.
				# An old server's sync has neither, and treating that as 0:0
				# would wipe a score that arrived in match_score.
				_emit_match_score(
					int(message.get("score_0", 0)),
					int(message.get("score_1", 0)),
					bool(message.get("sudden_death", false))
				)
			var time_left_ms := int(message.get("match_time_left_ms", -1))
			if time_left_ms >= 0:
				match_time_sync.emit(float(time_left_ms) / 1000.0)
		"host_changed":
			var host_started := Time.get_ticks_usec()
			host_id = int(message.get("host_id", message.get("id", 0)))
			is_host = host_id == local_peer_id
			host_changed.emit(host_id)
			_migrate_log("net.host_changed local=%s host=%d" % [str(is_host), host_id], host_started)
	var handle_usec := Time.get_ticks_usec() - handler_started
	if net_profile:
		net_handle_usec_total += handle_usec
		net_handle_usec_max = maxi(net_handle_usec_max, handle_usec)
	# TEMP freeze instrumentation (2026-12-02): a single relayed packet must
	# never own hundreds of ms. When one does, the type is in the line.
	if handle_usec >= 200_000:
		print("[NET] SLOW type=%s ms=%.0f" % [
			String(message.get("type", "?")), float(handle_usec) / 1000.0,
		])


func _handle_welcome(message: Dictionary) -> void:
	local_peer_id = int(message.get("id", 0))
	server_protocol = int(message.get("protocol", 0))
	coin_sync = bool(message.get("coin_sync", false))
	local_hp_tick = 0
	_bot_hp_ticks.clear()
	welcome_received.emit(local_peer_id)
	var players: Variant = message.get("players", [])
	if players is Array:
		for entry in players:
			if entry is Dictionary:
				_upsert_remote(entry, true)


## The server rejected the join (or the start request). Without this branch the
## client kept a CONNECTED socket with no room: the next Play re-used it, never
## sent a join and waited on "Подключаемся к серверу…" forever, while the
## battle loading card sat on "Игроки готовы 0/6" until its timeout.
func _handle_server_error(message: Dictionary) -> void:
	var code := String(message.get("error", ""))
	var reason := ""
	match code:
		"already_in_match":
			var other_room := int(message.get("room_id", 0))
			reason = "Аккаунт уже в другом матче"
			if other_room > 0:
				reason += " (комната %d)" % other_room
			reason += ". Закройте другую вкладку и начните поиск снова."
		"invalid_session":
			reason = "Сессия недействительна. Перезайдите в игру и повторите поиск."
		"account_banned":
			reason = String(message.get("reason", "")).strip_edges()
			if reason.is_empty():
				reason = "Аккаунт заблокирован."
		_:
			# not_room_host and future informational codes are not fatal: the
			# socket and the match stay as they are.
			print("[NET] server error=%s (ignored)" % code)
			return
	print("[NET] server error=%s room=%d" % [code, int(message.get("room_id", 0))])
	# Reset first so a rejection can never leave a CONNECTED socket behind, then
	# report: the loading screen/lobby shows the reason and the back button.
	var was_resuming := _resume_pending or has_resume_slot()
	disconnect_from_server(false)
	if was_resuming:
		# The game scene is waiting for a resume answer; without this it would
		# stay in the frozen match and never show the result.
		match_resume_failed.emit(code)
	connection_failed.emit(reason)


func _handle_state(message: Dictionary) -> void:
	var player_id := int(message.get("id", 0))
	if player_id <= 0 or player_id == local_peer_id:
		return
	var position := Vector3(
		float(message.get("x", 0.0)),
		float(message.get("y", 0.0)),
		float(message.get("z", 0.0))
	)
	var rotation_y := float(message.get("rotation", 0.0))
	var animation := String(message.get("animation", ""))
	var tick := int(message.get("tick", 0))
	var is_new := not remote_players.has(player_id)
	var info: Dictionary
	var identity_changed := false
	if is_new:
		# A state packet carries class and team but never the nickname. The body
		# is created now (the peer is already visible to the server); the name
		# is filled in by the roster packet that always follows a match start.
		info = _make_remote_info(message)
		info["class_source"] = "state" if bool(info.get("class_known", false)) else ""
		info["position"] = position
		info["rotation"] = rotation_y
		info["has_state"] = true
		remote_players[player_id] = info
		if not bool(info.get("class_known", false)):
			print("[NET] remote class missing peer=%d (first packet is state, no class)" % player_id)
	else:
		info = remote_players[player_id]
		# A state packet may repair an unknown class, but it must never override
		# the roster: older servers stamped class:0/team:0 on every state packet
		# and that used to turn every opponent into a warrior/teammate.
		identity_changed = _apply_identity_fields(
			info, message, String(info.get("class_source", "")) != "roster"
		)
		info["position"] = position
		info["rotation"] = rotation_y
		info["has_state"] = true
	info["animation"] = animation
	var was_alive := bool(info.get("alive", true))
	if _tick_is_fresh(int(info.get("hp_tick", 0)), tick) and (message.has("max_hp") or message.has("hp") or message.has("alive")):
		var synced_max := maxf(float(message.get("max_hp", info.get("max_hp", 0.0))), 0.0)
		var synced_hp := maxf(float(message.get("hp", info.get("hp", 0.0))), 0.0)
		var now_alive := bool(message.get("alive", info.get("alive", true)))
		var alive_ok := true
		if tick <= 0 and now_alive != was_alive:
			# A server from before the tick revision has no way to order this
			# packet against a damage/death one, so a single stale sample is
			# not enough to flip alive.
			alive_ok = _legacy_alive_flip(info, now_alive)
		else:
			info["alive_pending"] = -1
			info["alive_pending_count"] = 0
		if alive_ok:
			info["hp_tick"] = maxi(int(info.get("hp_tick", 0)), tick)
			info["max_hp"] = synced_max
			info["hp"] = synced_hp
			info["alive"] = now_alive
			if now_alive and not was_alive:
				# A missed death/respawn packet used to leave the remote node
				# invisible forever. The 12 Hz state packet repairs it.
				info["respawn_msec"] = Time.get_ticks_msec()
				remote_respawn_received.emit(player_id, position, rotation_y)
			elif was_alive and not now_alive:
				# A missed death packet used to leave a corpse standing with a
				# full health bar, immune to server-side attacks.
				info["death_msec"] = Time.get_ticks_msec()
				remote_death_received.emit(player_id, 0)
			remote_stats_updated.emit(player_id, synced_max, synced_hp, float(info.get("attack_damage", 0.0)))
	if is_new:
		remote_player_joined.emit(player_id, info)
	elif identity_changed:
		# The nickname/class arrived after the body was built. Push the improved
		# identity to the existing RemotePlayer instead of leaving a
		# "Игрок N"/warrior body in the world.
		remote_player_joined.emit(player_id, info)
	remote_player_state.emit(player_id, position, rotation_y, animation)
	# The buff is a separate, optional field: an old server omits it and the
	# local blessing packet keeps working exactly as before.
	var buff := maxf(float(message.get("buff", 0.0)), 0.0)
	if buff > 0.0:
		remote_buff_updated.emit(player_id, buff)
	var crit := maxf(float(message.get("crit_buff", 0.0)), 0.0)
	if crit > 0.0:
		remote_crit_updated.emit(player_id, crit)


# True when a revisioned message is at least as new as the HP the client has
# already applied for that entity. tick <= 0 means an old server that predates
# revisions; those packets keep the legacy "apply everything" behaviour.
func _tick_is_fresh(current: int, tick: int) -> bool:
	if tick <= 0 or current <= 0:
		return true
	return tick > current


# A death packet shares the revision of the lethal damage it belongs to, so it
# must accept an equal tick. A stale death from before a respawn still has a
# lower revision and is rejected.
func _tick_accepts_event(current: int, tick: int) -> bool:
	if tick <= 0 or current <= 0:
		return true
	return tick >= current


# Legacy-server alive debounce: require two consecutive state samples with the
# new value and a minimum spacing from the opposite event. A real respawn is at
# least six seconds after death and a stale snapshot is at most a few hundred
# milliseconds old, so this only removes the flicker.
func _legacy_alive_flip(info: Dictionary, now_alive: bool) -> bool:
	var now := Time.get_ticks_msec()
	var want := 1 if now_alive else 0
	if int(info.get("alive_pending", -1)) == want:
		info["alive_pending_count"] = int(info.get("alive_pending_count", 0)) + 1
	else:
		info["alive_pending"] = want
		info["alive_pending_count"] = 1
	var pending_count := int(info.get("alive_pending_count", 0))
	if now_alive:
		var dead_at := int(info.get("death_msec", 0))
		if dead_at > 0 and now - dead_at < 1500:
			return false
	else:
		var respawn_at := int(info.get("respawn_msec", 0))
		if respawn_at > 0 and now - respawn_at < 800:
			return false
	return pending_count >= 2


# Announce the server score only when it actually changed. Both the match_score
# event and the 1 Hz sync feed this, so a lost packet is repaired without
# spamming the game (and the result screen) with the same score every second.
func _emit_match_score(score_0: int, score_1: int, sudden: bool) -> void:
	if score_0 == _last_score.x and score_1 == _last_score.y and sudden == _last_sudden_death:
		return
	_last_score = Vector2i(score_0, score_1)
	_last_sudden_death = sudden
	match_score_updated.emit(score_0, score_1, sudden)


func _upsert_remote(message: Dictionary, emit_join: bool) -> void:
	var player_id := int(message.get("id", 0))
	if player_id <= 0 or player_id == local_peer_id:
		return
	var is_new := not remote_players.has(player_id)
	var info: Dictionary
	var identity_changed := false
	if is_new:
		info = _make_remote_info(message)
		info["class_source"] = "roster" if bool(info.get("class_known", false)) else ""
		remote_players[player_id] = info
	else:
		info = remote_players[player_id]
		# A roster packet owns name/class/team: it always overrides whatever a
		# state packet guessed, and announces the change to the match scene.
		identity_changed = _apply_identity_fields(info, message, true)
		if identity_changed:
			info["class_source"] = "roster" if bool(info.get("class_known", false)) else ""
		if message.has("alive"):
			info["alive"] = bool(message.get("alive", true))
		if message.has("max_hp"):
			info["max_hp"] = maxf(float(message.get("max_hp", 0.0)), 0.0)
		if message.has("hp"):
			info["hp"] = maxf(float(message.get("hp", 0.0)), 0.0)
		if message.has("attack_damage"):
			info["attack_damage"] = maxf(float(message.get("attack_damage", 0.0)), 0.0)
		if message.has("max_hp") or message.has("hp") or message.has("attack_damage"):
			remote_stats_updated.emit(
				player_id,
				float(info.get("max_hp", 0.0)),
				float(info.get("hp", 0.0)),
				float(info.get("attack_damage", 0.0))
			)
	if emit_join and (is_new or identity_changed):
		remote_player_joined.emit(player_id, info)
	if bool(message.get("has_state", false)):
		var position := Vector3(
			float(message.get("x", 0.0)),
			float(message.get("y", 0.0)),
			float(message.get("z", 0.0))
		)
		var rotation_y := float(message.get("rotation", 0.0))
		info["position"] = position
		info["rotation"] = rotation_y
		info["has_state"] = true
		info["animation"] = String(message.get("animation", ""))
		remote_player_state.emit(player_id, position, rotation_y, String(message.get("animation", "")))


func _make_remote_info(message: Dictionary, authoritative := true) -> Dictionary:
	var player_id := int(message.get("id", 0))
	var remote_name := String(message.get("name", "")).strip_edges()
	# "No name" is not "Игрок N": an invented name hides a lost roster packet and
	# was displayed as "Игрок 0" when the id was missing too. The name is filled
	# in by the roster packet; until then the body simply has no name tag.
	var class_known := authoritative and message.has("class")
	var class_value := -1
	if class_known:
		class_value = clampi(int(message.get("class", -1)), -1, 2)
		class_known = class_value >= 0
	var team_known := authoritative and message.has("team")
	return {
		"id": player_id,
		"name": remote_name,
		"name_known": not remote_name.is_empty(),
		"class": class_value,
		"class_known": class_known,
		"class_source": "",
		"team": clampi(int(message.get("team", 0)), 0, 1) if team_known else 0,
		"team_known": team_known,
		"bot": bool(message.get("bot", false)),
		"slot": int(message.get("slot", -1)),
		"position": Vector3.ZERO,
		"rotation": 0.0,
		"has_state": false,
		"alive": bool(message.get("alive", true)),
		"max_hp": maxf(float(message.get("max_hp", 0.0)), 0.0),
		"hp": maxf(float(message.get("hp", 0.0)), 0.0),
		"attack_damage": maxf(float(message.get("attack_damage", 0.0)), 0.0),
		# Cosmetics. `skin_id` is the Light slot (and the old single id),
		# `dark_skin_id` the Dark slot. An old server omits the new keys, so a
		# client of either age keeps a valid default of 0.
		"skin_id": clampi(int(message.get("skin_id", 0)), 0, 7),
		"dark_skin_id": clampi(int(message.get("dark_skin_id", 0)), 0, 7),
		"weapon_id": maxi(int(message.get("weapon_id", 0)), 0),
		"shield_id": maxi(int(message.get("shield_id", 0)), 0),
		"animation": "",
		"hp_tick": 0,
		"death_msec": 0,
		"respawn_msec": 0,
		"alive_pending": -1,
		"alive_pending_count": 0,
	}


## Merges the identity fields a packet carries into an existing remote entry.
## Returns true when anything changed, so the match scene can rebuild a body
## that was created before the roster (name/class) arrived. `trust_class` is
## false for a state packet of a peer whose class already came from the roster.
func _apply_identity_fields(info: Dictionary, message: Dictionary, trust_class: bool) -> bool:
	var changed := false
	if message.has("name"):
		var updated_name := String(message.get("name", "")).strip_edges()
		if not updated_name.is_empty() and (
			updated_name != String(info.get("name", "")) or not bool(info.get("name_known", false))
		):
			info["name"] = updated_name
			info["name_known"] = true
			changed = true
	if trust_class and message.has("class"):
		var updated_class := clampi(int(message.get("class", -1)), -1, 2)
		if updated_class >= 0 and (
			updated_class != int(info.get("class", -1)) or not bool(info.get("class_known", false))
		):
			info["class"] = updated_class
			info["class_known"] = true
			changed = true
	if trust_class and message.has("team"):
		var updated_team := clampi(int(message.get("team", 0)), 0, 1)
		if updated_team != int(info.get("team", 0)) or not bool(info.get("team_known", false)):
			info["team"] = updated_team
			info["team_known"] = true
			changed = true
	if message.has("skin_id"):
		# Cosmetic, bot-only. Kept on the entry so an adopted host and every
		# guest share the same id and a puppet is rebuilt only when it changes.
		var updated_skin := clampi(int(message.get("skin_id", 0)), 0, 7)
		if updated_skin != int(info.get("skin_id", 0)):
			info["skin_id"] = updated_skin
			changed = true
	if message.has("dark_skin_id"):
		var updated_dark_skin := clampi(int(message.get("dark_skin_id", 0)), 0, 7)
		if updated_dark_skin != int(info.get("dark_skin_id", 0)):
			info["dark_skin_id"] = updated_dark_skin
			changed = true
	if message.has("weapon_id"):
		var updated_weapon := maxi(int(message.get("weapon_id", 0)), 0)
		if updated_weapon != int(info.get("weapon_id", 0)):
			info["weapon_id"] = updated_weapon
			changed = true
	if message.has("shield_id"):
		var updated_shield := maxi(int(message.get("shield_id", 0)), 0)
		if updated_shield != int(info.get("shield_id", 0)):
			info["shield_id"] = updated_shield
			changed = true
	return changed


func _handle_room_joined(message: Dictionary) -> void:
	room_id = int(message.get("room_id", 0))
	host_id = int(message.get("host_id", 0))
	assigned_team = int(message.get("team", assigned_team))
	local_class = clampi(int(message.get("class", local_class)), 0, 2)
	is_host = host_id == local_peer_id and local_peer_id > 0
	_apply_test_room(message)
	print("[NET] room=", room_id, " team=", assigned_team, " host=", host_id)
	if _resume_pending and room_id > 0 and room_id == int(_resume_info.get("room_id", 0)):
		# Сервер вернул нас в тот же room_id — слот наш.
		var resume_payload := message.duplicate(true)
		resume_payload["room_id"] = room_id
		resume_payload["team"] = assigned_team
		resume_payload["class"] = local_class
		_finish_resume(resume_payload, "room_joined")
	elif _match_live:
		# Сервер мог пересадить игрока/сменить класс до старта боя.
		_remember_resume_context()


func _handle_match_start(message: Dictionary) -> void:
	# The server marks a re-entry into a match the player already had with
	# resumed=true. Treat it as a resume even if the local pending flag was lost
	# (a fresh join after leaving the battle must never look like a new match
	# into the old room — the server no longer sends it, this is the client guard).
	var resuming := _resume_pending or bool(message.get("resumed", false))
	if resuming:
		var wanted_room := int(_resume_info.get("room_id", 0))
		var incoming_room := int(message.get("room_id", 0))
		if wanted_room > 0 and incoming_room != wanted_room and not bool(message.get("resumed", false)):
			# Нас поставили в другой матч: слот в старом уже недоступен.
			_handle_resume_failed("slot_expired")
			return
	room_id = int(message.get("room_id", 0))
	host_id = int(message.get("host_id", 0))
	var players: Variant = message.get("match_players", [])
	match_players = players if players is Array else []
	bot_difficulty = String(message.get("bot_difficulty", "normal")).to_lower()
	if bot_difficulty not in ["rookie", "novice", "easy", "normal", "hard"]:
		bot_difficulty = "normal"
	assigned_team = 0
	is_host = host_id == local_peer_id and local_peer_id > 0
	_bot_hp_ticks.clear()
	_last_score = Vector2i(-1, -1)
	_last_sudden_death = false
	clear_attack_deny_state()
	_apply_match_roster(match_players)
	if local_peer_id <= 0:
		print("[NET] match_start before welcome: local peer id unknown")
	print("[NET] match_start room=", room_id, " host=", is_host, " team=", assigned_team, " players=", match_players.size(), " bots=", bot_difficulty)
	_match_live = true
	var resumed_payload: Dictionary = {}
	if resuming:
		resumed_payload = message.duplicate(true)
		resumed_payload["room_id"] = room_id
		resumed_payload["host_id"] = host_id
		resumed_payload["team"] = assigned_team
		resumed_payload["class"] = local_class
	match_started.emit(room_id, host_id, match_players)
	if resuming:
		_finish_resume(resumed_payload, "match_start")
	else:
		_remember_resume_context()


## Rebuilds the remote roster from a match_start / match_begin / match_takeover
## roster. The local entry only updates team and class; every other entry is a
## body the match scene spawns from the snapshot.
func _apply_match_roster(players: Array) -> void:
	remote_players.clear()
	for entry in players:
		if not entry is Dictionary:
			continue
		var player_id := int(entry.get("id", 0))
		if player_id == 0:
			# A zero id is a broken/old roster row. Creating a body for it is
			# exactly how a real player used to appear as "Игрок 0" (warrior).
			print("[NET] match_start roster entry without id skipped name='%s' class=%s" % [
				String(entry.get("name", "")), str(entry.get("class", "?")),
			])
			continue
		if local_peer_id > 0 and player_id == local_peer_id:
			assigned_team = int(entry.get("team", assigned_team))
			var own_class := clampi(int(entry.get("class", -1)), -1, 2)
			if own_class >= 0:
				local_class = own_class
			else:
				print("[NET] remote class missing peer=%d (own match_start entry)" % player_id)
			continue
		if bool(entry.get("bot", false)) and is_host:
			continue
		var info := _make_remote_info(entry)
		info["class_source"] = "roster" if bool(info.get("class_known", false)) else ""
		if not bool(info.get("class_known", false)):
			print("[NET] remote class missing peer=%d (match_start)" % player_id)
		remote_players[player_id] = info
		remote_player_joined.emit(player_id, info)


## The loading phase is over and the server named one shared start instant.
## Every ready client starts the battle scene now; the scene itself waits for
## start_at (see loading_screen.gd / game.gd).
func _handle_match_begin(message: Dictionary) -> void:
	room_id = int(message.get("room_id", room_id))
	host_id = int(message.get("host_id", host_id))
	var begin_difficulty := String(message.get("bot_difficulty", bot_difficulty)).to_lower()
	if begin_difficulty in ["rookie", "novice", "easy", "normal", "hard"]:
		bot_difficulty = begin_difficulty
	var players: Variant = message.get("match_players", [])
	if players is Array:
		match_players = players
		_apply_match_roster(match_players)
	is_host = host_id == local_peer_id and local_peer_id > 0
	_match_live = true
	_remember_resume_context()
	print("[NET] match_begin room=%d start_at=%d now=%d" % [
		room_id, int(message.get("start_at_ms", 0)), int(message.get("server_now_ms", 0)),
	])
	match_began.emit(
		int(message.get("start_at_ms", 0)),
		int(message.get("server_now_ms", 0)),
		match_players
	)


## The loading finished after match_begin: the server hands back the slot its
## bot was playing. The payload carries the live HP/position and the full
## roster; the match scene applies it as the local player's starting state.
func _handle_match_takeover(message: Dictionary) -> void:
	room_id = int(message.get("room_id", room_id))
	host_id = int(message.get("host_id", host_id))
	if message.has("team"):
		assigned_team = clampi(int(message.get("team", assigned_team)), 0, 1)
	if message.has("class"):
		local_class = clampi(int(message.get("class", local_class)), 0, 2)
	var takeover_difficulty := String(message.get("bot_difficulty", bot_difficulty)).to_lower()
	if takeover_difficulty in ["rookie", "novice", "easy", "normal", "hard"]:
		bot_difficulty = takeover_difficulty
	var players: Variant = message.get("match_players", [])
	if players is Array:
		match_players = players
		_apply_match_roster(match_players)
	is_host = host_id == local_peer_id and local_peer_id > 0
	_match_live = true
	_remember_resume_context()
	print("[NET] match_takeover room=%d slot=%d" % [
		room_id, _slot_for_player(local_peer_id),
	])
	match_takeover_received.emit(message.duplicate(true))


## A bot was replaced by its human on another client. The match scene removes
## the bot body and spawns the human at the bot's live HP and position.
func _handle_player_takeover(message: Dictionary) -> void:
	var player_id := int(message.get("id", 0))
	var slot := int(message.get("slot", -1))
	var bot_id := int(message.get("bot_id", 0))
	if bot_id == 0 and slot >= 0:
		bot_id = -slot - 1
	if slot < 0 and bot_id < 0:
		# slot 0 is omitted by JSON omitempty; the negative bot id still
		# names the slot unambiguously.
		slot = -bot_id - 1
	if player_id <= 0 or player_id == local_peer_id:
		return
	var info := _make_remote_info(message)
	info["class_source"] = "roster" if bool(info.get("class_known", false)) else ""
	info["has_state"] = true
	info["position"] = Vector3(
		float(message.get("x", 0.0)),
		float(message.get("y", 0.76)),
		float(message.get("z", 0.0))
	)
	info["rotation"] = float(message.get("rotation", 0.0))
	remote_players[player_id] = info
	# The bot is gone from the server's roster: drop its synced identity too,
	# so a scene that is still opening never spawns both the puppet and the
	# human in one slot.
	if bot_id != 0:
		remote_players.erase(bot_id)
	# Swap the bot row in the frozen roster for the human row, so scoring,
	# adoption and the bot heartbeat never see the taken-over bot again.
	for index in range(match_players.size()):
		var entry: Variant = match_players[index]
		if not entry is Dictionary:
			continue
		if int(entry.get("slot", -1)) != slot and int(entry.get("id", 0)) != bot_id:
			continue
		match_players[index] = {
			"id": player_id,
			"bot": false,
			"name": String(message.get("name", "")),
			"class": int(message.get("class", 0)),
			"team": int(message.get("team", 0)),
			"slot": slot,
			"max_hp": float(message.get("max_hp", 0.0)),
			"hp": float(message.get("hp", 0.0)),
			"attack_damage": float(message.get("attack_damage", 0.0)),
			"skin_id": int(info.get("skin_id", 0)),
			"dark_skin_id": int(info.get("dark_skin_id", 0)),
			"weapon_id": int(info.get("weapon_id", 0)),
			"shield_id": int(info.get("shield_id", 0)),
		}
		break
	print("[NET] player_takeover id=%d slot=%d bot=%d" % [player_id, slot, bot_id])
	player_takeover_received.emit(player_id, bot_id, info)


func _slot_for_player(player_id: int) -> int:
	for entry in match_players:
		if entry is Dictionary and int(entry.get("id", 0)) == player_id:
			return int(entry.get("slot", -1))
	return -1


## Снимок текущего матча — то, что нужно серверу, чтобы узнать свой слот после
## разрыва. Обновляется на match_start и room_joined (team/class могут меняться).
func _remember_resume_context() -> void:
	if room_id <= 0:
		return
	_resume_info = {
		"room_id": room_id,
		"peer_id": local_peer_id,
		"team": assigned_team,
		"class": local_class,
		"player_id": _pending_player_id,
		"name": _pending_name,
	}


## Сервер подтвердил возврат в бой (`resume_ok` / `resumed` / `match_resume`).
## Поля персонажа могут лежать и в корне, и в подобъекте `player`.
func _handle_resume_ok(message: Dictionary) -> void:
	var payload := message.duplicate(true)
	var nested: Variant = payload.get("player", null)
	if nested is Dictionary:
		for key in (nested as Dictionary).keys():
			if not payload.has(key):
				payload[key] = (nested as Dictionary)[key]
	_finish_resume(payload, "resume_ok")


func _finish_resume(payload: Dictionary, source: String) -> void:
	_resume_pending = false
	_resume_deadline_msec = 0
	_reconnect_active = false
	_reconnect_attempt = 0
	_connection_expected = true
	_match_live = true
	room_id = int(payload.get("room_id", room_id))
	if int(payload.get("peer_id", 0)) > 0:
		local_peer_id = int(payload.get("peer_id", local_peer_id))
	host_id = int(payload.get("host_id", host_id))
	if payload.has("team"):
		assigned_team = clampi(int(payload.get("team", assigned_team)), 0, 1)
	if payload.has("class"):
		local_class = clampi(int(payload.get("class", local_class)), 0, 2)
	is_host = host_id == local_peer_id and local_peer_id > 0
	_resume_info = {
		"room_id": room_id,
		"peer_id": local_peer_id,
		"team": assigned_team,
		"class": local_class,
		"player_id": _pending_player_id,
		"name": _pending_name,
	}
	print("[NET] resumed room=%d peer=%d via=%s" % [room_id, local_peer_id, source])
	match_resumed.emit(payload)


func _handle_resume_failed(reason: String) -> void:
	if not _resume_pending and not has_resume_slot():
		return
	print("[NET] resume failed reason=%s" % reason)
	_resume_pending = false
	_resume_deadline_msec = 0
	_reconnect_active = false
	_reconnect_attempt = 0
	_match_live = false
	_resume_info.clear()
	match_resume_failed.emit(reason)


func _handle_bot_states(message: Dictionary) -> void:
	var bots: Variant = message.get("bots", [])
	if not bots is Array:
		return
	for entry in bots:
		if not entry is Dictionary:
			continue
		if is_host:
			# The host owns movement/AI but not HP. Apply the server's HP to
			# its local bots without creating remote copies. A snapshot made
			# before a confirmed hit must not heal or resurrect the local bot.
			var bot_id := int(entry.get("id", 0))
			var tick := int(entry.get("tick", 0))
			if not _tick_is_fresh(int(_bot_hp_ticks.get(bot_id, 0)), tick):
				continue
			_bot_hp_ticks[bot_id] = maxi(int(_bot_hp_ticks.get(bot_id, 0)), tick)
			bot_state_updated.emit(bot_id, entry)
		else:
			_apply_bot_snapshot(entry)


func _handle_bot_roster(message: Dictionary) -> void:
	var bots: Variant = message.get("bots", [])
	if not bots is Array:
		return
	var roster_started := Time.get_ticks_usec()
	if not is_host:
		for entry in bots:
			if entry is Dictionary:
				_apply_bot_snapshot(entry)
	# The new host turns these into local bots; game.gd spreads that over frames
	# (one hero per 8 ms of work), so the emit itself must stay cheap.
	bot_roster_received.emit(bots)
	_migrate_log("net.bot_roster n=%d host=%s" % [bots.size(), str(is_host)], roster_started)


## Migration timings for the field log. Host change is rare, so these lines are
## always printed: next time a player reports a freeze, the log shows which
## phase cost the frame.
func _migrate_log(step: String, started_usec: int) -> void:
	print("[MIGRATE] step=%s ms=%.1f" % [step, float(Time.get_ticks_usec() - started_usec) / 1000.0])


func _apply_bot_snapshot(entry: Dictionary) -> void:
	var bot_id := int(entry.get("id", 0))
	if bot_id >= 0:
		return
	var info: Dictionary = remote_players.get(bot_id, _make_remote_info(entry))
	info["bot"] = true
	_apply_identity_fields(info, entry, true)
	if bool(info.get("class_known", false)):
		info["class_source"] = "roster"
	info["position"] = Vector3(
		float(entry.get("x", 0.0)),
		float(entry.get("y", 0.0)),
		float(entry.get("z", 0.0))
	)
	info["rotation"] = float(entry.get("rotation", 0.0))
	info["has_state"] = true
	var tick := int(entry.get("tick", 0))
	var fresh := _tick_is_fresh(int(info.get("hp_tick", 0)), tick)
	var now_alive := bool(entry.get("alive", true))
	if tick <= 0 and now_alive != bool(info.get("alive", true)):
		# Server without HP revisions: don't let one stale snapshot resurrect
		# or kill the bot.
		if not _legacy_alive_flip(info, now_alive):
			now_alive = bool(info.get("alive", true))
	if fresh:
		if tick > 0:
			info["hp_tick"] = maxi(int(info.get("hp_tick", 0)), tick)
		info["alive"] = now_alive
		info["max_hp"] = maxf(float(entry.get("max_hp", 0.0)), 0.0)
		info["hp"] = maxf(float(entry.get("hp", 0.0)), 0.0)
		info["attack_damage"] = maxf(float(entry.get("attack_damage", 0.0)), 0.0)
	else:
		# Position/animation are still useful; HP and alive are not, a newer
		# confirmed hit already owns them.
		entry = entry.duplicate(true)
		entry["alive"] = bool(info.get("alive", true))
		entry["max_hp"] = float(info.get("max_hp", 0.0))
		entry["hp"] = float(info.get("hp", 0.0))
	info["animation"] = String(entry.get("animation", ""))
	info["buff"] = maxf(float(entry.get("buff", 0.0)), 0.0)
	info["crit"] = maxf(float(entry.get("crit_buff", 0.0)), 0.0)
	var is_new := not remote_players.has(bot_id)
	remote_players[bot_id] = info
	if is_new:
		remote_player_joined.emit(bot_id, info)
	bot_state_updated.emit(bot_id, info.duplicate(true))


func _handle_attack(message: Dictionary) -> void:
	var source_id := int(message.get("source_id", message.get("id", 0)))
	if source_id <= 0 or source_id == local_peer_id:
		return
	last_attack_position = Vector3(
		float(message.get("x", 0.0)),
		float(message.get("y", 0.0)),
		float(message.get("z", 0.0))
	)
	last_attack_rotation = float(message.get("rotation", 0.0))
	last_attack_msec = Time.get_ticks_msec()
	last_attack_source_id = source_id
	remote_attack_received.emit(
		source_id,
		String(message.get("attack_type", "auto")),
		int(message.get("target_id", 0))
	)


func _handle_damage(message: Dictionary) -> void:
	var source_id := int(message.get("source_id", message.get("id", 0)))
	var target_id := int(message.get("target_id", 0))
	var amount := float(message.get("amount", 0.0))
	if target_id == 0 or amount <= 0.0:
		return
	var tick := int(message.get("tick", 0))
	if target_id == local_peer_id:
		if not _tick_is_fresh(local_hp_tick, tick):
			# A newer state/sync already contains this hit.
			return
		local_hp_tick = maxi(local_hp_tick, tick)
	elif remote_players.has(target_id):
		var info: Dictionary = remote_players[target_id]
		if not _tick_is_fresh(int(info.get("hp_tick", 0)), tick):
			return
		info["hp_tick"] = maxi(int(info.get("hp_tick", 0)), tick)
		info["hp"] = maxf(0.0, float(info.get("hp", 0.0)) - amount)
		if float(info["hp"]) <= 0.0 and bool(info.get("bot", false)):
			# The confirmed hit is lethal for a remote bot: stop a stale
			# snapshot from feeding the old alive=true back. Humans get their
			# death from the death packet / the next state.
			info["alive"] = false
			info["death_msec"] = Time.get_ticks_msec()
	elif target_id < 0:
		if not _tick_is_fresh(int(_bot_hp_ticks.get(target_id, 0)), tick):
			return
		_bot_hp_ticks[target_id] = maxi(int(_bot_hp_ticks.get(target_id, 0)), tick)
	remote_damage_received.emit(source_id, target_id, amount, String(message.get("skill", "auto")), bool(message.get("crit", false)), float(message.get("stun", 0.0)))


func _handle_heal(message: Dictionary) -> void:
	var source_id := int(message.get("source_id", message.get("id", 0)))
	var target_id := int(message.get("target_id", 0))
	var amount := float(message.get("amount", 0.0))
	if target_id == 0 or amount <= 0.0:
		return
	var tick := int(message.get("tick", 0))
	if target_id == local_peer_id:
		if not _tick_is_fresh(local_hp_tick, tick):
			return
		local_hp_tick = maxi(local_hp_tick, tick)
	elif remote_players.has(target_id):
		var info: Dictionary = remote_players[target_id]
		if not _tick_is_fresh(int(info.get("hp_tick", 0)), tick):
			return
		info["hp_tick"] = maxi(int(info.get("hp_tick", 0)), tick)
		info["hp"] = float(info.get("hp", 0.0)) + amount
	elif target_id < 0:
		if not _tick_is_fresh(int(_bot_hp_ticks.get(target_id, 0)), tick):
			return
		_bot_hp_ticks[target_id] = maxi(int(_bot_hp_ticks.get(target_id, 0)), tick)
	remote_heal_received.emit(source_id, target_id, amount)


func _handle_blessing(message: Dictionary) -> void:
	var source_id := int(message.get("source_id", message.get("id", 0)))
	var duration := float(message.get("duration", 0.0))
	if duration <= 0.0:
		return
	remote_blessing_received.emit(
		source_id,
		clampi(int(message.get("team", 0)), 0, 1),
		duration
	)


func _handle_stats(message: Dictionary) -> void:
	var player_id := int(message.get("id", 0))
	if player_id <= 0 or player_id == local_peer_id:
		return
	var tick := int(message.get("tick", 0))
	if not remote_players.has(player_id):
		# A relayed stats packet has no name and always marshals class:0/team:0
		# (wsOutgoing writes the zero values). It is not an identity source: the
		# 12 Hz state packet, which does carry the class, creates the body.
		# Creating one here is how a mage used to appear as a warrior.
		print("[NET] remote class missing peer=%d (stats packet before identity)" % player_id)
		return
	var info: Dictionary = remote_players[player_id]
	if not _tick_is_fresh(int(info.get("hp_tick", 0)), tick):
		return
	info["hp_tick"] = maxi(int(info.get("hp_tick", 0)), tick)
	info["max_hp"] = maxf(float(message.get("max_hp", 0.0)), 0.0)
	info["hp"] = maxf(float(message.get("hp", 0.0)), 0.0)
	info["attack_damage"] = maxf(float(message.get("attack_damage", 0.0)), 0.0)
	# A stats packet now repeats the cosmetics, so a client that missed or
	# dropped the roster still learns the skin/gear without waiting for a
	# rebuild trigger. Name/class stay owned by the roster (trust_class false).
	var identity_changed := _apply_identity_fields(info, message, false)
	remote_stats_updated.emit(
		player_id,
		float(info["max_hp"]),
		float(info["hp"]),
		float(info["attack_damage"])
	)
	if identity_changed:
		remote_player_joined.emit(player_id, info)


func _handle_death(message: Dictionary) -> void:
	var player_id := int(message.get("id", message.get("player_id", 0)))
	if player_id == 0:
		return
	var tick := int(message.get("tick", 0))
	if player_id == local_peer_id:
		if not _tick_accepts_event(local_hp_tick, tick):
			return
		local_hp_tick = maxi(local_hp_tick, tick)
	elif remote_players.has(player_id):
		var info: Dictionary = remote_players[player_id]
		if not _tick_accepts_event(int(info.get("hp_tick", 0)), tick):
			return
		info["hp_tick"] = maxi(int(info.get("hp_tick", 0)), tick)
		info["alive"] = false
		info["hp"] = 0.0
		info["death_msec"] = Time.get_ticks_msec()
		info["alive_pending"] = -1
		info["alive_pending_count"] = 0
	elif player_id < 0:
		if not _tick_accepts_event(int(_bot_hp_ticks.get(player_id, 0)), tick):
			return
		_bot_hp_ticks[player_id] = maxi(int(_bot_hp_ticks.get(player_id, 0)), tick)
	remote_death_received.emit(player_id, int(message.get("source_id", 0)))


func _handle_respawn(message: Dictionary) -> void:
	var player_id := int(message.get("id", message.get("player_id", 0)))
	if player_id <= 0 or player_id == local_peer_id:
		return
	var position := Vector3(
		float(message.get("x", 0.0)),
		float(message.get("y", 0.0)),
		float(message.get("z", 0.0))
	)
	var rotation_y := float(message.get("rotation", 0.0))
	var tick := int(message.get("tick", 0))
	if remote_players.has(player_id):
		var info: Dictionary = remote_players[player_id]
		if not _tick_is_fresh(int(info.get("hp_tick", 0)), tick):
			return
		info["hp_tick"] = maxi(int(info.get("hp_tick", 0)), tick)
		info["alive"] = true
		info["hp"] = float(info.get("max_hp", 0.0))
		info["position"] = position
		info["rotation"] = rotation_y
		info["has_state"] = true
		info["respawn_msec"] = Time.get_ticks_msec()
		info["alive_pending"] = -1
		info["alive_pending_count"] = 0
	remote_respawn_received.emit(player_id, position, rotation_y)


func _handle_player_left(message: Dictionary) -> void:
	var player_id := int(message.get("id", 0))
	if player_id <= 0:
		return
	remote_players.erase(player_id)
	remote_player_left.emit(player_id)


func _exit_tree() -> void:
	if socket != null:
		socket.close()
		socket = null
