package main

import (
	"context"
	"database/sql"
	"database/sql/driver"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

// countingStatsDriver is a fake database/sql driver for tests. It records how
// many ExecContext calls reached the database and can block until the context
// deadline, which is exactly how a hung PostgreSQL query behaves.
type countingStatsDriver struct {
	calls atomic.Int64
	block bool
}

func (driverInstance *countingStatsDriver) Open(string) (driver.Conn, error) {
	return &countingStatsConn{driver: driverInstance}, nil
}

type countingStatsConn struct {
	driver *countingStatsDriver
}

func (conn *countingStatsConn) Prepare(string) (driver.Stmt, error) {
	return nil, errors.New("prepare is not used by this test driver")
}

func (conn *countingStatsConn) Close() error { return nil }

func (conn *countingStatsConn) Begin() (driver.Tx, error) {
	return nil, errors.New("transactions are not used by this test driver")
}

func (conn *countingStatsConn) ExecContext(ctx context.Context, _ string, _ []driver.NamedValue) (driver.Result, error) {
	conn.driver.calls.Add(1)
	if conn.driver.block {
		<-ctx.Done()
		return nil, ctx.Err()
	}
	return driver.RowsAffected(1), nil
}

func openCountingStatsDB(t *testing.T, block bool) (*sql.DB, *countingStatsDriver) {
	t.Helper()
	driverInstance := &countingStatsDriver{block: block}
	name := fmt.Sprintf("stats-test-%p", driverInstance)
	sql.Register(name, driverInstance)
	db, err := sql.Open(name, "")
	if err != nil {
		t.Fatalf("open fake stats db: %v", err)
	}
	t.Cleanup(func() { _ = db.Close() })
	return db, driverInstance
}

func statsBatchRequest(t *testing.T, handler http.Handler, events int, remoteAddr string) *httptest.ResponseRecorder {
	t.Helper()
	items := make([]string, events)
	for index := range items {
		items[index] = `{"event":"rate_limit_probe","player_id":1}`
	}
	body := `{"events":[` + strings.Join(items, ",") + `]}`
	request := httptest.NewRequest(http.MethodPost, "/stats/event", strings.NewReader(body))
	request.Header.Set("Content-Type", "application/json")
	if remoteAddr != "" {
		request.RemoteAddr = remoteAddr
	}
	recorder := httptest.NewRecorder()
	handler.ServeHTTP(recorder, request)
	return recorder
}

// TestStatsEventRateLimitStopsDatabaseWrites sends 100 valid batches from one
// IP. Only the limiter's allowance may reach recordStats; the rest must be 429
// without a database call, so a flood cannot grow INSERTs linearly.
func TestStatsEventRateLimitStopsDatabaseWrites(t *testing.T) {
	db, fake := openCountingStatsDB(t, false)
	const allowed = 10
	service := &api{db: db, statsLimiter: newVKRateLimiter(allowed, time.Minute)}
	service.setDatabaseReady()
	router := newRouter(service, newWebSocketHub(nil))

	before := fake.calls.Load()
	accepted, limited := 0, 0
	for index := 0; index < 100; index++ {
		recorder := statsBatchRequest(t, router, 1, "203.0.113.7:4567")
		switch recorder.Code {
		case http.StatusOK:
			accepted++
		case http.StatusTooManyRequests:
			limited++
			if got := recorder.Header().Get("Retry-After"); got != "60" {
				t.Fatalf("request %d: Retry-After = %q, want 60", index, got)
			}
		default:
			t.Fatalf("request %d: status %d body %s", index, recorder.Code, recorder.Body.String())
		}
	}
	if accepted != allowed {
		t.Fatalf("accepted %d batches, want %d", accepted, allowed)
	}
	if limited != 100-allowed {
		t.Fatalf("limited %d batches, want %d", limited, 100-allowed)
	}
	if got := fake.calls.Load() - before; got != int64(allowed) {
		t.Fatalf("database inserts = %d for %d accepted batches; blocked requests must not reach the database", got, allowed)
	}
	t.Logf("100 requests: accepted=%d limited=%d database inserts=%d", accepted, limited, fake.calls.Load()-before)

	// The server must stay alive and answer unrelated endpoints after the burst.
	recorder := httptest.NewRecorder()
	router.ServeHTTP(recorder, httptest.NewRequest(http.MethodGet, "/health", nil))
	if recorder.Code != http.StatusOK {
		t.Fatalf("health after the burst = %d, want 200", recorder.Code)
	}
}

// TestStatsEventProductionLimitIsEnforced exercises the limiter exactly as
// newRouter wires it (120 requests/min per IP), without injecting a test
// limiter. On the pre-fix code all 125 requests reach recordStats.
func TestStatsEventProductionLimitIsEnforced(t *testing.T) {
	db, fake := openCountingStatsDB(t, false)
	service := &api{db: db}
	service.setDatabaseReady()
	router := newRouter(service, newWebSocketHub(nil))

	const productionLimit = 120 // must match statsEventRateLimit
	before := fake.calls.Load()
	accepted, limited := 0, 0
	for index := 0; index < productionLimit+5; index++ {
		recorder := statsBatchRequest(t, router, 1, "198.51.100.20:4567")
		switch recorder.Code {
		case http.StatusOK:
			accepted++
		case http.StatusTooManyRequests:
			limited++
		default:
			t.Fatalf("request %d: status %d body %s", index, recorder.Code, recorder.Body.String())
		}
	}
	if accepted != productionLimit {
		t.Fatalf("accepted %d batches, want %d", accepted, productionLimit)
	}
	if limited != 5 {
		t.Fatalf("limited %d batches, want 5", limited)
	}
	if got := fake.calls.Load() - before; got != int64(productionLimit) {
		t.Fatalf("database inserts = %d, want %d", got, productionLimit)
	}
	t.Logf("%d requests with the production limiter: accepted=%d limited=%d database inserts=%d",
		productionLimit+5, accepted, limited, fake.calls.Load()-before)
}

func TestStatsEventBatchSizeIsCapped(t *testing.T) {
	db, fake := openCountingStatsDB(t, false)
	service := &api{db: db, statsLimiter: newVKRateLimiter(statsEventRateLimit, time.Minute)}
	service.setDatabaseReady()
	router := newRouter(service, newWebSocketHub(nil))

	before := fake.calls.Load()
	recorder := statsBatchRequest(t, router, maxStatsEventsPerRequest+1, "203.0.113.8:4567")
	if recorder.Code != http.StatusBadRequest {
		t.Fatalf("oversized batch = %d, want 400 (%s)", recorder.Code, recorder.Body.String())
	}
	if got := fake.calls.Load() - before; got != 0 {
		t.Fatalf("oversized batch made %d database calls, want 0", got)
	}

	recorder = statsBatchRequest(t, router, maxStatsEventsPerRequest, "203.0.113.8:4567")
	if recorder.Code != http.StatusOK {
		t.Fatalf("batch at the cap = %d, want 200 (%s)", recorder.Code, recorder.Body.String())
	}
	if got := fake.calls.Load() - before; got != int64(maxStatsEventsPerRequest) {
		t.Fatalf("batch at the cap made %d database calls, want %d", got, maxStatsEventsPerRequest)
	}
	t.Logf("oversized batch: 400, 0 inserts; batch at cap: 200, %d inserts", maxStatsEventsPerRequest)
}

// TestRecordStatsUsesContextDeadline proves the INSERT is issued through
// ExecContext: the fake driver only returns when the context is done, and the
// call must finish near the caller's 50 ms deadline instead of hanging.
func TestRecordStatsUsesContextDeadline(t *testing.T) {
	db, fake := openCountingStatsDB(t, true)
	service := &api{db: db}
	service.setDatabaseReady()

	ctx, cancel := context.WithTimeout(context.Background(), 50*time.Millisecond)
	defer cancel()
	started := time.Now()
	service.recordStats(ctx, statsEvent{Event: "deadline_probe"})
	elapsed := time.Since(started)

	if got := fake.calls.Load(); got != 1 {
		t.Fatalf("database ExecContext calls = %d, want 1", got)
	}
	if elapsed > time.Second {
		t.Fatalf("recordStats returned after %s, want about 50ms", elapsed)
	}
}
