import 'package:flashshare/files/app_file.dart';

// No-op web share bridge for non-browser platforms. The browser version lives
// in web_share_bridge_web.dart and is only pulled in on Flutter web.
class WebShareBridge {
  Future<List<AppFile>> takeFiles() async => const [];

  void listen(void Function() onActivity) {}

  void dispose() {}
}

WebShareBridge createWebShareBridge() => WebShareBridge();
