# Репликация монет: host-authoritative (ветка `feat/coin-replication`)

Дата: 03.12.2026. Локальная проверка, без деплоя. Worktree:
`C:\myGames3D\three-skies-wt-coins`.

## Итог

Монеты фонтана теперь принадлежат хосту: хост спавнит, тянет, собирает и
респавнит их, а сервер релеит полный список гостям. Гость не спавнит монеты
локально, только рисует список хоста; подбор гостя тоже решает хост (по
позиции реального `RemotePlayer`), а гость получает событие подбора и
начисляет золото через уже существующий `coin_pickup`. Оффлайн и обучение
идут прежним локальным путём.

Протокол остался **5**: новый тип сообщения `coin_state` additive, а
capability-флаг `coin_sync` в `welcome` не меняет старые поля. Старый сервер
без флага — клиент играет по-старому; новый гость со старым закэшированным
хостом через 3 с без снапшотов откатывается на локальные монеты.

## Что было (воспроизведение)

3 реальных клиента против локального Go-сервера (`:8095`, `DATABASE_URL=""`):
хост облетает кольцо фонтана и собирает монеты, оба гостя стоят на спавне.
Лог `before_*`, прогон `tools/run_coin_repl.ps1 -Tag before`.

| клиент | собрал своей моделью | монет на земле в конце | checksum позиций |
|---|---:|---:|---:|
| host | **18** | 1 (было 19) | 429.83 |
| guestA | **0** | 19 | 9311.13 |
| guestB | **0** | 19 | 9231.09 |

То есть хост собрал 18 монет, у гостей за 20 с исчезло **0**, а списки
монет были разными: у каждого клиента свои случайные точки кольца
(checksum 9311.13 ≠ 9231.09 ≠ 429.83). Это и есть баг из памяти проекта:
боты живут только у хоста, поэтому на экране гостя они монеты не собирают.

Строки из `before_guestA.log`:

```
NET_COIN_RESULT=PASS role=guestA host=false sync=false end_count=19 drops=0 picked=0
```

## Что сделано

### Сервер (`server/ws.go`, +тест `server/ws_coin_test.go`)

- `welcome` теперь несёт `"coin_sync": true` (capability, не номер протокола).
- Новый `coin_state`: принимается **только от хоста живой комнаты**, только
  для гостей комнаты (хосту не эхо). Сервер не хранит монеты — он релей.
- Санитайз: `id > 0`, конечные `x/z`, кламп арены `[-52..52] / [-37..37]`,
  `value` 1..5, максимум 64 монеты и 16 событий подбора за пакет.
- Гость не может прислать `coin_state` — пакет игнорируется (тест
  `TestOnlyHostCanSendCoinState`).
- Пустой снапшот всё равно релеится и очищает монеты у гостей
  (`TestEmptyCoinStateClearsGuests`).

### Клиент (`scripts/network_manager.gd`)

- `coin_sync` из `welcome`, сигнал `coin_state_received(coins, picks, source_id)`,
  отправка `send_coin_state(coins, picks)`.
- Пустые `coins`/`picks` в JSON (сервер их опускает) трактуются как пустой
  список — иначе последняя монета навсегда осталась бы на экране гостя.

### Игра (`scripts/game.gd`)

- Хост: у каждой монеты стабильный `coin_id`; раз в 0.2 с уходит полный
  список (id, x, z, value) + события подбора за последние 2 с. Частота 5 Гц,
  ~30 монет ≈ 1–1.5 КБ на пакет.
- Хост тянет монеты не только к своим героям и ботам, но и к
  `remote_players` (реальные позиции гостей). Подбор гостя фиксирует хост:
  монета удаляется из единственного списка, в `picks` попадает
  `{id, by=peer_id гостя, value}`.
- Гость: `_update_gold_fountain` не спавнит, а интерполирует позиции из
  снапшотов. По событию `by == local_peer_id` гость один раз начисляет
  золото, играет звук, увеличивает `match_coins_collected` и отправляет
  прежний `coin_pickup` (серверный леджер и его rate-limit не менялись).
- Дедуп подборов по `(source_host, by, pick_id)`; при смене хоста новый хост
  продолжает id после максимального уже показанного, бывший хост сбрасывает
  локальный список и ждёт снапшот нового.
- Оффлайн/обучение: `_uses_remote_coins()` требует `network_play` и
  `NetworkManager.coin_sync`, поэтому локальный путь не тронут.

## Доказательства после

Прогон `powershell -File tools/run_coin_repl.ps1 -Seconds 20 -GuestCollectAt 8 -Tag final -Verify`:

| клиент | picked (свой игрок) | получено pick-событий | монет в конце | checksum |
|---|---:|---:|---:|---:|
| host | 14 (всего подборов **17**) | — | 2 | 970.28 |
| guestA (стоит) | 0 | **17** | 2 | 970.28 |
| guestB (ходит в кольцо) | **3** | **17** | 2 | 970.28 |

`COIN_REPL_VERIFY host_pickups=17 guestA_rx=17 guestB_rx=17 guestB_collected=3
guestA_collected=0` — расхождение **0**. Checksum совпал у всех трёх; в
середине боя на `t=5066 ms` у всех `n=1, cs=543.45`, т.е. гости видели ту же
монету в той же точке.

Логи (в `docs/qa-coins/`):

```
final_host.log:33   COIN_REPL live role=host peer=1 host=true coin_sync=true players=6
final_host.log:39   [COIN] spawn id=1 x=39.61 z=5.11 count=1 value=1
final_host.log:45   [COIN] pickup id=2 by=1 value=1 total=1
final_guestA.log:36 COIN_REPL live role=guestA peer=2 host=false coin_sync=true players=6
final_guestA.log:46 [COIN] view spawn id=2 x=41.99 z=-2.99
final_guestA.log:47 [COIN] view remove id=2
final_guestB.log:69 [COIN] pickup id=6 by=3 value=1 credited=1 total=6
final_guestB.log:85 [COIN] pickup id=12 by=3 value=1 credited=1 total=12
```

Гость B реально подобрал 3 монеты, и это видно и в его `picked=3`, и в общем
счётчике хоста (17). Гость A не ходил к фонтану и не получил ни одной
монеты — локального спавна у него больше нет.

Сеть: хост 34–37 сообщений/с (из них 5/с — `coin_state`), гости 10–12/с,
`Buffer payload full` — **0**, `SCRIPT ERROR` — **0**.

## Миграция хоста и реконнект (03.12, локально :8096)

Владелец тестировал игру тремя профилями, поэтому прогоны шли только после
маркера `C:\myGames3D\_audit_tmp\run_coin_migrate.ok` и только на **:8096**
(`Battle3v3Probe` занимает :8095, его не трогали). Сервер — локальный
`go run .`, `DATABASE_URL=""`, grace 4 с; клиенты — `--fixed-fps 60`.

Новые режимы пробы:

```powershell
powershell -File tools/run_coin_repl.ps1 -Mode migrate   -Seconds 24 -DropAt 8 -Port 8096 -GraceSeconds 4 -Tag mig3
powershell -File tools/run_coin_repl.ps1 -Mode reconnect -Seconds 24 -DropAt 8 -Port 8096 -GraceSeconds 4 -Tag rec3
```

Хост на live+8 с паркуется на базе, закрывает сокет и (в `migrate`) выходит.
Сервер двигает роль сразу при закрытии сокета; grace 4 с держит слот для
`reconnect`. Сравнение списков — на фиксированном `compare` (23 с): движение
остановлено, авторитет присылает последний `coin_state` и замораживается,
чтобы выход клиентов не менял список.

Дополнительно исправлено в `game.gd` (без этого реконнект ломался):
- на `match_resumed` `network_host` берётся из нового `host_id`; вернувшийся
  хост вызывает `_handle_coin_host_change(false)`, выбрасывает локальный
  список и принимает снапшоты нового хоста (иначе оставался второй список);
- пока `match_resume_pending`, монеты и начисления заморожены — за время
  обрыва нельзя подобрать монету и получить золото дважды.

### `-Mode migrate` — PASS

Хост вышел на `t=8015 ms`: в списке было `n=4, cs=2055.47, ids=5,6,7,8`,
`gold=4`, подборов 4. Новый хост — **guestB** (`host_changed` 8114 ms):
принял `n=4, ids=5,6,7,8`, `next_id=9` при `max_adopted=8` (id продолжились).
После миграции оба оставшихся клиента показывают один список:

| клиент | n | checksum | ids | picks после миграции | dup | gold |
|---|---:|---:|---|---:|---:|---:|
| guestA | 2 | 1064.23 | 21,22 | 16 | 0 | 0 |
| guestB (новый хост) | 2 | 1064.23 | 21,22 | 16 | 0 | 16 |

Вывод раннера:

```
COIN_MIGRATE_RESULT mode=migrate PASS new_host=guestB host(n=4,cs=2055.47,picks=4,dup=0,gold=4,host=False,resumed=False,left=True,adopted=0,next_id=0) guestA(n=2,cs=1064.23,picks=16,dup=0,gold=0,host=False,resumed=False,left=False,adopted=0,next_id=0) guestB(n=2,cs=1064.23,picks=16,dup=0,gold=16,host=True,resumed=False,left=False,adopted=4,next_id=9) reasons=
```

Лог принятия: `mig3_guestB.log:75 [COIN-MIGRATE] adopted host t=8120ms
n=4 cs=2055.47 ids=5,6,7,8 next_id=9 max_adopted=8`. Дубли: у всех
`dup_sample_count=0`, `net_dup_snapshots=0`; guestA получал `coin_state` от
источников `1,3`, т.е. от старого и нового хоста.

### `-Mode reconnect` — PASS

Старый хост закрыл сокет на `t=8015 ms` (`n=3`, `cs=1371.09`, ids 6,7,8,
`gold=5`), вернулся по resume на `t=9427 ms` уже гостем
(`host_now=false`, view=0, remote_nodes=0 — локальный список сброшен) и к
`compare` (23.0 с) показывал тот же список, что остальные:

| клиент | n | checksum | ids | picks после | dup | gold | host сейчас |
|---|---:|---:|---|---:|---:|---:|---|
| host (вернулся) | 1 | 511.64 | 22 | 16 | 0 | 5 | false |
| guestA | 1 | 511.64 | 22 | 16 | 0 | 0 | false |
| guestB (новый хост) | 1 | 511.64 | 22 | 16 | 0 | 16 | true |

Золото старого хоста: `gold_at_drop=5`, `gold_at_resume=5`,
`compare_gold=5`, `credit_after_resume_value=0` — **не задвоилось**.
`compare_remote_nodes=1` при `compare_n=1`: второго (локального) списка нет.

Вывод раннера:

```
COIN_MIGRATE_RESULT mode=reconnect PASS new_host=guestB host(n=1,cs=511.64,picks=16,dup=0,gold=5,host=False,resumed=True,left=False,adopted=0,next_id=0) guestA(n=1,cs=511.64,picks=16,dup=0,gold=0,host=False,resumed=False,left=False,adopted=0,next_id=0) guestB(n=1,cs=511.64,picks=16,dup=0,gold=16,host=True,resumed=False,left=False,adopted=3,next_id=9) reasons=
```

Ключевые строки лога:

```
rec3_host.log:62  [COIN-MIGRATE] drop mode=reconnect role=host t=8015ms peer=1 n=3 cs=1371.09 ids=6,7,8 gold=5
rec3_host.log:78  [NET] resumed room=7185144493614297 peer=4 via=match_start
rec3_host.log:82  [COIN-MIGRATE] resumed state t=9427ms host_now=false view=0 remote_nodes=0
rec3_host.log:157 [COIN-MIGRATE] compare t=23009ms role=host n=1 cs=511.64 ids=22 dup=0 picks_after=16 gold=5 host_now=false remote_nodes=1
rec3_guestB.log:75 [COIN-MIGRATE] adopted host t=8104ms n=3 cs=1371.09 ids=6,7,8 next_id=9 max_adopted=8
```

Оба прогона — **PASS**, `COIN_REPL_SUMMARY mode=... failures=0`.
`SCRIPT ERROR` в логах нет; сервер и прод не трогались, маркер не удалялся.

## Гейты

- `go build ./...` — 0.
- `go vet ./...` — 0.
- `go test -count=1 ./...` — 0 (`ok three-skies-server 34.8s`).
- `godot_console --path . --headless --quit` — 0.
- `godot_console --path . --headless --fixed-fps 60 tools/CoinReplProbe.tscn -- --mode=reconnect --role=host --dry` — `COIN_REPL_DRY_OK`, 0.
- `tools/run_coin_repl.ps1` разбирается парсером PowerShell (`PS_PARSE_OK`).
- Глиф-гейт не запускался: UI-строки не менялись.

## Что проверить в игре (1–2 действия)

1. Два клиента в одном матче: хост идёт к фонтану, гость стоит и смотрит.
   Монеты у гостя должны исчезать вместе с подборами ботов/хоста; затем
   гость сам заходит в кольцо — монета исчезает и у него, золото растёт.
2. Запустить обучение (оффлайн) и дойти до задания с монетами у фонтана:
   монеты должны появляться и собираться как раньше.

## Откат

- База до фичи: `e7b4402` (`docs: night brief — test-room status is
  unconfirmed...`). Полный откат: `git reset --hard e7b4402` в ветке
  `feat/coin-replication` (или `git revert` коммита фичи).
- Основная фича: `8bc5202` (`feat(coins): host-authoritative coin replication
  via coin_state relay`).
- Доработка пробы миграции/реконнекта — следующий коммит в этой ветке; его
  хэш указан в финальном сообщении родительской сессии.

## Хвосты / ограничения

- Деплоя не было; PCK не собирался. Для полного эффекта сервер и PCK
  выкатывать вместе (как обычно для протокола 5).
- Новый гость + старый закэшированный хост: через 3 с без `coin_state`
  гость откатывается на локальные монеты; когда/если снапшот придёт —
  переключается на список хоста. Новый сервер + старый клиент: старый клиент
  просто игнорирует `coin_state` и живёт по-старому.
- Смена хоста: новый хост забирает уже показанные монеты (id продолжаются),
  бывший хост очищает список. Монеты, которые старый хост собрал, но гости
  ещё не увидели, не восстанавливаются — это допустимая потеря на миграции.
- Реальное железо (веб/VK/OK) и экспорт PCK не проверялись.
