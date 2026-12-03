# Free crash after host demotion — fix report

Branch: `fix/bot-free-crash` (worktree `C:\myGames3D\three-skies-wt-freecrash`).
Base: `mobile-ui` @ `3708758` + `feat/release-gate` (release-gate tooling only, needed for the repro).
Production was not touched; nothing merged into `mobile-ui`.

## Symptom

A client that was the room host, got frozen (background tab / host-silence) and
came back **as a guest** filled its own error log with:

```
SCRIPT ERROR: Invalid access to property or key 'team' on a base object of type 'previously freed'.
   at: enemies_of (res://scripts/game.gd:5165)
   GDScript backtrace (most recent call first):
       [0] enemies_of (res://scripts/game.gd:5165)
       ...
```

Reproduced deterministically with the release gate's freeze scenario
(3 clients, 60 s live, host frozen at 20 s for 10 s):

| run | verdict | SCRIPT ERROR |
| --- | --- | --- |
| `freecrash-before` (unfixed) | FAIL | **1897** (all `enemies_of`, `'team'` on `previously freed`) |
| `freecrash-after` (this fix) | **PASS** | **0** |

## Root cause

`Game._drop_local_bots_for_demotion()` (`scripts/game.gd`) did `bot.queue_free()`
for every bot this client used to simulate, but left the bot nodes in
`game.heroes` (and in the heartbeat / adoption maps) until the end of the frame.
`queue_free()` does not invalidate the object immediately, so
`is_instance_valid()` alone is not enough. In that window the AI target pick
ran `enemies_of()`, which walked `heroes` without any validity check and read
`h.team` from the freed body — 1897 consecutive errors on the demoted host.

Any other scan of `heroes` (radius, heal, shell, minimap, voice/name logic) had
the same hole; a late-human takeover (`_on_player_takeover`) freed its bot with
the same leftover `heroes` entry.

## Changes

`scripts/game.gd`

- `is_live_hero(h)` — the one validity predicate: not null, `is_instance_valid`,
  and `not is_queued_for_deletion()`. Used by every `heroes` walk below.
- `_retire_local_bot(bot)` — removes a locally simulated bot from **all** lists
  and only then frees it:
  `heroes`, `tutorial_bots`, `network_bots`, `_bot_spawn_order`,
  `_bot_spawn_pending`, `_bot_heartbeat_positions`, `NetworkManager` bot registry;
  clears `carrier` / `crystal_carrier_node` when the bot held the shard and
  drops other bots' `ai_attack_target` that pointed at it, then `queue_free()`.
- `_drop_local_bots_for_demotion()` — uses `_retire_local_bot`; additionally
  `_prune_freed_heroes()` sweeps any older queued/freed entry out of `heroes`.
- `_on_player_takeover()` — uses the same `_retire_local_bot` (late human taking
  a bot slot can no longer leave a ghost in `heroes`).
- Guarded walks: `enemies_of`, `nearest_enemy`, `enemy_within`, `lowest_ally`,
  `alive_heroes_near`, `pick_shell_target`, `heal_area`, `bless_team`,
  `shell_bolt`, `golden_blessing_fx`, `_try_pickup`, `_find_crystal_drop_position`,
  `_update_gold_fountain`, `_fog_vision_points`, `_update_enemy_visibility`,
  `network_actor_by_id`, results/MVP tables, `debug_state`, crit-ring warm-up.

`scripts/hero.gd`

- AI separation, seen-enemies, escort threat, target pick, dead-ally count and
  name-plate distance loops: skip null / freed / `is_queued_for_deletion()` heroes
  (and check validity **before** reading `team`).

`scripts/minimap.gd`

- Ally and enemy marker loops skip queued-for-deletion heroes.

## Verification

All runs are local (`go run .` from `server/`, `DATABASE_URL=""`, production
grace/silence defaults), headless, nothing deployed.

### 1. Before (unfixed code in this worktree)

```
powershell -File tools/run_release_gate.ps1 -Seconds 60 -Clients 3 -LeaveAt 0 -FreezeAt 20 -FreezeFor 10 -Tag freecrash-before
```

`RELEASE_GATE=FAIL`; `Gate1: SCRIPT ERROR x1897`, only the frozen-then-demoted
host. Excerpt (`before/error_excerpt.log`):

```
SCRIPT ERROR: Invalid access to property or key 'team' on a base object of type 'previously freed'.
   at: enemies_of (res://scripts/game.gd:5165)
```

Migration event on the same client (`before/` run, Gate1 stdout):

```
[MIGRATE] probe role=Gate1 host_changed new_host=3 local_host=false at=23996ms
[NET] host changed -> 3 local_host=false
[MIGRATE] demoted, local bots dropped=3
```

From that frame on every AI target pick threw until the run ended.

### 2. After (this fix)

Same command, `-Tag freecrash-after`:

```
Gate1: class=0 host=True frozen=True frames=3001 fps=59,8 max=18,1 p95=17,4 slow100=0 slow500=0 reason=elapsed
Gate2: ... p95=17,4
Gate3: ... p95=17,4
server: bots=3 ticks_with_bots=13 ticks_moved=11 drops=0 pickups=0 delivers=0 slot_expired=0 host_moves=1
RELEASE_GATE=PASS
```

- `SCRIPT ERROR / Parse Error / Buffer payload full`: **0**.
- `previously freed`: **0** in all three client logs.
- Demotion is still the same event, but now the bodies leave every list first:
  `[MIGRATE] demoted, local bots dropped=3`, then the returning host rebuilds
  puppets from the new host's replicated state
  (`adoption from known state queued=3`, `step=bot.spawn id=-3/-5` in the last
  second of the run — the role came back at live+60.1 s, i.e. at the end).
- Frame health of the demoted client is unaffected: p95 17.4 ms, max 18.1 ms,
  0 frames ≥ 100 ms.
- Bots keep fighting: 3 bots, 13 ticks with bots, 11 ticks that moved; no
  duplicate ids in the roster/identity check (6 roster entries, 5/5 remote
  bodies matched on every client).
- Shard: no drops, no rebinds to verify in this window (WARN only).

### 3. Host hard-drop regression (`tools/run_net_left.ps1`)

`powershell -File tools/run_net_left.ps1 -Tag freecrash-after`
(leaver = host hard-quits at 6 s, keeper gets the role, guest stays):

```
keeper: NET_LEFT_BOTS local=[] remote=[-6, -5, -3, -1] duplicates=[]
keeper: NET_LEFT_RESULT=PASS ... moved_migration=18.44m moved_roster=4.57m stall_ms=800 dups=0
guest:  NET_LEFT_BOTS local=[-6, -5, -3, -1] duplicates=[]
guest:  NET_LEFT_RESULT=PASS ... moved_migration=19.25m moved_roster=5.58m stall_ms=801 dups=0
NET_LEFT_SUMMARY failures=0 buffer_payload_full=0
```

0 `SCRIPT ERROR` in the keeper/guest stderr logs (`net_left_after.txt`).

### 4. Headless parse/startup check

```
godot --headless --path . --quit     -> exit 0, no SCRIPT ERROR / Parse Error
```

## Files

- `docs/qa-freecrash/before/` — SUMMARY, gate.json, run.log, Gate1 stdout,
  `error_excerpt.log`, `error_counts.txt` (1897 errors).
- `docs/qa-freecrash/after/` — SUMMARY, gate.json, run.log, Gate1 stdout,
  Gate1/2/3 stderr, `gate1_migration_events.txt`, `error_counts.txt` (0 errors).
- `docs/qa-freecrash/net_left_after.txt` — host hard-drop PASS + `duplicates=[]`.

Full raw gate directories stayed at `docs/qa-release/freecrash-before/` and
`docs/qa-release/freecrash-after/` (untracked locally; the before Gate1 stderr is
~800 KB of the same repeated crash and is represented by the excerpt).
