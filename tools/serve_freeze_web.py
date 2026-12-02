"""Static server for the local freeze web build (2026-12-02, diagnostic only).

Serves build/web-freeze with the headers a Godot web build wants and no caching,
so a re-export is picked up on reload:

    python tools/serve_freeze_web.py 8081

No cross-origin isolation: this export has variant/thread_support=false, so no
SharedArrayBuffer is used.
"""

import http.server
import socketserver
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent / "build" / "web-freeze"


class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(ROOT), **kwargs)

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        self.send_header("Cross-Origin-Resource-Policy", "cross-origin")
        super().end_headers()

    def log_message(self, fmt, *args):
        sys.stderr.write("%s - %s\n" % (self.address_string(), fmt % args))


def main() -> None:
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8081
    if not (ROOT / "index.html").exists():
        raise SystemExit(f"no build at {ROOT}; run the Web export first")
    with socketserver.ThreadingTCPServer(("127.0.0.1", port), Handler) as httpd:
        httpd.allow_reuse_address = True
        print(f"serving {ROOT} on http://127.0.0.1:{port}/")
        httpd.serve_forever()


if __name__ == "__main__":
    main()
