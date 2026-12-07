package main

import (
	"encoding/json"
	"math"
	"regexp"
	"testing"
	"time"
)

func newTestClient(id int64, team int, x, z float64) *wsClient {
	return &wsClient{
		id:           id,
		team:         team,
		class:        team % 3,
		x:            x,
		z:            z,
		hasState:     true,
		alive:        true,
		maxHP:        classBaseHP[team%3],
		hp:           classBaseHP[team%3],
		attackDamage: classBaseDamage[team%3],
		send:         make(chan []byte, 64),
		done:         make(chan struct{}),
		lastAttacks:  make(map[string]time.Time),
	}
}

func newTestRoom(clients ...*wsClient) *wsRoom {
	room := &wsRoom{id: 1, state: "live", humanCount: len(clients), hostID: clients[0].id}
	for index, client := range clients {
		client.roomID = room.id
		client.team = index % 2
		client.class = index % 3
		client.maxHP = classBaseHP[client.class]
		client.hp = client.maxHP
		client.attackDamage = classBaseDamage[client.class]
		client.alive = true
		room.players[index] = client
	}
	return room
}

func collectMessages(t *testing.T, client *wsClient) []wsOutgoing {
	t.Helper()
	messages := make([]wsOutgoing, 0)
	for {
		select {
		case data := <-client.send:
			var message wsOutgoing
			if err := json.Unmarshal(data, &message); err != nil {
				t.Fatalf("unmarshal outgoing: %v", err)
			}
			messages = append(messages, message)
		default:
			return messages
		}
	}
}

// deliverTestShard hands the test client a carried shard and runs the real
// delivery path, so tests exercise the same validation as a live match.
func deliverTestShard(hub *wsHub, room *wsRoom, client *wsClient) {
	hub.mu.Lock()
	room.crystal = &wsCrystalState{State: "carried", CarrierID: client.id}
	hub.mu.Unlock()
	baseZ := 27.5
	if client.team == 1 {
		baseZ = -27.5
	}
	client.x = 0
	client.z = baseZ
	hub.handleCrystalDeliver(client, wsIncoming{})
}

func TestServerOwnsMatchGoldAndPurchases(t *testing.T) {
	hub := newWebSocketHub(nil)
	first := newTestClient(1, 0, -40, 0)
	room := newTestRoom(first)
	hub.rooms[room.id] = room

	hub.handleCoinPickup(first, wsIncoming{Amount: 1})
	if first.gold != 1 {
		t.Fatalf("coin pickup did not credit gold: %d", first.gold)
	}

	first.gold = 600
	hub.handleBuyItem(first, wsIncoming{ItemID: "life_amulet"})
	messages := collectMessages(t, first)
	purchased := false
	for _, message := range messages {
		if message.Type == "shop_purchase" && message.ItemID == "life_amulet" && message.OK && message.Gold == 200 {
			purchased = true
		}
	}
	if !purchased {
		t.Fatalf("server did not confirm the item purchase: %+v", messages)
	}
	hub.handleBuyItem(first, wsIncoming{ItemID: "life_amulet"})
	messages = collectMessages(t, first)
	for _, message := range messages {
		if message.Type == "shop_purchase" && message.OK {
			t.Fatalf("duplicate purchase was accepted: %+v", message)
		}
	}

	// A purchase without enough gold must be rejected.
	second := newTestClient(2, 1, -40, 0)
	room.players[1] = second
	second.roomID = room.id
	second.gold = 10
	hub.handleBuyItem(second, wsIncoming{ItemID: "power_glove"})
	messages = collectMessages(t, second)
	for _, message := range messages {
		if message.Type == "shop_purchase" && message.OK {
			t.Fatalf("purchase without gold was accepted: %+v", message)
		}
	}
}

func TestKillCreditsGoldOnce(t *testing.T) {
	hub := newWebSocketHub(nil)
	first := newTestClient(1, 0, 0, 0)
	second := newTestClient(2, 1, 0, 3)
	room := newTestRoom(first, second)
	hub.rooms[room.id] = room

	second.hp = 10
	hub.handleAttackIntent(first, wsIncoming{TargetID: second.id, Skill: "auto", Amount: 50})
	if first.gold != 50 {
		t.Fatalf("kill did not credit 50 gold: %d", first.gold)
	}
	// A second hit on a dead target must not pay again.
	hub.handleAttackIntent(first, wsIncoming{TargetID: second.id, Skill: "auto", Amount: 50})
	if first.gold != 50 {
		t.Fatalf("dead target paid gold twice: %d", first.gold)
	}
}

func TestItemsAffectServerDamageAndLifesteal(t *testing.T) {
	hub := newWebSocketHub(nil)
	first := newTestClient(1, 0, 0, 0)
	second := newTestClient(2, 1, 0, 3)
	room := newTestRoom(first, second)
	hub.rooms[room.id] = room

	first.bought = map[string]bool{"vampire_fang": true, "power_glove": true}
	first.maxHP, first.attackDamage = statsForClient(first)
	if first.attackDamage != classBaseDamage[0]+25 {
		t.Fatalf("power glove was not applied: %v", first.attackDamage)
	}
	first.hp = first.maxHP - 100

	second.bought = map[string]bool{"titan_shell": true}
	second.maxHP, second.attackDamage = statsForClient(second)
	hub.handleAttackIntent(first, wsIncoming{TargetID: second.id, Skill: "auto", Amount: 100})
	expected := second.maxHP - 85 // -15% from titan shell
	if second.hp != expected {
		t.Fatalf("titan shell reduction not applied: hp=%v want=%v", second.hp, expected)
	}
	if first.hp <= first.maxHP-100 {
		t.Fatalf("vampire fang did not heal the attacker: %v", first.hp)
	}

	// Stun is derived from the skill and sent with the damage packet.
	hub.handleAttackIntent(first, wsIncoming{TargetID: second.id, Skill: "fear_ult", Amount: 10})
	messages := collectMessages(t, first)
	stunned := false
	for _, message := range messages {
		if message.Type == "damage" && message.Skill == "fear_ult" && message.Stun > 0 {
			stunned = true
		}
	}
	if !stunned {
		t.Fatalf("fear_ult did not carry a stun: %+v", messages)
	}
}

func TestAutoCooldownsMatchTheClassTable(t *testing.T) {
	got := autoCooldownsMS()
	want := []int{600, 1000, 750}
	if len(got) != len(want) {
		t.Fatalf("len=%d want %d", len(got), len(want))
	}
	for index := range want {
		if got[index] != want[index] {
			t.Fatalf("class %d: got %d ms, want %d ms", index, got[index], want[index])
		}
		if got[index] != int(classAutoInterval(index)/time.Millisecond) {
			t.Fatalf("class %d: welcome table drifted from classAutoInterval", index)
		}
	}
}

func TestDenyLogSamplerLimitsOneLinePerSourcePerSecond(t *testing.T) {
	var sampler denyLogState
	key := denyLogKey(12, -2, "auto", "invalid_source")
	if allowed, _ := sampler.allowed(key); !allowed {
		t.Fatal("first refusal line was suppressed")
	}
	if allowed, _ := sampler.allowed(key); allowed {
		t.Fatal("second refusal line within the gap was written")
	}
	if allowed, _ := sampler.allowed(key); allowed {
		t.Fatal("third refusal line within the gap was written")
	}
	// Age the entry past denyLogGap: the next line must be written and report
	// the two lines it hid, so a long flood leaves a visible count in the log.
	sampler.last[key] = time.Now().Add(-2 * denyLogGap)
	allowed, hidden := sampler.allowed(key)
	if !allowed || hidden != 2 {
		t.Fatalf("allowed=%v hidden=%d, want true/2", allowed, hidden)
	}
	// A different source is a different key and logs immediately.
	if allowed, _ := sampler.allowed(denyLogKey(12, -3, "auto", "invalid_source")); !allowed {
		t.Fatal("a second source was silenced by the first source's window")
	}
}

func TestAttackIntentAutoToleranceAbsorbsJitter(t *testing.T) {
	hub := newWebSocketHub(nil)
	first := newTestClient(1, 0, 0, 0)
	second := newTestClient(2, 1, 0, 3)
	room := newTestRoom(first, second)
	hub.rooms[room.id] = room

	// A warrior auto attack is 600 ms. An intent that lands 120 ms early is the
	// next scheduled shot after a browser frame hitch (the production field log
	// had 47-119 ms shortfalls) and must land; one that lands 300 ms early is a
	// genuinely faster client and must not.
	first.lastAttacks["auto"] = time.Now().Add(-(classAutoInterval(0) - 120*time.Millisecond))
	hub.handleAttackIntent(first, wsIncoming{TargetID: second.id, Skill: "auto"})
	messages := collectMessages(t, first)
	if len(messages) != 1 || messages[0].Type != "damage" {
		t.Fatalf("120 ms jitter was refused: %+v", messages)
	}

	hpBefore := second.hp
	first.lastAttacks["auto"] = time.Now().Add(-(classAutoInterval(0) - 300*time.Millisecond))
	hub.handleAttackIntent(first, wsIncoming{TargetID: second.id, Skill: "auto"})
	messages = collectMessages(t, first)
	if len(messages) != 1 || messages[0].Type != "attack_denied" || messages[0].Reason != "cooldown" {
		t.Fatalf("early client was not refused: %+v", messages)
	}
	if second.hp != hpBefore {
		t.Fatal("refused early hit still changed target hp")
	}

	// The tolerance must not shift the phase forward: after an accepted early
	// hit the next window starts at the scheduled interval, so a client cannot
	// gain 120 ms per attack.
	first.lastAttacks["auto"] = time.Now().Add(-(classAutoInterval(0) - 120*time.Millisecond))
	hub.handleAttackIntent(first, wsIncoming{TargetID: second.id, Skill: "auto"})
	collectMessages(t, first)
	hub.handleAttackIntent(first, wsIncoming{TargetID: second.id, Skill: "auto"})
	messages = collectMessages(t, first)
	if len(messages) != 1 || messages[0].Type != "attack_denied" {
		t.Fatalf("tolerance accumulated into a faster rate: %+v", messages)
	}
}

func TestAttackIntentStaleBotSourceGetsRoleCorrection(t *testing.T) {
	hub := newWebSocketHub(nil)
	host := newTestClient(1, 0, 0, 0)
	guest := newTestClient(2, 1, 0, 2)
	room := newTestRoom(host, guest)
	room.bots[2] = &wsBot{
		id:           -3,
		class:        0,
		team:         1,
		x:            0,
		z:            2,
		hasState:     true,
		alive:        true,
		maxHP:        450,
		hp:           450,
		attackDamage: 30,
		lastAttacks:  make(map[string]time.Time),
	}
	hub.rooms[room.id] = room

	// The guest still simulates a bot after the role moved away from it. The
	// refusal alone lets it repeat the cast forever; the server has to tell it
	// the authoritative host once.
	hub.handleAttackIntent(guest, wsIncoming{SourceID: -3, TargetID: host.id, Skill: "auto"})
	messages := collectMessages(t, guest)
	hostChanged := 0
	denied := 0
	for _, message := range messages {
		switch message.Type {
		case "host_changed":
			hostChanged++
			if message.HostID != host.id {
				t.Fatalf("host_changed named %d, want %d", message.HostID, host.id)
			}
		case "attack_denied":
			denied++
			if message.Reason != "invalid_source" {
				t.Fatalf("unexpected reason %q", message.Reason)
			}
		}
	}
	if hostChanged != 1 || denied != 1 {
		t.Fatalf("want one host_changed and one denial, got %+v", messages)
	}

	hub.handleAttackIntent(guest, wsIncoming{SourceID: -3, TargetID: host.id, Skill: "auto"})
	messages = collectMessages(t, guest)
	for _, message := range messages {
		if message.Type == "host_changed" {
			t.Fatal("role correction was not rate-limited")
		}
	}

	// The host itself naming a bot that no longer exists gets the canonical
	// roster so it can drop the stale body (a takeover it missed).
	room.bots[2] = nil
	hub.handleAttackIntent(host, wsIncoming{SourceID: -3, TargetID: guest.id, Skill: "auto"})
	messages = collectMessages(t, host)
	roster := false
	for _, message := range messages {
		if message.Type == "bot_roster" {
			roster = true
		}
	}
	if !roster {
		t.Fatalf("missing bot_roster correction: %+v", messages)
	}
}

func TestAttackIntentRejectsDistanceAndCooldown(t *testing.T) {
	hub := newWebSocketHub(nil)
	first := newTestClient(1, 0, 0, 0)
	second := newTestClient(2, 1, 0, 3)
	room := newTestRoom(first, second)
	hub.rooms[room.id] = room

	hub.handleAttackIntent(first, wsIncoming{TargetID: second.id, Skill: "auto"})
	messages := collectMessages(t, first)
	if len(messages) != 1 || messages[0].Type != "damage" {
		t.Fatalf("expected damage, got %+v", messages)
	}
	if second.hp >= second.maxHP {
		t.Fatal("server did not apply in-range damage")
	}

	hpBeforeDenied := second.hp
	hub.handleAttackIntent(first, wsIncoming{TargetID: second.id, Skill: "auto"})
	messages = collectMessages(t, first)
	if len(messages) != 1 || messages[0].Type != "attack_denied" || messages[0].Reason != "cooldown" {
		t.Fatalf("expected cooldown denial, got %+v", messages)
	}
	if second.hp != hpBeforeDenied {
		t.Fatal("denied attack changed target hp")
	}

	second.z = 40
	first.lastAttacks["auto"] = time.Now().Add(-time.Second)
	hub.handleAttackIntent(first, wsIncoming{TargetID: second.id, Skill: "auto"})
	messages = collectMessages(t, first)
	if len(messages) != 1 || messages[0].Type != "attack_denied" || messages[0].Reason != "out_of_range" {
		t.Fatalf("expected out_of_range denial, got %+v", messages)
	}
}

func TestBotAttackIntentUsesBotSource(t *testing.T) {
	hub := newWebSocketHub(nil)
	host := newTestClient(1, 0, 0, 0)
	guest := newTestClient(2, 1, 0, 2)
	room := newTestRoom(host, guest)
	room.bots[2] = &wsBot{
		id:           -3,
		class:        2,
		team:         0,
		x:            0,
		z:            0,
		hasState:     true,
		alive:        true,
		maxHP:        450,
		hp:           450,
		attackDamage: 30,
		lastAttacks:  make(map[string]time.Time),
	}
	hub.rooms[room.id] = room

	hub.handleAttackIntent(host, wsIncoming{SourceID: -3, TargetID: guest.id, Skill: "auto"})
	messages := collectMessages(t, host)
	if len(messages) != 1 || messages[0].Type != "damage" || messages[0].SourceID != -3 {
		t.Fatalf("expected bot damage, got %+v", messages)
	}
	if guest.hp >= guest.maxHP {
		t.Fatal("bot attack did not damage guest")
	}
}

func TestGuestCannotImpersonateBot(t *testing.T) {
	hub := newWebSocketHub(nil)
	host := newTestClient(1, 0, 0, 0)
	guest := newTestClient(2, 1, 0, 2)
	room := newTestRoom(host, guest)
	room.bots[2] = &wsBot{
		id:           -3,
		class:        2,
		team:         0,
		x:            0,
		z:            0,
		hasState:     true,
		alive:        true,
		maxHP:        450,
		hp:           450,
		attackDamage: 30,
		lastAttacks:  make(map[string]time.Time),
	}
	hub.rooms[room.id] = room

	hub.handleAttackIntent(guest, wsIncoming{SourceID: -3, TargetID: host.id, Skill: "auto"})
	messages := collectMessages(t, guest)
	// The refusal now rides with the authoritative host role: the guest that
	// still holds bot bodies must learn it is not the simulation authority.
	denied := false
	for _, message := range messages {
		if message.Type == "attack_denied" && message.Reason == "invalid_source" {
			denied = true
		}
	}
	if !denied {
		t.Fatalf("expected invalid_source denial, got %+v", messages)
	}
	if host.hp != host.maxHP {
		t.Fatal("impersonated bot attack damaged host")
	}
}

func TestBotStatesReachGuests(t *testing.T) {
	hub := newWebSocketHub(nil)
	host := newTestClient(1, 0, 0, 0)
	guest := newTestClient(2, 1, 0, 2)
	room := newTestRoom(host, guest)
	room.bots[2] = &wsBot{
		id:           -3,
		name:         "Бот-Лучница-3",
		class:        2,
		team:         0,
		x:            0,
		z:            -4,
		hasState:     true,
		alive:        true,
		maxHP:        450,
		hp:           450,
		attackDamage: 30,
		lastAttacks:  make(map[string]time.Time),
	}
	hub.rooms[room.id] = room

	hub.relayBotStates(host, wsIncoming{Bots: []wsBotSnapshot{{
		ID: -3, X: 8, Y: 0.76, Z: -6, Rotation: 1.2, MaxHP: 450, HP: 412, AttackDamage: 30, Alive: true, Animation: "run",
	}}})
	hostMessages := collectMessages(t, host)
	if len(hostMessages) != 1 || hostMessages[0].Type != "bot_states" || len(hostMessages[0].Bots) != 1 {
		t.Fatalf("host should receive the server bot state: %+v", hostMessages)
	}
	if hostMessages[0].Bots[0].HP != 450 {
		t.Fatalf("host packet must not change server bot HP: %+v", hostMessages[0].Bots[0])
	}
	messages := collectMessages(t, guest)
	if len(messages) != 1 || messages[0].Type != "bot_states" || len(messages[0].Bots) != 1 {
		t.Fatalf("expected relayed bot state, got %+v", messages)
	}
	bot := messages[0].Bots[0]
	if bot.ID != -3 || bot.X != 8 || bot.HP != 450 || bot.Animation != "run" {
		t.Fatalf("unexpected bot snapshot: %+v", bot)
	}
}

func TestBotSkinRelayIsBounded(t *testing.T) {
	hub := newWebSocketHub(nil)
	host := newTestClient(1, 0, 0, 0)
	guest := newTestClient(2, 1, 0, 2)
	room := newTestRoom(host, guest)
	room.bots[2] = &wsBot{
		id:           -3,
		name:         "БОТ 1234",
		class:        2,
		team:         0,
		alive:        true,
		maxHP:        450,
		hp:           450,
		attackDamage: 30,
		lastAttacks:  make(map[string]time.Time),
	}
	hub.rooms[room.id] = room

	hub.relayBotStates(host, wsIncoming{Bots: []wsBotSnapshot{{
		ID: -3, X: 8, Y: 0.76, Z: -6, Rotation: 1.2, MaxHP: 450, HP: 412, Alive: true, SkinID: 6,
	}}})
	collectMessages(t, host)
	guestMessages := collectMessages(t, guest)
	if len(guestMessages) != 1 || len(guestMessages[0].Bots) != 1 {
		t.Fatalf("expected a relayed bot state, got %+v", guestMessages)
	}
	if got := guestMessages[0].Bots[0].SkinID; got != 6 {
		t.Fatalf("guest skin_id = %d, want 6", got)
	}

	// Unknown ids must fall back to the plain body instead of reaching a client.
	for _, bad := range []int{-1, 8, 99, 1000} {
		hub.relayBotStates(host, wsIncoming{Bots: []wsBotSnapshot{{
			ID: -3, X: 8, Y: 0.76, Z: -6, Rotation: 1.2, MaxHP: 450, HP: 412, Alive: true, SkinID: bad,
		}}})
		collectMessages(t, host)
		msgs := collectMessages(t, guest)
		if len(msgs) != 1 || len(msgs[0].Bots) != 1 {
			t.Fatalf("bad skin %d: expected a relayed bot state, got %+v", bad, msgs)
		}
		if got := msgs[0].Bots[0].SkinID; got != 0 {
			t.Fatalf("bad skin %d relayed as %d, want 0", bad, got)
		}
	}
}

func TestStaleBotStateCannotResurrect(t *testing.T) {
	hub := newWebSocketHub(nil)
	host := newTestClient(1, 0, 0, 0)
	guest := newTestClient(2, 1, 0, 2)
	room := newTestRoom(host, guest)
	bot := &wsBot{
		id:           -3,
		class:        2,
		team:         0,
		hasState:     true,
		alive:        true,
		maxHP:        450,
		baseMaxHP:    450,
		hp:           450,
		attackDamage: 30,
		lastAttacks:  make(map[string]time.Time),
	}
	room.bots[2] = bot
	hub.rooms[room.id] = room

	hub.mu.Lock()
	bot.hp = 0
	bot.alive = false
	bot.deadSince = time.Now()
	hub.mu.Unlock()
	hub.relayBotStates(host, wsIncoming{Bots: []wsBotSnapshot{{
		ID: -3, MaxHP: 450, HP: 450, Alive: true,
	}}})
	if bot.alive || bot.hp != 0 {
		t.Fatalf("stale packet resurrected bot: alive=%v hp=%v", bot.alive, bot.hp)
	}

	// A snapshot from 14 s after the death is still early: bots wait on the
	// client's 15-23 s respawn timer, not on a flat 1.5 s server delay.
	hub.mu.Lock()
	bot.deadSince = time.Now().Add(-14 * time.Second)
	hub.mu.Unlock()
	hub.relayBotStates(host, wsIncoming{Bots: []wsBotSnapshot{{
		ID: -3, MaxHP: 450, HP: 450, Alive: true,
	}}})
	if bot.alive {
		t.Fatal("bot was resurrected before the client's 15 s respawn floor")
	}

	hub.mu.Lock()
	bot.deadSince = time.Now().Add(-16 * time.Second)
	hub.mu.Unlock()
	hub.relayBotStates(host, wsIncoming{Bots: []wsBotSnapshot{{
		ID: -3, MaxHP: 450, HP: 450, Alive: true,
	}}})
	if !bot.alive || bot.hp != 450 {
		t.Fatalf("legit respawn was rejected: alive=%v hp=%v", bot.alive, bot.hp)
	}
}

func TestBotRespawnDelayMatchesClientCurve(t *testing.T) {
	// Bots respawn on the host with the same 15-23 s curve as players. The
	// server cannot read a bot's earned gold (bot_states has no gold and the
	// host owns bot income), so it floors at 15 s and only adds the one spend
	// it can prove: the +150 max HP life amulet costs 400 gold.
	for _, testCase := range []struct {
		name string
		bot  *wsBot
		want time.Duration
	}{
		{"no purchases", &wsBot{class: 1, maxHP: 1000, baseMaxHP: 1000}, 15 * time.Second},
		{"life amulet", &wsBot{class: 1, maxHP: 1150, baseMaxHP: 1000}, 16*time.Second + 600*time.Millisecond},
		{"difficulty max HP is not a purchase", &wsBot{class: 0, maxHP: 1155, baseMaxHP: 1155}, 15 * time.Second},
		{"nil bot", nil, 15 * time.Second},
	} {
		got := botRespawnDelayFor(testCase.bot)
		if got < 15*time.Second || got > 23*time.Second {
			t.Fatalf("%s: bot respawn delay %v is outside the client's 15-23 s window", testCase.name, got)
		}
		if got != testCase.want {
			t.Fatalf("%s: bot respawn delay = %v, want %v", testCase.name, got, testCase.want)
		}
	}
}

func TestServerDeterminesWinnerFromDeliveries(t *testing.T) {
	hub := newWebSocketHub(nil)
	first := newTestClient(1, 0, 0, 0)
	second := newTestClient(2, 1, 0, 2)
	room := newTestRoom(first, second)
	hub.rooms[room.id] = room

	hub.handleMatchEvent(second, wsIncoming{Event: "shard_delivered", Team: 0})
	if room.score[0] != 0 {
		t.Fatal("guest was allowed to score for the enemy team")
	}

	for delivery := 0; delivery < crystalsToWin; delivery++ {
		deliverTestShard(hub, room, first)
	}
	if room.state != "finished" || room.score[0] != crystalsToWin {
		t.Fatalf("server did not finish match: state=%s score=%v", room.state, room.score)
	}
	messages := collectMessages(t, first)
	finished := false
	for _, message := range messages {
		if message.Type == "match_finished" && message.WinningTeam == 0 {
			finished = true
		}
	}
	if !finished {
		t.Fatalf("match_finished with winning team 0 not broadcast: %+v", messages)
	}
}

func TestDeliveriesFromBothTeamsWithinLockoutBothCount(t *testing.T) {
	hub := newWebSocketHub(nil)
	first := newTestClient(1, 0, 0, 0)
	second := newTestClient(2, 1, 0, 0)
	room := newTestRoom(first, second)
	hub.rooms[room.id] = room

	deliverTestShard(hub, room, first)
	deliverTestShard(hub, room, second)
	if room.score[0] != 1 || room.score[1] != 1 {
		t.Fatalf("deliveries from both teams must count, got %v", room.score)
	}

	// A duplicate event without a carried shard must not score again.
	hub.handleMatchEvent(first, wsIncoming{Event: "shard_delivered", Team: 0})
	if room.score[0] != 1 {
		t.Fatalf("delivery without a carried shard must be ignored, got %v", room.score)
	}
}

func TestMatchTimeoutAwardsHigherScore(t *testing.T) {
	hub := newWebSocketHub(nil)
	first := newTestClient(1, 0, 0, 0)
	second := newTestClient(2, 1, 0, 2)
	room := newTestRoom(first, second)
	room.score = [2]int{2, 1}
	hub.rooms[room.id] = room

	hub.finishMatchByTimeout(room.id)
	if room.state != "finished" {
		t.Fatalf("expected finished, got %s", room.state)
	}
	messages := collectMessages(t, first)
	finished := false
	for _, message := range messages {
		if message.Type == "match_finished" && message.WinningTeam == 0 {
			finished = true
		}
	}
	if !finished {
		t.Fatalf("expected winning team 0, got %+v", messages)
	}
}

func TestDisconnectReplacesHumanWithBot(t *testing.T) {
	hub := newWebSocketHub(nil)
	host := newTestClient(1, 0, 5, 7)
	guest := newTestClient(2, 1, 0, 3)
	room := newTestRoom(host, guest)
	hub.rooms[room.id] = room
	hub.clients[host.id] = host
	hub.clients[guest.id] = guest

	host.name = "Даронес"
	host.class = 2
	host.team = 0
	host.maxHP = 950
	host.hp = 123
	host.attackDamage = 60
	host.hasState = true

	hub.removeClient(host)

	if room.players[0] != nil {
		t.Fatal("disconnected human slot should be empty")
	}
	if room.bots[0] == nil {
		t.Fatal("disconnected human should be replaced by a bot")
	}
	bot := room.bots[0]
	if bot.id != -1 || bot.name != "Даронес" || bot.class != 2 || bot.team != 0 {
		t.Fatalf("unexpected replacement bot: %+v", bot)
	}
	if bot.x != 5 || bot.z != 7 || bot.hp != 123 || !bot.alive {
		t.Fatalf("replacement bot lost player state: %+v", bot)
	}
	if room.hostID != guest.id {
		t.Fatalf("expected host migration to guest, got %d", room.hostID)
	}
	messages := collectMessages(t, guest)
	types := make([]string, 0, len(messages))
	for _, message := range messages {
		types = append(types, message.Type)
	}
	want := []string{"player_left", "host_changed", "bot_roster"}
	if len(types) != len(want) {
		t.Fatalf("expected messages %v, got %v", want, types)
	}
	for index := range want {
		if types[index] != want[index] {
			t.Fatalf("expected messages %v, got %v", want, types)
		}
	}
	if len(messages[2].Bots) != 1 || messages[2].Bots[0].ID != -1 {
		t.Fatalf("bot_roster missing replacement bot: %+v", messages[2].Bots)
	}
}

func TestMatchmakingKeepsFirstJoinDeadline(t *testing.T) {
	hub := newWebSocketHub(nil)
	first := newTestClient(1, 0, 0, 0)
	second := newTestClient(2, 0, 0, 0)
	third := newTestClient(3, 0, 0, 0)

	hub.joinMatchmaking(first, wsIncoming{PlayerID: 101, Name: "First", Class: 0})
	hub.mu.Lock()
	roomID := first.roomID
	room := hub.rooms[roomID]
	deadline := room.startsAt
	firstTimer := room.fillTimer
	hub.mu.Unlock()
	if roomID == 0 || room == nil || firstTimer == nil || deadline.IsZero() {
		t.Fatal("first player did not create a waiting room with a deadline")
	}

	hub.joinMatchmaking(second, wsIncoming{PlayerID: 102, Name: "Second", Class: 1})
	hub.mu.Lock()
	secondDeadline := room.startsAt
	secondTimer := room.fillTimer
	hub.mu.Unlock()
	if second.roomID != roomID {
		t.Fatalf("second player joined room %d, want %d", second.roomID, roomID)
	}
	if !secondDeadline.Equal(deadline) {
		t.Fatal("second join reset the countdown; variant 1 forbids that")
	}
	if secondTimer != firstTimer {
		t.Fatal("second join replaced the bot timer")
	}

	hub.joinMatchmaking(third, wsIncoming{PlayerID: 103, Name: "Third", Class: 2})
	hub.mu.Lock()
	thirdDeadline := room.startsAt
	thirdTimer := room.fillTimer
	humans := room.humanCount
	if thirdTimer != nil {
		thirdTimer.Stop()
	}
	hub.mu.Unlock()
	if third.roomID != roomID {
		t.Fatalf("third player joined room %d, want %d", third.roomID, roomID)
	}
	if !thirdDeadline.Equal(deadline) {
		t.Fatal("third join reset the countdown; variant 1 forbids that")
	}
	if humans != 3 {
		t.Fatalf("expected 3 humans in one room, got %d", humans)
	}
}

// TestRoomBotFillDelayIsTenSeconds pins the ordinary-room wait. The client
// mirrors it in scripts/loading_screen.gd (NETWORK_WAIT_SECONDS) for the
// countdown shown before the first lobby_state arrives: change both together.
func TestRoomBotFillDelayIsTenSeconds(t *testing.T) {
	if roomBotFillDelay != 10*time.Second {
		t.Fatalf("roomBotFillDelay = %s, want 10s (update NETWORK_WAIT_SECONDS too)",
			roomBotFillDelay)
	}
}

func TestShellStateAndDamageAreServerOwned(t *testing.T) {
	hub := newWebSocketHub(nil)
	host := newTestClient(1, 0, 0, 0)
	guest := newTestClient(2, 1, 0, 2)
	room := newTestRoom(host, guest)
	hub.rooms[room.id] = room
	host.x, host.z = 0, 2
	host.hasState = true
	host.alive = true
	host.maxHP, host.hp = 1050, 1050
	host.lastAttacks = make(map[string]time.Time)

	hub.relayShellState(host, wsIncoming{Shell: &wsShellState{
		Alive: true, X: 0, Y: 0.45, Z: 0, Phase: "active",
	}})
	if room.shell == nil || !room.shell.Alive || room.shell.HP != 1000 || room.shell.MaxHP != 1000 {
		t.Fatalf("unexpected server shell: %+v", room.shell)
	}
	guestMessages := collectMessages(t, guest)
	if len(guestMessages) != 1 || guestMessages[0].Type != "shell_state" {
		t.Fatalf("guest did not receive shell state: %+v", guestMessages)
	}

	// The host's HP is not authoritative.
	hub.relayShellState(host, wsIncoming{Shell: &wsShellState{
		Alive: true, X: 0, Y: 0.45, Z: 0, Phase: "active", HP: 100, MaxHP: 100,
	}})
	if room.shell.HP != 1000 {
		t.Fatalf("host shell HP changed the server value: %v", room.shell.HP)
	}

	hub.handleShellAttack(host, wsIncoming{Amount: 800, SourceID: 0})
	if room.shell == nil || room.shell.HP != 200 || !room.shell.Alive {
		t.Fatalf("shell damage not applied by server: %+v", room.shell)
	}
	host.lastAttacks["shell"] = time.Now().Add(-time.Second)
	hub.handleShellAttack(host, wsIncoming{Amount: 300, SourceID: 0})
	if room.shell.Alive || room.shell.HP != 0 {
		t.Fatalf("shell death not owned by server: %+v", room.shell)
	}
}

func TestShellStateEchoKeepsSpawnID(t *testing.T) {
	hub := newWebSocketHub(nil)
	host := newTestClient(1, 0, 0, 0)
	room := newTestRoom(host)
	hub.rooms[room.id] = room
	host.x, host.z = 0, 0
	host.lastAttacks = make(map[string]time.Time)

	hub.relayShellState(host, wsIncoming{Shell: &wsShellState{
		Alive: true, X: 0, Y: 0.45, Z: 0, Phase: "active", SpawnID: 4,
	}})
	messages := collectMessages(t, host)
	if len(messages) != 1 || messages[0].Shell == nil {
		t.Fatalf("host did not receive its shell echo: %+v", messages)
	}
	// The client drops every shell_state whose spawn id is lower than the one
	// it already saw; an echo without the id froze the host's shell health bar.
	if messages[0].Shell.SpawnID != 4 {
		t.Fatalf("echo lost the shell spawn id: got %d want 4", messages[0].Shell.SpawnID)
	}
}

func TestBotDamageAppliesToShell(t *testing.T) {
	hub := newWebSocketHub(nil)
	host := newTestClient(1, 0, 0, 2)
	guest := newTestClient(2, 1, 0, 2)
	room := newTestRoom(host, guest)
	hub.rooms[room.id] = room
	room.bots[2] = &wsBot{
		id:           -3,
		class:        0,
		team:         1,
		x:            0,
		z:            0,
		hasState:     true,
		alive:        true,
		maxHP:        classBaseHP[0],
		hp:           classBaseHP[0],
		attackDamage: classBaseDamage[0],
		lastAttacks:  make(map[string]time.Time),
	}
	hub.relayShellState(host, wsIncoming{Shell: &wsShellState{
		Alive: true, X: 0, Y: 0.45, Z: 0, Phase: "active", SpawnID: 1,
	}})
	if room.shell == nil || !room.shell.Alive {
		t.Fatalf("shell did not spawn: %+v", room.shell)
	}
	// Bots and players both fight for the shell; the host simulates bot
	// swings and the server credits them.
	hub.handleShellAttack(host, wsIncoming{Amount: 200, SourceID: -3})
	if room.shell.HP != 800 || !room.shell.Alive {
		t.Fatalf("bot damage was not applied: %+v", room.shell)
	}
	host.lastAttacks["shell"] = time.Now().Add(-time.Second)
	hub.handleShellAttack(host, wsIncoming{Amount: 200, SourceID: 0})
	if room.shell.HP != 600 {
		t.Fatalf("player damage was rejected: %+v", room.shell)
	}
}

func TestNewShellSpawnsWhileShardActive(t *testing.T) {
	hub := newWebSocketHub(nil)
	host := newTestClient(1, 0, 0, 0)
	guest := newTestClient(2, 1, 0, 2)
	room := newTestRoom(host, guest)
	hub.rooms[room.id] = room
	// The previous shell's shard is still on the field. It must not block the
	// two-minute shell cycle: the old code forced Alive=false and every client
	// hid the freshly spawned shell.
	room.crystal = &wsCrystalState{State: "ground", X: 4, Y: 0.5, Z: -3, GroundSince: time.Now()}

	hub.relayShellState(host, wsIncoming{Shell: &wsShellState{
		Alive: true, X: 0, Y: 0.45, Z: 0, Phase: "active",
	}})
	if room.shell == nil || !room.shell.Alive {
		t.Fatalf("shell was rejected while a shard was active: %+v", room.shell)
	}

	// The shard must survive the spawn, and the shell death must not create a
	// second one while the first is still active.
	host.lastAttacks["shell"] = time.Now().Add(-time.Second)
	hub.handleShellAttack(host, wsIncoming{Amount: 800, SourceID: 0})
	host.lastAttacks["shell"] = time.Now().Add(-time.Second)
	hub.handleShellAttack(host, wsIncoming{Amount: 300, SourceID: 0})
	if room.shell.Alive {
		t.Fatalf("shell death not owned by server: %+v", room.shell)
	}
	if room.crystal == nil || room.crystal.State != "ground" || room.crystal.X != 4 {
		t.Fatalf("active shard was replaced: %+v", room.crystal)
	}
}

// A living carrier who keeps running keeps the shard. The old absolute
// 45-second timer dropped it mid-delivery and produced the "took the shard
// without killing me" report; the watchdog now reads the carrier's own
// activity instead of the time since pickup.
func TestCarriedShardStaysWithRunningCarrier(t *testing.T) {
	hub := newWebSocketHub(nil)
	carrier := newTestClient(1, 0, 5, 7)
	room := newTestRoom(carrier)
	hub.rooms[room.id] = room
	// The shard was picked up minutes ago: only current activity matters.
	room.crystal = &wsCrystalState{
		State:        "carried",
		CarrierID:    carrier.id,
		X:            5,
		Y:            0.5,
		Z:            7,
		CarriedSince: time.Now().Add(-2 * time.Minute),
	}

	for step := 0; step < 3; step++ {
		hub.updateState(carrier, wsIncoming{X: 6 + float64(step), Y: 0.76, Z: 7, Rotation: 0})
		if room.crystal.State != "carried" || room.crystal.CarrierID != carrier.id {
			t.Fatalf("running carrier lost the shard on step %d: %+v", step, room.crystal)
		}
	}
	// The carried position follows the carrier, so a fallback drop lands at
	// the point he actually reached.
	if room.crystal.X != 8 || room.crystal.Z != 7 {
		t.Fatalf("carried position did not follow the carrier: %+v", room.crystal)
	}
	if !room.crystal.GroundSince.IsZero() || room.crystal.CarriedSince.IsZero() {
		t.Fatalf("a carried shard must not look like a ground drop: %+v", room.crystal)
	}
}

// A second player standing on the carrier cannot take a carried shard: the
// pickup path only accepts a shard that is on the ground.
func TestForeignPickupOfCarriedShardIsRejected(t *testing.T) {
	hub := newWebSocketHub(nil)
	carrier := newTestClient(1, 0, 0, 0)
	thief := newTestClient(2, 1, 0, 0)
	room := newTestRoom(carrier, thief)
	hub.rooms[room.id] = room
	room.crystal = &wsCrystalState{State: "carried", CarrierID: carrier.id, X: 0, Y: 0.5, Z: 0}

	hub.handleCrystalPickup(thief, wsIncoming{})
	if room.crystal.State != "carried" || room.crystal.CarrierID != carrier.id {
		t.Fatalf("a second player stole a carried shard: %+v", room.crystal)
	}

	// The real carrier has nothing to pick either while he already holds it.
	hub.handleCrystalPickup(carrier, wsIncoming{})
	if room.crystal.State != "carried" || room.crystal.CarrierID != carrier.id {
		t.Fatalf("a carried shard changed hands on a pickup packet: %+v", room.crystal)
	}
}

// After a drop the former carrier is the only one who may pick the shard up
// for a second; a bot or enemy standing on the drop point waits or loses it.
func TestDroppedShardPickupPriorityBelongsToFormerCarrier(t *testing.T) {
	hub := newWebSocketHub(nil)
	carrier := newTestClient(1, 0, 3, 4)
	thief := newTestClient(2, 1, 3, 4)
	room := newTestRoom(carrier, thief)
	hub.rooms[room.id] = room
	room.crystal = &wsCrystalState{State: "carried", CarrierID: carrier.id, X: 3, Z: 4, CarriedSince: time.Now()}

	hub.mu.Lock()
	dropped := hub.dropCrystalForLocked(room, carrier.id, 3, 4, "death")
	hub.mu.Unlock()
	if dropped == nil || room.crystal.State != "ground" || room.crystal.CarrierID != 0 {
		t.Fatalf("drop did not release the shard: %+v", room.crystal)
	}
	if room.crystal.PriorityID != carrier.id || !time.Now().Before(room.crystal.PriorityUntil) {
		t.Fatalf("former carrier got no pickup priority: %+v", room.crystal)
	}

	hub.handleCrystalPickup(thief, wsIncoming{})
	if room.crystal.State != "ground" {
		t.Fatalf("a stranger picked the shard inside the priority window: %+v", room.crystal)
	}

	hub.handleCrystalPickup(carrier, wsIncoming{})
	if room.crystal.State != "carried" || room.crystal.CarrierID != carrier.id {
		t.Fatalf("the former carrier could not reclaim his shard: %+v", room.crystal)
	}
	if room.crystal.PriorityID != 0 || !room.crystal.PriorityUntil.IsZero() {
		t.Fatalf("priority survived the pickup: %+v", room.crystal)
	}

	// Once the window is over anybody may pick the dropped shard up.
	hub.mu.Lock()
	hub.dropCrystalForLocked(room, carrier.id, 3, 4, "death")
	room.crystal.PriorityUntil = time.Now().Add(-time.Millisecond)
	hub.mu.Unlock()
	hub.handleCrystalPickup(thief, wsIncoming{})
	if room.crystal.State != "carried" || room.crystal.CarrierID != thief.id {
		t.Fatalf("the shard stayed locked after the priority window: %+v", room.crystal)
	}
}

// An AFK carrier (no packets, no movement) still loses the shard, and it lands
// where the carried shard was last tracked, not where the pickup happened.
func TestAfkCarrierLosesShard(t *testing.T) {
	hub := newWebSocketHub(nil)
	carrier := newTestClient(1, 0, 6, 8)
	mate := newTestClient(2, 1, 0, 0)
	room := newTestRoom(carrier, mate)
	hub.rooms[room.id] = room
	room.crystal = &wsCrystalState{
		State:        "carried",
		CarrierID:    carrier.id,
		X:            6,
		Y:            0.5,
		Z:            8,
		CarriedSince: time.Now().Add(-2 * time.Minute),
	}
	carrier.lastSeen = time.Now().Add(-crystalCarrierSilence - time.Second)
	carrier.lastMoved = carrier.lastSeen

	// Anybody's state packet runs the watchdog; the carrier itself is silent.
	hub.updateState(mate, wsIncoming{X: 0, Y: 0.76, Z: 0, Rotation: 0})

	if room.crystal.State != "ground" || room.crystal.CarrierID != 0 {
		t.Fatalf("AFK carrier kept the shard: %+v", room.crystal)
	}
	if room.crystal.X != 6 || room.crystal.Z != 8 {
		t.Fatalf("AFK drop moved the shard away from its tracked point: %+v", room.crystal)
	}
	if room.crystal.PriorityID != carrier.id || !time.Now().Before(room.crystal.PriorityUntil) {
		t.Fatalf("AFK drop did not give the carrier his priority: %+v", room.crystal)
	}
}

// The AFK rule itself: silence wins over movement, an idle connected carrier
// loses the shard only after the long window, and missing timestamps never
// drop it on their own.
func TestCrystalCarrierIdleRule(t *testing.T) {
	now := time.Now()
	pickup := now.Add(-time.Minute)
	if reason := crystalCarrierIdleReason(now, now, now, pickup); reason != "" {
		t.Fatalf("an active carrier was marked %q", reason)
	}
	if reason := crystalCarrierIdleReason(now, now.Add(-crystalCarrierSilence), now, pickup); reason != "afk" {
		t.Fatalf("a silent carrier was not marked afk: %q", reason)
	}
	if reason := crystalCarrierIdleReason(now, now, now.Add(-crystalCarrierIdle), pickup); reason != "afk" {
		t.Fatalf("an idle carrier was not marked afk: %q", reason)
	}
	if reason := crystalCarrierIdleReason(now, now, now.Add(-crystalCarrierIdle+time.Second), pickup); reason != "" {
		t.Fatalf("an idle carrier was dropped too early: %q", reason)
	}
	// A carrier that never sent a single state starts counting from pickup.
	if reason := crystalCarrierIdleReason(now, now, time.Time{}, now.Add(-crystalCarrierIdle)); reason != "afk" {
		t.Fatalf("a carrier that never moved was not marked afk: %q", reason)
	}
	if reason := crystalCarrierIdleReason(now, time.Time{}, time.Time{}, time.Time{}); reason != "" {
		t.Fatalf("missing timestamps dropped the shard: %q", reason)
	}
}

func TestHealEchoReachesTheHealer(t *testing.T) {
	hub := newWebSocketHub(nil)
	mage := newTestClient(1, 0, 0, 0)
	room := newTestRoom(mage)
	hub.rooms[room.id] = room
	mage.hp = 400

	hub.relayHeal(mage, wsIncoming{TargetID: mage.id, Amount: 150})
	if mage.hp != 550 {
		t.Fatalf("server did not apply self-heal: hp=%v", mage.hp)
	}
	messages := collectMessages(t, mage)
	healEcho := false
	for _, message := range messages {
		if message.Type == "heal" && message.TargetID == mage.id && message.SourceID == mage.id && message.Amount == 150 {
			healEcho = true
		}
	}
	if !healEcho {
		t.Fatalf("healer did not receive its own heal echo: %+v", messages)
	}

	// Healing a full-HP target must not fabricate a heal number.
	mage.hp = mage.maxHP
	hub.relayHeal(mage, wsIncoming{TargetID: mage.id, Amount: 150})
	for _, message := range collectMessages(t, mage) {
		if message.Type == "heal" {
			t.Fatalf("full-HP heal produced an echo: %+v", message)
		}
	}
}

func TestShellSpawnIDBeatsTheDeathCooldown(t *testing.T) {
	hub := newWebSocketHub(nil)
	host := newTestClient(1, 0, 0, 0)
	room := newTestRoom(host)
	hub.rooms[room.id] = room
	host.x, host.z = 0, 0
	host.hasState = true
	host.alive = true
	host.lastAttacks = make(map[string]time.Time)

	spawn := func(id int64) {
		hub.relayShellState(host, wsIncoming{Shell: &wsShellState{
			Alive: true, X: 0, Y: 0.45, Z: 0, Phase: "active", SpawnID: id,
		}})
	}
	kill := func() {
		host.lastAttacks["shell"] = time.Now().Add(-time.Second)
		hub.handleShellAttack(host, wsIncoming{Amount: 800, SourceID: 0})
		host.lastAttacks["shell"] = time.Now().Add(-time.Second)
		hub.handleShellAttack(host, wsIncoming{Amount: 300, SourceID: 0})
	}

	spawn(1)
	if room.shell == nil || !room.shell.Alive || room.shellSpawnID != 1 {
		t.Fatalf("first spawn not accepted: %+v id=%d", room.shell, room.shellSpawnID)
	}
	kill()
	if room.shell.Alive {
		t.Fatalf("shell did not die: %+v", room.shell)
	}
	// A genuinely new shell may start immediately after a death.
	spawn(2)
	if !room.shell.Alive || room.shellSpawnID != 2 {
		t.Fatalf("new spawn id rejected by the old cooldown: %+v id=%d", room.shell, room.shellSpawnID)
	}
	kill()
	// The old packet must not resurrect the dead shell.
	spawn(2)
	if room.shell.Alive {
		t.Fatalf("stale spawn id resurrected the shell: %+v", room.shell)
	}
}

func TestHostChangeResetsShellSpawnIDEvenAfterDeath(t *testing.T) {
	hub := newWebSocketHub(nil)
	host := newTestClient(1, 0, 0, 0)
	guest := newTestClient(2, 1, 0, 2)
	room := newTestRoom(host, guest)
	hub.rooms[room.id] = room
	// The previous host already lost its shell; the server still remembered
	// spawn id 3. If the counter is not reset, the new host's first spawn
	// (id 1) is rejected as stale and the shell never appears.
	room.shell = &wsShellState{Alive: false, HP: 0}
	room.shellSpawnID = 3

	hub.removeClient(host)

	hub.mu.Lock()
	defer hub.mu.Unlock()
	if room.hostID != guest.id {
		t.Fatalf("host did not move to the guest: %d", room.hostID)
	}
	if room.shellSpawnID != 0 {
		t.Fatalf("shell spawn id was not reset on host change: %d", room.shellSpawnID)
	}
}

func TestAoESkillAllowsMultipleTargetsInOneCast(t *testing.T) {
	combatant := &wsCombatant{class: 0, lastAttacks: make(map[string]time.Time)}
	if !combatant.cooldownReady("fear_ult") {
		t.Fatal("first AoE target was rejected")
	}
	if !combatant.cooldownReady("fear_ult") {
		t.Fatal("second target of the same AoE cast was rejected")
	}
	auto := &wsCombatant{class: 0, lastAttacks: make(map[string]time.Time)}
	if !auto.cooldownReady("auto") {
		t.Fatal("first auto attack was rejected")
	}
	if auto.cooldownReady("auto") {
		t.Fatal("auto attack spam was accepted")
	}
}

func TestMageStormDamageMatchesClientFormula(t *testing.T) {
	// The mage keeps its 39 class base damage (client CLASS_DATA). The storm
	// tick drops from 100 to 70 on the client: 70 x 0.75-1.25 x 2 outgoing =
	// 105-175 per normal tick, a 10% crit doubles it to 210-350, and the crit
	// is clipped to 250. The server must allow the whole normal range and stop
	// at the same 250 ceiling.
	if classBaseDamage[1] != 39.0 {
		t.Fatalf("mage base damage must be 39 (+50%% of 26), got %v", classBaseDamage[1])
	}
	if auto := calculateDamageFor(0, 1, "auto"); auto != 39.0 {
		t.Fatalf("mage auto attack = %v, want the unchanged 39 base damage", auto)
	}
	base := calculateDamageFor(0, 1, "ult_lightning_storm")
	if math.Abs(base-54.6) > 0.001 {
		t.Fatalf("mage ult server base = %v, want 54.6 (39 x 1.4)", base)
	}
	if base*2.0 > mageUltDamageCap {
		t.Fatalf("unsolicited storm tick %.1f is already above the cap %.1f", base*2.0, mageUltDamageCap)
	}

	hub := newWebSocketHub(nil)
	first := newTestClient(1, 0, 0, 0)
	second := newTestClient(2, 1, 0, 3)
	room := newTestRoom(first, second)
	hub.rooms[room.id] = room
	first.class = 1
	first.maxHP, first.attackDamage = statsForClient(first)

	// Every normal tick (105-175) arrives at full strength.
	for _, normal := range []float64{105, 175} {
		first.lastAttacks["ult_lightning_storm"] = time.Time{}
		second.hp = second.maxHP
		before := second.hp
		hub.handleAttackIntent(first, wsIncoming{TargetID: second.id, Skill: "ult_lightning_storm", Amount: normal})
		if applied := before - second.hp; math.Abs(applied-normal) > 0.01 {
			t.Fatalf("normal storm tick %.0f applied %v, want it in full", normal, applied)
		}
	}

	// The strongest crit (350) and a forged tick (500) both stop at 250.
	for _, crit := range []float64{350, 500} {
		first.lastAttacks["ult_lightning_storm"] = time.Time{}
		second.hp = second.maxHP
		before := second.hp
		hub.handleAttackIntent(first, wsIncoming{TargetID: second.id, Skill: "ult_lightning_storm", Amount: crit})
		if applied := before - second.hp; math.Abs(applied-mageUltDamageCap) > 0.01 {
			t.Fatalf("crit storm tick %.0f applied %v, want the hard cap %.1f", crit, applied, mageUltDamageCap)
		}
	}

	// A bot mage uses its own scaled attack damage and stays under the cap.
	bot := &wsBot{id: -1, class: 1, team: 0, alive: true, hp: 1000, maxHP: 1000, x: 0, z: 0, hasState: true,
		attackDamage: classBaseDamage[1] * 0.6, lastAttacks: make(map[string]time.Time)}
	room.bots[1] = bot
	before := second.hp
	hub.handleAttackIntent(first, wsIncoming{SourceID: bot.id, TargetID: second.id, Skill: "ult_lightning_storm", Amount: 500})
	if applied := before - second.hp; applied <= 0 || applied > mageUltDamageCap {
		t.Fatalf("bot mage storm tick applied %v, want 0 < damage <= %.1f", applied, mageUltDamageCap)
	}
}

func TestBotNamesUseServerFormat(t *testing.T) {
	botPattern := regexp.MustCompile(`^БОТ [0-9]{4}$`)
	hub := newWebSocketHub(nil)
	room := &wsRoom{id: 7, state: "waiting", humanCount: 1, hostID: 1}
	human := newTestClient(1, 0, 0, 0)
	human.name = "Даронес"
	room.players[0] = human
	message, _, _ := hub.startRoomLoadingLocked(room)
	if room.loadingTimer != nil {
		defer room.loadingTimer.Stop()
	}
	if room.finishTimer != nil {
		defer room.finishTimer.Stop()
	}

	filled := make(map[string]bool, roomSlots)
	bots := 0
	for _, player := range message.MatchPlayers {
		if !player.Bot {
			continue
		}
		bots++
		if !botPattern.MatchString(player.Name) {
			t.Fatalf("bot name %q does not match the server format БОТ 0000", player.Name)
		}
		if filled[player.Name] {
			t.Fatalf("duplicate bot name %q in one match", player.Name)
		}
		filled[player.Name] = true
		if snapshot := room.bots[player.Slot]; snapshot == nil || snapshot.name != player.Name {
			t.Fatalf("slot %d roster name %v differs from match_start %q", player.Slot, snapshot, player.Name)
		}
	}
	if bots != roomSlots-1 {
		t.Fatalf("filled %d bot slots, want %d", bots, roomSlots-1)
	}

	// The same names come back on every roster read and are deterministic for
	// the room+slot: a bot may not be renamed in the middle of a match.
	for _, snapshot := range botSnapshotsLocked(room) {
		if !filled[snapshot.Name] {
			t.Fatalf("roster bot %q was never announced in match_start", snapshot.Name)
		}
	}
	if botNickname(7, 0) != botNickname(7, 0) {
		t.Fatal("bot nickname is not stable for one room slot")
	}
	if botNickname(7, 0) == botNickname(7, 1) {
		t.Fatal("two slots of one room share a bot nickname")
	}
	if botNickname(7, 0) == botNickname(8, 0) {
		t.Fatal("two rooms share a bot nickname")
	}

	// A disconnected player becomes a bot: a generated "Игрок N" placeholder
	// must never leak into the bot roster, a real nickname is kept.
	nameless := newTestClient(2, 0, 0, 0)
	nameless.name = "Игрок 42"
	if bot := botFromClient(7, nameless, 4); !botPattern.MatchString(bot.name) {
		t.Fatalf("placeholder name became bot name %q", bot.name)
	}
	if bot := botFromClient(7, human, 0); bot.name != "Даронес" {
		t.Fatalf("a real nickname was replaced on disconnect: %q", bot.name)
	}
}

func TestRespawnDelayMatchesClientFormula(t *testing.T) {
	// The client waits 15 s + 8 s scaled by the gold in the wallet.
	for _, testCase := range []struct {
		gold int
		want time.Duration
	}{
		{-100, 15 * time.Second},
		{0, 15 * time.Second},
		{1000, 19 * time.Second},
		{2000, 23 * time.Second},
		{999999, 23 * time.Second},
	} {
		if got := respawnDelayFor(testCase.gold); got != testCase.want {
			t.Fatalf("respawnDelayFor(%d) = %v, want %v", testCase.gold, got, testCase.want)
		}
	}

	hub := newWebSocketHub(nil)
	client := newTestClient(1, 0, 0, 0)
	room := newTestRoom(client)
	hub.rooms[room.id] = room
	hub.clients[client.id] = client
	die := func(gold int, deadFor time.Duration) {
		client.alive = false
		client.hp = 0
		client.gold = gold
		client.diedAt = time.Now().Add(-deadFor)
	}
	respawn := func() bool {
		hub.relayRespawn(client, wsIncoming{X: 0, Y: 0.76, Z: 20, Rotation: 0})
		return client.alive
	}

	die(0, 5*time.Second)
	if respawn() {
		t.Fatal("respawn after 5 s was accepted, the client waits 15 s")
	}
	die(0, 15*time.Second)
	if !respawn() {
		t.Fatal("a 15 s respawn with no gold was rejected")
	}
	die(2000, 15*time.Second)
	if respawn() {
		t.Fatal("a rich player respawned after 15 s, the client waits 23 s")
	}
	die(2000, 23*time.Second)
	if !respawn() {
		t.Fatal("a 23 s respawn with full gold was rejected")
	}
}

func TestRelayStatsNeverLowersServerHP(t *testing.T) {
	hub := newWebSocketHub(nil)
	client := newTestClient(1, 0, 0, 0)
	room := newTestRoom(client)
	client.maxHP = 1050
	client.hp = 700
	client.alive = true
	hub.rooms[room.id] = room
	hub.clients[client.id] = client

	hub.relayStats(client, wsIncoming{MaxHP: 1050, HP: 0, AttackDamage: 50})
	if client.hp != 700 {
		t.Fatalf("stale 0 HP packet lowered server HP to %v", client.hp)
	}
	if !client.alive {
		t.Fatal("stale packet killed the client")
	}

	hub.relayStats(client, wsIncoming{MaxHP: 1050, HP: 950, AttackDamage: 50})
	if client.hp != 700 {
		t.Fatalf("client-declared HP must not change authoritative HP: %v", client.hp)
	}
	if client.maxHP != classBaseHP[0] || client.attackDamage != classBaseDamage[0] {
		t.Fatalf("stats must come from class+items, got max=%v dmg=%v", client.maxHP, client.attackDamage)
	}

	hub.relayStats(client, wsIncoming{MaxHP: 1050, HP: 500, AttackDamage: 50})
	if client.hp != 700 {
		t.Fatalf("client lowered authoritative HP to %v", client.hp)
	}
}

func TestUpdateStateSendsAuthoritativeSync(t *testing.T) {
	hub := newWebSocketHub(nil)
	client := newTestClient(1, 0, 0, 0)
	room := newTestRoom(client)
	client.maxHP = 1050
	client.hp = 730
	client.alive = true
	hub.rooms[room.id] = room

	hub.updateState(client, wsIncoming{X: 1, Y: 0.76, Z: 2, Rotation: 0})
	messages := collectMessages(t, client)
	if len(messages) != 1 || messages[0].Type != "sync" {
		t.Fatalf("expected one sync message, got %+v", messages)
	}
	if messages[0].HP != 730 || messages[0].MaxHP != 1050 || !messages[0].Alive {
		t.Fatalf("sync lost authoritative HP: %+v", messages[0])
	}
}

func TestServerOwnsBotHP(t *testing.T) {
	hub := newWebSocketHub(nil)
	host := newTestClient(1, 0, 0, 0)
	room := newTestRoom(host)
	room.bots[0] = &wsBot{id: -1, team: 0, alive: true, hp: 300, maxHP: 450, lastAttacks: make(map[string]time.Time)}
	hub.rooms[room.id] = room

	snapshot := wsBotSnapshot{ID: -1, X: 0, Y: 0.76, Z: 0, Rotation: 0, HP: 450, MaxHP: 450, Alive: true}
	hub.relayBotStates(host, wsIncoming{Bots: []wsBotSnapshot{snapshot}})
	if room.bots[0].hp != 300 {
		t.Fatalf("host snapshot raised server bot HP to %v", room.bots[0].hp)
	}

	room.bots[0].hp = 120
	room.bots[0].lastDamaged = time.Now()
	hub.relayBotStates(host, wsIncoming{Bots: []wsBotSnapshot{snapshot}})
	if room.bots[0].hp != 120 {
		t.Fatalf("host snapshot healed server bot back to %v", room.bots[0].hp)
	}
}

func TestLobbyStateBroadcastsPlayersImmediately(t *testing.T) {
	hub := newWebSocketHub(nil)
	first := newTestClient(1, 0, 0, 0)
	second := newTestClient(2, 0, 0, 0)

	hub.joinMatchmaking(first, wsIncoming{PlayerID: 201, Name: "First", Class: 0})
	firstMessages := collectMessages(t, first)
	if len(firstMessages) != 2 || firstMessages[0].Type != "room_joined" || firstMessages[1].Type != "lobby_state" {
		t.Fatalf("expected room_joined + lobby_state, got %+v", firstMessages)
	}
	if len(firstMessages[1].MatchPlayers) != 1 {
		t.Fatalf("lobby_state should show the first player, got %+v", firstMessages[1].MatchPlayers)
	}
	if firstMessages[1].StartsInMS <= 0 || firstMessages[1].StartsInMS > int64(roomBotFillDelay/time.Millisecond) {
		t.Fatalf("lobby_state must carry the room countdown (0..%d ms), got %d",
			int64(roomBotFillDelay/time.Millisecond), firstMessages[1].StartsInMS)
	}

	hub.joinMatchmaking(second, wsIncoming{PlayerID: 202, Name: "Second", Class: 1})
	update := collectMessages(t, first)
	if len(update) != 1 || update[0].Type != "lobby_state" {
		t.Fatalf("existing client should get a lobby update, got %+v", update)
	}
	if len(update[0].MatchPlayers) != 2 {
		t.Fatalf("lobby update should show both players, got %+v", update[0].MatchPlayers)
	}
	if update[0].MatchPlayers[0].Team == update[0].MatchPlayers[1].Team {
		t.Fatalf("two humans were not split between teams: %+v", update[0].MatchPlayers)
	}
	// The countdown belongs to the room and is armed on the first join only:
	// a second join must keep that deadline instead of extending the wait.
	if update[0].StartsInMS <= 0 || update[0].StartsInMS > int64(roomBotFillDelay/time.Millisecond) {
		t.Fatalf("join must keep the room countdown (0..%d ms), got %d ms",
			int64(roomBotFillDelay/time.Millisecond), update[0].StartsInMS)
	}
}

func TestBotClassesFillMissingTeamClasses(t *testing.T) {
	room := &wsRoom{}
	human := newTestClient(1, 0, 0, 0)
	human.class = 2
	room.players[0] = human
	classes := botClassesForRoom(room)
	want := [roomSlots]int{2, 0, 1, 0, 1, 2}
	if classes != want {
		t.Fatalf("bot classes = %v, want %v", classes, want)
	}
}

func TestBotDifficultyForNoviceRoom(t *testing.T) {
	room := &wsRoom{novice: true, humanCount: 1}
	room.players[0] = &wsClient{matchesPlayed: 0}
	if got := botDifficultyForRoom(room); got != "rookie" {
		t.Fatalf("battle 1 should be rookie, got %q", got)
	}
	room.players[0].matchesPlayed = 4
	if got := botDifficultyForRoom(room); got != "rookie" {
		t.Fatalf("battle 5 should stay rookie, got %q", got)
	}
	room.players[0].matchesPlayed = 5
	if got := botDifficultyForRoom(room); got != "novice" {
		t.Fatalf("battle 6 should be novice, got %q", got)
	}
	room.players[0].matchesPlayed = 9
	if got := botDifficultyForRoom(room); got != "novice" {
		t.Fatalf("battle 10 should stay novice, got %q", got)
	}
	room.players[0].matchesPlayed = 10
	if got := botDifficultyForRoom(room); got != "normal" {
		t.Fatalf("battle 11 must be normal, got %q", got)
	}
	room.novice = false
	room.players[0].matchesPlayed = 0
	if got := botDifficultyForRoom(room); got != "normal" {
		t.Fatalf("normal pool must stay normal, got %q", got)
	}
}

func TestBotDamageScaleForRoom(t *testing.T) {
	cases := map[string]float64{"rookie": 0.5, "novice": 0.75, "normal": 1.0, "easy": 1.0}
	for difficulty, want := range cases {
		room := &wsRoom{botDifficulty: difficulty}
		if got := botDamageScaleForRoom(room); got != want {
			t.Fatalf("%s damage scale = %v, want %v", difficulty, got, want)
		}
	}
	if got := botDamageScaleForRoom(nil); got != 1.0 {
		t.Fatalf("nil room damage scale = %v, want 1.0", got)
	}
}

func TestNoviceAfterMatchesOnlyGraduates(t *testing.T) {
	cases := []struct {
		matches int
		wins    int
		current bool
		want    bool
	}{
		{1, 1, true, true},
		{5, 3, true, true},
		{5, 5, true, true},
		{9, 9, true, true},
		{10, 0, true, false},
		{10, 10, true, false},
		{1, 1, false, false},
		{10, 10, false, false},
	}
	for _, tc := range cases {
		if got := noviceAfterMatches(tc.matches, tc.wins, tc.current); got != tc.want {
			t.Fatalf("noviceAfterMatches(%d,%d,%v)=%v, want %v", tc.matches, tc.wins, tc.current, got, tc.want)
		}
	}
}

func TestBotProfilesMatchClientContract(t *testing.T) {
	rookie := botProfileFor("rookie")
	novice := botProfileFor("novice")
	easy := botProfileFor("easy")
	normal := botProfileFor("normal")
	hard := botProfileFor("hard")
	if rookie.damage != 0.8 || rookie.hp != 1.0 {
		t.Fatalf("rookie profile = %+v", rookie)
	}
	if novice.damage != 0.8 || novice.hp != 1.0 {
		t.Fatalf("novice profile = %+v", novice)
	}
	if easy.damage != 0.6 || easy.hp != 0.8 {
		t.Fatalf("easy profile = %+v", easy)
	}
	if normal.damage != 0.8 || normal.hp != 1.0 {
		t.Fatalf("normal profile must preserve the old bot strength, got %+v", normal)
	}
	if hard.damage != 1.0 || hard.hp != 1.1 {
		t.Fatalf("hard profile = %+v", hard)
	}
}

func TestNoviceRoomsDoNotMixWithNormalRooms(t *testing.T) {
	hub := newWebSocketHub(nil)
	hub.rooms[1] = &wsRoom{id: 1, state: "waiting", novice: true}
	hub.rooms[2] = &wsRoom{id: 2, state: "waiting", novice: false}
	noviceRoom, _ := hub.findRoomLocked(0, true)
	if noviceRoom == nil || noviceRoom.id != 1 {
		t.Fatalf("novice player should join the novice room, got %+v", noviceRoom)
	}
	normalRoom, _ := hub.findRoomLocked(0, false)
	if normalRoom == nil || normalRoom.id != 2 {
		t.Fatalf("experienced player should join the normal room, got %+v", normalRoom)
	}
}

func TestStartRoomAppliesRookieBotProfile(t *testing.T) {
	hub := newWebSocketHub(nil)
	room := &wsRoom{id: 1, state: "waiting", humanCount: 1, hostID: 1, novice: true}
	client := newTestClient(1, 0, 0, 0)
	client.matchesPlayed = 1
	room.players[0] = client
	message, _, _ := hub.startRoomLoadingLocked(room)
	if room.loadingTimer != nil {
		defer room.loadingTimer.Stop()
	}
	if message.BotDifficulty != "rookie" {
		t.Fatalf("first novice match should be rookie, got %q", message.BotDifficulty)
	}
	for _, player := range message.MatchPlayers {
		if !player.Bot {
			continue
		}
		wantHP := classBaseHP[player.Class] * 1.0
		wantDamage := classBaseDamage[player.Class] * 0.8
		if player.MaxHP != wantHP || player.AttackDamage != wantDamage {
			t.Fatalf("rookie bot stats = hp %.0f dmg %.0f, want hp %.0f dmg %.0f", player.MaxHP, player.AttackDamage, wantHP, wantDamage)
		}
	}
	if room.finishTimer != nil {
		room.finishTimer.Stop()
	}
}

func TestRelayBlessingBlessesAlliesOnly(t *testing.T) {
	hub := newWebSocketHub(nil)
	fairy := newTestClient(1, 0, -2, 24)
	ally := newTestClient(2, 0, -4, 24)
	enemy := newTestClient(3, 1, 22, -22)
	room := newTestRoom(fairy, ally, enemy)
	// newTestRoom alternates teams by index; this match is 2v1 on purpose.
	ally.team = 0
	enemy.team = 1
	fairy.class = 2 // fairy owns golden_blessing
	hub.rooms[room.id] = room

	hub.relayBlessing(fairy, wsIncoming{Duration: 36})
	if messages := collectMessages(t, fairy); len(messages) != 0 {
		t.Fatalf("caster received its own blessing echo: %+v", messages)
	}
	allyMessages := collectMessages(t, ally)
	blessing := findMessage(allyMessages, "blessing")
	if blessing == nil {
		t.Fatalf("ally did not receive the blessing: %+v", allyMessages)
	}
	if blessing.SourceID != fairy.id || blessing.Team != 0 || blessing.Duration != 36 {
		t.Fatalf("unexpected blessing payload: %+v", blessing)
	}
	if messages := collectMessages(t, enemy); findMessage(messages, "blessing") == nil {
		t.Fatalf("enemy client did not receive the relay it needs for the caster's bots: %+v", messages)
	} else if enemyBlessing := findMessage(messages, "blessing"); enemyBlessing.Team != 0 {
		t.Fatalf("relay leaked a forged team: %+v", enemyBlessing)
	}

	// A forged long duration is capped to the real 36 s ultimate.
	hub.relayBlessing(fairy, wsIncoming{Duration: 600})
	capped := findMessage(collectMessages(t, ally), "blessing")
	if capped == nil || capped.Duration != goldenBlessingDuration {
		t.Fatalf("blessing duration was not capped: %+v", capped)
	}

	// Only the fairy class may broadcast it.
	fairy.class = 0
	hub.relayBlessing(fairy, wsIncoming{Duration: 36})
	if messages := collectMessages(t, ally); findMessage(messages, "blessing") != nil {
		t.Fatalf("non-fairy client broadcast a blessing: %+v", messages)
	}

	// A dead caster cannot buff the team.
	fairy.class = 2
	fairy.alive = false
	hub.relayBlessing(fairy, wsIncoming{Duration: 36})
	if messages := collectMessages(t, ally); findMessage(messages, "blessing") != nil {
		t.Fatalf("dead caster broadcast a blessing: %+v", messages)
	}

	// The host may cast for a fairy bot on either team; the relay must use the
	// bot's team, not the (possibly different) host team.
	fairy.alive = true
	bot := &wsBot{id: -7, class: 2, team: 1, alive: true, hp: 100, maxHP: 100}
	room.bots[0] = bot
	hub.relayBlessing(fairy, wsIncoming{Duration: 36, SourceID: bot.id})
	botBlessing := findMessage(collectMessages(t, ally), "blessing")
	if botBlessing == nil || botBlessing.Team != 1 || botBlessing.SourceID != bot.id {
		t.Fatalf("host fairy bot relay is wrong: %+v", botBlessing)
	}
	// A non-fairy bot is rejected.
	bot.class = 0
	hub.relayBlessing(fairy, wsIncoming{Duration: 36, SourceID: bot.id})
	if messages := collectMessages(t, ally); findMessage(messages, "blessing") != nil {
		t.Fatalf("non-fairy host bot broadcast a blessing: %+v", messages)
	}

	// Liveness belongs to the caster, not to the sender: a dead host must not
	// veto its living fairy bot (a bot cast is not the host casting).
	bot.class = 2
	bot.alive = true
	fairy.alive = false
	hub.relayBlessing(fairy, wsIncoming{Duration: 36, SourceID: bot.id})
	if b := findMessage(collectMessages(t, ally), "blessing"); b == nil {
		t.Fatalf("dead host vetoed its living bot's blessing")
	}
	// A dead bot is still rejected.
	bot.alive = false
	hub.relayBlessing(fairy, wsIncoming{Duration: 36, SourceID: bot.id})
	if messages := collectMessages(t, ally); findMessage(messages, "blessing") != nil {
		t.Fatalf("dead host bot broadcast a blessing: %+v", messages)
	}
}

// TestRosterRelaysPlayerSkin keeps the search/results card contract: the skin
// a player joined with must survive into lobby_state and match_start, and a bot
// carries the host's showcase skin the same way.
func TestRosterRelaysPlayerSkin(t *testing.T) {
	room := &wsRoom{}
	human := &wsClient{
		id: 11, name: "Light", class: 0,
		skinID: 1, darkSkinID: 4, weaponID: 201, shieldID: 300,
	}
	bot := &wsBot{id: -2, name: "Bot", class: 1, skinID: 7}
	room.players[0] = human
	room.bots[4] = bot

	lobby := lobbyPlayersLocked(room)
	if len(lobby) != 1 || lobby[0].SkinID != 1 {
		t.Fatalf("lobby skin = %+v, want player skin 1", lobby)
	}
	if lobby[0].DarkSkinID != 4 || lobby[0].WeaponID != 201 || lobby[0].ShieldID != 300 {
		t.Fatalf("lobby cosmetics = %+v, want dark 4 weapon 201 shield 300", lobby[0])
	}
	live := matchPlayersLocked(room)
	if len(live) != 2 {
		t.Fatalf("live roster size = %d, want 2", len(live))
	}
	for _, player := range live {
		if player.ID == human.id {
			if player.SkinID != 1 || player.DarkSkinID != 4 || player.WeaponID != 201 || player.ShieldID != 300 {
				t.Fatalf("human cosmetics = %+v", player)
			}
		}
		if player.ID == bot.id && player.SkinID != 7 {
			t.Fatalf("bot skin = %d, want 7", player.SkinID)
		}
	}
}
