package main

import (
	"bytes"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/gorilla/websocket"
)

type lateSlotSetup struct {
	roomID       int64
	lateSlot     int
	botID        int64
	lateSocketID int64
}

// joinLateSlot starts a two-human loading room and lets the loading window
// expire with only the host ready. The target account stays in room.late while
// a bot owns its slot: the moderator's "minimised during loading" scenario.
func joinLateSlot(t *testing.T, hub *wsHub, serverURL string, hostPlayerID, latePlayerID int64) (*websocket.Conn, *websocket.Conn, lateSlotSetup) {
	t.Helper()
	host := dialTestClient(t, serverURL)
	late := dialTestClient(t, serverURL)
	_ = readUntilType(t, host, "welcome")
	_ = readUntilType(t, late, "welcome")
	hostJoined := joinWaitingRoom(t, host, hostPlayerID, "Host", "warrior")
	lateJoined := joinWaitingRoom(t, late, latePlayerID, "Late", "mage")
	if lateJoined.RoomID != hostJoined.RoomID {
		t.Fatalf("setup: accounts split across rooms %d and %d", hostJoined.RoomID, lateJoined.RoomID)
	}
	hub.startRoom(hostJoined.RoomID)
	_ = readUntilType(t, host, "match_start")
	_ = readUntilType(t, late, "match_start")
	if err := host.WriteJSON(map[string]any{"type": "client_ready"}); err != nil {
		t.Fatalf("host ready: %v", err)
	}
	_ = readUntilTypeWithin(t, host, "match_begin", 3*time.Second)
	waitRoomState(t, hub, hostJoined.RoomID, "live", 3*time.Second)
	waitForGrace(t, 3*time.Second, "late slot", func() bool {
		hub.mu.Lock()
		defer hub.mu.Unlock()
		room := hub.rooms[hostJoined.RoomID]
		return room != nil && room.late[lateJoined.ID] != nil
	})

	setup := lateSlotSetup{roomID: hostJoined.RoomID, lateSocketID: lateJoined.ID}
	hub.mu.Lock()
	room := hub.rooms[hostJoined.RoomID]
	setup.lateSlot = room.late[lateJoined.ID].lateSlot
	if bot := room.bots[setup.lateSlot]; bot != nil {
		setup.botID = bot.id
	}
	hub.mu.Unlock()
	if setup.botID == 0 {
		t.Fatalf("setup: no bot in the late slot %d", setup.lateSlot)
	}
	return host, late, setup
}

// An explicit resume from a second device finds the account in room.late of a
// live match. It must take the same bot slot over (match_takeover with the bot
// id and the live state), the old socket must be told why it was kicked, and
// the room must keep one slot per account without answering already_in_match.
func TestSecondJoinTakesOverLateSlot(t *testing.T) {
	var logBuf bytes.Buffer
	setLogOutput(t, &logBuf)

	hub := newWebSocketHub(nil)
	hub.loadingTimeout = 250 * time.Millisecond
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	host, late, setup := joinLateSlot(t, hub, server.URL, 6201, 6202)

	// Live state only the bot has: the takeover has to carry it over.
	hub.mu.Lock()
	room := hub.rooms[setup.roomID]
	bot := room.bots[setup.lateSlot]
	bot.hp = 555
	bot.maxHP = 900
	bot.x, bot.z = 4.25, -6.5
	hub.mu.Unlock()

	second := dialTestClient(t, server.URL)
	welcome := readUntilType(t, second, "welcome")
	writeJoin(t, second, map[string]any{
		"type": "join", "name": "Late New", "class": 1, "class_name": "mage", "player_id": 6202,
		"resume": true,
	})
	takeover := readNextMessage(t, second, 3*time.Second)
	if takeover.Type != "match_takeover" {
		t.Fatalf("the second device did not take the late slot over: %+v", takeover)
	}
	if takeover.RoomID != setup.roomID || takeover.Slot != setup.lateSlot || takeover.BotID != setup.botID {
		t.Fatalf("late takeover room=%d slot=%d bot=%d, want %d/%d/%d",
			takeover.RoomID, takeover.Slot, takeover.BotID, setup.roomID, setup.lateSlot, setup.botID)
	}
	if takeover.ID != welcome.ID || takeover.AccountID != 6202 {
		t.Fatalf("late takeover identity: id=%d account=%d, want socket %d/account 6202",
			takeover.ID, takeover.AccountID, welcome.ID)
	}
	if takeover.HP != 555 || takeover.MaxHP != 900 || takeover.X != 4.25 || takeover.Z != -6.5 {
		t.Fatalf("late takeover lost the bot state: hp=%.0f max=%.0f x=%.2f z=%.2f",
			takeover.HP, takeover.MaxHP, takeover.X, takeover.Z)
	}
	if takeover.StartAtMS <= takeover.ServerNowMS {
		t.Fatalf("late takeover has no start delay: start_at=%d now=%d",
			takeover.StartAtMS, takeover.ServerNowMS)
	}
	ownRows := 0
	for _, player := range takeover.MatchPlayers {
		if player.ID == setup.botID {
			t.Fatalf("the taken-over bot is still in the roster: %+v", player)
		}
		if player.AccountID != 6202 {
			continue
		}
		ownRows++
		if player.Bot || player.ID != welcome.ID || player.Slot != setup.lateSlot {
			t.Fatalf("the account is not seated as one human in the bot slot: %+v", player)
		}
	}
	if ownRows != 1 {
		t.Fatalf("the takeover roster shows the account %d times, want 1", ownRows)
	}

	kicked := readUntilType(t, late, "session_taken_over")
	if kicked.RoomID != setup.roomID || kicked.Reason != "another_device" {
		t.Fatalf("old late socket was not told about the takeover: %+v", kicked)
	}
	waitSocketClosed(t, late)

	// The other human follows the normal late-join packets: the bot roster
	// drops the taken-over bot and player_takeover names the new socket.
	roster := readUntilType(t, host, "bot_roster")
	for _, bot := range roster.Bots {
		if bot.ID == setup.botID {
			t.Fatalf("the taken-over bot is still in bot_roster: %+v", roster.Bots)
		}
	}
	others := readUntilType(t, host, "player_takeover")
	if others.ID != welcome.ID || others.AccountID != 6202 || others.BotID != setup.botID || others.Slot != setup.lateSlot {
		t.Fatalf("other clients got a wrong late player_takeover: %+v", others)
	}

	hub.mu.Lock()
	room = hub.rooms[setup.roomID]
	seated := room.players[setup.lateSlot]
	leftoverBot := room.bots[setup.lateSlot]
	lateEntries := len(room.late)
	humans := room.humanCount
	bots := 0
	for slot := 0; slot < roomSlots; slot++ {
		if room.bots[slot] != nil {
			bots++
		}
	}
	accountSlots := 0
	for slot := 0; slot < roomSlots; slot++ {
		if player := room.players[slot]; player != nil && player.playerID == 6202 {
			accountSlots++
		}
	}
	_, oldConnected := hub.clients[setup.lateSocketID]
	_, newConnected := hub.clients[welcome.ID]
	hub.mu.Unlock()
	if seated == nil || seated.id != welcome.ID || seated.playerID != 6202 {
		t.Fatalf("the bot slot was not given to the new socket: %+v", seated)
	}
	if leftoverBot != nil || lateEntries != 0 {
		t.Fatalf("late/bot state was not cleared: bots[%d]=%v late=%d", setup.lateSlot, leftoverBot, lateEntries)
	}
	if accountSlots != 1 || humans != 2 || bots != roomSlots-2 {
		t.Fatalf("room after late takeover: accountSlots=%d humans=%d bots=%d", accountSlots, humans, bots)
	}
	if oldConnected || !newConnected {
		t.Fatalf("hub.clients after late takeover: old=%v new=%v", oldConnected, newConnected)
	}

	logs := logBuf.String()
	if got := strings.Count(logs, "[WS] late takeover "); got != 1 {
		t.Fatalf("log has %d late takeover lines, want 1:\n%s", got, logs)
	}
	if got := strings.Count(logs, "[WS] takeover room="); got != 1 {
		t.Fatalf("log has %d bot takeovers, want 1:\n%s", got, logs)
	}
	if strings.Contains(logs, "already_in_match") {
		t.Fatalf("late takeover logged already_in_match:\n%s", logs)
	}
}

// Two late entries share the live room. Taking one account's slot over must not
// touch the other account's late entry, its bot or its socket.
func TestLateTakeoverLeavesOtherLateAccountAlone(t *testing.T) {
	hub := newWebSocketHub(nil)
	hub.loadingTimeout = 250 * time.Millisecond
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	host := dialTestClient(t, server.URL)
	lateA := dialTestClient(t, server.URL)
	lateB := dialTestClient(t, server.URL)
	_ = readUntilType(t, host, "welcome")
	_ = readUntilType(t, lateA, "welcome")
	_ = readUntilType(t, lateB, "welcome")
	hostJoined := joinWaitingRoom(t, host, 6401, "Host", "warrior")
	aJoined := joinWaitingRoom(t, lateA, 6402, "Late A", "mage")
	bJoined := joinWaitingRoom(t, lateB, 6403, "Late B", "fairy")
	if aJoined.RoomID != hostJoined.RoomID || bJoined.RoomID != hostJoined.RoomID {
		t.Fatalf("setup: accounts split across rooms %d/%d/%d", hostJoined.RoomID, aJoined.RoomID, bJoined.RoomID)
	}
	hub.startRoom(hostJoined.RoomID)
	_ = readUntilType(t, host, "match_start")
	_ = readUntilType(t, lateA, "match_start")
	_ = readUntilType(t, lateB, "match_start")
	if err := host.WriteJSON(map[string]any{"type": "client_ready"}); err != nil {
		t.Fatalf("host ready: %v", err)
	}
	_ = readUntilTypeWithin(t, host, "match_begin", 3*time.Second)
	waitForGrace(t, 3*time.Second, "both late entries", func() bool {
		hub.mu.Lock()
		defer hub.mu.Unlock()
		room := hub.rooms[hostJoined.RoomID]
		return room != nil && room.late[aJoined.ID] != nil && room.late[bJoined.ID] != nil
	})

	hub.mu.Lock()
	room := hub.rooms[hostJoined.RoomID]
	aSlot := room.late[aJoined.ID].lateSlot
	bSlot := room.late[bJoined.ID].lateSlot
	bBot := room.bots[bSlot]
	bBotID := int64(0)
	if bBot != nil {
		bBotID = bBot.id
	}
	hub.mu.Unlock()
	if bBotID == 0 {
		t.Fatalf("setup: no bot in the other late slot %d", bSlot)
	}

	second := dialTestClient(t, server.URL)
	secondWelcome := readUntilType(t, second, "welcome")
	writeJoin(t, second, map[string]any{
		"type": "join", "name": "Late A New", "class": 1, "class_name": "mage", "player_id": 6402,
		"resume": true,
	})
	takeover := readNextMessage(t, second, 3*time.Second)
	if takeover.Type != "match_takeover" || takeover.Slot != aSlot {
		t.Fatalf("the second device did not take its own late slot %d: %+v", aSlot, takeover)
	}

	// The other late account keeps both its entry and its socket.
	_ = lateB.SetReadDeadline(time.Now().Add(400 * time.Millisecond))
	for {
		var message wsOutgoing
		if err := lateB.ReadJSON(&message); err != nil {
			break
		}
		if message.Type == "session_taken_over" {
			t.Fatalf("another account's late socket was kicked: %+v", message)
		}
	}

	hub.mu.Lock()
	room = hub.rooms[hostJoined.RoomID]
	bStillLate := room != nil && room.late[bJoined.ID] != nil
	bBotStillThere := room != nil && room.bots[bSlot] != nil && room.bots[bSlot].id == bBotID
	aSeat := room != nil && room.players[aSlot] != nil && room.players[aSlot].id == secondWelcome.ID
	_, bConnected := hub.clients[bJoined.ID]
	hub.mu.Unlock()
	if !bStillLate || !bBotStillThere || !bConnected {
		t.Fatalf("the other late account changed: late=%v bot=%v connected=%v",
			bStillLate, bBotStillThere, bConnected)
	}
	if !aSeat {
		t.Fatalf("the taken-over slot %d is not seated by the new socket", aSlot)
	}
}

// The late-slot rule is per account: a different player starting a search must
// neither be pulled into the live room nor kick the late occupant.
func TestLateSlotJoinDoesNotTouchAnotherAccount(t *testing.T) {
	hub := newWebSocketHub(nil)
	hub.loadingTimeout = 250 * time.Millisecond
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	_, late, setup := joinLateSlot(t, hub, server.URL, 6301, 6302)

	other := dialTestClient(t, server.URL)
	_ = readUntilType(t, other, "welcome")
	writeJoin(t, other, map[string]any{
		"type": "join", "name": "Other", "class": 2, "class_name": "fairy", "player_id": 6303,
	})
	joined := readNextMessage(t, other, 3*time.Second)
	if joined.Type != "room_joined" {
		t.Fatalf("a different account was rejected next to a late occupant: %+v", joined)
	}
	if joined.RoomID == setup.roomID {
		t.Fatalf("a different account was pulled into the live room %d", setup.roomID)
	}

	// The late socket keeps its place: no kick arrives.
	_ = late.SetReadDeadline(time.Now().Add(400 * time.Millisecond))
	for {
		var message wsOutgoing
		if err := late.ReadJSON(&message); err != nil {
			break
		}
		if message.Type == "session_taken_over" {
			t.Fatalf("a different account kicked the late occupant: %+v", message)
		}
	}

	hub.mu.Lock()
	room := hub.rooms[setup.roomID]
	stillLate := room != nil && room.late[setup.lateSocketID] != nil
	botThere := room != nil && room.bots[setup.lateSlot] != nil
	_, lateConnected := hub.clients[setup.lateSocketID]
	hub.mu.Unlock()
	if !stillLate || !botThere || !lateConnected {
		t.Fatalf("the late occupant changed by another account's join: late=%v bot=%v connected=%v",
			stillLate, botThere, lateConnected)
	}
}

// The production regression: after leaving a match the account still sits in
// room.late of its old live room, and an ordinary Play (resume=false) must
// never pull it back into that fight. The late entry is released, its bot keeps
// playing for the human that stayed, and the new socket starts a normal lobby.
func TestOrdinaryJoinReleasesLateSlot(t *testing.T) {
	var logBuf bytes.Buffer
	setLogOutput(t, &logBuf)

	hub := newWebSocketHub(nil)
	hub.loadingTimeout = 250 * time.Millisecond
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	host, late, setup := joinLateSlot(t, hub, server.URL, 6501, 6502)

	second := dialTestClient(t, server.URL)
	welcome := readUntilType(t, second, "welcome")
	writeJoin(t, second, map[string]any{
		"type": "join", "name": "Fresh Search", "class": 1, "class_name": "mage", "player_id": 6502,
	})
	joined := readNextMessage(t, second, 3*time.Second)
	if joined.Type != "room_joined" {
		t.Fatalf("ordinary Play was not seated in a fresh lobby: %+v", joined)
	}
	if joined.ID != welcome.ID || joined.RoomID == setup.roomID {
		t.Fatalf("ordinary Play room=%d socket=%d, want a fresh room and socket %d",
			joined.RoomID, joined.ID, welcome.ID)
	}

	// The old live match keeps running for the host, with the bot in its slot.
	left := readUntilType(t, host, "player_left")
	if left.ID != setup.lateSocketID {
		t.Fatalf("host saw player_left %d, want the released late socket %d", left.ID, setup.lateSocketID)
	}
	kicked := readUntilType(t, late, "session_taken_over")
	if kicked.RoomID != setup.roomID || kicked.Reason != "left_for_new_match" {
		t.Fatalf("old late socket was not told about the release: %+v", kicked)
	}
	waitSocketClosed(t, late)

	hub.mu.Lock()
	oldRoom := hub.rooms[setup.roomID]
	oldLive := oldRoom != nil && oldRoom.state == "live"
	lateEntries := 0
	oldHumans := 0
	oldAccountSlots := 0
	botThere := false
	if oldRoom != nil {
		lateEntries = len(oldRoom.late)
		oldHumans = oldRoom.humanCount
		botThere = oldRoom.bots[setup.lateSlot] != nil && oldRoom.bots[setup.lateSlot].id == setup.botID
		for slot := 0; slot < roomSlots; slot++ {
			if player := oldRoom.players[slot]; player != nil && player.playerID == 6502 {
				oldAccountSlots++
			}
		}
	}
	newRoom := hub.rooms[joined.RoomID]
	newState := ""
	newHumans := 0
	if newRoom != nil {
		newState = newRoom.state
		newHumans = newRoom.humanCount
	}
	_, oldConnected := hub.clients[setup.lateSocketID]
	_, newConnected := hub.clients[welcome.ID]
	hub.mu.Unlock()
	if !oldLive || lateEntries != 0 || oldHumans != 1 || oldAccountSlots != 0 || !botThere {
		t.Fatalf("old live room after ordinary release: live=%v late=%d humans=%d accountSlots=%d bot=%v",
			oldLive, lateEntries, oldHumans, oldAccountSlots, botThere)
	}
	if newState != "waiting" || newHumans != 1 {
		t.Fatalf("new socket is not alone in a fresh lobby: state=%q humans=%d", newState, newHumans)
	}
	if oldConnected || !newConnected {
		t.Fatalf("hub.clients after ordinary release: old=%v new=%v", oldConnected, newConnected)
	}

	logs := logBuf.String()
	if got := strings.Count(logs, "[WS] late seat released "); got != 1 {
		t.Fatalf("log has %d late seat releases, want 1:\n%s", got, logs)
	}
	if got := strings.Count(logs, "[WS] takeover room="); got != 0 {
		t.Fatalf("an ordinary Play took a bot over:\n%s", logs)
	}
	if strings.Contains(logs, "already_in_match") || strings.Contains(logs, "[WS] late takeover ") {
		t.Fatalf("ordinary Play left a takeover/error log:\n%s", logs)
	}
}

// The other half of the release: when the late socket is the last human, an
// ordinary Play must close the live room and stop its timers instead of leaving
// a bot-only match running.
func TestOrdinaryJoinClosesBotOnlyLateRoom(t *testing.T) {
	hub := newWebSocketHub(nil)
	hub.loadingTimeout = 200 * time.Millisecond
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	late := dialTestClient(t, server.URL)
	_ = readUntilType(t, late, "welcome")
	joined := joinWaitingRoom(t, late, 6601, "Solo Late", "warrior")
	hub.startRoom(joined.RoomID)
	_ = readUntilType(t, late, "match_start")
	waitRoomState(t, hub, joined.RoomID, "live", 3*time.Second)
	waitForGrace(t, 3*time.Second, "late slot", func() bool {
		hub.mu.Lock()
		defer hub.mu.Unlock()
		room := hub.rooms[joined.RoomID]
		return room != nil && room.late[joined.ID] != nil
	})
	hub.mu.Lock()
	room := hub.rooms[joined.RoomID]
	lateSlot := room.late[joined.ID].lateSlot
	botID := int64(0)
	if bot := room.bots[lateSlot]; bot != nil {
		botID = bot.id
	}
	roomID := room.id
	hub.mu.Unlock()
	if botID == 0 {
		t.Fatalf("setup: no bot in the solo late slot %d", lateSlot)
	}

	second := dialTestClient(t, server.URL)
	welcome := readUntilType(t, second, "welcome")
	writeJoin(t, second, map[string]any{
		"type": "join", "name": "Fresh Search", "class": 0, "class_name": "warrior", "player_id": 6601,
	})
	fresh := readNextMessage(t, second, 3*time.Second)
	if fresh.Type != "room_joined" {
		t.Fatalf("ordinary Play was not seated in a fresh lobby: %+v", fresh)
	}
	if fresh.RoomID == roomID || fresh.ID != welcome.ID {
		t.Fatalf("ordinary Play room=%d socket=%d, want a fresh room and socket %d",
			fresh.RoomID, fresh.ID, welcome.ID)
	}
	if kicked := readUntilType(t, late, "session_taken_over"); kicked.RoomID != roomID || kicked.Reason != "left_for_new_match" {
		t.Fatalf("old late socket was not told about the release: %+v", kicked)
	}
	waitSocketClosed(t, late)

	hub.mu.Lock()
	_, oldRoomAlive := hub.rooms[roomID]
	newRoom := hub.rooms[fresh.RoomID]
	newState := ""
	newHumans := 0
	if newRoom != nil {
		newState = newRoom.state
		newHumans = newRoom.humanCount
	}
	_, oldConnected := hub.clients[joined.ID]
	hub.mu.Unlock()
	if oldRoomAlive {
		t.Fatalf("bot-only live room %d survived the ordinary Play", roomID)
	}
	if newState != "waiting" || newHumans != 1 {
		t.Fatalf("new socket is not alone in a fresh lobby: state=%q humans=%d", newState, newHumans)
	}
	if oldConnected {
		t.Fatal("the released late socket is still in hub.clients")
	}
}
