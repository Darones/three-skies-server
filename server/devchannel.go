package main

import (
	"crypto/subtle"
	"net/http"
	"os"
	"path/filepath"
	"strings"
)

// gameDevWebDir returns the directory of the Pikabu development build, or ""
// when the channel is not provisioned. The release build never touches it.
func gameDevWebDir() string {
	dir := strings.TrimSpace(os.Getenv("WEB_DEV_DIR"))
	if dir == "" {
		dir = "web-dev"
	}
	info, err := os.Stat(dir)
	if err != nil || !info.IsDir() {
		return ""
	}
	return dir
}

// devChannelHandler marks every dev-channel response as non-indexable and
// optionally guards it with HTTP basic auth from DEV_BASIC_AUTH=user:pass.
func devChannelHandler(next http.Handler) http.Handler {
	credentials := strings.TrimSpace(os.Getenv("DEV_BASIC_AUTH"))
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("X-Robots-Tag", "noindex, nofollow")
		if credentials != "" {
			user, pass, ok := r.BasicAuth()
			if !ok || subtle.ConstantTimeCompare([]byte(user+":"+pass), []byte(credentials)) != 1 {
				w.Header().Set("WWW-Authenticate", `Basic realm="dev"`)
				http.Error(w, "unauthorized", http.StatusUnauthorized)
				return
			}
		}
		next.ServeHTTP(w, r)
	})
}

// newDevFileServer serves the dev build from disk with Range support and no
// self-healing fallbacks: a missing file is a plain 404.
func newDevFileServer(dir string) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		rel := strings.TrimPrefix(filepath.Clean("/"+r.URL.Path), "/")
		if rel == "" || rel == "." {
			rel = "index.html"
		}
		full := filepath.Join(dir, filepath.FromSlash(rel))
		if !strings.HasPrefix(full, filepath.Clean(dir)+string(os.PathSeparator)) && filepath.Clean(full) != filepath.Clean(dir) {
			http.NotFound(w, r)
			return
		}
		info, err := os.Stat(full)
		if err != nil || info.IsDir() {
			http.NotFound(w, r)
			return
		}
		switch strings.ToLower(filepath.Ext(full)) {
		case ".html":
			w.Header().Set("Cache-Control", "no-cache")
		case ".pck":
			w.Header().Set("Cache-Control", "no-cache")
		default:
			w.Header().Set("Cache-Control", "public, max-age=86400")
		}
		http.ServeFile(w, r, full)
	})
}
