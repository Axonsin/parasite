import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parasite_console/main.dart';
import 'package:parasite_console/pages.dart';
import 'package:parasite_console/parasite.dart';

const fixture = CaptureFile(
  name: 'game_frame1.rdc',
  size: 41924713,
  mtime: 1791045120,
  package: 'com.example.game',
  origin: 'media',
  path: '/storage/emulated/0/Android/media/com.example.game/files/RenderDoc/game_frame1.rdc',
);

// a capture the module already moved into the console's own RenderDoc folder
const collectedFixture = CaptureFile(
  name: 'com.example.game_2026.10.04_01.07_frame100.rdc',
  size: 40923524,
  mtime: 1792165920,
  package: 'com.example.game',
  origin: 'media',
  path:
      '/storage/emulated/0/Android/media/com.rdcparasite.console/files/RenderDoc/com.example.game_2026.10.04_01.07_frame100.rdc',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.rdcparasite.console/module');
  final calls = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> jobs = [];

  setUp(() {
    calls.clear();
    jobs = [
      {
        'id': 'job-done',
        'name': 'game_frame1.rdc',
        'state': 'done',
        'bytes': 10,
        'total': 10,
        'path': 'Download/RDCParasite/game_frame1.rdc',
        'uri': 'content://test/1',
        'updated': 1791045120,
      },
      {
        'id': 'job-error',
        'name': 'game_frame2.rdc',
        'state': 'error',
        'error': 'boom',
        'updated': 1791045300,
      },
    ];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add({'method': call.method, 'args': call.arguments});
          switch (call.method) {
            case 'exportState':
              return jobs;
            case 'notificationState':
              return {'enabled': true, 'exportChannelEnabled': true};
            case 'deleteExport':
              jobs.removeWhere(
                (j) => j['id'] == (call.arguments as Map)['id'],
              );
              return null;
            case 'startExport':
              return {'id': 'new-job'};
            default:
              return null; // thumbnail, sharePath, openFolder, ...
          }
        });
  });

  Future<void> pumpTile(WidgetTester tester) => tester.pumpWidget(
    const MaterialApp(
      home: Scaffold(body: SizedBox(width: 400, child: CaptureTile(capture: fixture, modern: true))),
    ),
  );

  testWidgets('tile offers a more icon instead of an export button', (tester) async {
    await pumpTile(tester);
    expect(find.byKey(const ValueKey('capture-more')), findsOneWidget);
    expect(find.text('导出到 Download'), findsNothing);
    // timestamp moved to the bottom-left row, subtitle keeps only the size
    expect(find.text(fixture.stampText), findsOneWidget);
    expect(find.text(fixture.sizeText), findsOneWidget);
  });

  testWidgets('capture timestamp remains readable against a dark card', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(useMaterial3: true),
      home: const Scaffold(body: CaptureTile(capture: fixture, modern: true)),
    ));
    final stamp = tester.widget<Text>(find.text(fixture.stampText));
    final theme = Theme.of(tester.element(find.text(fixture.stampText)));
    final foreground = stamp.style!.color!.computeLuminance();
    final background = theme.cardColor.computeLuminance();
    expect((foreground + 0.05) / (background + 0.05), greaterThan(4.5));
  });

  testWidgets('more icon and long-press both open the action sheet', (tester) async {
    await pumpTile(tester);
    await tester.tap(find.byKey(const ValueKey('capture-more')));
    await tester.pumpAndSettle();
    expect(find.text('导出到 Download'), findsOneWidget);
    expect(find.text('打开所在文件夹'), findsOneWidget);
    expect(find.text('分享'), findsOneWidget);
    await tester.tap(find.text('分享'));
    await tester.pumpAndSettle();
    expect(
      calls.where((c) => c['method'] == 'sharePath').single['args']['path'],
      fixture.path,
    );

    await tester.longPress(find.text('game_frame1.rdc'));
    await tester.pumpAndSettle();
    expect(find.text('打开所在文件夹'), findsOneWidget);
    await tester.tap(find.text('打开所在文件夹'));
    await tester.pumpAndSettle();
    expect(
      calls.where((c) => c['method'] == 'openFolder').single['args']['path'],
      fixture.path,
    );
  });

  testWidgets('collected capture shares straight from the parasite folder', (tester) async {    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(width: 400, child: CaptureTile(capture: collectedFixture, modern: true)),
        ),
      ),
    );
    expect(find.text(collectedFixture.sizeText), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('capture-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('分享'));
    await tester.pumpAndSettle();
    expect(
      calls.where((c) => c['method'] == 'sharePath').single['args']['path'],
      collectedFixture.path,
    );
  });

  testWidgets('sheet export reuses the export channel arguments', (tester) async {
    await pumpTile(tester);
    await tester.tap(find.byKey(const ValueKey('capture-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导出到 Download'));
    await tester.pumpAndSettle();
    final args =
        (calls.where((c) => c['method'] == 'startExport').single['args'] as Map)
            .cast<String, dynamic>();
    expect(args['name'], fixture.name);
    expect(args['package'], fixture.package);
    expect(args['origin'], fixture.origin);
  });

  test('timeline interleaves captures and export records newest first', () {
    final caps = [
      const CaptureFile(
        captureId: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        name: 'old.rdc',
        size: 1,
        mtime: 100,
        package: 'com.example.game',
        origin: 'media',
        path: '/x/old.rdc',
      ),
      const CaptureFile(
        captureId: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
        name: 'new.rdc',
        size: 1,
        mtime: 300,
        package: 'com.other.game',
        origin: 'media',
        path: '/x/new.rdc',
      ),
    ];
    final jobs = [
      {'id': 'j1', 'name': 'old.rdc', 'state': 'done', 'updated': 200},
      {'id': 'j2', 'name': 'new.rdc', 'state': 'error', 'updated': 300},
    ];
    final keys = buildCaptureTimeline(caps, jobs).map((w) => w.key).toList();
    // newest first; the 300 tie puts the export record before its capture,
    // and the two games are not separated
    expect(keys, [
      const ValueKey('export-record/j2'),
      const ValueKey('bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'),
      const ValueKey('export-record/j1'),
      const ValueKey('aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'),
    ]);
  });

  testWidgets('notice cards align full width and terminal jobs can be deleted', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    // the timeline only merges export records on API 3
    appState.state = ParasiteState.fromJson({
      'api': 4,
      'config': {'targets': 'com.example.game', 'active_target': 'com.example.game'},
      'captures': [],
    });
    addTearDown(() => appState.state = null);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: CapturesPage())),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('export-record/job-done')), findsOneWidget);
    expect(find.byKey(const ValueKey('export-record/job-error')), findsOneWidget);
    final cards = tester.widgetList<Card>(find.byType(Card)).toList();
    // stats card + two export records
    expect(cards.length, 3);
    // stretch: every card spans the body width, not its own text width
    final widths = cards.map((c) => tester.getSize(find.byWidget(c)).width);
    expect(widths.every((w) => (w - widths.first).abs() < 0.5), isTrue);
    expect(widths.first, greaterThan(340));
    // each notice card carries a bottom-left record stamp
    expect(find.text(formatStamp(1791045120)), findsOneWidget);
    expect(find.text(formatStamp(1791045300)), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('delete-export/job-done')));
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      calls.where((c) => c['method'] == 'deleteExport').single['args']['id'],
      'job-done',
    );
  });
  testWidgets('hidden and background captures do not poll, and only one poll can run', (tester) async {
    final response = Completer<List<Map<String, dynamic>>>();
    var polls = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'exportState') { polls++; return response.future; }
      if (call.method == 'notificationState') return <String,dynamic>{};
      return null;
    });
    Future<void> page(bool active) => tester.pumpWidget(MaterialApp(home: Scaffold(body: CapturesPage(active: active))));
    await page(false); await tester.pump(const Duration(seconds: 3));
    expect(polls, 0);
    await page(true); await tester.pump(const Duration(seconds: 4));
    expect(polls, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    response.complete([]); await tester.pump(const Duration(seconds: 3));
    expect(polls, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(); expect(polls, 2);
    await page(false); await tester.pump(const Duration(seconds: 3)); expect(polls, 2);
  });

}
