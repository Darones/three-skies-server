# Короткий лук удалён; покупка оружия скрыта полностью

Ветка: `feat/remove-short-bow` (worktree `C:\myGames3D\three-skies-wt-removebow`).
Продакшн не трогали, деплоя не было.

## 1. Что удалено и что скрыто

### Короткий лук (id 5) — удалён из игры
- `scripts/weapon_catalog.gd`: запись `5: {...}` убрана из `ITEMS`, `5` убран из `ORDER`.
- `server/main.go`: `5: 100` убран из `weaponPrices`.
- `server/moderation_page.go`: метка `5: 'Короткий лук'` убрана из админ-страницы.
- `tools/viewer/index.html`: строка id 5 убрана из просмотрщика моделей.
- `tools/weapon_tuner.gd`: удалена запись `fairy_short_bow` (её модель остаётся у id 13).
- Пробы: `5` убран из списков `unlocked_weapons`, `equipped_weapons.fairy = 5`
  заменён на `13` (та же модель) в `barbarian_axe_probe`, `icon_trim_probe`,
  `legend_axe_lobby_probe`, `legend_shop_probe`.
- `server/vk_auth_test.go`: в `TestSplitUnlockedItems` id 5 заменён на живой 6.

### Покупка любого оружия скрыта полностью (1–17)
- `scripts/weapon_catalog.gd`: у всех записей 1, 2, 3, 4, 6, 7, 8, 9, 10, 11,
  12, 13, 14, 15, 16, 17 стоит `"shop_enabled": false`. Записи и модели
  **не удалены** — купленное по-прежнему надевается и видно в инвентаре.
- `scripts/lobby.gd`:
  - вкладка героя, у которой нечего продавать, скрывается
    (`ShopHeroTab*`), поэтому пустая вкладка мага скрыта целиком;
  - `_select_shop_hero()` не даёт выбрать пустую вкладку (в том числе из кода);
  - `_refresh_shop()` сам переходит на первую непустую вкладку;
  - подпись магазина: «Скины надеваются в инвентаре».
- `server/main.go`: в `weaponPrices` остались только скины `101` и `102`
  (по 5000). Вынесена `validWeaponPurchase()`, которая отклоняет любой id
  оружия до похода в БД; `handleBuyWeapon` отвечает `Invalid purchase`.

## 2. Что осталось и почему

- **id 13 «Лук охотницы»** — остаётся наградой; использует ту же модель
  `short_bow_model.glb` и иконку `short_bow.png`, поэтому файлы модели/иконки
  и прогрев в `scripts/warmup_flow.gd` не тронуты.
- **id 6** — дефолтный посох мага: `HeroUnit.MAGE_STANDARD_STAFF_ID = 6`
  (`scripts/hero.gd:290`). Удалять нельзя, запись сохранена.
- **id 7** — `HeroUnit.SKIN_FALLBACK_BLADE_ID = 7` (`scripts/hero.gd:285`),
  визуальный фолбэк клинка. Запись сохранена.
- **Скины 101/102** — покупка идёт через тот же `/buy_weapon`
  (`SkinCatalog.unlock_id` = 100 + id), цены 5000 и `SkinCatalog` не менялись.
- **Старые сейвы**: `MetaProgression._valid_weapon_id()` возвращает 0 для
  неизвестного id, поэтому `equipped_weapons.fairy = 5` безопасно
  откатывается на стандартное оружие; серверный профиль фильтрует неизвестные
  id в `_on_profile_loaded`. Клиентское `buy_weapon()` для 5 возвращает false.
- **Награды/квесты**: id 5 нигде не выдаётся наградой и не зашит в квестах
  (награда из этой ветки — id 13 «Лук охотницы», он остаётся).

## 3. Доказательства

### Godot: проект грузится без ошибок
`godot_console --path . --headless --quit` → **exit 0**, `SCRIPT ERROR` — 0.
Полный лог: `docs/qa-removebow/godot_quit.log`.

### Каталог, магазин и откат сейва
`godot_console --path . --headless tools/ShopCatalogProbe.tscn` → **exit 0**,
`SHOP_CATALOG_FAILURES=0`. Проверено:
- id 5 нет в `ITEMS` и `ORDER`; id 13 и его модель/иконка на месте;
- у всех 1–17 `shop_enabled == false`, записи живы;
- `item_ids_for_class(0/1/2)` пусты — оружия в магазине нет;
- скины остались: воин `[1]`, охотница `[2]`, у мага скинов нет;
- купленные 4, 6, 7, 13 проходят `_valid_weapon_id` и надеваются;
- `equipped_weapons.fairy = 5` → `get_equipped_weapon("fairy") == 0`;
- UI-часть (headless): 0 карточек `ShopCard_weapon*` на всех вкладках,
  вкладки Охотницы и Воина видны, пустая вкладка Мага скрыта и не выбирается,
  карточки скинов 1 и 2 на месте.
Полный лог: `docs/qa-removebow/shop_catalog_probe.log`.
Дополнительно `godot_console --path . --headless tools/ShopSkinProbe.tscn` →
`SHOP_SKIN_FAILURES=0`: по одной карточке скина на вкладках Охотницы и Воина,
вкладка Мага скрыта и не выбирается, карточек оружия нет
(`docs/qa-removebow/shop_skin_probe.log`).

### Покупка: оружие — отказ, скины — работают
`go build ./...`, `go vet ./...`, `go test -count=1 ./...` → **0**.
Тесты: `TestWeaponPricesCatalogue` (в продаже только 101/102),
`TestWeaponPurchaseValidation` (любой id 1–17, в т.ч. 5, отклоняется; 101/102
за 5000 принимаются, неверная цена — нет), `TestSkinPrices`.
Лог: `docs/qa-removebow/go_test.log`.

### Сквозная покупка скина через реальный путь клиента
`python tools/shop_buy_stub.py` + `godot_console --path . --headless
tools/LegendShopProbe.tscn` → `LEGEND_SHOP_FAILURES=0`, exit 0:
0 карточек оружия на всех вкладках, вкладка Мага скрыта, скины 1 и 2
покупаются (списывается ровно 5000, повторное нажатие не списывает),
купленные оружия 4/6/7/13 остаются в инвентаре.
Лог: `docs/qa-removebow/legend_shop_probe.log`.
Примечание: в этом логе есть `SCRIPT ERROR` из
`MetaProgression._flush_pending_match_rewards()` (`String(bool)`) — это
**пре-существующая** ошибка, срабатывающая только при наличии pending-награды
в локальном сейве; файл `MetaProgression.gd` в этой ветке не менялся.

## 4. Что проверить в живой игре

1. Магазин: во вкладках Охотницы и Воина только скины, ни одной карточки
   оружия; вкладки Мага нет; стрелки страниц не показывают пустых страниц.
2. Купить скин (5000) — списывается ровно 5000, карточка становится «Куплено»,
   скин надевается в инвентаре.
3. Инвентарь: ранее купленные топор/меч/посох/луки видны и надеваются,
   у мага по умолчанию деревянный посох (id 6).
4. Старый сейв с `equipped_weapons.fairy = 5`: при входе охотница с
   стандартным арбалетом, без ошибок; «Лук охотницы» (13) надевается.
5. API: POST `/buy_weapon` с `weapon_id` 1–17 → `400 Invalid purchase`;
   с 101/102 и `cost = 5000` → успех.

## 5. Изменённые файлы

- `scripts/weapon_catalog.gd`, `scripts/lobby.gd`
- `server/main.go`, `server/main_test.go`, `server/moderation_page.go`,
  `server/vk_auth_test.go`
- `tools/shop_catalog_probe.gd` + `tools/ShopCatalogProbe.tscn` (новые)
- `tools/legend_shop_probe.gd`, `tools/shop_skin_probe.gd`,
  `tools/shop_layout_probe.gd`, `tools/inventory_preview_probe.gd`,
  `tools/shop_flow_probe.gd`, `tools/shop_buy_stub.py`
- `tools/barbarian_axe_probe.gd`, `tools/huntress_skill_probe.gd`,
  `tools/icon_trim_probe.gd`, `tools/legend_axe_lobby_probe.gd`,
  `tools/legend_lobby_probe.gd`, `tools/noncombat_ui_probe.gd`,
  `tools/shop_plate_probe.gd`, `tools/skills_line_probe.gd`,
  `tools/touch_scroll_probe.gd`
- `tools/viewer/index.html`, `tools/weapon_tuner.gd`
