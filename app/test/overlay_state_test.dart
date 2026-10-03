import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parasite_console/main.dart';
import 'package:parasite_console/parasite.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.rdcparasite.console/module');
  const overlayChannel = MethodChannel('com.rdcparasite.console/overlay');
  late bool permission;
  late bool running;
  late bool notified;
  late String error;
  late int starts;
  late int stops;
  Future<bool> Function()? readRunning;
  Future<void> Function()? start;

  setUp(() {
    permission = false;
    running = false;
    notified = false;
    error = '';
    starts = stops = 0;
    readRunning = null;
    start = null;
    appState.overlayBusy = false;
    appState.overlayPermission = false;
    appState.overlayRunning = false;
    appState.notifications = const {};
    appState.busy = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'hasOverlayPermission':
              return permission;
            case 'overlayRunning':
              return readRunning == null ? running : readRunning!();
            case 'notificationState':
              return {'enabled': notified, 'overlayChannelEnabled': true};
            case 'requestNotificationPermission':
              return null;
            case 'startOverlay':
              starts++;
              if (start != null) {
                await start!();
              } else {
                running = true;
              }
              return null;
            case 'stopOverlay':
              stops++;
              running = false;
              return null;
            case 'overlayError':
              return error;
            default:
              throw UnsupportedError(call.method);
          }
        });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(overlayChannel, (_) async => null);
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(overlayChannel, null);
    appState.overlayRunning = false;
    appState.overlayBusy = false;
    appState.overlayPermission = false;
    appState.notifications = const {};
  });

  Future<void> show(WidgetTester tester) =>
      tester.pumpWidget(const MaterialApp(home: Scaffold(body: OverlayCard())));

  testWidgets(
    'constant card rebuilds when permissions change and hides granted actions',
    (tester) async {
      await appState.refreshOverlayState();
      await show(tester);
      expect(find.text('去系统授权页'), findsOneWidget);
      expect(find.textContaining('通知未开启'), findsOneWidget);
      permission = notified = true;
      await appState.refreshOverlayState();
      await tester.pump();
      expect(find.text('去系统授权页'), findsNothing);
      expect(find.textContaining('通知未开启'), findsNothing);
      expect(find.text('已停止'), findsOneWidget);
    },
  );

  testWidgets(
    'start and stop update labels and successful stop has no failure hint',
    (tester) async {
      permission = notified = true;
      await appState.refreshOverlayState();
      await show(tester);
      await tester.tap(find.text('启动悬浮窗'));
      await tester.pumpAndSettle();
      expect(find.text('停止悬浮窗'), findsOneWidget);
      expect(find.text('运行中'), findsOneWidget);
      expect(starts, 1);
      await tester.tap(find.text('停止悬浮窗'));
      await tester.pumpAndSettle();
      expect(find.text('启动悬浮窗'), findsOneWidget);
      expect(stops, 1);
      expect(appState.output, '悬浮窗已停止');
    },
  );

  testWidgets(
    'delayed native window creation keeps operation pending and ignores duplicate taps',
    (tester) async {
      final complete = Completer<void>();
      start = () async {
        await complete.future;
        running = true;
      };
      await show(tester);
      await tester.tap(find.text('启动悬浮窗'));
      await tester.pump();
      expect(find.text('处理中…'), findsOneWidget);
      await appState.toggleOverlay();
      expect(starts, 1);
      complete.complete();
      await tester.pumpAndSettle();
      expect(find.text('停止悬浮窗'), findsOneWidget);
      // A real attached window is authoritative even on ROMs reporting false permission.
      expect(find.text('去系统授权页'), findsNothing);
    },
  );

  testWidgets(
    'failed addView retains start action and reports the actual error',
    (tester) async {
      start = () async {
        error = 'addView: permission denied';
      };
      await show(tester);
      await tester.tap(find.text('启动悬浮窗'));
      await tester.pumpAndSettle();
      expect(find.text('启动悬浮窗'), findsOneWidget);
      expect(find.text('去系统授权页'), findsOneWidget);
      expect(appState.output, contains('permission denied'));
      expect(appState.overlayBusy, false);
    },
  );

  test(
    'late running snapshot cannot overwrite a newer lifecycle event',
    () async {
      final pending = Completer<bool>();
      final requested = Completer<void>();
      readRunning = () {
        requested.complete();
        return pending.future;
      };
      final model = AppState();
      final refresh = model.refreshOverlayState();
      await requested.future;
      model.updateOverlayRunning(true);
      pending.complete(false);
      await refresh;
      expect(model.overlayRunning, true);
      model.dispose();
    },
  );

  testWidgets(
    'external service close event updates the card without a full refresh',
    (tester) async {
      appState.overlayRunning = true;
      await show(tester);
      final subscription = Bridge.overlayStates.listen(
        appState.updateOverlayRunning,
      );
      await tester.pump();
      tester.binding.channelBuffers.push(
        'com.rdcparasite.console/overlay',
        const StandardMethodCodec().encodeSuccessEnvelope(false),
        (_) {},
      );
      await tester.pumpAndSettle();
      expect(find.text('启动悬浮窗'), findsOneWidget);
      expect(find.text('停止悬浮窗'), findsNothing);
      await tester.runAsync(subscription.cancel);
    },
  );
}
