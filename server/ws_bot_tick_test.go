package main

import (
	"bytes"
	"fmt"
	"log"
	"math"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/gorilla/websocket"
)

// The production report: three humans and bots, one player dropped or hung,
// the match went on and the bots stood still for everyone. These tests pin
// the two ways the server keeps the simulation alive: a real disconnect
// moves the host role at once (the grace work), and a hung tab — a socket
// that stays open while the page is frozen — is detected from the missing
// application packets, not from the socket.

func writeJoinMessage(t *testing.T, conn *websocket.Conn, playerID int64, class int) {
	t.Helper()
	if err := conn.WriteJSON(map[string]any{
		"type": "join", "name": fmt.Sprintf("Игрок %d", playerID), "class": class,
		"class_name": classNames[clampClass(class)], "player_id": playerID,
	}); err != nil {
		t.Fatalf("join player %d: %v", playerID, err)
	}
}

func sendTestBotState(t *testing.T, conn *websocket.Conn, botID int64, maxHP, x, z float64) {
	t.Helper()
	if err := conn.WriteJSON(map[string]any{
		"type": "bot_states",
		"bots": []map[string]any{{
			"id": botID, "x": x, "y": 0.76, "z": z, "rotation": 0.0,
			"max_hp": maxHP, "hp": maxHP, "attack_damage": 30.0, "alive": true, "animation": "run",
		}},
	}); err != nil {
		t.Fatalf("bot_states: %v", err)
	}
}

func readTestBotState(t *testing.T, conn *websocket.Conn, botID int64) wsBotSnapshot {
	t.Helper()
	_ = conn.SetReadDeadline(time.Now().Add(3 * time.Second))
	for {
		var message wsOutgoing
		if err := conn.ReadJSON(&message); err != nil {
			t.Fatalf("read bot_states: %v", err)
		}
		if message.Type != "bot_states" {
			continue
		}
		for index := range message.Bots {
			if message.Bots[index].ID == botID {
				return message.Bots[index]
			}
		}
	}
}

func rosterBot(t *testing.T, start wsOutgoing) (int64, float64) {
	t.Helper()
	for _, player := range start.MatchPlayers {
		if player.Bot {
			return player.ID, player.MaxHP
		}
	}
	t.Fatalf("match_start has no bot in the roster: %+v", start.MatchPlayers)
	return 0, 0
}

// TestHostSilenceDefaultFitsWatchdogBudget pins the acceptance number: a
// backgrounded host tab must not freeze the bots for longer than five seconds.
// The 10 s window alone used to blow that budget (measured 10.1 s of bots
// standing still in tools/run_host_freeze.ps1, before client adoption), so the
// default is kept at or below five seconds; it is 4 s because a visible host
// can block its main thread for ~3.5 s on a shader link and must not lose the
// role to a false migration. The environment override exists only to shorten
// it further for tests and local diagnosis.
func TestHostSilenceDefaultFitsWatchdogBudget(t *testing.T) {
	if wsHostSilenceDefault <= 0 || wsHostSilenceDefault > 5*time.Second {
		t.Fatalf("wsHostSilenceDefault=%s, want (0, 5s]", wsHostSilenceDefault)
	}
}

// TestBotsKeepTickingAfterHostDisconnect is the production reproduction: a
// room with three humans plus bots, the host's socket dies without a leave,
// and for the next five seconds the new host's bot_states keep reaching the
// remaining players with fresh positions. The grace window must hold the
// dropped player's slot the whole time: no bot takes it while he can still
// come back.
func TestBotsKeepTickingAfterHostDisconnect(t *testing.T) {
	hub := newWebSocketHub(nil)
	hub.grace = time.Minute
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	host := dialTestClient(t, server.URL)
	guestA := dialTestClient(t, server.URL)
	guestB := dialTestClient(t, server.URL)
	hostWelcome := readUntilType(t, host, "welcome")
	guestAWelcome := readUntilType(t, guestA, "welcome")
	guestBWelcome := readUntilType(t, guestB, "welcome")

	writeJoinMessage(t, host, 101, 0)
	hostJoined := readUntilType(t, host, "room_joined")
	writeJoinMessage(t, guestA, 102, 1)
	guestAJoined := readUntilType(t, guestA, "room_joined")
	writeJoinMessage(t, guestB, 103, 2)
	guestBJoined := readUntilType(t, guestB, "room_joined")
	for _, joined := range []wsOutgoing{guestAJoined, guestBJoined} {
		if joined.RoomID != hostJoined.RoomID {
			t.Fatalf("the three players did not share a room: %+v", joined)
		}
	}
	if hostJoined.ID != hostWelcome.ID {
		t.Fatalf("room_joined id %d != welcome id %d", hostJoined.ID, hostWelcome.ID)
	}

	hub.startRoom(hostJoined.RoomID)
	hostStart := readUntilType(t, host, "match_start")
	readUntilType(t, guestA, "match_start")
	readUntilType(t, guestB, "match_start")
	readySockets(t, host, guestA, guestB)
	botID, botMaxHP := rosterBot(t, hostStart)

	// Pin the host's slot and his client struct before the drop.
	hub.mu.Lock()
	room := hub.rooms[hostJoined.RoomID]
	if room == nil {
		hub.mu.Unlock()
		t.Fatal("room disappeared after match_start")
	}
	hostClient := findRoomPlayerLocked(room, hostWelcome.ID)
	hostSlot := roomSlotOf(room, hostClient)
	if hostSlot < 0 || room.bots[hostSlot] != nil {
		hub.mu.Unlock()
		t.Fatalf("host slot %d is not a live player slot", hostSlot)
	}
	hub.mu.Unlock()

	// The host simulation is running: the guests see the bot move.
	sendTestBotState(t, host, botID, botMaxHP, 1.0, 10.0)
	for _, guest := range []*websocket.Conn{guestA, guestB} {
		snapshot := readTestBotState(t, guest, botID)
		if math.Abs(snapshot.X-1.0) > 0.01 || math.Abs(snapshot.Z-10.0) > 0.01 {
			t.Fatalf("guest did not see the host's bot move: %+v", snapshot)
		}
	}

	// The player's socket dies without a leave (tab crash, network cut).
	_ = host.Close()

	hostChangedA := readUntilType(t, guestA, "host_changed")
	hostChangedB := readUntilType(t, guestB, "host_changed")
	if hostChangedA.ID != hostChangedB.ID || hostChangedA.ID == 0 {
		t.Fatalf("guests disagree about the new host: %+v %+v", hostChangedA, hostChangedB)
	}
	var newHost *websocket.Conn
	var otherGuest *websocket.Conn
	switch hostChangedA.ID {
	case guestAWelcome.ID:
		newHost, otherGuest = guestA, guestB
	case guestBWelcome.ID:
		newHost, otherGuest = guestB, guestA
	default:
		t.Fatalf("host role went to a client that is not in the room: %+v", hostChangedA)
	}

	// Five seconds of continued simulation from the new host: the remaining
	// players keep receiving bot_states with fresh positions.
	seen := make(map[float64]bool)
	snapshots := 0
	deadline := time.Now().Add(5 * time.Second)
	for step := 1; time.Now().Before(deadline); step++ {
		x := 1.0 + float64(step)
		z := 10.0 + float64(step)*2
		sendTestBotState(t, newHost, botID, botMaxHP, x, z)
		snapshot := readTestBotState(t, otherGuest, botID)
		if math.Abs(snapshot.X-x) > 0.01 || math.Abs(snapshot.Z-z) > 0.01 {
			t.Fatalf("bot_states stopped after the disconnect: got %+v want x=%.2f z=%.2f", snapshot, x, z)
		}
		seen[snapshot.X] = true
		snapshots++
		time.Sleep(500 * time.Millisecond)
	}
	if snapshots < 8 || len(seen) < 8 {
		t.Fatalf("bots ticked only %d times (%d positions) in 5 s after the disconnect", snapshots, len(seen))
	}

	// The grace window still owns the dropped player's slot: no bot there,
	// the room keeps all three humans and the ghost is parked.
	hub.mu.Lock()
	ghostParked := room.ghosts[101] != nil
	humans := room.humanCount
	slotFree := room.players[hostSlot] == nil
	noBotInSlot := room.bots[hostSlot] == nil
	stillLive := room.state == "live"
	hub.mu.Unlock()
	if !ghostParked || !slotFree || !noBotInSlot {
		t.Fatalf("grace slot wrong after 5 s: ghost=%v player=%v bot=%v",
			ghostParked, !slotFree, !noBotInSlot)
	}
	if !stillLive || humans != 3 {
		t.Fatalf("room must stay live with 3 humans during grace: live=%v humans=%d", stillLive, humans)
	}
}

// TestSilentHostHandsBotsToActivePlayer is the "hung tab" half of the
// production report: the host's socket stays perfectly open (the browser
// answers pings on its own), but the page is frozen and no bot_states ever
// arrive. The silence watchdog must move the host role to the active
// player, and the bots must start moving again for everyone — the hung
// client included, whose slot stays intact.
func TestSilentHostHandsBotsToActivePlayer(t *testing.T) {
	hub := newWebSocketHub(nil)
	hub.grace = time.Minute
	hub.hostSilence = 700 * time.Millisecond
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	host := dialTestClient(t, server.URL)
	guest := dialTestClient(t, server.URL)
	hostWelcome := readUntilType(t, host, "welcome")
	guestWelcome := readUntilType(t, guest, "welcome")
	hostJoined, _ := joinPair(t, host, guest, 101, 102)
	hub.startRoom(hostJoined.RoomID)
	hostStart := readUntilType(t, host, "match_start")
	readUntilType(t, guest, "match_start")
	readySockets(t, host, guest)
	botID, botMaxHP := rosterBot(t, hostStart)

	hub.mu.Lock()
	room := hub.rooms[hostJoined.RoomID]
	hostClient := findRoomPlayerLocked(room, hostWelcome.ID)
	hostSlot := roomSlotOf(room, hostClient)
	hub.mu.Unlock()

	// The host is alive and simulating.
	sendTestBotState(t, host, botID, botMaxHP, 1.0, 10.0)
	snapshot := readTestBotState(t, guest, botID)
	if math.Abs(snapshot.X-1.0) > 0.01 {
		t.Fatalf("guest did not see the host's bot: %+v", snapshot)
	}

	// The host's tab hangs: the socket stays open, the page stops sending.
	// The guest keeps playing, and his state packets prove who is alive.
	for step := 0; step < 15; step++ {
		if err := guest.WriteJSON(map[string]any{
			"type": "state", "x": 3.0, "y": 0.76, "z": 5.0, "rotation": 0.0,
		}); err != nil {
			t.Fatalf("guest state: %v", err)
		}
		time.Sleep(100 * time.Millisecond)
	}

	// The role must have moved to the only player with fresh traffic.
	changed := readUntilType(t, guest, "host_changed")
	if changed.ID != guestWelcome.ID {
		t.Fatalf("host role did not move to the active guest: %+v", changed)
	}
	oldHostView := readUntilType(t, host, "host_changed")
	if oldHostView.ID != guestWelcome.ID {
		t.Fatalf("the silent host was not told about the new host: %+v", oldHostView)
	}

	// The guest, now host, restarts the simulation: the old host's socket is
	// still open, so he must see the bots move again too.
	sendTestBotState(t, guest, botID, botMaxHP, 5.0, 12.0)
	for _, view := range []struct {
		conn *websocket.Conn
	}{{host}, {guest}} {
		snapshot := readTestBotState(t, view.conn, botID)
		if math.Abs(snapshot.X-5.0) > 0.01 || math.Abs(snapshot.Z-12.0) > 0.01 {
			t.Fatalf("bots did not resume after the silent-host migration: %+v", snapshot)
		}
	}

	// The hung host keeps his slot: he is not a ghost and no bot took his place.
	hub.mu.Lock()
	humans := room.humanCount
	hostStillSeated := room.players[hostSlot] == hostClient
	ghosts := len(room.ghosts)
	noBotInSlot := room.bots[hostSlot] == nil
	newHostID := room.hostID
	hub.mu.Unlock()
	if humans != 2 || !hostStillSeated || ghosts != 0 || !noBotInSlot {
		t.Fatalf("the hung host lost his slot: humans=%d seated=%v ghosts=%d bot=%v",
			humans, hostStillSeated, ghosts, !noBotInSlot)
	}
	if newHostID != guestWelcome.ID {
		t.Fatalf("server host is %d, want the active guest %d", newHostID, guestWelcome.ID)
	}
}

// TestSilentHostMigrationPicksFreshestPlayer pins the watchdog's choice: the
// role goes to the player with the freshest traffic, an already-silent
// candidate is skipped, and with nobody else alive the role stays put instead
// of landing on a second hung client.
func TestSilentHostMigrationPicksFreshestPlayer(t *testing.T) {
	hub := newWebSocketHub(nil)
	hub.hostSilence = time.Second
	host := newTestClient(1, 0, 0, 0)
	stale := newTestClient(2, 1, 0, 0)
	fresh := newTestClient(3, 0, 0, 0)
	room := newTestRoom(host, stale, fresh)
	for _, client := range []*wsClient{host, stale, fresh} {
		client.joined = true
	}
	hub.rooms[room.id] = room
	now := time.Now()
	host.lastSeen = now.Add(-10 * time.Second)
	stale.lastSeen = now.Add(-2 * time.Second)
	fresh.lastSeen = now.Add(-100 * time.Millisecond)

	hub.noteActivity(fresh)

	if room.hostID != fresh.id {
		t.Fatalf("host role went to %d, want the fresh player %d", room.hostID, fresh.id)
	}
	found := false
	for _, message := range collectMessages(t, fresh) {
		if message.Type == "host_changed" && message.ID == fresh.id {
			found = true
		}
	}
	if !found {
		t.Fatal("the new host was not told about the migration")
	}

	// Nobody else is alive: the role must stay with the silent host rather
	// than move to another hung client.
	lonely := newTestClient(11, 0, 0, 0)
	otherHung := newTestClient(12, 1, 0, 0)
	room2 := newTestRoom(lonely, otherHung)
	room2.id = 2
	lonely.roomID = 2
	otherHung.roomID = 2
	for _, client := range []*wsClient{lonely, otherHung} {
		client.joined = true
	}
	hub.rooms[room2.id] = room2
	lonely.lastSeen = now.Add(-10 * time.Second)
	otherHung.lastSeen = now.Add(-10 * time.Second)

	hostChanged, shellReset, roster := migrateSilentHostLocked(room2, lonely, now, time.Second)
	if hostChanged != nil || shellReset != nil || roster != nil || room2.hostID != lonely.id {
		t.Fatalf("the role must not move to another silent client: host=%d packets=%v/%v",
			room2.hostID, hostChanged, shellReset)
	}
}

// TestSilentHostHandoverSendsCanonicalBotRoster is the "bots are different and
// there are more of them than there should be" regression. When the silent
// host hands the role over, the broadcast must carry the canonical bot roster
// (one entry per bot slot, ids stable at -(slot+1)) together with host_changed.
// The promoted client adopts exactly these bodies; without the roster it built
// its own copy next to the running ones.
func TestSilentHostHandoverSendsCanonicalBotRoster(t *testing.T) {
	hub := newWebSocketHub(nil)
	hub.hostSilence = 300 * time.Millisecond
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	host := dialTestClient(t, server.URL)
	guest := dialTestClient(t, server.URL)
	readUntilType(t, host, "welcome")
	readUntilType(t, guest, "welcome")
	hostJoined, _ := joinPair(t, host, guest, 111, 112)
	hub.startRoom(hostJoined.RoomID)
	readUntilType(t, host, "match_start")
	readUntilType(t, guest, "match_start")
	readySockets(t, host, guest)

	// Move the bots so the roster is a live snapshot and not the spawn row.
	hub.mu.Lock()
	room := hub.rooms[hostJoined.RoomID]
	want := map[int64]int{}
	for slot := 0; slot < roomSlots; slot++ {
		if bot := room.bots[slot]; bot != nil {
			bot.x = float64(slot) + 1.5
			bot.z = -float64(slot) - 2.5
			want[bot.id] = slot
		}
	}
	hub.mu.Unlock()
	if len(want) == 0 {
		t.Fatal("the room has no bots to hand over")
	}

	// The host's tab hangs; the guest keeps talking and becomes the host.
	for step := 0; step < 6; step++ {
		if err := guest.WriteJSON(map[string]any{
			"type": "state", "x": 1.0, "y": 0.76, "z": 2.0, "rotation": 0.0,
		}); err != nil {
			t.Fatalf("guest state: %v", err)
		}
		time.Sleep(80 * time.Millisecond)
	}

	changed := readUntilType(t, guest, "host_changed")
	if changed.ID == 0 {
		t.Fatalf("the promoted guest never got host_changed: %+v", changed)
	}
	roster := readUntilType(t, guest, "bot_roster")
	if roster.Type != "bot_roster" {
		t.Fatalf("the handover did not carry a bot_roster: %+v", roster)
	}
	if len(roster.Bots) != len(want) {
		t.Fatalf("roster has %d bots, want %d", len(roster.Bots), len(want))
	}
	seen := map[int64]bool{}
	seenSlot := map[int]bool{}
	for _, bot := range roster.Bots {
		if seen[bot.ID] {
			t.Fatalf("duplicate bot id %d in the handover roster", bot.ID)
		}
		seen[bot.ID] = true
		slot, ok := want[bot.ID]
		if !ok {
			t.Fatalf("roster carries an unknown bot id %d", bot.ID)
		}
		if bot.Slot != slot {
			t.Fatalf("bot %d reported slot %d, want %d", bot.ID, bot.Slot, slot)
		}
		if seenSlot[bot.Slot] {
			t.Fatalf("two bots share slot %d", bot.Slot)
		}
		seenSlot[bot.Slot] = true
		// The id is the slot key the client adopts by: -(slot+1).
		if bot.ID != -int64(bot.Slot+1) {
			t.Fatalf("bot id %d does not match slot %d", bot.ID, bot.Slot)
		}
		if math.Abs(bot.X-(float64(slot)+1.5)) > 0.01 {
			t.Fatalf("roster lost the live bot position: %+v", bot)
		}
	}
}

// TestBotFromExpiredSlotJoinsTheTick pins the grace expiry half: once the
// window runs out the slot becomes a bot, and that bot immediately joins the
// host's tick — the relay accepts and rebroadcasts it.
func TestBotFromExpiredSlotJoinsTheTick(t *testing.T) {
	hub := newWebSocketHub(nil)
	hub.grace = 120 * time.Millisecond
	host := newTestClient(1, 0, 0, 0)
	guest := newTestClient(2, 1, 4, 5)
	guest.playerID = 102
	guest.joined = true
	guest.name = "Мирра"
	guest.hp = 410
	room := newTestRoom(host, guest)
	host.joined = true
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
		return room.bots[1] != nil
	})
	if room.bots[1] == nil {
		t.Fatal("expired slot must be replaced by a bot")
	}

	// The replacement bot must join the host's tick at once: the relay
	// accepts its id and rebroadcasts the movement.
	newBotID := room.bots[1].id
	hub.relayBotStates(host, wsIncoming{Bots: []wsBotSnapshot{{
		ID: newBotID, X: 7.0, Y: 0.76, Z: -3.0, Rotation: 0.0, Alive: true,
	}}})
	if room.bots[1].x != 7.0 || !room.bots[1].movedSinceLog {
		t.Fatalf("replacement bot did not join the tick: %+v", room.bots[1])
	}
	relayed := false
	for _, message := range collectMessages(t, host) {
		if message.Type != "bot_states" {
			continue
		}
		for index := range message.Bots {
			if message.Bots[index].ID == newBotID && math.Abs(message.Bots[index].X-7.0) < 0.01 {
				relayed = true
			}
		}
	}
	if !relayed {
		t.Fatal("the replacement bot's state was not rebroadcast to the room")
	}
}

// TestBotRelayMarksMovementForHeartbeat pins what "moved" means: a relayed
// snapshot in the same spot does not count, a real position change does.
func TestBotRelayMarksMovementForHeartbeat(t *testing.T) {
	hub := newWebSocketHub(nil)
	host := newTestClient(1, 0, 0, 0)
	room := newTestRoom(host)
	hub.rooms[room.id] = room
	room.bots[3] = &wsBot{id: -4, x: 1, y: 0.76, z: 1, alive: true, maxHP: 100, hp: 100}

	hub.relayBotStates(host, wsIncoming{Bots: []wsBotSnapshot{{
		ID: -4, X: 1, Y: 0.76, Z: 1, Rotation: 0, Alive: true,
	}}})
	if room.bots[3].movedSinceLog {
		t.Fatal("a bot standing still must not count as moving")
	}
	hub.relayBotStates(host, wsIncoming{Bots: []wsBotSnapshot{{
		ID: -4, X: 2, Y: 0.76, Z: 1.5, Rotation: 0.1, Alive: true,
	}}})
	if !room.bots[3].movedSinceLog {
		t.Fatal("a bot that changed position must be counted as moving")
	}
}

// TestBotTickDebugLogHeartbeat pins the debug line the production freeze
// report needed: one line per period, moved counts the bots that moved
// since the previous line, and the flags are cleared by the line itself.
func TestBotTickDebugLogHeartbeat(t *testing.T) {
	hub := newWebSocketHub(nil)
	host := newTestClient(1, 0, 0, 0)
	room := newTestRoom(host)
	hub.rooms[room.id] = room
	room.bots[3] = &wsBot{id: -4, x: 1, z: 1, alive: true}
	room.bots[4] = &wsBot{id: -5, x: 2, z: 2, alive: true}

	var buffer bytes.Buffer
	logTarget := &buffer
	setLogOutput(t, logTarget)

	now := time.Now()
	hub.logBotTickLocked(room, now)
	if !strings.Contains(buffer.String(), "[WS] bots tick room=1 bots=2 moved=0") {
		t.Fatalf("first heartbeat is wrong: %q", buffer.String())
	}

	buffer.Reset()
	room.bots[3].movedSinceLog = true
	hub.logBotTickLocked(room, now.Add(time.Second))
	if buffer.Len() != 0 {
		t.Fatalf("heartbeat must stay silent inside the period: %q", buffer.String())
	}
	hub.logBotTickLocked(room, now.Add(2*wsBotTickLogPeriod))
	if !strings.Contains(buffer.String(), "[WS] bots tick room=1 bots=2 moved=1") {
		t.Fatalf("second heartbeat is wrong: %q", buffer.String())
	}
	if room.bots[3].movedSinceLog {
		t.Fatal("the heartbeat must clear the moved flags it reported")
	}
}

// setLogOutput captures the log for one test and restores it after.
func setLogOutput(t *testing.T, target *bytes.Buffer) {
	t.Helper()
	log.SetOutput(target)
	t.Cleanup(func() {
		log.SetOutput(os.Stderr)
	})
}
