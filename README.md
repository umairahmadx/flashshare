<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/logo_dark.png">
    <img src="assets/logo_light.png" alt="Flash Share logo" width="112">
  </picture>
</p>

<h1 align="center">Flash Share</h1>

<p align="center">
  No-login temporary file sharing for Android and the web.<br>
  Pick files, get a link and a QR code, then set a password, expiry or download limit.
</p>

<p align="center">
  <a href="https://github.com/umairahmadx/flashshare/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/umairahmadx/flashshare/actions/workflows/ci.yml/badge.svg?branch=master"></a>
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-black.svg"></a>
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-3.50%2B-02569B?logo=flutter&logoColor=white">
  <img alt="Platforms" src="https://img.shields.io/badge/platforms-Android%20%7C%20Web-black">
  <img alt="Version" src="https://img.shields.io/badge/version-1.3.0-black">
</p>

---

## Overview

Flash Share is a cross-platform Flutter client for anonymous, temporary file
sharing backed by the [storage.to](https://storage.to) API. There are no
accounts, sign-ups, cookies, or tracking. Files are uploaded straight to
storage.to, and Flash Share keeps only the return link and ownership token
locally so you can copy, share, QR-scan, edit options, or delete the share
later.

- **Platforms:** Android and Web (PWA). iOS and desktop are not wired up.
- **Backend:** [storage.to](https://storage.to) REST API.
- **Web architecture:** Flutter web build + a tiny zero-dependency Node.js
  reverse proxy (required because storage.to does not send CORS headers).
- **License:** MIT.

## Features

| | |
|---|---|
| **Pick & upload** | Single or multiple files via `file_picker`, with real upload progress and cancel. |
| **Upload modes** | Multiple files can be uploaded **separately**, zipped into one `.zip`, or grouped into a server-side **collection**. |
| **Per-share options** | Optional password, expiry (1–7 days), and download limit, editable after upload from History. |
| **Local history** | Every share is stored locally with its owner token; search, filter by type, sort, show/hide expired, and see honest stats. |
| **Links & QR** | One-tap copy, native share sheet (with clipboard fallback), and a scannable QR dialog. |
| **Secure-by-default client** | Owner/visitor credentials are redacted from logs, path IDs are encoded, header injection is rejected, Android backup and cleartext traffic are disabled. |
| **In-app diagnostics** | Persistent, capped event log with levels, stack traces, filters, copy and clear — reachable from every tab. |
| **Share-into-app** | Android share sheet (`SEND` / `SEND_MULTIPLE`) and Web Share Target (PWA service worker forwarding real file bytes via Cache API). |
| **Background uploads** | Android foreground service keeps uploads alive when minimized (best-effort). |
| **Theming** | Material 3 monochrome identity, system/light/dark modes, single colour source of truth. |
| **Crash resilience** | Global error handling records framework/async errors, shows a friendly fallback screen on startup failure, and never silently dies. |

## Why the web build needs the proxy

`storage.to`'s API (`https://storage.to/api`) does **not** send
`Access-Control-Allow-Origin` headers. Browsers block cross-origin requests
before they are sent, so a purely static Flutter web build cannot call the API.

Flash Share solves this with a small same-origin reverse proxy:

```text
Browser (Flutter web) ──► /api/* ──► Node proxy ──► https://storage.to/api
Browser (Flutter web) ──► presigned R2 URL (direct PUT, R2 allows CORS)
```

The app defaults to `/api` on web and `https://storage.to/api` on Android. You
can override it at build time with `--dart-define=API_BASE_URL=...`.

The proxy in `server/server.mjs`:

- has **zero npm dependencies** (Node 18+ built-ins only) and also serves `build/web`;
- forwards only to the fixed upstream API (never an open proxy);
- allowlists request headers (`Content-Type`, `Authorization`, `X-Visitor-Token`)
  and strips upstream `Set-Cookie`/hop-by-hop headers;
- caps proxied request bodies (16 MiB by default);
- adds basic security headers and CORS headers for local Flutter dev.

## Quick start

### Prerequisites

- [Flutter](https://docs.flutter.dev/get-started/install) stable (Dart SDK `^3.10.7`).
- For Android: Android SDK + device/emulator.
- For Web: Node.js 18+ (for the bundled proxy) and any modern browser.
- Optional: Docker (for the web+proxy image).

### Run on Android

```bash
flutter pub get
flutter run
```

### Run the web version

**Option A — build and serve through the bundled proxy (recommended):**

```bash
./scripts/build.sh       # builds build/web (pass --base-href for subpaths)
node server/server.mjs   # serves build/web + proxies /api on http://localhost:8787
```

Open <http://localhost:8787>.

**Option B — Docker:**

```bash
docker build -t flashshare .
docker run --rm -p 8080:8080 flashshare
```

Open <http://localhost:8080>.

**Option C — Flutter dev server with the proxy running:**

```bash
# Terminal 1: start the API proxy (static serving is fine to ignore in dev)
node server/server.mjs

# Terminal 2:
flutter run -d chrome --dart-define=API_BASE_URL=http://localhost:8787/api
```

> **Deploying the web build:** deploy the Docker image (or run `server/server.mjs`
> behind any HTTPS reverse proxy) rather than uploading `build/web` to a static
> host alone — static hosting cannot proxy `/api`. For a subpath such as
> `/flashshare/`, build with `./scripts/build.sh --base-href /flashshare/` and set
> `--dart-define=API_BASE_URL=/flashshare/api` if your proxy is also under that
> prefix.

### Cloudflare Pages

The repository includes a Pages Function at `functions/api/[[path]].js` that
proxies `/api/*` to `https://storage.to/api/*` server-side, so the browser only
ever talks to your own origin.

- **Build command:** `./scripts/build.sh` (or `flutter build web --release --no-wasm-dry-run` if Flutter is already installed)
- **Build output directory:** `build/web`
- **Functions directory:** `functions/` (auto-detected from the repo root)

Or deploy from a machine with Flutter and Wrangler:

```bash
./scripts/build.sh
npx wrangler pages deploy build/web --project-name flashshare-2sm
```

Make sure the deployed bundle is from the latest commit: older builds called
`https://storage.to/api` directly and fail with a CORS error in the browser.
Never deploy `build/web` to a static host without the proxy/Function.

### Build Android release APKs

```bash
flutter build apk --release --split-per-abi
```

To sign a production release, create `android/key.properties` (git-ignored):

```properties
storeFile=../upload-keystore.jks
storePassword=...
keyAlias=upload
keyPassword=...
```

Without that file the build falls back to the debug key for local/CI builds —
do not distribute debug-signed APKs.

## Web Share Target (PWA)

`web/manifest.json` registers a `POST /share-target` share target.
`web/share_target_sw.js` receives the multipart upload, stores the **actual file
bytes** in the Cache API, notifies any open tab over `BroadcastChannel`, and
redirects to the app. On cold start, the app drains the same Cache API queue in
`web/index.html` (`window.flashShareWeb`). Sharing from another installed PWA or
the OS share sheet therefore works end-to-end (requires HTTPS or localhost).

## Security & privacy

- **No accounts, no analytics, no third-party requests** other than
  `storage.to` and its presigned Cloudflare R2 upload URLs.
- **Transport:** HTTPS only on the API and R2; Android explicitly disables
  cleartext traffic (`android:usesCleartextTraffic="false"`).
- **Tokens:** the anonymous visitor token uses `Random.secure()` (192-bit).
  Owner tokens are returned per upload and sent only in the
  `Authorization: Owner <token>` header for owner-only operations.
- **No secrets in logs:** the Dio interceptor never logs headers, strips query
  strings from presigned URLs, and redacts credential-like body keys
  (`token`, `password`, `secret`, `key`, `authorization`, `cookie`).
- **Passwords:** sent once to the owner-only password endpoint over HTTPS; only
  the boolean `locked` flag is persisted locally. The password itself is never
  stored by the app.
- **Input hardening:** IDs are path-segment encoded, `kind` is validated, and
  header values reject CR/LF injection. Corrupted preferences and malformed
  server payloads fail gracefully.
- **Android:** `allowBackup="false"` and `fullBackupContent="false"` prevent
  cloud backup extraction of local history/owner tokens.
- **Proxy:** fixed upstream, header allowlist, body-size limit, no cookie
  forwarding, and defensive static-file path resolution.
- **Local storage caveat:** history (including owner tokens) lives in
  `SharedPreferences` — browser `localStorage` on web. It is not encrypted at
  rest; anyone with access to the browser profile/device can read it. Clearing
  site data loses the ability to delete those shares from this device.

Found a vulnerability? Please follow [SECURITY.md](SECURITY.md) instead of
opening a public issue with exploit details.

## Architecture

```text
UI (pick / share-in)
  │
  ▼
UploadEngine.enqueue(files, mode, options)
  │
  ├─ zip        → build .zip in memory → upload as one file
  ├─ collection → POST /collection → upload each file with collection_id
  └─ separate   → upload each file individually
  │
  ▼  for each unit:
  StorageClient.uploadInit(...)          POST /upload/init
  │
  ├─ single    → PUT bytes/stream to presigned URL         (progress)
  └─ multipart → PUT bounded chunks to presigned part URLs (progress)
                 → POST /upload/complete-multipart
  │
  ▼
  StorageClient.uploadConfirm(...)       POST /upload/confirm
  │  → FileRecord { id, url, owner_token, ... }
  ├─ apply ShareOptions (owner-only endpoints)
  └─ cache thumbnail locally (native)
  │
  ▼
  HistoryStore.add(entry)                SharedPreferences / localStorage
  │
  ▼
  UI renders active uploads + history (copy, share, QR, options, delete)
```

On web, every `/api/*` request from `StorageClient` goes through the same-origin
Node proxy; file bytes still upload directly to presigned R2 URLs.

### Key design decisions

- **Ownership without accounts:** each upload carries its own owner token.
- **Platform-neutral files:** `AppFile` / `BytesFile` and conditional imports
  keep `dart:io` out of the web bundle.
- **Web-safe plugins:** background service code and web share handling are
  isolated behind conditional imports; web never touches Android-only plugins.
- **Testable core:** filters, expiry, contracts, upload state machine, log store
  and share handling are covered by `flutter test`.

## Project structure

```text
lib/
  main.dart                     Entry point, error handling, DI wiring
  models.dart                   API models, history entry, config types
  api/
    api_config.dart             API base URL per platform / --dart-define
    storage_client.dart         HttpStorageClient + validation
    logging_interceptor.dart    Redacting request/response logger
  files/
    app_file.dart               AppFile abstraction + BytesFile
    native_file_io.dart         dart:io-backed AppFile (native)
    native_file_stub.dart       Web stub
  share/
    share_handler.dart          Android share intent + web share bridge
    web_share_bridge*.dart      Cache API / BroadcastChannel bridge (conditional)
  storage/
    history_store.dart          Visitor token + local history
  upload/
    upload_engine.dart          Upload orchestration, progress, cancel
    background_service*.dart    Android foreground service (conditional)
  logs/log_store.dart           Persistent in-app event log
  ui/                           Theme, screens, dialogs, widgets, clipboard/toast
server/
  server.mjs                    Zero-dependency static server + /api proxy
functions/
  api/[[path]].js               Cloudflare Pages Function /api proxy
web/                            PWA shell, manifest, icons, share-target SW
android/                        Android app, manifest, Gradle config
scripts/build.sh                Reproducible web build helper
test/                           Unit + widget tests (77 tests)
docs/superpowers/               Historical design specs & plans
.github/workflows/              CI and Android release workflows
```

## Dependencies

| Package | Purpose |
|---|---|
| `dio` | HTTP client, upload progress, cancellation. |
| `file_picker` | Pick single/multiple files. |
| `archive` | Build `.zip` archives. |
| `shared_preferences` | Visitor token, settings, history, logs. |
| `receive_sharing_intent` | Android share sheet intake. |
| `flutter_background_service` | Android foreground upload service. |
| `permission_handler` | Android notification permission for the service. |
| `qr_flutter` | QR codes for share links. |
| `share_plus` | OS share sheet / clipboard fallback. |
| `cached_network_image` | Cached thumbnails in history. |
| `fc_native_video_thumbnail` | Native video frame thumbnails. |
| `pdfx` | Native PDF page thumbnails. |
| `flutter_cache_manager` | Local thumbnail cache. |
| `path_provider` | Temp/thumbnail directories (native). |
| `web` | Browser interop types. |
| `cupertino_icons` | Cupertino icon font. |

## Testing

```bash
flutter test
flutter analyze --no-fatal-infos
```

The suite (77 tests) covers API contracts and error shapes, path/header
hardening, upload modes and multipart cleanup, share handling, history
persistence, filtering/sorting/expiry rules, logging, widget navigation, and a
static check that colour literals stay in `lib/ui/theme.dart`.

CI (`.github/workflows/ci.yml`) runs analysis, tests, a web release build with a
proxy smoke test, and Android split-APK compilation. Tag releases
(`v*.*.*`) publish APKs via `.github/workflows/android-apk.yml`.

## Known limitations

- **Web needs the bundled proxy** (or your own same-origin `/api` reverse proxy)
  because storage.to does not provide CORS headers.
- **Web Share Target** requires a secure context (HTTPS or localhost) and a
  service-worker-capable browser.
- **No `429` auto-retry/backoff** — rate limits surface as a retryable error.
- **Zip is built in memory**, as are picked web files; very large batches are
  bounded by browser/device RAM.
- **Sequential uploads** with no concurrency limit.
- **Local tokens are not OS-keychain encrypted** (web has no equivalent);
  treat the browser profile/device as trusted.
- **Android release falls back to debug signing** if no `android/key.properties`
  is provided.

## Contributing

Contributions are welcome! Please read [CONTRIBUTING.md](CONTRIBUTING.md) and
[CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md). For security reports, use
[SECURITY.md](SECURITY.md).

## License

Licensed under the [MIT License](LICENSE). Flash Share is an independent client
for the storage.to API and is not affiliated with storage.to.
