package main

import (
	"context"
	"crypto/sha256"
	"crypto/subtle"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"math"
	"net/http"
	"os"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/gorilla/websocket"
)

const (
	wsWriteWait  = 10 * time.Second
	wsPongWait   = 60 * time.Second
	wsPingPeriod = (wsPongWait * 9) / 10
	// wsMaxMessageSize stays at 16 KiB: every real packet is far below it
	// (bot_states for six bots measured 1001 B max), and the cap bounds the
	// work a single socket can hand to json.Unmarshal.
	wsMaxMessageSize = 16384
	// wsReadBuffer/wsWriteBuffer cover the largest normal packet. The old
	// 1 KiB write buffer was below a full six-bot bot_states frame (1001 B
	// plus the frame header), so every one of them spilled into a second
	// write buffer. 4 KiB is also gorilla's own default.
	wsReadBuffer  = 4096
	wsWriteBuffer = 4096
	// wsSendBuffer is the per-socket backlog. 64 frames is ~5 s at 12 Hz;
	// every state packet is a full snapshot, so an older frame beyond that is
	// useless. 256 would let a stalled client pin 4x more memory (~256 KiB
	// with 1 KiB frames) for no gain in freshness.
	wsSendBuffer = 64
	// wsHotPacketsPerSecond caps the two fan-out-heavy client packets per
	// connection. A real client sends at most 24/s (state 12 Hz + bot_states
	// 12 Hz from the host); anything above 60/s is a broken or hostile loop
	// that would multiply every room's broadcast by its own rate.
	wsHotPacketsPerSecond = 60
	// wsCombatPacketsPerSecond is the same per-connection budget for the second
	// fan-out group: the host's shell_state (10 Hz) and every attack event.
	// It is a separate bucket on purpose: a flood of one group must not starve
	// the other, and a legitimate host (12+12+10 Hz plus swings) stays far
	// below both caps.
	wsCombatPacketsPerSecond = 60
	// wsCombatDropLogPeriod throttles the "combat flood" log: one line per
	// connection per period with the number of packets dropped in between.
	wsCombatDropLogPeriod = 5 * time.Second
	// alreadyInMatchError is the last-resort answer to a second socket that
	// cannot take its account's live seat over (a join that names another room,
	// or a slot that vanished mid-takeover). Waiting and loading rooms are
	// never answered with it: last login wins there.
	alreadyInMatchError = "already_in_match"
	// wsCriticalSendWait bounds how long a critical message (match_finished)
	// waits for room in a congested send buffer before the socket is closed.
	wsCriticalSendWait = 1 * time.Second
	// sessionTakenOverCloseDelay is how long a kicked socket stays open after
	// `session_taken_over` is queued. Closing it in the same call races the
	// pending write in writePump (done and send are both ready, the select
	// picks at random), and the one packet that explains the kick was lost.
	// The old socket is already cut out of the room, so the short window
	// cannot affect the match.
	sessionTakenOverCloseDelay = 250 * time.Millisecond

	// wsGraceDefault is how long a dropped socket keeps its slot in a live
	// match. iOS Safari suspends the WebSocket without a close frame when the
	// tab goes to the background, and the old code replaced the player with a
	// bot on the spot, so coming back meant losing the match.
	wsGraceDefault = 60 * time.Second

	// wsHostSilenceDefault is how long a live room tolerates a host that
	// produces no application packets at all. A hung or backgrounded tab is
	// invisible to the socket layer: the browser answers websocket pings in
	// its own network process, so the connection stays perfectly healthy
	// while the game loop is dead and no bot_states ever arrive — the match
	// went on while the bots stood still for every other player (the
	// production report). Only packets prove a client is alive, so after
	// this window the host role moves to the player with the freshest
	// traffic. The client sends state and bot_states at 12 Hz, so a real
	// host misses ~48 packets before this fires. Four seconds keeps a visible
	// 3.5 s main-thread hitch (a shader link) from causing a false migration,
	// while the visible freeze stays under the five-second acceptance budget
	// (client adoption of the bots adds ~0.2 s: 4 s + 0.2 s ≈ 4.2–4.5 s).
	wsHostSilenceDefault = 4 * time.Second

	// wsBotTickLogPeriod is the debug heartbeat interval for a live room:
	// "[WS] bots tick room=... bots=N moved=M" once per period. A frozen
	// host shows up as repeated moved=0 lines in the production log instead
	// of an unexplained "match runs, bots frozen" report.
	wsBotTickLogPeriod = 5 * time.Second

	roomSlots = 6
	// roomBotFillDelay is how long an ordinary matchmaking room waits for
	// more humans before the server fills the empty slots with bots and
	// starts the match. It counts from the FIRST human join and is never
	// reset, so a friend who lands in the same room inside this window
	// still plays with the host. It was 30 s; 30 s of an empty arena read
	// as a broken search on a phone. A friend who arrives later is not
	// stranded: their own room now starts just as fast.
	roomBotFillDelay = 10 * time.Second

	// wsBotFillMinGap is the anti-spam gap between two manual "play with bots"
	// requests on one socket. The command itself is idempotent: the first one
	// moves the room out of "waiting", so a repeated press cannot start a
	// second loading phase. The gap only keeps a stuck client (or a broken
	// loop) from pushing packets and log lines at the state rate.
	wsBotFillMinGap = 2 * time.Second

	// privateRoomCodeMaxLen bounds the ?room= key from the launch URL. The
	// key only indexes rooms, so a short cap is enough and keeps log lines
	// and the room scan small.
	privateRoomCodeMaxLen = 32
	// openRoomLifetime is how long a room stays open for code-less joins.
	// After it the flag is cleared and new players go to matchmaking again.
	openRoomLifetime = 20 * time.Minute

	matchLength      = 10 * time.Minute
	crystalsToWin    = 3
	deliveryLockout  = 5 * time.Second
	botStateBotLimit = roomSlots

	// botSkinMax is the highest cosmetic skin id the shipped client catalogue
	// knows (scripts/skin_catalog.gd, ITEMS 1..7). The host picks the actual
	// showcase skins; this bound only stops a modified client from making every
	// guest load an arbitrary resource id.
	botSkinMax = 7

	// loadingReadyTimeout is the longest a room waits in the loading phase for
	// client_ready from every human. After it the match begins anyway and each
	// silent slot is taken by a bot, which the late client can take back.
	// 30 s: the battle loading card holds its warmup (BATTLE_CARD_WARM_*) and now
	// only sends client_ready once that warm has actually finished, so a slow
	// phone announces readiness later than the old fixed card timer did. The
	// extra 10 s (was 20 s) keeps such a client from losing its slot to a bot
	// right at the start of the fight.
	loadingReadyTimeout = 30 * time.Second
	// matchBeginDelay is the shared countdown between match_begin and the first
	// live frame. The client waits it out and shows 5·4·3·2·1 on top of the
	// last five seconds, so every player starts together and the first cast
	// (the staggered start cooldowns below) lands after the scene settled.
	matchBeginDelay = 5500 * time.Millisecond
	// lateMatchBeginDelay is the shared countdown for a client that finished
	// loading after the room went live and takes over the bot in its slot.
	// match_takeover carries start_at_ms/server_now_ms exactly like match_begin,
	// so the late player waits it out and sees 5·4·3·2·1 instead of being
	// dropped into live play with a cold scene (that was the first-seconds lag).
	lateMatchBeginDelay = 5000 * time.Millisecond

	// crystalCarrierSilence is how long a carried shard may go without any
	// application packet from its carrier before the anti-stall watchdog drops
	// it. A live client sends state at 12 Hz; a hidden or frozen tab sends
	// nothing, which is exactly the stall the watchdog exists for.
	crystalCarrierSilence = 10 * time.Second
	// crystalCarrierIdle is the same watchdog for a carrier that keeps talking
	// but has not moved at all. It replaces the old absolute 45-second timer
	// that took the shard from a player who was actively running it home.
	crystalCarrierIdle = 45 * time.Second
	// crystalDropPriority is the head start the former carrier gets after a
	// drop: for this long nobody else may pick the shard up, so a bot or an
	// enemy standing on the drop point cannot steal it in the same frame.
	crystalDropPriority = 1 * time.Second
	// crystalCarrierMoveEpsilon is the displacement that counts as movement
	// for the idle watchdog.
	crystalCarrierMoveEpsilon = 0.1
)

var classNames = []string{"warrior", "mage", "fairy"}
var classBaseHP = []float64{1050.0, 1000.0, 950.0}
var classBaseDamage = []float64{44.0, 39.0, 60.0}
var classAttackRange = []float64{3.5, 9.0, 11.0}

// mageUltDamageCap is the hard ceiling for one lightning-storm tick. The client
// rolls 70 x 0.75-1.25 x 2 outgoing (105-175) and doubles a 10% crit
// (210-350), then clips the crit to 250; the server must allow exactly that and
// nothing above it. Regular attacks are untouched.
const mageUltDamageCap = 250.0

// goldenBlessingDuration mirrors the fairy's Golden Blessing duration (the
// ability cooldown, 36 s in hero.gd). A forged packet must not grant a longer
// buff, and the server never owns the timer itself: it only relays the cast.
const goldenBlessingDuration = 36.0

// Bot difficulty profiles mirror HeroUnit.BOT_PROFILES on the client. The
// server owns bot HP and validates damage, so the same multipliers must be
// applied here or bot_states would pull the client HP back to another value.
type botProfile struct {
	damage          float64
	hp              float64
	attackInterval  float64
	abilityCooldown float64
	aggressionMin   float64
	aggressionMax   float64
}

var botProfiles = map[string]botProfile{
	// rookie/novice keep the normal HP and base damage here: the real damage
	// cut for a beginner comes from botDamageScaleForRoom below, which is
	// applied to the final validated hit.
	"rookie": {
		damage: 0.8, hp: 1.0, attackInterval: 1.4, abilityCooldown: 1.6,
		aggressionMin: 0.15, aggressionMax: 0.45,
	},
	"novice": {
		damage: 0.8, hp: 1.0, attackInterval: 1.25, abilityCooldown: 1.35,
		aggressionMin: 0.2, aggressionMax: 0.7,
	},
	"easy": {
		damage: 0.6, hp: 0.8, attackInterval: 1.35, abilityCooldown: 1.5,
		aggressionMin: 0.2, aggressionMax: 0.5,
	},
	"normal": {
		damage: 0.8, hp: 1.0, attackInterval: 1.15, abilityCooldown: 1.2,
		aggressionMin: 0.2, aggressionMax: 1.0,
	},
	"hard": {
		damage: 1.0, hp: 1.1, attackInterval: 1.0, abilityCooldown: 1.0,
		aggressionMin: 0.6, aggressionMax: 1.0,
	},
}

func botProfileFor(difficulty string) botProfile {
	if profile, ok := botProfiles[difficulty]; ok {
		return profile
	}
	return botProfiles["normal"]
}

func botDifficultyForRoom(room *wsRoom) string {
	if room == nil || !room.novice {
		return "normal"
	}
	minMatches := 1 << 30
	humans := 0
	for _, player := range room.players {
		if player == nil {
			continue
		}
		humans++
		if player.matchesPlayed < minMatches {
			minMatches = player.matchesPlayed
		}
	}
	if humans == 0 {
		return "normal"
	}
	// matches_played counts FINISHED battles, so battle N runs with
	// matches_played = N-1: rookie covers battles 1-5, novice 6-10.
	switch {
	case minMatches <= 4:
		return "rookie"
	case minMatches <= 9:
		return "novice"
	}
	return "normal"
}

// botDamageScaleForRoom is the authoritative beginner damage cut. It is
// applied to the final validated hit of a bot (and its shell hit), so it holds
// even if the client rolls a high crit: relative to the normal profile it is
// exactly -50% in battles 1-5 and -25% in battles 6-10.
func botDamageScaleForRoom(room *wsRoom) float64 {
	if room == nil {
		return 1.0
	}
	switch room.botDifficulty {
	case "rookie":
		return 0.5
	case "novice":
		return 0.75
	}
	return 1.0
}

// noviceAfterMatches only ever graduates a player; it never promotes an
// existing non-novice back into the novice pool. Graduation is purely the
// ten finished battles: a win streak must not push a beginner out of the
// gentle pool early, the whole 1-10 range keeps the softer bots.
func noviceAfterMatches(matches, _ int, current bool) bool {
	if matches >= 10 {
		return false
	}
	return current
}

var wsUpgrader = websocket.Upgrader{
	ReadBufferSize:  wsReadBuffer,
	WriteBufferSize: wsWriteBuffer,
	// The handshake must come from an allowed origin (same host, the public
	// host, VK/OK pages or a local test server); an empty Origin is allowed for
	// same-origin and non-browser clients.
	CheckOrigin: checkWebSocketOrigin,
}

type wsHub struct {
	mu           sync.Mutex
	clients      map[int64]*wsClient
	rooms        map[int64]*wsRoom
	nextClientID int64
	nextRoomID   int64
	db           *sql.DB
	// openRoomID is the single room that takes joins without a code (the
	// owner's ?room=owner&open=1 test room). 0 means no open room.
	openRoomID int64
	// testRoomCodes is the TEST_ROOM_CODES allow-list. Empty means the
	// room/open launch parameters are ignored completely: production has no
	// test room unless the environment opts in.
	testRoomCodes map[string]bool
	// grace is the reconnect window for a dropped socket in a live match.
	// Read once at startup (THREE_SKIES_WS_GRACE_SECONDS) so tests can shorten
	// it without touching the rest of the hub.
	grace time.Duration
	// hostSilence is how long the host of a live room may stay silent at the
	// application level before the role moves to an active player.
	// THREE_SKIES_WS_HOST_SILENCE_SECONDS overrides it (0 disables).
	hostSilence time.Duration
	// loadingTimeout is how long a loading room waits for client_ready from
	// every human before it starts with bots in the silent slots. Tests shorten
	// it the same way they shorten grace.
	loadingTimeout time.Duration
	// roleFixAt rate-limits the host/bot-roster correction packets that tell a
	// client its cached host role is stale. Guarded by mu. (Refusal log
	// sampling lives in the package-wide denyLogSampler.)
	roleFixAt map[int64]time.Time
}

type wsRoom struct {
	id            int64
	players       [roomSlots]*wsClient
	bots          [roomSlots]*wsBot
	humanCount    int
	hostID        int64
	state         string
	novice        bool
	botDifficulty string
	startsAt      time.Time
	// code is the private room key from the launch URL (?room=owner). Empty
	// for ordinary matchmaking rooms. Coded rooms are invisible to
	// findRoomLocked: only a join that carries the same key can enter them.
	code string
	// open marks the room that code-less joins fill first while it waits.
	// At most one room is open at a time (hub.openRoomID).
	open      bool
	openTimer *time.Timer
	// hostStart marks a room whose start belongs to the host's button (an
	// open test room). It survives the open-room lifetime, so the host keeps
	// the start button after the room stops accepting strangers.
	hostStart bool
	// ghosts holds players whose socket dropped but whose grace window is
	// still running, keyed by player_id. They are not in players[] and get no
	// packets: the slot simply stays occupied so a reconnect can resume it.
	ghosts map[int64]*wsClient
	// lastBotTickLog throttles the "[WS] bots tick" debug heartbeat: one line
	// per wsBotTickLogPeriod about whether the host simulation still moves
	// the bots.
	lastBotTickLog time.Time
	// startedAt is when the room went live; the match result stores the real
	// duration from it for the daily quests. Zero until the match starts.
	startedAt    time.Time
	fillTimer    *time.Timer
	finishTimer  *time.Timer
	matchEndsAt  time.Time
	resultSaved  bool
	score        [2]int
	suddenDeath  bool
	lastDelivery [2]time.Time
	// blessingUntil is the team's active Golden Blessing deadline (index =
	// team). The ability itself stays client-simulated, but a single relayed
	// `blessing` packet was the only source of the buff: a lost packet or a
	// client that joined later never got it. The 12 Hz state and bot_states
	// repeat the remaining seconds from here, so the rune is repaired.
	blessingUntil [2]time.Time
	shell         *wsShellState
	shellDiedAt   time.Time
	shellSpawnID  int64
	lastShellHit  map[int64]time.Time
	crystal       *wsCrystalState
	// ready is the client_ready set of the loading phase, keyed by the socket
	// id. A room starts when every connected human is in it (or loadingTimeout
	// fires). loadingTimer is that timeout.
	ready        map[int64]bool
	loadingTimer *time.Timer
	// late holds connected humans whose slot was given to a bot at match_begin
	// because their client was still loading. They stay in the room: a late
	// client_ready replaces the bot in the same slot instead of reconnecting.
	late map[int64]*wsClient
}

type wsBot struct {
	id       int64
	name     string
	class    int
	team     int
	x        float64
	y        float64
	z        float64
	rotation float64
	maxHP    float64
	// baseMaxHP is the spawn max HP, before any host-side purchase.
	baseMaxHP    float64
	hp           float64
	hpTick       int64
	attackDamage float64
	alive        bool
	animation    string
	// skinID is the host's cosmetic choice for this bot, mirrored only so the
	// server can put it in its own bot_states/bot_roster snapshots (a guest and
	// a new host after migration read it from here). It is never persisted and
	// never changes gameplay; 0 = the plain class body.
	skinID int
	// critUntil mirrors the short crit buff/channel the host's bot has
	// (warrior "Жажда крови", huntress "100% Крит"), so guests can draw the
	// puppet's ground ring. Cosmetic only.
	critUntil      time.Time
	hasState       bool
	lastDamaged    time.Time
	lastRegen      time.Time
	deadSince      time.Time
	baseStandSince time.Time
	lastAttacks    map[string]time.Time
	castHits       map[string]map[int64]time.Time
	// movedSinceLog is set while a relayed snapshot actually moved this bot;
	// the wsBotTickLogPeriod heartbeat reports and clears it. Repeated
	// moved=0 lines are the visible signature of a frozen host.
	movedSinceLog bool
	// lastSeen is the moment of the last relayed snapshot for this bot at all,
	// and lastMoved the last one that actually displaced it. Both feed the
	// carried-shard watchdog: a frozen host stops refreshing them.
	lastSeen  time.Time
	lastMoved time.Time
}

type wsClient struct {
	id        int64
	conn      *websocket.Conn
	hub       *wsHub
	send      chan []byte
	done      chan struct{}
	closeOnce sync.Once

	roomID        int64
	playerID      int64
	novice        bool
	matchesPlayed int
	// Grace-window bookkeeping. disconnectedAt is set when the socket drops and
	// the player is parked in room.ghosts instead of being removed; graceSlot
	// is the slot the returning socket gets back.
	disconnectedAt time.Time
	graceSlot      int
	graceTimer     *time.Timer
	// graceExpired marks a window that ran out. The claim happens under the
	// hub lock so a resume racing the timer can never pick up a slot that is
	// already being detached.
	graceExpired bool
	// lastSeen is the time of the last application-level packet from this
	// socket. The browser answers websocket pings without the page, so only
	// these timestamps prove the client — and the host simulation with it —
	// is actually running.
	lastSeen time.Time
	// lastMoved is the last state packet that actually displaced the player.
	// The carried-shard watchdog treats a long idle as AFK; packet silence is
	// tracked separately by lastSeen.
	lastMoved time.Time
	// hotWindow/hotCount are the per-second budget for the two fan-out
	// packets (state, bot_states). They are touched by readPump only, so they
	// need no lock.
	hotWindow       time.Time
	hotCount        int
	combatWindow    time.Time
	combatCount     int
	combatDropped   int
	combatDropLogAt time.Time
	// botFillAt is the last manual "play with bots" request from this socket.
	// readPump is its only writer, like hotWindow, so it needs no lock.
	botFillAt time.Time
	// tokenHash is the SHA-256 of the session token this socket joined with.
	// It is read only when a resume arrives while the database is unreachable:
	// the kept grace slot proves the account was verified when it joined, and
	// the hash proves the reconnecting client presents the same token. The
	// token itself is never stored or logged.
	tokenHash [sha256.Size]byte
	tokenSet  bool
	name      string
	class     int
	team      int
	// skinID is the cosmetic skin the player joined with. It is relayed to the
	// lobby/search/results cards and is never used by gameplay or rewards.
	// skinID = Light slot, darkSkinID = Dark slot; weaponID/shieldID are the
	// bought gear drawn on the puppet. All four are pure cosmetics.
	skinID         int
	darkSkinID     int
	weaponID       int
	shieldID       int
	x              float64
	y              float64
	z              float64
	rotation       float64
	hasState       bool
	joined         bool
	alive          bool
	maxHP          float64
	hp             float64
	hpTick         int64
	attackDamage   float64
	lastAttacks    map[string]time.Time
	lastSync       time.Time
	lastDamaged    time.Time
	lastRegen      time.Time
	baseStandSince time.Time
	lastStatGain   time.Time
	statHpBudget   float64
	healTokens     float64
	lastHeal       time.Time
	diedAt         time.Time
	castHits       map[string]map[int64]time.Time
	gold           int
	bought         map[string]bool
	coinTokens     float64
	lastCoin       time.Time

	// Per-match daily-quest counters. They are written only inside the
	// existing validated event branches (confirmed damage/death, shard
	// delivery, shell death, shop) and read once when the result is saved.
	// No combat formula, HP value or reward reads them.
	killsDealt        int
	deaths            int
	damageDealt       float64
	crystalsDelivered int
	shellsDestroyed   int
	shopItems         int
	durationSec       int
	classKey          string
	// latePending marks a human whose loading did not finish before
	// match_begin: a bot owns his slot until client_ready takes it back. The
	// client stays connected and keeps humanCount, so the room never closes
	// under him.
	latePending bool
	lateSlot    int
}

type wsIncoming struct {
	Type      string `json:"type"`
	PlayerID  int64  `json:"player_id"`
	Name      string `json:"name"`
	Class     int    `json:"class"`
	ClassName string `json:"class_name"`
	Team      int    `json:"team"`
	// SkinID is the Light-slot cosmetic catalogue id the client wears (0..7).
	// DarkSkinID is the same class's Dark slot, WeaponID/ShieldID are the bought
	// gear. The server only relays all four: the client applies the side rule
	// and fits the gear to the skin when it draws the card/puppet.
	SkinID     int `json:"skin_id"`
	DarkSkinID int `json:"dark_skin_id"`
	WeaponID   int `json:"weapon_id"`
	ShieldID   int `json:"shield_id"`
	// Resume, RoomID and PeerID are sent by a reconnecting client that still
	// has a live match: they ask for the slot they kept instead of the queue.
	Resume bool  `json:"resume"`
	RoomID int64 `json:"room_id"`
	PeerID int64 `json:"peer_id"`
	// Room is the private room code from the launch URL (?room=owner). It
	// pins the player to that room instead of the ordinary queue.
	Room string `json:"room"`
	// Open marks a private room as open: joins without a code fill its free
	// slots first. Accepted only together with Room.
	Open         bool    `json:"open"`
	X            float64 `json:"x"`
	Y            float64 `json:"y"`
	Z            float64 `json:"z"`
	Rotation     float64 `json:"rotation"`
	TargetID     int64   `json:"target_id"`
	SourceID     int64   `json:"source_id"`
	AttackType   string  `json:"attack_type"`
	Skill        string  `json:"skill"`
	Amount       float64 `json:"amount"`
	Crit         bool    `json:"crit"`
	MaxHP        float64 `json:"max_hp"`
	HP           float64 `json:"hp"`
	AttackDamage float64 `json:"attack_damage"`
	WinningTeam  int     `json:"winning_team"`
	Event        string  `json:"event"`
	Token        string  `json:"token"`
	ItemID       string  `json:"item_id"`
	Stun         float64 `json:"stun"`
	Regen        float64 `json:"regen"`
	Duration     float64 `json:"duration"`
	// CritBuff is the remaining crit-buff / crit-channel seconds (warrior
	// "Жажда крови", huntress "100% Крит"), relayed with state/bot_states so a
	// puppet shows the same ground ring. Bounded server-side.
	CritBuff float64 `json:"crit_buff"`
	// Animation is the sender's own current clip (state packets only). The
	// server never interprets it; it is relayed so human allies show their
	// real run/walk instead of guessing locomotion from the position delta.
	Animation string          `json:"animation"`
	Bots      []wsBotSnapshot `json:"bots"`
	Shell     *wsShellState   `json:"shell"`
	// Coins is the host's authoritative fountain coin list. Picks carries the
	// most recent pickup events so a lost snapshot still credits a guest.
	Coins []wsCoinState `json:"coins"`
	Picks []wsCoinPick  `json:"picks"`
	// CastAgeMS is how long before this packet the client's cast happened.
	// A ranged auto attack reports its hit on projectile impact, so without it
	// the server charges the flight time (up to ~420 ms for the fairy) to the
	// class cooldown and refuses a legitimate shot when the target moved closer
	// since the previous one. Only `auto` reads it; bounded and forgery-guarded
	// in attackCastAt.
	CastAgeMS int64 `json:"cast_age_ms"`
}

type wsBotSnapshot struct {
	ID           int64   `json:"id"`
	Slot         int     `json:"slot"`
	Name         string  `json:"name,omitempty"`
	Class        int     `json:"class"`
	Team         int     `json:"team"`
	X            float64 `json:"x"`
	Y            float64 `json:"y"`
	Z            float64 `json:"z"`
	Rotation     float64 `json:"rotation"`
	MaxHP        float64 `json:"max_hp,omitempty"`
	HP           float64 `json:"hp,omitempty"`
	AttackDamage float64 `json:"attack_damage,omitempty"`
	Alive        bool    `json:"alive"`
	Animation    string  `json:"animation,omitempty"`
	// Buff is the remaining Golden Blessing seconds of this bot's team (0 =
	// none), repeated by the server so a lost `blessing` packet or a late join
	// still draws the buff rune on the puppet.
	Buff float64 `json:"buff,omitempty"`
	// CritBuff is the remaining crit-buff/channel seconds of the bot (0 = none).
	CritBuff float64 `json:"crit_buff,omitempty"`
	Tick     int64   `json:"tick,omitempty"`
	// SkinID is a cosmetic catalogue id (scripts/skin_catalog.gd). The host
	// assigns at most two showcase bots per match; every other value becomes 0
	// in relayBotStates, so a client can never receive an unknown skin.
	SkinID int `json:"skin_id,omitempty"`
}

type wsShellState struct {
	Alive   bool    `json:"alive"`
	HP      float64 `json:"hp,omitempty"`
	MaxHP   float64 `json:"max_hp,omitempty"`
	X       float64 `json:"x"`
	Y       float64 `json:"y"`
	Z       float64 `json:"z"`
	Phase   string  `json:"phase,omitempty"`
	Timer   float64 `json:"timer,omitempty"`
	SpawnID int64   `json:"spawn_id,omitempty"`
}

// wsCoinState is one fountain coin in the host's list. The server relays it
// without owning the coin: the host is the only writer (spawn/pickup/respawn).
type wsCoinState struct {
	ID    int64   `json:"id"`
	X     float64 `json:"x"`
	Z     float64 `json:"z"`
	Value int     `json:"value,omitempty"`
}

// wsCoinPick is a pickup that already happened on the host. Guests apply the
// ones whose By is their own peer id (credit) and count the rest (stats).
type wsCoinPick struct {
	ID    int64 `json:"id"`
	By    int64 `json:"by"`
	Value int   `json:"value"`
}

type wsCrystalState struct {
	State        string    `json:"state"`
	X            float64   `json:"x"`
	Y            float64   `json:"y"`
	Z            float64   `json:"z"`
	CarrierID    int64     `json:"carrier_id,omitempty"`
	GroundSince  time.Time `json:"-"`
	CarriedSince time.Time `json:"-"`
	// PriorityID/PriorityUntil give the former carrier the only pickup right
	// for a moment after a drop, so the shard cannot be stolen by a bot or an
	// enemy standing on the same point.
	PriorityID    int64     `json:"-"`
	PriorityUntil time.Time `json:"-"`
}

type matchResultPlayer struct {
	playerID int64
	team     int
	// Counters below come from the validated match events only. They are
	// stored in `matches` and feed applyQuestProgress.
	kills       int
	deaths      int
	damage      int
	crystals    int
	shells      int
	shopItems   int
	durationSec int
	classKey    string
}

// matchStats is the per-player input of applyQuestProgress (quests.go). The
// only way to build it is from a saved match result, so a quest can never move
// on a client-reported number.
type matchStats struct {
	kills       int
	deaths      int
	damage      int
	crystals    int
	shells      int
	shopItems   int
	durationSec int
	classKey    string
	won         bool
}

// stats converts one saved match result into quest progress input. won is the
// server's own comparison of the player's team with the winning team.
func (player matchResultPlayer) stats(won bool) matchStats {
	return matchStats{
		kills:       player.kills,
		deaths:      player.deaths,
		damage:      player.damage,
		crystals:    player.crystals,
		shells:      player.shells,
		shopItems:   player.shopItems,
		durationSec: player.durationSec,
		classKey:    player.classKey,
		won:         won,
	}
}

type wsMatchPlayer struct {
	ID  int64 `json:"id"`
	Bot bool  `json:"bot"`
	// AccountID is players.id (the account), never the socket id in ID. The
	// scoreboard sends it back as reported_player_id, so a report reaches the
	// exact account even when two players share a nickname. Bots have no
	// account and omit the field; an old client ignores it.
	AccountID    int64   `json:"account_id,omitempty"`
	Name         string  `json:"name"`
	Class        int     `json:"class"`
	Team         int     `json:"team"`
	Slot         int     `json:"slot"`
	MaxHP        float64 `json:"max_hp"`
	HP           float64 `json:"hp"`
	AttackDamage float64 `json:"attack_damage"`
	// SkinID is the Light-slot cosmetic id for this player's card (0 =
	// class/default); DarkSkinID is the Dark slot, WeaponID/ShieldID the bought
	// gear. Bots only carry SkinID (their showcase skin), the rest stay zero.
	SkinID     int `json:"skin_id,omitempty"`
	DarkSkinID int `json:"dark_skin_id,omitempty"`
	WeaponID   int `json:"weapon_id,omitempty"`
	ShieldID   int `json:"shield_id,omitempty"`
}

type wsOutgoing struct {
	Type   string `json:"type"`
	ID     int64  `json:"id,omitempty"`
	RoomID int64  `json:"room_id,omitempty"`
	HostID int64  `json:"host_id,omitempty"`
	// AccountID identifies the account behind a player packet (player_takeover
	// and the roster rows). It is players.id, never the socket ID above.
	AccountID       int64           `json:"account_id,omitempty"`
	Name            string          `json:"name,omitempty"`
	Class           int             `json:"class"`
	Team            int             `json:"team"`
	Slot            int             `json:"slot,omitempty"`
	X               float64         `json:"x"`
	Y               float64         `json:"y"`
	Z               float64         `json:"z"`
	Rotation        float64         `json:"rotation"`
	TargetID        int64           `json:"target_id,omitempty"`
	SourceID        int64           `json:"source_id,omitempty"`
	AttackType      string          `json:"attack_type,omitempty"`
	Skill           string          `json:"skill,omitempty"`
	Crit            bool            `json:"crit,omitempty"`
	Amount          float64         `json:"amount,omitempty"`
	MaxHP           float64         `json:"max_hp,omitempty"`
	HP              float64         `json:"hp,omitempty"`
	Alive           bool            `json:"alive"`
	AttackDamage    float64         `json:"attack_damage,omitempty"`
	WinningTeam     int             `json:"winning_team,omitempty"`
	MatchPlayers    []wsMatchPlayer `json:"match_players,omitempty"`
	BotDifficulty   string          `json:"bot_difficulty,omitempty"`
	StartsInMS      int64           `json:"starts_in_ms,omitempty"`
	MatchTimeLeftMS int64           `json:"match_time_left_ms,omitempty"`
	// Loading phase: match_loading carries ready/ready_total, match_begin
	// carries the shared start instant. start_at_ms and server_now_ms are the
	// server's own clock; the client waits (start_at_ms - server_now_ms) local
	// milliseconds, so every client starts at the same wall-clock moment
	// instead of at the moment its scene happened to load.
	Ready       int   `json:"ready,omitempty"`
	ReadyTotal  int   `json:"ready_total,omitempty"`
	StartAtMS   int64 `json:"start_at_ms,omitempty"`
	ServerNowMS int64 `json:"server_now_ms,omitempty"`
	// BotID names the bot a late client takes over (negative server id). The
	// slot itself is in MatchPlayers; BotID is always non-zero for a takeover,
	// so it survives JSON omitempty even in slot 0.
	BotID int64           `json:"bot_id,omitempty"`
	Bots  []wsBotSnapshot `json:"bots,omitempty"`
	// AttackCooldownsMS is the server's auto-attack interval per class
	// (WARRIOR, MAGE, FAIRY). The client uses it instead of its own
	// CLASS_DATA interval so the local cooldown and the server check are the
	// same number; a game without it keeps the local fallback.
	AttackCooldownsMS []int           `json:"attack_cooldowns_ms,omitempty"`
	Shell             *wsShellState   `json:"shell,omitempty"`
	Crystal           *wsCrystalState `json:"crystal,omitempty"`
	ShellSpawnID      int64           `json:"shell_spawn_id,omitempty"`
	Protocol          int             `json:"protocol,omitempty"`
	Score0            int             `json:"score_0,omitempty"`
	Score1            int             `json:"score_1,omitempty"`
	SuddenDeath       bool            `json:"sudden_death,omitempty"`
	Event             string          `json:"event,omitempty"`
	Reason            string          `json:"reason,omitempty"`
	Error             string          `json:"error,omitempty"`
	Gold              int             `json:"gold,omitempty"`
	ItemID            string          `json:"item_id,omitempty"`
	OK                bool            `json:"ok,omitempty"`
	Stun              float64         `json:"stun,omitempty"`
	Duration          float64         `json:"duration,omitempty"`
	// Tick is the per-entity HP revision this message was generated from.
	// State packets and damage/heal/death/respawn packets are produced by
	// different goroutines, so they can arrive swapped on the same socket.
	// The client applies HP/alive only when the revision is newer, which stops
	// a stale snapshot from undoing a confirmed hit or resurrecting a corpse.
	Tick int64 `json:"tick,omitempty"`
	// Animation is the sender's current clip (state only). Buff is the
	// remaining Golden Blessing seconds of the sender's team, repeated on every
	// state so the rune survives a lost `blessing` packet and a late join.
	Animation string  `json:"animation,omitempty"`
	Buff      float64 `json:"buff,omitempty"`
	// CritBuff carries the sender's remaining crit-buff/channel seconds on
	// state. `Crit` above is the bool crit flag of a damage/attack packet.
	CritBuff float64 `json:"crit_buff,omitempty"`
	// Cosmetics relayed with state/player_takeover so a client that missed the
	// roster still draws the right body and bought gear. Same meaning as on
	// wsMatchPlayer; omitempty keeps every legacy packet byte-identical.
	SkinID     int `json:"skin_id,omitempty"`
	DarkSkinID int `json:"dark_skin_id,omitempty"`
	WeaponID   int `json:"weapon_id,omitempty"`
	ShieldID   int `json:"shield_id,omitempty"`
	// Resumed marks a match_start that re-enters a match the player already
	// played (grace window) instead of starting a new one.
	Resumed bool `json:"resumed,omitempty"`
	// Test room confirmation. The client only shows the "Тестовая комната"
	// line when the server says the room really exists: the launch URL alone
	// proves nothing (TEST_ROOM_CODES may be unset).
	TestRoom bool   `json:"test_room,omitempty"`
	OpenRoom bool   `json:"open_room,omitempty"`
	RoomCode string `json:"room_code,omitempty"`
	// CoinSync tells a new client that this server relays the host's fountain
	// coin list. Old servers omit it, so the client keeps the old local coins
	// instead of waiting for snapshots that never arrive.
	CoinSync bool          `json:"coin_sync,omitempty"`
	Coins    []wsCoinState `json:"coins,omitempty"`
	Picks    []wsCoinPick  `json:"picks,omitempty"`
}

func newWebSocketHub(db *sql.DB) *wsHub {
	return &wsHub{
		clients:        make(map[int64]*wsClient),
		rooms:          make(map[int64]*wsRoom),
		nextRoomID:     roomIDSeed(time.Now()),
		db:             db,
		grace:          configuredGrace(),
		hostSilence:    configuredHostSilence(),
		loadingTimeout: loadingReadyTimeout,
		testRoomCodes:  configuredTestRoomCodes(),
	}
}

// configuredTestRoomCodes reads TEST_ROOM_CODES: a comma-separated allow-list
// of test room keys (for example "owner"). With the variable unset the
// room/open launch parameters do nothing at all, so the feature cannot be
// switched on from a URL by anyone but the operator who sets the env.
func configuredTestRoomCodes() map[string]bool {
	codes := make(map[string]bool)
	raw := strings.TrimSpace(os.Getenv("TEST_ROOM_CODES"))
	if raw == "" {
		return codes
	}
	for _, part := range strings.Split(raw, ",") {
		code, ok := normalizePrivateRoomCode(part)
		if !ok || code == "" {
			if strings.TrimSpace(part) != "" {
				log.Printf("[WS] TEST_ROOM_CODES entry skipped len=%d", len(strings.TrimSpace(part)))
			}
			continue
		}
		codes[code] = true
	}
	return codes
}

// testRoomCodeEnabled reports whether a launch URL may open a room with this
// key. Only the operator's allow-list makes a code real.
func (h *wsHub) testRoomCodeEnabled(code string) bool {
	return code != "" && h.testRoomCodes[code]
}

// safeRoomCodeForLog renders a rejected room key without control characters:
// the key comes straight from a URL and must not be able to forge log lines.
func safeRoomCodeForLog(raw string) string {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return "-"
	}
	if code, ok := normalizePrivateRoomCode(trimmed); ok {
		return code
	}
	return fmt.Sprintf("invalid(%d)", len(trimmed))
}

// configuredGrace reads the reconnect window. The zero value or a negative
// number turns the grace period off (immediate removal, the old behaviour);
// THREE_SKIES_WS_GRACE_SECONDS shortens it for tests.
func configuredGrace() time.Duration {
	raw := strings.TrimSpace(os.Getenv("THREE_SKIES_WS_GRACE_SECONDS"))
	if raw == "" {
		return wsGraceDefault
	}
	seconds, err := strconv.Atoi(raw)
	if err != nil {
		log.Printf("[WS] invalid THREE_SKIES_WS_GRACE_SECONDS=%q, using %s", raw, wsGraceDefault)
		return wsGraceDefault
	}
	if seconds <= 0 {
		return 0
	}
	if seconds > 600 {
		seconds = 600
	}
	return time.Duration(seconds) * time.Second
}

// graceLabel renders the window for the log line: "60s" for whole seconds.
func graceLabel(window time.Duration) string {
	if window >= time.Second && window%time.Second == 0 {
		return fmt.Sprintf("%ds", int(window/time.Second))
	}
	return window.String()
}

// configuredHostSilence reads the host-silence window. The zero value or a
// negative number disables the watchdog (the host role then only moves on a
// real disconnect); THREE_SKIES_WS_HOST_SILENCE_SECONDS shortens it for tests.
func configuredHostSilence() time.Duration {
	raw := strings.TrimSpace(os.Getenv("THREE_SKIES_WS_HOST_SILENCE_SECONDS"))
	if raw == "" {
		return wsHostSilenceDefault
	}
	seconds, err := strconv.Atoi(raw)
	if err != nil {
		log.Printf("[WS] invalid THREE_SKIES_WS_HOST_SILENCE_SECONDS=%q, using %s", raw, wsHostSilenceDefault)
		return wsHostSilenceDefault
	}
	if seconds <= 0 {
		return 0
	}
	if seconds > 600 {
		seconds = 600
	}
	return time.Duration(seconds) * time.Second
}

// roomIDSeed makes room ids unique across process restarts. Matches in the
// database are keyed by room_id; a counter that restarts at 1 would let
// /match_reward claim an unrelated old match row. Microsecond time shifted by
// 2 bits stays below JavaScript's 2^53 exact-integer limit (~7.2e15 in 2026)
// and still leaves four ids per microsecond.
func roomIDSeed(now time.Time) int64 {
	const jsSafeMask = int64(1)<<53 - 1
	seed := (now.UnixMicro() << 2) & jsSafeMask
	if seed <= 0 {
		return 1
	}
	return seed
}

func (h *wsHub) liveMatchCount() int {
	h.mu.Lock()
	defer h.mu.Unlock()
	count := 0
	for _, room := range h.rooms {
		if room != nil && room.state == "live" {
			count++
		}
	}
	return count
}

func (h *wsHub) connectedClientCount() int {
	h.mu.Lock()
	defer h.mu.Unlock()
	return len(h.clients)
}

// finishLiveMatches ends every live room with the current score and saves the
// result before the container goes down. A deploy used to cut a match and the
// player saw "МАТЧ ПРЕРВАН"; this turns a controlled restart into a normal
// result.
func (h *wsHub) finishLiveMatches(reason string) {
	type finishedRoom struct {
		roomID  int64
		players []matchResultPlayer
		score0  int
		score1  int
		winner  int
	}
	results := make([]finishedRoom, 0, 4)
	h.mu.Lock()
	for _, room := range h.rooms {
		if room == nil || room.state != "live" {
			continue
		}
		score0, score1 := room.score[0], room.score[1]
		winner := 0
		if score1 > score0 {
			winner = 1
		} else if score0 == score1 {
			winner = int(time.Now().UnixNano() % 2)
		}
		players := h.finishMatchLocked(room)
		results = append(results, finishedRoom{
			roomID: room.id, players: players, score0: score0, score1: score1, winner: winner,
		})
	}
	h.mu.Unlock()
	for _, result := range results {
		h.saveMatch(result.roomID, result.players, result.winner)
		h.broadcastRoom(result.roomID, 0, wsOutgoing{
			Type:        "match_score",
			RoomID:      result.roomID,
			Score0:      result.score0,
			Score1:      result.score1,
			SuddenDeath: false,
		})
		h.broadcastRoomCritical(result.roomID, 0, wsOutgoing{
			Type:        "match_finished",
			RoomID:      result.roomID,
			WinningTeam: result.winner,
			Score0:      result.score0,
			Score1:      result.score1,
			Reason:      reason,
		})
		log.Printf("match finished on shutdown room=%d score=%d:%d winner=%d", result.roomID, result.score0, result.score1, result.winner)
	}
}

func (h *wsHub) handleWebSocket(w http.ResponseWriter, r *http.Request) {
	conn, err := wsUpgrader.Upgrade(w, r, nil)
	if err != nil {
		log.Printf("websocket upgrade: %v", err)
		return
	}
	_ = conn.SetReadDeadline(time.Time{})
	_ = conn.SetWriteDeadline(time.Time{})

	client := &wsClient{
		conn:        conn,
		hub:         h,
		send:        make(chan []byte, wsSendBuffer),
		done:        make(chan struct{}),
		alive:       true,
		lastAttacks: make(map[string]time.Time),
	}
	h.mu.Lock()
	h.nextClientID++
	client.id = h.nextClientID
	h.clients[client.id] = client
	h.mu.Unlock()

	client.sendJSON(wsOutgoing{
		Type:              "welcome",
		ID:                client.id,
		Protocol:          5,
		CoinSync:          true,
		AttackCooldownsMS: autoCooldownsMS(),
	})
	log.Printf("ws client %d connected", client.id)

	go client.writePump()
	client.readPump()
}

// removeClient handles a closed socket. In a live match the player is not
// removed right away: his slot is parked in room.ghosts for hub.grace seconds
// (see startGraceLocked) so a suspended tab can come back to the same match.
func (h *wsHub) removeClient(client *wsClient) {
	h.mu.Lock()
	delete(h.clients, client.id)
	keepSlot, hostChanged, shellReset, graceRoster, roomID := h.startGraceLocked(client)
	h.mu.Unlock()
	if keepSlot {
		if hostChanged != nil {
			h.broadcastRoom(roomID, 0, *hostChanged)
		}
		if shellReset != nil {
			h.broadcastRoom(roomID, 0, *shellReset)
		}
		if graceRoster != nil {
			h.broadcastRoom(roomID, 0, *graceRoster)
		}
		client.close()
		return
	}
	h.detachClient(client)
	client.close()
}

// detachResult is what detachClientLocked prepared while it held the hub lock:
// the room clients the packets belong to, the packets themselves and, for a
// loading room whose remaining humans are all ready, the match_begin that
// starts the fight. The caller sends it after unlocking, so no broadcast runs
// under the lock.
type detachResult struct {
	roomID  int64
	targets []*wsClient
	packets []wsOutgoing
	// lobbyState is the rebalanced waiting lobby. It is kept apart from
	// packets because a join that seats the new socket in this same lobby
	// sends the fresh roster itself: the intermediate one would only make the
	// returning account disappear for a frame.
	lobbyState   *wsOutgoing
	begin        *wsOutgoing
	beginClients []*wsClient
}

// broadcast delivers the packets a detach produced. It must run after the hub
// lock is released. The targets were captured under that lock, so a socket
// seated in the same waiting room by a later join never receives a roster that
// was built without it.
func (result detachResult) broadcast(h *wsHub) {
	for _, packet := range result.packets {
		h.sendToClients(result.targets, packet)
	}
	if result.lobbyState != nil {
		h.sendToClients(result.targets, *result.lobbyState)
	}
	if result.begin != nil {
		h.sendToClients(result.beginClients, *result.begin)
	}
}

// detachClient is the ordinary leave path: the slot is emptied, a live match
// gets a bot in its place, the shard is dropped, the host role moves and a room
// without humans is closed. It runs on a normal disconnect and, unchanged, when
// the grace window expires; the room messages go out after the lock is
// released.
func (h *wsHub) detachClient(client *wsClient) {
	h.mu.Lock()
	result := h.detachClientLocked(client)
	h.mu.Unlock()
	result.broadcast(h)
}

// detachClientLocked is detachClient with the hub lock already held. It only
// mutates the room and prepares the packets: the caller owns the unlock and the
// broadcast. joinMatchmaking uses it to evict a waiting/loading occupant for
// the same account without a gap between the one-account check and the
// eviction.
func (h *wsHub) detachClientLocked(client *wsClient) detachResult {
	var result detachResult
	var roomID int64
	var hostChanged *wsOutgoing
	var botRoster *wsOutgoing
	var migrationRoster *wsOutgoing
	var lobbyState *wsOutgoing
	var crystalState *wsOutgoing
	var shellReset *wsOutgoing
	var beginMessage wsOutgoing
	var beginClients []*wsClient
	begun := false
	delete(h.clients, client.id)
	room := h.rooms[client.roomID]
	if room != nil {
		// A late human owns no slot: the bot keeps playing his place. Only the
		// human count drops, so the room still knows it lost a connected player.
		if client.latePending {
			delete(room.late, client.id)
			client.latePending = false
			client.lateSlot = 0
			room.humanCount--
		}
		slot := roomSlotOf(room, client)
		// A window that ran out leaves the frozen entry behind for this call
		// only: roomSlotOf needs it, the room does not.
		if room.ghosts != nil && room.ghosts[client.playerID] == client {
			delete(room.ghosts, client.playerID)
		}
		if slot >= 0 {
			if room.bots[slot] == nil && (room.state == "live" || room.state == "loading") {
				// A live match gets the usual replacement; a loading room has
				// already committed to six combatants, so a departure there
				// must leave a bot too instead of an empty roster row.
				room.bots[slot] = botFromClient(room.id, client, slot)
				if room.state == "live" {
					botRoster = &wsOutgoing{Type: "bot_roster", RoomID: room.id, Bots: botSnapshotsLocked(room)}
				}
			}
			room.players[slot] = nil
			room.humanCount--
		}
		if room.state == "loading" && room.ready != nil {
			delete(room.ready, client.id)
		}
		if room.state == "live" {
			if crystal := h.dropCrystalForLocked(room, client.id, client.x, client.z, "disconnect"); crystal != nil {
				crystalState = &wsOutgoing{Type: "crystal_state", RoomID: room.id, Crystal: crystal}
			}
		}
		if room.state == "waiting" && room.hostStart && room.hostID == client.id && room.humanCount > 0 {
			// A test room exists for its host's button. Without the host it
			// can never start, so the guests fall back to ordinary matchmaking
			// instead of waiting on a dead room.
			h.closeTestRoomLocked(room, "host_left")
		}
		hostChanged, shellReset, migrationRoster = hostMigrationLocked(room, client)
		if room.humanCount <= 0 {
			if room.fillTimer != nil {
				room.fillTimer.Stop()
			}
			if room.finishTimer != nil {
				room.finishTimer.Stop()
			}
			if room.loadingTimer != nil {
				room.loadingTimer.Stop()
			}
			// An empty room is gone, so an open flag on it must not linger
			// and send the next code-less joins nowhere.
			h.closeOpenRoomLocked(room, "empty")
			if h.openRoomID == room.id {
				h.openRoomID = 0
			}
			delete(h.rooms, room.id)
		} else {
			roomID = room.id
			if room.state == "waiting" {
				// Keep the lobby balanced after a leave: the search screen
				// shows the real teams, and the next join/start assumes the
				// same layout.
				balanceHumansLocked(room)
				lobbyState = &wsOutgoing{
					Type:         "lobby_state",
					RoomID:       room.id,
					StartsInMS:   maxInt64(0, time.Until(room.startsAt).Milliseconds()),
					MatchPlayers: lobbyPlayersLocked(room),
					TestRoom:     room.code != "",
					OpenRoom:     room.open,
					RoomCode:     room.code,
				}
			}
			if room.state == "loading" && room.humanCount > 0 && len(room.ready) >= room.humanCount {
				// The departure removed the last missing ready: do not keep
				// the remaining players waiting for the loading timeout.
				var beginHost *wsOutgoing
				beginMessage, beginClients, beginHost = h.beginRoomLocked(room)
				begun = true
				if beginHost != nil {
					hostChanged = beginHost
				}
			}
		}
	}
	// The socket owns no seat any more: a later readPump exit (removeClient)
	// must not detach it a second time, and its in-flight packets must not
	// reach the room the account left.
	client.roomID = 0
	client.joined = false
	if roomID != 0 {
		result.roomID = roomID
		// The departing socket is already out of players[]: every packet below
		// goes to the humans that remain.
		result.targets = roomClientsLocked(room, 0)
		result.packets = append(result.packets, wsOutgoing{Type: "player_left", ID: client.id})
		if hostChanged != nil {
			result.packets = append(result.packets, *hostChanged)
		}
		if shellReset != nil {
			result.packets = append(result.packets, *shellReset)
		}
		if botRoster != nil {
			result.packets = append(result.packets, *botRoster)
		} else if migrationRoster != nil {
			// The host role moved: the canonical bot set goes out with it, so the
			// promoted client adopts exactly these ids/slots and every guest
			// renders the same bodies instead of waiting for the next 12 Hz
			// snapshot to guess them.
			result.packets = append(result.packets, *migrationRoster)
		}
		if crystalState != nil {
			result.packets = append(result.packets, *crystalState)
		}
	}
	if lobbyState != nil {
		result.lobbyState = lobbyState
	}
	if begun {
		result.begin = &beginMessage
		result.beginClients = beginClients
	}
	return result
}

// hostMigrationLocked moves the host role off client when it owned it. It
// returns the packets the room needs to follow the change: host_changed, the
// shell reset and the canonical bot roster, so the promoted client adopts the
// existing bots by id/slot instead of inventing a second set. The departing
// client itself is never a candidate: the ordinary callers already removed
// it from players[], and the silent-host watchdog passes one that is still
// sitting in his slot.
func hostMigrationLocked(room *wsRoom, client *wsClient) (*wsOutgoing, *wsOutgoing, *wsOutgoing) {
	if room.hostID != client.id {
		return nil, nil, nil
	}
	room.hostID = 0
	for index := 0; index < roomSlots; index++ {
		if other := room.players[index]; other != nil && other.id != client.id {
			room.hostID = other.id
			break
		}
	}
	return hostPacketsLocked(room)
}

// hostPacketsLocked builds the host_changed packet for the room's new host
// and resets the live shell. A new host starts its local shell_spawn_id from
// 0/1, so the server counter is reset on every host change, even when the
// old shell is already dead; otherwise the new host's first spawn is treated
// as a stale packet and the shell never appears. The guest copy of the shell
// cannot simulate strikes either, so it is killed to force a fresh local
// spawn instead of the old remote one standing idle for two minutes.
//
// The bot roster rides along: bot ids are stable per slot (-(slot+1)), and the
// roster is what makes every client agree on the exact set after the role
// moved. A promoted host that already shows the bots adopts them; it never
// spawns a second copy.
func hostPacketsLocked(room *wsRoom) (*wsOutgoing, *wsOutgoing, *wsOutgoing) {
	if room.hostID == 0 {
		return nil, nil, nil
	}
	hostChanged := &wsOutgoing{Type: "host_changed", RoomID: room.id, ID: room.hostID, HostID: room.hostID}
	room.shellSpawnID = 0
	var shellReset *wsOutgoing
	if room.state == "live" && room.shell != nil && room.shell.Alive {
		room.shell.Alive = false
		room.shell.HP = 0
		room.shellDiedAt = time.Now()
		s := *room.shell
		shellReset = &wsOutgoing{Type: "shell_state", RoomID: room.id, Shell: &s}
	}
	var roster *wsOutgoing
	if room.state == "live" {
		roster = &wsOutgoing{Type: "bot_roster", RoomID: room.id, Bots: botSnapshotsLocked(room)}
	}
	return hostChanged, shellReset, roster
}

// migrateSilentHostLocked hands the host role of a live room to the other
// player with the freshest traffic. The silent host keeps his slot and his
// socket: he only stops being the simulation authority, so a hung tab can
// no longer freeze the bots for everyone else. Returns nil when no other
// player is active either — handing the simulation to a second hung client
// would just move the freeze somewhere else, so the role stays put and the
// next packet retries.
func migrateSilentHostLocked(room *wsRoom, host *wsClient, now time.Time, window time.Duration) (*wsOutgoing, *wsOutgoing, *wsOutgoing) {
	if room.hostID != host.id {
		return nil, nil, nil
	}
	best := -1
	var bestSeen time.Time
	for slot := 0; slot < roomSlots; slot++ {
		other := room.players[slot]
		if other == nil || other.id == host.id || other.lastSeen.IsZero() {
			continue
		}
		if now.Sub(other.lastSeen) >= window {
			continue
		}
		if best < 0 || other.lastSeen.After(bestSeen) {
			best, bestSeen = slot, other.lastSeen
		}
	}
	if best < 0 {
		return nil, nil, nil
	}
	room.hostID = room.players[best].id
	return hostPacketsLocked(room)
}

// noteActivity records one application-level packet from a joined client and
// repairs a live room whose host has gone silent while still connected. A
// hung or backgrounded tab is invisible to the socket layer: the browser
// answers websocket pings in its own network process, the read deadline
// keeps extending, and the only thing that stops is the traffic — including
// the host's bot_states, which froze the bots for every other player while
// the match went on (the production report). Only packets prove a client is
// alive, so after hostSilence the host role moves to the player with the
// freshest traffic. The same visit emits the periodic "[WS] bots tick"
// heartbeat, so a frozen room is visible in the log as repeated moved=0.
func (h *wsHub) noteActivity(client *wsClient) {
	if !client.joined || client.roomID == 0 {
		return
	}
	h.mu.Lock()
	room := h.rooms[client.roomID]
	if room == nil || room.state != "live" {
		h.mu.Unlock()
		return
	}
	now := time.Now()
	client.lastSeen = now
	var hostChanged *wsOutgoing
	var shellReset *wsOutgoing
	var migrationRoster *wsOutgoing
	if h.hostSilence > 0 && room.hostID != 0 && room.hostID != client.id {
		if host := findRoomPlayerLocked(room, room.hostID); host != nil &&
			!host.lastSeen.IsZero() && now.Sub(host.lastSeen) >= h.hostSilence {
			hostChanged, shellReset, migrationRoster = migrateSilentHostLocked(room, host, now, h.hostSilence)
			if hostChanged != nil {
				log.Printf("[WS] host %d silent for %s: host role moved room=%d new_host=%d",
					host.id, graceLabel(h.hostSilence), room.id, hostChanged.ID)
			}
		}
	}
	h.logBotTickLocked(room, now)
	roomID := room.id
	h.mu.Unlock()
	if hostChanged != nil {
		h.broadcastRoom(roomID, 0, *hostChanged)
	}
	if shellReset != nil {
		h.broadcastRoom(roomID, 0, *shellReset)
	}
	if migrationRoster != nil {
		// Canonical bot set for the new host and every guest: ids are per slot,
		// so the promoted client adopts the running bots instead of spawning a
		// second copy of each.
		h.broadcastRoom(roomID, 0, *migrationRoster)
	}
}

// logBotTickLocked emits the periodic debug heartbeat of a live room:
// "[WS] bots tick room=R bots=N moved=M" once per wsBotTickLogPeriod, where
// M is the number of bots that moved since the previous line. A host that
// hangs keeps printing moved=0 — exactly the signature the "match runs,
// bots frozen" report needed — and climbs again once the silence watchdog
// has moved the role to an active player.
func (h *wsHub) logBotTickLocked(room *wsRoom, now time.Time) {
	if now.Sub(room.lastBotTickLog) < wsBotTickLogPeriod {
		return
	}
	bots, moved := 0, 0
	for slot := 0; slot < roomSlots; slot++ {
		if bot := room.bots[slot]; bot != nil {
			bots++
			if bot.movedSinceLog {
				moved++
				bot.movedSinceLog = false
			}
		}
	}
	room.lastBotTickLog = now
	log.Printf("[WS] bots tick room=%d bots=%d moved=%d", room.id, bots, moved)
}

// startGraceLocked freezes a disconnected player in his live room instead of
// removing him. The slot stays taken (no bot, humanCount untouched) and the
// whole player state stays on the client struct, so a reconnect with the same
// player_id and session token restores the match. Returns true when the slot is
// being kept: the caller must then only close the socket. The host packets have
// to be broadcast by the caller, outside the lock.
func (h *wsHub) startGraceLocked(client *wsClient) (bool, *wsOutgoing, *wsOutgoing, *wsOutgoing, int64) {
	if h.grace <= 0 || !client.joined || client.playerID <= 0 || client.roomID == 0 {
		return false, nil, nil, nil, 0
	}
	room := h.rooms[client.roomID]
	if room == nil || room.state != "live" {
		return false, nil, nil, nil, 0
	}
	slot := roomSlotOf(room, client)
	if slot < 0 {
		return false, nil, nil, nil, 0
	}
	if room.ghosts == nil {
		room.ghosts = make(map[int64]*wsClient)
	}
	if previous := room.ghosts[client.playerID]; previous != nil && previous.graceTimer != nil {
		previous.graceTimer.Stop()
	}
	client.disconnectedAt = time.Now()
	client.graceSlot = slot
	room.ghosts[client.playerID] = client
	// humanCount is deliberately not decremented: the room must not be closed
	// and the slot must not turn into a bot while the window is running.
	room.players[slot] = nil
	// The guest still has to simulate the bots and the shell: if the player who
	// dropped was the host, the role moves now (and stays moved after a resume).
	hostChanged, shellReset, migrationRoster := hostMigrationLocked(room, client)
	roomID := room.id
	playerID := client.playerID
	client.graceTimer = time.AfterFunc(h.grace, func() { h.expireGrace(roomID, playerID) })
	log.Printf("[WS] disconnected player=%d grace=%s", playerID, graceLabel(h.grace))
	return true, hostChanged, shellReset, migrationRoster, roomID
}

// expireGrace ends a grace window: from here the disconnect is handled exactly
// like an ordinary leave, bot replacement included.
func (h *wsHub) expireGrace(roomID int64, playerID int64) {
	h.mu.Lock()
	room := h.rooms[roomID]
	if room == nil {
		h.mu.Unlock()
		return
	}
	ghost := room.ghosts[playerID]
	if ghost == nil || ghost.graceExpired {
		h.mu.Unlock()
		return
	}
	// Claim the slot under the lock: a resume that arrives now must not also
	// take it.
	ghost.graceExpired = true
	h.mu.Unlock()

	log.Printf("[WS] slot expired player=%d", playerID)
	h.detachClient(ghost)
	ghost.close()
}

// releaseGhostForPlayer ends a kept slot early when the same account asks for a
// new match without resuming. Leaving the battle (results screen, back to the
// lobby) closes the socket exactly like an abrupt drop, so the account stayed
// attached to its old live room for the whole grace window: the next join was
// either pulled back into that finished fight or rejected with already_in_match
// and the client hung on "Подключаемся к серверу…". The slot is released the
// same way the grace timer would: a bot replaces the player, the match goes on.
func (h *wsHub) releaseGhostForPlayer(playerID int64) {
	if playerID <= 0 {
		return
	}
	h.mu.Lock()
	var ghost *wsClient
	for _, room := range h.rooms {
		if room == nil || room.state != "live" {
			continue
		}
		found := room.ghosts[playerID]
		if found == nil || found.graceExpired {
			continue
		}
		found.graceExpired = true
		if found.graceTimer != nil {
			found.graceTimer.Stop()
		}
		ghost = found
		break
	}
	h.mu.Unlock()
	if ghost == nil {
		return
	}
	log.Printf("[WS] kept slot released for a new join player=%d", playerID)
	h.detachClient(ghost)
	ghost.close()
}

// botNickname is the single server-side name for every bot. The suffix depends
// only on the room and the slot, so one bot keeps exactly one name for the whole
// match: match_start, bot_roster, the kill feed and the results all read it from
// the same field. The client used to replace server names that began with
// "Игрок" with its own random callsign, so the host and every guest saw a
// different bot name in the kill feed; a "БОТ %04d" name is used verbatim.
func botNickname(roomID int64, slot int) string {
	suffix := (roomID*37 + int64(slot)*211) % 9000
	if suffix < 0 {
		suffix = -suffix
	}
	return fmt.Sprintf("БОТ %04d", 1000+suffix)
}

// botFromClient turns a disconnected player's slot into a bot. A real nickname
// is kept (the ally keeps its identity), but a generated "Игрок N" placeholder
// is never carried into the bot world: bots always use botNickname, so the
// client cannot swap the name for a callsign of its own.
func botFromClient(roomID int64, client *wsClient, slot int) *wsBot {
	class := clampClass(client.class)
	maxHP := client.maxHP
	if maxHP <= 0 {
		maxHP = classBaseHP[class]
	}
	hp := client.hp
	if hp < 0 {
		hp = 0
	}
	if hp > maxHP {
		hp = maxHP
	}
	alive := client.alive
	if !alive {
		hp = 0
	}
	if alive && hp <= 0 {
		hp = maxHP
	}
	damage := client.attackDamage
	if damage <= 0 {
		damage = classBaseDamage[class]
	}
	x, y, z, rotation := client.x, client.y, client.z, client.rotation
	if !client.hasState {
		x = float64((slot%3)-1) * 2.0
		y = 0.76
		z = 27.5
		rotation = 0.0
		if slot/3 == 1 {
			z = -27.5
			rotation = math.Pi
		}
	}
	if y <= 0 {
		y = 0.76
	}
	name := strings.TrimSpace(client.name)
	if name == "" || strings.HasPrefix(name, "Игрок ") {
		name = botNickname(roomID, slot)
	}
	var deadSince time.Time
	if !alive {
		deadSince = time.Now()
	}
	return &wsBot{
		id:           -int64(slot + 1),
		name:         name,
		class:        class,
		team:         slot / 3,
		x:            x,
		y:            y,
		z:            z,
		rotation:     rotation,
		maxHP:        maxHP,
		baseMaxHP:    maxHP,
		hp:           hp,
		attackDamage: damage,
		alive:        alive,
		deadSince:    deadSince,
		hasState:     true,
		lastAttacks:  make(map[string]time.Time),
		lastSeen:     time.Now(),
		lastMoved:    time.Now(),
	}
}

func (h *wsHub) playerNovice(playerID int64) (bool, int) {
	if h.db == nil || playerID <= 0 {
		return false, 0
	}
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	var novice bool
	var matchesPlayed int
	err := h.db.QueryRowContext(ctx,
		`SELECT COALESCE(novice, FALSE), COALESCE(matches_played, 0) FROM players WHERE id = $1`,
		playerID,
	).Scan(&novice, &matchesPlayed)
	if err != nil {
		// A database hiccup must not block matchmaking; the normal pool is
		// the safe fallback for a profile we cannot read.
		return false, 0
	}
	return novice, matchesPlayed
}

// playerMatchAccess is the moderation state a join needs: whether the account
// is banned, and whether its nickname must be replaced with a safe one.
type playerMatchAccess struct {
	Nickname  string
	Hidden    bool
	Banned    bool
	BanReason string
}

// playerMatchAccess reads the ban and hidden-nickname flags once per join.
// A database error is treated as "no moderation flags": a hiccup must not lock
// every player out, and the ban is re-checked on the next profile/session.
func (h *wsHub) playerMatchAccess(playerID int64) playerMatchAccess {
	if h.db == nil || playerID <= 0 {
		return playerMatchAccess{}
	}
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	var access playerMatchAccess
	if err := h.db.QueryRowContext(ctx,
		`SELECT COALESCE(nickname, ''), COALESCE(nickname_hidden, FALSE),
		        COALESCE(banned, FALSE), COALESCE(ban_reason, '')
		 FROM players WHERE id = $1`, playerID,
	).Scan(&access.Nickname, &access.Hidden, &access.Banned, &access.BanReason); err != nil {
		return playerMatchAccess{}
	}
	return access
}

// visibleJoinName picks the name that goes into lobby_state and match_start.
// A hidden nickname is replaced even if the client sends the original, and a
// readable server profile overrides a client-supplied name.
func visibleJoinName(requested string, access playerMatchAccess, clientID int64) string {
	name := strings.TrimSpace(requested)
	if access.Hidden {
		name = hiddenNickname
	} else if strings.TrimSpace(access.Nickname) != "" {
		name = strings.TrimSpace(access.Nickname)
	}
	if name == "" {
		name = fmt.Sprintf("Игрок %d", clientID)
	}
	runes := []rune(name)
	if len(runes) > 32 {
		name = string(runes[:32])
	}
	return name
}

// sessionAllowed verifies the account token before a join. The second return
// value is the database error, not a credentials error: the caller may only
// use it for the narrow resume exception of a slot the account already owns.
// A database failure is fail-closed: an unverifiable truthy player_id is not a
// session, so a hijacked or forged id cannot enter a match while the database
// is down.
func (h *wsHub) sessionAllowed(playerID int64, token string) (bool, error) {
	if playerID <= 0 {
		// A guest (player_id 0) never joins an online match: guests may only
		// play the offline tutorial. Without a profile there is nothing to
		// authenticate, so this is a hard rejection rather than a token check.
		return false, nil
	}
	if h.db == nil {
		// Server-only/test mode: there is no database to verify tokens against,
		// so a positive profile id is the strongest check available.
		return true, nil
	}
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	var stored string
	err := h.db.QueryRowContext(ctx, `SELECT COALESCE(session_token, '') FROM players WHERE id = $1`, playerID).Scan(&stored)
	if errors.Is(err, sql.ErrNoRows) {
		return false, nil
	}
	if err != nil {
		// Fail-closed. The old fail-open branch let any player_id in with any
		// token during a database hiccup, which is exactly the window an
		// attacker waits for. The only exception is a resume into a slot this
		// account already owned while the database was healthy; it is decided
		// by the caller with resumeSlotMatchesToken.
		return false, err
	}
	if stored == "" {
		// No legacy bypass: an account without a token cannot join a match.
		// Such profiles are restored manually, after which they have a token.
		return false, nil
	}
	return strings.TrimSpace(token) == stored, nil
}

// resumeSlotMatchesToken is the narrow door through a failed session check: it
// reports whether this player still owns a grace slot in a live match and the
// presented token is the one that slot joined with. The slot was verified
// against the database when it was created, so a matching token hash proves the
// reconnecting client is the same account. No slot means no entry.
func (h *wsHub) resumeSlotMatchesToken(playerID int64, roomID int64, token string) bool {
	if playerID <= 0 {
		return false
	}
	hash := sha256.Sum256([]byte(strings.TrimSpace(token)))
	h.mu.Lock()
	defer h.mu.Unlock()
	for _, room := range h.rooms {
		if room == nil || room.state != "live" {
			continue
		}
		if roomID != 0 && roomID != room.id {
			continue
		}
		ghost := room.ghosts[playerID]
		if ghost == nil || ghost.graceExpired || !ghost.tokenSet {
			continue
		}
		if subtle.ConstantTimeCompare(hash[:], ghost.tokenHash[:]) == 1 {
			return true
		}
	}
	return false
}

// playerSlotLocked finds the slot an account already occupies, either as a
// connected player or as a grace ghost. The hub keeps one account per slot
// everywhere, so a second socket can never seat the same person twice (which
// used to put one account on both teams in the same room).
func (h *wsHub) playerSlotLocked(playerID int64) (*wsRoom, *wsClient, int) {
	if playerID <= 0 {
		return nil, nil, -1
	}
	for _, room := range h.rooms {
		if room == nil {
			continue
		}
		for slot := 0; slot < roomSlots; slot++ {
			if player := room.players[slot]; player != nil && player.playerID == playerID {
				return room, player, slot
			}
		}
		// A late human owns no player slot (a bot plays it), but he is still
		// connected in this room: a second socket must not seat the account
		// again. A resume takes this same late slot over in joinMatchmaking;
		// an ordinary Play releases it instead.
		for _, late := range room.late {
			if late != nil && late.playerID == playerID {
				return room, late, late.lateSlot
			}
		}
		if ghost := room.ghosts[playerID]; ghost != nil && !ghost.graceExpired {
			return room, ghost, ghost.graceSlot
		}
	}
	return nil, nil, -1
}

// takeoverPlayerSlotLocked parks a still-connected player in the ghost table
// so the caller can resume the same account from a new socket immediately. A
// phone that wakes from sleep reconnects before the server notices the old
// socket is dead (the read deadline is 60 s while the client gives up after 8 s
// of silence); without the takeover the resume finds no ghost and the
// one-account-one-slot rule would reject the legitimate return.
//
// The old socket is cut out of the room under the same lock: its id stops
// being a slot owner and its later readPump exit cannot touch the match the
// new socket now owns. Returns the host/shell broadcasts the caller must send.
func (h *wsHub) takeoverPlayerSlotLocked(client *wsClient) (hostChanged, shellReset, migrationRoster *wsOutgoing, roomID int64, ok bool) {
	if client == nil || client.playerID <= 0 {
		return nil, nil, nil, 0, false
	}
	room := h.rooms[client.roomID]
	if room == nil || room.state != "live" {
		return nil, nil, nil, 0, false
	}
	slot := roomSlotOf(room, client)
	if slot < 0 {
		return nil, nil, nil, 0, false
	}
	if room.ghosts == nil {
		room.ghosts = make(map[int64]*wsClient)
	}
	if previous := room.ghosts[client.playerID]; previous != nil && previous.graceTimer != nil {
		previous.graceTimer.Stop()
	}
	client.disconnectedAt = time.Now()
	client.graceSlot = slot
	client.graceExpired = false
	room.ghosts[client.playerID] = client
	room.players[slot] = nil
	hostChanged, shellReset, migrationRoster = hostMigrationLocked(room, client)
	client.roomID = 0
	client.joined = false
	delete(h.clients, client.id)
	return hostChanged, shellReset, migrationRoster, room.id, true
}

func (h *wsHub) joinMatchmaking(client *wsClient, message wsIncoming) {
	class := resolveClass(message)
	if class < 0 {
		return
	}
	allowed, sessionErr := h.sessionAllowed(message.PlayerID, message.Token)
	resumeOnly := false
	if !allowed {
		if sessionErr != nil && message.Resume && h.resumeSlotMatchesToken(message.PlayerID, message.RoomID, message.Token) {
			// The account already owns a verified slot in this match and
			// presents the token it joined with; a resume is the only thing it
			// may do while the database is unreachable. It gets no new slot.
			log.Printf("[WS] session db error player=%d room=%d: resume into the account's kept slot", message.PlayerID, message.RoomID)
			resumeOnly = true
		} else {
			if sessionErr != nil {
				log.Printf("[WS] join rejected player=%d: session check failed: %v", message.PlayerID, sessionErr)
			}
			client.sendJSON(wsOutgoing{Type: "error", Error: "invalid_session"})
			return
		}
	}
	// The token was verified (or the process has no database); remember its
	// hash so a resume during a later database outage can still prove it is
	// this account.
	client.tokenHash = sha256.Sum256([]byte(strings.TrimSpace(message.Token)))
	client.tokenSet = true
	var access playerMatchAccess
	var novice bool
	var matchesPlayed int
	if !resumeOnly {
		access = h.playerMatchAccess(message.PlayerID)
		if access.Banned {
			// A banned account never enters a room. The distinct code and reason
			// let the client show the ban screen instead of retrying.
			client.sendJSON(wsOutgoing{
				Type:   "error",
				Error:  accountBannedError,
				Reason: access.BanReason,
			})
			return
		}
		novice, matchesPlayed = h.playerNovice(message.PlayerID)
	}
	// On the resume-only path the two queries above would only add their 2-3 s
	// timeouts to a client whose resume deadline is 8 s. The ghost already
	// carries the name, class, novice flag and match counters the resume needs,
	// and resumeDisconnectedPlayer copies them over.
	name := visibleJoinName(message.Name, access, client.id)
	// The launch URL's ?room= key pins the player to a test room. The key is
	// only real when TEST_ROOM_CODES lists it: without that env the whole
	// feature is off and the launch URL changes nothing.
	requestedRoom := strings.TrimSpace(message.Room)
	roomCode, roomCodeValid := normalizePrivateRoomCode(requestedRoom)
	if !roomCodeValid {
		roomCode = ""
	}
	if requestedRoom != "" && !h.testRoomCodeEnabled(roomCode) {
		log.Printf("[WS] test room disabled code=%s (env)", safeRoomCodeForLog(requestedRoom))
		roomCode = ""
	}
	// open=1 only makes sense with an allowed room code: a public queue room
	// must never swallow strangers who did not ask for it.
	openRoom := message.Open && roomCode != ""

	// A player whose slot is still kept after a dropped socket comes back into
	// his own match instead of the matchmaking queue. player_id and the session
	// token were verified above, so another account can never claim the slot.
	if h.resumeDisconnectedPlayer(client, message) {
		return
	}
	if resumeOnly {
		// The slot vanished between the token check and the resume (the grace
		// timer won). Without a database there is no way to verify a new join,
		// so fail closed instead of seating an unverified account.
		client.sendJSON(wsOutgoing{Type: "error", Error: "invalid_session"})
		return
	}
	if !message.Resume {
		// A normal join means this account is looking for a new match. A slot
		// kept from the previous battle must not hold it for the whole grace
		// window (and must not receive the player back): release it now, exactly
		// like a voluntary leave, and let the join below take the ordinary path.
		h.releaseGhostForPlayer(message.PlayerID)
	}

	h.mu.Lock()
	if client.roomID != 0 {
		h.mu.Unlock()
		return
	}
	// One account owns one slot in the whole hub. A second socket for a player
	// who is already seated is never given another slot: that is how one
	// account used to play both teams in the same room. The newest verified
	// socket wins ("last login wins"): the account switched device, or the
	// browser abandoned a socket the server has not noticed yet (mobile link
	// wake-up).
	//
	// A live match is taken over in place: the old socket is cut out of the
	// room, parked as its ghost and told why; the new one resumes the exact
	// same slot and match. An explicit resume also covers a live-room late
	// entry (the client never finished loading, so a bot owns its slot): the
	// new socket takes that bot over exactly like a normal late join. An
	// ordinary Play (no resume) must never be pulled back into the running
	// fight: there the old late entry is released, its bot keeps playing for
	// the humans that stayed, and the join starts a fresh search below.
	// A waiting or loading room has no fight to continue, so the old occupant
	// is removed there instead (bot in a loading slot, a rebalanced lobby and
	// roster when humans remain) and this socket goes on with the ordinary
	// matchmaking path below. The old client gets session_taken_over and its
	// socket is closed; the duplicate never sees already_in_match for that
	// room. Only a live player takeover that names a different room stays
	// rejected: that is not this account's match either.
	var detach detachResult
	var takenOver *wsClient
	var takenOverRoomID int64
	var takenOverState string
	var lateReleased bool
	if room, occupant, slot := h.playerSlotLocked(message.PlayerID); occupant != nil && occupant != client {
		if room.state == "live" {
			// The occupant is not in players[]: a bot has been playing his slot
			// since match_begin. Only a resume may take that bot over.
			if _, isLate := room.late[occupant.id]; isLate {
				if !message.Resume {
					// Ordinary Play after leaving the match: release the late
					// entry, keep its bot for the humans that stayed, and let
					// the matchmaking below start a fresh search. The detach
					// also closes and stops the room when nobody is left.
					detach = h.detachClientLocked(occupant)
					takenOver = occupant
					takenOverRoomID = room.id
					takenOverState = room.state
					lateReleased = true
				} else {
					lateSlot := occupant.lateSlot
					if lateSlot < 0 || lateSlot >= roomSlots || room.players[lateSlot] != nil || room.bots[lateSlot] == nil {
						h.mu.Unlock()
						client.sendJSON(wsOutgoing{Type: "error", Error: alreadyInMatchError})
						return
					}
					client.playerID = message.PlayerID
					client.novice = novice
					client.matchesPlayed = matchesPlayed
					client.name = name
					client.class = class
					client.skinID = sanitizeBotSkinID(message.SkinID)
					client.darkSkinID = sanitizeBotSkinID(message.DarkSkinID)
					client.weaponID = sanitizeCosmeticGearID(message.WeaponID)
					client.shieldID = sanitizeCosmeticGearID(message.ShieldID)
					client.lateSlot = lateSlot
					client.latePending = true
					// This is the normal late-join seating: match_takeover carries
					// the bot id, the live state and the shared late start delay.
					own, others, botRoster, hostChanged := h.takeoverBotLocked(room, client)
					if own == nil {
						client.latePending = false
						client.lateSlot = 0
						h.mu.Unlock()
						client.sendJSON(wsOutgoing{Type: "error", Error: alreadyInMatchError})
						return
					}
					client.roomID = room.id
					client.joined = true
					// The bot now belongs to the new socket: drop only the old late
					// entry, never the slot or the bot it has just taken over.
					delete(room.late, occupant.id)
					occupant.latePending = false
					occupant.lateSlot = 0
					occupant.roomID = 0
					occupant.joined = false
					delete(h.clients, occupant.id)
					lateRoomID := room.id
					h.mu.Unlock()
					if hostChanged != nil {
						h.broadcastRoom(lateRoomID, 0, *hostChanged)
					}
					if botRoster != nil {
						h.broadcastRoom(lateRoomID, client.id, *botRoster)
					}
					if others != nil {
						h.broadcastRoom(lateRoomID, client.id, *others)
					}
					client.sendJSON(*own)
					// The old socket is already out of room.late: tell it why it
					// lost the seat before closing it, same as the other takeovers.
					occupant.disconnectAfterLastWords(wsOutgoing{
						Type:   "session_taken_over",
						RoomID: lateRoomID,
						Reason: "another_device",
					})
					log.Printf("[WS] late takeover player=%d room=%d slot=%d old_socket=%d new_socket=%d",
						message.PlayerID, lateRoomID, lateSlot, occupant.id, client.id)
					return
				}
			}
			if !lateReleased {
				if message.RoomID != 0 && message.RoomID != room.id {
					roomID := room.id
					h.mu.Unlock()
					log.Printf("[WS] join rejected player=%d already in room=%d slot=%d", message.PlayerID, roomID, slot)
					client.sendJSON(wsOutgoing{Type: "error", Error: alreadyInMatchError, RoomID: roomID})
					return
				}
				hostChanged, shellReset, takeoverRoster, takeoverRoomID, ok := h.takeoverPlayerSlotLocked(occupant)
				if !ok {
					h.mu.Unlock()
					client.sendJSON(wsOutgoing{Type: "error", Error: alreadyInMatchError})
					return
				}
				h.mu.Unlock()
				if hostChanged != nil {
					h.broadcastRoom(takeoverRoomID, 0, *hostChanged)
				}
				if shellReset != nil {
					h.broadcastRoom(takeoverRoomID, 0, *shellReset)
				}
				if takeoverRoster != nil {
					h.broadcastRoom(takeoverRoomID, 0, *takeoverRoster)
				}
				// The old socket is already out of the room: tell its client why it
				// lost the match before the socket goes away, so it stops instead of
				// retrying. A plain close here would race the queued write.
				occupant.disconnectAfterLastWords(wsOutgoing{
					Type:   "session_taken_over",
					RoomID: takeoverRoomID,
					Reason: "another_device",
				})
				source := "resume"
				if !message.Resume {
					source = "takeover"
				}
				if h.resumeKeptSlot(client, message.PlayerID, takeoverRoomID, source) {
					log.Printf("[WS] takeover player=%d room=%d old_socket=%d new_socket=%d resume=%t",
						message.PlayerID, takeoverRoomID, occupant.id, client.id, message.Resume)
					return
				}
				// Another socket claimed the slot between the takeover and the resume.
				// Never fall back to a second slot.
				client.sendJSON(wsOutgoing{Type: "error", Error: alreadyInMatchError})
				return
			}
		}
		if !lateReleased {
			if room.state != "waiting" && room.state != "loading" {
				roomID := room.id
				h.mu.Unlock()
				log.Printf("[WS] join rejected player=%d already in room=%d slot=%d state=%s",
					message.PlayerID, roomID, slot, room.state)
				client.sendJSON(wsOutgoing{Type: "error", Error: alreadyInMatchError, RoomID: roomID})
				return
			}
			// A lobby seat is not a fight: the newest socket wins it too. The
			// occupant is removed under the same lock that holds this join, so no
			// second slot can be seated between the check and the eviction. Its
			// room packets and the kick go out after the unlock, right before the
			// ordinary join messages below, so a remaining lobby never sees a
			// roster built before the new join.
			takenOver = occupant
			takenOverRoomID = room.id
			takenOverState = room.state
			detach = h.detachClientLocked(occupant)
		}
	}
	// A resume whose window is over is told so instead of being left on its
	// deadline. The packet is sent after the lock, before the room messages.
	resumeExpired := message.Resume

	var room *wsRoom
	slot := -1
	if roomCode != "" {
		// A private room is matched by its key only. A full or live room with
		// this key does not block the owner forever: a new waiting room is
		// created, still under the same key, and the old match is unaffected.
		room, slot = h.privateRoomWithSlotLocked(roomCode)
	} else if openCandidate := h.openRoomWithSlotLocked(); openCandidate != nil {
		// Nobody asked for a code, but the owner opened a room: fill its free
		// slots first. When it is full or live the ordinary queue takes over.
		room, slot = openCandidate, firstFreeSlotLocked(openCandidate)
	}
	if room == nil && roomCode == "" {
		room, slot = h.findRoomLocked(class, novice)
	}
	if room == nil {
		h.nextRoomID++
		room = &wsRoom{id: h.nextRoomID, state: "waiting", novice: novice, code: roomCode}
		h.rooms[room.id] = room
		slot = 0
	}
	client.roomID = room.id
	client.playerID = message.PlayerID
	client.novice = novice
	client.matchesPlayed = matchesPlayed
	client.name = name
	client.class = class
	client.team = slot / 3
	client.skinID = sanitizeBotSkinID(message.SkinID)
	client.darkSkinID = sanitizeBotSkinID(message.DarkSkinID)
	client.weaponID = sanitizeCosmeticGearID(message.WeaponID)
	client.shieldID = sanitizeCosmeticGearID(message.ShieldID)
	client.joined = true
	// A joiner is alive by definition; the silence watchdog measures from
	// here until his first packet.
	client.lastSeen = time.Now()
	client.lastMoved = client.lastSeen
	room.players[slot] = client
	room.humanCount++
	// The open flag is set before the start logic below: a test room must never
	// arm the bot fill timer. It is also set before the log so the first join
	// already reports the waiting test room.
	if openRoom && room.code == roomCode {
		h.setOpenRoomLocked(room)
	}
	if roomCode != "" {
		if room.open {
			log.Printf("[WS] test room code=%s players=%d waiting room=%d", roomCode, room.humanCount, room.id)
		} else {
			log.Printf("[WS] private room code=%s room=%d players=%d", roomCode, room.id, room.humanCount)
		}
	}
	// Balance teams immediately so the search screen shows the real teams;
	// otherwise both players see themselves as allies and one is moved to
	// the other team only at match start.
	balanceHumansLocked(room)
	if balancedSlot := roomSlotOf(room, client); balancedSlot >= 0 {
		slot = balancedSlot
		client.team = slot / 3
	}
	// Variant 1: start roomBotFillDelay after the FIRST player. New joins
	// never reset the countdown; the room is locked 3 seconds before start.
	// A waiting test room is the exception: its host starts it by hand, so no
	// countdown and no bot fill timer are armed. hostStart outlives the open
	// flag (20-minute lifetime), so a timed-out test room still waits.
	if !room.hostStart {
		if room.startsAt.IsZero() {
			room.startsAt = time.Now().Add(roomBotFillDelay)
		}
		if room.fillTimer == nil && room.humanCount < roomSlots {
			roomID := room.id
			room.fillTimer = time.AfterFunc(time.Until(room.startsAt), func() { h.startRoom(roomID) })
		}
	}
	if room.hostID == 0 {
		room.hostID = client.id
	}

	var startMessage wsOutgoing
	var loadingMessage wsOutgoing
	var startClients []*wsClient
	if room.humanCount >= roomSlots && !room.hostStart {
		startMessage, loadingMessage, startClients = h.startRoomLoadingLocked(room)
	}
	roomID := room.id
	hostID := room.hostID
	team := client.team
	testRoom := room.code != ""
	roomCodeOut := room.code
	openRoomOut := room.open
	lobbyMessage := wsOutgoing{
		Type:         "lobby_state",
		RoomID:       roomID,
		StartsInMS:   maxInt64(0, time.Until(room.startsAt).Milliseconds()),
		MatchPlayers: lobbyPlayersLocked(room),
		TestRoom:     testRoom,
		OpenRoom:     openRoomOut,
		RoomCode:     roomCodeOut,
	}
	lobbyClients := roomClientsLocked(room, 0)
	h.mu.Unlock()

	if takenOver != nil {
		// The evicted seat must be visible to the humans that remain before the
		// new socket's own join messages. When the new socket took that same
		// waiting lobby's free seat, the ordinary join message below is already
		// the fresh roster: drop the intermediate one instead of showing the
		// account leave and return.
		if roomID == takenOverRoomID {
			detach.lobbyState = nil
		}
		detach.broadcast(h)
		if lateReleased {
			// An ordinary Play released the old late entry: its bot keeps
			// playing for the humans that stayed, and the old socket is told
			// that the account left for a new match.
			log.Printf("[WS] late seat released player=%d room=%d old_socket=%d new_socket=%d",
				message.PlayerID, takenOverRoomID, takenOver.id, client.id)
			takenOver.disconnectAfterLastWords(wsOutgoing{
				Type:   "session_taken_over",
				RoomID: takenOverRoomID,
				Reason: "left_for_new_match",
			})
		} else {
			log.Printf("[WS] lobby takeover player=%d room=%d state=%s old_socket=%d new_socket=%d",
				message.PlayerID, takenOverRoomID, takenOverState, takenOver.id, client.id)
			takenOver.disconnectAfterLastWords(wsOutgoing{
				Type:   "session_taken_over",
				RoomID: takenOverRoomID,
				Reason: "another_device",
			})
		}
	}
	if resumeExpired {
		// The window is over (or the match ended): say so instead of leaving
		// the client on its resume deadline, then let the ordinary queue
		// messages below run exactly as before.
		client.sendJSON(wsOutgoing{Type: "resume_failed", Reason: "slot_expired"})
	}
	if len(startClients) > 0 {
		h.sendToClients(startClients, startMessage)
		h.sendToClients(startClients, loadingMessage)
		return
	}
	client.sendJSON(wsOutgoing{
		Type:     "room_joined",
		ID:       client.id,
		RoomID:   roomID,
		HostID:   hostID,
		Class:    class,
		Team:     team,
		Slot:     slot,
		TestRoom: testRoom,
		OpenRoom: openRoomOut,
		RoomCode: roomCodeOut,
	})
	h.sendToClients(lobbyClients, lobbyMessage)
}

// resumeDisconnectedPlayer puts a returning player back into the live match his
// slot was kept in during the grace window. Every value the match owns (HP,
// position, gold, quest counters, attack cooldowns) is copied from the frozen
// client struct, so the player does not come back as a fresh spawn and the
// other clients keep the same fight. Returns true when the client is back in a
// room: the caller must then stop and not queue it.
//
// Only an explicit resume request may take a kept slot. An ordinary join is
// what a player sends after leaving the battle and pressing Play again; the
// closed socket looks exactly like a drop, so without this guard the 60 s
// window pulled the whole new search back into the old live match. (A join on
// top of a socket that is still connected is a session takeover, decided in
// joinMatchmaking before this function is reached.)
func (h *wsHub) resumeDisconnectedPlayer(client *wsClient, message wsIncoming) bool {
	if message.PlayerID <= 0 || !message.Resume {
		return false
	}
	return h.resumeKeptSlot(client, message.PlayerID, message.RoomID, "resume")
}

// resumeKeptSlot is the seating half of a resume and of a session takeover.
// The caller has already verified the account (session token or the slot's own
// kept token) and, for a takeover, parked the previous socket in the ghost
// table. source is "resume" for the same page coming back after a drop, and
// "takeover" for a fresh socket that claimed the account from another device:
// the latter is still on the battle loading card and also needs the
// match_takeover packet to open the live match with the server's own state.
func (h *wsHub) resumeKeptSlot(client *wsClient, playerID, roomID int64, source string) bool {
	h.mu.Lock()
	if client.roomID != 0 {
		h.mu.Unlock()
		return false
	}
	var room *wsRoom
	var ghost *wsClient
	for _, candidate := range h.rooms {
		if candidate == nil || candidate.state != "live" {
			continue
		}
		found := candidate.ghosts[playerID]
		if found == nil || found.graceExpired {
			continue
		}
		// A client that names the room gets only that room. An older client
		// without the resume fields matches on player_id alone.
		if roomID != 0 && roomID != candidate.id {
			continue
		}
		room, ghost = candidate, found
		break
	}
	if ghost == nil {
		h.mu.Unlock()
		return false
	}
	if ghost.graceTimer != nil {
		ghost.graceTimer.Stop()
	}
	delete(room.ghosts, ghost.playerID)
	slot := ghost.graceSlot
	// Only the socket (and the ws id the other clients know) is new; the
	// player himself is the one the room already had.
	client.roomID = room.id
	client.playerID = ghost.playerID
	client.novice = ghost.novice
	client.matchesPlayed = ghost.matchesPlayed
	client.name = ghost.name
	client.class = ghost.class
	client.team = slot / 3
	client.skinID = ghost.skinID
	client.darkSkinID = ghost.darkSkinID
	client.weaponID = ghost.weaponID
	client.shieldID = ghost.shieldID
	client.x, client.y, client.z, client.rotation = ghost.x, ghost.y, ghost.z, ghost.rotation
	client.hasState = ghost.hasState
	client.joined = true
	// The returning socket is alive by definition; the watchdog measures
	// from here until his first packet. The shard's idle window restarts too:
	// a reconnect is not AFK.
	now := time.Now()
	client.lastSeen = now
	client.lastMoved = now
	client.alive = ghost.alive
	client.maxHP = ghost.maxHP
	client.hp = ghost.hp
	client.hpTick = ghost.hpTick
	client.attackDamage = ghost.attackDamage
	client.gold = ghost.gold
	client.bought = ghost.bought
	client.coinTokens = ghost.coinTokens
	client.lastCoin = ghost.lastCoin
	client.lastDamaged = ghost.lastDamaged
	client.baseStandSince = ghost.baseStandSince
	client.diedAt = ghost.diedAt
	client.lastRegen = time.Now()
	client.lastHeal = ghost.lastHeal
	client.healTokens = ghost.healTokens
	client.lastStatGain = ghost.lastStatGain
	client.statHpBudget = ghost.statHpBudget
	client.killsDealt = ghost.killsDealt
	client.deaths = ghost.deaths
	client.damageDealt = ghost.damageDealt
	client.crystalsDelivered = ghost.crystalsDelivered
	client.shellsDestroyed = ghost.shellsDestroyed
	client.shopItems = ghost.shopItems
	client.durationSec = ghost.durationSec
	client.classKey = ghost.classKey
	// Attack cooldowns must survive too, otherwise a resume is a free reset of
	// every skill timer.
	if ghost.lastAttacks != nil {
		client.lastAttacks = ghost.lastAttacks
	}
	if ghost.castHits != nil {
		client.castHits = ghost.castHits
	}
	room.players[slot] = client
	if room.hostID == 0 {
		room.hostID = client.id
	}
	// The reconnect got a new socket id, but the shard still carries the old
	// one. Without this rebind every crystal_deliver is rejected as "not the
	// carrier" and the watchdog later drops the shard at a stale point.
	carrierRebound := false
	if room.crystal != nil && room.crystal.State == "carried" && room.crystal.CarrierID == ghost.id {
		room.crystal.CarrierID = client.id
		room.crystal.X = clampArenaX(client.x)
		room.crystal.Z = clampArenaZ(client.z)
		room.crystal.Y = 0.5
		carrierRebound = true
	}
	roomID = room.id
	oldID := ghost.id
	hostID := room.hostID
	botDifficulty := room.botDifficulty
	score0, score1 := room.score[0], room.score[1]
	suddenDeath := room.suddenDeath
	timeLeft := maxInt64(0, time.Until(room.matchEndsAt).Milliseconds())
	players := matchPlayersLocked(room)
	var shellState *wsShellState
	if room.shell != nil {
		copied := *room.shell
		shellState = &copied
	}
	var crystalState *wsCrystalState
	if room.crystal != nil {
		copied := *room.crystal
		crystalState = &copied
	}
	gold := client.gold
	// A takeover comes from a fresh page that is still on the battle loading
	// card: match_start alone would leave it waiting for a match_begin that a
	// live room never sends. match_takeover is the packet the late entry
	// already uses, and game.gd applies it as the player's live state.
	var takeoverPacket *wsOutgoing
	if source == "takeover" {
		now := time.Now()
		takeoverPacket = &wsOutgoing{
			Type:            "match_takeover",
			ID:              client.id,
			AccountID:       client.playerID,
			RoomID:          roomID,
			HostID:          hostID,
			Name:            client.name,
			Class:           client.class,
			Team:            client.team,
			Slot:            slot,
			X:               client.x,
			Y:               client.y,
			Z:               client.z,
			Rotation:        client.rotation,
			HP:              client.hp,
			MaxHP:           client.maxHP,
			AttackDamage:    client.attackDamage,
			Alive:           client.alive,
			BotDifficulty:   botDifficulty,
			MatchPlayers:    players,
			MatchTimeLeftMS: timeLeft,
			Score0:          score0,
			Score1:          score1,
			SuddenDeath:     suddenDeath,
			SkinID:          client.skinID,
			DarkSkinID:      client.darkSkinID,
			WeaponID:        client.weaponID,
			ShieldID:        client.shieldID,
			StartAtMS:       now.Add(lateMatchBeginDelay).UnixMilli(),
			ServerNowMS:     now.UnixMilli(),
		}
	}
	h.mu.Unlock()

	// match_start with resumed=true is the full picture the client needs: the
	// roster, the host, the score and the time left, in one message it already
	// handles as a re-entry (it also carries this player's own state).
	client.sendJSON(wsOutgoing{
		Type:            "match_start",
		Resumed:         true,
		RoomID:          roomID,
		HostID:          hostID,
		MatchPlayers:    players,
		BotDifficulty:   botDifficulty,
		MatchTimeLeftMS: timeLeft,
		Score0:          score0,
		Score1:          score1,
		SuddenDeath:     suddenDeath,
		ID:              client.id,
		Name:            client.name,
		Class:           client.class,
		Team:            client.team,
		Slot:            slot,
		X:               client.x,
		Y:               client.y,
		Z:               client.z,
		Rotation:        client.rotation,
		MaxHP:           client.maxHP,
		HP:              client.hp,
		Alive:           client.alive,
		AttackDamage:    client.attackDamage,
		Gold:            gold,
	})
	if shellState != nil {
		client.sendJSON(wsOutgoing{Type: "shell_state", RoomID: roomID, Shell: shellState})
	}
	if crystalState != nil {
		client.sendJSON(wsOutgoing{Type: "crystal_state", RoomID: roomID, Crystal: crystalState})
	}
	// The other clients still know the old socket id: drop that body and let
	// the new state packets recreate it at the right position.
	h.broadcastRoom(roomID, client.id, wsOutgoing{Type: "player_left", ID: oldID})
	if carrierRebound && crystalState != nil {
		// Everybody else still follows the old socket id: hand them the new
		// carrier now instead of waiting for the 1 Hz heartbeat.
		h.broadcastRoom(roomID, client.id, wsOutgoing{Type: "crystal_state", RoomID: roomID, Crystal: crystalState})
	}
	if takeoverPacket != nil {
		client.sendJSON(*takeoverPacket)
	}
	// A takeover already logs its own single "[WS] takeover" line in the
	// caller: two lines for one event would double-count it in the field log.
	if source != "takeover" {
		log.Printf("[WS] resumed player=%d room=%d", playerID, roomID)
	}
	if carrierRebound {
		log.Printf("crystal rebind room=%d player=%d old=%d new=%d", roomID, playerID, oldID, client.id)
	}
	return true
}

// matchPlayersLocked rebuilds the roster of a live room without touching any
// state. Slots still held by a disconnected player keep a body in the roster so
// the client does not lose a teammate during his grace window.
func matchPlayersLocked(room *wsRoom) []wsMatchPlayer {
	players := make([]wsMatchPlayer, 0, roomSlots)
	for slot := 0; slot < roomSlots; slot++ {
		if player := room.players[slot]; player != nil {
			players = append(players, wsMatchPlayer{
				ID:           player.id,
				AccountID:    player.playerID,
				Bot:          false,
				Name:         player.name,
				Class:        clampClass(player.class),
				Team:         slot / 3,
				Slot:         slot,
				MaxHP:        player.maxHP,
				HP:           player.hp,
				AttackDamage: player.attackDamage,
				SkinID:       player.skinID,
				DarkSkinID:   player.darkSkinID,
				WeaponID:     player.weaponID,
				ShieldID:     player.shieldID,
			})
			continue
		}
		if bot := room.bots[slot]; bot != nil {
			players = append(players, wsMatchPlayer{
				ID:           bot.id,
				Bot:          true,
				Name:         bot.name,
				Class:        clampClass(bot.class),
				Team:         slot / 3,
				Slot:         slot,
				MaxHP:        bot.maxHP,
				HP:           bot.hp,
				AttackDamage: bot.attackDamage,
				SkinID:       bot.skinID,
			})
			continue
		}
		if ghost := ghostInSlotLocked(room, slot); ghost != nil {
			players = append(players, wsMatchPlayer{
				ID:           ghost.id,
				AccountID:    ghost.playerID,
				Bot:          false,
				Name:         ghost.name,
				Class:        clampClass(ghost.class),
				Team:         slot / 3,
				Slot:         slot,
				MaxHP:        ghost.maxHP,
				HP:           ghost.hp,
				AttackDamage: ghost.attackDamage,
				SkinID:       ghost.skinID,
				DarkSkinID:   ghost.darkSkinID,
				WeaponID:     ghost.weaponID,
				ShieldID:     ghost.shieldID,
			})
		}
	}
	return players
}

func ghostInSlotLocked(room *wsRoom, slot int) *wsClient {
	for _, ghost := range room.ghosts {
		if ghost != nil && ghost.graceSlot == slot {
			return ghost
		}
	}
	return nil
}

func (h *wsHub) findRoomLocked(_ int, novice bool) (*wsRoom, int) {
	var best *wsRoom
	for _, room := range h.rooms {
		// Coded rooms belong to the ?room= key only: the ordinary queue must
		// never leak a stranger into the owner's test room.
		if room.code != "" {
			continue
		}
		if room.state != "waiting" || room.humanCount >= roomSlots {
			continue
		}
		// Novices and experienced players never share a room: the whole point
		// of the first-ten-matches pool is that a new player does not meet a
		// veteran while still learning the shell and the shard.
		if room.novice != novice {
			continue
		}
		// Lock the room for the last 3 seconds so a late join cannot appear
		// in the roster with one second left before the fight.
		if !room.startsAt.IsZero() && time.Until(room.startsAt) <= 3*time.Second {
			continue
		}
		if !hasFreeSlot(room) {
			continue
		}
		if best == nil || room.humanCount > best.humanCount || (room.humanCount == best.humanCount && room.id < best.id) {
			best = room
		}
	}
	if best == nil {
		return nil, -1
	}
	for index := 0; index < roomSlots; index++ {
		if best.players[index] == nil && best.bots[index] == nil {
			return best, index
		}
	}
	return best, -1
}

func hasFreeSlot(room *wsRoom) bool {
	for index := 0; index < roomSlots; index++ {
		if room.players[index] == nil && room.bots[index] == nil {
			return true
		}
	}
	return false
}

// firstFreeSlotLocked returns the lowest free slot of a waiting room.
func firstFreeSlotLocked(room *wsRoom) int {
	for index := 0; index < roomSlots; index++ {
		if room.players[index] == nil && room.bots[index] == nil {
			return index
		}
	}
	return -1
}

// normalizePrivateRoomCode lowercases and validates the ?room= key. ok=false
// means the key is malformed and the join must not create a room for it. An
// empty key is valid and means "ordinary matchmaking".
func normalizePrivateRoomCode(raw string) (string, bool) {
	code := strings.ToLower(strings.TrimSpace(raw))
	if code == "" {
		return "", true
	}
	if len(code) > privateRoomCodeMaxLen {
		return "", false
	}
	for _, r := range code {
		if (r >= 'a' && r <= 'z') || (r >= '0' && r <= '9') || r == '_' || r == '-' {
			continue
		}
		return "", false
	}
	return code, true
}

// privateRoomWithSlotLocked finds the waiting room that carries code and still
// has a free slot. Coded rooms are invisible to findRoomLocked, so the key
// alone decides who enters. When two coded rooms share a key (the older match
// already started), the one with more humans wins, then the lower id, so the
// choice is deterministic.
func (h *wsHub) privateRoomWithSlotLocked(code string) (*wsRoom, int) {
	var best *wsRoom
	for _, room := range h.rooms {
		if room.code != code || room.state != "waiting" || !hasFreeSlot(room) {
			continue
		}
		if best == nil || room.humanCount > best.humanCount ||
			(room.humanCount == best.humanCount && room.id < best.id) {
			best = room
		}
	}
	if best == nil {
		return nil, -1
	}
	return best, firstFreeSlotLocked(best)
}

// openRoomWithSlotLocked returns the room that code-less joins fill first.
// Only a waiting room qualifies: a live room has no free human slot because
// the bots own every empty one.
func (h *wsHub) openRoomWithSlotLocked() *wsRoom {
	if h.openRoomID == 0 {
		return nil
	}
	room := h.rooms[h.openRoomID]
	if room == nil || !room.open || room.state != "waiting" || !hasFreeSlot(room) {
		return nil
	}
	return room
}

// setOpenRoomLocked makes room the single open room. An older open room loses
// the flag: the newest owner intention wins, and the invariant "at most one
// open room" holds.
func (h *wsHub) setOpenRoomLocked(room *wsRoom) {
	if room == nil || room.code == "" {
		return
	}
	if room.open && h.openRoomID == room.id {
		return
	}
	if old := h.rooms[h.openRoomID]; old != nil && old.id != room.id {
		h.closeOpenRoomLocked(old, "replaced")
	}
	// A test room waits for its host: disarm any bot fill timer the room got
	// before it was opened.
	if room.state == "waiting" {
		if room.fillTimer != nil {
			room.fillTimer.Stop()
			room.fillTimer = nil
		}
		room.startsAt = time.Time{}
	}
	room.open = true
	room.hostStart = true
	h.openRoomID = room.id
	if room.openTimer != nil {
		room.openTimer.Stop()
	}
	roomID := room.id
	room.openTimer = time.AfterFunc(openRoomLifetime, func() { h.expireOpenRoom(roomID) })
	log.Printf("[WS] open room on code=%s room=%d players=%d", room.code, room.id, room.humanCount)
}

// closeOpenRoomLocked clears the open flag and its timer. Safe to call for a
// room that is not open: the log line is emitted only when the flag was set.
func (h *wsHub) closeOpenRoomLocked(room *wsRoom, reason string) {
	if room == nil || !room.open {
		return
	}
	room.open = false
	if room.openTimer != nil {
		room.openTimer.Stop()
		room.openTimer = nil
	}
	if h.openRoomID == room.id {
		h.openRoomID = 0
	}
	log.Printf("[WS] open room off code=%s room=%d players=%d reason=%s", room.code, room.id, room.humanCount, reason)
}

// closeTestRoomLocked turns a coded waiting room back into an ordinary one
// when its host leaves. The remaining guests are not abandoned on a room that
// can no longer be started by hand: the normal countdown and bot fill take
// over, and the room leaves the test-room pool for new joins.
func (h *wsHub) closeTestRoomLocked(room *wsRoom, reason string) {
	if room == nil || room.code == "" {
		return
	}
	code := room.code
	h.closeOpenRoomLocked(room, reason)
	room.code = ""
	room.hostStart = false
	room.startsAt = time.Now().Add(roomBotFillDelay)
	if room.fillTimer == nil && room.humanCount > 0 {
		roomID := room.id
		room.fillTimer = time.AfterFunc(time.Until(room.startsAt), func() { h.startRoom(roomID) })
	}
	log.Printf("[WS] test room off code=%s room=%d players=%d reason=%s", code, room.id, room.humanCount, reason)
}

// startTestRoom starts a coded waiting room on the host's command. Ordinary
// matchmaking rooms still start themselves; only a test room waits for its
// host button. The host identity comes from the server's room, never from the
// packet, and a non-coded room can never be started this way.
func (h *wsHub) startTestRoom(client *wsClient) {
	h.mu.Lock()
	room := h.rooms[client.roomID]
	if room == nil || !room.hostStart || room.code == "" || room.state != "waiting" || room.hostID != client.id {
		h.mu.Unlock()
		client.sendJSON(wsOutgoing{Type: "error", Error: "not_room_host"})
		return
	}
	code := room.code
	roomID := room.id
	humans := room.humanCount
	bots := roomSlots - humans
	matchStart, loading, clients := h.startRoomLoadingLocked(room)
	h.mu.Unlock()
	log.Printf("[WS] test room start players=%d bots=%d code=%s room=%d", humans, bots, code, roomID)
	h.sendToClients(clients, matchStart)
	h.sendToClients(clients, loading)
}

// fillBotsNow starts an ordinary waiting room early for the player who does
// not want to wait out roomBotFillDelay. It is an accelerator, not a second
// start rule: it calls the very same startRoom the fill timer calls, so the
// roster, match_start, match_loading, bot difficulty and bot_roster behave
// exactly as after roomBotFillDelay.
//
// Allowed only while the player is seated in a room that is still waiting.
// Coded/private rooms and the host-start test room keep their own start path
// and are refused: an open test room is started by its host with start_room,
// a coded room follows the ordinary timer. Once the first request moved the
// room to "loading" every later request is a silent no-op, and a per-socket
// gap (wsBotFillMinGap) stops the packet/log spam before that.
func (h *wsHub) fillBotsNow(client *wsClient) {
	now := time.Now()
	if !client.botFillAt.IsZero() && now.Sub(client.botFillAt) < wsBotFillMinGap {
		return
	}
	client.botFillAt = now

	h.mu.Lock()
	room := h.rooms[client.roomID]
	roomID := int64(0)
	if room != nil {
		roomID = room.id
	}
	if room == nil || roomSlotOf(room, client) < 0 {
		h.mu.Unlock()
		client.sendJSON(wsOutgoing{Type: "error", Error: "bot_fill_unavailable", RoomID: roomID})
		return
	}
	if room.state != "waiting" {
		// Already loading or live: the command is idempotent, not an error.
		h.mu.Unlock()
		return
	}
	if room.code != "" || room.hostStart {
		h.mu.Unlock()
		log.Printf("[WS] manual bot fill refused room=%d code=%s open=%t state=%s",
			roomID, safeRoomCodeForLog(room.code), room.open, room.state)
		client.sendJSON(wsOutgoing{Type: "error", Error: "bot_fill_unavailable", RoomID: roomID})
		return
	}
	humans := room.humanCount
	h.mu.Unlock()

	if humans > 0 {
		log.Printf("[WS] manual bot fill room=%d players=%d bots=%d", roomID, humans, roomSlots-humans)
	}
	h.startRoom(roomID)
}

// expireOpenRoom is the 20-minute lifetime handler. A room that emptied
// earlier is already gone from h.rooms and the flag died with it.
func (h *wsHub) expireOpenRoom(roomID int64) {
	h.mu.Lock()
	defer h.mu.Unlock()
	room := h.rooms[roomID]
	if room == nil || !room.open {
		return
	}
	h.closeOpenRoomLocked(room, "timeout")
}

func clampClass(value int) int {
	if value < 0 {
		return 0
	}
	if value > 2 {
		return 2
	}
	return value
}

// resetQuestCounters clears the per-match daily-quest counters when a match
// starts, so a second match in the same room never inherits the first one.
// Nothing else is touched: HP, gold and purchases are reset by their own lines.
func (client *wsClient) resetQuestCounters() {
	client.killsDealt = 0
	client.deaths = 0
	client.damageDealt = 0
	client.crystalsDelivered = 0
	client.shellsDestroyed = 0
	client.shopItems = 0
	client.durationSec = 0
	client.classKey = ""
}

func balanceHumansLocked(room *wsRoom) {
	humans := make([]*wsClient, 0, roomSlots)
	for index := 0; index < roomSlots; index++ {
		if player := room.players[index]; player != nil {
			humans = append(humans, player)
		}
	}
	if len(humans) == 0 {
		return
	}
	byClass := [3][]*wsClient{}
	for _, player := range humans {
		class := clampClass(player.class)
		player.class = class
		byClass[class] = append(byClass[class], player)
	}
	teams := make(map[*wsClient]int, len(humans))
	teamCounts := [2]int{}
	classCounts := [2][3]int{}
	for class := 0; class < 3; class++ {
		for _, player := range byClass[class] {
			team := 0
			if classCounts[0][class] > classCounts[1][class] {
				team = 1
			} else if classCounts[0][class] == classCounts[1][class] && teamCounts[0] > teamCounts[1] {
				team = 1
			}
			teams[player] = team
			teamCounts[team]++
			classCounts[team][class]++
		}
	}
	for index := 0; index < roomSlots; index++ {
		room.players[index] = nil
	}
	for _, player := range humans {
		team := teams[player]
		placed := false
		for slot := team * 3; slot < team*3+3; slot++ {
			if room.players[slot] == nil {
				room.players[slot] = player
				placed = true
				break
			}
		}
		if !placed {
			for slot := 0; slot < roomSlots; slot++ {
				if room.players[slot] == nil {
					room.players[slot] = player
					break
				}
			}
		}
	}
}

func botClassesForRoom(room *wsRoom) [roomSlots]int {
	var classes [roomSlots]int
	for team := 0; team < 2; team++ {
		var used [3]bool
		for slot := team * 3; slot < team*3+3; slot++ {
			if player := room.players[slot]; player != nil {
				used[clampClass(player.class)] = true
			}
		}
		missing := make([]int, 0, 3)
		for class := 0; class < 3; class++ {
			if !used[class] {
				missing = append(missing, class)
			}
		}
		missingIndex := 0
		for slot := team * 3; slot < team*3+3; slot++ {
			if room.players[slot] != nil {
				classes[slot] = clampClass(room.players[slot].class)
				continue
			}
			class := slot % 3
			if missingIndex < len(missing) {
				class = missing[missingIndex]
				missingIndex++
			}
			classes[slot] = class
		}
	}
	return classes
}

func (h *wsHub) startRoom(roomID int64) {
	h.mu.Lock()
	room := h.rooms[roomID]
	if room == nil || room.state != "waiting" || room.humanCount == 0 {
		h.mu.Unlock()
		return
	}
	matchStart, loading, clients := h.startRoomLoadingLocked(room)
	h.mu.Unlock()
	h.sendToClients(clients, matchStart)
	h.sendToClients(clients, loading)
}

// startRoomLoadingLocked freezes the room roster and opens the loading phase
// instead of starting the fight. Every human client gets match_start and must
// answer client_ready; the fight starts on the last ready or on the timeout.
func (h *wsHub) startRoomLoadingLocked(room *wsRoom) (wsOutgoing, wsOutgoing, []*wsClient) {
	if room.fillTimer != nil {
		room.fillTimer.Stop()
		room.fillTimer = nil
	}
	room.state = "loading"
	room.ready = make(map[int64]bool)
	room.late = make(map[int64]*wsClient)
	room.score = [2]int{}
	room.suddenDeath = false
	room.resultSaved = false
	room.lastDelivery = [2]time.Time{}
	room.shell = nil
	room.crystal = nil
	if room.hostID == 0 {
		for index := 0; index < roomSlots; index++ {
			if player := room.players[index]; player != nil {
				room.hostID = player.id
				break
			}
		}
	}
	balanceHumansLocked(room)
	room.botDifficulty = botDifficultyForRoom(room)
	botProfile := botProfileFor(room.botDifficulty)
	botClasses := botClassesForRoom(room)
	players := make([]wsMatchPlayer, 0, roomSlots)
	clients := make([]*wsClient, 0, room.humanCount)
	for slot := 0; slot < roomSlots; slot++ {
		class := botClasses[slot]
		team := slot / 3
		if player := room.players[slot]; player != nil {
			class = clampClass(player.class)
			team = slot / 3
			player.team = team
			player.alive = true
			if player.maxHP <= 0 {
				player.maxHP = classBaseHP[class]
			}
			if player.hp <= 0 || player.hp > player.maxHP {
				player.hp = player.maxHP
			}
			if player.attackDamage <= 0 {
				player.attackDamage = classBaseDamage[class]
			}
			if !player.hasState {
				player.x = float64((slot%3)-1) * 2.0
				player.y = 0.76
				player.z = 27.5
				player.rotation = 0.0
				if team == 1 {
					player.z = -27.5
					player.rotation = math.Pi
				}
				player.hasState = true
			}
			// The match gives every player a fresh liveness window: a
			// client that is still loading its scene sends nothing yet, and
			// the host must not lose the role to a faster-loading guest
			// before the world even exists.
			player.lastSeen = time.Now()
			player.gold = 0
			player.bought = nil
			player.coinTokens = 0
			player.lastCoin = time.Time{}
			player.resetQuestCounters()
			player.maxHP, player.attackDamage = statsForClient(player)
			if player.hp <= 0 || player.hp > player.maxHP {
				player.hp = player.maxHP
			}
			players = append(players, wsMatchPlayer{
				ID:           player.id,
				AccountID:    player.playerID,
				Bot:          false,
				Name:         player.name,
				Class:        class,
				Team:         team,
				Slot:         slot,
				MaxHP:        player.maxHP,
				HP:           player.hp,
				AttackDamage: player.attackDamage,
				SkinID:       player.skinID,
				DarkSkinID:   player.darkSkinID,
				WeaponID:     player.weaponID,
				ShieldID:     player.shieldID,
			})
			clients = append(clients, player)
			continue
		}
		botID := -int64(slot + 1)
		botName := botNickname(room.id, slot)
		botZ := 27.5
		botRotation := 0.0
		if team == 1 {
			botZ = -27.5
			botRotation = math.Pi
		}
		botMaxHP := classBaseHP[class] * botProfile.hp
		botDamage := classBaseDamage[class] * botProfile.damage
		room.bots[slot] = &wsBot{
			id:           botID,
			name:         botName,
			class:        class,
			team:         team,
			x:            float64((slot%3)-1) * 2.0,
			y:            0.76,
			z:            botZ,
			rotation:     botRotation,
			maxHP:        botMaxHP,
			baseMaxHP:    botMaxHP,
			hp:           botMaxHP,
			attackDamage: botDamage,
			alive:        true,
			hasState:     true,
			lastAttacks:  make(map[string]time.Time),
			lastSeen:     time.Now(),
			lastMoved:    time.Now(),
		}
		players = append(players, wsMatchPlayer{
			ID:           botID,
			Bot:          true,
			Name:         botName,
			Class:        class,
			Team:         team,
			Slot:         slot,
			MaxHP:        botMaxHP,
			HP:           botMaxHP,
			AttackDamage: botDamage,
		})
	}
	if room.finishTimer != nil {
		room.finishTimer.Stop()
		room.finishTimer = nil
	}
	if room.loadingTimer != nil {
		room.loadingTimer.Stop()
	}
	roomID := room.id
	room.loadingTimer = time.AfterFunc(h.loadingTimeout, func() { h.beginRoom(roomID) })
	log.Printf("[WS] loading room=%d ready=0/%d", room.id, room.humanCount)
	return wsOutgoing{
		Type:          "match_start",
		RoomID:        room.id,
		HostID:        room.hostID,
		MatchPlayers:  players,
		BotDifficulty: room.botDifficulty,
	}, wsOutgoing{
		Type:       "match_loading",
		RoomID:     room.id,
		Ready:      0,
		ReadyTotal: room.humanCount,
	}, clients
}

// beginRoom ends the loading phase after every human is ready or after
// loadingTimeout. Silent human slots get a bot; a client that finishes later
// takes that bot over instead of reconnecting.
func (h *wsHub) beginRoom(roomID int64) {
	h.mu.Lock()
	room := h.rooms[roomID]
	if room == nil || room.state != "loading" {
		h.mu.Unlock()
		return
	}
	message, clients, hostChanged := h.beginRoomLocked(room)
	h.mu.Unlock()
	if hostChanged != nil {
		h.broadcastRoom(roomID, 0, *hostChanged)
	}
	h.sendToClients(clients, message)
}

// beginRoomLocked builds the final roster and starts the shared countdown.
// Every human who has not sent client_ready yet loses his slot to a bot and
// moves into room.late with the slot remembered; his later client_ready takes
// the bot back. A host who failed to load must hand the role to a ready human,
// otherwise nobody would simulate the bots.
func (h *wsHub) beginRoomLocked(room *wsRoom) (wsOutgoing, []*wsClient, *wsOutgoing) {
	if room.loadingTimer != nil {
		room.loadingTimer.Stop()
		room.loadingTimer = nil
	}
	hostLost := false
	for slot := 0; slot < roomSlots; slot++ {
		player := room.players[slot]
		if player == nil || room.ready[player.id] {
			continue
		}
		if room.bots[slot] == nil {
			room.bots[slot] = botFromClient(room.id, player, slot)
		}
		room.players[slot] = nil
		if room.late == nil {
			room.late = make(map[int64]*wsClient)
		}
		room.late[player.id] = player
		player.latePending = true
		player.lateSlot = slot
		if room.hostID == player.id {
			hostLost = true
		}
		delete(room.ready, player.id)
	}
	room.ready = make(map[int64]bool)
	var hostChanged *wsOutgoing
	if hostLost || findRoomPlayerLocked(room, room.hostID) == nil {
		room.hostID = 0
		for slot := 0; slot < roomSlots; slot++ {
			if player := room.players[slot]; player != nil {
				room.hostID = player.id
				break
			}
		}
		if room.hostID != 0 {
			// The unready host's slot is a bot now and the role moved: the new
			// host needs the whole canonical set (its match_start roster still
			// lists the old host as a human, so it would miss that bot).
			hostChanged = &wsOutgoing{
				Type:   "host_changed",
				RoomID: room.id,
				ID:     room.hostID,
				HostID: room.hostID,
				Bots:   botSnapshotsLocked(room),
			}
		}
	}
	bots := 0
	for slot := 0; slot < roomSlots; slot++ {
		if room.bots[slot] != nil {
			bots++
		}
	}
	room.state = "live"
	now := time.Now()
	startAt := now.Add(matchBeginDelay)
	if room.finishTimer != nil {
		room.finishTimer.Stop()
	}
	roomID := room.id
	room.finishTimer = time.AfterFunc(matchBeginDelay+matchLength, func() { h.finishMatchByTimeout(roomID) })
	room.startedAt = startAt
	room.matchEndsAt = startAt.Add(matchLength)
	// The roster line is the only place that names the accounts of a finished
	// room: "ready=0/2" and "bots=4" cannot tell a later investigation who was
	// actually seated. Slot:h<account> for a human, slot:b<id> for a bot.
	roster := make([]string, 0, roomSlots)
	humans := 0
	for slot := 0; slot < roomSlots; slot++ {
		if player := room.players[slot]; player != nil {
			roster = append(roster, fmt.Sprintf("%d:h%d", slot, player.playerID))
			humans++
			continue
		}
		if bot := room.bots[slot]; bot != nil {
			roster = append(roster, fmt.Sprintf("%d:b%d", slot, bot.id))
		}
	}
	log.Printf("[WS] begin room=%d start_at=%d bots=%d humans=%d host=%d roster=%s",
		room.id, startAt.UnixMilli(), bots, humans, room.hostID, strings.Join(roster, ","))
	return wsOutgoing{
		Type:            "match_begin",
		RoomID:          room.id,
		HostID:          room.hostID,
		MatchPlayers:    liveRosterLocked(room),
		BotDifficulty:   room.botDifficulty,
		MatchTimeLeftMS: maxInt64(0, room.matchEndsAt.Sub(now).Milliseconds()),
		StartAtMS:       startAt.UnixMilli(),
		ServerNowMS:     now.UnixMilli(),
	}, roomClientsLocked(room, 0), hostChanged
}

// liveRosterLocked is the roster as clients must build it: a ready human owns
// his slot, everyone else shows the bot that took it over. Unlike
// matchPlayersLocked it never falls back to a late human sitting in room.late.
func liveRosterLocked(room *wsRoom) []wsMatchPlayer {
	players := make([]wsMatchPlayer, 0, roomSlots)
	for slot := 0; slot < roomSlots; slot++ {
		if player := room.players[slot]; player != nil {
			players = append(players, wsMatchPlayer{
				ID:           player.id,
				AccountID:    player.playerID,
				Bot:          false,
				Name:         player.name,
				Class:        clampClass(player.class),
				Team:         slot / 3,
				Slot:         slot,
				MaxHP:        player.maxHP,
				HP:           player.hp,
				AttackDamage: player.attackDamage,
				SkinID:       player.skinID,
				DarkSkinID:   player.darkSkinID,
				WeaponID:     player.weaponID,
				ShieldID:     player.shieldID,
			})
			continue
		}
		if bot := room.bots[slot]; bot != nil {
			players = append(players, wsMatchPlayer{
				ID:           bot.id,
				Bot:          true,
				Name:         bot.name,
				Class:        clampClass(bot.class),
				Team:         slot / 3,
				Slot:         slot,
				MaxHP:        bot.maxHP,
				HP:           bot.hp,
				AttackDamage: bot.attackDamage,
				SkinID:       bot.skinID,
			})
		}
	}
	return players
}

// clientReady handles {"type":"client_ready"}. In the loading phase it counts
// the ready humans and starts the room on the last one; after the match began
// it lets a late client take back the bot that owns his slot.
func (h *wsHub) clientReady(client *wsClient) {
	var begun bool
	var begin wsOutgoing
	var beginClients []*wsClient
	var hostChanged *wsOutgoing
	var loading wsOutgoing
	var takeoverOwn, takeoverOthers, takeoverBots *wsOutgoing

	h.mu.Lock()
	room := h.rooms[client.roomID]
	if room == nil || client.roomID == 0 || !client.joined {
		h.mu.Unlock()
		return
	}
	switch room.state {
	case "loading":
		if roomSlotOf(room, client) < 0 {
			h.mu.Unlock()
			return
		}
		if room.ready == nil {
			room.ready = make(map[int64]bool)
		}
		if room.ready[client.id] {
			h.mu.Unlock()
			return
		}
		room.ready[client.id] = true
		ready := len(room.ready)
		total := room.humanCount
		log.Printf("[WS] loading room=%d ready=%d/%d", room.id, ready, total)
		if total > 0 && ready >= total {
			begin, beginClients, hostChanged = h.beginRoomLocked(room)
			begun = true
		} else {
			loading = wsOutgoing{Type: "match_loading", RoomID: room.id, Ready: ready, ReadyTotal: total}
		}
	case "live":
		if !client.latePending {
			h.mu.Unlock()
			return
		}
		takeoverOwn, takeoverOthers, takeoverBots, hostChanged = h.takeoverBotLocked(room, client)
	}
	h.mu.Unlock()

	if hostChanged != nil {
		h.broadcastRoom(client.roomID, 0, *hostChanged)
	}
	if begun {
		h.sendToClients(beginClients, begin)
		return
	}
	if takeoverBots != nil {
		h.broadcastRoom(client.roomID, client.id, *takeoverBots)
	}
	if takeoverOthers != nil {
		h.broadcastRoom(client.roomID, client.id, *takeoverOthers)
	}
	if takeoverOwn != nil {
		client.sendJSON(*takeoverOwn)
		return
	}
	if loading.Type != "" {
		h.broadcastRoom(client.roomID, 0, loading)
	}
}

// takeoverBotLocked gives a late human back the slot a bot has been playing.
// The bot's live HP, position and cooldowns are copied into the client, so the
// fight continues exactly where the bot was, with the human's own nickname and
// class. Returns the packet for the late client, the one for everybody else and
// the refreshed bot roster. joinMatchmaking also uses it for an explicit resume
// that takes over the account's old late entry from another socket.
func (h *wsHub) takeoverBotLocked(room *wsRoom, client *wsClient) (*wsOutgoing, *wsOutgoing, *wsOutgoing, *wsOutgoing) {
	slot := client.lateSlot
	if slot < 0 || slot >= roomSlots || room.players[slot] != nil {
		return nil, nil, nil, nil
	}
	bot := room.bots[slot]
	if bot == nil {
		return nil, nil, nil, nil
	}
	now := time.Now()
	client.team = slot / 3
	client.class = clampClass(client.class)
	client.alive = bot.alive
	client.maxHP = bot.maxHP
	client.hp = bot.hp
	client.hpTick = maxInt64(bumpHPTick(&bot.hpTick), client.hpTick)
	client.attackDamage = bot.attackDamage
	client.x, client.y, client.z, client.rotation = bot.x, bot.y, bot.z, bot.rotation
	client.hasState = true
	client.lastSeen = now
	client.lastMoved = now
	if bot.lastAttacks != nil {
		client.lastAttacks = bot.lastAttacks
	}
	if bot.castHits != nil {
		client.castHits = bot.castHits
	}
	if !bot.alive {
		client.diedAt = bot.deadSince
		if client.diedAt.IsZero() {
			client.diedAt = now
		}
	}
	room.players[slot] = client
	room.bots[slot] = nil
	delete(room.late, client.id)
	client.latePending = false
	client.lateSlot = 0
	var hostChanged *wsOutgoing
	if room.hostID == 0 {
		room.hostID = client.id
		hostChanged = &wsOutgoing{Type: "host_changed", RoomID: room.id, ID: room.hostID, HostID: room.hostID}
	}
	log.Printf("[WS] takeover room=%d player=%d slot=%d bot=%d hp=%.0f", room.id, client.id, slot, bot.id, client.hp)
	class := clampClass(client.class)
	team := slot / 3
	botRoster := wsOutgoing{Type: "bot_roster", RoomID: room.id, Bots: botSnapshotsLocked(room)}
	others := wsOutgoing{
		Type:         "player_takeover",
		ID:           client.id,
		AccountID:    client.playerID,
		RoomID:       room.id,
		Name:         client.name,
		Class:        class,
		Team:         team,
		Slot:         slot,
		X:            client.x,
		Y:            client.y,
		Z:            client.z,
		Rotation:     client.rotation,
		HP:           client.hp,
		MaxHP:        client.maxHP,
		AttackDamage: client.attackDamage,
		Alive:        client.alive,
		BotID:        bot.id,
		SkinID:       client.skinID,
		DarkSkinID:   client.darkSkinID,
		WeaponID:     client.weaponID,
		ShieldID:     client.shieldID,
	}
	own := wsOutgoing{
		Type:            "match_takeover",
		ID:              client.id,
		AccountID:       client.playerID,
		RoomID:          room.id,
		HostID:          room.hostID,
		Name:            client.name,
		Class:           class,
		Team:            team,
		Slot:            slot,
		X:               client.x,
		Y:               client.y,
		Z:               client.z,
		Rotation:        client.rotation,
		HP:              client.hp,
		MaxHP:           client.maxHP,
		AttackDamage:    client.attackDamage,
		Alive:           client.alive,
		BotID:           bot.id,
		BotDifficulty:   room.botDifficulty,
		MatchPlayers:    liveRosterLocked(room),
		MatchTimeLeftMS: maxInt64(0, time.Until(room.matchEndsAt).Milliseconds()),
		SkinID:          client.skinID,
		DarkSkinID:      client.darkSkinID,
		WeaponID:        client.weaponID,
		ShieldID:        client.shieldID,
		// A takeover is a late start, not a continuation of the local clock:
		// the client waits (start_at_ms - server_now_ms) milliseconds and
		// counts down like a normal match_begin. Both values come from the
		// same `now`, so the window is exact.
		StartAtMS:   now.Add(lateMatchBeginDelay).UnixMilli(),
		ServerNowMS: now.UnixMilli(),
	}
	return &own, &others, &botRoster, hostChanged
}

func (h *wsHub) updateState(client *wsClient, message wsIncoming) {
	if !finite(message.X) || !finite(message.Y) || !finite(message.Z) || !finite(message.Rotation) {
		return
	}
	h.mu.Lock()
	room := h.rooms[client.roomID]
	if room == nil || room.state != "live" || client.roomID == 0 || client.latePending {
		h.mu.Unlock()
		return
	}
	now := time.Now()
	moved := math.Abs(message.X-client.x) > crystalCarrierMoveEpsilon ||
		math.Abs(message.Z-client.z) > crystalCarrierMoveEpsilon
	client.x = message.X
	client.y = message.Y
	client.z = message.Z
	client.rotation = message.Rotation
	client.hasState = true
	// A state packet proves the client is running; a real displacement proves
	// it is actually playing. The carried-shard watchdog reads both.
	client.lastSeen = now
	if moved {
		client.lastMoved = now
	}
	if client.alive && client.maxHP > 0.0 {
		if client.lastRegen.IsZero() {
			client.lastRegen = now
		}
		elapsed := now.Sub(client.lastRegen).Seconds()
		if elapsed > 0.0 {
			if elapsed > 1.0 {
				// A short packet gap must not delete the regen for the whole
				// period: cap the step but keep healing.
				elapsed = 1.0
			}
			rate := 10.0
			if client.bought != nil && client.bought["revival_talisman"] {
				rate += 10.0
			}
			// The client owns bush stealth and the mage blessing, so it sends
			// the effective regen multiplier. Without it the server healed at
			// 10 HP/s while the player's bar showed 20-40 HP/s and every 1 Hz
			// sync pulled it back down.
			regenMultiplier := 1.0
			if finite(message.Regen) && message.Regen > 1.0 {
				regenMultiplier = math.Min(message.Regen, 4.0)
			}
			baseZ := 28.0
			if client.team == 1 {
				baseZ = -28.0
			}
			if math.Hypot(client.x, client.z-baseZ) <= 6.5 {
				// Base: 100 HP/s after three seconds of standing. Damage
				// resets the timer; leaving the base resets it to zero.
				if client.baseStandSince.IsZero() {
					client.baseStandSince = now
				}
				if now.Sub(client.baseStandSince) >= 3*time.Second {
					client.hp = math.Min(client.maxHP, client.hp+100.0*elapsed)
				}
			} else {
				client.baseStandSince = time.Time{}
				if client.lastDamaged.IsZero() || now.Sub(client.lastDamaged) >= 5*time.Second {
					client.hp = math.Min(client.maxHP, client.hp+rate*regenMultiplier*elapsed)
				}
			}
		}
		client.lastRegen = now
	}
	targets := roomClientsLocked(room, client.id)
	syncDue := time.Since(client.lastSync) >= time.Second
	if syncDue {
		client.lastSync = time.Now()
	}
	// A fresh state sample is a new HP revision: every state packet is a
	// complete snapshot, so a client that has already applied a newer sample
	// must not be dragged back by an older one in flight.
	stateTick := bumpHPTick(&client.hpTick)
	syncTick := int64(0)
	if syncDue {
		syncTick = bumpHPTick(&client.hpTick)
	}
	syncMessage := wsOutgoing{
		Type:            "sync",
		ID:              client.id,
		RoomID:          room.id,
		HP:              client.hp,
		MaxHP:           client.maxHP,
		Alive:           client.alive,
		Tick:            syncTick,
		Score0:          room.score[0],
		Score1:          room.score[1],
		SuddenDeath:     room.suddenDeath,
		MatchTimeLeftMS: maxInt64(0, time.Until(room.matchEndsAt).Milliseconds()),
	}
	// Keep the carried shard glued to its carrier: a fallback drop must land at
	// the point the carrier actually reached, not at the pickup point.
	if room.crystal != nil && room.crystal.State == "carried" && room.crystal.CarrierID == client.id {
		room.crystal.X = clampArenaX(client.x)
		room.crystal.Z = clampArenaZ(client.z)
		room.crystal.Y = 0.5
	}
	crystalMoved := h.sweepCrystalLocked(room, now)
	stateX, stateY, stateZ, stateRot := client.x, client.y, client.z, client.rotation
	stateHP, stateMaxHP, stateAlive := client.hp, client.maxHP, client.alive
	roomID := room.id
	// A dropped crystal_state has no other repair path: the shard would stay
	// on the ground (or on a corpse) for every later client until the next
	// pickup/drop. The 1 Hz sync carries a cheap heartbeat as well.
	var crystalHeartbeat *wsCrystalState
	if syncDue && room.crystal != nil {
		c := *room.crystal
		crystalHeartbeat = &c
	}
	h.mu.Unlock()
	h.sendToClients(targets, wsOutgoing{
		Type:       "state",
		ID:         client.id,
		RoomID:     roomID,
		Class:      client.class,
		Team:       client.team,
		X:          stateX,
		Y:          stateY,
		Z:          stateZ,
		Rotation:   stateRot,
		HP:         stateHP,
		MaxHP:      stateMaxHP,
		Alive:      stateAlive,
		Tick:       stateTick,
		SkinID:     client.skinID,
		DarkSkinID: client.darkSkinID,
		WeaponID:   client.weaponID,
		ShieldID:   client.shieldID,
		Animation:  truncateText(message.Animation, 24),
		Buff:       blessingRemainingLocked(room, client.team),
		CritBuff:   critBuffSeconds(message.CritBuff),
	})
	if syncDue {
		client.sendJSON(syncMessage)
	}
	if crystalHeartbeat != nil {
		// A distinct type: this is a repair snapshot, not a pickup/deliver
		// event, so event-only handlers keep their existing behaviour.
		client.sendJSON(wsOutgoing{
			Type:    "crystal_sync",
			RoomID:  roomID,
			Crystal: crystalHeartbeat,
		})
	}
	if crystalMoved != nil {
		h.broadcastRoom(roomID, 0, wsOutgoing{
			Type:    "crystal_state",
			RoomID:  roomID,
			Crystal: crystalMoved,
		})
	}
}

func (h *wsHub) relayAttack(client *wsClient, message wsIncoming) {
	attackType := strings.TrimSpace(message.AttackType)
	if attackType == "" {
		attackType = "auto"
	}
	if len([]rune(attackType)) > 32 {
		attackType = string([]rune(attackType)[:32])
	}
	h.mu.Lock()
	room := h.rooms[client.roomID]
	if room == nil || room.state != "live" {
		h.mu.Unlock()
		return
	}
	sourceID := client.id
	if message.SourceID < 0 {
		// The host relays a cast/animation event of one of its bots; guests
		// only know that bot by its negative id. A guest may not speak for a
		// bot, and the bot has to exist in this room.
		if room.hostID != client.id || findRoomBotLocked(room, message.SourceID) == nil {
			h.mu.Unlock()
			return
		}
		sourceID = message.SourceID
	} else if message.SourceID > 0 && message.SourceID != client.id {
		h.mu.Unlock()
		return
	}
	targets := roomClientsLocked(room, client.id)
	h.mu.Unlock()
	h.sendToClients(targets, wsOutgoing{
		Type:       "attack",
		ID:         sourceID,
		SourceID:   sourceID,
		TargetID:   message.TargetID,
		AttackType: attackType,
		X:          message.X,
		Y:          message.Y,
		Z:          message.Z,
		Rotation:   message.Rotation,
	})
}

// blessingRemainingLocked reports the team's remaining Golden Blessing in
// seconds (0 when the team has none). It must be called under h.mu: the
// deadline lives in the room and is refreshed by relayBlessing.
func blessingRemainingLocked(room *wsRoom, team int) float64 {
	if room == nil || team < 0 || team > 1 {
		return 0
	}
	until := room.blessingUntil[team]
	if until.IsZero() {
		return 0
	}
	remaining := time.Until(until).Seconds()
	if remaining <= 0 {
		return 0
	}
	return math.Min(remaining, goldenBlessingDuration)
}

// critBuffMaxSeconds caps a mirrored crit buff/channel. The longest real one
// is the 3 s warrior buff; the cap only stops a forged value from keeping the
// puppet's ring forever. Purely cosmetic.
const critBuffMaxSeconds = 5.0

func critBuffSeconds(seconds float64) float64 {
	if !finite(seconds) || seconds <= 0 {
		return 0
	}
	return math.Min(seconds, critBuffMaxSeconds)
}

func critBuffUntil(seconds float64) time.Time {
	capped := critBuffSeconds(seconds)
	if capped <= 0 {
		return time.Time{}
	}
	return time.Now().Add(time.Duration(capped * float64(time.Second)))
}

func critBuffRemaining(until time.Time) float64 {
	if until.IsZero() {
		return 0
	}
	remaining := time.Until(until).Seconds()
	if remaining <= 0 {
		return 0
	}
	return math.Min(remaining, critBuffMaxSeconds)
}

// relayBlessing mirrors the fairy's client-simulated Golden Blessing. The
// ability itself stays client-side (it only changes the outgoing damage
// multiplier, no HP), but every other client needs the cast to bless its own
// player/bots and RemotePlayer puppets. The server validates that the caster is
// really a living fairy (the sender itself, or a bot owned by the host), takes
// the team from that caster and caps the duration, so a forged packet cannot
// buff the enemy team or last longer than the real ultimate. The deadline is
// kept in the room: state/bot_states repeat the remaining seconds, which
// repairs a lost packet and covers a client that joined mid-buff.
func (h *wsHub) relayBlessing(client *wsClient, message wsIncoming) {
	if !finite(message.Duration) || message.Duration <= 0 {
		return
	}
	duration := math.Min(message.Duration, goldenBlessingDuration)
	h.mu.Lock()
	room := h.rooms[client.roomID]
	if room == nil || room.state != "live" {
		h.mu.Unlock()
		return
	}
	sourceID := message.SourceID
	team := client.team
	switch {
	case sourceID == 0 || sourceID == client.id:
		// The sender casts its own fairy ultimate. Liveness is the caster's:
		// for a bot cast `client` is only the host, and a dead host must still
		// be able to bless through a living bot (checked below).
		if client.class != 2 || !client.alive {
			h.mu.Unlock()
			return
		}
		sourceID = client.id
		team = client.team
	case sourceID < 0 && room.hostID == client.id:
		// The host casts on behalf of one of its fairy bots; the bot may be on
		// either team and the blessing must use the bot's team, not the host's.
		bot := findRoomBotLocked(room, sourceID)
		if bot == nil || bot.class != 2 || !bot.alive {
			h.mu.Unlock()
			return
		}
		team = bot.team
	default:
		h.mu.Unlock()
		return
	}
	deadline := time.Now().Add(time.Duration(duration * float64(time.Second)))
	if deadline.After(room.blessingUntil[team]) {
		room.blessingUntil[team] = deadline
	}
	buff := blessingRemainingLocked(room, team)
	roomID := room.id
	targets := roomClientsLocked(room, client.id)
	h.mu.Unlock()
	h.sendToClients(targets, wsOutgoing{
		Type:     "blessing",
		ID:       sourceID,
		RoomID:   roomID,
		SourceID: sourceID,
		Team:     team,
		Duration: duration,
		Buff:     buff,
	})
}

func (h *wsHub) relayStats(client *wsClient, message wsIncoming) {
	if !finite(message.MaxHP) || message.MaxHP <= 0 {
		return
	}
	if !finite(message.HP) || message.HP < 0 || !finite(message.AttackDamage) || message.AttackDamage < 0 {
		return
	}
	h.mu.Lock()
	if _, exists := h.clients[client.id]; !exists {
		h.mu.Unlock()
		return
	}
	room := h.rooms[client.roomID]
	if room == nil {
		h.mu.Unlock()
		return
	}
	class := client.class
	if class < 0 || class >= len(classBaseHP) {
		class = 0
	}
	// The client may buy upgrades, but never declare arbitrary combat stats:
	// an unchecked stats packet used to allow 100000 HP / damage.
	maxCap := classBaseHP[class] * 1.6
	damageCap := classBaseDamage[class] * 2.5
	if message.MaxHP > maxCap || message.AttackDamage > damageCap {
		h.mu.Unlock()
		return
	}
	hp := math.Min(message.HP, message.MaxHP)
	// Combat stats are derived from the class and bought items; the packet's
	// values are ignored. The client's HP is not raised from this packet.
	client.maxHP, client.attackDamage = statsForClient(client)
	if client.hp > client.maxHP {
		client.hp = client.maxHP
	}
	hp = client.hp
	maxHP := client.maxHP
	attackDamage := client.attackDamage
	tick := bumpHPTick(&client.hpTick)
	targets := roomClientsLocked(room, client.id)
	h.mu.Unlock()
	h.sendToClients(targets, wsOutgoing{
		Type:         "stats",
		ID:           client.id,
		MaxHP:        maxHP,
		HP:           hp,
		AttackDamage: attackDamage,
		Tick:         tick,
		SkinID:       client.skinID,
		DarkSkinID:   client.darkSkinID,
		WeaponID:     client.weaponID,
		ShieldID:     client.shieldID,
	})
}

func (h *wsHub) relayHeal(client *wsClient, message wsIncoming) {
	if message.TargetID == 0 || !finite(message.Amount) || message.Amount <= 0 {
		return
	}
	amount := math.Min(message.Amount, 300)
	h.mu.Lock()
	room := h.rooms[client.roomID]
	if room == nil || room.state != "live" || !client.alive {
		h.mu.Unlock()
		return
	}
	// A dead healer used to keep allies immortal, and an unlimited packet rate
	// meant infinite healing. An AoE heal sends one packet per ally, so allow a
	// burst of 8 and refill 2 tokens per second.
	now := time.Now()
	if client.lastHeal.IsZero() {
		client.healTokens = 8.0
	} else {
		client.healTokens = math.Min(8.0, client.healTokens+now.Sub(client.lastHeal).Seconds()*2.0)
	}
	client.lastHeal = now
	if client.healTokens < 1.0 {
		h.mu.Unlock()
		return
	}
	client.healTokens -= 1.0
	var targetID int64
	var targetTick int64
	applied := 0.0
	if target := findRoomPlayerLocked(room, message.TargetID); target != nil {
		if !target.alive || target.team != client.team || target.maxHP <= 0 {
			h.mu.Unlock()
			return
		}
		before := target.hp
		target.hp = math.Min(target.maxHP, target.hp+amount)
		applied = target.hp - before
		targetID = target.id
		targetTick = bumpHPTick(&target.hpTick)
	} else if bot := findRoomBotLocked(room, message.TargetID); bot != nil {
		if !bot.alive || bot.team != client.team {
			h.mu.Unlock()
			return
		}
		before := bot.hp
		bot.hp = math.Min(bot.maxHP, bot.hp+amount)
		applied = bot.hp - before
		targetID = bot.id
		targetTick = bumpHPTick(&bot.hpTick)
	} else {
		h.mu.Unlock()
		return
	}
	if applied <= 0 {
		// Full HP already: don't send a +0 number or a fake heal. Refund the
		// token so a heal that raced a regen tick does not waste a cast.
		client.healTokens = math.Min(8.0, client.healTokens+1.0)
		h.mu.Unlock()
		return
	}
	// Include the healer: self-heal was applied only on the server, so the
	// local HP bar waited for the next 1 Hz sync and showed no +N at all.
	targets := roomClientsLocked(room, 0)
	roomID := room.id
	h.mu.Unlock()
	h.sendToClients(targets, wsOutgoing{
		Type:     "heal",
		ID:       client.id,
		RoomID:   roomID,
		SourceID: client.id,
		TargetID: targetID,
		Amount:   applied,
		Tick:     targetTick,
	})
}

func (h *wsHub) relayDeath(client *wsClient) {
	h.mu.Lock()
	room := h.rooms[client.roomID]
	if room == nil || room.state != "live" || !client.alive {
		h.mu.Unlock()
		return
	}
	// Death is server-owned. A client could otherwise drop the shard anywhere
	// for free while still at full HP.
	if client.hp > 0 {
		h.mu.Unlock()
		return
	}
	client.alive = false
	client.hp = 0
	client.diedAt = time.Now()
	tick := bumpHPTick(&client.hpTick)
	crystal := h.dropCrystalForLocked(room, client.id, client.x, client.z, "death")
	targets := roomClientsLocked(room, client.id)
	roomID := room.id
	h.mu.Unlock()
	h.sendToClients(targets, wsOutgoing{Type: "death", ID: client.id, RoomID: roomID, Tick: tick})
	if crystal != nil {
		h.broadcastRoom(roomID, 0, wsOutgoing{Type: "crystal_state", RoomID: roomID, Crystal: crystal})
	}
}

// Respawn timing is a client rule: scripts/game.gd respawn_delay_for waits
// 15 s plus 8 s scaled by the gold earned in the match (clamped to 2000), so a
// rich player waits longer. The server mirrors the same curve using the wallet,
// which is never larger than the gold the client has earned, so the gate can
// only ever be less strict than the client's own timer; it exists to reject a
// packet that arrived before any legal timer could finish.
const (
	respawnBaseDelay = 15.0
	respawnGoldBonus = 8.0
	respawnGoldScale = 2000.0
	// respawnDelaySlack absorbs the death packet's travel time (the client's
	// timer starts before the server sees the death) so a legitimate respawn is
	// never dropped, which would leave the hero dead on every other screen.
	respawnDelaySlack = 1 * time.Second
)

func respawnDelayFor(gold int) time.Duration {
	ratio := 0.0
	if gold > 0 {
		ratio = math.Min(float64(gold)/respawnGoldScale, 1.0)
	}
	return time.Duration((respawnBaseDelay + respawnGoldBonus*ratio) * float64(time.Second))
}

// botLifeAmuletMaxHP is the max HP a life amulet adds on the client. A bot whose
// max HP grew by that much spent 400 gold, which is the only bot purchase the
// server can observe.
const botLifeAmuletMaxHP = 150.0

// botRespawnDelayFor estimates how long the host keeps a dead bot down. Bots
// keep their own wallet on the host, and bot_states carries no gold, so the
// server cannot read "gold earned"; it uses the same 15 s + 8 s curve as the
// client with a deliberate lower bound:
//   - no visible purchase: 0 gold, i.e. the 15 s floor of the curve;
//   - a life amulet in the bot's max HP: at least the 400 gold it cost (16.6 s).
//
// Guessing low is the safe direction. The restore below also waits for the
// host's alive flag, so an estimate below the host's own timer can never wake a
// bot the host still keeps dead; an estimate above it would leave the bot
// frozen (untargetable, unable to attack) until the server caught up.
func botRespawnDelayFor(bot *wsBot) time.Duration {
	if bot == nil {
		return respawnDelayFor(0)
	}
	earned := 0
	if bot.maxHP >= bot.baseMaxHP+botLifeAmuletMaxHP-0.5 {
		earned = matchItemPrices["life_amulet"]
	}
	return respawnDelayFor(earned)
}

func (h *wsHub) relayRespawn(client *wsClient, message wsIncoming) {
	if !finite(message.X) || !finite(message.Y) || !finite(message.Z) || !finite(message.Rotation) {
		return
	}
	h.mu.Lock()
	room := h.rooms[client.roomID]
	if room == nil || room.state != "live" {
		h.mu.Unlock()
		return
	}
	// Respawn is only legal after a real death and after a minimum delay;
	// otherwise a live player could teleport home with a full health bar.
	if client.alive {
		h.mu.Unlock()
		return
	}
	deadFor := time.Since(client.diedAt)
	// The client owns the respawn timer (15 s + 8 s scaled by gold, see
	// respawnDelayFor). The server still refuses a respawn that arrives sooner
	// than that timer could have finished, so a modified client cannot skip the
	// wait. The slack covers the death packet's travel time: the client starts
	// its timer the moment it dies, the server starts counting when the packet
	// arrives.
	if client.diedAt.IsZero() || deadFor < respawnDelayFor(client.gold)-respawnDelaySlack {
		h.mu.Unlock()
		return
	}
	client.alive = true
	client.hp = client.maxHP
	client.diedAt = time.Time{}
	client.lastDamaged = time.Time{}
	client.lastRegen = time.Now()
	client.x = clampArenaX(message.X)
	client.y = message.Y
	client.z = clampArenaZ(message.Z)
	client.rotation = message.Rotation
	client.hasState = true
	tick := bumpHPTick(&client.hpTick)
	x, y, z, rotation := client.x, client.y, client.z, client.rotation
	targets := roomClientsLocked(room, client.id)
	roomID := room.id
	h.mu.Unlock()
	h.sendToClients(targets, wsOutgoing{
		Type:     "respawn",
		ID:       client.id,
		RoomID:   roomID,
		X:        x,
		Y:        y,
		Z:        z,
		Rotation: rotation,
		Tick:     tick,
	})
}

type wsCombatant struct {
	id           int64
	class        int
	team         int
	alive        bool
	hp           float64
	maxHP        float64
	attackDamage float64
	x            float64
	y            float64
	z            float64
	rotation     float64
	hasState     bool
	lastAttacks  map[string]time.Time
	castHits     map[string]map[int64]time.Time
	client       *wsClient
	bot          *wsBot
}

// sanitizeBotSkinID bounds a host's cosmetic choice to the ids the shipped
// client catalogue can render. 0 is the plain class body and must also be what
// every unknown/manipulated value becomes; the server never invents a skin.
func sanitizeBotSkinID(id int) int {
	if id < 1 || id > botSkinMax {
		return 0
	}
	return id
}

// sanitizeCosmeticGearID bounds a relayed weapon/shield id. The server does not
// own the item catalogue; it only refuses negative or absurd values so a
// hostile packet cannot smuggle arbitrary numbers to every client. 0 stays
// "no bought item" and the client still validates the id against its catalogue.
func sanitizeCosmeticGearID(id int) int {
	if id < 1 || id > 9999 {
		return 0
	}
	return id
}

func (h *wsHub) relayBotStates(client *wsClient, message wsIncoming) {
	if len(message.Bots) == 0 || len(message.Bots) > botStateBotLimit {
		return
	}
	h.mu.Lock()
	room := h.rooms[client.roomID]
	if room == nil || room.state != "live" || room.hostID != client.id {
		h.mu.Unlock()
		return
	}
	changed := false
	var crystalOut *wsCrystalState
	now := time.Now()
	for _, state := range message.Bots {
		bot := findRoomBotLocked(room, state.ID)
		if bot == nil {
			continue
		}
		if !finite(state.X) || !finite(state.Y) || !finite(state.Z) || !finite(state.Rotation) {
			continue
		}
		if math.Abs(state.X) > 1000 || math.Abs(state.Z) > 1000 {
			continue
		}
		// Feed the 5-second heartbeat: a bot whose relayed position or
		// facing changed is "moving". Repeated moved=0 lines are how a
		// frozen host shows up in the production log.
		if !bot.movedSinceLog &&
			(math.Abs(state.X-bot.x) > 0.01 || math.Abs(state.Y-bot.y) > 0.01 ||
				math.Abs(state.Z-bot.z) > 0.01 || math.Abs(state.Rotation-bot.rotation) > 0.01) {
			bot.movedSinceLog = true
		}
		// The shard watchdog reads these: a snapshot proves the bot was
		// simulated, a displaced snapshot proves it actually played.
		bot.lastSeen = now
		if math.Abs(state.X-bot.x) > crystalCarrierMoveEpsilon ||
			math.Abs(state.Z-bot.z) > crystalCarrierMoveEpsilon {
			bot.lastMoved = now
		}
		bot.x = state.X
		bot.y = state.Y
		bot.z = state.Z
		bot.rotation = state.Rotation
		bot.animation = truncateText(state.Animation, 24)
		bot.critUntil = critBuffUntil(state.CritBuff)
		// Cosmetic only: the host owns the choice, the server just bounds it to
		// the ids the shipped client catalogue knows (1..7). Anything else is
		// the plain body. No gameplay field depends on it.
		bot.skinID = sanitizeBotSkinID(state.SkinID)
		// A bot carrying the shard must move its carried position with it, or
		// a fallback drop lands where the bot picked the shard up.
		if room.crystal != nil && room.crystal.State == "carried" && room.crystal.CarrierID == bot.id {
			room.crystal.X = clampArenaX(state.X)
			room.crystal.Z = clampArenaZ(state.Z)
			room.crystal.Y = 0.5
		}
		// Every snapshot below is a fresh HP sample for this bot, so give it
		// a new revision; a snapshot created before a confirmed hit must lose
		// against the hit's revision on the client.
		bumpHPTick(&bot.hpTick)
		// The host owns bot shop purchases. When a bot buys "+150 max HP",
		// accept the new maximum (with a cap) and mirror the heal, otherwise
		// the next server snapshot pulled the bot back to its old max HP.
		if finite(state.MaxHP) && state.MaxHP > bot.maxHP {
			class := clampClass(bot.class)
			maxAllowed := classBaseHP[class] * 1.6
			if state.MaxHP <= maxAllowed {
				delta := state.MaxHP - bot.maxHP
				bot.maxHP = state.MaxHP
				if bot.alive {
					bot.hp = math.Min(bot.maxHP, bot.hp+delta)
				}
			}
		}
		if bot.alive && !state.Alive {
			// The host saw the bot die (a local DoT, an environment kill, or
			// a hit the server did not confirm). Accept the death so a bot
			// carrying the shard cannot leave it stuck in "carried".
			bot.hp = 0
			bot.alive = false
			bot.deadSince = now
			if crystal := h.dropCrystalForLocked(room, bot.id, bot.x, bot.z, "death"); crystal != nil {
				crystalOut = crystal
			}
			changed = true
			continue
		}
		if bot.alive {
			if bot.lastRegen.IsZero() {
				bot.lastRegen = now
			}
			elapsed := now.Sub(bot.lastRegen).Seconds()
			if elapsed > 0.0 {
				if elapsed > 1.0 {
					elapsed = 1.0
				}
				baseZ := 28.0
				if bot.team == 1 {
					baseZ = -28.0
				}
				if math.Hypot(bot.x, bot.z-baseZ) <= 6.5 {
					if bot.baseStandSince.IsZero() {
						bot.baseStandSince = now
					}
					if now.Sub(bot.baseStandSince) >= 3*time.Second {
						bot.hp = math.Min(bot.maxHP, bot.hp+100.0*elapsed)
					}
				} else {
					bot.baseStandSince = time.Time{}
					if bot.lastDamaged.IsZero() || now.Sub(bot.lastDamaged) >= 5*time.Second {
						bot.hp = math.Min(bot.maxHP, bot.hp+10.0*elapsed)
					}
				}
			}
			bot.lastRegen = now
		}
		if !bot.alive && state.Alive && !bot.deadSince.IsZero() && now.Sub(bot.deadSince) >= botRespawnDelayFor(bot) {
			// The host's respawn timer won. The server restores the bot and
			// broadcasts the new HP to every client. The gate matches the
			// client's 15-23 s curve: a flat 1.5 s here used to race the host,
			// so the server declared the bot alive while the host still had it
			// dead (and re-killed it on the next snapshot).
			bot.hp = bot.maxHP
			bot.alive = true
			bot.deadSince = time.Time{}
			bot.baseStandSince = now
			bot.lastRegen = now
		}
		changed = true
	}
	// The host's snapshots are the only traffic a room of bots produces; run
	// the shard watchdog here too so a stalled bot carrier still loses it.
	if swept := h.sweepCrystalLocked(room, now); swept != nil {
		crystalOut = swept
		changed = true
	}
	if !changed {
		h.mu.Unlock()
		return
	}
	roomID := room.id
	snapshots := botSnapshotsLocked(room)
	// Include the host: it applies the server's HP to its local bots.
	targets := roomClientsLocked(room, 0)
	h.mu.Unlock()
	h.sendToClients(targets, wsOutgoing{
		Type:   "bot_states",
		RoomID: roomID,
		Bots:   snapshots,
	})
	if crystalOut != nil {
		h.broadcastRoom(roomID, 0, wsOutgoing{
			Type:    "crystal_state",
			RoomID:  roomID,
			Crystal: crystalOut,
		})
	}
}

// The base shield is a hard rule: a defender standing on their own base cannot
// be damaged. It used to exist only in the local client, so network attacks
// ignored it completely.
func underBaseShield(team int, x, z float64) bool {
	baseZ := 28.0
	if team == 1 {
		baseZ = -28.0
	}
	return math.Hypot(x, z-baseZ) <= 4.9
}

func (h *wsHub) handleAttackIntent(client *wsClient, message wsIncoming) {
	skill := normalizeSkill(message.Skill)
	h.mu.Lock()
	room := h.rooms[client.roomID]
	if room == nil || room.state != "live" {
		h.mu.Unlock()
		return
	}
	// casterID is the attacker this intent named: resolved when possible, the
	// raw client value otherwise. It rides back on attack_denied so the sender
	// can tell its own refusal from a bot it simulates for somebody else.
	casterID := message.SourceID
	var source *wsCombatant
	switch {
	case casterID == 0 || casterID == client.id:
		// The caster is this very socket's player. This branch must stay
		// independent of room.hostID: after a takeover or a host migration the
		// room host may be another client, and that used to turn the sender's
		// own legitimate cast into an "invalid_source" denial.
		source = combatantFromClient(client)
		casterID = client.id
	case casterID < 0 && room.hostID == client.id:
		// The room host casts for one of the bots it simulates.
		if bot := findRoomBotLocked(room, casterID); bot != nil {
			source = combatantFromBot(bot)
		}
	case casterID > 0 && findRoomPlayerLocked(room, casterID) == nil:
		// A positive id that names nobody in this room is a stale id of the
		// sender itself: a reconnect gives the socket a new id while the scene
		// still names the old one. Credit the sender instead of refusing a real
		// cast - the hit still uses the sender's own position, stats and
		// cooldowns, so this cannot be used to cast for another hero.
		log.Printf("[WS] attack source=%d unknown room=%d client=%d, using sender", casterID, room.id, client.id)
		source = combatantFromClient(client)
		casterID = client.id
	}
	now := time.Now()
	botHitAt, botHitInFlight := botInFlightHit(source, message.CastAgeMS, now)
	if source == nil || (!source.alive && !botHitInFlight) {
		// A negative source that does not resolve is a stale bot cast: the
		// sender still simulates a body the server no longer has (a takeover
		// replaced it) or it still believes it is the host (a role move the
		// client missed). Denying alone leaves the client believing it, and a
		// stuck host then repeats the same refused cast for every bot tick
		// (the field log: hundreds of "source=-2 reason=invalid_source").
		// Tell the sender the authoritative role/roster once, then refuse.
		// A dead bot (source != nil) is usually a normal one-frame race: the
		// client already knows it died, so it needs no correction. One case is
		// not a race but a real hit: a bot's projectile that left before the
		// server learned of the death and landed after it (see
		// botInFlightHit). That hit is applied below instead of being refused.
		var correction *wsOutgoing
		if source == nil && message.SourceID < 0 {
			correction = h.attackSourceCorrectionLocked(room, client)
		}
		detail := "source=dead"
		switch {
		case source == nil && message.SourceID < 0 && room.hostID != client.id:
			detail = fmt.Sprintf("source=bot_foreign_host host_id=%d", room.hostID)
		case source == nil && message.SourceID < 0:
			detail = "source=bot_unknown"
		case source != nil && source.bot != nil && !source.bot.deadSince.IsZero():
			detail = fmt.Sprintf("source=bot_dead dead_ms=%d", time.Since(source.bot.deadSince).Milliseconds())
		}
		h.mu.Unlock()
		if correction != nil {
			client.sendJSON(*correction)
		}
		denyAttack(client, casterID, message.TargetID, skill, "invalid_source", detail)
		return
	}
	target := findCombatantLocked(room, message.TargetID)
	if target == nil || target.id == source.id || target.team == source.team || !target.alive {
		h.mu.Unlock()
		denyAttack(client, casterID, message.TargetID, skill, "invalid_target")
		return
	}
	if underBaseShield(target.team, target.x, target.z) {
		h.mu.Unlock()
		denyAttack(client, casterID, message.TargetID, skill, "base_shield",
			fmt.Sprintf("target=(%.1f,%.1f) source=(%.1f,%.1f)", target.x, target.z, source.x, source.z))
		return
	}
	if !inAttackRange(source, target, skill) {
		h.mu.Unlock()
		denyAttack(client, casterID, message.TargetID, skill, "out_of_range",
			fmt.Sprintf("distance=%.2f limit=%.2f", math.Hypot(source.x-target.x, source.z-target.z), attackRangeLimit(source.class, skill)))
		return
	}
	if !skillAllowedForClass(source.class, skill) {
		h.mu.Unlock()
		denyAttack(client, casterID, message.TargetID, skill, "invalid_skill")
		return
	}
	castAt := attackCastAt(source, skill, message.CastAgeMS, now)
	if botHitInFlight {
		// The bot is already dead on the server, but this shot left before the
		// death snapshot did. Its own cast time is the honest clock for the
		// cooldown check, and the age can be a full projectile flight (up to
		// the bot death grace), longer than maxAutoCastAge.
		castAt = botHitAt
	}
	var traceElapsed time.Duration
	if attackTrace {
		if last, ok := source.lastAttacks[skill]; ok {
			traceElapsed = time.Since(last)
		}
	}
	allowed := source.allowAttackAt(skill, target.id, castAt)
	if attackTrace {
		log.Printf("attack trace client=%d source=%d target=%d skill=%s elapsed_ms=%d cooldown_ms=%d cast_age_ms=%d accepted=%v",
			client.id, source.id, target.id, skill, traceElapsed.Milliseconds(),
			source.cooldownFor(skill).Milliseconds(), message.CastAgeMS, allowed)
	}
	if !allowed {
		h.mu.Unlock()
		denyAttack(client, casterID, message.TargetID, skill, "cooldown",
			cooldownShortfallDetail(source, skill, castAt))
		return
	}
	base := calculateDamageFor(source.attackDamage, source.class, skill)
	// The client sends its rolled hit (crit/buffs); the offline hit is ×2
	// outgoing. There is no 400 floor: any class used to send 400 per packet.
	damage := base * 2.0
	if finite(message.Amount) && message.Amount > 0 {
		cap := math.Max(base*2.0*2.6, 1.0)
		damage = math.Min(message.Amount, cap)
		damage = math.Round(damage*100) / 100
	}
	// The storm has its own ceiling: a forged 800-damage crit tick must not
	// pass even though the generic 2.6x roll cap would allow ~284.
	if skill == "ult_lightning_storm" && damage > mageUltDamageCap {
		damage = mageUltDamageCap
	}
	// Gentle-mode bots hit softer: the scale is relative to the normal
	// profile (rookie -50%, novice -25%) and is applied to the final validated
	// hit, so a forged high roll cannot bypass it.
	if source.bot != nil {
		damage *= botDamageScaleForRoom(room)
	}
	if target.client != nil {
		damage *= 1.0 - damageReductionFor(target.client)
	}
	stun := stunForSkill(skill)
	hpBefore := target.hp
	died := target.applyDamage(damage)
	// Daily quests count the damage the server actually applied: an overkill
	// hit cannot inflate the metric, and only a validated hit reaches here.
	if source.client != nil && damage > 0 {
		applied := math.Min(damage, math.Max(0, hpBefore))
		source.client.damageDealt += applied
	}
	if died && target.client != nil {
		target.client.deaths++
	}
	targetTick := int64(0)
	if target.client != nil {
		target.client.lastDamaged = time.Now()
		target.client.baseStandSince = time.Time{}
		targetTick = bumpHPTick(&target.client.hpTick)
	}
	if target.bot != nil {
		target.bot.lastDamaged = time.Now()
		target.bot.baseStandSince = time.Time{}
		targetTick = bumpHPTick(&target.bot.hpTick)
	}
	// Lifesteal is a server rule too: 15% of the confirmed hit returns as HP.
	var stealHeal float64
	stealTick := int64(0)
	if damage > 0 && source.client != nil && source.client.bought != nil && source.client.bought["vampire_fang"] {
		stealHeal = math.Min(damage*0.15, source.client.maxHP-source.client.hp)
		if stealHeal > 0 {
			source.client.hp += stealHeal
			stealTick = bumpHPTick(&source.client.hpTick)
		}
	}
	if died && source.client != nil {
		source.client.gold += 50
		source.client.killsDealt++
		source.client.sendJSON(wsOutgoing{Type: "gold", Gold: source.client.gold})
	}
	sourceID := source.id
	targetID := target.id
	roomID := room.id
	var crystal *wsCrystalState
	if died {
		switch {
		case target.bot != nil:
			crystal = h.dropCrystalForLocked(room, target.bot.id, target.bot.x, target.bot.z, "death")
		case target.client != nil:
			crystal = h.dropCrystalForLocked(room, target.client.id, target.client.x, target.client.z, "death")
		}
	}
	h.mu.Unlock()

	h.broadcastRoom(roomID, 0, wsOutgoing{
		Type:     "damage",
		ID:       sourceID,
		RoomID:   roomID,
		SourceID: sourceID,
		TargetID: targetID,
		Skill:    skill,
		Crit:     message.Crit,
		Stun:     stun,
		Amount:   damage,
		Tick:     targetTick,
	})
	if stealHeal > 0 {
		h.broadcastRoom(roomID, 0, wsOutgoing{
			Type:     "heal",
			ID:       sourceID,
			RoomID:   roomID,
			SourceID: sourceID,
			TargetID: sourceID,
			Amount:   stealHeal,
			Tick:     stealTick,
		})
	}
	if died {
		h.broadcastRoom(roomID, 0, wsOutgoing{Type: "death", ID: targetID, RoomID: roomID, SourceID: sourceID, Tick: targetTick})
		if crystal != nil {
			h.broadcastRoom(roomID, 0, wsOutgoing{Type: "crystal_state", RoomID: roomID, Crystal: crystal})
		}
	}
}

func (h *wsHub) relayShellState(client *wsClient, message wsIncoming) {
	if message.Shell == nil {
		return
	}
	state := *message.Shell
	if !finite(state.X) || !finite(state.Y) || !finite(state.Z) {
		return
	}
	h.mu.Lock()
	room := h.rooms[client.roomID]
	if room == nil || room.state != "live" || room.hostID != client.id {
		h.mu.Unlock()
		return
	}
	if room.shell == nil {
		room.shell = &wsShellState{}
	}
	if !finite(state.X) || !finite(state.Y) || !finite(state.Z) {
		h.mu.Unlock()
		return
	}
	state.X = clampArenaX(state.X)
	state.Z = clampArenaZ(state.Z)
	if state.Alive && !room.shell.Alive {
		// A stale "alive" packet sent before the host learned about the death
		// must not resurrect the old shell. SpawnID lets a genuinely new shell
		// start even immediately after a death; without it fall back to the
		// old 2 s guard.
		stale := false
		if state.SpawnID > 0 {
			stale = state.SpawnID <= room.shellSpawnID
		} else {
			stale = !room.shellDiedAt.IsZero() && time.Since(room.shellDiedAt) < 2*time.Second
		}
		if stale {
			state.Alive = false
		} else {
			if state.SpawnID > 0 {
				room.shellSpawnID = state.SpawnID
			}
			room.shell.HP = 1000
			room.shell.MaxHP = 1000
		}
	}
	room.shell.Alive = state.Alive
	room.shell.X = state.X
	room.shell.Y = state.Y
	room.shell.Z = state.Z
	room.shell.Phase = truncateText(state.Phase, 16)
	room.shell.Timer = state.Timer
	// Every broadcast must carry the current spawn id. The client drops
	// shell_state packets with an older id, so an echo without it left the
	// host's shell health bar frozen at full HP.
	room.shell.SpawnID = room.shellSpawnID
	shell := *room.shell
	roomID := room.id
	targets := roomClientsLocked(room, 0)
	h.mu.Unlock()
	h.sendToClients(targets, wsOutgoing{
		Type:   "shell_state",
		RoomID: roomID,
		Shell:  &shell,
	})
}

func (h *wsHub) handleShellAttack(client *wsClient, message wsIncoming) {
	if !finite(message.Amount) || message.Amount <= 0 {
		return
	}
	h.mu.Lock()
	room := h.rooms[client.roomID]
	if room == nil || room.state != "live" || room.shell == nil || !room.shell.Alive {
		h.mu.Unlock()
		return
	}
	var source *wsCombatant
	switch {
	case message.SourceID == 0 || message.SourceID == client.id:
		source = combatantFromClient(client)
	case message.SourceID < 0 && room.hostID == client.id:
		if bot := findRoomBotLocked(room, message.SourceID); bot != nil {
			source = combatantFromBot(bot)
		}
	}
	if source == nil || !source.alive || !source.hasState {
		h.mu.Unlock()
		return
	}
	distance := math.Hypot(source.x-room.shell.X, source.z-room.shell.Z)
	if distance > maxAttackRange(source.class, "shell")+1.5 {
		h.mu.Unlock()
		return
	}
	if !source.cooldownReady("shell") {
		h.mu.Unlock()
		return
	}
	// The shell is a PvE object; keep the legacy 800 cap so the shell kill
	// timing is unchanged. The PvP damage cap is enforced in handleAttackIntent.
	damage := math.Min(message.Amount, 800.0)
	// Gentle-mode bots damage the shell less as well; the 800 cap above still
	// bounds a forged packet.
	if source.bot != nil {
		damage *= botDamageScaleForRoom(room)
	}
	room.shell.HP = math.Max(0, room.shell.HP-damage)
	died := room.shell.HP <= 0
	if died {
		room.shell.Alive = false
	}
	shell := *room.shell
	var crystal *wsCrystalState
	if died {
		room.shellDiedAt = time.Now()
		teamGoldLocked(room, source.team, 100)
		if source.client != nil {
			source.client.shellsDestroyed++
		}
		if room.crystal == nil || room.crystal.State == "none" {
			room.crystal = &wsCrystalState{State: "ground", X: shell.X, Y: 0.5, Z: shell.Z, GroundSince: time.Now()}
			c := *room.crystal
			crystal = &c
		}
	}
	roomID := room.id
	sourceID := source.id
	spawnID := room.shellSpawnID
	targets := roomClientsLocked(room, 0)
	h.mu.Unlock()
	h.sendToClients(targets, wsOutgoing{
		Type:   "shell_state",
		RoomID: roomID,
		Shell:  &shell,
	})
	h.broadcastRoom(roomID, 0, wsOutgoing{
		Type:     "shell_damage",
		RoomID:   roomID,
		SourceID: sourceID,
		Amount:   damage,
	})
	if died {
		h.broadcastRoom(roomID, 0, wsOutgoing{
			Type:         "match_event",
			RoomID:       roomID,
			Event:        "shell_destroyed",
			Team:         source.team,
			SourceID:     sourceID,
			ShellSpawnID: spawnID,
		})
		if crystal != nil {
			h.broadcastRoom(roomID, 0, wsOutgoing{
				Type:    "crystal_state",
				RoomID:  roomID,
				Crystal: crystal,
			})
		}
	}
}

func (h *wsHub) handleBotDamage(client *wsClient, message wsIncoming) {
	if !finite(message.Amount) || message.Amount <= 0 || message.Amount > 800 {
		return
	}
	h.mu.Lock()
	room := h.rooms[client.roomID]
	if room == nil || room.state != "live" || room.hostID != client.id {
		h.mu.Unlock()
		return
	}
	bot := findRoomBotLocked(room, message.TargetID)
	if bot == nil || !bot.alive {
		h.mu.Unlock()
		return
	}
	bot.hp = math.Max(0, bot.hp-message.Amount)
	bot.lastDamaged = time.Now()
	bot.lastRegen = time.Now()
	bot.baseStandSince = time.Time{}
	died := bot.hp <= 0
	if died {
		bot.alive = false
		if bot.deadSince.IsZero() {
			bot.deadSince = time.Now()
		}
	}
	tick := bumpHPTick(&bot.hpTick)
	roomID := room.id
	targetID := bot.id
	var crystal *wsCrystalState
	if died {
		crystal = h.dropCrystalForLocked(room, bot.id, bot.x, bot.z, "death")
	}
	h.mu.Unlock()
	h.broadcastRoom(roomID, 0, wsOutgoing{
		Type:     "damage",
		RoomID:   roomID,
		TargetID: targetID,
		Skill:    "shell",
		Amount:   message.Amount,
		Tick:     tick,
	})
	if died {
		h.broadcastRoom(roomID, 0, wsOutgoing{Type: "death", ID: targetID, RoomID: roomID, Tick: tick})
		if crystal != nil {
			h.broadcastRoom(roomID, 0, wsOutgoing{Type: "crystal_state", RoomID: roomID, Crystal: crystal})
		}
	}
}

// The host simulates the shell; its PvE damage on remote humans must go through
// the server, otherwise guests are immune to the shell (it only knows heroes).
// Match shop prices. Keep in sync with SHOP_ITEMS in scripts/game.gd:
// the client draws the price and the server validates the same amount.
var matchItemPrices = map[string]int{
	"life_amulet":      400,
	"revival_talisman": 350,
	"titan_shell":      350,
	"power_glove":      400,
	"vampire_fang":     400,
	"agility_mark":     350,
	"wind_boots":       250,
	"hourglass":        350,
	"cleansing_charm":  250,
}

// bumpHPTick returns the next revision for one entity's HP/alive state.
// Callers hold h.mu, so revisions follow the same order as the HP changes.
func bumpHPTick(tick *int64) int64 {
	*tick = *tick + 1
	return *tick
}

// The server derives combat stats from the class and the purchased items, so a
// modified client cannot declare 100000 damage or HP.
func statsForClient(client *wsClient) (float64, float64) {
	class := clampClass(client.class)
	maxHP := classBaseHP[class]
	damage := classBaseDamage[class]
	if client.bought != nil {
		if client.bought["life_amulet"] {
			maxHP += 150
		}
		if client.bought["power_glove"] {
			damage += 25
		}
	}
	return maxHP, damage
}

func damageReductionFor(client *wsClient) float64 {
	if client != nil && client.bought != nil && client.bought["titan_shell"] {
		return 0.15
	}
	return 0
}

func stunForSkill(skill string) float64 {
	switch strings.ToLower(skill) {
	case "fear_ult", "stun", "stun_shot":
		return 1.5
	case "shadow_assassin":
		return 1.0
	case "root":
		return 2.0
	case "shell":
		return 1.0
	}
	return 0
}

func (combatant *wsCombatant) cooldownFor(skill string) time.Duration {
	cooldown := attackCooldownFor(combatant.class, skill)
	if combatant.client != nil && combatant.client.bought != nil {
		// hourglass is "+15% cooldown reduction" on abilities only. It used to
		// shorten the auto attack interval too, while the client kept its own
		// 750 ms/600 ms/1000 ms timer (the item is described as "-15% КД
		// скиллов" and hero.gd applies cooldown_reduction to ability_cds only).
		// The mismatch was invisible because 0.85x is strictly more permissive
		// than the client, so it never denied a hit; it only meant the item
		// silently did nothing for autos. Keep one rule on both sides: autos
		// follow the class interval, the item moves abilities.
		if combatant.client.bought["hourglass"] && strings.ToLower(skill) != "auto" {
			cooldown = time.Duration(float64(cooldown) * 0.85)
		}
		if combatant.client.bought["agility_mark"] && strings.ToLower(skill) == "auto" {
			cooldown = time.Duration(float64(cooldown) / 1.2)
		}
	}
	return cooldown
}

// Gold is a match-scoped currency. The server owns the ledger so a modified
// client cannot buy items it did not earn; the client still applies the item
// effect after the server confirms the purchase.
func teamGoldLocked(room *wsRoom, team int, amount int) {
	for _, player := range room.players {
		if player == nil || player.team != team {
			continue
		}
		player.gold += amount
		if player.gold < 0 {
			player.gold = 0
		}
		player.sendJSON(wsOutgoing{Type: "gold", Gold: player.gold})
	}
}

func (h *wsHub) handleCoinPickup(client *wsClient, message wsIncoming) {
	amount := int(math.Round(message.Amount))
	if amount <= 0 || amount > 5 {
		return
	}
	h.mu.Lock()
	room := h.rooms[client.roomID]
	if room == nil || room.state != "live" || !client.alive {
		h.mu.Unlock()
		return
	}
	now := time.Now()
	if client.lastCoin.IsZero() {
		client.coinTokens = 6
	} else {
		client.coinTokens = math.Min(6, client.coinTokens+now.Sub(client.lastCoin).Seconds()*6)
	}
	client.lastCoin = now
	if client.coinTokens < float64(amount) {
		h.mu.Unlock()
		return
	}
	client.coinTokens -= float64(amount)
	client.gold += amount
	gold := client.gold
	h.mu.Unlock()
	client.sendJSON(wsOutgoing{Type: "gold", Gold: gold})
}

// The host owns the fountain coins. It sends a full list (spawn, pickup,
// respawn) and the server only relays it to the guests: no coin state is
// stored here, and a guest's coin_state is ignored so a modified client cannot
// erase or duplicate coins for the room.
func (h *wsHub) handleCoinState(client *wsClient, message wsIncoming) {
	debug := os.Getenv("THREE_SKIES_COIN_DEBUG") != ""
	h.mu.Lock()
	room := h.rooms[client.roomID]
	if room == nil || room.state != "live" || room.hostID != client.id {
		if debug {
			roomID, hostID := int64(0), int64(0)
			roomState := ""
			if room != nil {
				roomID, hostID, roomState = room.id, room.hostID, room.state
			}
			log.Printf("coin_state rejected from=%d room=%d host=%d state=%q coins=%d",
				client.id, roomID, hostID, roomState, len(message.Coins))
		}
		h.mu.Unlock()
		return
	}
	roomID := room.id
	targets := roomClientsLocked(room, client.id)
	h.mu.Unlock()
	if debug {
		log.Printf("coin_state relay from=%d room=%d guests=%d coins=%d picks=%d",
			client.id, roomID, len(targets), len(message.Coins), len(message.Picks))
	}
	if len(targets) == 0 {
		return
	}
	coins := make([]wsCoinState, 0, min(len(message.Coins), 64))
	for _, coin := range message.Coins {
		if len(coins) >= 64 {
			break
		}
		if coin.ID <= 0 || !finite(coin.X) || !finite(coin.Z) {
			continue
		}
		value := coin.Value
		if value <= 0 || value > 5 {
			value = 1
		}
		coins = append(coins, wsCoinState{
			ID:    coin.ID,
			X:     clampArenaX(coin.X),
			Z:     clampArenaZ(coin.Z),
			Value: value,
		})
	}
	picks := make([]wsCoinPick, 0, min(len(message.Picks), 32))
	for _, pick := range message.Picks {
		if len(picks) >= 32 {
			break
		}
		if pick.ID <= 0 || pick.By == 0 || pick.Value <= 0 || pick.Value > 5 {
			continue
		}
		picks = append(picks, pick)
	}
	h.sendToClients(targets, wsOutgoing{
		Type:     "coin_state",
		RoomID:   roomID,
		SourceID: client.id,
		Coins:    coins,
		Picks:    picks,
	})
}

func (h *wsHub) handleBuyItem(client *wsClient, message wsIncoming) {
	itemID := strings.TrimSpace(message.ItemID)
	price, known := matchItemPrices[itemID]
	if !known {
		return
	}
	h.mu.Lock()
	room := h.rooms[client.roomID]
	if room == nil || room.state != "live" || !client.alive {
		h.mu.Unlock()
		return
	}
	if client.bought == nil {
		client.bought = make(map[string]bool)
	}
	reject := func() {
		client.sendJSON(wsOutgoing{Type: "shop_purchase", ItemID: itemID, OK: false, Gold: client.gold})
		h.mu.Unlock()
	}
	if client.bought[itemID] {
		reject()
		return
	}
	if math.Hypot(client.x-(-40.0), client.z-0.0) > 6.0 {
		reject()
		return
	}
	if client.gold < price {
		reject()
		return
	}
	client.gold -= price
	client.bought[itemID] = true
	gold := client.gold
	client.maxHP, client.attackDamage = statsForClient(client)
	if itemID == "life_amulet" {
		client.hp = math.Min(client.maxHP, client.hp+150)
	}
	if client.hp > client.maxHP {
		client.hp = client.maxHP
	}
	maxHP, hp, attackDamage := client.maxHP, client.hp, client.attackDamage
	tick := bumpHPTick(&client.hpTick)
	targets := roomClientsLocked(room, client.id)
	h.mu.Unlock()
	client.sendJSON(wsOutgoing{Type: "shop_purchase", ItemID: itemID, OK: true, Gold: gold})
	h.sendToClients(targets, wsOutgoing{
		Type:         "stats",
		ID:           client.id,
		MaxHP:        maxHP,
		HP:           hp,
		AttackDamage: attackDamage,
		Tick:         tick,
		SkinID:       client.skinID,
		DarkSkinID:   client.darkSkinID,
		WeaponID:     client.weaponID,
		ShieldID:     client.shieldID,
	})
}

func (h *wsHub) handleWorldDamage(client *wsClient, message wsIncoming) {
	if !finite(message.Amount) || message.Amount <= 0 || message.Amount > 300 {
		return
	}
	if message.TargetID <= 0 {
		return
	}
	h.mu.Lock()
	room := h.rooms[client.roomID]
	if room == nil || room.state != "live" || room.hostID != client.id {
		h.mu.Unlock()
		return
	}
	if room.shell == nil || !room.shell.Alive {
		h.mu.Unlock()
		return
	}
	target := findRoomPlayerLocked(room, message.TargetID)
	if target == nil || !target.alive || !target.hasState {
		h.mu.Unlock()
		return
	}
	if math.Hypot(target.x-room.shell.X, target.z-room.shell.Z) > 15.0 {
		h.mu.Unlock()
		return
	}
	if underBaseShield(target.team, target.x, target.z) {
		h.mu.Unlock()
		return
	}
	if room.lastShellHit == nil {
		room.lastShellHit = make(map[int64]time.Time)
	}
	if last, ok := room.lastShellHit[target.id]; ok && time.Since(last) < 2*time.Second {
		h.mu.Unlock()
		return
	}
	room.lastShellHit[target.id] = time.Now()
	damage := message.Amount * (1.0 - damageReductionFor(target))
	stun := stunForSkill("shell")
	died := combatantFromClient(target).applyDamage(damage)
	tick := bumpHPTick(&target.hpTick)
	targetID := target.id
	roomID := room.id
	var crystal *wsCrystalState
	if died {
		crystal = h.dropCrystalForLocked(room, target.id, target.x, target.z, "death")
	}
	h.mu.Unlock()
	h.broadcastRoom(roomID, 0, wsOutgoing{
		Type:     "damage",
		RoomID:   roomID,
		SourceID: 0,
		TargetID: targetID,
		Skill:    "shell",
		Stun:     stun,
		Amount:   damage,
		Tick:     tick,
	})
	if died {
		h.broadcastRoom(roomID, 0, wsOutgoing{Type: "death", ID: targetID, RoomID: roomID, Tick: tick})
		if crystal != nil {
			h.broadcastRoom(roomID, 0, wsOutgoing{Type: "crystal_state", RoomID: roomID, Crystal: crystal})
		}
	}
}

// dropCrystalForLocked moves a shard carried by id to the ground at x/z and
// gives that player the only pickup right for crystalDropPriority, so a bot or
// an enemy standing on the same point cannot steal it in the same frame.
// reason is the log reason: death, afk or disconnect. Returns nil when the
// room's shard is not carried by id, so every repair path can call it
// unconditionally.
func (h *wsHub) dropCrystalForLocked(room *wsRoom, id int64, x float64, z float64, reason string) *wsCrystalState {
	if room.crystal == nil || room.crystal.State != "carried" || room.crystal.CarrierID != id {
		return nil
	}
	now := time.Now()
	room.crystal.State = "ground"
	room.crystal.X = clampArenaX(x)
	room.crystal.Y = 0.5
	room.crystal.Z = clampArenaZ(z)
	room.crystal.CarrierID = 0
	room.crystal.GroundSince = now
	room.crystal.CarriedSince = time.Time{}
	room.crystal.PriorityID = id
	room.crystal.PriorityUntil = now.Add(crystalDropPriority)
	log.Printf("crystal drop room=%d player=%d reason=%s x=%.1f z=%.1f",
		room.id, id, reason, room.crystal.X, room.crystal.Z)
	crystal := *room.crystal
	return &crystal
}

// sweepCrystalLocked is the single anti-stall repair for a room's shard. A
// dropped shard nobody takes returns to the altar after 30 s, so the next shell
// cycle is not blocked. A carried shard is dropped only when its carrier really
// stopped playing: dead, gone from the room, silent for crystalCarrierSilence,
// or connected but unmoving for crystalCarrierIdle. A live player running the
// shard home keeps it no matter how long the delivery takes — the old absolute
// 45-second timer took the shard from a living carrier, which is exactly the
// "took the shard without killing me" report.
func (h *wsHub) sweepCrystalLocked(room *wsRoom, now time.Time) *wsCrystalState {
	crystal := room.crystal
	if crystal == nil {
		return nil
	}
	switch crystal.State {
	case "ground":
		if crystal.GroundSince.IsZero() || now.Sub(crystal.GroundSince) < 30*time.Second {
			return nil
		}
		crystal.State = "none"
		crystal.CarrierID = 0
		crystal.X = 0
		crystal.Y = 0.5
		crystal.Z = 0
		crystal.GroundSince = time.Time{}
		crystal.CarriedSince = time.Time{}
		crystal.PriorityID = 0
		crystal.PriorityUntil = time.Time{}
		c := *crystal
		return &c
	case "carried":
		reason := crystalCarrierStallReasonLocked(room, crystal, now)
		if reason == "" {
			return nil
		}
		// The carried X/Z follow the carrier's last state packet, so the
		// fallback drop lands at the point the carrier actually reached.
		return h.dropCrystalForLocked(room, crystal.CarrierID, crystal.X, crystal.Z, reason)
	}
	return nil
}

// crystalCarrierStallReasonLocked reports why the current carrier no longer
// deserves the shard, or "" while it is still playing. A parked (disconnected
// but resumable) player keeps the shard: his grace expiry runs detachClient,
// which drops it as a disconnect.
func crystalCarrierStallReasonLocked(room *wsRoom, crystal *wsCrystalState, now time.Time) string {
	if carrier := findRoomPlayerLocked(room, crystal.CarrierID); carrier != nil {
		if !carrier.alive {
			return "death"
		}
		return crystalCarrierIdleReason(now, carrier.lastSeen, carrier.lastMoved, crystal.CarriedSince)
	}
	if bot := findRoomBotLocked(room, crystal.CarrierID); bot != nil {
		if !bot.alive {
			return "death"
		}
		return crystalCarrierIdleReason(now, bot.lastSeen, bot.lastMoved, crystal.CarriedSince)
	}
	if ghostInRoomByIDLocked(room, crystal.CarrierID) != nil {
		return ""
	}
	return "disconnect"
}

// crystalCarrierIdleReason is the AFK rule: no application packet from the
// carrier for crystalCarrierSilence, or no real movement for
// crystalCarrierIdle. Timestamps left at zero mean "no proof yet" and never
// drop the shard on their own.
func crystalCarrierIdleReason(now time.Time, lastSeen time.Time, lastMoved time.Time, carriedSince time.Time) string {
	if !lastSeen.IsZero() && now.Sub(lastSeen) >= crystalCarrierSilence {
		return "afk"
	}
	moved := lastMoved
	if moved.IsZero() {
		// Before the first state packet the pickup itself is the baseline.
		moved = carriedSince
	}
	if !moved.IsZero() && now.Sub(moved) >= crystalCarrierIdle {
		return "afk"
	}
	return ""
}

// ghostInRoomByIDLocked finds a parked player by the socket id the other
// clients know. room.ghosts is keyed by player_id, not by socket id, so the
// carried-shard watchdog needs its own lookup.
func ghostInRoomByIDLocked(room *wsRoom, id int64) *wsClient {
	for _, ghost := range room.ghosts {
		if ghost != nil && ghost.id == id && !ghost.graceExpired {
			return ghost
		}
	}
	return nil
}

func (h *wsHub) handleCrystalPickup(client *wsClient, message wsIncoming) {
	h.mu.Lock()
	room := h.rooms[client.roomID]
	if room == nil || room.state != "live" || room.crystal == nil || room.crystal.State != "ground" {
		h.mu.Unlock()
		return
	}
	var sourceID int64
	var x, z float64
	var hasState, alive bool
	var team int
	switch {
	case message.SourceID == 0 || message.SourceID == client.id:
		sourceID, x, z, hasState, alive, team = client.id, client.x, client.z, client.hasState, client.alive, client.team
	case message.SourceID < 0 && room.hostID == client.id:
		if bot := findRoomBotLocked(room, message.SourceID); bot != nil {
			sourceID, x, z, hasState, alive, team = bot.id, bot.x, bot.z, bot.hasState, bot.alive, bot.team
		}
	}
	if sourceID == 0 || !hasState || !alive {
		h.mu.Unlock()
		return
	}
	// The former carrier has the only pickup right for a moment after a drop,
	// so the neighbour standing on the drop point cannot take it.
	if room.crystal.PriorityID != 0 && sourceID != room.crystal.PriorityID &&
		time.Now().Before(room.crystal.PriorityUntil) {
		h.mu.Unlock()
		return
	}
	if math.Hypot(x-room.crystal.X, z-room.crystal.Z) > 3.2 {
		h.mu.Unlock()
		return
	}
	_ = team
	now := time.Now()
	room.crystal.State = "carried"
	room.crystal.CarrierID = sourceID
	room.crystal.GroundSince = time.Time{}
	room.crystal.CarriedSince = now
	room.crystal.PriorityID = 0
	room.crystal.PriorityUntil = time.Time{}
	// The pickup itself is activity: give the carrier a full idle window even
	// if he had been standing on the shard for a while before taking it.
	if carrier := findRoomPlayerLocked(room, sourceID); carrier != nil {
		carrier.lastSeen = now
		carrier.lastMoved = now
	} else if bot := findRoomBotLocked(room, sourceID); bot != nil {
		bot.lastSeen = now
		bot.lastMoved = now
	}
	crystal := *room.crystal
	roomID := room.id
	targets := roomClientsLocked(room, 0)
	h.mu.Unlock()
	log.Printf("crystal pickup room=%d player=%d x=%.1f z=%.1f",
		roomID, sourceID, crystal.X, crystal.Z)
	h.sendToClients(targets, wsOutgoing{
		Type:    "crystal_state",
		RoomID:  roomID,
		Crystal: &crystal,
	})
}

func (h *wsHub) handleCrystalDeliver(client *wsClient, message wsIncoming) {
	h.mu.Lock()
	room := h.rooms[client.roomID]
	if room == nil || room.state != "live" || room.crystal == nil || room.crystal.State != "carried" {
		h.mu.Unlock()
		return
	}
	var sourceID int64
	var x, z float64
	var hasState, alive bool
	var team int
	switch {
	case message.SourceID == 0 || message.SourceID == client.id:
		sourceID, x, z, hasState, alive, team = client.id, client.x, client.z, client.hasState, client.alive, client.team
	case message.SourceID < 0 && room.hostID == client.id:
		if bot := findRoomBotLocked(room, message.SourceID); bot != nil {
			sourceID, x, z, hasState, alive, team = bot.id, bot.x, bot.z, bot.hasState, bot.alive, bot.team
		}
	}
	if sourceID == 0 || !hasState || !alive || room.crystal.CarrierID != sourceID {
		h.mu.Unlock()
		return
	}
	baseZ := 27.5
	if team == 1 {
		baseZ = -27.5
	}
	if math.Hypot(x, z-baseZ) > 7.0 {
		h.mu.Unlock()
		return
	}
	room.score[team]++
	teamGoldLocked(room, team, 100)
	// The carrier can be a bot (host-simulated); only a real client earns a
	// daily-quest delivery, which is why the counter lives on wsClient.
	if carrier := findRoomPlayerLocked(room, sourceID); carrier != nil {
		carrier.crystalsDelivered++
	}
	score0, score1 := room.score[0], room.score[1]
	winner := -1
	var players []matchResultPlayer
	if room.suddenDeath || room.score[team] >= crystalsToWin {
		winner = team
		players = h.finishMatchLocked(room)
	}
	room.crystal.State = "none"
	room.crystal.CarrierID = 0
	room.crystal.GroundSince = time.Time{}
	room.crystal.CarriedSince = time.Time{}
	room.crystal.PriorityID = 0
	room.crystal.PriorityUntil = time.Time{}
	crystal := *room.crystal
	roomID := room.id
	deliveredBy := sourceID
	targets := roomClientsLocked(room, 0)
	h.mu.Unlock()
	log.Printf("crystal deliver room=%d player=%d reason=deliver x=%.1f z=%.1f",
		roomID, deliveredBy, clampArenaX(x), clampArenaZ(z))
	h.sendToClients(targets, wsOutgoing{
		Type:    "crystal_state",
		RoomID:  roomID,
		Crystal: &crystal,
	})
	// Gold is a client-side match reward, but the server must say who scored:
	// clients cannot infer the carrier after crystal_state drops to "none".
	h.broadcastRoom(roomID, 0, wsOutgoing{
		Type:     "match_event",
		RoomID:   roomID,
		Event:    "shard_delivered",
		Team:     team,
		SourceID: deliveredBy,
	})
	h.broadcastRoom(roomID, 0, wsOutgoing{
		Type:        "match_score",
		RoomID:      roomID,
		Score0:      score0,
		Score1:      score1,
		SuddenDeath: room.suddenDeath,
	})
	if winner >= 0 {
		h.saveMatch(roomID, players, winner)
		h.broadcastRoomCritical(roomID, 0, wsOutgoing{
			Type:        "match_finished",
			RoomID:      roomID,
			WinningTeam: winner,
			Score0:      score0,
			Score1:      score1,
			Reason:      "score",
		})
	}
}

func (h *wsHub) handleMatchEvent(client *wsClient, message wsIncoming) {
	event := strings.ToLower(strings.TrimSpace(message.Event))
	if event == "" || len([]rune(event)) > 32 {
		return
	}
	h.mu.Lock()
	room := h.rooms[client.roomID]
	if room == nil || room.state != "live" || room.resultSaved {
		h.mu.Unlock()
		return
	}
	roomID := room.id
	switch event {
	case "shard_delivered":
		// Legacy clients report the delivery themselves. Never award a free
		// point: run the same checks as crystal_deliver (carried shard, the
		// sender is the carrier, own base) so the shard is actually consumed.
		h.mu.Unlock()
		delivery := message
		delivery.SourceID = 0
		h.handleCrystalDeliver(client, delivery)
	case "shell_destroyed":
		// Only the host simulates the shell; a guest could otherwise disable
		// every shard spawn by faking this event.
		team := message.Team
		if team < 0 || team > 1 || client.id != room.hostID {
			h.mu.Unlock()
			return
		}
		h.mu.Unlock()
		h.broadcastRoom(roomID, 0, wsOutgoing{
			Type:         "match_event",
			RoomID:       roomID,
			Event:        "shell_destroyed",
			Team:         team,
			ShellSpawnID: room.shellSpawnID,
		})
	case "shell_bolt":
		// Visual only: guests cannot simulate the shell, so the host tells them
		// where the lightning landed. No damage is derived from this event.
		if client.id != room.hostID {
			h.mu.Unlock()
			return
		}
		x, z := message.X, message.Z
		if !finite(x) || !finite(z) {
			h.mu.Unlock()
			return
		}
		targets := roomClientsLocked(room, client.id)
		h.mu.Unlock()
		h.sendToClients(targets, wsOutgoing{
			Type:   "match_event",
			RoomID: roomID,
			Event:  "shell_bolt",
			X:      clampArenaX(x),
			Z:      clampArenaZ(z),
		})
	default:
		h.mu.Unlock()
	}
}

func (h *wsHub) finishMatchByTimeout(roomID int64) {
	h.mu.Lock()
	room := h.rooms[roomID]
	if room == nil || room.state != "live" || room.resultSaved {
		h.mu.Unlock()
		return
	}
	score0, score1 := room.score[0], room.score[1]
	if score0 == score1 && !room.suddenDeath {
		room.suddenDeath = true
		if room.finishTimer != nil {
			room.finishTimer.Stop()
		}
		// Sudden death must not hang forever if nobody can score.
		room.finishTimer = time.AfterFunc(2*time.Minute, func() {
			h.finishMatchByTimeout(roomID)
		})
		h.mu.Unlock()
		h.broadcastRoom(roomID, 0, wsOutgoing{
			Type:        "match_score",
			RoomID:      roomID,
			Score0:      score0,
			Score1:      score1,
			SuddenDeath: true,
		})
		h.broadcastRoom(roomID, 0, wsOutgoing{
			Type:   "match_event",
			RoomID: roomID,
			Event:  "sudden_death",
		})
		return
	}
	winner := 0
	if score1 > score0 {
		winner = 1
	} else if score0 == score1 {
		// A draw after sudden death must not always favour team 0.
		winner = int(time.Now().UnixNano() % 2)
	}
	players := h.finishMatchLocked(room)
	h.mu.Unlock()

	h.saveMatch(roomID, players, winner)
	h.broadcastRoom(roomID, 0, wsOutgoing{
		Type:        "match_score",
		RoomID:      roomID,
		Score0:      score0,
		Score1:      score1,
		SuddenDeath: false,
	})
	h.broadcastRoomCritical(roomID, 0, wsOutgoing{
		Type:        "match_finished",
		RoomID:      roomID,
		WinningTeam: winner,
		Score0:      score0,
		Score1:      score1,
		Reason:      "time",
	})
}

func (h *wsHub) finishMatchLocked(room *wsRoom) []matchResultPlayer {
	room.resultSaved = true
	room.state = "finished"
	if room.finishTimer != nil {
		room.finishTimer.Stop()
		room.finishTimer = nil
	}
	players := make([]matchResultPlayer, 0, room.humanCount)
	durationSec := 0
	if !room.startedAt.IsZero() {
		durationSec = int(time.Since(room.startedAt).Seconds())
		if durationSec < 0 {
			// startedAt is the shared future start instant (match_begin adds
			// 500 ms); a result that lands in that gap is zero-length, not
			// negative.
			durationSec = 0
		}
	}
	for index := 0; index < roomSlots; index++ {
		player := room.players[index]
		if player == nil {
			continue
		}
		playerID := player.playerID
		if playerID <= 0 {
			playerID = player.id
		}
		// The shop metric is the number of distinct items bought in this
		// match: the server owns the purchases, so the count cannot be faked.
		player.shopItems = len(player.bought)
		player.durationSec = durationSec
		player.classKey = classNames[clampClass(player.class)]
		players = append(players, matchResultPlayer{
			playerID:    playerID,
			team:        player.team,
			kills:       player.killsDealt,
			deaths:      player.deaths,
			damage:      int(math.Round(player.damageDealt)),
			crystals:    player.crystalsDelivered,
			shells:      player.shellsDestroyed,
			shopItems:   player.shopItems,
			durationSec: player.durationSec,
			classKey:    player.classKey,
		})
	}
	return players
}

// denyAttack tells the sender why a cast was refused. sourceID names the
// attacker the intent was about, so a client that simulates bots (or a host
// whose own hero was refused) can tell its own denial from somebody else's and
// does not raise "server did not confirm the cast" for every refusal in the
// room. 0 is the client's own hero and stays omitted (json omitempty).
// attackTrace logs every auto/skill intent with the elapsed time since the
// previous accepted hit of the same skill. It is a field-diagnostic switch
// (THREE_SKIES_ATTACK_TRACE=1), off by default: the production log must stay
// quiet, but a tempo regression needs the actual shortfall, not a guess.
var attackTrace = os.Getenv("THREE_SKIES_ATTACK_TRACE") != ""

// denyLogGap is the minimum time between two identical refusal log lines
// (same client, source, skill and reason). The client still receives every
// attack_denied packet; only the journal is sampled, so a stale host that
// floods bot casts cannot bury the rest of the log under one line per packet.
const denyLogGap = time.Second

// denyLogState is a small sampler for refusal lines. Its own mutex keeps
// denyAttack independent of the room lock: the same client can be refused from
// several goroutines (its own intents and the ones it sends for bots), and
// attack_denied is always sent after wsHub.mu is released.
type denyLogState struct {
	mu      sync.Mutex
	last    map[string]time.Time
	dropped map[string]int
}

func denyLogKey(clientID, sourceID int64, skill, reason string) string {
	return fmt.Sprintf("%d|%d|%s|%s", clientID, sourceID, skill, reason)
}

// denyLogSampler is shared by every hub instance (one per test/server). Keys
// include the client id, which is unique per hub in production and low in
// tests; a shared table only means a test can inherit a "just logged" entry
// for the same id, which is harmless for the assertions here.
var denyLogSampler denyLogState

// allowed reports whether the line may be written now. A suppressed line
// increments the counter; the next written line reports how many were hidden
// since the previous one.
func (state *denyLogState) allowed(key string) (bool, int) {
	state.mu.Lock()
	defer state.mu.Unlock()
	if state.last == nil {
		state.last = make(map[string]time.Time)
		state.dropped = make(map[string]int)
	}
	now := time.Now()
	if last, ok := state.last[key]; ok && now.Sub(last) < denyLogGap {
		state.dropped[key]++
		return false, 0
	}
	state.last[key] = now
	dropped := state.dropped[key]
	delete(state.dropped, key)
	if len(state.last) > 4096 {
		for k, at := range state.last {
			if now.Sub(at) >= denyLogGap {
				delete(state.last, k)
				delete(state.dropped, k)
			}
		}
	}
	return true, dropped
}

// attackSourceCorrectionLocked builds the one packet that can stop a stale
// client from repeating refused bot casts: the authoritative host role when the
// sender is not the host, or the canonical bot roster when the host still owns a
// body the server dropped (a takeover it missed). Rate-limited per client so a
// stuck loop cannot turn every refused packet into a roster broadcast. Callers
// hold h.mu and send the packet after unlocking.
func (h *wsHub) attackSourceCorrectionLocked(room *wsRoom, client *wsClient) *wsOutgoing {
	now := time.Now()
	if last, ok := h.roleFixAt[client.id]; ok && now.Sub(last) < 2*time.Second {
		return nil
	}
	if h.roleFixAt == nil {
		h.roleFixAt = make(map[int64]time.Time)
	}
	if len(h.roleFixAt) > 2048 {
		for id, at := range h.roleFixAt {
			if now.Sub(at) >= 2*time.Second {
				delete(h.roleFixAt, id)
			}
		}
	}
	h.roleFixAt[client.id] = now
	if room.hostID != client.id {
		// hostID may be 0 (nobody ready yet): the packet still tells the client
		// that it is not the simulation authority, and game.gd drops the local
		// bot bodies instead of attacking with their ids.
		return &wsOutgoing{Type: "host_changed", RoomID: room.id, ID: room.hostID, HostID: room.hostID}
	}
	return &wsOutgoing{Type: "bot_roster", RoomID: room.id, Bots: botSnapshotsLocked(room)}
}

func denyAttack(client *wsClient, sourceID int64, targetID int64, skill string, reason string, detail ...string) {
	// The retry/refusal volume of one stuck client used to reach thousands of
	// lines per minute (the load test wrote 8480 in one run). Sampling keeps
	// the first and the periodic "still happening" line; the client behaviour
	// is unchanged because the packet is always sent.
	extra := ""
	if len(detail) > 0 && detail[0] != "" {
		extra = " " + detail[0]
	}
	allowed, hidden := denyLogSampler.allowed(denyLogKey(client.id, sourceID, skill, reason))
	if allowed {
		if hidden > 0 {
			log.Printf("attack denied client=%d source=%d target=%d skill=%s reason=%s hp=%.0f alive=%v suppressed=%d%s",
				client.id, sourceID, targetID, skill, reason, client.hp, client.alive, hidden, extra)
		} else {
			log.Printf("attack denied client=%d source=%d target=%d skill=%s reason=%s hp=%.0f alive=%v%s",
				client.id, sourceID, targetID, skill, reason, client.hp, client.alive, extra)
		}
	}
	client.sendJSON(wsOutgoing{
		Type:     "attack_denied",
		ID:       client.id,
		SourceID: sourceID,
		TargetID: targetID,
		Skill:    skill,
		Reason:   reason,
	})
}

func combatantFromClient(client *wsClient) *wsCombatant {
	return &wsCombatant{
		id:           client.id,
		class:        client.class,
		team:         client.team,
		alive:        client.alive,
		hp:           client.hp,
		maxHP:        client.maxHP,
		attackDamage: client.attackDamage,
		x:            client.x,
		y:            client.y,
		z:            client.z,
		rotation:     client.rotation,
		hasState:     client.hasState,
		lastAttacks:  client.lastAttacks,
		castHits:     client.castHits,
		client:       client,
	}
}

func combatantFromBot(bot *wsBot) *wsCombatant {
	return &wsCombatant{
		id:           bot.id,
		class:        bot.class,
		team:         bot.team,
		alive:        bot.alive,
		hp:           bot.hp,
		maxHP:        bot.maxHP,
		attackDamage: bot.attackDamage,
		x:            bot.x,
		y:            bot.y,
		z:            bot.z,
		rotation:     bot.rotation,
		hasState:     bot.hasState,
		lastAttacks:  bot.lastAttacks,
		castHits:     bot.castHits,
		bot:          bot,
	}
}

func findCombatantLocked(room *wsRoom, id int64) *wsCombatant {
	if client := findRoomPlayerLocked(room, id); client != nil {
		return combatantFromClient(client)
	}
	if bot := findRoomBotLocked(room, id); bot != nil {
		return combatantFromBot(bot)
	}
	return nil
}

func findRoomBotLocked(room *wsRoom, id int64) *wsBot {
	for index := 0; index < roomSlots; index++ {
		bot := room.bots[index]
		if bot != nil && bot.id == id {
			return bot
		}
	}
	return nil
}

func botSnapshotsLocked(room *wsRoom) []wsBotSnapshot {
	snapshots := make([]wsBotSnapshot, 0, roomSlots)
	for index := 0; index < roomSlots; index++ {
		bot := room.bots[index]
		if bot == nil {
			continue
		}
		snapshots = append(snapshots, wsBotSnapshot{
			ID:           bot.id,
			Slot:         index,
			Name:         bot.name,
			Class:        bot.class,
			Team:         bot.team,
			X:            bot.x,
			Y:            bot.y,
			Z:            bot.z,
			Rotation:     bot.rotation,
			MaxHP:        bot.maxHP,
			HP:           bot.hp,
			AttackDamage: bot.attackDamage,
			Alive:        bot.alive,
			Animation:    bot.animation,
			Buff:         blessingRemainingLocked(room, bot.team),
			CritBuff:     critBuffRemaining(bot.critUntil),
			Tick:         bot.hpTick,
			SkinID:       bot.skinID,
		})
	}
	return snapshots
}

func (combatant *wsCombatant) applyDamage(amount float64) bool {
	combatant.hp = math.Max(0, combatant.hp-amount)
	if combatant.hp <= 0 {
		combatant.alive = false
	}
	if combatant.client != nil {
		combatant.client.hp = combatant.hp
		combatant.client.alive = combatant.alive
		if !combatant.alive && combatant.client.diedAt.IsZero() {
			combatant.client.diedAt = time.Now()
		}
		combatant.client.lastDamaged = time.Now()
		combatant.client.lastRegen = time.Now()
	}
	if combatant.bot != nil {
		combatant.bot.hp = combatant.hp
		combatant.bot.alive = combatant.alive
		combatant.bot.lastDamaged = time.Now()
		if !combatant.bot.alive && combatant.bot.deadSince.IsZero() {
			combatant.bot.deadSince = time.Now()
		}
	}
	return !combatant.alive
}

func (combatant *wsCombatant) cooldownReady(skill string) bool {
	if combatant.lastAttacks == nil {
		combatant.lastAttacks = make(map[string]time.Time)
		if combatant.client != nil {
			combatant.client.lastAttacks = combatant.lastAttacks
		}
		if combatant.bot != nil {
			combatant.bot.lastAttacks = combatant.lastAttacks
		}
	}
	now := time.Now()
	if last, ok := combatant.lastAttacks[skill]; ok {
		elapsed := now.Sub(last)
		if elapsed < combatant.cooldownFor(skill) {
			// One AoE cast sends one intent per target. Those targets arrive
			// within a few milliseconds; allow them without refreshing the
			// cooldown, otherwise only the first target took damage.
			if elapsed <= 350*time.Millisecond && isMultiTargetSkill(skill) {
				return true
			}
			return false
		}
	}
	combatant.lastAttacks[skill] = now
	return true
}

func isMultiTargetSkill(skill string) bool {
	switch strings.ToLower(skill) {
	case "fear_ult", "fairy_ult", "ult_lightning_storm":
		return true
	}
	return false
}

// Each class may only use its own abilities. Without this a warrior could
// spam the fairy's 18 m stun or the mage's storm, and every skill was accepted
// from any client.
func skillAllowedForClass(class int, skill string) bool {
	switch strings.ToLower(skill) {
	case "auto":
		return true
	case "shadow_assassin", "fear_ult":
		return class == 0
	case "root", "ult_lightning_storm":
		return class == 1
	case "stun", "stun_shot", "fairy_ult", "crit_shot":
		return class == 2
	}
	return false
}

// allowAttack applies the per-skill cooldown and, for one AoE cast that sends
// one intent per target, allows each target exactly once per cast window.
// The old check allowed unlimited hits for 350 ms after every cast.
// callers that know when the cast happened (a projectile hit) use allowAttackAt.
func (combatant *wsCombatant) allowAttack(skill string, targetID int64) bool {
	return combatant.allowAttackAt(skill, targetID, time.Time{})
}

// allowAttackAt is allowAttack with the cast moment the client reported.
// A zero castAt means "the packet arrival is the cast": melee hits, abilities
// and clients that do not send cast_age_ms keep exactly the old behaviour.
func (combatant *wsCombatant) allowAttackAt(skill string, targetID int64, castAt time.Time) bool {
	now := time.Now()
	if combatant.lastAttacks == nil {
		combatant.lastAttacks = make(map[string]time.Time)
		if combatant.client != nil {
			combatant.client.lastAttacks = combatant.lastAttacks
		}
		if combatant.bot != nil {
			combatant.bot.lastAttacks = combatant.lastAttacks
		}
	}
	if combatant.castHits == nil {
		combatant.castHits = make(map[string]map[int64]time.Time)
		if combatant.client != nil {
			combatant.client.castHits = combatant.castHits
		}
		if combatant.bot != nil {
			combatant.bot.castHits = combatant.castHits
		}
	}
	if strings.ToLower(skill) == "ult_lightning_storm" {
		// The storm is one cast with 1 Hz ticks for ~5 s, then a 42 s cooldown.
		start := combatant.lastAttacks[skill]
		if !start.IsZero() && now.Sub(start) <= 6*time.Second {
			hits := combatant.castHits[skill]
			if hits == nil {
				hits = make(map[int64]time.Time)
				combatant.castHits[skill] = hits
			}
			if last, seen := hits[targetID]; seen && now.Sub(last) < 900*time.Millisecond {
				return false
			}
			hits[targetID] = now
			return true
		}
		if !start.IsZero() && now.Sub(start) < 42*time.Second {
			return false
		}
		combatant.lastAttacks[skill] = now
		combatant.castHits[skill] = map[int64]time.Time{targetID: now}
		return true
	}
	if isMultiTargetSkill(skill) {
		start := combatant.lastAttacks[skill]
		if !start.IsZero() && now.Sub(start) <= 400*time.Millisecond {
			hits := combatant.castHits[skill]
			if hits == nil {
				hits = make(map[int64]time.Time)
				combatant.castHits[skill] = hits
			}
			if _, seen := hits[targetID]; seen {
				return false
			}
			hits[targetID] = now
			return true
		}
		if !start.IsZero() && now.Sub(start) < combatant.cooldownFor(skill) {
			return false
		}
		combatant.lastAttacks[skill] = now
		combatant.castHits[skill] = map[int64]time.Time{targetID: now}
		return true
	}
	if strings.ToLower(skill) == "auto" {
		// Auto attacks are the one skill whose cadence the client controls
		// exactly: its local timer starts on the cast and this table starts on
		// the packet's arrival. Both use the same interval, so the packet lands
		// a few milliseconds before the table is ready on plain frame/network
		// jitter and a strict `<` refused a legitimate hit (production:
		// "reason=cooldown" every few seconds). Accept that small shortfall,
		// and advance the table by the scheduled interval rather than by the
		// arrival time, so the tolerance never accumulates into a faster rate.
		// A projectile hit names its cast time: measure from there, not from
		// the impact, or the flight time (0-420 ms for the fairy) is charged
		// to the cooldown and a closing target turns every other shot into a
		// "cooldown" denial.
		at := now
		if !castAt.IsZero() {
			at = castAt
			if at.After(now) {
				at = now
			}
		}
		if last, ok := combatant.lastAttacks[skill]; ok {
			next := last.Add(combatant.cooldownFor(skill))
			if at.Before(next) {
				if next.Sub(at) > autoAttackTolerance {
					return false
				}
				// Keep the client's phase: the next window starts where this
				// one would have, not autoAttackTolerance earlier.
				at = next
			}
		}
		combatant.lastAttacks[skill] = at
		return true
	}
	if last, ok := combatant.lastAttacks[skill]; ok && now.Sub(last) < combatant.cooldownFor(skill) {
		return false
	}
	combatant.lastAttacks[skill] = now
	return true
}

func normalizeSkill(skill string) string {
	skill = strings.ToLower(strings.TrimSpace(skill))
	if skill == "" {
		return "auto"
	}
	return truncateText(skill, 32)
}

func truncateText(value string, limit int) string {
	runes := []rune(value)
	if len(runes) <= limit {
		return value
	}
	return string(runes[:limit])
}

// autoAttackTolerance absorbs the difference between the client's cast clock
// and the server's arrival clock for an auto attack. Both sides use the same
// interval; without a tolerance a packet that is a few milliseconds early on
// ordinary frame/network jitter is refused ("reason=cooldown" in the field log,
// every few seconds). Production kept 47-119 ms shortfalls after the cast-age
// fix; a browser tab that hitches for a frame or two moves its local timer by
// that much, so the window now covers the whole observed band. 150 ms is well
// under the shortest class interval (600 ms), and it does not let a client
// attack faster: the cooldown table advances by the scheduled interval, not by
// the arrival time.
const autoAttackTolerance = 150 * time.Millisecond

// maxAutoCastAge bounds the cast age a client may report for an auto attack.
// A ranged shot reports its damage on projectile impact, not on the cast: the
// fairy's 11 m range at the 26 m/s projectile speed is ~420 ms of flight, and
// the mage's 9 m is ~350 ms. Anything lower would leave the residual difference
// in the arrival clock, which is exactly the jitter this fix removes. The value
// is only a bound (the reported age is a single number, not a rate), and the
// forgery clamp in attackCastAt keeps a large age from moving the cooldown
// table backwards.
const maxAutoCastAge = 500 * time.Millisecond

// attackCastAt turns the client's cast_age_ms into the moment the cast
// happened. Zero means "the arrival is the cast" and keeps the old behaviour.
// Forgery guard: the claimed cast can never be earlier than the previous
// accepted hit of the same skill, so a client cannot buy extra rate by
// reporting a large age; it can only realign a slow projectile. Together with
// the cap this also means the table can move backwards by at most one interval
// once, never once per hit.
func attackCastAt(combatant *wsCombatant, skill string, ageMS int64, now time.Time) time.Time {
	if strings.ToLower(skill) != "auto" || ageMS <= 0 {
		return time.Time{}
	}
	age := time.Duration(ageMS) * time.Millisecond
	if age > maxAutoCastAge {
		age = maxAutoCastAge
	}
	castAt := now.Add(-age)
	if last, ok := combatant.lastAttacks[skill]; ok && !last.IsZero() && castAt.Before(last) {
		castAt = last
	}
	return castAt
}

// cooldownShortfallDetail annotates a "cooldown" refusal with the numbers that
// explain it: negative shortfall means the hit was inside the tolerance, a
// positive one is how much earlier than the class schedule the cast landed.
func cooldownShortfallDetail(combatant *wsCombatant, skill string, castAt time.Time) string {
	if strings.ToLower(skill) != "auto" || castAt.IsZero() {
		return ""
	}
	last, ok := combatant.lastAttacks[skill]
	if !ok || last.IsZero() {
		return ""
	}
	shortfall := last.Add(combatant.cooldownFor(skill)).Sub(castAt)
	return fmt.Sprintf("shortfall_ms=%d", shortfall.Milliseconds())
}

// botDeathHitGrace bounds how long after the server learned a bot died an
// in-flight hit of that bot is still accepted. The host simulates the bot, so
// a projectile can land after a guest's killing hit reached the server but
// before the death snapshot reached the host. The field log had four
// "source=-2/-5 reason=invalid_source" like this. The reported cast age proves
// the shot left before the death (with a small clock slack, because the client
// measures the age in game time while the server's death stamp is wall time),
// so the hit is real, not a cast from a corpse; the window is bounded so a host
// cannot keep a dead bot swinging.
const botDeathHitGrace = 1200 * time.Millisecond

// botHitClockSlack absorbs the client game-clock vs server wall-clock
// difference for the cast-before-death proof. A stalled frame makes the client
// report a slightly younger cast; 150 ms covers that without allowing a
// long-dead bot to keep firing (the grace above is the real bound).
const botHitClockSlack = 150 * time.Millisecond

// botInFlightHit reports whether an intent from a bot the server already holds
// dead was cast before that death, and returns its cast moment. A zero cast age
// (melee, old client) cannot prove it and is refused.
func botInFlightHit(source *wsCombatant, ageMS int64, now time.Time) (time.Time, bool) {
	if source == nil || source.alive || source.bot == nil {
		return time.Time{}, false
	}
	deadSince := source.bot.deadSince
	if deadSince.IsZero() || now.Sub(deadSince) > botDeathHitGrace {
		return time.Time{}, false
	}
	if ageMS <= 0 {
		return time.Time{}, false
	}
	castAt := now.Add(-time.Duration(ageMS) * time.Millisecond)
	if castAt.After(deadSince.Add(botHitClockSlack)) {
		return time.Time{}, false
	}
	return castAt, true
}

// autoCooldownsMS is the server's own auto-attack interval table, sent to the
// client in `welcome` so the two sides cannot drift apart when a class value
// changes. The client falls back to its local CLASS_DATA for old servers.
func autoCooldownsMS() []int {
	classes := 3
	values := make([]int, classes)
	for class := 0; class < classes; class++ {
		values[class] = int(classAutoInterval(class) / time.Millisecond)
	}
	return values
}

func classAutoInterval(class int) time.Duration {
	switch class {
	case 0:
		return 600 * time.Millisecond
	case 1:
		return 1000 * time.Millisecond
	case 2:
		return 750 * time.Millisecond
	}
	return 600 * time.Millisecond
}

func attackCooldownFor(class int, skill string) time.Duration {
	switch strings.ToLower(skill) {
	case "auto":
		return classAutoInterval(class)
	case "shell":
		return classAutoInterval(class)
	case "shadow_assassin":
		return 8 * time.Second
	case "fear_ult":
		return 37500 * time.Millisecond
	case "root":
		return 10 * time.Second
	case "stun", "stun_shot":
		return 12 * time.Second
	case "crit_shot":
		return 15 * time.Second
	case "fairy_ult":
		return 36 * time.Second
	case "ult_lightning_storm":
		return 42 * time.Second
	default:
		return time.Second
	}
}

// autoAttackEdgeSlack is extra room per endpoint for the position lag between
// the client that fired and the server's copy. A player and a moving target
// both "are" a frame or two behind on the server, and a production hit was
// refused at distance=15.66 vs limit=15.50. 0.5 m per side (1.0 m total) is
// under one body radius and cannot be used to attack from another range band:
// the client already stops at its own range + 2 m, far inside this line.
const autoAttackEdgeSlack = 0.5

// attackRangeLimit is the distance the server will really accept for a skill.
// Every skill keeps the 1.5 m interpolation tolerance; an auto attack adds the
// per-endpoint position slack on top.
func attackRangeLimit(class int, skill string) float64 {
	limit := maxAttackRange(class, skill) + 1.5
	if strings.ToLower(skill) == "auto" {
		limit += 2 * autoAttackEdgeSlack
	}
	return limit
}

func inAttackRange(source *wsCombatant, target *wsCombatant, skill string) bool {
	if !source.hasState || !target.hasState {
		return false
	}
	distance := math.Hypot(source.x-target.x, source.z-target.z)
	// Small tolerance for interpolation: the target keeps moving while the
	// packet travels, so an exact radius check caused false rejections.
	return distance <= attackRangeLimit(source.class, skill)
}

func maxAttackRange(class int, skill string) float64 {
	base := 6.0
	if class >= 0 && class < len(classAttackRange) {
		base = classAttackRange[class]
	}
	switch strings.ToLower(skill) {
	case "shadow_assassin":
		return 12.0
	case "fear_ult":
		return 10.0
	case "root":
		return 14.0
	case "stun", "stun_shot":
		return 18.0
	case "ult_lightning_storm":
		return 13.0
	default:
		return base + 3.0
	}
}

func (h *wsHub) saveMatch(roomID int64, players []matchResultPlayer, winningTeam int) {
	if h.db == nil || len(players) == 0 {
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	transaction, err := h.db.BeginTx(ctx, nil)
	if err != nil {
		log.Printf("begin match result: %v", err)
		return
	}
	defer transaction.Rollback()
	// A repeated finish of the same room must not pay twice: the match row is
	// the idempotency key here (the unique index is deliberately not added in
	// this wave because old rows already contain duplicates).
	inserted := make([]matchResultPlayer, 0, len(players))
	for _, player := range players {
		if player.playerID > 0 {
			var exists bool
			if err := transaction.QueryRowContext(ctx,
				`SELECT EXISTS(SELECT 1 FROM matches WHERE room_id = $1 AND player_id = $2)`,
				roomID, player.playerID,
			).Scan(&exists); err != nil {
				log.Printf("check match result: %v", err)
				return
			}
			if exists {
				log.Printf("match result already saved room=%d player=%d", roomID, player.playerID)
				continue
			}
		}
		_, err := transaction.ExecContext(ctx,
			`INSERT INTO matches (room_id, player_id, team, won,
			                      duration_sec, kills, deaths, damage,
			                      crystals, shells, shop_items, class_key)
			 VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12)`,
			roomID,
			player.playerID,
			player.team,
			player.team == winningTeam,
			player.durationSec,
			player.kills,
			player.deaths,
			player.damage,
			player.crystals,
			player.shells,
			player.shopItems,
			player.classKey,
		)
		if err != nil {
			log.Printf("save match result: %v", err)
			return
		}
		inserted = append(inserted, player)
	}
	for _, player := range inserted {
		if player.playerID <= 0 {
			continue
		}
		// Quest progress comes from the same validated result and shares
		// the transaction, so a failed match save never pays a quest and a
		// quest error rolls the match row back instead of splitting them.
		if err := applyQuestProgress(transaction, player.playerID, player.stats(player.team == winningTeam)); err != nil {
			log.Printf("apply quest progress player=%d: %v", player.playerID, err)
			return
		}
		var matchesPlayed, wins int
		if err := transaction.QueryRowContext(ctx, `
			SELECT COUNT(DISTINCT room_id),
			       COUNT(DISTINCT room_id) FILTER (WHERE won)
			FROM matches WHERE player_id = $1
		`, player.playerID).Scan(&matchesPlayed, &wins); err != nil {
			log.Printf("count player matches: %v", err)
			continue
		}
		var currentNovice bool
		if err := transaction.QueryRowContext(ctx,
			`SELECT COALESCE(novice, FALSE) FROM players WHERE id = $1`,
			player.playerID,
		).Scan(&currentNovice); err != nil {
			log.Printf("load player novice flag: %v", err)
			continue
		}
		newNovice := noviceAfterMatches(matchesPlayed, wins, currentNovice)
		if _, err := transaction.ExecContext(ctx, `
			UPDATE players SET matches_played = $2, novice = $3 WHERE id = $1
		`, player.playerID, matchesPlayed, newNovice); err != nil {
			log.Printf("update player novice state: %v", err)
		}
	}
	if err := transaction.Commit(); err != nil {
		log.Printf("commit match result: %v", err)
	}
}

func (h *wsHub) broadcastRoom(roomID int64, exceptID int64, message wsOutgoing) {
	h.mu.Lock()
	room := h.rooms[roomID]
	var targets []*wsClient
	if room != nil {
		targets = roomClientsLocked(room, exceptID)
	}
	h.mu.Unlock()
	h.sendToClients(targets, message)
}

// broadcastRoomCritical is for the one message a client cannot infer or
// recover: match_finished. If the per-client send buffer is full, the sender
// waits briefly for the writer instead of silently dropping the result.
func (h *wsHub) broadcastRoomCritical(roomID int64, exceptID int64, message wsOutgoing) {
	h.mu.Lock()
	room := h.rooms[roomID]
	var targets []*wsClient
	if room != nil {
		targets = roomClientsLocked(room, exceptID)
	}
	h.mu.Unlock()
	h.sendToClientsCritical(targets, message)
}

func (h *wsHub) sendToClients(clients []*wsClient, message wsOutgoing) {
	h.sendToClientsMode(clients, message, false)
}

func (h *wsHub) sendToClientsCritical(clients []*wsClient, message wsOutgoing) {
	h.sendToClientsMode(clients, message, true)
}

func (h *wsHub) sendToClientsMode(clients []*wsClient, message wsOutgoing, critical bool) {
	if len(clients) == 0 {
		return
	}
	data, err := json.Marshal(message)
	if err != nil {
		log.Printf("websocket marshal: %v", err)
		return
	}
	for _, client := range clients {
		if critical {
			client.trySendCritical(data)
			continue
		}
		client.trySend(data)
	}
}

func roomClientsLocked(room *wsRoom, exceptID int64) []*wsClient {
	clients := make([]*wsClient, 0, room.humanCount)
	for index := 0; index < roomSlots; index++ {
		client := room.players[index]
		if client != nil && client.id != exceptID {
			clients = append(clients, client)
		}
	}
	return clients
}

func lobbyPlayersLocked(room *wsRoom) []wsMatchPlayer {
	players := make([]wsMatchPlayer, 0, room.humanCount)
	for slot := 0; slot < roomSlots; slot++ {
		player := room.players[slot]
		if player == nil {
			continue
		}
		players = append(players, wsMatchPlayer{
			ID:           player.id,
			AccountID:    player.playerID,
			Name:         player.name,
			Class:        clampClass(player.class),
			Team:         slot / 3,
			Slot:         slot,
			MaxHP:        player.maxHP,
			HP:           player.hp,
			AttackDamage: player.attackDamage,
			SkinID:       player.skinID,
			DarkSkinID:   player.darkSkinID,
			WeaponID:     player.weaponID,
			ShieldID:     player.shieldID,
		})
	}
	return players
}

func maxInt64(a int64, b int64) int64 {
	if a > b {
		return a
	}
	return b
}

func findRoomPlayerLocked(room *wsRoom, playerID int64) *wsClient {
	for index := 0; index < roomSlots; index++ {
		client := room.players[index]
		if client != nil && client.id == playerID {
			return client
		}
	}
	return nil
}

func roomSlotOf(room *wsRoom, client *wsClient) int {
	for index := 0; index < roomSlots; index++ {
		if room.players[index] == client {
			return index
		}
	}
	// A frozen (disconnected) player is not in players[] any more; his slot is
	// remembered so the ordinary detach path can still replace him with a bot.
	if room.ghosts != nil && room.ghosts[client.playerID] == client {
		return client.graceSlot
	}
	return -1
}

func teamHumanCount(room *wsRoom, team int) int {
	count := 0
	for index := team * 3; index < team*3+3; index++ {
		if room.players[index] != nil {
			count++
		}
	}
	return count
}

func resolveClass(message wsIncoming) int {
	switch strings.ToLower(strings.TrimSpace(message.ClassName)) {
	case "warrior":
		return 0
	case "mage":
		return 1
	case "fairy":
		return 2
	}
	if message.Class >= 0 && message.Class <= 2 {
		return message.Class
	}
	return -1
}

func calculateDamageFor(attackDamage float64, class int, skill string) float64 {
	base := attackDamage
	if base <= 0 {
		if class < 0 || class >= len(classBaseDamage) {
			class = 0
		}
		base = classBaseDamage[class]
	}
	multiplier := 1.0
	switch strings.ToLower(skill) {
	case "shadow_assassin":
		multiplier = 1.4
	case "fear_ult":
		multiplier = 1.3
	case "crit_shot":
		multiplier = 2.5
	case "stun_shot", "stun":
		multiplier = 0.9
	case "root":
		multiplier = 0.8
	case "ult_lightning_storm":
		// The storm ticks at MAGE_STORM_DAMAGE (70) x 0.75-1.25 x 2 outgoing
		// on the client, i.e. 105-175 per normal tick (210-350 on an ultimate
		// crit, clipped to 250). 1.4 keeps the server base at 54.6 for the
		// client's 39 mage damage and its 70 damage tick, so a normal tick
		// arrives in full and the hard cap below stops a forged crit.
		multiplier = 1.4
	}
	damage := math.Round(base*multiplier*100) / 100
	if damage < 1 {
		return 1
	}
	if damage > 100000 {
		return 100000
	}
	return damage
}

func (c *wsClient) readPump() {
	defer func() {
		c.hub.removeClient(c)
		c.close()
	}()
	c.conn.SetReadLimit(wsMaxMessageSize)
	_ = c.conn.SetReadDeadline(time.Now().Add(wsPongWait))
	c.conn.SetPongHandler(func(string) error {
		return c.conn.SetReadDeadline(time.Now().Add(wsPongWait))
	})
	for {
		_, data, err := c.conn.ReadMessage()
		if err != nil {
			return
		}
		var message wsIncoming
		if err := json.Unmarshal(data, &message); err != nil {
			continue
		}
		// A state packet is fanned out to five peers and bot_states to the
		// whole room, so the two hot types carry a per-connection budget. The
		// legit client peaks at 24/s; a broken loop at 100 Hz used to multiply
		// every room's broadcast by four. shell_state (10 Hz from the host) and
		// attack are the second fan-out group and carry their own budget: a
		// flood of 1000 packets used to reach 945/1000 relayed.
		now := time.Now()
		switch message.Type {
		case "state", "bot_states":
			if !c.allowHotPacket(now) {
				continue
			}
		case "shell_state", "attack":
			if !c.allowCombatPacket(now) {
				continue
			}
		}
		// Every packet proves this socket's page is still running; the
		// heartbeat and the silent-host watchdog hang off that proof.
		c.hub.noteActivity(c)
		switch message.Type {
		case "join":
			c.hub.joinMatchmaking(c, message)
		case "start_room":
			c.hub.startTestRoom(c)
		case "fill_bots":
			c.hub.fillBotsNow(c)
		case "client_ready":
			c.hub.clientReady(c)
		case "state":
			c.hub.updateState(c, message)
		case "attack":
			c.hub.relayAttack(c, message)
		case "attack_intent":
			c.hub.handleAttackIntent(c, message)
		case "stats":
			c.hub.relayStats(c, message)
		case "heal":
			c.hub.relayHeal(c, message)
		case "blessing":
			c.hub.relayBlessing(c, message)
		case "death":
			c.hub.relayDeath(c)
		case "respawn":
			c.hub.relayRespawn(c, message)
		case "bot_states":
			c.hub.relayBotStates(c, message)
		case "bot_damage":
			c.hub.handleBotDamage(c, message)
		case "shell_state":
			c.hub.relayShellState(c, message)
		case "shell_attack":
			c.hub.handleShellAttack(c, message)
		case "world_damage":
			c.hub.handleWorldDamage(c, message)
		case "coin_pickup":
			c.hub.handleCoinPickup(c, message)
		case "coin_state":
			c.hub.handleCoinState(c, message)
		case "buy_item":
			c.hub.handleBuyItem(c, message)
		case "crystal_pickup":
			c.hub.handleCrystalPickup(c, message)
		case "crystal_deliver":
			c.hub.handleCrystalDeliver(c, message)
		case "match_event":
			c.hub.handleMatchEvent(c, message)
		}
	}
}

// allowHotPacket applies the once-per-second budget to state and bot_states.
// It runs on the read goroutine only. Packets over budget are dropped, never
// closed: a client that bursts after a lag spike must keep its match.
func (c *wsClient) allowHotPacket(now time.Time) bool {
	if now.Sub(c.hotWindow) >= time.Second {
		c.hotWindow = now
		c.hotCount = 0
	}
	if c.hotCount >= wsHotPacketsPerSecond {
		return false
	}
	c.hotCount++
	return true
}

// allowCombatPacket applies the once-per-second budget to shell_state and
// attack, the second fan-out group. It runs on the read goroutine only.
// Packets over budget are dropped, never closed: a client that bursts after a
// lag spike must keep its match. The drop count is logged at most once per
// wsCombatDropLogPeriod, when the next window rolls over.
func (c *wsClient) allowCombatPacket(now time.Time) bool {
	if now.Sub(c.combatWindow) >= time.Second {
		if c.combatDropped > 0 && (c.combatDropLogAt.IsZero() || now.Sub(c.combatDropLogAt) >= wsCombatDropLogPeriod) {
			log.Printf("[WS] combat flood id=%d dropped=%d cap=%d/s", c.id, c.combatDropped, wsCombatPacketsPerSecond)
			c.combatDropped = 0
			c.combatDropLogAt = now
		}
		c.combatWindow = now
		c.combatCount = 0
	}
	if c.combatCount >= wsCombatPacketsPerSecond {
		c.combatDropped++
		return false
	}
	c.combatCount++
	return true
}

func (c *wsClient) writePump() {
	ticker := time.NewTicker(wsPingPeriod)
	defer func() {
		ticker.Stop()
		c.close()
	}()
	for {
		select {
		case <-c.done:
			_ = c.conn.WriteControl(
				websocket.CloseMessage,
				websocket.FormatCloseMessage(websocket.CloseNormalClosure, ""),
				time.Now().Add(wsWriteWait),
			)
			return
		case data := <-c.send:
			_ = c.conn.SetWriteDeadline(time.Now().Add(wsWriteWait))
			if err := c.conn.WriteMessage(websocket.TextMessage, data); err != nil {
				return
			}
		case <-ticker.C:
			_ = c.conn.SetWriteDeadline(time.Now().Add(wsWriteWait))
			if err := c.conn.WriteMessage(websocket.PingMessage, nil); err != nil {
				return
			}
		}
	}
}

func (c *wsClient) sendJSON(message wsOutgoing) {
	data, err := json.Marshal(message)
	if err != nil {
		log.Printf("websocket marshal: %v", err)
		return
	}
	c.trySend(data)
}

func (c *wsClient) trySend(data []byte) {
	select {
	case <-c.done:
		return
	default:
	}
	select {
	case c.send <- data:
	default:
	}
}

// trySendCritical must not silently lose the message. It first tries the normal
// non-blocking path, then waits up to wsCriticalSendWait for the writer. If the
// buffer is still full the connection is closed: the client sees a disconnect
// and can abort locally, which is better than a results screen that never opens.
func (c *wsClient) trySendCritical(data []byte) bool {
	select {
	case <-c.done:
		return false
	default:
	}
	select {
	case c.send <- data:
		return true
	default:
	}
	timer := time.NewTimer(wsCriticalSendWait)
	defer timer.Stop()
	select {
	case c.send <- data:
		return true
	case <-c.done:
		return false
	case <-timer.C:
		log.Printf("[WS] critical message could not be queued (client buffer full); closing client")
		c.close()
		return false
	}
}

func (c *wsClient) close() {
	c.closeOnce.Do(func() {
		close(c.done)
		if c.conn != nil {
			_ = c.conn.Close()
		}
	})
}

// disconnectAfterLastWords queues the final packet and closes the socket a
// moment later. Calling close() right after sendJSON races the pending write in
// writePump: done and send are both ready, the select picks at random, and the
// very packet that explains the disconnect could be dropped. The caller has
// already removed this socket from the room, so the short extra window changes
// nothing for the match.
func (c *wsClient) disconnectAfterLastWords(message wsOutgoing) {
	if c == nil {
		return
	}
	c.sendJSON(message)
	time.AfterFunc(sessionTakenOverCloseDelay, c.close)
}

func finite(value float64) bool {
	return !math.IsNaN(value) && !math.IsInf(value, 0) && math.Abs(value) < 1e7
}

// The arena is roughly 80x60; clamp every server-owned drop/respawn point so
// a broken or hostile client cannot park the shard out of reach.
func clampArenaX(value float64) float64 {
	return math.Max(-52, math.Min(52, value))
}

func clampArenaZ(value float64) float64 {
	return math.Max(-37, math.Min(37, value))
}
