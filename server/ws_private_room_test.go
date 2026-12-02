package main

import (
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

// joinRoom drives one real join and returns the room_joined packet plus every
// packet the join produced (room_joined and the lobby_state broadcast).
func joinRoom(t *testing.T, hub *wsHub, client *wsClient, playerID int64, name, code string, open bool, class int) (wsOutgoing, []wsOutgoing) {
	t.Helper()
	hub.joinMatchmaking(client, wsIncoming{
		PlayerID: playerID,
		Name:     name,
		Class:    class,
		Room:     code,
		Open:     open,
	})
	messages := collectMessages(t, client)
	joined := wsOutgoing{}
	found := false
	for _, message := range messages {
		if message.Type == "room_joined" {
			joined = message
			found = true
		}
	}
	if !found {
		t.Fatalf("join %s did not produce room_joined: %+v", name, messages)
	}
	return joined, messages
}

func lobbyCount(messages []wsOutgoing) int {
	count := -1
	for _, message := range messages {
		if message.Type == "lobby_state" {
			count = len(message.MatchPlayers)
		}
	}
	return count
}

// newTestRoomHub allows the test codes the room tests use. Production needs
// TEST_ROOM_CODES set by the operator; tests opt in the same way.
func newTestRoomHub(t *testing.T) *wsHub {
	t.Helper()
	t.Setenv("TEST_ROOM_CODES", "owner,alpha,beta")
	hub := newWebSocketHub(nil)
	// These tests exercise the waiting room, not the loading timeout; a long
	// timer keeps unrelated rooms from starting after the test is done.
	hub.loadingTimeout = time.Hour
	return hub
}

// Three profiles that open ?room=owner must share one room, and that room must
// stay invisible to every join without the key.
func TestPrivateRoomGroupsCodeClients(t *testing.T) {
	hub := newTestRoomHub(t)
	first := newTestClient(1, 0, 0, 0)
	second := newTestClient(2, 0, 0, 0)
	third := newTestClient(3, 0, 0, 0)

	firstJoined, _ := joinRoom(t, hub, first, 101, "Owner VK", "owner", false, 0)
	secondJoined, _ := joinRoom(t, hub, second, 102, "Owner Pikabu", "owner", false, 1)
	thirdJoined, thirdMessages := joinRoom(t, hub, third, 103, "Owner OK", "owner", false, 2)

	if secondJoined.RoomID != firstJoined.RoomID || thirdJoined.RoomID != firstJoined.RoomID {
		t.Fatalf("code clients split across rooms: %d %d %d",
			firstJoined.RoomID, secondJoined.RoomID, thirdJoined.RoomID)
	}
	room := hub.rooms[firstJoined.RoomID]
	if room == nil || room.code != "owner" {
		t.Fatalf("room is not the coded one: %+v", room)
	}
	if room.humanCount != 3 {
		t.Fatalf("private room should hold 3 players, got %d", room.humanCount)
	}
	if got := lobbyCount(thirdMessages); got != 3 {
		t.Fatalf("lobby_state should show 3 players, got %d", got)
	}

	// A join without a code goes to the ordinary queue, never into the coded
	// room, even though it still has free slots.
	stranger := newTestClient(4, 0, 0, 0)
	strangerJoined, _ := joinRoom(t, hub, stranger, 104, "Stranger", "", false, 0)
	if strangerJoined.RoomID == firstJoined.RoomID {
		t.Fatalf("code-less join leaked into the private room %d", strangerJoined.RoomID)
	}
	if other := hub.rooms[strangerJoined.RoomID]; other == nil || other.code != "" {
		t.Fatalf("ordinary join did not create a public room: %+v", other)
	}

	// Two different keys are two different rooms, isolated from each other.
	alpha := newTestClient(5, 0, 0, 0)
	beta := newTestClient(6, 0, 0, 0)
	alphaJoined, _ := joinRoom(t, hub, alpha, 105, "Alpha", "alpha", false, 0)
	betaJoined, _ := joinRoom(t, hub, beta, 106, "Beta", "beta", false, 0)
	if alphaJoined.RoomID == betaJoined.RoomID {
		t.Fatal("different codes landed in the same room")
	}
	if alphaJoined.RoomID == firstJoined.RoomID || betaJoined.RoomID == firstJoined.RoomID {
		t.Fatal("a different code joined the owner's room")
	}
}

// Starting a coded room keeps the normal bot fill: 3 humans + 3 bots.
func TestPrivateRoomStartsWithBots(t *testing.T) {
	hub := newTestRoomHub(t)
	clients := []*wsClient{
		newTestClient(1, 0, 0, 0),
		newTestClient(2, 0, 0, 0),
		newTestClient(3, 0, 0, 0),
	}
	var roomID int64
	for index, client := range clients {
		joined, _ := joinRoom(t, hub, client, int64(200+index), "Owner", "owner", false, index%3)
		roomID = joined.RoomID
	}

	hub.startRoom(roomID)
	start := readStartFromClient(t, clients[0])
	if start.RoomID != roomID {
		t.Fatalf("match_start room %d, want %d", start.RoomID, roomID)
	}
	readyDirectClients(t, hub, clients...)
	if len(start.MatchPlayers) != roomSlots {
		t.Fatalf("expected %d combatants, got %d", roomSlots, len(start.MatchPlayers))
	}
	humans, bots := 0, 0
	for _, player := range start.MatchPlayers {
		if player.Bot {
			bots++
		} else {
			humans++
		}
	}
	if humans != 3 || bots != 3 {
		t.Fatalf("expected 3 humans + 3 bots, got %d + %d", humans, bots)
	}
}

func readStartFromClient(t *testing.T, client *wsClient) wsOutgoing {
	t.Helper()
	for _, message := range collectMessages(t, client) {
		if message.Type == "match_start" {
			return message
		}
	}
	t.Fatal("no match_start for client")
	return wsOutgoing{}
}

// open=1 makes the coded room the first stop for joins without a code, and it
// stops taking them once the room is empty.
func TestOpenRoomTakesCodelessJoins(t *testing.T) {
	hub := newTestRoomHub(t)
	owner := newTestClient(1, 0, 0, 0)
	ownerJoined, _ := joinRoom(t, hub, owner, 301, "Owner", "owner", true, 0)
	room := hub.rooms[ownerJoined.RoomID]
	if room == nil || !room.open || hub.openRoomID != room.id {
		t.Fatalf("room was not opened: room=%+v hubOpen=%d", room, hub.openRoomID)
	}

	guestOne := newTestClient(2, 0, 0, 0)
	guestTwo := newTestClient(3, 0, 0, 0)
	firstGuest, _ := joinRoom(t, hub, guestOne, 302, "Guest 1", "", false, 1)
	secondGuest, secondGuestMessages := joinRoom(t, hub, guestTwo, 303, "Guest 2", "", false, 2)
	if firstGuest.RoomID != ownerJoined.RoomID || secondGuest.RoomID != ownerJoined.RoomID {
		t.Fatalf("code-less joins did not fill the open room: %d %d %d",
			ownerJoined.RoomID, firstGuest.RoomID, secondGuest.RoomID)
	}
	if got := lobbyCount(secondGuestMessages); got != 3 {
		t.Fatalf("open room should hold 3 players, got %d", got)
	}

	// Emptying the room clears the flag and deletes the room, so the next
	// code-less join is back in ordinary matchmaking.
	for _, client := range []*wsClient{owner, guestOne, guestTwo} {
		hub.detachClient(client)
	}
	if hub.openRoomID != 0 {
		t.Fatalf("open flag survived an empty room: %d", hub.openRoomID)
	}
	if hub.rooms[ownerJoined.RoomID] != nil {
		t.Fatalf("empty open room %d was not deleted", ownerJoined.RoomID)
	}
	late := newTestClient(4, 0, 0, 0)
	lateJoined, _ := joinRoom(t, hub, late, 304, "Late", "", false, 0)
	if lateJoined.RoomID == ownerJoined.RoomID {
		t.Fatal("code-less join returned to the closed room")
	}
	if lateRoom := hub.rooms[lateJoined.RoomID]; lateRoom == nil || lateRoom.open || lateRoom.code != "" {
		t.Fatalf("late join is not an ordinary room: %+v", lateRoom)
	}
}

// At most one room may be open, and open=1 without a code is ignored.
func TestOpenRoomIsSingleAndNeedsCode(t *testing.T) {
	hub := newTestRoomHub(t)
	first := newTestClient(1, 0, 0, 0)
	firstJoined, _ := joinRoom(t, hub, first, 401, "Owner A", "alpha", true, 0)
	oldRoom := hub.rooms[firstJoined.RoomID]

	second := newTestClient(2, 0, 0, 0)
	secondJoined, _ := joinRoom(t, hub, second, 402, "Owner B", "beta", true, 1)
	newRoom := hub.rooms[secondJoined.RoomID]
	if newRoom == nil || !newRoom.open {
		t.Fatalf("newest room was not opened: %+v", newRoom)
	}
	if oldRoom.open || hub.openRoomID != newRoom.id {
		t.Fatalf("two open rooms: old=%v hubOpen=%d", oldRoom.open, hub.openRoomID)
	}

	// open=1 alone must not mark a public room as open.
	loneHub := newWebSocketHub(nil)
	lone := newTestClient(3, 0, 0, 0)
	loneJoined, _ := joinRoom(t, loneHub, lone, 403, "Lone", "", true, 0)
	loneRoom := loneHub.rooms[loneJoined.RoomID]
	if loneRoom == nil || loneRoom.open || loneHub.openRoomID != 0 {
		t.Fatalf("open=1 without a code opened a public room: %+v", loneRoom)
	}

	// With an open room present, open=1 without a code still only fills that
	// room: the flag does not move.
	third := newTestClient(4, 0, 0, 0)
	thirdJoined, _ := joinRoom(t, hub, third, 404, "No Code", "", true, 2)
	if thirdJoined.RoomID != secondJoined.RoomID {
		t.Fatalf("code-less join left the open room: %d != %d", thirdJoined.RoomID, secondJoined.RoomID)
	}
	if hub.openRoomID != newRoom.id {
		t.Fatalf("open=1 without a code replaced the open room: %d", hub.openRoomID)
	}
}

// The 20-minute lifetime handler clears the flag; the next code-less join is
// ordinary matchmaking again. The timer itself is exercised through the same
// function the AfterFunc calls.
func TestOpenRoomExpires(t *testing.T) {
	hub := newTestRoomHub(t)
	owner := newTestClient(1, 0, 0, 0)
	joined, _ := joinRoom(t, hub, owner, 501, "Owner", "owner", true, 0)
	room := hub.rooms[joined.RoomID]
	if room == nil || !room.open {
		t.Fatal("room was not opened")
	}

	hub.expireOpenRoom(joined.RoomID)
	if room.open || hub.openRoomID != 0 {
		t.Fatalf("expiry did not close the room: open=%v hubOpen=%d", room.open, hub.openRoomID)
	}

	guest := newTestClient(2, 0, 0, 0)
	guestJoined, _ := joinRoom(t, hub, guest, 502, "Guest", "", false, 0)
	if guestJoined.RoomID == joined.RoomID {
		t.Fatal("code-less join entered the expired open room")
	}
}

// The same flow over real sockets: three profiles with ?room=owner land in one
// room, and a browser without the code stays out.
func TestWebSocketPrivateRoomByCode(t *testing.T) {
	hub := newTestRoomHub(t)
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	names := []string{"Owner VK", "Owner Pikabu", "Owner OK"}
	var roomID int64
	for index := 0; index < len(names); index++ {
		conn := dialTestClient(t, server.URL)
		_ = readUntilType(t, conn, "welcome")
		if err := conn.WriteJSON(map[string]any{
			"type": "join", "name": names[index], "class": index % 3,
			"player_id": 600 + index, "room": "owner",
		}); err != nil {
			t.Fatalf("join %d: %v", index, err)
		}
		joined := readUntilType(t, conn, "room_joined")
		if index == 0 {
			roomID = joined.RoomID
		} else if joined.RoomID != roomID {
			t.Fatalf("client %d joined room %d, want %d", index, joined.RoomID, roomID)
		}
		if index == len(names)-1 {
			lobby := readUntilType(t, conn, "lobby_state")
			if len(lobby.MatchPlayers) != 3 {
				t.Fatalf("lobby_state shows %d players, want 3", len(lobby.MatchPlayers))
			}
		}
	}

	stranger := dialTestClient(t, server.URL)
	_ = readUntilType(t, stranger, "welcome")
	if err := stranger.WriteJSON(map[string]any{
		"type": "join", "name": "Stranger", "class": 0, "player_id": 700,
	}); err != nil {
		t.Fatalf("stranger join: %v", err)
	}
	strangerJoined := readUntilType(t, stranger, "room_joined")
	if strangerJoined.RoomID == roomID {
		t.Fatalf("code-less client joined the private room %d", roomID)
	}
}

// An open room collects code-less browsers and releases them once it is empty.
func TestWebSocketOpenRoomTakesStrangers(t *testing.T) {
	hub := newTestRoomHub(t)
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	owner := dialTestClient(t, server.URL)
	_ = readUntilType(t, owner, "welcome")
	if err := owner.WriteJSON(map[string]any{
		"type": "join", "name": "Owner", "class": 0, "player_id": 800,
		"room": "owner", "open": true,
	}); err != nil {
		t.Fatalf("owner join: %v", err)
	}
	ownerJoined := readUntilType(t, owner, "room_joined")
	_ = readUntilType(t, owner, "lobby_state")

	firstGuest := dialTestClient(t, server.URL)
	_ = readUntilType(t, firstGuest, "welcome")
	if err := firstGuest.WriteJSON(map[string]any{
		"type": "join", "name": "Guest 1", "class": 1, "player_id": 801,
	}); err != nil {
		t.Fatalf("guest 1 join: %v", err)
	}
	firstJoined := readUntilType(t, firstGuest, "room_joined")
	if firstJoined.RoomID != ownerJoined.RoomID {
		t.Fatalf("guest 1 joined room %d, want open room %d", firstJoined.RoomID, ownerJoined.RoomID)
	}
	_ = readUntilType(t, owner, "lobby_state")

	secondGuest := dialTestClient(t, server.URL)
	_ = readUntilType(t, secondGuest, "welcome")
	if err := secondGuest.WriteJSON(map[string]any{
		"type": "join", "name": "Guest 2", "class": 2, "player_id": 802,
	}); err != nil {
		t.Fatalf("guest 2 join: %v", err)
	}
	secondJoined := readUntilType(t, secondGuest, "room_joined")
	if secondJoined.RoomID != ownerJoined.RoomID {
		t.Fatalf("guest 2 joined room %d, want open room %d", secondJoined.RoomID, ownerJoined.RoomID)
	}
	lobby := readUntilType(t, owner, "lobby_state")
	if len(lobby.MatchPlayers) != 3 {
		t.Fatalf("open room lobby shows %d players, want 3", len(lobby.MatchPlayers))
	}

	// Empty the room: the server must drop the open flag with it.
	_ = owner.Close()
	_ = firstGuest.Close()
	_ = secondGuest.Close()
	deadline := time.Now().Add(3 * time.Second)
	for {
		hub.mu.Lock()
		stillThere := hub.rooms[ownerJoined.RoomID] != nil
		openID := hub.openRoomID
		hub.mu.Unlock()
		if !stillThere && openID == 0 {
			break
		}
		if time.Now().After(deadline) {
			t.Fatalf("open room survived an empty room: present=%v open=%d", stillThere, openID)
		}
		time.Sleep(20 * time.Millisecond)
	}

	late := dialTestClient(t, server.URL)
	_ = readUntilType(t, late, "welcome")
	if err := late.WriteJSON(map[string]any{
		"type": "join", "name": "Late", "class": 0, "player_id": 803,
	}); err != nil {
		t.Fatalf("late join: %v", err)
	}
	lateJoined := readUntilType(t, late, "room_joined")
	if lateJoined.RoomID == ownerJoined.RoomID {
		t.Fatal("late client rejoined the closed open room")
	}
	hub.mu.Lock()
	lateRoom := hub.rooms[lateJoined.RoomID]
	hub.mu.Unlock()
	if lateRoom == nil || lateRoom.code != "" || lateRoom.open {
		t.Fatalf("late client is not in ordinary matchmaking: %+v", lateRoom)
	}
}

// Without TEST_ROOM_CODES (or with a code it does not list) room/open are
// ignored completely: the launch URL only sees ordinary matchmaking.
func TestTestRoomDisabledByEnv(t *testing.T) {
	cases := []struct {
		name string
		env  string
		code string
	}{
		{"env unset", "", "owner"},
		{"code not listed", "owner", "secret"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			t.Setenv("TEST_ROOM_CODES", tc.env)
			hub := newWebSocketHub(nil)
			first := newTestClient(1, 0, 0, 0)
			joined, _ := joinRoom(t, hub, first, 901, "Owner", tc.code, true, 0)
			if joined.TestRoom || joined.OpenRoom || joined.RoomCode != "" {
				t.Fatalf("server confirmed a test room without the env: %+v", joined)
			}
			room := hub.rooms[joined.RoomID]
			if room == nil {
				t.Fatal("join did not create an ordinary room")
			}
			if room.code != "" || room.open || hub.openRoomID != 0 {
				t.Fatalf("room/open were not ignored: %+v openID=%d", room, hub.openRoomID)
			}
			if room.startsAt.IsZero() {
				t.Fatal("ordinary countdown was not armed")
			}
		})
	}
}

// A test room with open=1 must not start itself: no countdown, no bot timer,
// even when six humans are inside. Only the host's start button starts it.
func TestTestRoomWaitsForHostStart(t *testing.T) {
	hub := newTestRoomHub(t)
	host := newTestClient(1, 0, 0, 0)
	hostJoined, _ := joinRoom(t, hub, host, 1001, "Host", "owner", true, 0)
	room := hub.rooms[hostJoined.RoomID]
	if room == nil || room.state != "waiting" || !room.open {
		t.Fatalf("test room was not created waiting: %+v", room)
	}
	if !hostJoined.TestRoom || !hostJoined.OpenRoom || hostJoined.RoomCode != "owner" {
		t.Fatalf("room_joined did not confirm the test room: %+v", hostJoined)
	}
	if !room.startsAt.IsZero() || room.fillTimer != nil {
		t.Fatal("test room armed an automatic start")
	}

	guestOne := newTestClient(2, 0, 0, 0)
	guestTwo := newTestClient(3, 0, 0, 0)
	firstGuest, _ := joinRoom(t, hub, guestOne, 1002, "Guest 1", "", false, 1)
	secondGuest, _ := joinRoom(t, hub, guestTwo, 1003, "Guest 2", "", false, 2)
	if firstGuest.RoomID != hostJoined.RoomID || secondGuest.RoomID != hostJoined.RoomID {
		t.Fatalf("guests did not fill the test room: %d %d %d",
			hostJoined.RoomID, firstGuest.RoomID, secondGuest.RoomID)
	}
	if !firstGuest.TestRoom || !firstGuest.OpenRoom {
		t.Fatalf("guest was not told it is a test room: %+v", firstGuest)
	}
	if room.humanCount != 3 {
		t.Fatalf("test room should hold 3 players, got %d", room.humanCount)
	}

	// A guest cannot start the room; only the host owns the button.
	hub.startTestRoom(guestOne)
	if room.state != "waiting" || !room.startsAt.IsZero() {
		t.Fatalf("guest started the room: state=%s", room.state)
	}
	denied := false
	for _, message := range collectMessages(t, guestOne) {
		if message.Type == "error" && message.Error == "not_room_host" {
			denied = true
		}
	}
	if !denied {
		t.Fatal("guest start was not refused")
	}

	// The host starts: bots fill the three empty slots and the match begins.
	hub.startTestRoom(host)
	start := readStartFromClient(t, host)
	if start.RoomID != hostJoined.RoomID {
		t.Fatalf("match_start room %d, want %d", start.RoomID, hostJoined.RoomID)
	}
	humans, bots := 0, 0
	for _, player := range start.MatchPlayers {
		if player.Bot {
			bots++
		} else {
			humans++
		}
	}
	if humans != 3 || bots != 3 {
		t.Fatalf("expected 3 humans + 3 bots, got %d + %d", humans, bots)
	}
}

// A full test room still waits: six humans may be seated, and only the host
// starts the fight (with no bots left).
func TestTestRoomFullStillWaitsForHost(t *testing.T) {
	hub := newTestRoomHub(t)
	clients := make([]*wsClient, roomSlots)
	var roomID int64
	for index := 0; index < roomSlots; index++ {
		clients[index] = newTestClient(int64(index+1), 0, 0, 0)
		code := ""
		if index == 0 {
			code = "owner"
		}
		joined, _ := joinRoom(t, hub, clients[index], int64(1100+index), "Player", code, index == 0, index%3)
		roomID = joined.RoomID
	}
	room := hub.rooms[roomID]
	if room == nil || room.state != "waiting" || room.humanCount != roomSlots {
		t.Fatalf("full test room did not stay waiting: %+v", room)
	}
	hub.startTestRoom(clients[0])
	start := readStartFromClient(t, clients[0])
	humans, bots := 0, 0
	for _, player := range start.MatchPlayers {
		if player.Bot {
			bots++
		} else {
			humans++
		}
	}
	if humans != roomSlots || bots != 0 {
		t.Fatalf("expected %d humans + 0 bots, got %d + %d", roomSlots, humans, bots)
	}
}

// When the host leaves a waiting test room, the room stops being a test room:
// the guests get a normal countdown instead of waiting forever.
func TestTestRoomClosesWhenHostLeaves(t *testing.T) {
	hub := newTestRoomHub(t)
	host := newTestClient(1, 0, 0, 0)
	hostJoined, _ := joinRoom(t, hub, host, 1201, "Host", "owner", true, 0)
	guestOne := newTestClient(2, 0, 0, 0)
	guestTwo := newTestClient(3, 0, 0, 0)
	joinRoom(t, hub, guestOne, 1202, "Guest 1", "", false, 1)
	joinRoom(t, hub, guestTwo, 1203, "Guest 2", "", false, 2)

	hub.detachClient(host)
	room := hub.rooms[hostJoined.RoomID]
	if room == nil {
		t.Fatal("room was deleted while guests remained")
	}
	if room.code != "" || room.open || hub.openRoomID != 0 {
		t.Fatalf("test room flags survived the host: %+v openID=%d", room, hub.openRoomID)
	}
	if room.startsAt.IsZero() || room.fillTimer == nil {
		t.Fatal("ordinary countdown did not take over after the host left")
	}
	for index, guest := range []*wsClient{guestOne, guestTwo} {
		confirmed := false
		for _, message := range collectMessages(t, guest) {
			if message.Type == "lobby_state" && !message.TestRoom && message.RoomCode == "" {
				confirmed = true
			}
		}
		if !confirmed {
			t.Fatalf("guest %d was not moved to ordinary matchmaking", index)
		}
	}
}

// The whole test-room flow over real sockets: the host waits, a code-less
// browse joins him, and the host's start command launches the match with bots.
func TestWebSocketTestRoomStartByHost(t *testing.T) {
	hub := newTestRoomHub(t)
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	host := dialTestClient(t, server.URL)
	_ = readUntilType(t, host, "welcome")
	if err := host.WriteJSON(map[string]any{
		"type": "join", "name": "Host", "class": 0, "player_id": 1301,
		"room": "owner", "open": true,
	}); err != nil {
		t.Fatalf("host join: %v", err)
	}
	hostJoined := readUntilType(t, host, "room_joined")
	if !hostJoined.TestRoom || !hostJoined.OpenRoom {
		t.Fatalf("host did not get a confirmed test room: %+v", hostJoined)
	}
	_ = readUntilType(t, host, "lobby_state")

	guest := dialTestClient(t, server.URL)
	_ = readUntilType(t, guest, "welcome")
	if err := guest.WriteJSON(map[string]any{
		"type": "join", "name": "Guest", "class": 1, "player_id": 1302,
	}); err != nil {
		t.Fatalf("guest join: %v", err)
	}
	guestJoined := readUntilType(t, guest, "room_joined")
	if guestJoined.RoomID != hostJoined.RoomID || !guestJoined.TestRoom || !guestJoined.OpenRoom {
		t.Fatalf("guest was not placed in the open test room: %+v", guestJoined)
	}

	// Nobody has started the fight yet.
	hub.mu.Lock()
	room := hub.rooms[hostJoined.RoomID]
	waiting := room != nil && room.state == "waiting" && room.humanCount == 2
	hub.mu.Unlock()
	if !waiting {
		t.Fatal("test room left its waiting state before the host start")
	}

	if err := host.WriteJSON(map[string]any{"type": "start_room"}); err != nil {
		t.Fatalf("host start: %v", err)
	}
	hostStart := readUntilType(t, host, "match_start")
	guestStart := readUntilType(t, guest, "match_start")
	if hostStart.RoomID != hostJoined.RoomID || guestStart.RoomID != hostJoined.RoomID {
		t.Fatalf("start went to another room: %d / %d", hostStart.RoomID, guestStart.RoomID)
	}
	begins := readySockets(t, host, guest)
	if begins[0].StartAtMS == 0 || begins[1].StartAtMS != begins[0].StartAtMS {
		t.Fatalf("test room did not share one start instant: %+v %+v", begins[0], begins[1])
	}
	humans, bots := 0, 0
	for _, player := range hostStart.MatchPlayers {
		if player.Bot {
			bots++
		} else {
			humans++
		}
	}
	if humans != 2 || bots != roomSlots-2 {
		t.Fatalf("expected 2 humans + %d bots, got %d + %d", roomSlots-2, humans, bots)
	}
}

func TestNormalizePrivateRoomCode(t *testing.T) {
	cases := []struct {
		raw   string
		want  string
		valid bool
	}{
		{"owner", "owner", true},
		{"  OWNER  ", "owner", true},
		{"owner-2_test", "owner-2_test", true},
		{"", "", true},
		{"owner room", "", false},
		{"владелец", "", false},
		{"owner!", "", false},
		{"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "", false},
	}
	for _, tc := range cases {
		got, ok := normalizePrivateRoomCode(tc.raw)
		if got != tc.want || ok != tc.valid {
			t.Fatalf("normalize %q = (%q, %v), want (%q, %v)", tc.raw, got, ok, tc.want, tc.valid)
		}
	}
}
