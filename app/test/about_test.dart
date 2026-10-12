import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parasite_console/about_info.dart';
import 'package:parasite_console/about_page.dart';
import 'package:parasite_console/main.dart';
import 'package:parasite_console/pages.dart';
import 'package:parasite_console/settings_widgets.dart';
import 'package:parasite_console/parasite.dart';

final sha = 'a' * 64;
Map<String, dynamic> statusFixture({bool about = true, String? hash}) => {
  'api': 4,
  'capabilities': {'about': about},
  'module': {'version': 'v0.5.0', 'dir': '/data/adb/modules/parasite'},
  'config': {
    'targets': 'com.example.a',
    'active_target': 'com.example.a',
    'so_file': 'renamed.so',
  },
  'layer': {
    'sha256': hash ?? sha,
    'path': '/module/tools/renamed.so',
    'size': 123,
    'prop_trigger': true,
  },
  'agent': {'running': true},
  'targets': [
    {'package': 'com.example.a', 'deployed': true, 'deployed_sha': hash ?? sha},
  ],
};
Map<String, dynamic> provenanceFixture({String? hash}) => {
  'build_record_state': 'present',
  'build_info_base64': base64Encode(
    utf8.encode(
      jsonEncode({
        'renderdoc_version': '1.46',
        'renderdic_commit': 'SOURCE_COMMIT',
        'toolchain': {'ndk': 'r16b'},
        'artifacts': [
          {
            'file': 'stripped.so',
            'sha256': hash ?? sha,
            'build_id': 'BUILD_ID',
            'has_debug_info': false,
          },
        ],
      }),
    ),
  ),
};
Map<String, dynamic> environmentFixture() => {
  'app': {
    'package': 'com.rdcparasite.console',
    'version': '9.8.7',
    'build_number': 123,
  },
  'device': {
    'model': 'test phone',
    'serial': 'PRIVATE_SERIAL',
    'imei': 'PRIVATE_IMEI',
  },
  'permissions': {'overlay_granted': false, 'overlay_running': true},
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.rdcparasite.console/module');
  final calls = <MethodCall>[];
  var currentStatus = statusFixture();
  var rootFails = false;
  var localFails = false;
  Completer<void>? barrier;
  setUp(() {
    calls.clear();
    currentStatus = statusFixture();
    rootFails = false;
    localFails = false;
    barrier = null;
    appState.state = null;
    appState.busy = false;
    aboutState.loaded = false;
    aboutState.snapshot = const AboutSnapshot();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          if (call.method == 'environmentInfo') {
            if (barrier != null) await barrier!.future;
            if (localFails) {
              throw PlatformException(
                code: 'LOCAL',
                message: 'local query failed',
              );
            }
            return environmentFixture();
          }
          if (call.method == 'exec') {
            if (rootFails) {
              throw PlatformException(code: 'AGENT', message: 'agent timeout');
            }
            final arguments = call.arguments as Map;
            final command =
                (arguments['args'] as List?)?.first ?? arguments['cmd'];
            if (command == 'diagnostics') {
              return {
                'code': 0,
                'stdout': '/sdcard/Download/rdoc_diag_test.txt',
                'stderr': '',
              };
            }
            final payload = command == 'about'
                ? {
                    'schema': 1,
                    'status': currentStatus,
                    ...provenanceFixture(),
                    'module_details': {'name': 'Parasite'},
                  }
                : currentStatus;
            return {'code': 0, 'stdout': jsonEncode(payload), 'stderr': ''};
          }
          if (call.method == 'hasOverlayPermission' ||
              call.method == 'overlayRunning') {
            return false;
          }
          if (call.method == 'notificationState') return {'enabled': true};
          return null;
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Future<void> openAbout(WidgetTester tester) async {
    await tester.scrollUntilVisible(
      find.widgetWithText(SettingsRow, '关于'),
      400,
      scrollable: find
          .descendant(
            of: find.byType(SettingsPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SettingsRow, '关于'));
    await tester.pumpAndSettle();
  }

  test('renamed SO matches by hash and exposes its build record', () {
    final result = LayerProvenance.read(provenanceFixture(), sha);
    expect(result.verified, true);
    expect(result.artifact['file'], 'stripped.so');
  });
  test('wrong hash never exposes a version or toolchain', () {
    final snapshot = AboutSnapshot(
      status: ParasiteState.fromJson(statusFixture(hash: 'b' * 64)),
      detail: provenanceFixture(),
    );
    expect(snapshot.provenance.verified, false);
    expect(snapshot.summary, isNot(contains('SOURCE_COMMIT')));
    expect(snapshot.summary, isNot(contains('r16b')));
    expect(snapshot.provenance.state, contains('不匹配'));
  });
  test('malformed, missing and unreadable records remain usable', () {
    for (final data in [
      <String, dynamic>{},
      {'build_record_state': 'unreadable'},
      {'build_record_state': 'present', 'build_info_base64': 'bad json'},
      {
        'build_record_state': 'present',
        'build_info_base64': base64Encode(utf8.encode('{}')),
      },
    ]) {
      expect(LayerProvenance.read(data, sha).verified, false);
      expect(AboutSnapshot(detail: data).summary, contains('Parasite'));
    }
  });
  test('full and stripped records select exact file hashes', () {
    final data = provenanceFixture();
    data['build_info_base64'] = base64Encode(
      utf8.encode(
        jsonEncode({
          'artifacts': [
            {'file': 'full.so', 'sha256': sha, 'has_debug_info': true},
            {
              'file': 'stripped.so',
              'sha256': 'b' * 64,
              'has_debug_info': false,
            },
          ],
        }),
      ),
    );
    expect(LayerProvenance.read(data, sha).artifact['has_debug_info'], true);
    expect(
      LayerProvenance.read(data, 'b' * 64).artifact['has_debug_info'],
      false,
    );
  });
  test(
    'summary whitelists fields and distinguishes real overlay operation',
    () {
      final s = statusFixture()..['token'] = 'PRIVATE_TOKEN';
      s['captures'] = [
        {'name': 'PRIVATE_CAPTURE.rdc'},
      ];
      final snapshot = AboutSnapshot(
        environment: environmentFixture(),
        status: ParasiteState.fromJson(s),
      );
      expect(snapshot.summary, contains('9.8.7'));
      for (final secret in [
        'PRIVATE_SERIAL',
        'PRIVATE_IMEI',
        'PRIVATE_TOKEN',
        'PRIVATE_CAPTURE',
      ]) {
        expect(snapshot.summary, isNot(contains(secret)));
      }
      expect(snapshot.groups['图形与运行状态']!['悬浮窗系统授权'], '否');
      expect(snapshot.groups['图形与运行状态']!['悬浮窗实际运行'], '是');
    },
  );
  test('deployed SO mismatch is explicit', () {
    final s = statusFixture();
    (s['targets'] as List).first['deployed_sha'] = 'b' * 64;
    expect(
      AboutSnapshot(status: ParasiteState.fromJson(s)).deploymentConsistency,
      contains('不一致'),
    );
  });
  test('root failure retains local installed version and model', () async {
    rootFails = true;
    final controller = AboutController();
    await controller.refresh();
    expect(controller.snapshot.app['version'], '9.8.7');
    expect(controller.snapshot.status, null);
    expect(controller.snapshot.errors['模块'], contains('timeout'));
    controller.dispose();
  });
  test('local failure does not block module information', () async {
    localFails = true;
    final controller = AboutController();
    await controller.refresh();
    expect(controller.snapshot.status?.moduleVersion, 'v0.5.0');
    expect(controller.snapshot.provenance.verified, true);
    expect(controller.snapshot.errors, contains('App / 手机环境'));
    controller.dispose();
  });
  test('old module reads status without invoking unsupported about', () async {
    currentStatus = statusFixture(about: false)..['api'] = 3;
    final controller = AboutController();
    await controller.refresh();
    expect(controller.snapshot.status, null);
    expect(controller.snapshot.errors['模块'], contains('升级'));
    expect(
      calls.where((c) => (c.arguments as Map?)?['args']?.first == 'about'),
      isEmpty,
    );
    controller.dispose();
  });
  test('refresh invalidates provenance after SO replacement and never mutates module', () async {
    final controller = AboutController();
    await controller.refresh();
    expect(controller.snapshot.provenance.verified, true);
    currentStatus = statusFixture(hash: 'b' * 64);
    await controller.refresh();
    expect(controller.snapshot.provenance.verified, false);
    for (final call in calls.where((c) => c.method == 'exec')) {
      final args = call.arguments as Map;
      expect(
        (args['args'] as List?)?.first ?? args['cmd'],
        anyOf('status', 'about'),
      );
    }
    controller.dispose();
  });
  test('concurrent refresh requests share one collection', () async {
    barrier = Completer<void>();
    final controller = AboutController();
    final a = controller.refresh();
    final b = controller.refresh();
    expect(identical(a, b), true);
    barrier!.complete();
    await a;
    expect(calls.where((c) => c.method == 'environmentInfo').length, 1);
    controller.dispose();
  });
  test(
    'invalidating an in-flight snapshot cannot restore stale provenance',
    () async {
      barrier = Completer<void>();
      final controller = AboutController();
      final pending = controller.refresh();
      controller.invalidate();
      barrier!.complete();
      await pending;
      expect(controller.loaded, false);
      expect(controller.snapshot.status, null);
      expect(controller.snapshot.provenance.verified, false);
      await controller.refresh();
      expect(controller.loaded, true);
      expect(controller.snapshot.provenance.verified, true);
      controller.dispose();
    },
  );
  testWidgets(
    'clipboard and diagnostic export use the visible snapshot and report the output path',
    (tester) async {
      String? clipboard;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              clipboard = (call.arguments as Map)['text'] as String;
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final controller = AboutController();
      await controller.refresh();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: AboutPage(controller: controller, active: true)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('复制诊断摘要'),
        600,
        maxScrolls: 50,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('复制诊断摘要'));
      await tester.pumpAndSettle();
      expect(clipboard, controller.snapshot.summary);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.text('导出诊断包'));
      await tester.pumpAndSettle();
      expect(find.textContaining('rdoc_diag_test.txt'), findsOneWidget);
      final export = calls.lastWhere((c) => c.method == 'exec');
      final args = (export.arguments as Map)['args'] as List;
      expect(args[1], '--app-summary-base64');
      expect(
        utf8.decode(base64Decode(args[2] as String)),
        controller.snapshot.summary,
      );
      await tester.scrollUntilVisible(
        find.text('开源许可（离线）'),
        400,
        maxScrolls: 30,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('开源许可（离线）'));
      await tester.pumpAndSettle();
      expect(find.byType(LicensePage), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );
  testWidgets('environment sections expand and reopen with selectable data', (
    tester,
  ) async {
    final controller = AboutController();
    await controller.refresh();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AboutPage(controller: controller, active: true)),
      ),
    );
    await tester.pumpAndSettle();
    for (final title in ['手机环境', '图形与运行状态']) {
      final tile = find.widgetWithText(ExpansionTile, title);
      for (var repeat = 0; repeat < 2; repeat++) {
        await tester.scrollUntilVisible(
          find.text(title),
          400,
          maxScrolls: 50,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text(title));
        await tester.pumpAndSettle();
        expect(tester.takeException(), null);
        expect(
          find.descendant(of: tile, matching: find.byType(SelectableText)),
          findsWidgets,
        );
        await controller.refresh();
        await tester.pumpAndSettle();
        expect(tester.takeException(), null);
        await tester.tap(find.text(title));
        await tester.pumpAndSettle();
        expect(tester.takeException(), null);
        expect(
          find.descendant(of: tile, matching: find.byType(SelectableText)),
          findsNothing,
        );
      }
    }
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
  testWidgets(
    'settings opens a full-screen about route lazily and preserves scroll on both back actions',
    (tester) async {
      await tester.pumpWidget(const ConsoleApp());
      await tester.pumpAndSettle();
      expect(find.byType(NavigationDestination), findsNWidgets(3));
      expect(find.widgetWithText(NavigationDestination, '关于'), findsNothing);
      expect(calls.where((c) => c.method == 'environmentInfo'), isEmpty);
      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();
      expect(calls.where((c) => c.method == 'environmentInfo'), isEmpty);
      await openAbout(tester);
      expect(calls.where((c) => c.method == 'environmentInfo').length, 1);
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.widgetWithText(AppBar, '关于'), findsOneWidget);
      expect(find.byType(BackButton), findsOneWidget);
      expect(find.text('RDC Parasite'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      final scrollable = find
          .descendant(
            of: find.byType(SettingsPage),
            matching: find.byType(Scrollable),
          )
          .first;
      final offset = tester.state<ScrollableState>(scrollable).position.pixels;
      expect(offset, greaterThan(0));
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        2,
      );
      await openAbout(tester);
      expect(calls.where((c) => c.method == 'environmentInfo').length, 1);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.state<ScrollableState>(scrollable).position.pixels, offset);
      expect(find.byType(NavigationDestination), findsNWidgets(3));
      expect(tester.takeException(), null);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('about remains accessible without module status', (tester) async {
    rootFails = true;
    await tester.pumpWidget(const ConsoleApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.textContaining('读不到模块状态'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('读不到模块状态'), findsOneWidget);
    await openAbout(tester);
    expect(find.byType(AboutScreen), findsOneWidget);
    expect(aboutState.snapshot.app['version'], '9.8.7');
    expect(aboutState.snapshot.status, null);
    expect(aboutState.snapshot.errors['模块'], contains('timeout'));
    expect(tester.takeException(), null);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'about recollects invalidated snapshots while open and on reentry',
    (tester) async {
      await tester.pumpWidget(const ConsoleApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();
      await openAbout(tester);
      currentStatus = statusFixture(hash: 'b' * 64);
      await appState.refresh();
      await tester.pumpAndSettle();
      expect(calls.where((c) => c.method == 'environmentInfo').length, 2);
      expect(aboutState.snapshot.status!.layerSha, 'b' * 64);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      currentStatus = statusFixture(hash: 'c' * 64);
      await appState.refresh();
      await tester.pumpAndSettle();
      expect(aboutState.loaded, false);
      expect(calls.where((c) => c.method == 'environmentInfo').length, 2);
      await openAbout(tester);
      expect(calls.where((c) => c.method == 'environmentInfo').length, 3);
      expect(aboutState.snapshot.status!.layerSha, 'c' * 64);
      expect(tester.takeException(), null);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'about toolbar refresh retains the snapshot and disables duplicate refresh',
    (tester) async {
      await tester.pumpWidget(const ConsoleApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();
      await openAbout(tester);
      final snapshot = aboutState.snapshot;
      barrier = Completer<void>();
      addTearDown(() {
        if (!barrier!.isCompleted) barrier!.complete();
      });
      await tester.tap(find.byTooltip('刷新信息'));
      await tester.pump();
      expect(aboutState.loading, true);
      expect(identical(aboutState.snapshot, snapshot), true);
      final refreshButton = find.widgetWithIcon(IconButton, Icons.refresh);
      expect(tester.widget<IconButton>(refreshButton).onPressed, null);
      barrier!.complete();
      await tester.pumpAndSettle();
      expect(aboutState.loading, false);
      expect(calls.where((c) => c.method == 'environmentInfo').length, 2);
      expect(tester.widget<IconButton>(refreshButton).onPressed, isNotNull);
      expect(tester.takeException(), null);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'small screen and large text show readable dark page without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = AboutController();
      await controller.refresh();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.8)),
            child: AboutScreen(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), null);
      await tester.scrollUntilVisible(
        find.text('复制诊断摘要'),
        400,
        maxScrolls: 70,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.takeException(), null);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );
}
