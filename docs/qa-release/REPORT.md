# Релизный прогон three-skies (release gate)

Инструмент: `tools/run_release_gate.ps1` + расширенный `tools/afk6_probe.gd`.
Только инструменты: `scripts/`, `server/`, `art/`, `ui/` не тронуты, прод не тронут.

## Что делает

1. Поднимает локальный Go-сервер (`go run .` из `server/`, `DATABASE_URL=""`) на
   свободном порту, начиная с `8100` (8100..8109). Grace и host-silence — **код-дефолты
   продакшена** (60 с и 4 с), переменные окружения не подменяются.
2. Запускает 6 headless-клиентов (`--fixed-fps 60`) трёх классов (0/1/2) в обычный
   матч 3×3: `Gate1..Gate6`, команды 0/1/0/1/0/1.
3. Через 60 с `Gate2` жёстко закрывает сокет (игрок вышел).
4. Через 90 с `Gate1` (первый вход = хост) уходит в «фоновую заморозку»: focus hidden
   + `get_tree().paused = true`, сокет жив, пакеты не идут — тот же путь, что в
   `tools/net_left_probe.gd::_freeze_page` / `tools/run_host_freeze.ps1`. Через 15 с
   возвращается (вкладка вернулась), хост-роль к этому моменту уже мигрировала.
5. К 300 с собирает и проверяет:
   - `SCRIPT ERROR`, `Parse Error`, `Buffer payload full` — по всем логам клиентов и сервера;
   - кадры: max / p95 / число кадров ≥100 мс и ≥500 мс на каждого клиента;
   - ботов: двигались ли (метры по наблюдению клиентов), попадания ботов, серверный
     heartbeat `[WS] bots tick ... moved=N`;
   - осколок: каждый `crystal drop` на сервере обязан иметь `reason=death|afk|disconnect`,
     плюс клиентский счётчик смены носителя без смерти;
   - identity: в ростере каждого клиента все запущенные игроки с правильными ником,
     классом и id, ростера всех клиентов совпадают, тела совпадают с ростером;
   - заморозка: 0 кадров за время фриза, миграция хоста, если хост был заморожен.
6. Пишет `docs/qa-release/<timestamp>/` (`gate.json`, `SUMMARY.md`, `run.log`,
   `server.*.log`, `<client>.log/.err.log/.json`) и печатает
   `RELEASE_GATE=PASS|FAIL` + список причин. Код выхода 0/1.

## Запуск

```powershell
# эталонный прогон, 5 минут
powershell -File tools/run_release_gate.ps1

# короткий смоук (так проверялся сам скрипт)
powershell -File tools/run_release_gate.ps1 -Seconds 60 -Clients 3 -LeaveAt 30 -FreezeAt 0
powershell -File tools/run_release_gate.ps1 -Seconds 60 -Clients 3 -LeaveAt 0 -FreezeAt 20 -FreezeFor 10
```

Параметры: `-Seconds` (live), `-Clients 2..6`, `-LeaveAt`, `-FreezeAt`, `-FreezeFor`,
`-Port`, `-MaxP95Ms 100`, `-MaxFrameMs 500`, `-Tag`, `-NoServer`.
`-LeaveAt 0` / `-FreezeAt 0` выключают событие. `-FreezeFor 0` оставляет клиента
замороженным до конца (JSON он тогда не пишет — это ожидаемо, гейт это учитывает).

Время полного прогона ≈ 30 с отсчёт + 300 с матч + запас, около 6–7 минут.

## Критерии PASS

| проверка | порог |
| --- | --- |
| `SCRIPT ERROR` / `Parse Error` / `Buffer payload full` | 0 |
| p95 кадра у каждого клиента | ≤ 100 мс |
| max кадра у каждого клиента | ≤ 500 мс |
| кадров ≥ 500 мс | 0 |
| watchdog hang | только у замороженного клиента и не дольше фриза + 3 с |
| боты | есть, суммарно > 3 м, серверный `moved>0`, попадания есть (иначе WARN) |
| осколок | нет `drop` с неизвестной причиной, нет смены носителя без смерти |
| identity | все 6 в ростере у всех, класс/ник/id совпадают, без `MISMATCH` |
| выход игрока | сервер увидел `[WS] disconnected player=<id> grace=…` |
| заморозка | 0 кадров за фриз; если хост — сервер сменил хост-роль |

WARN (не валит гейт): нет событий осколка в коротком окне, боты двигались но не
били, слот вышедшего не успел истечь, эффективный fps ниже 55, «фантомные» боты в
серверном heartbeat.

## Технические решения (и почему)

- **Переиспользован `Afk6Probe`.** Он уже даёт 6 реальных клиентов на настоящем
  `Main.tscn`, кадры, движение ботов, таймлайн осколка, identity и JSON. Новый
  протокол не вводился: добавлены только необязательные флаги.
- **`--ready`.** В продакшене `client_ready` отправляет экран загрузки. Без него
  сервер через 10 с отдаёт слот боту и держит игрока в `room.late`, то есть прогон
  получался «игрок-призрак вместо обычного матча». Флаг отправляет тот же пакет
  сразу после установки `Main.tscn`, как это делает `loading_screen.gd`.
- **`--pace=60`.** Godot `--fixed-fps` отключает синхронизацию с реальным временем:
  замерено 600 fps и 10-секундный таймер фриза истекал за 1 с. Теперь шаг остаётся
  1/60, а wall-clock держит пейсер (сон по 1 мс + busy-wait последней миллисекунды;
  `Engine.max_fps` в режиме `--fixed-fps` игнорируется, а `OS.delay_usec` на Windows
  пересыпает на тик и раньше давал ровно 30 fps). Итог — 60 кадров в секунду,
  3600 кадров за 60 с, game time = wall time.
- **Заморозка.** Проба ставит себе `PROCESS_MODE_ALWAYS` (иначе движок крутится на
  полной скорости и таймер фриза врёт), а `Main` — `PROCESS_MODE_PAUSABLE`, чтобы
  матч действительно вставал. `frames during=0` в SUMMARY — доказательство.
- **Порт.** 8100..8109, первый свободный; чужие процессы не убиваются. Сервер,
  поднятый прогоном, гасится в `finally` по PID слушателя.

## Проверка на текущей сборке (смоуки, 3 клиента, 60 с)

Оба прогона лежат в `docs/qa-release/`, полный 5-минутный прогон не запускался.

### `smoke-3x60` — PASS

```
Gate1 class=0 host=True  frames=3600 fps=60,0 max=17,9 p95=17,5 slow100=0 slow500=0
Gate2 class=1 dropped    frames=3601 fps=59,9 max=20,7 p95=17,4 slow100=0 slow500=0
Gate3 class=2            frames=3601 fps=59,9 max=20,5 p95=17,4 slow100=0 slow500=0
server: bots=3 ticks_with_bots=13 ticks_moved=12 host_moves=0
RELEASE_GATE=PASS
```

Выход `Gate2` сервер увидел (`disconnected player=302 grace=60s`), 3 бота стартового
заполнения двигались (151–172 м за 60 с) и наносили урон, identity и ростер сошлись.
Осколок за 60 с никто не поднял — ожидаемый WARN, инвариант проверять было не на чем.

### `smoke-freeze` — FAIL, и это настоящая находка

```
Gate1 class=0 host=True frozen=True frames=3000 fps=59,9 max=17,9 p95=17,4
server: host_moves=1
FAIL: Gate1: SCRIPT ERROR x1767
freeze on Gate1: host=True, 9998 ms, frames during=0
```

Хост-роль мигрировала (сервер: `[WS] host … silent for 4s: host role moved`), клиент
вернулся гостем — и после смены роли начал сыпать ошибкой каждый кадр. В логе клиента
видно и сам момент: `[MIGRATE] probe role=Gate1 host_changed new_host=3 local_host=false at=24012ms`
и `[MIGRATE] demoted, local bots dropped=3` (пакет дошёл, пока дерево было на паузе:
`NetworkManager` — `PROCESS_MODE_ALWAYS`, как сетевой процесс браузера в скрытой
вкладке), а ошибки пошли после возврата в 30 с.

```
SCRIPT ERROR: Invalid access to property or key 'team' on a base object of type 'previously freed'.
   at: enemies_of (res://scripts/game.gd:5165)
   [1] _attack_target (res://scripts/hero.gd:2978)
   [2] _try_auto_attack (res://scripts/hero.gd:2904)
```

Причина: `game.gd::_drop_local_bots_for_demotion()` (около строки 6633) делает
`bot.queue_free()`, но не убирает бота из `game.heroes`; `enemies_of()` (5162)
перебирает `heroes` без `is_instance_valid` — в отличие от соседней
`heroes_in_radius()` (5155), где проверка есть. Ошибка не связана с самим фризом:
её вызовет любая потеря хост-роли (вернувшаяся фоновая вкладка, миграция хоста).

Игру не правил (задача — только инструменты). Минимальная правка для владельцев кода:

```gdscript
# _drop_local_bots_for_demotion()
if bot != null and is_instance_valid(bot):
    heroes.erase(bot)
    bot.queue_free()
```

или защита в `enemies_of()`: `if h == null or not is_instance_valid(h) or h.team == team or h.dead: continue`.

Пока это не исправлено, полный 5-минутный прогон с заморозкой хоста обязан давать
`RELEASE_GATE=FAIL` — гейт для этого и нужен.

## Ограничения

- Проверка скрипта выполнялась в основном рабочем дереве (`C:\myGames3D\three-skies`):
  worktree `..\three-skies-wt-releasegate` содержит только отслеживаемые git файлы, а
  часть бинарных ассетов (например `assets/fonts/Philosopher-Regular.ttf`) в репозиторий
  не закоммичена, поэтому оттуда игра не запускается (`no_main_scene`). Коммит
  `feat/release-gate` содержит инструмент и отчёты; прогон делать в основном дереве.
- 6 клиентов на одной машине: max/p95 кадров — относительные, не эталон телефона.
  Для веба/VK есть отдельные прогоны; этот гейт про сервер + сетевой слой + клиентскую
  устойчивость к выходу игрока и фоновой вкладке.
- Гейт не проверяет звук, экономику, магазин, VK-мост и вёрстку.
- Матч может закончиться раньше `-Seconds` (3 осколка) — это не ошибка: клиент
  пишет JSON с `reason=match_finished`, гейт считает метрики по факту.
- `--freeze-for 0` (заморозка до конца) — клиент не успевает записать JSON; гейт
  исключает его из метрик кадров, но проверяет логи на ошибки.

## Состав каталога прогона

```
docs/qa-release/<tag>/
  SUMMARY.md          человекочитаемый итог + причины
  gate.json           машинный итог (конфиг, клиенты, боты, осколок, сервер)
  run.log             консоль раннера
  server.out.log      stdout сервера
  server.err.log      stderr сервера (боты, осколок, host, disconnect)
  <tag>_GateN.log     лог клиента (кадры, боты, identity, осколок)
  <tag>_GateN.err.log stderr клиента (SCRIPT ERROR и предупреждения)
  <tag>_GateN.json    отчёт клиента (frames, p95, bots, crystal, identity)
```
