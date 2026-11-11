import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parasite_console/main.dart';
import 'package:parasite_console/pages.dart';
import 'package:parasite_console/parasite.dart';
import 'support/l10n_harness.dart';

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
  path: '/storage/emulated/0/Android/media/com.rdcparasite.console/files/RenderDoc/com.example.game_2026.10.04_01.07_frame100.rdc',
);

void main() {
  // The suite asserts the original Chinese copy; pin the controller too.
  setUp(() => pinLocale('zh'));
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
          if (call.method == 'getLanguage') return 'zh';
          if (call.method == 'setLanguage') return null;
          calls.add({'method': call.method, 'args': call.arguments});
          switch (call.method) {
            case 'exportState':
              return jobs;
            case 'notificationState':
              return {'enabled': true, 'exportChannelEnabled': true};
            case 'deleteExport':
              jobs.removeWhere((j) => j['id'] == (call.arguments as Map)['id']);
              return null;
            case 'startExport':
              return {'id': 'new-job'};
            case 'exec':
              return {'code': 0, 'stdout': 'ok', 'stderr': ''};
            default:
              return null; // thumbnail, sharePath, openFolder, ...
          }
        });
  });

  Future<void> pumpTile(WidgetTester tester) => tester.pumpWidget(
    localizedApp(
      const Scaffold(
        body: SizedBox(width: 400, child: CaptureTile(capture: fixture)),
      ),
    ),
  );

  /// Two captures; enough page plumbing for selection, search and batch ops.
  Future<void> pumpPageWithCaptures(
    WidgetTester tester, {
    void Function(bool, int)? onSelectionChanged,
  }) async {
    appState.state = ParasiteState.fromJson({
      'api': 4,
      'config': {
        'targets': 'com.example.game',
        'active_target': 'com.example.game',
      },
      'captures': [
        {
          'capture_id': '1111',
          'name': 'alpha_frame1.rdc',
          'package': 'com.alpha.game',
          'origin': 'media',
          'size': 10,
          'mtime': 200,
          'path': '/x/alpha_frame1.rdc',
        },
        {
          'capture_id': '2222',
          'name': 'beta_frame2.rdc',
          'package': 'com.beta.game',
          'origin': 'media',
          'size': 20,
          'mtime': 100,
          'path': '/x/beta_frame2.rdc',
        },
      ],
    });
    addTearDown(() => appState.state = null);
    jobs = [];
    await tester.pumpWidget(
      localizedApp(
        Scaffold(
          body: CapturesPage(onSelectionChanged: onSelectionChanged),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }

  /// Selection recolors the card theme's own hairline (Card.shape.side), so
  /// read it back from the card widget instead of hunting for overlay widgets.
  bool tileSelected(WidgetTester tester, String name) {
    final card = tester.widget<Card>(
      find.ancestor(of: find.text(name), matching: find.byType(Card)).first,
    );
    return ((card.shape as RoundedRectangleBorder?)?.side.width ?? 0) > 1;
  }

  /// find.byType(PopScope) misses the instantiated generic type; match by
  /// predicate instead. Offstage counts too: switching tabs keeps the captures
  /// page mounted inside the IndexedStack.
  PopScope popScope(WidgetTester tester) => tester
      .widgetList<PopScope>(
        find.byWidgetPredicate((w) => w is PopScope, skipOffstage: false),
      )
      .single;

  testWidgets('tile offers a more icon instead of an export button', (
    tester,
  ) async {
    await pumpTile(tester);
    expect(find.byKey(const ValueKey('capture-more')), findsOneWidget);
    expect(find.text('导出到 Download'), findsNothing);
    // timestamp moved to the bottom-left row, subtitle keeps only the size
    expect(find.text(fixture.stampText), findsOneWidget);
    expect(find.text(fixture.sizeText), findsOneWidget);
  });

  testWidgets('capture timestamp remains readable against a dark card', (
    tester,
  ) async {
    await tester.pumpWidget(
      localizedApp(
        const Scaffold(body: CaptureTile(capture: fixture)),
        theme: ThemeData.dark(useMaterial3: true),
      ),
    );
    final stamp = tester.widget<Text>(find.text(fixture.stampText));
    final theme = Theme.of(tester.element(find.text(fixture.stampText)));
    final foreground = stamp.style!.color!.computeLuminance();
    final background = theme.cardColor.computeLuminance();
    expect((foreground + 0.05) / (background + 0.05), greaterThan(4.5));
  });

  testWidgets('more icon opens the action sheet', (tester) async {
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

    await tester.tap(find.byKey(const ValueKey('capture-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('打开所在文件夹'));
    await tester.pumpAndSettle();
    expect(
      calls.where((c) => c['method'] == 'openFolder').single['args']['path'],
      fixture.path,
    );
  });

  testWidgets('collected capture shares straight from the parasite folder', (
    tester,
  ) async {
    await tester.pumpWidget(
      localizedApp(
        const Scaffold(
          body: SizedBox(
            width: 400,
            child: CaptureTile(capture: collectedFixture),
          ),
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

  testWidgets('tile delete asks for confirmation before deleting', (
    tester,
  ) async {
    await pumpTile(tester);
    await tester.tap(find.byTooltip('删除 ${fixture.name}'));
    await tester.pumpAndSettle();
    expect(find.text('删除该截帧？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(calls.where((c) => c['method'] == 'exec'), isEmpty);

    await tester.tap(find.byTooltip('删除 ${fixture.name}'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    final deletes = calls
        .where((c) => c['method'] == 'exec')
        .map((c) => (c['args'] as Map)['args'])
        .where((args) => (args as List).take(2).join(' ') == 'capture delete')
        .toList();
    expect(deletes, [
      ['capture', 'delete', fixture.captureId],
    ]);
  });

  testWidgets(
    'long-press enters multi-select; taps toggle and the callback tracks it',
    (tester) async {
      final records = <(bool, int)>[];
      await pumpPageWithCaptures(
        tester,
        onSelectionChanged: (s, n) => records.add((s, n)),
      );

      await tester.longPress(find.text('alpha_frame1.rdc'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(records.last, (true, 1));
      expect(tileSelected(tester, 'alpha_frame1.rdc'), isTrue);
      expect(tileSelected(tester, 'beta_frame2.rdc'), isFalse);

      // tap toggles in selection mode
      await tester.tap(find.text('beta_frame2.rdc'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(records.last, (true, 2));
      expect(tileSelected(tester, 'beta_frame2.rdc'), isTrue);
      await tester.tap(find.text('beta_frame2.rdc'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(records.last, (true, 1));
      expect(tileSelected(tester, 'beta_frame2.rdc'), isFalse);

      // leaving selection clears the outline
      tester
          .state<CapturesPageState>(find.byType(CapturesPage))
          .exitSelection();
      await tester.pump(const Duration(milliseconds: 50));
      expect(records.last, (false, 0));
      expect(tileSelected(tester, 'alpha_frame1.rdc'), isFalse);
    },
  );

  testWidgets(
    'selection batch actions: select all, export, delete with confirm',
    (tester) async {
      await pumpPageWithCaptures(tester);
      final pageState = tester.state<CapturesPageState>(
        find.byType(CapturesPage),
      );

      pageState.toggleSelectAllVisible();
      await tester.pump(const Duration(milliseconds: 50));
      expect(tileSelected(tester, 'alpha_frame1.rdc'), isTrue);
      expect(tileSelected(tester, 'beta_frame2.rdc'), isTrue);

      // batch export queues one job per capture, without a refresh per item
      final before = calls.where((c) => c['method'] == 'exec').length;
      await pageState.exportSelected();
      await tester.pump(const Duration(milliseconds: 50));
      final exports = calls
          .where((c) => c['method'] == 'startExport')
          .map((c) => (c['args'] as Map)['name'])
          .toSet();
      expect(exports, {'alpha_frame1.rdc', 'beta_frame2.rdc'});
      expect(calls.where((c) => c['method'] == 'exec').length, before);

      // batch delete confirms once, then deletes every selected capture
      // (export exits the selection when it queues, so select again first)
      pageState.toggleSelectAllVisible();
      await tester.pump(const Duration(milliseconds: 50));
      final deleting = pageState.deleteSelected();
      await tester.pumpAndSettle();
      expect(find.text('删除 2 项产物？'), findsOneWidget);
      await tester.tap(find.text('删除'));
      await deleting;
      await tester.pumpAndSettle();
      final deleted = calls
          .where((c) => c['method'] == 'exec')
          .map((c) => (c['args'] as Map)['args'])
          .where((args) => (args as List).take(2).join(' ') == 'capture delete')
          .toSet();
      expect(deleted.length, 2);
      expect(tileSelected(tester, 'alpha_frame1.rdc'), isFalse);
      expect(tileSelected(tester, 'beta_frame2.rdc'), isFalse);
    },
  );

  testWidgets('select-all is a toggle and only covers the visible matches', (
    tester,
  ) async {
    final records = <(bool, int)>[];
    await pumpPageWithCaptures(
      tester,
      onSelectionChanged: (s, n) => records.add((s, n)),
    );
    final pageState = tester.state<CapturesPageState>(
      find.byType(CapturesPage),
    );

    pageState.toggleSelectAllVisible();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tileSelected(tester, 'alpha_frame1.rdc'), isTrue);
    expect(tileSelected(tester, 'beta_frame2.rdc'), isTrue);

    // the second click must deselect, not re-add
    pageState.toggleSelectAllVisible();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tileSelected(tester, 'alpha_frame1.rdc'), isFalse);
    expect(tileSelected(tester, 'beta_frame2.rdc'), isFalse);
    expect(records.last, (false, 0));

    // with a filter active, select-all only claims the visible matches
    await tester.enterText(
      find.byKey(const ValueKey('capture-search')),
      'alpha',
    );
    await tester.pump(const Duration(milliseconds: 50));
    pageState.toggleSelectAllVisible();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tileSelected(tester, 'alpha_frame1.rdc'), isTrue);
    await tester.enterText(find.byKey(const ValueKey('capture-search')), '');
    await tester.pump(const Duration(milliseconds: 50));
    // the hidden beta was never claimed
    expect(tileSelected(tester, 'alpha_frame1.rdc'), isTrue);
    expect(tileSelected(tester, 'beta_frame2.rdc'), isFalse);
  });

  testWidgets('batch export keeps unsubmitted captures selected on failure', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getLanguage') return 'zh';
      if (call.method == 'setLanguage') return null;
      calls.add({'method': call.method, 'args': call.arguments});
      switch (call.method) {
        case 'exportState':
          return jobs;
        case 'notificationState':
          return {'enabled': true, 'exportChannelEnabled': true};
        case 'startExport':
          final name = (call.arguments as Map)['name'];
          if (name == 'beta_frame2.rdc') {
            throw PlatformException(code: 'ENOSPC');
          }
          return {'id': 'job-$name'};
        case 'exec':
          return {'code': 0, 'stdout': 'ok', 'stderr': ''};
        default:
          return null;
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await pumpPageWithCaptures(tester);
    final pageState = tester.state<CapturesPageState>(
      find.byType(CapturesPage),
    );

    pageState.toggleSelectAllVisible();
    await tester.pump(const Duration(milliseconds: 50));
    await pageState.exportSelected();
    await tester.pump(const Duration(milliseconds: 50));

    // the succeeded alpha left the selection; the failed beta stays for a retry
    expect(tileSelected(tester, 'alpha_frame1.rdc'), isFalse);
    expect(tileSelected(tester, 'beta_frame2.rdc'), isTrue);
  });

  testWidgets('a marquee-triggering app label keeps the timeline layout sane', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    appState.apps = const [
      AppEntry(package: 'com.alpha.game', label: '一个特别特别特别特别特别特别特别特别长的游戏名字'),
    ];
    addTearDown(() => appState.apps = const []);
    await pumpPageWithCaptures(tester);
    // no layout exception, and the timeline keeps its two-column geometry
    expect(tester.takeException(), isNull);
    expect(find.text('alpha_frame1.rdc'), findsOneWidget);
    await tester.pumpWidget(const SizedBox()); // dispose cancels the hold timer
  });

  testWidgets('entering multi-select never changes the tile widths', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpPageWithCaptures(tester);
    double width(String name) => tester
        .getSize(
          find.ancestor(of: find.text(name), matching: find.byType(Card)),
        )
        .width;
    final beforeAlpha = width('alpha_frame1.rdc');
    final beforeBeta = width('beta_frame2.rdc');

    await tester.longPress(find.text('alpha_frame1.rdc'));
    await tester.pump(const Duration(milliseconds: 50));
    // both the selected tile and its untouched neighbours keep their geometry
    expect(width('alpha_frame1.rdc'), beforeAlpha);
    expect(width('beta_frame2.rdc'), beforeBeta);
    // and the row actions stay in place — hiding them would reflow the row
    expect(find.byKey(const ValueKey('capture-more')), findsNWidgets(2));
  });

  testWidgets(
    'compact layout moves the search to its own row but keeps it usable',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await pumpPageWithCaptures(tester);
      final field = find.byKey(const ValueKey('capture-search'));
      expect(field, findsOneWidget);
      // the editable region stays wide enough to be worth typing into
      expect(tester.getSize(field).width, greaterThan(200));
      await tester.enterText(field, 'alpha');
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('beta_frame2.rdc'), findsNothing);
    },
  );

  testWidgets('busy state keeps the selection and skips the batch actions', (
    tester,
  ) async {
    final records = <(bool, int)>[];
    await pumpPageWithCaptures(
      tester,
      onSelectionChanged: (s, n) => records.add((s, n)),
    );
    final pageState = tester.state<CapturesPageState>(
      find.byType(CapturesPage),
    );
    pageState.toggleSelectAllVisible();
    await tester.pump(const Duration(milliseconds: 50));
    expect(records.last, (true, 2));

    appState.busy = true;
    addTearDown(() => appState.busy = false);
    await pageState.shareSelected();
    await tester.pump(const Duration(milliseconds: 50));
    expect(calls.where((c) => c['method'] == 'sharePath'), isEmpty);
    expect(records.last, (true, 2));

    await pageState.deleteSelected();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('删除 2 项产物？'), findsNothing);
    expect(records.last, (true, 2));
  });

  testWidgets('selection prunes captures that no longer exist', (tester) async {
    final records = <(bool, int)>[];
    await pumpPageWithCaptures(
      tester,
      onSelectionChanged: (s, n) => records.add((s, n)),
    );
    final pageState = tester.state<CapturesPageState>(
      find.byType(CapturesPage),
    );
    pageState.toggleSelectAllVisible();
    await tester.pump(const Duration(milliseconds: 50));
    expect(records.last, (true, 2));

    // the authoritative list loses beta (deleted somewhere else); a real
    // refresh ends with a notifyListeners, which the test replays directly
    // ignore: invalid_use_of_protected_member
    appState
      ..state = ParasiteState.fromJson({
        'api': 4,
        'config': {'targets': 'p', 'active_target': 'p'},
        'captures': [
          {
            'capture_id': '1111',
            'name': 'alpha_frame1.rdc',
            'package': 'com.alpha.game',
            'origin': 'media',
            'size': 10,
            'mtime': 200,
            'path': '/x/alpha_frame1.rdc',
          },
        ],
      })
      ..notifyListeners();
    // a bare CapturesPage has no appState listener of its own; re-pumping the
    // page replays the rebuild the notification would have triggered
    await tester.pumpWidget(
      localizedApp(
        Scaffold(
          body: CapturesPage(onSelectionChanged: (s, n) => records.add((s, n))),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(records.last, (true, 1));
  });

  testWidgets('multi-select swaps the app bar; close and back both exit', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const eventChannels = [
      'com.rdcparasite.console/control_results',
      'com.rdcparasite.console/capture_notifications',
      'com.rdcparasite.console/progress',
      'com.rdcparasite.console/overlay',
    ];
    for (final name in eventChannels) {
      messenger.setMockMethodCallHandler(
        MethodChannel(name),
        (_) async => null,
      );
    }
    addTearDown(() {
      for (final name in eventChannels) {
        messenger.setMockMethodCallHandler(MethodChannel(name), null);
      }
    });
    await pumpPageWithCaptures(
      tester,
    ); // primes appState before HomePage reads it
    await tester.pumpWidget(localizedApp(HomePage()));
    await tester.pump(const Duration(milliseconds: 100));
    // PageView builds the destination as the transition approaches it; wait
    // for the neighbor to be laid out before interacting with a capture.
    await tester.tap(find.text('产物'));
    await tester.pumpAndSettle();
    expect(find.text('Parasite'), findsOneWidget);

    await tester.longPress(find.text('alpha_frame1.rdc'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('已选 1 项'), findsOneWidget);
    expect(find.text('Parasite'), findsNothing);
    // interception only applies while the artifacts tab is the visible one
    expect(popScope(tester).canPop, isFalse);
    await tester.tap(find.text('控制'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(popScope(tester).canPop, isTrue);
    await tester.tap(find.text('产物'));
    await tester.pumpAndSettle();
    expect(popScope(tester).canPop, isFalse);

    await tester.tap(find.byTooltip('退出多选'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Parasite'), findsOneWidget);
    expect(find.text('已选 1 项'), findsNothing);

    // the system back gesture exits selection instead of leaving the app;
    // handlePopRoute reports true even when PopScope only intercepts it
    await tester.longPress(find.text('alpha_frame1.rdc'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('已选 1 项'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Parasite'), findsOneWidget);
    expect(find.text('已选 1 项'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('sheet export reuses the export channel arguments', (
    tester,
  ) async {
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

  testWidgets(
    'notice cards align full width and terminal jobs can be deleted',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      appState.state = ParasiteState.fromJson({
        'api': 4,
        'config': {
          'targets': 'com.example.game',
          'active_target': 'com.example.game',
        },
        'captures': [],
      });
      addTearDown(() => appState.state = null);
      await tester.pumpWidget(
        localizedApp(const Scaffold(body: CapturesPage())),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.byKey(const ValueKey('export-record/job-done')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('export-record/job-error')),
        findsOneWidget,
      );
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
    },
  );
  testWidgets(
    'hidden and background captures do not poll, and only one poll can run',
    (tester) async {
      final response = Completer<List<Map<String, dynamic>>>();
      var polls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'getLanguage') return 'zh';
            if (call.method == 'setLanguage') return null;
            if (call.method == 'exportState') {
              polls++;
              return response.future;
            }
            if (call.method == 'notificationState') return <String, dynamic>{};
            return null;
          });
      Future<void> page(bool active) => tester.pumpWidget(
        localizedApp(Scaffold(body: CapturesPage(active: active))),
      );
      await page(false);
      await tester.pump(const Duration(seconds: 3));
      expect(polls, 0);
      await page(true);
      await tester.pump(const Duration(seconds: 4));
      expect(polls, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      response.complete([]);
      await tester.pump(const Duration(seconds: 3));
      expect(polls, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(polls, 2);
      await page(false);
      await tester.pump(const Duration(seconds: 3));
      expect(polls, 2);
    },
  );

  testWidgets(
    'search filters tiles by name or package and keeps global totals',
    (tester) async {
      appState.state = ParasiteState.fromJson({
        'api': 4,
        'config': {
          'targets': 'com.example.game',
          'active_target': 'com.example.game',
        },
        'captures': [
          {
            'capture_id': '1111',
            'name': 'alpha_frame1.rdc',
            'package': 'com.alpha.game',
            'origin': 'media',
            'size': 10,
            'mtime': 200,
            'path': '/x/alpha_frame1.rdc',
          },
          {
            'capture_id': '2222',
            'name': 'beta_frame2.rdc',
            'package': 'com.beta.game',
            'origin': 'media',
            'size': 20,
            'mtime': 100,
            'path': '/x/beta_frame2.rdc',
          },
        ],
      });
      addTearDown(() => appState.state = null);
      jobs = [];
      await tester.pumpWidget(
        localizedApp(const Scaffold(body: CapturesPage())),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const ValueKey('capture-search')), findsOneWidget);
      expect(find.text('alpha_frame1.rdc'), findsOneWidget);
      expect(find.text('beta_frame2.rdc'), findsOneWidget);
      // the summary card counts the storage, not the current view
      expect(find.text('2'), findsOneWidget);

      // case-insensitive: the query matches by name
      await tester.enterText(
        find.byKey(const ValueKey('capture-search')),
        'ALPHA',
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('alpha_frame1.rdc'), findsOneWidget);
      expect(find.text('beta_frame2.rdc'), findsNothing);
      expect(find.text('2'), findsOneWidget);

      // the same query also matches by package
      await tester.enterText(
        find.byKey(const ValueKey('capture-search')),
        'com.beta',
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('alpha_frame1.rdc'), findsNothing);
      expect(find.text('beta_frame2.rdc'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('capture-search')),
        'zzz',
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('没有匹配「zzz」的产物'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('alpha_frame1.rdc'), findsOneWidget);
      expect(find.text('beta_frame2.rdc'), findsOneWidget);
      expect(find.text('没有匹配「zzz」的产物'), findsNothing);
    },
  );

  testWidgets('the search field is hidden when there is nothing to search', (
    tester,
  ) async {
    appState.state = ParasiteState.fromJson({
      'api': 4,
      'config': {
        'targets': 'com.example.game',
        'active_target': 'com.example.game',
      },
      'captures': [],
    });
    addTearDown(() => appState.state = null);
    jobs = [];
    await tester.pumpWidget(
      localizedApp(const Scaffold(body: CapturesPage())),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('capture-search')), findsNothing);
    expect(find.text('还没有截帧产物'), findsOneWidget);
  });

  testWidgets('reveal clears a filter that hides the notified capture', (
    tester,
  ) async {
    appState.state = ParasiteState.fromJson({
      'api': 4,
      'config': {
        'targets': 'com.example.game',
        'active_target': 'com.example.game',
      },
      'captures': [
        {
          'capture_id': '1111',
          'name': 'alpha_frame1.rdc',
          'package': 'com.alpha.game',
          'origin': 'media',
          'size': 10,
          'mtime': 200,
          'path': '/x/alpha_frame1.rdc',
        },
        {
          'capture_id': '2222',
          'name': 'beta_frame2.rdc',
          'package': 'com.beta.game',
          'origin': 'media',
          'size': 20,
          'mtime': 100,
          'path': '/x/beta_frame2.rdc',
        },
      ],
    });
    addTearDown(() => appState.state = null);
    jobs = [];
    await tester.pumpWidget(
      localizedApp(const Scaffold(body: CapturesPage())),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.enterText(
      find.byKey(const ValueKey('capture-search')),
      'alpha',
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('beta_frame2.rdc'), findsNothing);

    final pageState = tester.state<CapturesPageState>(
      find.byType(CapturesPage),
    );
    final done = pageState.reveal('2222');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 300));
    await done;
    expect(find.text('beta_frame2.rdc'), findsOneWidget);
    expect(find.text('alpha_frame1.rdc'), findsOneWidget);
    // let the highlight timer run out so no timer is left pending
    await tester.pump(const Duration(seconds: 3, milliseconds: 200));
  });

  testWidgets('search matches the owning app display label', (tester) async {
    appState.apps = const [
      AppEntry(package: 'com.miHoYo.hkrpg', label: '崩坏：星穹铁道'),
    ];
    addTearDown(() => appState.apps = const []);
    appState.state = ParasiteState.fromJson({
      'api': 4,
      'config': {
        'targets': 'com.miHoYo.hkrpg',
        'active_target': 'com.miHoYo.hkrpg',
      },
      'captures': [
        {
          'capture_id': '3333',
          'name': 'com.miHoYo.hkrpg_2026.10.15_frame1.rdc',
          'package': 'com.miHoYo.hkrpg',
          'origin': 'media',
          'size': 10,
          'mtime': 300,
          'path': '/x/com.miHoYo.hkrpg_2026.10.15_frame1.rdc',
        },
      ],
    });
    addTearDown(() => appState.state = null);
    jobs = [];
    await tester.pumpWidget(
      localizedApp(const Scaffold(body: CapturesPage())),
    );
    await tester.pump(const Duration(milliseconds: 50));

    // neither the file name nor the package carries the Chinese label
    await tester.enterText(find.byKey(const ValueKey('capture-search')), '崩坏');
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('com.miHoYo.hkrpg_2026.10.15_frame1.rdc'), findsOneWidget);
    expect(find.text('没有匹配「崩坏」的产物'), findsNothing);
  });
}
