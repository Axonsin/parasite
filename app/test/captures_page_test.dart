import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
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

  testWidgets('notice cards align full width and terminal jobs can be deleted', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ExportCard())),
    );
    await tester.pump(const Duration(milliseconds: 50));
    final cards = tester.widgetList<Card>(find.byType(Card)).toList();
    expect(cards.length, 2);
    // stretch: both cards span the body width, not their own text width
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
}
