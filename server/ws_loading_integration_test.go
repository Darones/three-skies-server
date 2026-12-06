package main

import (
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

// TestLoadingPhaseWaitsForEveryReady is the "3 clients, one slow" contract:
// ready 1 and 2 do not start the fight, the third one does, and all three get
// the same start instant.
func TestLoadingPhaseWaitsForAllReady(t *testing.T) {
	hub := newWebSocketHub(nil)
	hub.loadingTimeout = 30 * time.Second
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	host := dialTestClient(t, server.URL)
	guestA := dialTestClient(t, server.URL)
	guestB := dialTestClient(t, server.URL)
	_ = readUntilType(t, host, "welcome")
	_ = readUntilType(t, guestA, "welcome")
	_ = readUntilType(t, guestB, "welcome")

	if err := host.WriteJSON(map[string]any{
		"type": "join", "name": "Host", "class": 0, "class_name": "warrior", "player_id": 401,
	}); err != nil {
		t.Fatalf("host join: %v", err)
	}
	hostJoined := readUntilType(t, host, "room_joined")
	if err := guestA.WriteJSON(map[string]any{
		"type": "join", "name": "Slow A", "class": 1, "class_name": "mage", "player_id": 402,
	}); err != nil {
		t.Fatalf("guest A join: %v", err)
	}
	_ = readUntilType(t, guestA, "room_joined")
	if err := guestB.WriteJSON(map[string]any{
		"type": "join", "name": "Slow B", "class": 2, "class_name": "fairy", "player_id": 403,
	}); err != nil {
		t.Fatalf("guest B join: %v", err)
	}
	_ = readUntilType(t, guestB, "room_joined")

	hub.startRoom(hostJoined.RoomID)
	_ = readUntilType(t, host, "match_start")
	_ = readUntilType(t, guestA, "match_start")
	_ = readUntilType(t, guestB, "match_start")

	hub.mu.Lock()
	room := hub.rooms[hostJoined.RoomID]
	if room == nil || room.state != "loading" || room.loadingTimer == nil {
		hub.mu.Unlock()
		t.Fatalf("room did not enter the loading phase: %+v", room)
	}
	hub.mu.Unlock()

	// Two of three are ready. The fight must not begin yet.
	if err := host.WriteJSON(map[string]any{"type": "client_ready"}); err != nil {
		t.Fatalf("host ready: %v", err)
	}
	if err := guestA.WriteJSON(map[string]any{"type": "client_ready"}); err != nil {
		t.Fatalf("guest A ready: %v", err)
	}
	waitRoomReady(t, hub, hostJoined.RoomID, 2)
	// The third client is slow: in the field it needs seconds. Keep the room
	// loading for five of them and prove the fight did not start early.
	time.Sleep(5 * time.Second)
	hub.mu.Lock()
	stillLoading := room.state == "loading"
	noFinishTimer := room.finishTimer == nil
	hub.mu.Unlock()
	if !stillLoading || !noFinishTimer {
		t.Fatalf("match began before the last client was ready: loading=%v finishTimer=%v", stillLoading, noFinishTimer)
	}

	sentAt := time.Now()
	if err := guestB.WriteJSON(map[string]any{"type": "client_ready"}); err != nil {
		t.Fatalf("guest B ready: %v", err)
	}
	hostBegin := readUntilType(t, host, "match_begin")
	guestABegin := readUntilType(t, guestA, "match_begin")
	guestBBegin := readUntilType(t, guestB, "match_begin")
	if hostBegin.StartAtMS == 0 || hostBegin.ServerNowMS == 0 {
		t.Fatalf("match_begin without a start instant: %+v", hostBegin)
	}
	if guestABegin.StartAtMS != hostBegin.StartAtMS || guestBBegin.StartAtMS != hostBegin.StartAtMS {
		t.Fatalf("clients got different start instants: %d %d %d",
			hostBegin.StartAtMS, guestABegin.StartAtMS, guestBBegin.StartAtMS)
	}
	delay := time.Duration(hostBegin.StartAtMS-hostBegin.ServerNowMS) * time.Millisecond
	if delay < 5*time.Second || delay > 6500*time.Millisecond {
		t.Fatalf("shared delay is %.0f ms, want about 5.5 s", delay.Seconds()*1000)
	}
	if elapsed := time.Since(sentAt); elapsed > 2*time.Second {
		t.Fatalf("match_begin came %.2f s after the last ready", elapsed.Seconds())
	}
	waitRoomState(t, hub, hostJoined.RoomID, "live", time.Second)
}

func waitRoomReady(t *testing.T, hub *wsHub, roomID int64, want int) {
	t.Helper()
	deadline := time.Now().Add(2 * time.Second)
	for time.Now().Before(deadline) {
		hub.mu.Lock()
		room := hub.rooms[roomID]
		ready := 0
		if room != nil {
			ready = len(room.ready)
		}
		hub.mu.Unlock()
		if ready >= want {
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Fatalf("room %d never counted %d ready clients", roomID, want)
}

// TestUnreadyHostHandsBotsToReadyGuest: the host is the one who failed to
// load. The room must not keep him as the bot authority: the role moves to the
// ready guest, so the fight is actually simulated.
func TestUnreadyHostHandsBotsToReadyGuest(t *testing.T) {
	hub := newWebSocketHub(nil)
	hub.loadingTimeout = 250 * time.Millisecond
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	host := dialTestClient(t, server.URL)
	guest := dialTestClient(t, server.URL)
	_ = readUntilType(t, host, "welcome")
	guestWelcome := readUntilType(t, guest, "welcome")

	if err := host.WriteJSON(map[string]any{
		"type": "join", "name": "Slow Host", "class": 0, "class_name": "warrior", "player_id": 601,
	}); err != nil {
		t.Fatalf("host join: %v", err)
	}
	hostJoined := readUntilType(t, host, "room_joined")
	if err := guest.WriteJSON(map[string]any{
		"type": "join", "name": "Ready Guest", "class": 1, "class_name": "mage", "player_id": 602,
	}); err != nil {
		t.Fatalf("guest join: %v", err)
	}
	_ = readUntilType(t, guest, "room_joined")

	hub.startRoom(hostJoined.RoomID)
	_ = readUntilType(t, host, "match_start")
	_ = readUntilType(t, guest, "match_start")
	if err := guest.WriteJSON(map[string]any{"type": "client_ready"}); err != nil {
		t.Fatalf("guest ready: %v", err)
	}
	begin := readUntilType(t, guest, "match_begin")
	if begin.HostID != guestWelcome.ID {
		t.Fatalf("unready host kept the bot authority: host=%d, want ready guest %d", begin.HostID, guestWelcome.ID)
	}
	hub.mu.Lock()
	room := hub.rooms[hostJoined.RoomID]
	hostStillPlays := false
	for slot := 0; slot < roomSlots; slot++ {
		if player := room.players[slot]; player != nil && player.id == hostJoined.ID {
			hostStillPlays = true
		}
	}
	hostBot := room.bots[0] != nil
	hub.mu.Unlock()
	if hostStillPlays || !hostBot {
		t.Fatalf("slow host was not replaced by a bot: plays=%v bot=%v", hostStillPlays, hostBot)
	}
}

// TestLateReadyTakesOverBot is the slow-client contract after the loading
// window (loadingReadyTimeout): the slot is a bot at match_begin, and the late
// client_ready takes the same bot back with its HP, position, class and
// nickname.
func TestLateReadyTakesOverBot(t *testing.T) {
	hub := newWebSocketHub(nil)
	// The contract is the timeout path, not its duration: use a short window so
	// the suite does not sleep for the production 30 s.
	hub.loadingTimeout = 400 * time.Millisecond
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	host := dialTestClient(t, server.URL)
	late := dialTestClient(t, server.URL)
	_ = readUntilType(t, host, "welcome")
	lateWelcome := readUntilType(t, late, "welcome")

	if err := host.WriteJSON(map[string]any{
		"type": "join", "name": "Host", "class": 0, "class_name": "warrior", "player_id": 501,
	}); err != nil {
		t.Fatalf("host join: %v", err)
	}
	hostJoined := readUntilType(t, host, "room_joined")
	if err := late.WriteJSON(map[string]any{
		"type": "join", "name": "Late Mage", "class": 1, "class_name": "mage", "player_id": 502,
	}); err != nil {
		t.Fatalf("late join: %v", err)
	}
	lateJoined := readUntilType(t, late, "room_joined")

	hub.startRoom(hostJoined.RoomID)
	hostStart := readUntilType(t, host, "match_start")
	_ = readUntilType(t, late, "match_start")
	var lateSlot int
	var botID int64
	for _, player := range hostStart.MatchPlayers {
		if player.ID == lateJoined.ID {
			lateSlot = player.Slot
			if player.AccountID != 502 {
				t.Fatalf("match_start roster account_id = %d, want 502 (players.id)", player.AccountID)
			}
		}
	}
	if lateSlot < 0 {
		t.Fatalf("late human is not in the roster: %+v", hostStart.MatchPlayers)
	}

	// Only the host loads in time. The loading window (hub.loadingTimeout, the
	// production loadingReadyTimeout) expires, the room starts with a bot in
	// the late slot; the late client_ready comes once the fight is live.
	if err := host.WriteJSON(map[string]any{"type": "client_ready"}); err != nil {
		t.Fatalf("host ready: %v", err)
	}
	begin := readUntilTypeWithin(t, host, "match_begin", hub.loadingTimeout+5*time.Second)
	waitRoomState(t, hub, hostJoined.RoomID, "live", time.Second)
	time.Sleep(300 * time.Millisecond)

	var beginLateEntry *wsMatchPlayer
	for index := range begin.MatchPlayers {
		if begin.MatchPlayers[index].Slot == lateSlot {
			beginLateEntry = &begin.MatchPlayers[index]
		}
	}
	if beginLateEntry == nil || !beginLateEntry.Bot {
		t.Fatalf("late slot %d was not given to a bot at match_begin: %+v", lateSlot, begin.MatchPlayers)
	}
	botID = beginLateEntry.ID

	// The bot played: HP and position moved from the spawn values.
	hub.mu.Lock()
	room := hub.rooms[hostJoined.RoomID]
	bot := room.bots[lateSlot]
	if bot == nil {
		hub.mu.Unlock()
		t.Fatalf("no bot in late slot %d after begin", lateSlot)
	}
	bot.hp = 555
	bot.maxHP = 900
	bot.x, bot.z = 4.25, -6.5
	hub.mu.Unlock()

	if err := late.WriteJSON(map[string]any{"type": "client_ready"}); err != nil {
		t.Fatalf("late ready: %v", err)
	}
	own := readUntilType(t, late, "match_takeover")
	if own.RoomID != hostJoined.RoomID || own.BotID != botID {
		t.Fatalf("takeover payload is wrong: %+v (want bot %d)", own, botID)
	}
	if own.HP != 555 || own.MaxHP != 900 {
		t.Fatalf("takeover lost the bot HP: hp=%.0f max=%.0f, want 555/900", own.HP, own.MaxHP)
	}
	if own.X != 4.25 || own.Z != -6.5 {
		t.Fatalf("takeover lost the bot position: x=%.2f z=%.2f", own.X, own.Z)
	}
	if own.Class != 1 || own.Name != "Late Mage" || own.ID != lateWelcome.ID {
		t.Fatalf("takeover lost identity: %+v", own)
	}
	if own.AccountID != 502 {
		t.Fatalf("match_takeover account_id = %d, want 502", own.AccountID)
	}
	var ownEntry *wsMatchPlayer
	for index := range own.MatchPlayers {
		if own.MatchPlayers[index].ID == lateWelcome.ID {
			ownEntry = &own.MatchPlayers[index]
		}
	}
	if ownEntry == nil || ownEntry.Bot || ownEntry.Slot != lateSlot || ownEntry.Class != 1 || ownEntry.Name != "Late Mage" {
		t.Fatalf("late human is not back in the roster: %+v", own.MatchPlayers)
	}
	if ownEntry.AccountID != 502 {
		t.Fatalf("takeover roster account_id = %d, want 502", ownEntry.AccountID)
	}

	roster := readUntilType(t, host, "bot_roster")
	for _, bot := range roster.Bots {
		if bot.ID == botID {
			t.Fatalf("taken-over bot is still in bot_roster: %+v", roster.Bots)
		}
	}
	others := readUntilType(t, host, "player_takeover")
	if others.ID != lateWelcome.ID || others.BotID != botID || others.Slot != lateSlot {
		t.Fatalf("other clients got a wrong player_takeover: %+v", others)
	}
	if others.AccountID != 502 {
		t.Fatalf("player_takeover account_id = %d, want 502", others.AccountID)
	}

	hub.mu.Lock()
	restored := room.players[lateSlot]
	leftoverBot := room.bots[lateSlot]
	humans := room.humanCount
	hub.mu.Unlock()
	if restored == nil || restored.id != lateWelcome.ID || leftoverBot != nil || humans != 2 {
		t.Fatalf("server slot was not restored: player=%v bot=%v humans=%d",
			restored, leftoverBot, humans)
	}
	_ = lateJoined
}
