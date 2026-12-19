package main

import (
	"bytes"
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"database/sql"
	"encoding/base64"
	"encoding/json"
	"errors"
	"log"
	"net/http"
	"os"
	"strconv"
	"strings"
	"time"
)

// Pikabu (games.pikabu.ru) adapter.
//
// The SDK hands the client a JWT signed with the game's secret
// (sdk.player.getSignedData() for the player, purchase.getSignedData() for a
// purchase). The server is the only place that trusts the payload: it checks
// the HS256 signature with PIKABU_SECRET and never takes an id, a nickname or
// a product from an unsigned request.
//
// Purchase payload: developerPayload, isConsumable, isTestPurchase, playerId,
// productId, purchaseId.
// Player payload:   avatar, id, isAuthorized, name.
const (
	pikabuPlatform    = "pikabu"
	pikabuSecretEnv   = "PIKABU_SECRET"
	pikabuNamePrefix  = "Pikabu "
	pikabuJWTMaxSkew  = 60 * time.Second
	pikabuMaxNickname = 32
)

var errPikabuSecret = errors.New("pikabu_secret_not_configured")

type pikabuSignedRequest struct {
	SignedData string `json:"signedData"`
}

type pikabuPlayerRequest struct {
	SignedData string `json:"signedData"`
	Nickname   string `json:"nickname,omitempty"`
}

type pikabuPurchaseResponse struct {
	Success    bool   `json:"success"`
	Duplicate  bool   `json:"duplicate,omitempty"`
	PlayerID   int64  `json:"player_id,omitempty"`
	PurchaseID string `json:"purchase_id,omitempty"`
	SkyShards  int    `json:"sky_shards,omitempty"`
	Error      string `json:"error,omitempty"`
}

type pikabuPlayerResponse struct {
	Success  bool   `json:"success"`
	PlayerID int64  `json:"player_id,omitempty"`
	Nickname string `json:"nickname,omitempty"`
	Error    string `json:"error,omitempty"`
}

// pikabuDatabaseReady guards every Pikabu handler: an identity is written to
// the database before a session or a purchase is acknowledged, so without
// storage the endpoints fail closed instead of granting anything.
func (service *api) pikabuDatabaseReady(w http.ResponseWriter) bool {
	if service.db != nil {
		return true
	}
	writeJSON(w, http.StatusServiceUnavailable, map[string]any{
		"success": false,
		"error":   "database_unavailable",
	})
	return false
}

func pikabuSecret() string {
	return strings.TrimSpace(os.Getenv(pikabuSecretEnv))
}

// pikabuJWTHeader is the only signed header Pikabu sends.
type pikabuJWTHeader struct {
	Typ string `json:"typ"`
	Alg string `json:"alg"`
}

// verifyPikabuJWT checks a Pikabu JWT (HS256, base64url without padding) and
// returns its JSON payload. It fails closed on any structural problem, on a
// non-HS256 algorithm and on a signature mismatch; hmac.Equal keeps the
// comparison constant time.
func verifyPikabuJWT(secret, signedData string) (map[string]any, bool) {
	secret = strings.TrimSpace(secret)
	signedData = strings.TrimSpace(signedData)
	if secret == "" || signedData == "" {
		return nil, false
	}
	parts := strings.Split(signedData, ".")
	if len(parts) != 3 || parts[0] == "" || parts[1] == "" || parts[2] == "" {
		return nil, false
	}
	headerBytes, err := base64.RawURLEncoding.DecodeString(parts[0])
	if err != nil {
		return nil, false
	}
	var header pikabuJWTHeader
	if err := json.Unmarshal(headerBytes, &header); err != nil {
		return nil, false
	}
	// "none" and every other algorithm are refused: only HS256 is accepted,
	// and the algorithm comes from the signed header, not from the caller.
	if !strings.EqualFold(header.Alg, "HS256") {
		return nil, false
	}
	signature, err := base64.RawURLEncoding.DecodeString(parts[2])
	if err != nil {
		return nil, false
	}
	mac := hmac.New(sha256.New, []byte(secret))
	mac.Write([]byte(parts[0] + "." + parts[1]))
	if !hmac.Equal(signature, mac.Sum(nil)) {
		return nil, false
	}
	payloadBytes, err := base64.RawURLEncoding.DecodeString(parts[1])
	if err != nil {
		return nil, false
	}
	decoder := json.NewDecoder(bytes.NewReader(payloadBytes))
	decoder.UseNumber()
	var payload map[string]any
	if err := decoder.Decode(&payload); err != nil || payload == nil {
		return nil, false
	}
	// Pikabu tokens carry an exp claim; honour it when present so a leaked
	// token cannot be replayed forever. A missing exp is left to the SDK.
	if exp, ok := pikabuInt64(payload, "exp"); ok && exp > 0 {
		if time.Now().After(time.Unix(exp, 0).Add(pikabuJWTMaxSkew)) {
			return nil, false
		}
	}
	return payload, true
}

func pikabuInt64(payload map[string]any, key string) (int64, bool) {
	value, found := payload[key]
	if !found {
		return 0, false
	}
	switch typed := value.(type) {
	case json.Number:
		number, err := typed.Int64()
		return number, err == nil
	case float64:
		return int64(typed), true
	case int64:
		return typed, true
	case string:
		number, err := strconv.ParseInt(strings.TrimSpace(typed), 10, 64)
		return number, err == nil
	default:
		return 0, false
	}
}

func pikabuString(payload map[string]any, key string) string {
	value, found := payload[key]
	if !found || value == nil {
		return ""
	}
	switch typed := value.(type) {
	case string:
		return strings.TrimSpace(typed)
	case json.Number:
		return typed.String()
	case float64:
		return strconv.FormatInt(int64(typed), 10)
	case bool:
		return strconv.FormatBool(typed)
	default:
		return ""
	}
}

func pikabuBool(payload map[string]any, key string) bool {
	value, found := payload[key]
	if !found || value == nil {
		return false
	}
	switch typed := value.(type) {
	case bool:
		return typed
	case string:
		parsed, err := strconv.ParseBool(strings.TrimSpace(typed))
		return err == nil && parsed
	case json.Number:
		number, err := typed.Int64()
		return err == nil && number != 0
	case float64:
		return typed != 0
	default:
		return false
	}
}

// pikabuProfilePayload extracts the identity from a signed player payload.
func pikabuProfilePayload(payload map[string]any) (externalID, displayName string) {
	externalID = pikabuString(payload, "id")
	displayName = normalizeVKDisplayName(pikabuString(payload, "name"))
	if len([]rune(displayName)) > pikabuMaxNickname {
		displayName = string([]rune(displayName)[:pikabuMaxNickname])
	}
	return externalID, strings.TrimSpace(displayName)
}

func (service *api) upsertPikabuProfile(ctx context.Context, externalID, displayName string) (vkProfileRow, error) {
	return service.upsertPlatformProfile(ctx, pikabuPlatform, pikabuNamePrefix, externalID, displayName)
}

// pikabuPurchasePayload is the verified purchase identity. productId is the
// Pikabu Studio product id; shards are resolved through pikabu_products.
type pikabuPurchasePayload struct {
	PurchaseID   string
	PlayerID     string
	ProductID    string
	IsConsumable bool
	IsTest       bool
}

func parsePikabuPurchasePayload(payload map[string]any) (pikabuPurchasePayload, bool) {
	purchase := pikabuPurchasePayload{
		PurchaseID:   pikabuString(payload, "purchaseId"),
		PlayerID:     pikabuString(payload, "playerId"),
		ProductID:    pikabuString(payload, "productId"),
		IsConsumable: pikabuBool(payload, "isConsumable"),
		IsTest:       pikabuBool(payload, "isTestPurchase"),
	}
	if purchase.PurchaseID == "" || purchase.PlayerID == "" || purchase.ProductID == "" {
		return pikabuPurchasePayload{}, false
	}
	return purchase, true
}

func (service *api) handlePikabuSession(w http.ResponseWriter, r *http.Request) {
	// The response carries a session token; never let a browser or proxy
	// store it.
	w.Header().Set("Cache-Control", "no-store")
	if !requirePost(w, r) {
		return
	}
	if !service.pikabuDatabaseReady(w) {
		return
	}
	if !service.vkAuthLimiter.allow(vkClientIP(r)) {
		w.Header().Set("Retry-After", "60")
		writeJSON(w, http.StatusTooManyRequests, vkAuthResponse{Error: "rate_limited"})
		return
	}
	var request pikabuSignedRequest
	if err := decodeJSON(w, r, &request); err != nil {
		writeJSON(w, http.StatusBadRequest, vkAuthResponse{Error: "invalid_pikabu_auth"})
		return
	}
	payload, ok := service.pikabuToken(w, request.SignedData)
	if !ok {
		return
	}
	externalID, displayName := pikabuProfilePayload(payload)
	if externalID == "" {
		writeJSON(w, http.StatusUnauthorized, vkAuthResponse{Error: "invalid_pikabu_player"})
		return
	}
	banned, banReason, err := service.platformProfileBanned(r.Context(), pikabuPlatform, externalID)
	if err != nil {
		log.Printf("pikabu auth ban check: %v", err)
		writeJSON(w, http.StatusInternalServerError, vkAuthResponse{Error: "Internal server error"})
		return
	}
	if banned {
		writeJSON(w, http.StatusForbidden, vkAuthResponse{
			Success:   false,
			Banned:    true,
			BanReason: banReason,
			Error:     accountBannedError,
		})
		return
	}
	profile, err := service.upsertPikabuProfile(r.Context(), externalID, displayName)
	if err != nil {
		log.Printf("pikabu auth profile: %v", err)
		writeJSON(w, http.StatusInternalServerError, vkAuthResponse{Error: "Internal server error"})
		return
	}
	writeJSON(w, http.StatusOK, authProfileResponse(profile))
}

// handlePikabuPurchase grants shards for a verified purchase exactly once.
// purchaseId is the idempotency key: a replayed notification returns
// {success:true, duplicate:true} and never credits a second time.
// Test purchases are credited too (the player paid nothing in the sandbox but
// must see the goods) and are flagged is_test in the purchases table so
// revenue statistics can skip them.
func (service *api) handlePikabuPurchase(w http.ResponseWriter, r *http.Request) {
	if !requirePost(w, r) {
		return
	}
	if !service.pikabuDatabaseReady(w) {
		return
	}
	if !service.vkAuthLimiter.allow(vkClientIP(r)) {
		w.Header().Set("Retry-After", "60")
		writeJSON(w, http.StatusTooManyRequests, pikabuPurchaseResponse{Error: "rate_limited"})
		return
	}
	var request pikabuSignedRequest
	if err := decodeJSON(w, r, &request); err != nil {
		writeJSON(w, http.StatusBadRequest, pikabuPurchaseResponse{Error: "invalid_pikabu_purchase"})
		return
	}
	payload, ok := service.pikabuTokenPurchase(w, request.SignedData)
	if !ok {
		return
	}
	purchase, ok := parsePikabuPurchasePayload(payload)
	if !ok {
		writeJSON(w, http.StatusBadRequest, pikabuPurchaseResponse{Error: "invalid_pikabu_purchase"})
		return
	}
	shards, found, err := service.pikabuProductShards(r.Context(), purchase.ProductID)
	if err != nil {
		log.Printf("pikabu product %q: %v", purchase.ProductID, err)
		writeJSON(w, http.StatusInternalServerError, pikabuPurchaseResponse{Error: "Internal server error"})
		return
	}
	if !found {
		log.Printf("pikabu purchase: unknown product %q", purchase.ProductID)
		writeJSON(w, http.StatusBadRequest, pikabuPurchaseResponse{Error: "unknown_product"})
		return
	}
	profile, err := service.upsertPikabuProfile(r.Context(), purchase.PlayerID, "")
	if err != nil {
		log.Printf("pikabu purchase profile: %v", err)
		writeJSON(w, http.StatusInternalServerError, pikabuPurchaseResponse{Error: "Internal server error"})
		return
	}
	newShards, duplicate, err := service.grantPikabuPurchase(r.Context(), profile.id, purchase, shards)
	if err != nil {
		log.Printf("pikabu purchase grant purchase=%s player=%d: %v", purchase.PurchaseID, profile.id, err)
		writeJSON(w, http.StatusInternalServerError, pikabuPurchaseResponse{Error: "Internal server error"})
		return
	}
	log.Printf("[PIKABU] %s player=%d product=%s shards=%d purchase=%s test=%t new=%d",
		map[bool]string{true: "duplicate", false: "granted"}[duplicate],
		profile.id, purchase.ProductID, shards, purchase.PurchaseID, purchase.IsTest, newShards)
	writeJSON(w, http.StatusOK, pikabuPurchaseResponse{
		Success:    true,
		Duplicate:  duplicate,
		PlayerID:   profile.id,
		PurchaseID: purchase.PurchaseID,
		SkyShards:  newShards,
	})
}

// handlePikabuPlayer syncs the platform display name. It never overrides an
// in-game custom nickname, never publishes a profane name and never lifts a
// moderation hide (upsertPlatformProfile owns those rules).
func (service *api) handlePikabuPlayer(w http.ResponseWriter, r *http.Request) {
	if !requirePost(w, r) {
		return
	}
	if !service.pikabuDatabaseReady(w) {
		return
	}
	if !service.vkAuthLimiter.allow(vkClientIP(r)) {
		w.Header().Set("Retry-After", "60")
		writeJSON(w, http.StatusTooManyRequests, pikabuPlayerResponse{Error: "rate_limited"})
		return
	}
	var request pikabuPlayerRequest
	if err := decodeJSON(w, r, &request); err != nil {
		writeJSON(w, http.StatusBadRequest, pikabuPlayerResponse{Error: "invalid_pikabu_auth"})
		return
	}
	payload, ok := service.pikabuToken(w, request.SignedData)
	if !ok {
		return
	}
	externalID, platformName := pikabuProfilePayload(payload)
	if externalID == "" {
		writeJSON(w, http.StatusUnauthorized, pikabuPlayerResponse{Error: "invalid_pikabu_player"})
		return
	}
	name := normalizeVKDisplayName(request.Nickname)
	if name == "" {
		name = platformName
	}
	if len([]rune(name)) > pikabuMaxNickname {
		name = string([]rune(name)[:pikabuMaxNickname])
	}
	profile, err := service.upsertPikabuProfile(r.Context(), externalID, strings.TrimSpace(name))
	if err != nil {
		log.Printf("pikabu player profile: %v", err)
		writeJSON(w, http.StatusInternalServerError, pikabuPlayerResponse{Error: "Internal server error"})
		return
	}
	writeJSON(w, http.StatusOK, pikabuPlayerResponse{
		Success:  true,
		PlayerID: profile.id,
		Nickname: publicNickname(profile.nickname, profile.nicknameHidden),
	})
}

// pikabuToken verifies a JWT for the player endpoints and writes the error
// response itself, so each handler has one line of token plumbing.
func (service *api) pikabuToken(w http.ResponseWriter, signedData string) (map[string]any, bool) {
	secret := pikabuSecret()
	if secret == "" {
		log.Printf("pikabu auth: %s is not configured", pikabuSecretEnv)
		writeJSON(w, http.StatusServiceUnavailable, vkAuthResponse{Error: "pikabu_auth_not_configured"})
		return nil, false
	}
	payload, ok := verifyPikabuJWT(secret, signedData)
	if !ok {
		log.Printf("pikabu auth rejected: invalid signature")
		writeJSON(w, http.StatusUnauthorized, vkAuthResponse{Error: "invalid_pikabu_auth"})
		return nil, false
	}
	return payload, true
}

func (service *api) pikabuTokenPurchase(w http.ResponseWriter, signedData string) (map[string]any, bool) {
	secret := pikabuSecret()
	if secret == "" {
		log.Printf("pikabu purchase: %s is not configured", pikabuSecretEnv)
		writeJSON(w, http.StatusServiceUnavailable, pikabuPurchaseResponse{Error: "pikabu_auth_not_configured"})
		return nil, false
	}
	payload, ok := verifyPikabuJWT(secret, signedData)
	if !ok {
		log.Printf("pikabu purchase rejected: invalid signature")
		writeJSON(w, http.StatusUnauthorized, pikabuPurchaseResponse{Error: "invalid_pikabu_auth"})
		return nil, false
	}
	return payload, true
}

// pikabuProductShards resolves a Pikabu Studio product id to a shard amount.
// The mapping lives in the pikabu_products table, seeded with the project's
// own SKUs (shards_100 … shards_10000) as placeholders until the real Studio
// ids are known; the seeded ids also work without a table row because the
// shared shards_<n> SKU parser is the fallback.
func (service *api) pikabuProductShards(ctx context.Context, productID string) (int, bool, error) {
	productID = strings.TrimSpace(productID)
	if productID == "" {
		return 0, false, nil
	}
	if service.db != nil {
		var shards int
		err := service.db.QueryRowContext(ctx,
			`SELECT shards FROM pikabu_products WHERE product_id = $1`, productID,
		).Scan(&shards)
		switch {
		case err == nil:
			if shards > 0 {
				return shards, true, nil
			}
		case errors.Is(err, sql.ErrNoRows):
			// Fall through to the shared SKU parser.
		default:
			return 0, false, err
		}
	}
	shards, ok := shardSKUAmount(productID)
	if !ok || shards%paymentShardStep != 0 {
		return 0, false, nil
	}
	return shards, true, nil
}

// grantPikabuPurchase writes the purchase row and the shards in one
// transaction. The purchases primary key is the idempotency guard: a second
// insert of the same purchaseId affects no rows and pays nothing.
func (service *api) grantPikabuPurchase(
	ctx context.Context, playerID int64, purchase pikabuPurchasePayload, shards int,
) (int, bool, error) {
	if service.db == nil {
		return 0, false, errors.New("database unavailable")
	}
	transaction, err := service.db.BeginTx(ctx, nil)
	if err != nil {
		return 0, false, err
	}
	defer transaction.Rollback()

	result, err := transaction.ExecContext(ctx, `
		INSERT INTO purchases (purchase_id, player_id, product_id, is_consumable, is_test)
		VALUES ($1, $2, $3, $4, $5)
		ON CONFLICT (purchase_id) DO NOTHING
	`, purchase.PurchaseID, playerID, purchase.ProductID, purchase.IsConsumable, purchase.IsTest)
	if err != nil {
		return 0, false, err
	}
	inserted, err := result.RowsAffected()
	if err != nil {
		return 0, false, err
	}
	if inserted == 0 {
		var current int
		err := transaction.QueryRowContext(ctx,
			`SELECT COALESCE(sky_shards, 0) FROM players WHERE id = $1`, playerID,
		).Scan(&current)
		if err != nil {
			return 0, false, err
		}
		_ = transaction.Rollback()
		return current, true, nil
	}
	var newShards int
	if err := transaction.QueryRowContext(ctx,
		`UPDATE players SET sky_shards = COALESCE(sky_shards, 0) + $1 WHERE id = $2 RETURNING COALESCE(sky_shards, 0)`,
		shards, playerID,
	).Scan(&newShards); err != nil {
		return 0, false, err
	}
	if err := transaction.Commit(); err != nil {
		return 0, false, err
	}
	return newShards, false, nil
}

// ensurePikabuSchema creates the purchase ledger and the product mapping.
// Both statements are additive and idempotent, so they run on every start.
func ensurePikabuSchema(ctx context.Context, db *sql.DB) error {
	if _, err := db.ExecContext(ctx, `
		CREATE TABLE IF NOT EXISTS purchases (
			purchase_id   TEXT PRIMARY KEY,
			player_id     BIGINT NOT NULL,
			product_id    TEXT NOT NULL,
			is_consumable BOOLEAN NOT NULL DEFAULT FALSE,
			is_test       BOOLEAN NOT NULL DEFAULT FALSE,
			created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
		)
	`); err != nil {
		return err
	}
	if _, err := db.ExecContext(ctx,
		`CREATE INDEX IF NOT EXISTS purchases_player_id_idx ON purchases (player_id)`,
	); err != nil {
		return err
	}
	if _, err := db.ExecContext(ctx,
		`CREATE INDEX IF NOT EXISTS purchases_created_idx ON purchases (created_at)`,
	); err != nil {
		return err
	}
	if _, err := db.ExecContext(ctx, `
		CREATE TABLE IF NOT EXISTS pikabu_products (
			product_id TEXT PRIMARY KEY,
			shards     INTEGER NOT NULL,
			title      TEXT NOT NULL DEFAULT ''
		)
	`); err != nil {
		return err
	}
	// Placeholder mapping: the project already sells shards_<n> SKUs
	// (100…10000, step 100). Real Pikabu Studio ids are added later with the
	// same product_id → shards shape, or override a seeded row.
	_, err := db.ExecContext(ctx, `
		INSERT INTO pikabu_products (product_id, shards, title)
		SELECT 'shards_' || n, n, n || ' осколков'
		FROM generate_series(100, 10000, 100) AS n
		ON CONFLICT (product_id) DO NOTHING
	`)
	return err
}
