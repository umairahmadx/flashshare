# Architecture

Flash Share is a Flutter client with a thin server-side `/api` proxy for web
deployments. This document summarises the components, data flow and design
decisions.

## Components

### Flutter app (`lib/`)

| Area | Responsibility |
|---|---|
| `main.dart` | Startup, DI wiring, global error handling, lifecycle log flushing. |
| `api/storage_client.dart` | Typed client for storage.to endpoints + validation. |
| `api/api_config.dart` | Platform default (`/api` on web, storage.to on native) and `API_BASE_URL` override. |
| `api/logging_interceptor.dart` | Request/response logging with secret redaction. |
| `upload/upload_engine.dart` | Upload orchestration: single, multipart, zip, collection, options, cancel, abort, thumbnails. |
| `upload/background_service*.dart` | Android foreground service behind conditional imports (no-op on web). |
| `files/app_file*.dart` | Platform-neutral file abstraction (`BytesFile` on web, `File` on native). |
| `share/share_handler.dart` | Android share-sheet intake and web share-target draining. |
| `share/web_share_bridge*.dart` | Cache API + BroadcastChannel bridge for PWA share target. |
| `storage/history_store.dart` | Visitor token + local share history persistence. |
| `logs/log_store.dart` | Capped persistent event log shared across the app. |
| `ui/` | Monochrome Material 3 UI, dialogs, history filtering, QR, logs screen. |

### Web proxies

| Implementation | Used for |
|---|---|
| `server/server.mjs` | Local dev, Docker, self-hosted Node deployments. Serves static files + `/api` proxy. |
| `functions/api/[[path]].js` | Cloudflare Pages Function proxy for the same `/api` path. |

Both proxies forward only to the fixed `https://storage.to/api` upstream, apply
header allowlists, strip upstream `Set-Cookie`, cap request bodies and add
`Cache-Control: no-store`.

### PWA shell (`web/`)

- `index.html` — registers `share_target_sw.js` and exposes `window.flashShareWeb`
  helpers for reading cached shared files and listening for notifications.
- `manifest.json` — install metadata + `share_target` for POST `/share-target`.
- `share_target_sw.js` — intercepts multipart share-target POSTs, stores real
  file bytes in Cache API, notifies tabs via BroadcastChannel, redirects to app.

## Upload flow

```text
UI → UploadEngine.enqueue(files, mode, options)
  ├─ separate   → one _uploadOne per file
  ├─ zip        → build in-memory zip → _uploadOne(zip)
  └─ collection → POST /collection → _uploadOne per file with collection_id
        │
        ▼
  POST /upload/init
  ├─ type=single    → PUT stream/bytes to upload_url (progress + cancel)
  └─ type=multipart → PUT chunks to part URLs → POST /upload/complete-multipart
        │
        ▼
  POST /upload/confirm  → FileRecord {id, url, owner_token, expires_at,...}
        │
        ├─ apply password / expiry / max-download options (owner headers)
        ├─ cache thumbnail + optional server thumbnail upload (native)
        └─ HistoryStore.add(entry)
```

Multipart uploads are aborted on failure or user cancellation. `onIdle` fires
once per batch so the Android foreground service stops once.

## Security model

- **No accounts:** visitor token is an anonymous quota identifier generated with
  `Random.secure()`.
- **Per-share owner tokens:** stored only in local history and sent as
  `Authorization: Owner <token>` for owner-only operations.
- **Log redaction:** headers are never logged; presigned URL queries are
  stripped; credential-like body keys are replaced with `[redacted]`.
- **Input validation:** IDs are percent-encoded, `kind` is restricted to
  `file`/`collection`, header values reject control characters, malformed server
  responses produce readable exceptions.
- **Transport:** HTTPS for API/R2; Android blocks cleartext traffic and backups.
- **Local storage:** history/tokens live in `SharedPreferences` (`localStorage`
  on web), which is not encrypted at rest by design. Clearing site data removes
  local history and owner tokens.

## Why the API proxy is mandatory on web

`storage.to` does not send `Access-Control-Allow-Origin` headers. Browsers
block cross-origin reads before JavaScript sees the response, so a static-only
Flutter web build cannot call the API. A same-origin proxy solves this without
weak CORS workarounds or exposing credentials to third-party proxies. R2
presigned uploads already permit browser CORS, so file bytes continue to go
directly from the browser to R2.
