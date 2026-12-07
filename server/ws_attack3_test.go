package main

import (
	"testing"
	"time"
)

func testDeadBot(id int64, team int, x, z float64, deadFor time.Duration) *wsBot {
	bot := &wsBot{
		id:           id,
		class:        2,
		team:         team,
		x:            x,
		z:            z,
		hasState:     true,
		alive:        false,
		hp:           0,
		maxHP:        950,
		baseMaxHP:    950,
		attackDamage: 60,
		lastAttacks:  make(map[string]time.Time),
	}
	if deadFor > 0 {
		bot.deadSince = time.Now().Add(-deadFor)
	}
	return bot
}

// A bot's projectile can land after a guest's killing hit reached the server
// but before the death snapshot reached the host. The reported cast age proves
// the shot left before the death, so the hit is real and must be applied, not
// logged as invalid_source.
func TestBotInFlightHitAfterDeathAccepted(t *testing.T) {
	hub := newWebSocketHub(nil)
	host := newTestClient(1, 0, 0, 0)
	guest := newTestClient(2, 1, 0, 3)
	room := newTestRoom(host, guest)
	room.bots[2] = testDeadBot(-3, 0, 0, 0, 200*time.Millisecond)
	hub.rooms[room.id] = room

	hpBefore := guest.hp
	hub.handleAttackIntent(host, wsIncoming{SourceID: -3, TargetID: guest.id, Skill: "auto", CastAgeMS: 400})
	messages := collectMessages(t, host)
	if len(messages) != 1 || messages[0].Type != "damage" {
		t.Fatalf("in-flight bot hit was refused: %+v", messages)
	}
	if guest.hp >= hpBefore {
		t.Fatal("in-flight bot hit did not damage the target")
	}
	if _, ok := room.bots[2].lastAttacks["auto"]; !ok {
		t.Fatal("in-flight hit did not move the bot cooldown table")
	}
}

// The same dead bot casting AFTER its death (no age, or an age shorter than the
// time since death) is a corpse cast and stays refused. The grace is bounded.
func TestBotInFlightHitRejectsCastAfterDeath(t *testing.T) {
	hub := newWebSocketHub(nil)
	host := newTestClient(1, 0, 0, 0)
	guest := newTestClient(2, 1, 0, 3)
	room := newTestRoom(host, guest)
	room.bots[2] = testDeadBot(-3, 0, 0, 0, 400*time.Millisecond)
	hub.rooms[room.id] = room

	// Cast 50 ms ago, death 400 ms ago: the shot left after the death.
	hub.handleAttackIntent(host, wsIncoming{SourceID: -3, TargetID: guest.id, Skill: "auto", CastAgeMS: 50})
	messages := collectMessages(t, host)
	if len(messages) != 1 || messages[0].Type != "attack_denied" || messages[0].Reason != "invalid_source" {
		t.Fatalf("cast from a corpse was accepted: %+v", messages)
	}

	// No age at all (melee/old client) cannot prove the shot predates death.
	hub.handleAttackIntent(host, wsIncoming{SourceID: -3, TargetID: guest.id, Skill: "auto"})
	messages = collectMessages(t, host)
	if len(messages) != 1 || messages[0].Type != "attack_denied" {
		t.Fatalf("unproven in-flight hit was accepted: %+v", messages)
	}

	// A death older than the grace window: even an honest long flight is no
	// longer "in flight"; a host must not keep a long-dead bot swinging.
	room.bots[2].deadSince = time.Now().Add(-(botDeathHitGrace + time.Second))
	hub.handleAttackIntent(host, wsIncoming{SourceID: -3, TargetID: guest.id, Skill: "auto", CastAgeMS: 300})
	messages = collectMessages(t, host)
	if len(messages) != 1 || messages[0].Type != "attack_denied" {
		t.Fatalf("a hit outside the death grace was accepted: %+v", messages)
	}
}

// An unknown bot id is still a stale roster entry, not an in-flight hit: the
// host gets the canonical roster and the intent is refused.
func TestUnknownBotSourceStillGetsRosterCorrection(t *testing.T) {
	hub := newWebSocketHub(nil)
	host := newTestClient(1, 0, 0, 0)
	guest := newTestClient(2, 1, 0, 3)
	room := newTestRoom(host, guest)
	hub.rooms[room.id] = room

	hub.handleAttackIntent(host, wsIncoming{SourceID: -9, TargetID: guest.id, Skill: "auto", CastAgeMS: 300})
	messages := collectMessages(t, host)
	roster, denied := false, false
	for _, message := range messages {
		switch message.Type {
		case "bot_roster":
			roster = true
		case "attack_denied":
			denied = message.Reason == "invalid_source"
		}
	}
	if !roster || !denied {
		t.Fatalf("unknown bot was not refused with a roster correction: %+v", messages)
	}
}

// The crit shot is its own 15 s ability, not an auto attack. Its cast lands at
// an arbitrary phase of the auto timer (and arrives a channel + flight later),
// so validating it against the auto table was the production "cooldown" with a
// 47-119 ms shortfall. Its damage must not be clipped by the auto cap either.
func TestCritShotUsesItsOwnCooldownNotAuto(t *testing.T) {
	hub := newWebSocketHub(nil)
	host := newTestClient(1, 0, 0, 0)
	guest := newTestClient(2, 1, 0, 3)
	room := newTestRoom(host, guest)
	hub.rooms[room.id] = room
	host.class = 2
	host.maxHP, host.attackDamage = statsForClient(host)

	// A normal auto attack just landed, so the auto table is fresh.
	hub.handleAttackIntent(host, wsIncoming{TargetID: guest.id, Skill: "auto", Amount: 100})
	collectMessages(t, host)
	autoAt := host.lastAttacks["auto"]

	// The crit reports a full 1 s channel + flight: its cast is far older than
	// the auto window. It must be accepted on its own cooldown.
	hpBefore := guest.hp
	hub.handleAttackIntent(host, wsIncoming{TargetID: guest.id, Skill: "crit_shot", Amount: 355, CastAgeMS: 1300})
	messages := collectMessages(t, host)
	if len(messages) != 1 || messages[0].Type != "damage" {
		t.Fatalf("crit shot was refused against the auto table: %+v", messages)
	}
	if got := hpBefore - guest.hp; got < 300 {
		t.Fatalf("crit damage was clipped: %.1f applied, want about 355", got)
	}
	if !host.lastAttacks["auto"].Equal(autoAt) {
		t.Fatal("crit shot moved the auto attack cooldown table")
	}
	if _, ok := host.lastAttacks["crit_shot"]; !ok {
		t.Fatal("crit shot did not start its own cooldown")
	}

	// A second crit inside 15 s is a real ability cooldown refusal.
	hub.handleAttackIntent(host, wsIncoming{TargetID: guest.id, Skill: "crit_shot", Amount: 355})
	messages = collectMessages(t, host)
	if len(messages) != 1 || messages[0].Type != "attack_denied" || messages[0].Reason != "cooldown" {
		t.Fatalf("a second crit was accepted inside its cooldown: %+v", messages)
	}
}

// cooldownShortfallDetail must describe the auto band after the tolerance grew,
// so an operator reading the field log sees the real shortfall.
func TestCooldownShortfallStillReported(t *testing.T) {
	combatant := &wsCombatant{class: 2, lastAttacks: map[string]time.Time{"auto": time.Now().Add(-time.Second)}}
	detail := cooldownShortfallDetail(combatant, "auto", time.Now().Add(-700*time.Millisecond))
	if detail == "" {
		t.Fatal("cooldown refusal line carries no shortfall")
	}
}
