import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parasite_console/main.dart';
import 'package:parasite_console/parasite.dart';
import 'support/l10n_harness.dart';

void main() {
  // The suite asserts the original Chinese copy; pin the controller too.
  setUp(() => pinLocale('zh'));
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.rdcparasite.console/module');
  final entries = [
    {'package': 'com.rdcparasite.console', 'label': 'Parasite', 'uid': 1},
    {'package': 'com.example.game', 'label': '目标游戏', 'uid': 2},
  ];

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    appState.state = null;
    appState.apps = const [];
    appState.busy = false;
  });

  test(
    'opening the picker again refreshes a previously restricted app list',
    () async {
      var queries = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'getLanguage') return 'zh';
            if (call.method == 'setLanguage') return null;
            expect(call.method, 'listApps');
            return ++queries == 1 ? entries.take(1).toList() : entries;
          });
      final model = AppState();
      await model.loadApps();
      expect(model.apps.single.package, 'com.rdcparasite.console');
      await model.loadApps();
      expect(model.apps.map((a) => a.package), contains('com.example.game'));
      expect(queries, 2);
      model.dispose();
    },
  );

  testWidgets(
    'picker searches application labels and case-insensitive package names',
    (tester) async {
      await tester.pumpWidget(
        localizedApp(
          Scaffold(
            body: TargetPicker(
              apps: entries.map(AppEntry.fromMap).toList(),
              current: 'com.example.game',
            ),
          ),
        ),
      );
      expect(find.text('Parasite'), findsOneWidget);
      expect(find.text('目标游戏'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '目标');
      await tester.pump();
      expect(find.text('目标游戏'), findsOneWidget);
      expect(find.text('Parasite'), findsNothing);
      await tester.enterText(find.byType(TextField), 'COM.EXAMPLE.GAME');
      await tester.pump();
      expect(find.text('目标游戏'), findsOneWidget);
      expect(find.text('com.example.game'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'missing.application');
      await tester.pump();
      expect(find.text('没有匹配的应用'), findsOneWidget);
    },
  );

  testWidgets(
    'list failure is visible and does not present the stale cached picker',
    (tester) async {
      appState.state = ParasiteState.fromJson({
        'api': 4,
        'armed': false,
        'targets': [
          {'package': 'com.example.game', 'installed': true},
        ],
      });
      appState.apps = entries.take(1).map(AppEntry.fromMap).toList();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'getLanguage') return 'zh';
            if (call.method == 'setLanguage') return null;
            throw PlatformException(code: 'APP_LIST', message: 'query failed');
          });
      await tester.pumpWidget(localizedApp(Scaffold(body: ControlPage())));
      await tester.tap(find.text('选择应用'));
      await tester.pumpAndSettle();
      expect(find.textContaining('读取应用列表失败'), findsOneWidget);
      expect(find.byType(TargetPicker), findsNothing);
    },
  );
}
