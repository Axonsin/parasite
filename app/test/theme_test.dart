import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parasite_console/main.dart';
import 'package:parasite_console/theme_controller.dart';
import 'support/l10n_harness.dart';

void main() {
  // The suite asserts the original Chinese copy; pin the controller too.
  setUp(() => pinLocale('zh'));
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.rdcparasite.console/module');
  String? stored;
  var failWrite = false;
  var failRead = false;
  final writes = <String>[];

  setUp(() async {
    stored = null;
    failWrite = false;
    failRead = false;
    writes.clear();
    appState.state = null;
    appState.busy = false;
    appState.output = '';
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getLanguage') return 'zh';
      if (call.method == 'setLanguage') return null;
      switch (call.method) {
        case 'getThemeMode':
          if (failRead) throw PlatformException(code: 'THEME_READ');
          return stored;
        case 'setThemeMode':
          if (failWrite) throw PlatformException(code: 'THEME_WRITE');
          stored = (call.arguments as Map)['mode'] as String;
          writes.add(stored!);
          return null;
        case 'hasOverlayPermission':
        case 'overlayRunning':
          return false;
        case 'notificationState':
          return <String, dynamic>{};
        case 'exec':
          return {'code': 1, 'stdout': '', 'stderr': 'Module unavailable'};
      }
      return null;
    });
    for (final name in ['overlay', 'progress']) {
      messenger.setMockMethodCallHandler(
        MethodChannel('com.rdcparasite.console/$name'),
        (_) async => null,
      );
    }
    await themeController.load();
  });

  tearDown(() {
    appState.busy = false;
    appState.output = '';
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, null);
    for (final name in ['overlay', 'progress']) {
      messenger.setMockMethodCallHandler(
        MethodChannel('com.rdcparasite.console/$name'),
        null,
      );
    }
  });

  test(
    'missing, invalid and unreadable preferences default to system',
    () async {
      final controller = ThemeController();
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.mode, ThemeMode.system);
      stored = 'invalid';
      await controller.load();
      expect(controller.mode, ThemeMode.system);
      stored = 'dark';
      failRead = true;
      await controller.load();
      expect(controller.mode, ThemeMode.system);
    },
  );

  test('all selections survive controller recreation', () async {
    for (final mode in [ThemeMode.light, ThemeMode.dark, ThemeMode.system]) {
      expect(await themeController.select(mode), isTrue);
      final restored = ThemeController();
      await restored.load();
      expect(restored.mode, mode);
      restored.dispose();
    }
    expect(writes, ['light', 'dark', 'system']);
  });

  Future<void> openSettings(WidgetTester tester) async {
    await tester.pumpWidget(const ConsoleApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String label) async {
    await tester.tap(find.text('主题模式'));
    // Busy operation indicators animate continuously, so wait only for the menu.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<String>, label));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Brightness brightness(WidgetTester tester) =>
      Theme.of(tester.element(find.text('主题模式'))).brightness;

  testWidgets(
    'theme switches with no module while busy and preserves navigation and output',
    (tester) async {
      await openSettings(tester);
      appState.busy = true;
      appState.output = '保留操作结果';
      for (final choice in {
        '浅色': Brightness.light,
        '深色': Brightness.dark,
      }.entries) {
        await choose(tester, choice.key);
        expect(brightness(tester), choice.value);
        expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar))
              .selectedIndex,
          2,
        );
        expect(appState.output, '保留操作结果');
        expect(appState.busy, isTrue);
        expect(appState.state, isNull);
      }
      await choose(tester, '跟随系统');
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.system,
      );
      expect(writes, ['light', 'dark', 'system']);
    },
  );

  testWidgets(
    'system mode follows platform brightness and explicit mode overrides it',
    (tester) async {
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      await openSettings(tester);
      expect(brightness(tester), Brightness.light);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      expect(brightness(tester), Brightness.dark);
      await choose(tester, '浅色');
      expect(brightness(tester), Brightness.light);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      await choose(tester, '深色');
      expect(brightness(tester), Brightness.dark);
    },
  );

  testWidgets('failed save keeps previous selection and shows feedback', (
    tester,
  ) async {
    await themeController.select(ThemeMode.light);
    await openSettings(tester);
    failWrite = true;
    await choose(tester, '深色');
    expect(themeController.mode, ThemeMode.light);
    expect(stored, 'light');
    expect(brightness(tester), Brightness.light);
    expect(find.text('主题保存失败，请重试'), findsOneWidget);
    failWrite = false;
    await choose(tester, '深色');
    expect(themeController.mode, ThemeMode.dark);
  });
}
