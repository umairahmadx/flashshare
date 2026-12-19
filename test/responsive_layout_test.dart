import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flashshare/api/storage_client.dart';
import 'package:flashshare/logs/log_store.dart';
import 'package:flashshare/models.dart';
import 'package:flashshare/storage/history_store.dart';
import 'package:flashshare/ui/history_screen.dart';
import 'package:flashshare/ui/home_page.dart';
import 'package:flashshare/ui/settings_store.dart';
import 'package:flashshare/ui/settings_tab.dart';
import 'package:flashshare/ui/theme.dart';
import 'package:flashshare/upload/upload_engine.dart';

class _FakeClient implements StorageClient {
  @override
  Future<Map<String, dynamic>> bandwidthStatus() async => {
    'success': true,
    'authenticated': false,
    'used_gb': 0,
    'limit_gb': 100,
  };

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

HistoryEntry _entry(String id, String filename) => HistoryEntry(
  id: id,
  url: 'https://storage.to/dl/$id',
  filename: filename,
  size: 2048,
  expiresAt: null,
  ownerToken: 'tok',
  kind: 'file',
  createdAt: DateTime.now()
      .subtract(const Duration(hours: 2))
      .millisecondsSinceEpoch,
  locked: false,
);

void _setSurface(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<Widget> _home(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  LogStore.resetForTest();
  final logs = await LogStore.create();
  final store = await HistoryStore.create();
  await store.add(_entry('a', 'notes.txt'));
  final settings = await SettingsStore.create();
  final engine = UploadEngine(_FakeClient(), store, Dio());
  return MaterialApp(
    theme: buildTheme(Brightness.light),
    home: HomePage(
      store: store,
      settings: settings,
      engine: engine,
      logs: logs,
      onThemeMode: (_) {},
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // HomePage wires the Android share-intent plugin; stub its channels so
    // widget tests do not report missing-plugin errors.
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('receive_sharing_intent/messages'),
      (call) async => <dynamic>[],
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('receive_sharing_intent/events-media'),
      (call) async => null,
    );
  });

  testWidgets('desktop uses side navigation and two-column Send workspace', (
    tester,
  ) async {
    _setSurface(tester, const Size(1440, 900));
    await tester.pumpWidget(await _home(tester));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('WORKSPACE'), findsOneWidget);
    expect(find.text('Send files'), findsOneWidget);
    expect(find.text('Choose files to share'), findsOneWidget);
    expect(find.text('RECENT SHARES'), findsOneWidget);
    expect(find.byType(BottomNav), findsNothing);

    // Highlight cards have a uniform fixed height.
    final highlightHeights = [
      'highlight-No account needed',
      'highlight-Private by choice',
      'highlight-Direct uploads',
    ].map((k) => tester.getSize(find.byKey(ValueKey(k))).height).toList();
    expect(highlightHeights.toSet(), hasLength(1));
    expect(highlightHeights.first, closeTo(96, 0.1));

    // The upload and recent panes sit side by side, not stacked.
    final drop = tester.getTopLeft(find.text('Choose files to share'));
    final recent = tester.getTopLeft(find.text('RECENT SHARES'));
    expect(drop.dx, lessThan(recent.dx));
    expect(drop.dy, lessThan(recent.dy + 80));

    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('Search shares'), findsOneWidget);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('APPEARANCE'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tablet landscape switches to the compact icon rail', (
    tester,
  ) async {
    _setSurface(tester, const Size(720, 400));
    await tester.pumpWidget(await _home(tester));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(BottomNav), findsNothing);
    expect(find.text('Send files'), findsOneWidget);
    expect(find.text('Choose files to share'), findsOneWidget);
    // Compact rail: no full-width workspace label.
    expect(find.text('WORKSPACE'), findsNothing);
  });

  testWidgets('phone keeps bottom tabs and the compact layout', (tester) async {
    _setSurface(tester, const Size(390, 844));
    await tester.pumpWidget(await _home(tester));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(BottomNav), findsOneWidget);
    expect(find.text('Send files'), findsNothing);
    expect(find.text('Choose files to share'), findsOneWidget);
  });

  testWidgets('small landscape phone does not overflow', (tester) async {
    _setSurface(tester, const Size(640, 360));
    await tester.pumpWidget(await _home(tester));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Choose files to share'), findsOneWidget);
  });

  testWidgets('desktop History shows the wrapped toolbar and compact cards', (
    tester,
  ) async {
    _setSurface(tester, const Size(1440, 900));
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: HistoryScreen(
            entries: [_entry('a', 'notes.txt'), _entry('b', 'budget.csv')],
            onCopy: (_) => taps++,
            onShare: (_) {},
            onQr: (_) {},
            onEditOptions: (_) {},
            onDelete: (_) {},
            onPick: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Search shares'), findsOneWidget);
    expect(find.text('notes.txt'), findsOneWidget);

    // Filter pills must shrink-wrap inside the Wrap (not stretch full-width).
    final allPill = find.ancestor(
      of: find.text('ALL'),
      matching: find.byType(Container),
    );
    expect(tester.getSize(allPill.first).width, lessThan(120));
    expect(
      tester.getTopLeft(find.text('ALL')).dy,
      closeTo(tester.getTopLeft(find.text('FILES')).dy, 1),
    );

    await tester.tap(find.text('COPY').first);
    await tester.pumpAndSettle();
    expect(taps, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop Settings lays sections out in two columns', (
    tester,
  ) async {
    _setSurface(tester, const Size(1440, 900));
    SharedPreferences.setMockInitialValues({});
    final settings = await SettingsStore.create();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: SettingsTab(
            store: settings,
            client: _FakeClient(),
            onChanged: (_) {},
            onOpenLogs: () {},
            logCount: 2,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final appearance = tester.getTopLeft(find.text('APPEARANCE'));
    final usage = tester.getTopLeft(find.text('USAGE'));
    expect(usage.dx, greaterThan(appearance.dx));
    expect(usage.dy, closeTo(appearance.dy, 4));
  });
}
