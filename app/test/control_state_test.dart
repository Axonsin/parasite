import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parasite_console/main.dart';
import 'package:parasite_console/parasite.dart';

Map<String, dynamic> snapshot({bool armed = false, bool fast = true}) => {
  'api': 4,
  'capabilities': {'fast_control': fast},
  'armed': armed,
  'config': {
    'targets': 'com.example.game',
    'active_target': 'com.example.game',
  },
  'targets': [
    {'package': 'com.example.game', 'installed': true, 'deployed': armed},
  ],
  'captures': [
    {'name': 'original.rdc', 'package': 'com.example.game', 'size': 123},
  ],
};

Map<String, dynamic> reply(Object body, {int code = 0}) => {
  'code': code,
  'stdout': body is String ? body : jsonEncode(body),
  'stderr': '',
};

Map<String, dynamic> control(bool armed) => {
  'code': 0,
  'output': 'done',
  'state': {
    'armed': armed,
    'targets': snapshot(armed: armed)['targets'],
    'props': {
      'enable_gpu_debug_layers': armed ? '1' : '0',
      'gles_layers': armed ? 'libVkLayer_Parasite.so' : '',
    },
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.rdcparasite.console/module');
  final execs = <Map>[];
  Future<dynamic> Function(Map args) command = (_) async => reply(snapshot());

  setUp(() {
    execs.clear();
    command = (_) async => reply(snapshot());
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'agentState') fail('Duplicate agent status probe');
          if (call.method == 'notificationState') return <String, dynamic>{};
          if (call.method == 'hasOverlayPermission' ||
              call.method == 'overlayRunning') {
            return false;
          }
          if (call.method == 'exec') {
            final args = call.arguments as Map;
            execs.add(args);
            return command(args);
          }
          throw UnsupportedError(call.method);
        });
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );

  test('one full snapshot also establishes agent readiness', () async {
    final model = AppState();
    await model.refresh();
    expect(model.agentReady, true);
    expect(execs.single['cmd'], 'status');
    model.dispose();
  });

  test('pending feedback is immediate; reply updates actual state without a status trip', () async {
    final completion = Completer<Map<String, dynamic>>();
    command = (_) => completion.future;
    final model = AppState()..state = ParasiteState.fromJson(snapshot());
    final operation = model.setArmed(true);
    expect(model.pendingArmed, true);
    expect(model.busy, true);
    expect(model.state!.armed, false);
    completion.complete(reply(control(true)));
    await operation;
    expect(model.state!.armed, true);
    expect(model.state!.captures.single.name, 'original.rdc');
    expect(model.state!.propGpuDebugLayers, '1');
    expect(model.state!.propGlesLayers, 'libVkLayer_Parasite.so');
    expect(model.pendingArmed, null);
    expect(model.busy, false);
    expect(execs.single['args'], ['control', 'arm']);
    model.dispose();
  });

  test(
    'late pre-operation snapshot cannot overwrite the confirmed control result',
    () async {
      final requested = Completer<void>();
      final oldStatus = Completer<Map<String, dynamic>>();
      command = (args) async {
        if (args['cmd'] == 'status') {
          requested.complete();
          return oldStatus.future;
        }
        return reply(control(true));
      };
      final model = AppState()..state = ParasiteState.fromJson(snapshot());
      final refreshing = model.refresh();
      await requested.future;
      await model.setArmed(true);
      oldStatus.complete(reply(snapshot(armed: false)));
      await refreshing;
      expect(model.state!.armed, true);
      expect(model.statusError, '');
      model.dispose();
    },
  );

  test('failed operation displays the actual returned state instead of the desired state', () async {
    command = (_) async => reply({
      ...control(false),
      'code': 1,
      'output': 'layer missing',
    }, code: 1);
    final model = AppState()..state = ParasiteState.fromJson(snapshot());
    await model.setArmed(true);
    expect(model.state!.armed, false);
    expect(model.output, contains('layer missing'));
    expect(execs, hasLength(1));
    model.dispose();
  });

  test(
    'legacy module confirms the operation using one fresh full snapshot',
    () async {
      command = (args) async => args['cmd'] == 'arm'
          ? reply('legacy arm')
          : reply(snapshot(armed: true, fast: false));
      final model = AppState()
        ..state = ParasiteState.fromJson(snapshot(fast: false));
      await model.setArmed(true);
      expect(model.state!.armed, true);
      expect(execs.map((e) => e['cmd']), ['arm', 'status']);
      model.dispose();
    },
  );
  test('failed refresh during arm preserves operation snapshot and successful control wins', () async {
    final completion = Completer<Map<String, dynamic>>();
    command = (args) => args['cmd'] == 'status'
      ? Future.value(reply('', code: -2)) : completion.future;
    final model = AppState()..state = ParasiteState.fromJson(snapshot());
    final operation = model.setArmed(true);
    await model.refresh();
    expect(model.state, isNotNull);
    completion.complete(reply(control(true)));
    await operation;
    expect(model.state!.armed, true);
    expect(model.output, isNot(contains('执行异常')));
    expect(model.state!.captures.single.name, 'original.rdc');
    model.dispose();
  });

  test('compatibility stays pending on status refresh and failed arm, clears on deployed success', () async {
    final model = AppState()..state = ParasiteState.fromJson(snapshot(armed: true));
    model.markCompatEdited('com.example.game');
    command = (_) async => reply(snapshot(armed: true));
    await model.refresh();
    expect(model.compatPending('com.example.game'), true);
    command = (_) async => reply(control(true), code: 1);
    await model.setArmed(true);
    expect(model.compatPending('com.example.game'), true);
    command = (_) async => reply(control(true));
    await model.setArmed(true);
    expect(model.compatPending('com.example.game'), false);
    model.dispose();
  });

}
