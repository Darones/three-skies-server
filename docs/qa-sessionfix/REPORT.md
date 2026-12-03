# Session hardening: fail-closed auth, one account per slot, shell/attack budget

Ветка: `feat/session-hardening` (worktree `C:\myGames3D\three-skies-wt-sessionfix`).
База: `6a252d3` (HEAD `mobile-ui`). Прод не трогался, деплоя не было.
Основание: `docs/server-audit/01-static-ws.md`, находки 15, 16, 20, 29.

## Что изменилось

### 1. `sessionAllowed` — fail-closed вместо fail-open

`server/ws.go`:

- сигнатура `sessionAllowed(playerID, token) (bool, error)`; ошибка БД возвращается
  вызывающему и больше не превращается в «пустить»;
- при `err != nil` join отклоняется (`error: invalid_session`), в лог пишется
  `[WS] join rejected player=N: session check failed: <err>`;
- узкое исключение — штатный resume: если у аккаунта уже есть слот в grace-окне
  живого матча и клиент прислал `resume`, вход разрешается только при совпадении
  SHA-256 присланного токена с токеном, которым этот слот входил (хэш хранится в
  памяти вместе со слотом, сам токен не пишется). Проверка —
  `resumeSlotMatchesToken`;
- на этом пути `playerMatchAccess`/`playerNovice` пропускаются: иначе два таймаута
  по 2–3 с съедали бы 8-секундный дедлайн resume. Имя/новичок берутся из ghost;
- если слот исчез между проверкой и resume — отказ (`invalid_session`), новый слот
  без проверки БД не выдаётся;
- пустой `DATABASE_URL` (server-only/dev режим) теперь даёт хабу `db=nil`
  (`server/main.go`), как и задумано в `sessionAllowed`. Раньше хаб получал пустой
  DSN-пул, каждая query падала, и после fail-closed локальные пробы перестали
  входить. Прод всегда задаёт `DATABASE_URL`.

### 2. Один аккаунт — один слот

`joinMatchmaking` под `h.mu` ищет `player_id` во всех комнатах (`players`, `late`,
`ghosts` — `playerSlotLocked`). Второй сокет без `resume` получает
`error: already_in_match` (+ `room_id`), слот не занимается, комната не создаётся.
Это же закрывает фантомную комнату из аудита: два слота одного `player_id` больше
не появляются.

`resume` в свой живой матч работает как раньше (ghost). Добавлен перехват
«полуживого» сокета: телефон просыпается и переподключается раньше, чем сервер
заметит смерть старого сокета (read deadline 60 с, клиент сдаётся через 8 с).
Тогда старый сокет паркуется в ghost и новый сразу забирает слот
(`takeoverPlayerSlotLocked`, лог `[WS] takeover ...`). Старый сокет отключается,
его `readPump` больше не может влиять на матч. Иначе быстрый штатный reconnect
отбивался бы новым правилом.

### 3. Лимит на `shell_state` и `attack`

`readPump` получил второй per-connection bucket: `shell_state` + `attack`, 60
пакетов/с, отдельно от `state`/`bot_states` (чтобы флуд одной группы не съедал
бюджет другой). Сверх лимита пакеты не ретранслируются; счётчик сбрасывается и
пишется одной строкой не чаще раза в 5 с:
`[WS] combat flood id=N dropped=M cap=60/s`. Сокет не закрывается. Дедуп
`attack_intent` (60 мс) и обычный бой не менялись.

## Цифры до/после

«До» — тот же сценарий на `6a252d3` в отдельном worktree; «после» — этот коммит.

| Сценарий | До | После |
|---|---|---|
| Ошибка БД в `sessionAllowed`, токен `garbage` | `room_joined` (fail-open, harness аудита) | `error invalid_session`, комнат 0 |
| Второй `join` тем же `player_id` без resume | 1 комната, **2 слота**, команды `[0 1]` | `error already_in_match`, 1 комната, 1 слот, `humanCount=1` |
| Флуд 1000 `shell_state` (хост) | **975** ретранслировано (аудит: 945) | **60** (cap 60/с), лог `dropped=940` |
| Флуд 1000 `attack` (хост) | **1000** ретранслировано | **60** (cap 60/с) |
| `resume` в свой матч | `match_start resumed=true` | без изменений; плюс перехват полуживого сокета |
| `resume` при недоступной БД с верным токеном | fail-open пропускал | `match_start resumed=true` (только свой ghost) |
| `resume` при недоступной БД с чужим токеном | fail-open пропускал | `error invalid_session` |

## Тесты

Новый файл `server/ws_session_hardening_test.go`:

- `TestJoinFailsClosedWhenSessionDatabaseIsDown` — ошибка БД → отказ, комнат 0;
- `TestResumeSurvivesSessionDatabaseOutageOnlyWithTheKeptToken` — во время
  недоступной БД resume с чужим токеном отклонён, с верным — восстановлен;
- `TestSecondJoinForSameAccountIsRejected` — второй сокет без resume:
  `already_in_match`, комната/слоты не выросли;
- `TestResumeSameAccountKeepsOneSlot` — штатный ghost-resume, HP восстановлен,
  один слот;
- `TestResumeTakesOverAbandonedLiveSocket` — старый сокет ещё «жив» на сервере,
  resume перехватывает слот, старый отключён;
- `TestCombatPacketBudget` — 60/с на bucket, легитимные 14 пакетов/с не режутся,
  bucket независим от `state`;
- `TestShellAndAttackFloodIsCappedPerConnection` — 1000 + 1000 по реальным
  сокетам: по 60 ретранслировано, окно снова открывается, гость получает трафик,
  новый клиент подключается.

Команды (финальный код):

```
go build ./...        exit 0
go vet ./...          exit 0
go test -count=1 ./...  ok three-skies-server 37.292s
```

Полный набор — 0 fail (включая старые grace/resume/private-room/load-тесты).
БД в тестах — фейковый `database/sql` драйвер (локального PostgreSQL нет), как и в
аудите; реальные SQL-транзакции эти тесты не проверяют.

### Локальный прогон 3 клиентов

`tools/Afk6Probe.tscn`, `--fixed-fps 60`, 3 клиента (AFK1/2/3, классы 0/1/2),
локальный сервер `:8099`, `DATABASE_URL` не задан, 60 с живого боя.
Логи: `docs/qa-sessionfix/local-run/`.

- бой стартовал, все 3 клиента в одной комнате, 6 бойцов;
- боты двигались (`[AFK] moved ... bot=1`, например `0.37m` / `0.73m` за семпл);
- `AFK6_RESULT ... slow500=0 stall2000=0 hang_ms=0 max_ms=16.7`;
- 0 `SCRIPT ERROR`, 0 `Parse Error`, 0 `Buffer payload full`;
- сервер после прогона отвечает `/health` 200, паник и `combat flood` в логе нет;
- в err-логах есть только предупреждения импорта ассетов и штатное
  `ERROR: 7 resources still in use at exit` при выходе движка (было и раньше).

## Что проверить в игре

1. Два устройства/вкладки на один аккаунт: второй вход не садится в матч и не
   создаёт комнату. Сейчас сервер отвечает `error already_in_match`; клиент этот
   тип ошибки ещё не показывает — нужен клиентский релиз, чтобы вместо ожидания
   поиска был текст. Серверная часть готова.
2. Reconnect: свернуть вкладку/потерять сеть и вернуться в течение 60 с — бой
   продолжается, HP/золото/осколок на месте. Отдельно проверить «молчащий» старый
   сокет (спящий телефон): новый должен перехватить слот, в логе `[WS] takeover`.
3. Обычный бой: визуальные `attack` и фазы `shell_state` идут как раньше, нет
   пропавших атак при нормальном темпе (60/с — с большим запасом).
4. Падение/перегрузка БД: новые join отклоняются, игроки в матче не выкидываются;
   resume в свой слот проходит, если сохранённый токен совпал.

## Деплой

- `server/ws.go` — копировать целиком.
- `server/main.go` — **не копировать целиком** (в deploy-репе свои патчи).
  Перенести только точечный дифф: `hubDB := db; if databaseURL == "" { hubDB = nil }`
  перед `newWebSocketHub` и обновлённый комментарий про fail-closed пул.
- `ws_session_hardening_test.go` и `docs/qa-sessionfix/` на прод не нужны.
- Порядок: сначала сервер, клиент можно не пересобирать (код клиента не менялся).

## Откат

- Правки кода и тестов: коммит `efda960` (родитель — `6a252d3`).
- Полный откат ветки: `git reset --hard 6a252d3`.
- Если ветка уже влита: `git revert efda960` (или revert мержа), сервер
  вернётся к fail-open и без лимита `shell/attack`.
