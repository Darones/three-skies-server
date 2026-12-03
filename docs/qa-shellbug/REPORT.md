# QA: «Оболочка умирает и снова полная, приходится ломать дважды»

- Дата: 03.12.2026
- Ветка: `fix/shell-reset` (worktree `C:\myGames3D\three-skies-wt-shellbug`)
- Прод не трогали, деплоя не было. Локальный сервер на `:8102`, `DATABASE_URL=""`.
- Изменён один игровой файл: `scripts/game.gd` (`_reset_shell_for_new_host`).

## Коротко

Баг воспроизведён на 3 реальных клиентах (хост + 2 гостя) и объяснён
цепочкой «смена хоста → сервер гасит Оболочку → клиент нового хоста
немедленно спавнит новую полную Оболочку».

- **До фикса:** через 0.1–1.3 с после смерти (или сброса) Оболочки на всех
  клиентах появлялась Оболочка с **полным HP**; её приходилось ломать второй
  раз. В сценарии «убили и хост вышел» было **две** Оболочки и **два**
  `shell_destroyed` (t≈3.3 с и t≈13.4 с).
- **После фикса:** новый хост ждёт следующую границу 2/4/6/8; в том же окне
  новая Оболочка не появляется. 3 клиента видят одну смерть и одно событие.
- Триггер в проде не «кто-то вышел», а **любой сбой хоста**: 4-секундный
  watchdog молчащего хоста (шейдерный линк/фоновая вкладка на телефоне) тоже
  убивает Оболочку и сбрасывает `shellSpawnID`. Проверено заморозкой хоста на
  5 с.

## Как воспроизводили

Проба: `tools/shell_reset_probe.gd` + `tools/ShellResetProbe.tscn`; запуск
`tools/run_shell_reset.ps1`. Три клиента (`host`, `guest1`, `guest2`) проходят
настоящий матчмейкинг/ready/begin, загружают `Main.tscn`, и каждый клиент 10
раз в секунду пишет изменения Оболочки (spawn id, alive, HP/max HP, phase), а
также каждое `shell_state` / `shell_damage` / `shell_destroyed` с временем от
начала live.

- Хост телепортирует героя к Оболочке и бьёт интентом 800 (реальный
  `shell_attack` через сервер, не локальный урон).
- `--warp` двигает **локальные** часы клиентов на границу 2:00, чтобы не ждать
  2 реальные минуты; HP, spawn id и смерть всё равно считает сервер.
  Отдельный прогон `after_natural` сделан **без** warp: Оболочка заспавнилась
  сама на 2:00 (`t=114.8 с` от live).
- `--leave-after-death` / `--leave-after-attack` — хост выходит.
- `--freeze-after-attack` + `--freeze-for` — хост замирает (пауза дерева и
  пакетов, сокет жив), как фоновая вкладка/шейдерный линк. Сервер запускался с
  `THREE_SKIES_WS_HOST_SILENCE_SECONDS=2`, чтобы watchdog сработал за 2 с
  (в проде 4 с; механизм тот же).

Логи и JSON: `docs/qa-shellbug/`.

## Что видно в логах (до фикса)

### 1. Контроль: просто убили Оболочку, хост не менялся — бага нет

`before3_*.log` (старый код): спавн 1, боты снесли её один раз.

```
host:   destroyed_event t=3102ms source=-3 spawn=1 n=1
host:   death t=3167ms spawn=1 hp=0/0
guest1: destroyed_event t=3102ms n=1, death t=3104ms
guest2: destroyed_event t=3035ms n=1, death t=3038ms
→ SHELL_RESET_RESULT=PASS у всех трёх: deaths=1 events=1 resurrect_full=0
```

Значит сам по себе кил (и сетевой HP) работают; нужен именно сброс хоста.

### 2. Убили, через 1 с хост вышел — новая полная Оболочка через 1.2–1.3 с

`hostleave3_*.log`, старый код:

```
host:   state t=100ms  spawn=1 alive=true  hp=1000/1000
host:   state t=2067ms spawn=1 alive=true  hp=200/1000   (удар игрока 800)
host:   destroyed_event t=3268ms source=1 spawn=1 n=1
host:   death t=3301ms spawn=1 hp=0/0
host:   host leaves 1.0s after the death
guest2: death t=3237ms spawn=1
guest2: RESURRECT t=4478ms spawn=2 alive=true hp=1080/1080 full=true   (новый хост)
guest1: RESURRECT t=4633ms spawn=2 alive=true hp=1000/1000 full=true
guest1: destroyed_event t=13467ms source=-5 spawn=2 n=2
guest2: destroyed_event t=13402ms source=-5 spawn=2 n=2
→ FAIL: 2 спавна, 2 shell_destroyed на одном и том же месте
```

### 3. Оболочка жива и повреждена, хост вышел — HP снова полный за 0.13 с

`hostreset1_*.log`, старый код (удар 800, хост уходит через 0.5 с):

```
guest1: state t=2468ms spawn=1 alive=true hp=16/1000
guest1: [NET] host changed -> 3 local_host=false
guest1: state t=2700ms spawn=1 alive=false hp=0/1000 phase=active   (сервер погасил)
guest1: state t=2833ms spawn=2 alive=true hp=1000/1000 full=true    (+131 мс!)
guest2: REFILL t=2709ms spawn=2 hp=1080/1080 (новый хост)
```

То есть «смерть» здесь — это серверный сброс при смене хоста; игрок видит
исчезновение и через 0.1 с **полную** Оболочку.

### 4. Никто не выходил: хост завис на 5 с — то же самое

`before_freeze_*.log`, старый код, watchdog 2 с:

```
host:   attack n=1 spawn=1
host:   freeze begin t=2599ms for=5.0s
guest1: [NET] host changed -> 2 local_host=true      (watchdog забрал роль)
guest1: REFILL  t=4710ms spawn=2 hp=1080/1080        (новый хост)
guest1: state   t=4801ms spawn=2 hp=1000/1000
guest2: state t=4533ms spawn=1 alive=false hp=0/1000 (сервер погасил старую)
guest2: RESURRECT t=4634ms spawn=2 hp=1000/1000 full=true
host:   freeze end t=7598ms host=true  →  [NET] host changed -> 2 local_host=false
host:   REFILL t=7709ms spawn=2 hp=1000/1000
→ FAIL у всех трёх
```

Это и есть продовый сценарий: телефон/вкладка хоста на 4+ секунды перестала
слать пакеты — Оболочка «умерла и снова полная».

## Причина (по коду и по логам)

1. Сервер при **любой** смене хоста (`server/ws.go`, `hostPacketsLocked`,
   строки 1102–1117) сбрасывает `room.shellSpawnID = 0`; если Оболочка жива —
   помечает её `Alive=false, HP=0, shellDiedAt=now` и рассылает
   `shell_state` (мёртвая). Это вызывается и при выходе игрока, и из
   `migrateSilentHostLocked` (watchdog молчащего хоста 4 с).
2. Клиент нового хоста (`scripts/game.gd`, `_reset_shell_for_new_host`) внутри
   открытого 45-секундного окна ставил
   `shell_last_boundary = boundary_index - 1`. Из-за этого условие
   «сцена загрузилась после границы» в `_update_match` (строки 4275–4279)
   становилось истинным на следующем кадре, и вызывался `_spawn_shell()`.
3. Сервер (`relayShellState`, строки 3730–3749) видел `alive=true` с новым
   `spawn_id` (`> 0` после сброса) и делал `room.shell.HP = 1000`,
   `MaxHP = 1000` — Оболочка снова полная. Новый id гарантированно проходил
   проверку «не старый пакет».
4. Итог: либо убитая Оболочка воскресала (второй кил, второе событие), либо
   повреждённая живая Оболочка «лечилась» до 1000 HP за 0.1–1.3 с.

Комментарий функции и память проекта (`AGENTS.md`, разделы про Оболочку)
говорят обратное: «новый хост ждёт ближайшую границу 2/4/6/8». Строка с `- 1`
появилась 22.11 вместе с фиксом расписания (`dc0beb1`) и не учитывала, что в
окне Оболочку уже убили/повредили.

## Фикс

`scripts/game.gd`, `_reset_shell_for_new_host`: новый хост всегда ждёт
следующую границу, а не досоздаёт Оболочку внутри текущего окна.

```diff
-		var since_boundary := elapsed - float(boundary_index) * float(SHELL_SPAWN_INTERVAL)
-		shell_last_boundary = boundary_index - 1 if boundary_index > 0 and since_boundary < SHELL_WINDOW else boundary_index
+		shell_last_boundary = boundary_index
```

Sudden death не тронут: там по-прежнему спавнится решающая Оболочка
(`sudden_death_shell_spawned`). Урон, HP, тайминги 2/4/6/8, сервер и боты не
менялись.

## После фикса

### Заморозка хоста (тот же продовый сценарий)

`after_freeze_*.log`:

```
host:   freeze begin t=2566ms for=5.0s
host:   freeze end  t=7564ms host=true → host changed -> 2 local_host=false
guest1: [NET] host changed -> 2 local_host=true
guest1: state t=4844ms spawn=1 alive=false hp=0/0 phase=idle
guest2: state t=4766ms spawn=1 alive=false hp=0/1000 phase=active
→ SHELL_RESET_RESULT=PASS role=guest1 deaths=1 events=0 resurrect_full=0 respawn=0 refills=0
→ SHELL_RESET_RESULT=PASS role=guest2 deaths=1 events=0 resurrect_full=0 respawn=0 refills=0
→ SHELL_RESET_RESULT=PASS role=host   deaths=1 events=0 resurrect_full=0 respawn=0 refills=0
```

Новой полной Оболочки в окне нет (спавна 2 не было), у всех троих — одна и та
же смерть/сброс.

### Убили, хост вышел

`after_hostleave_*.log`:

```
host:   destroyed_event t=3269ms source=1 spawn=1 n=1 → death t=3270ms
host:   host leaves 1.0s after the death
guest1: destroyed_event t=3202ms n=1 → death t=3234ms
guest2: destroyed_event t=3102ms n=1 → death t=3104ms
→ PASS у всех трёх: deaths=1 events=1 resurrect_full=0 respawn=0 refills=0
```

Одна смерть, одно событие, второго полного спавна нет. Разброс момента смерти
между клиентами ≤ 0.17 с (пакеты/кадры), все видят одно и то же.

### Живая повреждённая Оболочка + выход хоста

`after_hostreset_*.log`: HP дошёл до 16/1000, хост вышел, сервер погасил
Оболочку (`alive=false`), **нового спавна нет**:

```
guest1: death t=2700ms spawn=1 hp=0/1000
guest2: death t=2676ms spawn=1 hp=0/0
→ PASS у всех: refills=0 resurrect_full=0 respawn=0
```

### Настоящее расписание 2:00 без warp

`after_natural_*.log` (165 с, часы не подменялись):

```
host:   state t=114831ms spawn=1 alive=true hp=1080/1080   (2:00 от match_begin)
host:   destroyed_event t=142967ms spawn=1 n=1 → death t=142969ms
guest1: destroyed_event t=142900ms n=1 → death t=142902ms
guest2: destroyed_event t=142833ms n=1 → death t=142865ms
→ PASS у всех трёх: deaths=1 events=1 resurrect_full=0 respawn=0 refills=0
```

Оболочку добили боты (source −3) через 28 с после спавна — успели в 45-секундное
окно; повторного спавна в наблюдаемые 20 с нет.

## Гейты

| Проверка | Результат |
| --- | --- |
| `HpDesyncProbe` (`--headless --fixed-fps 60`) | `HP_DESYNC_CHECKS=93 FAILURES=0`, exit 0 |
| `NetDesyncProbe` (то же) | `NET_DESYNC_CHECKS=47 FAILURES=0`, exit 0 |
| `ShellHostChangeProbe.tscn` (новый, офлайн) | `SHELL_HOST_CHANGE_CHECKS=5 FAILURES=0`, exit 0 |
| `godot_console --headless --path . --quit` | exit 0, 0 `SCRIPT ERROR` / `Parse Error` |
| `go build ./...` / `go test ./...` (server) | 0 / `ok three-skies-server 37.276s` |

`ShellHostChangeProbe` проверяет инвариант без сети: после сброса хоста в окне
2:00–2:45 спавнов 0; на границе 4:00 ровно один спавн с бо́льшим id; повторного
спавна на следующем кадре нет; в sudden death решающая Оболочка по-прежнему
спавнится.

## Честные остатки и риски

1. **Живая повреждённая Оболочка при смене хоста всё ещё пропадает.** Сервер
   по-прежнему гасит её (`hostPacketsLocked`), а новый хост теперь ждёт
   следующую границу (до ~120 с). До фикса она вместо этого становилась полной
   (это и был баг). Чтобы сохранять HP между хостами, нужен отдельный
   дизайн «новый хост принимает живую Оболочку» (не сбрасывать `Alive/HP/id` и
   включить физику на клиенте) — это шире и в этот минимальный фикс не входит.
2. **Серверный сброс при смене хоста не менялся** — это осознанное решение
   22.11 (гостевая копия не умеет бить, сброс заставляет новый хост спавнить
   заново). Менять его без отдельного прогона миграции нельзя: это тот самый
   класс, где раньше получали «Оболочка не появляется».
3. **Два осколка с одной Оболочки не проверялись как отдельный сценарий.**
   В прогонах второй `shell_destroyed` был, но выдача второго осколка на
   сервере ограничена проверкой «нет активного осколка»
   (`TestNewShellSpawnsWhileShardActive`); дубликат Оболочки — подтверждённый
   дефект, дубликат осколка — нет (не выдумывать).
4. `--warp` — приём только для теста: он двигает локальные часы клиентов,
   сетевые HP/спавн/смерть считает сервер. Настоящее расписание проверено
   отдельным прогоном `after_natural`.
5. Заморозка хоста гонялась с `THREE_SKIES_WS_HOST_SILENCE_SECONDS=2` (в проде
   4 с) — короче только окно срабатывания watchdog, цепочка кода та же.
6. **Полный матч до победы в этих прогонах не играли** (короткие окна
   20–25 с). Проверено, что смерть Оболочки одна и второго спавна нет;
   `match_finished` завершает сервер, его код не менялся. Если нужен прогон
   «3 осколка → победа один раз», это отдельный длинный сценарий.

## Как повторить

```powershell
cd C:\myGames3D\three-skies-wt-shellbug
# просто убили Оболочку (3 клиента, без выхода хоста)
powershell -ExecutionPolicy Bypass -File tools/run_shell_reset.ps1 -Tag check -Seconds 40 -WatchAfter 20
# хост завис на 5 с (продовый сценарий), watchdog 2 с
powershell -ExecutionPolicy Bypass -File tools/run_shell_reset.ps1 -Tag freeze -Seconds 40 -WatchAfter 20 `
  -FreezeAfterAttack 0.5 -FreezeFor 5 -HostSilence 2
# хост вышел после смерти
powershell -ExecutionPolicy Bypass -File tools/run_shell_reset.ps1 -Tag leave -Seconds 50 -WatchAfter 25 -LeaveAfterDeath 1.0
# офлайн-инвариант расписания
godot_console --headless --path . tools/ShellHostChangeProbe.tscn
```

Ожидаемо: `SHELL_RESET_RESULT=PASS` у всех трёх ролей, `deaths=1 events=1
resurrect_full=0 respawn=0 refills=0`; `SHELL_HOST_CHANGE_CHECKS=5 FAILURES=0`.
