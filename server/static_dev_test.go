package main

import (
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// newDevChannelRouter builds a router with a release build, a development build
// and no mirrors: both channels are served from temporary directories.
func newDevChannelRouter(t *testing.T, devFiles map[string]string) (http.Handler, string) {
	t.Helper()
	t.Setenv("WEB_ORIGIN", "")
	t.Setenv("WEB_VK_ORIGIN", "")
	t.Setenv("WEB_OK_ORIGIN", "")
	t.Setenv("DEV_BASIC_AUTH", "")

	releaseDir := t.TempDir()
	for name, body := range map[string]string{"index.html": "<html>release</html>", "index.pck": "release-pck"} {
		if err := os.WriteFile(filepath.Join(releaseDir, name), []byte(body), 0o644); err != nil {
			t.Fatalf("write release %s: %v", name, err)
		}
	}
	devDir := t.TempDir()
	for name, body := range devFiles {
		if err := os.WriteFile(filepath.Join(devDir, name), []byte(body), 0o644); err != nil {
			t.Fatalf("write dev %s: %v", name, err)
		}
	}
	t.Setenv("WEB_DIR", releaseDir)
	t.Setenv("WEB_VK_DIR", t.TempDir())
	t.Setenv("WEB_OK_DIR", t.TempDir())
	t.Setenv("WEB_DEV_DIR", devDir)
	return newRouter(&api{}, newWebSocketHub(nil)), devDir
}

func devRequest(handler http.Handler, target string, headers map[string]string) *httptest.ResponseRecorder {
	recorder := httptest.NewRecorder()
	request := httptest.NewRequest(http.MethodGet, target, nil)
	request.Header.Set("Accept-Encoding", "identity")
	for name, value := range headers {
		request.Header.Set(name, value)
	}
	handler.ServeHTTP(recorder, request)
	return recorder
}

func TestDevChannelServesItsOwnBuild(t *testing.T) {
	pack := strings.Repeat("0123456789abcdef", 128) // 2048 bytes
	router, _ := newDevChannelRouter(t, map[string]string{
		"index.html": "<html>dev</html>",
		"index.pck":  pack,
	})

	full := devRequest(router, "/game-dev/index.pck", nil)
	if full.Code != http.StatusOK {
		t.Fatalf("/game-dev/index.pck status = %d, want 200", full.Code)
	}
	if full.Body.String() != pack {
		t.Fatalf("/game-dev/index.pck body = %d bytes, want %d", full.Body.Len(), len(pack))
	}
	if got := full.Header().Get("Cache-Control"); got != "no-cache" {
		t.Fatalf("dev pck Cache-Control = %q, want no-cache", got)
	}
	if got := full.Header().Get("ETag"); got == "" || !strings.HasPrefix(got, "\"") {
		t.Fatalf("dev pck ETag = %q, want a strong quoted validator", got)
	}
	if got := full.Header().Get("Accept-Ranges"); got != "bytes" {
		t.Fatalf("dev pck Accept-Ranges = %q, want bytes", got)
	}
	if got := full.Header().Get("X-Robots-Tag"); got != "noindex, nofollow" {
		t.Fatalf("dev pck X-Robots-Tag = %q, want noindex, nofollow", got)
	}

	// The Godot loader fetches the pack in ranges: a 206 with the right
	// Content-Range is what a working channel looks like.
	part := devRequest(router, "/game-dev/index.pck", map[string]string{"Range": "bytes=0-1023"})
	if part.Code != http.StatusPartialContent {
		t.Fatalf("dev range status = %d, want 206", part.Code)
	}
	if part.Body.Len() != 1024 {
		t.Fatalf("dev range body = %d bytes, want 1024", part.Body.Len())
	}
	if got := part.Header().Get("Content-Range"); got != "bytes 0-1023/2048" {
		t.Fatalf("dev Content-Range = %q", got)
	}
	if got := part.Header().Get("ETag"); got != full.Header().Get("ETag") {
		t.Fatalf("range ETag = %q, want %q", got, full.Header().Get("ETag"))
	}

	entry := devRequest(router, "/game-dev/", nil)
	if entry.Code != http.StatusOK || entry.Body.String() != "<html>dev</html>" {
		t.Fatalf("dev entry = %d %q", entry.Code, entry.Body.String())
	}

	// The bare prefix keeps the anti-index header on its redirect too.
	bare := devRequest(router, "/game-dev", nil)
	if bare.Code != http.StatusMovedPermanently || bare.Header().Get("Location") != "/game-dev/" {
		t.Fatalf("bare prefix = %d %q", bare.Code, bare.Header().Get("Location"))
	}
	if got := bare.Header().Get("X-Robots-Tag"); got != "noindex, nofollow" {
		t.Fatalf("redirect X-Robots-Tag = %q", got)
	}
}

func TestDevChannelMissingFileIs404(t *testing.T) {
	router, _ := newDevChannelRouter(t, map[string]string{"index.html": "<html>dev</html>"})

	missing := devRequest(router, "/game-dev/index.pck", nil)
	if missing.Code != http.StatusNotFound {
		t.Fatalf("missing dev pck status = %d, want 404", missing.Code)
	}
	// The dev channel never borrows files from the release build.
	if strings.Contains(missing.Body.String(), "release-pck") {
		t.Fatalf("dev channel leaked the release build: %q", missing.Body.String())
	}
	if got := missing.Header().Get("X-Robots-Tag"); got != "noindex, nofollow" {
		t.Fatalf("404 X-Robots-Tag = %q", got)
	}
}

func TestReleaseChannelHeadersAreUntouched(t *testing.T) {
	router, _ := newDevChannelRouter(t, map[string]string{"index.html": "<html>dev</html>", "index.pck": "dev-pck"})

	release := devRequest(router, "/game/index.pck", nil)
	if release.Code != http.StatusOK || release.Body.String() != "release-pck" {
		t.Fatalf("release pck = %d %q", release.Code, release.Body.String())
	}
	if got := release.Header().Get("X-Robots-Tag"); got != "" {
		t.Fatalf("/game/ must not carry X-Robots-Tag, got %q", got)
	}
	if got := release.Header().Get("Cache-Control"); got != "no-cache" {
		t.Fatalf("release pck Cache-Control = %q, want no-cache", got)
	}
	if got := release.Header().Get("ETag"); got == "" {
		t.Fatalf("release pck must send an ETag")
	}
	if got := release.Header().Get("Accept-Ranges"); got != "bytes" {
		t.Fatalf("release pck Accept-Ranges = %q", got)
	}

	releaseHTML := devRequest(router, "/game/?v=dev", nil)
	if releaseHTML.Code != http.StatusOK || releaseHTML.Body.String() != "<html>release</html>" {
		t.Fatalf("release index = %d %q", releaseHTML.Code, releaseHTML.Body.String())
	}
	if got := releaseHTML.Header().Get("X-Robots-Tag"); got != "" {
		t.Fatalf("release index must not carry X-Robots-Tag, got %q", got)
	}
}

func TestDevChannelBasicAuthGate(t *testing.T) {
	router, _ := newDevChannelRouter(t, map[string]string{"index.html": "<html>dev</html>"})

	// Without DEV_BASIC_AUTH the channel is open (newDevChannelRouter clears it).
	if open := devRequest(router, "/game-dev/index.html", nil); open.Code != http.StatusOK {
		t.Fatalf("open channel status = %d, want 200", open.Code)
	}

	t.Setenv("DEV_BASIC_AUTH", "dev:s3cret")
	gated := newRouter(&api{}, newWebSocketHub(nil))

	anonymous := devRequest(gated, "/game-dev/index.html", nil)
	if anonymous.Code != http.StatusUnauthorized {
		t.Fatalf("anonymous status = %d, want 401", anonymous.Code)
	}
	if got := anonymous.Header().Get("WWW-Authenticate"); !strings.HasPrefix(got, "Basic ") {
		t.Fatalf("WWW-Authenticate = %q", got)
	}
	if got := anonymous.Header().Get("X-Robots-Tag"); got != "noindex, nofollow" {
		t.Fatalf("401 X-Robots-Tag = %q", got)
	}

	request := httptest.NewRequest(http.MethodGet, "/game-dev/index.html", nil)
	request.SetBasicAuth("dev", "wrong")
	wrong := httptest.NewRecorder()
	gated.ServeHTTP(wrong, request)
	if wrong.Code != http.StatusUnauthorized {
		t.Fatalf("wrong password status = %d, want 401", wrong.Code)
	}

	request = httptest.NewRequest(http.MethodGet, "/game-dev/index.html", nil)
	request.SetBasicAuth("dev", "s3cret")
	allowed := httptest.NewRecorder()
	gated.ServeHTTP(allowed, request)
	if allowed.Code != http.StatusOK || allowed.Body.String() != "<html>dev</html>" {
		t.Fatalf("authorized status = %d %q", allowed.Code, allowed.Body.String())
	}

	// The gate covers the whole prefix, not just the entry point.
	request = httptest.NewRequest(http.MethodGet, "/game-dev/index.pck", nil)
	pack := httptest.NewRecorder()
	gated.ServeHTTP(pack, request)
	if pack.Code != http.StatusUnauthorized {
		t.Fatalf("unauthorized pck status = %d, want 401", pack.Code)
	}
}
