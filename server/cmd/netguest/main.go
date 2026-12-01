package main

// netguest is a headless WebSocket guest used only for local perf measurements:
// it occupies one human slot in a room and sends the same 12 Hz `state` packets
// a real guest client sends. It does not simulate bots, damage or any game
// rules; the goal is to make the server see a second human while the real
// client under test renders the match.
//
//   go run ./cmd/netguest -url ws://127.0.0.1:8090/ws -id 202 -name NetGuest \
//     -class 1 -seconds 45
//
// Prints NETGUEST_* lines and a per-type message summary on exit.

import (
	"encoding/json"
	"flag"
	"fmt"
	"log"
	"math"
	"os"
	"os/signal"
	"sort"
	"strings"
	"sync"
	"syscall"
	"time"

	"github.com/gorilla/websocket"
)

type envelope struct {
	Type         string          `json:"type"`
	ID           int64           `json:"id"`
	RoomID       int64           `json:"room_id"`
	HostID       int64           `json:"host_id"`
	MatchPlayers []matchPlayer   `json:"match_players"`
	Bots         json.RawMessage `json:"bots"`
}

type matchPlayer struct {
	ID   int64  `json:"id"`
	Bot  bool   `json:"bot"`
	Team int    `json:"team"`
	Name string `json:"name"`
}

type counters struct {
	mu     sync.Mutex
	count  map[string]int
	bytes  map[string]int
	total  int
	totalB int
}

func newCounters() *counters {
	return &counters{count: map[string]int{}, bytes: map[string]int{}}
}

func (c *counters) add(kind string, size int) {
	c.mu.Lock()
	c.count[kind]++
	c.bytes[kind] += size
	c.total++
	c.totalB += size
	c.mu.Unlock()
}

func (c *counters) summary(seconds float64) string {
	c.mu.Lock()
	defer c.mu.Unlock()
	keys := make([]string, 0, len(c.count))
	for key := range c.count {
		keys = append(keys, key)
	}
	sort.Strings(keys)
	parts := make([]string, 0, len(keys))
	for _, key := range keys {
		parts = append(parts, fmt.Sprintf("%s=%d/%.0fB", key, c.count[key], float64(c.bytes[key])/float64(c.count[key])))
	}
	return fmt.Sprintf("msgs=%d (%.1f/s) bytes=%d (%.1f KB/s) | %s",
		c.total, float64(c.total)/seconds, c.totalB, float64(c.totalB)/1024.0/seconds, strings.Join(parts, " "))
}

func main() {
	url := flag.String("url", "ws://127.0.0.1:8090/ws", "server websocket url")
	playerID := flag.Int64("id", 202, "positive player id (local server without a database)")
	name := flag.String("name", "NetGuest", "nickname")
	class := flag.Int("class", 1, "hero class 0..2")
	seconds := flag.Float64("seconds", 45, "how long to keep playing after match_start")
	flag.Parse()

	log.SetFlags(log.Ltime | log.Lmicroseconds)
	conn, _, err := websocket.DefaultDialer.Dial(*url, nil)
	if err != nil {
		log.Fatalf("dial: %v", err)
	}
	defer conn.Close()

	var writeMu sync.Mutex
	write := func(value any) error {
		data, err := json.Marshal(value)
		if err != nil {
			return err
		}
		writeMu.Lock()
		defer writeMu.Unlock()
		return conn.WriteMessage(websocket.TextMessage, data)
	}

	recv := newCounters()
	started := time.Now()
	matchStarted := make(chan struct{}, 1)
	done := make(chan struct{})

	go func() {
		for {
			_, data, err := conn.ReadMessage()
			if err != nil {
				close(done)
				return
			}
			var message envelope
			_ = json.Unmarshal(data, &message)
			recv.add(message.Type, len(data))
			switch message.Type {
			case "welcome":
				log.Printf("NETGUEST welcome id=%d", message.ID)
			case "room_joined":
				log.Printf("NETGUEST room=%d host=%d", message.RoomID, message.HostID)
			case "match_start":
				log.Printf("NETGUEST match_start room=%d host=%d players=%d", message.RoomID, message.HostID, len(message.MatchPlayers))
				select {
				case matchStarted <- struct{}{}:
				default:
				}
			case "match_finished":
				log.Printf("NETGUEST match_finished")
			}
		}
	}()

	if err := write(map[string]any{
		"type": "join", "name": *name, "class": *class,
		"class_name": []string{"warrior", "mage", "fairy"}[*class],
		"player_id":  *playerID,
	}); err != nil {
		log.Fatalf("join: %v", err)
	}
	log.Printf("NETGUEST joined as %s id=%d", *name, *playerID)

	select {
	case <-matchStarted:
	case <-time.After(75 * time.Second):
		log.Printf("NETGUEST no match_start in 75s, exiting")
		return
	case <-done:
		return
	}

	// Walk in a small circle near the guest base; the exact route does not
	// matter, only that a real human-shaped state stream exists at 12 Hz.
	stop := make(chan struct{})
	signalChannel := make(chan os.Signal, 1)
	signal.Notify(signalChannel, os.Interrupt, syscall.SIGTERM)
	go func() {
		select {
		case <-signalChannel:
		case <-stop:
		}
		close(stop)
	}()

	ticker := time.NewTicker(83 * time.Millisecond)
	defer ticker.Stop()
	startedAt := time.Now()
	for {
		select {
		case <-stop:
			goto finished
		case <-done:
			goto finished
		case <-ticker.C:
			t := time.Since(startedAt).Seconds()
			x := -2.0 + math.Cos(t*0.6)*1.5
			z := -26.0 + math.Sin(t*0.6)*1.5
			if err := write(map[string]any{
				"type": "state", "x": x, "y": 0.76, "z": z,
				"rotation": math.Pi, "regen": 1.0,
			}); err != nil {
				goto finished
			}
			if time.Since(startedAt).Seconds() >= *seconds {
				goto finished
			}
		}
	}

finished:
	elapsed := time.Since(started).Seconds()
	fmt.Printf("NETGUEST_SUMMARY %s\n", recv.summary(elapsed))
}
