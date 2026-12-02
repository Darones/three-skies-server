package main

// Load test for the live-match WebSocket path: N rooms x 6 clients, the real
// 12 Hz state protocol, delivery-latency percentiles, goroutine/RSS/CPU
// accounting, and a disconnect phase that proves the grace slots do not leak.
//
// It is skipped unless asked for. Run it through cmd on Windows (PowerShell
// splits dotted flags before they reach the test binary):
//
//	cmd /c "go test . -run TestLoadSixPerRoom -v -count=1 -args -load.run=true -load.rooms=10 -load.seconds=60"
//
// Results are printed as LOADTEST lines. The test is white-box on purpose: it
// builds the same wsHub the binary builds (with a nil DB, which
// newWebSocketHub already supports for server-only mode), but every client is
// a real WebSocket over loopback TCP, so dialing, JSON, send buffers and the
// hub lock are all exercised.

import (
	"encoding/json"
	"flag"
	"fmt"
	"math"
	"net/http"
	"net/http/httptest"
	"runtime"
	"runtime/metrics"
	"sort"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/gorilla/websocket"
)

var (
	loadRun     = flag.Bool("load.run", false, "run the 6-clients-per-room WebSocket load test")
	loadRooms   = flag.Int("load.rooms", 10, "number of rooms in the load test")
	loadSeconds = flag.Int("load.seconds", 60, "measurement duration in seconds")
	loadHz      = flag.Int("load.hz", 12, "state packets per second per client")
	loadGrace   = flag.Int("load.grace", 5, "grace window in seconds for the disconnect phase")
	loadWarmup  = flag.Int("load.warmup", 2, "warmup seconds before the measurement window")
)

type loadIncoming struct {
	Type         string          `json:"type"`
	ID           int64           `json:"id"`
	HostID       int64           `json:"host_id"`
	RoomID       int64           `json:"room_id"`
	Rotation     float64         `json:"rotation"`
	Error        string          `json:"error"`
	MatchPlayers []wsMatchPlayer `json:"match_players"`
}

type loadClient struct {
	room     *loadRoom
	index    int
	playerID int64
	conn     *websocket.Conn
	id       int64
	roomID   int64
	peers    map[int64]*loadClient
	seq      atomic.Int64
	sentAt   []atomic.Int64
	lats     []int64

	msgsIn   atomic.Int64
	bytesIn  atomic.Int64
	msgsOut  atomic.Int64
	bytesOut atomic.Int64
	readFail atomic.Bool
	closing  atomic.Bool

	stateMsgs atomic.Int64
	missSeq   atomic.Int64
	missPeer  atomic.Int64
	missSent  atomic.Int64
	latMu     sync.Mutex

	writeMu sync.Mutex
}

type loadRoom struct {
	id      int64
	clients [roomSlots]*loadClient
	hostID  int64
}

type loadSample struct {
	at         time.Time
	goroutines int
	rss        uint64
	heap       uint64
}

type loadSampler struct {
	mu      sync.Mutex
	samples []loadSample
}

func (s *loadSampler) add(sample loadSample) {
	s.mu.Lock()
	s.samples = append(s.samples, sample)
	s.mu.Unlock()
}

func (s *loadSampler) peak() (goroutines int, rss uint64, heap uint64) {
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, sample := range s.samples {
		if sample.goroutines > goroutines {
			goroutines = sample.goroutines
		}
		if sample.rss > rss {
			rss = sample.rss
		}
		if sample.heap > heap {
			heap = sample.heap
		}
	}
	return goroutines, rss, heap
}

// loadJoin dials one client, joins and waits for match_start. All 6 joins of a
// room race each other on purpose; the hub must put them in one room.
func loadJoin(serverURL string, room *loadRoom, index int, playerID int64) error {
	url := "ws" + strings.TrimPrefix(serverURL, "http")
	conn, _, err := websocket.DefaultDialer.Dial(url, nil)
	if err != nil {
		return fmt.Errorf("dial: %w", err)
	}
	client := &loadClient{
		room:     room,
		index:    index,
		playerID: playerID,
		conn:     conn,
		sentAt:   make([]atomic.Int64, *loadSeconds**loadHz+4096),
	}
	room.clients[index] = client

	var welcome loadIncoming
	if err := conn.ReadJSON(&welcome); err != nil {
		return fmt.Errorf("welcome: %w", err)
	}
	if welcome.Type != "welcome" {
		return fmt.Errorf("first packet is %q, want welcome", welcome.Type)
	}
	client.id = welcome.ID

	class := index % 3
	classNames := []string{"", "mage", "fairy"}
	if err := conn.WriteJSON(map[string]any{
		"type": "join", "name": fmt.Sprintf("Load %d-%d", room.id, index),
		"class": class, "class_name": classNames[class], "player_id": playerID,
	}); err != nil {
		return fmt.Errorf("join: %w", err)
	}
	_ = conn.SetReadDeadline(time.Now().Add(20 * time.Second))
	for {
		var message loadIncoming
		if err := conn.ReadJSON(&message); err != nil {
			return fmt.Errorf("join read: %w", err)
		}
		if message.Type == "error" {
			return fmt.Errorf("join rejected: %s", message.Error)
		}
		if message.Type != "match_start" {
			continue
		}
		client.roomID = message.RoomID
		client.room.hostID = message.HostID
		break
	}
	// The match starts only after every human acknowledges its loading screen.
	if err := conn.WriteJSON(map[string]any{"type": "client_ready"}); err != nil {
		return fmt.Errorf("client_ready: %w", err)
	}
	for {
		var message loadIncoming
		if err := conn.ReadJSON(&message); err != nil {
			return fmt.Errorf("begin read: %w", err)
		}
		if message.Type == "match_begin" {
			break
		}
	}
	_ = conn.SetReadDeadline(time.Time{})
	return nil
}

// loadStatePacket writes the same shape the game client sends at 12 Hz. The
// sequence number rides in "rotation": the server echoes it untouched in the
// relayed state packet, which gives every packet a unique id for latency
// measurement without adding a field the game protocol does not have.
func loadStatePacket(buf []byte, seq int64, idx int) []byte {
	buf = append(buf[:0], `{"type":"state","x":`...)
	buf = strconv.AppendFloat(buf, float64(idx)-2.5, 'f', 2, 64)
	buf = append(buf, `,"y":0.76,"z":20,"rotation":`...)
	buf = strconv.AppendInt(buf, seq, 10)
	buf = append(buf, `,"regen":1}`...)
	return buf
}

func (c *loadClient) sender(start <-chan struct{}, stop <-chan struct{}, wg *sync.WaitGroup) {
	defer wg.Done()
	select {
	case <-start:
	case <-stop:
		return
	}
	interval := time.Second / time.Duration(*loadHz)
	ticker := time.NewTicker(interval)
	defer ticker.Stop()
	buf := make([]byte, 0, 128)
	for {
		select {
		case <-stop:
			return
		case <-ticker.C:
			seq := c.seq.Add(1)
			if seq >= int64(len(c.sentAt)) {
				continue
			}
			c.sentAt[seq].Store(time.Now().UnixNano())
			buf = loadStatePacket(buf, seq, c.index)
			c.writeMu.Lock()
			err := c.conn.WriteMessage(websocket.TextMessage, buf)
			c.writeMu.Unlock()
			if err != nil {
				return
			}
			c.msgsOut.Add(1)
			c.bytesOut.Add(int64(len(buf)))
		}
	}
}

func (c *loadClient) reader(measuring *atomic.Bool, wg *sync.WaitGroup) {
	defer wg.Done()
	var message loadIncoming
	for {
		_, data, err := c.conn.ReadMessage()
		if err != nil {
			if !c.closing.Load() {
				c.readFail.Store(true)
			}
			return
		}
		c.msgsIn.Add(1)
		c.bytesIn.Add(int64(len(data)))
		if !measuring.Load() {
			continue
		}
		if err := json.Unmarshal(data, &message); err != nil {
			continue
		}
		if message.Type != "state" {
			continue
		}
		c.stateMsgs.Add(1)
		seq := int64(math.Round(message.Rotation))
		if seq <= 0 || seq >= int64(len(c.sentAt)) {
			c.missSeq.Add(1)
			continue
		}
		peer := c.peers[message.ID]
		if peer == nil {
			c.missPeer.Add(1)
			continue
		}
		sent := peer.sentAt[seq].Load()
		if sent <= 0 {
			c.missSent.Add(1)
			continue
		}
		latency := time.Now().UnixNano() - sent
		// This Windows box reports time.Now with ~0.2 ms granularity, so a
		// sub-granularity loopback delivery can read as the same nanosecond.
		// A negative value is clock quantisation, not time travel.
		if latency < 0 {
			latency = 0
		}
		c.latMu.Lock()
		c.lats = append(c.lats, latency)
		c.latMu.Unlock()
	}
}

func loadPercentile(values []int64, fraction float64) time.Duration {
	if len(values) == 0 {
		return 0
	}
	index := int(float64(len(values)-1) * fraction)
	return time.Duration(values[index])
}

func loadFormatBytes(bytes uint64) string {
	const unit = 1024.0
	value := float64(bytes)
	if value < unit {
		return fmt.Sprintf("%.0f B", value)
	}
	if value < unit*unit {
		return fmt.Sprintf("%.1f KiB", value/unit)
	}
	return fmt.Sprintf("%.1f MiB", value/unit/unit)
}

func TestLoadSixPerRoom(t *testing.T) {
	if !*loadRun {
		t.Skip("set -args -load.run=true to run the live WebSocket load test")
	}
	if *loadRooms < 1 || *loadSeconds < 5 || *loadHz < 1 {
		t.Fatalf("invalid load parameters: rooms=%d seconds=%d hz=%d", *loadRooms, *loadSeconds, *loadHz)
	}

	runtime.GC()
	var mem runtime.MemStats
	runtime.ReadMemStats(&mem)
	baselineGoroutines := runtime.NumGoroutine()
	baselineHeap := mem.HeapAlloc
	baselineRSS, _ := loadProcessRSS()
	cpuStart := loadProcessCPU()

	hub := newWebSocketHub(nil)
	hub.grace = time.Duration(*loadGrace) * time.Second
	server := httptest.NewServer(http.HandlerFunc(hub.handleWebSocket))
	defer server.Close()

	rooms := make([]*loadRoom, *loadRooms)
	for index := range rooms {
		rooms[index] = &loadRoom{id: int64(1000 + index)}
	}

	var joinWG sync.WaitGroup
	var dialErrors atomic.Int64
	rampStart := time.Now()
	for roomIndex := 0; roomIndex < *loadRooms; roomIndex++ {
		room := rooms[roomIndex]
		for slot := 0; slot < roomSlots; slot++ {
			joinWG.Add(1)
			go func(room *loadRoom, slot int, roomIndex int) {
				defer joinWG.Done()
				playerID := int64(roomIndex*100 + slot + 1)
				if err := loadJoin(server.URL, room, slot, playerID); err != nil {
					dialErrors.Add(1)
					t.Logf("room %d slot %d: %v", roomIndex, slot, err)
				}
			}(room, slot, roomIndex)
		}
	}
	joinWG.Wait()
	rampDuration := time.Since(rampStart)
	rampCPU := loadProcessCPU() - cpuStart

	// The hub does its own matchmaking: the six clients of one test room may
	// not be the six the server put together (a racing join can fill any
	// waiting room). Peer maps must therefore come from the room_id the server
	// reported in match_start, not from the goroutine that dialled the socket.
	allClients := make([]*loadClient, 0, *loadRooms*roomSlots)
	groups := make(map[int64][]*loadClient, *loadRooms)
	for _, room := range rooms {
		for _, client := range room.clients {
			if client == nil || client.roomID == 0 {
				continue
			}
			allClients = append(allClients, client)
			groups[client.roomID] = append(groups[client.roomID], client)
		}
	}
	connections := len(allClients)
	if connections != *loadRooms*roomSlots {
		t.Fatalf("only %d/%d clients reached match_start (dial errors=%d)", connections, *loadRooms*roomSlots, dialErrors.Load())
	}
	if len(groups) != *loadRooms {
		t.Fatalf("%d server rooms for %d rooms of %d clients", len(groups), *loadRooms, roomSlots)
	}
	for roomID, members := range groups {
		if len(members) != roomSlots {
			t.Fatalf("server room %d has %d clients, want %d", roomID, len(members), roomSlots)
		}
		byID := make(map[int64]*loadClient, roomSlots)
		for _, member := range members {
			byID[member.id] = member
		}
		for _, member := range members {
			member.peers = byID
		}
	}

	var readersWG sync.WaitGroup
	var sendersWG sync.WaitGroup
	var measuring atomic.Bool
	start := make(chan struct{})
	stop := make(chan struct{})
	for _, client := range allClients {
		readersWG.Add(1)
		go client.reader(&measuring, &readersWG)
		sendersWG.Add(1)
		go client.sender(start, stop, &sendersWG)
	}

	sampler := &loadSampler{}
	samplerStop := make(chan struct{})
	var samplerWG sync.WaitGroup
	samplerWG.Add(1)
	go func() {
		defer samplerWG.Done()
		ticker := time.NewTicker(500 * time.Millisecond)
		defer ticker.Stop()
		for {
			select {
			case <-samplerStop:
				return
			case <-ticker.C:
				heap := uint64(0)
				if stats, ok := loadHeapAlloc(); ok {
					heap = stats
				}
				rss, _ := loadProcessRSS()
				sampler.add(loadSample{
					at:         time.Now(),
					goroutines: runtime.NumGoroutine(),
					rss:        rss,
					heap:       heap,
				})
			}
		}
	}()

	time.Sleep(time.Duration(*loadWarmup) * time.Second)
	sampler.add(loadSample{at: time.Now(), goroutines: runtime.NumGoroutine(), rss: mustRSS(), heap: mustHeap()})
	measureStart := time.Now()
	measureCPUStart := loadProcessCPU()
	var memBefore, memAfter runtime.MemStats
	runtime.ReadMemStats(&memBefore)
	measuring.Store(true)
	close(start)
	time.Sleep(time.Duration(*loadSeconds) * time.Second)
	measureCPU := loadProcessCPU() - measureCPUStart
	runtime.ReadMemStats(&memAfter)
	measureWall := time.Since(measureStart)
	measuring.Store(false)
	close(stop)
	sendersWG.Wait()

	var latencies []int64
	totalMsgsIn, totalMsgsOut, totalBytesIn, totalBytesOut := int64(0), int64(0), int64(0), int64(0)
	readFailures := 0
	stateMsgs := int64(0)
	missSeq, missPeer, missSent := int64(0), int64(0), int64(0)
	for _, client := range allClients {
		client.latMu.Lock()
		latencies = append(latencies, client.lats...)
		client.latMu.Unlock()
		totalMsgsIn += client.msgsIn.Load()
		totalMsgsOut += client.msgsOut.Load()
		totalBytesIn += client.bytesIn.Load()
		totalBytesOut += client.bytesOut.Load()
		stateMsgs += client.stateMsgs.Load()
		missSeq += client.missSeq.Load()
		missPeer += client.missPeer.Load()
		missSent += client.missSent.Load()
		if client.readFail.Load() {
			readFailures++
		}
	}
	sort.Slice(latencies, func(i, j int) bool { return latencies[i] < latencies[j] })
	p50 := loadPercentile(latencies, 0.50)
	p95 := loadPercentile(latencies, 0.95)
	p99 := loadPercentile(latencies, 0.99)
	pMax := loadPercentile(latencies, 1.0)
	peakGoroutines, peakRSS, peakHeap := sampler.peak()

	seconds := measureWall.Seconds()
	connectionsPerSecond := float64(connections) / rampDuration.Seconds()
	fmt.Printf("LOADTEST config rooms=%d clients=%d hz=%d duration=%.1fs\n",
		*loadRooms, connections, *loadHz, seconds)
	fmt.Printf("LOADTEST connect clients=%d ramp=%.3fs rate=%.1f conn/s join_cpu=%.2fs errors=%d\n",
		connections, rampDuration.Seconds(), connectionsPerSecond, rampCPU, dialErrors.Load())
	fmt.Printf("LOADTEST delivery samples=%d states=%d miss_seq=%d miss_peer=%d miss_sent=%d p50=%.2fms p95=%.2fms p99=%.2fms max=%.2fms\n",
		len(latencies), stateMsgs, missSeq, missPeer, missSent,
		float64(p50)/float64(time.Millisecond),
		float64(p95)/float64(time.Millisecond), float64(p99)/float64(time.Millisecond),
		float64(pMax)/float64(time.Millisecond))
	fmt.Printf("LOADTEST traffic msgs_in=%.0f/s msgs_out=%.0f/s in=%.1f KiB/s out=%.1f KiB/s total_msgs_in=%d read_failures=%d\n",
		float64(totalMsgsIn)/seconds, float64(totalMsgsOut)/seconds,
		float64(totalBytesIn)/1024.0/seconds, float64(totalBytesOut)/1024.0/seconds,
		totalMsgsIn, readFailures)
	fmt.Printf("LOADTEST resources cpu=%.2fs (%.2f cores) rss=base %s peak %s heap=base %s peak %s\n",
		measureCPU, measureCPU/seconds,
		loadFormatBytes(baselineRSS), loadFormatBytes(peakRSS),
		loadFormatBytes(baselineHeap), loadFormatBytes(peakHeap))
	allocBytes := memAfter.TotalAlloc - memBefore.TotalAlloc
	allocCount := memAfter.Mallocs - memBefore.Mallocs
	gcCount := memAfter.NumGC - memBefore.NumGC
	fmt.Printf("LOADTEST alloc rate=%.2f MiB/s mallocs=%.0f/s alloc_per_observed_msg=%.1f gcs=%d\n",
		float64(allocBytes)/1024.0/1024.0/seconds, float64(allocCount)/seconds,
		float64(allocBytes)/float64(maxInt(1, int(totalMsgsIn))), gcCount)
	fmt.Printf("LOADTEST goroutines baseline=%d peak=%d\n", baselineGoroutines, peakGoroutines)

	if dialErrors.Load() != 0 || readFailures != 0 {
		t.Errorf("errors during load: dial=%d read=%d, want 0", dialErrors.Load(), readFailures)
	}
	if p99 > 100*time.Millisecond {
		t.Errorf("p99 delivery latency %s exceeds 100ms", p99)
	}

	// Disconnect phase: one client per room drops without a close frame, the
	// grace slot must expire, the other five must keep playing, and the hub
	// must not accumulate ghosts, goroutines or memory.
	beforeGraceGoroutines := runtime.NumGoroutine()
	for _, members := range groups {
		client := members[0]
		if client != nil {
			client.closing.Store(true)
			_ = client.conn.Close()
		}
	}
	waitDeadline := time.Now().Add(time.Duration(*loadGrace+8) * time.Second)
	ghosts := -1
	for time.Now().Before(waitDeadline) {
		hub.mu.Lock()
		ghosts = 0
		for _, room := range hub.rooms {
			ghosts += len(room.ghosts)
		}
		hub.mu.Unlock()
		if ghosts == 0 {
			break
		}
		time.Sleep(250 * time.Millisecond)
	}
	time.Sleep(500 * time.Millisecond)
	hub.mu.Lock()
	roomCount := len(hub.rooms)
	botReplacements := 0
	humansLeft := 0
	for _, room := range hub.rooms {
		humansLeft += room.humanCount
		for slot := 0; slot < roomSlots; slot++ {
			if room.players[slot] == nil && room.bots[slot] != nil {
				botReplacements++
			}
		}
	}
	hub.mu.Unlock()
	afterGraceGoroutines := runtime.NumGoroutine()
	afterGraceRSS, _ := loadProcessRSS()
	afterGraceHeap := mustHeap()
	fmt.Printf("LOADTEST grace ghosts=%d rooms=%d humans=%d bot_replacements=%d goroutines_before=%d after=%d rss_after=%s heap_after=%s\n",
		ghosts, roomCount, humansLeft, botReplacements,
		beforeGraceGoroutines, afterGraceGoroutines,
		loadFormatBytes(afterGraceRSS), loadFormatBytes(afterGraceHeap))
	if ghosts != 0 {
		t.Errorf("grace slots left behind: %d ghosts", ghosts)
	}
	if roomCount != *loadRooms || humansLeft != *loadRooms*(roomSlots-1) {
		t.Errorf("rooms=%d humans=%d after grace, want %d/%d", roomCount, humansLeft, *loadRooms, *loadRooms*(roomSlots-1))
	}

	for _, client := range allClients {
		client.closing.Store(true)
		_ = client.conn.Close()
	}
	readersWG.Wait()
	close(samplerStop)
	samplerWG.Wait()
	server.Close()

	closedDeadline := time.Now().Add(20 * time.Second)
	finalGoroutines := runtime.NumGoroutine()
	for time.Now().Before(closedDeadline) {
		finalGoroutines = runtime.NumGoroutine()
		if hub.connectedClientCount() == 0 && hub.liveMatchCount() == 0 &&
			finalGoroutines <= baselineGoroutines+maxInt(2, baselineGoroutines/10) {
			break
		}
		time.Sleep(250 * time.Millisecond)
	}
	runtime.GC()
	finalRSS, _ := loadProcessRSS()
	finalHeap := mustHeap()
	fmt.Printf("LOADTEST teardown goroutines_baseline=%d final=%d delta=%+d rss_baseline=%s final=%s heap_baseline=%s final=%s\n",
		baselineGoroutines, finalGoroutines, finalGoroutines-baselineGoroutines,
		loadFormatBytes(baselineRSS), loadFormatBytes(finalRSS),
		loadFormatBytes(baselineHeap), loadFormatBytes(finalHeap))
	if allowed := baselineGoroutines + maxInt(2, baselineGoroutines/10); finalGoroutines > allowed {
		t.Errorf("goroutines after teardown %d exceed baseline %d + 10%% (%d)", finalGoroutines, baselineGoroutines, allowed)
	}
}

func maxInt(a, b int) int {
	if a > b {
		return a
	}
	return b
}

func mustRSS() uint64 {
	rss, _ := loadProcessRSS()
	return rss
}

// loadProcessCPU returns CPU seconds actually consumed by this process.
// /cpu/classes/total includes the idle class, which is GOMAXPROCS x wall time,
// so idle has to be subtracted; on this 32-core box the raw total read as
// 28 cores of "load" while the real figure was ~0.6.
func loadProcessCPU() float64 {
	samples := []metrics.Sample{
		{Name: "/cpu/classes/total:cpu-seconds"},
		{Name: "/cpu/classes/idle:cpu-seconds"},
	}
	metrics.Read(samples)
	total, idle := 0.0, 0.0
	if samples[0].Value.Kind() == metrics.KindFloat64 {
		total = samples[0].Value.Float64()
	}
	if samples[1].Value.Kind() == metrics.KindFloat64 {
		idle = samples[1].Value.Float64()
	}
	used := total - idle
	if used < 0 {
		return 0
	}
	return used
}

func mustHeap() uint64 {
	heap, _ := loadHeapAlloc()
	return heap
}
