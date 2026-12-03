# Тёмные скины KayKit + светлый Рейнджер — импорт и проба

Ветка: `feat/dark-skins` (worktree `C:\myGames3D\three-skies-wt-darkskins`), база `6a252d3`.
Прод, магазин, каталог скинов и сервер не трогались. Деплоя нет.

## 1. Что импортировано

| Куда | Что | Размер |
|---|---|---|
| `art/generated/skeleton_warrior/` | `rig.glb` (Skeleton_Warrior), `rig_skeleton_texture.png`, `character.tscn` | 379 КБ |
| `art/generated/skeleton_minion/` | `rig.glb` (Skeleton_Minion), текстура, `character.tscn` | 331 КБ |
| `art/generated/skeleton_rogue/` | `rig.glb` (Skeleton_Rogue), текстура, `character.tscn` | 343 КБ |
| `art/generated/skeleton_mage/` | `rig.glb` (Skeleton_Mage), текстура, `character.tscn` | 279 КБ |
| `art/generated/ranger/` | `rig.glb` (Ranger), `rig_ranger_texture.png`, `character.tscn` | 489 КБ |
| `art/generated/kaykit_anim/` | `kaykit_shared.res`, `kaykit_ranger.res` — AnimationLibrary из 76 клипов | 2,46 МБ |
| `art/generated/kaykit_weapons/` | испечённые `ArrayMesh` (.res) 14 предметов (клинок, топор, арбалет, посох, 4 щита, колчан, стрела, лук, меч, круглый щит) | 489 КБ |
| `assets/weapons/kaykit_skeletons/` | исходные gltf/bin/текстура пака Skeletons | 341 КБ |
| `assets/weapons/kaykit_adventurers/` | исходные gltf/bin/текстуры пака Adventurers (лук, мечи, щиты, посохи и т.д.) | 682 КБ |

Исходники — `C:\myGames3D\_external_assets\extracted\KayKit_Skeletons_1.1_FREE\...` и
`...\KayKit_Adventurers_2.0_FREE\...`.

Сцены повторяют схему `art/generated/warrior/character.tscn`:

```
Character (Node3D)
├── Visual (instance rig.glb, rotation 180° — как у остальных героев)
├── AnimationPlayer  (root-библиотека = kaykit_shared.res / kaykit_ranger.res)
└── Visual/Rig_Medium/Skeleton3D/
    ├── handslot_r (BoneAttachment3D, bone_name = "handslot.r")
    │   └── 1H_Sword / 1H_Crossbow / 1H_Wand / ...
    └── handslot_l (BoneAttachment3D, bone_name = "handslot.l")
        └── Spike_Shield / Bow
```

Узел `AnimationPlayer` назван именно так: `hero.gd::_find_animation_player()` ищет
`AnimationPlayer` по имени, иначе модель молча остаётся без анимаций (на этом
сломался первый прогон пробы — 0 клипов).

## 2. Скелет и анимации

### Источник клипов

Важное расхождение с брифом: **в GLB пака Adventurers (Knight/Rogue/Mage, Ranger)
0 анимаций** — это проверено и по сырому glTF (`animations: []`), и после импорта
в Godot (`AnimationPlayer` отсутствует). 76 клипов лежат в уже импортированном
`art/generated/warrior/rig.glb` — это тот же KayKit `Rig_Medium`, но с 18
дополнительными IK/control-костями (41 кость против 23).

Проверка совместимости (не на веру): rest-позы 23 деформирующих костей в
`warrior/rig.glb` и в `Skeleton_Warrior.glb` совпадают точно —
`dpos = 0.0000`, `dang ≤ 0.06°`, `dscale = 0.0000` для всех 23 костей.
Поэтому клипы переносятся как есть, без ретаргета.

### Как собрана библиотека

`tools/build_kaykit_assets.gd` (запуск:
`godot_console --path . --headless --script tools/build_kaykit_assets.gd`):

1. Берёт 76 `Animation` из `warrior/rig.glb`.
2. Переписывает путь трека `Rig/Skeleton3D:<bone>` →
   `Visual/Rig_Medium/Skeleton3D:<bone>` (имя узла скелета в новой сцене).
3. Выбрасывает треки 18 IK/control-костей (`kneeIK.*`, `handIK.*`, `heelIK.*`,
   `control-*-roll.*`, `elbowIK.*`, `IK-*`) — всего 2128 треков, ~28 на клип;
   остаётся ~29 треков на 23 деформирующие кости.
4. Сохраняет `kaykit_shared.res`.
5. Для Рейнджера делает `kaykit_ranger.res`: те же 76 клипов, но
   `1H_Ranged_Aiming/Shoot/Shooting/Reload` заменены копиями `2H_Ranged_*`
   (лук — двуручный, тетиву тянет правая рука). Длительность
   `1H_Ranged_Aiming` у Рейнджера = 1.60 с (как у 2H), у остальных — 1.07 с.

### Проверка привязки через сам `hero.gd`

Проба создаёт `HeroUnit`, подменяет только `_load_model()` (probe-скрипт
`tools/dark_skin_hero_unit.gd`, в игре не используется) и вызывает настоящие
`setup()` → `_build_visual()` → `_apply_gear_selection()` → `_play_anim()`.
Результат `hero._resolve_anim(key)` для каждой сцены:

| Ключ | Warrior/Minion | Mage | Rogue/Ranger |
|---|---|---|---|
| idle | Idle | Idle (в бою Spellcasting) | Idle |
| walk | Walking_A | Walking_A | Walking_A |
| run | Running_A | Running_A | Running_A |
| attack | 1H_Melee_Attack_Chop | 1H_Melee_Attack_Chop | 1H_Melee_Attack_Chop |
| aim | Spellcast_Shoot | Spellcast_Shoot | 1H_Ranged_Aiming |
| cast | Spellcast_Long | Spellcast_Long | 1H_Ranged_Aiming |
| 1h_ranged_shoot | 1H_Ranged_Shoot | 1H_Ranged_Shoot | 1H_Ranged_Shoot |
| spellcast_shoot | Spellcast_Shoot | Spellcast_Shoot | Spellcast_Shoot |
| death | Death_A | Death_A | Death_A |

Пустых значений нет. `2H_Melee_Attack_Slice/Chop` тоже есть — для воина с
двуручным оружием.

## 3. Оружие

Меши оружия испечены в `ArrayMesh` (.res), чтобы узел назывался слотом из
`hero.gd::GEAR_NAMES` (`1H_Sword`, `Spike_Shield`, `1H_Crossbow`, `1H_Wand`):
`hero.gd` скрывает/показывает снаряжение по имени `MeshInstance3D`, а инстанс
`.gltf` даёт дочерний меш с чужим именем. Крепление — `BoneAttachment3D` на
`handslot.r`/`handslot.l`, `bone_name` (без `bone_idx`: у Skeletons и
Adventurers разный порядок костей, имя надёжнее).

| Персонаж | Правая рука (`handslot.r`) | Левая (`handslot.l`) |
|---|---|---|
| Skeleton Warrior | `Skeleton_Blade` → `1H_Sword` | `Shield_Large_A` → `Spike_Shield` |
| Skeleton Minion | `Skeleton_Axe` → `1H_Sword` | `Shield_Small_A` → `Spike_Shield` |
| Skeleton Rogue | `Skeleton_Crossbow` → `1H_Crossbow` | — |
| Skeleton Mage | `Skeleton_Staff` → `1H_Wand`, поворот +90° по Z | — |
| Ranger | — | `bow_withString` → `Bow` |

Проверка «оружие в руке» (проба, поза Idle): зазор между AABB меша и мировой
точкой `handslot.*` — 0.000 м у всех пяти, `gear=ok`. Посох без поворота лежал
горизонтально (кость кисти в Idle направляет +Y вперёд); +90° по Z ставит его
вертикально. Лук посажен на левую руку, потому что `2H_Ranged_*` анимируют
левую как руку с луком, а правую — как руку, тянущую тетиву; на скриншоте Рейнджер
держит лук в вынесенной руке и тянет тетиву.

## 4. Проба

```
godot_console --path . tools/DarkSkinProbe.tscn
```

Для каждого персонажа: загрузка сцены → поиск `Skeleton3D` (23 кости) и
`AnimationPlayer` (76 клипов) → проигрывание клипов с 8 замерами позиции
костей (`hips`, `chest`, `head`, `hand.r`, `handslot.r`, `foot.l`, `foot.r`)
относительно кадра 0 → скриншот → общий контактный лист.

Максимальное смещение кости за клип:

| Персонаж | Idle | Walking_A | Running_A | Атака | Смерть |
|---|---|---|---|---|---|
| skeleton_warrior | 0.023 | 0.544 | 0.594 | 0.496 (`1H_Melee_Attack_Chop`), 0.422 (`2H_Melee_Attack_Slice`) | 1.609 |
| skeleton_minion | 0.024 | 0.543 | 0.594 | 0.496 (`1H_Melee_Attack_Chop`) | 1.610 |
| skeleton_rogue | 0.024 | 0.544 | 0.594 | 0.714 (`1H_Ranged_Aiming`), 0.710 (`1H_Ranged_Shoot`) | 1.608 |
| skeleton_mage | 0.023 | 0.543 | 0.593 | 0.495 (`1H_Melee_Attack_Chop`), 0.527 (`Spellcast_Shoot`), 0.965 (`Spellcast_Raise`) | 1.611 |
| ranger | 0.024 | 0.543 | 0.593 | 0.495 (`1H_Melee_Attack_Chop`), 0.352 (`2H_Ranged_Aiming`, он же алиас `1H_Ranged_Aiming`) | 1.611 |

Idle двигает меньше (это стойка), но 5 костей из 7 всё равно смещаются —
скелет живой, треки реально привязаны. Полные данные, включая длительности и
число движущихся костей: `docs/qa-darkskins/probe_results.json`.

Интеграция через `HeroUnit` (настоящий `setup()` + `_play_anim("attack")`):
у всех пяти `animate_player=true`, `current_anim="idle"`, кисть в атаке
проходит 0.41–0.50 м, `gear=ok`, `ok=true`. Fit scale: warrior 0.830,
minion 0.993, rogue 0.932, mage 0.817, ranger 0.945.

Скриншоты: `skeleton_warrior.png`, `skeleton_minion.png`, `skeleton_rogue.png`,
`skeleton_mage.png`, `ranger.png`, общий лист `contact_sheet.png`.

## 5. Гейты

| Проверка | Результат |
|---|---|
| `godot_console --path . --headless --quit` | exit 0, `SCRIPT ERROR` = 0, `Parse Error` = 0 |
| `godot_console --path . tools/DarkSkinProbe.tscn` | exit 0, `DARKSKIN_PROBE_DONE`, все 5 персонажей `ok` |
| Сервер (`go build/vet/test`) | не запускался — серверный код и `server/` не менялись |

## 6. Что осталось и известные ограничения

1. **Маг в живой игре держит деревянный посох.** В `hero.gd` для `MAGE` с
   `weapon_id == 0` жёстко скрывается всё встроенное снаряжение и вешается
   внешний `MAGE_STANDARD_STAFF_ID = 6`. Костяной посох (`1H_Wand`) есть в сцене
   и виден в пробе, но в бою будет скрыт. Нужно решение на шаге каталога
   (исключение для скина или свой посох у скина), не менял намеренно.
2. **Лук Рейнджера не привязан к слоту.** Узел называется `Bow` (не из
   `GEAR_NAMES`), поэтому `_keep_fairy_crossbows_right_hand()` его не переносит
   в правую руку, но и логика «скрыть при внешнем оружии» на него не действует:
   при экипировке магазинного оружия лук останется и добавится второе оружие.
   На шаге каталога решить класс Рейнджера и слот оружия.
3. **Масштаб.** `_fit_model` тянет модель до 2.15 м по AABB: у новых скинов
   fit 0.817–0.993, у текущих warrior 0.626 / mage 0.776 / fairy 0.983, то есть
   тёмные скелеты на 10–25 % крупнее нынешнего воина. Нужен либо пер-скин scale,
   либо правка подгонки на шаге каталога.
4. **Щит висит на кисти**, а не притянут к предплечью — так устроен пак; при
   желании лечится локальным offset'ом в `character.tscn`.
5. В GLB Adventurers нет клипов, поэтому единственный источник анимаций —
   `warrior/rig.glb`. Если появится обновлённый пак с клипами, `build_kaykit_assets.gd`
   можно переключить на него одной константой.
6. `.import`-файлы в проекте в `.gitignore`; `.res`-библиотеки ссылаются на
   текстуры по пути+UID. На чистом клоне Godot переимпортирует текстуры —
   ожидаемо может быть предупреждение о смене UID с фолбэком по пути. Проверить
   на первой сборке CI.
7. В `SkinCatalog`, магазин, цены и сервер скины **не добавлялись** — это
   следующий шаг.

## 7. Как воспроизвести

```
godot_console --path . --headless --import
godot_console --path . --headless --script tools/build_kaykit_assets.gd
godot_console --path . tools/DarkSkinProbe.tscn
godot_console --path . --headless --quit
```
