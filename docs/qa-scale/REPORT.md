# Рост скинов и базовых классов в бою (fix/skin-scale)

Ветка: `fix/skin-scale` (worktree `C:\myGames3D\three-skies-wt-scale`, от `mobile-ui` @ `3708758`).
Прод не трогали, деплоя нет. Локальный сервер для 3 клиентов — порт **8103**.

## Итог

- Все 10 вариантов (3 базовых класса + 7 скинов) в бою имеют **рост тела 1.650 м**:
  расхождение с базовым воином **0.000 м** при допуске ±0.02 м.
- `RemotePlayer` (тело, которое видит гость) и локальный `HeroUnit` совпадают до миллиметра:
  оба вызывают одну функцию `HeroUnit.fit_body_holder`.
- В реальном матче на 3 клиентах измерено 15 тел (по 5 на клиента: локальный герой,
  удалённые игроки, боты): **все 1.650 м**, 0 `SCRIPT ERROR`.
- Позы, клипы, внешний вид, оружие и капсула коллизии не менялись: масштабируется
  только holder модели целиком (тело и его штатное оружие), оружие отдельно не трогается.

## Замер: как считали

Рост тела = AABB всех `MeshInstance3D` под узлом модели (`Visual/Model` у героя,
`Model` у псевдонима), **мировые координаты**, **без мешей на `BoneAttachment3D`**
(клинки, щиты, посохи, шлемы на костях). Так оружие и шлем не участвуют в замере.

Путь замера — настоящий игровой код, без копий:

- `tools/skin_scale_hero_unit.gd` — `extends HeroUnit`, принудительный `skin_id`,
  дальше штатные `setup()` → `_load_model()` → `_fit_model()` → `_apply_gear_selection()` → idle;
- `RemotePlayer` (`scripts/remote_player.gd`) — штатный `setup()` псевдонима;
- боты — реальные `HeroUnit` в `game.network_bots` и `RemotePlayer` в `game.remote_players`;
- замеры: `tools/SkinScaleProbe.tscn` (headless), `tools/SkinScaleShot.tscn` (скриншоты),
  `tools/SkinScaleNetProbe.tscn` + `tools/run_skin_scale_net.ps1` (матч, 3 клиента).

## Скин → рост до/после

«До» — `mobile-ui` без правки; «после» — эта ветка. Локальный герой и RemotePlayer
показывали одинаковые числа и до, и после (общая формула), поэтому в таблице один столбец
на вариант; полные значения по обоим — в `scale_measure.json`.

| Вариант | Класс | Скин | До, м | После, м | Δ до базового воина | fit scale до → после |
|---|---|---|---|---|---|---|
| Воин (база) | warrior | 0 | 1.651 | **1.650** | 0.000 | 0.7134 → 0.7129 |
| Маг (база) | mage | 0 | 1.709 | **1.650** | +0.058 | 0.7757 → 0.7491 |
| Лучник (база) | fairy | 0 | 2.150 | **1.650** | +0.499 | 0.9831 → 0.7545 |
| Скин 1 · Варвар | warrior | 1 | 1.960 | **1.650** | +0.309 | 0.8967 → 0.7547 |
| Скин 2 · Охотница | fairy | 2 | 2.150 | **1.650** | +0.499 | 0.9894 → 0.7593 |
| Скин 3 · Рейнджер | fairy | 3 | 1.424 | **1.650** | −0.227 | 0.6260 → 0.7253 |
| Скин 4 · Скелет-воин | warrior | 4 | 1.356 | **1.650** | −0.295 | 0.6260 → 0.7617 |
| Скин 5 · Скелет-миньон | warrior | 5 | 1.356 | **1.650** | −0.295 | 0.6260 → 0.7617 |
| Скин 6 · Скелет-разбойник | fairy | 6 | 1.356 | **1.650** | −0.295 | 0.6260 → 0.7617 |
| Скин 7 · Скелет-маг | mage | 7 | 1.356 | **1.650** | −0.295 | 0.6260 → 0.7617 |

Ступни после правки у всех на `y = 0.000` (пол), капсула коллизии у всех одна и та же:
`radius 0.42`, `height 1.70`, центр `y 0.85` (`scale_measure.json`).

## Причина

1. Базовые классы подгонялись по **полному** AABB к 2.15 м: в AABB входили меч/посох/шляпа/
   арбалет, поэтому у воина тело выходило 1.651 м, у мага 1.709 м, у лучника 2.150 м.
2. Скины 3–7 имели жёсткий `fit_scale: 0.626` в `skin_catalog.gd`: скелеты (2.166 м
   в исходном риге) получали 1.356 м, Рейнджер — 1.424 м. То есть −18…−20 % к базовому воину.

## Правка

- `scripts/hero.gd`
  - `const HERO_BODY_HEIGHT := 1.65` — рост тела базового воина, единая цель.
  - `static func fit_body_holder(holder)` — меряет AABB **только тела** (без
    `BoneAttachment3D`), ставит `scale = HERO_BODY_HEIGHT / body.size.y` и опускает
    ступни на пол (`position.y = -body.position.y * factor`).
  - `static func model_body_aabb()` / `model_body_world_aabb()` / `is_bone_attachment_mesh()`
    — общий замер (локальный и мировой), им же пользуются пробники.
  - `_fit_model()` теперь просто вызывает `fit_body_holder`.
- `scripts/remote_player.gd`
  - `_fit_model()` вызывает `HeroUnit.fit_body_holder(holder)` — гость видит ровно тот же
    размер, что и владелец; старая копия формулы с `2.15`/`fit_scale` удалена.
- `scripts/skin_catalog.gd`
  - убраны `fit_scale` у скинов 3–7: масштаб теперь считается из модели, а не хранится
    числом, которое расходится при смене рига.
- `tools/shop_catalog_probe.gd`
  - проверка «fit scale == 0.626» заменена на реальный инвариант: у скинов 3–7
    рост тела = `HeroUnit.HERO_BODY_HEIGHT` (±2 см) и ступни на полу.

Не менялось: клипы/позы, оружие в руках, внешний вид, капсула коллизии, высоты
name tag/HP bar (общие константы).

## Скриншоты (docs/qa-scale/)

| Файл | Что показывает |
|---|---|
| `sheet_before.png` | 10 вариантов до правки, линейка 0.5 м, золотая линия 1.65 м |
| `sheet_after.png` | те же 10 после правки, все головы на золотой линии |
| `pair_before.png` | локальный воин + удалённый скелет-бот (RemotePlayer) до правки: бот ниже на 0.295 м |
| `pair_after.png` | те же рядом после правки: рост одинаковый, ступни на полу |
| `tile_<key>.png` | по одному варианту крупно, с линейкой (0.5/1.0/1.5/1.65/2.0 м) |
| `net_run6-guestA.png` | реальный бой, 3 клиента: локальный лучник и тела других игроков/ботов одного роста |
| `net_run6-guestB.png`, `net_run6-host.png` | тот же матч с других клиентов |

В бою замеры сняты до кадра: для самого кадра пара «локальный герой + псевдоним»
ставится на открытую площадку арены (у спавна кадр перекрывают холмы), на числа это
не влияет — `net_run6_*.json` пишут замеры до переноса.

## Гейты

| Проверка | Команда | Результат |
|---|---|---|
| Парсинг проекта | `godot_console --headless --path . --quit` | `EXIT=0` |
| Скины/анимации | `godot_console --path . tools/DarkSkinProbe.tscn` | `DARKSKIN_PROBE_FAILURES=0`, 0 SCRIPT ERROR |
| Магазин/каталог | `godot_console --path . tools/ShopCatalogProbe.tscn -- --layout=1440x734` | `SHOP_CATALOG_FAILURES=0`, 0 SCRIPT ERROR |
| Инвентарь/превью | `godot_console --path . tools/InventoryPreviewProbe.tscn -- --layout=1440x734` | `INVENTORY_PREVIEW_FAILURES=0`, 0 SCRIPT ERROR |
| 3 клиента | `powershell -File tools/run_skin_scale_net.ps1 -Tag run6` | `SKIN_SCALE_NET_SUMMARY bodies=15 script_errors=0 failures=0` |

В матче на 3 клиентах (host + 2 гостя, локальный сервер `:8103`, in-memory DB):

- каждая роль: локальный герой 1.650 м, 5 чужих тел (удалённые игроки и боты,
  скины 4 и 7 в ростере) — все 1.650 м, `delta=0.000`;
- `SKIN_SCALE_NET_RESULT=PASS` на всех трёх клиентах, 0 `SCRIPT ERROR`/`Parse Error`.

## Как повторить

```powershell
cd C:\myGames3D\three-skies-wt-scale
godot_console --headless --path . tools/SkinScaleProbe.tscn          # таблица до/после
godot_console --path . tools/SkinScaleShot.tscn -- --tag=after       # sheet/pair/tiles
powershell -File tools/run_skin_scale_net.ps1 -Tag run6              # 3 клиента на :8103
```
