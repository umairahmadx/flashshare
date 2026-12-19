import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:flashshare/files/app_file.dart';
import 'package:flashshare/logs/log_store.dart';
import 'package:flashshare/share/web_share_bridge.dart';

class ShareHandler {
  final void Function(List<AppFile>) onFiles;
  StreamSubscription? _sub;
  WebShareBridge? _webBridge;
  bool _drainingWeb = false;
  bool _drainAgain = false;

  ShareHandler(this.onFiles);

  void _handle(List<SharedMediaFile> media) {
    // The plugin stuffs shared *text* and *urls* into `path` too — those are
    // not files and must not be "uploaded" as garbage 0-byte files. A text
    // share's `path` is the string itself, which never exists on disk.
    final paths = media
        .where(
          (m) =>
              m.type != SharedMediaType.text && m.type != SharedMediaType.url,
        )
        .map((m) => m.path)
        .where(fileExists)
        .toList();
    if (paths.isNotEmpty) {
      onFiles(paths.map(fileFromPath).toList());
    }
  }

  void init() {
    if (kIsWeb) {
      _initWeb();
      return;
    }
    // The receive_sharing_intent plugin only implements Android and iOS.
    // Desktop platforms use desktop_integration (context menu + args).
    final isMobile =
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    if (!isMobile) return;
    _sub = ReceiveSharingIntent.instance.getMediaStream().listen(
      _handle,
      onError: (Object e) {
        // A malformed share must not escape to the app-wide error handler
        // (which would toast "Something went wrong" and, in debug, crash).
        LogStore.instanceOrNull?.warning('Incoming share dropped: $e');
      },
    );
    ReceiveSharingIntent.instance.getInitialMedia().then(
      (files) {
        _handle(files);
        // Plugin contract: consuming the initial media requires reset(),
        // otherwise the last SEND intent replays on the next app start.
        ReceiveSharingIntent.instance.reset();
      },
      onError: (Object e) {
        LogStore.instanceOrNull?.warning('Initial share dropped: $e');
      },
    );
  }

  void _initWeb() {
    final bridge = createWebShareBridge();
    _webBridge = bridge;
    bridge.listen(_drainWebShares);
    _drainWebShares();
  }

  /// Takes every file the PWA share-target service worker queued. Serialized
  /// so the initial drain and a BroadcastChannel ping cannot upload twice.
  Future<void> _drainWebShares() async {
    final bridge = _webBridge;
    if (bridge == null) return;
    if (_drainingWeb) {
      _drainAgain = true;
      return;
    }
    _drainingWeb = true;
    try {
      do {
        _drainAgain = false;
        final files = await bridge.takeFiles();
        if (files.isNotEmpty) onFiles(files);
      } while (_drainAgain);
    } catch (e) {
      LogStore.instanceOrNull?.warning('Web share-target files dropped: $e');
    } finally {
      _drainingWeb = false;
    }
  }

  void dispose() {
    _sub?.cancel();
    _webBridge?.dispose();
    _webBridge = null;
  }
}
