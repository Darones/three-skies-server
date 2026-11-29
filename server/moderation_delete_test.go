package main

import (
	"context"
	"database/sql"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	_ "github.com/lib/pq"
)

// TestModerationDeletePlayerIntegration proves that the admin delete action
// runs the same cleanup as handleAccountDelete against a real PostgreSQL
// database: the profile is removed, history is anonymized, a repeated delete
// is a no-op, and untouched players keep their rows. It is skipped unless
// TEST_DATABASE_URL is set, so normal unit tests never touch a database.
//
//	$env:TEST_DATABASE_URL = "postgres://user:pass@host:5432/dbname"
//	go test -run TestModerationDeletePlayerIntegration -v ./...
func TestModerationDeletePlayerIntegration(t *testing.T) {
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
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	if err := db.PingContext(ctx); err != nil {
		t.Fatalf("ping database: %v", err)
	}

	schema := fmt.Sprintf("moderation_delete_test_%d", time.Now().UnixNano())
	if _, err := db.ExecContext(ctx, `CREATE SCHEMA `+schema); err != nil {
		t.Fatalf("create schema: %v", err)
	}
	defer db.ExecContext(context.Background(), `DROP SCHEMA `+schema+` CASCADE`)
	if _, err := db.ExecContext(ctx, `SET search_path TO `+schema); err != nil {
		t.Fatalf("set search_path: %v", err)
	}

	// Only the columns the deletion helper touches.
	for _, statement := range []string{
		`CREATE TABLE players (
			id BIGSERIAL PRIMARY KEY,
			nickname TEXT NOT NULL,
			platform TEXT NOT NULL DEFAULT 'standalone',
			external_id TEXT
		)`,
		`CREATE TABLE payments (
			id BIGSERIAL PRIMARY KEY,
			platform TEXT NOT NULL,
			external_id TEXT NOT NULL,
			order_id TEXT NOT NULL
		)`,
		`CREATE TABLE stats_events (
			id BIGSERIAL PRIMARY KEY,
			player_id BIGINT NOT NULL DEFAULT 0,
			session_id TEXT NOT NULL DEFAULT '',
			user_agent TEXT NOT NULL DEFAULT '',
			payload JSONB NOT NULL DEFAULT '{}'::jsonb
		)`,
		`CREATE TABLE matches (
			id BIGSERIAL PRIMARY KEY,
			player_id BIGINT NOT NULL
		)`,
		`CREATE TABLE reports (
			id BIGSERIAL PRIMARY KEY,
			reporter_id BIGINT NOT NULL,
			reported_player_id BIGINT
		)`,
	} {
		if _, err := db.ExecContext(ctx, statement); err != nil {
			t.Fatalf("create table: %v", err)
		}
	}

	if _, err := db.ExecContext(ctx, `
		INSERT INTO players (id, nickname, platform, external_id) VALUES
			(131, 'Андрей Давлеев', 'ok', 'ok131'),
			(379, 'Андрей Давлеев', 'vk', 'vk379'),
			(381, 'Евгений Мартынов', 'vk', 'vk381'),
			(900, 'Игрок 9001', 'standalone', '900')
	`); err != nil {
		t.Fatalf("seed players: %v", err)
	}
	if _, err := db.ExecContext(ctx, `
		INSERT INTO payments (platform, external_id, order_id) VALUES
			('vk', 'vk379', 'keep-order'),
			('standalone', '900', 'target-order')
	`); err != nil {
		t.Fatalf("seed payments: %v", err)
	}
	if _, err := db.ExecContext(ctx, `
		INSERT INTO stats_events (player_id, session_id, user_agent, payload) VALUES
			(379, 'keep-session', 'KeepAgent', '{"keep":true}'::jsonb),
			(900, 'target-session', 'TargetAgent', '{"secret":"x"}'::jsonb)
	`); err != nil {
		t.Fatalf("seed stats: %v", err)
	}
	if _, err := db.ExecContext(ctx, `
		INSERT INTO matches (player_id) VALUES (379), (900), (900)
	`); err != nil {
		t.Fatalf("seed matches: %v", err)
	}
	if _, err := db.ExecContext(ctx, `
		INSERT INTO reports (reporter_id, reported_player_id) VALUES
			(379, 0),
			(379, 900),
			(900, 379)
	`); err != nil {
		t.Fatalf("seed reports: %v", err)
	}

	t.Setenv("ADMIN_TOKEN", "s3cret")
	service := &api{db: db}
	postDelete := func(playerID int64) *httptest.ResponseRecorder {
		request := httptest.NewRequest(http.MethodPost,
			fmt.Sprintf("/admin/moderation/players/%d/action?token=s3cret", playerID),
			strings.NewReader(`{"action":"delete"}`))
		request.Header.Set("Content-Type", "application/json")
		recorder := httptest.NewRecorder()
		service.handleModerationPlayerAction(recorder, request)
		return recorder
	}

	if recorder := postDelete(900); recorder.Code != http.StatusOK {
		t.Fatalf("first delete: expected 200, got %d: %s", recorder.Code, recorder.Body.String())
	}

	var remaining int
	if err := db.QueryRowContext(ctx, `SELECT COUNT(*) FROM players WHERE id = 900`).Scan(&remaining); err != nil {
		t.Fatalf("count deleted player: %v", err)
	}
	if remaining != 0 {
		t.Fatalf("deleted player still present: %d rows", remaining)
	}

	// The three keep rows must be exactly as they were.
	rows, err := db.QueryContext(ctx, `SELECT id, nickname, platform FROM players ORDER BY id`)
	if err != nil {
		t.Fatalf("read keep players: %v", err)
	}
	type playerRow struct {
		id       int64
		nickname string
		platform string
	}
	var kept []playerRow
	for rows.Next() {
		var row playerRow
		if err := rows.Scan(&row.id, &row.nickname, &row.platform); err != nil {
			rows.Close()
			t.Fatalf("scan keep player: %v", err)
		}
		kept = append(kept, row)
	}
	rows.Close()
	if err := rows.Err(); err != nil {
		t.Fatalf("read keep players: %v", err)
	}
	want := []playerRow{
		{131, "Андрей Давлеев", "ok"},
		{379, "Андрей Давлеев", "vk"},
		{381, "Евгений Мартынов", "vk"},
	}
	if len(kept) != len(want) {
		t.Fatalf("players after delete = %v, want %v", kept, want)
	}
	for index := range want {
		if kept[index] != want[index] {
			t.Fatalf("player %d = %+v, want %+v", index, kept[index], want[index])
		}
	}

	// Payment rows stay for reconciliation but lose the platform user id.
	var keepExternalID, targetExternalID string
	if err := db.QueryRowContext(ctx,
		`SELECT external_id FROM payments WHERE order_id = 'keep-order'`,
	).Scan(&keepExternalID); err != nil {
		t.Fatalf("read keep payment: %v", err)
	}
	if keepExternalID != "vk379" {
		t.Fatalf("keep payment external_id=%q, want vk379", keepExternalID)
	}
	if err := db.QueryRowContext(ctx,
		`SELECT external_id FROM payments WHERE order_id = 'target-order'`,
	).Scan(&targetExternalID); err != nil {
		t.Fatalf("read target payment: %v", err)
	}
	if targetExternalID != "" {
		t.Fatalf("target payment external_id=%q, want empty", targetExternalID)
	}

	// Analytics are anonymized, not deleted.
	var statsPlayerID int64
	var sessionID, userAgent, payload string
	if err := db.QueryRowContext(ctx, `
		SELECT player_id, session_id, user_agent, payload::text
		FROM stats_events WHERE id = 1
	`).Scan(&statsPlayerID, &sessionID, &userAgent, &payload); err != nil {
		t.Fatalf("read keep stats: %v", err)
	}
	if statsPlayerID != 379 || sessionID != "keep-session" || userAgent != "KeepAgent" || payload != `{"keep": true}` {
		t.Fatalf("keep stats changed: id=%d session=%q agent=%q payload=%q", statsPlayerID, sessionID, userAgent, payload)
	}
	if err := db.QueryRowContext(ctx, `
		SELECT player_id, session_id, user_agent, payload::text
		FROM stats_events WHERE id = 2
	`).Scan(&statsPlayerID, &sessionID, &userAgent, &payload); err != nil {
		t.Fatalf("read target stats: %v", err)
	}
	if statsPlayerID != 0 || sessionID != "" || userAgent != "" || payload != `{}` {
		t.Fatalf("target stats not anonymized: id=%d session=%q agent=%q payload=%q", statsPlayerID, sessionID, userAgent, payload)
	}

	var targetMatches int
	if err := db.QueryRowContext(ctx, `SELECT COUNT(*) FROM matches WHERE player_id = 0`).Scan(&targetMatches); err != nil {
		t.Fatalf("count anonymized matches: %v", err)
	}
	if targetMatches != 2 {
		t.Fatalf("anonymized matches=%d, want 2", targetMatches)
	}

	var reports int
	if err := db.QueryRowContext(ctx, `SELECT COUNT(*) FROM reports`).Scan(&reports); err != nil {
		t.Fatalf("count reports: %v", err)
	}
	if reports != 1 {
		t.Fatalf("reports after delete=%d, want 1 (the keep player's own report)", reports)
	}

	// Repeated deletion is idempotent, as is deleting an id that never existed.
	if recorder := postDelete(900); recorder.Code != http.StatusOK {
		t.Fatalf("second delete: expected 200, got %d: %s", recorder.Code, recorder.Body.String())
	}
	if recorder := postDelete(999999); recorder.Code != http.StatusOK {
		t.Fatalf("missing player delete: expected 200, got %d: %s", recorder.Code, recorder.Body.String())
	}
	if err := db.QueryRowContext(ctx, `SELECT COUNT(*) FROM players`).Scan(&remaining); err != nil {
		t.Fatalf("count players: %v", err)
	}
	if remaining != 3 {
		t.Fatalf("players after repeated deletes=%d, want 3", remaining)
	}
}
