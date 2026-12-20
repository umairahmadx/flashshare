<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/logo_dark.png">
    <img src="assets/logo_light.png" alt="Flash Share logo" width="112">
  </picture>
</p>

<h1 align="center">Flash Share</h1>

<p align="center">
  No-login temporary file sharing for Android, iOS, the web and desktop.<br>
  Pick files, get a link and a QR code, then set a password, expiry or download limit.
</p>

<p align="center">
  <a href="https://github.com/umairahmadx/flashshare/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/umairahmadx/flashshare/actions/workflows/ci.yml/badge.svg?branch=main"></a>
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-black.svg"></a>
  <a href="SECURITY.md"><img alt="Security policy" src="https://img.shields.io/badge/security-policy-black.svg"></a>
  <a href="CODE_OF_CONDUCT.md"><img alt="Contributor Covenant" src="https://img.shields.io/badge/contributor%20covenant-2.1-black.svg"></a>
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-3.50%2B-02569B?logo=flutter&logoColor=white">
  <img alt="Platforms" src="https://img.shields.io/badge/platforms-Android%20%7C%20iOS%20%7C%20Web%20%7C%20Windows%20%7C%20macOS%20%7C%20Linux-black">
  <img alt="PRs welcome" src="https://img.shields.io/badge/PRs-welcome-black.svg">
</p>

<p align="center">
  <a href="https://flashshare-2sm.pages.dev"><strong>Live web app →</strong></a>
</p>

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Architecture](#architecture)
- [Requirements](#requirements)
- [Getting Started](#getting-started)
- [Deployment](#deployment)
  - [Cloudflare Pages (important)](#cloudflare-pages-important)
  - [Docker](#docker)
  - [Self-hosted Node proxy / reverse proxy](#self-hosted-node-proxy--reverse-proxy)
  - [Subpath / custom API URL](#subpath--custom-api-url)
- [Configuration](#configuration)
- [Native OS Integrations](#native-os-integrations)
  - [Android and iOS share sheet](#android-and-ios-share-sheet)
  - [Windows Explorer](#windows-explorer)
  - [Linux file managers](#linux-file-managers)
  - [macOS Finder](#macos-finder)
  - [Command line](#command-line)
- [Web Share Target (PWA)](#web-share-target-pwa)
- [Security & Privacy](#security--privacy)
- [Testing & CI](#testing--ci)
- [Troubleshooting](#troubleshooting)
- [Project Structure](#project-structure)
- [Dependencies](#dependencies)
- [Roadmap](#roadmap)
- [Documentation](#documentation)
- [Contributing](#contributing)
- [Support](#support)
- [License](#license)

---

## Overview

Flash Share is a cross-platform Flutter client for anonymous, temporary file
sharing backed by the [storage.to](https://storage.to) API. There are no
accounts, sign-ups, cookies, analytics or tracking. Files upload directly to
storage.to through presigned Cloudflare R2 URLs, and Flash Share stores only the
return link and ownership token locally so you can copy, share, QR-scan, edit
options, or delete the share later.

- **Platforms:** Android, iOS, Web (PWA), Windows, macOS and Linux.
- **OS integrations:** share-into-app on Android and iOS, and an **Upload to
  Flash Share** right-click action on Windows, Linux and macOS.
- **Backend:** [storage.to](https://storage.to) REST API.
- **Web architecture:** Flutter web build + a same-origin `/api` reverse proxy
  (bundled Node.js server or Cloudflare Pages Function).
- **License:** [MIT](LICENSE).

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
| **Share-into-app** | Android and iOS share sheet (`receive_sharing_intent`; iOS via the bundled Share Extension), and Web Share Target (PWA service worker forwarding real file bytes via Cache API). Shared files upload automatically and the links are copied to the clipboard. |
| **Right-click upload** | Windows Explorer, Linux file managers (Nautilus, Nemo, Caja, Dolphin) and macOS Finder Services show an **Upload to Flash Share** action that uploads the selected file(s) and copies the link. |
| **Background uploads** | Android foreground service keeps uploads alive when minimized (best-effort). |
| **Theming** | Material 3 monochrome identity, system/light/dark modes, single colour source of truth. |
| **Crash resilience** | Global error handling records framework/async errors, shows a friendly fallback screen on startup failure, and never silently dies. |
| **Responsive web UI** | Phone bottom tabs, tablet icon rail and desktop sidebar workspace with two-column Send/History/Settings layouts; no stretched phone columns on wide screens. |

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

### Web proxy requirement

`storage.to`’s API does **not** send `Access-Control-Allow-Origin` headers, so
browsers block direct cross-origin calls from a web page. Flash Share therefore
calls a same-origin `/api/*` endpoint on the web:

```text
Browser (Flutter web) ──► /api/* (same origin) ──► proxy ──► https://storage.to/api
Browser (Flutter web) ──► presigned R2 URL (direct PUT; R2 allows CORS)
```

Two proxy implementations are included:

1. `server/server.mjs` — zero-dependency Node.js static server + `/api` proxy
   (local, Docker, or any Node host).
2. `functions/api/[[path]].js` — Cloudflare Pages Function for Pages
   deployments.

**A static-only deployment cannot work** because there is no server-side proxy.
See [Deployment](#deployment).

## Requirements

| Tool | Version | Needed for |
|---|---|---|
| [Flutter](https://docs.flutter.dev/get-started/install) | stable, Dart SDK `^3.10.7` | App, Android, iOS, web and desktop builds |
| Android SDK + JDK 17 | current stable | Android builds |
| Xcode 15+ (iOS 16+, macOS 13+) | on macOS | iOS and macOS builds |
| Visual Studio 2022 (Desktop C++ workload) | on Windows | Windows builds |
| Linux build tools | `clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev libavformat-dev libavcodec-dev libavutil-dev libswscale-dev libjpeg-dev` | Linux builds |
| Node.js | 18+ | Bundled web server/proxy |
| Docker | optional | Container web deployment |

## Getting Started

### Clone and install packages

```bash
git clone https://github.com/umairahmadx/flashshare.git
cd flashshare
flutter pub get
```

### Run on Android or iOS

```bash
flutter run
```

iOS and macOS builds use Swift Package Manager:

```bash
flutter config --enable-swift-package-manager
flutter pub get
flutter run -d <device>
```

### Run on desktop

```bash
# Linux (requires GTK 3 and FFmpeg/JPEG dev packages listed above)
flutter run -d linux

# Windows
flutter run -d windows

# macOS
flutter config --enable-swift-package-manager
flutter run -d macos
```

Release builds:

```bash
flutter build linux --release
flutter build windows --release
flutter build macos --release
flutter build ios --release --no-codesign
```

### App icons

All platform icons are generated from the single brand asset
`assets/logo_light.png`. Android, iOS, web and macOS use the
`flutter_launcher_icons` configuration in `pubspec.yaml`; Windows uses a
dedicated generator that writes a multi-resolution `.ico` (16–128px 32-bit
DIB frames plus 256px PNG) so Explorer shortcuts, the taskbar and the window
all get native shell icon sizes.

After changing the brand asset or icon settings, regenerate and commit them:

```bash
dart run flutter_launcher_icons
dart run tool/generate_windows_icon.dart
```

CI verifies the committed icons match the generator output.

### Build the Windows installer

Windows releases ship as an Inno Setup installer (the Flash Share logo is
embedded in the `.exe`, shortcuts, and installer):

```powershell
flutter build windows --release
pwsh ./scripts/build_windows_installer.ps1
# -> dist/flashshare-windows-x64-setup.exe
```

The installer creates a per-user installation, a Start Menu shortcut, an
optional desktop shortcut, an Add/Remove Programs entry, and an uninstaller
(`unins000.exe`). It also includes the **Upload to Flash Share** Explorer
context menu; uninstalling removes the context-menu registry key.

Silent install and uninstall (for scripts / deployment):

```powershell
# Install without prompts (default current-user location, or pass /DIR=...)
.\flashshare-windows-x64-setup.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART

# Uninstall from the command line
& "$env:LOCALAPPDATA\Programs\Flash Share\unins000.exe" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART
```

Uninstall is also available from **Settings → Apps → Installed apps**, or
through the Start Menu uninstaller shortcut.

### Run the web version locally

**Option A — build and serve through the bundled proxy (recommended):**

```bash
bash scripts/build.sh       # builds build/web; installs Flutter stable if missing
node server/server.mjs      # serves build/web + proxies /api on http://localhost:8787
```

Open <http://localhost:8787>.

**Option B — Flutter dev server with the API proxy running:**

```bash
# Terminal 1: start the proxy (static serving is unused in dev)
PORT=8787 node server/server.mjs

# Terminal 2:
flutter run -d chrome --dart-define=API_BASE_URL=http://localhost:8787/api
```

**Option C — Docker:**

```bash
docker build -t flashshare .
docker run --rm -p 8080:8080 flashshare
```

Open <http://localhost:8080>.

## Deployment

Full deployment, reverse-proxy, custom-domain, and troubleshooting notes live in
[docs/DEPLOYMENT.md](docs/DEPLOYMENT.md).

### Cloudflare Pages (important)

The production site is deployed on Cloudflare Pages. **Use the repository build
script, not a bare `flutter build web` command**:

| Setting | Value |
|---|---|
| Root directory | repository root (`/`) — **required** so `functions/` is found |
| Build command | `bash scripts/build.sh` |
| Build output directory | `build/web` |
| Functions directory | `functions/` (detected automatically from repo root) |

Why this matters:

- Cloudflare Pages build images do **not** include Flutter. `scripts/build.sh`
  installs Flutter stable into `$HOME/flutter` (or `$FLUTTER_HOME`) if `flutter`
  is not on `PATH`, runs `flutter pub get`, and builds `build/web`.
  A custom build command like `flutter build web` fails with
  `flutter is not on PATH` — keep `bash scripts/build.sh`.
- The root-level `functions/api/[[path]].js` Pages Function must be deployed.
  It proxies `/api/*` to `https://storage.to/api/*` server-side, which removes
  the browser CORS problem. Direct static uploads of `build/web` alone skip
  Functions and will fail with a CORS error.
- The deployed web bundle must point at `/api` (the default on web since
  v1.3.0). Builds from before v1.3.0 called `https://storage.to/api` directly
  and will show a CORS error even if the Function exists.
- Cloudflare Pages runs the build automatically on push to `main`. If a build
  fails, open the Pages build log and check the items in
  [Troubleshooting](#troubleshooting).

Manual deployment with Wrangler (from the repository root so `functions/` is
included):

```bash
bash scripts/build.sh
npx wrangler pages deploy build/web --project-name flashshare-2sm
```

Verify a deployment:

```bash
# 1. New index (contains the web share bridge helper)
curl -sS https://flashshare-2sm.pages.dev/ | grep -q flashShareWeb && echo "new build ok"

# 2. The same-origin API proxy must return JSON, not HTML
curl -sS https://flashshare-2sm.pages.dev/api/bandwidth/status \
  -H 'X-Visitor-Token: test'
# expected: {"success":true,...}
```

After a redeploy, hard-refresh the browser (or clear site data) if the old
cached bundle is still shown.

### Docker

```bash
docker build -t flashshare .
docker run --rm -p 8080:8080 flashshare
```

The image builds `build/web` in a Flutter stage and runs it with the Node proxy
(`server/server.mjs`) on port `8080`. Supported environment variables:

| Variable | Default | Purpose |
|---|---|---|
| `PORT` | `8080` | HTTP listen port |
| `WEB_ROOT` | `/app/build/web` | Static files directory |
| `UPSTREAM_API` | `https://storage.to/api` | Upstream API base |
| `MAX_API_BODY` | `16777216` (16 MiB) | Max proxied request body |

### Self-hosted Node proxy / reverse proxy

```bash
bash scripts/build.sh
PORT=8787 node server/server.mjs
```

Put HTTPS in front of it with Caddy/Nginx/Cloudflare. For Nginx, proxy both
static files and `/api` to the Node server (or serve `build/web` directly and
proxy only `/api` to `server/server.mjs`). The web app uses relative `/api` by
default, so no extra configuration is needed at the root domain.

### Subpath / custom API URL

If the site is mounted under a subpath (for example `/flashshare/`):

```bash
bash scripts/build.sh --base-href /flashshare/ --dart-define=API_BASE_URL=/flashshare/api
```

If you host the API proxy on a different origin, pass its URL at build time:

```bash
flutter build web --release --pwa-strategy=none \
  --dart-define=API_BASE_URL=https://api.example.com/api
```

## Configuration

| Setting | Where | Default | Notes |
|---|---|---|---|
| `API_BASE_URL` | `--dart-define=API_BASE_URL=...` | web: `/api`; native: `https://storage.to/api` | Must be a same-origin or CORS-enabled proxy on web. |
| `PORT` | Node server env | `8787` | Local Node proxy port. Docker defaults to `8080`. |
| `WEB_ROOT` | Node server env | `../build/web` | Static build directory. |
| `UPSTREAM_API` | Node server env | `https://storage.to/api` | Fixed upstream API; not an open proxy. |
| `MAX_API_BODY` | Node server env | `16 MiB` | Proxy body-size limit. |
| Release signing | `android/key.properties` (git-ignored) | debug key fallback | `storeFile`, `storePassword`, `keyAlias`, `keyPassword`. Do not ship debug-signed APKs. |

## Native OS Integrations

On native platforms, files handed to Flash Share are uploaded automatically
using separate-file uploads and the resulting links are copied to the clipboard
and saved to History. Any shared or selected files that fail to upload are
reported in a toast and the in-app log.

### Android and iOS share sheet

- **Android:** share one or more files from any app to Flash Share (`SEND` /
  `SEND_MULTIPLE`).
- **iOS:** Flash Share bundles a Share Extension (`ios/ShareExtension`) in the
  `group.com.flashshare.flashshare` App Group. Share files, photos, videos,
  links or text from the system share sheet; the extension hands them to the
  app, closes immediately, and the upload starts automatically.

### Windows Explorer

On first launch, Flash Share adds a per-user Explorer context-menu entry:

- `HKCU\Software\Classes\*\shell\FlashShare` → **Upload to Flash Share**
- Command: `<install-dir>\flashshare.exe --upload "%1"`

Right-click any file in Explorer and choose **Upload to Flash Share**.

### Linux file managers

On first launch, Flash Share installs:

- Scripts for Nautilus, Nemo and Caja in
  `~/.local/share/{nautilus,nemo,caja}/scripts/Upload to Flash Share`
  (available from the file manager's **Scripts** submenu).
- A Dolphin/KDE service menu at
  `~/.local/share/kio/servicemenus/upload-to-flash-share.desktop`
  (available under **Actions**).

Right-click one or more files and choose **Upload to Flash Share**.

### macOS Finder

Flash Share declares a Finder Service (`NSServices`) named
**Upload to Flash Share**. Launch the app once so macOS registers it, then
right-click a file in Finder and pick **Services → Upload to Flash Share** (or
use **Finder → Services**). The app comes to the front and uploads automatically.

### Command line

All desktop builds accept file paths on the command line:

```bash
flashshare --upload /path/to/file1 /path/to/file2
# or
flashshare --upload=/path/to/file
```

## Web Share Target (PWA)

`web/manifest.json` registers a `POST /share-target` share target.
`web/share_target_sw.js` receives the multipart upload, stores the **actual file
bytes** in the Cache API, notifies any open tab over `BroadcastChannel`, and
redirects to the app. On cold start, the app drains the same Cache API queue in
`web/index.html` (`window.flashShareWeb`). Requires HTTPS or localhost and a
service-worker-capable browser.

## Security & Privacy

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
  forwarding, and defensive static-file path resolution. Both Node and
  Cloudflare proxies restrict forwarding to the fixed storage.to API.
- **Local storage caveat:** history (including owner tokens) lives in
  `SharedPreferences` — browser `localStorage` on web. It is not encrypted at
  rest; anyone with access to the browser profile/device can read it. Clearing
  site data loses the ability to delete those shares from this device.

Found a vulnerability? Please follow [SECURITY.md](SECURITY.md) instead of
opening a public issue with exploit details.

## Testing & CI

```bash
flutter pub get
flutter analyze --no-fatal-infos
flutter test
node --no-warnings --test test/cloudflare_functions.test.mjs
```

The Dart suite (86 tests) covers responsive web/desktop layouts, API contracts and error shapes, path/header
hardening, upload modes and multipart cleanup, share handling, command-line
upload argument parsing, history persistence, filtering/sorting/expiry rules,
logging, widget navigation, and a static check that colour literals stay in
`lib/ui/theme.dart`. The 6 Node tests cover the Cloudflare Pages Functions
(API proxy routing, header allowlist, body limit, and share-target fallback).

CI (`.github/workflows/ci.yml`) runs on pushes to all branches, pull requests
and manual dispatch. Its core jobs plus the Cloudflare Pages preview check are
required for merging into `main`:

1. **Analyze & test** — `flutter analyze --no-fatal-infos` and `flutter test`.
2. **Build web + proxy smoke test** — type-checks the Node proxy, runs the
   Cloudflare Pages Function tests, builds `build/web` via `scripts/build.sh`,
   serves it with `server/server.mjs`, verifies the page, manifest, `_headers`,
   `/api` preflight and `/share-target` fallback, and uploads the web artifact.
3. **Build Android APKs** — builds split release APKs and uploads artifacts.
4. **Build Linux bundle** — builds `build/linux/x64/release/bundle` and uploads
   `flashshare-linux-x64.tar.gz`.
5. **Build Windows bundle** — builds the Windows release, packages the portable
   `flashshare-windows-x64.zip`, and compiles the Inno Setup installer
   `flashshare-windows-x64-setup.exe`.
6. **Build macOS app** — builds `flashshare.app` with Swift Package Manager and
   uploads `flashshare-macos.zip`.
7. **Build iOS app** — builds an unsigned `Runner.app` with Swift Package
   Manager, verifies `PlugIns/ShareExtension.appex` is embedded, and uploads
   `flashshare-ios-unsigned.zip`.

`.github/workflows/release.yml` runs on every push to `main` and publishes all
platform artifacts to a rolling **`latest`** GitHub Release (updated in place
for each push): Android APKs, Linux tarball, Windows installer and portable zip,
macOS zip, unsigned iOS zip, and the web build tarball. Pushing a `v*.*.*` tag
additionally creates a versioned GitHub Release with the same set of artifacts.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `Access to XMLHttpRequest at 'https://storage.to/api/...' has been blocked by CORS policy` | Old web bundle calling storage.to directly, or static deployment without proxy/Function | Redeploy latest `main`. Web must call same-origin `/api`; ensure `functions/api/[[path]].js` or `server/server.mjs` is deployed. Hard-refresh after deploy. |
| `flutter is not on PATH` in Cloudflare Pages build | Cloudflare image has no Flutter; build command bypassed `scripts/build.sh` | Set Pages build command to `bash scripts/build.sh` (it installs Flutter stable automatically). |
| Pages build succeeds but `/api/...` returns HTML | `functions/` directory not deployed (direct upload of `build/web` only, or wrong root directory) | Keep Pages root directory at repo root so `functions/` is detected, or deploy with Wrangler from repo root. |
| Cloudflare Pages build log says `No functions dir at /functions found` | Deployment was from an older commit before `functions/` existed | Redeploy from latest `main`; verify repository root contains `functions/api/[[path]].js`. |
| Browser still shows old UI / old CORS error after deploy | Cached old bundle/service worker | Hard refresh, clear site data, or reopen a private window; confirm `curl https://<site>/ \| grep flashShareWeb`. |
| `/api` returns `403` or HTML challenge | Upstream bot protection / missing proxy User-Agent | Use the current proxies (`server/server.mjs` and `functions/api/[[path]].js` set `flashshare-web-proxy/1.0`). |
| Service worker share target does nothing | Not a secure context (plain HTTP on a non-localhost host) or browser lacks service worker support | Serve over HTTPS or localhost. |
| Android build fails on Gradle/plugin | Old Gradle/AGP plugin mismatch with current Flutter stable | Use the committed Gradle 9.5 / AGP 9.3.1 / Kotlin 2.4.20 setup and run `flutter pub get`; see CI logs. |
| Clipboard copy fails on web | Insecure origin or denied clipboard permission | Use HTTPS/localhost; the app reports the failure via toast. |
| Linux build fails with `Could NOT find JPEG` | Missing JPEG dev headers for `fc_native_video_thumbnail` | Install `libjpeg-dev` (along with the FFmpeg dev packages listed above). |
| iOS build fails with minimum platform 16.0 / SPM missing package | Old deployment target or SPM not enabled | Run `flutter config --enable-swift-package-manager`; the project targets iOS 16.0 and macOS 13.0. |
| “Upload to Flash Share” missing from Windows/Linux/macOS menu | Integration is installed on first app launch, or menu not refreshed | Launch Flash Share once, restart Explorer/Nautilus/Finder or re-login; on macOS check **Services** settings. |

## Project Structure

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
    share_handler.dart          Android/iOS share intent + web share bridge
    web_share_bridge*.dart      Cache API / BroadcastChannel bridge (conditional)
  platform/
    desktop_integration*.dart   Context-menu/Services install + --upload bridge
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
  share-target.js               Cloudflare Pages share-target redirect fallback
web/                            PWA shell, _headers, manifest, icons, share-target SW
android/                        Android app, manifest, Gradle config
ios/                            iOS app, SceneDelegate, ShareExtension target
macos/                          macOS app, Finder Services bridge, entitlements
windows/                        Windows runner + installer/flashshare.iss (Inno Setup)
linux/                          Linux runner (file manager scripts, Dolphin menu)
scripts/build.sh                Reproducible web build helper (bootstraps Flutter)
scripts/build_windows_installer.ps1  Builds the Inno Setup Windows installer
test/                           Dart unit/widget tests + Cloudflare Function tests
docs/                           Deployment, architecture, and design specs
.github/                        CI workflows, issue templates, PR template
Dockerfile                      Multi-stage web + proxy image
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
| `permission_handler` | Notification permission for Android background uploads (and cross-platform plugin compatibility). |
| `qr_flutter` | QR codes for share links. |
| `share_plus` | OS share sheet / clipboard fallback. |
| `cached_network_image` | Cached thumbnails in history. |
| `fc_native_video_thumbnail` | Native video frame thumbnails. |
| `pdfx` | Native PDF page thumbnails. |
| `flutter_cache_manager` | Local thumbnail cache. |
| `path_provider` | Temp/thumbnail directories (native). |
| `web` | Browser interop types. |
| `cupertino_icons` | Cupertino icon font. |

## Roadmap

- [ ] Optional per-upload concurrency control.
- [ ] Streamed zip creation for very large batches.
- [ ] More granular quota/usage dashboard.
- [ ] Optional custom-domain/reverse-proxy templates for more hosts.
- [ ] Accessibility and localization polish.

Have an idea? Open an issue with the feature request template.

## Documentation

- [Deployment guide](docs/DEPLOYMENT.md) — Cloudflare Pages, Docker, Node proxy,
  subpath builds, verification and troubleshooting.
- [Architecture notes](docs/ARCHITECTURE.md) — components, data flow and design
  decisions.
- [Security policy](SECURITY.md)
- [Contributing guide](CONTRIBUTING.md)
- [Code of Conduct](CODE_OF_CONDUCT.md)
- [Changelog](CHANGELOG.md)

## Contributing

Contributions are welcome! Please read [CONTRIBUTING.md](CONTRIBUTING.md) and
[CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md) before opening a pull request. Good
first issues are labelled
[`good first issue`](https://github.com/umairahmadx/flashshare/labels/good%20first%20issue).
For security reports, use [SECURITY.md](SECURITY.md).

## Support

- Use [GitHub Issues](https://github.com/umairahmadx/flashshare/issues) for bug
  reports and feature requests (templates provided).
- Use [GitHub Discussions](https://github.com/umairahmadx/flashshare/discussions)
  for questions and ideas, or read [SUPPORT.md](SUPPORT.md).
- Report security vulnerabilities privately via
  [GitHub Security Advisories](https://github.com/umairahmadx/flashshare/security/advisories/new).

## License

Licensed under the [MIT License](LICENSE). Flash Share is an independent client
for the storage.to API and is not affiliated with storage.to.
