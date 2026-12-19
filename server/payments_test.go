package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"
)

func TestVKPaymentItemCatalog(t *testing.T) {
	vkVotes := map[string]int{
		"shards_100": 7, "shards_250": 12, "shards_500": 22, "shards_750": 32,
		"shards_1000": 36, "shards_2500": 85, "shards_5000": 142,
		"shards_7500": 199, "shards_10000": 256,
	}
	for sku, want := range vkVotes {
		item, ok := paymentItemFor(sku, platformVK)
		if !ok {
			t.Fatalf("%s should be a valid VK item", sku)
		}
		if item.Price != want {
			t.Fatalf("%s VK price=%d, want %d", sku, item.Price, want)
		}
	}
	okPrices := map[string]int{
		"shards_100": 49, "shards_250": 79, "shards_500": 149, "shards_750": 219,
		"shards_1000": 249, "shards_2500": 590, "shards_5000": 990,
		"shards_7500": 1390, "shards_10000": 1790,
	}
	for sku, want := range okPrices {
		item, ok := paymentItemFor(sku, platformOK)
		if !ok {
			t.Fatalf("%s should be a valid OK item", sku)
		}
		if item.Price != want {
			t.Fatalf("%s OK price=%d, want %d", sku, item.Price, want)
		}
	}
	for _, sku := range []string{"", "shards_50", "shards_150", "shards_200", "shards_300", "shards_20000", "coins_100"} {
		if _, ok := paymentItemFor(sku, platformVK); ok {
			t.Fatalf("%s should be rejected for VK", sku)
		}
		if _, ok := paymentItemFor(sku, platformOK); ok {
			t.Fatalf("%s should be rejected for OK", sku)
		}
	}
	// Pikabu's placeholder fallback still parses the generic shards_<n> shape.
	if shards, ok := shardSKUAmount("shards_300"); !ok || shards != 300 {
		t.Fatalf("shared shards_300 parser: shards=%d ok=%t", shards, ok)
	}
}

func TestVKPaymentSignature(t *testing.T) {
	t.Setenv("VK_APP_SECRET", "test_secret")
	params := map[string]string{
		"app_id":            vkAppID(),
		"notification_type": "get_item",
		"item":              "shards_500",
		"user_id":           "42",
	}
	params["sig"] = vkPaymentSignature(params, "test_secret")
	if !verifyVKPaymentSignature(params, "test_secret") {
		t.Fatal("valid payment signature was rejected")
	}
	params["item"] = "shards_1000"
	if verifyVKPaymentSignature(params, "test_secret") {
		t.Fatal("tampered payment signature was accepted")
	}
	if verifyVKPaymentSignature(params, "") {
		t.Fatal("empty secret must not verify")
	}
}

func TestHandleVKPayGetItem(t *testing.T) {
	t.Setenv("VK_APP_SECRET", "test_secret")
	t.Setenv("PUBLIC_BASE_URL", "https://example.test")
	params := map[string]string{
		"app_id":            vkAppID(),
		"notification_type": "get_item",
		"item":              "shards_500",
		"user_id":           "42",
	}
	params["sig"] = vkPaymentSignature(params, "test_secret")
	recorder := httptest.NewRecorder()
	(&api{}).handleVKPay(recorder, paymentRequest("/vk/pay", params))
	if recorder.Code != http.StatusOK {
		t.Fatalf("status=%d", recorder.Code)
	}
	var body struct {
		Response struct {
			Title    string `json:"title"`
			Price    int    `json:"price"`
			PhotoURL string `json:"photo_url"`
			ItemID   string `json:"item_id"`
		} `json:"response"`
	}
	if err := json.Unmarshal(recorder.Body.Bytes(), &body); err != nil {
		t.Fatalf("json: %v (%s)", err, recorder.Body.String())
	}
	if body.Response.ItemID != "shards_500" || body.Response.Price != 22 {
		t.Fatalf("unexpected item: %+v", body.Response)
	}
	if body.Response.PhotoURL != "https://example.test/game/shard.png" {
		t.Fatalf("photo_url=%q", body.Response.PhotoURL)
	}
}

func TestHandleVKPayOKGetItemSkipsSignature(t *testing.T) {
	params := map[string]string{
		"site":              "OK",
		"app_id":            okAppID(),
		"method":            "callbacks.getCustomProductInfo",
		"notification_type": "get_item",
		"item":              "shards_1000",
		"user_id":           "ok-user",
	}
	recorder := httptest.NewRecorder()
	(&api{}).handleVKPay(recorder, paymentRequest("/vk/pay", params))
	if recorder.Code != http.StatusOK {
		t.Fatalf("status=%d", recorder.Code)
	}
	var body struct {
		Response struct {
			Price  int    `json:"price"`
			ItemID string `json:"item_id"`
		} `json:"response"`
	}
	if err := json.Unmarshal(recorder.Body.Bytes(), &body); err != nil {
		t.Fatalf("json: %v", err)
	}
	if body.Response.Price != 249 || body.Response.ItemID != "shards_1000" {
		t.Fatalf("unexpected OK item: %+v", body.Response)
	}
}

func TestHandleVKPayRejectsBadSignature(t *testing.T) {
	t.Setenv("VK_APP_SECRET", "test_secret")
	params := map[string]string{
		"app_id":            vkAppID(),
		"notification_type": "get_item",
		"item":              "shards_500",
		"user_id":           "42",
		"sig":               "bad",
	}
	recorder := httptest.NewRecorder()
	(&api{}).handleVKPay(recorder, paymentRequest("/vk/pay", params))
	if recorder.Code != http.StatusOK {
		t.Fatalf("status=%d", recorder.Code)
	}
	var body struct {
		Error struct {
			Code int `json:"error_code"`
		} `json:"error"`
	}
	if err := json.Unmarshal(recorder.Body.Bytes(), &body); err != nil {
		t.Fatalf("json: %v", err)
	}
	if body.Error.Code != 10 {
		t.Fatalf("unexpected error: %+v", body)
	}
}

func TestHandleOKPayFallback(t *testing.T) {
	recorder := httptest.NewRecorder()
	(&api{}).handleOKPay(recorder, paymentRequest("/ok/pay", map[string]string{}))
	if recorder.Code != http.StatusOK {
		t.Fatalf("status=%d", recorder.Code)
	}
	if strings.TrimSpace(recorder.Body.String()) != `{"status":"ok"}` {
		t.Fatalf("body=%s", recorder.Body.String())
	}
}

func paymentRequest(path string, params map[string]string) *http.Request {
	form := url.Values{}
	for key, value := range params {
		form.Set(key, value)
	}
	request := httptest.NewRequest(http.MethodPost, path, strings.NewReader(form.Encode()))
	request.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	return request
}
