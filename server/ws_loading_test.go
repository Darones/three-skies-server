package main

import (
	"encoding/json"
	"testing"
	"time"

	"github.com/gorilla/websocket"
)

// readySockets acknowledges the loading phase for every connected client and
// waits for the shared match_begin. The room must already have received
// match_start on each socket.
func readySockets(t *testing.T, conns ...*websocket.Conn) []wsOutgoing {
	t.Helper()
	for index, conn := range conns {
		if err := conn.WriteJSON(map[string]any{"type": "client_ready"}); err != nil {
			t.Fatalf("client %d ready: %v", index, err)
		}
	}
	begins := make([]wsOutgoing, 0, len(conns))
	for _, conn := range conns {
		begins = append(begins, readUntilType(t, conn, "match_begin"))
	}
	return begins
}

// readUntilTypeWithin is readUntilType with a caller-set deadline, for the
// 10 s loading timeout where the default 3 s is too short.
func readUntilTypeWithin(t *testing.T, conn *websocket.Conn, messageType string, timeout time.Duration) wsOutgoing {
	t.Helper()
	_ = conn.SetReadDeadline(time.Now().Add(timeout))
	for {
		var message wsOutgoing
		if err := conn.ReadJSON(&message); err != nil {
			t.Fatalf("read %s: %v", messageType, err)
		}
		if message.Type == messageType {
			return message
		}
	}
}

// readTypeFromClient waits for one packet of the given type on a direct
// (channel-backed) test client.
func readTypeFromClient(t *testing.T, client *wsClient, messageType string) wsOutgoing {
	t.Helper()
	deadline := time.After(3 * time.Second)
	for {
		select {
		case data := <-client.send:
			var message wsOutgoing
			if err := json.Unmarshal(data, &message); err != nil {
				t.Fatalf("unmarshal outgoing: %v", err)
			}
			if message.Type == messageType {
				return message
			}
		case <-deadline:
			t.Fatalf("no %s for client %d", messageType, client.id)
		}
	}
}

// readyDirectClients is readySockets for the hub's channel-backed test
// clients: it drives the same clientReady path the read pump would.
func readyDirectClients(t *testing.T, hub *wsHub, clients ...*wsClient) []wsOutgoing {
	t.Helper()
	for _, client := range clients {
		hub.clientReady(client)
	}
	begins := make([]wsOutgoing, 0, len(clients))
	for _, client := range clients {
		begins = append(begins, readTypeFromClient(t, client, "match_begin"))
	}
	return begins
}

// waitRoomState polls the hub until the room reaches want or the deadline
// expires. The hub timer goroutine owns the transition, so tests cannot read
// it synchronously.
func waitRoomState(t *testing.T, hub *wsHub, roomID int64, want string, timeout time.Duration) *wsRoom {
	t.Helper()
	deadline := time.Now().Add(timeout)
	for time.Now().Before(deadline) {
		hub.mu.Lock()
		room := hub.rooms[roomID]
		state := ""
		if room != nil {
			state = room.state
		}
		hub.mu.Unlock()
		if state == want {
			return room
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Fatalf("room %d never reached state %q", roomID, want)
	return nil
}
