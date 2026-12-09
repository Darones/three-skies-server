# Fallback build for platforms whose Build Context is the repository root.
# The canonical file is server/Dockerfile (Build Context: server).
# Keep both in sync.
FROM golang:1.22-alpine AS build
WORKDIR /src
COPY server/go.mod server/go.sum ./
RUN go mod download
COPY server/*.go ./
# go:embed stats_dashboard.html: the file must be in the build stage, not only
# in the repository. Without it the Docker build fails with
# "pattern stats_dashboard.html: no matching files found".
COPY server/*.html ./
RUN CGO_ENABLED=0 GOOS=linux go build -trimpath -ldflags="-s -w" -o /out/server .

FROM alpine:3.21
RUN apk --no-cache add ca-certificates && addgroup -S app && adduser -S app -G app
WORKDIR /app
COPY --from=build /out/server /app/server
COPY server/schema.sql /app/schema.sql
COPY server/web /app/web
COPY server/web-vk /app/web-vk
COPY server/web-ok /app/web-ok
COPY server/web-dev /app/web-dev
RUN ls -la /app/web-dev | head -30
RUN cd /app/web && for f in index.wasm index.js index.html; do \
        [ -f "$f" ] && gzip -9 -c "$f" > "$f.gz"; \
    done; true
ENV WEB_ORIGIN=https://raw.githubusercontent.com/Darones/three-skies-server/main/server/web,https://ghproxy.net/https://raw.githubusercontent.com/Darones/three-skies-server/main/server/web
ENV WEB_VK_ORIGIN=https://raw.githubusercontent.com/Darones/three-skies-server/main/server/web-vk,https://ghproxy.net/https://raw.githubusercontent.com/Darones/three-skies-server/main/server/web-vk
ENV WEB_OK_ORIGIN=https://raw.githubusercontent.com/Darones/three-skies-server/main/server/web-ok,https://ghproxy.net/https://raw.githubusercontent.com/Darones/three-skies-server/main/server/web-ok
ENV PORT=8080
ENV WEB_DIR=/app/web
ENV WEB_VK_DIR=/app/web-vk
ENV WEB_OK_DIR=/app/web-ok
ENV WEB_DEV_DIR=/app/web-dev
ENV TEST_ROOM_CODES=owner
RUN chown -R app:app /app/web /app/web-vk /app/web-ok /app/web-dev
USER app
EXPOSE 8080
ENTRYPOINT ["/app/server"]
