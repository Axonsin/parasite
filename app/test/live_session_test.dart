import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parasite_console/parasite.dart';
import 'support/l10n_harness.dart';

void main() {
  // The suite asserts the original Chinese copy; pin the controller too.
  setUp(() => pinLocale('zh'));
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.rdcparasite.console/module');
  final requests = <Map>[];
  Map<String, dynamic> connection = {};
  setUp(() {
    requests.clear();
    Parasite.liveSession = false;
    Parasite.liveSessionId = '';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getLanguage') return 'zh';
          if (call.method == 'setLanguage') return null;
          final args = call.arguments as Map;
          requests.add(args);
          if ((args['args'] as List?)?.first == 'status') {
            return {
              'code': 0,
              'stdout': jsonEncode({
                'api': 4,
                'config': {
                  'targets': 'com.example.game',
                  'active_target': 'com.example.game',
                  'trigger_wait': 120,
                  'trigger_mode': 'auto',
                },
                'target_control': connection,
              }),
              'stderr': '',
            };
          }
          return {'code': 1, 'stdout': '会话已变化', 'stderr': ''};
        });
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );

  test('capture binds the selected session and failure cannot use property fallback', () async {
    connection = {'state': 'connected', 'session': 'chosen-session'};
    await Parasite.status();
    final result = await Parasite.trigger(mode: 'prop');
    expect(result.ok, false);
    // Only module exec calls carry cmd/args; the notification-permission
    // preflight shares the channel and must not be counted here.
    final execs = requests
        .where((r) => r['cmd'] != null || r['args'] != null)
        .toList();
    expect(execs.length, 2);
    expect(execs.last['args'], ['target', 'trigger', 'chosen-session', '1']);
    expect(execs.last['timeoutMs'], 150000);
  });
  test(
    'old API 4 without a live session retains its existing trigger mode',
    () async {
      connection = {};
      await Parasite.status();
      await Parasite.trigger(mode: 'auto');
      expect((requests.last['args'] as List).join(' '), 'trigger 1 auto');
      expect(requests.last['timeoutMs'], 180000);
    },
  );
}
