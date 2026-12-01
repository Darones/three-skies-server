# ITEM4 — cull_back + кэш материалов + rim только на high

- **Date:** 2026-11-27
- **Item:** пункт 4 брифa shader-opt (low/VK-упрощения без потери high).
- **Verdict:** ❌ **FAIL** (не достигнут порог ≥15%). Правки **откатаны**.
- **Baseline:** `docs/qa-shader-opt-2026-11-27/BASELINE.md` (deploy `3f23ea2`, PCK `index_20261127_164430.pck`).
- **Item4 build:** PCK `index_20261127_172105.pck` (27 874 216 байт, +2 032 байт к базе), отдавался на `http://127.0.0.1:8124/`.

## Что менялось (все правки откатаны)

- `scripts/arena_kit.gd` — `cull_mode = CULL_DISABLED → CULL_BACK` у
  `floor_light_material`, `rock_material`, `plaza_material`, `grass_material`,
  `void_material` (в `ensure_perimeter_ridge`); добавлены static-кэши
  (`_floor_light_material`, `_rock_material`, `_plaza_material`,
  `_grass_material`, `_stone_trim_material`, `_marble_material`,
  `_gold_material`) и возврат того же инстанса из no-arg фабрик
  (`floor_dark_material` возвращает тот же кэш пола).
- `scenes/Main.tscn` — два запечённых материала `StandardMaterial3D_rarhs`
  (Floor) и `StandardMaterial3D_q8u5g` (Cliffs): `cull_mode = 2 → 0`.
  Материалы листвы (`cull_mode = 2` на строках 718/766) не трогались.
- `scripts/game.gd` — `_create_base_shield_domes()`: rim задаётся только при
  `DeviceProfile.effective_quality() == QUALITY_HIGH`.
- `scripts/warmup_flow.gd` — `_warm_rim_material()` вызывается только при
  `_quality() == QUALITY_HIGH` (функция сохранена для high).

## Числа (844×390 / mobile low)

| метрика | baseline r1 | baseline r2 | baseline median | item4 r1 | item4 r2 | item4 median |
|---|---|---|---|---|---|---|
| links (всего linkProgram) | 206 | 206 | **206** | 194 | 194 | **194** |
| link block, s | 68.44 | 67.24 | **67.84** | 66.91 | 64.87 | **65.89** |
| unique variants (>30 мс) | 107 | 108 | — | 101 | 101 | — |
| DO_SIDE_CHECK n | 70 | 71 | — | 42 | 42 | — |
| LIGHT_RIM_USED n | 6 | 6 | — | 0 | 0 | — |
| USE_RADIANCE_MAP n | 110 | 111 | — | 110 | 110 | — |
| USE_INSTANCING n | 52 | 52 | — | 52 | 52 | — |

**Δ (item4 median vs baseline median, 844 low):**
- links: 206 → 194 = **−5.8 %**
- link block: 67.84 → 65.89 s = **−2.9 %**

Порог приёмки: ≥15 % (≤175 links или ≤57.66 s). **Не достигнут.**

## Что дала каждая правка

- `cull_back` (A) сработал: `DO_SIDE_CHECK` 70 → 42 (−28). Но материалы без
  `DO_SIDE_CHECK` всё равно линкуют свою (теперь cull_back) программу ~2.2 с;
  только 12 из 28 «схлопнулись» с уже существовавшими cull_back-вариантами,
  остальные 16 дали новые программы. Итог по links −12.
- rim (C) сработал: `LIGHT_RIM_USED` 6 → 0 на low (−6 линков, ~−6 с), high
  не тронут (в 1440-high `LIGHT_RIM_USED=4`).
- Кэш (B) не дал измеримого выигрыша в links: одинаковые по свойствам
  StandardMaterial3D и раньше линковали одну программу, а warmup↔match
  retention — это пункт 1, не этот.

Вывод: item4 в одиночку даёт реальный, но скромный выигрыш (−5.8 % links /
−2.9 % block), меньше шумового порога 15 %. По правилу брифa — откат.

## 1440 high (с `q=full`)

`--mobile 0` всё равно включает touch-эмуляцию, поэтому для настоящего high
добавлен `&q=full` (подсказка оркестратора):

| tag | links | link block s | unique | DO_SIDE_CHECK | LIGHT_RIM_USED | USE_RADIANCE_MAP |
|---|---|---|---|---|---|---|
| item4-1440-high | 170 | 63.04 | 85 | 36 | 4 | 86 |

- `[Tutorial] warmup done ms=2131` — прогрев доехал.
- rim на high сохранён (`LIGHT_RIM_USED=4`), картинка high не регрессирует от
  `cull_back` (геометрия пола/травы проверена: нормали +Y).
- Обратите внимание: настоящий high линкует **меньше** программ (170), чем low
  (194) — на low окружение расходится между прогревом и матчем (тема пунктов
  2/3). Базовая `base-1440-r1` была снята без `q=full`, т.е. фактически это
  low/mobile, поэтому «high неизменён» сравнивать с ней некорректно.

## Скриншоты

- База: `docs/qa-shader-opt-2026-11-27/base/base-844-r1-run.png`,
  `base-844-r2-run.png`, `base-1440-r1-run.png`.
- Item4: `docs/qa-shader-opt-2026-11-27/item4/item4-844-r1-run.png`,
  `item4-844-r2-run.png`, `item4-1440-high-run.png`.

Проверка «нет дыр» на 844 low (программное сравнение пикселей base vs item4):
- mean diff **0.22** (шкала 0–255), пикселей с Δ>40 — 0.17 %, Δ>120 — 0.04 %,
  «потемневших» пикселей — 71 из 329 160. Пол/трава/плаза на месте, дыр нет —
  `cull_back` геометрически безопасен.

Сравнение 1440 high с `base-1440-r1` неинформативно (база снята на low):
mean diff 19.78, 29.7 % пикселей Δ>40 — это разница качества high↔low, не
правок item4.

## Godot-пробы (прогрев, до отката)

- `WarmupProbe` 844×390 mobile: **WARMUP_FAILURES=0**, heroes_warmed=5,
  two-pass pass1=320.2 / pass2=295.4 MB (≤320 МБ).
- `WarmupProbe` 1440×734: **WARMUP_FAILURES=0**, heroes_warmed=5,
  single-pass peak=390.6 MB.
- Логи: `docs/qa-shader-opt-2026-11-27/item4/warmup-844.log`,
  `warmup-1440.log`.
- Замечание: на этой машине в `user://settings.cfg` сохранён `quality="high"`,
  поэтому нативный probe сообщает `quality=high` даже с `--mobile`; на вебе
  (свежий профиль) качество определяется `?mobile=1` → low корректно.

## Итог

- Правки A–C реализованы корректно и безопасно (прогрев 0 FAIL, дыр нет, high
  не регрессирует), но эффект **ниже 15 %**: links −5.8 %, block −2.9 %.
- По правилу приёмки исходники **откатаны**:
  `git checkout -- scripts/arena_kit.gd scripts/game.gd scripts/warmup_flow.gd scenes/Main.tscn`.
- Ничего не закоммичено, не задеплоено. Сборка `build/web` осталась на
  item4-PCK `index_20261127_172105.pck` (пересобрать/перезаписать при надобности
  обычным `python tools/web_export.py`).
