package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"testing"
	"time"

	_ "github.com/lib/pq"
)

// TestStatsDashboardCountsPikabuIntegration proves that profiles created by the
// Pikabu mini-app (players.platform='pikabu', written by /api/pikabu/session)
// reach the dashboard: the platform panel lists Пикабу next to ВК and ОК, its
// counters match the rows, and the ?platform=pikabu filter works. It is skipped
// unless TEST_DATABASE_URL is set, like the other database tests.
//
//	$env:TEST_DATABASE_URL = "postgres://user:pass@host:5432/dbname"
//	go test -run TestStatsDashboardCountsPikabuIntegration -v ./...
func TestStatsDashboardCountsPikabuIntegration(t *testing.T) {
	dsn := os.Getenv("TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("TEST_DATABASE_URL is not set")
	}
	db, err := sql.Open("postgres", normalizeDatabaseURL(dsn))
	if err != nil {
		t.Fatalf("open database: %v", err)
	}
	defer db.Close()
	db.SetMaxOpenConns(1)
	db.SetMaxIdleConns(1)
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	if err := db.PingContext(ctx); err != nil {
		t.Fatalf("ping database: %v", err)
	}

	schema := fmt.Sprintf("stats_pikabu_test_%d", time.Now().UnixNano())
	if _, err := db.ExecContext(ctx, `CREATE SCHEMA `+schema); err != nil {
		t.Fatalf("create schema: %v", err)
	}
	defer db.ExecContext(context.Background(), `DROP SCHEMA `+schema+` CASCADE`)
	if _, err := db.ExecContext(ctx, `SET search_path TO `+schema); err != nil {
		t.Fatalf("set search_path: %v", err)
	}
	if err := createPlayersTable(ctx, db); err != nil {
		t.Fatalf("players schema: %v", err)
	}
	if err := initStatsTable(db); err != nil {
		t.Fatalf("stats schema: %v", err)
	}

	service := &api{db: db}
	service.setDatabaseReady()
	t.Setenv("STATS_TOKEN", "test-token")

	insertPlayer := func(nickname, platform, externalID string, createdAge, seenAge string) int64 {
		t.Helper()
		var id int64
		query := fmt.Sprintf(`INSERT INTO players (nickname, platform, external_id, created_at, last_seen_at)
			VALUES ($1, $2, $3, NOW() - INTERVAL '%s', NOW() - INTERVAL '%s') RETURNING id`, createdAge, seenAge)
		if err := db.QueryRowContext(ctx, query, nickname, platform, externalID).Scan(&id); err != nil {
			t.Fatalf("insert player %s: %v", nickname, err)
		}
		return id
	}

	// Two fresh Pikabu profiles (one still active, one went quiet), one old
	// Pikabu profile, and one profile per other storefront.
	pikabuNew := insertPlayer("pkb-new", "pikabu", "pkb-1", "1 hour", "1 hour")
	insertPlayer("pkb-quiet", "pikabu", "pkb-2", "2 hours", "10 days")
	insertPlayer("pkb-old", "pikabu", "pkb-3", "40 days", "40 days")
	insertPlayer("vk-player", "vk", "vk-1", "40 days", "1 hour")
	insertPlayer("ok-player", "ok", "ok-1", "40 days", "1 hour")
	insertPlayer("direct-player", "standalone", "direct-1", "40 days", "1 hour")

	insertEvent := func(event, platform, session string, playerID int64) {
		t.Helper()
		if _, err := db.ExecContext(ctx,
			`INSERT INTO stats_events (ts, event, player_id, session_id, platform, is_bot)
			 VALUES (NOW() - INTERVAL '1 hour', $1, $2, $3, $4, FALSE)`,
			event, playerID, session, platform,
		); err != nil {
			t.Fatalf("insert event %s: %v", event, err)
		}
	}
	insertEvent("page_view", "Pikabu/Android", "pkb-s1", 0)
	insertEvent("page_view", "Pikabu/Android", "pkb-s2", 0)
	insertEvent("page_view", "VK/Android", "vk-s1", 0)
	insertEvent("page_view", "OK/Desktop", "ok-s1", 0)
	insertEvent("page_view", "Web/Desktop", "web-s1", 0)
	insertEvent("session_start", "", "pkb-s1", pikabuNew)

	fetch := func(query string) statsSummary {
		t.Helper()
		recorder := httptest.NewRecorder()
		service.handleStatsData(recorder, httptest.NewRequest(http.MethodGet, "/stats/data?"+query, nil))
		if recorder.Code != http.StatusOK {
			t.Fatalf("stats data = %d: %s", recorder.Code, recorder.Body.String())
		}
		var summary statsSummary
		if err := json.Unmarshal(recorder.Body.Bytes(), &summary); err != nil {
			t.Fatalf("decode stats: %v", err)
		}
		return summary
	}

	sourceByKey := func(summary statsSummary, key string) statsPlatformSource {
		t.Helper()
		for _, source := range summary.PlatformSources {
			if source.Key == key {
				return source
			}
		}
		t.Fatalf("platform %q is missing from %+v", key, summary.PlatformSources)
		return statsPlatformSource{}
	}

	summary := fetch("token=test-token&days=7")
	if summary.PageViews != 5 {
		t.Fatalf("page views = %d, want 5", summary.PageViews)
	}

	pikabu := sourceByKey(summary, statsPlatformPikabu)
	if pikabu.Label != "Пикабу" || pikabu.Badge != "pikabu" {
		t.Fatalf("pikabu row = %+v, want label Пикабу and badge pikabu", pikabu)
	}
	if pikabu.Registered != 3 {
		t.Fatalf("pikabu registered = %d, want 3", pikabu.Registered)
	}
	if pikabu.NewPlayers != 2 {
		t.Fatalf("pikabu new players = %d, want 2", pikabu.NewPlayers)
	}
	if pikabu.PageViews != 2 {
		t.Fatalf("pikabu page views = %d, want 2", pikabu.PageViews)
	}
	if pikabu.Players != 1 {
		t.Fatalf("pikabu players in window = %d, want 1 (the quiet profile is outside 7 days)", pikabu.Players)
	}
	if got := summary.NewPlayersByPlatform[statsPlatformPikabu]; got != 2 {
		t.Fatalf("new_players_by_platform[pikabu] = %d, want 2", got)
	}

	// ВК and ОК keep their own numbers; Pikabu must not swallow them.
	if vk := sourceByKey(summary, statsPlatformVK); vk.PageViews != 1 || vk.Registered != 1 {
		t.Fatalf("vk row = %+v, want 1 view and 1 registration", vk)
	}
	if ok := sourceByKey(summary, statsPlatformOK); ok.PageViews != 1 || ok.Registered != 1 {
		t.Fatalf("ok row = %+v, want 1 view and 1 registration", ok)
	}
	if direct := sourceByKey(summary, statsPlatformStandalone); direct.PageViews != 1 || direct.Registered != 1 {
		t.Fatalf("standalone row = %+v, want 1 view and 1 registration", direct)
	}

	// The filter narrows the totals to Pikabu while the panel keeps all rows.
	filtered := fetch("token=test-token&days=7&platform=pikabu")
	if filtered.PageViews != 2 {
		t.Fatalf("filtered page views = %d, want 2 (pikabu only)", filtered.PageViews)
	}
	if filtered.UniquePlayers != 1 {
		t.Fatalf("filtered unique players = %d, want 1 (the pikabu session)", filtered.UniquePlayers)
	}
	if sourceByKey(filtered, statsPlatformPikabu).Registered != 3 {
		t.Fatal("the platform panel must keep full pikabu numbers under a filter")
	}
	if sourceByKey(filtered, statsPlatformVK).PageViews != 1 {
		t.Fatal("the platform panel must keep vk numbers under a filter")
	}
}
