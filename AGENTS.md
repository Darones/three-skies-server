<!-- summer-engine:start. summer setup updates only this block; write your own notes outside it. -->
# Summer Engine game

This is a game made with Summer Engine, the game engine built for AI. Game code is GDScript (`.gd`), scenes are `.tscn`, resources are `.tres`, and `project.godot` is the project file.

## First game: make it look finished

People judge Summer by the first frame of their first game, so make it look finished even when they ask for a quick prototype. Keep the features they asked for and raise the look:
- sky and sun with shadows, tonemapping, a little fog;
- a texture on every surface, and real models for the player, characters and main props (the starter project and the Summer asset library first), never capsules or boxes as final art;
- one colour palette and a styled UI font.
Before you say it is ready, play it and look at a screenshot of the running game, not the editor: the editor shows a preview sky and sun that the game does not have.

## How to work on it

- Write GDScript (`.gd`) files directly. Create and change scenes and import assets through Summer while Summer Engine has the project open: it imports new files, and the editor rewrites `.tscn` files when it saves, so hand edits to an open scene get lost.
- With Summer's MCP server, use the `summer_*` tools; `summer_get_project_context` tells you which project you are connected to. Without it, run the same operations as `summer` commands in the shell (the `summer-cli` skill). If `summer` is missing or older than 4.0, use `npx -y summer-engine@latest` in its place.
- Summer's skills teach each part of a game. `npx -y summer-engine@latest setup <agent> --yes` installs them for your agent (add `--cli` for no MCP server). Start with `using-summer`, and find the right one with `summer docs search --query "<the task>"`.
- `.summer/` is the project's memory: `GameSoul.md` says what the game is, `memory/` holds the decisions to keep. Read them before you change the game's look, sound or story.
- Check your own work: script errors, a screenshot, a play run. Ask the person to play only for feel and fun.

## The five commands

1. `summer run .` opens the project in Summer Engine. An agent's run stays in the background.
2. `summer engine get-project-context` (MCP: `summer_get_project_context`) reads the project, its main scene and the engine version. Run it first.
3. `summer engine play`, then `summer engine get-diagnostics` (MCP: `summer_play`, `summer_get_diagnostics`), runs the game and reads its errors. `summer engine stop` (`summer_stop`) ends it.
4. `summer engine screenshot` (MCP: `summer_screenshot`) saves an image of the editor or the running game. Open its `localPath` to look.
5. `summer ops search "<what you want>"` (MCP: `summer_search`) finds any other operation. Run it as `summer <area> <action>` (MCP: `summer_call`), with `--dry-run` first for a change.

## Publishing

The `publish-your-game` skill has the steps; `summer ops search "publish my game"` finds each operation. Going live needs the game owner's yes. A game goes live as soon as Summer's automated checks pass; Summer's staff review it after it is live, so never tell anyone to wait for a review.
<!-- summer-engine:end -->

---

# Состояние проекта «Небесные осколки» (three-skies)

Обновлено: **04.12.2026, день**. Это память для следующих сессий: читать до
любых правок. Актуальное состояние — в блоке ниже; дальше по файлу идёт
история решений и цифр (30.11–03.12).

## Состояние проекта — 04.12.2026

- **Прод:** `https://three-skies-server.relaxdev.ru/game/`, единственный PCK
  **39 221 908** байт, `mainPack = index.pck`, `Range: bytes=0-1023` → **206**,
  `/health` ok (`database=ok`, `live_matches=0`, `online_players=0`).
  Деплой — **`1a9fe06`** (`three-skies-ads-deploy`), исходники — **`ec3dbc5`**
  (`mobile-ui`). PCK 04.12 12:48, прод перезапущен после деплоя.
  (В сообщении деплоя указан старый размер 39 216 868 — фактический файл на
  проде и в HTML 39 221 908, проверено `Content-Length`/`fileSizes`.)
- **Задеплоено 04.12 (батч стабилизации после багов 03.12):**
  - **Зависание ОК** (`Uncaught RangeError: Maximum call stack size exceeded`
    после каста `shadow_assassin`) — рекурсия haptics/VK Bridge разорвана:
    провайдеры дёргают мотор напрямую + re-entrancy guard.
  - **Вечный коннект/resume** — resume только по явному запросу при join,
    обработка серверной ошибки и таймаут join; «Подключаемся к серверу…»
    больше не висит вечно, загрузка не стоит на «0/6».
  - **Репликация VFX и звука скиллов** — 9 скиллов; касты, удары, смерти и
    Оболочка видны/слышны наблюдателям, а не только симулятору.
  - **Звук при сворачивании** — единственный владелец Master-mute, возврат
    звука по фокусу (убрана гонка blur/mute); звук стана воина слышен.
  - **Косметика других игроков** — два слота скина (свет/тьма), репликация
    `skin_id/weapon/shield`; анимация бега ботов и бафов (благословение,
    крит-баф) воспроизводится союзникам.
  - **Щадящий режим ботов:** 1–5 матчей `rookie` (−50 % урона, медленнее,
    скиллы ~25 %), 6–10 `novice` (−25 %, ~55 %), 11+ `normal` (полные).
  - **Магазин:** 3 карточки в ряд, центрирование, размер карточек не
    «раскачивается» при листании; каталог оружия/щитов фильтруется по скину.
  - **Инвентарь:** выбор героя (Выбрать/Надеть) + фильтр оружия и щитов по
    скину, синхронизация выбора с лобби, подписи (класс/скин/сторона).
  - **Бой и поиск:** ростер поиска ×1.5, инвиз в кустах радиус 3 м, конус
    автоприцела 90°, прогрев скинов 5/6/7 вместе с оружием и щитами.
  - **Заставка запуска** — скелеты против героев.
  - **Вес PCK:** 45 484 664 → **39 221 908** (из сборки исключены мёртвые и
    дублирующиеся текстуры оружия и веб-ассеты).
- **В работе, в прод ещё не попало (рабочее дерево 04.12, 13:26–13:44):**
  финальные правки каталога магазина — арбалет 202 только светлым лучникам,
  лук Рейнджера 203 и костяной посох 207 **не продаются**, хват посоха мага
  204; правки `server/ws.go` (благословение от мёртвого хоста через живую
  фею). На момент записи **не закоммичено и не задеплоено** — коммит/деплой
  делает оркестратор; после сборки сверить PCK и `fileSizes` в HTML.
- **Открытые риски (не блокеры):** `/ok/pay` без проверки подписи и `/auth/ok`
  по `ok_user_id` оставлены до прохождения модерации ОК (решение владельца,
  чинить сразу после); `/match_reward` доверяет клиентским XP (есть кап);
  реальные устройства VK/OK/Пикабу после этого батча не перепроверены.
- **Правила:** сначала лог/скриншот/цифра — потом правка; ботов, баланс и
  композицию, которую не просили, не менять; один редактор на файл; все ответы
  и вопросы — по-русски, в чат только итог.

---

## История (30.11–03.12): решения, цифры, старые деплои

Ниже — история; не считать её текущим состоянием. Актуальное — в блоке выше.

### 01.12: два бага прода, закрыты (архив, задеплоено)

- **«У всех встают боты» после ухода хоста.** Сервер при разрыве сокета хоста
  сразу двигает роль (`host_changed`), а `bot_roster` шлёт только после grace
  (60 с); всё окно ботов не симулировал никто. Фикс —
  `_queue_known_bots_for_adoption()` (`game.gd`): новый хост строит ботов из
  ростера `match_start` (id/class/team/slot) + живых снапшотов марионеток
  (позиция/поворот/HP, включая ботов-замен), по одному за кадр (~250 мс на
  трёх), затем шлёт `bot_states`, сервер релеит. Поздний roster до-добавляет
  замену слота ушедшего.
- **`Buffer payload full! Dropping data`** — это входящий `PacketBuffer` Godot,
  не исходящий: скрытая вкладка держит rAF, 64 КБ ≈ 5 с релея. Фикс:
  `inbound_buffer_size` 64 КБ → 1 МБ + `max_queued_packets` 16384; единый
  12 Гц тик (`state` + `bot_states` в одном кадре); optional-трафик не шлётся
  при скрытой вкладке и при backlog ≥ 32 КБ; `attack_intent` дедуплицируется
  (одинаковый target|skill|source в 60 мс).
- **Проверка:** 3 headless-клиента против локального Go-сервера
  (`tools/net_left_probe.gd`, `docs/qa-net-left/`): боты проходят 11–30 м за
  5 с после `host_changed`, дропов 0. Логи `[NET] tx rate=… buffered=…`,
  `[BOT] id=… ai=on/off moved=…m`.

## 30.11 ВЕЧЕР — СТОП. НОВЫЙ ЧАТ. Что сломано и что делать

Пользователь недоволен результатом дня и начинает новый чат. Ниже — честное
состояние, чтобы не гадать.

### Что сейчас в проде (факт)

- PCK **32 846 512**, `mainPack = index.pck`, range 206, `/health` ok.
- Исходники `mobile-ui`: `895bbcd` + доки `d9106b5`; deploy `main` `f7aa908`.
- В этой сборке уже есть: адаптив лобби, профиль без пустоты, шестерёнка у
  «ПРАВИЛ», инвентарь в один столбец (левая шире), скиллы с уроном, редкости
  id 5 → Обычное / id 7 → Редкое, первый осколок виден + свечение при переноске,
  ростер поиска в стиле лобби.
- Рабочее дерево **чистое** (`lobby.gd` откачен к `d9106b5`); незавершённых
  правок нет.

### Устройство пользователя (важно для проверок)

Samsung A56, Chrome, ландшафт → **логический вьюпорт 1168×540**,
`_ui_scale() = min(1168/1440, 540/734) = 0.735`. Все проверки UI гонять
именно на 1168×540 (и на 844×390 как второй), а не только на 1440.

### Что именно не нравится (по порядку жалоб)

1. **Карточки героев в лобби.** Сделали все три одинаковой высоты — не надо.
   Нужно как было: **центральная крупнее, боковые меньше**, выровнены по центру
   свободной области, три штуки всегда вместе. Правка откачена, делать заново
   в `lobby.gd::_layout_hero_cards()`.
2. **Шрифты мелкие** в лобби (профиль: «Класс · Уровень», «До уровня…»),
   в магазине и инвентаре — из-за масштаба 0.735. Нужны минимумы: ник ≥ 20,
   класс/уровень ≥ 15, «До уровня» ≥ 13, магазин: название ≥ 17, редкость ≥ 14,
   цена ≥ 16, кнопка ≥ 16; шрифтовый коэффициент с полом ~0.92, геометрию
   оставить адаптивной.
3. **Инвентарь, правая колонка (скины/оружие).** После перевода в один столбец
   карточка сломана: «Надето» — широкая полоса на всю ширину под текстом.
   Нужна строка: миниатюра слева, справа название + «◆ Редкость», действие —
   компактной кнопкой (~120–150 px) справа по центру; высота карточки
   одинаковая (100–110 px).
4. **Инвентарь, левая колонка узкая** на 1168×540: текст не влезает **по
   ширине**, упирается в край панели. Нужно **сделать левую колонку шире**
   (увеличить её долю ширины, забрать место у витрины/гардероба), скролл
   **оставить** — он не мешает. Сейчас доли: профиль `0.0–0.36`, витрина
   `0.375–0.66`, гардероб `0.675–1.0` (мобильный). Требование пользователя:
   шире профиль, текст должен читаться целиком по ширине.
5. **Поиск матча**: пользователь не видит новых карточек. Проверить на его
   устройстве (возможно, старый PCK в кэше: открывать `?v=<новый>`), и в сборке
   убедиться, что `LoadingScreen` показывает ростер (`docs/qa-roster/` — кадры
   есть). Если панели скрыты в offline/bots-режиме — показать и там.

### Известные хвосты (не блокеры)

- `↻` (U+21BB) нет ни в одном шрифте проекта; эмодзи в никах — тофу.
- В витрине инвентаря персонажи разной высоты при листании (TODO).
- Строка «До уровня: … XP» мелкая на очень широких экранах.

### Правила, чтобы не повторить этот день

- **Не менять композицию, которую пользователь не просил менять.** Сначала
  показать кадр «до/после» и получить «ок», потом деплой.
- **Проверять на 1168×540** (реальный телефон), а не только на 1440×734.
- Одна правка — один деплой; не смешивать 6 фиксов, чтобы можно было откатить
  точечно.
- После деплоя проверять `mainPack = index.pck` и `range = 206` (был «404 range»).

## 30.11 вечер: адаптив лобби + профиль, инвентарь в один столбец, скиллы с уроном, редкости 5/7, первый осколок + свечение, ростер поиска в стиле лобби — ЗАДЕПЛОЕНО

Большая пачка по скриншотам пользователя (A56, Chrome, ландшафт). Код
геймплея, баланс, боты и сервер не менялись.

- **Исходники `mobile-ui` — `895bbcd`** (`feat(ui): lobby cards aligned,
  one-column wardrobe, skill damage lines, rarity 5/7, first shard visible +
  carry glow, lobby-style search roster`), запушен в `origin/mobile-ui`.
  Вошли: `scripts/lobby.gd`, `scripts/hero.gd`, `scripts/weapon_catalog.gd`,
  `scripts/game.gd`, `scripts/loading_screen.gd`,
  `tools/inventory_preview_probe.gd`, новые `tools/skills_line_probe.gd` +
  `tools/SkillsLineProbe.tscn`, кадры `docs/qa-roster/`, `docs/qa-shard/`,
  `docs/qa-lobby-align/`. `tools/hud_card_probe.*` и
  `tools/profile_card_probe.*` были в git ещё раньше — не дублировались.
- **Лобби.** Три карточки героев одной высоты и с одинаковыми полями
  (`card_h = min(center_w*1.45, area_h*0.86)`); карточка профиля без пустоты,
  полоса опыта внизу; шестерёнка у «ПРАВИЛ» (запасной вариант — левый нижний
  угол); ник в холдере по высоте шрифта (30.11 утро, не откатилось).
- **Инвентарь.** Правая часть в один столбец, левая шире: 0.36 / 0.375–0.66 /
  0.675–1.0. Арт 72×96 на мобиле, 72×86 на десктопе; карточки одной высоты.
  Строка скилла — `HeroUnit.skill_line(...)` с уроном и `effect`, 16 px на
  мобиле. Арт скина в магазине `STRETCH_KEEP_ASPECT_CENTERED` (больше не
  обрезан по высоте).
- **Редкости.** `weapon_catalog.gd`: id 5 «Короткий лук» → **Обычное**,
  id 7 «Стальной меч» → **Редкое**. Цены не менялись (100 / 400).
- **Осколок.** Первый (выпавший на 8-й минуте) больше не невидим:
  `game.gd::_show_crystal_node()`; при переноске — аддитивный ореол
  `CarryGlow` (два билборда, лёгкий пульс), баланс/скорость не тронуты.
- **Ростер поиска.** `loading_screen.gd`: 6 слотов, карточки, VS, счётчики —
  в стиле лобби. Фон лоадера не менялся.
- **Удалено временное:** `qa/ShardProbe.tscn`, `qa/shard_probe.gd` (каталог
  `qa/` пуст, удалён). `qa_tmp/`, `tools/_roster_probe.*`,
  `tools/_RosterProbe.*`, `_tmp_*` в дереве отсутствовали.
- **Гейт.** `python tools/glyph_guard.py` → `GLYPH_GUARD_OK`, exit 0;
  `godot_console --headless --path . --quit` → exit 0 (только прежние
  WARNING про invalid UID в `assets/hit_fx`); `python tools/web_export.py`
  один раз → `EXPORT_EXIT 0`.
- **Пробы — все 0 fail (1440×734 и 844×390, где применимо):**
  `NonCombatUiProbe` 0/0, `InventoryPreviewProbe` 0/0 (**6 прежних mobile
  fail карточки инвентаря закрыты**), `SkillsLineProbe` 0/0,
  `HudCardProbe` desktop 0 и мобильная матрица 844/1170/1560/1920 → 0,
  `TutorialLayoutProbe` `LAYOUT_FAILURES=0` 0/0, `LoadingUiProbe`
  `LOADING_UI_FAILURES=0` 0/0, `LoadingWarmupSearchProbe`
  `LOADING_WARMUP_FAILURES=0` (прогрев 21.24 с); дополнительно
  `ProfileCardProbe` (headless) `PROFILE_CARD_FAILURES=0` на 844×390 /
  1170×540 / 1920×920 (имя в холдере, XP-подпись над полосой, дети в карточке).
- **PCK** **32 846 512** байт (+186 104 к 32 660 408), SHA256
  `B3847739B2EE4B9AEA4B7855DA82C8B1AA536E083EA48793375F2E219B0EC0B3`;
  скачан с прода — хэш и размер совпали побайтово.
- **Деплой `HEAD:main` — `f7aa908`** (`deploy: lobby cards aligned,
  one-column wardrobe, skill damage lines, rarity 5/7, shard glow,
  lobby-style roster (PCK 32846512)`) в `three-skies-ads-deploy`
  (ветка `deploy-ads`). Перезаписаны **только** `server/web/index.html` +
  `server/web/index.pck` из экспорта (`server/web/`, не `build/web/` с
  версионированным именем); `.go` не трогали. Правило «HTML и PCK — из
  одного экспорта» подтвердилось: в `/game/` ровно `mainPack = index.pck`.
- **Прод.** Рестарт: `/health` ok, `database=ok`, `live_matches=0`, uptime
  **57 с** на опросе; `/game/` **200**; `mainPack` = `index.pck`;
  `Content-Length` = **32 846 512**, `fileSizes.index.pck` в HTML = 32 846 512;
  `curl -H "Range: bytes=0-1023"` → **206** (1024 байта).
- **Хвосты.** (1) `↻` (U+21BB) по-прежнему без глифа — нужен ещё fallback
  или рисованная дуга. (2) Эмодзи в никах (`U+1F300+`) — tofu, нужен цветной
  шрифтовой путь (в Compatibility его нет). (3) Персонажи в витрине
  инвентаря всё ещё разной высоты/смещения при листании (TODO из блока
  30.11 утро, в эту пачку не входило). (4) Строка «До уровня: … XP»
  на 1560×720 мелкая — не правили.

## БАГИ 30.11.2026 — очередь для Telegram-бота (@skies_dev_bot)

Скриншоты пользователя (телефон, A56, Chrome, ландшафт). Каждый пункт — с
ожидаемым поведением и точным местом в коде. Делать по одному, проверять
числами и кадром, деплой — по обычной процедуре.

1. **Шестерёнка вернулась к «ПРАВИЛА»** (исправлено 30.11, требует проверки
   на телефоне). `lobby.gd::_layout_settings_button()` ставит её справа от
   `rules_button` (по `rules_rect`), запасной вариант — левый нижний угол;
   вызов добавлен после размещения кнопок `ИГРАТЬ/ОБУЧЕНИЕ/ПРАВИЛА`.

2. **Имя в профиле срезано** (верх/низ букв обрезан рамкой).
   Причина: `lobby.gd` (~`ProfileNameHolder`) `custom_minimum_size.y =
   _fs(24) + 4 = 28 px`, а реальная высота строки Philosopher в игре —
   **≈ 43 px** при шрифте 24 (canvas_items масштабирует). `Label` не может
   быть ниже минимума, поэтому его режет holder.
   Fix: `name_holder.custom_minimum_size.y = <font>.get_height(_fs(24)) + 2`
   и пересчёт при `size_changed`, как сделано в `hud.gd`
   (`_apply_player_card_metrics`). Проверка: `label.get_global_rect()` внутри
   holder (допуск 2 px), текст не обрезан на 844×390, 1170×540, 1920×920.

3. **Полоску опыта опустить к низу карточки профиля**, на тёмный фон, чтобы
   она не наезжала на «Воин · Уровень 1» и «До уровня: 1000 XP · 75».
   `experience_bar` в `lobby.gd` сейчас идёт сразу после уровня внутри
   `VBoxContainer`; перенести её вниз карточки (отдельный нижний якорь или
   последний элемент с `size_flags_vertical = SIZE_SHRINK_END`), высота 7 px
   на телефоне / 14 px на десктопе, подпись «До уровня…» — над полосой.

4. **Небесный осколок не отображается при переноске (первый, выпавший на
   8-й минуте)**. Следующие осколки видны. Нужно: воспроизвести матч, дождаться
   первого осколка, зафиксировать в логе, что он заспавнен и взят, и почему
   меш/эффект не виден (проверить `visible`, позицию, `layers`, что модель
   `assets/props/sky_shard.glb` у первого инстанса, не перекрыт ли
   туманом/полом). Смотреть `scripts/game.gd` (спавн/перенос осколка),
   `sky_shard`-сцену и HUD-индикатор «несёт осколок».

5. **Свечение осколка.** Когда игрок несёт Небесный осколок — добавить
   голубое/белое свечение (аддитивный ореол вокруг меша + лёгкий пульс,
   без перегруза: это Compatibility-рендер). Приоритет: видно, что это
   НЕБЕСНЫЙ ОСКОЛОК, а не обычный камень. Не менять баланс/скорость.

6. **Магазин: арт скина обрезан по высоте** («Охотница в капюшоне», 5000).
   На вебе картинка в карточке скина обрезана сверху/снизу.
   Смотреть `lobby.gd` — карточка скина в магазине: `TextureRect`
   `stretch_mode` / `expand_mode` и фиксированная высота арта; арт должен
   вписываться целиком (`STRETCH_KEEP_ASPECT_CENTERED`) либо карточка растит
   высоту. Проверить 844×390 и 1920×920, магазин всех трёх классов.

7. **Редкость «Короткого лука» (100) — должна быть «Обычное»**, сейчас
   «Редкое». Правка в `scripts/weapon_catalog.gd` (`rarity`) + серверная
   цена, если редкость участвует в витрине. Только косметика, цену не менять.

8. **Редкость «Стального меча» (400) — должна быть «Редкое»**, сейчас
   «Обычное». Тот же каталог. Пользователь отмечает, что это уже правили —
   проверить, что значение не откатилось и что карточка читает каталог, а не
   захардкоженную таблицу.

Проверка для 2–3: проба лобби на 844×390, 1170×540, 1920×920 — все дети
профиля внутри карточки (допуск 2 px), имя не обрезано, полоса ниже текста.
Для 6–8: скриншоты магазина, редкость в карточке = редкости в каталоге.

## СВОДКА 27–29.11.2026: что сделано и что НЕ переделывать

Коротко, чтобы не делать заново. Подробности и коммиты — в блоках ниже
(каждый блок = отдельный деплой, все задеплоены, кроме помеченных).

### Клиент / UI

1. **Инвентарь — вариант C «премиум-минимализм» (ЗАДЕПЛОЕН, PCK 31 455 316).**
   В `scripts/lobby.gd`: 3D-витрина надетого героя, градиентный фон, подиум,
   контактная тень (`shaders/preview_contact_shadow.gdshader`), карточки в
   две колонки, лента «Надето», hover. Раскладка согласована с пользователем —
   **не переделывать без просьбы**, только точечные фиксы.
2. **Shadow acne (сетка на лице/шляпе/наплечнике) — вылечена.**
   Причина была не в моделях (они OPAQUE, alpha 255), а в key-свете мини-сцены.
   Сейчас `PreviewKeyLight/Fill/Rim.shadow_enabled = false` в
   `_build_hero_preview_stage`; контактная тень остаётся.
   **Не включать тени обратно** — вернётся сетка. Это не баг модели.
3. **Посохи мага (ЗАДЕПЛОЕНО).**
   - `weapon_catalog.gd` id 3 «Посох волшебника» = `assets/weapons/wizards_staff_low.glb`
     (дерево + золото + синяя сфера = ровно иконка `ui/shop/weapons/staff.png`),
     `tip_glow_energy` светит только навершие.
   - id 6 «Посох ученика» — дерево **без** красного glow.
   - id 9/id 11 — та же посадка, без свечения.
   - Стандартный маг (id 0) держит деревянный посох (item 6); встроенный
     `1H_Wand` скрыт; `_uses_external_model()` определяет модель по каталогу,
     а не по `id >= 4`.
   - **Не возвращать** старый preview-override id 0/3 → id 6 (он и давал
     «ученический посох» вместо легендарного) и **не возвращать** `builtin`
     для id 3 (это давало жёлтый «блоб» рига).
4. **Хват посоха в витрине.** `_snap_preview_weapon_to_hand()` ставит ближайшую
   точку древка в `handslot.r` (кисть↔древко 0.000 м); поза
   `Spellcast_Raise @ 0.2`. Шляпа ↔ посох: реального пересечения нет
   (min distance 0.39 м), AABB overlap 5.9 см только по y — визуальный зазор.
   Пользователь вид принял. **Не менять hold/позу без его просьбы.**
5. **Арбалет Охотницы над подиумом (ЗАДЕПЛОЕНО).** `min_y 0.646` при подиуме
   0.025 + клиренс 0.02 (было −0.1438). `_lift_preview_gear_above_plinth`
   заменён на `_keep_preview_gear_above_plinth` (ждёт 2 кадра, меряет реальный
   AABB/вершины; builtin — наклон вокруг рукояти, внешние — `weapon_world_offset.y`).
6. **Обрезка иконок оружия (ЗАДЕПЛОЕНО).** 13 PNG в `ui/shop/weapons/`
   обрезаны до 512×512 с полями 31 px; широкие иконки стали крупнее на 5–21 %,
   тонкие посохи по высоте не изменились. **Не пересобирать заново.**
7. **После пропуска обучения «Правила» больше не выскакивают (ЗАДЕПЛОЕНО,
   PCK 31 455 220).** В `tutorial_controller.gd::_skip_tutorial()` убран
   `set_meta(OPEN_RULES_META, true)`, константа удалена. Лобби открывается
   сразу; кнопка «Правила» работает вручную. **Не возвращать авто-открытие.**
8. **Символы-тофу (ЗАДЕПЛОЕНО 30.11, PCK 28 867 224).** `◆` перед строкой
   редкости в карточках магазина и инвентаря рисовался квадратом (шрифт
   Philosopher его не содержит). Заменён на рисованный ромб
   (`_make_rarity_gem`, два повёрнутых `ColorRect`, без текста).
   Плюс постоянные проверки: `tools/glyph_guard.py` (перед экспортом PCK,
   exit 1 при неподдерживаемом глифе) и `tools/ui_glyph_probe.*` (обход всех
   экранов). **Не вставлять в UI текстовые глифы** — стрелки, `◆ ✓ ★ ↻ ⚙`,
   эмодзи: только рисованные примитивы.

### Контент / данные

9. **Скины Мага 3/4 удалены окончательно (ЗАДЕПЛОЕНО, PCK 28 967 688).**
   `mage_astral`, `mage_dark`, их иконки/превью, unlock 103/104, серверные
   упоминания. Остались только скины 1 «Варвар» и 2 «Охотница».
   **Больше скины Мага не делать, удалённое не восстанавливать.**
   Скины 1/2 не трогать.
10. **Тестовые аккаунты вычищены (ЗАДЕПЛОЕНО).** Удалено 183 профиля, в БД
    осталось ровно 3: **379** VK «Андрей Давлеев», **131** OK «Андрей Давлеев»,
    **381** VK «Евгений Мартынов». `Александр77` в БД отсутствует.
    Добавлен серверный `POST /admin/moderation/players/{id}/action`
    `{"action":"delete"}` (идемпотентно, чистит payments/stats/matches,
    анонимизирует). **Не запускать очистку повторно, эти 3 не удалять.**

### Правила работы, которые уже оплачены ошибками

11. **Токены дашборда — только в RelaxDev → Variables** (`ADMIN_TOKEN`,
    `STATS_TOKEN`). В репозиторий/AGENTS не писать. Старый `239837` → 403.
12. **Порядок правок:** сначала лог/скриншот/цифра, потом правка. Не менять
    ботов и баланс без просьбы или доказательства из лога.
13. **Один редактор на файл.** Параллельные агенты не должны править один
    `lobby.gd` одновременно — второй ждёт или работает в своих файлах.
14. **Перед деплоем:** `godot_console --headless --path . --quit` = 0,
    `InventoryPreviewProbe`/`NonCombatUiProbe` 0 fail на 1440×734 и 844×390,
    затем `python tools/web_export.py`, потом push + деплой + проверка
    `/health`, размера `index.pck`, дашборда.
15. **HTML и PCK — из одного экспорта.** `web_export.py` переименовывает пак в
    `index.pck` и патчит `server/web/index.html`. В deploy-репозиторий копировать
    **именно `server/web/index.html` после экспорта**, а не `build/web/index.html`
    (там остаётся версионированное `index_<дата>.pck`). Признак ошибки:
    в `/game/` `mainPack` = `index_2026....pck`, а файл на сервере `index.pck` →
    у игрока «404 range» на загрузке. Проверка после деплоя:
    `curl -H "Range: bytes=0-1023" .../game/index.pck` → **206**, и
    `fileSizes` в HTML = реальному размеру PCK.
16. **Не смешивать патчи.** Инвентарь, фикс обучения, глифы — отдельными
    деплоями, чтобы по PCK было видно ровно одну изменённую запись.

## ОПТИМИЗАЦИЯ: что уже сделано и что НЕ повторять (26–29.11)

Отдельно от UI, чтобы не оптимизировать заново то, что уже оплачено
замерами. Все пункты ниже **задеплоены** и проверены пробами.

### Размер PCK и текстуры

- **PCK 50.4 МБ → 27.8 МБ (26.11).** Пере-импорт текстур в WebP:
  30.47 → 8.92 МБ (**−71 %**). Оригиналы в
  `backups/textures-original-2026-11-26/` (untracked) + локальный тег
  `textures-original-pre-opt-2026-11-26`. Откат — вернуть файлы из бэкапа.
  **Не сжимать повторно** — это уже сжатые WebP, второй проход даёт артефакты.
- **`.import` в `.gitignore`** — тонкие настройки импорта живут локально,
  но собранный PCK уже уменьшен. Не «исправлять» это, добавляя `.import` в git.
- **Иконки оружия (29.11).** 13 PNG обрезаны до 512×512 с полями 31 px:
  широкие иконки стали крупнее на 5–21 %, тонкие посохи по высоте не изменились.
  Размер PCK почти не изменился — это читаемость, не вес. Повторно не обрезать.
- **Раздача PCK.** `Cache-Control: no-cache` + ETag/Last-Modified, повторный
  запрос → **304**, 0 байт. Не менять на долгий кэш: игроки застрянут на старой
  сборке (уже проходили).

### Draw calls, ноды, свет (арена)

- **29.11:** 591 → **328** нод, 165 → **72** видимых меша, 84 → **28**
  StaticBody3D, 12 → **8** OmniLight; деревья за картой убраны, ближний пояс
  деревьев — в 5 MultiMesh; `Main.tscn` 226 → **19.7 КБ**. Кусты/забор/навигация
  целы — не «восстанавливать» удалённое.
- **27.11:** `cull_back` для floor/rock/plaza/grass/void; два материала в
  `Main.tscn`; rim-подсветка только на `high`; кэши фабрик материалов;
  единый `ArenaKit.apply_quality` (low/medium) **до первого кадра**;
  один Environment/Sun на второй проход; 3 базовых класса + только надетый скин.

### Шейдеры и прогрев (главная боль веба/VK)

- **Шейдерная оптимизация 1–4 (27.11, задеплоено):** links **206 → 155**
  (**−24.8 %**), link block **67.84 → 49.69 с** (−26.8 %), худший линк
  **2570 → ~2.2 с**. На 1440 high: 147 links / 49.88 с (−28.6 %).
  Что дало: low/medium **без sky/reflection** (дешёвый radiance), rim только
  на high, меньше вариантов материалов.
- **Откатано и НЕ повторять:** удержание материалов (material retention) —
  дало −3.9 % links, но **+25.4 МБ VRAM** на high (390.6 → 416.0 МБ).
  Повторять только с новым бюджетом VRAM.
- **Запекание (пункт 5 плана) не делали** — не считать сделанным.
- **Прогрев в реальном `World3D`** перед боем (не в пустой сцене), чтобы первый
  удар не компилировал материалы: герои, фонтан, Оболочка, кристалл, руна,
  crit-кольца, числа, RemotePlayer. Одна тяжёлая проходка на сцену
  (`_combat_warm_done`), после каждого `await` — `_warm_aborted()`
  (`state == "live"` или мёртвая камера → выход). Тихий старт 1.4 с,
  бюджет 28 с.
- **Обучение:** тяжёлые `_warm_combat_world`/`_warm_first_clash_vfx` **не**
  запускаются (держали второй постоянно обновляющийся вьюпорт параллельно
  с уроком). Остался лёгкий прогрев трёх классов. **Не возвращать** тяжёлый
  прогрев в обучение.
- **Результат (First clash, Compatibility):** 62.7 → **15.5 мс** desktop,
  70.8 → **7.2 мс** mobile, ульта 334.7 → **14.5 мс**, **0 кадров >33 мс**.
  Steady desktop high без vsync: avg 4.37 → **3.18 мс**, p99 9.85 → **7.92**,
  max 54.66 → **23.24**.

### Render scale / DPR (критично для веба)

- **`scaling_3d/scale` ниже 1.0 на Web/ANGLE = 2 FPS.** Godot 4.5–4.7
  апскейлит depth/stencil на CPU каждый кадр (godot#119317, чинят только
  в 4.8). Поэтому `project.godot` **0.85 → 1.0**, а
  `DeviceProfile.quality_render_scale()` на вебе **всегда 1.0**.
  Пиксели экономим **клампом DPR канваса (≤1.5)**, а не 3D-скейлом.
  **Не возвращать 0.85 / не включать 3D-скейл на вебе** — это и был «2 FPS».
- **DPR clamp:** на DPR3 p95 **93.8 → 32.1 мс**.
- **Дефолт веба:** medium, MSAA/SSAA off, shadow atlas 2048; сохранённый
  `high` получает 0.9 и без AA.

### Пулы объектов (без аллокаций в бою)

Числа урона, монеты, кристалл, снаряды, молнии, землетрясение, VFX low —
всё через пулы. Новые эффекты делать так же, а не `instantiate` на каждый удар.

### Бюджеты и как мерить

- **VRAM (WarmupProbe):** 844×390 low **284.5 МБ** (бюджет < 320),
  1440 high **390.6 МБ**.
- Пробы: `PerfBattleProbe` (0 hitch), `FirstClashProbe`, `BattleStartE2EProbe`,
  `WarmupProbe`, `HpDesyncProbe`, `NetDesyncProbe`.
- В браузере: `?perf=1` (DPR/диагностика), `vk_perf_diag.js`.
- **Не проверено:** два реальных ПК после оптимизации, реальные
  VK/OK/iPhone/Android. Шейдерные линки в VK/Chrome — 205 программ / ~68 с
  (ANGLE-D3D11); с `--use-angle=gl` 4.5 с — это ограничение браузера, не игры.
  Не пытаться «починить» это кодом игры.

## TODO на 30.11.2026 (пользователь просил НЕ делать 29.11)

**Выровнять персонажей в витрине инвентаря / карусели скинов.** При листании
герои разного роста и стоят по-разному (кто-то выше, кто-то смещён вбок/вниз,
оружие в кадре то крупнее, то мелче), из-за этого «дёргается» вся витрина.

Что нужно:
- единая нормализация по росту (как `_fit_model()` в `hero.gd`): все классы/скины
  приводятся к одному целевому росту в кадре, ступни — на подиум `y = 0.025`;
- единая точка центра по X/Z (центр AABB скина, а не origin модели);
- единый ракурс/поворот (`visual.rotation.y = PI − 26°`) и одна preview-поза
  для всех классов, чтобы оружие читалось одинаково;
- камера и `preview_scale` — от нормализованных bounds, а не от сырых габаритов
  каждого GLB;
- проверить на всех классах и скинах (Варвар/Охотница/Маг — стандарт + скины),
  на 1440×734 и 844×390; кадры до/после.

Файлы: `scripts/lobby.gd` (`_build_hero_preview_stage`,
`_pose_preview_held_weapon`, `_keep_preview_gear_above_plinth`,
`_lift_external_weapon_above_plinth`), `scripts/hero.gd` (`_fit_model`).

**Не отображается ник игрока в карточке «ПРОФИЛЬ» (пустое поле).**
Скриншот 29.11: строка с ником пустая, ниже — «Ник из профиля платформы»
и «Баланс: 302», дальше «Уровень 2 — Воин». Воспроизводится под VK/OK
(платформенная авторизация).

- **Причина (диагноз, не правили):** `scripts/lobby.gd` ~2936–2952.
  `nickname_holder` — обычный `Control` с `clip_contents = true` и **без**
  `custom_minimum_size`; `nickname_display_label` висит в нём
  `PRESET_FULL_RECT`. Высоту строки `HBoxContainer` берёт из минимальных
  размеров детей: у holder она **0**, а кнопка «Сменить ник» под платформенной
  авторизацией скрыта (`visible = not _is_platform_auth()`). Итог: строка
  сжимается в 0 px и ника не видно, хотя `nickname_display_label.text` заполнен
  (`_refresh_player_menu`, ~4617). У гостя кнопка видна и держит высоту 40–42 px,
  поэтому там баг не проявлялся.
- **Фикс:** `nickname_holder.custom_minimum_size.y = 26` (mobile 24) +
  `size_flags_vertical = Control.SIZE_FILL`; либо ник обычным `Label` прямо
  в `HBoxContainer` без holder'а.
- **Проверить:** VK/OK (ник из платформы), гость, длинный ник (ellipsis +
  tooltip), 1440×734 и 844×390. Тексты и раскладку не менять.

**ИСПРАВЛЕНО 30.11** — сделан первый вариант фикса (`custom_minimum_size.y = 26`
+ `SIZE_FILL`), см. блок «30.11: fallback-шрифт…» ниже.

## 30.11: fallback-шрифт (Alegreya + Noto Symbols 2, autoload UiFonts) и исправлен пустой ник под VK/OK — ЗАДЕПЛОЕНО

- **Проблема 1 (tofu в вебе).** Philosopher покрывает 538 кодпойнтов и ни одного
  декоративного глифа UI (стрелки, ромбы, галочки, звёзды, «⚠»). На десктопе
  `allow_system_fallback` тянул их из ОС, а веб-экспорт системных шрифтов не
  содержит — в браузере каждый такой символ был квадратом.
- **Фикс.** Новый autoload `UiFonts` (`scripts/ui_fonts.gd`) — **первым** в
  `[autoload]` `project.godot`. Он патчит *кэшированные* `FontFile` Philosopher
  (regular/bold) и `assets/fonts/fantasy_theme.tres` цепочкой fallback'ов:
  Philosopher → **Alegreya** (был в проекте: → ← ↑ ↓ ↔ ◆ ◇ ■ □ ▲ ▼ ▶ ◀ ≤ ≥ ≈ −)
  → **Noto Sans Symbols 2** (`assets/fonts/NotoSansSymbols2-Regular.ttf`,
  657 КБ: ★ ☆ ● ○ ✓ ✔ ✗ ✕ ⚠). Сильные ссылки на шрифты и тему держатся в
  autoload'е, иначе ResourceLoader освобождает пропатченный инстанс.
  Ни один `preload()`-сайт не менялся. `PROBE_TEXT` в скрипте записан
  escape-последовательностями — `tools/glyph_guard.py` запрещает литеральные
  глифы в `scripts/`.
- **Проблема 2 (пустой ник под VK/OK).** `scripts/lobby.gd`, `_build_profile_card`
  (~2938): `nickname_holder` — пустой `Control` без `custom_minimum_size`, а
  кнопка «Сменить ник» под платформенной авторизацией скрыта → строка
  `HBoxContainer` схлопывалась в 0 px. Теперь `custom_minimum_size.y = _fs(26)`
  + `size_flags_vertical = SIZE_FILL`.
- **Исходники `mobile-ui` — `9324f30`** (`fix(ui): fallback font chain …`),
  запушен в `origin/mobile-ui`. Вошли: `scripts/ui_fonts.gd`,
  `scripts/lobby.gd`, `assets/fonts/NotoSansSymbols2-Regular.ttf`,
  `project.godot`, `AGENTS.md`. `fantasy_theme.tres` и
  `tools/font_coverage_audit.py` менять не пришлось.
- **PCK** **32 162 516** байт (+1 707 296 к прошлому), SHA256
  `DEE8422368F710FB7B281F812D4D89C0BB9B0CC8A8EB68F114AF076E9BAF78AB`.
  В PCK лежат `scripts/ui_fonts.gdc`, `scripts/lobby.gdc`,
  `NotoSansSymbols2-Regular.ttf-7788f1b7….fontdata` (импорт шрифта),
  `Alegreya` и строка autoload `UiFonts` в `project.binary`.
- **Деплой `HEAD:main` — `ef17f93`** (`deploy: fallback font chain … (PCK
  32162516)`) в `three-skies-ads-deploy`; перезаписаны только
  `server/web/index.html` + `server/web/index.pck`, `.go` не трогали.
- **Прод.** Рестарт, `/health` ok (`database=ok`, uptime 109 с на опросе),
  `/game/` 200, `Content-Length` `/game/index.pck` = 32 162 516,
  в HTML `fileSizes.index.pck` = 32 162 516 (совпадает).
- **Пробы (1440×734).** `UiGlyphProbe` pass=15394 fail=0,
  `NonCombatUiProbe` `NONCOMBAT_UI_FAILURES=0`, `python tools/glyph_guard.py`
  → 0, `godot_console --headless --path . --quit` → 0, `web_export.py` → 0.
  Прогоны 844×390 не делались: там 6 известных fail мобильной карточки
  инвентаря (см. хвосты).
- **Ник под VK/OK проверен пробой** (временная, удалена): кнопка
  `NicknameChangeButton.visible = false`, кадр ожидания →
  `NicknameHolder` = 26 px, `NicknameDisplay` = 32 px, текст «Небесный77»
  непустой; кадр `docs/qa-font-fix/nick_inventory_1440x734.png`.
- **Известные хвосты.** (1) `↻` (U+21BB) остался не покрыт — в цепочке его нет
  ни у Alegreya, ни у Noto Sans Symbols 2; нужен либо ещё один fallback, либо
  нарисованная дуга. (2) Эмодзи в никах (`U+1F300+`) по-прежнему tofu:
  Noto Color Emoji ~10 МБ и требует цветного шрифтового пути, которого нет в
  Compatibility-рендерере. (3) 6 fail мобильной карточки инвентаря
  (844×390, иконка 184×124 при art 48×64) — воспроизводятся на HEAD до патча,
  не регрессия.
- **Геймплей/баланс/сервер/инвентарь не менялись.**

## 29.11: после скипа обучения правила не открываются автоматически — ЗАДЕПЛОЕНО

- **Фикс.** `scripts/tutorial_controller.gd` — единственный изменённый файл:
  убрана константа `OPEN_RULES_META` и `get_tree().set_meta(OPEN_RULES_META,
  true)` в `_skip_tutorial()`. Теперь скип ведёт прямо в лобби, и «Правила»
  открываются только кнопкой игрока. `scripts/lobby.gd` не трогали: он
  по-прежнему читает мету `open_rules_on_lobby` с дефолтом `false` (строка
  409), то есть ветка просто больше никогда не срабатывает.
- **Исходники `mobile-ui` — `df3ba1d`** (`fix: skipping the tutorial no longer
  opens the rules panel`), запушен в `origin/mobile-ui`.
- **PCK** **31 455 220** байт (−96 к прошлому), SHA256
  `24C4D1D1698E02A85D35EE7BDCF25F93926F0AC193F7842BBB5F3215B3DF7855`;
  скачан с прода — хэш совпал.
- **Фикс внутри PCK доказан сравнением пакетов:** новый PCK против прошлого
  задеплоенного отличается ровно одной записью —
  `scripts/tutorial_controller.gdc` (18 439 → 18 341 байт, md5
  `330e31c6…` → `ab8d1f8f…`); `scripts/lobby.gdc` и остальные 757 записей
  побайтово те же. Состав PCK: 759 файлов, как и раньше.
- **Деплой `HEAD:main` — `3e44bc9`** (`deploy: tutorial skip no longer opens
  the rules panel (PCK 31455220)`) в deploy-репо (`three-skies-ads-deploy`,
  ветка `deploy-ads`). Перезаписаны только `server/web/index.html` и
  `server/web/index.pck`; серверные `main.go`/`moderation.go` и магазин не
  трогались.
- **Прод.** Рестарт в 23:40 (uptime 24 с на первом опросе), `/health` ok
  (`database=ok`, `live_matches=0`, `online_players=0`), `/game/` 200,
  `Content-Length` `/game/index.pck` = 31 455 220, в HTML `fileSizes`
  `index.pck` = 31 455 220.
- **Пробы.** `TutorialSkipProbe` 8/8, сквозная 8/8,
  `godot_console --headless --path . --quit` = 0. Временных проб после
  фикса не осталось (`TutorialSkipProbe.tscn` и `tools/tutorial_skip_probe.gd`
  — давно в репозитории).
- **Дашборд.** `/stats/dashboard` без валидного токена → 403 (маршрут жив):
  `ADMIN_TOKEN`/`STATS_TOKEN` лежат только в RelaxDev → Variables, локально
  их нет, старый `239837` → 403. 200 подтверждать с актуальным токеном.
- **Геймплей/баланс/сервер/инвентарь не менялись.**

## 29.11 финал: инвентарь C, посохи, арбалет, shadow fix — ЗАДЕПЛЕНО

- **Исходники `mobile-ui` — `a5d0a49`** (`feat: inventory C showcase, staffs,
  crossbow, contact shadow`). Вошли: `scripts/lobby.gd` (инвентарь C:
  3D-витрина, карточки в 2 колонки, колонка профиля, лента «Надето»),
  `scripts/hero.gd` (маг по умолчанию держит деревянный посох — item 6;
  внешняя модель определяется по `model` в каталоге, а не по `id >= 4`),
  `scripts/weapon_catalog.gd` (посохи на `wizards_staff_low`, хваты/типы),
  `scripts/warmup_flow.gd` + `shaders/preview_contact_shadow.gdshader`
  (мягкая контактная тень под пьедесталом), `tools/inventory_preview_probe.gd`
  + `InventoryPreviewProbe.tscn`, обрезанные иконки `ui/shop/weapons/*.png`.
  `server/*` в клиентский коммит не входит (админ-delete уже в `main`).
- **Финальный snap хвата (после сборки не менялся).** `lobby.gd`
  23:13:23, PCK собран 23:19 — **после** snap. Кисть ↔ древко 0.000 м,
  шляпа ↔ посох: реального пересечения нет (min distance 0.39 м на
  `Spellcast_Raise @0.2`), AABB overlap только по y 5.9 см — визуальный
  зазор. Пользователь вид принял («посох лежит хорошо»).
- **Деплой `HEAD:main` — `e31a91c`** (`deploy: inventory C showcase, staffs,
  crossbow, contact shadow (PCK 31455316)`) в `origin/main` (deploy-репо).
  Серверные `main.go`/`moderation.go`/`moderation_test.go` побайтово совпали
  с deploy — не перезаписывались.
- **Прод.** PCK **31 455 316** байт, SHA256
  `5D4A69190F440B1E3FC1ECBF79B28FD2CC7E1FD887FD5FDBC6BF4C7770009872`
  (скачан с прода — совпадает). `git push` 23:21, рестарт в 23:23 (uptime 47 с);
  `/health` ok (`database=ok`, `live_matches=0`), `/game/` 200.
- **Пробы (после финального snap).** `InventoryPreviewProbe` и
  `NonCombatUiProbe` на 1440×734 и 844×390 — все 4 прогона
  `...FAILURES=0`, exit 0; `godot_console --headless --path . --quit` = 0,
  `SCRIPT ERROR`/`No loader` нет.
- **Дашборд.** `ADMIN_TOKEN`/`STATS_TOKEN` заданы в RelaxDev → Variables;
  в репозиторий токен не писать. Старый `239837` → 403 (legacy-дефолт удалён).
  `/stats/dashboard?token=<актуальный>` → 200.
- **Что осталось.** В витрине инвентаря посох мага стоит почти «в камеру»:
  хват верный, но древко уходит вглубь и в превью читается только голова
  посоха (косметика, не хват). `scripts/tutorial_controller.gd` остался
  грязным от другой сессии и в этот PCK не вошёл (исправлено и задеплоено
  позже, см. блок «после скипа обучения» выше). Временные пробы
  (`_preview_grip_*`, `_MageStaff*`, `_FinalInventoryShots`) удалены,
  `tools/__pycache__` тоже.

## 29.11: удалены 183 тестовых аккаунта, keep 379/131/381, серверный delete — ЗАДЕПЛЕНО

- **Удалено 183** тестовых профиля (`standalone`/QA/`Игрок N`/`Даронес*`/`кот`/`NetProbe2811`/`Крыжопа`) через новый админ-экшен `POST /admin/moderation/players/{id}/action` с `{"action":"delete"}`. Ошибок 0; удаление шло строго по снимку `delete_candidates.csv` (183 id), список не перезапрашивался.
- **Осталось ровно 3:** 379 VK `Андрей Давлеев`, 131 OK `Андрей Давлеев`, 381 VK `Евгений Мартынов`; ники/платформы целы, удалённых id в базе нет. `Александр77` в БД отсутствует, его не трогали.
- **Сервер:** `main.go` — общий `deletePlayerAccount` (та же очистка, что у `/account/delete`: payments/stats/matches анонимизируются, reports удаляются); `moderation.go` — `delete` в `playerModerationActions`, идемпотентно; тест `moderation_delete_test.go`. `go build/vet/test` ok, интеграционный тест на локальной копии БД ok.
- **Deploy:** `23b7a02` (+ пустой `54af7bb` для рестарта) в `origin/main`; клиентский PCK не менялся.
- **Проверка:** `/health` ok (`database=ok`, `live_matches=0`, uptime сброшен), `/stats/dashboard` 200. Снимки до/после: `%TEMP%\opencode\player_cleanup\players_before.json`, `players_after.json`.

## 29.11: удалены неудачные скины Мага 3/4, 1/2 целы — ЗАДЕПЛЕНО

Снимок после удаления двух скинов. Раздел «29.11 финал» ниже — предыдущий
снимок до удаления, оставлен для истории.

- **Исходники `mobile-ui` — `66bea41`** (`fix: remove failed mage skins 3/4,
  keep skins 1/2`). Удалены `art/generated/mage_astral`,
  `art/generated/mage_dark`, `ui/skins/mage_*.webp`,
  `ui/icons/skin_mage_*.png`; `skin_catalog.gd` — только id 1 «Варвар» и
  2 «Охотница» (unlock 101/102), `ORDER = [1, 2]`. `server/main.go` без
  103/104, `vk_auth.go` split 101–102, тесты и `moderation_page.go` без
  имён 3/4; пробы обновлены.
- **Деплой `HEAD:main` — `9671dff`** (`deploy: remove failed mage skins 3/4,
  keep 1/2`) в `origin/main` (deploy-репо).
- **Прод.** PCK **28 967 688** байт, SHA256
  `BC8C8A0D892DD6D1EC5B35BA532687B57F6B9D72A11BFBB79F2E70BEA9B1C55D`.
  `EXPORT_EXIT 0`; импорт `--import` exit 0, `No loader found` по
  mage_astral/mage_dark нет. `/health` ok (database ok, live_matches=0,
  uptime 68 с после рестарта), `/game/` 200, отданный `index.pck` =
  28 967 688 байт, `/stats/dashboard?token=…` → 200.
- **Проверка содержимого PCK:** строк `mage_astral`, `mage_dark`,
  `skin_mage` — 0; `skin_barbarian` и `skin_archer_hood` — по 4 (скины 1/2
  на месте). Легаси-разблокировки 103/104 в профиле игнорируются, скины
  3/4 нельзя надеть/купить. Локально: ShopSkinProbe 61/0, LegendShopProbe
  127/0 на 1440×734 и 844×390, `go test ./...` ok.
- **Не менялось:** геймплей, магазин оружия, осколок, топор.

## 29.11 финал: скины Мага, осколок, топор, магазин, ник — ЗАДЕПЛЕНО

Снимок, который пользователь тестирует. Исходники `mobile-ui` — **`88f64fa`**
(`feat: mage skins beta, sky shard, shop card fix, axe grip 50`); деплой
`HEAD:main` — **`ae7eb9c`** в `origin/main` (deploy-репо).

- **Прод.** PCK **31 873 768** байт (`index_20261129_184915.pck`), SHA256
  `48014E7E2AE6CD8CACC8A985E2E704930C99C665072352268FBADA61E9F765C2`
  (скачан с прода — совпадает побайтово). `/health` ok, uptime < 300,
  `live_matches=0`; `/stats/dashboard?token=…` → 200.
- **Скины Мага — beta.** Добавлены `mage_astral` и `mage_dark` (id 3/4,
  unlock 103/104 по 5000, `class=1`). В игре они не были прописаны: дописаны
  `scripts/skin_catalog.gd`, `MetaProgression.gd` (`_valid_skin_id` вместо
  `clampi(...,0,2)`, `SkinCatalog.is_unlock_id`), `server/main.go` 103/104,
  `vk_auth.go` split 101–104, имена в `moderation_page.go`, тесты. Скины
  автоматически попали в warmup (2 модели) — бюджет VRAM/28 с не проверялся.
- **Осколок.** `assets/props/sky_shard.glb` вместо старого кристалла,
  `CRYSTAL_MODEL_SCALE=1.0`, `CRYSTAL_MODEL_Y=-0.5`; emission по поверхностям:
  золото остаётся золотом, светятся только кристаллические грани.
- **Топор.** id 17, `rotation.z 50` (было 38.52), модель/иконка уже в
  `e8908a0`.
- **Магазин.** `compact_desktop` при высоте < 820 px: картинка 118 px,
  зазор 4, кнопка 38 px + нижний отступ 4 — кнопка не выходит за карточку.
- **Ник.** `tools/shop_buy_stub.py` отдаёт «Александр77» (фикс был ещё в
  `e8908a0`), сервер-ник не менялся.
- **Проверки.** Импорт/parse 0 ошибок, `No loader found` нет; каталог скинов
  4/4 (card/icon/model грузятся); `go test`/`go vet` зелёные и в исходниках,
  и в deploy-репо. `gofmt -l` на Windows ругается на CRLF во всех файлах —
  не форматировать.
- **Осталось проверить руками:** скин Мага в руке и в бою (1H_Wand/2H_Staff),
  покупку 103/104 (цена 5000, инвентарь), карточки 3×3 в магазине на
  844×390 и 1440×734, положение осколка на алтаре/полу, warmup с двумя
  новыми моделями (время/VRAM). Скины считаем beta.

## Дедлайн VK/OK (24.11.2026)

> **На 04.12.2026 дедлайн наступил.** Статус модерации VK/OK уточнять у
> владельца; заморозка прода снята с 03.12, деплои идут по обычной процедуре.

- **Заявки на модерацию VK и OK поданы 24.11.2026, одновременно.** На
  доработку и выпуск — **10 дней, до 4 декабря 2026**.
- Цель: доделать игру для **VK и OK**. Обе сборки живые: `/game-vk/`
  и `/game-ok/`; OK-приложение открывает `/game-vk/`, OK-вход работает.
- Приоритет на эти 10 дней: требования OK для модерации, проверка VK
  после модерации, только критические баги с доказательствами. Геймплей,
  баланс и боты без прямой просьбы не менять.
- Минимальная юридика по решению пользователя (24.11): без отдельных
  юридических экранов и без KayKit credits (KayKit — CC0). На загрузке:
  «12+» сверху справа и полоска «Продолжая игру, вы соглашаетесь с
  условиями конфиденциальности». Удаление данных — ссылкой ниже
  «Сбросить общий прогресс» в настройках.

## Как работать: суб-агенты по максимуму (27.11.2026)

Решение пользователя: **по умолчанию делать работу через суб-агентов**, а
главная сессия — оркестратор: ставит задачи, сводит отчёты, коммитит и пушит.

**Жёсткое правило: для суб-агентов разрешена только модель
`opencode-go/deepseek-v4.1-flash` (DeepSeek Flash).** Другие модели для
суб-агентов не использовать: ни по умолчанию, ни «на пробу», ни как
fallback. В каждом вызове `subagent` указывать `model:
"opencode-go/deepseek-v4.1-flash"` явно. Если модель недоступна — остановиться
и сообщить пользователю, а не подставлять другую.

**Лимит и приоритет делегирования (30.11.2026).**
- Одновременно — **не больше 5 субагентов**. Задач больше — ставить в очередь,
  а не запускать шестого.
- Работу по умолчанию делают субагенты; главная сессия — оркестратор.
  Сама она делает только то, что нельзя делегировать: решения по вкусу и
  архитектуре, финальная сверка `git diff`, коммит/пуш/деплой, общение с
  пользователем.
- Всё остальное отдавать субагентам: поиск по коду, правки файлов, прогоны
  проб, скриншоты, сборка PCK, копирование в deploy, проверки HTTP, docs.
- Если задача выглядит «на 5 минут» — всё равно отдавать субагенту, если он не
  блокирует следующего шага. Себя беречь для решений, а не для рутины.

Правила, проверенные на пачке 27.11:

- **Делить по файлам, не по этапам.** Один агент — один набор файлов; в
  задаче явно писать «не трогай `game.gd`/`hero.gd`/`server/*`», иначе двое
  правят одно и то же. Пересекающиеся файлы — только последовательно.
- **Параллелить независимое:** правки в разных файлах, Go-тесты, deploy-copy,
  HTTP-проверки прода, документацию, разбор логов. 3–5 агентов — норма.
- **Godot-пробы и любые замеры времени — строго по одной.** Параллельные
  прогоны дают ложные FAIL: бюджет прогрева 28 с, VRAM-порог 320 МБ, кадры
  меряются wall-clock. Нельзя одновременно с пробами гонять `web_export.py`.
- **Каждому агенту в задаче:** цель, точные файлы/строки, что нельзя трогать,
  как проверить (имя пробы + ожидаемые числа), формат отчёта и обязательное
  «ничего не коммить и не деплоить». Коммит/пуш — только главная сессия.
- **Давать контекст, а не надеяться:** у агента чистый контекст. Писать
  найденные причины, номера строк, прежние цифры и известные ловушки.
- **Проверять отчёты, а не доверять:** агент мог остановиться на середине
  (как 27.11 с VRAM). Главная сессия делает финальный зелёный прогон сама или
  отдельным агентом-верификатором, затем сверяет `git diff`.
- **Долгие задачи не убивать:** смотреть прогресс по mtime файлов и списку
  процессов `Godot*`; останавливать только по просьбе пользователя.
- **Продолжение диалога** с агентом — по его `sessionID` в `subagent`; новую
  задачу лучше давать новому агенту, чтобы не тащить старый контекст.

## Новый чат — с чего начать (27.11.2026, ночь)

> Устарело как «текущее»: актуальное состояние — блок
> «Состояние проекта — 04.12.2026» сверху. Ниже — снимок 28.11 и список
> документов, он всё ещё полезен для входа в проект.

Читать по порядку: `AGENTS.md`, `docs/PLATFORM-ADAPTERS.md`,
`docs/VK-COMPLIANCE.md`, `docs/QA-M1.md`, `docs/QA-D1.md`, `docs/QA-M2.md`,
затем при необходимости — общую папку `C:\myGames\_АССИСТЕНТ` (см. ниже).

Текущее состояние (28.11.2026, ночь):

- прод — deploy-коммит **`e919e58`** в `origin/main`, PCK **28 612 060**
  байт, SHA256 `80F29B19…CB49BA`; `/health` ok, `live_matches=0`;
  `/game/` 200; `/quests` и `/profile` отвечают; серверная миграция
  ежедневок применена (`541caf2`);
- исходники `mobile-ui` — **`8082aab`** (fix: desktop OK token budget);
  до него `7570ce5` (daily quests, fog 10m black), `6d933dd`/`1fe2ffd`
  (mobile iframe detection);
- ежедневки **задеплоены**: 3 задания в день, 7/7, день закрыт только при
  **3/3**; 1 бесплатная замена + 2 платных по 1 осколку; 16 шаблонов
  (`buy_2` и `buy_3`), XP 150/200/250, осколки 3/4/5; лестница
  100 → 1000 → 3000 → скин, повтор с 1000; desktop-таблица под профилем,
  mobile-кнопка «ЗАДАНИЯ» в инвентаре + оверлей;
- туман: **10 м**, чёрный, ник/HP 10 м, `remote_players` в проверке
  видимости, плоскость 0.28, мягкий край 3 м; кусты не режутся по центру;
- мобильный layout: `mobile_ui` по UA/touch/ширине вьюпорта; OK mobile —
  identity-first (`logged_user_id`), desktop — token-first 30 с; watchdog
  12 с mobile / 60 с desktop; desktop OK проверен (`auth path=token`);
- юридика: стандартные документы VK/OK; свои `/privacy` и `/terms` на
  сервере, в игре ссылок нет; на лоадере только «12+»; в настройках —
  поддержка/сообщество;
- PCK кэшируется: `Cache-Control: no-cache` + ETag; один PCK `/game/`;
  `/game-vk/` и `/game-ok/` — redirect-shell'ы;
- VK- и OK-модерация поданы 24.11, дедлайн 4.12.2026; OK-покупки до
  одобрения не работают (платёжная система OK на профилактике);
- `OK_STRICT_AUTH=0`, клиентский UID-fallback оставлен до реального
  мобильного теста; подробности — `docs/QA-OK-TOKEN.md`;
- реклама VK: x2 за rewarded работает на ПК; на iPhone VK не даёт fill;
  интерстишиал после итогов; серверный x2;
- удаление данных — в настройках; кредиты (`credits/licenses.gd`) есть.

Ближайшие шаги: проверить на **реальном телефоне** OK/VK — вход, лобби,
кнопка «ЗАДАНИЯ», оверлей, матч; после матча убедиться, что прогресс
ежедневок и награды сохранились (тестовый матч прошёл, но прогресс после
него не перепроверен — браузер закрылся). Затем кабинеты 12+/разработчик/
скриншоты, security P0 из `docs/SECURITY-AUDIT-2026-11-26.md`, прогрев в
маленьком окне. Геймплей/баланс/ботов без просьбы не менять.

## Сборка 27.11.2026 (вечер, шейдеры) — ЗАДЕПЛОЕНА

Шейдерная оптимизация пунктов 1–4 (пункт 5, запекание, не делали). Исходники
закоммичены (`mobile-ui` **`10985a9`**), деплой — **`d8c2703`** в `origin/main`,
PCK **27 876 760** б. Приёмка: `docs/qa-shader-opt-2026-11-27/`
(`BASELINE.md`, `ITEM1-web.md`, `ITEM4-COMBINED.md`, `FINAL-ACCEPTANCE.md`).

- **Состояние.** Ветка `mobile-ui`, HEAD `10985a9` (после docs-only `75ea3d9`).
  Закоммичены ровно 7 файлов: `scripts/arena_kit.gd`, `scripts/game.gd`,
  `scripts/warmup_flow.gd`, `scripts/welcome_overlay.gd`, `scenes/Main.tscn`,
  `tools/warmup_probe.gd`, `tools/vk_perf_web_export_patch.py`.
  `server/*.go` не менялись.
- **Числа (844×390 mobile low, ANGLE-D3D11).** links **206 → 155** (−24.8 %),
  link block **67.84 → 49.69 с** (−26.8 %); худший линк 2570 → ~2.2 с;
  1440 high: **147 links / 49.88 с** (−28.6 % / −26.4 %). WarmupProbe:
  844 low one-pass **284.5 МБ** (< 320), 1440 high **390.6 МБ** — без изменений.
- **Что сделано.** Web: `TS_STORAGE_PERSIST` (`navigator.storage.persist()` +
  `estimate()`), карточка «Первый запуск: подготовка графики» до
  `ts_graphics_ready` (ставится на кадре 100 % прогрева). Готовка: единый
  `ArenaKit.apply_quality` (low/medium) до первого кадра, один
  Environment/Sun на второй проход, 3 базовых класса + локально надетый скин,
  low/medium без sky/reflection (дешёвый radiance). Пункт 4: `cull_back` для
  floor/rock/plaza/grass/void, два материала в `Main.tscn`, rim только на high,
  кэши фабрик материалов.
- **Откатано.** Удержание материалов (retention): дало −3.9 % links при
  **+25.4 МБ VRAM на high** (390.6 → 416.0) — откатано полностью. Пункт 4 сам
  по себе: −7.2 % links, но −1.0 % block (внутри шума ±10 %) — оставлен, т.к.
  в сумме даёт 155 links и не ухудшает VRAM/картинку (high визуально не
  изменился, rim сохранён).
- **PCK.** `index_20261127_180838.pck`, **27 876 760** б, SHA256
  `C4AFFA6272272D74F049C83FCEC5DB2A220BA6C238A0D3A1B0F64139577F687F`; в
  `build/web` (под этим именем) и `server/web/index.pck` — побайтово совпадают.
  Шелл: по одному `TS_STORAGE_PERSIST`, `TS_DPR_CLAMP`, `vk_perf_diag.js` и все
  до `index.js`.
- **Приёмка (27.11 вечер).** `BattleStartE2EProbe` mobile: live 0–5 с avg 6.9 /
  max **13.94 мс**, 0 кадров >33, звук старта боя сразу после `live`
  (задержка 0.0 мс), FAILURES=0. `FirstClashProbe` mobile low: 7.24 мс /
  0 >33 (один разовый спайк 132 мс на t=814 мс, `pipe_compiled=0`, повтор не
  воспроизвёлся). `HpDesyncProbe` 93/0, `NameTagProbe` 72/0,
  `ScoreboardProbe` 77/0, `ResultsProbe` 0, `FogProbe` 0 FAIL. `go test
  -count=3` ok (131 PASS / 0 FAIL / 1 SKIP), `go vet` чисто;
  `gofmt -l` показывает предсуществующий `payments.go` (выравнивание в const,
  файл не трогали). Deploy-дерево `three-skies-ads-deploy` — **`d8c2703`**
  (`deploy-ads`), запушено в `main`; `go test`/`go vet` зелёные.
- **Прод после деплоя.** PCK **27 876 760** б, SHA256
  `C4AFFA6272272D74F049C83FCEC5DB2A220BA6C238A0D3A1B0F64139577F687F`;
  `/health` ok, `live_matches=0`; `/privacy`, `/terms` 200;
  `/admin/moderation` без токена 403; `/game/` 200;
  `If-None-Match`/`If-Modified-Since` → **304**; `TS_STORAGE_PERSIST` в
  `/game/index.html` есть, `fileSizes.index.pck=27876760`.
  Прод-прогон CDP `?mobile=1&tutorial=1&perf=1`: **155 links / 50.1 с**,
  `LIGHT_RIM_USED=0`, `USE_RADIANCE_MAP=51`, `[Tutorial] warmup done`.
- **Дальше.** Реальные устройства VK/OK/iPhone/Android; security P0;
  retention материалов не повторять без нового бюджета VRAM (high 390.6 МБ).

## Сборка 27.11.2026 (день, 16:47 MSK) — ЗАДЕПЛОЕНА

Прод deploy **`3f23ea2`** в `origin/main`; исходники — **`3e7757d`** в
`mobile-ui`. Пачка полностью проверена и выкачена.

- **Прод.** PCK **27 872 184** байт (+12.5 КБ), SHA256
  `15E29D919B66655DEE5B21F47F3CCD974FB15AF303196D64FCD6FB8E591E26E0`,
  метка сборки `20261127_164430` (UTC-метка контейнера `20261127_134732`).
  `/health` ok, `live_matches=0`; `/privacy`, `/terms` 200;
  `/admin/moderation` без токена 403; `If-None-Match` на PCK → **304**;
  `/game-vk/` 1017 б, `/game-ok/` 1016 б.
- **Боты.** Всегда `БОТ XXXX` (клиент и сервер), двойной `БОТ · БОТ` убран в
  HUD/итогах/поиске. `ScoreboardProbe` 63/77, `ResultsProbe` 12/10.
- **Респаун.** `15 + 8*clamp(earned/2000,0,1)` = 15–23 с для людей и ботов;
  обучение не тронуто (8–16 с, манекены не респавнятся); серверный гейт ботов
  ≥15 с (16.6 с с амулетом), людей — без изменений.
- **Туман войны.** Плоскость на всех качествах, кроме обучения; `y=1.5`,
  дыра 4.5–18 м от камеры, opacity 0.82. `FogProbe` — 4 конфигурации PASS.
- **Урон 4A.** Исходящий золотой/крупный (88, крит 104), входящий красный/
  мелкий (52), снаряд Великана не тронут. **Маг 5A:** база 39, тик 70,
  крит 10 % ×2, cap 250 — `MageBalanceProbe` 18/18 PASS.
- **Ники.** 2D screen-space `Label` (Philosopher, outline) + зелёные 3D HP-бары;
  `NameTagProbe` 72/0, в кустах/за камерой скрываются.
- **Старт боя.** Keeper ассетов + аудио-предзагрузка; прогрев first-clash
  разнесён по кадрам, `start_match` ждёт максимум 400 мс. `BattleStartE2EProbe`
  mobile: live 0–5 с avg 2.21 / max **9.05 мс**, 0 кадров >33; звук
  `match_start` сразу после `live`. Спавн героя 312 → 23.6 мс (one-pass).
- **Прогрев.** `WarmupProbe` 844 two-pass: pass1 320.2 → pass2 **295.2 МБ**
  (было 338.7 — keeper больше не удерживает тяжёлое на two-pass и вынесен в
  хвост после освобождения арены); 1440 peak 390.6 МБ. На mobile keeper
  работает только для аудио.
- **Тесты.** `LoadingWarmupSearchProbe` 0 FAIL, `TutorialLoadingProbe` 0 FAIL,
  `go test -count=3 ./...` ok (в deploy: 131 PASS / 0 FAIL / 1 SKIP),
  `go vet`/`gofmt` чисто. Флейк хоста закрыт детерминированным `joinPair` в
  тестах (серверное поведение не менялось).

### Шейдерная оптимизация 1–4 — сделана 27.11.2026 (вечер)

Пункт 5 (запекание) не делали. Работа в исходниках `mobile-ui` (не
закоммичена на момент записи), PCK собран, deploy-каталог обновлён, но **не
запушен и не задеплоен** — ждёт подтверждения пользователя.

| Метрика | Было | Стало | Δ |
|---|---|---|---|
| 844 low, ссылки | 206 | 155 | −24.8 % |
| 844 low, линковка | 67.8 с | 49.6–49.8 с | −26.8 % |
| 1440 high | 206 | 147 / 49.9 с | −28.6 % |
| `USE_RADIANCE_MAP` low | 110 | 50 | −55 % |
| `DO_SIDE_CHECK` low | 70 | 37 | −47 % |
| `LIGHT_RIM_USED` low | 6 | 0 | −100 % |
| `WarmupProbe` 844 low | 320.2/295.4 two-pass | **284.5 one-pass** | ≤320 ✓ |
| `WarmupProbe` 1440 high | 390.6 | 390.6 | ✓ |

- Пробы: `BattleStartE2E` mobile 0 FAIL, live max **13.94 мс**, 0 кадров >33;
  `HpDesync` 93/0, `Fog`/`NameTag` 72/0, `Scoreboard` 77/0, `Results` 0,
  `FirstClash` max 7.24 мс; `go test -count=3` 131 PASS / 0 FAIL / 1 SKIP,
  `go vet` чисто.
- PCK **27 876 760** байт, SHA256
  `C4AFFA6272272D74F049C83FCEC5DB2A220BA6C238A0D3A1B0F64139577F687F`.
- **Откатили удержание материалов (пункт 1):** дало −3.9 % ссылок, но VRAM
  high 390.6 → **416 МБ**, не проходит бюджет. Пункт 4 сам по себе −5.8 %,
  в общей сумме оставлен.
- Изменённые файлы: `scenes/Main.tscn`, `scripts/arena_kit.gd`,
  `scripts/game.gd`, `scripts/warmup_flow.gd`, `scripts/welcome_overlay.gd`
  (экран «Первый запуск: подготовка графики»), `tools/vk_perf_web_export_patch.py`
  (`navigator.storage.persist()`), `tools/warmup_probe.gd`.
- Вывод: cold-start на ANGLE-D3D11 остаётся дорогим (49.6 с против 4.5 с на
  ANGLE-GL), но программы и время срезаны на четверть без потери high-вида.
  Дальше — только модерация; новые шейдерные эксперименты не начинать.

## План модерации VK/OK (27.11.2026)

Составлен после аудита 27.11 (4 отчёта: требования vs код, живой прод, экраны,
механики). Ниже — решения пользователя и точный список работ. **План
выполняется волнами: оркестратор + 6 суб-агентов, см. «Оркестрация» ниже.**

### Вводные (не менять без просьбы)

- VK-сообщество: `https://vk.ru/club243770009`
- OK-группа: `https://ok.ru/group/70000062043632`
- Поддержка: `daroness@ya.ru`
- Разработчик: **Давлеев Андрей Вадимович, самозанятый**. Больше данных о
  разработчике не добавлять.
- Админ-токен: пользователь задал **`ADMIN_TOKEN`** в переменных окружения на
  RelaxDev. В коде дефолта `239837` быть не должно — только
  `os.Getenv("ADMIN_TOKEN")`; без переменной админка выключена (fail-closed).
  Дашборд модерации работает с этим же `ADMIN_TOKEN`.
- **OK-платежи не отключать** — без них не пройти модерацию. Но убрать обход
  подписи в `/vk/pay` (`site=OK`, `app_id`, `method`) и требовать
  `status=chargeable`; для OK — отдельный `/ok/pay` с проверкой сессии/uid.
- **x2 за рекламу удваивает и XP — так и задумано**, не убирать.
- Лицензии и кредиты **не трогать**: музыка создана ИИ, всё в порядке.
- Магазин, инвентарь, скины и лобби **не трогать**. Новичок сначала видит
  Welcome с одной кнопкой → обучение → только потом лобби.

### P0 — без этого не подаём

**1. Поддержка и разработчик**
- Константы: `VK_COMMUNITY_URL`, `OK_COMMUNITY_URL`, `SUPPORT_EMAIL`,
  `OPERATOR_NAME = "Давлеев Андрей Вадимович"`, `OPERATOR_STATUS = "самозанятый"`.
- «Настройки → Информация → Поддержка / Сообщество» открывает сообщество
  своей платформы (VK → `vk.ru/club243770009`, OK → `ok.ru/group/70000062043632`),
  а не страницу приложения.
- Та же ссылка в футере «Правил» и в бан-карточке (`lobby.gd:1389`).
- `/privacy` и `/terms`: оператор, статус, e-mail `daroness@ya.ru`, ссылки на
  сообщества, срок ответа ≤ 7 дней; жалобы UGC — 48 часов.
- В кабинетах VK/OK заполнить URL поддержки, URL политики, данные разработчика.

**2. Согласие и 12+**
- На лоадере — кликабельные ссылки на `/privacy` **и** `/terms`, упомянуть оба
  документа (сейчас только политика и `pointer-events: none`).
- Та же строка мелким шрифтом на Welcome, без новой кнопки.
- 12+ оставить на лоадере; в кабинетах выставить рейтинг 12+.
- Юр-страницы открывать в новой вкладке (`/privacy` отдаётся с
  `X-Frame-Options: SAMEORIGIN`, в iframe VK не откроется).

**3. UGC**
- Жалоба по `player_id`, а не только по нику; принимать ники 3–32
  (сейчас 3–12).
- Вернуть в «Правила» блок правил ника: длина, запрет мата, выдачи за других,
  рекламы и ссылок.
- Гостевые ники: фильтр мата, длина, запрет «БОТ …» и имён существующих
  игроков; онлайн-матчи только после входа (гость — максимум обучение).
- Явное принятие UGC-правил в согласии.
- Дубликаты ников разрешены, но жалоба/бан — по `player_id`.

**4. Удаление данных**
- Обезличивать `payments.external_id` (VK/OK UID).
- Чистить `stats_events.payload` (IP-хэш, ref).
- Удалять жалобы по `reported_player_id`, а не по нику.
- Синхронизировать тексты UI и политики с фактическим удалением.

**5. Безопасность (1.2.x)**
- Админка/дашборд: убрать дефолтный `239837`, читать только `ADMIN_TOKEN`;
  без переменной админка выключена (fail-closed). Токен не хранить в
  репозитории, HTML и query-строке логов.
- `STATS_TOKEN` — так же, без дефолта.
- Убрать legacy-байпас `requireSession` (пустой `session_token` не пускает);
  `player 1` восстанавливать вручную.
- OK-вход: ключи `OK_APP_KEY`/`OK_APP_SECRET` **уже заданы** (проверка
  27.11: `/auth/ok` с фиктивным токеном → 401 `invalid_ok_auth`, не 503).
  Но клиент **не отправляет** access token: `NetworkClient.auth_ok()` не
  вызывается, `ok_adapter.gd` использует `auth_ok_identity`/`ok_user_id`.
  Поэтому в волне 2 `ok_auth.go` **не трогать** — иначе OK-вход сломается.
  Отдельная задача: взять `local_access_token` из launch params (`platform.gd`
  уже ищет его в URL) → `auth_ok`; проверить на реальном OK; после этого
  убрать fallback `ok_user_id` (вариант A).
- OK-платежи **не отключать и не менять начисление**. В волне 2: убрать обход
  подписи в `/vk/pay` (`site=OK`, `app_id`, `method`) и требовать `chargeable`,
  если поле есть. `/ok/pay` не трогать, кроме привязки к уже существующей
  сессии. Товары, цены, начисления, магазин и x2 — не трогать. Если OK-клиент
  ходит через `/vk/pay?site=OK`, обход не удалять, а привязать к сессии и
  остановиться с вопросом.
- Бан проверять в `requireSession` и при `/auth/vk`, `/auth/ok`; отзывать
  сессии; запретить удаление профиля и перерегистрацию забаненному.
- Rate-limit на все изменяющие endpoints.
- **Задача:** получить `OK_APP_KEY`/`OK_APP_SECRET` в кабинете OK; после этого
  убрать fallback `ok_user_id` полностью (вариант A). До ключей — переходный
  режим B и известный риск в памяти.
- CORS и WS origin — allowlist; `/health` без `database_host/error`;
  `Cache-Control: no-store` для токенов; TTL/ротация сессий.

**6. Изоляция OK — волна 2, вместе с OK-входом по access token**
- В волне 1 **не трогать** VK Bridge и шеллы: OK-вход сейчас идёт через
  `VKWebAppGetUserInfo`, а OK-приложение открывает `/game-vk/`, где шелл
  определяет OK по `referrer ok.ru` и добавляет `vk_client=ok`. Любая чистка
  сломает вход.
- В волне 2: сначала OK-вход через `local_access_token` + `fetchOKUser`
  (сервер), затем `/game-ok/` без VK-строк и без VK Bridge, `/game/` грузит
  Bridge только для VK, `/game-vk/` без `ok.ru`/`vk_client=ok`.
- Fallback, если OK не даёт access token: Bridge оставить, убрать только
  VK-параметры (`vk_user_id/sign`) и VK-брендинг из URL/шеллов. Рабочий вход
  важнее формальной чистки.
- Юр-ссылки OK — на разрешённом домене, не на RelaxDev.

### P1 — риски

- Убрать тур по UI в обучении (3 подсветки).
- «ФОНТАН» над колодцем → «Золотой колодец» (`game.gd:1157`).
- Реальные favicon/иконки (сейчас пустой серый квадрат, `/favicon.ico` 404).
- `lang="ru"`, `meta description`, `og:*`.
- 844: обрезанная таблица итогов и текст правил под шторкой.
- Контраст «Удалить данные» и кредитов до AA.
- Длинный VK-ник (32) — ellipsis в лобби.
- Баннер «×2» показывать после ответа сервера (XP удваивать — как есть).

### Баги боя (от пользователя)

- **Пауза не работает в мобильном VK** (844×390, VK webview): кнопка паузы
  не реагирует, ничего нельзя выбрать. По памяти проекта мобильная кнопка
  паузы ранее была **убрана** — отсюда и жалоба. Вернуть кнопку (или жест) на
  мобиле, проверить `process_mode`/`mouse_filter`/`paused`/слои, добавить
  пробу: меню открывается, «Продолжить»/«В лобби» нажимаются.
- **Ник дергается при беге.** Проекция каждый кадр из `global_position`, а
  герой в `_physics_process`. Фикс: `get_global_transform_interpolated()` или
  сглаживание экранной точки + округление до пикселя; критерий < 1 px.
- **HP противника — красный** (сейчас зелёный у всех): свой/союзник зелёный,
  враг красный, цвет из того же источника, что цвет ника.
- **HP-бар скрепить с ником.** Сейчас ник 2D в `CanvasLayer`, бар 3D в
  `_physics_process` — расходятся. Перенести бар в тот же `NameTag`, обновлять
  из одной точки с фиксированным отступом; вместе скрывать в кустах/тумане/за
  камерой. Обновить `NameTagProbe`, `HpDesyncProbe`.

### Оркестрация: 6 суб-агентов, только DeepSeek Flash

- Все суб-агенты — строго **`opencode-go/deepseek-v4.1-flash`**; модель
  указывать явно в каждом вызове. Другие модели не использовать.
- 6 агентов в волне, у каждого свои файлы, пересечений нет. Агенты **не
  коммитят, не пушат, PCK не собирают и Godot-пробы не запускают** — это
  делает оркестратор на гейте.
- **Оркестратор коммитит и пушит после каждого зелёного гейта** (source →
  `mobile-ui`), без отдельного разрешения. **Деплой** (PCK → `main`) — после
  **каждой** волны (решение пользователя 27.11), затем проверка прода.
- Если пользователь в конце работы просит выключить компьютер — выключить
  (`shutdown /s /t 60`), не оставлять ПК включённым. Без просьбы не выключать.
- После каждой волны — гейт: parse, профильные пробы, `go test`/`go vet`.
  Только после 0 FAIL запускается следующая волна.
- Если агент не закончил — следующую волну по тем же файлам не начинать.
- **Старый PCK на проде не блокирует волну 1:** работа идёт в исходниках,
  локальные пробы видят актуальный код. Проверить PCK после деплоя волны 1;
  если он снова старый — чинить `WEB_ORIGIN`, а не ждать.

**Волна 1 (6 агентов):**

1. Поддержка/сообщество — `scripts/settings_panel.gd`,
   `scripts/rules_panel.gd`, `scripts/lobby.gd` (бан-карточка), новый
   `scripts/support_links.gd`.
2. Юридика/оператор + UGC — `server/legal.go`, `server/main.go`
   (report/ник 3–32), `server/moderation.go`.
3. Веб-оболочка — `tools/web_export.py` / `tools/vk_perf_web_export_patch.py`:
   **только** ссылки на политику и условия в строке согласия и 12+. Шеллы и
   VK Bridge в волне 1 не трогать (на них держится OK-вход).
4. HP/ники — `scripts/world_name_layer.gd`, `scripts/hero.gd`,
   `scripts/remote_player.gd`.
5. Пауза — `scripts/hud.gd`, `scripts/game.gd` (только пауза).
6. Платформенные адаптеры — `scripts/platform/*.gd`: **только** безопасная
   часть (ссылка поддержки по платформе, без изменения VK-вызовов). Изоляцию
   OK не делать до волны 2.

**Гейт волны 1:** `godot_console --headless --quit`; `NonCombatUiProbe`
844/1440; `TutorialLayoutProbe`; `NameTagProbe`; `HpDesyncProbe`; проба паузы;
`go test -count=1 ./...`; `go vet ./...`.

**Волна 2 (3 агента):** безопасность — `server/main.go` + `server/ws.go`;
`server/payments.go` + `server/stats.go` (в `payments.go` — только
подпись/`chargeable`, без товаров, цен и начислений; `ok_auth.go` не трогать);
изоляция OK — только после клиентского access-token пути, отдельной задачей.

**Гейт волны 2:** `go test -count=3 ./...`, `go vet`, проверки: админка без
`ADMIN_TOKEN` → 403/выключена, legacy-профиль не захватывается, OK-вход только
по access token, OK-платёж не начисляет чужому uid, забаненный не входит;
OK-вход после чистки шеллов по-прежнему работает.

**Волна 2.5 (2 агента):** хвост P0-2/P0-3 — `welcome_overlay.gd` + генератор
лоадера (`tools/web_export.py`): строка согласия со ссылками на `/privacy` и
`/terms`, упоминание UGC-правил; `lobby.gd`: фильтр гостевых ников (3–32, мат,
«БОТ …», без чужих имён), **без** запрета онлайн-матчей. Проверить, что гостевой
WS из волны 2 действительно отклоняет `join`; если нет — чинить в `ws.go`.

**Гейт волны 2.5:** parse; `NonCombatUiProbe` 844/1440; проба Welcome
(12+/ссылки/согласие); проверка гостевого ника (мат/«БОТ»/20+ символов);
`go test -count=1`.

**Волна 3 (3 агента): P1-полировка**

1. Обучение и колодец — `scripts/tutorial_controller.gd` (убрать тур из трёх
   подсказок), `scripts/game.gd` (3D-надпись «ФОНТАН» → «Золотой колодец»).
2. Веб-мета и иконки — `tools/web_export.py` + ассеты: `lang="ru"`,
   `meta description`/`og:*`, рабочие favicon и apple-touch-icon вместо пустого
   серого квадрата.
3. Мобильный UI — `scripts/results_screen.gd` (баннер «×2» после ответа
   сервера; обрезание таблицы на 844), `scripts/rules_panel.gd` (обрезание
   текста шторкой), `scripts/settings_panel.gd` (контраст «Удалить данные»),
   `scripts/lobby.gd` (ellipsis для длинного ника).

**Гейт волны 3:** parse; `NonCombatUiProbe` 844/1440; `ResultsProbe` 844/1440;
`ScoreboardProbe`; `TutorialLayoutProbe`; `ShopSkinProbe`; скриншоты до/после;
`go test -count=1`; деплой.

**Волна 4 (2 агента + ручная проверка): OK-вход по токену и изоляция**

Шаг 1 (клиентский токен) можно делать **параллельно с волной 3**: пока
fallback на `auth_ok_identity` жив, поведение не меняется и сломать нечего.
Сервер, платежи и шеллы на этом шаге не трогать.

1. Клиент: `scripts/platform/platform.gd` читает `local_access_token` из
   launch params, `scripts/platform/ok_adapter.gd` сначала вызывает
   `NetworkClient.auth_ok(token)`, fallback на `auth_ok_identity` только если
   токена нет.
2. Ручная проверка на реальном OK: вход работает, uid совпадает.
3. После успеха: серверный строгий режим (убрать fallback `ok_user_id`),
   изоляция OK (шеллы без VK-строк, VK-шелл без `ok.ru`, Bridge только VK).

**Гейт волны 4:** OK-вход на реальном устройстве; в OK-шелле нет `vk_*`;
`go test -count=3`; деплой.

**Волна 5:** реальные устройства VK/OK/iPhone/Android, кабинеты (12+,
URL политики/условий/поддержки, данные разработчика), финальный QA и подача.

### Порядок и приёмка

1–2 день: поддержка/оператор, согласие, UGC. 3–4: безопасность. 5: удаление,
изоляция OK. 6: баги боя + P1. 7: полный прогон, сборка, деплой, кабинеты.

Приёмка: первый запуск Welcome → обучение, 12+ и ссылки видны; поддержка
открывает сообщество; жалоба на ник 20–32 проходит; гость с матом/«БОТ» не
проходит; забаненный не входит/не покупает; OK-сборка без VK-строк; пауза
работает, ник не дрожит, HP врага красный, бар скреплён; `HpDesyncProbe`,
`NameTagProbe`, `NonCombatUiProbe`, `TutorialLayoutProbe`, `go test`/`go vet` —
0 FAIL.

## Сборка 27.11.2026 (ночь)

Прод deploy **`ab67eb2`** в `origin/main`; исходники — **`738c614`** в
`mobile-ui`. Финал performance-спринта, код и баланс больше не менялись.

- **Прод.** PCK **27 859 676** байт. `/health` ok, `live_matches=0`;
  `/privacy` и `/terms` — 200; `/admin/moderation` без токена 403. PCK
  отдаётся с `Cache-Control: no-cache` + ETag; повторный запрос с
  `If-None-Match` → **304**, 0 байт (проверено).
- **Прогрев.** Плавный прогрев ~25 с на этой машине, переход без рывка:
  тихий старт 1.4 с, бюджет 28 с. На этой машине vsync даёт 33 FPS и
  раздувает wall-clock; при 60 FPS ожидаемо ~20–21 с. Прогрев идёт в
  реальном `World3D` перед боем (не в пустой сцене), поэтому первый удар
  не компилирует материалы.
- **Синхронизация.** Десинк HP/`alive` разведён по ревизиям, хил ботов и
  `crystal_sync`/score sync исправлены; VFX low (lights/particles);
  x2 rewarded: таймаут 120 с, ожидание base, без interstitial после
  попытки; DPR clamp + диагностика через `?perf=1`.
- **First clash (Compatibility, кадры):** 62.7 → **15.5 мс**; mobile
  70.8 → **7.2 мс**; ult 334.7 → **14.5 мс**; **0 кадров >33 мс**.
- **Steady desktop high, no vsync:** avg 4.37 → **3.18**, p99 9.85 →
  **7.92**, max 54.66 → **23.24**, 0 кадров >33. Mobile p99 8.04 →
  **6.77**. PCK 50.4 → **27.86 МБ**; warmup 25.1/25.9 с (при 60 FPS
  ~20–21), peak VRAM 390.6/320.2 МБ.
- **DPR clamp:** на DPR3 p95 93.8 → **32.1 мс**.
- **Тесты:** 19+ проб, 0 FAIL; `HpDesyncProbe` 93/0, `NetDesyncProbe` 47/0;
  `go test`/`go vet` ok.
- **Не изменилось / осталось:** VK/Chrome shader links — 205 программ /
  ~68 с (ANGLE-D3D11; с `--use-angle=gl` 4.5 с — инфраструктурное
  ограничение браузера, не игры); warmup стал длиннее по wall-clock;
  desktop `start_match`→live 528 мс; один стартовый кадр 50–62 мс;
  security P0, reconnect/host-watchdog, реальные устройства VK/OK.
- **Оригиналы текстур:** `backups/textures-original-2026-11-26/` (untracked)
  + локальный тег; `.import` локальные (не в git).

## Сборка 26.11.2026 (вечер)

Прод deploy **`148909d`** в `origin/main`; исходники — **`39dc225`** в
`mobile-ui`. Это снимок состояния на конец дня.

- **Размер.** PCK **27 839 484** байт (~26.5 МБ) вместо 50.4 МБ. `/health` ok,
  `live_matches=0`; `/game/` 200, `/privacy` 200, `/terms` 200; админка без
  токена 403.
- **Кэш PCK.** `Cache-Control: no-cache` + ETag/Last-Modified; повторный
  запрос с `If-None-Match`/`If-Modified-Since` → **304**, 0 байт.
  `WriteTimeout` 120 с, `mainPackInfo` кэш на сервере.
- **Текстуры.** 30.47 → 8.92 МБ (−71%); PCK 50.4 → 27.8 МБ. Оригиналы:
  `backups/textures-original-2026-11-26/` (untracked) + локальный тег
  `textures-original-pre-opt-2026-11-26`. **`.import` в `.gitignore`**,
  поэтому тонкие настройки WebP-сжатия локальные, но собранный PCK уже
  уменьшен. Откат — вернуть файлы из backup.
- **UI.** Крупные карточки магазина, 2D-скины в лобби/поиске/HUD/итогах,
  «ЛЕГЕНДА», убраны лишние рамки, плашка новичка в цвет выбранного героя,
  кнопка «СЧЁТ» вплотную справа от карточки (золотой кант/иконка), итоги с
  2D-скином и кнопкой «В лобби» слева, таблица без скролла на desktop.
- **HUD.** Вернули 2D-аватар и меню паузы, скрыли золото и Tab в обучении,
  карточка без рамки.
- **Правила.** Вкладки «Правила боя / Правила игры / Модерация», UGC + SLA
  48 ч, поддержка/сообщество, в настройках ссылки на `/privacy` и `/terms`.
  На стартовом HTML остались 12+ и legal-строка, на Welcome/обучении их больше
  нет.
- **Обучение.** Отдельный экран загрузки после «Играть»/«Обучение», фон
  Welcome (key art/логотип), крупный логотип, заголовок «ЗАГРУЗКА ОБУЧЕНИЯ»,
  полоска на месте поиска; прогрев 10.3–10.6 с, переход ~11 с,
  `battle_prewarmed=true`.
- **Обычный матч.** Прогрев идёт параллельно поиску (30 с не меняли),
  `LoadingWarmupSearchProbe` 15/15, 53–54 шага, переход ~10.9 с.
- **Маг.** База 26 → 39 (+50%), ульта 10% крит ×2, сервер
  `classBaseDamage` 39, ult multiplier 2.0, cap ~405.6; probe 9.90% критов,
  средний тик 110.2. Обычные криты 5% не тронуты.
- **Кусты.** `BUSH_PROXIMITY_REVEAL=2.0`; remote-игроки корректно скрываются
  (ник/HP/модель 0.5), reveal на атаку/урон 3 с; ally nick тоже скрывается,
  свой остаётся; `BushStealthProbe` 32/32.
- **Осталось:** security P0 (см. выше), reconnect/host-watchdog (отложено),
  реальные устройства VK/OK/iPhone/Android, группы сообществ (ссылки TBD),
  реальные контакты/юрлицо в privacy/terms, тестовые аккаунты 200/201,
  `.import`-воспроизводимость.
- **Не путать:** 30 секунд ожидания матча оставлены по решению пользователя;
  PCK 27.8 МБ — это первый запуск/новый билд, дальше — 304.

## Backlog (26.11.2026)

> Архив: часть пунктов закрыта позже (реконнект/resume — 04.12, watchdog 4 с —
> 03.12). Актуальное — в блоке «Состояние проекта — 04.12.2026» сверху.

Решения пользователя 26.11.2026. Это не «сейчас»: без новой просьбы эти
пункты в работу не брать.

- **Реконнект после обрыва связи — ✅ СДЕЛАНО (resume по явному запросу,
  04.12); host-silence watchdog — ✅ 4 с (03.12).** Старая запись: решение
  пользователя 26.11.2026 — делать позже. При обрыве клиент завершает
  матч («МАТЧ ПРЕРВАН») и получает компенсацию 20 осколков + 1000 XP.
- **Ботов не трогать.** Сложность оставить как есть: новичкам `easy`, дальше
  `normal`, `hard` не включать. Баланс, урон и HP не менять.
- **Прогрев — только после «Играть», не на старте.** На старте игры: только
  загрузка файлов и профиль, без поиска матча и без прогрева. После нажатия
  «Играть»:
  - обычный матч — экран поиска (`LoadingScreen`) до 30 с, прогрев боя идёт
    параллельно с поиском;
  - обучение — тот же экран загрузки, прогрев с прогрессом, затем обучение.
  «Поиск игроков / загрузка арены» на старте не показывать — иначе теряем
  игроков на лишней загрузке.
- **Деплой-дисциплина.** Перед пушем в `main`/деплоем спрашивать
  пользователя, играет ли он, и не деплоить во время его игры. Обрывы 24.11
  у игрока 114 были из-за наших деплоев, а не бага игры — **не считать их
  доказательством проблем с реконнектом**.
- **Низкий приоритет: `/stats/data`, блок `recent`.** Показывает старые
  события — в `summarize` берётся хвост списка, отсортированного по
  убыванию. Починить, когда будем трогать статистику.

### Критический аудит безопасности (26.11.2026)

**Читать до любых работ с сервером/платежами:** `docs/SECURITY-AUDIT-2026-11-26.md`.
Кратко:
- **P0 (аудит 26.11, историческая запись):** дефолтные
  `ADMIN_TOKEN`/`STATS_TOKEN` = `239837` работали на проде; актуальная задача —
  только env `ADMIN_TOKEN`, дефолта в коде быть не должно;
  legacy-профили без `session_token` можно захватить/удалить
  (`requireSession`); `/auth/ok` принимает `ok_user_id` без проверки;
  `/ok/pay` и `site=OK` в `/vk/pay` не проверяют подпись; VK `name` не
  покрыт `sign`; UGC/жалобы не по правилам VK; при удалении остаются
  `payments.external_id` и `stats.payload.ref`; `sign` пишется в статистику.
- **Инцидент:** при аудите удалён реальный legacy-профиль `id=1` «Даронес».
  Восстановление — `docs/RESTORE-player-1.sql` (точечно, после закрытия
  legacy-байпаса; полный restore дампа не делать).
- **Клиентский аудит:** юридика (нет ссылок на политику/соглашение), поддержка,
  UGC/SLA 48 ч, портрет/safe area, тестовый режим VK-платежей — подробности
  в разделе 6 отчёта. Ничего из этого пока не исправлено.
- Ничего из этого пока не исправлено и не задеплоено. Это backlog до
  отдельного решения пользователя.

### Правила, сообщества и юридика (записано 26.11.2026, не делать сейчас)

**Статус: backlog. Ничего из этого сейчас не делать.** Ссылки и тексты
появятся после того, как пользователь создаст группы VK и OK (сегодня,
26.11.2026). До этого в игре остаётся текущая минимальная юридика.

1. **UGC-правила и SLA в кнопку «Правила».** Внизу панели
   `scripts/rules_panel.gd` (экран «Правила боя» в лобби и паузе) добавить
   блок:
   - ник: 3–12 символов, без мата/оскорблений, без выдачи себя за других,
     без рекламы и ссылок;
   - жалобы: кнопка «!» в бою (уже есть в боевой таблице) и форма в лобби;
     срок рассмотрения — **48 часов**;
   - меры: предупреждение, скрытие ника, бан; апелляция — через сообщество
     поддержки (VK или OK по платформе).
2. **Ссылки на сообщества VK и OK.** Пользователь создаст группы сегодня;
   ссылки пока **TBD**. Показывать в игре только ссылку текущей платформы:
   в VK — VK-группу, в OK — OK-группу, **не смешивать**. Ссылки
   **прямые, без share/utm/редиректов**. Место: внизу «Правил» и/или в
   настройках/поддержке. Платформу брать из `Platform` (адаптер), не из
   `OS.get_name()`.
3. **Своя политика конфиденциальности и пользовательское соглашение.**
   Решение: делать свою страницу на своём домене (например `/privacy`,
   `/terms` или одна страница «Соглашение и политика»), а **не**
   полагаться на типовые документы VK/OK. Ссылку добавить:
   - в стартовый загрузчик (сейчас там только текст «соглашаетесь с
     политикой конфиденциальности» без ссылки);
   - в настройки/правила;
   - в кабинеты VK и OK (URL должен быть публичным).
   Содержание: оператор/контакт, какие данные (VK/OK ID, ник, прогресс,
   платежи, логи), цели, сроки хранения, удаление, третьи лица
   (VK/OK/хостинг), возраст 12+, изменения. Это **не юридическая
   консультация** — при желании пользователь проверит у юриста.
4. **Контакт поддержки.** Сейчас в бан-карточке написано «напишите в
   поддержку» без адреса. Добавить реальный контакт/ссылку на сообщество
   (VK/OK по платформе) в настройки/правила/бан-карточку — после создания
   групп.
5. **Не делать сейчас.** Всё выше — только backlog; ссылки и текст появятся
   после создания групп VK и OK.

## P1 и боевая таблица (26.11.2026)

P1: `800ae8c`, `546c4a2`, `46039a6`, `1130175`; deploy `bcc638c`,
PCK 50 399 388. Боевая таблица: `0686a19`; deploy `c0a3eea`, PCK 50 410 764.

- **Модерация.** Бан блокирует `/profile`, `/session` (403 `account_banned`
  с причиной, без токена и данных) и WS join; скрытый ник → «Игрок»;
  предупреждения (`warnings`, `last_warning_reason`, `last_warning_at`) в
  профиле и админке. UI бана (z=300) и предупреждения (z=250) в лобби, один
  показ на новый timestamp.
- **Награды.** Клиентский outbox `meta_save.cfg` + повтор один раз за запуск;
  `/match_reward` идемпотентен; `match_finished` — критическая отправка;
  уникальные `room_id` между рестартами.
- **Экономика.** `/progress` принимает клиентские уровни только до
  `progress_initialized`; `/compensation` → 410.
- **Новичок.** Плашка «НОВИЧОК · N из 10» в лобби, матчмейкинг не менялся.
- **Прогрев.** Мобильный two-pass: пик VRAM 395.6 → 328.9 МБ (−67 МБ),
  время ~9.75 с; desktop — один проход.
- **E2E на проде** (тестовый аккаунт `id=200`, ник `QAМод142147`): warn →
  `warning_count=1`, hide → «Игрок», ban → 403 в `/profile` и `/session`,
  unban/unhide → ник вернулся, предупреждение сохранилось. Аккаунт оставлен
  разбаненным; можно удалить или не трогать.
- **Боевая таблица.** Tab на десктопе; на мобиле кнопка «ТАБ» 64×64 справа
  от карточки игрока (старое место паузы), панель под аватаркой. Колонки
  ИГРОК/У/С/ОСК./СЧЁТ, шапка «Свет X : Y Тьма», подсветка себя, сортировка
  по командам и счёту; кнопка «!» у людей → диалог жалобы (3 причины,
  `NetworkClient.report_player`); в обучении тоже работает, у ботов кнопок
  жалоб нет; игру не ставит на паузу.
- **Проверки.** `ScoreboardProbe` 51/51 desktop, 56/56 mobile, 28/28
  tutorial; `HpDesyncProbe` 93/93, `LobbyD1Probe` 20/20; parse 0 ошибок.
  Кадры `docs/qa-scoreboard-*.png`.

## Админка игроков (26.11.2026)

Прод: deploy `eb73327` в `origin/main`, PCK не менялся — **50 410 764**;
сервер перезапущен, `/health` ok, `live_matches=0`.

- **Страница.** `https://three-skies-server.relaxdev.ru/admin/moderation?token=<ADMIN_TOKEN>`
  (значение — из env `ADMIN_TOKEN`), заголовок «Админка». Только серверный HTML,
  клиент и PCK не менялись.
- **Список игроков.** `all=1`, поиск по нику, пагинация `limit`/`offset`
  (по 100) и `total`. Колонки: ID, ник, платформа, матчи, осколки, уровень
  аккаунта, последний вход, жалобы, действия. Уровни персонажей — в модалке
  «Прогресс/инвентарь».
- **Действия.** ban/unban, warn, hide/unhide ника, начисление осколков
  (`/admin/grant_shards`, 1..1 000 000), XP по персонажам `grant_xp`
  (`amount` может быть отрицательным; кривая `L*1000`, максимум 15 уровень /
  105 000 XP; осколки за уровень не начисляются; ставит
  `progress_initialized=TRUE`), удаление оружия/скинов
  `remove_weapon`/`clear_weapons` (`unlocked_weapons`, ID оружия 1–9,
  скины 101–102). Крыльев в игре нет — в админке их нет.
- **Авто-открытие ника.** Если `nickname_hidden=true` и игрок сменил имя
  в VK/OK, следующий вход (`upsertPlatformProfile`) обновляет ник и снимает
  скрытие. Если имя не изменилось/пустое/с матом или `nickname_custom=true`
  — скрытие остаётся. `/auth/vk` и `/auth/ok` тоже маскируют скрытый ник
  как «Игрок».
- **Проверено на проде** тестовым аккаунтом `id=201` `QAАдм150946`
  (standalone): 112 игроков в списке, поиск/пагинация, +6000 осколков,
  покупка оружия 4 и скина 101, XP +6000/−999999/+105000 (уровни 4/1/15,
  осколки не менялись), удаление 4 и 101, `clear_weapons`, 403 без токена
  на всех админ-эндпоинтах. Аккаунт оставлен разбаненным, 800 осколков,
  пустой инвентарь, Воин 15 lvl.
- **Тестовые аккаунты на проде:** 200 `QAМод142147` (1 предупреждение),
  201 `QAАдм150946`; можно удалить позже.
- **Ограничение:** `/buy_weapon` принимает `cost`, не `price`
  (клиент шлёт `cost`).

## Один PCK и runtime-платформы (25.11.2026)

- Сборка одна: `python tools/web_export.py` → `build/web` →
  `server/web/index.pck` (+ `index.html` с VK Bridge и reset-скриптом).
  Отдельных `web-vk`/`web-ok` PCK больше нет.
- `server/web-vk/index.html` и `server/web-ok/index.html` — тонкие
  redirect-shell'ы на `/game/`; сохраняют `search` + `hash` (VK launch
  params). OK-shell добавляет `vk_client=ok`; VK-shell — если referrer
  `ok.ru` (OK открывает тот же `/game-vk/`).
- `Platform` выбирает адаптер в runtime: OK (`vk_client=ok`, referrer
  `ok.ru`, `local_access_token`), VK (`vk_user_id`/`vk_app_id`/`vk_ts`/
  `vk_platform` в query или hash), иначе Standalone. Все три адаптера
  лежат в одном PCK; feature tags больше не выбирают платформу.
- VK/OK-приложения ведут на один build через shell'ы. Прогресс раздельный:
  `platform='vk'` / `platform='ok'` на сервере; в OK — ОКи и OK-ссылки.
- Проверки 25.11: `PlatformProbe` 22/22, `OKUiProbe` 10/10, `go test`/`go vet`
  ok; в браузере `[Platform] id=standalone/vk/ok` для `/game/`,
  `/game-vk/?vk_client=ok`, `/game-vk/#vk_user_id=...`, `/game-ok/`.

## Обучение: этапы 1–4 готовы (25.11.2026)

- **Этап 1 (бой) готов.** Игрок в обучении — Воин; 10 урона за удар,
  HP не ниже 1, смерть запрещена; дуэль с неподвижной Охотницей (120 HP);
  2v2 Воин + Охотница против Мага + Охотницы; 3v3 Воин + Маг + Охотница
  против Воина + Мага + Охотницы; 60 с; спавн-холд 1.5 с; боты в своей базе
  выталкиваются к центру и не бьют из базы; убитые боты одноразовые;
  Оболочка — телеграф 2 с, HP 1000 → 700 через 25 с.
- **Этап 2 (UI) готов.** Плашка обучения сверху по центру (offset 104),
  без затемнения; подсказки фонтана/магазина слева под аватаркой (на 390
  шире, 62%); при открытой лавке подсказка скрывается; старый выбор героя
  скрыт; из поиска матча убран «12+»; в стартовый HTML добавлены «12+» и
  юр-строка (проверено в браузере: `#age-rating`, `#legal-consent`).
- **Этап 3 (реклама) готов.** Ошибка rewarded — тихая надпись под x2,
  3.5 с, кулдаун 30 с, сырой код только в лог; interstitial без сообщений,
  переход всегда; успешный x2 работает. `ResultsAdProbe` 11/11.
- **Этап 4 (прогрев) готов.** Deferred после welcome: Охотница → кольцо
  Воина → Маг/союзная Охотница → VFX → первый удар; `[Tutorial] warmup
  done ms=561`, боты не спавнятся.
- Проверки: `TutorialCombatProbe` 29/29, `TutorialStagesProbe` 0 FAIL,
  `TutorialFinalProbe` 0 FAIL, `TutorialSkipProbe` 0 FAIL,
  `LobbyD1Probe` 0 FAIL, `D1ContractProbe` 0 FAIL, `ResultsAdProbe` 0 FAIL,
  `PlatformProbe` 22/22, `OKUiProbe` 10/10, `go test`/`go vet` ok.
- Кадры: `docs/qa-tutorial-1440-*.png`, `docs/qa-tutorial-390-*.png`,
  `docs/qa-loading-1440.png`, `docs/qa-loading-390.png`,
  `docs/qa-results-ad-error-1440.png`.
- Прод после деплоя: `main` **`46b510d`** (сборка `bfbfdba` + HTML-фикс
  скрытия 12+ после старта), один PCK **48 975 700**, `/health` ok,
  `live_matches=0`; обучение задеплоено, приветственная плашка проверена
  в реальном браузере (`?tutorial=1` → «ОБУЧЕНИЕ» → карточка).
- 12+/юр-строка на стартовом HTML скрываются, когда движок убирает экран
  загрузки (`MutationObserver` + interval 100 мс). Полный живой прогон
  дуэли/2v2/3v3/Оболочки и iPhone ещё остаются.

## Справочники и другие VK/OK проекты

- **`C:\myGames\_АССИСТЕНТ`** — общая папка ассистента: рабочие инструкции
  по VK/OK и материалы других игр (Антивирус 2, Танки и др.).
- Ключевые файлы: `ПЛАТЕЖИ_VK_OK.md` (платежи VK/OK, подписи, OK
  callbacks), `ОБЩЕЕ.md`, `ПРАВИЛА.md`, `_АРХИВ\` (архивные проекты),
  `Проекты\` (другие игры), `skills\` (навыки).
- По OK полезно смотреть `ПЛАТЕЖИ_VK_OK.md`, разделы 4, 7.2 и 10:
  детекция `vk_client=ok`, `VKWebAppGetAuthToken(append_local)`,
  `callbacks.payment`, требования модерации OK.
- RelaxDev: автосборка иногда зависает в статусе `Building`; в панели
  проекта есть «Сбросить зависшую сборку», затем «Редеплой». После деплоя
  проверять `/health`, размер PCK и `fileSizes`, а не только пуш.
- Не потерять: в `mobile-ui` на конец 27.11 незакоммичены только
  `backups/` (оригиналы текстур, untracked) и `server/web-ok/`; в `main` —
  собранные `server/web*` (PCK 27.86 МБ). Перед правками сверять `git status`
  и не перезаписывать их вслепую.

## Режим работы (23.11.2026)

- Агент один: правит, тестирует, коммитит, собирает PCK, деплоит, проверяет
  прод и пишет отчёт. Отдельные Codex/Luna больше не нужны.
- **«Выключить компьютер» = сразу `shutdown /s /t 60`**, не писать команду и не
  спрашивать. 23.11.2026 была такая ошибка.
- Платежи, рекламу и SDK внедряем только через `Platform`-адаптеры и только
  реальные, без mock. M1/M2/M2b готовы; OK-вход работает; платежи/ОКи — M4/M5.
- Сначала доказательство, один фикс — одна проверка.
- Ближайшие шаги (дедлайн **4.12.2026** наступил; актуальное — блок
  «Состояние проекта — 04.12.2026» сверху): стабильность батча 04.12, модерация
  VK/OK, реальные устройства VK/OK/Пикабу/iPhone/Android; security P0 по
  `docs/SECURITY-AUDIT-2026-11-26.md` и `/ok/pay`+`/auth/ok` — сразу после
  модерации ОК (решение владельца). Реконнект/host-watchdog с тех пор сделаны
  (resume + watchdog 4 с); геймплей/баланс без доказательств не трогать.

## Где игра живёт сейчас

- **Production:** `https://three-skies-server.relaxdev.ru/game/`
- Игра **полностью лежит на RelaxDev**: Go-сервер, WebSocket, PostgreSQL и веб-сборка (PCK + wasm) отдаются с этого домена. GitHub Pages больше не источник игры — только редирект на RelaxDev.
- Проверка: `GET /health` → `status=ok`, `database=ok`; `GET /game/index.pck` → актуальный `Content-Length`.
- Деплой: пуш в `origin/main` → RelaxDev пересобирает и перезапускает. Иногда нужен пустой commit для повторного деплоя. После деплоя проверять uptime в `/health` и размер PCK, а не верить пушу.
- **Перед каждым деплоем проверять `/health` → `live_matches` и `online_players`; выкатывать только при `live_matches=0`.** Скрипт: `tools/check_deploy_safe.ps1`. Рестарт контейнера рвёт живой матч; 23.11 так оборвался занос Оболочки.
- Сервер по SIGTERM завершает живые матчи текущим счётом, сохраняет результат и рассылает `match_finished` — контролируемый рестарт больше не должен давать «МАТЧ ПРЕРВАН».
- **Текущий прод — см. блок «Состояние проекта — 04.12.2026» сверху:**
  PCK **39 221 908**, деплой `1a9fe06`, исходники `ec3dbc5`, `mainPack = index.pck`,
  `Range` → 206. Ниже — историческая детализация на 27.11.2026 (не текущие цифры):
  - `main`: `ab67eb2` (финальная performance-сборка; до неё UI-спринт —
    `148909d`, боевая таблица — `c0a3eea`, P1 — `bcc638c`), `/health` ok,
    `database=ok`, `live_matches=0`.
  - `/game/index.pck`: **27 859 676** байт (~26.6 МБ) — единственный PCK.
    Было 50 410 764: текстуры 30.47 → 8.92 МБ (−71%). Внутри — плавный
    прогрев, фиксы десинка, VFX low, x2 rewarded, DPR clamp.
  - `/game/index.html`: `fileSizes.index.pck` = **27 859 676**.
  - `/privacy` и `/terms` — 200; ссылки из настроек; контакты/юрлицо пока
    тестовые (см. «Осталось»).
  - PCK отдаётся с `Cache-Control: no-cache`, ETag/Last-Modified; повторный
    запрос → 304, 0 байт. `WriteTimeout` 120 с, `mainPackInfo` кэш.
  - Легендарные скины: клиент и сервер **5000**; серверный тест
    `main_test.go` обновлён (`1742e45`). На тестовом VK-аккаунте оба
    скина уже куплены, поэтому повторная живая покупка не делалась.
  - `/game/shard.png`: 19 229 байт, `photo_url` для окна оплаты VK/OK.
  - Сервер покупок: `POST /vk/pay` (VK-подпись MD5; OK `get_item` с
    `site=OK` без подписи), `POST /ok/pay` (`callbacks.payment`), таблица
    `payments` с уникальным `(platform, order_id)`; начисление только на
    сервере. SKU `shards_100…shards_10000`, цена `N/100`.
  - Исходники покупок: `dfa5d66`, UX-фикс опроса профиля `84506d4`
    в `mobile-ui`.
  - **Реальная покупка VK проверена 25.11:** окно
    `VKWebAppShowOrderBox` показало «100 осколков за 1 голос» из
    `/vk/pay`; две покупки по 100 → баланс **195 321 → 195 521**
    (по +100 за заказ), сервер начислил. Кабинет: callback URL
    `/vk/pay` и `/ok/pay` сохранены, тестер и кабинет выплат подключены.
  - **UX-фикс выкачен:** `84506d4` опрашивает `/profile` до 90 секунд
    после окна оплаты, потому что VK возвращает `success=false`, пока
    серверный callback не завершён. В сборке `c0a3eea` фикс уже есть.
  - **OK:** окно оплаты открывается, но OK показывает «Платёжная
    система на профилактике» — блокер на стороне OK, не сервера.
  - Для теста VK с ПК: `dev.vk.ru` не открывается (TLS timeout), но
    `https://m.vk.com/app54906713` работает в обычном Chrome.
  - `/game-vk/index.html`: 1017 байт redirect-shell, `index.pck` → 404.
  - `/game-ok/index.html`: 1016 байт redirect-shell, `index.pck` → 404.
  - VK-приложение 54906713: вход, лобби и магазин проверены ранее на PCK
    `49 294 224` (легендарные скины по 5000, кредит в настройках);
    OK-приложение 512005268801 — вход проверен ещё раньше. **Сборку
    27 839 484 на реальных устройствах VK/OK/iPhone/Android не
    перепроверяли** — это в «Осталось».
  - Обучение: приветственная плашка проверена на проде
    (`?tutorial=1` → «ОБУЧЕНИЕ»); 12+/юр-строка скрываются после старта.
    Полный живой прогон дуэли/2v2/3v3/Оболочки ещё не сделан.
  - Исходники: ветка `mobile-ui`; деплой-артефакты: `server/web/index.pck`
    + `server/web-vk/index.html` + `server/web-ok/index.html`.
  - Сервер: `server/main.go`, `server/stats.go`, `server/vk_auth.go`,
    `server/ok_auth.go`, `server/progress.go`.
  - Дашборд: `https://three-skies-server.relaxdev.ru/stats/dashboard?token=<ADMIN_TOKEN>`.
  - OK-приложение **512005268801**; отдельного URL в панели OK нет —
    оно открывает `/game-vk/`, который ведёт на `/game/`.
  - OK-вход: `VKWebAppGetUserInfo(use_local:true)` → `/auth/ok`
    (`ok_user_id`, имя) → профиль `(platform='ok', external_id=uid)`.
    OK API и `OK_APP_KEY` для входа не нужны. Проверено на сервере:
    QA OK UID `999000112` → профиль создан → `/account/delete` → удалён.
  - **Проверено 25.11:** живой вход в OK-приложении работает. OK отдаёт
    `VKWebAppGetUserInfo` как `{type, data}` — клиент разворачивает;
    fallback — `vk_ok_user_id` из URL. `OK_APP_KEY` не нужен.

### Новое направление (24.11)

- Одна чистая игра без SDK в ядре + платформенные адаптеры и отдельные сборки
  `web-standalone`, `web-vk`, `web-ok`, позже `web-yandex`.
- Документы: `docs/PLATFORM-ADAPTERS.md`, `docs/DIFFICULTY-PLAN.md`,
  `docs/VK-COMPLIANCE.md`, `docs/MODERATION-REJECTIONS.md`,
  `docs/ADVISOR-MEMORY.md`, `docs/NEW-CHAT-BRIEF.md`. В
  `MODERATION-REJECTIONS.md` — полный перечень возможных причин отказа VK/OK
  и способы их закрыть. В `ADVISOR-MEMORY.md` — решения и память советника
  для нового чата.
- **M1 сделан (24.11):** autoload `Platform` + `StandaloneAdapter`, заглушки
  VK/OK/Yandex; `AdManager` и `shard_topup_panel` больше не mock; отдельные
  сборки `build/web` (standalone) и `build/web-vk`; в standalone нет VK Bridge.
  Проверки: `tools/PlatformProbe.tscn` (22/22 PASS), `go test`, оба web-билда,
  кадры магазина/пополнения. Детали — `docs/QA-M1.md`.
- **D1 сделан (24.11):** обязательное обучение 1v1 → 2v2 с союзником → 3v3,
  скип, экран правил, новичковый пул ~10 матчей, серверные
  `matches_played`/`novice` и `bot_difficulty`. Детали — `docs/QA-D1.md`.
- **M2 задеплоен (24.11):** `/auth/vk` с HMAC-SHA256/base64url (legacy MD5
  тоже), профиль `(platform='vk', external_id)`, миграция `players`,
  VK-экран входа без регистрации. Реальный VK-запуск работает, профиль
  «Андрей Давлеев» загрузился. XP/уровни персонажей и обучение — в серверном
  профиле (`POST /progress`); `matches_played`/`novice` серверные.
- **Бэкап/миграция (24.11):** свежий pg_dump восстановлен локально, строки
  совпали (103 players/49 matches/2 reports/872 stats). На проде после
  миграции 103 старые строки сохранены, 679 229 осколков, дублей 0.
  Детали — `docs/QA-M2.md`.
- **Следующая задача — M3:** юридика (возраст/согласие/политика/удаление),
  затем M4 монетизация.
- VK в текущем виде не пройдёт модерацию: нет юридика, реальная монетизация.
  Полный список — в `docs/VK-COMPLIANCE.md`.

## Что уже сделано

### Оболочка (главная боль)

- Расписание **2:00 / 4:00 / 6:00 / 8:00** считается от **серверного** `match_time`, а не от локальной загрузки сцены. На вебе сцена грузится позже `match_start`; раньше из-за этого первый спавн уезжал на 3:00+, дальше 5:00/7:00/9:00.
- Если сцена загрузилась уже после границы, но 45-секундное окно ещё открыто — Оболочка появляется сразу, а не ждёт следующие 2 минуты.
- `shell_state` со старым `spawn_id` (включая `0`) игнорируется. Это был тот самый «взрыв на 1 секунду»: stale `alive=false` приходил после спавна и прятал новую Оболочку.
- Смена хоста сбрасывает `shellSpawnID` на сервере; новый хост ждёт следующую границу.
- **Боты снова дерутся за Оболочку.** Ранее я по ошибке запретил им выбирать её целью и отклонял их урон на сервере. Это откатано 22.11: боты, как и игроки, идут к Оболочке и бьют её (`TestBotDamageAppliesToShell`). Смысл игры — драка за осколок, а не PvE только для человека.
- **HP Оболочки у хоста (22.11, вечер).** Сервер в эхе `shell_state` присылал `spawn_id=0`;
  клиент отбрасывает пакеты со старым id, поэтому у хоста полоска стояла на full HP.
  Теперь сервер кладёт в эхо `room.shellSpawnID` (`TestShellStateEchoKeepsSpawnID`), а хост
  не берёт из эха `phase/timer` — расписание 2/4/6/8 остаётся его, из эха идут только
  `alive/hp`. Проверено 9-минутным QA-боем: `S hp=723 → 584 → 494 → 324`.
- **Решающая Оболочка в sudden death (22.11, вечер).** При равном счёте на 10:00
  клиент спавнит одну Оболочку сразу; сервер завершает матч на первой доставке
  (`handleCrystalDeliver`, ветка `room.suddenDeath`). Раньше 2 минуты не было
  ни Оболочки, ни осколка, и победитель выбирался случайно. Проверено QA-боем
  с форсированным sudden death: спавн → смерть → осколок → доставка → результат.

### Мобильный UI и статистика (23.11, ночь)

- **iOS-раскладка.** `ui_layout.gd` классифицирует элементы по эталону 844×390,
  а не по фактической ширине экрана: на длинном iPhone счёт/скиллы больше не
  уезжают в центр.
- **Джойстик** видим на всех мобилах (убрана прозрачность, усилены база/кнопка).
- **Стан:** баннер «ОГЛУШЕНИЕ» в HUD + кольцо и надпись «СТАН» над героем.
- **Инвентарь:** колонки 0–35 / 37–63 / 65–100%, карточки оружия в одну колонку
  с прокруткой; кнопка «Сменить ник» и вкладки статистики помещаются.
- **Спиннер поиска** — нарисованное кольцо вместо символа `◌` (его не было в
  шрифте, на телефоне рисовался цифрой/квадратом).
- **Смена ника:** на вебе пробуем системную клавиатуру через HTML-поле;
  наша экранная клавиатура остаётся фолбэком.
- **Статистика:** серверные `/stats/event`, `/stats/data`, `/stats/dashboard`,
  `/stats/player`, `/stats/reset` (токен `ADMIN_TOKEN`). Клиентский автолоад `Stats`
  шлёт session_start, heartbeat, match_start, match_end. Площадка (VK/OK,
  iOS/Android/Desktop) и мусорный трафик (боты ВК, краулеры, превью) считаются
  отдельно. Проверено живым клиентом: session_start с классом и платформой.
  Важно: время события ставит сервер; клиент `ts` не шлёт.
- **Ник и player_id** зеркалятся в localStorage на вебе.

### Графика, нагрев и плавность (23.11, день)

- **Качество в настройках:** «Низкое / Среднее / Высокое», сохраняется в
  `user://settings.cfg` (`[video] quality`). На телефоне по умолчанию **низкое**,
  на десктопе — высокое.
  - низкое: 3D-разрешение 0.5, тени/glow/fog/лишние OmniLight выключены,
    частицы VFX /4 при 20 Гц, искры оружия вдвое меньше;
  - среднее: 3D 0.65 (моб.) / 0.85 (ПК), без теней и glow, но со светом;
  - высокое: 0.9 (моб.) / 1.0 (ПК), тени и эффекты включены.
- **FPS-счётчик** («Показывать FPS» в настройках): маленькая надпись сверху
  по центру, цвет зелёный/жёлтый/красный по порогам 50/30.
- **Лобби и инвентарь:** 3D-превью героя больше не рендерится каждый кадр.
  `SubViewport` обновляется один раз при смене класса/оружия, открытии меню и
  ресайзе (`UPDATE_ONCE` вместо `UPDATE_WHEN_VISIBLE`). Тень превью только на
  высоком качестве.
- **Бой:** на низком качестве дополнительно урезаны частицы и всегда-включённые
  искры оружия; прогрев кольца/надписи стана убирает фриз первой стычки.
- **Результаты:** добавлен правый отступ прокручиваемых таблиц, скроллбар больше
  не перекрывает числа и заголовок «ОСК.».
- **Магазин в бою:** цены −100 (400/350/350/400/400/350/250/350/250), окно
  800×520, 3×3 без прокрутки.

### Скины и легендарное оружие (23.11, вечер)

- **Варвар** — скин Воина: модель `art/generated/warrior_barbarian/rig.glb`,
  парные топоры `1H_Axe`/`1H_Axe_Offhand`, легендарка — `2H_Axe` со свечением.
- **Арбалетчица в капюшоне** — скин Арбалетчицы: официальная модель
  `Rogue_Hooded.glb` из KayKit Adventurers, меши объединены с анимированным
  ригом Rogue (те же кости/анимации) и его арбалетами; без самодельного капюшона.
- **Магазин скинов:** карточки «Скин» в магазине героя (1000 осколков),
  инвентарь «ИНВЕНТАРЬ · СКИНЫ» с карточкой «Стандартный вид» и кнопкой «Надеть».
- Скины хранятся в `equipped_skins` loadout; разблокировка — в серверном
  `unlocked_weapons` как `100 + skin_id` (101/102), без миграции БД.
- **Легендарки 1–3** (двуручное оружие, тяжёлый арбалет, посох) получили
  emissive-свечение: фиолетовое/золотое, оригинальные модели сохранены.
- **Новые оружия 4–9** в каталоге и тунере. Воин/маг включены:
  боевой топор, посох ученика (100), стальной меч, кристальный посох (400).
  Оба лука включены из последнего `weapon_tune_all.json` без правок:
  короткий (`offset -0.6, -0.05, -0.09`, `roll -80`, scale 1.0), эльфийский
  (`offset 0.06, -0.02, -0.04`, `roll -16.98`, scale 1.43).
  Тунер: `run_weapon_tuner.bat` или `tools/WeaponTuner.tscn`.
- **Арбалет Арбалетчицы** перевешен в левую руку: при загрузке модели
  `1H_Crossbow`/`2H_Crossbow` переносятся с `handslot_r` на `handslot_l`
  (runtime reparent, оригинальный GLB сохранён).
- В бою скин виден на модели игрока и в портрете HUD; имя в HUD остаётся
  классовым («Воин»), чтобы не обрезалось.

### Стелс, боты, база (23.11, ночь)

- Убран инвиз от колонн: `PillarCollision` больше не блокирует обзор.
- Кусты вынесены из центрального круга (радиус 20–24 м), зона 3.9 м, 7 кустов в кластере.
- В кустах автоатака не работает; скилл, урон и враг в 5 м раскрывают;
  союзники видят всегда; носильщик осколка всегда виден.
- Боты не выбирают скрытую цель; ульта мага не бьёт скрытых. Бот ищет куст,
  только если видел вход с 10 м (память 2.5 с).
- Союзные боты сопровождают носильщика, атакуют угрозу рядом, не фармят.
  Думают реже, есть задержка смены цели, убрано дёрганье.
- Фонтан/лавка: NavigationObstacle3D + steering-отталкивание.
- База: 100 HP/с после 3 с стояния; урон сбрасывает таймер, уход с базы
  сбрасывает; 5 с защиты после респавна; врагов выталкивает из купола.
- Респавн ботов: 2 с защиты от старых `alive=false`, нулевой HP не убивает
  только что возрождённого (лечит цикл «респавн → смерть»).

### Хил и экран итогов (23.11, вечер)

- Причина «полоска HP то прибавляется, то убавляется»: клиент регенерил в кусте
  и под благословением с ×2/×4, а сервер — 10 HP/s; раз в секунду `sync`
  откатывал HP вниз. Клиент теперь шлёт `regen` в `state`, сервер применяет
  `min(regen, 4)` к 10 HP/s (20 с талисманом); база 100 HP/s не умножается.
  Центр базы для регена — z=±28, как у клиента; пропуск пакетов >1 с больше
  не съедает весь реген.
- Причина «итоги не вышли»: `results_screen.gd` не компилировался
  (`display_class := CHARACTER_CLASS_NAMES[...]` — Variant), поэтому сцена
  результатов не загружалась. Исправлено на `String(...)`.
- Если соединение падает в живом матче, клиент завершает матч локально:
  заголовок «МАТЧ ПРЕРВАН», причина «Соединение с сервером потеряно».
  Матч **не засчитывается** как поражение; за обрыв начисляется компенсация
  **20 осколков + 1000 опыта** (серверный `/compensation`, кулдаун 10 минут,
  повтор при недоступном сервере). Экран показывает «МАТЧ НЕ ЗАСЧИТАН»,
  рекламный ×2 для компенсации отключён.
- Скин — только внешность: в итогах класс всегда Воин/Маг/Охотница,
  имя скина больше не подменяет класс.

### Охотница, магазин, инвентарь (23.11, ночь)

- Класс `fairy` переименован в **Охотницу** во всех подписях: лобби, магазин,
  HUD, итоги, выбор класса, скин «Охотница в капюшоне», тунер.
- Магазин: у Воина отключён стальной меч (остались топор + легендарный меч + скин);
  у Охотницы отключён только короткий лук, **эльфийский лук возвращён**;
  в магазине тяжёлый арбалет + эльфийский лук + скин. Купленное остаётся в инвентаре.
- Инвентарь: показываются только купленные оружия/скины + «Стандарт»;
  некупленные карточки и «В магазине» убраны; сетка 3 колонки на ПК, 2 на телефоне;
  в профиле базовый класс, а не имя скина.
- Смена легендарного оружия в инвентаре больше не пересоздаёт героя:
  `HeroUnit.refresh_equipped_gear()` переприменяет только снаряжение,
  убирая секундный фриз.
- Визуальный туман войны отключён (`FOG_OF_WAR_VISUAL=false`): это был дорогой
  полноэкранный overdraw; видимость врагов и так скриптовая. Среднее качество
  на VK остаётся доступным, дополнительный VK-режим не делали.
- Прогрев шейдеров (`_warm_battle_world`, `_warm_combat_world`,
  `_warm_first_clash_vfx`) теперь запускается и на **вебе**, а не только на
  телефоне. На PC-вебе его раньше не было, поэтому первый замес трёх героев
  компилировал материалы в бою и давал фриз. Прогрев идёт за панелью выбора класса.
- Сервер: `/health` отдаёт `live_matches`/`online_players`; по SIGTERM
  `finishLiveMatches` завершает живые комнаты текущим счётом, сохраняет
  результат и рассылает `match_finished`. Деплой-проверка:
  `tools/check_deploy_safe.ps1`. Админ-токен переопределяется через `ADMIN_TOKEN`.

### Правки по тесту 24.11

- Статистика осколков: при `shard_delivered` локальный игрок теперь увеличивает
  `player.match_crystals`, поэтому в таблице итогов его столбец «ОСК.» не 0.
- Ник на телефоне: HTML-ввод скрывается, а отправка откладывается на 2 кадра;
  игра больше не должна зависать при нажатии «Готово».
- Инвентарь: «Пожаловаться» и «×» снова в шапке панели, как в магазине;
  «Смена» и «Баланс» — шрифт 18, как ник.
- Магазин: превью скинов/оружия в окне `AspectRatioContainer` (0.82),
  не растягивается по ширине карточки; нижняя подсказка — 15.
- Качество «Высокое» снова доступно на вебе и мобильных (выбор игрока).
- FPS-переключатель крупнее и светлее; «Авторы и лицензии»/сброс — 15–16.
- «Играть»/«Обучение» сдвинуты левее, чтобы не пересекаться с чатом VK;
  карточки героев в лобби на ПК крупнее (200×300, центр 260×400).

### M1. Платформенное ядро (24.11)

- Autoload `Platform` (`scripts/platform/platform.gd`) + `PlatformAdapter`;
  `StandaloneAdapter`, заглушки `VKAdapter`/`OKAdapter`/`YandexAdapter`.
  Выбор по feature tags `web-vk`/`vk`, `web-ok`/`ok`, `web-yandex`/`yandex`,
  иначе standalone. В ядре нет вызовов `VKWebApp...`/`ysdk...`.
- `AdManager` вызывает `Platform.show_rewarded_ad`/`show_interstitial`; сигнал
  `rewarded_ad_completed` только после реального adapter callback. Фейковый
  таймер 1.5 с удалён. В standalone кнопка «x2 за рекламу» скрыта.
- `shard_topup_panel` вызывает `Platform.purchase(sku)`; в standalone кнопки
  «Купить осколки» и «Оплатить» скрыты, панель показывает «Пополнение
  недоступно». Mock-начисления и `[MOCK]` удалены; магазин больше не обещает
  «100 осколков = 1 голос» без платёжного адаптера.
- Export presets: `Web Standalone` (`custom_features="web-standalone"`,
  `build/web`) и `Web VK` (`custom_features="web-vk,vk"`, `build/web-vk`).
  `python tools/web_export.py --platform standalone|vk`; по умолчанию standalone.
  VK Bridge вставляется только в VK-сборку, в standalone его нет.
- Геймплей, баланс, боты, экономика и тюнинг оружия не менялись.
- Проверено 24.11: `tools/PlatformProbe.tscn` — 22/22 PASS; сцены `Lobby`,
  `Main`, `ResultsScreen` грузятся headless; `go test -count=1 ./...` — ok;
  standalone PCK `48 934 704` / HTML `10 962`; VK PCK `48 934 688` / HTML
  `11 123`; в браузере `[Platform] id=standalone` и `[Platform] id=vk`,
  `SCRIPT ERROR` нет; кадры `docs/qa-m1-shop-standalone.png` и
  `docs/qa-m1-topup-standalone.png`.
- M1 вошёл в общий D1-деплой 24.11: прод PCK `48 953 300`, `main` `94115d2`.

### D1. Обучение и новичковый пул (24.11)

- Первый «Играть» ведёт в обучение, если у профиля ещё нет матчей и нет
  `tutorial.cfg` с `completed/skipped`. Старым профилям обучение не форсится.
- Порядок: вступление/тур → **1v1** → фонтан и лавка → **2v2** →
  **3v3 без Оболочки** → отдельный **финал с Оболочкой**.
- 3v3: три врага ждут на выходе своей базы, союзники рядом с игроком; волна
  выходит одновременно, когда игрок у центра (≤30 м) или у базы, таймер 90 с
  стартует в этот момент. Финал: врагов нет, Оболочка ждёт 10 м от центра,
  3 с фиолетовый телеграф, HP 1000 → 700 после 25 с, пассивна.
- Монеты: партии по 5 вокруг фонтана на 5–6.2 м, 0.5 с оседания, переспавн
  через 8 с; стоя на месте не собираются. Телепорт к лавке — fade 0.25 с.
- Перед каждым боевым этапом `HeroUnit.reset_for_tutorial_stage()` сбрасывает
  кулдауны, HP и активный crit-каст. Игрок не погибает; боты `easy`.
- Кнопка «Пропустить обучение» с игровым подтверждением; скип сохраняется и
  открывает правила в лобби. События `tutorial_start/stage/complete/skip`.
- Экран «Правила боя» в лобби и паузе: цель, управление, Оболочка/осколок,
  магазин, победа, честное упоминание ботов.
- Сервер: `players.matches_played`, `players.novice` (новые — `TRUE`, старые —
  `FALSE`), отдельные комнаты для новичков, `match_start.bot_difficulty`.
  Профили `rookie`/`novice`/`easy`/`normal`/`hard`; `normal` сохраняет прежние
  значения.
- `matches_played` = завершённые бои: 0–4 — `rookie` (урон ботов −50%,
  скорость ×0.7, скиллы ~25%), 5–9 — `novice` (−25%, скорость ×0.85, скиллы
  ~55%), 10+ — `normal`. Ранний выпуск по винрейту убран, пул до 10 боёв.
  `hard` реализован, но пока не выбирается.
- Боты помечены «БОТ ·» на загрузке и в итогах; фейкового чата нет.
- Сброс прогресса чистит и веб-зеркало (`three_skies_player_id`/`nickname`).
  Раньше файлы удалялись, а localStorage возвращал старый id без токена:
  появлялось «Загружаем профиль», ник оставался, баланс выглядел нулевым.
- Проверено: `TutorialStagesProbe` 57/57, `TutorialSkipProbe` 9/9,
  `TutorialFinalProbe` 10/10, `LobbyD1Probe` 8/8, `D1ContractProbe` 7/7,
  `PlatformProbe` 22/22; `go test`/`go vet` ok. Кадры `docs/qa-d1_*.png` и
  `docs/qa-pacing-normal-match.png`, отчёт `docs/QA-D1.md`.
- Старая отдельная кнопка «II» в HUD удалена; аватарка и Esc открывают меню,
  тур по аватарке и текст про паузу сохранены.
- Пакет темпа задеплоен: standalone PCK `48 959 796`, VK PCK `48 959 780`;
  в прод-HTML сохранены VK Bridge и reset-скрипт.
- **Задеплоено 24.11:** `main` `03a6178`, на хосте `index.pck` `48 959 796`,
  вход `?v=20261124_102718`; `/health` ok, `live_matches=0`.
- В прод-HTML возвращён `vk-bridge.min.js` + `VKWebAppInit`: без него VK-webview
  не стартовал. Сам PCK остаётся standalone (`Platform` = standalone); отдельная
  VK-сборка с VK-адаптером — M2.

- Сервер — источник времени матча; клиент синхронизирует `match_time` по `match_time_left_ms`.
- Сервер владеет HP/смертью Оболочки, кристаллом, счётом, наградами.
- Исправлены: сброс `shellSpawnID` при смене хоста, ульта мага (`ult_lightning_storm`), сигнатура `SkyShell.take_damage`, анимации удалённых людей, арбалетчица (только арбалет), иконка тёмной фракции.

### Веб и звук

- PCK на вебе грузится range-кусками с `cache: 'no-store'`; иначе браузер смешивал старый PCK с новым («Game data is incomplete»).
- iOS/Safari: загрузчик PCK теперь заранее выделяет один 49 МБ буфер (раньше держал все 10 МБ куски + второй буфер), повторяет кусок 3 раза, принимает HTTP 200 как целый PCK и показывает кнопку «Повторить». Это лечит `Load failed` на iPhone после деплоя.
- **Рассинхрон HTML/PCK:** сервер читает `mainPack`/`fileSizes` из `index.html` и, если `/app/web/index.pck` другого размера, удаляет кэш и перекачивает PCK. Иначе после деплоя HTML новый, PCK старый — браузер получал «данные неполные»/`Load failed`.
- **VK/телефон:** сохранённое «высокое» качество принудительно сбрасывается на низкое; выбрать high на mobile/VK нельзя. Это убирает фриз на первой стычке.
- **Ник на ПК-вебе:** больше не открывается HTML-оверлей ввода (он забирал фокус и выглядел как зависание); используется обычный Godot `LineEdit`. ID и ник сохраняются сразу в `lobby.cfg` + `meta_save.cfg`.
- **Итоги:** кнопка «Играть снова» убрана, вход в бой только из лобби.
- Админ-выдача осколков: `POST /admin/grant_shards`, заголовок `X-Admin-Token: <ADMIN_TOKEN>`, тело `{nickname|player_id, amount}`. Ники ищутся без учёта регистра; при неоднозначности возвращаются `candidates`.
- Боевая музыка (72 с) зациклена и перезапускается при `state = "live"`.
- При потере фокуса/сворачивании мини-приложения Master-шина глушится, при возврате восстанавливается; в `_exit_tree` музыка и эмбиент останавливаются.
- Тёмная иконка фракции — `assets/ui/teams/dark_team.png`; баннер «×2 награды» опущен в центр; мобильная кнопка паузы убрана.

## Что проверено

- **23.11, вечер, финал (прод `dfb5a55`, PCK 48 921 504):** `/health` ok,
  вход 302 → `?v=20261123_142512`, `/game/index.pck` нужного размера,
  дашборд → 200. PCK собран из `338a0da`; экран итогов и превью грузятся из PCK.
- **23.11, вечер, превью:** причина «лук и арбалет коряво в превью» — превью
  в инвентаре рендерилось один раз до того, как проигралась idle-поза, поэтому
  захватывало T-pose. Теперь превью ставит idle на 0.6 с, обновляет посадку
  оружия и рендерит 3 кадра перед переходом в `UPDATE_ONCE`. Проверено кадрами:
  арбалет, короткий и эльфийский луки в руках, поза совпадает с боем.
- **23.11, вечер, магазин:** раскладка больше не зависит от высоты экрана:
  заголовок, баланс, вкладки, карточки, страница и подсказка живут в VBox
  панели. Проверено кадрами на 844×390 (mobile), 1420×832 и 2000×690 —
  «МАГАЗИН» и баланс не пересекаются, карточки не выходят за панель.
- **23.11, вечер, экран итогов:** причина «итоги не вышли» — `var display_class :=
  CHARACTER_CLASS_NAMES[...]` не компилировался (Variant), из-за чего
  `ResultsScreen.tscn` не загружался. Исправлено на `String(...)`; экран
  проверен кадром (обычный и прерванный матч).
- **23.11, вечер, хил:** клиент присылает серверу множитель регена (куст ×2,
  благословение ×2), сервер применяет его к 10 HP/s и считает базу от z=28;
  база 100 HP/s не умножается. Серверные тесты `TestUpdateState*` — ok.
- **23.11, вечер, обрыв связи:** если сокет умер в живом матче, клиент
  завершает матч локально и показывает «МАТЧ ПРЕРВАН» без наград; раньше
  игрок оставался в мёртвом бою без экрана итогов.
- **23.11, вечер, скины:** Варвар и официальная Rogue_Hooded проверены в лобби,
  инвентаре и реальном бою (локальный матч) — 0 `SCRIPT ERROR`; в бою видны
  модель и портрет скина. Магазин: карточки «Скин» 1000 осколков, страница
  оружие + скин, кнопки «Купить/Куплено»; инвентарь «ИНВЕНТАРЬ · СКИНЫ»,
  карточка «Стандартный вид», переключение скина.
- **23.11, вечер, оружие:** свечение легендарок 1–3 проверено кадром; боевой
  топор, стальной меч, посох ученика и кристальный посох включены и проверены
  в руке; арбалеты Арбалетчицы перевешены в левую руку. Оба лука включены
  ровно со значениями из `weapon_tune_all.json`: короткий (`offset -0.6,
  -0.05, -0.09`, `roll -80`, scale 1.0), эльфийский (`offset 0.06, -0.02,
  -0.04`, `roll -16.98`, scale 1.43), по кадру магазина видны.
- `go test -count=1 ./...` — ok (5.2 с); `TestWebSocketBotSyncAndServerValidation`
  прошёл 5/5 в отдельном прогоне. Ранее плавал по таймауту `read bot_states`
  под нагрузкой.
- **23.11, день (прод `00c2769`, PCK 45 878 492):** `/health` ok, вход 302,
  PCK нужного размера, дашборд 200.
- **23.11, день, UI:** настройки, результаты, лобби и инвентарь сняты на
  844×390 и 2000×690; результаты больше не перекрываются скроллбаром, блок
  качества и FPS-переключатель помещаются.
- **23.11, день, качество:** low/medium/high меняет 3D-масштаб (0.5/0.65/0.9),
  выбор сохраняется в `settings.cfg` и читается после перезапуска; FPS-счётчик
  включается и рисуется сверху по центру.
- **23.11, день, бой:** профиль 6 героев в Compatibility — avg 59.5 FPS, p5 58,
  min 46; draw calls max 142; физика 2.6 мс. Это десктоп, не телефон; на телефоне
  ещё нужен тест.
- `go test -count=5 ./...` — ok (25.3 с).
- **23.11, ночь: 3 онлайн-боя** на QA-стенде — 2 живых + боты, 4 живых + боты,
  6 живых (3 на 3). У всех клиентов **0 `SCRIPT ERROR`**; циклов
  «бот респавнится и сразу умирает» нет (0 за ≤3 с); Оболочка спавнится и
  умирает серверным событием, осколок доставляется.
- **UI-аудит мобильный 2000×690:** инвентарь (колонки, прокрутка карточек),
  спиннер поиска (нарисованное кольцо), настройки, лобби. Исправлены наложения
  колонок инвентаря и обрезка карточек/вкладок; спиннер больше не цифра.
- **Статистика:** живой клиент отправил `session_start` (класс, платформа);
  `/stats/dashboard?token=<ADMIN_TOKEN>` → 200; мусорный трафик считается отдельно.
- **После деплоя `00c2769`:** `/health` uptime сбросился, `/game/index.pck` =
  45 878 492, прод-страница грузится без `SCRIPT ERROR`.
- **Полный матч на финальной сборке `213705` (prod, 22.11 вечер):** Оболочка
  появилась на **2:00/4:00/6:00/8:00** (`spawn t=120.0/240.0/360.0/480.0`),
  жила 12–15 с, смерть — серверным событием, «исчезновения через 1 с» нет.
  Боты били её вместе с игроком, 0 `SCRIPT ERROR`.
- **Фикс HP хоста:** `TestShellStateEchoKeepsSpawnID`; 9-минутный QA-бой —
  HP Оболочки падал 723→584→494→324, спавны 120/240/360/480.
- **Решающая Оболочка в sudden death:** QA-бой с форсированным sudden death —
  спавн, смерть, осколок, доставка, `begin match result`.
- **Экран результатов:** реальный переход после осколка (1:0), полный кадр
  пробником — `docs/qa-results-probe-stats.png`, `docs/qa-results-probe-players.png`.
- 10 QA-боёв (6 с одним человеком + боты, 4 с двумя людьми) — 0 `SCRIPT ERROR`.
- **3 онлайн-боя 1v1** (по 2 живых клиента, разные классы) — Оболочка на
  2:00/4:00/6:00/8:00, 0 ошибок.
- `go test ./...` проходит, в т.ч. `TestBotDamageAppliesToShell`, `TestShellStateEchoKeepsSpawnID`.

## Что не проверено / риски

> Часть пунктов ниже закрыта позже (реконнект, watchdog, скины на телефоне —
> см. историю 03–04.12). Список оставлен как история на 23–24.11.

- **P1, осталось:** XP/MVP/ad-bonus всё ещё доверяются клиенту; админ-токен
  теперь только из env `ADMIN_TOKEN` (дефолт в коде убрать);
  PostgreSQL-интеграционных тестов нет, миграции проверены unit/static;
  предупреждение помнится в рамках сессии (`tree.meta`), после перезапуска
  тот же timestamp покажется снова.
- **P1, reconnect и host-silence watchdog — отложено пользователем
  26.11.2026:** не реализованы (только аудит), не срочно. См.
  «Backlog (26.11.2026)».
- **Реальный iPhone** после ночных правок не проверялся: у Андрея нет телефона
  под рукой, тестил брат. Нужен его тест раскладки, джойстика, стана и клавиатуры.
- **Скины на реальном телефоне** не проверялись: покупка за 1000 осколков,
  «Надеть», сохранение скина после перезапуска, анимации боя Варвара и
  официальной Rogue_Hooded.
- Капюшон Арбалетчицы — официальная `Rogue_Hooded.glb` из KayKit Adventurers,
  объединённая с анимированным ригом; на десктопе проверено, на телефоне ещё нет.
- Новые оружия 4–9: воин/маг и оба лука включены; посажены по последнему JSON.
  Арбалеты Арбалетчицы перевешены в левую руку на десктопе; на телефоне не проверено.
- `go test`: 16:27 `TestWebSocketBotSyncAndServerValidation` падал на
  `read bot_states: i/o timeout` под нагрузкой, но после финальных правок
  прошёл 5/5 и полный `go test -count=1 ./...` — ok. Если повторится, смотреть
  тайминг 3 с в `readUntilType`, а не серверный код ботов.
- Полный 10-минутный матч на новой сборке не перепрогонялся: ночные бои были
  по 165 с; спавны/смерти/доставка проверены, но не все 2/4/6/8.
- Боевой магазин: 3×3 без прокрутки, цены снижены; в лобби остаётся много
  пустого места. «Купить осколки» в standalone скрыта (нет платёжного адаптера);
  в VK/OK появится только после реальной монетизации M4.
- Лобби: свечение выбранной карточки героя заходит на соседние карточки; это
  ручная раскладка из UI-редактора, не менял, чтобы не сломать тюнинг.
- Качество «низкое» и прогрев первой стычки на реальном телефоне ещё не
  проверены: нужен тест брата (нагрев, дёрганье, фриз).
- `go test`: первый прогон 23.11 днём разово упал на интеграционном тайминге,
  затем `-count=5` — ok. Имя теста не поймано; при повторе запускать `go test -v`.
- Дашборд только запущен: реальный трафик/боты ВК ещё не накоплены.
- Sudden death на проде вживую не проверялся (только QA-стенд).
- Залипшая комната поиска не воспроизвелась; отдельного фикса нет.
- Windows EXE: нет шаблонов экспорта.
- **M2/VK:** один реальный VK-аккаунт проверен в `vk.com/app54906713` —
  профиль загрузился без регистрации. Осталось: второй VK-аккаунт, один
  аккаунт на двух устройствах, iPhone/VK webview, реальное завершение
  обучения и начисление XP в матче.
- **M2/БД:** бэкап снят и восстановлен, миграция прогнана на копии и на проде;
  старые 103 строки и 679 229 осколков сохранены, дублей 0. Повторять
  `TEST_DATABASE_URL=... go test -run TestVKProfileMigrationIntegration` при
  следующих миграциях.
- **M2/сборки:** `/game/` и `/game-vk/` задеплоены; VK-приложение переведено
  на `/game-vk/`. В PCK пока входят все адаптеры-заглушки, отдельная нарезка
  по платформам — позже.
- **M1/UI:** кадры M1 сняты на десктопе 1280×720; на телефоне магазин и панель
  пополнения после M1 не перепроверялись.
- **D1/БД:** новичковый пул проверен unit-тестами Go и клиентским контрактом, но
  не на реальной PostgreSQL/проде — локальной БД нет. После деплоя нужен живой
  тест: новый профиль → обучение/скип → первые матчи с easy-ботами.
- **D1/телефон:** обучение 1→2→3, скип и экран правил на реальном телефоне не
  перепроверялись; тайминги 60/75/10 с могут потребовать подстройки.
- **D1/hard:** профиль `hard` реализован, но в текущем пуле не выбирается;
  оставлен для сильных новичков/будущего тюнинга.
- **D1/сборки:** PCK `48 953 300` (standalone) и `48 953 284` (VK) собраны;
  standalone задеплоен 24.11 (`main` `94115d2`), VK-сборка пока локальная.
- Локальный QA-сервер без БД пишет `pq: SSL is not enabled` — только стенд.

## Правило на будущее (важно)

Проблема с Оболочкой тянулась **3–4 дня**. За это время было много гипотез, лишних правок и хождение по кругу; часть изменений (боты) была не по делу, потому что я цеплялся за старые логи вместо текущего симптома пользователя.

Если ситуация повторяется — **несколько попыток подряд не дают результата, гипотезы ходят по кругу, я снова начинаю менять геймплей без просьбы** — нужно остановиться и прямо написать пользователю:

> «Надо начать новый чат: ИИ затупил и не может решить это уже который раз. Вот короткий бриф текущего состояния, чтобы новый чат продолжил с места, а не с нуля».

В новом чате дать короткий бриф: проект, прод-URL, текущий PCK/коммит, что уже исправлено, что проверено, что не трогать.

## Как работать, чтобы не повторять

1. Сначала доказательство: лог, скриншот, таймстемп, размер файла. Потом правка.
2. Не менять геймплей (боты, баланс, поведение целей) без просьбы пользователя или лога, который прямо это подтверждает.
3. Несколько независимых фиксов — по одному, с проверкой после каждого.
4. После деплоя проверять прод: `/health` uptime, `Content-Length /game/index.pck`, HTML `fileSizes`; не считать пуш доказательством.
5. Держать этот файл в актуальном состоянии: версии, URL, что проверено, что осталось.
6. **Платежи, рекламу и SDK внедряем только через `Platform`-адаптеры и только
   реальные.** В ядре и публичных сборках не должно быть mock-оплаты, фейковой
   рекламы и прямых `VKWebApp...`/`ysdk...`. M1-ядро готово; VK/OK SDK — отдельные
   этапы M2–M5. Не добавлять `/vk/pay`, `/ok/pay` и счётчики аналитики без задачи.

## 28.11.2026 — ежедневки в паузе, рекламная статистика, честный прогресс

- **Прод:** исходники `4a9915f`, deploy `main` `2d5b65b`, PCK **28 635 436**,
  `/health` ok, БД ok, `live=0`. OK-приложение 512005268801.
- **Ежедневки (лобби):** premium-дизайн A; inline-таблица 300 px по центру между
  профилем и «Играть», карточки сдвинуты влево и заполняют область; overlay:
  чип `300` по центру, дни — рисованные ромбы, кнопки «Заменить» текстом.
  Галка выполненной карточки — нарисованный `DrawnCheck` 26 px, без `✓`;
  в inline-строке текстовой галки нет. Запрещённые глифы (`◆`, `↻`, `✓`)
  ловит `tools/daily_quests_probe.gd`.
- **Пауза в бою:** кнопка «Задания дня» в меню паузы (`PauseQuestsButton`),
  read-only панель ежедневок: 3 карточки с прогрессом, неделя `X/7`, `300`,
  «Назад»; замены и «Забрать» скрыты, игра остаётся на паузе. Проба
  `tools/pause_quests_probe.gd`: 56/0 на 1280×720, 1440×734, 844×390.
  Меню паузы увеличено до 420×404.
- **Прогресс заданий — ИСПРАВЛЕНО:** убран антифарм-лимит 60% цели за матч
  (`server/quests.go`). Раньше при 9000 урона за бой задание «Нанести урон 4000»
  получало только 2400; теперь засчитывается весь результат матча (clamp по
  цели). Обновлены `quests_test.go` и `docs/DAILY-QUESTS-SPEC.md`.
- **Реклама и дашборд:** `/stats/data?days=1|7|30` — просмотры, сессии,
  уникальные, новые, вернувшиеся (активность в 2+ разных дня), вернувшиеся
  сегодня, DAU по дням, реклама `offered/watched/skipped/not_watched/watch_rate`
  отдельно rewarded/interstitial. Клиент шлёт `ad_offer` и `ad_result`;
  успешный `/ad_interstitial` пишет `ad_result` на сервере. `go test ./...` — PASS.
- **Доступ к дашборду:** на проде env-токен задан, но **не** `239837` (403);
  найти его локально не удалось. Нужно посмотреть `STATS_TOKEN`/`ADMIN_TOKEN`
  в RelaxDev → Variables и открыть `/stats/dashboard?token=<значение>`.
  Новый билд при пустом env отдаёт 503 с инструкцией, при неверном — 403.
- **Не проверено:** реальный вход в OK на телефоне после этого деплоя;
  живой клик «Задания дня» в проде (панель проверена пробой на локальной сборке).

## 29.11.2026 — перф-оптимизация, магазин, спавн ботов

- **Прод:** исходники `f5e52ba`, deploy `main` `e796bb7`, PCK **28 711 928**,
  `/health` ok, `live=0`, дашборд 200. OK-приложение 512005268801.
- **Ежедневки выключены до модерации:** `scripts/feature_flags.gd`
  `DAILY_QUESTS_UI_ENABLED := false`. В лобби нет таблицы/оверлея/кнопки,
  в паузе нет «Задания дня», `/quests` не запрашивается. Включать одной строкой.
  Welcome: мелкая «Правила» под «Играть», открывает `rules_panel` модалкой.
- **Спавн ботов:** клиент использует серверный `slot` 0…5; хост, гость и боты
  раскладываются по шести точкам, тёмная команда зеркалится (`2 - slot%3`).
  `NetworkSpawnProbe` 30/0; бот больше не рождается в игроке.
- **Бафф феи:** `bless_team` + `RemotePlayer` + сетевой пакет `blessing`;
  сервер проверяет живую фею и команду. `FairyBlessingProbe` 38/0.
- **Перф арены:** 591→328 нод, 165→72 видимых меша, 84→28 StaticBody3D,
  12→8 OmniLight; деревья за картой убраны, ближний пояс в 5 MultiMesh;
  `Main.tscn` 226→19,7 КБ. Кусты/забор/навигация целы.
- **Шейдеры:** полный прогрев в реальном `World3D` (герои, фонтан, Оболочка,
  кристалл, руна, crit-кольца, числа, RemotePlayer), пулы молний, землетрясения,
  чисел, монет, кристалла и снарядов. `FirstClashProbe`: max 7,73 мс,
  0 кадров >33 мс; `PerfBattleProbe`: 0 hitch.
- **Веб:** дефолт medium, render scale 0.85, MSAA/SSAA off, shadow atlas 2048,
  DPR канваса ≤1.5. Сохранённый high получает 0.9 и без AA.
- **Магазин:** id 14 «Клинок Небесного Осколка» — 800, id 15 «Посох Небесного
  Осколка» — 800, id 16 «Топор варвара» (`2H_Axe` из `rig.glb`) — 500;
  id 6 «Посох ученика» — Обычное, id 9 «Кристальный посох» — Редкое.
  `server/main.go weaponPrices` обновлён; `LegendShopProbe` 0 fail.
- **Отложено:** тест hy3d.dev «Легендарный топор Воина» — пользователь ушёл
  спать; сначала картинка, потом 3D, в магазин не добавлять до проверки.
- **Не проверено:** два реальных ПК после оптимизации; safe-area/поворот
  на реальном iPhone.

## 29.11 hotfix — web scale 1.0, обучение без прогрева, топор

- **Причина 2 FPS на вебе:** Godot 4.5–4.7 в Web/ANGLE при `scaling_3d/scale`
  ниже 1.0 апскейлит depth/stencil на CPU каждый кадр (godot#119317, чинят
  только в 4.8). Поэтому `project.godot` `scaling_3d/scale` 0.85 → **1.0**, и
  `DeviceProfile.quality_render_scale()` на вебе всегда возвращает 1.0;
  пиксели экономим клампом DPR канваса (≤1.5), а не 3D-скейлом.
- **Обучение:** тяжёлый `_warm_combat_world`/`_warm_first_clash_vfx` больше не
  запускается из `_warm_tutorial_assets` — он держал второй всегда
  обновляющийся вьюпорт реального мира параллельно с уроком. В обучении
  остался только лёгкий прогрев моделей (воин/маг/фея).
- **Матч:** прогрев оставлен (он и убрал первые фризы), но теперь одна тяжёлая
  проходка на сцену (`_combat_warm_done`), и каждый шаг после `await`
  проверяет `_warm_aborted()`: `state == "live"` или мёртвая камера → выход.
- **Магазин:** id 17 «Топор Небесного Осколка» (hy3d, 4 материала, 1500),
  `weapon_catalog.gd` + `server/main.go weaponPrices`. `.import` в репозитории
  не хранятся (`.gitignore`), как и у остальных `.glb`/иконок.
- **Сборка:** PCK **28 912 936**, SHA256 `816A0704…6AFE53C`, экспорт
  `EXPORT_EXIT 0`, `godot_console --headless --quit` = 0.
- **Коммиты:** исходники `mobile-ui` **`e8908a0`**, deploy `main` **`eb75515`**
  (`three-skies-ads-deploy`); `ws.go`/`ws_test.go` не менялись (хэши совпали).
- **Прод:** `/health` ok, `database=ok`, `live=0`, uptime сброшен;
  `Content-Length /game/index.pck` = 28 912 936, скачанный PCK хэш совпал;
  `/game/` 200, `/stats/dashboard?token=<актуальный>` 200.
- **Осталось:** топор не проверен в живом матче (только каталог/магазин);
  `assets/props/sky_shard.glb` — черновик, не коммитить; тест обучения на
  реальном телефоне не прогонялся.

## 30.11.2026 — тофу-глифы `◆` → рисованный ромб, glyph_guard, ui_glyph_probe (ЗАДЕПЛОЕНО)

- **Проблема:** в карточках магазина и инвентаря ромб редкости `◆` (U+25C6)
  рисовался квадратом-тофу — Philosopher этот глиф не содержит.
- **Фикс:** `scripts/lobby.gd` — `_make_rarity_gem()` + `_add_gem_diamond()`:
  Control `RarityGem` из двух повёрнутых на 45° `ColorRect` (свечение + ядро),
  10–12 px, без текста. В магазине заменён `Label` с `◆`, в инвентаре
  `Label` → `Control` (имя `RarityGem` сохранено, раскладка карточки не менялась).
- **Страж:** `tools/glyph_guard.py` сканирует `scripts/`, `scenes/`, `ui/`
  (`.gd/.tscn/.tres`), вырезает комментарии, exit 1 на U+2190–21FF,
  U+25A0–25FF, U+2600–27BF, U+2B00–2BFF, U+1F300–1FFFF, плюс U+2212/U+2699/U+FE0F.
  Подключён в `tools/web_export.py::check_ui_glyphs()` **до** экспорта: при
  находках PCK не собирается. `python tools/glyph_guard.py` → `GLYPH_GUARD_OK`.
- **Проба:** `tools/ui_glyph_probe.gd` + `UiGlyphProbe.tscn` обходит лобби,
  магазин (3 героя, все страницы), инвентарь (верх/низ), правила, настройки;
  проверяет тексты, отсутствие `RarityGem`-Label и повёрнутые `ColorRect`.
  1440×734 — 15 394/0, 844×390 — 14 964/0, `UI_GLYPH_RESULT=PASS`.
- **Аудит шрифта:** `tools/font_coverage_audit.py` — Philosopher Regular/Bold
  против UI-текста: 167 уникальных символов, 0 отсутствующих.
- **Регрессии:** `NonCombatUiProbe` 1440/844 — 0 fail; `InventoryPreviewProbe`
  1440 — 0 fail, 844 — 6 fail «art takes most of the card height» (карточка
  184×124 при art 48×64). **Не регрессия:** на HEAD без патча те же 6 fail;
  мобильную раскладку карточки чинить отдельно, не в этом патче.
- **Сборка:** `EXPORT_EXIT 0`, `GLYPH_GUARD ok`, PCK **28 867 224**,
  SHA256 `3310E05C593BD8517C33973A8ED95343612E7000DDD64F5CDF49A34E09CEBC71`.
  PCK на 2,59 МБ меньше прошлого потому, что в сборочном дереве не было
  `ui_shots/`: отладочные скриншоты проб раньше попадали в PCK (код их не
  использует), теперь не пакуются.
- **Коммиты:** исходники `mobile-ui` **`d04addd`**, deploy `main` **`357242a`**.
  `scripts/ui_fonts.gd`, `assets/fonts/NotoSansSymbols2*` и `project.godot`
  (autoload `UiFonts`) — работа другого агента: **не коммитились** и в этот
  PCK не попали.
- **Прод:** `/health` ok, `database=ok`, uptime 41 с (сброшен), `live=0`;
  `Content-Length /game/index.pck` = 28 867 224 = `fileSizes` в HTML,
  скачанный PCK SHA256 совпал; `/game/` 200; `/stats/dashboard` без токена 403
  (токен только в RelaxDev → Variables).
- **Осталось (отдельным патчем):** fallback-шрифт для ников с эмодзи
  (`NotoSansSymbols2` + `UiFonts`, у другого агента в работе) — `◆`/эмодзи
  в нике игрока и чате всё ещё могут дать тофу.

## 30.11: обучение без левой карточки (цель только в верхней плашке) + левая колонка инвентаря вписана в панель — ЗАДЕПЛОЕНО

- **Обучение:** `scripts/tutorial_controller.gd` больше не вызывает
  `show_tutorial_card` ни на одном этапе — цель каждого этапа живёт только в
  верхней плашке (`show_tutorial_hint`). Этапы идут сами: 1/3 дуэль → 2/3 пара
  (intro 2,4 с) → 3/3 3-на-3 → финал «Оболочка» (telegraph через 2,4 с).
  `scripts/hud.gd`: `show_tutorial_card` / `_layout_tutorial_card` оставлены
  как legacy-комментарий для модальных skip/victory-диалогов и старых проб,
  поведение не менялось; `show_announcement` запоминает цель плашки и
  возвращает её после короткого объявления (убийство, ошибка магазина) через
  `_restore_tutorial_goal`.
- **Инвентарь (только мобильная ветка `scripts/lobby.gd`):** статистика одной
  строкой «подпись → значение», табы со шрифтом 14 и компактной плашкой,
  `menu_xp_remaining_label` с переносом, fade внизу колонки — левая колонка
  больше не срезается панелью. Десктоп не менялся.
- **Пробы 1440×734:** `TutorialStagesProbe` 0 fail, `TutorialLayoutProbe`
  0 fail (`LAYOUT_FAILURES=0`, 6 кадров), `NonCombatUiProbe` 0 fail,
  `InventoryPreviewProbe` 0 fail; `TutorialLayoutProbe` 844×390 (`--mobile`) —
  0 fail. `python tools/glyph_guard.py` → `GLYPH_GUARD_OK`;
  `godot_console --headless --path . --quit` exit 0. Закоммичены и сами пробы:
  `tools/tutorial_stages_probe.gd`, `tools/tutorial_layout_probe.gd`,
  `tools/tutorial_final_probe.gd` (проверяют «цель в плашке, карточки нет»).
- **Сборка:** `EXPORT_EXIT 0`, PCK **32 654 440** (31,14 МиБ), SHA256
  `F42B5071F222FE09A4DB10AD71C00C90CB7B73B39E489E8EADB963FBB6249DA8`;
  в PCK есть `scripts/tutorial_controller.gdc`, `scripts/hud.gdc`,
  `scripts/lobby.gdc` (всего 779 файлов).
- **Коммиты:** исходники `mobile-ui` **`89178ef`**, deploy `main` **`a291cfe`**
  (`three-skies-ads-deploy`); в деплое менялись только `server/web/index.html`
  и `index.pck`, `.go` не трогались.
- **Прод:** `/health` ok, `database=ok`, uptime 74 с (сброшен), `live=0`;
  `Content-Length /game/index.pck` = 32 654 440 = `fileSizes` в HTML,
  скачанный PCK SHA256 совпал; `/game/` 200.
- **Известный хвост:** в тестовом локальном профиле ник показывает кракозябры
  (`РђР›РµРєСЃ…`) — это double-encoded данные в локальном профиле, не прод;
  6 fail мобильной карточки инвентаря (art съедает высоту: карточка 184×124
  при art 48×64) остаются и на HEAD без патча — чинить отдельным патчем.

## 30.11: адаптивное лобби (s от 1440×734, три карточки героев всегда вместе) + карточка ХП в бою — ЗАДЕПЛОЕНО

- **Лобби (`scripts/lobby.gd`):** один коэффициент
  `s = clampf(minf(vw/1440.0, vh/734.0), 0.72, 1.35)` от фактического
  логического размера. От него считаются шрифты, отступы, верхние панели
  (профиль слева; баланс и «Магазин» справа; шестерёнка справа под балансом)
  и ряд карточек героев: слот `(available - 2*gap)/3`, центр ×1.0, бока ×0.88,
  ряд всегда внутри экрана. Мобильной ветки раскладки больше нет: телефон и
  десктоп идут одним путём, только размер шрифта базы отличается.
  Лобби больше **не читает** `ui_layout.json` (`lobby.*` снято с регистрации);
  `inventory.*` и `shop.*` не тронуты и работают как раньше.
- **Карточка игрока (`scripts/hud.gd`):** строка ХП = `max(20, font_height + 4)`,
  полоса и лейбл ровно `PRESET_FULL_RECT`, пересчёт на `size_changed`; текст
  «1050 / 1050» всегда по центру полосы (проверяется геометрией, не на глаз).
- **Проба:** `tools/hud_card_probe.gd` + `HudCardProbe.tscn` — 4 размера
  (844×390, 1170×540, 1560×720, 1920×920), проверяет вложенность лейбла в
  полосу ±2 px, высоту полосы ≥ font+4, минимальную высоту лейбла, карточку
  вокруг обоих и центровку лейбла при 50 % ХП. **0 fail.**
- **Прогоны (все 0 fail):** `HudCardProbe` 4 размера; `NonCombatUiProbe`
  844×390, 1170×540, 1440×734, 1560×720, 1920×920, 2340×1080;
  `TutorialLayoutProbe` 844×390 и 1440×734; `InventoryPreviewProbe` 1440×734.
  Матрица проверенных размеров: **844×390, 1170×540, 1440×734, 1560×720,
  1920×920, 2340×1080**. `python tools/glyph_guard.py` → `GLYPH_GUARD_OK`;
  `godot_console --headless --path . --quit` → exit 0.
- **Сборка:** `python tools/web_export.py` один раз, `EXPORT_EXIT 0`;
  PCK **32 660 408**, SHA256
  `18FEA805F79AC598EA5C5D0CFBDF6ABDCE76972D066D7E56A953A26204A7014C`.
  В PCK: `scripts/lobby.gdc` (155 085) и `scripts/hud.gdc` (69 222) + `.remap`,
  всего 779 файлов; `ui_shots/` в PCK не попадает.
- **Коммиты:** исходники и пробы `mobile-ui` **`91a67c6`**, deploy `main`
  **`26b6249`** (`three-skies-ads-deploy`); в деплое менялись только
  `server/web/index.html` и `index.pck`, `.go` не трогались.
- **Прод:** `/health` ok, `database=ok`, uptime 39 с (сброшен), `live=0`;
  `Content-Length /game/index.pck` = 32 660 408 = `fileSizes` в HTML,
  скачанный PCK SHA256 совпал; `/game/` 200.
- **Хвост:** на 1560×720 строка «До уровня: … XP» мелкая — читается, но стоит
  проверить на реальном телефоне; при желании поднять её минимум в `_fs()`.

## 30.11 (день): шестерёнка у «ПРАВИЛ» + ник не обрезан, полоса опыта внизу карточки — ЗАДЕПЛОЕНО

- **1. Шестерёнка.** `scripts/lobby.gd` (коммит `967f3e2`): настройки снова
  справа от «ПРАВИЛА» через `rules_rect`. Деплой: PCK **32 660 072**,
  deploy `main` **`be5447f`**. Проверено прод-кадром и пробой.
- **2. Ник в профиле.** `_build_player_profile` (~733) и
  `_layout_player_profile` (~1118): высота `ProfileNameHolder` теперь
  `theme_font.get_height(name_size) + 2` (пересчёт на каждый resize), а не
  фиксированные 28 px. Label не обрезается.
- **3. Полоса опыта.** Порядок `ProfileInfo`: имя → «Воин · Уровень N» →
  подпись «До уровня: … XP · N» → полоса последней (внизу карточки).
  Подпись видна на всех размерах (`maxi(9, roundf(11*s))`), высота полосы
  `clampf(roundf(14*s*s), 6, 20)` → 7 px при s≈0.72, 14 px при s=1.0.
- **Проба:** `tools/profile_card_probe.gd` / `ProfileCardProbe.tscn`
  844×390 / 1170×540 / 1920×920: `name_in_holder`, `holder_h>=font_h`,
  `xp_above_bar`, `children_in_card` — **PROFILE_CARD_FAILURES=0**.
  `NonCombatUiProbe` 1440×734 и 844×390 — 0 fail; `glyph_guard` OK;
  headless `--quit` exit 0 (только старые UID-warnings hit_fx).
  Кадры: `ui_shots/polish_lobby_{desktop,mobile}.png` (30.11 13:10–13:11).
- **Исходники `mobile-ui` — `8039cf1`**, деплой `main` **`d01c777`**;
  PCK **32 660 728**, `fileSizes` в HTML совпал, `/health` ok (`live=0`).




## ПОЛНЫЙ СПИСОК БАГОВ И ЗАДАЧ (30.11.2026, архив)

> Архив на 30.11. Актуальный список — «БАГИ 03.12 вечер» (все исправлены
> 04.12); текущее состояние — сверху. Ниже оставлено для истории.

Состояние прода: PCK **32 839 504**, лобби и инвентарь **откачены к виду 29.11**,
остальные фиксы сохранены. `ui_layout.json` жёстко задаёт прямоугольники
лобби и HUD (эталон 844×390, масштабируется), поэтому правки якорей в коде
не применяются — менять надо JSON.

1. **Плашка «Магазин»** — увеличена до 72 px (исправлено, проверить на телефоне).
2. **Профиль в лобби подрезается**: «Воин · Уровень N» уходит за нижнюю кромку,
   ник частично режется. Причина та же: `lobby.profile` в `ui_layout.json`
   = `h: 53`, а строки с fallback-шрифтом выше (~1.5× font-size). Нужно h ≈ 70–76.
3. **Шрифты мелкие** в магазине и инвентаре на телефоне: подписи «Оружие ·
   Редкость», цена, кнопки. Поднять минимумы (название ≥ 17, редкость ≥ 14,
   цена ≥ 16, кнопка ≥ 16).
4. **Инвентарь: левая колонка узкая** — текст не влезает **по ширине**.
   Сделать её шире (забрать у витрины/гардероба). Скролл оставить.
5. **Инвентарь: правая колонка** — пользователь хочет **один столбец**
   (после отката снова два).
6. **Карточка скина/оружия в один столбец**: кнопка «Надето» растягивается
   полосой на всю ширину — переделать в строку: миниатюра слева, название +
   редкость, компактная кнопка (~120–150 px) справа, одинаковая высота.
7. **Скиллы**: данные с уроном есть в `hero.gd` (`skill_line`), но после отката
   `lobby.gd` строка выводится без урона — вернуть вызов `HeroUnit.skill_line()`
   и шрифт 16 px на мобиле.
8. **Поиск матча**: пользователь не увидел новых карточек. Проверить на его
   устройстве (кэш PCK: открывать `?v=<новый>`), и что ростер показывается
   в offline/bots-режиме.
9. **Игра не запускается в обычном браузере** (по словам пользователя —
   только через ВК/ОК). Проверить загрузку и консоль на телефоне.
10. `↻` (U+21BB) нет ни в одном шрифте; эмодзи в никах — тофу.
11. Витрина инвентаря: персонажи разной высоты при листании.
12. «До уровня: … XP» мелко на очень широких экранах.

### Что уже исправлено и не трогать
- глиф `◆` → рисованный ромб + `glyph_guard.py` / `ui_glyph_probe`;
- fallback-шрифт (Philosopher → Alegreya → Noto Symbols 2, autoload `UiFonts`);
- первый Небесный осколок виден + свечение при переноске (`game.gd`);
- редкости: id 5 «Короткий лук» — Обычное, id 7 «Стальной меч» — Редкое;
- обучение без левой карточки, цель в верхней плашке;
- карточка ХП в бою (текст по центру полосы);
- поиск матча карточками (`loading_screen.gd`);
- деплой: HTML и PCK брать только из `server/web/` (иначе «404 range»).

## 30.11 (вечер 2): инвентарь в один столбец, карточка профиля, ровный магазин — ЗАДЕПЛОЕНО

Исходники `mobile-ui` — **`80f656d`**; деплой `main` — **`5d25165`**.
PCK **29 239 792** байт (−3.6 МБ: из PCK исключены `ui_shots/*`, см. ниже).
Прод: `/health` ok, `/game/` 200, `fileSizes.index.pck` = 29 239 792,
`Range: bytes=0-1023` → **206**, `mainPack = index.pck`.

### Инвентарь (`_build_player_menu`, `_make_inventory_*`, `_refresh_skill_info`)
- Правая колонка (скины и оружие) — **один столбец**, `grid.columns = 1`.
  Карточка строкой: миниатюра 48×64 / 72×86, название+«◆ редкость», компактная
  плашка «Надеть»/«Надето» 80×30 (десктоп 96×32) справа; высота 77 / 98 у всех.
  `_apply_compact_action_style()` урезает content margins, чтобы не была полосой.
- Колонки на мобиле **0.0–0.40 / 0.415–0.66 / 0.675–1.0** (десктоп 0.375 / 0.39–0.655 / 0.67–1.0);
  факт 1168×540: профиль **404**, витрина **260**, гардероб **328** px, без пересечений.
- Ник и смена ника из инвентаря удалены; баланс — строка `MenuBalanceRow`
  сразу под «ПРОФИЛЬ», выше уровня (`menu_shard_label`, 22 px). Попап ника в коде
  оставлен, но из инвентаря не открывается.
- Скиллы: строка через `HeroUnit.skill_line()` — «Название · N с · урон X»,
  `AUTOWRAP_WORD_SMART`, `effect` в тултипе. Статистика 120/64 (было 150/80).

### Карточка профиля в лобби (`_build_player_profile`)
- `ui_layout.json` → `lobby.profile`: `y 4`, **`h 76`** (было 6/53); десктоп 360×116.
- Порядок: ник 21/24 → «Герой · Уровень N» 15/16 → полоса 7/12 → «До уровня: N XP»
  под полосой (на мобиле **включена**, раньше была `visible = false`).
- Холдер ника = `font.get_height(size) + 2` (`_fit_profile_name_holder()`).
- `_profile_font()` — `FontVariation` с отрицательными spacing: символьные фолбэки
  `UiFonts` завышали строку в **1.75×** (21 → 37 px), из-за этого карточка не влезала.
- Золотая подсветка уровня + `LevelUpBanner` сохранены, `pivot_offset` по центру.
- Карточка накрывает верхушку звезды логотипа на ~15 design px (слово не задето).
  Если мешает — `lobby.logo.y: 65 → 82`, это одно число.

### Магазин (`_build_shard_shop`, `_make_shop_card`, `_refresh_shop`)
- Скачки были из-за разной min-высоты превью: скин 132 / оружие 96 → **+36 px**.
  Теперь одна высота (132 моб. / 150 дес. / 118 compact / 84 tiny), ряд с
  `clip_contents`, `alignment=CENTER`, `custom_minimum_size` = `_shop_card_height()`.
- Панель влезает в экран: 1168×540 → низ 534.6 ≤ 538; 844×390 → 386.9 ≤ 388
  (было свисание 100–137 px). Подписи «n / m» 12 и подсказка 13 без `_fs`-пола.
- Кнопка покупки 38 px с явным content margin, hover без scale (не дёргается).
- `_shop_metrics()` / `_shop_card_height()` / `_make_shop_label()` / `_style_shop_action()` —
  локальные хелперы магазина, общий `_make_label`/`_fs` не тронуты.

### Пробы и гейт
- `headless --quit` exit 0; `glyph_guard.py` OK.
- `ProfileCardProbe` `PROFILE_CARD_FAILURES=0` (844×390 / 1170×540 / 1920×920),
  `InventoryPreviewProbe` 0 fail (1168×540 --mobile и 1440×734),
  `NonCombatUiProbe` 0 fail (1440×734, 844×390 --mobile),
  `ShopLayoutProbe` 0: `ROW.min.y` 143.4 на всех страницах, `spread 0.0`.
- **PCK уменьшен**: `export_presets.cfg` → в `exclude_filter` добавлен `ui_shots/*`
  (раньше 8.2 МБ QA-кадров пеклись в PCK). Не убирать.

### Осталось
- Правая колонка инвентаря: очень длинные имена («Клинок Небесного Осколка»)
  идут через `SHORT_ITEM_NAMES`/эллипсис (текстовая зона 138 px при 18 px шрифта).
- 844×390: у панели магазина запас 0 px, арт на этом тире 84 px.
- Метрики магазина считаются при постройке лобби; при смене ориентации высота
  ряда остаётся от стартового вьюпорта (анкоры подстраиваются).
- Третья строка скиллов на мобиле уходит под вертикальный скролл профиля (так и было).

## ПЕРФ-ПЛАН: обучение сейчас, основной бой — на заметку (30.11, вечер 3)

Владелец: FPS в обучении снова падает, «облегчаем очень сильно», готов пожертвовать
визуалом, цель **60 fps** на телефоне. Небо в арене **не видно** (камера смотрит
на остров) — выключать и в основной игре тоже.

### Обучение (делаем первым)
1. **Небо выключить**: `Environment.background_mode = BG_COLOR` + тёмно-синий
   цвет, `ambient_light_source = AMBIENT_SOURCE_COLOR` (иначе арена станет чёрной),
   reflections off. Небо сейчас — `ProceduralSkyMaterial` в `scenes/Main.tscn`
   (env `Environment_vcsgt`), на low `apply_quality()` уже гасит glow/fog/ssao,
   но фон-небо остаётся и считается по всем пикселям.
2. **Карту обрезать до забора**: убрать всё за границей арены — пояса деревьев
   (5 MultiMesh + светящиеся деревья), кусты, камни, факелы, траву
   (`GRASS_HALF_X=100`, `GRASS_HALF_Z=80`), void-задник. Оставить пол арены,
   4 стены-забора и бойцов.
3. **Свет 6 → 2**: оставить `AltarGlow` + `WarmRim`, остальные omni скрыть.
4. **Эффекты в обучении не спавнить**: искры удара, crit-кольца, следы оружия,
   вспышки, свечение монет/кристалла, землетрясение. Только то, что нужно уроку.
5. **DPR для обучения 1.0–1.1** вместо 1.5 (clamp в веб-шелле). Пиксели — главный
   рычаг в Compatibility.
6. Приёмка: FPS-проба на 1168×540 и 844×390, цель steady 60 (16.6 мс),
   без кадров >33 мс; сравнить с текущим (замер до правок — в отчёте).

### Основной бой — на заметку (НЕ делать, пока не скажет)
- Небо выключить так же, как в обучении.
- Карта до забора: убрать декор за ограждением (деревья/камни/кусты/траву/void),
  оставить арену в границах — те же механики, меньше draw calls и overdraw.
- Свет 8/6 → 2–3.
- Эффекты **не резать** (это бой), но проверить счётчики частиц и прозрачность.
- Возможный отдельный «lite» пресет качества для средних телефонов.

## 30.11 (вечер 4): логотип/профиль, плашка «Магазин», откат магазина, экран загрузки, лёгкое обучение — ЗАДЕПЛОЕНО

Исходники `mobile-ui` — **`a0d785c`**; деплой `main` — **`55d6fee`**; PCK **29 241 312**.
Прод: `/health` ok, `/game/` 200, `fileSizes.index.pck` = реальному, `Range: 0-1023` → 206.

### Лобби (№16, №17)
- `ui_layout.json`: `lobby.profile` **h 78** (y4); `lobby.logo` — **y88, 300×169**
  (было 65 / 368×181). Карточка профиля и логотип больше **не пересекаются**:
  зазор 8.4 px на 1168×540 (до правки −20.6, т.е. карточка лежала на звезде),
  текст в карточке с запасом 22 px. Шрифты: ник 22, «Герой · Уровень» 16.
- `lobby.shard_shop`: **h 57** (было 72), низ y=62 до карточек героев (y65).
  Плашка 245×62 при 1168×540, текст по центру (поля 9/9), шрифты 22/15,
  пересечений с hero_1/2/3 и шестернёй нет; клик открывает магазин.
  Новые пробы: `tools/shop_plate_probe.gd` + `ShopPlateProbe.tscn`.

### Экран магазина (№3) — ОТКАЧЕН
`_build_shard_shop`, `_refresh_shop`, `_make_shop_card`, `_style_shop_tab`,
`_shop_page_count`, `_on_shop_item_pressed` вернулись к `308248d`; хелперы
`_shop_metrics/_shop_card_height/_make_shop_label/_style_shop_action/...` удалены.
Магазин снова свисает за экран (1168×540: over_y≈44.6) — **так владелец и просил**
(«вернуть как было»). Если решит чинить — отдельной задачей.

### Экран загрузки (№4, №5)
- Логотип считается от свободной полосы над героями: 507→**366 px** на телефоне,
  600→**497** на десктопе; низ логотипа всегда выше макушек на подиуме
  (1168×540: 215.5 против 226.4).
- «ЗАГРУЗКА ОБУЧЕНИЯ»/«ПОИСК МАТЧА», шкала и строка «% · стадия · с» — единый
  блок, прижат к низу: шкала 476.1..492.3, подпись 497.2..529.2 (отступ 10.8).
  Совет переехал ВЫШЕ блока, шкала его больше не перекрывает.
- `LOADING_UI_FAILURES=0` на 1440×734, 1168×540 mobile, 1920×1080;
  `TutorialLoadingProbe` 0; `LoadingWarmupSearchProbe` 0.

### Обучение (№8) — только `tutorial_mode == true`
- **Небо выключено**: `BG_COLOR` `(0.045, 0.06, 0.11)`, `sky = null`,
  ambient = COLOR 0.4, reflections disabled, glow/fog/SSAO/SSIL/volumetric off,
  тени Sun/DarkFill off (`ArenaKit.apply_tutorial_look`).
- **Карта до забора**: не создаются лес (5 MultiMesh), кусты, кристаллы, жаровни,
  факелы, void-задник, 96 коллайдеров; трава 100×80 заменена на `TutorialFloor`
  по границам арены. Внутри остались пол/разметка, 4 стены, алтарь, базы,
  лавка, колодец.
- **Свет 8 → 2** (`AltarGlow`, `WarmRim`); **эффекты не спавнятся**:
  burst/ring/dash/earthquake/golden_blessing/fairy_ult/fear_pulse/stun/root,
  crit-кольцо, carry_light, WeaponLight, ореол/руна благословения.
- **Розово-белые «пузыри»** = 6 систем `Fireflies` в `_create_ambient_decor()` —
  в обучении не создаются.
- Числа (headless, до → после): visible MeshInstance3D **70 → 44** (55 с игроком),
  MultiMesh **6 → 0**, visible OmniLight **8 → 2**, emitting particles **6 → 0**,
  деревья/кусты/трава/void 5/6/1/1 → 0. В бою все числа **не изменились**.
- `TutorialStagesProbe`, `TutorialCombatProbe`, `TutorialFinalProbe` — 0 fail.
- Кадр: `ui_shots/tutorial_look_after.png` (пол арены, без декора и пузырей).

### Осталось (следующая пачка)
1. Настройки: строка «Показывать FPS: ВКЛ» — убрать из UI (код оставить).
2. Экран поиска матча: логотип больше; «ТЬМА» плохо читается; «Прогрев боя: N%»
   скрыть/сделать прозрачным; карточки сузить; убрать дубли «поиск матча» /
   «бой начнётся».
3. Основной бой: небо off, карта до забора, свет 8 → 2–3 — на заметку.
4. FPS обучения на реальном телефоне **не замерен** (нужен `?perf=1` со скрина).

## 30.11 (ночь): перф основного боя, профиль 18/19, без строки FPS — ЗАДЕПЛОЕНО

Исходники `mobile-ui` — **`c5552eb`**; деплой `main` — **`ca31cf8`**; PCK **29 240 160**.
Прод: `/health` ok, `fileSizes.index.pck` = реальному, `Range: 0-1023` → **206**.
Владелец проверил обучение до этого: «ничего не лагает», поэтому меры перенесены в бой.

### Основной бой (`arena_kit.gd`) — `ArenaKit.apply_perf_look(root)`
- **Небо выключено всегда** (и бой, и обучение): `BG_COLOR (0.045,0.06,0.11)`,
  `sky = null`, ambient COLOR 0.4, reflections disabled, glow/fog/SSAO/SSIL/
  volumetric off, тени солнца и omni off. Небо в арене не видно — камера на остров.
- **За забором ничего не строится**: лес (5 MultiMesh, 36 деревьев), кусты-меши,
  кристаллы (4 кластера + 4 omni), жаровни (4 + 4 omni), факелы, void-задник
  (128 сегментов + 96 коллайдеров), трава 100×80 → один `ArenaFloor` (104×74).
- **Фонарей 8 → 4**: остались `AltarGlow`, `WarmRim`, `LightBase`, `DarkBase`;
  скрыты `LightHalfGlow`, `DarkHalfGlow`, `ShopWarmLight`, `FountainGoldLight`.
- **Колонн 20 → 10**: алтарь 8→4 (шаг 90°), базы 6→3 на каждую (шаг 120°),
  коллайдеры удалены вместе с мешами — невидимых стен нет.
- Числа: видимых MeshInstance3D **73 → 58**, MultiMesh **6 → 0**, OmniLight
  **8 → 4**, нод в `Arena` **327 → 162**, StaticBody3D **28 → 17**.
  `FirstClashProbe` 0 fail / max 6.25 мс, `BattleStartProbe` p99 3.03 мс,
  `PerfBattleProbe` 0 hitch, `TutorialCombatProbe` 0 fail.
- **Стелс:** кусты — механика укрытия, и они **на месте** (после ошибки: сначала
  снесли, владелец сказал вернуть). В бою 5 кустов внутри забора, 1 MultiMesh
  (20 инстансов), зоны `BushZone_*` те же, радиус 5.85; снаружи ничего.
  В обучении кустов и зон нет. `BushStealthProbe` FAILURES=0 (32 проверки).
  Деплой с возвратом кустов — `47fddd4`, PCK тот же 29 240 160 (те же байты
  по размеру, Last-Modified совпал с push, хэш PCK изменился).

### Лобби, профиль (№18, №19)
- Шрифты: ник 22, «Герой · Уровень» **18** (дес. 17), «До уровня» **15**.
  Карточка осталась `h 78` — контент 79 при внутренних 95.9 (запас 16.9).
- Аватар: рамка **48×64** моб. / 66×88 дес., `KEEP_ASPECT_COVERED`,
  мата 0 px, скругление через `shaders/card_portrait.gdshader` на TextureRect.
  `ProfileCardProbe` **0 fail** на 844×390 / 1168×540 / 1170×540 / 1440×734 / 1920×920,
  `AVATAR` frame == inner == avatar.

### Настройки (№1)
- Строка «Показывать FPS» больше не создаётся (`settings_panel.gd`, `_build_panel`).
  `fps_toggle`, `_on_fps_toggled`, `DeviceProfile.show_fps` и счётчик — живы.
  `NonCombatUiProbe` 0 fail (1440×734 и 844×390 mobile), «дыры» нет.

### Осталось
1. Экран поиска матча: логотип больше; «ТЬМА» контраст; «Прогрев боя» скрыть;
   карточки сузить; убрать дубли «поиск матча» / «бой начнётся».
2. FPS боя и обучения на реальном телефоне не замерен (`?perf=1`).
3. Решить: удалять ли невидимые стелс-зоны.
4. `↻` и эмодзи в никах; выравнивание персонажей в витрине (баг 11) — отложено.

## 01.12 (утро): магазин улучшений, экран поиска, баланс по центру — ЗАДЕПЛОЕНО

Исходники `mobile-ui` — **`d4459a1`**; деплой `main` — **`af8cc73`**; PCK **29 237 072**.

### Магазин улучшений в бою (`hud.gd`, №20, №21)
- Высота карточки больше не фиксированная: `_fit_shop_cards()` меряет реальную
  стопку «заголовок + описание + цена» и ставит одинаковый `custom_minimum_size.y`
  всем 9 карточкам; пересчёт на `ShopGrid.resized`. `line_spacing = -11`,
  `separation = -11` — бокс строки Philosopher 32 px при кегле 18, а рисуется 21.
- Сетка заполняет ширину (карточка 273 px вместо 250, текстовая колонка 197),
  центрирование в `CenterContainer` убрано. Цены больше не вылезают:
  max end.y 502 при пороге 531 (было 4 карточки из 9 за кромкой).
- Заголовок: на мобиле панель стартует под плитками СЧЁТ/ПАУЗА (top 66),
  шапка меряется от реальной высоты; пересечение заголовка с кнопками **0**
  (было 765 px² под ПАУЗОЙ). Панель 860×468 на 1168×540.
- Баланс/цены/эффекты не тронуты. Проба: 0 FAIL на 1168×540, 844×390, 960×540, 1440×734.

### Экран поиска матча (`loading_screen.gd`, №11–15)
- **Логотип +50 %**: 1168×540 — 219.5×123.5 (было 146×82), 1440 — 360×203.
  Предел — полоса над колонками; пересечений с героями/заголовком/панелями нет.
- **«СВЕТ»/«ТЬМА»**: Philosopher-Bold 16–17, цвет светлее, контраст
  **10.7:1 / 10.9:1** (было 7.7 тонким).
- **«Прогрев боя»** скрыт (`warmup_panel.visible = false`), прогрев работает (20.6 с).
- **Карточки игроков сужены**: 280×55 на 1168 (было 402), по центру колонки,
  «VS» ровно по центру экрана.
- **Дубли убраны**: нижняя строка «Поиск игроков…» и счётчик «Игроки найдены: N/6»;
  снизу один живой статус (отсчёт/«Матч найден!»/ошибка).
- `LOADING_UI_FAILURES=0` (1168×540, 1440×734), `TutorialLoadingProbe` 0,
  `LoadingWarmupSearchProbe` 0. Кадры `ui_shots/search_*.png`.

### Инвентарь: баланс по центру (`lobby.gd`)
- `MenuBalanceRow` → `ALIGNMENT_CENTER`, лейбл CENTER + `SHRINK_CENTER`.
- Найден сдвиг 4 px из-за скроллбара профиля (−8 px ширины контента):
  невидимый `MenuBalanceGutter` + `_fit_menu_balance_gutter()` держат центр.
  Отклонение **−0.5 px** на 1168 и −0.4 px на 1440 при 196/5000/12000.
- `InventoryPreviewProbe` 0 fail (гонять с `--fixed-fps 60`: без него ховер-твин
  не успевает за 10 кадров на быстрой машине и проба даёт ложный FAIL).

### Осталось
1. Замер FPS боя и обучения на реальном телефоне (`?perf=1`).
2. `↻` и эмодзи в никах; выравнивание персонажей в витрине (баг 11).
3. Трава: оставлена плоскость пола без зелени (решение владельца).

## ПИКАБУ ИГРЫ: план интеграции (прочитано 01.12.2026, docs SDK)

**Решение владельца:** один PCK для ВК, ОК и Пикабу; один общий сервер;
кроссплей включён; отдельную копию игры не делать.

### Правило деплоя на время модерации (ВАЖНО)
> **Устарело с 03.12:** заморозка прода больше не действует — деплои снова идут
> по обычной процедуре (см. «Состояние проекта — 04.12.2026»). Правило ниже —
> история на период активной модерации.

- Игра на модерации в ВК/ОК — **в прод не деплоить**, пока владелец не скажет
  «деплой». Модератор может зайти в любой момент.
- Стабильный прод: `/game/` (`dd292b4`, PCK 29 238 800 на 01.12).
- Для Пикабу — отдельный канал `/game-dev/` (свой `index.html` + `index.pck`,
  `noindex`), ссылка для теста Студии ведёт туда. Прод не трогаем.
- Дев-сборка не должна писать в боевую статистику (флаг `stage=1` или отдельная БД).

### Хостинг и карточка Студии
- Билд только на своём HTTPS-сервере (у нас RelaxDev). Загрузки на серверы
  Пикабу нет (альтернатива — GamePush).
- Карточка: название ≤50, ссылка на билд, устройства, ориентация (ландшафт),
  возрастной рейтинг, жанр, краткое описание ≤250, иконки 1024×1024 и 1920×1080
  (jpg/png/webp ≤10 МБ), до 5 скриншотов 1280×720, «Об игре»/«Как играть» ≤10 000.
- **Секретный ключ** — вкладка «Секретный ключ»; хранить **только на сервере**,
  в клиент не попадает; восстановить нельзя (только перегенерировать).
- Тестовая ссылка: SDK в режиме разработчика (заглушки рекламы/оплаты),
  доступна без авторизации, можно пересоздать при утечке.

### Подключение SDK
```html
<script async src="https://games.pikabu.ru/sdk/sdk.js" onload="initSDK()"></script>
```
`const sdk = await PkbSDK.init();` — **один раз**; `sdk.gameStarted()` после
первого экрана. SDK работает только внутри страницы Пикабу/тестовой ссылки.
Подключать этот скрипт **только** при площадке Пикабу (иначе лишние глобалы).

### Игрок и авторизация
- `sdk.player.id / name / avatar / isAuthorized` — доступны сразу, id есть и у гостя
  (хранится в браузере). После входа id меняется на аккаунтный — перечитывать.
- Событие `userAuthorized` → обновить игрока в игре.
- `sdk.auth.openAuthDialog()` по кнопке; после закрытия проверить `isAuthorized`.
- Покупки **требуют авторизации**; геймплей — нет (гостевой прогресс обязателен).
- `sdk.player.getSignedData()` → JWT (HS256) на наш сервер, там проверка подписи.

### Внутриигровые покупки (платежи)
1. Товары — в Студии («Внутриигровые товары»), CSV: `id`, `name`,
   `type` (`consumable` / `non_consumable`), `description`, `price` в рублях.
   Каталог не заменяется загрузкой, одинаковые `id` перезаписываются.
2. `sdk.store.getProducts()` → `id, name, price` (**в копейках**), `currencyCode=RUB`,
   `formattedPrice` («50 ₽»). Цену показывать из SDK, не хардкодить.
3. `sdk.store.purchase({productId, developerPayload})` → `{success, purchase}` или
   `{success:false, reason}`. Коды: `USER_CANCELLED`, `USER_UNAUTHORIZED`,
   `UI_BUSY`, `IN_PROGRESS`, `INVALID_PRODUCT_ID`, `NON_CONSUMABLE_ALREADY_OWNED`,
   `UNKNOWN`.
4. `purchase.getSignedData()` → `POST` на наш сервер (`/api/purchases/handle`).
5. **Сервер**: проверить JWT HS256 секретом игры, проверить `purchaseId` на
   повтор (идемпотентность), начислить осколки/товар, ответить `success`.
6. Расходуемые: после успешного начисления — `sdk.store.consumePurchase(purchaseId)`.
   Постоянные — не расходовать.
7. При старте: `sdk.store.getPurchases()` → обработать необработанные (обрыв сети).
8. Payload покупки: `developerPayload, isConsumable, isTestPurchase, playerId,
   productId, purchaseId`. `isTestPurchase` — не начислять в боевой статистике.

### Облачные сохранения (обязательны)
- `sdk.storage.get/set/remove/getAll/replaceAll/clear` — синхронные,
  `await sdk.storage.flush()` для подтверждения.
- Лимит **200 КБ**, не более **100 сохранений / 5 минут**.
- Ошибки: `QUOTA_EXCEEDED`, `RATE_LIMIT`, `REVISION_CONFLICT` (после неё
  сохранения не работают до перезагрузки — показать «перезагрузите игру»),
  `NETWORK_ERROR`. Подписка на `storageSaveError`.
- При авторизации гостевые данные переносятся автоматически; если у аккаунта
  уже есть сейв — игра перезагружается.
- Наш сервер остаётся источником правды; в storage — зеркало JSON (прогресс,
  настройки), чтобы выполнялось требование площадки.

### Реклама и остальное
- Реклама — через SDK Пикабу (страница `/sdk/docs/sdk/ads` ещё не прочитана).
- Автопауза: уход со вкладки, реклама, окно авторизации, форма оплаты.
- Звук выключать в фоне; работать с включённым блокировщиком рекламы.
- Русский интерфейс по умолчанию, корректное масштабирование.

### Архитектура (один PCK)
`PlatformBridge` (autoload): `player_id`, `nickname`, `save_cloud()`, `show_ad()`,
`buy()`, `vibrate()`. Реализации: `bridge_vk.gd`, `bridge_ok.gd`,
`bridge_pikabu.gd`, `bridge_none.gd`; выбор по `DeviceProfile.platform`.
Остальной код не должен знать про площадку. Сервер: поле `platform` у игрока,
id уникален в паре (platform, id), матчмейкинг по комнатам — кроссплей сам собой.

### Порядок работ
1. `PlatformBridge` + `bridge_none` без изменения поведения — 1 день.
2. Оболочка: детектор площадки + скрипт Пикабу + `gameStarted`; канал `/game-dev/` — 0,5 дня.
3. `bridge_vk` (перенос текущего), `bridge_pikabu`: игрок + storage — 1,5 дня.
4. Сервер: приём JWT, проверка HS256, таблица покупок (идемпотентность), `platform` — 1 день.
5. Товары CSV + покупка/выдача/consume + необработанные — 1 день.
6. `bridge_ok`, реклама, автопауза/звук — 1 день.
7. Прогон одного PCK на 4 средах, чек-лист, модерация.

**Не прочитано:** `/sdk/docs/sdk/ads`, `/sdk/docs/sdk/events`, `/sdk/docs/sdk/testing`,
`requirements/ads`. Прочитать перед шагами 6 и 7.

## 01.12 вечер: Пикабу-мост, реклама, боты, пол — что сделано

### Мост платформы и оболочка
- `PlatformBridge` (autoload) + `bridge_none/vk/ok/pikabu`; выбор по `window.PLATFORM`
  (`pikabu`→PIKABU и т.д.), `DeviceProfile` — только fallback.
- Оболочка: `PkbRunner` в `tools/web_export.py`, SDK Пикабу грузится **только** на pikabu.
- Мост покрывает: `gameStarted`, storage, products/purchase/consume, `signedPlayer`,
  `showRewardedAd` (награда только при `result.reward`), fullscreen.

### Сервер
- Ручки `/api/pikabu/session|purchase|player`; проверка JWT HS256 (`PIKABU_SECRET` из env).
- Идемпотентность по `purchaseId`, товары в `pikabu_products`.
- Grace-слот WS 60 с (`THREE_SKIES_WS_GRACE_SECONDS`), канал `/game-dev/` для тестов Студии.

### Студия Пикабу
- Карточка 1034, 9 товаров `shards_100/250/500/750/1000/2500/5000/7500/10000`
  (49/79/149/219/249/590/990/1390/1790 ₽), иконки загружены.
- Тестовая ссылка ведёт на `/game/`.

### Идентичность
- Сырая JWT идёт в `/api/pikabu/session` без JSON-парсинга; успех → серверный `player_id`.
- Ник из `sdk.player.name`; кастомный ник не перетирается.

### Реклама
- `×2` и межбоевая — через мост; rewarded только по `ad_finished(true)`.
- Кулдаун 120 с; пауза/звук через `AppFocus`.

### Бой
- Миграция хоста по кадрам: было 620 мс в кадре, стало ~9 мс/кадр.
- Боты-позвонки `БОТ NNNN`.
- Стан проверяет цель до КД и сбрасывает КД при отказе.
- Боты подбирают монеты у колодца (радиус 14 м); в обучении личные монеты не трогают.

### UI
- Пол арены сплошной (тайл 4 м, тропы убраны, кольцо центра оставлено).
- Шестерёнка справа от «ПРАВИЛ»; настройки без рамок, «Вибрация» обычной строкой.
- Баланс в инвентаре по центру; профиль 22/18/15, аватар 48×64 во всю рамку.
- Плашка «Магазин» по центру и не под карточками.

### Состояние (история 01.12; актуальное — блок «Состояние проекта — 04.12.2026»)
- **Было не задеплоено:** последние правки лежали локально, прод — PCK 29333328.
  Позже всё выкачено; блокеры ниже закрыты 01–03.12 (net-фиксы, watchdog 4 с).
- Открытые блокеры: боты встают после дисконнекта одного игрока (grace); спам
  `attack_denied` (base_shield/cooldown); `Buffer payload full` (WS-буфер);
  блобы-тени и эффекты для жертвы — в работе.

## Политика субагентов и моделей

- **GLM-5.3 больше не использовать** — дорого, сжёг 4 % подписки за вечер.
- Основная модель — DeepSeek Flash (`opencode-go/deepseek-v4.1-flash`).
- Варианты: `#max` — сеть, сервер Go, JWT/авторизация, покупки, миграция хоста;
  `#high` — геймплей, ИИ ботов, физика; `#low` — UI-косметика (отступы, рамки,
  шрифты, тексты).
- Если `#max` недоступен у Flash — дефолт, это нормально; слабый результат на `low`
  перезапускать на `high`.
- Оркестратор: только план, диффы, деплой; код пишут субагенты.

Не забыть: после деплоя прогнать 6 ботов 60 секунд (FirstClash/BattleStart/PerfBattle),
прогрев (WarmupProbe), затем выключить ПК по просьбе владельца.

## 03.12 (ночь): стабилизация перед релизом

> Текст этого блока при записи был повреждён кодировкой (`????`) и не читается.
> По сохранившимся идентификаторам и следующим блокам: identity (класс/ник/id)
> — `IdentityProbe` 224/0; анимация смерти удалённого игрока — `DeathAnimProbe`
> 17/17; экран итогов на 1440×734 — `ResultsProbe` 0 fail; `_save_meta` не
> теряет `char_levels/char_xps`; тестовая комната `?room=owner&open=1`;
> серверные death/afk(10 с)/disconnect и resume; боты — валидные цели,
> `[BOT-STALL]`; античит `/match_reward` остаётся открытым.
> Подробности — в блоках «03.12 финал», «03.12 день» и «03.12 итог дня».

### 03.12 финал: боты, шейдерный фриз, деплой

**Сделано после прошлой записи:**
- Боты-камп побеждён: причина — `_ai_pick_goal` возвращал `Vector3.ZERO` («цель = центр» и «цели нет» одно и то же). Добавлен `_ai_fallback_goal` (монета 14 м → патруль центр↔база врага), re-plan каждые 2 с, `[BOT-STALL]` только при реальном отсутствии цели. Цифры: `goal==0` 139→0, `[BOT-STALL]` 51→0, 133 атаки/мин, валидная цель 63%; сетевой прогон 3 клиента × 180 с — 0 простоев.
- Причина фриза вкладки найдена: синхронная линковка шейдеров в web-Compatibility (ANGLE/D3D11) на первом draw. Первое чужое тело — 10–11 с, первый скилл-VFX — 5.3 с, старт сцены — 6×2.3 с; таймер матча замирает на последнем кадре (отсюда «9:11»). Всего на машине 241 программа / ~90 с линковки.
- Смягчено: прогрев реальных удалённых тел (ник/HP-бар, тени) и первых pooled burst/ring; 10-секундный блок ушёл в экран выбора класса, остаток ~5 с. Добавлены `[HB] SLOW`/`STALL_OUTSIDE_PROCESS`, `[NET] SLOW`, guard от зацикливания очереди ботов (лимит 64 + stack).
- На native 3 клиента × 3 минуты: max кадр 34 мс, фризов нет.
- Задеплоено: PCK **29 379 392**, деплой `a19697a`, исходники `9ca3ce2`.

**Осталось:**
- Фоновый прогрев в лобби/обучении (8–10 мс/кадр, порог 30 FPS, остаток добивает поиск матча) — в работе; цель: 0 блоков >500 мс в первом бою.
- Репликация звука (Оболочка, удары/касты врагов, смерти) — сейчас слышит только симулятор/свои.
- Репликация монет: каждый клиент спавнит свои, ИИ ботов только у хоста → у гостей монеты «лежат».
- Косметика (скин/оружие) не видна другим игрокам.
- Watchdog хоста: боты стоят ~16 с после фоновой заморозки (нужно ≤5).
- `/match_reward` доверяет клиентским цифрам (античит).
- Живой тест 3 профилями (ВК/ОК/Пикабу) + F12 не проводился.

### 03.12 (ночь, финал): загрузка боя, фоновый прогрев, E2E 3v3

**Сделано и задеплоено (PCK 29 431 148, деплой `def641f`, исходники `ae181e3`, протокол 5):**
- Экран «ЗАГРУЗКА БОЯ» показывается всегда после `match_start`: тот же арт, что у обучения, «Игроки готовы N/M» → «Ожидание игроков…». Клиент шлёт `client_ready`; сервер ждёт всех максимум 10 с, затем `match_begin` с общим `start_at_ms` (+500 мс). Не успевший к старту играет ботом и забирает слот (`match_takeover`) при догрузке, без выброса в лобби. Тест-комната стартует так же.
- Фоновый прогрев `WarmScheduler` (autoload): 73 группы / ~207 единиц (чужие тела и скины, HP-бар/ник, боты, VFX ударов/стана/страха/ульты, снаряды, руны, монета, осколок, shell), SubViewport 192×192, бюджет 9 мс и пауза при кадре >33 мс / FPS <30, `calm`-гейт в лобби (панели, магазин, инвентарь), прогресс переживает смену сцен, поиск матча добивает остаток.
- Замер web: 130 с лобби → прогрето 76/207; первый бой — 917 кадров, p95 33.1 мс, max 79.8 мс, **0 кадров >500 мс, 0 >100 мс** в live. В лобби остаются редкие 300–600 мс на синхронный линк шейдера (один линк нельзя разбить между кадрами) — принято осознанно.
- E2E 3v3 (`tools/Battle3v3Probe.tscn`, локальный сервер :8095, один человек): карточка «ЗАГРУЗКА БОЯ» → `ready sent` → `begin bots=5` → live через 1.9 с после Main; в бою 5 ботов, составы 2:3 (человек + бот против 3 ботов), все боты двигались 40–92 м за 25 с, 3 смерти; 0 `SCRIPT ERROR`, 0 `Parse Error`, 0 `Buffer payload full`.
- Обучение: `TutorialStagesProbe`, `TutorialCombatProbe`, `TutorialFinalProbe` → 0 fail; `LoadingUiProbe`, `TutorialLoadingProbe`, `LoadingWarmupSearchProbe` → 0 fail; `go build/test` → ok (тесты loading-фазы: ожидание всех ready, старт по таймауту с ботом, takeover, передача хоста).
- ВАЖНО при выкатке: протокол 5. Новый клиент совместим со старым сервером, старый клиент с новым — нет; сервер и PCK выкатывать вместе (уже так).

**Осталось:**
- Живой тест тремя профилями (ВК/ОК/Пикабу) + F12 — завтра.
- Репликация звука и монет, косметика у других игроков, watchdog хоста ~16 с, античит `/match_reward`.
- Если прогрева не хватит: резать число шейдерных вариантов (shader-opt), а не время прогрева.

### Критерий готово (не расширять)

- Режим стабилизации: фичи заморожены, чиним только P0/P1 — фриз/производительность, боты, осколок, identity (класс/ник/id), загрузка.
- Эталонный прогон: 6 клиентов, 5 минут, 3 разных класса, один выход игрока и один фоновый фриз (`focus hidden`).
- Готово, если: 0 `SCRIPT ERROR`, 0 `Parse Error`, 0 `Buffer payload full`, 0 кадров >500 мс / 0 watchdog-hang; боты двигаются и атакуют; осколок меняется только по смерти/доставке/AFK/дисконнекту; у всех верные класс/ник/id.
- Всё найденное сверх этих пунктов — в бэклог, не чинить в том же релизе.

## 03.12 день: деплой монет/звука/watchdog/HTTP + аудит сервера

**Задеплоено (прод, протокол 5):**
- `7b7c73b` — PCK **29 443 260**: репликация монет (хост-авторитет, `coin_state` только хост→гости), звук ударов/смертей/Оболочки у всех, watchdog хоста **4 с** (было 10) + очистка локальных ботов при демоушене, дедлайны HTTP 5 с и лимит `/stats/event` 120/мин.
- `4c6bc51` — PCK **29 443 660**: фикс `match_resumed` для монет (новый `host_id`, старый хост сбрасывает список; во время resume монеты не начисляются).
- Исходники `mobile-ui` — `cd724af`. Проверки: 3v3 E2E 0 fail (5 ботов, max кадр 403 мс), монеты replicate/migrate/reconnect PASS (`COIN_MIGRATE_RESULT`, dup=0), звук 36/36/36 и смерти 3/3/3, watchdog 4.0 с и ложная пауза 3.5 с без миграции, `go build/vet/test` 0, `/health` ok, Range 206.

**Аудит (read-only): `docs/server-audit/01..03` — 19/6/7 и т.д., P0 нет, кроме оплаты.**
- **P0, не исправлено, нужен «да»:** `/ok/pay` без проверки подписи (любой GET/POST с product_code/uid/transaction_id/amount начисляет шары, `payments.go:245`); `/auth/ok` отдаёт `session_token` по одному `ok_user_id` (`ok_auth.go:60-72`, `OK_STRICT_AUTH` по умолчанию off). Проверено: прод `/ok/pay` отвечает 200 на мусорный товар.
- **P1:** WS fail-open при ошибке БД (`ws.go:1390`); один аккаунт занимает два слота + фантомные комнаты; лимит 60/с не покрывает `shell_state`/`attack`; `/match_reward` верит клиентскому XP (кап 2000); `/progress` первый импорт даёт уровень 14; VK/Pikabu ник без подписи; покупки Пикабу не чистятся при удалении.
- **Фикс P1 в ветке `feat/auto-grip` не входит; HTTP-дедлайны уже в проде.**

**Открыто:** авто-захват оружия (ветка `feat/auto-grip`, проба + скриншоты), внешние GLB в руке без ручной подгонки; ручной тюнер `tools/WeaponTuner.tscn` (не браузерный viewer) — единственный путь, где значения переносятся в `weapon_catalog.gd`.

## 03.12 день: решения по магазину и скинам (после деплоя 4c6bc51)

- **Продаём только скины.** Покупка любого оружия (1–17) скрыта, цены сняты с сервера; короткий лук (id 5) удалён из игры совсем. Купленное оружие у игроков остаётся и надевается. Ветка `feat/remove-short-bow` (`a2f044f`), не задеплоена на момент записи.
- **Цены:** скин 5000, Скелет-Миньон 1500, оружие 1000, щит 500. Весь каталог ≈ 45 000 шаров (450 голосов), бесплатной игрой ~1.9–2.6 года. Купивших старые скины нет (проверено владельцем), менять цены безопасно.
- **7 скинов:** Свет — Варвар, Охотница в капюшоне, Рейнджер; Тьма — Скелеты Воин, Миньон, Разбойник, Маг (ids 3–7, unlock 103–107). Метки на карточках: «Скин Света/Тьмы · Воин/Лучник/Маг».
- **Скины привязаны к классу, не к стороне:** команду выбирает матчмейкинг, поэтому фракционный лок отложен. «Тьма/Свет» — только название и стиль.
- **Ассеты:** KayKit Skeletons + Ranger импортированы в `art/generated/`, оружие в `assets/weapons/kaykit_*`; анимации взяты из базового рига (23 деформирующие кости совпали), IK-треки выброшены. Отчёт `docs/qa-darkskins/REPORT.md`.
- **Прогрев:** скины попадают в `WarmupFlow` через `SkinCatalog.ORDER` автоматически; отдельные меши оружия и щитов надо добавлять в `PROP_SCENES`, иначе первый показ = линковка шейдеров.
- **Боты-витрина:** 1–2 бота за матч в премиум-скине, для этого нужна репликация `skin_id/weapon_id` в `bot_states` (бэклог; сейчас косметика других игроков не реплицируется).
- **ОК-маршруты оставлены открытыми до прохождения модерации** — решение владельца; `/ok/pay` без подписи и `/auth/ok` по `ok_user_id` фиксим сразу после модерации. Известный риск, записан в отчёт.

## 03.12 вечер: скины Тьмы, магазин только со скинами — ЗАДЕПЛОЕНО

- **Деплой `4ea933b`, PCK 35 193 044**, исходники `4236cd8`, протокол 5; `/health` ok, Range 206, `mainPack=index.pck`.
- **Магазин:** продаются только скины. Оружие удалено из каталога целиком (правило «только вшитое в риг»), покупка любого оружия отклоняется, короткий лук (id 5) удалён. Миньон (105) — бесплатный дефолт Тьмы, из продажи убран.
- **7 скинов:** Свет — Варвар, Охотница в капюшоне, Рейнджер; Тьма — Скелеты Воин/Миньон/Разбойник/Маг. Скины привязаны к стороне: за Свет показывается светлый вид, за Тьму — миньон или купленный тёмный скин. В лобби показывается купленный (витрина), в бою — по команде.
- **Карточки:** Meshy-арт (webp, 480×640), лица для аватарок (`ui/skins/face_*.webp`, 256×256), карточки скинов в поиске и итогах; подписи короткие «Скин Воина Тьмы» + цена.
- **Размеры:** все скины и базовые классы — 1.65 м по телу (`hero.gd::fit_body_holder`), у локального, удалённого и ботов.
- **Боты:** приоритет монеты → Оболочка → бой; не осаждают респаун и не бьют неуязвимых (монеты 0→40/мин, урон Оболочке 589→11 595). 1–2 премиум-бота за матч, только своей стороны; `skin_id` релеится в `bot_states`.
- **Оболочка:** при смене хоста больше не возрождается полной — ждёт следующую границу; убитая остаётся убитой.
- **Стабильность:** релизный прогон 6 клиентов × 5 мин — PASS (60 fps, max 18.1 мс, 0 кадров >100 мс, 0 SCRIPT ERROR); фикс падения `enemies_of` на освобождённых ботах (было 1897 ошибок → 0).
- **Осталось:** P0 оплаты (до/после модерации), полный матч до победы (3 осколка) не отыгран, звук/монеты/косметика у других игроков — по прежнему в работе; Telegram-канал из OpenCode не отправляет.

## 03.12 итог дня и TODO по весу PCK

**Итог (всё задеплоено):**
- Магазин: 4 скина × 5000 (Варвар, Охотница в капюшоне, Рейнджер, Скелет-Воин) + 9 оружий из паков × 1000 + 9 щитов × 500. Наши сгенерированные модели оружия не продаются. Иконки 512×512 WebP в `ui/shop/weapons/`.
- Тьма по умолчанию по классам: миньон (воин), скелет-маг, скелет-разбойник — бесплатно; оружие в руках в бою и 3D-превью (fallback, если сцена без gear-узлов).
- Карточки: крупные 3:4, одна подпись «Скин воина тьмы» / «Оружие · Воин Света», кнопка «Купить · цена» со значком осколка; арт в поиске и итогах; лица в аватарках (`ui/skins/face_*.webp`).
- Инвентарь/лобби: HBox-колонки без наездов, ellipsis, пустое «ОРУЖИЕ» скрыто, имя героя в рамке.
- Боты: монеты → Оболочка → бой, без осады респауна (0→40 монет/мин, урон Оболочке 589→11 595); 1–2 премиум-бота по стороне.
- Оболочка не возрождается полной при смене хоста; фикс падения `enemies_of` на освобождённых ботах.
- Модели: все скины и классы 1.65 м (`hero.gd::fit_body_holder`), у локального/удалённого/ботов.
- Деплои дня: `8e7b281` (PCK 36 490 592), затем `d0427bc` (**PCK 45 484 664**), исходники `afe5ee5`.

**TODO по весу PCK — ✅ СДЕЛАНО 04.12:** `1327d08` исключил мёртвые и
дублирующиеся текстуры оружия и веб-ассеты, PCK **45 484 664 → 39 221 908**.
Дальше — только если снова вырастет; заново текстуры не пере-импортировать.
- Понизить/пере-импортировать текстуры моделей скелетов и Рейнджера (`art/generated/skeleton_*`, `art/generated/ranger`, их `rig_Image_*.jpg/png`) — сейчас они тянут пак.
- Понизить текстуры оружия и щитов из паков (`assets/weapons/kaykit_skeletons/`, `assets/weapons/kaykit_adventurers/`) — WebP, разумный размер (512–1024), убрать неиспользуемые.
- Проверить, что в пак не попадают лишние варианты текстур/дубли; цель — вернуть PCK к ~36–40 МБ без потери вида.
- После оптимизации прогнать `WarmupProbe`/`FirstClashProbe` и проверить загрузку на телефоне.

## БАГИ 03.12 вечер (все исправлены 04.12; история причин)

**Статус на 04.12.2026: ✅ все пункты ниже исправлены и задеплоены**
(коммиты `4a44468`, `1cadc99`, `a8900b6`, `c5dc0e0`, `723416f`, `d02e6f4`,
`0c9b6c4`, `ec3dbc5`; прод — PCK 39 221 908, деплой `1a9fe06`). Оставлены как
история причин; повторно не «чинить».

**P0 — зависание ОК в бою (есть стек из консоли):**
- ✅ **ИСПРАВЛЕНО 04.12** (`4a44468`). Было: ОК завис на 2-й минуте и повторно
  на 14-й секунде второго теста, Пикабу в том же матче играл; перед зависанием
  `[CAST] skill=shadow_assassin target=0 denied=none local_cd=8.40`, затем
  `index.js:1 Uncaught RangeError: Maximum call stack size exceeded` (стек WASM).
  Причина — рекурсия haptics/VK Bridge; провайдеры теперь дёргают мотор
  напрямую + re-entrancy guard. Воспроизвести больше не удалось.

**P1 — сеть/возврат в бой:**
- ✅ **ИСПРАВЛЕНО 04.12** (`1cadc99`). Было: вышли из боя и сразу зашли в новый
  тремя аккаунтами — из-за 60-секундного resume попали в старый матч, сервер
  ответил «недоступен», затем у всех «Подключаемся к серверу…» навсегда, а
  загрузка боя висела на «Игроки готовы 0/6». Теперь resume только по явному
  запросу при join, обрабатывается серверная ошибка, есть таймаут join.
  «0/6» и вечный коннект не висят.

**P1 — модели/анимации:**
- ✅ **ИСПРАВЛЕНО 04.12** (`a8900b6`, репликация — `ec3dbc5`): анимация бега
  ботов (двигались, но клип не играл).
- ✅ **ИСПРАВЛЕНО 04.12** (`a8900b6`): арбалет скелета-разбойника привязан боком
  (смотрел в сторону) — исправлен хват/поворот.
- ✅ **ИСПРАВЛЕНО 04.12** (`a8900b6`): Рейнджер в 3D-превью стоял без лука —
  добавлен fallback-меш лука.

**P2 — UI:**
- ✅ **ИСПРАВЛЕНО 04.12** (`a8900b6`): аватарка Тьмы в поиске матча показывала
  не тот/неблизкий вид — тёмные лица в ростере.
- ✅ **ИСПРАВЛЕНО 04.12** (`a8900b6`, `ec3dbc5`): в магазине размер карточек рос
  при многократном «вправо»; было 2 карточки в ряд — теперь 3 с центрированием.
- ✅ **ИСПРАВЛЕНО 04.12** (`d02e6f4`): нельзя было надеть два скина одного
  класса (Варвар и Миньон, Охотница и т.д.) — добавлены два слота скина
  (свет/тьма) и репликация скина/оружия/щита.

**P3 — звук:**
- ✅ **ИСПРАВЛЕНО 04.12** (`723416f`): при сворачивании веб-версии/выходе на
  мобиле пропадал звук. Единый владелец Master-mute + возврат звука по фокусу
  (убрана гонка blur/mute); звук стана воина тоже слышен.

Приоритет для той сессии: сначала P0 (ОК-зависание), затем P1 (resume/вечный
коннект, арбалет, бег ботов), потом P2/P3. — **на 04.12 всё это закрыто; новые
баги собирать отдельным списком.**

## Уведомления в Telegram (для агентов)

- Бот: **@skies_notify_1017_bot** (создан 03.12). Токен и chat_id — в `C:\Users\Professional\.config\opencode\telegram_bot.json` (вне репозитория, в git не класть).
- Отправка одной командой из корня проекта:
  `powershell -ExecutionPolicy Bypass -File tools\notify_telegram.ps1 "Готово, приди посмотри"`
- Скрипт печатает `TELEGRAM_NOTIFY_OK message_id=…` или `TELEGRAM_NOTIFY_ERROR …`. Бот не может писать первым — владелец уже нажал Start.
- Для ручных сообщений из браузера использовать **web.telegram.org/k/** (Web K): Web A в этом профиле не отправляет (поле очищается, сообщение не уходит).
