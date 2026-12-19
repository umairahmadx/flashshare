import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flashshare/api/api_config.dart';
import 'package:flashshare/api/logging_interceptor.dart';
import 'package:flashshare/api/storage_client.dart';
import 'package:flashshare/files/app_file.dart';
import 'package:flashshare/logs/log_store.dart';
import 'package:flashshare/platform/desktop_integration.dart';
import 'package:flashshare/storage/history_store.dart';
import 'package:flashshare/ui/home_page.dart';
import 'package:flashshare/ui/settings_store.dart';
import 'package:flashshare/ui/theme.dart';
import 'package:flashshare/upload/background_service.dart';
import 'package:flashshare/upload/upload_engine.dart';

ThemeMode _modeFrom(String s) => switch (s) {
  'light' => ThemeMode.light,
  'dark' => ThemeMode.dark,
  _ => ThemeMode.system,
};

// Global backstop: an uncaught error in a release build otherwise terminates
// the whole process (the "app exits to home screen" symptom). Report it and
// keep the app alive instead. Everything lands in the in-app log screen too.
void _reportError(Object error, StackTrace? stack) {
  LogStore.instanceOrNull?.error(
    'Unhandled: $error',
    stack: stack,
    source: 'app',
  );
  // ignore: avoid_print
  print('[flashshare] uncaught error: $error\n$stack');
}

void main(List<String> args) {
  runZonedGuarded(() {
    WidgetsFlutterBinding.ensureInitialized();

    // Catch framework errors (e.g. during build/layout) with their full
    // details, so an overflow or a bad setState is readable in the log screen.
    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      LogStore.instanceOrNull?.recordFlutterError(
        details,
        context: details.context?.toDescription(),
      );
      _reportError(details.exception, details.stack);
    };
    // Catch async/zone errors that escape everything else.
    PlatformDispatcher.instance.onError = (error, stack) {
      _reportError(error, stack);
      return true; // handled — do not terminate the app.
    };

    // Startup failures (bad prefs, plugin init) must surface, not vanish
    // into an unhandled future that leaves a black screen.
    _startApp(args);
  }, _reportError);
}

/// Extracts existing file paths passed as `--upload <path...>` or
/// `--upload=<path>` by OS context-menu / share integrations.
List<String> parseUploadArgs(List<String> args) {
  final paths = <String>[];
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--upload') {
      while (i + 1 < args.length && !args[i + 1].startsWith('--')) {
        i++;
        paths.add(args[i]);
      }
    } else if (arg.startsWith('--upload=')) {
      paths.add(arg.substring('--upload='.length));
    }
  }
  return paths.where((p) => p.isNotEmpty && fileExists(p)).toList();
}

Future<void> _startApp(List<String> args) async {
  // The log is created first: a startup failure in prefs or a plugin is exactly
  // the kind of bug that would otherwise be invisible (a black screen, no log).
  LogStore? logs;
  try {
    logs = await LogStore.create();
  } catch (e, st) {
    _reportError(e, st);
    runApp(_StartupErrorApp(message: 'Could not initialize logs: $e'));
    return;
  }
  try {
    final store = await HistoryStore.create();
    final settings = await SettingsStore.create();
    final token = await store.getVisitorToken();
    final initialMode = _modeFrom(settings.themeMode);
    final apiBase = defaultApiBaseUrl();
    logs.info(
      'App started — ${kIsWeb ? 'web' : defaultTargetPlatform.name}, '
      'api=$apiBase, theme=${initialMode.name}, history=${store.getAll().length}',
      source: 'app',
    );
    final apiDio = Dio(
      BaseOptions(
        baseUrl: apiBase,
        validateStatus: (_) => true,
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 30),
        sendTimeout: const Duration(seconds: 30),
      ),
    )..interceptors.add(LogStoreInterceptor(source: 'api'));
    final client = HttpStorageClient(apiDio, token, baseUrl: apiBase);
    // R2 gets the interceptor too: a failed PUT to a presigned URL is the most
    // common upload failure and used to be invisible in the log.
    final r2Dio = Dio(BaseOptions(validateStatus: (_) => true))
      ..interceptors.add(LogStoreInterceptor(source: 'r2'));
    final engine = UploadEngine(client, store, r2Dio);
    await configureBackgroundService();
    try {
      await installDesktopIntegration();
    } catch (e) {
      logs.warning('Desktop context-menu setup failed: $e', source: 'app');
    }
    final initialUploads = parseUploadArgs(args);
    if (initialUploads.isNotEmpty) {
      logs.info(
        'Startup upload request for ${initialUploads.length} file(s)',
        source: 'desktop',
      );
    }
    engine.onIdle = stopUploadService;
    runApp(
      FlashShareApp(
        store: store,
        settings: settings,
        engine: engine,
        logs: logs,
        initialMode: initialMode,
        initialUploadPaths: initialUploads,
      ),
    );
  } catch (e, st) {
    logs.error('Startup failed: $e', stack: st, source: 'app');
    FlutterError.onError?.call(
      FlutterErrorDetails(
        exception: e,
        stack: st,
        library: 'flashshare startup',
      ),
    );
    _reportError(e, st);
    runApp(_StartupErrorApp(message: 'Startup failed: $e'));
  }
}

/// Visible failure screen instead of a silent black window when startup fails.
class _StartupErrorApp extends StatelessWidget {
  final String message;
  const _StartupErrorApp({required this.message});

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: SelectableText(
            'Flash Share could not start.\n\n$message',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    ),
  );
}

class FlashShareApp extends StatefulWidget {
  final HistoryStore store;
  final SettingsStore settings;
  final UploadEngine engine;
  final LogStore logs;
  final ThemeMode initialMode;
  final List<String> initialUploadPaths;
  const FlashShareApp({
    super.key,
    required this.store,
    required this.settings,
    required this.engine,
    required this.logs,
    required this.initialMode,
    this.initialUploadPaths = const [],
  });

  @override
  State<FlashShareApp> createState() => _FlashShareAppState();
}

class _FlashShareAppState extends State<FlashShareApp>
    with WidgetsBindingObserver {
  late ThemeMode _mode;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Lifecycle transitions are where "it closed itself" bugs live — record them.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    AppLog.debug('lifecycle → ${state.name}', source: 'app');
    if (state == AppLifecycleState.paused) unawaited(widget.logs.flush());
  }

  void _setMode(ThemeMode mode) {
    AppLog.info('Theme mode → ${mode.name}', source: 'ui.settings');
    setState(() => _mode = mode);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Flash Share',
    theme: buildTheme(Brightness.light),
    darkTheme: buildTheme(Brightness.dark),
    themeMode: _mode,
    home: HomePage(
      store: widget.store,
      settings: widget.settings,
      engine: widget.engine,
      logs: widget.logs,
      onThemeMode: _setMode,
      initialUploadPaths: widget.initialUploadPaths,
    ),
  );
}
