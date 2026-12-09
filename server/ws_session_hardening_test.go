package main

import (
	"context"
	"database/sql"
	"database/sql/driver"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/gorilla/websocket"
)

// --- fake session database -------------------------------------------------

// sessionTestDriver is a minimal database/sql driver for the join path. It
// answers the three queries a join makes (session token, moderation flags,
// novice profile) and can be switched to "database is down": every query then
// fails, exactly like a dead PostgreSQL.
type sessionTestDriver struct {
	fail  atomic.Bool
	token atomic.Value // string
}

func (d *sessionTestDriver) Open(string) (driver.Conn, error) {
	return &sessionTestConn{driver: d}, nil
}

type sessionTestConn struct {
	driver *sessionTestDriver
}

func (c *sessionTestConn) Prepare(string) (driver.Stmt, error) {
	return nil, errors.New("prepare is not used by this test driver")
}

func (c *sessionTestConn) Close() error { return nil }

func (c *sessionTestConn) Begin() (driver.Tx, error) {
	return nil, errors.New("transactions are not used by this test driver")
}

func (c *sessionTestConn) QueryContext(_ context.Context, query string, _ []driver.NamedValue) (driver.Rows, error) {
	if c.driver.fail.Load() {
		return nil, errors.New("database is down")
	}
	switch {
	case strings.Contains(query, "session_token"):
		token, _ := c.driver.token.Load().(string)
		return &sessionTestRows{columns: []string{"token"}, values: [][]driver.Value{{token}}}, nil
	case strings.Contains(query, "nickname_hidden"):
		// nickname, hidden, banned, ban_reason
		return &sessionTestRows{
			columns: []string{"nickname", "hidden", "banned", "reason"},
			values:  [][]driver.Value{{"", false, false, ""}},
		}, nil
	case strings.Contains(query, "novice"):
		// novice, matches_played
		return &sessionTestRows{
			columns: []string{"novice", "matches_played"},
			values:  [][]driver.Value{{false, int64(0)}},
		}, nil
	}
	return nil, fmt.Errorf("unexpected session query: %s", query)
}

type sessionTestRows struct {
	columns []string
	values  [][]driver.Value
	index   int
}

func (r *sessionTestRows) Columns() []string { return r.columns }
func (r *sessionTestRows) Close() error      { return nil }

func (r *sessionTestRows) Next(dest []driver.Value) error {
	if r.index >= len(r.values) {
		return io.EOF
	}
	copy(dest, r.values[r.index])
	r.index++
	return nil
}

func openSessionTestDB(t *testing.T, token string) (*sql.DB, *sessionTestDriver) {
	t.Helper()
	d := &sessionTestDriver{}
	d.token.Store(token)
	name := fmt.Sprintf("session-test-%p", d)
	sql.Register(name, d)
	db, err := sql.Open(name, "")
	if err != nil {
		t.Fatalf("open fake session db: %v", err)
	}
	t.Cleanup(func() { _ = db.Close() })
	return db, d
}

// --- socket helpers --------------------------------------------------------

func readNextMessage(t *testing.T, conn *websocket.Conn, timeout time.Duration) wsOutgoing {
	t.Helper()
	_ = conn.SetReadDeadline(time.Now().Add(timeout))
	var message wsOutgoing
	if err := conn.ReadJSON(&message); err != nil {
		t.Fatalf("read next packet: %v", err)
	}
	return message
}

func writeJoin(t *testing.T, conn *websocket.Conn, payload map[string]any) {
	t.Helper()
	if err := conn.WriteJSON(payload); err != nil {
		t.Fatalf("write join: %v", err)
	}
}

// startLiveSoloRoom joins one socket into a room and drives it through the
// loading phase, so the room is live and the player holds a real combat slot.
func startLiveSoloRoom(t *testing.T, hub *wsHub, conn *websocket.Conn, playerID int64, token string) wsOutgoing {
	t.Helper()
	payload := map[string]any{
		"type": "join", "name": "Solo", "class": 0, "class_name": "warrior", "player_id": playerID,
	}
	if token != "" {
		payload["token"] = token
	}
	writeJoin(t, conn, payload)
	joined := readUntilType(t, conn, "room_joined")
	hub.startRoom(joined.RoomID)
	start := readUntilType(t, conn, "match_start")
	if err := conn.WriteJSON(map[string]any{"type": "client_ready"}); err != nil {
		t.Fatalf("client_ready: %v", err)
	}
	_ = readUntilType(t, conn, "match_begin")
	return start
}

// --- 1. fail-closed session ------------------------------------------------

// A database error must reject the join instead of opening the match to any
// player_id with any token (the audited fail-open branch). Before the fix this
// exact scenario produced room_joined.
func TestJoinFailsClosedWhenSessionDatabaseIsDown(t *testing.T) {
	db, sqlDriver := openSessionTestDB(t, "real-token")
	sqlDriver.fail.Store(true)
	hub := newWebSocketHub(db)
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	conn := dialTestClient(t, server.URL)
	_ = readUntilType(t, conn, "welcome")
	writeJoin(t, conn, map[string]any{
		"type": "join", "name": "Attacker", "class": 0, "class_name": "warrior",
		"player_id": 502, "token": "garbage",
	})
	message := readNextMessage(t, conn, 3*time.Second)
	if message.Type != "error" || message.Error != "invalid_session" {
		t.Fatalf("join during a database outage was not rejected: %+v", message)
	}

	hub.mu.Lock()
	rooms := len(hub.rooms)
	hub.mu.Unlock()
	if rooms != 0 {
		t.Fatalf("rejected join created %d room(s)", rooms)
	}
}

// The narrow exception: a player whose slot is already parked in the grace
// window may still resume while the database is down, but only with the exact
// token its socket joined with. A wrong token must stay rejected.
func TestResumeSurvivesSessionDatabaseOutageOnlyWithTheKeptToken(t *testing.T) {
	db, sqlDriver := openSessionTestDB(t, "token-601")
	hub := newWebSocketHub(db)
	hub.grace = 5 * time.Second
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	first := dialTestClient(t, server.URL)
	_ = readUntilType(t, first, "welcome")
	joined := startLiveSoloRoom(t, hub, first, 601, "token-601")

	// Suspend the tab: the socket dies without a leave and the slot is parked.
	_ = first.Close()
	waitForGrace(t, 3*time.Second, "grace slot", func() bool {
		hub.mu.Lock()
		defer hub.mu.Unlock()
		room := hub.rooms[joined.RoomID]
		return room != nil && room.ghosts[601] != nil
	})

	sqlDriver.fail.Store(true)

	wrong := dialTestClient(t, server.URL)
	_ = readUntilType(t, wrong, "welcome")
	writeJoin(t, wrong, map[string]any{
		"type": "join", "name": "Solo", "class": 0, "class_name": "warrior",
		"player_id": 601, "token": "not-the-token", "resume": true, "room_id": joined.RoomID,
	})
	if message := readNextMessage(t, wrong, 3*time.Second); message.Type != "error" || message.Error != "invalid_session" {
		t.Fatalf("resume with a foreign token was not rejected: %+v", message)
	}

	right := dialTestClient(t, server.URL)
	_ = readUntilType(t, right, "welcome")
	writeJoin(t, right, map[string]any{
		"type": "join", "name": "Solo", "class": 0, "class_name": "warrior",
		"player_id": 601, "token": "token-601", "resume": true, "room_id": joined.RoomID,
	})
	resumed := readUntilType(t, right, "match_start")
	if !resumed.Resumed || resumed.RoomID != joined.RoomID {
		t.Fatalf("legitimate resume was lost during a database outage: %+v", resumed)
	}
}

// --- 2. one account, one slot ---------------------------------------------

// Same account again, but now from the waiting lobby: last login wins there
// too. The second socket is seated in a fresh room, the first one is told why
// it was kicked, and the account still holds exactly one slot.
func TestSecondJoinForSameAccountKeepsOneSlot(t *testing.T) {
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
	secondJoined := readNextMessage(t, second, 3*time.Second)
	if secondJoined.Type != "room_joined" {
		t.Fatalf("the second socket of the account was not seated: %+v", secondJoined)
	}
	if kicked := readUntilType(t, first, "session_taken_over"); kicked.RoomID != firstJoined.RoomID {
		t.Fatalf("the first socket was not told about the takeover: %+v", kicked)
	}
	waitSocketClosed(t, first)

	hub.mu.Lock()
	defer hub.mu.Unlock()
	if hub.rooms[firstJoined.RoomID] != nil {
		t.Fatal("the emptied waiting room survived the takeover")
	}
	if secondJoined.RoomID == firstJoined.RoomID {
		t.Fatalf("the new socket reused the deleted room %d", firstJoined.RoomID)
	}
	room := hub.rooms[secondJoined.RoomID]
	if room == nil || room.state != "waiting" || room.humanCount != 1 {
		t.Fatalf("new socket is not alone in a fresh waiting room: %+v", room)
	}
	slots := 0
	for slot := 0; slot < roomSlots; slot++ {
		if player := room.players[slot]; player != nil && player.playerID == 777 {
			slots++
		}
	}
	if slots != 1 {
		t.Fatalf("account 777 holds %d slots, want 1", slots)
	}
	if _, exists := hub.clients[firstJoined.ID]; exists {
		t.Fatal("the evicted socket is still in hub.clients")
	}
	if _, exists := hub.clients[secondJoined.ID]; !exists {
		t.Fatal("the new socket is not in hub.clients")
	}
}

// The normal reconnect: the socket is gone, the slot is in the grace window,
// and the same player_id comes back with resume. It must keep exactly one slot
// and recover its state.
func TestResumeSameAccountKeepsOneSlot(t *testing.T) {
	hub := newWebSocketHub(nil)
	hub.grace = 5 * time.Second
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	first := dialTestClient(t, server.URL)
	_ = readUntilType(t, first, "welcome")
	joined := startLiveSoloRoom(t, hub, first, 888, "")

	hub.mu.Lock()
	room := hub.rooms[joined.RoomID]
	owner := room.players[0]
	owner.hp = 321
	owner.maxHP = 900
	hub.mu.Unlock()

	_ = first.Close()
	waitForGrace(t, 3*time.Second, "grace slot 888", func() bool {
		hub.mu.Lock()
		defer hub.mu.Unlock()
		return room.ghosts[888] != nil
	})

	resumed := dialTestClient(t, server.URL)
	_ = readUntilType(t, resumed, "welcome")
	writeJoin(t, resumed, map[string]any{
		"type": "join", "name": "Solo", "class": 0, "class_name": "warrior",
		"player_id": 888, "resume": true, "room_id": joined.RoomID,
	})
	start := readUntilType(t, resumed, "match_start")
	if !start.Resumed || start.HP != 321 {
		t.Fatalf("resume did not restore the kept slot: %+v", start)
	}

	hub.mu.Lock()
	defer hub.mu.Unlock()
	slots := 0
	for slot := 0; slot < roomSlots; slot++ {
		if player := room.players[slot]; player != nil && player.playerID == 888 {
			slots++
		}
	}
	if slots != 1 || room.humanCount != 1 || len(room.ghosts) != 0 {
		t.Fatalf("resume left the room wrong: slots=%d humans=%d ghosts=%d",
			slots, room.humanCount, len(room.ghosts))
	}
}

// A phone that wakes up reconnects before the server notices the old socket is
// dead. The browser already abandoned it, so resume must take the seat over
// instead of being rejected as a duplicate.
func TestResumeTakesOverAbandonedLiveSocket(t *testing.T) {
	hub := newWebSocketHub(nil)
	hub.grace = 5 * time.Second
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	old := dialTestClient(t, server.URL)
	_ = readUntilType(t, old, "welcome")
	joined := startLiveSoloRoom(t, hub, old, 999, "")

	// The old socket stays connected server-side on purpose: no close, no FIN.
	reconnect := dialTestClient(t, server.URL)
	_ = readUntilType(t, reconnect, "welcome")
	writeJoin(t, reconnect, map[string]any{
		"type": "join", "name": "Solo", "class": 0, "class_name": "warrior",
		"player_id": 999, "resume": true, "room_id": joined.RoomID,
	})
	start := readUntilType(t, reconnect, "match_start")
	if !start.Resumed || start.RoomID != joined.RoomID {
		t.Fatalf("resume did not take over the abandoned socket: %+v", start)
	}

	hub.mu.Lock()
	room := hub.rooms[joined.RoomID]
	slots, humans := 0, 0
	if room != nil {
		humans = room.humanCount
		for slot := 0; slot < roomSlots; slot++ {
			if player := room.players[slot]; player != nil && player.playerID == 999 {
				slots++
			}
		}
	}
	hub.mu.Unlock()
	if room == nil || slots != 1 || humans != 1 {
		t.Fatalf("takeover left the room wrong: slots=%d humans=%d", slots, humans)
	}

	// The old socket is cut off by the server.
	_ = old.SetReadDeadline(time.Now().Add(2 * time.Second))
	var lastErr error
	for {
		var message wsOutgoing
		lastErr = old.ReadJSON(&message)
		if lastErr != nil {
			break
		}
	}
	if netErr, ok := lastErr.(net.Error); ok && netErr.Timeout() {
		t.Fatal("abandoned socket is still alive after the takeover")
	}
}

// --- 3. per-connection budget for shell_state and attack -------------------

// TestCombatPacketBudget pins the second per-connection budget: the legitimate
// host (10 Hz shell_state plus a few swings/s) is never throttled, a runaway
// loop is cut at the cap, and the state/bot_states bucket stays independent so
// one flood cannot starve the other group.
func TestCombatPacketBudget(t *testing.T) {
	client := &wsClient{}
	now := time.Now()
	allowed := 0
	for index := 0; index < 200; index++ {
		if client.allowCombatPacket(now) {
			allowed++
		}
	}
	if allowed != wsCombatPacketsPerSecond {
		t.Fatalf("first second allowed %d combat packets, want %d", allowed, wsCombatPacketsPerSecond)
	}
	if client.allowCombatPacket(now) {
		t.Fatal("combat packet over the budget was allowed")
	}
	if allowed := client.allowCombatPacket(now.Add(time.Second)); !allowed {
		t.Fatal("the combat budget did not reset on the next second")
	}

	// A legitimate host: 10 Hz shell_state + 4 attacks/s for ten seconds.
	steady := &wsClient{}
	start := time.Now()
	for second := 0; second < 10; second++ {
		at := start.Add(time.Duration(second) * time.Second)
		for packet := 0; packet < 14; packet++ {
			if !steady.allowCombatPacket(at) {
				t.Fatalf("legitimate combat packet %d in second %d was dropped", packet, second)
			}
		}
	}

	// Separate buckets: a state flood must not consume the combat budget.
	separate := &wsClient{}
	for index := 0; index < 200; index++ {
		_ = separate.allowHotPacket(now)
	}
	if !separate.allowCombatPacket(now) {
		t.Fatal("state flood starved the combat budget")
	}
}

// A flood of shell_state and attack must not be relayed in full. The flood is
// sent by the host (shell_state is host-authoritative), counted on the guest.
// The guest must keep receiving normal traffic afterwards, and a new window
// must accept traffic again: the flooder's socket is throttled, not closed.
func TestShellAndAttackFloodIsCappedPerConnection(t *testing.T) {
	// Kept as a literal so the same test also builds against the pre-fix
	// server; the production constant is wsCombatPacketsPerSecond.
	const combatCap = 60
	if combatCap != wsCombatPacketsPerSecond {
		t.Fatalf("test cap %d does not match the server cap %d", combatCap, wsCombatPacketsPerSecond)
	}
	hub := newWebSocketHub(nil)
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	host := dialTestClient(t, server.URL)
	guest := dialTestClient(t, server.URL)
	_ = readUntilType(t, host, "welcome")
	_ = readUntilType(t, guest, "welcome")
	hostJoined, guestJoined := joinPair(t, host, guest, 301, 302)
	hub.startRoom(hostJoined.RoomID)
	_ = readUntilType(t, host, "match_start")
	_ = readUntilType(t, guest, "match_start")
	readySockets(t, host, guest)

	var shellRelayed, attackRelayed, guestStateRelayed atomic.Int64
	var readerWait sync.WaitGroup
	_ = host.SetReadDeadline(time.Time{})
	_ = guest.SetReadDeadline(time.Time{})
	readerWait.Add(2)
	go func() {
		defer readerWait.Done()
		for {
			var message wsOutgoing
			if err := guest.ReadJSON(&message); err != nil {
				return
			}
			switch message.Type {
			case "shell_state":
				// shell_state has no sender id; it is the room's single shell.
				if message.RoomID == hostJoined.RoomID {
					shellRelayed.Add(1)
				}
			case "attack":
				if message.ID == hostJoined.ID {
					attackRelayed.Add(1)
				}
			}
		}
	}()
	go func() {
		defer readerWait.Done()
		for {
			var message wsOutgoing
			if err := host.ReadJSON(&message); err != nil {
				return
			}
			if message.Type == "state" && message.ID == guestJoined.ID {
				guestStateRelayed.Add(1)
			}
		}
	}()
	defer func() {
		// Closing the sockets ends both readers; do not assert on their exit.
		_ = guest.Close()
		_ = host.Close()
		readerWait.Wait()
	}()

	for index := 0; index < 1000; index++ {
		if err := host.WriteJSON(map[string]any{
			"type": "shell_state",
			"shell": map[string]any{
				"alive": true, "x": 1.0, "y": 0.5, "z": 2.0, "phase": "idle", "timer": 0.0,
			},
		}); err != nil {
			t.Fatalf("shell_state flood write %d: %v", index, err)
		}
	}
	time.Sleep(1100 * time.Millisecond)
	shellFirst := shellRelayed.Load()

	for index := 0; index < 1000; index++ {
		if err := host.WriteJSON(map[string]any{
			"type": "attack", "attack_type": "auto", "target_id": 0, "x": 1.0, "y": 0.76, "z": 2.0,
		}); err != nil {
			t.Fatalf("attack flood write %d: %v", index, err)
		}
	}
	time.Sleep(1100 * time.Millisecond)
	attackFirst := attackRelayed.Load()

	if shellFirst <= 0 || attackFirst <= 0 {
		t.Fatalf("flood was dropped too early: shell=%d attack=%d", shellFirst, attackFirst)
	}
	t.Logf("AFTER 1000 shell_state -> relayed=%d ; 1000 attack -> relayed=%d (cap %d/s)",
		shellFirst, attackFirst, combatCap)
	if shellFirst > combatCap {
		t.Fatalf("shell_state flood leaked: %d relayed in one window, cap %d", shellFirst, combatCap)
	}
	if attackFirst > combatCap {
		t.Fatalf("attack flood leaked: %d relayed in one window, cap %d", attackFirst, combatCap)
	}

	// The flooder is throttled, not disconnected, and the next window accepts
	// its traffic again.
	if err := host.WriteJSON(map[string]any{
		"type": "attack", "attack_type": "auto", "target_id": 0, "x": 1.0, "y": 0.76, "z": 2.0,
	}); err != nil {
		t.Fatalf("attack after the flood window: %v", err)
	}
	deadline := time.Now().Add(2 * time.Second)
	for time.Now().Before(deadline) && attackRelayed.Load() <= attackFirst {
		time.Sleep(20 * time.Millisecond)
	}
	if attackRelayed.Load() <= attackFirst {
		t.Fatal("attack after the flood window was not relayed; the socket was cut instead of throttled")
	}

	// Other clients are unaffected: normal traffic from the guest still
	// reaches the host, and a fresh client can still connect.
	if err := guest.WriteJSON(map[string]any{
		"type": "state", "x": 2.0, "y": 0.76, "z": 20.0, "rotation": 0.0,
	}); err != nil {
		t.Fatalf("guest state after the flood: %v", err)
	}
	deadline = time.Now().Add(2 * time.Second)
	for time.Now().Before(deadline) && guestStateRelayed.Load() == 0 {
		time.Sleep(20 * time.Millisecond)
	}
	if guestStateRelayed.Load() == 0 {
		t.Fatal("guest traffic was lost while the host flooded")
	}

	fresh := dialTestClient(t, server.URL)
	_ = readUntilType(t, fresh, "welcome")
}
