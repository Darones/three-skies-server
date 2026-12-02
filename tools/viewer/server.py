import http.server
import json
import os

ROOT = r"C:\myGames3D\three-skies"
TUNING = os.path.join(ROOT, "tools", "viewer", "tuning.json")
MARKS = os.path.join(ROOT, "tools", "viewer", "marks.json")
PORT = 8000


def _read_json(path, default):
    if not os.path.exists(path):
        return default
    try:
        with open(path, "r", encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return default


class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=ROOT, **kwargs)

    def _send_json(self, payload, status=200):
        data = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        path = self.path.split("?")[0]
        if path == "/tuning":
            self._send_json(_read_json(TUNING, {}))
            return
        super().do_GET()

    def do_POST(self):
        path = self.path.split("?")[0]
        target = None
        if path in ("/tuning", "/save"):
            target = TUNING
            merge = path == "/tuning"
        elif path == "/save_marks":
            target = MARKS
            merge = False
        if target is not None:
            length = int(self.headers.get("Content-Length", "0"))
            body = self.rfile.read(length)
            try:
                data = json.loads(body.decode("utf-8"))
            except Exception:
                self.send_error(400, "Bad JSON")
                return
            if merge:
                # Keep anything the tuner does not manage (legacy keys, wings)
                # by merging the incoming document into the stored one.
                stored = _read_json(target, {})
                for key, value in data.items():
                    if isinstance(value, dict) and isinstance(stored.get(key), dict):
                        stored[key].update(value)
                    else:
                        stored[key] = value
                data = stored
            os.makedirs(os.path.dirname(target), exist_ok=True)
            tmp = target + ".tmp"
            with open(tmp, "w", encoding="utf-8") as f:
                json.dump(data, f, ensure_ascii=False, indent=2)
            os.replace(tmp, target)
            self._send_json({"success": True, "path": os.path.relpath(target, ROOT)})
            return
        self.send_error(404)

    def log_message(self, fmt, *args):
        pass


if __name__ == "__main__":
    os.chdir(ROOT)
    with http.server.ThreadingHTTPServer(("127.0.0.1", PORT), Handler) as httpd:
        print("Tuner server: http://127.0.0.1:%d/tools/viewer/index.html" % PORT)
        httpd.serve_forever()
