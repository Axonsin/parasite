import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parasite_console/capture_notification.dart';
import 'package:parasite_console/main.dart';
import 'package:parasite_console/pages.dart';
import 'package:parasite_console/parasite.dart';
import 'support/l10n_harness.dart';

void main() {
  // The suite asserts the original Chinese copy; pin the controller too.
  setUp(() => pinLocale('zh'));
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.rdcparasite.console/module');
  const codec = StandardMethodCodec();
  const events = 'com.rdcparasite.console/capture_notifications';
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Map<String, dynamic> snapshot;
  Map<String, dynamic>? pending;
  final calls = <String>[];
  Map<String, dynamic> file(int i) => {
    'capture_id': i.toRadixString(16).padLeft(32, '0'), 'name': 'game_frame$i.rdc',
    'package': 'com.example.game', 'origin': 'media', 'size': 1234, 'mtime': 100 + i,
    'path': '/collected/game_frame$i.rdc',
  };
  setUp(() {
    calls.clear(); pending = null;
    snapshot = {'api': 4, 'config': {'active_target': 'com.example.game'}, 'captures': List.generate(12, file)};
    appState.state = ParasiteState.fromJson(snapshot);
    appState.busy = false;
    Parasite.liveSessionId = '';
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getLanguage') return 'zh';
      if (call.method == 'setLanguage') return null;
      calls.add(call.method);
      switch (call.method) {
        case 'consumeCaptureNotification':
          final result = pending; pending = null; return result;
        case 'notificationState': return {'enabled': true, 'captureChannelEnabled': true, 'exportChannelEnabled': true};
        case 'hasOverlayPermission': case 'overlayRunning': return false;
        case 'exportState': return <dynamic>[];
        case 'exec': return {'code': 0, 'stdout': jsonEncode(snapshot), 'stderr': ''};
        default: return null;
      }
    });
    for (final name in [events, 'com.rdcparasite.console/overlay', 'com.rdcparasite.console/progress']) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    }
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    appState.state = null;
    appState.busy = false;
  });
  Future<void> advance(WidgetTester tester) async {
    for (var i = 0; i < 35; i++) { await tester.pump(const Duration(milliseconds: 100)); }
  }
  Future<void> signal() async {
    await messenger.handlePlatformMessage(events, codec.encodeSuccessEnvelope(true), (_) {});
  }
  test('matches moved captures by ID and fallback identity, rejects ambiguity', () {
    final captures = [CaptureFile.fromMap(file(1)), CaptureFile.fromMap(file(2))];
    expect(findNotifiedCapture({'capture_id': file(1)['capture_id']}, captures), captures.first);
    expect(findNotifiedCapture({...file(2), 'capture_id': '', 'path': '/original/file.rdc'}, captures), captures.last);
    expect(findNotifiedCapture({...file(2), 'capture_id': '', 'size': 8}, captures), null);
    expect(findNotifiedCapture({...file(2), 'capture_id': ''}, [captures.last, captures.last]), null);
    expect(findNotifiedCapture({'capture_id': 'deleted'}, captures), null);
  });
  test('notification permission failure does not prevent a capture', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getLanguage') return 'zh';
      if (call.method == 'setLanguage') return null;
      calls.add(call.method);
      if (call.method == 'requestNotificationPermission') throw PlatformException(code: 'DENIED');
      return {'code': 0, 'stdout': 'done', 'stderr': ''};
    });
    expect((await Parasite.trigger()).ok, true);
    expect(calls, ['requestNotificationPermission', 'exec']);
  });
  testWidgets('cold notification opens artifacts and reveals an older capture', (tester) async {
    pending = file(0);
    await tester.pumpWidget(localizedApp(const HomePage()));
    await advance(tester);
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 1);
    final stamp = find.text(CaptureFile.fromMap(file(0)).stampText);
    expect(stamp, findsOneWidget);
    expect(tester.getRect(stamp).top, lessThan(600));
    expect(tester.takeException(), null);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('warm notification preserves operation state and reports deleted files', (tester) async {
    await tester.pumpWidget(localizedApp(const HomePage()));
    await advance(tester);
    appState.busy = true;
    appState.output = '正在执行操作';
    pending = {'capture_id': 'deleted', 'name': 'removed.rdc'};
    await signal(); await advance(tester);
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 1);
    expect(find.text('该截帧文件已删除或暂时无法读取'), findsOneWidget);
    expect(appState.busy, true);
    expect(appState.output, '正在执行操作');
    appState.busy = false;
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('warm notification locates a moved file without resetting frame selection', (tester) async {
    await tester.pumpWidget(localizedApp(const HomePage()));
    await advance(tester);
    appState.captureFrames = 3;
    pending = {...file(11), 'path': '/original/game_frame11.rdc'};
    await signal(); await advance(tester);
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 1);
    expect(find.text(CaptureFile.fromMap(file(11)).stampText), findsOneWidget);
    expect(appState.captureFrames, 3);
    expect(tester.takeException(), null);
    appState.captureFrames = 1;
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('settings exposes a disabled completion channel', (tester) async {
    appState.notifications = {'enabled': true, 'captureChannelEnabled': false};
    await tester.pumpWidget(localizedApp(const Scaffold(body: SettingsPage())));
    await tester.scrollUntilVisible(find.text('截帧完成通知'), 400, scrollable: find.byType(Scrollable).first);
    expect(find.text('未开启 · 点击前往系统通知设置'), findsOneWidget);
    // scrollUntilVisible only guarantees the row is built, not that it is fully
    // on screen; the row sits below the fold at the test surface, so the tap
    // would otherwise miss its hit box.
    await tester.ensureVisible(find.text('截帧完成通知'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('截帧完成通知')); await tester.pump();
    expect(calls, contains('notificationSettings'));
  });
}
