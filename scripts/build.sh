#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if ! command -v flutter >/dev/null 2>&1; then
  echo "error: flutter is not on PATH. Install Flutter first: https://docs.flutter.dev/get-started/install" >&2
  exit 1
fi

flutter config --enable-web
flutter pub get
flutter build web --release --no-wasm-dry-run "$@"

cat <<'EOF'

Web build complete: build/web

Serve it through the bundled proxy so browser requests to /api can reach
storage.to (which does not send CORS headers):

  node server/server.mjs
  # open http://localhost:8787
EOF
