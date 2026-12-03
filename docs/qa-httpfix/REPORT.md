# P1 HTTP-дедлайны и `/stats/event` — отчёт

Дата: **03.12.2026**.
Ветка: `fix/http-deadlines`, worktree `C:\myGames3D\three-skies-wt-httpfix`.
База: `e7b4402` (`docs: night brief — test-room status is unconfirmed, add handoff state`).
Коммит с правкой: **`dd43d95`** (`fix(server): bound HTTP DB requests and rate-limit /stats/event`).
Тест production-лимита добавлен отдельным коммитом после него.

Закрыты два P1 из `docs/server-audit/02-http-db-load.md`:

1. у HTTP-запросов не было дедлайна — зависшая БД залипала в пуле на 25 соединений;
2. `/stats/event` без auth и rate-limit писал до 50 событий одним запросом.

Прод `three-skies-server.relaxdev.ru` не трогался, деплоя не было. Все прогоны — локально, порт `8098` (`DATABASE_URL=""`).

---

## 1. Что изменено

### 1.1 Общий дедлайн HTTP-запросов (`server/http_deadline.go`, новый файл)

`withRequestDeadlines` оборачивает все маршруты `ServeMux` через
`http.TimeoutHandler`:

| Маршруты | Дедлайн | Ответ при истечении |
|---|---:|---|
| JSON/API: `/profile`, `/session`, `/quests*`, покупки, `/stats/event` и т.д. | **5 с** | `503` + `{"success":false,"error":"request timeout"}` |
| Админ-страницы: `/stats/dashboard`, `/stats/data`, `/stats/player`, `/admin/moderation*` | **30 с** | то же |
| `/ws` | без изменений | своя WS-логика |
| `/game/`, `/game-vk/`, `/game-ok/`, `/game-dev` | без изменений | PCK качается Range-кусками, буферизовать нельзя |

`http.TimeoutHandler` — это `context.WithTimeout` на запрос плюс гарантированный
ответ, даже если хендлер игнорирует отмену. Контекст попадает в
`r.Context()`; все существующие `QueryContext/QueryRowContext/ExecContext`
получают дедлайн без правки 129 мест. При истечении lib/pq отменяет запрос,
соединение возвращается в пул, клиент получает 503, а не ждёт
`WriteTimeout 120 с`.

Порядок middleware в `newRouter`:

```
cors -> legalRoutes -> databaseGate -> rateLimitStats -> rateLimitPOST -> withRequestDeadlines -> mux
```

Лимитеры стоят снаружи дедлайна и отвечают 429 сразу; до хендлера доходят
только запросы с ограниченным контекстом.

### 1.2 `/stats/event`: лимит, размер батча, контекст (`server/main.go`, `server/stats.go`)

- **Rate-limit на IP**: 120 POST/мин на IP (`statsEventRateLimit`), тот же
  `vkRateLimiter`, что у POST-API. При превышении — `429` +
  `Retry-After: 60` + `{"success":false,"error":"rate_limited"}`.
  Один реальный клиент (`scripts/stats.gd`) шлёт батч раз в ~6 с, то есть
  ~10 запросов/мин; 120/мин оставляет запас на несколько сессий за одним NAT.
- **Верхний предел батча**: `maxStatsEventsPerRequest = 50`. Батч больше 50
  теперь отклоняется `400 {"error":"batch_too_large"}` целиком, а не молча
  обрезается: amplification-запрос не доходит до `recordStats`.
- **Контекст с дедлайном**: `recordStats(ctx, event)` использует
  `db.ExecContext` вместо `db.Exec`; на батч — один `context.WithTimeout(4 с)`,
  плюс страховка 5 с на один INSERT для вызовов вне API (page_view на
  статическом `/game/`). При истечении батча цикл прерывается.
- Вызовы `recordStats` обновлены в `ads.go` и `trackGamePage` — передаётся
  `r.Context()`.

### 1.3 Что НЕ менялось

Платежи, identity/сессии, античит, баланс, схема БД, WS-протокол, статика,
конфиги и переменные окружения — без изменений. Новых зависимостей нет.

---

## 2. Было / стало

| Сценарий | Было | Стало |
|---|---|---|
| БД зависла, 25 HTTP-запросов к `/profile` | соединения заняты до TCP-таймаута; клиент ждёт до 120 с и получает обрыв | каждый запрос отменяется через 5 с, lib/pq отпускает соединение, клиент получает 503 |
| `/stats/event`, 100 запросов/с с одного IP | до 50 синхронных `INSERT` на запрос, ~5000 INSERT/с, без auth | 120 запросов/мин на IP, дальше 429; максимум 50 событий на запрос; батч ограничен 4 с |
| Батч 51+ событий | молча обрезался до 50 и возвращал 200 | 400 `batch_too_large`, 0 INSERT |
| `page_view` при зависшей БД на `/game/` | `db.Exec` без контекста | `ExecContext` с потолком 5 с |

---

## 3. Доказательства

Логи: `docs/qa-httpfix/`.

### 3.1 Новые тесты (`new-tests.log`)

```
=== RUN   TestRequestDeadlineCancelsBlockedHandler
--- PASS: TestRequestDeadlineCancelsBlockedHandler (0.08s)
=== RUN   TestRequestDeadlineLeavesWebSocketAndStaticAlone
    --- PASS: ...//ws
    --- PASS: ...//game/index.pck
    --- PASS: ...//game/index.html
    --- PASS: ...//game-ok/index.pck
=== RUN   TestAdminPagesUseLongerDeadline
--- PASS: TestAdminPagesUseLongerDeadline (0.00s)
=== RUN   TestStatsEventRateLimitStopsDatabaseWrites
    stats_ratelimit_test.go:117: 100 requests: accepted=10 limited=90 database inserts=10
--- PASS: TestStatsEventRateLimitStopsDatabaseWrites (0.06s)
=== RUN   TestStatsEventProductionLimitIsEnforced
    stats_ratelimit_test.go:159: 125 requests with the production limiter: accepted=120 limited=5 database inserts=120
--- PASS: TestStatsEventProductionLimitIsEnforced (0.01s)
=== RUN   TestStatsEventBatchSizeIsCapped
    stats_ratelimit_test.go:149: oversized batch: 400, 0 inserts; batch at cap: 200, 50 inserts
--- PASS: TestStatsEventBatchSizeIsCapped (0.00s)
=== RUN   TestRecordStatsUsesContextDeadline
2026/12/03 09:11:09 [stats] insert: context deadline exceeded
--- PASS: TestRecordStatsUsesContextDeadline (0.10s)
PASS
ok  	three-skies-server	0.350s
```

Что именно доказано:

- **Тест (а)**: хендлер блокируется на `<-r.Context().Done()`, получает
  `context.DeadlineExceeded`, а `ServeHTTP` возвращается за ~80 мс (тестовый
  дедлайн) с `503` и JSON-телом. Без middleware тест завис бы.
- **Тест (б)**: 100 POST `/stats/event` подряд с одного IP. При тестовом лимите
  10: 10 × 200, 90 × 429, ровно **10** вызовов `ExecContext` (фейковый
  `database/sql` драйвер считает вызовы). После бурста `/health` — 200.
  БД-вызовы не растут линейно. Отдельный тест с production-лимитом 120/мин:
  125 запросов → 120 × 200, 5 × 429, 120 INSERT. На старом коде тест упал бы:
  все 125 дошли бы до `recordStats` (125 INSERT).
- **Батч**: 51 событие → 400 и 0 INSERT; 50 событий → 200 и 50 INSERT.
- **Дедлайн INSERT**: фейковый драйвер блокируется до `ctx.Done()`; `recordStats`
  с контекстом 50 мс делает 1 `ExecContext` и возвращается, а не висит.
  Это проверяет именно переход с `db.Exec` на `db.ExecContext`.
- `/ws` и `/game/*` не получают API-дедлайн и не буферизуются.

### 3.2 Полный прогон, сборка, vet

```
$ go test -count=1 ./...
ok  	three-skies-server	34.951s
?   	three-skies-server/cmd/netguest	[no test files]
test_exit=0

$ go build ./...
build_exit=0

$ go vet ./...
vet_exit=0
```

До правки тот же `go test -count=1 ./...` тоже был зелёным
(`go-test-baseline.log`), то есть регрессий нет.

### 3.3 Живой процесс на порту 8098 (`smoke-8098.log`)

```
health=200 {"database":"down",...,"status":"degraded"}

130 последовательных POST /stats/event с 127.0.0.1:
stats: ok=120 limited429=10 other=0

health-after=200 {"database":"down",...}
```

Первые 120 запросов — 200, следующие 10 — 429; сервер жив, `/health`
отвечает. Это тот же лимит, что в проде (120/мин).

---

## 4. Чего не проверил (честно)

- **Нет живой PostgreSQL**: `psql`/`docker` на машине отсутствуют. Реальное
  залипание pq-соединения и его освобождение по `context` не воспроизводил;
  проверен код-путь (`ExecContext`/`QueryContext` + отмена контекста) и
  поведение middleware на блокирующемся httptest-хендлере. lib/pq поддерживает
  отмену через cancel request, но интеграционного теста с живой БД нет.
- **`-race` не запускался**: `go test -race` требует cgo, а `CGO_ENABLED=0`
  в этом окружении. Обычные тесты зелёные.
- **Нагрузка 25 соединений / 30 комнат** не воспроизводилась: это требует
  живой БД. Оценка из аудита не перепроверялась.
- Не проверял, как именно прокси RelaxDev заполняет `X-Forwarded-For`; лимитер
  берёт последний адрес (как существующий POST-лимитер). Если прокси не
  добавляет реальный IP клиента, все игроки попадут в один bucket — см. п. 5.
- Деплоя не было; на проде ничего не включено.

---

## 5. Что проверить после деплоя

1. **503 при зависшей БД**: при недоступной БД `GET /profile` должен вернуть
   503 за ~5 с. В логах — `request timeout`/`context deadline exceeded`,
   пул не должен оставаться занятым (мониторинг `pg_stat_activity`).
2. **429 на `/stats/event`**: 130 быстрых POST с одного IP → 10 × 429.
   Убедиться, что в `X-Forwarded-For` последним идёт реальный IP игрока,
   а не адрес прокси; иначе лимит будет общим на всех.
3. **Ложные 429**: если за одним NAT больше ~12 активных сессий, поднять
   `statsEventRateLimit` (константа в `main.go`) — 429 на аналитику не влияет
   на геймплей, клиент игнорирует ответ.
4. **Дашборд**: `/stats/dashboard` и `/stats/data` должны открываться как
   раньше (у них 30 с, а не 5 с).
5. **Нет 400 у клиента**: `scripts/stats.gd` шлёт максимум 8 событий, лимит 50
   его не задевает. 400 `batch_too_large` в логах означал бы нового клиента
   с батчем >50.
6. **WS и PCK**: подключение к матчу и скачивание `index.pck` не изменились —
   эти маршруты исключены из middleware.

---

## 6. Откат

- База до правки: **`e7b4402`**. Полный откат:
  `git reset --hard e7b4402` (в своей ветке). Точечно — `git revert dd43d95`
  снимет саму правку; тестовые коммиты после неё нужно откатить отдельно.
- Правка не меняет схему БД, конфиги и переменные окружения, поэтому откат
  кода не требует миграций.
- Изменённые файлы: `server/main.go`, `server/stats.go`, `server/ads.go`,
  новые `server/http_deadline.go`, `server/http_deadline_test.go`,
  `server/stats_ratelimit_test.go`.
