package main

import (
	"math"
	"testing"
)

// The host owns the fountain coin list. These tests pin the relay contract:
// only the host's coin_state is forwarded, only to the room's guests, and a
// malformed payload cannot leak NaN/Inf or out-of-range coin values into the
// room.

func TestCoinStateRelaysHostSnapshotToGuests(t *testing.T) {
	hub := newWebSocketHub(nil)
	host := newTestClient(1, 0, 0, 0)
	guestA := newTestClient(2, 1, 0, 0)
	guestB := newTestClient(3, 0, 0, 0)
	room := newTestRoom(host, guestA, guestB)
	hub.rooms[room.id] = room

	hub.handleCoinState(host, wsIncoming{
		Coins: []wsCoinState{
			{ID: 11, X: 4.5, Z: -3.25, Value: 2},
			{ID: 12, X: 6.0, Z: 1.0, Value: 9}, // value is clamped to 1
		},
		Picks: []wsCoinPick{{ID: 3, By: 2, Value: 2}},
	})

	if messages := collectMessages(t, host); len(messages) != 0 {
		t.Fatalf("host received its own coin_state: %+v", messages)
	}
	guests := map[string]*wsClient{"guestA": guestA, "guestB": guestB}
	for name, guest := range guests {
		messages := collectMessages(t, guest)
		if len(messages) != 1 {
			t.Fatalf("%s got %d messages, want 1 coin_state: %+v", name, len(messages), messages)
		}
		message := messages[0]
		if message.Type != "coin_state" {
			t.Fatalf("%s got type %q, want coin_state", name, message.Type)
		}
		if message.SourceID != host.id {
			t.Fatalf("%s source_id %d, want host %d", name, message.SourceID, host.id)
		}
		if len(message.Coins) != 2 {
			t.Fatalf("%s got %d coins, want 2", name, len(message.Coins))
		}
		if message.Coins[0].ID != 11 || message.Coins[0].X != 4.5 || message.Coins[0].Z != -3.25 {
			t.Fatalf("%s coin mismatch: %+v", name, message.Coins[0])
		}
		if message.Coins[1].Value != 1 {
			t.Fatalf("%s out-of-range value was not clamped: %+v", name, message.Coins[1])
		}
		if len(message.Picks) != 1 || message.Picks[0].By != 2 {
			t.Fatalf("%s pick mismatch: %+v", name, message.Picks)
		}
	}
}

func TestOnlyHostCanSendCoinState(t *testing.T) {
	hub := newWebSocketHub(nil)
	host := newTestClient(1, 0, 0, 0)
	guest := newTestClient(2, 1, 0, 0)
	room := newTestRoom(host, guest)
	hub.rooms[room.id] = room

	hub.handleCoinState(guest, wsIncoming{
		Coins: []wsCoinState{{ID: 21, X: 1, Z: 2, Value: 1}},
	})
	if messages := collectMessages(t, host); len(messages) != 0 {
		t.Fatalf("a guest's coin_state reached the host: %+v", messages)
	}
	if messages := collectMessages(t, guest); len(messages) != 0 {
		t.Fatalf("a guest's coin_state was echoed to itself: %+v", messages)
	}

	room.state = "loading"
	hub.handleCoinState(host, wsIncoming{
		Coins: []wsCoinState{{ID: 22, X: 1, Z: 2, Value: 1}},
	})
	if messages := collectMessages(t, guest); len(messages) != 0 {
		t.Fatalf("coin_state relayed outside a live match: %+v", messages)
	}
}

func TestCoinStateSanitizesAndCaps(t *testing.T) {
	hub := newWebSocketHub(nil)
	host := newTestClient(1, 0, 0, 0)
	guest := newTestClient(2, 1, 0, 0)
	room := newTestRoom(host, guest)
	hub.rooms[room.id] = room

	coins := []wsCoinState{
		{ID: 0, X: 1, Z: 1},                  // invalid id
		{ID: 101, X: 500, Z: -500, Value: 3}, // clamped coordinates
		{ID: 102, X: 1, Z: 1, Value: 5},
		{ID: 103, X: math.NaN(), Z: 1},  // dropped
		{ID: 104, X: 1, Z: math.Inf(1)}, // dropped
	}
	for index := 0; index < 80; index++ {
		coins = append(coins, wsCoinState{ID: int64(index + 1), X: float64(index), Z: 0, Value: 1})
	}
	hub.handleCoinState(host, wsIncoming{Coins: coins})

	messages := collectMessages(t, guest)
	if len(messages) != 1 || messages[0].Type != "coin_state" {
		t.Fatalf("want one coin_state, got %+v", messages)
	}
	if len(messages[0].Coins) != 64 {
		t.Fatalf("coin list was not capped at 64: %d", len(messages[0].Coins))
	}
	for _, coin := range messages[0].Coins {
		if coin.ID <= 0 {
			t.Fatalf("invalid coin id leaked: %+v", coin)
		}
		if coin.X > 52 || coin.X < -52 || coin.Z > 37 || coin.Z < -37 {
			t.Fatalf("coin coordinate was not clamped: %+v", coin)
		}
		if coin.Value < 1 || coin.Value > 5 {
			t.Fatalf("coin value out of range: %+v", coin)
		}
	}
}

func TestEmptyCoinStateClearsGuests(t *testing.T) {
	hub := newWebSocketHub(nil)
	host := newTestClient(1, 0, 0, 0)
	guest := newTestClient(2, 1, 0, 0)
	room := newTestRoom(host, guest)
	hub.rooms[room.id] = room

	hub.handleCoinState(host, wsIncoming{})
	messages := collectMessages(t, guest)
	if len(messages) != 1 || messages[0].Type != "coin_state" {
		t.Fatalf("an empty snapshot must still be relayed: %+v", messages)
	}
	if len(messages[0].Coins) != 0 {
		t.Fatalf("empty snapshot carried coins: %+v", messages[0].Coins)
	}
}
