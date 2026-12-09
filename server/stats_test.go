package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

// statsTestNow returns a fixed moment in the middle of a Moscow day so day
// buckets and the "today" checks are stable.
func statsTestNow() time.Time {
	local := time.Now().In(statsLocation)
	return time.Date(local.Year(), local.Month(), local.Day(), 12, 0, 0, 0, statsLocation)
}

func statsEventAt(at time.Time, event string, playerID int64, session string, payload map[string]any) statsEvent {
	if payload == nil {
		payload = map[string]any{}
	}
	return statsEvent{
		TS:       at,
		Event:    event,
		PlayerID: playerID,
		Session:  session,
		Platform: "VK/Android",
		Payload:  payload,
	}
}

func TestStatsDaysParamDefaultsAndClamps(t *testing.T) {
	cases := map[string]int{
		"":    defaultStatsDays,
		"1":   1,
		"7":   7,
		"30":  30,
		"2":   defaultStatsDays,
		"90":  defaultStatsDays,
		"abc": defaultStatsDays,
	}
	for raw, want := range cases {
		request := httptest.NewRequest(http.MethodGet, "/stats/data?days="+raw, nil)
		if got := statsDaysParam(request); got != want {
			t.Fatalf("days=%q -> %d, want %d", raw, got, want)
		}
	}
}

func TestStatsWindowCoversCalendarDaysInMoscow(t *testing.T) {
	now := statsTestNow()
	if got := statsDayKey(statsWindowStart(now, 1)); got != statsDayKey(now) {
		t.Fatalf("1 day window starts at %s, want today %s", got, statsDayKey(now))
	}
	start7 := statsWindowStart(now, 7)
	if got := statsDayKey(start7); got != statsDayKey(now.AddDate(0, 0, -6)) {
		t.Fatalf("7 day window starts at %s, want 6 days back", got)
	}
	start30 := statsWindowStart(now, 30)
	if got := statsDayKey(start30); got != statsDayKey(now.AddDate(0, 0, -29)) {
		t.Fatalf("30 day window starts at %s, want 29 days back", got)
	}
}

func TestStatsAdsFunnelAndFormatSplit(t *testing.T) {
	now := statsTestNow()
	events := []statsEvent{
		statsEventAt(now.Add(-time.Hour), "ad_offer", 1, "s1", map[string]any{"format": "rewarded", "placement": "results_double"}),
		statsEventAt(now.Add(-time.Hour), "ad_offer", 2, "s2", map[string]any{"format": "rewarded", "placement": "results_double"}),
		statsEventAt(now.Add(-time.Hour), "ad_result", 1, "s1", map[string]any{"format": "rewarded", "ok": true}),
		statsEventAt(now.Add(-time.Hour), "ad_result", 2, "s2", map[string]any{"format": "rewarded", "ok": false, "reason": "closed"}),
		statsEventAt(now.Add(-time.Hour), "ad_offer", 3, "s3", map[string]any{"format": "interstitial", "placement": "results"}),
		statsEventAt(now.Add(-time.Hour), "ad_offer", 4, "s4", map[string]any{"format": "interstitial", "placement": "results"}),
		statsEventAt(now.Add(-time.Hour), "ad_result", 3, "s3", map[string]any{"format": "interstitial", "ok": true}),
		// A bot offer must never reach the funnel.
		{TS: now.Add(-time.Hour), Event: "ad_offer", IsBot: true, Payload: map[string]any{"format": "rewarded"}},
	}
	summary := summarizeWindow(events, 7, nil)

	if summary.Ads.Formats["rewarded"].Offered != 2 {
		t.Fatalf("rewarded offered = %d, want 2", summary.Ads.Formats["rewarded"].Offered)
	}
	if summary.Ads.Formats["rewarded"].Watched != 1 {
		t.Fatalf("rewarded watched = %d, want 1", summary.Ads.Formats["rewarded"].Watched)
	}
	if summary.Ads.Formats["rewarded"].Skipped != 1 {
		t.Fatalf("rewarded skipped = %d, want 1", summary.Ads.Formats["rewarded"].Skipped)
	}
	if summary.Ads.Formats["rewarded"].WatchRate != 50 {
		t.Fatalf("rewarded watch rate = %d, want 50", summary.Ads.Formats["rewarded"].WatchRate)
	}
	if summary.Ads.Formats["interstitial"].Watched != 1 || summary.Ads.Formats["interstitial"].Offered != 2 {
		t.Fatalf("interstitial = %+v, want 1 watched of 2 offered", summary.Ads.Formats["interstitial"])
	}
	if summary.Ads.Offered != 4 || summary.Ads.Watched != 2 || summary.Ads.NotWatched != 2 {
		t.Fatalf("ads totals = %+v, want offered 4 watched 2 not watched 2", summary.Ads)
	}
	if summary.Ads.WatchRate != 50 {
		t.Fatalf("total watch rate = %d, want 50", summary.Ads.WatchRate)
	}
	if summary.JunkViews != 1 {
		t.Fatalf("junk views = %d, want 1", summary.JunkViews)
	}
}

func TestStatsReturningNewAndReturnedToday(t *testing.T) {
	now := statsTestNow()
	daysAgo := func(n int) time.Time { return now.AddDate(0, 0, -n).Add(-2 * time.Hour) }
	events := []statsEvent{
		// player 1: old player, active today and 3 days ago -> returning + returned today
		statsEventAt(daysAgo(3), "session_start", 1, "s1a", nil),
		statsEventAt(now.Add(-time.Hour), "session_start", 1, "s1b", nil),
		// player 2: new today
		statsEventAt(now.Add(-time.Hour), "session_start", 2, "s2", nil),
		// player 3: active on two old days, not today -> returning, not returned today
		statsEventAt(daysAgo(5), "session_start", 3, "s3a", nil),
		statsEventAt(daysAgo(2), "session_start", 3, "s3b", nil),
	}
	firstSeen := map[int64]time.Time{
		1: daysAgo(20),
		2: now.Add(-time.Hour),
		3: daysAgo(10),
	}
	summary := summarizeWindow(events, 7, firstSeen)

	if summary.UniquePlayers != 3 {
		t.Fatalf("unique players = %d, want 3", summary.UniquePlayers)
	}
	if summary.ReturningPlayers != 2 {
		t.Fatalf("returning players = %d, want 2 (1 and 3)", summary.ReturningPlayers)
	}
	if summary.ReturnedToday != 1 {
		t.Fatalf("returned today = %d, want 1 (player 1)", summary.ReturnedToday)
	}
	if summary.NewPlayers != 1 {
		t.Fatalf("new players = %d, want 1 (player 2)", summary.NewPlayers)
	}
	if len(summary.Days) != 7 {
		t.Fatalf("days rows = %d, want 7", len(summary.Days))
	}
	today := summary.Days[len(summary.Days)-1]
	if today.Date != statsDayKey(now) {
		t.Fatalf("last day row = %s, want %s", today.Date, statsDayKey(now))
	}
	if today.DAU != 2 || today.NewPlayers != 1 {
		t.Fatalf("today row = %+v, want DAU 2 and 1 new", today)
	}
}

func TestStatsWindowDropsOlderEventsButKeepsThemOutOfDays(t *testing.T) {
	now := statsTestNow()
	old := now.AddDate(0, 0, -8)
	events := []statsEvent{
		statsEventAt(old, "page_view", 0, "old", nil),
		statsEventAt(now.Add(-time.Hour), "page_view", 0, "new", nil),
		statsEventAt(now.Add(-time.Hour), "match_start", 5, "new", nil),
	}
	summary := summarizeWindow(events, 7, nil)
	if summary.PageViews != 1 {
		t.Fatalf("page views = %d, want 1 (the 8-day-old view is outside the window)", summary.PageViews)
	}
	if summary.Matches != 1 {
		t.Fatalf("matches = %d, want 1", summary.Matches)
	}
	// The window start itself: a 30-day summary must include the same event.
	long := summarizeWindow(events, 30, nil)
	if long.PageViews != 2 {
		t.Fatalf("30-day page views = %d, want 2", long.PageViews)
	}
}

func TestStatsEmptyWindowRendersZeroes(t *testing.T) {
	summary := summarizeWindow(nil, 7, nil)
	if summary.UniquePlayers != 0 || summary.Ads.Offered != 0 || summary.Ads.WatchRate != 0 {
		t.Fatalf("empty window = %+v, want zeroes", summary)
	}
	if len(summary.Days) != 7 {
		t.Fatalf("empty window must still return 7 day rows, got %d", len(summary.Days))
	}
	if _, ok := summary.Ads.Formats["rewarded"]; !ok {
		t.Fatal("rewarded format must always be present")
	}
	if _, ok := summary.Ads.Formats["interstitial"]; !ok {
		t.Fatal("interstitial format must always be present")
	}
}

func TestStatsDashboardExplainsMissingTokenWith503(t *testing.T) {
	t.Setenv("STATS_TOKEN", "")
	t.Setenv("ADMIN_TOKEN", "")
	service := &api{}

	recorder := httptest.NewRecorder()
	service.handleStatsDashboard(recorder, httptest.NewRequest(http.MethodGet, "/stats/dashboard", nil))
	if recorder.Code != http.StatusServiceUnavailable {
		t.Fatalf("dashboard without STATS_TOKEN = %d, want 503", recorder.Code)
	}
	body := recorder.Body.String()
	if !strings.Contains(body, "STATS_TOKEN") || !strings.Contains(body, "RelaxDev") {
		t.Fatal("503 page must name STATS_TOKEN and the RelaxDev panel")
	}
}

func TestStatsDashboardRendersWithToken(t *testing.T) {
	t.Setenv("STATS_TOKEN", "test-token")
	service := &api{}

	recorder := httptest.NewRecorder()
	service.handleStatsDashboard(recorder, httptest.NewRequest(http.MethodGet, "/stats/dashboard?token=test-token", nil))
	if recorder.Code != http.StatusOK {
		t.Fatalf("dashboard with token = %d, want 200", recorder.Code)
	}
	body := recorder.Body.String()
	for _, marker := range []string{"data-days=\"1\"", "data-days=\"7\"", "data-days=\"30\"", "Реклама за период", "Вернулись"} {
		if !strings.Contains(body, marker) {
			t.Fatalf("dashboard HTML is missing %q", marker)
		}
	}
}

func TestStatsDataStaysFailClosedAndExplainsMissingToken(t *testing.T) {
	t.Setenv("STATS_TOKEN", "")
	t.Setenv("ADMIN_TOKEN", "")
	service := &api{}

	recorder := httptest.NewRecorder()
	service.handleStatsData(recorder, httptest.NewRequest(http.MethodGet, "/stats/data?token=239837", nil))
	if recorder.Code != http.StatusForbidden {
		t.Fatalf("data without STATS_TOKEN = %d, want 403", recorder.Code)
	}
	body := recorder.Body.String()
	if !strings.Contains(body, "stats_token_not_configured") {
		t.Fatalf("403 body must explain the missing token, got %s", body)
	}
	if !strings.Contains(body, `"error":"forbidden"`) {
		t.Fatalf("403 body must keep the old error string, got %s", body)
	}
}

func TestStatsDataAcceptsTokenAndDays(t *testing.T) {
	t.Setenv("STATS_TOKEN", "test-token")
	service := &api{}

	recorder := httptest.NewRecorder()
	service.handleStatsData(recorder, httptest.NewRequest(http.MethodGet, "/stats/data?token=test-token&days=30", nil))
	if recorder.Code != http.StatusOK {
		t.Fatalf("data with token = %d, want 200", recorder.Code)
	}
	body := recorder.Body.String()
	if !strings.Contains(body, `"window_days":30`) {
		t.Fatalf("data must report the requested window, got %s", body)
	}
	if !strings.Contains(body, `"ads"`) || !strings.Contains(body, `"returning_players"`) {
		t.Fatalf("data must expose the new fields, got %s", body)
	}
}

// TestStatsPlatformKeysMatchStorefronts covers the normalization every
// aggregation and the dashboard filter share: VK, OK, Pikabu and the direct
// (standalone) build must map to their own canonical keys.
func TestStatsPlatformKeysMatchStorefronts(t *testing.T) {
	cases := map[string]string{
		"VK/Android":     statsPlatformVK,
		"VK/Desktop":     statsPlatformVK,
		"vk":             statsPlatformVK,
		"OK/Desktop":     statsPlatformOK,
		"ok":             statsPlatformOK,
		"Pikabu/Android": statsPlatformPikabu,
		"Pikabu/iOS":     statsPlatformPikabu,
		"pikabu":         statsPlatformPikabu,
		"Web/Desktop":    statsPlatformStandalone,
		"Web/Android":    statsPlatformStandalone,
		"standalone":     statsPlatformStandalone,
		"direct":         statsPlatformStandalone,
		"":               statsPlatformOther,
	}
	for raw, want := range cases {
		if got := statsPlatformKey(raw); got != want {
			t.Fatalf("statsPlatformKey(%q) = %q, want %q", raw, got, want)
		}
	}
	if label := statsPlatformLabel(statsPlatformPikabu); label != "Пикабу" {
		t.Fatalf("pikabu label = %q, want Пикабу", label)
	}
	if badge := statsPlatformBadge(statsPlatformPikabu); badge != "pikabu" {
		t.Fatalf("pikabu badge = %q, want pikabu", badge)
	}
	if got := statsPlatformLabel(statsPlatformStandalone); got != "Прямой вход" {
		t.Fatalf("standalone label = %q, want Прямой вход", got)
	}
}

func TestGuessPlatformDetectsPikabuAndKeepsVKOK(t *testing.T) {
	pikabu := httptest.NewRequest(http.MethodGet, "/game/", nil)
	pikabu.Header.Set("Referer", "https://games.pikabu.ru/")
	pikabu.Header.Set("User-Agent", "Mozilla/5.0 (Linux; Android 13)")
	if got := guessPlatform(pikabu); got != "Pikabu/Android" {
		t.Fatalf("pikabu referer -> %q, want Pikabu/Android", got)
	}

	pikabuParam := httptest.NewRequest(http.MethodGet, "/game/?pikabu_player_id=42", nil)
	if got := guessPlatform(pikabuParam); got != "Pikabu/Desktop" {
		t.Fatalf("pikabu launch param -> %q, want Pikabu/Desktop", got)
	}

	vk := httptest.NewRequest(http.MethodGet, "/game/?vk_app_id=1", nil)
	vk.Header.Set("Referer", "https://vk.com/app1")
	if got := guessPlatform(vk); got != "VK/Desktop" {
		t.Fatalf("vk -> %q, want VK/Desktop", got)
	}

	ok := httptest.NewRequest(http.MethodGet, "/game/", nil)
	ok.Header.Set("Referer", "https://ok.ru/app/1")
	if got := guessPlatform(ok); got != "OK/Desktop" {
		t.Fatalf("ok -> %q, want OK/Desktop", got)
	}
}

func TestStatsPlatformFilterParam(t *testing.T) {
	cases := map[string]string{
		"":           "",
		"all":        "",
		"vk":         statsPlatformVK,
		"ВКонтакте":  statsPlatformVK,
		"ok":         statsPlatformOK,
		"pikabu":     statsPlatformPikabu,
		"Пикабу":     statsPlatformPikabu,
		"direct":     statsPlatformStandalone,
		"standalone": statsPlatformStandalone,
		"unknown":    "",
	}
	for raw, want := range cases {
		request := httptest.NewRequest(http.MethodGet, "/stats/data?platform="+raw, nil)
		if got := statsPlatformFilter(request); got != want {
			t.Fatalf("platform=%q -> %q, want %q", raw, got, want)
		}
	}
}

// TestStatsPlatformSourcesListPikabu checks the panel data without a database:
// page views are split by storefront and every canonical key is present, with
// Пикабу next to ВК and ОК.
func TestStatsPlatformSourcesListPikabu(t *testing.T) {
	service := &api{}
	now := statsTestNow()
	since := statsWindowStart(now, 7)
	view := func(platform string) statsEvent {
		return statsEvent{TS: now.Add(-time.Hour), Event: "page_view", Platform: platform}
	}
	events := []statsEvent{
		view("VK/Android"),
		view("VK/Android"),
		view("OK/Desktop"),
		view("Pikabu/Android"),
		view("Pikabu/Android"),
		view("Pikabu/iOS"),
		view("Web/Desktop"),
		// A bot view is junk, not a real platform view.
		{TS: now.Add(-time.Hour), Event: "page_view", Platform: "Pikabu/Android", IsBot: true},
		// A game event from a Pikabu profile with an explicit platform string.
		{TS: now.Add(-time.Hour), Event: "session_start", PlayerID: 7, Platform: "Pikabu/Android"},
	}

	sources := service.platformSources(events, since)
	if len(sources) != len(statsPlatformKeys) {
		t.Fatalf("sources = %d, want %d", len(sources), len(statsPlatformKeys))
	}
	for index, key := range statsPlatformKeys {
		if sources[index].Key != key {
			t.Fatalf("source[%d] = %q, want %q (fixed legend order)", index, sources[index].Key, key)
		}
	}
	byKey := map[string]statsPlatformSource{}
	for _, source := range sources {
		byKey[source.Key] = source
	}
	if got := byKey[statsPlatformPikabu].PageViews; got != 3 {
		t.Fatalf("pikabu page views = %d, want 3", got)
	}
	if got := byKey[statsPlatformPikabu].Players; got != 1 {
		t.Fatalf("pikabu players = %d, want 1", got)
	}
	if byKey[statsPlatformPikabu].Label != "Пикабу" {
		t.Fatalf("pikabu label = %q", byKey[statsPlatformPikabu].Label)
	}
	if got := byKey[statsPlatformVK].PageViews; got != 2 {
		t.Fatalf("vk page views = %d, want 2", got)
	}
	if got := byKey[statsPlatformOK].PageViews; got != 1 {
		t.Fatalf("ok page views = %d, want 1", got)
	}
	if got := byKey[statsPlatformStandalone].PageViews; got != 1 {
		t.Fatalf("standalone page views = %d, want 1", got)
	}
	if byKey[statsPlatformPikabu].PageViews != 3 {
		t.Fatal("the bot view must not be added to pikabu")
	}
}

func TestStatsDashboardShowsPikabuNextToVKOK(t *testing.T) {
	t.Setenv("STATS_TOKEN", "test-token")
	service := &api{}

	recorder := httptest.NewRecorder()
	service.handleStatsDashboard(recorder, httptest.NewRequest(http.MethodGet, "/stats/dashboard?token=test-token", nil))
	if recorder.Code != http.StatusOK {
		t.Fatalf("dashboard = %d, want 200", recorder.Code)
	}
	body := recorder.Body.String()
	for _, marker := range []string{
		// The embedded page, not the old inline one.
		"<title>Небесные осколки",
		"Живой лог",
		"Онлайн сейчас",
		// Pikabu is a first-class storefront next to VK and OK.
		"Пикабу", "ВКонтакте", "Одноклассники",
		`data-platform="pikabu"`, `data-platform="vk"`, `data-platform="ok"`,
		"renderPlatforms", "platform_sources", "new_players_by_platform",
	} {
		if !strings.Contains(body, marker) {
			t.Fatalf("dashboard HTML is missing %q", marker)
		}
	}
	// The old inline dashboard carried a junk-traffic panel and ad/match
	// funnel tables; the new live-log page must not bring them back.
	for _, removed := range []string{
		"Мусорный трафик", "Исходы матчей", "Классы", "Активность по дням",
	} {
		if strings.Contains(body, removed) {
			t.Fatalf("dashboard HTML still has the old section %q", removed)
		}
	}
}

// TestStatsDashboardInjectsToken checks the single __TOKEN__ placeholder of the
// embedded page becomes a JSON string literal, so a token can never break out
// of the script and the placeholder never reaches the browser.
func TestStatsDashboardInjectsToken(t *testing.T) {
	page := statsDashboardHTML("test-token")
	if !strings.Contains(page, `const TOKEN = "test-token";`) {
		t.Fatal("dashboard must carry the token as the JSON-quoted const TOKEN")
	}
	if strings.Contains(page, "__TOKEN__") {
		t.Fatal("dashboard must not leave the __TOKEN__ placeholder unreplaced")
	}
}

func TestStatsRecentKeepsNewestEvents(t *testing.T) {
	now := statsTestNow()
	events := make([]statsEvent, 0, 160)
	for i := 0; i < 160; i++ {
		events = append(events, statsEventAt(
			now.Add(time.Duration(i)*time.Minute),
			"heartbeat",
			int64(i+1),
			"s",
			nil,
		))
	}
	summary := summarizeWindow(events, 1, nil)
	if len(summary.Recent) != 120 {
		t.Fatalf("recent len = %d, want 120", len(summary.Recent))
	}
	if got := summary.Recent[0].PlayerID; got != 160 {
		t.Fatalf("newest recent player = %d, want 160", got)
	}
	for i := 1; i < len(summary.Recent); i++ {
		if !summary.Recent[i-1].TS.After(summary.Recent[i].TS) {
			t.Fatalf("recent is not newest-first at index %d", i)
		}
	}
}

// TestStatsOnlinePlayers covers the derived presence list: the latest non-bot
// event per player inside the 120 s window, newest first, carrying the screen
// and platform the dashboard shows in its "who is online" rows.
func TestStatsOnlinePlayers(t *testing.T) {
	// The presence list is pinned to summarizeWindow's internal time.Now(), not
	// to the fixed statsTestNow: that helper returns 12:00 Moscow time, which is
	// hours away from the wall clock and would push these events out of the
	// window (or into the future) depending on when the test runs.
	ref := time.Now()

	lobby := statsEventAt(ref.Add(-10*time.Second), "heartbeat", 1, "s1", nil)
	lobby.Screen = "Lobby"
	lobby.Platform = "Web/Desktop"

	match := statsEventAt(ref.Add(-5*time.Second), "match_start", 1, "s1", nil)
	match.Screen = "Main"

	old := statsEventAt(ref.Add(-200*time.Second), "heartbeat", 2, "s2", nil)
	old.Screen = "Lobby"

	bot := statsEventAt(ref.Add(-20*time.Second), "heartbeat", 3, "s3", nil)
	bot.Screen = "Lobby"
	bot.IsBot = true

	results := statsEventAt(ref.Add(-30*time.Second), "heartbeat", 4, "s4", nil)
	results.Screen = "ResultsScreen"
	results.Platform = "Pikabu/Desktop"

	summary := summarizeWindow([]statsEvent{lobby, match, old, bot, results}, 1, nil)

	if len(summary.Online) != 2 {
		t.Fatalf("online players = %d (%+v), want 2 (players 1 and 4)", len(summary.Online), summary.Online)
	}
	if summary.Online[0].PlayerID != 1 || summary.Online[1].PlayerID != 4 {
		t.Fatalf("online order = %d,%d, want player 1 first (latest) then player 4",
			summary.Online[0].PlayerID, summary.Online[1].PlayerID)
	}
	first := summary.Online[0]
	if first.Screen != "Main" {
		t.Fatalf("player 1 screen = %q, want Main (the latest event wins over Lobby)", first.Screen)
	}
	if first.Platform != "VK/Android" {
		t.Fatalf("player 1 platform = %q, want the platform of the latest event (VK/Android)", first.Platform)
	}
	if first.LastSeen.Before(ref.Add(-10 * time.Second)) {
		t.Fatalf("player 1 last seen = %s, want the 5 s old match_start", first.LastSeen)
	}
	if first.AgeSec < 0 || first.AgeSec > 10 {
		t.Fatalf("player 1 age = %d, want 0..10", first.AgeSec)
	}
	if fourth := summary.Online[1]; fourth.Screen != "ResultsScreen" || fourth.Platform != "Pikabu/Desktop" {
		t.Fatalf("player 4 = %+v, want ResultsScreen on Pikabu/Desktop", fourth)
	}
	for _, player := range summary.Online {
		if player.PlayerID == 2 {
			t.Fatal("the 200 s old heartbeat must not be listed")
		}
		if player.PlayerID == 3 {
			t.Fatal("a bot must not be listed")
		}
	}

	// No players at all must marshal as [], not null.
	empty := summarizeWindow(nil, 1, nil)
	if empty.Online == nil || len(empty.Online) != 0 {
		t.Fatalf("empty online list = %#v, want an empty non-nil slice", empty.Online)
	}
	encoded, err := json.Marshal(empty)
	if err != nil {
		t.Fatalf("marshal empty summary: %v", err)
	}
	if !strings.Contains(string(encoded), `"online_players":[]`) {
		t.Fatalf("empty summary JSON must carry online_players:[], got %s", encoded)
	}
}
