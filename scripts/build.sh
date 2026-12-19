#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

# CI/build platforms such as Cloudflare Pages may not ship Flutter. Install the
# stable channel into the build home once (subsequent builds reuse it if cached).
if ! command -v flutter >/dev/null 2>&1; then
  FLUTTER_DIR="${FLUTTER_HOME:-$HOME/flutter}"
  if [ ! -x "$FLUTTER_DIR/bin/flutter" ]; then
    echo "Flutter not found on PATH — installing stable into $FLUTTER_DIR..."
    git clone --depth 1 --branch stable \
      https://github.com/flutter/flutter.git "$FLUTTER_DIR"
  fi
  export PATH="$FLUTTER_DIR/bin:$FLUTTER_DIR/bin/cache/dart-sdk/bin:$PATH"
fi

flutter config --enable-web
flutter pub get
flutter build web --release --no-wasm-dry-run --pwa-strategy=none "$@"
# Flutter 3.50 emits an empty/deprecated flutter_service_worker.js; the app owns
# the root service worker (share_target_sw.js), so keep Flutter's out of the build.
rm -f build/web/flutter_service_worker.js

cat <<'EOF'

Web build complete: build/web

Serve it through the bundled proxy so browser requests to /api can reach
storage.to (which does not send CORS headers):

  node server/server.mjs
  # open http://localhost:8787

On Cloudflare Pages, the root functions/ directory provides the same /api
proxy automatically.
EOF
