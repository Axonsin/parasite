import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parasite_console/main.dart';
import 'package:parasite_console/parasite.dart';

import 'control_state_test.dart' show snapshot, control, reply;
import 'support/l10n_harness.dart';

void main() {
  // The suite asserts the original Chinese copy; pin the controller too.
  setUp(() => pinLocale('zh'));
  TestWidgetsFlutterBinding.ensureInitialized();
  const module = MethodChannel('com.rdcparasite.console/module');
  const results = 'com.rdcparasite.console/control_results';
  const streams = [
    'control_results',
    'overlay',
    'progress',
    'capture_notifications',
    'log',
  ];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final requests = <Map>[];
  final commands = <List>[];
  late Future<Map<String, dynamic>> Function(Map) command;

  Map<String, dynamic> result(bool armed, {int code = 0}) => {
    'operation': 'disarm',
    'code': code,
    'stdout': jsonEncode({
      ...control(armed),
      'code': code,
      'output': code == 0 ? 'disarm done.' : 'ERROR: removal failed',
    }),
    'stderr': '',
  };

  setUp(() {
    requests.clear();
    commands.clear();
    command = (_) async => reply(snapshot());
    appState.state = ParasiteState.fromJson(snapshot(armed: true));
    appState.busy = false;
    appState.pendingArmed = null;
    appState.output = '';
    messenger.setMockMethodCallHandler(module, (call) async {
      if (call.method == 'getLanguage') return 'zh';
      if (call.method == 'setLanguage') return null;
      switch (call.method) {
        case 'hasOverlayPermission':
        case 'overlayRunning':
          return true;
        case 'notificationState':
          return {'enabled': true};
        case 'listApps':
        case 'exportState':
          return <dynamic>[];
        case 'consumeCaptureNotification':
          return null;
        case 'exec':
          final args = call.arguments as Map;
          commands.add(args['args'] as List);
          if ((args['args'] as List).first == 'status') {
            requests.add(args);
            return command(args);
          }
          if ((args['args'] as List).first == 'launch-info') {
            return reply({'package': 'com.example.game'});
          }
          return reply({});
        default:
          return null;
      }
    });
    for (final name in streams) {
      messenger.setMockMethodCallHandler(
        MethodChannel('com.rdcparasite.console/$name'),
        (_) async => null,
      );
    }
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(module, null);
    for (final name in streams) {
      messenger.setMockMethodCallHandler(
        MethodChannel('com.rdcparasite.console/$name'),
        null,
      );
    }
    appState.state = null;
  });

  test(
    'fresh refresh queues behind a cached read instead of reusing it',
    () async {
      final started = Completer<void>();
      final old = Completer<Map<String, dynamic>>();
      command = (_) {
        if (requests.length == 1) {
          started.complete();
          return old.future;
        }
        return Future.value(reply(snapshot()));
      };
      final model = AppState()
        ..state = ParasiteState.fromJson(snapshot(armed: true));
      final reading = model.refresh();
      await started.future;
      final fresh = model.refresh(fresh: true);
      final duplicate = model.refresh(fresh: true);
      old.complete(reply(snapshot(armed: true)));
      await Future.wait([reading, fresh, duplicate]);
      expect(requests, hasLength(2));
      expect(requests.last['fresh'], true);
      expect(model.state!.armed, false);
      model.dispose();
    },
  );

  for (final wasFresh in [false, true]) {
    test(
      'overlay result defeats a late ${wasFresh ? 'fresh' : 'cached'} read',
      () async {
        final started = Completer<void>();
        final old = Completer<Map<String, dynamic>>();
        command = (_) {
          if (requests.length == 1) {
            started.complete();
            return old.future;
          }
          return Future.value(reply(snapshot()));
        };
        final model = AppState()
          ..state = ParasiteState.fromJson(snapshot(armed: true));
        final reading = model.refresh(fresh: wasFresh);
        await started.future;
        final completed = model.handleOverlayControl(result(false));
        expect(model.state!.armed, false);
        expect(model.state!.captures.single.name, 'original.rdc');
        old.complete(reply(snapshot(armed: true)));
        await Future.wait([reading, completed]);
        expect(model.state!.armed, false);
        expect(requests, hasLength(2));
        expect(requests.last['fresh'], true);
        model.dispose();
      },
    );
  }

  test(
    'failed disarm keeps the actual armed state and reports its error',
    () async {
      command = (_) async => reply(snapshot(armed: true));
      final model = AppState()
        ..state = ParasiteState.fromJson(snapshot(armed: true));
      await model.handleOverlayControl(result(true, code: 1));
      expect(model.state!.armed, true);
      expect(model.output, contains('ERROR: removal failed'));
      expect(requests.single['fresh'], true);
      model.dispose();
    },
  );

  test(
    'unconfirmed disarm re-probes without resubmitting the operation',
    () async {
      final model = AppState()
        ..state = ParasiteState.fromJson(snapshot(armed: true));
      await model.handleOverlayControl({
        'operation': 'disarm',
        'code': -2,
        'stdout': '',
        'stderr': 'request timed out',
      });
      expect(model.state!.armed, false);
      expect(model.output, contains('request timed out'));
      expect(requests.single['args'], ['status']);
    expect(commands, [['status']]);
      expect(requests.single['fresh'], true);
      model.dispose();
    },
  );

  testWidgets(
    'resume during disarm and native completion update the real header',
    (tester) async {
      var rootArmed = true;
      Completer<Map<String, dynamic>>? resumedRead;
      command = (_) =>
          resumedRead?.future ??
          Future.value(reply(snapshot(armed: rootArmed)));
      Future<void> flush() async {
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      await tester.pumpWidget(localizedApp(const HomePage()));
      await flush();
      expect(find.text('已附加'), findsOneWidget);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      resumedRead = Completer<Map<String, dynamic>>();
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await flush();
      expect(requests.last['fresh'], true);
      rootArmed = false;
      await messenger.handlePlatformMessage(
        results,
        const StandardMethodCodec().encodeSuccessEnvelope(result(false)),
        (_) {},
      );
      await flush();
      expect(find.text('未附加'), findsOneWidget);
      final old = resumedRead;
      resumedRead = null;
      old.complete(reply(snapshot(armed: true)));
      await flush();
      expect(find.text('未附加'), findsOneWidget);
      expect(appState.pendingArmed, null);
      final beforeManual = requests.length;
      await tester.tap(find.byTooltip('刷新状态'));
      await flush();
      expect(requests.length, greaterThan(beforeManual));
      expect(requests.last['fresh'], true);
      expect(tester.takeException(), null);
      await tester.pumpWidget(const SizedBox.shrink());
      await flush();
    },
  );
}
