# Deployment Guide

Flash Share has two hosted components:

1. **Static Flutter web app** (`build/web`).
2. **Same-origin `/api` proxy** required because `storage.to` does not send CORS
   headers.

Never deploy only `build/web` to a static host: browser requests to
`https://storage.to/api` will be blocked by CORS. Choose one of the supported
deployment options below.

---

## 1. Cloudflare Pages (production)

The repository is ready for Cloudflare Pages with a Pages Function at
`functions/api/[[path]].js` that proxies `/api/*` to
`https://storage.to/api/*` server-side.

### Recommended: Git integration

Connect the GitHub repository to Cloudflare Pages and use:

| Setting | Value |
|---|---|
| Production branch | `master` |
| Root directory | `/` (repository root) |
| Build command | `bash scripts/build.sh` |
| Build output directory | `build/web` |
| Functions directory | `functions/` (auto-detected from the repo root) |

Keep the build command as `bash scripts/build.sh`. Cloudflare Pages build
images do not ship Flutter, so the script installs Flutter stable into
`$HOME/flutter` (override with `FLUTTER_HOME`) when `flutter` is missing, runs
`flutter pub get`, and executes:

```bash
flutter build web --release --no-wasm-dry-run --pwa-strategy=none
```

If the build command is changed to a bare `flutter build web`, Cloudflare fails
with:

```text
error: flutter is not on PATH. Install Flutter first
```

### Manual deployment with Wrangler

Run from the repository root so `functions/` is included:

```bash
bash scripts/build.sh
npx wrangler pages deploy build/web --project-name flashshare-2sm
```

Do not upload `build/web` through a direct-upload/static-only flow: that skips
the `functions/` directory and the site will fail with CORS errors.

### Verify a deployment

```bash
# 1. Confirm the new bundle is live
curl -sS https://flashshare-2sm.pages.dev/ | grep -q flashShareWeb \
  && echo "new build ok"

# 2. Confirm the Pages Function proxy returns API JSON (not HTML)
curl -sS https://flashshare-2sm.pages.dev/api/bandwidth/status \
  -H 'X-Visitor-Token: verify'
# expected: {"success":true,...}
```

After deploying, hard-refresh the browser or clear site data if an old cached
bundle still shows the previous CORS error.

### Function behaviour and security

`functions/api/[[path]].js`:

- forwards only `/api` and `/api/*` to the fixed upstream
  `https://storage.to/api`;
- forwards only `content-type`, `authorization`, `x-visitor-token` and
  `accept`;
- sets a proxy `user-agent` so Cloudflare bot protection doesn’t return a
  challenge page;
- limits proxied request bodies to 16 MiB;
- strips upstream `set-cookie` and hop-by-hop headers;
- returns `Cache-Control: no-store`.

The build uses a custom `web/flutter_bootstrap.js` that calls
`_flutter.loader.load()` without Flutter's deprecated service-worker settings.
Flash Share's own root service worker (`web/share_target_sw.js`) handles the
PWA share target; letting Flutter register its auto-generated worker at the same
scope causes a reload loop. Custom builds must therefore keep
`--pwa-strategy=none` (or the custom bootstrap) and not deploy
`flutter_service_worker.js`.

`functions/share-target.js` mirrors the Node server's PWA share-target
fallback: a `POST /share-target` that reaches the network before the service
worker is active is redirected (`303`) back to the app instead of hitting
Cloudflare's static-asset `405`. `web/_headers` (copied into `build/web` by
`flutter build web`) applies the same security response headers as the Node
server and disables caching for the shell files.

---

## 2. Docker (self-contained web + proxy)

```bash
docker build -t flashshare .
docker run --rm -p 8080:8080 flashshare
```

Open <http://localhost:8080>.

Environment variables supported by `server/server.mjs`:

| Variable | Default | Description |
|---|---|---|
| `PORT` | `8080` in Docker, `8787` otherwise | HTTP listen port |
| `WEB_ROOT` | `/app/build/web` in Docker | Static directory |
| `UPSTREAM_API` | `https://storage.to/api` | Upstream API base URL |
| `MAX_API_BODY` | `16777216` (16 MiB) | Maximum proxy request body |

---

## 3. Self-hosted Node server / reverse proxy

```bash
bash scripts/build.sh
PORT=8787 node server/server.mjs
```

`server/server.mjs` serves `build/web` and proxies `/api/*`. Put HTTPS in front
of it (Caddy, Nginx, Traefik, Cloudflare, etc.).

Example Nginx setup where Node listens on `127.0.0.1:8787`:

```nginx
server {
    listen 443 ssl http2;
    server_name share.example.com;

    # ... TLS configuration ...

    location / {
        proxy_pass http://127.0.0.1:8787;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
```

The web app defaults to relative `/api`, so root-domain hosting needs no extra
define flags.

---

## 4. Subpath and custom API URL

Mounted under a subpath such as `https://example.com/flashshare/`:

```bash
bash scripts/build.sh \
  --base-href /flashshare/ \
  --dart-define=API_BASE_URL=/flashshare/api
```

Your reverse proxy must expose `/flashshare/api/*` to the API proxy.

Custom API origin (for example a dedicated proxy host):

```bash
flutter build web --release --pwa-strategy=none \
  --dart-define=API_BASE_URL=https://api.example.com/api
```

The proxy must allow the web origin and forward
`Content-Type`, `Authorization` and `X-Visitor-Token`.

---

## 5. Android release signing

Create `android/key.properties` (git-ignored):

```properties
storeFile=../upload-keystore.jks
storePassword=...
keyAlias=upload
keyPassword=...
```

Then build:

```bash
flutter build apk --release --split-per-abi
```

Without `android/key.properties`, local and CI builds fall back to the debug
key so the build still works — do not distribute debug-signed APKs.

---

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `blocked by CORS policy` to `https://storage.to/api/...` | Old bundle or static-only deployment | Redeploy latest `master`; web must call `/api`; include `functions/` or `server/server.mjs`. |
| `flutter is not on PATH` on Cloudflare | Build command bypassed `scripts/build.sh` | Use `bash scripts/build.sh`; optionally set `FLUTTER_HOME`. |
| `No functions dir at /functions found` | Pages build ran on a commit before `functions/` existed or wrong root | Ensure Pages root is repo root and redeploy latest `master`. |
| `/api/...` returns HTML | Functions not deployed; static fallback served `index.html` | Use Git integration/Wrangler or the Node/Docker server; verify with `curl -i`. |
| `403` / challenge HTML from `/api` | Upstream bot protection | Use current proxy implementation (sets `User-Agent: flashshare-web-proxy/1.0`). |
| Old UI after deploy | Browser cached old bundle | Hard refresh, clear site data, or test in a private window. |
| Share target does nothing | Non-secure context (HTTP non-localhost) | Serve over HTTPS or localhost. |
