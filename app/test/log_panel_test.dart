import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parasite_console/main.dart';
import 'package:parasite_console/pages.dart';
import 'support/l10n_harness.dart';

void main() {
  // The suite asserts the original Chinese copy; pin the controller too.
  setUp(() => pinLocale('zh'));
  TestWidgetsFlutterBinding.ensureInitialized();
  const module = MethodChannel('com.rdcparasite.console/module');
  const log = MethodChannel('com.rdcparasite.console/log');
  const codec = StandardMethodCodec();
  final calls = <MethodCall>[];
  bool startFails = false;
  int layerSize = 1048576;

  setUp(() {
    calls.clear();
    startFails = false;
    layerSize = 1048576;
    appState.state = null;
    appState.busy = false;
    appState.statusError = '';
    appState.output = '';
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(log, (_) async => null);
    messenger.setMockMethodCallHandler(module, (call) async {
      if (call.method == 'getLanguage') return 'zh';
      if (call.method == 'setLanguage') return null;
      calls.add(call);
      switch (call.method) {
        case 'startLog':
          if (startFails) {
            throw PlatformException(
              code: 'AGENT',
              message: 'agent unavailable',
            );
          }
          return null;
        case 'hasOverlayPermission':
        case 'overlayRunning':
          return false;
        case 'notificationState':
          return <String, dynamic>{};
        case 'listApps':
        case 'exportState':
          return <dynamic>[];
        case 'exec':
          return {
            'code': 0,
            'stdout': jsonEncode({
              'api': 4,
              'armed': false,
              'config': {},
              'layer': {'size': layerSize, 'prop_trigger': true},
            }),
            'stderr': '',
          };
        default:
          return null;
      }
    });
  });
  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(module, null);
    messenger.setMockMethodCallHandler(log, null);
  });

  void emit(WidgetTester tester, String line) {
    tester.binding.channelBuffers.push(
      log.name,
      codec.encodeSuccessEnvelope(line),
      (_) {},
    );
  }

  Future<void> toggle(WidgetTester tester) async {
    await Scrollable.ensureVisible(
      tester.element(find.text('日志与输出')),
      alignment: 0.3,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('日志与输出'));
    await tester.pumpAndSettle();
  }

  Future<void> showPanel(WidgetTester tester, {double textScale = 1}) async {
    await tester.pumpWidget(
      localizedApp(
        MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: const Scaffold(body: SingleChildScrollView(child: LogPanel())),
        ),
        theme: ThemeData.dark(useMaterial3: true),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'status details start folded and preserve expansion while refreshing and switching tabs',
    (tester) async {
      await tester.pumpWidget(const ConsoleApp());
      await tester.pumpAndSettle();
      final outerScroll = find
          .descendant(
            of: find.byType(ControlPage),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('状态明细'),
        300,
        scrollable: outerScroll,
      );
      expect(find.text('层文件'), findsNothing);
      expect(find.text('目标 lib 目录'), findsNothing);
      await tester.tap(find.text('状态明细'));
      await tester.pumpAndSettle();
      expect(find.text('层文件'), findsOneWidget);
      expect(find.textContaining('1.0 MB'), findsOneWidget);
      layerSize = 2097152;
      await appState.refresh();
      await tester.pumpAndSettle();
      expect(find.textContaining('2.0 MB'), findsOneWidget);
      expect(find.textContaining('1.0 MB'), findsNothing);
      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('控制'));
      await tester.pumpAndSettle();
      expect(find.text('层文件'), findsOneWidget);
      await Scrollable.ensureVisible(
        tester.element(find.text('状态明细')),
        alignment: 0.3,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('状态明细'));
      await tester.pumpAndSettle();
      expect(find.text('层文件'), findsNothing);
      expect(find.text('目标 lib 目录'), findsNothing);
      expect(find.text('日志与输出'), findsOneWidget);
      expect(tester.takeException(), null);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'three tabs and a lazy control footer retain logs across folding, scrolling and tab changes',
    (tester) async {
      await tester.pumpWidget(const ConsoleApp());
      await tester.pumpAndSettle();
      expect(find.byType(NavigationDestination), findsNWidgets(3));
      expect(find.widgetWithText(NavigationDestination, '日志'), findsNothing);
      final outerScroll = find
          .descendant(
            of: find.byType(ControlPage),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('日志与输出'),
        400,
        scrollable: outerScroll,
      );
      expect(calls.where((c) => c.method == 'startLog'), isEmpty);
      expect(find.byType(LogPage), findsNothing);
      expect(find.text('命令输出'), findsNothing);
      expect(find.text('最近操作结果'), findsNothing);
      expect(
        tester.getTopLeft(find.text('日志与输出')).dy,
        greaterThan(tester.getTopLeft(find.text('状态明细')).dy),
      );
      await toggle(tester);
      expect(find.text('最近操作结果'), findsOneWidget);
      expect(find.text('暂无操作结果'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('最近操作结果')).dy,
        lessThan(tester.getTopLeft(find.text('层日志')).dy),
      );
      await tester.ensureVisible(find.text('停止'));
      emit(tester, 'RenderDoc: first line');
      await tester.pumpAndSettle();
      expect(find.text('1 行'), findsOneWidget);
      // Status warnings may insert cards before the panel during a refresh.
      appState.statusError = 'agent reconnecting';
      appState.setOutput('refresh completed');
      await tester.pumpAndSettle();
      expect(find.text('1 行'), findsOneWidget);
      expect(find.text('refresh completed'), findsOneWidget);
      await toggle(tester);
      appState.setOutput('updated while folded');
      emit(tester, 'RenderDoc: second line');
      await tester.pumpAndSettle();
      expect(find.text('停止'), findsNothing);
      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('控制'));
      await tester.pumpAndSettle();
      tester.state<ScrollableState>(outerScroll).position.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('日志与输出'),
        400,
        scrollable: outerScroll,
      );
      await toggle(tester);
      await tester.ensureVisible(find.text('停止'));
      await tester.pumpAndSettle();
      expect(find.text('2 行'), findsOneWidget);
      expect(find.text('RenderDoc: second line'), findsOneWidget);
      expect(find.text('updated while folded'), findsOneWidget);
      expect(calls.where((c) => c.method == 'startLog').length, 1);
      expect(calls.where((c) => c.method == 'stopLog'), isEmpty);
      await Scrollable.ensureVisible(
        tester.element(find.text('清空输出')),
        alignment: 0.3,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('清空输出'));
      await tester.pumpAndSettle();
      expect(appState.output, '');
      expect(find.text('暂无操作结果'), findsOneWidget);
      expect(find.text('2 行'), findsOneWidget);
      appState.setOutput('keep command result');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('停止'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('停止'));
      await tester.pumpAndSettle();
      expect(find.text('开始'), findsOneWidget);
      expect(calls.where((c) => c.method == 'stopLog').length, 1);
      await tester.tap(find.text('清空日志'));
      await tester.pumpAndSettle();
      expect(find.text('0 行'), findsOneWidget);
      expect(appState.output, 'keep command result');
      await tester.tap(find.text('开始'));
      await tester.pumpAndSettle();
      expect(calls.where((c) => c.method == 'startLog').length, 2);
      expect(tester.takeException(), null);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(calls.where((c) => c.method == 'stopLog').length, 2);
    },
  );

  testWidgets(
    'log panel fits narrow large-text layouts and bounds its history',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await showPanel(tester, textScale: 1.8);
      await toggle(tester);
      appState.setOutput('启动应用\n执行失败：模块暂时不可用，请稍后重试。');
      await tester.pumpAndSettle();
      for (var i = 0; i < 2005; i++) {
        emit(tester, 'RenderDoc: line $i');
      }
      await tester.pumpAndSettle();
      expect(find.text('2000 行'), findsOneWidget);
      expect(find.text('RenderDoc: line 2004'), findsOneWidget);
      expect(tester.takeException(), null);
      await Scrollable.ensureVisible(
        tester.element(find.byType(SwitchListTile)),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        false,
      );
      emit(tester, '__LOG_ENDED__');
      await tester.pumpAndSettle();
      expect(find.text('开始'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('unavailable log bridge shows an error and allows retry', (
    tester,
  ) async {
    startFails = true;
    await showPanel(tester);
    await toggle(tester);
    expect(find.textContaining('agent unavailable'), findsOneWidget);
    expect(find.text('开始'), findsOneWidget);
    expect(tester.takeException(), null);
    startFails = false;
    await tester.tap(find.text('开始'));
    await tester.pumpAndSettle();
    expect(calls.where((c) => c.method == 'startLog').length, 2);
    emit(tester, 'RenderDoc: recovered');
    await tester.pumpAndSettle();
    expect(find.text('1 行'), findsOneWidget);
    expect(find.text('RenderDoc: recovered'), findsOneWidget);
    expect(find.text('停止'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
