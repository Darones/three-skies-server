package main

import (
	"context"
	"crypto/md5"
	"database/sql"
	"encoding/hex"
	"errors"
	"fmt"
	"log"
	"net/http"
	"os"
	"sort"
	"strconv"
	"strings"
	"time"
)

// Shard packs sold through VK voices and OKi. Nine packs priced like the
// Pikabu Studio catalog (RUB): VK charges ~7 RUB per voice (rounded up), OKi is
// 1:1 with the ruble. The client panel mirrors shardPackPricesRub.
const (
	defaultOKAppID   = "512005268801"
	paymentSKUPrefix = "shards_"
	minPaymentShards = 100
	maxPaymentShards = 10000
	paymentShardStep = 100
	vkRubPerVoice    = 7
	platformVK       = "vk"
	platformOK       = "ok"
)

// Pikabu Studio catalog prices in rubles: 100/250/500/750/1000/2500/5000/
// 7500/10000 shards. Only these nine packs are sold in VK/OK, so every get_item
// price has an exact source; keep in sync with scripts/shard_topup_panel.gd.
var shardPackPricesRub = map[int]int{
	100:   49,
	250:   79,
	500:   149,
	750:   219,
	1000:  249,
	2500:  590,
	5000:  990,
	7500:  1390,
	10000: 1790,
}

type paymentItem struct {
	Shards int
	Price  int
	Title  string
	ItemID string
}

// shardSKUAmount parses the shared shards_<n> SKU shape (100..10000). VK/OK
// additionally require the amount to be one of the priced packs; Pikabu's
// placeholder fallback keeps its 100-step check in pikabu.go.
func shardSKUAmount(sku string) (int, bool) {
	sku = strings.TrimSpace(sku)
	if !strings.HasPrefix(sku, paymentSKUPrefix) {
		return 0, false
	}
	shards, err := strconv.Atoi(strings.TrimPrefix(sku, paymentSKUPrefix))
	if err != nil || shards < minPaymentShards || shards > maxPaymentShards {
		return 0, false
	}
	return shards, true
}

// shardPackPrice converts the Pikabu ruble price of a priced pack into the
// platform currency: VK voices = ceil(RUB / 7), OKi = RUB (1 OKi ~ 1 RUB).
func shardPackPrice(shards int, platform string) (int, bool) {
	rub, ok := shardPackPricesRub[shards]
	if !ok {
		return 0, false
	}
	if platform == platformOK {
		return rub, true
	}
	return (rub + vkRubPerVoice - 1) / vkRubPerVoice, true
}

func paymentItemFor(sku, platform string) (paymentItem, bool) {
	shards, ok := shardSKUAmount(sku)
	if !ok {
		return paymentItem{}, false
	}
	price, ok := shardPackPrice(shards, platform)
	if !ok {
		return paymentItem{}, false
	}
	return paymentItem{
		Shards: shards,
		Price:  price,
		Title:  fmt.Sprintf("%d осколков", shards),
		ItemID: strings.TrimSpace(sku),
	}, true
}

func publicBaseURL() string {
	value := strings.TrimRight(strings.TrimSpace(os.Getenv("PUBLIC_BASE_URL")), "/")
	if value == "" {
		value = "https://three-skies-server.relaxdev.ru"
	}
	return value
}

func paymentPhotoURL() string {
	return publicBaseURL() + "/game/shard.png"
}

func okAppID() string {
	if value := strings.TrimSpace(os.Getenv("OK_APP_ID")); value != "" {
		return value
	}
	return defaultOKAppID
}

// vkPaymentSignature is the payment notification signature: MD5 of sorted
// `key=value` pairs without separators, followed by the VK app secret. This is
// deliberately different from the HMAC launch-param signature.
func vkPaymentSignature(params map[string]string, secret string) string {
	keys := make([]string, 0, len(params))
	for key := range params {
		if key == "sig" {
			continue
		}
		keys = append(keys, key)
	}
	sort.Strings(keys)
	var builder strings.Builder
	for _, key := range keys {
		builder.WriteString(key)
		builder.WriteString("=")
		builder.WriteString(params[key])
	}
	builder.WriteString(secret)
	sum := md5.Sum([]byte(builder.String()))
	return hex.EncodeToString(sum[:])
}

func verifyVKPaymentSignature(params map[string]string, secret string) bool {
	signature := strings.ToLower(strings.TrimSpace(params["sig"]))
	if signature == "" || secret == "" {
		return false
	}
	return signature == vkPaymentSignature(params, secret)
}

func paymentParams(r *http.Request) map[string]string {
	params := make(map[string]string)
	if err := r.ParseForm(); err != nil {
		return params
	}
	for key, values := range r.Form {
		if len(values) > 0 {
			params[key] = values[0]
		}
	}
	return params
}

func firstPaymentValue(params map[string]string, keys ...string) string {
	for _, key := range keys {
		if value := strings.TrimSpace(params[key]); value != "" {
			return value
		}
	}
	return ""
}

func paymentErrorResponse(w http.ResponseWriter, code int, message string) {
	writeJSON(w, http.StatusOK, map[string]any{
		"error": map[string]any{
			"error_code": code,
			"error_msg":  message,
			"critical":   true,
		},
	})
}

func paymentItemResponse(item paymentItem) map[string]any {
	return map[string]any{
		"response": map[string]any{
			"title":     item.Title,
			"price":     item.Price,
			"photo_url": paymentPhotoURL(),
			"item_id":   item.ItemID,
		},
	}
}

func paymentOrderResponse(orderID string) map[string]any {
	return map[string]any{
		"response": map[string]any{
			"order_id":     orderID,
			"app_order_id": time.Now().UnixMilli(),
		},
	}
}

func isOKPayment(params map[string]string) bool {
	return strings.EqualFold(strings.TrimSpace(params["site"]), "OK") ||
		strings.TrimSpace(params["app_id"]) == okAppID() ||
		strings.TrimSpace(params["method"]) == "callbacks.getCustomProductInfo"
}

// handleVKPay serves VK payment notifications and OK's product catalog
// request. OK sends get_item to /vk/pay with site=OK, while its payment
// callback goes to /ok/pay (see docs/PLATFORM-ADAPTERS.md). The OK platform
// sends no session token and cannot use the VK signature, so that catalog
// request stays unsigned; it only returns item info and never grants shards.
// Everything that can grant shards on /vk/pay requires the VK signature, so
// site=OK/app_id/method no longer bypass it.
func (service *api) handleVKPay(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost && r.Method != http.MethodGet {
		paymentErrorResponse(w, 10, "Method not allowed")
		return
	}
	params := paymentParams(r)
	okRequest := isOKPayment(params)
	notificationType := strings.TrimSpace(params["notification_type"])
	if notificationType == "" && okRequest {
		notificationType = "get_item"
	}
	getItem := strings.HasPrefix(notificationType, "get_item")

	if !(okRequest && getItem) {
		secret := vkAppSecret()
		if secret == "" {
			log.Printf("[PAY] VK_APP_SECRET is not configured")
			paymentErrorResponse(w, 10, "not configured")
			return
		}
		if appID := strings.TrimSpace(params["app_id"]); appID != "" && appID != vkAppID() {
			log.Printf("[PAY] rejected app_id=%s", appID)
			paymentErrorResponse(w, 10, "invalid app")
			return
		}
		if !verifyVKPaymentSignature(params, secret) {
			log.Printf("[PAY] invalid signature")
			paymentErrorResponse(w, 10, "invalid signature")
			return
		}
	}

	switch {
	case getItem:
		platform := platformVK
		if okRequest {
			platform = platformOK
		}
		item, found := paymentItemFor(firstPaymentValue(params, "item", "item_id"), platform)
		if !found {
			paymentErrorResponse(w, 20, "Unknown item")
			return
		}
		writeJSON(w, http.StatusOK, paymentItemResponse(item))
	case strings.HasPrefix(notificationType, "order_status_change"):
		if strings.TrimSpace(params["status"]) != "chargeable" {
			// Pending/cancelled orders are acknowledged without a grant.
			writeJSON(w, http.StatusOK, paymentOrderResponse(firstPaymentValue(params, "order_id")))
			return
		}
		itemID := firstPaymentValue(params, "item", "item_id", "product_code")
		item, found := paymentItemFor(itemID, platformVK)
		if !found {
			paymentErrorResponse(w, 20, "Unknown item")
			return
		}
		// Only VK notifications reach this branch: OK payments go to /ok/pay.
		platform := "vk"
		externalID := firstPaymentValue(params, "user_id", "receiver_id")
		orderID := firstPaymentValue(params, "order_id", "transaction_id")
		newShards, granted, err := service.grantPaymentItem(
			r.Context(), platform, externalID, orderID, item,
			firstPaymentValue(params, "item_price", "amount"),
		)
		if err != nil {
			log.Printf("[PAY] grant failed platform=%s order=%s: %v", platform, orderID, err)
			paymentErrorResponse(w, 30, "grant failed")
			return
		}
		log.Printf("[PAY] %s platform=%s user=%s item=%s shards=%d order=%s new=%d",
			map[bool]string{true: "granted", false: "duplicate"}[granted],
			platform, externalID, item.ItemID, item.Shards, orderID, newShards)
		writeJSON(w, http.StatusOK, paymentOrderResponse(orderID))
	default:
		paymentErrorResponse(w, 1, "Unknown type")
	}
}

// handleOKPay receives OK callbacks.payment (GET or POST, no status field) and
// always answers with valid JSON; the proven OK flow requires 200 even for
// unknown requests.
func (service *api) handleOKPay(w http.ResponseWriter, r *http.Request) {
	params := paymentParams(r)
	method := strings.TrimSpace(params["method"])
	itemID := firstPaymentValue(params, "product_code", "item_id", "item")
	externalID := firstPaymentValue(params, "uid", "user_id", "receiver_id")
	orderID := firstPaymentValue(params, "transaction_id", "order_id")
	isPayment := method == "callbacks.payment" ||
		(strings.TrimSpace(params["notification_type"]) == "order_status_change") ||
		(itemID != "" && externalID != "" && orderID != "" && params["amount"] != "")
	if !isPayment {
		writeJSON(w, http.StatusOK, map[string]any{"status": "ok"})
		return
	}
	item, found := paymentItemFor(itemID, platformOK)
	if !found {
		log.Printf("[OK-PAY] unknown item=%q", itemID)
		writeJSON(w, http.StatusOK, map[string]any{"response": map[string]any{
			"order_id": orderID, "app_order_id": time.Now().UnixMilli(),
		}})
		return
	}
	newShards, granted, err := service.grantPaymentItem(
		r.Context(), "ok", externalID, orderID, item, firstPaymentValue(params, "amount", "item_price"),
	)
	if err != nil {
		log.Printf("[OK-PAY] grant failed order=%s: %v", orderID, err)
	}
	log.Printf("[OK-PAY] %s user=%s item=%s shards=%d order=%s new=%d",
		map[bool]string{true: "granted", false: "duplicate"}[granted],
		externalID, item.ItemID, item.Shards, orderID, newShards)
	writeJSON(w, http.StatusOK, map[string]any{"response": map[string]any{
		"order_id": orderID, "app_order_id": time.Now().UnixMilli(),
	}})
}

// grantPaymentItem creates/loads the platform profile, records the order once
// (unique platform+order_id), and adds shards. Duplicate callbacks do not grant
// twice. The client never adds shards locally.
func (service *api) grantPaymentItem(
	ctx context.Context,
	platform, externalID, orderID string, item paymentItem, amountText string,
) (int, bool, error) {
	if service.db == nil {
		return 0, false, errors.New("database unavailable")
	}
	externalID = strings.TrimSpace(externalID)
	orderID = strings.TrimSpace(orderID)
	if externalID == "" || orderID == "" {
		return 0, false, errors.New("missing user or order")
	}
	price := item.Price
	if parsed, err := strconv.Atoi(strings.TrimSpace(amountText)); err == nil && parsed > 0 {
		price = parsed
	}
	var profile vkProfileRow
	var err error
	if platform == "ok" {
		profile, err = service.upsertOKProfile(ctx, externalID, "")
	} else {
		profile, err = service.upsertVKProfile(ctx, externalID, "")
	}
	if err != nil {
		return 0, false, err
	}

	transaction, err := service.db.BeginTx(ctx, nil)
	if err != nil {
		return 0, false, err
	}
	defer transaction.Rollback()

	result, err := transaction.ExecContext(ctx, `
		INSERT INTO payments (platform, external_id, order_id, item_id, shards, amount)
		VALUES ($1, $2, $3, $4, $5, $6)
		ON CONFLICT (platform, order_id) DO NOTHING
	`, platform, externalID, orderID, item.ItemID, item.Shards, price)
	if err != nil {
		return 0, false, err
	}
	inserted, err := result.RowsAffected()
	if err != nil {
		return 0, false, err
	}
	if inserted == 0 {
		_ = transaction.Rollback()
		return profile.shards, false, nil
	}
	var newShards int
	if err := transaction.QueryRowContext(ctx,
		`UPDATE players SET sky_shards = COALESCE(sky_shards, 0) + $1 WHERE id = $2 RETURNING COALESCE(sky_shards, 0)`,
		item.Shards, profile.id,
	).Scan(&newShards); err != nil {
		return 0, false, err
	}
	if err := transaction.Commit(); err != nil {
		return 0, false, err
	}
	return newShards, true, nil
}

func createPaymentsTable(ctx context.Context, db *sql.DB) error {
	_, err := db.ExecContext(ctx, `
		CREATE TABLE IF NOT EXISTS payments (
			id SERIAL PRIMARY KEY,
			platform TEXT NOT NULL,
			external_id TEXT NOT NULL,
			order_id TEXT NOT NULL,
			item_id TEXT NOT NULL,
			shards INTEGER NOT NULL,
			amount INTEGER NOT NULL DEFAULT 0,
			created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
			UNIQUE (platform, order_id)
		)
	`)
	return err
}
