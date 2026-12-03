package main

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

func TestRequestDeadlineCancelsBlockedHandler(t *testing.T) {
	const timeout = 80 * time.Millisecond
	seen := make(chan error, 1)
	handler := newRequestDeadlineHandler(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		// Emulate a database call that only returns when the request context
		// is canceled; this is what QueryContext/ExecContext do for pq.
		<-r.Context().Done()
		seen <- r.Context().Err()
	}), timeout, time.Second)

	recorder := httptest.NewRecorder()
	started := time.Now()
	handler.ServeHTTP(recorder, httptest.NewRequest(http.MethodGet, "/profile?player_id=1", nil))
	elapsed := time.Since(started)

	if elapsed > time.Second {
		t.Fatalf("blocked handler finished in %s, want about %s", elapsed, timeout)
	}
	if recorder.Code != http.StatusServiceUnavailable {
		t.Fatalf("status = %d, want 503", recorder.Code)
	}
	var body map[string]any
	if err := json.Unmarshal(recorder.Body.Bytes(), &body); err != nil {
		t.Fatalf("timeout body is not JSON: %v (%q)", err, recorder.Body.String())
	}
	if body["error"] != "request timeout" {
		t.Fatalf("unexpected timeout body: %v", body)
	}
	select {
	case err := <-seen:
		if !errors.Is(err, context.DeadlineExceeded) {
			t.Fatalf("handler saw context error %v, want DeadlineExceeded", err)
		}
	case <-time.After(time.Second):
		t.Fatal("handler never observed ctx.Done()")
	}
}

func TestRequestDeadlineLeavesWebSocketAndStaticAlone(t *testing.T) {
	paths := []string{"/ws", "/game/index.pck", "/game/index.html", "/game-ok/index.pck"}
	for _, path := range paths {
		path := path
		t.Run(path, func(t *testing.T) {
			handler := newRequestDeadlineHandler(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if _, hasDeadline := r.Context().Deadline(); hasDeadline {
					t.Errorf("%s must not get an API deadline", path)
				}
				w.WriteHeader(http.StatusNoContent)
			}), 20*time.Millisecond, time.Second)

			recorder := httptest.NewRecorder()
			handler.ServeHTTP(recorder, httptest.NewRequest(http.MethodGet, path, nil))
			if recorder.Code != http.StatusNoContent {
				t.Fatalf("%s status = %d, want 204 (not a timeout)", path, recorder.Code)
			}
		})
	}
}

func TestAdminPagesUseLongerDeadline(t *testing.T) {
	remaining := make(chan time.Duration, 1)
	handler := newRequestDeadlineHandler(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		deadline, ok := r.Context().Deadline()
		if !ok {
			remaining <- 0
			return
		}
		remaining <- time.Until(deadline)
		w.WriteHeader(http.StatusNoContent)
	}), 20*time.Millisecond, time.Second)

	recorder := httptest.NewRecorder()
	handler.ServeHTTP(recorder, httptest.NewRequest(http.MethodGet, "/stats/dashboard", nil))
	if recorder.Code != http.StatusNoContent {
		t.Fatalf("status = %d, want 204", recorder.Code)
	}
	select {
	case left := <-remaining:
		if left < 500*time.Millisecond {
			t.Fatalf("admin page deadline is too short: %s", left)
		}
	case <-time.After(time.Second):
		t.Fatal("admin handler did not run")
	}
}
