import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parasite_console/launch_activity.dart';
import 'package:parasite_console/main.dart';
import 'package:parasite_console/parasite.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.rdcparasite.console/module');
  const a = 'com.example.a';
  const b = 'com.example.b';
  late Map<String, String> profiles;
  late Map<String, String> arguments;
  late Map<String, bool> argumentsEnabled;
  late List<List<String>> commands;
  late String active;
  late bool armed;
  Future<Map<String, dynamic>> Function(String)? read;
  bool supported = true;

  Map<String, dynamic> info(String package) => {
    'package': package,
    'default_activity': '$package/com.engine.DefaultActivity',
    'override_activity': profiles[package] ?? '',
    'warning': '',
    'extra_arguments': arguments[package] ?? '',
    'extra_arguments_supported': true,
    'extra_arguments_toggle_supported': true,
    'extra_arguments_enabled': argumentsEnabled[package] == true ? 1 : 0,
  };
  Map<String, dynamic> snapshot() => {
    'api': 3,
    'capabilities': {'launch_profiles': supported},
    'config': {'targets': '$a $b', 'active_target': active},
    'armed': armed,
    'targets': [
      {'package': a, 'installed': true},
      {'package': b, 'installed': true},
    ],
  };
  Map<String, dynamic> reply(Object value) => {
    'code': 0,
    'stdout': value is String ? value : jsonEncode(value),
    'stderr': '',
  };

  setUp(() {
    active = a;
    armed = false;
    supported = true;
    read = null;
    profiles = {};
    arguments = {};
    argumentsEnabled = {};
    commands = [];
    appState.busy = false;
    appState.apps = const [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'listActivities') {
            final package = (call.arguments as Map)['package'] as String;
            return [
              {
                'component': '$package/com.engine.OtherActivity',
                'name': 'com.engine.OtherActivity',
                'enabled': true,
                'exported': false,
                'alias': false,
              },
            ];
          }
          if (call.method == 'listApps') {
            return [
              {'package': a, 'label': '游戏 A', 'uid': 1},
              {'package': b, 'label': '游戏 B', 'uid': 2},
            ];
          }
          if (call.method == 'notificationState') return <String, dynamic>{};
          if (call.method == 'hasOverlayPermission' ||
              call.method == 'overlayRunning') {
            return false;
          }
          final args = call.arguments as Map;
          final command = args['args'] == null
              ? [args['cmd'] as String]
              : List<String>.from(args['args'] as List);
          commands.add(command);
          switch (command.first) {
            case 'launch-info':
              return reply(
                await (read?.call(command[1]) ??
                    Future.value(info(command[1]))),
              );
            case 'launch-set':
              profiles[command[1]] = command[2];
              if (command.length > 3) arguments[command[1]] = command[3];
              if (command.length > 4) {
                argumentsEnabled[command[1]] = command[4] == '1';
              }
              return reply('saved');
            case 'select-target':
              active = command[1];
              return reply('selected');
            case 'status':
              return reply(snapshot());
            default:
              return reply('ok');
          }
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    appState.state = null;
    appState.apps = const [];
    appState.busy = false;
  });

  Future<void> editor(
    WidgetTester tester, {
    String package = a,
    GlobalKey<LaunchActivityEditorState>? editorKey,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LaunchActivityEditor(
            key: editorKey,
            package: package,
            supported: supported,
            busy: false,
            onSave: Parasite.setLaunchActivity,
          ),
        ),
      ),
    );
  }

  TextField field(WidgetTester tester) =>
      tester.widget<TextField>(find.byKey(const ValueKey('launch-activity')));

  testWidgets(
    'extra arguments save with activity, remain per app and can be cleared',
    (tester) async {
      const extra = '--es mode "test value" --ez debug true';
      final input = find.byKey(const ValueKey('launch-extra-arguments'));
      await editor(tester);
      await tester.pumpAndSettle();
      expect(input, findsNothing);
      await tester.tap(
        find.byKey(const ValueKey('use-launch-extra-arguments')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(input, extra);
      await tester.pump();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(arguments[a], extra);
      await editor(tester, package: b);
      await tester.pumpAndSettle();
      expect(input, findsNothing);
      await editor(tester);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(input).controller!.text, extra);
      await tester.tap(
        find.byKey(const ValueKey('use-launch-extra-arguments')),
      );
      await tester.pumpAndSettle();
      expect(input, findsNothing);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(argumentsEnabled[a], false);
      expect(arguments[a], extra);
      await tester.tap(
        find.byKey(const ValueKey('use-launch-extra-arguments')),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(input).controller!.text, extra);
      await tester.enterText(input, '');
      await tester.pump();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(arguments[a], '');
    },
  );

  testWidgets(
    'picker fills draft without saving; closing preserves existing draft',
    (tester) async {
      await editor(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('选择启动 Activity'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('activity-picker-backdrop')),
        findsOneWidget,
      );
      await tester.tap(find.text('OtherActivity'));
      await tester.pumpAndSettle();
      expect(field(tester).controller!.text, '$a/com.engine.OtherActivity');
      expect(commands.where((c) => c.first == 'launch-set'), isEmpty);
      await tester.tap(find.byTooltip('选择启动 Activity'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      expect(field(tester).controller!.text, '$a/com.engine.OtherActivity');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(profiles[a], '$a/com.engine.OtherActivity');
    },
  );

  testWidgets(
    'actual default is a hint; save, isolate profiles and restore automatic',
    (tester) async {
      await editor(tester);
      await tester.pumpAndSettle();
      expect(field(tester).controller!.text, '');
      expect(
        field(tester).decoration!.hintText,
        '$a/com.engine.DefaultActivity',
      );
      expect(commands.where((c) => c.first == 'launch-set'), isEmpty);
      await tester.enterText(
        find.byKey(const ValueKey('launch-activity')),
        '$a/.Custom',
      );
      await tester.pump();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(profiles[a], '$a/.Custom');
      await editor(tester, package: b);
      await tester.pumpAndSettle();
      expect(field(tester).controller!.text, '');
      await editor(tester);
      await tester.pumpAndSettle();
      expect(field(tester).controller!.text, '$a/.Custom');
      await tester.tap(find.text('恢复默认'));
      await tester.pumpAndSettle();
      expect(profiles[a], '');
      expect(field(tester).controller!.text, '');
    },
  );

  testWidgets(
    'late response for previous target cannot overwrite the new target',
    (tester) async {
      final late = Completer<Map<String, dynamic>>();
      read = (package) =>
          package == a ? late.future : Future.value(info(package));
      await editor(tester);
      expect(field(tester).decoration!.hintText, '正在解析…');
      await editor(tester, package: b);
      await tester.pumpAndSettle();
      late.complete({...info(a), 'override_activity': '$a/.Old'});
      await tester.pumpAndSettle();
      expect(
        field(tester).decoration!.hintText,
        '$b/com.engine.DefaultActivity',
      );
      expect(field(tester).controller!.text, '');
    },
  );

  testWidgets('missing default can retry and legacy module cannot write', (
    tester,
  ) async {
    read = (package) async => {...info(package), 'default_activity': ''};
    await editor(tester);
    await tester.pumpAndSettle();
    expect(field(tester).decoration!.hintText, '无法解析默认启动入口');
    read = null;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(field(tester).decoration!.hintText, '$a/com.engine.DefaultActivity');
    supported = false;
    await editor(tester);
    await tester.pumpAndSettle();
    expect(field(tester).enabled, false);
    expect(find.text('保存'), findsNothing);
  });

  testWidgets('pending draft supports cancel, save and discard', (
    tester,
  ) async {
    final key = GlobalKey<LaunchActivityEditorState>();
    await editor(tester, editorKey: key);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('launch-activity')),
      '.Custom',
    );
    var pending = key.currentState!.confirmPending();
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(await pending, false);
    expect(field(tester).controller!.text, '.Custom');
    pending = key.currentState!.confirmPending();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pumpAndSettle();
    expect(await pending, true);
    expect(profiles[a], '.Custom');
    await tester.enterText(
      find.byKey(const ValueKey('launch-activity')),
      '.Unsaved',
    );
    pending = key.currentState!.confirmPending();
    await tester.pumpAndSettle();
    await tester.tap(find.text('放弃'));
    await tester.pumpAndSettle();
    expect(await pending, true);
    expect(field(tester).controller!.text, '.Custom');
  });

  testWidgets(
    'control shows one target, switches via picker and blocks switching when armed',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      appState.state = ParasiteState.fromJson(snapshot());
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AnimatedBuilder(
              animation: appState,
              builder: (_, _) => ControlPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('游戏 A'), findsOneWidget);
      expect(find.text(b), findsNothing);
      expect(find.byIcon(Icons.radio_button_checked), findsNothing);
      expect(find.byIcon(Icons.remove_circle_outline), findsNothing);
      await tester.tap(find.text('选择目标'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('游戏 B'));
      await tester.pumpAndSettle();
      expect(active, b);
      expect(find.text('游戏 B'), findsOneWidget);
      expect(find.text(a), findsNothing);
      armed = true;
      await appState.refresh();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '选择目标'))
            .onPressed,
        isNull,
      );
      expect(find.text('请先解除武装再切换目标'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('long component fits narrow layout with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    read = (package) async => {
      ...info(package),
      'default_activity':
          '$package/com.engine.very.long.package.name.DefaultLauncherActivity',
    };
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
          child: Scaffold(
            body: SingleChildScrollView(
              child: LaunchActivityEditor(
                package: a,
                supported: true,
                busy: false,
                onSave: Parasite.setLaunchActivity,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('launch-activity')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
