// Web builds never import this implementation. Keeping the no-op in its own
// library means the web bundle does not pull in the Android foreground-service
// plugins at all.
Future<void> configureBackgroundService() async {}

Future<void> startUploadService() async {}

void stopUploadService() {}
