# Скелеты: оружие в руках + новый состав магазина (fix/skel-gear)

Ветка: `fix/skel-gear`, worktree `C:\myGames3D\three-skies-wt-skelgear`, база `aa30dfe`.
Прод не трогался, `lobby.gd` правился только по магазину/витрине (без слияния с работой другого агента).
Порт тестового сервера: `8104`.

## 1. Причина пустых рук

Проверил не только исходники, но и **собранный PCK прода** (read-only, Range-запрос
`https://three-skies-server.relaxdev.ru/game/index.pck`, 35 193 044 байт).

Оказалось, ассеты в PCK есть: `skeleton_*/character.tscn.remap`,
`kaykit_anim/*.res`, `kaykit_weapons/*.res` (размеры совпадают с исходными).
Но сам скомпилированный скелетный `character.scn` — **968 байт и не содержит
строк `handslot`, `1H_Wand`, `staff`**; в нём только `Visual` + `AnimationPlayer`.

То есть в задеплоенном клиенте у скелета был **риг без узлов оружия**. В
`hero.gd::_build_visual()` такие узлы не собираются в `gear_nodes`, а
`_apply_gear_selection()` начинался с

```gdscript
if gear_nodes.is_empty():
    return
```

Поэтому и в бою, и в 3D-витрине руки оставались пустыми, хотя `SkinCatalog`
через `default_gear`/`gear_by_class` «показывал» оружие.

Вторая причина — схема Тьмы: все три класса падали в один `DARK_DEFAULT_SKIN_ID = 5`
(миньон), а план ботов пропускал 6/7, потому что `effective_skin_id` не знал класс.

## 2. Что изменено

### Оружие и привязка

- `art/generated/skeleton_rogue/character.tscn`: добавлен колчан (`Quiver`,
  `BoneAttachment3D` на `chest`).
- `hero.gd`:
  - `gear_nodes.is_empty()` больше не выключает снаряжение: новый
    `_attach_skin_fallback_gear()` берёт готовые меши из каталога и вешает их
    на `handslot.r`/`handslot.l`. Это лечит и стухший экспорт, где сцена
    пришла без gear-узлов.
  - покупное оружие и щит живут в одном списке `external_gear` и обновляются
    каждый кадр на своей кости; двуручное оружие скрывает щит, щит занимает
    отдельный слот и не «съедает» оружие.
  - `Quiver` добавлен в `GEAR_NAMES`.
- `weapon_catalog.gd`: 18 готовых предметов из паков (не наши generated
  модели), у каждого — меш-ресурс, иконка, метка владельца, допустимые скины.
- `tools/build_kaykit_assets.gd`: испечены `sword_2h`, `axe_2h`, `crossbow_2h`,
  `staff_light`, `shield_spikes`, `shield_square`, `shield_badge`,
  `shield_round_barbarian`.
- Иконки магазина отрендерены из самих мешей: `tools/render_shop_icons.gd` →
  `ui/shop/weapons/gear_*_shop.png`.

### Схема Тьмы (бесплатные дефолты по классам)

`skin_catalog.gd`:

| Класс | Бесплатный дефолт Тьмы | Модель | Оружие |
|---|---|---|---|
| Воин | 5 Миньон | `skeleton_minion` | топор + малый щит |
| Маг | 7 Скелет-Маг | `skeleton_mage` | костяной посох |
| Лучник | 6 Скелет-Разбойник | `skeleton_rogue` | арбалет + колчан |

- `effective_skin_id(skin_id, team, hero_class)` учитывает класс; чужая
  сторона/класс больше не подменяются одним миньоном.
- `DARK_DEFAULT_SKINS = {0:5, 1:7, 2:6}`; 5/6/7 помечены `free`, `price = 0`,
  `not_for_sale`, в `ORDER` их нет.
- Продажа: `ORDER = [1, 2, 3, 4]`, все по 5000. 5/6/7 остаются в игре, в
  гардеробе и в бою; `MetaProgression.is_skin_unlocked` считает их
  бесплатно принадлежащими игроку.

### Магазин (точный список владельца)

Оружие 1000, диапазон id `200..208`:

| id | Меш | Метка |
|---|---|---|
| 200 | `sword_2handed` | Оружие · Воин Света |
| 201 | `axe_2handed` | Оружие · Варвар (Воин Света) |
| 202 | `crossbow_2handed` | Оружие · Лучник Света |
| 203 | `bow` | Оружие · Рейнджер (Лучник Света) |
| 204 | `staff` | Оружие · Маг Света |
| 205 | `Skeleton_Blade` | Оружие · Воин Тьмы |
| 206 | `Skeleton_Axe` | Оружие · Воин Тьмы |
| 207 | `Skeleton_Staff` | Оружие · Маг Тьмы |
| 208 | `Skeleton_Crossbow` | Оружие · Лучник Тьмы |

Щиты 500, диапазон `300..308`:

| id | Меш | Метка |
|---|---|---|
| 300 | `shield_round` | Щит · Воин Света |
| 301 | `shield_spikes` | Щит · Воин Света |
| 302 | `shield_square` | Щит · Воин Света |
| 303 | `shield_badge` | Щит · Воин Света |
| 304 | `shield_round_barbarian` | Щит · Варвар (Воин Света) |
| 305 | `Skeleton_Shield_Large_A` | Щит · Воин Тьмы |
| 306 | `Skeleton_Shield_Large_B` | Щит · Воин Тьмы |
| 307 | `Skeleton_Shield_Small_A` | Щит · Воин Тьмы |
| 308 | `Skeleton_Shield_Small_B` | Щит · Воин Тьмы |

- Сервер: `weaponPrices` = 101–104 (5000) + 200–208 (1000) + 300–308 (500).
  105/106/107 удалены — `/buy_weapon` их отклоняет (тесты сервера обновлены).
- Метки выводятся на карточке магазина (`kind_label`), покупка/надевание идёт
  через тот же `/buy_weapon`, щит надевается в отдельный слот
  (`equipped_shields`).

### Экспорт

`export_presets.cfg`: в `include_filter` добавлены скелетные сцены, `ranger`,
`fairy_hooded`, `warrior_barbarian`, `kaykit_weapons`, `kaykit_anim`; из
`exclude_filter` убран `assets/weapons/*` (это материалы испечённых мешей).
`SkinCatalog.MODEL_SCENES` и `WeaponCatalog.MESHES/ICONS` — `preload`, чтобы
сцены/меши были жёсткими зависимостями сборки.

## 3. Проверки

| Проверка | Результат |
|---|---|
| `godot --headless --quit` | exit **0**, 0 SCRIPT ERROR / Parse Error |
| `go test ./...` (`server/`) | **ok** |
| `tools/SkelGearProbe.tscn` | **0 failures**: игрок, `RemotePlayer`, бот — у всех трёх классов оружие в руках; `EQUIP_BUTTONS weapon=206 shield=306`; `RIG_FALLBACK` (rig-only сцена) тоже даёт оружие |
| `tools/SideSkinProbe.tscn` (локально) | **PASS**, 0 failures |
| 3 клиента, локальный сервер :8104 | **0 SCRIPT ERROR / Parse Error / Buffer payload full**, 0 failures у всех трёх; у host/guestA/guestB одинаковые `skins={-6:6, -5:4, -3:0}` и модели (skeleton_rogue / skeleton_warrior / human mage) |
| Покупка 105–107 | отклоняется на клиенте (`MetaProgression.buy_weapon` = false) и на сервере (тесты) |
| Магазин | 18 предметов: 9 оружия + 9 щитов; на вкладке воина 4 оружия + 9 щитов + 2 скина; маг 2 оружия; лучник 3 оружия + 2 скина |
| Экспорт-проверка `--export-pack "Web Standalone"` | в PCK 10 скелетных `character.scn` (remap) и все 18 `kaykit_weapons/*.res` |

## 4. Скриншоты

Витрина (все три дефолта Тьмы, оружие в руке):
`docs/qa-skelgear/minion_inventory.png`, `mage_inventory.png`,
`rogue_inventory.png`, `warrior_inventory.png`.

Магазин с метками:
`docs/qa-skelgear/shop_tab_0.png` (лучник), `shop_tab_1.png` (маг),
`shop_tab_2.png` (воин).

Магазин после мержа с `ui-frames` (новые карточки 3:4, одна строка, цена в
кнопке) — `merge_shop_weapons.png`, `merge_shop_shields.png`,
`merge_shop_skins.png` (1440×734), мобильные `merge_shop_*_mobile.png`
(1168×540).

Покупное снаряжение в витрине:
`warrior_skel_blade_preview.png`, `barbarian_axe_preview.png`,
`knight_2h_preview.png`, `ranger_bow_preview.png`,
`rogue_crossbow_preview.png`, `mage_staff_preview.png`.

Каждый предмет на своей модели и с замером зазора до кисти:
`docs/qa-skelgear/fit/*.png` + `fit/results.json`.

Бой, 3 клиента (skeleton mage со посохом и skeleton warrior с клинком/щитом):
`docs/qa-sideskins/net_194230-guestA_guestA_bot6_skin7_front.png`,
`..._bot-5_skin4_front.png`; JSON прогона — `docs/qa-skelgear/net3/194230_*.json`.

## 5. Мерж с ui-frames (ветка `mobile-ui`, 03.12.2026)

Влить `fix/skel-gear` поверх уже влитого `fix/ui-frames`. Конфликты были только
в двух файлах, оба сведены вручную (не деплоилось):

**`scripts/lobby.gd`** (4 хунка) — «и то, и другое»:

- `_shop_items_for()` больше не выбирает сторону: предмет берётся из записи
  каталога целиком (`kind`, `owner`, `title`/`shop_title`/`label`, `icon`,
  `unlock_id`, `rarity`, `description`), ни один id не захардкожен. Иконка
  ищется по цепочке `_weapon_card_icon()` → `card` → `icon` записи (после мержа
  каталог отдаёт PNG `gear_*_shop.png`).
- `_shop_item_label()` теперь сначала берёт готовую метку владельца (`owner` /
  `kind_label`): «Оружие · Воин Света», «Щит · Варвар (Воин Света)». Раньше
  метка выводилась из `side`, а в новом каталоге `side` нет — получилось бы
  безликое «Оружие · Воин».
- `_make_shop_card()` — раскладка `ui-frames` (крупная плитка 3:4 на всю ширину,
  `KEEP_ASPECT_COVERED` для скинов и `CENTERED` для оружия/щита), **одна**
  строка подписи `ShopSkinLabel` с ellipsis и фиксированной высотой 20/22 px,
  кнопка «Купить · 1000 ⬥» с иконкой осколка. Вариант `skel-gear` (имя + гемма
  редкости + отдельная строка цены) не взят: он давал три строки подписи и
  разные высоты карточек, а `_shop_card_metrics()` считает ровно одну строку.
- Карточка дефолтного скина: «Стандарт» / «Базовый вид» (вариант «Базовый вид
  класса» из `skel-gear` не влезал в 1168×540 — `InventoryPreviewProbe` ловил
  обрезку 161 px в 121 px).
- Подпись витрины — вариант `skel-gear`: «<Герой> · Базовый · За Тьму: <дефолт
  класса>» (`SkinCatalog.default_skin_for_class`).

**`tools/RenderShopIcons.tscn`** (add/add) — оставлен один узел и путь
`res://tools/render_shop_icons.gd` (сторона `fix/skel-gear`): именно этот
рендерер печёт `ui/shop/weapons/gear_*_shop.png`, на которые после мержа
ссылается `WeaponCatalog.ICONS` и `docs/qa-skelgear/REPORT.md`. Версия HEAD
(`RenderShopIcons.gd`) пишет `<slug>.webp`, а эти файлы после мержа не читает
никто. Дублей узлов нет.

**Проверки после мержа** (1440×734, если не указано иное):

| Проверка | Результат |
|---|---|
| `godot_console --headless --path . --quit` | exit **0**, 0 SCRIPT ERROR / Parse Error |
| `ShopCatalogProbe` 1440×734 / 1168×540 `--mobile` | `SHOP_CATALOG_FAILURES=0` |
| `ShopSkinProbe` 1440×734 / 1168×540 `--mobile` | `SHOP_SKIN_FAILURES=0` |
| `NonCombatUiProbe` 1440×734 / 844×390 `--mobile` / 1168×540 `--mobile` | `NONCOMBAT_UI_FAILURES=0` |
| `InventoryPreviewProbe` 1440×734 / 1168×540 `--mobile` | `INVENTORY_PREVIEW_FAILURES=0` |
| `SkelGearProbe` 1440×734 | `SKEL_GEAR_FAILURES=0` |
| `SideSkinProbe` (локальный прогон) | `SIDE_SKIN_PROBE_RESULT=PASS`, `failures: []` |
| `go build ./...` / `go vet ./...` / `go test ./...` | **0 / 0 / ok** (37 s) |

Скриншоты магазина после мержа: `merge_shop_weapons.png`,
`merge_shop_shields.png`, `merge_shop_skins.png`; мобильные — те же с
суффиксом `_mobile` (1168×540). На них видно: крупный арт, одна строка
(«Оружие · Воин Света», «Щит · Варвар (Воин Света)», «Скин Воина Тьмы»),
кнопка «Купить · 1000/500/5000 ⬥»; карточки в ряду одной высоты.

**Что пришлось починить кроме самих конфликтов:**

- `tools/shop_catalog_probe.gd` описывал состояние «оружия в магазине нет»
  (пустой каталог, 6 скинов 1–4/6–7). Приведён к мержу: 18 записей (9 оружия
  200–208 по 1000, 9 щитов 300–308 по 500, `owner`-метка, меш и икона грузятся),
  раскладка по классам, `ORDER = [1,2,3,4]`, 5/6/7 — бесплатные дефолты Тьмы по
  классам; добавлены проверки подписи и цены на карточке снаряжения и запрета
  покупки бесплатных дефолтов.
- `tools/shop_skin_probe.gd` — те же ожидания (4 продаваемых скина, у мага
  скинов нет, у лучника 2), число карточек на вкладке считается из каталога.
- `*.import` для 18 новых PNG отсутствовали в рабочей копии (`*.import` в
  `.gitignore`), из-за чего `WeaponCatalog` падал на `preload` — выполнен
  `godot --headless --import`. Файлы импорта не коммитятся (как и раньше).

**Осталось на потом:** в дереве лежат два рендерера иконок —
`tools/render_shop_icons.gd` (активный, PNG) и `tools/RenderShopIcons.gd`
(старый, WebP, из `feat/shop-icons`). Имена различаются только регистром, на
case-insensitive checkout (Windows/macOS) это ловушка; активный путь —
`render_shop_icons.gd`, старый файл и его `*.webp` можно удалить отдельным
коммитом.

## 6. Известные ограничения

- Покупное оружие/щит — локальная косметика: другие игроки видят классовый
  дефолт (как и раньше со скинами, репликация косметики в бэклоге).
- Двуручный лук (`bow`) продаётся только Рейнджеру (скин 3): у базового
  лучника клипы `1H_Ranged_*`, и лук в левой руке с ними читается хуже.
- Серверные цены и клиентский каталог нужно выкатывать вместе.
