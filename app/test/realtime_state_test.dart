import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parasite_console/main.dart';
import 'package:parasite_console/parasite.dart';
import 'support/l10n_harness.dart';

void main() {
  // The suite asserts the original Chinese copy; pin the controller too.
  setUp(() => pinLocale('zh'));
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.rdcparasite.console/module');
  Map<String, dynamic> snapshot() => {
    'api': 4, 'armed': true, 'config': {'active_target': 'com.example.game'},
    'targets': [{'package': 'com.example.game', 'deployed': true}],
    'captures': [{'name': 'original.rdc', 'capture_id': 'original'}],
    'target_control': {'state': 'connected', 'session': 'session', 'pid': 123},
  };
  tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
  test('readonly timeout preserves the last valid target, armed state and captures', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getLanguage') return 'zh';
      if (call.method == 'setLanguage') return null;
      if (call.method == 'hasOverlayPermission' || call.method == 'overlayRunning') return false;
      if (call.method == 'notificationState') return <String, dynamic>{};
      return {'code': -2, 'stdout': '', 'stderr': 'timeout'};
    });
    final model = AppState()..state = ParasiteState.fromJson(snapshot());
    await model.refresh();
    expect(model.state!.armed, true);
    expect(model.state!.activeTarget, 'com.example.game');
    expect(model.state!.captures.single.name, 'original.rdc');
    expect(model.statusError, contains('timeout'));
    expect(model.agentReady, false);
    model.dispose();
  });
  test('capture releases busy before a slow diagnostic refresh completes', () async {
    final refresh = Completer<Map<String, dynamic>>();
    final requested = Completer<void>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getLanguage') return 'zh';
      if (call.method == 'setLanguage') return null;
      if (call.method == 'hasOverlayPermission' || call.method == 'overlayRunning') return false;
      if (call.method == 'notificationState') return <String, dynamic>{};
      requested.complete();return refresh.future;
    });
    final model = AppState()..state = ParasiteState.fromJson(snapshot());
    final operation = model.run('截帧', () async => const ExecResult(code: 0, stdout: '捕获完成', stderr: ''));
    await requested.future;
    expect(model.busy, false);
    expect(model.output, contains('捕获完成'));
    refresh.complete({'code': 0, 'stdout': jsonEncode(snapshot()), 'stderr': ''});
    await operation;model.dispose();
  });
}
