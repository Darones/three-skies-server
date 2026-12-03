# QA: репликация боевых звуков (03.12.2026)

Ветка: `feat/sound-replication` (worktree `C:\myGames3D\three-skies-wt-sound`).
Коммит: `09ed4bd`.

Скоуп: только звук. Баланс, боты, identity, античит, оплата, схема БД и серверный
код не менялись. Новых аудиофайлов нет: используются уже существующие ассеты
классов и пул `game.play_sfx`.

## 1. Было (лог/цифры до правки)

Локальный Go-сервер `PORT=8096`, `DATABASE_URL=""`, три реальных клиента
(`godot_console --fixed-fps 60`, `tools/NetSfxProbe.tscn`), 24 с живого боя,
лог `[SFX-QA]` на каждый реально слышимый боевой звук.

```
SFX_TAG=before mode=before seconds=24
SOUND hit: host=no(0) guest1=no(0) guest2=no(0) delta=0
SOUND death: host=yes(2) guest1=no(0) guest2=yes(1) delta=2
SOUND shell_bolt: host=yes(3) guest1=no(0) guest2=no(0) delta=3
SOUND shell_hit: host=no(0) guest1=no(0) guest2=no(0) delta=0
SOUND swing: host=yes(17) guest1=yes(2) guest2=yes(9) delta=15
```

Полные логи: `docs/qa-sound/before_*.log`, сводка `before_summary.txt`.

Причины (по коду):

- `HeroUnit.take_damage` в сетевом режиме уходит в `send_attack_intent` и
  возвращается **до** `_play_class_hit_sfx`; серверный `damage` применяется через
  `apply_network_damage`, который звук удара не играет. Итог: звук попадания в
  сети не слышал **никто** (0/0/0), хотя VFX попадания уже replicated.
- `_on_remote_attack_received` / `_on_remote_damage_received` только проигрывают
  анимацию `RemotePlayer.play_attack`; у марионетки нет боевого аудио. Гость
  слышал лишь собственные замахи (2/9 против 17 у хоста).
- `RemotePlayer.apply_network_death` не играет звук; `game.on_hero_died` звучит
  только там, где герой реально симулируется. Смерти: хост 2, гости 0/1.
- `_on_shell_damage_received` возвращался, если источник не локальный игрок, и
  звук не играл вообще; в сети `SkyShell.take_damage` тоже возвращается после
  intent. `shell_hit` отсутствовал у всех.
- `_on_match_event_received("shell_bolt")` у гостя делал VFX и тряску, но не
  `play_sfx("thunder")`; молния Оболочки была слышна только хосту (3/0/0).

## 2. Сделано

Переиспользованы уже существующие сетевые сообщения, второй канал не заводился:

| Звук | Источник события | Кто играет |
| --- | --- | --- |
| удар по герою | `damage` (source/target/skill/amount) | все клиенты, `_net_hit_sfx` |
| замах удалённого героя/бота | `attack` + `bot_states`/`damage` | все, кроме владельца (у него локальный `HeroUnit`) |
| выстрел/молния Оболочки | `match_event: shell_bolt` | гость; хост играет свой |
| попадание по Оболочке | `shell_damage` | все клиенты |
| смерть удалённого героя/бота | `death` / `alive=false` | все, кроме уже умершего тела |

Реализация:

- `scripts/game.gd`
  - `play_net_sfx()` — единая точка: существующий пул `play_sfx` + gated-лог
    `[SFX-QA]` (только с `--sfx-net-log`).
  - `_net_hit_sfx()` в `_on_remote_damage_received`: классный звук попадания
    (`warrior_hit` / `mage_hit` / `fairy_hit`) на каждое серверное попадание;
    дедуп 120 мс по `source|target|amount|skill`.
  - `_on_shell_damage_received`: `shell_hit` для всех, номер урона остаётся
    только источнику.
  - `_on_match_event_received("shell_bolt")`: `thunder` у гостя (у хоста уже был).
  - `SFX_PATHS`: 6 существующих файлов классов добавлены в пул (`attack_*`,
    `impact_*`). Новых ассетов/файлов нет, громкости совпадают с локальными.
- `scripts/remote_player.gd`
  - `play_attack()` → `_play_remote_attack_sfx()`: замах класса для удалённого
    героя/бота. Пакет `attack` и эхо `damage` не дублируются (порог 220 мс;
    после пакета замаха эхо не звучит 900 мс — важно для дальнего боя).
  - `apply_network_death()`: `death_soft_thud` ровно один раз на смерть.
- `scripts/hero.gd`, `scripts/shell.gd` — только gated-лог существующих
  локальных звуков для честного «до/после». На геймплей не влияет.

Оффлайн/обучение: все новые вызовы находятся в сетевых обработчиках
(`network_play`), локальные пути не менялись.

## 3. После (доказательства)

Тот же стенд, 3 клиента × 24 с (`--fixed-fps 60`, порт 8096, пустая БД):

```
SFX_TAG=after mode=after seconds=24
SOUND hit: host=yes(36) guest1=yes(36) guest2=yes(36) delta=0
SOUND latency hit: guest1_max_ms=31 guest2_max_ms=24
SOUND death: host=yes(3) guest1=yes(3) guest2=yes(3) delta=0
SOUND latency death: guest1_max_ms=1 guest2_max_ms=21
SOUND shell_bolt: host=yes(1) guest1=yes(1) guest2=yes(1) delta=0
SOUND latency shell_bolt: guest1_max_ms=31 guest2_max_ms=21
SOUND shell_hit: host=yes(5) guest1=yes(5) guest2=yes(5) delta=0
SOUND latency shell_hit: guest1_max_ms=28 guest2_max_ms=21
SOUND swing: host=yes(33) guest1=yes(31) guest2=yes(28) delta=5
SOUND cast: host=no(0) guest1=no(0) guest2=no(0) delta=0
SOUND_SUMMARY failures=0
```

- Каждое обязательное событие: «звук X: хост=да гость=да», число событий
  совпадает (delta=0; допустим 0–1 на границах).
- Задержка (сравнение `wall`-метки одного и того же серверного события на
  клиентах, один системный час): максимум **31 мс** при бюджете 150 мс.
- Замах: хост 33, гости 31/28 — расхождение только у промахов дальнего боя
  ботов (на промах нет ни `attack`, ни `damage`); обязательным гейтом не является.
- Повторов у хоста нет: собственный удар звучит один раз, смерть — один раз,
  `shell_bolt` хоста не дублируется его же `match_event`.

Логи/сводка: `docs/qa-sound/after_*.log`, `after_summary.txt`.
Стенд: `tools/NetSfxProbe.tscn`, `tools/net_sfx_probe.gd`,
`tools/run_net_sfx.ps1` (`-Mode before|after`).

Гейты:

- `godot_console --path . --headless --quit` → **0**.
- `cd server && go build ./...` → **0**.
- `go vet ./...` → **0**.
- `go test -count=1 ./...` → **0** (`ok three-skies-server 34.824s`).
- `git diff --check` → **0**.

## 4. Что проверить в игре (1–2 действия)

1. Два клиента онлайн, один бьёт врага/бота: удар слышен **обоим**, у хоста без
   двойного звука. Умереть/убить бота: один «тук» смерти на обоих.
2. Дождаться Оболочки (2-я минута) и её молнии: `thunder` у обоих; ударить
   Оболочку — `shell_hit` у обоих.
3. Оффлайн/обучение — как раньше (локальные звуки не тронуты).

## 5. Ограничения / хвосты

- Звуки **кастов-ульта** удалённых героев в этот минимальный проход не входят:
  реплицированы удар, замах, Оболочка (молния + попадание), смерть.
- Звук воспроизводится через общий 2D-пул с теми же громкостями, что локальные
  пути (как уже сделано для смерти/Оболочки); позиционного затухания не
  добавляли, чтобы не менять микс.
- Поздний вход в матч, где тело уже мертво, может один раз проиграть звук
  смерти при создании марионетки (краевой случай, в прогоне не встречался).
- PCK/список ассетов не меняется: 6 добавленных ключей ссылаются на уже
  включённые в экспорт файлы.
