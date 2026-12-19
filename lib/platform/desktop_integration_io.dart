import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const MethodChannel _channel = MethodChannel('flashshare/desktop');
void Function(List<String> paths)? _handler;
bool _channelInitialized = false;
final List<String> _bufferedPaths = [];

/// Installs the OS context-menu entry so right-clicking a file offers
/// "Upload to Flash Share".
///
/// - Windows: per-user registry entry under HKCU\Software\Classes\*\shell.
/// - Linux: Nautilus/Nemo/Caja scripts and a KDE Dolphin service menu.
/// - macOS: provided by the NSServices entry in Info.plist (no files needed).
Future<void> installDesktopIntegration() async {
  if (kIsWeb) return;
  if (Platform.isWindows) {
    await _installWindowsContextMenu();
  } else if (Platform.isLinux) {
    await _installLinuxContextMenu();
  } else if (Platform.isMacOS) {
    _ensureChannel();
  }
}

/// Returns file paths delivered by the OS while the app was starting (macOS
/// Services can invoke the app before Flutter is ready).
Future<List<String>> takeDesktopPendingUploads() async {
  if (kIsWeb) return const [];
  final result = <String>[];
  if (Platform.isMacOS) {
    _ensureChannel();
    try {
      final pending = await _channel.invokeMethod<List<dynamic>>(
        'getPendingUploads',
      );
      if (pending != null) result.addAll(pending.whereType<String>());
    } catch (_) {
      // Channel missing (e.g. tests or an older runner) — nothing pending.
    }
  }
  if (_bufferedPaths.isNotEmpty) {
    result.addAll(_bufferedPaths);
    _bufferedPaths.clear();
  }
  return result;
}

/// Registers the callback for upload requests arriving while the app is
/// running (macOS Finder Services).
void setDesktopUploadHandler(void Function(List<String> paths)? handler) {
  _handler = handler;
  if (handler != null && !kIsWeb && Platform.isMacOS) _ensureChannel();
  if (handler != null && _bufferedPaths.isNotEmpty) {
    final pending = List<String>.from(_bufferedPaths);
    _bufferedPaths.clear();
    scheduleMicrotask(() => handler(pending));
  }
}

void _ensureChannel() {
  if (_channelInitialized) return;
  _channelInitialized = true;
  _channel.setMethodCallHandler((call) async {
    if (call.method == 'uploadFiles') {
      final paths =
          (call.arguments as List?)?.whereType<String>().toList() ??
          const <String>[];
      if (paths.isEmpty) return;
      final current = _handler;
      if (current != null) {
        current(paths);
      } else {
        _bufferedPaths.addAll(paths);
      }
    }
  });
}

Future<void> _installWindowsContextMenu() async {
  final exe = Platform.resolvedExecutable;
  const key = r'HKCU\Software\Classes\*\shell\FlashShare';
  await _run('reg', ['add', key, '/ve', '/d', 'Upload to Flash Share', '/f']);
  await _run('reg', ['add', key, '/v', 'Icon', '/d', '"$exe",0', '/f']);
  await _run('reg', [
    'add',
    '$key\\command',
    '/ve',
    '/d',
    '"$exe" --upload "%1"',
    '/f',
  ]);
}

Future<void> _installLinuxContextMenu() async {
  final exe = Platform.resolvedExecutable;
  final home = Platform.environment['HOME'];
  if (home == null || home.isEmpty) return;

  final script = '#!/bin/sh\nexec ${_shQuote(exe)} --upload "\$@"\n';
  for (final folder in [
    '$home/.local/share/nautilus/scripts',
    '$home/.local/share/nemo/scripts',
    '$home/.local/share/caja/scripts',
  ]) {
    try {
      final file = File('$folder/Upload to Flash Share');
      await file.parent.create(recursive: true);
      await file.writeAsString(script);
      await _run('chmod', ['+x', file.path]);
    } catch (_) {
      // File manager not installed / read-only home — ignore.
    }
  }

  try {
    final menu = File(
      '$home/.local/share/kio/servicemenus/upload-to-flash-share.desktop',
    );
    await menu.parent.create(recursive: true);
    final exec = _desktopExecQuote(exe);
    await menu.writeAsString('''[Desktop Entry]
Type=Service
MimeType=all/allfiles;
X-KDE-ServiceTypes=KonqPopupMenu/Plugin
Actions=uploadToFlashShare;

[Desktop Action uploadToFlashShare]
Name=Upload to Flash Share
Icon=flashshare
Exec=$exec --upload %F
''');
  } catch (_) {
    // KDE not present / read-only home — ignore.
  }
}

String _shQuote(String value) => "'${value.replaceAll("'", "'\\''")}'";

String _desktopExecQuote(String value) =>
    '"${value.replaceAll('\\', '\\\\').replaceAll('"', '\\"')}"';

Future<void> _run(String executable, List<String> arguments) async {
  try {
    await Process.run(executable, arguments, runInShell: false);
  } catch (_) {
    // Best-effort integration: never prevent the app from starting.
  }
}
