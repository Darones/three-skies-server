# FINAL-ACCEPTANCE — шейдерная оптимизация, пункты 1–4 (27.11.2026)

Независимая финальная приёмка и подготовка деплоя. **Ничего не закоммичено,
не запушено, не задеплоено.** Прод не тронут, все проверки прода — read-only.

- **Verdict: ✅ READY TO DEPLOY** (с двумя некритичными оговорками, см. «Что не
  блокирует деплой»).
- **Ветка:** `mobile-ui`, HEAD `5be78fd` («docs: add VK/OK moderation plan with
  user decisions», docs-only), на момент старта приёмки HEAD был `8c307f4` —
  параллельный коммит только в `AGENTS.md` (+117 строк), код и PCK не менялись.
- **Машина/движок:** Windows, Godot **4.7.2.stable** (ed1daf0bf), локальные
  windowed-пробы — Vulkan 1.3.260 / Forward+ / Radeon RX 570 (дефолт машины,
  как и в прогонах `item41`); Compatibility-путь проверялся веб-прогонами
  пунктов 2–4.
- **Артефакты приёмки:** `docs/qa-shader-opt-2026-11-27/final/` (логи),
  JSON/PNG проб — в своих штатных каталогах (`qa-battle-start`, `qa-first-clash`,
  `qa-fog`, `qa-name-layer`, `user://ui_shots`).

---

## 1. Аудит рабочего дерева

```
git rev-parse --abbrev-ref HEAD   -> mobile-ui
git log --oneline -3              -> 5be78fd docs: add VK/OK moderation plan ...
                                     8c307f4 docs: allow only DeepSeek Flash for subagents
                                     d201b5b docs: default to parallel subagents for project work
```

`git diff --stat` — ровно ожидаемые 7 файлов, ничего лишнего:

```
 scenes/Main.tscn                  |   4 +-
 scripts/arena_kit.gd              |  95 +++++++++++++++++++++++++++++--
 scripts/game.gd                   |  47 ++++++---------
 scripts/warmup_flow.gd            | 121 +++++++++++++++++++++++++++++++++++----
 scripts/welcome_overlay.gd        |  65 ++++++++++++++++++
 tools/vk_perf_web_export_patch.py |  38 ++++++++++
 tools/warmup_probe.gd             |  19 ++++-
 7 files changed, 325 insertions(+), 64 deletions(-)
```

Untracked — 176 записей на момент аудита (плюс то, что добавили сами прогоны
приёмки), сгруппировано:

| группа | что | ожидаемо |
|---|---|---|
| `backups/` (53) | текстуры-оригиналы, дампы, старые снапшоты | да, из прошлых сборок |
| `docs/qa-*` (318) + 9 PNG в корне `docs/` | QA-артефакты: battle-start (121), moderation-audit (66), shader-opt (65), fog (40), first-clash (24), name-layer (2) | да |
| `scripts/*.gd.uid` (2) | `audio_preloader.gd.uid`, `world_name_layer.gd.uid` | да, Godot UID |
| `server/web-ok/index.html` (1) | остаток старого OK-шелла | да, из прошлых сборок |

**Неожиданного нет.** `server/*.go`, `payments.go`, `legal.go`, боты, баланс,
сеть — не модифицированы (`git status` по ним пуст).

## 2. Web-шелл

| файл | `TS_STORAGE_PERSIST` | `TS_DPR_CLAMP` | `vk_perf_diag.js` | позиции (persist / dpr / perf / index.js) | вердикт |
|---|---|---|---|---|---|
| `build/web/index.html` | 1 | 1 | 1 | 4692 / 3593 / 5408 / **5445** | ✅ все три до `index.js` |
| `server/web/index.html` | 1 | 1 | 1 | 4692 / 3593 / 5408 / **5445** | ✅ |
| прод `/game/index.html` (ещё старый) | **0** | 1 | 1 | — / 3593 / — / 5445 | ожидаемо: persist появится после деплоя |

`build/web/index.html` ссылается на `index_20261127_180838.pck` (архивное имя),
`server/web/index.html` — на `index.pck`; разница ровно в этой строке (15491 vs
15459 б), всё остальное побайтово совпадает.

## 3. Godot-пробы (windowed, по одной)

Все прогоны — `godot_console --path .`, по одному процессу, логи в
`docs/qa-shader-opt-2026-11-27/final/`.

| # | команда | сводка | вердикт |
|---|---|---|---|
| 1 | `tools/BattleStartE2EProbe.tscn -- --mobile --layout=844x390 --quality=low --tag=final-e2e-mobile` | `BATTLE_START_E2E_FAILURES=0`; `live_0_5000 {avg 6.9, max 13.94, over_16 0, over_33 0, p95 8.38}`; `main_to_live_ms=1020`; `keeper_held=16`; `prelive {avg 10.41, max 96.9, over_33 5}` | ✅ PASS |
| 2 | `tools/FirstClashProbe.tscn -- --warm --layout=844x390 --mobile --quality=low --tag=final-first-clash-mobile-low` | r1: `max_ms=132.11, over_33=1, all_max 132.11` (см. примечание); r2 повтор: `max_ms=7.24, over_33=0, all_max 9.43`; `FIRST_CLASH_FAIL` нет ни разу | ✅ PASS (спайк одноразовый) |
| 3 | `tools/HpDesyncProbe.tscn` | `HP_DESYNC_CHECKS=93 FAILURES=0` | ✅ PASS |
| 4 | `tools/FogProbe.tscn -- --layout=844x390 --mobile --quality=low --tag=final-mobile-low --novsync` | `FOG_PROBE_FOG {exists true, height 1.5, hole 4.56, opacity 0.82, vision_count 3}`; имена `["P:Игрок 6414","БОТ 9050",…]`; респаун 15/19/21/23 с; `FOG_PROBE_EDGE_DISTANCE=9.61`; `FOG_PROBE_DONE`; строк `FAIL` — 0 | ✅ PASS |
| 5 | `tools/NameTagProbe.tscn -- --layout=844x390 --mobile --quality=low --tag=final-mobile` | `NAME_TAG_CHECKS=72 FAILURES=0` | ✅ PASS |
| 6 | `tools/ScoreboardProbe.tscn -- --layout=844x390 --mobile --tag=final-mobile` | `SCOREBOARD_CHECKS=77 FAILURES=0` | ✅ PASS |
| 7 | `tools/ResultsProbe.tscn -- --layout=844x390 --mobile` | `RESULTS_PROBE_FAILURES=0`, `RESULTS_PROBE_DONE` | ✅ PASS |
| 8 | WarmupProbe 844 low / 1440 high | **переиспользованы** `item41/warmup-844-final.log` и `warmup-1440-final.log` | ✅ (код не менялся) |

Про WarmupProbe: исходники не менялись после запуска — самый свежий правленый
файл `scripts/warmup_flow.gd` имеет mtime 18:07:14, `warmup-844-final.log` —
18:07:51, `warmup-1440-final.log` — 18:08:19, PCK — 18:08:36. Новых прогонов не
делал, цифры те же:

```
WARMUP_MEMORY static_peak=96.7 MB video_peak=284.5 MB      (844 low, one-pass)
WARMUP_MEMORY static_peak=96.8 MB video_peak=390.6 MB      (1440 high, one-pass)
WARMUP_FAILURES=0                                          (оба)
```

### Примечание к FirstClash r1 (не блокер)

Один кадр `132.11 мс` на `t=814 мс` окна 0–1500 мс: `render_ms=130.65`,
`process_ms=0.43`, `pipe_compiled=[0,0,0,0,0]` → это не компиляция пайплайна, а
разовый стоп презента/драйвера. Само столкновение чистое: окно
`clash_0_200ms` — `max 6.38, over_33 0`; `post_1500ms` — `max 10.59, over_33 0`.
Повторный прогон (r2) — `max 7.24`, `over_33 0`, `all_max 9.43`. У пробы нет
счётчика FAILURES по хитчам (только `FIRST_CLASH_FAIL` на отсутствие
Main/игрока/врага), поэтому формально это PASS; спайк считаю одноразовым
стендом, а не регрессией.

### Оговорка по звуку (окружение, не сборка)

Во всех локальных прогонах WASAPI не открылся: `WARNING: All audio drivers
failed, falling back to the dummy driver`. Шина и события работают: в E2E
`audible -38.8 dB` на `t=1020.0` (=live) и `game_sfx
misc_start_kenney_hit_15.ogg` на `t=1020.0`, т.е. **звук старта боя — сразу
после `live`, задержка 0.0 мс**; в FirstClash `mark_sfx match_start 0.8ms` на
кадре 1. Слышимость на этой машине в этой сессии проверить нельзя (устройство
занято/недоступно), на сборку это не влияет.

## 4. Сервер (исходники `mobile-ui`)

```
cd server
go test -count=3 ./...   -> ok  three-skies-server  15.484s        (EXIT=0)
go test -count=1 -v ./... -> 131 PASS / 0 FAIL / 1 SKIP            (EXIT=0)
go vet ./...             -> пусто                                  (EXIT=0)
gofmt -l .               -> payments.go                            (НЕ пусто)
```

`gofmt -l` не пуст **не из-за этой работы**: `payments.go` не модифицирован ни
в рабочем дереве, ни в этом батче (последний коммит файла — `dfa5d66`).
Единственное расхождение — выравнивание в const-блоке:

```
-	defaultOKAppID = "512005268801"
+	defaultOKAppID   = "512005268801"
```

Файл платежей по условию задачи не трогаю (это же и запрещено правилами).
Рекомендация: отдельным whitespace-коммитом, не в этом деплое.

## 5. Артефакты сборки и deploy-дерево

| проверка | значение |
|---|---|
| `server/web/index.pck` size | **27 876 760** б |
| `build/web/index_20261127_180838.pck` size | **27 876 760** б |
| SHA256 (оба, совпадают) | **`C4AFFA6272272D74F049C83FCEC5DB2A220BA6C238A0D3A1B0F64139577F687F`** |
| `index.js` SHA256 (build vs server) | `33C94CB3…5BB6BA` — идентичны |
| `index.wasm` | 39 514 754 б в обоих |

Копирование в `C:\myGames3D\three-skies-ads-deploy` (ветка `deploy-ads`,
`3f23ea2` = `origin/main`): `server/*.go` — **все 25 файлов побайтово
идентичны** источнику (Go в этом батче не менялся); из `server/web/`
обновились только два файла.

```
cd C:\myGames3D\three-skies-ads-deploy
git status --short
 M server/web/index.html      (15459 б, +TS_STORAGE_PERSIST)
 M server/web/index.pck       (27 876 760 б, C4AFFA62…)
```

Ничего постороннего не перезаписано (`editor-bg/`, `ui_editor.html`,
`vk-bridge.min.js`, шрифты — без изменений).

```
cd server
go test ./...   -> ok  three-skies-server  5.288s   (EXIT=0)
go vet ./...    -> пусто                            (EXIT=0)
```

## 6. Прод (read-only)

| проверка | результат | вердикт |
|---|---|---|
| `GET /health` | 200 `{"status":"ok","database":"ok","live_matches":0,"online_players":0,"uptime_seconds":5714}` | ✅ |
| `GET /privacy` | 200 (6328 б) | ✅ |
| `GET /terms` | 200 (6681 б) | ✅ |
| `GET /admin/moderation` без токена | **403** | ✅ |
| `GET /game/` | 302 (редирект на шелл) | ✅ ожидаемо |
| `HEAD /game/index.pck` | 200, **27 872 184** б, ETag `"1a94bb8-18ebeafe947fef3a"`, `Cache-Control: no-cache` | это ещё **старый** PCK |
| `GET /game/index.pck` + `If-None-Match` | **304** | ✅ механизм работает |
| `GET /game/index.pck` + `If-Modified-Since` | **304** | ✅ |
| прод `/game/index.html` | 14740 б, `TS_STORAGE_PERSIST` = 0 | старый шелл, обновится деплоем |

`live_matches = 0`, `online_players = 0` — деплой возможен.

## 7. Что не блокирует деплой (advisory)

1. `gofmt -l` в `server/` показывает `payments.go` — предсуществующее
   выравнивание в const-блоке, файл не менялся; правка запрещена скоупом
   (платежи). На `go vet`/`go test`/рантайм не влияет.
2. Локальные windowed-пробы идут на Forward+/Vulkan (дефолт машины), а не на
   gl_compatibility; Compatibility-путь подтверждён веб-прогонами 844 low и
   1440 high из `item41` (155/147 links, 49.6/49.9 с, `[Tutorial] warmup done`).
3. Звук в этой сессии — dummy-драйвер (WASAPI занят), события/шина проверены,
   слышимость — нет. Внешнее окружение, кода не касается.

## 8. Готовность

**READY TO DEPLOY.** Остались только шаги, требующие подтверждения
пользователя:

```
# 1. деплой (deploy-ads -> origin/main), при live_matches=0
cd C:\myGames3D\three-skies-ads-deploy
git add server/web/index.html server/web/index.pck
git commit -m "build: shader opt items 1-4 (persist, single env, low/VK cull)"
git push origin HEAD:main

# 2. исходники
cd C:\myGames3D\three-skies
git push origin mobile-ui
```

После деплоя проверить: `/game/index.pck` = 27 876 760 б и SHA256
`C4AFFA62…687F`, `/game/index.html` содержит `TS_STORAGE_PERSIST` (1),
`/health` ok + `live_matches=0`, `/privacy` `/terms` 200, `/admin/moderation`
403, `If-None-Match` → 304.

Ни пушей, ни деплоя, ни коммитов в этой сессии не выполнялось.
