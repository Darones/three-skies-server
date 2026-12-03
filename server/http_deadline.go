package main

import (
	"net/http"
	"strings"
	"time"
)

const (
	// apiRequestTimeout bounds one JSON API request. Without it a handler that
	// waits on a hung database holds a pool connection until the TCP timeout
	// (and the client until WriteTimeout, 120 s). Five seconds is well above a
	// healthy query (milliseconds) and short enough that 25 stuck requests free
	// the pool before players see a multi-second freeze.
	apiRequestTimeout = 5 * time.Second
	// adminRequestTimeout is wider for server-rendered dashboards that scan
	// the stats and players tables; those pages are read-only and admin-only.
	adminRequestTimeout = 30 * time.Second
)

// requestTimeoutBody is returned with 503 when a handler does not finish in
// time. It stays valid JSON so clients that always parse the body keep working.
const requestTimeoutBody = `{"success":false,"error":"request timeout"}`

// withRequestDeadlines puts an upper bound on how long an HTTP request may
// occupy a database connection. The middleware is deliberately outside the
// handlers: it cancels r.Context() and answers 503 even if the handler itself
// ignores cancellation. Handlers that pass r.Context() to QueryContext /
// ExecContext release their pooled connection at the same moment.
//
// WebSocket and the static game build are excluded. The WS endpoint has its
// own read/write deadlines and must keep a hijacked connection, and the PCK is
// streamed in Range requests that cannot be buffered by http.TimeoutHandler.
func withRequestDeadlines(next http.Handler) http.Handler {
	return newRequestDeadlineHandler(next, apiRequestTimeout, adminRequestTimeout)
}

func newRequestDeadlineHandler(next http.Handler, apiTimeout, adminTimeout time.Duration) http.Handler {
	api := http.TimeoutHandler(next, apiTimeout, requestTimeoutBody)
	admin := http.TimeoutHandler(next, adminTimeout, requestTimeoutBody)
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if requestBypassesDeadline(r.URL.Path) {
			next.ServeHTTP(w, r)
			return
		}
		if adminRequestPath(r.URL.Path) {
			admin.ServeHTTP(w, r)
			return
		}
		api.ServeHTTP(w, r)
	})
}

// requestBypassesDeadline lists long-lived or large-body routes that must not
// go through http.TimeoutHandler.
func requestBypassesDeadline(path string) bool {
	if path == "/ws" {
		return true
	}
	for _, prefix := range []string{"/game/", "/game-vk/", "/game-ok/", "/game-dev"} {
		if strings.HasPrefix(path, prefix) {
			return true
		}
	}
	return false
}

func adminRequestPath(path string) bool {
	return path == "/stats/dashboard" || path == "/stats/data" || path == "/stats/player" ||
		strings.HasPrefix(path, "/admin/moderation")
}
