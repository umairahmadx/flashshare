# Contributing to Flash Share

Thanks for taking the time to contribute! Bug reports, fixes, docs improvements
and thoughtful feature proposals are all welcome.

## Getting started

1. Fork the repository and create a branch from `master`.
2. Install the prerequisites in [README.md](README.md#requirements).
3. Run the checks locally:

   ```bash
   flutter pub get
   flutter analyze --no-fatal-infos
   flutter test
   node --no-warnings --test test/cloudflare_functions.test.mjs
   ```

4. For web changes, also verify the proxy build:

   ```bash
   ./scripts/build.sh
   node server/server.mjs
   # open http://localhost:8787 and exercise pick/upload/history
   ```

   Cloudflare Pages Function changes must keep
   `test/cloudflare_functions.test.mjs` passing and should stay in sync with
   `server/server.mjs`.

## Pull request guidelines

- Keep changes focused and explain **what** changed and **why**.
- Add or update tests for bug fixes and new behaviour.
- Do not add colour literals outside `lib/ui/theme.dart` — the test suite
  enforces a single source of colour truth.
- Never commit secrets, signing keys, `android/key.properties`, or `.env` files.
- Keep the web bundle free of `dart:io` / Android-only plugin calls by using
  conditional imports (see `lib/upload/background_service.dart`).
- Update `README.md` / `CHANGELOG.md` when user-facing behaviour changes.
- Make sure CI is green before requesting review.

## Commit style

Use clear, imperative commit messages, optionally following Conventional
Commits, e.g.:

```text
fix: proxy /api requests on web to avoid storage.to CORS block
feat: store web share-target file bytes in Cache API
docs: document release signing
```

## Reporting bugs

Use the GitHub issue templates and include:

- platform + version (Android/Web, browser/device, Flutter version),
- steps to reproduce,
- expected vs actual behaviour,
- relevant entries from the in-app event log (remove any personal data/links
  you do not want public).

Security vulnerabilities must be reported privately — see [SECURITY.md](SECURITY.md).

## Code of conduct

By participating you agree to follow [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).
