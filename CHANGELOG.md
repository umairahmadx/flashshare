# Changelog

All notable changes to this project are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and this project adheres
to [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- Windows release now includes an Inno Setup installer
  (`flashshare-windows-x64-setup.exe`)
  with Start Menu/optional desktop shortcuts, Add/Remove Programs integration,
  silent install commands, and an uninstaller that also removes the Explorer
  context-menu registry key.
- Release workflow runs on every push to the default branch (`main`) and
  refreshes a rolling `latest` GitHub Release containing all platform builds
  (Android APKs, Linux tarball, Windows installer + portable zip, macOS zip,
  unsigned iOS zip, web tarball); version tags still publish versioned releases.
- Default branch renamed from `master` to `main` (docs, badges, workflow
  triggers, branch protection and Cloudflare Pages production branch updated).
- Cross-platform targets: Windows, macOS, Linux and iOS apps alongside Android
  and Web, all built in CI.
- **Upload to Flash Share** OS integrations:
  - Windows Explorer right-click context menu (registered per-user under
    `HKCU\Software\Classes\*\shell\FlashShare`).
  - Linux Nautilus/Nemo/Caja scripts and KDE Dolphin service menu.
  - macOS Finder Services entry backed by a native method channel.
  - iOS Share Extension (App Group `group.com.flashshare.flashshare`) that
    auto-redirects shared files to the app, matching Android share-sheet
    behaviour.
- Desktop startup `--upload <paths>` handling and automatic upload flow: files
  shared or passed from the OS upload immediately and their links are copied to
  the clipboard and recorded in History.
- Release workflow now publishes Android, Linux, Windows, macOS and unsigned
  iOS artifacts together.
- The Flash Share logo is now used in the app UI: side navigation (full and
  compact rails), the mobile header, and Send empty states, picking the
  light/dark mark to match the active theme.
- Responsive web/desktop workspace: persistent sidebar navigation with a
  compact icon rail on tablets, two-column Send layout with a hover-aware drop
  zone and highlights, wrapped History filters with compact desktop cards,
  two-column Settings, centered dialogs for share options, and constrained
  reading widths for logs and lists.

### Changed

- Upgraded `permission_handler` to 13.1.1 so the Windows plugin builds with
  current MSVC toolchains; iOS minimum is 16.0 and macOS minimum is 13.0 to
  satisfy native thumbnail plugins; native Apple builds use Swift Package
  Manager.
- Updated direct dependencies: `archive` 4.7.1, `cupertino_icons` 2.0.0,
  `file_picker` 11.0.3, `pdfx` 2.11.1 and `web` 1.1.2.
- CI now runs on pushes to every branch as well as pull requests, cancels
  superseded runs, uses per-job timeouts, runs the web build through
  `scripts/build.sh` (the same command as Cloudflare Pages), and smoke-tests
  the Cloudflare Pages Functions alongside the Node proxy.

### Fixed

- Windows app/installer icons showed the Flutter logo because the Windows icon
  had been derived from the macOS icon set, which still contained Flutter's
  default icons. All platform icons (Windows, macOS, iOS, Android and web) are
  now generated from the single brand asset `assets/logo_light.png` through the
  existing `flutter_launcher_icons` configuration; CI verifies the committed
  icons match the generator output.
- Windows shell icons (desktop/Start Menu shortcuts, taskbar and Explorer) now
  use a multi-resolution `.ico` with 16/20/24/32/40/48/64/128px 32-bit DIB
  frames and a 256px PNG frame, the window registers a dedicated small-icon
  handle, and the installer sets `ChangesAssociations=yes` to refresh Explorer's
  icon cache and creates the desktop shortcut by default.

- History filter chips stay compact in the desktop toolbar instead of
  stretching to full-width rows, and the Send highlights share a fixed height.
- Web no longer enters a reload loop on startup: Flutter 3.50's deprecated
  auto-generated service worker replaced the app's share-target service worker
  and reloaded clients when it self-unregistered. Added a custom
  `web/flutter_bootstrap.js` that does not load Flutter's service worker and
  build with `--pwa-strategy=none`, leaving `share_target_sw.js` as the only
  root service worker.
- Cloudflare Pages deploys now handle `POST /share-target` with a `303`
  redirect when the PWA service worker is not yet controlling the page, and
  serve reproducible security/cache headers from `web/_headers`.

## [1.3.0] - 2026-12-18

### Fixed

- **Web version now works end-to-end.** `storage.to` does not send CORS headers,
  so browser API requests were blocked. Added a zero-dependency Node.js web
  server with a same-origin `/api` reverse proxy (`server/server.mjs`), a
  Cloudflare Pages Function (`functions/api/[[path]].js`) for Pages deployments,
  and made the web API base URL configurable (`--dart-define=API_BASE_URL=...`).
- Web share target now forwards **actual file bytes** via the Cache API +
  BroadcastChannel instead of only metadata; files are picked up on cold start
  and in open tabs.
- Web builds never import Android-only background-service code
  (`background_service` uses conditional imports; removed runtime `dart:io`).
- Presigned upload headers returned by `/upload/init` are now honoured; browser
  requests no longer try to set forbidden `Content-Length`.
- Toast, clipboard and share-sheet failures are handled with safe fallbacks
  instead of unhandled async errors.
- Startup failures now show a readable fallback screen with logging.
- Corrected `pubspec.yaml` so `flutter_lints` is a real dev dependency; removed
  noisy `dart:io` from web compilation.

### Security

- Visitor token generation now uses `Random.secure()` (192-bit).
- Owner/visitor header values reject CR/LF injection; API path IDs are encoded
  and `kind` is validated.
- Storage errors parse nested `{code, message}` objects and malformed responses
  fail cleanly.
- Log interceptor redacts additional credential-like keys and never logs
  headers or signed URL queries.
- Android: disabled cloud backup and cleartext traffic; added optional release
  signing via git-ignored `android/key.properties` (debug fallback only for
  local/CI builds).
- Web proxy: fixed upstream, header allowlist, body limit, strips `Set-Cookie`,
  adds security headers and safe static path resolution.

### Changed

- Android toolchain updated for Flutter 3.50: Gradle 9.5.0, AGP 9.3.1,
  Kotlin 2.4.20, with AGP 9 compatibility flags and Kotlin `compilerOptions`.
- Replaced unmaintained `video_thumbnail` plugin (removed `jcenter()` breaks
  Gradle 9) with `fc_native_video_thumbnail` 4.x.
- Removed `fluttertoast` (stale compileSdk 33 broke AGP 9 builds) in favour of
  the built-in ScaffoldMessenger SnackBar feedback.
- Redesigned README, added MIT license, contributing guide, code of conduct,
  security policy, support guide, changelog, deployment/architecture guides,
  issue/PR templates, Dependabot, Code Owners, EditorConfig, Makefile and CI
  workflow.
- Documented Cloudflare Pages requirements (Flutter bootstrap via
  `scripts/build.sh`, `functions/` proxy detection, CORS troubleshooting).
- Better web/PWA metadata and manifest (name, description, icons, scope,
  share target relative action).
- Reproducible web build helper (`scripts/build.sh`) and Docker image for
  web + proxy deployment.

## [1.2.0] - 2026-10-03

### Added

- Monochrome redesign with 3-tab shell (Send / History / Settings), history
  search/filter/sort, and full persistent in-app event log.
- Share options (password, expiry, download cap) editable from history.
- Size bottom navigation to content.

### Fixed

- Thumbnail failures are logged with file + stage and fall back to PDF bytes.

## [1.1.1] - 2026-10-02

### Fixed

- Bottom tab bar no longer stretches to full screen height.

## [1.1.0] - 2026-09-30

### Added

- Monochrome redesign, history screen, event log.

## [1.0.3] - 2026-09-14

### Added

- In-app logging and error tracking UI.

## [1.0.2] - 2026-07-14

### Fixed

- Added Android `INTERNET` permission.

## [1.0.0] - 2026-07-14

### Added

- Initial release: anonymous uploads via storage.to, upload modes (separate,
  zip, collection), local history, QR codes, share sheet intake, thumbnails,
  Android background upload service, light/dark theming.
