package main

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"database/sql"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync"
	"testing"
	"time"

	_ "github.com/lib/pq"
)

const testPikabuSecret = "pikabu-test-secret"

// pikabuTestToken builds a HS256 JWT the same way the Pikabu SDK does:
// base64url without padding, header {"typ":"JWT","alg":"HS256"}.
func pikabuTestToken(t *testing.T, secret string, header, payload map[string]any) string {
	t.Helper()
	headerJSON, err := json.Marshal(header)
	if err != nil {
		t.Fatalf("marshal header: %v", err)
	}
	payloadJSON, err := json.Marshal(payload)
	if err != nil {
		t.Fatalf("marshal payload: %v", err)
	}
	headerPart := base64.RawURLEncoding.EncodeToString(headerJSON)
	payloadPart := base64.RawURLEncoding.EncodeToString(payloadJSON)
	mac := hmac.New(sha256.New, []byte(secret))
	mac.Write([]byte(headerPart + "." + payloadPart))
	return headerPart + "." + payloadPart + "." + base64.RawURLEncoding.EncodeToString(mac.Sum(nil))
}

func pikabuHS256Header() map[string]any {
	return map[string]any{"typ": "JWT", "alg": "HS256"}
}

func TestVerifyPikabuJWT(t *testing.T) {
	payload := map[string]any{
		"id":           "pkb-42",
		"name":         "Пикабушник",
		"avatar":       "https://example.test/a.png",
		"isAuthorized": true,
	}
	valid := pikabuTestToken(t, testPikabuSecret, pikabuHS256Header(), payload)

	got, ok := verifyPikabuJWT(testPikabuSecret, valid)
	if !ok {
		t.Fatal("valid token was rejected")
	}
	if id := pikabuString(got, "id"); id != "pkb-42" {
		t.Fatalf("payload id=%q, want pkb-42", id)
	}
	if name := pikabuString(got, "name"); name != "Пикабушник" {
		t.Fatalf("payload name=%q", name)
	}
	if !pikabuBool(got, "isAuthorized") {
		t.Fatal("payload isAuthorized lost")
	}

	cases := []struct {
		name   string
		secret string
		token  string
	}{
		{"wrong secret", "other-secret", valid},
		{"empty secret", "", valid},
		{"empty token", testPikabuSecret, ""},
		{"malformed", testPikabuSecret, "not-a-jwt"},
		{"two parts", testPikabuSecret, strings.Join(strings.Split(valid, ".")[:2], ".")},
		{"alg none", testPikabuSecret, pikabuTestToken(t,
			testPikabuSecret, map[string]any{"typ": "JWT", "alg": "none"}, payload)},
		{"alg HS512 name", testPikabuSecret, pikabuTestToken(t,
			testPikabuSecret, map[string]any{"typ": "JWT", "alg": "HS512"}, payload)},
		{"expired", testPikabuSecret, pikabuTestToken(t, testPikabuSecret, pikabuHS256Header(),
			map[string]any{"id": "pkb-42", "exp": time.Now().Add(-time.Hour).Unix()})},
	}
	for _, testCase := range cases {
		if _, ok := verifyPikabuJWT(testCase.secret, testCase.token); ok {
			t.Fatalf("%s: token was accepted", testCase.name)
		}
	}

	// Tampered payload with the original signature must be refused.
	parts := strings.Split(valid, ".")
	tamperedPayload, _ := json.Marshal(map[string]any{"id": "pkb-999", "name": "Взлом"})
	tampered := parts[0] + "." + base64.RawURLEncoding.EncodeToString(tamperedPayload) + "." + parts[2]
	if _, ok := verifyPikabuJWT(testPikabuSecret, tampered); ok {
		t.Fatal("tampered payload was accepted")
	}
}

// TestPikabuProductMappingFallback covers the placeholder product ids without
// a database: project SKUs resolve, anything else is unknown.
func TestPikabuProductMappingFallback(t *testing.T) {
	service := &api{}
	if shards, found, err := service.pikabuProductShards(context.Background(), "shards_300"); err != nil || !found || shards != 300 {
		t.Fatalf("shards_300 -> %d %t %v", shards, found, err)
	}
	if _, found, err := service.pikabuProductShards(context.Background(), "gold_pack"); err != nil || found {
		t.Fatalf("gold_pack must be unknown (found=%t err=%v)", found, err)
	}
}

// TestPikabuEndpointsIntegration exercises the real handlers against a
// disposable PostgreSQL schema: signature check, profile upsert, shard grant,
// purchase idempotency and the test-purchase flag. It is skipped unless
// TEST_DATABASE_URL is set, so the normal unit run never touches a database.
//
//	$env:TEST_DATABASE_URL = "postgres://user:pass@host:5432/dbname"
//	go test -run TestPikabuEndpointsIntegration -v ./...
func TestPikabuEndpointsIntegration(t *testing.T) {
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

	schema := fmt.Sprintf("pikabu_test_%d", time.Now().UnixNano())
	if _, err := db.ExecContext(ctx, `CREATE SCHEMA `+schema); err != nil {
		t.Fatalf("create schema: %v", err)
	}
	// DROP SCHEMA takes every temporary row with it: the working database is
	// left exactly as it was before the test.
	defer db.ExecContext(context.Background(), `DROP SCHEMA `+schema+` CASCADE`)
	if _, err := db.ExecContext(ctx, `SET search_path TO `+schema); err != nil {
		t.Fatalf("set search_path: %v", err)
	}
	if err := createPlayersTable(ctx, db); err != nil {
		t.Fatalf("players schema: %v", err)
	}
	// Idempotency: the second migration pass must be a no-op.
	if err := ensurePikabuSchema(ctx, db); err != nil {
		t.Fatalf("pikabu schema: %v", err)
	}
	if err := ensurePikabuSchema(ctx, db); err != nil {
		t.Fatalf("second pikabu schema: %v", err)
	}

	t.Setenv(pikabuSecretEnv, testPikabuSecret)
	service := &api{db: db, vkAuthLimiter: newVKRateLimiter(1000, time.Minute)}

	post := func(path, token string) *httptest.ResponseRecorder {
		body, err := json.Marshal(map[string]string{"signedData": token})
		if err != nil {
			t.Fatalf("marshal body: %v", err)
		}
		request := httptest.NewRequest(http.MethodPost, path, strings.NewReader(string(body)))
		request.Header.Set("Content-Type", "application/json")
		recorder := httptest.NewRecorder()
		switch path {
		case "/api/pikabu/session":
			service.handlePikabuSession(recorder, request)
		case "/api/pikabu/purchase":
			service.handlePikabuPurchase(recorder, request)
		default:
			t.Fatalf("unexpected path %s", path)
		}
		return recorder
	}

	// --- session ---
	playerToken := pikabuTestToken(t, testPikabuSecret, pikabuHS256Header(), map[string]any{
		"id": "pkb-42", "name": "Пикабушник", "avatar": "", "isAuthorized": true,
	})
	recorder := post("/api/pikabu/session", playerToken)
	if recorder.Code != http.StatusOK {
		t.Fatalf("session: %d %s", recorder.Code, recorder.Body.String())
	}
	var session vkAuthResponse
	if err := json.Unmarshal(recorder.Body.Bytes(), &session); err != nil {
		t.Fatalf("decode session: %v", err)
	}
	if !session.Success || session.PlayerID <= 0 {
		t.Fatalf("session response=%+v", session)
	}
	if session.Nickname != "Пикабушник" {
		t.Fatalf("nickname=%q", session.Nickname)
	}
	if !session.ProgressInitialized || session.CharLevels["warrior"] != 1 {
		t.Fatalf("progress not returned: %+v", session)
	}
	// The session answer must be the same profile document /auth/vk returns,
	// because the client feeds it straight into NetworkClient.auth_vk's
	// consumer (MetaProgression.apply_server_profile / apply_server_progress).
	// A missing key here silently zeroes a field on the client.
	var rawSession map[string]any
	if err := json.Unmarshal(recorder.Body.Bytes(), &rawSession); err != nil {
		t.Fatalf("decode raw session: %v", err)
	}
	for _, key := range []string{
		"success", "player_id", "session_token", "nickname", "nickname_custom",
		"level", "matches_played", "novice", "char_levels", "char_xps",
		"tutorial_completed", "tutorial_skipped", "tutorial_battles_used",
		"progress_initialized", "last_interstitial_at",
	} {
		if _, found := rawSession[key]; !found {
			t.Fatalf("session response is missing the VK profile field %q: %s", key, recorder.Body.String())
		}
	}
	if session.SessionToken == "" {
		t.Fatal("session token is empty: the client cannot authenticate")
	}
	if session.Level != 1 || session.NicknameCustom || !session.Novice {
		t.Fatalf("new profile flags: level=%d custom=%t novice=%t", session.Level, session.NicknameCustom, session.Novice)
	}
	if session.CharLevels["mage"] != 1 || session.CharLevels["fairy"] != 1 {
		t.Fatalf("char_levels=%v", session.CharLevels)
	}
	if _, found := session.CharXPs["warrior"]; !found {
		t.Fatalf("char_xps=%v", session.CharXPs)
	}
	playerID := session.PlayerID

	var platform, externalID string
	if err := db.QueryRowContext(ctx,
		`SELECT platform, external_id FROM players WHERE id = $1`, playerID,
	).Scan(&platform, &externalID); err != nil {
		t.Fatalf("read player: %v", err)
	}
	if platform != pikabuPlatform || externalID != "pkb-42" {
		t.Fatalf("player platform=%q external_id=%q", platform, externalID)
	}

	// Repeated login reuses the same profile.
	again := post("/api/pikabu/session", playerToken)
	var secondSession vkAuthResponse
	if err := json.Unmarshal(again.Body.Bytes(), &secondSession); err != nil {
		t.Fatalf("decode second session: %v", err)
	}
	if secondSession.PlayerID != playerID {
		t.Fatalf("second session id=%d, want %d", secondSession.PlayerID, playerID)
	}
	if secondSession.SessionToken != session.SessionToken {
		t.Fatalf("session token rotated: %q -> %q", session.SessionToken, secondSession.SessionToken)
	}

	// Forged signature: rejected before any database write.
	recorder = post("/api/pikabu/session",
		pikabuTestToken(t, "attacker-secret", pikabuHS256Header(), map[string]any{"id": "pkb-42", "name": "Взлом"}))
	if recorder.Code != http.StatusUnauthorized {
		t.Fatalf("forged session: %d %s", recorder.Code, recorder.Body.String())
	}

	// --- purchase ---
	purchaseToken := func(purchaseID, productID string, isTest bool) string {
		return pikabuTestToken(t, testPikabuSecret, pikabuHS256Header(), map[string]any{
			"purchaseId":       purchaseID,
			"playerId":         "pkb-42",
			"productId":        productID,
			"developerPayload": "",
			"isConsumable":     true,
			"isTestPurchase":   isTest,
		})
	}
	shardsQuery := func() int {
		var shards int
		if err := db.QueryRowContext(ctx,
			`SELECT COALESCE(sky_shards, 0) FROM players WHERE id = $1`, playerID,
		).Scan(&shards); err != nil {
			t.Fatalf("read shards: %v", err)
		}
		return shards
	}

	recorder = post("/api/pikabu/purchase", purchaseToken("purchase-1", "shards_500", false))
	if recorder.Code != http.StatusOK {
		t.Fatalf("purchase: %d %s", recorder.Code, recorder.Body.String())
	}
	var purchase pikabuPurchaseResponse
	if err := json.Unmarshal(recorder.Body.Bytes(), &purchase); err != nil {
		t.Fatalf("decode purchase: %v", err)
	}
	if !purchase.Success || purchase.Duplicate || purchase.SkyShards != 500 || purchase.PlayerID != playerID {
		t.Fatalf("purchase response=%+v", purchase)
	}

	// Same purchaseId again: success without a second credit.
	recorder = post("/api/pikabu/purchase", purchaseToken("purchase-1", "shards_500", false))
	if recorder.Code != http.StatusOK {
		t.Fatalf("duplicate purchase: %d %s", recorder.Code, recorder.Body.String())
	}
	var duplicate pikabuPurchaseResponse
	if err := json.Unmarshal(recorder.Body.Bytes(), &duplicate); err != nil {
		t.Fatalf("decode duplicate: %v", err)
	}
	if !duplicate.Success || !duplicate.Duplicate {
		t.Fatalf("duplicate response=%+v", duplicate)
	}
	if shards := shardsQuery(); shards != 500 {
		t.Fatalf("duplicate credited twice: %d shards", shards)
	}
	var purchaseRows int
	if err := db.QueryRowContext(ctx, `SELECT COUNT(*) FROM purchases`).Scan(&purchaseRows); err != nil {
		t.Fatalf("count purchases: %v", err)
	}
	if purchaseRows != 1 {
		t.Fatalf("purchase rows=%d, want 1", purchaseRows)
	}

	// Test purchase: credited, flagged is_test for statistics.
	recorder = post("/api/pikabu/purchase", purchaseToken("purchase-2", "shards_1000", true))
	if recorder.Code != http.StatusOK {
		t.Fatalf("test purchase: %d %s", recorder.Code, recorder.Body.String())
	}
	if shards := shardsQuery(); shards != 1500 {
		t.Fatalf("test purchase shards=%d, want 1500", shards)
	}
	var isTest bool
	if err := db.QueryRowContext(ctx,
		`SELECT is_test FROM purchases WHERE purchase_id = 'purchase-2'`,
	).Scan(&isTest); err != nil {
		t.Fatalf("read is_test: %v", err)
	}
	if !isTest {
		t.Fatal("test purchase was not flagged is_test")
	}

	// Unknown product: no grant, no ledger row.
	recorder = post("/api/pikabu/purchase", purchaseToken("purchase-3", "gold_pack", false))
	if recorder.Code != http.StatusBadRequest {
		t.Fatalf("unknown product: %d %s", recorder.Code, recorder.Body.String())
	}
	if shards := shardsQuery(); shards != 1500 {
		t.Fatalf("unknown product changed shards: %d", shards)
	}
	if err := db.QueryRowContext(ctx, `SELECT COUNT(*) FROM purchases`).Scan(&purchaseRows); err != nil {
		t.Fatalf("count purchases: %v", err)
	}
	if purchaseRows != 2 {
		t.Fatalf("purchase rows=%d, want 2", purchaseRows)
	}

	// Forged purchase signature: rejected, nothing credited.
	recorder = post("/api/pikabu/purchase",
		pikabuTestToken(t, "attacker-secret", pikabuHS256Header(), map[string]any{
			"purchaseId": "purchase-4", "playerId": "pkb-42",
			"productId": "shards_100", "isConsumable": true, "isTestPurchase": false,
		}))
	if recorder.Code != http.StatusUnauthorized {
		t.Fatalf("forged purchase: %d %s", recorder.Code, recorder.Body.String())
	}
	if shards := shardsQuery(); shards != 1500 {
		t.Fatalf("forged purchase credited: %d", shards)
	}

	// --- player rename ---
	renameBody, err := json.Marshal(map[string]string{
		"signedData": playerToken,
		"nickname":   "Новый Ник",
	})
	if err != nil {
		t.Fatalf("marshal rename: %v", err)
	}
	renameRequest := httptest.NewRequest(http.MethodPost, "/api/pikabu/player", strings.NewReader(string(renameBody)))
	renameRequest.Header.Set("Content-Type", "application/json")
	renameRecorder := httptest.NewRecorder()
	service.handlePikabuPlayer(renameRecorder, renameRequest)
	if renameRecorder.Code != http.StatusOK {
		t.Fatalf("player rename: %d %s", renameRecorder.Code, renameRecorder.Body.String())
	}
	var rename pikabuPlayerResponse
	if err := json.Unmarshal(renameRecorder.Body.Bytes(), &rename); err != nil {
		t.Fatalf("decode rename: %v", err)
	}
	if !rename.Success || rename.Nickname != "Новый Ник" || rename.PlayerID != playerID {
		t.Fatalf("rename response=%+v", rename)
	}
	var storedNickname string
	if err := db.QueryRowContext(ctx,
		`SELECT nickname FROM players WHERE id = $1`, playerID,
	).Scan(&storedNickname); err != nil {
		t.Fatalf("read nickname: %v", err)
	}
	if storedNickname != "Новый Ник" {
		t.Fatalf("stored nickname=%q", storedNickname)
	}

	// --- generated nickname, custom nickname, concurrent idempotency ---
	// A payload without a name gets a server-generated nickname and still
	// creates a working profile.
	guestID := "pkb-guest-9"
	guestToken := pikabuTestToken(t, testPikabuSecret, pikabuHS256Header(), map[string]any{
		"id": guestID, "name": "", "isAuthorized": false,
	})
	recorder = post("/api/pikabu/session", guestToken)
	if recorder.Code != http.StatusOK {
		t.Fatalf("guest session: %d %s", recorder.Code, recorder.Body.String())
	}
	var guest vkAuthResponse
	if err := json.Unmarshal(recorder.Body.Bytes(), &guest); err != nil {
		t.Fatalf("decode guest session: %v", err)
	}
	if guest.PlayerID <= 0 || guest.PlayerID == playerID {
		t.Fatalf("guest player id=%d", guest.PlayerID)
	}
	if guest.Nickname != pikabuNamePrefix+guestID {
		t.Fatalf("generated nickname=%q, want %q", guest.Nickname, pikabuNamePrefix+guestID)
	}

	// A custom in-game nickname (nickname_custom) survives a platform re-login
	// that carries a different platform name.
	if _, err := db.ExecContext(ctx,
		`UPDATE players SET nickname = 'Свой', nickname_custom = TRUE WHERE id = $1`, guest.PlayerID,
	); err != nil {
		t.Fatalf("set custom nickname: %v", err)
	}
	renamedToken := pikabuTestToken(t, testPikabuSecret, pikabuHS256Header(), map[string]any{
		"id": guestID, "name": "Имя С Площадки", "isAuthorized": true,
	})
	recorder = post("/api/pikabu/session", renamedToken)
	if recorder.Code != http.StatusOK {
		t.Fatalf("custom nickname session: %d %s", recorder.Code, recorder.Body.String())
	}
	var custom vkAuthResponse
	if err := json.Unmarshal(recorder.Body.Bytes(), &custom); err != nil {
		t.Fatalf("decode custom nickname session: %v", err)
	}
	if custom.PlayerID != guest.PlayerID || custom.Nickname != "Свой" || !custom.NicknameCustom {
		t.Fatalf("custom nickname overwritten: id=%d nickname=%q custom=%t",
			custom.PlayerID, custom.Nickname, custom.NicknameCustom)
	}

	// Concurrent first logins for one external_id must all land on the same
	// profile: the (platform, external_id) index plus ON CONFLICT own this.
	// The test schema is session-local (SET search_path), so a second pool
	// carries it in the DSN to give the racing requests real connections.
	raceDSN := normalizeDatabaseURL(dsn)
	if strings.Contains(raceDSN, "?") {
		raceDSN += "&search_path=" + schema
	} else {
		raceDSN += "?search_path=" + schema
	}
	raceDB, err := sql.Open("postgres", raceDSN)
	if err != nil {
		t.Fatalf("open race database: %v", err)
	}
	defer raceDB.Close()
	raceDB.SetMaxOpenConns(6)
	raceService := &api{db: raceDB, vkAuthLimiter: newVKRateLimiter(1000, time.Minute)}
	raceID := "pkb-race-1"
	raceToken := pikabuTestToken(t, testPikabuSecret, pikabuHS256Header(), map[string]any{
		"id": raceID, "name": "Гонка", "isAuthorized": true,
	})
	const racers = 6
	raceIDs := make(chan int64, racers)
	var wait sync.WaitGroup
	for i := 0; i < racers; i++ {
		wait.Add(1)
		go func() {
			defer wait.Done()
			body, err := json.Marshal(map[string]string{"signedData": raceToken})
			if err != nil {
				return
			}
			request := httptest.NewRequest(http.MethodPost, "/api/pikabu/session", strings.NewReader(string(body)))
			request.Header.Set("Content-Type", "application/json")
			responseRecorder := httptest.NewRecorder()
			raceService.handlePikabuSession(responseRecorder, request)
			var response vkAuthResponse
			if responseRecorder.Code == http.StatusOK &&
				json.Unmarshal(responseRecorder.Body.Bytes(), &response) == nil {
				raceIDs <- response.PlayerID
			}
		}()
	}
	wait.Wait()
	close(raceIDs)
	var racePlayerID int64
	raceCount := 0
	for id := range raceIDs {
		raceCount++
		if racePlayerID == 0 {
			racePlayerID = id
		}
		if id != racePlayerID {
			t.Fatalf("concurrent logins created ids %d and %d", racePlayerID, id)
		}
	}
	if raceCount != racers || racePlayerID <= 0 {
		t.Fatalf("concurrent logins answered=%d id=%d", raceCount, racePlayerID)
	}
	var raceRows int
	if err := db.QueryRowContext(ctx,
		`SELECT COUNT(*) FROM players WHERE platform = $1 AND external_id = $2`,
		pikabuPlatform, raceID,
	).Scan(&raceRows); err != nil {
		t.Fatalf("count race rows: %v", err)
	}
	if raceRows != 1 {
		t.Fatalf("concurrent logins created %d players for %s", raceRows, raceID)
	}
}
