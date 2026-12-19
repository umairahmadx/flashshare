import 'dart:convert';
import 'dart:js_interop';
import 'package:flashshare/files/app_file.dart';

/// Browser bridge to the Cache API queue written by `share_target_sw.js`.
///
/// The service worker stores shared files in the Cache API and notifies the
/// app over a BroadcastChannel. The helpers below are defined in
/// `web/index.html` (`window.flashShareWeb`) so the service worker and the
/// Flutter runtime agree on the storage format.
@JS('flashShareWeb')
external JSObject get _flashShareWeb;

extension type _WebShareApi(JSObject _) implements JSObject {
  external JSPromise<JSArray<_SharedFileRecord>> takeSharedFiles();
  external void startSharedFilesListener(JSFunction callback);
  external void stopSharedFilesListener();
}

extension type _SharedFileRecord(JSObject _) implements JSObject {
  external String get name;
  external String get data;
}

class WebShareBridge {
  _WebShareApi? _api;

  _WebShareApi get _bridge {
    return _api ??= _WebShareApi(_flashShareWeb);
  }

  Future<List<AppFile>> takeFiles() async {
    try {
      final records = await _bridge.takeSharedFiles().toDart;
      final files = <AppFile>[];
      for (final record in records.toDart) {
        try {
          final bytes = base64Decode(record.data);
          final name = record.name.isEmpty ? 'shared-file' : record.name;
          files.add(BytesFile(name, bytes));
        } catch (_) {
          // Ignore a malformed cache entry rather than losing the whole batch.
        }
      }
      return files;
    } catch (_) {
      return const [];
    }
  }

  void listen(void Function() onActivity) {
    try {
      _bridge.startSharedFilesListener((() {
        onActivity();
      }).toJS);
    } catch (_) {
      // BroadcastChannel unsupported — initial cache drain still works.
    }
  }

  void dispose() {
    try {
      _bridge.stopSharedFilesListener();
    } catch (_) {}
  }
}

WebShareBridge createWebShareBridge() => WebShareBridge();
