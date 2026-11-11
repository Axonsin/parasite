import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parasite_console/parasite.dart';
import 'support/l10n_harness.dart';

Map<String, dynamic> fixture({int api = 4}) => {
  'api': api,
  'armed': false,
  'config': {
    'targets': 'com.example.a com.example.b',
    if (api >= 3) 'active_target': 'com.example.b',
    'overlay': '0',
    'launch_activity': 'com.example.b/.Main',
    'agent': 0,
  },
  'targets': [
    {'package': 'com.example.a'},
    {'package': 'com.example.b'},
  ],
  'captures': [
    {
      'name': 'same name.rdc',
      'package': 'com.example.a',
      'capture_id': 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      'origin': 'media',
      'size': 9,
      'mtime': 1,
    },
    {
      'name': 'same name.rdc',
      'package': 'com.example.b',
      'capture_id': 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      'origin': 'data',
      'size': 8,
      'mtime': 2,
    },
  ],
};

void main() {
  // The suite asserts the original Chinese copy; pin the controller too.
  setUp(() => pinLocale('zh'));
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.rdcparasite.console/module');
  final calls = <MethodCall>[];
  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getLanguage') return 'zh';
          if (call.method == 'setLanguage') return null;
          calls.add(call);
          if (call.method == 'exportState') {
            return [
              {'id': 'test', 'state': 'cancelled', 'bytes': 7, 'total': 99},
            ];
          }
          if (call.method == 'startExport') return {'id': 'test'};
          if (call.method == 'requestNotificationPermission') return null;
          return {'code': 0, 'stdout': 'ok', 'stderr': ''};
        });
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );
  test(
    'identically named captures keep distinct identity and origin',
    () {
      final s = ParasiteState.fromJson(fixture());
      expect(s.first!.package, 'com.example.b');
      expect(s.captures[0].identity, isNot(s.captures[1].identity));
      expect(
        s.captures.where((c) => c.package == 'com.example.b').single.origin,
        'data',
      );
    },
  );
  test('API 2 snapshot remains readable and requires a coordinated upgrade', () {
    final s = ParasiteState.fromJson(fixture(api: 2));
    expect(s.first!.package, 'com.example.a');
    expect(s.api, 2);
    expect(s.api, lessThan(Parasite.supportedApi));
  });
  test(
    'settings reflect configured values independently of runtime properties',
    () {
      final s = ParasiteState.fromJson(fixture());
      expect(s.configuredOverlay, '0');
      expect(s.launchActivity, 'com.example.b/.Main');
      expect(s.agentEnabled, false);
    },
  );
  test(
    'settings preserve an empty argument and deletion binds capture ID',
    () async {
      await Parasite.setKey('launch_activity', '');
      expect((calls.last.arguments as Map)['args'], [
        'set',
        'launch_activity',
        '',
      ]);
      await Parasite.deleteFile(
        ParasiteState
            .fromJson(fixture())
            .captures
            .where((c) => c.package == 'com.example.b')
            .single,
      );
      expect((calls.last.arguments as Map)['args'], [
        'capture',
        'delete',
        'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      ]);
    },
  );
  test('export state and cancellation keep task identity', () async {
    final file = ParasiteState
        .fromJson(fixture())
        .captures
        .where((c) => c.package == 'com.example.b')
        .single;
    expect(await Bridge.startExport(file), 'test');
    expect((calls.last.arguments as Map)['name'], 'same name.rdc');
    expect((await Bridge.exports()).single['state'], 'cancelled');
    await Bridge.cancelExport('test');
    expect((calls.last.arguments as Map)['id'], 'test');
  });
}
