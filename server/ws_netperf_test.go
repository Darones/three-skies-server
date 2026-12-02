package main

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"sort"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/gorilla/websocket"
)

// Network traffic measurement for the real 12 Hz client protocol.
//
// Run explicitly (it opens real WebSockets and takes a few seconds):
//
//	$env:NETPERF = "1"; go test ./server -run TestNetPerfTraffic -v -count=1
//
// It answers the "two humans lag, one human does not" question at the server
// boundary: how many messages/bytes each client receives per second, split by
// type, and whether the server fans a packet out to N clients or echoes it to
// the sender. It does not change gameplay: it only plays the same packets a
// live host/guest send (state 12 Hz, bot_states 12 Hz, shell_state 10 Hz).
//
// Results are printed as NETPERF_* lines, one JSON object per scenario.

type netPerfMessage struct {
	Type  string
	Bytes int
	At    time.Time
}

type netPerfRecorder struct {
	mu       sync.Mutex
	messages []netPerfMessage
	err      error
}

func (r *netPerfRecorder) run(conn *websocket.Conn) {
	// readUntilType left a 3 s read deadline on this connection; clear it or
	// the measurement window silently truncates at 3 seconds.
	_ = conn.SetReadDeadline(time.Time{})
	for {
		_, data, err := conn.ReadMessage()
		if err != nil {
			r.mu.Lock()
			r.err = err
			r.mu.Unlock()
			return
		}
		var envelope struct {
			Type string `json:"type"`
		}
		_ = json.Unmarshal(data, &envelope)
		r.mu.Lock()
		r.messages = append(r.messages, netPerfMessage{Type: envelope.Type, Bytes: len(data), At: time.Now()})
		r.mu.Unlock()
	}
}

func (r *netPerfRecorder) snapshot() []netPerfMessage {
	r.mu.Lock()
	defer r.mu.Unlock()
	out := make([]netPerfMessage, len(r.messages))
	copy(out, r.messages)
	return out
}

func (r *netPerfRecorder) reset() {
	r.mu.Lock()
	r.messages = nil
	r.mu.Unlock()
}

type netPerfSummary struct {
	Messages int                        `json:"messages"`
	Bytes    int                        `json:"bytes"`
	MsgsPerS float64                    `json:"msgs_per_s"`
	KbPerS   float64                    `json:"kb_per_s"`
	ByType   map[string]netPerfTypeStat `json:"by_type"`
}

type netPerfTypeStat struct {
	Count    int     `json:"count"`
	Bytes    int     `json:"bytes"`
	AvgBytes float64 `json:"avg_bytes"`
	MaxBytes int     `json:"max_bytes"`
}

func netPerfSummarize(messages []netPerfMessage, seconds float64) netPerfSummary {
	summary := netPerfSummary{ByType: map[string]netPerfTypeStat{}}
	typeSizes := map[string][]int{}
	for _, message := range messages {
		summary.Messages++
		summary.Bytes += message.Bytes
		typeSizes[message.Type] = append(typeSizes[message.Type], message.Bytes)
	}
	for messageType, sizes := range typeSizes {
		total := 0
		maxSize := 0
		for _, size := range sizes {
			total += size
			if size > maxSize {
				maxSize = size
			}
		}
		summary.ByType[messageType] = netPerfTypeStat{
			Count:    len(sizes),
			Bytes:    total,
			AvgBytes: float64(total) / float64(len(sizes)),
			MaxBytes: maxSize,
		}
	}
	if seconds > 0 {
		summary.MsgsPerS = float64(summary.Messages) / seconds
		summary.KbPerS = float64(summary.Bytes) / 1024.0 / seconds
	}
	return summary
}

// netPerfDebugWindow prints how many messages arrived per second and the gap
// between the first and last one, so a reader that silently stops is visible.
func netPerfDebugWindow(label string, messages []netPerfMessage) {
	if len(messages) == 0 {
		fmt.Printf("NETPERF_DEBUG %s: no messages\n", label)
		return
	}
	first := messages[0].At
	buckets := map[int]int{}
	for _, message := range messages {
		buckets[int(message.At.Sub(first).Seconds())]++
	}
	keys := make([]int, 0, len(buckets))
	for key := range buckets {
		keys = append(keys, key)
	}
	sort.Ints(keys)
	parts := make([]string, 0, len(keys))
	for _, key := range keys {
		parts = append(parts, fmt.Sprintf("%ds=%d", key, buckets[key]))
	}
	fmt.Printf("NETPERF_DEBUG %s: span=%.2fs %s\n", label, messages[len(messages)-1].At.Sub(first).Seconds(), strings.Join(parts, " "))
}

func netPerfRecorderError(label string, recorder *netPerfRecorder) {
	recorder.mu.Lock()
	err := recorder.err
	recorder.mu.Unlock()
	if err != nil {
		fmt.Printf("NETPERF_DEBUG %s reader stopped: %v\n", label, err)
	}
}

func netPerfFormat(summary netPerfSummary) string {
	keys := make([]string, 0, len(summary.ByType))
	for key := range summary.ByType {
		keys = append(keys, key)
	}
	sort.Strings(keys)
	parts := make([]string, 0, len(keys))
	for _, key := range keys {
		stat := summary.ByType[key]
		parts = append(parts, fmt.Sprintf("%s=%d/%.0fB", key, stat.Count, stat.AvgBytes))
	}
	return fmt.Sprintf("msgs=%d (%.1f/s) bytes=%d (%.1f KB/s) | %s",
		summary.Messages, summary.MsgsPerS, summary.Bytes, summary.KbPerS, strings.Join(parts, " "))
}

func netPerfEmit(name string, host, guest netPerfSummary, seconds float64) {
	payload := map[string]any{
		"scenario": name,
		"seconds":  seconds,
		"host":     host,
		"guest":    guest,
	}
	encoded, _ := json.Marshal(payload)
	fmt.Printf("NETPERF_JSON %s\n", encoded)
	fmt.Printf("NETPERF %s host: %s\n", name, netPerfFormat(host))
	if guest.Messages > 0 || guest.Bytes > 0 {
		fmt.Printf("NETPERF %s guest: %s\n", name, netPerfFormat(guest))
	}
}

// statePacket builds the same `state` payload the client sends at 12 Hz.
func statePacket(x, z float64) []byte {
	data, _ := json.Marshal(map[string]any{
		"type": "state", "x": x, "y": 0.76, "z": z, "rotation": 0.0, "regen": 1.0,
	})
	return data
}

func botStatesPacket(botIDs []int, count int) []byte {
	bots := make([]map[string]any, 0, count)
	for index := 0; index < count && index < len(botIDs); index++ {
		bots = append(bots, map[string]any{
			"id": botIDs[index], "x": float64(index) - 1.0, "y": 0.76, "z": 22.0,
			"rotation": 0.0, "max_hp": 1000.0, "hp": 900.0, "attack_damage": 39.0,
			"alive": true, "animation": "run",
		})
	}
	data, _ := json.Marshal(map[string]any{"type": "bot_states", "bots": bots})
	return data
}

func shellStatePacket() []byte {
	data, _ := json.Marshal(map[string]any{
		"type": "shell_state",
		"shell": map[string]any{
			"alive": true, "x": 0.0, "y": 0.45, "z": 0.0,
			"phase": "active", "timer": 12.0, "spawn_id": 1,
		},
	})
	return data
}

type netPerfSender struct {
	t       *testing.T
	conn    *websocket.Conn
	writeMu sync.Mutex
	stop    chan struct{}
	wg      sync.WaitGroup
	counts  map[string]int
	mu      sync.Mutex
}

func newNetPerfSender(t *testing.T, conn *websocket.Conn) *netPerfSender {
	return &netPerfSender{t: t, conn: conn, stop: make(chan struct{}), counts: map[string]int{}}
}

func (s *netPerfSender) add(kind string) {
	s.mu.Lock()
	s.counts[kind]++
	s.mu.Unlock()
}

func (s *netPerfSender) snapshot() map[string]int {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := map[string]int{}
	for key, value := range s.counts {
		out[key] = value
	}
	return out
}

// every starts a goroutine that writes one packet per interval until stop.
func (s *netPerfSender) every(interval time.Duration, kind string, build func() []byte) {
	s.wg.Add(1)
	go func() {
		defer s.wg.Done()
		ticker := time.NewTicker(interval)
		defer ticker.Stop()
		for {
			select {
			case <-s.stop:
				return
			case <-ticker.C:
				s.writeMu.Lock()
				err := s.conn.WriteMessage(websocket.TextMessage, build())
				s.writeMu.Unlock()
				if err != nil {
					return
				}
				s.add(kind)
			}
		}
	}()
}

func (s *netPerfSender) writeOnce(kind string, data []byte) {
	s.writeMu.Lock()
	err := s.conn.WriteMessage(websocket.TextMessage, data)
	s.writeMu.Unlock()
	if err == nil {
		s.add(kind)
	}
}

func (s *netPerfSender) close() {
	close(s.stop)
	s.wg.Wait()
}

func netPerfSkip(t *testing.T) {
	t.Helper()
	if os.Getenv("NETPERF") != "1" {
		t.Skip("set NETPERF=1 to run the live WebSocket traffic measurement")
	}
}

func netPerfMatchPlayers(t *testing.T, conn *websocket.Conn) (wsOutgoing, []int) {
	t.Helper()
	start := readUntilType(t, conn, "match_start")
	botIDs := make([]int, 0, roomSlots)
	for _, player := range start.MatchPlayers {
		if player.Bot {
			botIDs = append(botIDs, int(player.ID))
		}
	}
	return start, botIDs
}

func TestNetPerfTraffic(t *testing.T) {
	netPerfSkip(t)
	// Scenario A: one human (host) + 5 server bots. This is the "solo" case the
	// user says has no lag.
	t.Run("solo_host_with_bots", func(t *testing.T) {
		hub := newWebSocketHub(nil)
		server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
		defer server.Close()

		host := dialTestClient(t, server.URL)
		_ = readUntilType(t, host, "welcome")
		if err := host.WriteJSON(map[string]any{
			"type": "join", "name": "Host", "class": 0, "class_name": "warrior", "player_id": 101,
		}); err != nil {
			t.Fatalf("host join: %v", err)
		}
		joined := readUntilType(t, host, "room_joined")
		hub.startRoom(joined.RoomID)
		_, botIDs := netPerfMatchPlayers(t, host)
		readySockets(t, host)

		recorder := &netPerfRecorder{}
		go recorder.run(host)
		sender := newNetPerfSender(t, host)
		sender.every(83*time.Millisecond, "state", func() []byte { return statePacket(1.0, 20.0) })
		sender.every(100*time.Millisecond, "shell_state", shellStatePacket)
		sender.every(83*time.Millisecond, "bot_states", func() []byte {
			return botStatesPacket(botIDs, len(botIDs))
		})

		const seconds = 6.0
		time.Sleep(time.Duration(seconds * float64(time.Second)))
		sender.close()
		time.Sleep(200 * time.Millisecond)
		netPerfEmit("solo_host_with_bots", netPerfSummarize(recorder.snapshot(), seconds), netPerfSummary{}, seconds)
		fmt.Printf("NETPERF solo_host_with_bots sent: %v\n", sender.snapshot())
	})

	// Scenario B: two humans in the lobby, match not started yet. This is the
	// exact "second human just appeared" moment, before any fight or visibility.
	t.Run("two_humans_lobby", func(t *testing.T) {
		hub := newWebSocketHub(nil)
		server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
		defer server.Close()

		host := dialTestClient(t, server.URL)
		guest := dialTestClient(t, server.URL)
		_ = readUntilType(t, host, "welcome")
		_ = readUntilType(t, guest, "welcome")
		joinPair(t, host, guest, 101, 102)

		hostRecorder := &netPerfRecorder{}
		guestRecorder := &netPerfRecorder{}
		go hostRecorder.run(host)
		go guestRecorder.run(guest)

		const seconds = 4.0
		time.Sleep(time.Duration(seconds * float64(time.Second)))
		netPerfEmit("two_humans_lobby", netPerfSummarize(hostRecorder.snapshot(), seconds), netPerfSummarize(guestRecorder.snapshot(), seconds), seconds)
	})

	// Scenario C: two humans in a live match with 4 bots. This is the case the
	// user says lags. Every client sends exactly what the real client sends.
	t.Run("two_humans_match", func(t *testing.T) {
		hub := newWebSocketHub(nil)
		server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
		defer server.Close()

		host := dialTestClient(t, server.URL)
		guest := dialTestClient(t, server.URL)
		_ = readUntilType(t, host, "welcome")
		_ = readUntilType(t, guest, "welcome")
		hostJoined, _ := joinPair(t, host, guest, 101, 102)
		hub.startRoom(hostJoined.RoomID)
		_, hostBots := netPerfMatchPlayers(t, host)
		netPerfMatchPlayers(t, guest)
		readySockets(t, host, guest)

		hostRecorder := &netPerfRecorder{}
		guestRecorder := &netPerfRecorder{}
		go hostRecorder.run(host)
		go guestRecorder.run(guest)

		hostSender := newNetPerfSender(t, host)
		hostSender.every(83*time.Millisecond, "state", func() []byte { return statePacket(1.0, 20.0) })
		hostSender.every(100*time.Millisecond, "shell_state", shellStatePacket)
		hostSender.every(83*time.Millisecond, "bot_states", func() []byte {
			return botStatesPacket(hostBots, len(hostBots))
		})
		guestSender := newNetPerfSender(t, guest)
		guestSender.every(83*time.Millisecond, "state", func() []byte { return statePacket(-1.0, -20.0) })

		const seconds = 8.0
		time.Sleep(time.Duration(seconds * float64(time.Second)))
		hostSender.close()
		guestSender.close()
		time.Sleep(200 * time.Millisecond)
		hostMessages := hostRecorder.snapshot()
		guestMessages := guestRecorder.snapshot()
		netPerfDebugWindow("host", hostMessages)
		netPerfDebugWindow("guest", guestMessages)
		netPerfRecorderError("host", hostRecorder)
		netPerfRecorderError("guest", guestRecorder)
		netPerfEmit("two_humans_match", netPerfSummarize(hostMessages, seconds), netPerfSummarize(guestMessages, seconds), seconds)
		fmt.Printf("NETPERF two_humans_match sent host: %v guest: %v\n", hostSender.snapshot(), guestSender.snapshot())
	})

	// Scenario D: a guest must never relay bot_states. The client guard is
	// `is_host`, the server guard is `room.hostID != client.id`. Prove the
	// server drops it: the host must not receive a guest bot_states echo.
	t.Run("guest_bot_states_rejected", func(t *testing.T) {
		hub := newWebSocketHub(nil)
		server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
		defer server.Close()

		host := dialTestClient(t, server.URL)
		guest := dialTestClient(t, server.URL)
		_ = readUntilType(t, host, "welcome")
		_ = readUntilType(t, guest, "welcome")
		hostJoined, _ := joinPair(t, host, guest, 101, 102)
		hub.startRoom(hostJoined.RoomID)
		_, hostBots := netPerfMatchPlayers(t, host)
		netPerfMatchPlayers(t, guest)
		readySockets(t, host, guest)

		recorder := &netPerfRecorder{}
		go recorder.run(host)
		time.Sleep(300 * time.Millisecond)
		recorder.reset()

		if err := guest.WriteMessage(websocket.TextMessage, botStatesPacket(hostBots, len(hostBots))); err != nil {
			t.Fatalf("guest bot_states: %v", err)
		}
		time.Sleep(400 * time.Millisecond)
		summary := netPerfSummarize(recorder.snapshot(), 0.4)
		if stat, ok := summary.ByType["bot_states"]; ok && stat.Count > 0 {
			t.Fatalf("guest bot_states was relayed to the host: %+v", stat)
		}
		fmt.Printf("NETPERF guest_bot_states_rejected host received: %s\n", netPerfFormat(summary))
	})
}
