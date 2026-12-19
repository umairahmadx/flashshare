// Custom Flutter bootstrap.
//
// Flash Share registers its own root-scope service worker
// (web/share_target_sw.js) to handle the PWA Web Share Target POST. Flutter's
// default bootstrap detects any existing service worker registration and tries
// to register/replace it with Flutter's deprecated service worker, which in
// Flutter 3.50 is a self-unregistering worker that reloads every client — causing
// an endless refresh loop. Calling load() without serviceWorkerSettings keeps
// Flutter out of service-worker management and leaves share_target_sw.js in
// charge.
{{flutter_js}}
{{flutter_build_config}}

_flutter.loader.load();
