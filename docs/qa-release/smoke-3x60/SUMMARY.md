# Release gate smoke-3x60

**RELEASE_GATE=PASS**  (2026-12-03 16:14)

Run: 3 clients, 60 s live, leave at 30 s, no freeze, port 8100, wall 103 s.
Server: local go run . from server/, DATABASE_URL='', production grace/host-silence defaults.

## Checks

| check | value | verdict |
| --- | --- | --- |
| SCRIPT ERROR / Parse Error / Buffer payload full | 0 | ok |
| worst p95 frame (all clients) | 17,5 ms (limit 100) | ok |
| worst max frame (all clients) | 20,7 ms (limit 500) | ok |
| frames >= 100 ms (sum) | 0 | info |
| frames >= 500 ms (sum) | 0 | ok |
| server bots / ticks with bots / ticks that moved | 3 / 13 / 12 | ok |
| shard drops by reason | none | ok |
| shard pickups / delivers / rebinds | 0 / 0 / 0 | info |
| disconnect events (incl. clean exits at the end) / slots expired / host moves | 3 / 0 / 0 | info |

## Clients

| role | class | team | host | frozen | dropped | frames | fps | max ms | p95 ms | >=100 | >=500 | roster | identity | reason |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Gate1 | 0 | 0 | True | False | False | 3600 | 60 | 17,9 | 17,5 | 0 | 0 | 6 | 2 | elapsed |
| Gate2 | 1 | 1 | False | False | True | 3601 | 59,9 | 20,7 | 17,4 | 0 | 0 | 6 | 5 | elapsed |
| Gate3 | 2 | 0 | False | False | False | 3601 | 59,9 | 20,5 | 17,4 | 0 | 0 | 6 | 5 | elapsed |

## Bots (client-observed, max over clients)

| bot id | name | metres | samples | zero spans | damage events | first at ms | last at ms |
| --- | --- | --- | --- | --- | --- | --- | --- |
| -6 | БОТ 4336 | 164,0 | 30 | 6 | 12 | 11 | 59944 |
| -5 | БОТ 4125 | 189,4 | 30 | 5 | 13 | 11 | 59944 |
| -3 | БОТ 3703 | 108,6 | 30 | 6 | 15 | 11 | 59944 |

## Reasons

- (none) - every gate check passed.

- WARN: shard never picked up in this window: no carrier change to verify

Raw data: gate.json, server.err.log, per-client *.log / *.err.log / *.json.

