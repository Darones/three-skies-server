package main

import (
	"testing"
	"time"
)

// fillBotStart pulls the two packets the manual fill produces out of a
// channel-backed test client.
func fillBotStart(t *testing.T, client *wsClient) (wsOutgoing, wsOutgoing, []wsOutgoing) {
	t.Helper()
	messages := collectMessages(t, client)
	start := wsOutgoing{}
	loading := wsOutgoing{}
	for _, message := range messages {
		switch message.Type {
		case "match_start":
			start = message
		case "match_loading":
			loading = message
		}
	}
	return start, loading, messages
}

func countMatchBots(players []wsMatchPlayer) (humans int, bots int) {
	for _, player := range players {
		if player.Bot {
			bots++
		} else {
			humans++
		}
	}
	return humans, bots
}

// A solo player in the ordinary queue presses "Играть с ботами": the room must
// start at once through the same path the roomBotFillDelay fill timer uses —
// five bots, match_start and the loading phase — and a second press must not
// start again.
func TestFillBotsStartsWaitingRoomWithBots(t *testing.T) {
	hub := newTestRoomHub(t)
	client := newTestClient(1, 0, 0, 0)
	joined, _ := joinRoom(t, hub, client, 301, "Solo", "", false, 0)
	roomID := joined.RoomID

	hub.fillBotsNow(client)
	start, loading, messages := fillBotStart(t, client)
	if start.Type != "match_start" {
		t.Fatalf("fill_bots did not start the room: %+v", messages)
	}
	if start.RoomID != roomID {
		t.Fatalf("match_start room %d, want %d", start.RoomID, roomID)
	}
	if loading.Type != "match_loading" || loading.ReadyTotal != 1 {
		t.Fatalf("expected the loading phase for 1 human, got %+v", messages)
	}
	if len(start.MatchPlayers) != roomSlots {
		t.Fatalf("expected %d combatants, got %d", roomSlots, len(start.MatchPlayers))
	}
	humans, bots := countMatchBots(start.MatchPlayers)
	if humans != 1 || bots != roomSlots-1 {
		t.Fatalf("expected 1 human + %d bots, got %d + %d", roomSlots-1, humans, bots)
	}
	// Every empty slot is a real bot with a real class and team, not a blank
	// roster row.
	for _, player := range start.MatchPlayers {
		if player.Team < 0 || player.Team > 1 || player.Class < 0 || player.Class > 2 {
			t.Fatalf("invalid bot entry: %+v", player)
		}
	}
	hub.mu.Lock()
	state := ""
	if room := hub.rooms[roomID]; room != nil {
		state = room.state
	}
	hub.mu.Unlock()
	if state != "loading" {
		t.Fatalf("room state %q after fill_bots, want loading", state)
	}

	// The very next press is swallowed by the per-socket gap.
	hub.fillBotsNow(client)
	if extra := collectMessages(t, client); len(extra) != 0 {
		t.Fatalf("second press during the gap produced packets: %+v", extra)
	}

	// Even after the gap, a second press cannot start a second match: the
	// room has already left "waiting".
	client.botFillAt = time.Time{}
	hub.fillBotsNow(client)
	for _, message := range collectMessages(t, client) {
		if message.Type == "match_start" || message.Type == "match_loading" {
			t.Fatalf("second fill_bots restarted the room: %+v", message)
		}
	}

	// The loading phase still completes normally: the single human ready
	// opens the fight with the same five bots.
	hub.clientReady(client)
	begin := readTypeFromClient(t, client, "match_begin")
	if len(begin.MatchPlayers) != roomSlots {
		t.Fatalf("match_begin roster %d, want %d", len(begin.MatchPlayers), roomSlots)
	}
	humans, bots = countMatchBots(begin.MatchPlayers)
	if humans != 1 || bots != roomSlots-1 {
		t.Fatalf("match_begin expected 1 human + %d bots, got %d + %d", roomSlots-1, humans, bots)
	}
}

// Any seated player may press it, not only the host, and every human in the
// room gets the same match_start: the fill is a room command, not a solo one.
func TestFillBotsNotifiesEveryHumanInTheRoom(t *testing.T) {
	hub := newTestRoomHub(t)
	first := newTestClient(1, 0, 0, 0)
	second := newTestClient(2, 0, 0, 0)
	firstJoined, _ := joinRoom(t, hub, first, 601, "First", "", false, 0)
	secondJoined, _ := joinRoom(t, hub, second, 602, "Second", "", false, 1)
	if firstJoined.RoomID != secondJoined.RoomID {
		t.Fatalf("two ordinary joins split: %d and %d", firstJoined.RoomID, secondJoined.RoomID)
	}

	// The second player is not the host; the accelerator still works for him.
	hub.fillBotsNow(second)
	for index, client := range []*wsClient{first, second} {
		start, loading, messages := fillBotStart(t, client)
		if start.Type != "match_start" {
			t.Fatalf("client %d did not get match_start: %+v", index, messages)
		}
		if loading.Type != "match_loading" || loading.ReadyTotal != 2 {
			t.Fatalf("client %d loading phase: %+v", index, messages)
		}
		humans, bots := countMatchBots(start.MatchPlayers)
		if humans != 2 || bots != roomSlots-2 {
			t.Fatalf("client %d roster: %d humans + %d bots", index, humans, bots)
		}
	}
}

// Coded/private rooms and the host-start test room keep their own start path:
// the accelerator never starts them, and their state stays waiting.
func TestFillBotsRefusesCodedRooms(t *testing.T) {
	for _, open := range []bool{false, true} {
		hub := newTestRoomHub(t)
		client := newTestClient(1, 0, 0, 0)
		code := "owner"
		if open {
			code = "alpha" // only OPEN the allowed code, so hostStart is set
		}
		joined, _ := joinRoom(t, hub, client, 401, "Owner", code, open, 0)
		roomID := joined.RoomID

		hub.fillBotsNow(client)
		refused := false
		for _, message := range collectMessages(t, client) {
			if message.Type == "match_start" || message.Type == "match_loading" {
				t.Fatalf("coded room (open=%t) started by fill_bots: %+v", open, message)
			}
			if message.Type == "error" && message.Error == "bot_fill_unavailable" {
				refused = true
			}
		}
		if !refused {
			t.Fatalf("coded room (open=%t) did not report bot_fill_unavailable", open)
		}
		hub.mu.Lock()
		room := hub.rooms[roomID]
		state := ""
		hostStart := false
		fillTimerArmed := false
		if room != nil {
			state = room.state
			hostStart = room.hostStart
			fillTimerArmed = room.fillTimer != nil
		}
		hub.mu.Unlock()
		if state != "waiting" {
			t.Fatalf("coded room state %q, want waiting", state)
		}
		if open && !hostStart {
			t.Fatalf("open coded room lost hostStart")
		}
		// The refused command must not touch the room's own start path: a
		// coded room keeps the ordinary fill timer, an open test room
		// keeps its host button (hostStart, no timer).
		if !open && !fillTimerArmed {
			t.Fatalf("coded room lost its ordinary fill timer")
		}
		if open && fillTimerArmed {
			t.Fatalf("open test room got a fill timer")
		}
	}
}

// Only a player seated in the room may press the button: a socket that points
// at the room id without owning a slot gets bot_fill_unavailable and the room
// stays waiting.
func TestFillBotsRequiresSeatedPlayer(t *testing.T) {
	hub := newTestRoomHub(t)
	seat := newTestClient(1, 0, 0, 0)
	joined, _ := joinRoom(t, hub, seat, 501, "Seated", "", false, 0)
	roomID := joined.RoomID

	intruder := newTestClient(2, 0, 0, 0)
	intruder.roomID = roomID // knows the id, owns no slot
	hub.fillBotsNow(intruder)
	refused := false
	for _, message := range collectMessages(t, intruder) {
		if message.Type == "match_start" {
			t.Fatalf("unseated client started the room: %+v", message)
		}
		if message.Type == "error" && message.Error == "bot_fill_unavailable" {
			refused = true
		}
	}
	if !refused {
		t.Fatal("unseated client did not get bot_fill_unavailable")
	}
	hub.mu.Lock()
	room := hub.rooms[roomID]
	state := ""
	if room != nil {
		state = room.state
	}
	hub.mu.Unlock()
	if state != "waiting" {
		t.Fatalf("room state %q after the refused press, want waiting", state)
	}
}
