import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parasite_console/l10n/app_localizations.dart';
import 'package:parasite_console/locale_controller.dart';
import 'package:parasite_console/pages.dart';

import 'support/l10n_harness.dart';

const _channel = MethodChannel('com.rdcparasite.console/module');

/// Mocks the module channel for language reads/writes only; other methods stay unhandled.
void mockLanguageChannel({
  String? stored,
  bool failWrite = false,
  List<MethodCall>? calls,
}) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_channel, (call) async {
        calls?.add(call);
        switch (call.method) {
          case 'getLanguage':
            return stored;
          case 'setLanguage':
            if (failWrite) {
              throw PlatformException(code: 'LANGUAGE_WRITE');
            }
            return null;
        }
        return null;
      });
  addTearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('locale resolution', () {
    test('explicit choices map to their locales', () {
      expect(LocaleController.resolve('en', const []), const Locale('en'));
      expect(LocaleController.resolve('zh', const []), const Locale('zh'));
      expect(LocaleController.resolve('ja', const []), const Locale('ja'));
    });

    test('system follows a Chinese or Japanese device and falls back to English', () {
      expect(
        LocaleController.resolve('system', const [Locale('zh', 'CN')]),
        const Locale('zh'),
      );
      expect(
        LocaleController.resolve('system', const [Locale('ja', 'JP')]),
        const Locale('ja'),
      );
      expect(
        LocaleController.resolve('system', const [Locale('fr', 'FR')]),
        const Locale('en'),
      );
      expect(
        LocaleController.resolve('system', const [Locale('de'), Locale('ja')]),
        const Locale('ja'),
      );
    });

    test('unknown stored values fall back to English', () {
      expect(LocaleController.resolve('klingon', const []), const Locale('en'));
    });
  });

  group('locale controller', () {
    test('defaults to English when nothing is stored', () async {
      mockLanguageChannel();
      final controller = LocaleController();
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.choice, 'en');
      expect(controller.locale, const Locale('en'));
      expect(controller.l10n.settingsLanguageTitle, 'Language');
    });

    test('restores the stored choice', () async {
      mockLanguageChannel(stored: 'ja');
      final controller = LocaleController();
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.choice, 'ja');
      expect(controller.locale, const Locale('ja'));
      expect(controller.l10n.settingsLanguageTitle, '言語');
    });

    test('ignores a stored value outside the supported choices', () async {
      mockLanguageChannel(stored: 'fr');
      final controller = LocaleController();
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.choice, 'en');
    });

    test('select persists through the channel and repaints its strings', () async {
      final calls = <MethodCall>[];
      mockLanguageChannel(stored: 'en', calls: calls);
      final controller = LocaleController();
      addTearDown(controller.dispose);
      await controller.load();

      expect(await controller.select('zh'), isTrue);
      expect(controller.choice, 'zh');
      expect(controller.locale, const Locale('zh'));
      expect(controller.l10n.settingsLanguageTitle, '语言');
      expect(calls.last.method, 'setLanguage');
      expect(calls.last.arguments, {'language': 'zh'});
    });

    test('a failed write keeps the previous selection', () async {
      mockLanguageChannel(stored: 'en', failWrite: true);
      final controller = LocaleController();
      addTearDown(controller.dispose);
      await controller.load();

      expect(await controller.select('zh'), isFalse);
      expect(controller.choice, 'en');
      expect(controller.l10n.settingsLanguageTitle, 'Language');
    });

    test('selecting the current choice is a no-op success', () async {
      final calls = <MethodCall>[];
      mockLanguageChannel(stored: 'en', calls: calls);
      final controller = LocaleController();
      addTearDown(controller.dispose);
      await controller.load();
      expect(await controller.select('en'), isTrue);
      expect(calls.where((call) => call.method == 'setLanguage'), isEmpty);
    });

    test('choosing the system locale follows the device language', () async {
      mockLanguageChannel(stored: 'en');
      final controller = LocaleController();
      addTearDown(controller.dispose);
      await controller.load();
      final binding = TestWidgetsFlutterBinding.instance;
      addTearDown(binding.platformDispatcher.clearLocalesTestValue);
      binding.platformDispatcher.localesTestValue = const [Locale('ja', 'JP')];
      expect(await controller.select('system'), isTrue);
      expect(controller.locale, const Locale('ja'));
    });

    test('option labels are ordered English, Chinese, Japanese, system', () async {
      mockLanguageChannel(stored: 'en');
      final controller = LocaleController();
      addTearDown(controller.dispose);
      await controller.load();
      expect(
        controller.optionLabels().map((option) => option.value).toList(),
        ['en', 'zh', 'ja', 'system'],
      );
      expect(
        controller.optionLabels().map((option) => option.label).toList(),
        ['English', '中文', '日本語', 'Follow system'],
      );
    });
  });

  testWidgets('changing the choice repaints a localized MaterialApp', (tester) async {
    mockLanguageChannel(stored: 'en');
    pinLocale('en');
    await tester.pumpWidget(
      AnimatedBuilder(
        animation: localeController,
        builder: (context, _) => localizedApp(
          Builder(
            builder: (context) =>
                Text(AppLocalizations.of(context).settingsLanguageTitle),
          ),
          locale: localeController.locale,
        ),
      ),
    );
    expect(find.text('Language'), findsOneWidget);

    expect(await localeController.select('zh'), isTrue);
    await tester.pump();
    expect(find.text('语言'), findsOneWidget);
    expect(find.text('Language'), findsNothing);
  });

  testWidgets('settings exposes the language section in the required order', (
    tester,
  ) async {
    mockLanguageChannel(stored: 'en');
    pinLocale('en');
    await tester.pumpWidget(
      localizedApp(const SettingsPage(), locale: const Locale('en')),
    );
    await tester.pump();

    expect(find.text('Language'), findsWidgets);
    expect(find.text('English'), findsWidgets);

    await tester.tap(find.text('English').first);
    await tester.pumpAndSettle();
    final menu = tester
        .widgetList<CheckedPopupMenuItem<String>>(
          find.byType(CheckedPopupMenuItem<String>),
        )
        .toList();
    expect(
      menu.map((item) => item.value).toList(),
      ['en', 'zh', 'ja', 'system'],
      reason: 'option order must be English, Chinese, Japanese, follow system',
    );
  });
}
