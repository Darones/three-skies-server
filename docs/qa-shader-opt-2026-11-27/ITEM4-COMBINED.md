# ITEM4-COMBINED — пункт 4 поверх пунктов 2+3 (+ попытка удержания материалов)

- **Date:** 27.11.2026, ночь.
- **Branch:** `mobile-ui`, рабочее дерево (не закоммичено, не задеплоено).
- **Verdict:** ✅ **PASS** — пункт 4 применён и оставлен; удержание материалов
  (пункт 1, lifetime) измерено и **откатано** (VRAM-регрессия при выигрыше
  меньше шума по block).
- Baseline: `docs/qa-shader-opt-2026-11-27/BASELINE.md` (deploy `3f23ea2`,
  PCK `index_20261127_164430.pck`, 27 872 184 б).
- Item2+3: `docs/qa-shader-opt-2026-11-27/item23/` (пункты 2+3, PCK
  `index_20261127_174645.pck`, 27 876 104 б).
- Combined build: PCK `index_20261127_180838.pck`, **27 876 760 б**
  (+656 б к item2+3, т.е. только код пункта 4), отдавался на
  `http://127.0.0.1:8124/`.

## Что менялось

Пункт 4 (всё — как в `ITEM4.md`, повторно поверх пунктов 2+3):

| Файл | Правка |
|---|---|
| `scripts/arena_kit.gd` | `cull_mode = CULL_DISABLED → CULL_BACK` у `floor_light_material`, `rock_material`, `plaza_material`, `grass_material` и `void_material` в `ensure_perimeter_ridge`; static-кэши `_floor_light_material`, `_rock_material`, `_plaza_material`, `_grass_material`, `_stone_trim_material`, `_marble_material`, `_gold_material`; no-arg фабрики возвращают тот же инстанс (`floor_dark_material` → кэш пола). Фабрики с аргументами (`glow`, `crystal`) не кэшируются. |
| `scenes/Main.tscn` | ровно два запечённых материала: `StandardMaterial3D_rarhs` (Floor) и `StandardMaterial3D_q8u5g` (Cliffs), `cull_mode = 2 → 0`. Листва кустов (строки 718/766, `transparency = 2`) не тронута. |
| `scripts/game.gd` | `_create_base_shield_domes()`: `rim_enabled/rim/rim_tint` только при `DeviceProfile.effective_quality() == QUALITY_HIGH`. |
| `scripts/warmup_flow.gd` | `_warm_vfx()` вызывает `_warm_rim_material()` только при `_quality() == QUALITY_HIGH` (функция сохранена для high). |

Пункт 1 (удержание материалов) — **реализован, измерен, откатан**, детали в
разделе «A/B удержания материалов». Ничего от него в дереве не осталось.

## Числа — 844×390, mobile low (`?mobile=1`)

| метрика | baseline r1 | baseline r2 | baseline med | item2+3 r1 | item2+3 r2 | item2+3 med | **combined r1** | **combined r2** | **combined med** |
|---|---|---|---|---|---|---|---|---|---|
| links (linkProgram) | 206 | 206 | **206** | 167 | 167 | **167** | 155 | 155 | **155** |
| link block, s | 68.44 | 67.24 | **67.84** | 50.10 | 50.25 | **50.18** | 49.59 | 49.79 | **49.69** |
| blocks >30 мс | 131 | 132 | — | 96 | 95 | — | 94 | 95 | — |
| unique variants (>30 мс) | 107 | 108 | — | 87 | 86 | — | 80 | 81 | — |
| duplicated groups / dupe links | — | — | — | 9 / 18 | 9 / 18 | — | 9 / 23 | 9 / 23 | — |
| `USE_RADIANCE_MAP` n | 110 | 111 | **110.5** | 51 | 51 | **51** | 50 | 51 | **50.5** |
| `DO_SIDE_CHECK` n | 70 | 71 | **70.5** | 55 | 55 | **55** | 37 | 37 | **37** |
| `USE_INSTANCING` n | 52 | 52 | **52** | 38 | 38 | **38** | 37 | 38 | **37.5** |
| `LIGHT_RIM_USED` n | 6 | 6 | **6** | 5 | 5 | **5** | 0 | 0 | **0** |

Δ combined vs baseline (844 low): links 206 → 155 = **−24.8 %**;
link block 67.84 → 49.69 s = **−26.8 %**.
Δ пункт 4 поверх item2+3: links 167 → 155 = **−7.2 %**;
link block 50.18 → 49.69 s = **−1.0 %** (в пределах шума ±10 %, но не хуже).

## Числа — 1440×734, high (`?q=full`)

| метрика | baseline (без q=full, факт. low) | item2+3 high | **combined high** |
|---|---|---|---|
| links | 206 | 159 | **147** |
| link block, s | 67.73 | 50.24 | **49.88** |
| blocks >30 мс | 132 | 85 | **85** |
| unique variants | 108 | 77 | **77** |
| duplicated groups / dupe links | — | 8 / 16 | **8 / 16** |
| `USE_RADIANCE_MAP` n | 111 | 69 | **69** |
| `DO_SIDE_CHECK` n | 71 | 43 | **28** |
| `USE_INSTANCING` n | 52 | 37 | **37** |
| `LIGHT_RIM_USED` n | 6 | 4 | **4** |

Δ combined high vs baseline: links 206 → 147 = **−28.6 %**;
link block 67.73 → 49.88 s = **−26.4 %**.
Δ пункт 4 поверх item2+3 (high): links 159 → 147 = **−7.5 %**;
link block 50.24 → 49.88 s = **−0.7 %**. Rim на high сохранён
(`LIGHT_RIM_USED = 4`).

### Почему block почти не двигается, хотя links падают

`link block` на ANGLE-D3D11 — это ~2.1 с на **уникальную** дорогую программу;
в 30-секундном окне таких программ ровно **20** и в item2+3, и в combined
(сумма 42.1 → 41.8 с). Пункт 4 не убирает дорогие программы, а меняет их
набор флагов: уходят `DO_SIDE_CHECK`-варианты (`cull_disabled`) и
`LIGHT_RIM_USED`, вместо них линкуются те же по стоимости, но без
`DO_SIDE_CHECK` (например `...TANGENT_USED,USE_RADIANCE_MAP` 2189 мс →
2231 мс). Поэтому реальный выигрыш пункта 4 — **счётчик links и дешёвые
варианты** (−12 links, −5.3 с rim-линков на low), а основной выигрыш времени
дали пункты 2+3 (единое окружение + меньше hero-моделей).

## WarmupProbe (Godot, VRAM)

| конфиг | режим | peak VRAM | `WARMUP_FAILURES` | лог |
|---|---|---|---|---|
| item2+3, 844×390 `--mobile` | one-pass | 284.3 МБ | 0 | `item23/warmup-844-low.log` |
| **combined, 844×390 `--mobile`** | one-pass | **284.5 МБ** | **0** | `item41/warmup-844-final.log` |
| item2+3, 1440×734 | one-pass | 390.6 МБ | 0 | `item23/warmup-1440-high.log` |
| **combined, 1440×734** | one-pass | **390.6 МБ** | **0** | `item41/warmup-1440-final.log` |

В обоих прогонах: `heroes_warmed = 3`, `retained_resources = 95`,
`two_pass = false` (`arena_peak_196_mb` / `desktop`), `[Tutorial] warmup done`
на вебе. Пункт 4 не сдвинул VRAM ни на low, ни на high (потолок тот же, что у
item2+3: 284 / 390.6 МБ).

## A/B удержания материалов (пункт 1) — ❌ откатано

Что проверялось: перед освобождением `_main` (в `_cleanup()` и
`_switch_to_second_pass()`) и перед `queue_free()` прогретых бойцов/предметов
собирались `GeometryInstance3D.material_override`, материалы поверхностей
`MeshInstance3D.mesh`, `MultiMeshInstance3D.multimesh.mesh`,
`GPUParticles3D.draw_pass_1`; при `not _two_pass` они дописывались в
`retained_resources`, в отчёт — `retained_materials` (51 материал в пробе).
Сборка с retention: PCK `index_20261127_175856.pck` (27 878 392 б).

| метрика | retention ON (844 r1 / r2) | retention OFF = финал (844 r1 / r2) | Δ |
|---|---|---|---|
| links | 149 / 149 | 155 / 155 | **−6 (−3.9 %)** |
| link block, s | 48.40 / 48.80 | 49.59 / 49.79 | −1.1 с (−2.2 %) |
| unique variants | 81 / 82 | 80 / 81 | +1 |
| dupe links | 23 | 23 | 0 |
| WarmupProbe peak 844 low | **288.7 МБ** | 284.5 МБ | **+4.2 МБ** |
| WarmupProbe peak 1440 high | **416.0 МБ** | 390.6 МБ | **+25.4 МБ** |

1440 high: retention ON 141 links / 49.30 с (unique 78), OFF 147 / 49.88
(unique 77).

Вывод: удержание даёт **−4 % links и −1…2 % block** (ниже шумового порога), но
поднимает VRAM на +4.2 МБ (low) и **+25.4 МБ (high, 390.6 → 416.0)** — причём
пик переезжает на этап «Эффекты и шейдеры» (`video_after_vfx` 229 → 287 МБ на
low), т.к. текстуры арены/оружия живут до конца кэш-тейла. По правилу задачи
(«retention must not increase block or VRAM… neutral или хуже — откатить
только retention») **удержание откатано полностью**, пункт 4 оставлен.
Наблюдение на будущее: если понадобится, удержание имеет смысл возвращать
только с VRAM-гейтом по замеренному `video_after_vfx` и только на one-pass
low, а не «всегда, когда не two-pass».

## Скриншоты

- Combined 844 low: `docs/qa-shader-opt-2026-11-27/item41/item41f-844-r1-run.png`,
  `item41f-844-r2-run.png`
- Combined 1440 high: `docs/qa-shader-opt-2026-11-27/item41/item41f-1440-high-run.png`
- Сравнение с item2+3: `item23/item23-844-r1-run.png`,
  `item23/item23-844-r2-run.png`, `item23/item23-1440-high-run.png`

Попиксельная разница (max-канал, шкала 0–255):

| пара | mean diff | Δ>40 | Δ>80 | «потемневших» Δ>40 |
|---|---|---|---|---|
| item23-844-r1 → combined r1 | **0.93** | 0.57 % | 0.42 % | 824 px |
| item23-844-r2 → combined r2 | **0.96** | 0.59 % | 0.43 % | 876 px |
| item23-1440-high → combined high | **0.195** | 0.17 % | 0.08 % | 542 px |

Визуальный контроль (обе картинки прочитаны глазами): пол, плаза, трава,
скалы, барьер и колонны на месте, **дыр нет**; на high картинка неотличима
(разница — только цифры таймера и позиция игрока/мобов). На low остатки
разницы — те же HUD-цифры и позиции юнитов.

## Артефакты

- JSON: `item41/item41f-844-r1.json`, `item41f-844-r2.json`,
  `item41f-1440-high.json` (финал, пункт 4);
  `item41/item41-844-r1.json`, `item41-844-r2.json`, `item41-1440-high.json`
  (retention ON, только для A/B);
  `item41/item41noret-844-r1.json` (промежуточный прогон A/B).
- Логи проб: `item41/warmup-844.log` (+ `-final`), `warmup-1440.log`
  (+ `-final`); экспорт: `web_export.log`, `web_export_noret.log`,
  `web_export_final.log`.

## Приёмка

- ✅ combined ≥15 % лучше baseline: **links −24.8 %, block −26.8 %** (844 low).
- ✅ пункт 4 не сделал хуже: links −7.2 %, block −1.0 % к item2+3;
  high-картинка не изменилась, rim на high сохранён.
- ✅ WarmupProbe: `WARMUP_FAILURES=0` оба конфига; 844 low one-pass 284.5 МБ
  (< 320), 1440 high 390.6 МБ.
- ✅ `[Tutorial] warmup done` во всех трёх веб-прогонах (`ms=2115…2135`).
- ❌ удержание материалов (пункт 1) — откатано: +25.4 МБ VRAM на high при
  выигрыше ниже порога.

Ничего не закоммичено, не задеплоено; `welcome_overlay.gd` и
`tools/vk_perf_web_export_patch.py` (пункт 1 web) не трогались. `build/web`
оставлен на финальном PCK `index_20261127_180838.pck`.
