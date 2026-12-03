package main

import (
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

// waitForGrace polls until condition holds. The grace window is driven by a
// real timer, so every assertion about it has to be awaited.
func waitForGrace(t *testing.T, timeout time.Duration, what string, condition func() bool) {
	t.Helper()
	deadline := time.Now().Add(timeout)
	for time.Now().Before(deadline) {
		if condition() {
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Fatalf("timed out waiting for %s", what)
}

func TestConfiguredGraceReadsEnvironment(t *testing.T) {
	t.Setenv("THREE_SKIES_WS_GRACE_SECONDS", "")
	if got := configuredGrace(); got != wsGraceDefault {
		t.Fatalf("default grace = %s, want %s", got, wsGraceDefault)
	}
	t.Setenv("THREE_SKIES_WS_GRACE_SECONDS", "5")
	if got := configuredGrace(); got != 5*time.Second {
		t.Fatalf("grace from env = %s, want 5s", got)
	}
	// Zero disables the window: a disconnect is handled immediately, exactly
	// like before the grace period existed.
	t.Setenv("THREE_SKIES_WS_GRACE_SECONDS", "0")
	if got := configuredGrace(); got != 0 {
		t.Fatalf("zero grace = %s, want 0", got)
	}
	t.Setenv("THREE_SKIES_WS_GRACE_SECONDS", "not-a-number")
	if got := configuredGrace(); got != wsGraceDefault {
		t.Fatalf("broken env value must fall back to the default, got %s", got)
	}
}

// A disconnect in a live match must keep the slot: no bot, no player_left, the
// room stays alive and the player's HP and position stay on the server.
func TestGraceKeepsSlotWithoutBot(t *testing.T) {
	hub := newWebSocketHub(nil)
	hub.grace = time.Minute
	host := newTestClient(1, 0, 4.5, 6.5)
	guest := newTestClient(2, 1, 0, 3)
	room := newTestRoom(host, guest)
	host.playerID = 101
	host.joined = true
	host.name = "Даронес"
	host.hp = 321
	guest.playerID = 102
	guest.joined = true
	hub.rooms[room.id] = room
	hub.clients[host.id] = host
	hub.clients[guest.id] = guest

	hub.removeClient(host)

	if room.humanCount != 2 {
		t.Fatalf("grace must keep the human count, got %d", room.humanCount)
	}
	if room.players[0] != nil {
		t.Fatal("frozen player must not stay in the player slot")
	}
	if room.bots[0] != nil {
		t.Fatal("grace must not replace the player with a bot yet")
	}
	if room.ghosts[101] != host {
		t.Fatal("disconnected player was not parked in the grace window")
	}
	if host.disconnectedAt.IsZero() {
		t.Fatal("disconnected_at was not recorded")
	}
	if got, want := guestMessagesOfType(t, guest, "player_left"), 0; got != want {
		t.Fatalf("grace must not announce a leave, got %d player_left", got)
	}
	// The host role moves at once even inside the window: the ally has to keep
	// simulating bots and the shell or the match stops until the host returns.
	if room.hostID != guest.id {
		t.Fatalf("host did not migrate during grace: %d", room.hostID)
	}
}

func guestMessagesOfType(t *testing.T, client *wsClient, messageType string) int {
	t.Helper()
	count := 0
	for _, message := range collectMessages(t, client) {
		if message.Type == messageType {
			count++
		}
	}
	return count
}

// A plain join (no resume flag) must never take a kept slot: that is what a
// client sends after leaving the battle and pressing Play again. Before the fix
// the ghost matched on player_id alone and the player was pulled into the old
// live match instead of the matchmaking queue.
func TestPlainJoinDoesNotResumeKeptSlot(t *testing.T) {
	hub := newWebSocketHub(nil)
	hub.grace = time.Minute
	host := newTestClient(1, 0, 4.5, 6.5)
	guest := newTestClient(2, 1, 0, 3)
	room := newTestRoom(host, guest)
	host.playerID = 101
	host.joined = true
	guest.playerID = 102
	guest.joined = true
	hub.rooms[room.id] = room
	hub.clients[host.id] = host
	hub.clients[guest.id] = guest

	hub.removeClient(host)

	late := newTestClient(3, 0, 0, 0)
	late.playerID = 101
	hub.clients[late.id] = late
	if hub.resumeDisconnectedPlayer(late, wsIncoming{PlayerID: 101, RoomID: room.id}) {
		t.Fatal("a plain join without resume was put back into the old live match")
	}
	hub.mu.Lock()
	defer hub.mu.Unlock()
	if room.ghosts[101] != host {
		t.Fatal("a plain join must not touch the kept slot by itself")
	}
	if late.roomID != 0 {
		t.Fatalf("a plain join seated the client in room %d", late.roomID)
	}
}

// End to end: after a player leaves a live battle, a new join without resume
// opens a new room instead of returning him to the old one, and the old match
// continues with a bot in the freed slot. Before the fix this join got
// match_start of the old room and the client hung on the battle loading card.
func TestWebSocketPlainJoinAfterLeaveStartsNewMatch(t *testing.T) {
	hub := newWebSocketHub(nil)
	hub.grace = 5 * time.Second
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	host := dialTestClient(t, server.URL)
	guest := dialTestClient(t, server.URL)
	_ = readUntilType(t, host, "welcome")
	_ = readUntilType(t, guest, "welcome")
	hostJoined, _ := joinPair(t, host, guest, 101, 102)
	hub.startRoom(hostJoined.RoomID)
	_ = readUntilType(t, host, "match_start")
	_ = readUntilType(t, guest, "match_start")
	readySockets(t, host, guest)

	// The host leaves the battle: the socket closes, the slot is kept.
	_ = host.Close()
	waitForGrace(t, 3*time.Second, "host grace slot", func() bool {
		hub.mu.Lock()
		defer hub.mu.Unlock()
		room := hub.rooms[hostJoined.RoomID]
		return room != nil && room.ghosts[101] != nil
	})

	rejoin := dialTestClient(t, server.URL)
	_ = readUntilType(t, rejoin, "welcome")
	writeJoin(t, rejoin, map[string]any{
		"type": "join", "name": "Host", "class": 0, "class_name": "warrior", "player_id": 101,
	})
	joined := readUntilType(t, rejoin, "room_joined")
	if joined.RoomID == hostJoined.RoomID {
		t.Fatalf("plain join was sent back to the old live room %d", hostJoined.RoomID)
	}

	hub.mu.Lock()
	defer hub.mu.Unlock()
	oldRoom := hub.rooms[hostJoined.RoomID]
	if oldRoom == nil {
		t.Fatal("old room disappeared while a guest was still playing")
	}
	if oldRoom.ghosts[101] != nil {
		t.Fatal("kept slot was not released for the new join")
	}
	if oldRoom.bots[hostJoined.Slot] == nil {
		t.Fatalf("slot %d was not given a bot after the leave", hostJoined.Slot)
	}
}

// Coming back within the window restores the same slot with the same state, and
// the returning socket comes back as a guest when the host role already moved.
func TestGraceResumeRestoresState(t *testing.T) {
	hub := newWebSocketHub(nil)
	hub.grace = time.Minute
	host := newTestClient(1, 0, 4.5, 6.5)
	guest := newTestClient(2, 1, 0, 3)
	room := newTestRoom(host, guest)
	host.playerID = 101
	host.joined = true
	host.name = "Даронес"
	host.class = 2
	host.hp = 321
	host.maxHP = 950
	host.gold = 140
	host.killsDealt = 3
	guest.playerID = 102
	guest.joined = true
	hub.rooms[room.id] = room
	hub.clients[host.id] = host
	hub.clients[guest.id] = guest

	hub.removeClient(host)

	revived := newTestClient(3, 0, 0, 0)
	revived.playerID = 101
	hub.clients[revived.id] = revived

	if !hub.resumeDisconnectedPlayer(revived, wsIncoming{PlayerID: 101, RoomID: room.id, Resume: true}) {
		t.Fatal("player was not resumed inside the grace window")
	}
	if room.players[0] != revived {
		t.Fatal("resumed player did not get his slot back")
	}
	if len(room.ghosts) != 0 {
		t.Fatalf("resume left a ghost behind: %d", len(room.ghosts))
	}
	if revived.hp != 321 || revived.maxHP != 950 || revived.gold != 140 || revived.killsDealt != 3 {
		t.Fatalf("resume lost player state: hp=%.0f max=%.0f gold=%d kills=%d",
			revived.hp, revived.maxHP, revived.gold, revived.killsDealt)
	}
	if revived.x != 4.5 || revived.z != 6.5 {
		t.Fatalf("resume lost the position: %.2f/%.2f", revived.x, revived.z)
	}
	if revived.name != "Даронес" || revived.class != 2 || revived.team != 0 {
		t.Fatalf("resume lost identity: %q class=%d team=%d", revived.name, revived.class, revived.team)
	}
	if room.humanCount != 2 {
		t.Fatalf("resume must not change the human count, got %d", room.humanCount)
	}
	if room.hostID != guest.id {
		t.Fatal("a player who missed part of the match must not take the host role back")
	}
	// The returning socket gets the full match state under his new id.
	messages := collectMessages(t, revived)
	var resumed *wsOutgoing
	for index := range messages {
		if messages[index].Type == "match_start" {
			resumed = &messages[index]
		}
	}
	if resumed == nil || !resumed.Resumed {
		t.Fatalf("resume did not send a match_start with resumed=true: %+v", messages)
	}
	if resumed.RoomID != room.id || resumed.HostID != guest.id {
		t.Fatalf("resume delivered the wrong room/host: %+v", resumed)
	}
	if resumed.HP != 321 {
		t.Fatalf("resume match_start lost HP: %.0f", resumed.HP)
	}
	if len(resumed.MatchPlayers) == 0 {
		t.Fatal("resume match_start has no roster")
	}
	// The other clients drop the old body and rebuild it from state packets.
	if left := guestMessagesOfType(t, guest, "player_left"); left != 1 {
		t.Fatalf("expected exactly one player_left for the old socket id, got %d", left)
	}
}

// A carrier who reconnects keeps the shard: the reconnect gets a fresh socket
// id, so the server must move the carrier id with him. Before the fix every
// delivery was rejected as "not the carrier" and the watchdog later dropped
// the shard at the old point.
func TestGraceResumeKeepsCrystalCarrier(t *testing.T) {
	hub := newWebSocketHub(nil)
	hub.grace = time.Minute
	host := newTestClient(1, 0, 4.5, 6.5)
	guest := newTestClient(2, 1, 0, 3)
	room := newTestRoom(host, guest)
	host.playerID = 101
	host.joined = true
	guest.playerID = 102
	guest.joined = true
	hub.rooms[room.id] = room
	hub.clients[host.id] = host
	hub.clients[guest.id] = guest
	room.crystal = &wsCrystalState{
		State:        "carried",
		CarrierID:    host.id,
		X:            4.5,
		Y:            0.5,
		Z:            6.5,
		CarriedSince: time.Now(),
	}

	hub.removeClient(host)
	if room.crystal.State != "carried" || room.crystal.CarrierID != host.id {
		t.Fatalf("grace must keep the carried shard: %+v", room.crystal)
	}

	revived := newTestClient(3, 0, 0, 0)
	revived.playerID = 101
	hub.clients[revived.id] = revived
	if !hub.resumeDisconnectedPlayer(revived, wsIncoming{PlayerID: 101, RoomID: room.id, Resume: true}) {
		t.Fatal("carrier was not resumed inside the grace window")
	}
	if room.crystal.State != "carried" || room.crystal.CarrierID != revived.id {
		t.Fatalf("resume did not move the shard to the new socket id: %+v", room.crystal)
	}
	// The other clients must learn the new carrier immediately, not after the
	// next heartbeat.
	var rebroadcast *wsOutgoing
	for _, message := range collectMessages(t, guest) {
		if message.Type == "crystal_state" && message.Crystal != nil {
			rebroadcast = &message
		}
	}
	if rebroadcast == nil || rebroadcast.Crystal.CarrierID != revived.id {
		t.Fatalf("guests were not told about the new carrier: %+v", rebroadcast)
	}

	// Delivery now works under the new id.
	revived.x, revived.z = 0, 27.5
	hub.handleCrystalDeliver(revived, wsIncoming{})
	if room.score[0] != 1 {
		t.Fatalf("resumed carrier could not deliver the shard: score=%v", room.score)
	}
}

// After the window the slot is released exactly like an ordinary leave: a bot
// takes it and the room does not shrink below the remaining humans.
func TestGraceExpiryReleasesSlot(t *testing.T) {
	hub := newWebSocketHub(nil)
	hub.grace = 120 * time.Millisecond
	host := newTestClient(1, 0, 4.5, 6.5)
	guest := newTestClient(2, 1, 0, 3)
	room := newTestRoom(host, guest)
	host.playerID = 101
	host.joined = true
	host.name = "Даронес"
	guest.playerID = 102
	guest.joined = true
	guest.name = "Мирра"
	guest.hp = 410
	hub.rooms[room.id] = room
	hub.clients[host.id] = host
	hub.clients[guest.id] = guest

	hub.removeClient(guest)
	if room.ghosts[102] != guest {
		t.Fatal("guest was not parked in the grace window")
	}

	waitForGrace(t, 3*time.Second, "grace expiry", func() bool {
		hub.mu.Lock()
		defer hub.mu.Unlock()
		return room.ghosts[102] == nil
	})

	hub.mu.Lock()
	defer hub.mu.Unlock()
	if room.humanCount != 1 {
		t.Fatalf("expired slot must free the human count, got %d", room.humanCount)
	}
	if room.bots[1] == nil {
		t.Fatal("expired slot must be replaced by a bot")
	}
	if room.bots[1].hp != 410 || room.bots[1].name != "Мирра" {
		t.Fatalf("replacement bot lost the player state: %+v", room.bots[1])
	}
}

// The last human leaving must not delete the room during the window: the slot
// is still his.
func TestGraceKeepsRoomForTheLastHuman(t *testing.T) {
	hub := newWebSocketHub(nil)
	hub.grace = time.Minute
	solo := newTestClient(1, 0, 1, 2)
	room := newTestRoom(solo)
	solo.playerID = 101
	solo.joined = true
	hub.rooms[room.id] = room
	hub.clients[solo.id] = solo

	hub.removeClient(solo)

	if _, ok := hub.rooms[room.id]; !ok {
		t.Fatal("room was deleted while the player's grace window was running")
	}
	if room.humanCount != 1 {
		t.Fatalf("grace must keep the human count, got %d", room.humanCount)
	}
	if room.bots[0] != nil {
		t.Fatal("grace must not fill the last human's slot with a bot")
	}
}

// End to end over real sockets: two players, one socket drops, the same
// player_id comes back within the window and is in the same match again with
// his own state; a socket that drops and comes back after the window is queued
// into a new match instead of the old one.
func TestWebSocketGraceResumeAndExpiry(t *testing.T) {
	hub := newWebSocketHub(nil)
	hub.grace = 3 * time.Second
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	host := dialTestClient(t, server.URL)
	guest := dialTestClient(t, server.URL)
	_ = readUntilType(t, host, "welcome")
	_ = readUntilType(t, guest, "welcome")
	hostJoined, guestJoined := joinPair(t, host, guest, 101, 102)
	hub.startRoom(hostJoined.RoomID)
	_ = readUntilType(t, host, "match_start")
	_ = readUntilType(t, guest, "match_start")
	readySockets(t, host, guest)

	// The server owns HP and position; pin both so the resume can be checked.
	hub.mu.Lock()
	room := hub.rooms[hostJoined.RoomID]
	if room == nil {
		hub.mu.Unlock()
		t.Fatal("room disappeared after match_start")
	}
	guestClient := findRoomPlayerLocked(room, guestJoined.ID)
	if guestClient == nil {
		hub.mu.Unlock()
		t.Fatal("guest is not in the room")
	}
	guestSlot := roomSlotOf(room, guestClient)
	if guestSlot < 0 {
		hub.mu.Unlock()
		t.Fatal("guest has no slot")
	}
	if room.bots[guestSlot] != nil {
		hub.mu.Unlock()
		t.Fatalf("slot %d of a live player already holds a bot", guestSlot)
	}
	guestClient.hp = 321
	guestClient.maxHP = 1000
	guestClient.x, guestClient.z = 4.5, 6.5
	hub.mu.Unlock()

	// The tab is suspended: the socket dies without a leave.
	_ = guest.Close()

	waitForGrace(t, 2*time.Second, "guest grace window", func() bool {
		hub.mu.Lock()
		defer hub.mu.Unlock()
		return room.ghosts[102] != nil
	})
	hub.mu.Lock()
	if room.humanCount != 2 || room.bots[guestSlot] != nil || room.players[guestSlot] != nil {
		hub.mu.Unlock()
		t.Fatalf("grace left the room in the wrong shape: humans=%d bot=%v player=%v",
			room.humanCount, room.bots[guestSlot], room.players[guestSlot])
	}
	hub.mu.Unlock()

	resumed := dialTestClient(t, server.URL)
	newWelcome := readUntilType(t, resumed, "welcome")
	if newWelcome.ID == guestJoined.ID {
		t.Fatalf("reconnected socket reused the old id %d", newWelcome.ID)
	}
	if err := resumed.WriteJSON(map[string]any{
		"type": "join", "name": "Guest", "class": 1, "class_name": "mage",
		"player_id": 102, "resume": true,
		"room_id": guestJoined.RoomID, "peer_id": guestJoined.ID,
	}); err != nil {
		t.Fatalf("resume join: %v", err)
	}
	matchStart := readUntilType(t, resumed, "match_start")
	if !matchStart.Resumed {
		t.Fatalf("server did not mark the re-entry as resumed: %+v", matchStart)
	}
	if matchStart.RoomID != hostJoined.RoomID {
		t.Fatalf("resumed into room %d, want %d", matchStart.RoomID, hostJoined.RoomID)
	}
	var own *wsMatchPlayer
	for index := range matchStart.MatchPlayers {
		if matchStart.MatchPlayers[index].ID == newWelcome.ID {
			own = &matchStart.MatchPlayers[index]
		}
	}
	if own == nil {
		t.Fatalf("resumed match_start has no entry for the new socket id: %+v", matchStart.MatchPlayers)
	}
	if own.HP != 321 || own.Slot != guestSlot {
		t.Fatalf("resumed slot lost its state: hp=%.0f slot=%d want %d", own.HP, own.Slot, guestSlot)
	}

	hub.mu.Lock()
	restored := room.players[guestSlot]
	ghosts := len(room.ghosts)
	hub.mu.Unlock()
	if restored == nil || restored.id != newWelcome.ID || ghosts != 0 {
		t.Fatalf("room was not restored: player=%v ghosts=%d", restored, ghosts)
	}
	// The old body is dropped on the other clients, the new one arrives as a
	// normal state packet.
	oldBody := readUntilType(t, host, "player_left")
	if oldBody.ID != guestJoined.ID {
		t.Fatalf("player_left announced id %d, want the old socket id %d", oldBody.ID, guestJoined.ID)
	}

	// Same player, after the window: the slot is gone and the client is told so.
	hub.mu.Lock()
	hub.grace = 150 * time.Millisecond
	hub.mu.Unlock()
	_ = resumed.Close()
	waitForGrace(t, 3*time.Second, "slot expiry after resume", func() bool {
		hub.mu.Lock()
		defer hub.mu.Unlock()
		return room.ghosts[102] == nil && room.bots[guestSlot] != nil
	})

	late := dialTestClient(t, server.URL)
	_ = readUntilType(t, late, "welcome")
	if err := late.WriteJSON(map[string]any{
		"type": "join", "name": "Guest", "class": 1, "class_name": "mage",
		"player_id": 102, "resume": true, "room_id": hostJoined.RoomID,
	}); err != nil {
		t.Fatalf("late resume join: %v", err)
	}
	failed := readUntilType(t, late, "resume_failed")
	if failed.Reason != "slot_expired" {
		t.Fatalf("unexpected resume_failed reason: %q", failed.Reason)
	}
	newRoom := readUntilType(t, late, "room_joined")
	if newRoom.RoomID == hostJoined.RoomID {
		t.Fatal("expired slot must not let the player back into the old match")
	}
}
