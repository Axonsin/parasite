import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parasite_console/input_focus.dart';
import 'package:parasite_console/main.dart';
import 'package:parasite_console/pages.dart';
import 'package:parasite_console/parasite.dart';
import 'package:parasite_console/settings_widgets.dart';
import 'support/l10n_harness.dart';

void main() {
  // The suite asserts the original Chinese copy; pin the controller too.
  setUp(() => pinLocale('zh'));
  const channel = MethodChannel('com.rdcparasite.console/module');
  late Map<String, dynamic> snapshot;
  final commands = <List<dynamic>>[];
  var failWrite = false;
  var failScan = false;

  setUp(() {
    commands.clear();
    failWrite = false;
    failScan = false;
    snapshot = {
      'api': 4,
      'armed': false,
      'capabilities': {'compatibility': true, 'layer_sources': true},
      'layer_selection': {
        'source': 'bundled',
        'available': true,
        'features': {
          'prop_trigger': true,
          'overlay_control': true,
          'short_hook': true,
        },
        'deployments': <dynamic>[],
      },
      'config': {
        'active_target': 'com.example.very_long_game_package_name',
        'trigger_wait': 90,
        'layer_log_keep': 7,
        'force_debuggable': 1,
        'settings_gate': 1,
        'frida': 1,
        'frida_port_roll': 1,
        'agent': 1,
      },
      'frida': {'payload': true},
      'compatibility': {
        'package': 'com.example.very_long_game_package_name',
        'hook_policy': 'auto',
        'deployment_name': 'khronos',
        'frida_rename': '1',
        'frida_unhook': '20',
        'frida_preload': '',
        'deployed_file': '/data/app/very_long_package_path/lib/arm64/libVkLayer_khronos_validation.so',
        'runtime_hook': 'fallback',
      },
    };
    appState.state = ParasiteState.fromJson(snapshot);
    appState.busy = false;
    appState.captureFrames = 1;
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
          if (args?.first == 'layer' && args?[1] == 'scan') {
            if (failScan) {
              throw PlatformException(code: 'IO', message: 'scan unavailable');
            }
            return {
              'code': 0,
              'stdout': jsonEncode({'candidates': <dynamic>[]}),
              'stderr': '',
            };
          }
          if (args?.first == 'set') {
            if (failWrite) {
              return {'code': 1, 'stdout': '', 'stderr': 'write rejected'};
            }
            (snapshot['config'] as Map)[args![1]] = args[2];
          }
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
    appState.output = '';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Future<void> show(
    WidgetTester tester, {
    double scale = 1,
    bool dark = false,
  }) async {
    await tester.pumpWidget(
      localizedApp(
        Scaffold(
          body: AnimatedBuilder(
            animation: appState,
            builder: (_, _) => SettingsPage(),
          ),
        ),
        theme: dark
            ? ThemeData.dark(useMaterial3: true)
            : ThemeData(useMaterial3: true),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: InputFocusPolicy(child: child!),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> reach(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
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

  for (final dark in [false, true]) {
    testWidgets(
      'all fixed groups and long choices fit small large-text ${dark ? 'dark' : 'light'} settings',
      (tester) async {
        tester.view.physicalSize = const Size(320, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await show(tester, scale: 2, dark: dark);
        for (final title in [
          'RenderDoc',
          '截帧捕获',
          '目标应用兼容',
          '捕获层管理',
          '附加行为',
          'Frida',
          'Frida 兼容',
          '后台与通知',
          '应用信息',
        ]) {
          await reach(tester, find.text(title));
          expect(find.byType(ExpansionTile), findsNothing);
          expect(tester.takeException(), isNull);
        }
        // Menus with long option names must also remain readable at this scale.
        await tester.fling(find.byType(ListView), const Offset(0, 5000), 10000);
        await tester.pumpAndSettle();
        await reach(tester, find.byKey(const ValueKey('deployment_name')));
        await tester.tap(find.byKey(const ValueKey('deployment_name')));
        await tester.pumpAndSettle();
        expect(find.byType(CheckedPopupMenuItem<String>), findsNWidgets(4));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('RenderDoc and Frida controls occupy separate flat sections', (
    tester,
  ) async {
    await show(tester);
    final renderDoc = find.byKey(const ValueKey('renderdoc_section'));
    final frida = find.byKey(const ValueKey('frida_section'));
    final renderDocControls = <Finder>[
      find.byKey(const ValueKey('trigger_wait')),
      find.byKey(const ValueKey('hook_policy')),
      find.text('捕获层来源'),
      find.byKey(const ValueKey('force_debuggable')),
      find.byKey(const ValueKey('settings_gate')),
    ];
    for (final control in renderDocControls) {
      await reach(tester, control);
      expect(find.ancestor(of: control, matching: renderDoc), findsOneWidget);
      expect(find.ancestor(of: control, matching: frida), findsNothing);
      expect(
        find.ancestor(of: control, matching: find.byType(SettingsSection)),
        findsOneWidget,
      );
    }
    for (final key in ['frida', 'frida_port_roll']) {
      final control = find.byKey(ValueKey(key));
      await reach(tester, control);
      expect(find.ancestor(of: control, matching: renderDoc), findsNothing);
      expect(find.ancestor(of: control, matching: frida), findsOneWidget);
      expect(
        find.ancestor(of: control, matching: find.byType(SettingsSection)),
        findsOneWidget,
      );
    }
  });

  testWidgets(
    'Frida compatibility controls sit in the Frida section and save per target',
    (tester) async {
      const target = 'com.example.very_long_game_package_name';
      const unhookTitle = '加载后清除 Frida 留在 libc 的 hook（0 为关闭）';
      const preloadTitle = '加载 gadget 前预加载目标库';
      Finder field(String key) => find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byType(TextField),
      );
      Iterable<List<dynamic>> compatSets(String key) => commands.where(
        (args) => args.first == 'compat-set' && args[2] == key,
      );
      await show(tester);
      final renderDoc = find.byKey(const ValueKey('renderdoc_section'));
      final frida = find.byKey(const ValueKey('frida_section'));
      for (final key in ['frida_rename', 'frida_unhook', 'frida_preload']) {
        final control = find.byKey(ValueKey(key));
        await reach(tester, control);
        expect(find.ancestor(of: control, matching: renderDoc), findsNothing);
        expect(find.ancestor(of: control, matching: frida), findsOneWidget);
      }
      expect(compatSets('frida_rename'), isEmpty);

      await reach(tester, find.byKey(const ValueKey('frida_rename')));
      await tester.tap(find.byKey(const ValueKey('frida_rename')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.ancestor(
          of: find.text('关闭').last,
          matching: find.byType(CheckedPopupMenuItem<String>),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        compatSets('frida_rename'),
        contains(equals(['compat-set', target, 'frida_rename', '0'])),
      );

      // Both inputs save through their confirm button, and only valid values
      // ever reach the module.
      final unhook = field('frida_unhook');
      await reach(tester, unhook);
      await tester.enterText(unhook, '601');
      await tester.tap(find.byTooltip('确定$unhookTitle'));
      await tester.pumpAndSettle();
      expect(compatSets('frida_unhook'), isEmpty);
      expect(find.text('请输入 0-600 之间的秒数'), findsOneWidget);
      await tester.enterText(unhook, '30');
      await tester.tap(find.byTooltip('确定$unhookTitle'));
      await tester.pumpAndSettle();
      expect(
        compatSets('frida_unhook'),
        contains(equals(['compat-set', target, 'frida_unhook', '30'])),
      );

      final preload = field('frida_preload');
      await reach(tester, preload);
      await tester.enterText(preload, '../libbad.so');
      await tester.tap(find.byTooltip('确定$preloadTitle'));
      await tester.pumpAndSettle();
      expect(compatSets('frida_preload'), isEmpty);
      expect(
        find.text('只允许库文件名（字母、数字、. _ -），最长 128 个字符'),
        findsOneWidget,
      );
      await tester.enterText(preload, 'libmsaoaidauth.so');
      await tester.tap(find.byTooltip('确定$preloadTitle'));
      await tester.pumpAndSettle();
      expect(
        compatSets('frida_preload'),
        contains(equals(['compat-set', target, 'frida_preload', 'libmsaoaidauth.so'])),
      );

      // The module reads the file at the next arm, so the edits stay pending.
      expect(appState.compatPending(target), isTrue);
      expect(find.textContaining('兼容设置已修改'), findsWidgets);
    },
  );

  testWidgets(
    'switches send the existing 0/1 configuration keys and retain state on failure',
    (tester) async {
      await show(tester);
      for (final key in [
        'force_debuggable',
        'settings_gate',
        'frida',
        'frida_port_roll',
        'agent',
      ]) {
        final toggle = find.byKey(ValueKey(key));
        await reach(tester, toggle);
        final control = find.descendant(
          of: toggle,
          matching: find.byType(Switch),
        );
        await tester.tap(control);
        await tester.pumpAndSettle();
        expect(commands, contains(equals(['set', key, '0'])));
        expect(
          tester.widget<Switch>(control).value,
          isFalse,
          reason:
              '${appState.output}; ${appState.statusError}; ${snapshot['config']}',
        );
        await tester.tap(control);
        await tester.pumpAndSettle();
        expect(commands, contains(equals(['set', key, '1'])));
        expect(tester.widget<Switch>(control).value, isTrue);
      }
      failWrite = true;
      for (final key in ['frida', 'frida_port_roll', 'agent']) {
        final toggle = find.byKey(ValueKey(key));
        await reach(tester, toggle);
        final control = find.descendant(
          of: toggle,
          matching: find.byType(Switch),
        );
        await tester.tap(control);
        await tester.pumpAndSettle();
        expect(tester.widget<SettingsToggle>(toggle).value, isTrue);
        expect(appState.output, contains('write rejected'));
      }
    },
  );

  testWidgets(
    'numeric settings share a compact one-line control without save text',
    (tester) async {
      await show(tester);
      expect(find.text('保存等待时间'), findsNothing);
      expect(find.text('保存保留天数'), findsNothing);
      for (final (key, label, suffix) in [
        ('trigger_wait', '写入等待时间上限', '秒'),
        ('layer_log_keep', '层日志保留天数', '天'),
      ]) {
        final row = find.byKey(ValueKey(key));
        await reach(tester, row);
        final field = find.descendant(
          of: row,
          matching: find.byType(TextField),
        );
        final save = find.descendant(
          of: row,
          matching: find.byType(IconButton),
        );
        expect(field, findsOneWidget);
        expect(save, findsOneWidget);
        expect(tester.widget<TextField>(field).decoration!.suffixText, suffix);
        final labelTop = tester.getTopLeft(find.text(label)).dy;
        final fieldTop = tester.getTopLeft(field).dy;
        final saveTop = tester.getTopLeft(save).dy;
        expect((fieldTop - labelTop).abs(), lessThanOrEqualTo(12));
        expect((saveTop - fieldTop).abs(), lessThanOrEqualTo(12));
        expect(
          tester.getTopLeft(field).dx,
          greaterThan(tester.getTopLeft(find.text(label)).dx),
        );
        expect(
          tester.getTopLeft(save).dx,
          greaterThan(tester.getTopLeft(field).dx),
        );
      }
    },
  );

  testWidgets(
    'numeric draft survives refresh and offscreen scrolling, saves explicitly and survives rejection',
    (tester) async {
      await show(tester);
      // two numeric fields exist now: always scope to the trigger_wait one
      final waitField = find.descendant(
        of: find.byKey(const ValueKey('trigger_wait')),
        matching: find.byType(TextField),
      );
      await reach(tester, waitField);
      await tester.enterText(waitField, '123');
      (snapshot['config'] as Map)['trigger_wait'] = 120;
      await appState.refresh();
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(waitField).controller!.text, '123');
      await reach(tester, find.text('关于'));
      await tester.fling(find.byType(ListView), const Offset(0, 5000), 10000);
      await tester.pumpAndSettle();
      await reach(tester, waitField);
      expect(tester.widget<TextField>(waitField).controller!.text, '123');
      await reach(tester, find.byTooltip('确定写入等待时间上限'));
      await tester.tap(find.byTooltip('确定写入等待时间上限'));
      await tester.pumpAndSettle();
      expect(commands, contains(equals(['set', 'trigger_wait', '123'])));
      (snapshot['config'] as Map)['trigger_wait'] = 124;
      await appState.refresh();
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(waitField).controller!.text,
        '124',
        reason:
            '${appState.output}; ${appState.statusError}; ${appState.state?.triggerWait}',
      );
      failWrite = true;
      await tester.enterText(waitField, '999');
      await tester.tap(find.byTooltip('确定写入等待时间上限'));
      await tester.pumpAndSettle();
      expect(appState.output, contains('write rejected'));
      expect(tester.widget<TextField>(waitField).controller!.text, '999');
      expect(appState.state!.triggerWait, 124);
    },
  );

  testWidgets(
    'layer log keep row saves its own key and follows external changes',
    (tester) async {
      await show(tester);
      final keepField = find.descendant(
        of: find.byKey(const ValueKey('layer_log_keep')),
        matching: find.byType(TextField),
      );
      await reach(tester, keepField);
      expect(tester.widget<TextField>(keepField).controller!.text, '7');
      expect(tester.widget<TextField>(keepField).decoration!.suffixText, '天');
      await tester.enterText(keepField, '14');
      await reach(tester, find.byTooltip('确定层日志保留天数'));
      await tester.tap(find.byTooltip('确定层日志保留天数'));
      await tester.pumpAndSettle();
      expect(commands, contains(equals(['set', 'layer_log_keep', '14'])));
      expect(appState.state!.layerLogKeep, 14);
      (snapshot['config'] as Map)['layer_log_keep'] = 30;
      await appState.refresh();
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(keepField).controller!.text,
        '30',
        reason: '${appState.output}; ${appState.statusError}',
      );
    },
  );

  testWidgets(
    'unavailable module keeps notification settings and about reachable',
    (tester) async {
      appState.state = null;
      await show(tester);
      await reach(tester, find.textContaining('读不到模块状态'));
      expect(find.textContaining('读不到模块状态'), findsOneWidget);
      await reach(tester, find.text('关于'));
      expect(find.text('关于'), findsOneWidget);
    },
  );

  testWidgets('busy state prevents configuration writes', (tester) async {
    appState.busy = true;
    await show(tester);
    await reach(tester, find.byKey(const ValueKey('trigger_wait')));
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const ValueKey('trigger_wait')),
              matching: find.byType(TextField),
            ),
          )
          .enabled,
      isFalse,
    );
    for (final key in ['force_debuggable', 'frida', 'frida_port_roll']) {
      final toggle = find.byKey(ValueKey(key));
      await reach(tester, toggle);
      expect(tester.widget<SettingsToggle>(toggle).onChanged, isNull);
    }
    expect(commands, isEmpty);
  });

  testWidgets('armed state locks Frida port policy even when Frida is off', (
    tester,
  ) async {
    snapshot['armed'] = true;
    (snapshot['config'] as Map)['frida'] = 0;
    appState.state = ParasiteState.fromJson(snapshot);
    await show(tester);
    for (final key in ['frida', 'frida_port_roll']) {
      final toggle = find.byKey(ValueKey(key));
      await reach(tester, toggle);
      expect(tester.widget<SettingsToggle>(toggle).onChanged, isNull);
    }
    expect(commands, isEmpty);
  });

  testWidgets('switch accessibility associates its label with its state', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        localizedApp(
          Scaffold(
            body: SettingsToggle(
              label: '设置调试属性',
              description: '附加时设置',
              value: true,
              onChanged: (_) {},
            ),
          ),
        ),
      );
      expect(
        tester.getSemantics(find.byType(Switch)),
        isSemantics(
          label: '设置调试属性\n附加时设置',
          hasToggledState: true,
          isToggled: true,
          hasEnabledState: true,
          isEnabled: true,
        ),
      );
    } finally {
      semantics.dispose();
    }
  });
  testWidgets('layer scan failure is retryable and always resets the spinner', (
    tester,
  ) async {
    failScan = true;
    (snapshot['layer_selection'] as Map)['source'] = 'extended';
    appState.state = ParasiteState.fromJson(snapshot);
    await show(tester);
    await reach(tester, find.text('扫描 RenderDocCmd'));
    await Scrollable.ensureVisible(
      tester.element(find.text('扫描 RenderDocCmd')),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('扫描 RenderDocCmd'));
    await tester.pumpAndSettle();
    expect(find.textContaining('扫描失败，可重试'), findsOneWidget);
    expect(find.text('扫描中…'), findsNothing);
    failScan = false;
    await tester.tap(find.text('扫描 RenderDocCmd'));
    await tester.pumpAndSettle();
    expect(
      commands.where((c) => c.first == 'layer' && c[1] == 'scan').length,
      2,
    );
    expect(find.textContaining('扫描失败，可重试'), findsNothing);
  });

  testWidgets(
    'extended disables fork controls while preserving configured preferences',
    (tester) async {
      snapshot['layer_selection'] = {
        'source': 'extended',
        'available': true,
        'features': {
          'prop_trigger': false,
          'overlay_control': false,
          'short_hook': false,
        },
        'effective_trigger_mode': 'socket',
        'deployments': <dynamic>[],
      };
      (snapshot['config'] as Map)['trigger_mode'] = 'prop';
      (snapshot['config'] as Map)['overlay'] = '0';
      appState.state = ParasiteState.fromJson(snapshot);
      await show(tester);
      await reach(tester, find.text('触发方式'));
      final choices = tester.widgetList<SettingsChoice>(
        find.byType(SettingsChoice),
      );
      final trigger = choices.firstWhere((w) => w.label == '触发方式');
      expect(trigger.value, 'prop');
      expect(trigger.disabledValues, contains('prop'));
      final overlay = choices.firstWhere((w) => w.label == '层内文字显示');
      expect(overlay.value, '0');
      expect(overlay.enabled, isFalse);
      expect(appState.state!.effectiveTriggerMode, 'socket');
      expect(commands, isEmpty);
    },
  );

  testWidgets(
    'armed source choice is disabled and actual deployment is displayed',
    (tester) async {
      snapshot['armed'] = true;
      (snapshot['layer_selection'] as Map)['deployments'] = [
        {
          'target': 'com.example.game',
          'source': 'bundled',
          'package': '',
          'version': 'fork',
          'sha256': 'actual-hash',
        },
      ];
      appState.state = ParasiteState.fromJson(snapshot);
      await show(tester);
      await reach(tester, find.text('捕获层来源'));
      final source = tester
          .widgetList<SettingsChoice>(find.byType(SettingsChoice))
          .firstWhere((w) => w.label == '捕获层来源');
      expect(source.enabled, isFalse);
      await reach(tester, find.text('实际已投送 · com.example.game'));
      expect(find.textContaining('actual-hash'), findsOneWidget);
      expect(commands, isEmpty);
    },
  );

  testWidgets(
    'external missing warning allows retry without enabling unsupported features',
    (tester) async {
      snapshot['layer_selection'] = {
        'source': 'extended',
        'available': false,
        'reason': '所选 RenderDocCmd 未安装',
        'features': <String, bool>{},
        'deployments': <dynamic>[],
      };
      appState.state = ParasiteState.fromJson(snapshot);
      await show(tester);
      await reach(tester, find.text('未扫描到可使用的 SO'));
      expect(find.text('所选 RenderDocCmd 未安装'), findsOneWidget);
      expect(appState.state!.layerFeature('short_hook'), isFalse);
    },
  );
}
