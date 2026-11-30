# Небесный осколок: первый осколок не отображался + свечение при переноске

Дата: 30.11.2026. Правки только в `scripts/game.gd`. Геймплей (тайминги, урон,
скорость, радиусы) не менялся.

## 1. Причина бага (с числами)

Игра с ботами всегда идёт через сервер: кнопка «ИГРАТЬ» вызывает
`_start_network_battle()`, который ставит `network_play = true`
(`lobby.gd:5527`), поэтому осколком управляет `crystal_state` с сервера
(`server_protocol >= 3`), а не локальный `spawn_crystal()`.

Узел осколка создаётся заранее на старте матча (`_prepare_crystal_node()`)
и намеренно спрятан: `crystal_node.visible = false`.

`_on_crystal_state_received()` в ветке `"ground"`/`"carried"` **только двигал**
этот узел:

```gdscript
if crystal_node == null or not is_instance_valid(crystal_node):
    spawn_crystal(...)          # ставит visible = true
crystal_node.global_position = ...   # а если узел уже есть — только позиция
```

`spawn_crystal()` (единственное место, где ставится `visible = true`) не
вызывался, потому что узел уже существовал. Итог: **первый осколок матча
оставался невидимым всю свою жизнь** — и на алтаре, и в руках несущего
(позиция и вращение обновлялись, меш/свет/кольцо — дети скрытого узла — нет).
Следующие осколки были видны, потому что после сдачи `_deliver()` /
истечения `queue_free()` обнулял `crystal_node`, и следующий `ground`
создавал узел заново уже через `spawn_crystal()` → `visible = true`.

Проба `qa/ShardProbe.tscn` (серверный путь, `server_protocol = 4`):

| момент | `visible` | `is_visible_in_tree` | позиция |
|---|---|---|---|
| узел после `state = live` (prebuilt) | `false` | `false` | (0, 0, 0) |
| `crystal_state = "ground"` | `false` | `false` | (0, 1.22, 0) |
| `crystal_state = "carried"` | `false` | `false` | (0, 3.35, 0) |
| узел, пересозданный после сдачи | `true` | `true` | (0, 1.21, 0) |

Скриншоты «до»: `bug-before-ground.png` (алтарь пуст: нет ни меша, ни
голубого кольца, ни света) и `bug-before-carry.png` (несу — пусто).

### Фикс (минимальный)

`_show_crystal_node()` — выставляет `visible = true` и `scale = ONE` для уже
существующего узла; вызывается в обеих ветках `_on_crystal_state_received()`
сразу после проверки «узел есть/создать». Больше ничего в этом месте не
менялось.

## 2. Свечение при переноске

`_build_crystal_carry_glow()` добавляет в узел осколка `CarryGlow` — два
аддитивных билборда вокруг меша (текстура — существующий мягкий радиальный
спрайт 64×64, `_create_soft_particle_texture()`, закеширован в
`_crystal_soft_texture`):

| слой | размер | цвет |
|---|---|---|
| `HaloBlue` | 1.6 м | `Color(0.16, 0.55, 1.0, 0.6)`, `BLEND_MODE_ADD` |
| `HaloWhite` | 0.75 м | `Color(0.9, 0.97, 1.0, 0.55)`, `BLEND_MODE_ADD` |

- `UNSHADED`, `TRANSPARENCY_ALPHA`, `CULL_DISABLED`, `billboard_keep_scale`,
  без теней, `no_depth_test = false` (стены по-прежнему перекрывают).
- Пульс 0.8–1.2: `scale = 1.0 + 0.2 * sin(ms * 0.0045)` (период ~1.4 с).
  Замер пробы: `min = 0.800`, `max = 1.200`.
- Включается только у несомого осколка: `_update_crystal_carry_glow(true)` в
  ветке `"carried"` обоих путей (`_update_crystal`, `_update_network_crystal`)
  и в `_on_crystal_state_received("carried")`; гасится в `"ground"`,
  `spawn_crystal()` и в серверной ветке `"ground"`. На земле осколок светится
  как раньше (эмиссия + OmniLight + кольцо).
- Стоимость: 2 квада, 0 источников света, 0 партиклов, 0 новых шейдеров.
  Контрольный A/B в одном кадре/ракурсе (`close_halo_off` / `close_halo_on`):
  **231 → 237 draw calls (+6)**, FPS 405 → 405.

## 3. Проверки

- `godot_console --headless --path . --quit` → exit 0, ошибок парсинга нет.
- `tools/FirstClashProbe.tscn --warm --layout=844x390 --mobile --quality=low`:
  `max_ms 5.91`, `over_33 0`, `over_50 0`, `all_max_ms 13.9`.
- `tools/PerfBattleProbe.tscn --layout=844x390 --mobile --quality=low --novsync`:
  `avg 2.54 мс`, `p95 5.48`, `p99 6.4`, `spikes_33 1` (один кадр загрузки
  сцены, 119.8 мс — как в базовых прогонах из `docs/qa-perf-audit`).
- Проба осколка: `qa/ShardProbe.tscn`, отчёт `report.json`, скриншоты 844×390.

## 4. Файлы

- `bug-before-ground.png`, `bug-before-carry.png` — до фикса (серверный путь).
- `after-ground.png` — первый осколок на алтаре (виден).
- `after-carry.png` — тот же осколок «в руках» (серверный путь).
- `after-carry-ingame.png` — осколок над героем в бою.
- `after-ground-closeup-844.png`, `after-ground-closeup.png` — крупно на алтаре.
- `after-halo-off.png` / `after-halo-on.png` — A/B ореола, всё остальное идентично.
- `report.json` — все состояния узла (`visible`, позиция, материалы, AABB, draw calls, пульс).

Замечание по ходу разбора: белый «шар» на алтаре в первых кадрах после
смерти оболочки — это её `retire(0.5)` + `burst`, а не осколок; на кадрах
через 1.6 с осколок виден как кристалл.
