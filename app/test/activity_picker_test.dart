import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parasite_console/activity_picker.dart';
import 'support/l10n_harness.dart';

void main() {
  // The suite asserts the original Chinese copy; pin the controller too.
  setUp(() => pinLocale('zh'));
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.rdcparasite.console/module');
  const pkg = 'com.example.game';
  late Future<List<Map<String, dynamic>>> Function() scan;
  Map<String, dynamic> entry(String name, {bool enabled = true}) => {
    'component': '$pkg/$name',
    'name': name,
    'enabled': enabled,
    'exported': name.endsWith('Main'),
    'alias': false,
  };
  setUp(() {
    scan = () async => [
      entry('$pkg.Internal'),
      entry('$pkg.Main'),
      entry('$pkg.Disabled', enabled: false),
    ];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getLanguage') return 'zh';
          if (call.method == 'setLanguage') return null;
          expect(call.method, 'listActivities');
          expect(call.arguments, {'package': pkg});
          return scan();
        });
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );

  Future<void> open(
    WidgetTester tester, {
    ValueChanged<String?>? onSelected,
  }) async {
    await tester.pumpWidget(
      localizedApp(
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => onSelected?.call(
                await showActivityPicker(
                  context,
                  package: pkg,
                  defaultActivity: '$pkg/.Main',
                  selectedActivity: '',
                ),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    // Keep a callback even when the result is unneeded (null-aware call skips argument evaluation).
    await tester.tap(find.text('打开'));
    await tester.pump();
  }

  testWidgets(
    'default first, internal entries searchable, disabled entries not selectable',
    (tester) async {
      String? result;
      await open(tester, onSelected: (value) => result = value);
      await tester.pumpAndSettle();
      final tiles = tester.widgetList<ListTile>(find.byType(ListTile)).toList();
      expect((tiles.first.title as Text).data, 'Main');
      expect(tiles.last.onTap, isNull);
      await tester.enterText(find.byType(TextField), 'INTERNAL');
      await tester.pump();
      expect(find.text('Main'), findsNothing);
      await tester.tap(find.text('Internal'));
      await tester.pumpAndSettle();
      expect(result, '$pkg/$pkg.Internal');
    },
  );

  testWidgets('scan errors can retry, empty search does not dismiss', (
    tester,
  ) async {
    scan = () async =>
        throw PlatformException(code: 'SCAN', message: 'unavailable');
    await open(tester, onSelected: (_) {});
    await tester.pumpAndSettle();
    expect(find.textContaining('读取 Activity 失败'), findsOneWidget);
    scan = () async => [];
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('未找到 Activity'), findsOneWidget);
  });

  testWidgets('dismissing while scanning ignores the late response', (
    tester,
  ) async {
    final pending = Completer<List<Map<String, dynamic>>>();
    scan = () => pending.future;
    await open(tester, onSelected: (_) {});
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('正在扫描 Activity…'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    pending.complete([entry('$pkg.Main')]);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('打开'), findsOneWidget);
  });

  testWidgets(
    'compact dialog fits narrow screen with keyboard and large text',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(tester, onSelected: (_) {});
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('打开'), findsOneWidget);
    },
  );
}
