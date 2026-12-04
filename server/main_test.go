package main

import (
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestHealthReportsDatabaseDown(t *testing.T) {
	service := &api{}
	service.setDatabaseError(errors.New("connection refused"))

	recorder := httptest.NewRecorder()
	service.handleHealth(recorder, httptest.NewRequest(http.MethodGet, "/health", nil))

	if recorder.Code != http.StatusOK {
		t.Fatalf("expected 200 from health, got %d", recorder.Code)
	}
	var body map[string]any
	if err := json.Unmarshal(recorder.Body.Bytes(), &body); err != nil {
		t.Fatalf("decode health body: %v", err)
	}
	if body["status"] != "degraded" || body["database"] != "down" {
		t.Fatalf("unexpected health body: %v", body)
	}
	if _, leaked := body["database_error"]; leaked {
		t.Fatalf("health must not expose the database error: %v", body)
	}
}

func TestHealthReportsDatabaseUp(t *testing.T) {
	service := &api{}
	service.setDatabaseReady()

	recorder := httptest.NewRecorder()
	service.handleHealth(recorder, httptest.NewRequest(http.MethodGet, "/health", nil))

	if recorder.Code != http.StatusOK {
		t.Fatalf("expected 200 from health, got %d", recorder.Code)
	}
	var body map[string]any
	if err := json.Unmarshal(recorder.Body.Bytes(), &body); err != nil {
		t.Fatalf("decode health body: %v", err)
	}
	if body["status"] != "ok" || body["database"] != "ok" {
		t.Fatalf("unexpected health body: %v", body)
	}
}

func TestDataEndpointsReturn503WithoutDatabase(t *testing.T) {
	service := &api{}
	service.setDatabaseError(errors.New("connection refused"))
	router := newRouter(service, newWebSocketHub(nil))

	recorder := httptest.NewRecorder()
	router.ServeHTTP(recorder, httptest.NewRequest(http.MethodGet, "/profile?player_id=1", nil))

	if recorder.Code != http.StatusServiceUnavailable {
		t.Fatalf("expected 503 while the database is down, got %d", recorder.Code)
	}
	var body map[string]any
	if err := json.Unmarshal(recorder.Body.Bytes(), &body); err != nil {
		t.Fatalf("decode 503 body: %v", err)
	}
	if body["success"] != false {
		t.Fatalf("expected success=false, got %v", body["success"])
	}
}

func TestHealthStaysAvailableWithoutDatabase(t *testing.T) {
	service := &api{}
	service.setDatabaseError(errors.New("connection refused"))
	router := newRouter(service, newWebSocketHub(nil))

	recorder := httptest.NewRecorder()
	router.ServeHTTP(recorder, httptest.NewRequest(http.MethodGet, "/health", nil))

	if recorder.Code != http.StatusOK {
		t.Fatalf("health must stay reachable, got %d", recorder.Code)
	}
}

func TestNormalizeDatabaseURL(t *testing.T) {
	cases := []struct {
		name string
		in   string
		want string
	}{
		{"empty", "", ""},
		{"plain url", "postgres://u:p@db:5432/name", "postgres://u:p@db:5432/name?sslmode=disable"},
		{"existing query", "postgres://u:p@db:5432/name?connect_timeout=5", "postgres://u:p@db:5432/name?connect_timeout=5&sslmode=disable"},
		{"explicit sslmode", "postgres://u:p@db:5432/name?sslmode=require", "postgres://u:p@db:5432/name?sslmode=require"},
		{"keyword dsn", "host=db port=5432 user=u dbname=n", "host=db port=5432 user=u dbname=n sslmode=disable"},
	}
	for _, testCase := range cases {
		if got := normalizeDatabaseURL(testCase.in); got != testCase.want {
			t.Fatalf("%s: got %q, want %q", testCase.name, got, testCase.want)
		}
	}
}

func TestDatabaseHost(t *testing.T) {
	if got := databaseHost("postgres://u:p@db-team-example:5432/base?sslmode=disable"); got != "db-team-example" {
		t.Fatalf("unexpected host: %q", got)
	}
	if got := databaseHost("host=localhost port=5432 user=u dbname=n"); got != "localhost" {
		t.Fatalf("unexpected keyword host: %q", got)
	}
	if got := databaseHost(""); got != "" {
		t.Fatalf("empty url must give empty host, got %q", got)
	}
}

func TestHealthHidesDatabaseHost(t *testing.T) {
	service := &api{dbHost: "localhost"}
	service.setDatabaseError(errors.New("connection refused"))

	recorder := httptest.NewRecorder()
	service.handleHealth(recorder, httptest.NewRequest(http.MethodGet, "/health", nil))

	var body map[string]any
	if err := json.Unmarshal(recorder.Body.Bytes(), &body); err != nil {
		t.Fatalf("decode health body: %v", err)
	}
	if _, leaked := body["database_host"]; leaked {
		t.Fatalf("health must not expose the database host: %v", body)
	}
	if _, leaked := body["database_error"]; leaked {
		t.Fatalf("health must not expose the database error: %v", body)
	}
}

func TestValidNickname(t *testing.T) {
	cases := []struct {
		nickname string
		want     bool
	}{
		{"", false},
		{"ab", false},
		{"abc", true},
		{"Игрок 1234", true},
		{"abcdefghijkl", true},
		{"abcdefghijklmnopqrstuvwxyz123456", true},
		{"abcdefghijklmnopqrstuvwxyz1234567", false},
	}
	for _, testCase := range cases {
		if got := validNickname(testCase.nickname); got != testCase.want {
			t.Fatalf("validNickname(%q) = %v, want %v", testCase.nickname, got, testCase.want)
		}
	}
}

func TestReservedNicknames(t *testing.T) {
	reserved := []string{
		"БОТ", "бот", "  бот  ", "БОТ 1", "Бот_Х", "БОТ-Х", "БОТ1234",
		"BOT", "bot", "BOT_1", "BOT-x", "BOT1", "bot.2", "БОТ!", "BOT?",
		"Игрок", "ИГРОК", "игрок ", "Администратор", "МОДЕРАТОР",
	}
	for _, nickname := range reserved {
		if !reservedNickname(nickname) {
			t.Fatalf("reservedNickname(%q) = false, want true", nickname)
		}
	}
	allowed := []string{
		"Игрок 1234", "Игрок-7", "Админ", "Модератор 2", "Робот", "Кот",
		"Ботаник", "Bottle", "BOTplayer",
	}
	for _, nickname := range allowed {
		if reservedNickname(nickname) {
			t.Fatalf("reservedNickname(%q) = true, want false", nickname)
		}
	}
}

func TestRegisterRejectsReservedNickname(t *testing.T) {
	service := &api{} // reservation is rejected before any database access
	request := httptest.NewRequest(http.MethodPost, "/register", strings.NewReader(`{"nickname":"БОТ 7"}`))
	request.Header.Set("Content-Type", "application/json")
	recorder := httptest.NewRecorder()
	service.handleRegister(recorder, request)
	if recorder.Code != http.StatusBadRequest {
		t.Fatalf("reserved nickname register = %d, want 400", recorder.Code)
	}
	var body registerResponse
	if err := json.Unmarshal(recorder.Body.Bytes(), &body); err != nil {
		t.Fatalf("decode register response: %v", err)
	}
	if body.Error != "Nickname is reserved" {
		t.Fatalf("register error = %q, want %q", body.Error, "Nickname is reserved")
	}
}

func TestBalanceHumansLockedSplitsClassesEvenly(t *testing.T) {
	room := &wsRoom{}
	classes := []int{0, 0, 0, 0, 2, 1}
	for index, class := range classes {
		room.players[index] = &wsClient{id: int64(index + 1), class: class}
	}

	balanceHumansLocked(room)

	teamSizes := [2]int{}
	warriors := [2]int{}
	fairies := [2]int{}
	mages := [2]int{}
	for index := 0; index < roomSlots; index++ {
		player := room.players[index]
		if player == nil {
			t.Fatalf("slot %d is empty after balancing", index)
		}
		team := index / 3
		teamSizes[team]++
		switch player.class {
		case 0:
			warriors[team]++
		case 1:
			mages[team]++
		case 2:
			fairies[team]++
		}
	}
	if teamSizes[0] != 3 || teamSizes[1] != 3 {
		t.Fatalf("teams must be 3v3, got %v", teamSizes)
	}
	if warriors[0] != 2 || warriors[1] != 2 {
		t.Fatalf("warriors must be split 2/2, got %v", warriors)
	}
	if fairies[0]+fairies[1] != 1 || mages[0]+mages[1] != 1 {
		t.Fatalf("expected one fairy and one mage, got fairies=%v mages=%v", fairies, mages)
	}
	if fairies[0]+mages[0] != 1 || fairies[1]+mages[1] != 1 {
		t.Fatalf("fairy and mage must be split between teams, got fairies=%v mages=%v", fairies, mages)
	}
}

func TestGameAssetsFetchFromOriginWhenTheBuildDropsThem(t *testing.T) {
	origin := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/index.wasm" {
			http.NotFound(w, r)
			return
		}
		_, _ = w.Write([]byte("wasm-from-origin"))
	}))
	defer origin.Close()
	t.Setenv("WEB_ORIGIN", origin.URL)

	dir := t.TempDir()
	handler := staticGameHandler(dir)
	recorder := httptest.NewRecorder()
	request := httptest.NewRequest(http.MethodGet, "/index.wasm", nil)
	request.Header.Set("Accept-Encoding", "identity")
	handler.ServeHTTP(recorder, request)
	if recorder.Code != http.StatusOK || recorder.Body.String() != "wasm-from-origin" {
		t.Fatalf("missing asset not fetched: %d %q", recorder.Code, recorder.Body.String())
	}
	cached, err := os.ReadFile(filepath.Join(dir, "index.wasm"))
	if err != nil || string(cached) != "wasm-from-origin" {
		t.Fatalf("asset not cached on disk: %q %v", cached, err)
	}
}

func TestGameVKEntryRedirectKeepsLaunchParams(t *testing.T) {
	dir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, "index.html"), []byte("<html>vk</html>"), 0o644); err != nil {
		t.Fatal(err)
	}
	t.Setenv("WEB_VK_DIR", dir)
	service := &api{}
	router := newRouter(service, newWebSocketHub(nil))

	recorder := httptest.NewRecorder()
	request := httptest.NewRequest(http.MethodGet, "/game-vk/?vk_user_id=42&vk_ts=123&sign=abc", nil)
	router.ServeHTTP(recorder, request)
	if recorder.Code != http.StatusFound {
		t.Fatalf("status=%d, want redirect", recorder.Code)
	}
	location, err := url.Parse(recorder.Header().Get("Location"))
	if err != nil {
		t.Fatalf("parse location: %v", err)
	}
	if location.Path != "/game-vk/" {
		t.Fatalf("path=%q", location.Path)
	}
	query := location.Query()
	if query.Get("vk_user_id") != "42" || query.Get("vk_ts") != "123" || query.Get("sign") != "abc" {
		t.Fatalf("launch params lost in redirect: %q", recorder.Header().Get("Location"))
	}
	if query.Get("v") == "" {
		t.Fatalf("cache-busting v missing: %q", recorder.Header().Get("Location"))
	}
}

func TestGameStaticFilesAreServedFromTheGameServer(t *testing.T) {
	dir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, "index.html"), []byte("<html>game</html>"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "index.wasm"), []byte("wasm-bytes"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "index.wasm.gz"), []byte("gzipped-wasm"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "index.pck"), []byte("pck-bytes"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "index.pck.gz"), []byte("gzipped-pck"), 0o644); err != nil {
		t.Fatal(err)
	}
	t.Setenv("WEB_DIR", dir)
	service := &api{} // database is down: the game page must still load
	router := newRouter(service, newWebSocketHub(nil))

	recorder := httptest.NewRecorder()
	request := httptest.NewRequest(http.MethodGet, "/game/", nil)
	router.ServeHTTP(recorder, request)
	if recorder.Code == http.StatusFound {
		location := recorder.Header().Get("Location")
		if !strings.HasPrefix(location, "/game/?v=") {
			t.Fatalf("game entry redirect target = %q", location)
		}
		recorder = httptest.NewRecorder()
		request = httptest.NewRequest(http.MethodGet, location, nil)
		router.ServeHTTP(recorder, request)
	}
	if recorder.Code != http.StatusOK || recorder.Body.String() != "<html>game</html>" {
		t.Fatalf("game index not served: %d %q", recorder.Code, recorder.Body.String())
	}

	recorder = httptest.NewRecorder()
	request = httptest.NewRequest(http.MethodGet, "/game/index.wasm", nil)
	request.Header.Set("Accept-Encoding", "gzip")
	router.ServeHTTP(recorder, request)
	if recorder.Code != http.StatusOK {
		t.Fatalf("wasm not served: %d", recorder.Code)
	}
	if got := recorder.Header().Get("Content-Type"); got != "application/wasm" {
		t.Fatalf("wasm content type = %q", got)
	}
	if got := recorder.Header().Get("Content-Encoding"); got != "gzip" {
		t.Fatalf("wasm should use the pre-compressed copy, encoding = %q", got)
	}
	if recorder.Body.String() != "gzipped-wasm" {
		t.Fatalf("wrong wasm body: %q", recorder.Body.String())
	}

	// The PCK must stay raw: a 43 MB gzip stream breaks behind the platform
	// proxy over HTTP/2, while the raw file has Content-Length.
	recorder = httptest.NewRecorder()
	request = httptest.NewRequest(http.MethodGet, "/game/index.pck", nil)
	request.Header.Set("Accept-Encoding", "gzip")
	router.ServeHTTP(recorder, request)
	if recorder.Code != http.StatusOK || recorder.Body.String() != "pck-bytes" {
		t.Fatalf("pck should be served raw: %d %q", recorder.Code, recorder.Body.String())
	}
	if got := recorder.Header().Get("Content-Encoding"); got != "" {
		t.Fatalf("pck must not be gzip-encoded, got %q", got)
	}
}

func TestSkinPrices(t *testing.T) {
	// Skins are stored in the weapons array as 100 + skin id.
	for _, skinID := range []int{101, 102, 103, 104} {
		if weaponPrices[skinID] != 5000 {
			t.Fatalf("skin %d price = %d, want 5000", skinID, weaponPrices[skinID])
		}
	}
	// 105/106/107 are the free darkness defaults: never for sale, at any price.
	for _, skinID := range []int{105, 106, 107} {
		if price, ok := weaponPrices[skinID]; ok {
			t.Fatalf("skin %d must not be for sale, got price %d", skinID, price)
		}
		if _, ok := validWeaponPurchase(skinID, 0); ok {
			t.Fatalf("purchase of skin %d must be rejected even at cost 0", skinID)
		}
	}
	// Pack weapons 200..208 cost 1000, pack shields 300..308 cost 500.
	for _, id := range []int{200, 201, 202, 204, 205, 206, 208} {
		if weaponPrices[id] != 1000 {
			t.Fatalf("weapon %d price = %d, want 1000", id, weaponPrices[id])
		}
	}
	// 203 (ranger bow) and 207 (skeleton staff) are baked into their skins: not sold.
	for _, id := range []int{203, 207} {
		if price, ok := weaponPrices[id]; ok {
			t.Fatalf("weapon %d must not be for sale, got price %d", id, price)
		}
	}
	for id := 300; id <= 308; id++ {
		if weaponPrices[id] != 500 {
			t.Fatalf("shield %d price = %d, want 500", id, weaponPrices[id])
		}
	}
	// Weapons 1..17 are retired: the old generated models are not sold.
	for _, weaponID := range []int{1, 2, 3, 4, 5, 6, 7, 8, 9, 14, 15, 16, 17} {
		if price, ok := weaponPrices[weaponID]; ok {
			t.Fatalf("weapon %d must not be for sale, got price %d", weaponID, price)
		}
	}
	if len(weaponPrices) != 20 {
		t.Fatalf("shop must hold 4 skins, 7 pack weapons and 9 pack shields, got %v", weaponPrices)
	}
}

func TestAdminTokenIsFailClosedWithoutEnvironment(t *testing.T) {
	t.Setenv("ADMIN_TOKEN", "")
	sentinel := adminTokenValue()
	if sentinel == "" {
		t.Fatal("a missing ADMIN_TOKEN must produce a non-empty random sentinel")
	}
	if len(sentinel) != 64 {
		t.Fatalf("sentinel must be 32 bytes of hex, got %q", sentinel)
	}
	if adminTokenValid("") {
		t.Fatal("an empty admin token must never be accepted")
	}
	if !adminTokenValid(sentinel) {
		t.Fatal("the per-process sentinel must be the only accepted value")
	}
}

func TestAdminEndpointsAreClosedWithoutAdminToken(t *testing.T) {
	t.Setenv("ADMIN_TOKEN", "")
	service := &api{}

	// The old hardcoded default and an empty token must both fail.
	for _, target := range []string{
		"/admin/moderation",
		"/admin/moderation?token=",
		"/admin/moderation?token=239837",
	} {
		recorder := httptest.NewRecorder()
		service.handleModerationPage(recorder, httptest.NewRequest(http.MethodGet, target, nil))
		if recorder.Code != http.StatusForbidden {
			t.Fatalf("%s without ADMIN_TOKEN = %d, want 403", target, recorder.Code)
		}
	}

	recorder := httptest.NewRecorder()
	request := httptest.NewRequest(http.MethodPost, "/admin/grant_shards", strings.NewReader(`{"player_id":1,"amount":1}`))
	request.Header.Set("Content-Type", "application/json")
	service.handleAdminGrantShards(recorder, request)
	if recorder.Code != http.StatusForbidden {
		t.Fatalf("grant without ADMIN_TOKEN = %d, want 403", recorder.Code)
	}
}

func TestCORSAndWebSocketOriginAllowlist(t *testing.T) {
	service := &api{}
	router := newRouter(service, newWebSocketHub(nil))

	cases := []struct {
		origin  string
		allowed bool
	}{
		{"https://three-skies-server.relaxdev.ru", true},
		{"https://vk.com", true},
		{"https://ok.ru", true},
		{"http://localhost:8080", true},
		{"http://127.0.0.1:9000", true},
		{"https://evil.example", false},
		{"null", false},
	}
	for _, testCase := range cases {
		recorder := httptest.NewRecorder()
		request := httptest.NewRequest(http.MethodGet, "/health", nil)
		request.Header.Set("Origin", testCase.origin)
		router.ServeHTTP(recorder, request)
		got := recorder.Header().Get("Access-Control-Allow-Origin")
		if testCase.allowed && got != testCase.origin {
			t.Fatalf("origin %q should be allowed, header %q", testCase.origin, got)
		}
		if !testCase.allowed && got != "" {
			t.Fatalf("origin %q must not be reflected, header %q", testCase.origin, got)
		}
	}

	// A same-host origin is allowed even without an explicit entry.
	recorder := httptest.NewRecorder()
	request := httptest.NewRequest(http.MethodGet, "http://game.example/health", nil)
	request.Header.Set("Origin", "http://game.example")
	router.ServeHTTP(recorder, request)
	if got := recorder.Header().Get("Access-Control-Allow-Origin"); got != "http://game.example" {
		t.Fatalf("same-host origin was not allowed, header %q", got)
	}

	// A preflight from an unknown origin answers 204 but without CORS headers.
	recorder = httptest.NewRecorder()
	request = httptest.NewRequest(http.MethodOptions, "/register", nil)
	request.Header.Set("Origin", "https://evil.example")
	router.ServeHTTP(recorder, request)
	if recorder.Code != http.StatusNoContent {
		t.Fatalf("preflight status = %d, want 204", recorder.Code)
	}
	if got := recorder.Header().Get("Access-Control-Allow-Origin"); got != "" {
		t.Fatalf("unknown origin got CORS headers: %q", got)
	}
}

func TestRateLimitPOST(t *testing.T) {
	service := &api{postLimiter: newVKRateLimiter(2, time.Minute)}
	handler := service.rateLimitPOST(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusNoContent)
	}))
	do := func(method string) int {
		recorder := httptest.NewRecorder()
		handler.ServeHTTP(recorder, httptest.NewRequest(method, "/register", nil))
		return recorder.Code
	}
	if code := do(http.MethodPost); code != http.StatusNoContent {
		t.Fatalf("first POST = %d", code)
	}
	if code := do(http.MethodPost); code != http.StatusNoContent {
		t.Fatalf("second POST = %d", code)
	}
	if code := do(http.MethodPost); code != http.StatusTooManyRequests {
		t.Fatalf("third POST = %d, want 429", code)
	}
	// Reads are never limited by the POST limiter.
	if code := do(http.MethodGet); code != http.StatusNoContent {
		t.Fatalf("GET = %d, want 204", code)
	}
}
