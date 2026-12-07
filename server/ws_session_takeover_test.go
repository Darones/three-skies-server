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

// The join rejection stays for a room that never went live: there is no fight
// to continue, and a duplicate in the waiting/loading lobby is still refused.
func TestSecondJoinInWaitingRoomIsStillRejected(t *testing.T) {
	hub := newWebSocketHub(nil)
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	first := dialTestClient(t, server.URL)
	_ = readUntilType(t, first, "welcome")
	writeJoin(t, first, map[string]any{
		"type": "join", "name": "First", "class": 0, "class_name": "warrior", "player_id": 777,
	})
	firstJoined := readUntilType(t, first, "room_joined")

	second := dialTestClient(t, server.URL)
	_ = readUntilType(t, second, "welcome")
	writeJoin(t, second, map[string]any{
		"type": "join", "name": "Second", "class": 1, "class_name": "mage", "player_id": 777,
	})
	rejected := readNextMessage(t, second, 3*time.Second)
	if rejected.Type != "error" || rejected.Error != alreadyInMatchError {
		t.Fatalf("second join into a waiting room was not rejected: %+v", rejected)
	}
	if rejected.RoomID != firstJoined.RoomID {
		t.Fatalf("rejection named room %d, want %d", rejected.RoomID, firstJoined.RoomID)
	}
	if _, _, slots, _, humans, _ := liveSlotState(t, hub, firstJoined.RoomID, 777); slots != 1 || humans != 1 {
		t.Fatalf("rejected join changed the waiting room: slots=%d humans=%d", slots, humans)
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
