# Веб-рендер: удешевление без потери картинки (28.11.2026)

Цель: снизить стоимость кадра в браузере (Compatibility), не меняя геймплей,
баланс и раскладку UI. Владелец задачи: агент рендера. Изменены только
`project.godot`, `tools/web_export.py`, `server/web/index.html`,
`scripts/device_profile.gd`, `scripts/perf_monitor.gd`.

## Что изменено

### project.godot

| ключ | было | стало |
|---|---|---|
| `rendering/renderer/rendering_method` | не задан (секция `[renderer]` игнорировалась) | `forward_plus` явно, секция `[renderer]` удалена |
| `rendering/anti_aliasing/quality/msaa_3d` | не задан (0) | `0` явно |
| `rendering/anti_aliasing/quality/screen_space_aa` | `1.0` (FXAA; в Compatibility не работает, только warning) | `0` |
| `rendering/scaling_3d/scale` | не задан (1.0) | `0.85` |
| `rendering/textures/default_filters/anisotropic_filtering_level` | `4.0` | `2.0` |
| `rendering/lights_and_shadows/positional_shadow/atlas_size` | 4096 (default) | `2048` |
| `rendering/lights_and_shadows/positional_shadow/atlas_16_bits` | false | `true` |

### scripts/device_profile.gd

- `is_web` определяется через `OS.has_feature("web")`; QA-флаг `--web` включает
  веб-профиль на десктопной сборке, `--quality=low|medium|high` — принудительный
  пресет без записи в настройки.
- Веб-дефолт для нового профиля: **medium** (раньше веб-десктоп стартовал с
  high). Телефон — low, нативный десктоп — high, как было. Сохранённый выбор
  игрока (`user://settings.cfg`) не перетирается.
- `quality_render_scale()`: low 0.5; medium 0.85 (десктоп) / 0.65 (телефон);
  high на вебе **0.9** (раньше 1.0), на нативном десктопе 1.0.
- `apply_graphics_quality()`: на вебе MSAA и screen-space AA всегда выключены
  (medium/low и так их гасили, теперь и web-high). Нативный десктоп high
  сохраняет FXAA, как до правок.
- Веб-бюджет теней: positional atlas 2048 (1024 на телефоне), 16 бит,
  directional atlas 2048/16 бит через `RenderingServer`. На нативном десктопе
  остаётся 4096.
- Ограничение `Engine.max_fps = 60` только если известно, что экран >75 Гц
  (на 60 Гц кап не ставится, чтобы не получить 30 fps из-за квантования).
- Добавлен диагностический print: `[DeviceProfile] quality=… scale=… web=…
  mobile=… msaa=… screen_aa=… pos_shadow=… max_fps=…`.

Пост-процесс арены (glow/fog/SSAO/SSIL/volumetric) уже отключался на
medium/low в `ArenaKit.apply_quality`; менять `arena_kit.gd`/`game.gd` не
потребовалось.

### tools/web_export.py + server/web/index.html

`patch_quality_shell()` — после экспорта переписывает блок `TS_DPR_CLAMP`:
раньше DPR ограничивался 1.5 только на телефонах, теперь и на десктопе.
`?dpr=native` / `?dpr=0` возвращают старое поведение, `?dpr=1..3` — явное
значение. Патч идемпотентен и применён к `build/web/index.html` и
`server/web/index.html` (маркер `TS_DPR_CLAMP_DESKTOP`).

Зачем: канвас 1440×734 при DPR 2 — это 2880×1468, в 4 раза больше пикселей,
чем при DPR 1, для 3D, которое и так рисуется около 1280×720.

### scripts/perf_monitor.gd

В JSON-отчёт добавлен блок `render`: quality, render_scale, msaa_3d,
screen_space_aa, размеры shadow-атласов, canvas, max_fps, DPR из JS. Без него
отчёты «до/после» нельзя сравнивать.

## Проверки

- `godot_console --headless --path . --quit` — exit 0, `SCRIPT ERROR`/`Parse
  Error` нет (`parse_final2.log`).
- `python -m py_compile tools/web_export.py` — OK.
- Свежий веб-профиль (файл настроек убран на время прогона):
  `quality=medium scale=0.85 web=true msaa=0 screen_aa=0 pos_shadow=2048`.
- Сохранённый high на вебе: `quality=high scale=0.90 msaa=0 screen_aa=0
  pos_shadow=2048` — старые настройки не ломаются.
- Телефон: `quality=low scale=0.50 pos_shadow=1024`.
- Скриншоты 1440×734 и 844×390: раскладка не поехала, текст UI резкий
  (render scale влияет только на 3D, UI рисуется в нативном разрешении).

## Скриншоты

- `lobby_default_1440.png` — лобби, веб-дефолт (medium, 1440×734).
- `lobby_default_844.png` — лобби, телефон (low, 844×390), раскладка цела.
- `battle_after_1440.png` — бой, medium 0.85 (веб-дефолт), 1440×734.
- `battle_high_ref_1440.png` — тот же кадр/проба на high: яркость одинаковая,
  medium отличается отсутствием теней/glow, а не затемнением.
- `lobby_before_1440.png` / `lobby_after_1440.png` — лобби до/после: идентично,
  т.к. экран — 2D UI.

## Что может ухудшить вид

- 3D на вебе рисуется в 0.85 (medium) / 0.9 (high): мелкие детали чуть мягче,
  UI не затронут. При 0.8 уже заметно мыло, поэтому 0.85.
- Medium/low полностью убирают тени солнца и glow — арена выглядит площе
  (это поведение пресета было и раньше, теперь оно веб-дефолт).
- Анизотропия 4→2: текстуры пола на дальних углах чуть менее резкие.
- Directional shadow atlas 2048 у web-high: тени мягче, чем на нативном high.
- Игрок, у которого в `settings.cfg` уже сохранён `high`, останется на high
  (получит только 0.9/без AA/атлас 2048). Чтобы увидеть medium, нужно выбрать
  «Среднее» в настройках; сохранение при этом работает как раньше.

## Не сделано (вне зоны файлов)

- Деплой и коммит не выполнялись. `server/web/index.html` обновлён локально;
  на сервер попадёт со следующим `tools/web_export.py`.
- Shader baker / precompiled shader cache для Web в export preset не включён —
  это отдельная правка `export_presets.cfg`, может заметно убрать long tasks
  при старте боя.
