package main

import (
	"strings"
	"testing"
	"time"
)

// The normal ranged case: a shot leaves the bow, the projectile flies for a
// while, and its damage packet arrives later. The server must count the
// cooldown from the cast. Two shots whose casts are exactly one class interval
// apart are accepted even though the second one flew shorter and arrived early.
func TestAttackCastAgeTracksCastNotImpact(t *testing.T) {
	combatant := &wsCombatant{class: 2, lastAttacks: make(map[string]time.Time)}
	now := time.Now()

	// Shot 1 was cast 1000 ms ago (it flew long: the target was far).
	first := now.Add(-1000 * time.Millisecond)
	if !combatant.allowAttackAt("auto", -3, first) {
		t.Fatal("first cast was refused")
	}
	// Shot 2 left the bow 250 ms ago: exactly 750 ms after shot 1, so the
	// class cadence is intact. Its impact is only 250 ms after the first
	// impact would be -- the arrival clock alone would call this "too fast".
	second := now.Add(-250 * time.Millisecond)
	if !combatant.allowAttackAt("auto", -3, second) {
		t.Fatal("a shot exactly one interval after the previous cast was refused")
	}
	// A genuine third shot the same instant as the second claims must not pass:
	// the table moved to the claimed cast, not to the impact.
	if combatant.allowAttackAt("auto", -3, second) {
		t.Fatal("two hits in one cast window were accepted")
	}
	if got := combatant.lastAttacks["auto"]; !got.Equal(second) {
		t.Fatalf("cooldown table = %v, want the claimed cast %v", got, second)
	}
}

// The client-reported age is bounded and can never move the table behind the
// previous accepted hit: a forged large age buys at most one realignment, not
// a faster rate.
func TestAttackCastAgeForgedValueCannotSpeedUp(t *testing.T) {
	now := time.Now()
	combatant := &wsCombatant{class: 2, lastAttacks: make(map[string]time.Time)}

	if got := attackCastAt(combatant, "auto", 5000, now); !got.Equal(now.Add(-maxAutoCastAge)) {
		t.Fatalf("age was not capped: %v, want %v", got, now.Add(-maxAutoCastAge))
	}
	if got := attackCastAt(combatant, "auto", -1, now); !got.IsZero() {
		t.Fatalf("negative age produced a cast time: %v", got)
	}
	if got := attackCastAt(combatant, "stun_shot", 300, now); !got.IsZero() {
		t.Fatalf("an ability was given an auto-attack cast time: %v", got)
	}

	// Previous accepted hit 100 ms ago. A forged 500 ms age would place the
	// cast 400 ms before it; the guard clamps it to the previous hit, so the
	// packet is refused instead of shortening the next window.
	combatant.lastAttacks["auto"] = now.Add(-100 * time.Millisecond)
	castAt := attackCastAt(combatant, "auto", 500, now)
	if !castAt.Equal(now.Add(-100 * time.Millisecond)) {
		t.Fatalf("forged age moved the cast behind the previous hit: %v", castAt)
	}
	if combatant.allowAttackAt("auto", -3, castAt) {
		t.Fatal("forged age shortened the cooldown")
	}
}

// End to end through the intent handler: the packet names the cast, so the
// server stores the cast moment and confirms the hit. Without the field the
// same packet is measured from its arrival (old client behaviour).
func TestAttackIntentCastAgeAcceptedAndStored(t *testing.T) {
	hub := newWebSocketHub(nil)
	first := newTestClient(1, 0, 0, 0)
	second := newTestClient(2, 1, 0, 3)
	room := newTestRoom(first, second)
	hub.rooms[room.id] = room
	first.class = 2
	first.maxHP, first.attackDamage = statsForClient(first)
	// The previous accepted cast is 1100 ms old; the packet that arrives now
	// was cast 300 ms ago, so the two casts are 800 ms apart (>= 750).
	first.lastAttacks["auto"] = time.Now().Add(-1100 * time.Millisecond)

	before := time.Now()
	hub.handleAttackIntent(first, wsIncoming{TargetID: second.id, Skill: "auto", CastAgeMS: 300})
	messages := collectMessages(t, first)
	if len(messages) != 1 || messages[0].Type != "damage" {
		t.Fatalf("cast age hit was refused: %+v", messages)
	}
	stored := first.lastAttacks["auto"]
	if stored.After(before.Add(-290*time.Millisecond)) || stored.Before(before.Add(-320*time.Millisecond)) {
		t.Fatalf("stored cast = %v, want ~300 ms before the packet", stored)
	}
	// The same packet immediately again is one hit too many, whatever age it
	// reports: the table is anchored to the cast the first one claimed.
	hub.handleAttackIntent(first, wsIncoming{TargetID: second.id, Skill: "auto", CastAgeMS: 300})
	messages = collectMessages(t, first)
	if len(messages) != 1 || messages[0].Type != "attack_denied" || messages[0].Reason != "cooldown" {
		t.Fatalf("a repeated cast was accepted: %+v", messages)
	}
}

// An old client (or a melee class) sends no age; the arrival-based behaviour
// and its 45 ms tolerance must stay exactly as before the field existed.
func TestAttackCastAgeMissingKeepsArrivalClock(t *testing.T) {
	hub := newWebSocketHub(nil)
	first := newTestClient(1, 0, 0, 0)
	second := newTestClient(2, 1, 0, 3)
	room := newTestRoom(first, second)
	hub.rooms[room.id] = room

	first.lastAttacks["auto"] = time.Now().Add(-(classAutoInterval(0) - 20*time.Millisecond))
	hub.handleAttackIntent(first, wsIncoming{TargetID: second.id, Skill: "auto"})
	messages := collectMessages(t, first)
	if len(messages) != 1 || messages[0].Type != "damage" {
		t.Fatalf("old-client jitter tolerance was broken: %+v", messages)
	}
}

// hourglass is a skills item ("-15% КД скиллов"). The auto attack keeps the
// class interval on both sides: the client never applied the reduction to its
// attack timer, so the server must not apply it either.
func TestHourglassKeepsAutoAttackInterval(t *testing.T) {
	base := attackCooldownFor(2, "auto")
	plain := &wsCombatant{class: 2}
	if got := plain.cooldownFor("auto"); got != base {
		t.Fatalf("plain auto cooldown = %v, want %v", got, base)
	}
	withHourglass := &wsCombatant{class: 2, client: &wsClient{bought: map[string]bool{"hourglass": true}}}
	if got := withHourglass.cooldownFor("auto"); got != base {
		t.Fatalf("hourglass shortened the auto attack: %v, want %v (client timer is %v)", got, base, base)
	}
	if got, want := withHourglass.cooldownFor("stun_shot"), time.Duration(float64(attackCooldownFor(2, "stun_shot"))*0.85); got != want {
		t.Fatalf("hourglass no longer shortens abilities: %v, want %v", got, want)
	}
	// agility_mark is the only item that changes the auto attack interval, and
	// the client applies the same /1.2 to its attack timer.
	withMark := &wsCombatant{class: 2, client: &wsClient{bought: map[string]bool{"agility_mark": true}}}
	if got, want := withMark.cooldownFor("auto"), time.Duration(float64(base)/1.2); got != want {
		t.Fatalf("agility_mark auto cooldown = %v, want %v", got, want)
	}
	if !strings.Contains(cooldownShortfallDetail(&wsCombatant{class: 2, lastAttacks: map[string]time.Time{"auto": time.Now().Add(-time.Second)}}, "auto", time.Now()), "shortfall_ms=") {
		t.Fatal("cooldown refusal line carries no shortfall")
	}
}

// The out_of_range guard: the server keeps the 1.5 m interpolation tolerance
// and adds 0.5 m per endpoint for an auto attack. The production refusal was
// distance=15.66 limit=15.50, i.e. 16 cm past the old line; the client itself
// stops at range+2, far inside the new one.
func TestAutoAttackRangeKeepsInterpolationTolerance(t *testing.T) {
	source := &wsCombatant{class: 2, x: 0, z: 0, hasState: true}
	target := &wsCombatant{class: 1, team: 1, x: 0, z: 12.0, hasState: true}
	if !inAttackRange(source, target, "auto") {
		t.Fatalf("12 m fairy shot refused: limit is %v", attackRangeLimit(2, "auto"))
	}
	target.z = 15.66
	if !inAttackRange(source, target, "auto") {
		t.Fatalf("production 15.66 m shot refused: limit is %v", attackRangeLimit(2, "auto"))
	}
	target.z = 16.40
	if !inAttackRange(source, target, "auto") {
		t.Fatalf("a shot at the edge of the position slack was refused: limit is %v", attackRangeLimit(2, "auto"))
	}
	target.z = 16.60
	if inAttackRange(source, target, "auto") {
		t.Fatal("a 16.6 m shot outside every tolerance band was accepted")
	}
	// An ability keeps exactly the old 1.5 m band: the endpoint slack is an
	// auto-attack rule, not a general range buff.
	if got, want := attackRangeLimit(2, "stun"), maxAttackRange(2, "stun")+1.5; got != want {
		t.Fatalf("ability range grew with the auto slack: %v, want %v", got, want)
	}
}
