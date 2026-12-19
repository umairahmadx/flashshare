import 'package:flutter/foundation.dart';

/// Compile-time override, e.g.
/// `--dart-define=API_BASE_URL=https://flashshare.example.com/api`.
const _envApiBase = String.fromEnvironment('API_BASE_URL');

/// Default storage.to API base URL for each platform.
///
/// Browsers enforce CORS, and storage.to's API does not send
/// `Access-Control-Allow-Origin`, so a direct browser request is blocked before
/// it is even sent. On the web we therefore default to the same-origin `/api`
/// path served by the bundled reverse proxy (`server/server.mjs`). Native
/// builds talk to storage.to directly.
String defaultApiBaseUrl() {
  if (_envApiBase.isNotEmpty) return normalizeBaseUrl(_envApiBase);
  return kIsWeb ? '/api' : 'https://storage.to/api';
}

String normalizeBaseUrl(String url) {
  var out = url.trim();
  while (out.endsWith('/')) {
    out = out.substring(0, out.length - 1);
  }
  return out;
}
