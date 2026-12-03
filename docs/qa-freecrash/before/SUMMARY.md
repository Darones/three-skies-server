# Release gate freecrash-before

**RELEASE_GATE=FAIL**  (2026-12-03 16:27)

Run: 3 clients, 60 s live, leave at 0 s, freeze at 20 s for 10 s, port 8100, wall 106 s.
Server: local go run . from server/, DATABASE_URL='', production grace/host-silence defaults.

## Checks

| check | value | verdict |
| --- | --- | --- |
| SCRIPT ERROR / Parse Error / Buffer payload full | 1897 | fail |
| worst p95 frame (all clients) | 17,4 ms (limit 100) | ok |
| worst max frame (all clients) | 17,9 ms (limit 500) | ok |
| frames >= 100 ms (sum) | 0 | info |
| frames >= 500 ms (sum) | 0 | ok |
| server bots / ticks with bots / ticks that moved | 3 / 13 / 12 | ok |
| shard drops by reason | none | ok |
| shard pickups / delivers / rebinds | 0 / 0 / 0 | info |
| disconnect events (incl. clean exits at the end) / slots expired / host moves | 3 / 0 / 1 | info |
| freeze on Gate1 | host=True, 9997 ms, frames during=0 | ok |

## Clients

| role | class | team | host | frozen | dropped | frames | fps | max ms | p95 ms | >=100 | >=500 | roster | identity | reason |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Gate1 | 0 | 0 | True | True | False | 3000 | 59,9 | 17,9 | 17,4 | 0 | 0 | 6 | 5 | elapsed |
| Gate2 | 1 | 1 | False | False | False | 3601 | 59,9 | 17,9 | 17,4 | 0 | 0 | 6 | 5 | elapsed |
| Gate3 | 2 | 0 | False | False | False | 3601 | 59,9 | 17,8 | 17,4 | 0 | 0 | 6 | 5 | elapsed |

## Bots (client-observed, max over clients)

| bot id | name | metres | samples | zero spans | damage events | first at ms | last at ms |
| --- | --- | --- | --- | --- | --- | --- | --- |
| -6 | БОТ 7408 | 175,2 | 30 | 3 | 15 | 12 | 59944 |
| -5 | БОТ 7197 | 162,8 | 30 | 3 | 7 | 12 | 59944 |
| -3 | БОТ 6775 | 85,0 | 30 | 4 | 10 | 12 | 59944 |

## Reasons

- FAIL: Gate1: SCRIPT ERROR x1897

- WARN: shard never picked up in this window: no carrier change to verify

Raw data: gate.json, server.err.log, per-client *.log / *.err.log / *.json.

