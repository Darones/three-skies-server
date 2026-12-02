package main

import (
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"
	"time"
)

// TestHotPacketBudget pins the per-connection budget for the two fan-out
// packet types: a real client sends state at 12 Hz and the host adds
// bot_states at 12 Hz, so 24 packets/s must always pass and a runaway loop is
// cut at the cap instead of multiplying every room's broadcast.
func TestHotPacketBudget(t *testing.T) {
	client := &wsClient{}
	now := time.Now()
	allowed := 0
	for index := 0; index < 200; index++ {
		if client.allowHotPacket(now) {
			allowed++
		}
	}
	if allowed != wsHotPacketsPerSecond {
		t.Fatalf("first second allowed %d packets, want %d", allowed, wsHotPacketsPerSecond)
	}
	if client.allowHotPacket(now) {
		t.Fatal("packet over the budget was allowed")
	}
	if allowed := client.allowHotPacket(now.Add(time.Second)); !allowed {
		t.Fatal("the budget did not reset on the next second")
	}

	// Ten seconds of the real 24 Hz host pattern must never be throttled.
	steady := &wsClient{}
	start := time.Now()
	for second := 0; second < 10; second++ {
		at := start.Add(time.Duration(second) * time.Second)
		for packet := 0; packet < 24; packet++ {
			if !steady.allowHotPacket(at) {
				t.Fatalf("legitimate 24 Hz packet %d in second %d was dropped", packet, second)
			}
		}
	}
}

// TestHotPacketBudgetOverSocket is the same rule through the real read pump:
// a client that blasts 200 state packets in one second must not fan them all
// out, must not be disconnected, and must still be heard in the next second.
func TestHotPacketBudgetOverSocket(t *testing.T) {
	hub := newWebSocketHub(nil)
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

	// Keep one reader on the guest for the whole test: a read deadline would
	// leave the gorilla connection in a permanently failed state.
	var count atomic.Int64
	readerDone := make(chan struct{})
	go func() {
		defer close(readerDone)
		for {
			var message wsOutgoing
			if err := guest.ReadJSON(&message); err != nil {
				return
			}
			if message.Type == "state" && message.ID == hostJoined.ID {
				count.Add(1)
			}
		}
	}()

	for index := 0; index < 200; index++ {
		if err := host.WriteJSON(map[string]any{
			"type": "state", "x": 1.0, "y": 0.76, "z": 20.0, "rotation": 0.0,
		}); err != nil {
			t.Fatalf("burst write %d: %v", index, err)
		}
	}
	time.Sleep(1200 * time.Millisecond)
	relayed := count.Load()
	if relayed > wsHotPacketsPerSecond+2 {
		t.Fatalf("budget leaked: %d state packets relayed in one second, cap %d", relayed, wsHotPacketsPerSecond)
	}
	if relayed < wsHotPacketsPerSecond-5 {
		t.Fatalf("only %d state packets relayed, cap is %d; the burst was dropped too early", relayed, wsHotPacketsPerSecond)
	}

	// The next window must accept traffic again, on the same socket.
	time.Sleep(time.Second)
	if err := host.WriteJSON(map[string]any{
		"type": "state", "x": 2.0, "y": 0.76, "z": 20.0, "rotation": 0.0,
	}); err != nil {
		t.Fatalf("write after the window: %v", err)
	}
	deadline := time.Now().Add(2 * time.Second)
	for time.Now().Before(deadline) && count.Load() <= relayed {
		time.Sleep(20 * time.Millisecond)
	}
	if count.Load() <= relayed {
		t.Fatalf("state after the budget window was not relayed (still %d)", count.Load())
	}
}
