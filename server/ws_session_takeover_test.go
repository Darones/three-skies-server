package main

import (
	"bytes"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/gorilla/websocket"
)

// --- session takeover on an ordinary join ----------------------------------

// waitSocketClosed fails when the server keeps the socket open. A kicked
// client must not stay connected "just in case": its packets are refused.
func waitSocketClosed(t *testing.T, conn *websocket.Conn) {
	t.Helper()
	_ = conn.SetReadDeadline(time.Now().Add(3 * time.Second))
	var lastErr error
	for {
		var message wsOutgoing
		lastErr = conn.ReadJSON(&message)
		if lastErr != nil {
			break
		}
	}
	if netErr, ok := lastErr.(net.Error); ok && netErr.Timeout() {
		t.Fatal("the taken-over socket is still alive")
	}
}

// liveSlotState reads the one slot the account holds and the bot count under
// the hub lock.
func liveSlotState(t *testing.T, hub *wsHub, roomID, playerID int64) (socketID int64, hostID int64, slots, bots, humans, ghosts int) {
	t.Helper()
	hub.mu.Lock()
	defer hub.mu.Unlock()
	room := hub.rooms[roomID]
	if room == nil {
		t.Fatalf("room %d disappeared", roomID)
	}
	for slot := 0; slot < roomSlots; slot++ {
		player := room.players[slot]
		if player != nil && player.playerID == playerID {
			slots++
			socketID = player.id
		}
		if room.bots[slot] != nil {
			bots++
		}
	}
	for slot := 0; slot < roomSlots; slot++ {
		if room.players[slot] != nil {
			humans++
		}
	}
	ghosts = len(room.ghosts)
	return socketID, room.hostID, slots, bots, humans, ghosts
}

// The production report: a player minimises the game on one device and opens
// the same account on another. The old socket is still alive server-side, so a
// normal join used to be rejected with already_in_match. It must now take the
// same slot over: the new socket resumes the live state, the old one is told
// why it was kicked, and the match continues with one account, one slot, one
// host and the same bots.
func TestNormalJoinTakesOverLiveSession(t *testing.T) {
	var logBuf bytes.Buffer
	setLogOutput(t, &logBuf)

	hub := newWebSocketHub(nil)
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	old := dialTestClient(t, server.URL)
	_ = readUntilType(t, old, "welcome")
	joined := startLiveSoloRoom(t, hub, old, 9911, "")

	// Give the session a state the takeover has to carry over.
	hub.mu.Lock()
	room := hub.rooms[joined.RoomID]
	owner := room.players[0]
	owner.hp = 321
	owner.maxHP = 900
	owner.x, owner.z = 7.5, -12.25
	oldSocketID := owner.id
	oldHostID := room.hostID
	hub.mu.Unlock()
	if oldHostID != oldSocketID {
		t.Fatalf("solo live room host=%d, want the first socket %d", oldHostID, oldSocketID)
	}

	// A fresh page, same account, no resume context (a new device has none).
	second := dialTestClient(t, server.URL)
	_ = readUntilType(t, second, "welcome")
	writeJoin(t, second, map[string]any{
		"type": "join", "name": "Second", "class": 1, "class_name": "mage", "player_id": 9911,
	})

	start := readUntilType(t, second, "match_start")
	if !start.Resumed || start.RoomID != joined.RoomID {
		t.Fatalf("takeover did not resume the live match: %+v", start)
	}
	if start.HP != 321 || start.MaxHP != 900 {
		t.Fatalf("takeover lost the player state: hp=%.0f/%.0f", start.HP, start.MaxHP)
	}
	if len(start.MatchPlayers) != roomSlots {
		t.Fatalf("takeover roster has %d entries, want %d", len(start.MatchPlayers), roomSlots)
	}

	takeover := readUntilType(t, second, "match_takeover")
	if takeover.RoomID != joined.RoomID || takeover.HP != 321 || takeover.MaxHP != 900 {
		t.Fatalf("match_takeover does not carry the live state: %+v", takeover)
	}
	if takeover.StartAtMS <= takeover.ServerNowMS {
		t.Fatalf("match_takeover has no countdown: start_at=%d now=%d", takeover.StartAtMS, takeover.ServerNowMS)
	}
	if len(takeover.MatchPlayers) != roomSlots {
		t.Fatalf("match_takeover roster has %d entries, want %d", len(takeover.MatchPlayers), roomSlots)
	}

	kicked := readUntilType(t, old, "session_taken_over")
	if kicked.RoomID != joined.RoomID {
		t.Fatalf("session_taken_over named room %d, want %d", kicked.RoomID, joined.RoomID)
	}
	waitSocketClosed(t, old)

	socketID, hostID, slots, bots, humans, ghosts := liveSlotState(t, hub, joined.RoomID, 9911)
	if slots != 1 || humans != 1 || ghosts != 0 {
		t.Fatalf("takeover left the room wrong: slots=%d humans=%d ghosts=%d", slots, humans, ghosts)
	}
	if bots != roomSlots-1 {
		t.Fatalf("takeover changed the bot count: %d, want %d", bots, roomSlots-1)
	}
	if hostID != socketID || socketID == oldSocketID {
		t.Fatalf("host did not move to the new socket: host=%d new=%d old=%d", hostID, socketID, oldSocketID)
	}

	logs := logBuf.String()
	if got := strings.Count(logs, "[WS] takeover "); got != 1 {
		t.Fatalf("log has %d takeover lines, want 1:\n%s", got, logs)
	}
	// The takeover must continue the running match, not start a second one.
	if got := strings.Count(logs, "[WS] begin "); got != 1 {
		t.Fatalf("takeover started %d matches, want the one original begin:\n%s", got, logs)
	}
	for _, forbidden := range []string{"already_in_match", "invalid_source"} {
		if strings.Contains(logs, forbidden) {
			t.Fatalf("takeover log contains %q:\n%s", forbidden, logs)
		}
	}
}

// Three swaps in a row, the device ping-pong from the report: A -> B -> A -> B.
// Every cycle must resume the same slot with the player's HP, keep exactly one
// host and the same five bots, and log exactly one takeover. A duplicated bot
// or a second match would show up as another "[WS] begin" or a growing roster.
func TestSessionTakeoverSurvivesThreeDeviceSwaps(t *testing.T) {
	var logBuf bytes.Buffer
	setLogOutput(t, &logBuf)

	hub := newWebSocketHub(nil)
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	conn := dialTestClient(t, server.URL)
	_ = readUntilType(t, conn, "welcome")
	joined := startLiveSoloRoom(t, hub, conn, 9922, "")

	hub.mu.Lock()
	room := hub.rooms[joined.RoomID]
	room.players[0].hp = 777
	room.players[0].maxHP = 1000
	hub.mu.Unlock()

	for cycle := 1; cycle <= 3; cycle++ {
		next := dialTestClient(t, server.URL)
		_ = readUntilType(t, next, "welcome")
		writeJoin(t, next, map[string]any{
			"type": "join", "name": "Swap", "class": 0, "class_name": "warrior", "player_id": 9922,
		})
		start := readUntilType(t, next, "match_start")
		if !start.Resumed || start.RoomID != joined.RoomID || start.HP != 777 {
			t.Fatalf("cycle %d: takeover did not resume the same match/state: %+v", cycle, start)
		}
		takeover := readUntilType(t, next, "match_takeover")
		if takeover.RoomID != joined.RoomID || takeover.MatchTimeLeftMS <= 0 {
			t.Fatalf("cycle %d: match_takeover is not a live entry: %+v", cycle, takeover)
		}
		kicked := readUntilType(t, conn, "session_taken_over")
		if kicked.RoomID != joined.RoomID {
			t.Fatalf("cycle %d: session_taken_over room=%d want %d", cycle, kicked.RoomID, joined.RoomID)
		}
		waitSocketClosed(t, conn)

		socketID, hostID, slots, bots, humans, ghosts := liveSlotState(t, hub, joined.RoomID, 9922)
		if slots != 1 || humans != 1 || ghosts != 0 {
			t.Fatalf("cycle %d: slots=%d humans=%d ghosts=%d", cycle, slots, humans, ghosts)
		}
		if bots != roomSlots-1 {
			t.Fatalf("cycle %d: bot count changed to %d", cycle, bots)
		}
		if hostID != socketID {
			t.Fatalf("cycle %d: host=%d, current device=%d", cycle, hostID, socketID)
		}
		conn = next
	}
	// The last device is the one still seated at the end of the ping-pong.
	hub.mu.Lock()
	lastSeated := room.players[0]
	hub.mu.Unlock()
	if lastSeated == nil {
		t.Fatal("the last swap left no seated player")
	}

	logs := logBuf.String()
	if got := strings.Count(logs, "[WS] takeover "); got != 3 {
		t.Fatalf("log has %d takeover lines, want 3:\n%s", got, logs)
	}
	if got := strings.Count(logs, "[WS] begin "); got != 1 {
		t.Fatalf("device swaps started %d matches, want 1:\n%s", got, logs)
	}
	for _, forbidden := range []string{"invalid_source", "already_in_match"} {
		if strings.Contains(logs, forbidden) {
			t.Fatalf("swap log contains %q:\n%s", forbidden, logs)
		}
	}
}

// The taken-over socket was the host. The role must not stay on the dead
// socket: it moves to the other live human, who gets host_changed, and the new
// socket joins as a guest. The old host is informed and cut off.
func TestSessionTakeoverMovesHostToAnotherHuman(t *testing.T) {
	hub := newWebSocketHub(nil)
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	host := dialTestClient(t, server.URL)
	guest := dialTestClient(t, server.URL)
	_ = readUntilType(t, host, "welcome")
	_ = readUntilType(t, guest, "welcome")
	hostJoined, guestJoined := joinPair(t, host, guest, 1201, 1202)
	hub.startRoom(hostJoined.RoomID)
	_ = readUntilType(t, host, "match_start")
	_ = readUntilType(t, guest, "match_start")
	readySockets(t, host, guest)

	second := dialTestClient(t, server.URL)
	_ = readUntilType(t, second, "welcome")
	writeJoin(t, second, map[string]any{
		"type": "join", "name": "Second", "class": 0, "class_name": "warrior", "player_id": 1201,
	})
	start := readUntilType(t, second, "match_start")
	if !start.Resumed || start.RoomID != hostJoined.RoomID {
		t.Fatalf("takeover did not resume the live match: %+v", start)
	}
	if start.HostID != guestJoined.ID {
		t.Fatalf("resumed client sees host=%d, want the guest %d", start.HostID, guestJoined.ID)
	}
	takeover := readUntilType(t, second, "match_takeover")
	if takeover.HostID != guestJoined.ID {
		t.Fatalf("match_takeover host=%d, want the guest %d", takeover.HostID, guestJoined.ID)
	}
	if kicked := readUntilType(t, host, "session_taken_over"); kicked.RoomID != hostJoined.RoomID {
		t.Fatalf("old host was not told about the takeover: %+v", kicked)
	}
	changed := readUntilType(t, guest, "host_changed")
	if changed.ID != guestJoined.ID || changed.HostID != guestJoined.ID {
		t.Fatalf("host role did not move to the guest: %+v", changed)
	}
	waitSocketClosed(t, host)

	socketID, hostID, slots, bots, humans, ghosts := liveSlotState(t, hub, hostJoined.RoomID, 1201)
	if slots != 1 || humans != 2 || ghosts != 0 {
		t.Fatalf("takeover left the two-human room wrong: slots=%d humans=%d ghosts=%d", slots, humans, ghosts)
	}
	if bots != roomSlots-2 {
		t.Fatalf("two-human room has %d bots, want %d", bots, roomSlots-2)
	}
	if hostID != guestJoined.ID || socketID == 0 || socketID == guestJoined.ID {
		t.Fatalf("host=%d want guest=%d, new socket=%d", hostID, guestJoined.ID, socketID)
	}
}

// joinWaitingRoom joins one socket into ordinary matchmaking and returns the
// room_joined packet. The room stays in the waiting phase: no start_room and no
// client_ready here.
func joinWaitingRoom(t *testing.T, conn *websocket.Conn, playerID int64, name, className string) wsOutgoing {
	t.Helper()
	class := 0
	switch className {
	case "mage":
		class = 1
	case "fairy":
		class = 2
	}
	writeJoin(t, conn, map[string]any{
		"type": "join", "name": name, "class": class, "class_name": className, "player_id": playerID,
	})
	return readUntilType(t, conn, "room_joined")
}

// The moderation report for a lobby: the account was left in a waiting room by
// the device that went to the background, and the second device pressed Play.
// A waiting room has no fight to continue, so last login wins there as well:
// the old socket is evicted and told why, the remaining lobby is rebalanced and
// the new socket joins the ordinary queue (here: the free seat of the same
// lobby). Nothing may answer the new device with already_in_match.
func TestSecondJoinTakesOverWaitingLobby(t *testing.T) {
	var logBuf bytes.Buffer
	setLogOutput(t, &logBuf)

	hub := newWebSocketHub(nil)
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	first := dialTestClient(t, server.URL)
	other := dialTestClient(t, server.URL)
	_ = readUntilType(t, first, "welcome")
	_ = readUntilType(t, other, "welcome")
	firstJoined := joinWaitingRoom(t, first, 3101, "First", "warrior")
	otherJoined := joinWaitingRoom(t, other, 3102, "Other", "mage")
	if otherJoined.RoomID != firstJoined.RoomID {
		t.Fatalf("setup: accounts split across rooms %d and %d", firstJoined.RoomID, otherJoined.RoomID)
	}
	if firstJoined.HostID != firstJoined.ID {
		t.Fatalf("setup: the first join is not the host: %+v", firstJoined)
	}

	second := dialTestClient(t, server.URL)
	_ = readUntilType(t, second, "welcome")
	writeJoin(t, second, map[string]any{
		"type": "join", "name": "Second", "class": 2, "class_name": "fairy", "player_id": 3101,
	})
	// The first packet after the join must be room_joined: a duplicate in a
	// waiting room may never be answered with already_in_match.
	secondJoined := readNextMessage(t, second, 3*time.Second)
	if secondJoined.Type != "room_joined" {
		t.Fatalf("second device was not seated after the lobby takeover: %+v", secondJoined)
	}
	if secondJoined.RoomID != firstJoined.RoomID {
		t.Fatalf("new socket did not take the free seat of the evicted lobby: room=%d want %d",
			secondJoined.RoomID, firstJoined.RoomID)
	}

	kicked := readUntilType(t, first, "session_taken_over")
	if kicked.RoomID != firstJoined.RoomID || kicked.Reason != "another_device" {
		t.Fatalf("old device was not told about the lobby takeover: %+v", kicked)
	}
	waitSocketClosed(t, first)

	// The other account keeps its seat: one slot for the taken-over account,
	// a balanced pair and no bot in the waiting room.
	hub.mu.Lock()
	room := hub.rooms[secondJoined.RoomID]
	if room == nil {
		hub.mu.Unlock()
		t.Fatal("lobby disappeared after the takeover")
	}
	slots := 0
	bots := 0
	for slot := 0; slot < roomSlots; slot++ {
		if player := room.players[slot]; player != nil && player.playerID == 3101 {
			slots++
		}
		if room.bots[slot] != nil {
			bots++
		}
	}
	humans := room.humanCount
	balanced := teamHumanCount(room, 0) == 1 && teamHumanCount(room, 1) == 1
	_, oldConnected := hub.clients[firstJoined.ID]
	hostID := room.hostID
	hub.mu.Unlock()
	if slots != 1 || humans != 2 {
		t.Fatalf("account 3101 holds %d slots in a %d-human lobby, want 1/2", slots, humans)
	}
	if bots != 0 {
		t.Fatalf("waiting lobby got %d bots after the takeover", bots)
	}
	if !balanced {
		t.Fatal("lobby teams were not rebalanced after the takeover")
	}
	if oldConnected {
		t.Fatal("the evicted socket is still in hub.clients")
	}
	if hostID != otherJoined.ID {
		t.Fatalf("host=%d did not move to the remaining account %d", hostID, otherJoined.ID)
	}

	// The remaining account sees the leave first and then a final roster that
	// includes the returning device.
	sawLeave := false
	sawReturn := false
	_ = other.SetReadDeadline(time.Now().Add(3 * time.Second))
	for !sawReturn {
		var message wsOutgoing
		if err := other.ReadJSON(&message); err != nil {
			t.Fatalf("remaining lobby did not get its roster: %v", err)
		}
		switch message.Type {
		case "player_left":
			if message.ID == firstJoined.ID {
				sawLeave = true
			}
		case "lobby_state":
			sawReturn = sawLeave && len(message.MatchPlayers) == 2
		}
	}

	logs := logBuf.String()
	if got := strings.Count(logs, "[WS] lobby takeover "); got != 1 {
		t.Fatalf("log has %d lobby takeover lines, want 1:\n%s", got, logs)
	}
	if strings.Contains(logs, "already_in_match") {
		t.Fatalf("a waiting lobby takeover logged already_in_match:\n%s", logs)
	}
}

// The same moderation report one step later: the old device is already on the
// loading card (one human + bots) when the new device presses Play. A loading
// seat is still not a fight, so the old occupant is removed, the now empty
// loading room is closed together with its timer, and the new socket starts a
// fresh search. Nothing may answer already_in_match.
func TestSecondJoinTakesOverLoadingRoom(t *testing.T) {
	var logBuf bytes.Buffer
	setLogOutput(t, &logBuf)

	hub := newWebSocketHub(nil)
	// The room must stay in the loading phase for the whole test.
	hub.loadingTimeout = time.Minute
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	old := dialTestClient(t, server.URL)
	_ = readUntilType(t, old, "welcome")
	writeJoin(t, old, map[string]any{
		"type": "join", "name": "Old", "class": 0, "class_name": "warrior", "player_id": 4101,
	})
	joined := readUntilType(t, old, "room_joined")
	hub.startRoom(joined.RoomID)
	_ = readUntilType(t, old, "match_start")
	_ = readUntilType(t, old, "match_loading")

	hub.mu.Lock()
	room := hub.rooms[joined.RoomID]
	state := ""
	loadingTimer := false
	bots := 0
	if room != nil {
		state = room.state
		loadingTimer = room.loadingTimer != nil
		for slot := 0; slot < roomSlots; slot++ {
			if room.bots[slot] != nil {
				bots++
			}
		}
	}
	hub.mu.Unlock()
	if state != "loading" || !loadingTimer || bots != roomSlots-1 {
		t.Fatalf("setup: want one human + %d bots while loading, got state=%q timer=%v bots=%d",
			roomSlots-1, state, loadingTimer, bots)
	}

	second := dialTestClient(t, server.URL)
	_ = readUntilType(t, second, "welcome")
	writeJoin(t, second, map[string]any{
		"type": "join", "name": "New", "class": 1, "class_name": "mage", "player_id": 4101,
	})
	secondJoined := readNextMessage(t, second, 3*time.Second)
	if secondJoined.Type != "room_joined" {
		t.Fatalf("the second device was not seated after the loading takeover: %+v", secondJoined)
	}
	if secondJoined.RoomID == joined.RoomID {
		t.Fatalf("the new socket was seated in the closed loading room %d", joined.RoomID)
	}
	kicked := readUntilType(t, old, "session_taken_over")
	if kicked.RoomID != joined.RoomID || kicked.Reason != "another_device" {
		t.Fatalf("old loading socket was not told about the takeover: %+v", kicked)
	}
	waitSocketClosed(t, old)

	hub.mu.Lock()
	oldRoomGone := hub.rooms[joined.RoomID] == nil
	newRoom := hub.rooms[secondJoined.RoomID]
	_, oldConnected := hub.clients[joined.ID]
	slots := 0
	if newRoom != nil {
		for slot := 0; slot < roomSlots; slot++ {
			if player := newRoom.players[slot]; player != nil && player.playerID == 4101 {
				slots++
			}
		}
	}
	newState := ""
	newHumans := 0
	if newRoom != nil {
		newState = newRoom.state
		newHumans = newRoom.humanCount
	}
	hub.mu.Unlock()
	if !oldRoomGone {
		t.Fatal("the emptied loading room survived the takeover")
	}
	if newState != "waiting" || newHumans != 1 {
		t.Fatalf("new socket is not alone in a fresh waiting room: state=%q humans=%d", newState, newHumans)
	}
	if slots != 1 {
		t.Fatalf("account 4101 holds %d slots after the loading takeover, want 1", slots)
	}
	if oldConnected {
		t.Fatal("the evicted loading socket is still in hub.clients")
	}

	logs := logBuf.String()
	if got := strings.Count(logs, "[WS] lobby takeover "); got != 1 {
		t.Fatalf("log has %d lobby takeover lines, want 1:\n%s", got, logs)
	}
	if strings.Contains(logs, "already_in_match") {
		t.Fatalf("a loading takeover logged already_in_match:\n%s", logs)
	}
}

// When the loading room still has a human besides the evicted one, the room
// must keep going: the departure leaves a bot in the old slot, and the
// remaining ready human starts the match instead of waiting out the loading
// timer. The new socket still gets a fresh search, not the old match.
func TestLoadingTakeoverStartsRoomForRemainingHuman(t *testing.T) {
	hub := newWebSocketHub(nil)
	// Only the ready set may start this room: the timer must not fire while
	// the test checks the departure path.
	hub.loadingTimeout = time.Minute
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	old := dialTestClient(t, server.URL)
	guest := dialTestClient(t, server.URL)
	_ = readUntilType(t, old, "welcome")
	_ = readUntilType(t, guest, "welcome")
	oldJoined := joinWaitingRoom(t, old, 4201, "Old", "warrior")
	guestJoined := joinWaitingRoom(t, guest, 4202, "Guest", "mage")
	if guestJoined.RoomID != oldJoined.RoomID {
		t.Fatalf("setup: accounts split across rooms %d and %d", oldJoined.RoomID, guestJoined.RoomID)
	}
	hub.startRoom(oldJoined.RoomID)
	_ = readUntilType(t, old, "match_start")
	_ = readUntilType(t, guest, "match_start")

	// The guest is ready, the old host is not: without the takeover the room
	// would wait for the loading timeout.
	if err := guest.WriteJSON(map[string]any{"type": "client_ready"}); err != nil {
		t.Fatalf("guest ready: %v", err)
	}
	waitRoomReady(t, hub, oldJoined.RoomID, 1)

	second := dialTestClient(t, server.URL)
	_ = readUntilType(t, second, "welcome")
	writeJoin(t, second, map[string]any{
		"type": "join", "name": "New", "class": 0, "class_name": "warrior", "player_id": 4201,
	})
	secondJoined := readNextMessage(t, second, 3*time.Second)
	if secondJoined.Type != "room_joined" {
		t.Fatalf("the second device was not seated after the loading takeover: %+v", secondJoined)
	}
	if secondJoined.RoomID == oldJoined.RoomID {
		t.Fatalf("the new socket was seated in the started match %d", oldJoined.RoomID)
	}
	if kicked := readUntilType(t, old, "session_taken_over"); kicked.RoomID != oldJoined.RoomID {
		t.Fatalf("old loading socket was not told about the takeover: %+v", kicked)
	}
	waitSocketClosed(t, old)

	// The remaining human gets the match_begin the departure made possible.
	begin := readUntilTypeWithin(t, guest, "match_begin", 3*time.Second)
	if begin.HostID != guestJoined.ID {
		t.Fatalf("the remaining human did not become host: %+v", begin)
	}
	waitRoomState(t, hub, oldJoined.RoomID, "live", 3*time.Second)

	hub.mu.Lock()
	room := hub.rooms[oldJoined.RoomID]
	oldSlotBot := false
	accountSlots := 0
	guestSeats := 0
	loadingTimer := true
	if room != nil {
		loadingTimer = room.loadingTimer != nil
		for slot := 0; slot < roomSlots; slot++ {
			if player := room.players[slot]; player != nil {
				if player.playerID == 4201 {
					accountSlots++
				}
				if player.id == guestJoined.ID {
					guestSeats++
				}
			}
		}
		oldSlotBot = room.players[oldJoined.Slot] == nil && room.bots[oldJoined.Slot] != nil
	}
	hub.mu.Unlock()
	if room == nil || accountSlots != 0 || guestSeats != 1 {
		t.Fatalf("loading takeover corrupted the roster: accountSlots=%d guestSeats=%d", accountSlots, guestSeats)
	}
	if loadingTimer {
		t.Fatal("the loading timer survived the started room")
	}
	if !oldSlotBot {
		t.Fatal("the evicted loading slot was not replaced by a bot")
	}
}
func TestLobbyJoinDoesNotTouchAnotherAccount(t *testing.T) {
	hub := newWebSocketHub(nil)
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	owner := dialTestClient(t, server.URL)
	guest := dialTestClient(t, server.URL)
	_ = readUntilType(t, owner, "welcome")
	_ = readUntilType(t, guest, "welcome")
	ownerJoined := joinWaitingRoom(t, owner, 5101, "Owner", "warrior")
	guestJoined := joinWaitingRoom(t, guest, 5102, "Guest", "mage")
	if guestJoined.RoomID != ownerJoined.RoomID {
		t.Fatalf("setup: different accounts did not share a lobby")
	}

	// Nothing the owner receives from the other account's join may be a kick
	// or a leave. After the drain the socket is expected to go quiet.
	_ = owner.SetReadDeadline(time.Now().Add(500 * time.Millisecond))
	for {
		var message wsOutgoing
		if err := owner.ReadJSON(&message); err != nil {
			break
		}
		if message.Type == "session_taken_over" {
			t.Fatalf("a different account kicked the owner: %+v", message)
		}
		if message.Type == "player_left" && message.ID == guestJoined.ID {
			t.Fatalf("a different account's join announced the owner as left: %+v", message)
		}
	}

	hub.mu.Lock()
	room := hub.rooms[ownerJoined.RoomID]
	ok := room != nil && room.humanCount == 2
	ownerSeats := 0
	if room != nil {
		for slot := 0; slot < roomSlots; slot++ {
			player := room.players[slot]
			if player == nil {
				continue
			}
			if player.playerID == 5101 && player.id == ownerJoined.ID {
				ownerSeats++
			}
		}
	}
	_, ownerConnected := hub.clients[ownerJoined.ID]
	hub.mu.Unlock()
	if !ok || ownerSeats != 1 || !ownerConnected {
		t.Fatalf("the owner's seat changed by another account's join: humans=%v ownerSeats=%d connected=%v",
			ok, ownerSeats, ownerConnected)
	}
}

// A takeover is only for the account's own verified socket. A second player_id
// with the wrong session token must stay rejected with invalid_session and must
// not touch the live seat; the right token is the only way to take it over.
func TestSessionTakeoverRequiresTheAccountToken(t *testing.T) {
	db, _ := openSessionTestDB(t, "token-777")
	hub := newWebSocketHub(db)
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	first := dialTestClient(t, server.URL)
	_ = readUntilType(t, first, "welcome")
	joined := startLiveSoloRoom(t, hub, first, 777, "token-777")

	intruder := dialTestClient(t, server.URL)
	_ = readUntilType(t, intruder, "welcome")
	writeJoin(t, intruder, map[string]any{
		"type": "join", "name": "Intruder", "class": 1, "class_name": "mage",
		"player_id": 777, "token": "not-the-token",
	})
	rejected := readNextMessage(t, intruder, 3*time.Second)
	if rejected.Type != "error" || rejected.Error != "invalid_session" {
		t.Fatalf("takeover with a foreign token was not rejected: %+v", rejected)
	}

	// The first socket must still own its seat, untouched by the attempt.
	if _, _, slots, _, humans, _ := liveSlotState(t, hub, joined.RoomID, 777); slots != 1 || humans != 1 {
		t.Fatalf("foreign takeover attempt changed the room: slots=%d humans=%d", slots, humans)
	}

	// The same account with the right token does take the seat over.
	right := dialTestClient(t, server.URL)
	_ = readUntilType(t, right, "welcome")
	writeJoin(t, right, map[string]any{
		"type": "join", "name": "Owner", "class": 0, "class_name": "warrior",
		"player_id": 777, "token": "token-777",
	})
	start := readUntilType(t, right, "match_start")
	if !start.Resumed || start.RoomID != joined.RoomID {
		t.Fatalf("legitimate takeover was rejected: %+v", start)
	}
	_ = readUntilType(t, first, "session_taken_over")
}
