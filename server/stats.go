package main

import (
	"context"
	"crypto/sha256"
	"crypto/subtle"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"html"
	"log"
	"net"
	"net/http"
	"os"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"
)

// Player analytics for three-skies. Mirrors the Antivirus dashboard: a
// token-protected page, platform detection and a separate bucket for junk
// traffic (VK crawlers, link previews, headless browsers) so bot launches
// never pollute the real player numbers.

const (
	// maxStatsEventsPerRequest caps one unauthenticated batch. The real client
	// flushes at 8 events; a larger request is a client bug or an attempt to
	// amplify writes, so it is rejected instead of silently truncated.
	maxStatsEventsPerRequest = 50
	// statsBatchWriteTimeout bounds all INSERTs of one batch together. It is
	// inside apiRequestTimeout (5 s) so the handler stops writing before the
	// HTTP deadline answers 503.
	statsBatchWriteTimeout = 4 * time.Second
	// statsInsertTimeout is the per-INSERT ceiling for callers that are not an
	// API request (page_view tracking on a static route has no deadline).
	statsInsertTimeout = 5 * time.Second
)

type statsEvent struct {
	TS        time.Time      `json:"ts"`
	App       string         `json:"app"`
	Event     string         `json:"event"`
	PlayerID  int64          `json:"player_id"`
	Session   string         `json:"session"`
	Platform  string         `json:"platform"`
	Screen    string         `json:"screen"`
	UserAgent string         `json:"ua"`
	IsBot     bool           `json:"is_bot"`
	Payload   map[string]any `json:"payload"`
}

type statsStore struct {
	mu     sync.Mutex
	events []statsEvent
}

var stats = &statsStore{events: make([]statsEvent, 0, 4096)}

// statsToken returns the dashboard token from the environment only: STATS_TOKEN
// first, then ADMIN_TOKEN (the documented dashboard link uses the admin token).
// There is deliberately no default, so when both are empty the stats endpoints
// stay closed instead of accepting a well-known value.
func statsToken() string {
	if value := strings.TrimSpace(os.Getenv("STATS_TOKEN")); value != "" {
		return value
	}
	return strings.TrimSpace(os.Getenv("ADMIN_TOKEN"))
}

// statsTokenConfigured tells the dashboard whether the environment actually
// carries a token. The page uses it to explain a closed dashboard instead of
// showing a bare 403 that looks like a wrong token.
func statsTokenConfigured() bool {
	return statsToken() != ""
}

// statsLocation pins day buckets to Moscow time. The players and the project
// are Russian while the container runs in UTC, so calendar days must not drift
// by three hours.
var statsLocation = time.FixedZone("MSK", 3*60*60)

const (
	defaultStatsDays = 7
	onlineWindow     = 90 * time.Second
)

// statsDaysParam reads the dashboard period. Only 1, 7 and 30 are supported;
// anything else (including a missing parameter) falls back to 7 so old links
// keep working.
func statsDaysParam(r *http.Request) int {
	raw := strings.TrimSpace(r.URL.Query().Get("days"))
	if raw == "" {
		return defaultStatsDays
	}
	value, err := strconv.Atoi(raw)
	if err != nil {
		return defaultStatsDays
	}
	switch value {
	case 1, 7, 30:
		return value
	}
	return defaultStatsDays
}

func statsDayKey(t time.Time) string {
	return t.In(statsLocation).Format("2006-01-02")
}

// statsWindowStart is the first moment of the oldest of the `days` calendar
// days that end today (Moscow time): 1 = today only, 7 = today and six days
// back, 30 = today and 29 days back.
func statsWindowStart(now time.Time, days int) time.Time {
	if days != 1 && days != 7 && days != 30 {
		days = defaultStatsDays
	}
	local := now.In(statsLocation)
	startOfToday := time.Date(local.Year(), local.Month(), local.Day(), 0, 0, 0, 0, statsLocation)
	return startOfToday.AddDate(0, 0, -(days - 1))
}

// statsRequestAuthorized accepts the existing query token and, as an
// alternative, X-Stats-Token or Authorization: Bearer. An empty configured
// token denies every request (fail-closed).
func (service *api) statsRequestAuthorized(r *http.Request) bool {
	expected := statsToken()
	if expected == "" {
		return false
	}
	supplied := strings.TrimSpace(r.URL.Query().Get("token"))
	if supplied == "" {
		supplied = strings.TrimSpace(r.Header.Get("X-Stats-Token"))
	}
	if supplied == "" {
		auth := strings.TrimSpace(r.Header.Get("Authorization"))
		if len(auth) > 7 && strings.EqualFold(auth[:7], "bearer ") {
			supplied = strings.TrimSpace(auth[7:])
		}
	}
	if supplied == "" {
		return false
	}
	return subtle.ConstantTimeCompare([]byte(supplied), []byte(expected)) == 1
}

func statsNoStore(w http.ResponseWriter) {
	w.Header().Set("Cache-Control", "no-store")
}

func (service *api) ensureStatsTable(ctx interface{ Done() <-chan struct{} }) {
	// Kept for callers that want a synchronous check; the real work is lazy.
	_ = ctx
}

func createStatsTable(ctx interface{}) error {
	return nil
}

func initStatsTable(db *sql.DB) error {
	if db == nil {
		return nil
	}
	_, err := db.Exec(`
		CREATE TABLE IF NOT EXISTS stats_events (
			id BIGSERIAL PRIMARY KEY,
			ts TIMESTAMPTZ NOT NULL DEFAULT NOW(),
			app TEXT NOT NULL DEFAULT 'three-skies',
			event TEXT NOT NULL,
			player_id BIGINT NOT NULL DEFAULT 0,
			session_id TEXT NOT NULL DEFAULT '',
			platform TEXT NOT NULL DEFAULT '',
			screen TEXT NOT NULL DEFAULT '',
			user_agent TEXT NOT NULL DEFAULT '',
			is_bot BOOLEAN NOT NULL DEFAULT FALSE,
			payload JSONB NOT NULL DEFAULT '{}'::jsonb
		);
		CREATE INDEX IF NOT EXISTS stats_events_ts_idx ON stats_events (ts);
		CREATE INDEX IF NOT EXISTS stats_events_event_idx ON stats_events (event);
		CREATE INDEX IF NOT EXISTS stats_events_player_idx ON stats_events (player_id);
	`)
	return err
}

func (store *statsStore) add(events ...statsEvent) {
	store.mu.Lock()
	defer store.mu.Unlock()
	for _, event := range events {
		if event.TS.IsZero() {
			event.TS = time.Now()
		}
		if event.App == "" {
			event.App = "three-skies"
		}
		store.events = append(store.events, event)
	}
	if len(store.events) > 20000 {
		store.events = store.events[len(store.events)-20000:]
	}
}

func (store *statsStore) snapshot() []statsEvent {
	store.mu.Lock()
	defer store.mu.Unlock()
	out := make([]statsEvent, len(store.events))
	copy(out, store.events)
	return out
}

func (service *api) recordStats(ctx context.Context, event statsEvent) {
	if event.TS.IsZero() {
		event.TS = time.Now()
	}
	if event.App == "" {
		event.App = "three-skies"
	}
	stats.add(event)
	db := service.db
	if db == nil || !service.dbReady.Load() {
		return
	}
	if ctx == nil {
		ctx = context.Background()
	}
	if deadline, ok := ctx.Deadline(); !ok || time.Until(deadline) > statsInsertTimeout {
		var cancel context.CancelFunc
		ctx, cancel = context.WithTimeout(ctx, statsInsertTimeout)
		defer cancel()
	}
	payload, _ := json.Marshal(event.Payload)
	if len(payload) == 0 {
		payload = []byte("{}")
	}
	_, err := db.ExecContext(ctx,
		`INSERT INTO stats_events (ts, app, event, player_id, session_id, platform, screen, user_agent, is_bot, payload)
		 VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)`,
		event.TS, event.App, event.Event, event.PlayerID, event.Session,
		event.Platform, event.Screen, event.UserAgent, event.IsBot, string(payload),
	)
	if err != nil {
		log.Printf("[stats] insert: %v", err)
	}
}

func isBotUserAgent(ua string) bool {
	lower := strings.ToLower(ua)
	markers := []string{
		"bot", "crawler", "spider", "preview", "headless", "python-requests",
		"curl/", "wget/", "facebookexternalhit", "telegrambot", "whatsapp",
		"slurp", "bingbot", "googlebot", "yandex", "ahrefs", "semrush",
		"lighthouse", "pagespeed", "vkbot", "vkshare", "ok.ru bot",
	}
	for _, marker := range markers {
		if strings.Contains(lower, marker) {
			return true
		}
	}
	return false
}

// statsPlatform* are the canonical storefront keys the dashboard groups by.
// They are exactly the values stored in players.platform ('standalone' is the
// direct, own-site build) while page views arrive as raw strings such as
// "VK/Android" or "Pikabu/Desktop" and are normalized by statsPlatformKey.
const (
	statsPlatformVK         = "vk"
	statsPlatformOK         = "ok"
	statsPlatformPikabu     = "pikabu"
	statsPlatformStandalone = "standalone"
	statsPlatformOther      = "other"
)

// statsPlatformKeys is the fixed display and filter order. Every key is always
// present in the dashboard (zeros included) so a platform that has no traffic
// yet stays visible instead of silently disappearing from the legend.
var statsPlatformKeys = []string{
	statsPlatformVK,
	statsPlatformOK,
	statsPlatformPikabu,
	statsPlatformStandalone,
	statsPlatformOther,
}

var statsPlatformLabels = map[string]string{
	statsPlatformVK:         "ВКонтакте",
	statsPlatformOK:         "Одноклассники",
	statsPlatformPikabu:     "Пикабу",
	statsPlatformStandalone: "Прямой вход",
	statsPlatformOther:      "Другое",
}

var statsPlatformBadges = map[string]string{
	statsPlatformVK:         "vk",
	statsPlatformOK:         "ok",
	statsPlatformPikabu:     "pikabu",
	statsPlatformStandalone: "direct",
	statsPlatformOther:      "other",
}

// statsPlatformKey maps any stored or reported platform string to one of the
// canonical keys. An empty value means the traffic source was not recorded and
// falls into "other" (it is definitely not a known storefront).
func statsPlatformKey(raw string) string {
	value := strings.ToLower(strings.TrimSpace(raw))
	switch {
	case value == "":
		return statsPlatformOther
	case strings.Contains(value, "pikabu"), strings.Contains(value, "пикабу"):
		return statsPlatformPikabu
	case strings.HasPrefix(value, "vk"), value == "vkontakte", value == "вконтакте":
		return statsPlatformVK
	case strings.HasPrefix(value, "ok"), value == "odnoklassniki", value == "одноклассники":
		return statsPlatformOK
	case value == "standalone", value == "direct", value == "own",
		strings.HasPrefix(value, "web"), strings.HasPrefix(value, "site"):
		return statsPlatformStandalone
	}
	return statsPlatformOther
}

func statsPlatformLabel(key string) string {
	if label, ok := statsPlatformLabels[key]; ok {
		return label
	}
	return key
}

func statsPlatformBadge(key string) string {
	if badge, ok := statsPlatformBadges[key]; ok {
		return badge
	}
	return statsPlatformOther
}

// statsPlatformFilter reads the optional ?platform= dashboard filter. It
// accepts canonical keys, labels and the alias "direct" for the own-site build;
// anything unknown means "all platforms" so old links keep working.
func statsPlatformFilter(r *http.Request) string {
	raw := strings.ToLower(strings.TrimSpace(r.URL.Query().Get("platform")))
	switch raw {
	case "", "all", "все":
		return ""
	case "direct", "standalone", "прямой вход":
		return statsPlatformStandalone
	}
	for _, key := range statsPlatformKeys {
		if raw == key || raw == strings.ToLower(statsPlatformLabels[key]) {
			return key
		}
	}
	return ""
}

// isPikabuSurface recognises the Pikabu mini-app: the game is framed by
// games.pikabu.ru and the SDK launch may carry pikabu_* / pkb_* parameters.
func isPikabuSurface(r *http.Request) bool {
	if strings.Contains(strings.ToLower(r.Referer()), "pikabu.ru") {
		return true
	}
	for key := range r.URL.Query() {
		lower := strings.ToLower(key)
		if strings.HasPrefix(lower, "pikabu_") || strings.HasPrefix(lower, "pkb_") {
			return true
		}
	}
	return false
}

func guessPlatform(r *http.Request) string {
	ua := strings.ToLower(r.UserAgent())
	surface := ""
	if isPikabuSurface(r) {
		surface = "Pikabu"
	} else if strings.Contains(r.Referer(), "vk.com") || strings.Contains(r.Referer(), "vk.ru") ||
		r.URL.Query().Get("vk_app_id") != "" || r.URL.Query().Get("vk_platform") != "" {
		surface = "VK"
	} else if strings.Contains(r.Referer(), "ok.ru") || r.URL.Query().Get("vk_client") == "ok" {
		surface = "OK"
	}
	device := "Desktop"
	if strings.Contains(ua, "iphone") || strings.Contains(ua, "ipad") || strings.Contains(ua, "ipod") {
		device = "iOS"
	} else if strings.Contains(ua, "android") {
		device = "Android"
	}
	if surface != "" {
		return surface + "/" + device
	}
	return "Web/" + device
}

func hashIP(r *http.Request) string {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		host = r.RemoteAddr
	}
	sum := sha256.Sum256([]byte("three-skies|" + host))
	return hex.EncodeToString(sum[:8])
}

func (service *api) handleStatsEvent(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"success": false, "error": "POST only"})
		return
	}
	r.Body = http.MaxBytesReader(w, r.Body, 128<<10)
	decoder := json.NewDecoder(r.Body)
	decoder.DisallowUnknownFields()
	var body struct {
		Events []statsEvent `json:"events"`
	}
	if err := decoder.Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"success": false, "error": "bad json"})
		return
	}
	if len(body.Events) > maxStatsEventsPerRequest {
		writeJSON(w, http.StatusBadRequest, map[string]any{"success": false, "error": "batch_too_large"})
		return
	}
	now := time.Now()
	// One deadline for the whole batch: if the database hangs, every remaining
	// INSERT fails fast instead of each one waiting for its own timeout.
	ctx, cancel := context.WithTimeout(r.Context(), statsBatchWriteTimeout)
	defer cancel()
	for index := range body.Events {
		event := &body.Events[index]
		event.Event = strings.TrimSpace(event.Event)
		if event.Event == "" || len(event.Event) > 48 {
			continue
		}
		event.Platform = truncate(event.Platform, 32)
		event.Screen = truncate(event.Screen, 48)
		event.UserAgent = truncate(event.UserAgent, 256)
		event.Session = truncate(event.Session, 64)
		if event.TS.IsZero() || event.TS.After(now.Add(2*time.Minute)) || event.TS.Before(now.Add(-24*time.Hour)) {
			event.TS = now
		}
		if isBotUserAgent(event.UserAgent) {
			event.IsBot = true
		}
		service.recordStats(ctx, *event)
		if ctx.Err() != nil {
			break
		}
	}
	writeJSON(w, http.StatusOK, map[string]any{"success": true})
}

func truncate(value string, limit int) string {
	if len(value) <= limit {
		return value
	}
	return value[:limit]
}

type statsAdFormat struct {
	Offered    int `json:"offered"`
	Watched    int `json:"watched"`
	Skipped    int `json:"skipped"`
	NotWatched int `json:"not_watched"`
	WatchRate  int `json:"watch_rate"`
}

type statsAdSummary struct {
	Offered    int                      `json:"offered"`
	Watched    int                      `json:"watched"`
	Skipped    int                      `json:"skipped"`
	NotWatched int                      `json:"not_watched"`
	WatchRate  int                      `json:"watch_rate"`
	Formats    map[string]statsAdFormat `json:"formats"`
}

type statsDay struct {
	Date        string `json:"date"`
	DAU         int    `json:"dau"`
	Sessions    int    `json:"sessions"`
	NewPlayers  int    `json:"new_players"`
	Matches     int    `json:"matches"`
	PageViews   int    `json:"page_views"`
	AdsOffered  int    `json:"ads_offered"`
	AdsWatched  int    `json:"ads_watched"`
	AdWatchRate int    `json:"ad_watch_rate"`
}

// statsPlatformSource is one row of the platform panel: a canonical storefront
// (vk, ok, pikabu, standalone/direct, other) with its traffic and players.
// players and new_players come from the players table, so a profile created by
// /api/pikabu/session is counted even before its first page view.
type statsPlatformSource struct {
	Key        string `json:"key"`
	Label      string `json:"label"`
	Badge      string `json:"badge"`
	PageViews  int    `json:"page_views"`
	Players    int    `json:"players"`
	NewPlayers int    `json:"new_players"`
	Registered int    `json:"registered"`
	Share      int    `json:"share"`
}

type statsSummary struct {
	GeneratedAt      time.Time      `json:"generated_at"`
	WindowDays       int            `json:"window_days"`
	PageViews        int            `json:"page_views"`
	JunkViews        int            `json:"junk_views"`
	VKJunkViews      int            `json:"vk_junk_views"`
	PikabuJunkViews  int            `json:"pikabu_junk_views"`
	Sessions         int            `json:"sessions"`
	UniquePlayers    int            `json:"unique_players"`
	NewPlayers       int            `json:"new_players"`
	ReturningPlayers int            `json:"returning_players"`
	ReturnedToday    int            `json:"returned_today"`
	Matches          int            `json:"matches"`
	OnlineNow        int            `json:"online_now"`
	Ads              statsAdSummary `json:"ads"`
	Platforms        map[string]int `json:"platforms"`
	JunkPlatforms    map[string]int `json:"junk_platforms"`
	// PlatformSources is the canonical platform breakdown (vk, ok, pikabu,
	// standalone, other) used by the dashboard panel and the platform filter.
	PlatformSources []statsPlatformSource `json:"platform_sources"`
	// NewPlayersByPlatform feeds the "Новые" card breakdown.
	NewPlayersByPlatform map[string]int `json:"new_players_by_platform"`
	Classes              map[string]int `json:"classes"`
	Results              map[string]int `json:"results"`
	Days                 []statsDay     `json:"days"`
	// DaysEvents keeps the old per-day event counter that the first dashboard
	// version exposed as "days"; the new "days" is the per-day table.
	DaysEvents map[string]int `json:"days_events"`
	Recent     []statsEvent   `json:"recent"`
}

func statsPayloadString(payload map[string]any, keys ...string) string {
	for _, key := range keys {
		value, ok := payload[key]
		if !ok {
			continue
		}
		if text, ok := value.(string); ok {
			text = strings.TrimSpace(text)
			if text != "" {
				return text
			}
		}
	}
	return ""
}

// statsAdFormatName normalizes the ad format across clients: the game sends
// "rewarded"/"interstitial", older builds and the Antivirus-style events use
// "kind", VK spells it "reward".
func statsAdFormatName(payload map[string]any) string {
	format := strings.ToLower(statsPayloadString(payload, "format", "kind", "ad_format"))
	switch format {
	case "rewarded", "reward", "rewarded_video", "rewardedvideo":
		return "rewarded"
	case "interstitial":
		return "interstitial"
	}
	return "other"
}

func statsPayloadBool(payload map[string]any, key string) bool {
	value, ok := payload[key]
	if !ok {
		return false
	}
	switch typed := value.(type) {
	case bool:
		return typed
	case float64:
		return typed != 0
	case int:
		return typed != 0
	case string:
		text := strings.ToLower(strings.TrimSpace(typed))
		return text == "true" || text == "1" || text == "ok" || text == "yes"
	}
	return false
}

// statsWatchRate is watched / offered: the share of ad offers that turned into
// a watched ad. When no offer was recorded (older builds) it falls back to the
// attempts so the number still means something.
func statsWatchRate(watched, offered, skipped int) int {
	denominator := offered
	if denominator <= 0 {
		denominator = watched + skipped
	}
	if denominator <= 0 {
		return 0
	}
	rate := watched * 100 / denominator
	if rate > 100 {
		rate = 100
	}
	if rate < 0 {
		rate = 0
	}
	return rate
}

func summarize(events []statsEvent) statsSummary {
	return summarizeWindow(events, defaultStatsDays, nil)
}

// summarizeWindow aggregates the non-bot traffic of the last `days` calendar
// days. firstSeen is the first ever activity per player (from the database when
// available): it is what distinguishes a new player from a returning one even
// when the first visit is older than the loaded window.
func summarizeWindow(events []statsEvent, days int, firstSeen map[int64]time.Time) statsSummary {
	if days != 1 && days != 7 && days != 30 {
		days = defaultStatsDays
	}
	now := time.Now()
	start := statsWindowStart(now, days)
	today := statsDayKey(now)
	summary := statsSummary{
		GeneratedAt:          now,
		WindowDays:           days,
		Platforms:            map[string]int{},
		JunkPlatforms:        map[string]int{},
		PlatformSources:      make([]statsPlatformSource, 0, len(statsPlatformKeys)),
		NewPlayersByPlatform: map[string]int{},
		Classes:              map[string]int{},
		Results:              map[string]int{},
		Days:                 make([]statsDay, 0, days),
		DaysEvents:           map[string]int{},
		Ads: statsAdSummary{Formats: map[string]statsAdFormat{
			"rewarded":     {},
			"interstitial": {},
		}},
	}
	sessions := map[string]bool{}
	online := map[string]bool{}
	players := map[int64]bool{}
	playerDays := map[int64]map[string]bool{}
	dayPlayers := map[string]map[int64]bool{}
	daySessions := map[string]map[string]bool{}
	dayAdsOffered := map[string]int{}
	dayAdsWatched := map[string]int{}
	dayPageViews := map[string]int{}
	dayMatches := map[string]int{}
	ads := map[string]*statsAdFormat{
		"rewarded":     {},
		"interstitial": {},
	}
	// firstSeen may be nil in unit tests or when the database is unavailable;
	// fall back to the oldest event in the loaded set.
	fallbackFirstSeen := map[int64]time.Time{}
	for _, event := range events {
		if event.IsBot {
			summary.JunkViews++
			key := event.Platform
			if key == "" {
				key = "unknown"
			}
			summary.JunkPlatforms[key]++
			if strings.HasPrefix(key, "VK") {
				summary.VKJunkViews++
			}
			if strings.HasPrefix(key, "Pikabu") {
				summary.PikabuJunkViews++
			}
			continue
		}
		// Online is session activity in the last 90 seconds. It is checked
		// before the window cut so a session that started just before
		// midnight still counts.
		if event.Session != "" && now.Sub(event.TS) <= onlineWindow {
			online[event.Session] = true
		}
		if event.PlayerID > 0 && !event.TS.After(now.Add(2*time.Minute)) {
			if current, ok := fallbackFirstSeen[event.PlayerID]; !ok || event.TS.Before(current) {
				fallbackFirstSeen[event.PlayerID] = event.TS
			}
		}
		if event.TS.Before(start) {
			continue
		}
		key := statsDayKey(event.TS)
		summary.DaysEvents[key]++
		if dayPlayers[key] == nil {
			dayPlayers[key] = map[int64]bool{}
			daySessions[key] = map[string]bool{}
		}
		if event.Event == "page_view" {
			summary.PageViews++
			platform := event.Platform
			if platform == "" {
				platform = "unknown"
			}
			summary.Platforms[platform]++
			dayPageViews[key]++
		}
		if event.Session != "" {
			sessions[event.Session] = true
			daySessions[key][event.Session] = true
		}
		if event.PlayerID > 0 {
			players[event.PlayerID] = true
			if playerDays[event.PlayerID] == nil {
				playerDays[event.PlayerID] = map[string]bool{}
			}
			playerDays[event.PlayerID][key] = true
			dayPlayers[key][event.PlayerID] = true
		}
		switch event.Event {
		case "match_start":
			summary.Matches++
			dayMatches[key]++
		case "match_end":
			if value, ok := event.Payload["result"].(string); ok && value != "" {
				summary.Results[value]++
			}
		case "ad_offer":
			format := statsAdFormatName(event.Payload)
			if ads[format] == nil {
				ads[format] = &statsAdFormat{}
			}
			ads[format].Offered++
			dayAdsOffered[key]++
		case "ad_result":
			format := statsAdFormatName(event.Payload)
			if ads[format] == nil {
				ads[format] = &statsAdFormat{}
			}
			if statsPayloadBool(event.Payload, "ok") {
				ads[format].Watched++
				dayAdsWatched[key]++
			} else {
				ads[format].Skipped++
			}
		}
		if class, ok := event.Payload["class"].(string); ok && class != "" && event.Event == "session_start" {
			summary.Classes[class]++
		}
	}
	summary.Sessions = len(sessions)
	summary.UniquePlayers = len(players)
	summary.OnlineNow = len(online)

	// Ads totals: offered is the funnel denominator, watched is a completed ad,
	// skipped is an attempt that ended without a reward, and not_watched is the
	// share of offers the player never completed (no click or closed early).
	for format, item := range ads {
		item.NotWatched = item.Offered - item.Watched
		if item.NotWatched < 0 {
			item.NotWatched = 0
		}
		item.WatchRate = statsWatchRate(item.Watched, item.Offered, item.Skipped)
		summary.Ads.Formats[format] = *item
		summary.Ads.Offered += item.Offered
		summary.Ads.Watched += item.Watched
		summary.Ads.Skipped += item.Skipped
	}
	summary.Ads.NotWatched = summary.Ads.Offered - summary.Ads.Watched
	if summary.Ads.NotWatched < 0 {
		summary.Ads.NotWatched = 0
	}
	summary.Ads.WatchRate = statsWatchRate(summary.Ads.Watched, summary.Ads.Offered, summary.Ads.Skipped)

	startOfToday := statsWindowStart(now, 1)
	newPerDay := map[string]int{}
	for playerID, playerDaySet := range playerDays {
		if len(playerDaySet) >= 2 {
			summary.ReturningPlayers++
		}
		first, ok := firstSeen[playerID]
		if !ok || first.IsZero() {
			first = fallbackFirstSeen[playerID]
		}
		if first.IsZero() {
			continue
		}
		if !first.Before(start) {
			summary.NewPlayers++
			newPerDay[statsDayKey(first)]++
		}
		if playerDaySet[today] && first.Before(startOfToday) {
			summary.ReturnedToday++
		}
	}

	for index := 0; index < days; index++ {
		date := statsDayKey(start.AddDate(0, 0, index))
		summary.Days = append(summary.Days, statsDay{
			Date:        date,
			DAU:         len(dayPlayers[date]),
			Sessions:    len(daySessions[date]),
			NewPlayers:  newPerDay[date],
			Matches:     dayMatches[date],
			PageViews:   dayPageViews[date],
			AdsOffered:  dayAdsOffered[date],
			AdsWatched:  dayAdsWatched[date],
			AdWatchRate: statsWatchRate(dayAdsWatched[date], dayAdsOffered[date], 0),
		})
	}

	// The database returns events newest-first, the in-memory ring returns
	// them oldest-first. Taking the last 60 before sorting showed the oldest
	// events on a long-running production window (the 09.12 dashboard still
	// displayed events from 21:19 while new sessions existed). Sort first,
	// then keep the newest 60.
	recent := append([]statsEvent(nil), events...)
	sort.Slice(recent, func(i, j int) bool { return recent[i].TS.After(recent[j].TS) })
	if len(recent) > 60 {
		recent = recent[:60]
	}
	summary.Recent = recent
	return summary
}

func (service *api) loadStatsEvents(limit int) []statsEvent {
	if service.db != nil && service.dbReady.Load() {
		rows, err := service.db.Query(
			`SELECT ts, event, player_id, session_id, platform, screen, user_agent, is_bot, payload
			 FROM stats_events ORDER BY ts DESC LIMIT $1`, limit)
		if err == nil {
			defer rows.Close()
			out := make([]statsEvent, 0, limit)
			for rows.Next() {
				var event statsEvent
				var payload []byte
				if err := rows.Scan(&event.TS, &event.Event, &event.PlayerID, &event.Session,
					&event.Platform, &event.Screen, &event.UserAgent, &event.IsBot, &payload); err != nil {
					continue
				}
				event.App = "three-skies"
				_ = json.Unmarshal(payload, &event.Payload)
				out = append(out, event)
			}
			return out
		}
		log.Printf("[stats] read: %v", err)
	}
	snapshot := stats.snapshot()
	if len(snapshot) > limit {
		snapshot = snapshot[len(snapshot)-limit:]
	}
	return snapshot
}

// loadStatsSince reads the events of one aggregation window. The database is
// the source of truth; the in-memory ring buffer keeps the dashboard alive
// when PostgreSQL is unavailable.
func (service *api) loadStatsSince(since time.Time) []statsEvent {
	const limit = 200000
	if service.db != nil && service.dbReady.Load() {
		rows, err := service.db.Query(
			`SELECT ts, event, player_id, session_id, platform, screen, user_agent, is_bot, payload
			 FROM stats_events WHERE ts >= $1 ORDER BY ts DESC LIMIT $2`, since, limit)
		if err == nil {
			defer rows.Close()
			out := make([]statsEvent, 0, 4096)
			for rows.Next() {
				var event statsEvent
				var payload []byte
				if err := rows.Scan(&event.TS, &event.Event, &event.PlayerID, &event.Session,
					&event.Platform, &event.Screen, &event.UserAgent, &event.IsBot, &payload); err != nil {
					continue
				}
				event.App = "three-skies"
				_ = json.Unmarshal(payload, &event.Payload)
				out = append(out, event)
			}
			return out
		}
		log.Printf("[stats] read window: %v", err)
	}
	snapshot := stats.snapshot()
	out := make([]statsEvent, 0, len(snapshot))
	for _, event := range snapshot {
		if !event.TS.Before(since) {
			out = append(out, event)
		}
	}
	return out
}

// loadPlayerFirstSeen returns the first ever activity of every known player.
// It is a small aggregate (one row per player), so it stays cheap and makes
// "new" vs "returning" correct even for players whose first visit is older
// than the loaded window.
func (service *api) loadPlayerFirstSeen() map[int64]time.Time {
	out := map[int64]time.Time{}
	if service.db != nil && service.dbReady.Load() {
		rows, err := service.db.Query(
			`SELECT player_id, MIN(ts) FROM stats_events WHERE player_id > 0 GROUP BY player_id`)
		if err == nil {
			defer rows.Close()
			for rows.Next() {
				var playerID int64
				var first time.Time
				if err := rows.Scan(&playerID, &first); err != nil {
					continue
				}
				out[playerID] = first
			}
			return out
		}
		log.Printf("[stats] first seen: %v", err)
	}
	for _, event := range stats.snapshot() {
		if event.PlayerID <= 0 {
			continue
		}
		if current, ok := out[event.PlayerID]; !ok || event.TS.Before(current) {
			out[event.PlayerID] = event.TS
		}
	}
	return out
}

// statsPlatformCounts is the per-storefront aggregate of the players table.
type statsPlatformCounts struct {
	registered map[string]int
	players    map[string]int
	newPlayers map[string]int
}

// loadPlatformCounts aggregates profiles by storefront. players.platform is the
// only place that knows about a Pikabu profile registered through
// /api/pikabu/session, so this aggregate is what puts Pikabu into the counters
// even when no stats event from that client has arrived yet.
func (service *api) loadPlatformCounts(since time.Time) statsPlatformCounts {
	counts := statsPlatformCounts{
		registered: map[string]int{},
		players:    map[string]int{},
		newPlayers: map[string]int{},
	}
	if service.db == nil || !service.dbReady.Load() {
		return counts
	}
	rows, err := service.db.Query(
		`SELECT COALESCE(NULLIF(LOWER(TRIM(platform)), ''), 'standalone'),
		        COUNT(*),
		        COUNT(*) FILTER (WHERE created_at >= $1),
		        COUNT(*) FILTER (WHERE last_seen_at >= $1)
		   FROM players GROUP BY 1`, since)
	if err != nil {
		log.Printf("[stats] platform counts: %v", err)
		return counts
	}
	defer rows.Close()
	for rows.Next() {
		var raw string
		var registered, newPlayers, active int
		if err := rows.Scan(&raw, &registered, &newPlayers, &active); err != nil {
			continue
		}
		key := statsPlatformKey(raw)
		counts.registered[key] += registered
		counts.newPlayers[key] += newPlayers
		counts.players[key] += active
	}
	return counts
}

// loadPlayerPlatforms returns the storefront of every known player. It lets the
// platform filter apply to game events, which carry a player id but no platform
// string (only page views know the surface directly).
func (service *api) loadPlayerPlatforms() map[int64]string {
	out := map[int64]string{}
	if service.db == nil || !service.dbReady.Load() {
		return out
	}
	rows, err := service.db.Query(
		`SELECT id, COALESCE(NULLIF(LOWER(TRIM(platform)), ''), 'standalone') FROM players`)
	if err != nil {
		log.Printf("[stats] player platforms: %v", err)
		return out
	}
	defer rows.Close()
	for rows.Next() {
		var playerID int64
		var platform string
		if err := rows.Scan(&playerID, &platform); err != nil {
			continue
		}
		out[playerID] = statsPlatformKey(platform)
	}
	return out
}

// filterStatsEvents keeps the events that belong to one canonical platform.
// Player events have no platform of their own, so the player's storefront wins;
// page views (player_id 0) fall back to the platform detected on the request.
func filterStatsEvents(events []statsEvent, platform string, playerPlatforms map[int64]string) []statsEvent {
	if platform == "" {
		return events
	}
	out := make([]statsEvent, 0, len(events))
	for _, event := range events {
		if event.PlayerID > 0 {
			if key, ok := playerPlatforms[event.PlayerID]; ok {
				if key == platform {
					out = append(out, event)
				}
				continue
			}
		}
		if event.Platform != "" && statsPlatformKey(event.Platform) == platform {
			out = append(out, event)
		}
	}
	return out
}

// platformSources builds the fixed-order platform panel. Page views come from
// the events of the window; players, registrations and new players come from
// the players table, so ВК, ОК, Пикабу and the direct build are all listed the
// same way and a new storefront is never invisible.
func (service *api) platformSources(events []statsEvent, since time.Time) []statsPlatformSource {
	views := map[string]int{}
	players := map[string]map[int64]bool{}
	for _, event := range events {
		if event.IsBot {
			continue
		}
		if event.Event == "page_view" {
			views[statsPlatformKey(event.Platform)]++
		}
		if event.PlayerID > 0 && event.Platform != "" {
			key := statsPlatformKey(event.Platform)
			if players[key] == nil {
				players[key] = map[int64]bool{}
			}
			players[key][event.PlayerID] = true
		}
	}
	counts := service.loadPlatformCounts(since)
	total := 0
	for _, key := range statsPlatformKeys {
		total += counts.players[key]
	}
	out := make([]statsPlatformSource, 0, len(statsPlatformKeys))
	for _, key := range statsPlatformKeys {
		source := statsPlatformSource{
			Key:        key,
			Label:      statsPlatformLabel(key),
			Badge:      statsPlatformBadge(key),
			PageViews:  views[key],
			Players:    counts.players[key],
			NewPlayers: counts.newPlayers[key],
			Registered: counts.registered[key],
		}
		if source.Players == 0 {
			source.Players = len(players[key])
		}
		if total > 0 {
			source.Share = source.Players * 100 / total
			if source.Share > 100 {
				source.Share = 100
			}
		}
		out = append(out, source)
	}
	return out
}

// statsForbiddenBody keeps the old error string for tools that already parse it
// and adds a reason only when the environment is the actual problem.
func statsForbiddenBody() map[string]any {
	body := map[string]any{"success": false, "error": "forbidden"}
	if !statsTokenConfigured() {
		body["reason"] = "stats_token_not_configured"
		body["hint"] = "set STATS_TOKEN (or ADMIN_TOKEN) in the RelaxDev project variables"
	}
	return body
}

func (service *api) handleStatsData(w http.ResponseWriter, r *http.Request) {
	statsNoStore(w)
	if !service.statsRequestAuthorized(r) {
		writeJSON(w, http.StatusForbidden, statsForbiddenBody())
		return
	}
	days := statsDaysParam(r)
	// The extra 90 seconds keep online_now correct for a session that started
	// just before midnight; the per-day aggregation cuts at the window start.
	since := statsWindowStart(time.Now(), days).Add(-onlineWindow)
	events := service.loadStatsSince(since)
	filter := statsPlatformFilter(r)
	filtered := events
	if filter != "" {
		filtered = filterStatsEvents(events, filter, service.loadPlayerPlatforms())
	}
	summary := summarizeWindow(filtered, days, service.loadPlayerFirstSeen())
	// The platform panel always lists every storefront (ВК, ОК, Пикабу, прямой
	// вход); the ?platform= filter narrows the totals above it, not the legend.
	summary.PlatformSources = service.platformSources(events, since)
	if summary.NewPlayersByPlatform == nil {
		summary.NewPlayersByPlatform = map[string]int{}
	}
	for _, source := range summary.PlatformSources {
		summary.NewPlayersByPlatform[source.Key] = source.NewPlayers
	}
	writeJSON(w, http.StatusOK, summary)
}

func (service *api) handleStatsPlayer(w http.ResponseWriter, r *http.Request) {
	statsNoStore(w)
	if !service.statsRequestAuthorized(r) {
		writeJSON(w, http.StatusForbidden, statsForbiddenBody())
		return
	}
	id := strings.TrimSpace(r.URL.Query().Get("id"))
	if id == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"success": false, "error": "id required"})
		return
	}
	events := service.loadStatsEvents(20000)
	out := make([]statsEvent, 0, 200)
	for _, event := range events {
		if fmt.Sprintf("%d", event.PlayerID) == id {
			out = append(out, event)
		}
	}
	writeJSON(w, http.StatusOK, map[string]any{"success": true, "events": out})
}

func (service *api) handleStatsReset(w http.ResponseWriter, r *http.Request) {
	statsNoStore(w)
	if !service.statsRequestAuthorized(r) {
		writeJSON(w, http.StatusForbidden, statsForbiddenBody())
		return
	}
	stats.mu.Lock()
	stats.events = stats.events[:0]
	stats.mu.Unlock()
	if service.db != nil && service.dbReady.Load() {
		if _, err := service.db.Exec(`TRUNCATE stats_events`); err != nil {
			log.Printf("[stats] truncate: %v", err)
		}
	}
	http.Redirect(w, r, "/stats/dashboard?token="+statsToken(), http.StatusSeeOther)
}

func (service *api) trackGamePage(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		gameRoot := r.URL.Path == "/game/" || r.URL.Path == "/game/index.html"
		vkGameRoot := r.URL.Path == "/game-vk/" || r.URL.Path == "/game-vk/index.html"
		if (gameRoot || vkGameRoot) && r.URL.Query().Get("v") == "" {
			// A VK webview can keep the old index.html with old fileSizes
			// after a redeploy. Redirect the entry point to a fresh URL so
			// the new loader (which asks the server for the real PCK size)
			// is the one that runs.
			w.Header().Set("Cache-Control", "no-store")
			prefix := "/game/"
			if vkGameRoot {
				prefix = "/game-vk/"
			}
			// Keep vk_user_id/sign/vk_ts and other launch params. Replacing the
			// whole query string made the URL fallback lose VK auth data.
			query := r.URL.Query()
			query.Set("v", webBuildVersion)
			http.Redirect(w, r, prefix+"?"+query.Encode(), http.StatusFound)
			return
		}
		if gameRoot || vkGameRoot {
			ua := r.UserAgent()
			service.recordStats(r.Context(), statsEvent{
				Event:     "page_view",
				Platform:  guessPlatform(r),
				UserAgent: ua,
				IsBot:     isBotUserAgent(ua),
				Payload:   map[string]any{"ip": hashIP(r), "ref": truncate(r.Referer(), 200)},
			})
		}
		next.ServeHTTP(w, r)
	})
}

func (service *api) handleStatsDashboard(w http.ResponseWriter, r *http.Request) {
	statsNoStore(w)
	// A missing environment variable used to look exactly like a wrong token
	// (a bare 403). Say so instead: the fix is in the RelaxDev project
	// variables, not in the URL.
	if !statsTokenConfigured() {
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		w.WriteHeader(http.StatusServiceUnavailable)
		fmt.Fprint(w, statsNotConfiguredHTML())
		return
	}
	if !service.statsRequestAuthorized(r) {
		http.Error(w, "forbidden", http.StatusForbidden)
		return
	}
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	fmt.Fprint(w, statsDashboardHTML(statsToken()))
}

// statsNotConfiguredHTML is the diagnostic page for an empty STATS_TOKEN /
// ADMIN_TOKEN: it names the variable, the panel path and never echoes secrets.
func statsNotConfiguredHTML() string {
	return `<!DOCTYPE html>
<html lang="ru"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Статистика не настроена</title>
<style>
body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;
background:radial-gradient(900px 460px at 50% -10%,#1a2a44 0%,#0a0f18 60%);
color:#e9edf5;font-family:'Segoe UI',system-ui,sans-serif;padding:24px}
.box{max-width:640px;background:linear-gradient(180deg,#121a27,#0e1520);border:1px solid #22314a;
border-radius:16px;padding:28px 30px}
h1{font-family:Georgia,serif;color:#f2c76e;font-size:26px;margin:0 0 10px}
p{line-height:1.55;margin:0 0 12px;color:#c7d2e5}
code{background:#1b2740;border-radius:6px;padding:1px 6px;color:#f2c76e}
ol{line-height:1.7;color:#c7d2e5;margin:0 0 14px;padding-left:22px}
.note{color:#8b97ab;font-size:13px}
</style></head><body><div class="box">
<h1>Статистика не настроена</h1>
<p>Сервер отвечает <b>503</b>, потому что переменная <code>STATS_TOKEN</code> не задана в
переменных проекта RelaxDev. Пока она пустая, дашборд и <code>/stats/data</code> закрыты
намеренно (fail-closed) — прежний токен <code>239837</code> удалён из кода.</p>
<ol>
<li>Откройте панель RelaxDev → проект <code>three-skies-server</code> → <b>Переменные</b>.</li>
<li>Добавьте <code>STATS_TOKEN</code> со случайным значением (например, 24+ символа).
Можно вместо него задать <code>ADMIN_TOKEN</code> — дашборд принимает его как fallback.</li>
<li>Перезапустите/передеплойте сервис, чтобы контейнер получил переменную.</li>
<li>Откройте <code>/stats/dashboard?token=&lt;значение&gt;</code>.</li>
</ol>
<p class="note">Проверка: без переменной этот ответ с 503 и есть доказательство, что дело
в env, а не в неверном токене. С неверным токеном при заданной переменной будет 403.</p>
</div></body></html>`
}

func esc(value any) string {
	return html.EscapeString(fmt.Sprintf("%v", value))
}

func statsDashboardHTML(token string) string {
	tokenJSON, _ := json.Marshal(token)
	return `<!DOCTYPE html>
<html lang="ru"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Небесные осколки — статистика</title>
<style>
:root{--bg:#0a0f18;--panel:#121a27;--panel2:#0e1520;--gold:#f2c76e;--gold2:#c9963c;--text:#e9edf5;--muted:#8b97ab;--ok:#5fe08a;--bad:#ff6b6b;--blue:#6fb6ff}
*{box-sizing:border-box}
body{margin:0;background:radial-gradient(1000px 500px at 50% -10%,#1a2a44 0%,var(--bg) 55%);color:var(--text);font-family:'Segoe UI',system-ui,sans-serif}
.wrap{max-width:1280px;margin:0 auto;padding:22px 20px 60px}
h1{font-family:Georgia,serif;font-weight:600;color:var(--gold);letter-spacing:.5px;margin:0 0 4px;font-size:30px}
.sub{color:var(--muted);font-size:13px;margin-bottom:18px}
.cards{display:grid;grid-template-columns:repeat(auto-fit,minmax(170px,1fr));gap:12px;margin-bottom:18px}
.card{background:linear-gradient(180deg,var(--panel),var(--panel2));border:1px solid #22314a;border-radius:14px;padding:14px 16px}
.card .k{color:var(--muted);font-size:12px;text-transform:uppercase;letter-spacing:.6px}
.card .v{font-size:28px;font-weight:700;margin-top:4px}
.card.gold .v{color:var(--gold)} .card.bad .v{color:var(--bad)} .card.ok .v{color:var(--ok)} .card.blue .v{color:var(--blue)}
.grid{display:grid;grid-template-columns:1fr 1fr;gap:14px}
@media(max-width:900px){.grid{grid-template-columns:1fr}}
.panel{background:linear-gradient(180deg,var(--panel),var(--panel2));border:1px solid #22314a;border-radius:14px;padding:14px 16px;margin-bottom:14px}
.panel h2{font-size:15px;color:var(--gold);margin:0 0 10px;font-weight:600;letter-spacing:.4px}
table{width:100%;border-collapse:collapse;font-size:13px}
th{color:var(--muted);text-align:left;font-weight:500;padding:5px 6px;border-bottom:1px solid #22314a}
td{padding:5px 6px;border-bottom:1px solid rgba(255,255,255,.04)}
tr:last-child td{border-bottom:none}
.tag{display:inline-block;padding:1px 8px;border-radius:999px;font-size:11px;background:#1b2740;color:#a9b8d0}
.tag.bot{background:#3a1620;color:#ff9aa3}
.tag.vk{background:#12305c;color:#8fc2ff}
.tag.ok{background:#3a2608;color:#ffb45e}
.tag.pikabu{background:#12351a;color:#7ee08a}
.tag.direct{background:#2a2313;color:var(--gold)}
.tag.other{background:#1b2740;color:#a9b8d0}
.legend{display:flex;gap:12px;flex-wrap:wrap;font-size:12px;color:var(--muted);margin:0 0 8px}
.bar{height:6px;background:#1b2740;border-radius:4px;overflow:hidden;margin-top:4px}
.bar i{display:block;height:100%;background:linear-gradient(90deg,var(--gold2),var(--gold))}
.toolbar{display:flex;gap:10px;flex-wrap:wrap;margin-bottom:14px;align-items:center}
.period{display:flex;gap:6px;background:#101827;border:1px solid #22314a;border-radius:12px;padding:4px}
.pbtn{background:transparent;border:1px solid transparent;border-radius:8px;padding:6px 12px;color:var(--muted)}
.pbtn:hover{color:var(--text)}
.pbtn.active{background:linear-gradient(180deg,#2a2313,#1d1a10);border-color:var(--gold2);color:var(--gold);font-weight:600}
.pbtn[data-platform="vk"].active{border-color:#2a6cb8;color:#8fc2ff}
.pbtn[data-platform="ok"].active{border-color:#b06810;color:#ffb45e}
.pbtn[data-platform="pikabu"].active{border-color:#3f8a35;color:#7ee08a}
.pbtn[data-platform="standalone"].active{border-color:var(--gold2);color:var(--gold)}
.rate{display:flex;align-items:center;gap:8px}
.rate .bar{flex:1;margin-top:0}
.rate b{font-weight:600;min-width:38px;text-align:right}
button{background:#182338;color:var(--text);border:1px solid #2a3d5c;border-radius:10px;padding:8px 12px;cursor:pointer;font-size:13px}
button.danger{color:#ffb0b0;border-color:#5a2630}
#status{color:var(--muted);font-size:12px;margin-left:auto;align-self:center}
.log{font-family:Consolas,monospace;font-size:12px;color:#c7d2e5;max-height:260px;overflow:auto}
.log div{padding:2px 0;border-bottom:1px solid rgba(255,255,255,.04)}
.muted{color:var(--muted)}
a{color:var(--blue)}
</style></head><body><div class="wrap">
<h1>Небесные осколки · статистика</h1>
<div class="sub">Площадки: ВКонтакте, Одноклассники, Пикабу и прямой вход. Игроки, матчи, реклама и возвраты. Мусорный трафик (боты ВК/Пикабу, краулеры, превью ссылок) считается отдельно и в игроков не входит.</div>
<div class="toolbar">
<div class="period" id="period">
<button class="pbtn" data-days="1">1 день</button>
<button class="pbtn active" data-days="7">7 дней</button>
<button class="pbtn" data-days="30">30 дней</button>
</div>
<div class="period" id="platformFilter">
<button class="pbtn active" data-platform="">Все площадки</button>
<button class="pbtn" data-platform="vk">ВКонтакте</button>
<button class="pbtn" data-platform="ok">Одноклассники</button>
<button class="pbtn" data-platform="pikabu">Пикабу</button>
<button class="pbtn" data-platform="standalone">Прямой вход</button>
</div>
<button onclick="load()">Обновить</button>
<button onclick="copyJson()">Скопировать JSON</button>
<button class="danger" onclick="resetStats()">Стереть статистику</button>
<span id="status">загрузка...</span>
</div>
<div class="cards" id="cards"></div>
<div class="grid">
<div class="panel"><h2>Реклама за период</h2><div id="ads"></div></div>
<div class="panel"><h2>Реклама по форматам</h2><div id="adformats"></div></div>
</div>
<div class="panel"><h2>Активность по дням</h2><div id="days"></div></div>
<div class="grid">
<div class="panel"><h2>Площадки (реальные игроки)</h2><div class="legend"><span class="tag vk">ВКонтакте</span><span class="tag ok">Одноклассники</span><span class="tag pikabu">Пикабу</span><span class="tag direct">Прямой вход</span></div><div id="platforms"></div></div>
<div class="panel"><h2>Мусорный трафик</h2><div id="junk"></div></div>
</div>
<div class="grid">
<div class="panel"><h2>Классы</h2><div id="classes"></div></div>
<div class="panel"><h2>Исходы матчей</h2><div id="results"></div></div>
</div>
<div class="panel"><h2>Последние события</h2><div class="log" id="log"></div></div>
<script>
const TOKEN = ` + string(tokenJSON) + `;
let lastData = null;
let currentDays = 7;
let currentPlatform = '';
const DAY_LABEL = {1:'1 день', 7:'7 дней', 30:'30 дней'};
const PLATFORM_SHORT = {vk:'ВК', ok:'ОК', pikabu:'Пикабу', standalone:'прямой', other:'другое'};
function el(id){return document.getElementById(id)}
function esc(s){return String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]))}
function platformTag(source){
  const key = String((source&&source.key)||'other');
  const badge = String((source&&source.badge)||key);
  const label = String((source&&source.label)||PLATFORM_SHORT[key]||key);
  return '<span class="tag '+esc(badge)+'">'+esc(label)+'</span>';
}
function platformName(raw){
  const value = String(raw||'').toLowerCase();
  if(!value) return '—';
  if(value.indexOf('pikabu') >= 0 || value.indexOf('пикабу') >= 0) return 'Пикабу';
  if(value.indexOf('vk') >= 0 || value.indexOf('вконтакте') >= 0) return 'ВКонтакте';
  if(value.indexOf('ok') >= 0 || value.indexOf('одноклассники') >= 0) return 'Одноклассники';
  if(value.indexOf('web') >= 0 || value.indexOf('standalone') >= 0 || value.indexOf('direct') >= 0) return 'Прямой вход';
  return raw;
}
function renderPlatforms(sources){
  sources = sources || [];
  if(!sources.length) return '<div class="muted">пока пусто</div>';
  return '<table><tr><th>Площадка</th><th>Игроки</th><th>Новые</th><th>Регистраций</th><th>Просмотры</th><th style="width:26%">Доля</th></tr>'+
    sources.map(function(p){
      const share = Math.max(0, Math.min(100, Number(p.share)||0));
      return '<tr><td>'+platformTag(p)+'</td><td>'+(p.players||0)+'</td><td>'+(p.new_players||0)+'</td><td>'+(p.registered||0)+'</td><td>'+(p.page_views||0)+'</td><td><div class="rate"><div class="bar"><i style="width:'+share+'%"></i></div><b>'+share+'%</b></div></td></tr>';
    }).join('')+'</table>';
}
function card(label,value,cls,hint){return '<div class="card '+cls+'"><div class="k">'+esc(label)+'</div><div class="v">'+esc(value)+'</div>'+(hint?'<div class="muted" style="font-size:12px;margin-top:2px">'+esc(hint)+'</div>':'')+'</div>'}
function rateCell(rate){const value=Math.max(0,Math.min(100,Number(rate)||0));return '<div class="rate"><div class="bar"><i style="width:'+value+'%"></i></div><b>'+value+'%</b></div>'}
function tableRows(map, total, firstHeader){
  const entries = Object.entries(map||{}).sort((a,b)=>b[1]-a[1]);
  if(!entries.length) return '<div class="muted">пока пусто</div>';
  const all = total || Math.max(...entries.map(e=>e[1]));
  return '<table><tr><th>'+esc(firstHeader||'Площадка')+'</th><th>Событий</th><th style="width:40%"></th></tr>'+
    entries.map(([k,v])=>'<tr><td>'+esc(k)+'</td><td>'+v+'</td><td><div class="bar"><i style="width:'+Math.round(v/all*100)+'%"></i></div></td></tr>').join('')+'</table>';
}
function setDays(days){
  currentDays = days;
  document.querySelectorAll('[data-days]').forEach(function(b){ b.classList.toggle('active', Number(b.dataset.days) === days); });
  load();
}
document.getElementById('period').addEventListener('click', function(e){
  const button = e.target.closest('[data-days]');
  if(!button) return;
  setDays(Number(button.dataset.days));
});
function setPlatform(platform){
  currentPlatform = platform || '';
  document.querySelectorAll('[data-platform]').forEach(function(b){ b.classList.toggle('active', String(b.dataset.platform||'') === currentPlatform); });
  load();
}
document.getElementById('platformFilter').addEventListener('click', function(e){
  const button = e.target.closest('[data-platform]');
  if(!button) return;
  setPlatform(button.dataset.platform||'');
});
function renderAds(ads){
  ads = ads || {};
  const formats = ads.formats || {};
  const rewarded = formats.rewarded || {};
  const interstitial = formats.interstitial || {};
  return '<table>'+
    '<tr><th>Показатель</th><th>Всего</th><th>Rewarded</th><th>Interstitial</th></tr>'+
    '<tr><td>Предложили</td><td>'+(ads.offered||0)+'</td><td>'+(rewarded.offered||0)+'</td><td>'+(interstitial.offered||0)+'</td></tr>'+
    '<tr><td>Посмотрели</td><td>'+(ads.watched||0)+'</td><td>'+(rewarded.watched||0)+'</td><td>'+(interstitial.watched||0)+'</td></tr>'+
    '<tr><td>Не посмотрели</td><td>'+(ads.not_watched||0)+'</td><td>'+(rewarded.not_watched||0)+'</td><td>'+(interstitial.not_watched||0)+'</td></tr>'+
    '<tr><td>Попытка без награды</td><td>'+(ads.skipped||0)+'</td><td>'+(rewarded.skipped||0)+'</td><td>'+(interstitial.skipped||0)+'</td></tr>'+
    '<tr><td>Watch rate</td><td>'+rateCell(ads.watch_rate)+'</td><td>'+rateCell(rewarded.watch_rate)+'</td><td>'+rateCell(interstitial.watch_rate)+'</td></tr>'+
    '</table>';
}
function renderAdFormats(ads){
  const formats = (ads && ads.formats) || {};
  const names = {rewarded:'Rewarded (x2)', interstitial:'Interstitial'};
  const rows = Object.keys(names).map(function(key){
    const item = formats[key] || {};
    return '<tr><td>'+esc(names[key])+'</td><td>'+(item.offered||0)+'</td><td>'+(item.watched||0)+'</td><td>'+rateCell(item.watch_rate)+'</td></tr>';
  });
  Object.keys(formats).forEach(function(key){
    if(names[key]) return;
    const item = formats[key] || {};
    rows.push('<tr><td>'+esc(key)+'</td><td>'+(item.offered||0)+'</td><td>'+(item.watched||0)+'</td><td>'+rateCell(item.watch_rate)+'</td></tr>');
  });
  return '<table><tr><th>Формат</th><th>Предложили</th><th>Посмотрели</th><th style="width:34%">Watch rate</th></tr>'+rows.join('')+'</table>';
}
function renderDays(rows){
  rows = rows || [];
  if(!rows.length) return '<div class="muted">пока пусто</div>';
  const ordered = rows.slice().sort(function(a,b){ return String(a.date) < String(b.date) ? 1 : -1; });
  return '<table><tr><th>Дата</th><th>DAU</th><th>Новые</th><th>Сессии</th><th>Матчи</th><th>Реклама (посм./предл.)</th><th style="width:26%">Watch rate</th><th>Просмотры</th></tr>'+
    ordered.map(function(d){
      return '<tr><td>'+esc(d.date)+'</td><td>'+(d.dau||0)+'</td><td>'+(d.new_players||0)+'</td><td>'+(d.sessions||0)+'</td><td>'+(d.matches||0)+'</td><td>'+(d.ads_watched||0)+' / '+(d.ads_offered||0)+'</td><td>'+rateCell(d.ad_watch_rate)+'</td><td>'+(d.page_views||0)+'</td></tr>';
    }).join('')+'</table>';
}
async function load(){
  try{
    el('status').textContent = 'загрузка...';
    const params = 'token='+encodeURIComponent(TOKEN)+'&days='+currentDays+(currentPlatform?'&platform='+encodeURIComponent(currentPlatform):'');
    const r = await fetch('/stats/data?'+params);
    if(r.status === 403){
      let detail = '';
      try{ const body = await r.json(); detail = body.hint || body.reason || body.error || ''; }catch(e){}
      throw new Error('HTTP 403 — токен не подходит. '+(detail||'Проверьте STATS_TOKEN в переменных проекта RelaxDev.'));
    }
    if(!r.ok) throw new Error('HTTP '+r.status);
    const d = await r.json(); lastData = d;
    const ads = d.ads || {};
    const byPlatform = d.new_players_by_platform || {};
    const newHint = ['vk','ok','pikabu','standalone'].map(function(key){
      return PLATFORM_SHORT[key]+' '+(byPlatform[key]||0);
    }).join(' · ');
    el('cards').innerHTML =
      card('Онлайн сейчас', d.online_now||0, 'ok')+
      card('DAU', d.unique_players||0, 'gold', 'уникальных за '+DAY_LABEL[currentDays])+
      card('Вернулись', d.returning_players||0, 'blue', 'играли 2+ дня')+
      card('Вернулись сегодня', d.returned_today||0, 'blue')+
      card('Новые', d.new_players||0, '', newHint)+
      card('Сессий', d.sessions||0, '')+
      card('Матчей', d.matches||0, '')+
      card('Просмотров страницы', d.page_views||0, 'blue')+
      card('Реклама: посмотрели', ads.watched||0, 'ok')+
      card('Реклама: не посмотрели', ads.not_watched||0, 'bad')+
      card('Watch rate', (ads.watch_rate||0)+'%', 'gold')+
      card('Мусорный трафик', d.junk_views||0, 'bad', 'из них ВК '+(d.vk_junk_views||0)+' · Пикабу '+(d.pikabu_junk_views||0));
    el('ads').innerHTML = renderAds(ads);
    el('adformats').innerHTML = renderAdFormats(ads);
    el('days').innerHTML = renderDays(d.days);
    el('platforms').innerHTML = renderPlatforms(d.platform_sources);
    el('junk').innerHTML = tableRows(d.junk_platforms, d.junk_views, 'Площадка');
    el('classes').innerHTML = tableRows(d.classes, 0, 'Класс');
    el('results').innerHTML = tableRows(d.results, 0, 'Исход');
    el('log').innerHTML = (d.recent||[]).map(e=>{
      const bot = e.is_bot ? ' <span class="tag bot">BOT</span>' : '';
      return '<div>'+esc(new Date(e.ts).toLocaleString())+' · <b>'+esc(e.event)+'</b>'+bot+
        ' · '+esc(platformName(e.platform))+' · player '+esc(e.player_id||'—')+
        (e.screen?' · '+esc(e.screen):'')+'</div>';
    }).join('') || '<div class="muted">пока пусто</div>';
    el('status').textContent = 'обновлено '+new Date(d.generated_at).toLocaleTimeString()+' · '+DAY_LABEL[currentDays]+(currentPlatform?' · '+PLATFORM_SHORT[currentPlatform]:'');
  }catch(e){ el('status').textContent = 'ошибка: '+e.message; }
}
function copyJson(){ if(lastData){ navigator.clipboard.writeText(JSON.stringify(lastData,null,2)); el('status').textContent='JSON скопирован'; } }
function resetStats(){ if(confirm('Стереть всю статистику? Это необратимо.')) location.href='/stats/reset?token='+encodeURIComponent(TOKEN); }
load(); setInterval(load, 15000);
</script>
</div></body></html>`
}
