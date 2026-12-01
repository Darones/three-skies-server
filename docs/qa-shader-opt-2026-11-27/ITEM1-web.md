# ITEM 1 — web: storage persist + первый запуск «подготовка графики»

Дата: 27.11.2026. Ветка `mobile-ui`. Скоуп — только веб-часть пункта 1
шейдерной оптимизации (`navigator.storage.persist()` + первый запуск графики).
Геймплей, баланс, платежи, юридика, боты, арена и шейдерные материалы **не
тронуты**. Файлы `scripts/warmup_flow.gd`, `scripts/game.gd`,
`scripts/arena_kit.gd`, `scenes/Main.tscn` правили другие агенты — здесь их
не касались.

## Изменённые файлы

| Файл | Что сделано |
|---|---|
| `tools/vk_perf_web_export_patch.py` | +`patch_storage_persist()` (третий идемпотентный патч), маркер `TS_STORAGE_PERSIST`, вызов в `patch_web_shell()` |
| `scripts/welcome_overlay.gd` | первый запуск графики: title + localStorage-флаг + autowrap |

Полный diff: `git diff -- tools/vk_perf_web_export_patch.py scripts/welcome_overlay.gd`
(103 строки добавлено, 0 удалено).

## Задача A — `navigator.storage.persist()`

### Что делает патч

Перед `<script src="index.js"></script>` вставляется инлайн-скрипт (маркер
`TS_STORAGE_PERSIST`), который до старта движка:

1. вызывает `navigator.storage.persist()` внутри try/catch, rejection промиса
   игнорируется, результат кладётся в `window.__tsPersist`;
2. если доступен `navigator.storage.estimate()`, вызывает его и кладёт
   `window.__tsStorage = { usage, quota }` для диагностики;
3. больше ничего не делает — на загрузке ничего не рисует и не выводит.

Все обращения обёрнуты в `try/catch`, а сам вызов `persist`/`estimate`
дополнительно проверяется через `typeof … === 'function'`, чтобы
`navigator.storage` без нужного API ничего не ломал.

### Порядок в `patch_web_shell()`

```python
def patch_web_shell(out_dir, root):
    patch_dpr_clamp(out_dir, root)
    patch_storage_persist(out_dir, root)   # <- добавлено между DPR и perf
    patch_perf_probe(out_dir, root)
```

Идемпотентность сохраняется: `_insert_before_engine()` возвращает `False`,
если маркер уже есть в HTML, поэтому повторный экспорт не дублирует тег.

### Проверка идемпотентности (без пересборки)

Скопировал `build/web/index.html` во временную папку, импортировал модуль,
вызвал `patch_storage_persist()` дважды:

```
FIRST CALL:
STORAGE_PERSIST patched
SECOND CALL:
MARKER_COUNT=1
MARKER_POS=4634 INDEXJS_POS=5337
BEFORE_INDEXJS=True
HAS_TS_PERSIST=True
HAS_TS_STORAGE=True
HAS_ESTIMATE=True
PASS
```

Итог: ровно один маркер `TS_STORAGE_PERSIST`, скрипт стоит **перед**
`<script src="index.js"></script>` (позиция 4634 < 5337), второй вызов
ничего не печатает и не добавляет.

## Задача B — первый запуск «подготовка графики»

### Ключ localStorage

- `ts_graphics_ready` — строка `"1"`, ставится только после успешного
  прогрева. Читается как `localStorage.getItem('ts_graphics_ready')||''`.
- Диагностика boot-скрипта пишет в `window` (не в localStorage):
  `window.__tsPersist` и `window.__tsStorage`.

### Как решается «первый запуск» vs «повторный»

`_is_first_graphics_run()`:

1. Если тест-хук `first_run_forced >= 0` — возвращает `first_run_forced == 1`
   (нужен, чтобы проверить оба состояния без браузера).
2. На **нативе** (`not OS.has_feature("web")`) — всегда `false` (повторный
   запуск, no-op).
3. На **вебе** — читает флаг через `JavaScriptBridge`:
   `(function(){try{return localStorage.getItem('ts_graphics_ready')||''}catch(e){return ''}})()`.
   Пустая строка → первый запуск (`true`), непустая → повторный (`false`).

В `show_warming()`:

```gdscript
warmup_title.text = FIRST_RUN_WARMUP_TITLE if _is_first_graphics_run() else WARMUP_TITLE
```

- первый запуск: `Первый запуск: подготовка графики`
- повторный: `Прогрев боя…` (как было)

Строка этапа и проценты не меняются, вёрстка прогресс-бара и кнопки «ИГРАТЬ»
не трогалась. Чтобы текст помещался на 844×390 и 390×844, у `warmup_title`
включён `autowrap_mode = TextServer.AUTOWRAP_WORD_SMART`, а в `_layout()` ширина
заголовка ограничена шириной прогресс-бара (`custom_minimum_size = (bar_width, 0)`).

### Как флаг попадает в localStorage (продакшен-путь)

`loading_screen.gd` в реальном потоке вызывает только
`welcome_card.show_warming()` и далее `warmup_flow.progress_changed →
welcome_card.set_warmup_progress(percent, elapsed, stage)`; `finish_warming()`
в проде не вызывается (его зовёт только `WarmupProbe`). Поэтому флаг ставится
в `set_warmup_progress()` на кадре 100%:

```gdscript
func set_warmup_progress(percent, elapsed, stage) -> void:
    # ... bar/elapsed/stage ...
    if percent >= 99.5:          # допуск на float-округление
        _mark_graphics_ready()
```

- `_mark_graphics_ready()` идемпотентен: guard `_graphics_marked` пропускает
  повторный вызов, поэтому `finish_warming()` (бэкстоп, вызывается тем же
  методом) не пишет второй раз.
- На `show_warming()`, на стартовом `0%` и на промежуточных значениях флаг
  **не** ставится — только на `>= 99.5`.
- `_mark_graphics_ready()` обёрнут в `try/catch` и выполняется только на вебе
  при наличии `JavaScriptBridge`; на нативе — no-op.

```gdscript
try{localStorage.setItem('ts_graphics_ready', '1');}catch(e){}
```

### Защита JavaScriptBridge

Каждый вызов спрятан за
`not OS.has_feature("web") or not Engine.has_singleton("JavaScriptBridge")`
(возврат раньше времени). JS-код для чтения и записи обёрнут в `try/catch`,
поэтому private-режим/блокировка `localStorage` не может уронить карточку:
ошибка чтения трактуется как «повторный запуск», ошибка записи молча
глотается.

## Проверка

### Parse-check (без запуска)

```
godot_console --headless --path . --check-only --script res://scripts/welcome_overlay.gd
```

Вывод — только версия движка, ошибок нет, `CHECK_EXIT=0`.

### Прогон карточки (headless, без браузера)

Временная проба (создана и удалена после прогона) инстанцировала
`res://scripts/welcome_overlay.gd` и ставила тест-хук `first_run_forced`,
затем гоняла марк-путь: `show_warming()` → `set_warmup_progress(0)` →
`set_warmup_progress(47)` → `set_warmup_progress(99.4)` →
`set_warmup_progress(100)` → `finish_warming()`:

```
ITEM1 first-run title OK
ITEM1 no mark at 0% OK
ITEM1 no mark at 47% OK
ITEM1 no mark at 99.4% OK
ITEM1 mark at 100% OK (attempts=1)
ITEM1 finish_warming idempotent OK (attempts still 1)
ITEM1 repeat-run title OK
ITEM1_FAILURES=0
PROBE_EXIT=0
```

Ни одного `SCRIPT ERROR` / `Parse Error`. Флаг пишется ровно один раз и только
при `percent >= 99.5`.

## Риски

- **Private-режим / заблокированный `localStorage`.** `getItem` и `setItem`
  обёрнуты в `try/catch`; чтение при ошибке даёт `''` → повторный запуск,
  запись молча игнорируется. Падения карточки нет.
- **`navigator.storage` без `persist`/`estimate`.** Каждый вызов проверяется
  через `typeof === 'function'`, плюс внешний try/catch. Boot-скрипт ничего не
  рисует и не пишет в консоль на штатной загрузке.
- **`?reset=` не сбрасывает `ts_graphics_ready`.** Reset-скрипт в
  `web_export.py` чистит только `three_skies_player_id` / `three_skies_nickname`.
  Это осознанно: после сброса прогресса графика всё равно уже прогрета, поэтому
  повторный первый запуск показывать не нужно. Если когда-то понадобится
  сбрасывать и его — добавить ключ в reset-скрипт (сюда не входило).
- **Порог `>= 99.5`.** Флаг ставится на финальном кадре прогрева, а не в
  `finish_warming()`. Если прогресс до 100% ни разу не дойдёт (например,
  прерванный прогрев), флаг не поставится и следующий запуск снова покажет
  первый запуск — это безопасное дефолтное поведение, ничего не ломает.
- **Идемпотентность.** `_graphics_marked` гарантирует одну запись даже если
  `set_warmup_progress(100)` и `finish_warming()` вызовутся оба.
- **Перенос строк в `_layout()`.** Заголовок на первом запуске длиннее и может
  занять две строки на узких экранах; сам прогресс-бар и его код геометрии не
  менялись, кнопка «ИГРАТЬ» в состоянии WARMING скрыта и не затрагивается.
- **Замеры не проводились.** Намеренно: другой агент меряет базовую линию,
  машина должна оставаться тихой. Финальную проверку в реальном VK/Chrome
  (`?perf=1`, `window.__tsPersist`, `window.__tsStorage`) делает оркестратор
  после сборки.
