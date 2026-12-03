"""Local stub of POST /buy_weapon for the shop probe.

Mirrors server/main.go: the price comes from a server-side map, an owned item is
an idempotent success with no second charge, and a wrong cost is a 400.
Writes one JSON line per request to shop_buy_requests.jsonl next to this file.
"""

import json
import os
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
LOG = os.path.join(HERE, "shop_buy_requests.jsonl")
PRICES = {14: 800, 15: 800, 16: 500, 17: 1500, 103: 5000, 104: 5000, 105: 1500, 106: 5000, 107: 5000}
STATE_LOCK = threading.RLock()
STATE = {"shards": 5000, "owned": set()}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_args):
        pass

    def do_POST(self):
        length = int(self.headers.get("Content-Length", "0"))
        raw = self.rfile.read(length) or b"{}"
        try:
            payload = json.loads(raw)
        except json.JSONDecodeError:
            payload = {}
        if self.path != "/buy_weapon":
            self._log({"path": self.path, "method": "POST", "weapon_id": payload.get("weapon_id")})
            self._send(404, {"error": "Not found"})
            return
        weapon_id = int(payload.get("weapon_id", 0))
        cost = int(payload.get("cost", 0))
        with STATE_LOCK:
            price = PRICES.get(weapon_id)
            already = weapon_id in STATE["owned"]
            if price is None or cost != price:
                result = (400, {"error": "Invalid purchase"})
            elif already:
                result = (200, {"success": True, "new_shards": STATE["shards"]})
            elif STATE["shards"] < price:
                result = (400, {"error": "Not enough shards"})
            else:
                STATE["shards"] -= price
                STATE["owned"].add(weapon_id)
                result = (200, {"success": True, "new_shards": STATE["shards"]})
            entry = {
                "path": self.path,
                "method": "POST",
                "weapon_id": weapon_id,
                "cost": cost,
                "already_owned": already,
                "status": result[0],
                "shards_after": STATE["shards"],
            }
            self._log(entry)
        self._send(*result)

    def do_GET(self):
        self._log({"path": self.path, "method": "GET"})
        if self.path.startswith("/profile"):
            with STATE_LOCK:
                body = {
                    "success": True,
                    "sky_shards": STATE["shards"],
                    "unlocked_wings": [],
                    "unlocked_weapons": sorted(STATE["owned"]),
                    "nickname": "РђР»РµРєСЃР°РЅРґСЂ77",
                    "nickname_custom": True,
                    "matches_played": 128,
                    "novice": False,
                }
            self._send(200, body)
            return
        self._send(404, {"error": "Not found"})

    def _log(self, entry):
        with STATE_LOCK:
            with open(LOG, "a", encoding="utf-8") as handle:
                handle.write(json.dumps(entry) + "\n")

    def _send(self, status, body):
        raw = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)


if __name__ == "__main__":
    open(LOG, "w", encoding="utf-8").close()
    server = ThreadingHTTPServer(("127.0.0.1", 8766), Handler)
    print("STUB_READY", flush=True)
    server.serve_forever()

