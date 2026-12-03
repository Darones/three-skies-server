# Скины KayKit в каталоге, магазине, инвентаре и прогреве

Ветка `feat/dark-skins`, worktree `C:\myGames3D\three-skies-wt-darkskins`.
База — `8ab9efd` (импорт моделей). Прод не трогали, деплоя нет.

## 1. Каталог (`scripts/skin_catalog.gd`)

Добавлены пять скинов, ids 3–7. Старые 1–2 не менялись, кроме метки `label`
(для единообразия карточек) и поля `weapon_slot`.

| id | Класс | Имя | Метка | Цена | Модель |
|---|---|---|---|---|---|
| 1 | Воин | Варвар | Скин Легенды · Воин | 5000 | `warrior_barbarian` |
| 2 | Лучник | Охотница в капюшоне | Скин Легенды · Лучник | 5000 | `fairy_hooded` |
| 3 | Лучник | Рейнджер | Скин Света · Лучник | 5000 | `ranger` |
| 4 | Воин | Скелет-воин | Скин Тьмы · Воин | 5000 | `skeleton_warrior` |
| 5 | Воин | Скелет-миньон | Скин Тьмы · Воин | 1500 | `skeleton_minion` |
| 6 | Лучник | Скелет-разбойник | Скин Тьмы · Лучник | 5000 | `skeleton_rogue` |
| 7 | Маг | Скелет-маг | Скин Тьмы · Маг | 5000 | `skeleton_mage` |

Поля нового скина:

* `model` — `character.tscn` из импорта;
* `default_gear` и `legendary_gear` — слот оружия, который уже есть в сцене
  (`1H_Sword`/`Spike_Shield`, `1H_Crossbow`, `1H_Wand`, `Bow`);
* `weapon_slot` — тот же слот отдельным полем (метаданные и проверка пробы);
* `native_weapon: true` — у скина своё оружие в сцене (см. п. 3);
* `fit_scale: 0.626` — масштаб как у базового воина (см. п. 4);
* `label` — метка для карточки магазина, строки инвентаря и подписи 3D-витрины;
* `card`/`icon` — карточка 3:4 и квадратная иконка (иконка — лицо класса,
  карточки отрендерены из самих моделей, см. п. 5).

`ORDER` теперь `[1..7]`, `items_for_class` даёт 3 воина, 1 мага, 3 лучника —
вкладки магазина не пустые.

## 2. Сервер (`server/main.go`)

`weaponPrices` содержит только скины: 101–107 (105 — 1500, остальные 5000).
Ни одного оружейного id 1–17 в карте нет, поэтому `/buy_weapon` отвечает
`400 Invalid purchase` на любое оружие.

Хелпер, который использует обработчик покупки:

```go
func validWeaponPurchase(weaponID, cost int) (int, bool) {
	price, forSale := weaponPrices[weaponID]
	if !forSale || cost != price {
		return 0, false
	}
	return price, true
}
```

`handleBuyWeapon` проверяет `!validPurchase`. Повторная покупка идемпотентна:
если id есть в `unlocked_weapons`, обработчик отвечает `success` с текущим
балансом и не списывает второй раз.

Тесты (`server/main_test.go`):

* `TestSkinPrices` — 101–107, 105 = 1500;
* `TestSkinPurchaseIdsAreKnown` — 103–107 есть в карте, проходят
  `validWeaponPurchase` по своей цене и не проходят по чужой; 108 отклоняется;
* `TestSkinPurchaseIsIdempotent` — `containsWing`/`appendWing`: после покупки
  повторный запрос видит владение и не списывает.

Клиент: `SkinCatalog.is_unlock_id(103..107)` → true (100 + id), `MetaProgression.
buy_skin` отправляет `buy_weapon_server` с `unlock_id` и ценой; локальный гейт
блокирует второй запрос, пока первый в полёте.

## 3. `hero.gd`

* `GEAR_NAMES` + `"Bow"` — лук Рейнджера стал полноценным слотом скина.
  Ориентация меша исправлена в `art/generated/ranger/character.tscn`
  (`Bow.rotation.z = -90°`): тетива к стрелку, створ вперёд.
* Внешний посох мага удалён вместе с `MAGE_STANDARD_STAFF_ID`: при
  `weapon_id == 0` маг показывает риговую `1H_Wand`, скелет-маг — свой
  костяной посох из сцены скина (проверено на витрине инвентаря,
  `inventory_class_1_desktop.png`).

## 4. Масштаб

`_fit_model` при наличии `fit_scale` у скина:

* масштаб = `fit_scale` (0.626, как у базового воина), а не `2.15 / AABB`;
* низ считается по мешам тела (`_node_aabb(holder, false)` пропускает меши под
  `BoneAttachment3D`), поэтому посох/лук не поднимают модель над полом;
* `holder.position.y = -body_bottom * factor`, ступни на полу.

Проба проверяет по каждому из 3–7: `model_fit_scale == 0.626` и низ тела
`0.000` м. Оружие в некоторых позах может касаться пола (лук в стойке),
это отдельная косметика, не масштаб.

## 5. Магазин, инвентарь, витрина

* `lobby.gd::_shop_items_for` пробрасывает `label`; карточка скина рисует
  метку над строкой «Имя · Скин · Цена» (`ShopSkinLabel`), цвет метки —
  золотой для Света, лиловый для Тьмы.
* Строка инвентаря показывает `label` вместо тира (`SkinCard<id>`).
* Подпись 3D-витрины (`_refresh_preview_caption`) показывает `label`
  («Скин Тьмы · Маг»); сама витрина — настоящий `HeroUnit` с надетым скином,
  его оружием и позой класса.
* Карточки 3:4 для ids 3–7 отрендерены из моделей скриптом
  `tools/skin_card_render.gd` (`tools/SkinCardRender.tscn`) в
  `ui/skins/skin_<id>.png` (384×512): та же поза и тот же масштаб, что в игре.
  Для старых 1–2 остались нарисованные webp.

## 6. Прогрев

`scripts/warmup_flow.gd`:

* `PROP_SCENES` дополнен испечёнными мешами оружия скинов:
  `blade.res`, `shield_large_a.res`, `axe.res`, `shield_small_a.res`,
  `crossbow.res`, `staff.res`, `bow_string.res`;
* `_warm_props` теперь рисует и `Mesh`-ресурс (обёртка `MeshInstance3D`), а не
  только `PackedScene`, иначе материал и текстура меча не компилировались;
* скины в прогреве подхватываются автоматически: `_hero_scene_paths` читает
  `SkinCatalog.ORDER` и добавляет все `model`.

## 7. Пробы

Все запускались вживую (окно 1440×734), результат — 0 fail:

| Проба | Команда | Итог |
|---|---|---|
| `ShopCatalogProbe` | `godot_console --path . tools/ShopCatalogProbe.tscn -- --layout=1440x734` | `SHOP_CATALOG_FAILURES=0` |
| `ShopSkinProbe` | `godot_console --path . tools/ShopSkinProbe.tscn -- --layout=1440x734` | `SHOP_SKIN_FAILURES=0` |
| `InventoryPreviewProbe` | `godot_console --path . tools/InventoryPreviewProbe.tscn -- --layout=1440x734` | `INVENTORY_PREVIEW_FAILURES=0` |
| `DarkSkinProbe` | `godot_console --path . tools/DarkSkinProbe.tscn` | `DARKSKIN_PROBE_DONE`, 5/5 `ok` |
| Прогрев | `godot_console --path . tools/WarmupProbe.tscn -- --layout=1440x734 --budget=12` | `WARMUP_FAILURES=0` |

`ShopCatalogProbe` (новый) проверяет: состав каталога и классы, цены, метки,
`weapon_slot` и наличие этого меша в сцене, 23 кости и 76 клипов, масштаб и
ступни на полу, `is_unlock_id(103..107)`, постановку покупки в очередь и
отсутствие второго запроса, 7 карточек скинов в магазине с меткой и ценой,
отсутствие смешения skin/weapon id, непустые вкладки инвентаря по классам.

Про «7 карточек скинов, 0 оружия»: после мержа с `feat/remove-short-bow`
каталог оружия пуст (`scripts/weapon_catalog.gd`: `ITEMS = {}`, `ORDER = []`),
поэтому в магазине только скины, а сервер отклоняет любую покупку оружия
(`Invalid purchase`). Базовый маг держит встроенную `1H_Wand` из своего рига
(внешний посох id 6 удалён), скелет-маг — свой костяной посох; у варвара —
топоры его рига (id 7 как фолбэк больше не нужен). Карточка героя в лобби
показывает имя надетого скина и класс («Рейнджер» / «Лучник»), витрина
инвентаря — то же имя. Скриншоты: `hero_card_ranger.png`,
`hero_card_skeleton_rogue.png`; лук Рейнджера — `ranger.png`,
`ranger_shoot.png` (тетива к стрелку, створ вперёд; `DarkSkinProbe` проверяет
`BOW_AIM dot ≥ 0.6`).

Скриншоты в `docs/qa-darkskins/`:

* `shop_tab_0_skins_desktop.png`, `shop_tab_1_skins_desktop.png`,
  `shop_tab_2_skins_desktop.png` — карточки скинов с метками и ценами;
* `shop_tab_0_desktop.png`, `shop_tab_1_desktop.png`, `shop_tab_2_desktop.png` —
  вкладки целиком;
* `inventory_class_0_desktop.png`, `inventory_class_1_desktop.png`,
  `inventory_class_2_desktop.png` — инвентарь с 3D-витриной, метками и
  надетым скином (скелет-воин, скелет-маг с костяным посохом, Рейнджер с луком).

## 8. Гейты

| Проверка | Результат |
|---|---|
| `godot_console --path . --headless --quit` | exit 0, без SCRIPT ERROR |
| `go build ./...` | exit 0 |
| `go vet ./...` | exit 0 |
| `go test -count=1 ./...` | `ok three-skies-server 34.9s` |

## 9. Что проверить в игре

1. Магазин → вкладки «Охотница», «Маг», «Воин»: у воина 3 скина, у лучника 3,
   у мага 1; метки «Скин Света/Тьмы · …», цены 5000, у миньона 1500.
2. Купить 103–107 (проверить, что списание ровно один раз; повторный клик по
   «Куплено»/повторный запрос не списывает).
3. Инвентарь: надеть Рейнджера (лук в левой руке, стойка 2H), Скелета-мага
   (костяной посох, а не деревянный), Скелета-воина/миньона (клинок+щит/топор+щит).
4. Бой: размер скелетов и Рейнджера совпадает с базовым воином, ступни на полу;
   смерть/атака/бег проигрываются (общая библиотека 76 клипов).
5. Прогрев: первый спавн скина в матче без «залипания» на компиляции материала
   (в логе `WarmupFlow` `props_warmed` вырос на 7).
