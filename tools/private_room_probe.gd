extends Node

## Private room contract: the launch URL's ?room=&open= parameters become join
## fields and a small lobby line. Runs without a server; the wire behaviour is
## covered by server/ws_private_room_test.go.

var failures := 0
const LoadingScreenScript := preload("res://scripts/loading_screen.gd")


func _ready() -> void:
	_check(NetworkManager.sanitize_private_room_code("owner") == "owner", "plain code kept")
	_check(NetworkManager.sanitize_private_room_code("  OWNER  ") == "owner", "code lowercased and trimmed")
	_check(NetworkManager.sanitize_private_room_code("owner-2_test") == "owner-2_test", "dash and underscore allowed")
	_check(NetworkManager.sanitize_private_room_code("owner room") == "", "space rejected")
	_check(NetworkManager.sanitize_private_room_code("владелец") == "", "non-ascii rejected")
	_check(NetworkManager.sanitize_private_room_code("abcdefghijklmnopqrstuvwxyz0123456") == "", "33 chars rejected")
	_check(NetworkManager.sanitize_private_room_code("abcdefghijklmnopqrstuvwxyz01234") == "abcdefghijklmnopqrstuvwxyz01234", "32 chars accepted")

	NetworkManager.private_room_code = ""
	NetworkManager.private_room_open = false
	NetworkManager.call("_read_private_room_url", "?room=owner&open=1", "")
	_check(NetworkManager.private_room_code == "owner", "URL room parsed")
	_check(NetworkManager.private_room_open, "URL open parsed")
	NetworkManager.call("_read_private_room_url", "?ws=wss%3A%2F%2Fexample", "#room=hashkey")
	_check(NetworkManager.private_room_code == "hashkey", "hash room parsed")
	_check(not NetworkManager.private_room_open, "open off without open=1")
	NetworkManager.call("_read_private_room_url", "?room=bad%20code&open=1", "")
	_check(NetworkManager.private_room_code == "" and not NetworkManager.private_room_open, "invalid room dropped")

	# Join packet: with and without a key.
	NetworkManager.private_room_code = ""
	NetworkManager.private_room_open = false
	var plain: Dictionary = NetworkManager.call("_build_join_payload")
	_check(not plain.has("room"), "ordinary join has no room field")
	_check(not plain.has("open"), "ordinary join has no open field")

	NetworkManager.private_room_code = "owner"
	NetworkManager.private_room_open = true
	var private_payload: Dictionary = NetworkManager.call("_build_join_payload")
	_check(String(private_payload.get("room", "")) == "owner", "join carries room=owner")
	_check(bool(private_payload.get("open", false)), "join carries open=true")

	# Lobby indicator text is server-confirmed: the URL alone shows nothing.
	_check(LoadingScreenScript.private_room_status_text(false, "owner", true) == "", "unconfirmed room hides the line")
	NetworkManager.call("_apply_test_room", {})
	_check(not NetworkManager.test_room and NetworkManager.test_room_code == "", "empty lobby_state keeps the room unconfirmed")
	NetworkManager.call("_apply_test_room", {
		"test_room": true, "room_code": "owner", "open_room": true,
	})
	_check(NetworkManager.test_room, "server confirms the test room")
	_check(NetworkManager.test_room_code == "owner", "server confirms the room code")
	_check(NetworkManager.test_room_open, "server confirms the open room")
	_check(
		LoadingScreenScript.private_room_status_text(true, "owner", true) == 'Тестовая комната: owner · открыта',
		"open room line text"
	)
	_check(
		LoadingScreenScript.private_room_status_text(true, "owner", false) == 'Тестовая комната: owner',
		"private room line text"
	)
	NetworkManager.call("_apply_test_room", {"test_room": false})

	NetworkManager.private_room_code = ""
	NetworkManager.private_room_open = false
	if OS.get_cmdline_user_args().has("--ui"):
		await _check_ui()
	elif OS.get_cmdline_user_args().has("--live"):
		await _check_live()
	print("PRIVATE_ROOM_FAILURES=%d" % failures)
	get_tree().quit(1 if failures > 0 else 0)


## Visual check without a server: the confirmed test room must give the host a
## start button and the guest a "waiting for the host" line.
func _check_ui() -> void:
	get_tree().set_meta("network_play", false)
	get_tree().set_meta("tutorial_mode", false)
	get_tree().set_meta("warmup_pending", false)
	NetworkManager.test_room = true
	NetworkManager.test_room_code = "owner"
	NetworkManager.test_room_open = true
	NetworkManager.is_host = true
	var screen := (load("res://scenes/LoadingScreen.tscn") as PackedScene).instantiate()
	add_child(screen)
	for i in 6:
		await get_tree().process_frame
	var players := [
		{"id": 1, "name": "Host", "class": 0, "team": 0, "slot": 0},
		{"id": 2, "name": "Guest 1", "class": 1, "team": 1, "slot": 3},
		{"id": 3, "name": "Guest 2", "class": 2, "team": 0, "slot": 1},
	]
	screen.call("_on_lobby_state", players, 0)
	# The roster cards fade in over CARD_IN_SECONDS; let the pop finish before
	# the checks and the screenshot.
	for i in 20:
		await get_tree().process_frame
	var button := screen.get("start_button") as Button
	var line := screen.get("room_code_label") as Label
	var status := screen.get("search_label") as Label
	_check(button != null and button.visible, "host sees the start button")
	_check(button != null and button.text.contains("3/6"), "start button counts the room")
	_check(line != null and line.visible and line.text.contains("owner"), "confirmed room line is visible")
	_check(status != null and status.text.contains("3/6"), "host sees the room status")
	await _save_shot("private_room_host.png")

	NetworkManager.is_host = false
	screen.call("_on_lobby_state", players, 0)
	for i in 20:
		await get_tree().process_frame
	_check(button != null and not button.visible, "guest has no start button")
	_check(status != null and status.text.contains("Ожидание хоста"), "guest waits for the host")
	await _save_shot("private_room_guest.png")
	screen.queue_free()


## Optional real-server pass (local only):
##   $env:TEST_ROOM_CODES="owner"; go run .   (server on 127.0.0.1:8090)
##   godot_console --path . tools/PrivateRoomProbe.tscn -- --live
func _check_live() -> void:
	var env_url := OS.get_environment("THREE_SKIES_WS_URL").strip_edges()
	NetworkManager.ws_url = env_url if not env_url.is_empty() else "ws://127.0.0.1:8090/ws"
	NetworkManager.private_room_code = "owner"
	NetworkManager.private_room_open = true
	var error := NetworkManager.connect_to_server(0, 0, "Probe Host", 9001)
	_check(error == OK, "live connect started")
	var deadline := Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < deadline and not NetworkManager.test_room:
		await get_tree().process_frame
	_check(NetworkManager.test_room, "live server confirmed the test room")
	_check(NetworkManager.test_room_code == "owner", "live confirmed room code")
	_check(NetworkManager.test_room_open, "live confirmed open room")
	_check(NetworkManager.is_host, "live host role")
	print("LIVE_ROOM_STATE test=%s code=%s open=%s host=%s" % [
		str(NetworkManager.test_room), NetworkManager.test_room_code,
		str(NetworkManager.test_room_open), str(NetworkManager.is_host),
	])
	NetworkManager.disconnect_from_server(false)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _save_shot(file_name: String) -> void:
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://ui_shots"))
	var path := ProjectSettings.globalize_path("user://ui_shots/" + file_name)
	get_viewport().get_texture().get_image().save_png(path)
	print("PRIVATE_ROOM_SHOT=", path)
