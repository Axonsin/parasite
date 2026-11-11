import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parasite_console/input_focus.dart';
import 'package:parasite_console/main.dart';
import 'package:parasite_console/pages.dart';
import 'package:parasite_console/parasite.dart';
import 'support/l10n_harness.dart';

void main() {
  // The suite asserts the original Chinese copy; pin the controller too.
  setUp(() => pinLocale('zh'));
  const channel = MethodChannel('com.rdcparasite.console/module');
  final commands = <List<dynamic>>[];
  final snapshot = {
    'api': 4,
    'armed': false,
    'capabilities': {'compatibility': true},
    'config': {'active_target': 'com.example.game', 'trigger_wait': 90},
    'compatibility': {
      'package': 'com.example.game',
      'hook_policy': 'auto',
      'deployment_name': 'parasite',
    },
  };
  setUp(() {
    commands.clear();
    appState.state = ParasiteState.fromJson(snapshot);
    appState.busy = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getLanguage') return 'zh';
          if (call.method == 'setLanguage') return null;
          if (call.method == 'notificationState') return <String, dynamic>{};
          if (call.method == 'hasOverlayPermission' ||
              call.method == 'overlayRunning') {
            return false;
          }
          final arguments = call.arguments as Map;
          final args = arguments['args'] as List?;
          if (args != null) commands.add(args);
          return {
            'code': 0,
            'stdout': args?.first == 'status' ? jsonEncode(snapshot) : 'ok',
            'stderr': '',
          };
        });
  });
  tearDown(() {
    appState.state = null;
    appState.busy = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Future<void> show(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      localizedApp(
        Scaffold(
          body: AnimatedBuilder(
            animation: appState,
            builder: (_, _) => child is SettingsPage ? SettingsPage() : child,
          ),
        ),
        theme: ThemeData(platform: TargetPlatform.android),
        builder: (_, child) => InputFocusPolicy(child: child!),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> edit(WidgetTester tester) async {
    // The settings page has grown taller than the 800x600 test viewport (the language
    // section leads it), so its numeric fields are only built once the list scrolls.
    // The custom children the focus tests use render their fields immediately.
    if (find.byType(ListView).evaluate().isNotEmpty) {
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('trigger_wait')),
        250,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
    }
    final field = find.byType(TextField).first;
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    await tester.tap(field);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
  }

  void expectEnded(WidgetTester tester) {
    for (final field in tester.widgetList<EditableText>(
      find.byType(EditableText),
    )) {
      expect(field.focusNode.hasFocus, isFalse);
    }
    expect(tester.testTextInput.isVisible, isFalse);
  }

  for (final choose in [true, false]) {
    testWidgets(
      'popup ${choose ? 'selection' : 'dismissal'} does not restore input',
      (tester) async {
        await show(tester, const SettingsPage());
        await edit(tester);
        await tester.ensureVisible(find.text('触发方式'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('触发方式'));
        await tester.pumpAndSettle();
        expectEnded(tester);
        if (choose) {
          await tester.tap(
            find.ancestor(
              of: find.text('socket（模块里的 rdoc-trigger）').last,
              matching: find.byType(CheckedPopupMenuItem<String>),
            ),
          );
        } else {
          await tester.tapAt(const Offset(790, 590));
        }
        await tester.pumpAndSettle();
        expect(find.byType(CheckedPopupMenuItem<String>), findsNothing);
        // both numeric settings (trigger wait, layer log keep) stay mounted
        expect(find.byType(TextField), findsNWidgets(2));
        if (choose) {
          expect(commands, contains(equals(['set', 'trigger_mode', 'socket'])));
        }
        expectEnded(tester);
      },
    );
  }

  testWidgets('compatibility selection clears numeric input focus', (
    tester,
  ) async {
    await show(tester, const SettingsPage());
    await edit(tester);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('deployment_name')),
      300,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('deployment_name')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('deployment_name')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text('原始名称').last,
        matching: find.byType(CheckedPopupMenuItem<String>),
      ),
    );
    await tester.pumpAndSettle();
    expectEnded(tester);
  });

  testWidgets('numeric save ends editing even inside the field tap region', (
    tester,
  ) async {
    await show(tester, const SettingsPage());
    await edit(tester);
    await tester.tap(find.byTooltip('确定写入等待时间上限'));
    await tester.pumpAndSettle();
    expectEnded(tester);
  });

  testWidgets('switching tabs does not retain focus in the hidden page', (
    tester,
  ) async {
    var tab = 0;
    await show(
      tester,
      StatefulBuilder(
        builder: (context, setState) => Scaffold(
          body: IndexedStack(
            index: tab,
            children: const [TextField(), Text('第二页')],
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: tab,
            onDestinationSelected: (value) => setState(() => tab = value),
            destinations: const [
              NavigationDestination(icon: Icon(Icons.edit), label: '输入'),
              NavigationDestination(icon: Icon(Icons.settings), label: '设置'),
            ],
          ),
        ),
      ),
    );
    await edit(tester);
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    expectEnded(tester);
    await tester.tap(find.text('输入'));
    await tester.pumpAndSettle();
    expectEnded(tester);
    await edit(tester); // Returning still allows deliberate input.
  });

  testWidgets(
    'field transfer and selection remain usable; controls end editing',
    (tester) async {
      var toggled = false;
      await show(
        tester,
        StatefulBuilder(
          builder: (context, setState) => Column(
            children: [
              const TextField(),
              const TextField(),
              Switch(
                value: toggled,
                onChanged: (v) => setState(() => toggled = v),
              ),
              TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (context) => AlertDialog(
                    content: const TextField(autofocus: true),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('完成'),
                      ),
                    ],
                  ),
                ),
                child: const Text('打开搜索'),
              ),
            ],
          ),
        ),
      );
      await edit(tester);
      await tester.enterText(find.byType(TextField).first, 'draft');
      await tester.tap(find.byType(TextField).last);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).last)
            .focusNode
            .hasFocus,
        isTrue,
      );
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(toggled, isTrue);
      expectEnded(tester);
      await edit(tester);
      await tester.longPress(find.byType(TextField).first);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).first)
            .focusNode
            .hasFocus,
        isTrue,
      );
      await tester.tap(find.text('打开搜索'));
      await tester.pumpAndSettle();
      expect(
        tester.testTextInput.isVisible,
        isTrue,
      ); // Explicit autofocus in search.
      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();
      expectEnded(tester);
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).first)
            .controller
            .text,
        'draft',
      );
    },
  );
}
