# RelaxDev deployment

## Project settings

- Repository: `Darones/three-skies-server`
- Branch: `main`
- Build type: **Docker**
- Container port: `8080`

RelaxDev currently builds with the **repository root** as build context and uses
the root `Dockerfile` (paths are `COPY server/...`). Keep it in sync with
`server/Dockerfile`, which is the canonical file for a `server` build context.
Both must copy `web`, `web-vk`, `web-ok` and `web-dev` and set
`WEB_VK_DIR`/`WEB_VK_ORIGIN` (`web-dev` is the `/game-dev/` channel).

Local Docker build check (either context):

```bash
docker build -t three-skies-server .
docker build -t three-skies-server ./server
```

The Go server reads the port from `PORT`, listens on all interfaces
(`0.0.0.0`), and defaults to `8080` when `PORT` is empty.

## Health endpoint

`GET https://three-skies-server.relaxdev.ru/health`

```json
{"success":true,"status":"ok","database":"ok","uptime_seconds":42}
```

The server no longer exits when the database is missing or unreachable. It keeps
running and reports the problem:

```json
{"success":true,"status":"degraded","database":"down","database_error":"..."}
```

While the database is down, `/health` answers `200` and every data endpoint
answers `503` with `{"success":false,"error":"Database unavailable"}`. The server
re-checks the database every 15 seconds and recovers on its own.

## Environment variables

Add in **Project → Variables**:

```text
DATABASE_URL=postgres://USER:PASSWORD@HOST:5432/DB?sslmode=require
```

`PORT=8080` is supplied by RelaxDev automatically; the server also defaults to
8080 when `PORT` is empty.

Do not put the database password into the repository or Dockerfile.

### Test rooms (owner only)

`TEST_ROOM_CODES` is an opt-in allow-list of launch-URL room keys:

```text
TEST_ROOM_CODES=owner
```

Only then does `?room=owner` (and `&open=1`) create a test room; with the
variable unset every `room`/`open` parameter is ignored and matchmaking is the
normal one. The owner sets it in **Project → Variables** when he needs the
feature and removes it afterwards.

## PostgreSQL

1. Open **Project → Databases → PostgreSQL** and create a database.
2. Attach it to the project; RelaxDev adds `DATABASE_URL` automatically.
3. Apply the schema in the database studio or with `psql`:

```bash
psql "$DATABASE_URL" -f schema.sql
```

The server also creates the `players` and `matches` tables at startup, so a
fresh database works without a manual migration. `schema.sql` is kept for
deployments where migrations are applied separately.

## Domain and WebSocket

Attach the domain `three-skies-server.relaxdev.ru` to the service and route it to the
container port `8080`. The same HTTP listener serves REST and the WebSocket
endpoint at `/ws`; RelaxDev's proxy must allow WebSocket upgrades.

## HTML5 client at /game/

The web export is served from the same container, so players do not download
86 MB from GitHub Pages (which is very slow from Russia):

- `server/web/` contains the exported build (`index.html`, `index.js`,
  `index.wasm`, `index.pck`, worklets, fonts, VK bridge).
- The container serves it at `https://three-skies-server.relaxdev.ru/game/`.
- `WEB_DIR` defaults to `/app/web`; the image sets it explicitly.
- `index.html` and `index.pck` are sent with `Cache-Control: no-cache`; other
  assets are cached for a day. The PCK has a fixed name on this host.
- RelaxDev's clone drops blobs above ~20 MB, so `index.wasm` and `index.pck`
  may be missing from the build context. On first start the server downloads
  them in the background from `WEB_ORIGIN` (a comma-separated list of mirrors,
  GitHub raw first, ghproxy second) and caches them in `/app/web`. The first
  request waits for the download; later requests are served locally.
- The edge proxy also drops a **single response** above ~20 MB with
  `ERR_HTTP2_PROTOCOL_ERROR`. `tools/patch_chunk_loader.py` injects a loader
  that fetches the 46 MB PCK in 10 MB `Range` requests and merges it in JS.
  `tools/web_export.py` and `tools/server_web.py` run the patcher on every
  build; do not strip the `PACK_RANGE_CHUNK` block from `index.html`.
- The pre-compressed `.gz` copies cut the wasm transfer from 39 MB to about
  10 MB. The PCK is always served raw: its gzip stream has no
  `Content-Length`, and the proxy mishandles it over HTTP/2.

Client defaults:

- Game page: `https://three-skies-server.relaxdev.ru/game/`
- REST: `https://three-skies-server.relaxdev.ru`
- WebSocket: `wss://three-skies-server.relaxdev.ru/ws`

## Development channel at /game-dev/

A second, non-release channel for Pikabu work lives in `server/web-dev/`
(served at `https://three-skies-server.relaxdev.ru/game-dev/`):

- `WEB_DEV_DIR` defaults to `web-dev` (`/app/web-dev` in the image). If the
  directory is absent the route is not registered at all.
- Only `server/web-dev/index.html` + `index.pck` are served; nothing is borrowed
  from `server/web/`, so a missing file is a plain `404`.
- `X-Robots-Tag: noindex, nofollow` is sent on every `/game-dev/` response,
  including `404` and `401`. It is never sent on `/game/`.
- `DEV_BASIC_AUTH=user:pass` closes the channel behind Basic authentication.
  Unset, the channel is open (fine for a local server). Takes effect on restart.
- MIME, `Cache-Control`, `ETag` and `Range` behave exactly like `/game/`.
- The build context drops files above ~20 MB, and this channel has no mirror
  fetch (`WEB_DEV_ORIGIN` deliberately does not exist): put the PCK on the
  server by hand or build the image locally.
- Release `/game/` is untouched by any of this.

## Auto-deploy

RelaxDev supports GitHub push auto-deploy through its own repository webhook.
Enable **Auto-deploy** in the project after connecting the GitHub repository.
A GitHub Actions deploy workflow is not required.

## When the domain returns 502

1. Check `/health` first. JSON means the container and the port are fine and the
   message points at the database (`database_error`).
2. A 502 from nginx means nothing answers on the routed port. Check the last
   build log in RelaxDev:
   - `DATABASE_URL is required` is no longer fatal, so it will not cause 502;
   - `server listening on :8080` must appear in the runtime log;
   - a build error means the build context is wrong.
3. Confirm Build context = `server`, Dockerfile = `Dockerfile`, port = `8080`.

## Local testing

Override the production endpoints without editing the project:

```powershell
$env:THREE_SKIES_API_BASE_URL = "http://127.0.0.1:8080"
$env:THREE_SKIES_WS_URL = "ws://127.0.0.1:8080/ws"
```

The same values can be changed in `project.godot` under `[network]`.
