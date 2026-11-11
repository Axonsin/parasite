import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parasite_console/layout.dart';
import 'package:parasite_console/motion.dart';
import 'package:parasite_console/theme.dart';
import 'support/l10n_harness.dart';

/// Guards the two rules every primitive in motion.dart has to keep:
/// entrance fires once, and reduce-motion collapses every duration to zero.
void main() {
  // The suite asserts the original Chinese copy; pin the controller too.
  setUp(() => pinLocale('zh'));
  const reduce = MediaQueryData(disableAnimations: true);

  Widget host(Widget child, {bool disabled = false}) => localizedApp(
    disabled
        ? MediaQuery(data: reduce, child: Scaffold(body: child))
        : Scaffold(body: child),
  );

  group('reduce motion', () {
    testWidgets('CountSwapText drops the animator entirely', (tester) async {
      await tester.pumpWidget(host(const CountSwapText('12'), disabled: true));
      expect(find.text('12'), findsOneWidget);
      // No AnimatedSwitcher means no cross-fade to wait on.
      expect(find.byType(AnimatedSwitcher), findsNothing);
    });

    testWidgets('StaggeredEntrance renders its child directly', (tester) async {
      await tester.pumpWidget(
        host(const StaggeredEntrance(index: 3, child: Text('item')), disabled: true),
      );
      expect(find.text('item'), findsOneWidget);
      // Opacity would hold the child at 0 until the controller ran.
      expect(find.byType(Opacity), findsNothing);
    });

    testWidgets('AnimatedProgressBar still reports its value', (tester) async {
      await tester.pumpWidget(host(const AnimatedProgressBar(value: 0.5), disabled: true));
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, 0.5);
    });
  });

  group('stagger', () {
    testWidgets('delay stops growing after the cap', (tester) async {
      late BuildContext ctx;
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) {
              ctx = context;
              return const SizedBox();
            },
          ),
        ),
      );
      expect(Motion.delayFor(ctx, 0), Duration.zero);
      expect(
        Motion.delayFor(ctx, Motion.staggerLimit).inMilliseconds,
        Motion.stagger.inMilliseconds * Motion.staggerLimit,
      );
      // Past the cap the delay is flat, so a long list cannot turn into a
      // multi-second entrance.
      expect(
        Motion.delayFor(ctx, Motion.staggerLimit + 40),
        Motion.delayFor(ctx, Motion.staggerLimit),
      );
    });

    testWidgets('delay is zero under reduce motion', (tester) async {
      late BuildContext ctx;
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) {
              ctx = context;
              return const SizedBox();
            },
          ),
          disabled: true,
        ),
      );
      expect(Motion.delayFor(ctx, 5), Duration.zero);
    });
  });

  group('SectionAccordion', () {
    testWidgets('collapsing keeps its body mounted', (tester) async {
      final bodyKey = GlobalKey();
      await tester.pumpWidget(
        host(
          SectionAccordion(
            title: '日志与输出',
            children: [Text('body', key: bodyKey)],
          ),
        ),
      );
      expect(find.text('日志与输出'), findsOneWidget);
      // Starts folded; the body is offstage but still in the tree, which is what
      // keeps a stateful child (the log panel's stream) alive across folds.
      expect(find.byKey(bodyKey, skipOffstage: false), findsOneWidget);
      expect(find.text('body'), findsNothing);

      await tester.tap(find.text('日志与输出'));
      await tester.pumpAndSettle();
      expect(find.text('body'), findsOneWidget);

      await tester.tap(find.text('日志与输出'));
      await tester.pumpAndSettle();
      expect(find.text('body'), findsNothing);
      expect(find.byKey(bodyKey, skipOffstage: false), findsOneWidget);
    });

    testWidgets('reports expansion changes', (tester) async {
      final events = <bool>[];
      await tester.pumpWidget(
        host(
          SectionAccordion(
            title: '面板',
            onExpansionChanged: events.add,
            children: const [Text('body')],
          ),
        ),
      );
      await tester.tap(find.text('面板'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('面板'));
      await tester.pumpAndSettle();
      expect(events, [true, false]);
    });
  });

  group('AnimatedStatusBadge', () {
    testWidgets('shows its label and survives a switch', (tester) async {
      await tester.pumpWidget(host(const AnimatedStatusBadge(
        label: '未附加',
        background: Colors.grey,
        foreground: Colors.white,
      )));
      expect(find.text('未附加'), findsOneWidget);

      await tester.pumpWidget(host(const AnimatedStatusBadge(
        label: '已附加',
        background: Colors.blue,
        foreground: Colors.white,
      )));
      await tester.pumpAndSettle();
      expect(find.text('已附加'), findsOneWidget);
      expect(find.text('未附加'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('packIntoRows', () {
    testWidgets('keeps source order and pads the last row', (tester) async {
      final rows = packIntoRows(
        const [Text('a'), Text('b'), Text('c')],
        columns: 2,
      );
      expect(rows, hasLength(2));
      await tester.pumpWidget(host(Column(children: rows)));
      // Order is preserved across the pivot, which the capture timeline's
      // reveal-by-key scroll depends on.
      final a = tester.getTopLeft(find.text('a'));
      final b = tester.getTopLeft(find.text('b'));
      final c = tester.getTopLeft(find.text('c'));
      expect(a.dy, b.dy);
      expect(a.dx, lessThan(b.dx));
      expect(c.dy, greaterThan(a.dy));
      // The lone trailing tile keeps column width instead of stretching.
      expect(c.dx, a.dx);
      expect(tester.takeException(), isNull);
    });

    testWidgets('single column is a pass-through', (tester) async {
      const items = [Text('a'), Text('b')];
      final rows = packIntoRows(items, columns: 1);
      expect(rows, hasLength(2));
      expect(identical(rows.first, items.first), isTrue);
    });
  });

  group('ResponsiveColumns', () {
    Widget page({List<Widget>? right, List<Widget>? leading}) => localizedApp(
      Scaffold(
        body: ResponsiveColumns(
          left: const [Text('left')],
          right: right,
          leading: leading,
        ),
      ),
      theme: buildTheme(Brightness.light),
    );

    testWidgets('stays one column on a wide window', (tester) async {
      tester.view.physicalSize = const Size(900, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(page(right: const [Text('right')]));
      // One timeline at every width: a second scroll column would separate the
      // log panel from the card that produced its output.
      expect(find.byType(ListView), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('left')).dy,
        lessThan(tester.getTopLeft(find.text('right')).dy),
      );
    });

    testWidgets('orders leading, left, then right', (tester) async {
      await tester.pumpWidget(
        page(leading: const [Text('banner')], right: const [Text('right')]),
      );
      final banner = tester.getTopLeft(find.text('banner')).dy;
      final left = tester.getTopLeft(find.text('left')).dy;
      final right = tester.getTopLeft(find.text('right')).dy;
      expect(banner, lessThan(left));
      expect(left, lessThan(right));
    });

    testWidgets('caps the column width on a wide window', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(page());
      // The Align itself fills the window; the capped thing is the scroll view.
      expect(tester.getSize(find.byType(ListView)).width, 820);
    });
  });

  group('theme tokens', () {
    test('card color is explicit so the wallpaper layer can lower its alpha', () {
      for (final brightness in Brightness.values) {
        final theme = buildTheme(brightness);
        // wallpaper_scaffold copies this value and rewrites its alpha, and a
        // widget test asserts the result; a null here would break both.
        expect(theme.cardTheme.color, isNotNull);
      }
    });

    test('the two seeds stay distinct per brightness', () {
      expect(
        buildTheme(Brightness.light).colorScheme.primary,
        isNot(buildTheme(Brightness.dark).colorScheme.primary),
      );
    });
  });

  group('marquee', () {
    const style = TextStyle(fontSize: 12);
    const long = '一个特别特别特别特别长的游戏名字';

    Widget marquee(String text, {bool disabled = false}) => host(
      SizedBox(width: 60, child: MarqueeText(text, style: style)),
      disabled: disabled,
    );

    testWidgets('fits: plain text, nothing animates', (tester) async {
      await tester.pumpWidget(marquee('短'));
      await tester.pumpAndSettle();
      expect(find.text('短'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(MarqueeText),
          matching: find.byType(AnimatedBuilder),
        ),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('overflows: reduce motion keeps a static label', (tester) async {
      await tester.pumpWidget(marquee(long, disabled: true));
      await tester.pump();
      expect(find.text(long), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(MarqueeText),
          matching: find.byType(AnimatedBuilder),
        ),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('overflows: the label travels and comes back', (tester) async {
      await tester.pumpWidget(marquee(long));
      await tester.pump(); // layout starts the initial hold
      expect(
        find.descendant(
          of: find.byType(MarqueeText),
          matching: find.byType(AnimatedBuilder),
        ),
        findsOneWidget,
      );
      // The text must be laid out at its natural width, so the translation can
      // actually reveal the tail instead of sliding a pre-clipped paragraph.
      final home = tester.getTopLeft(find.text(long)).dx;
      // hold 2s → travel; the loop keeps running, so this test only steps time
      // and must end by disposing the widget.
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 1200));
      final away = tester.getTopLeft(find.text(long)).dx;
      expect(away, lessThan(home));
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('overflows inside an unbounded-height list without exploding', (tester) async {
      // The capture timeline sits in a scrollable whose items receive infinite
      // height constraints. An OverflowBox without a maxHeight sizes itself to
      // constraints.biggest there — infinity — which silently inflates the
      // list's scroll extent in release builds.
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        localizedApp(
          Scaffold(
            body: SingleChildScrollView(
              controller: controller,
              child: Column(
                children: [
                  for (var i = 0; i < 30; i++)
                    SizedBox(width: 60, child: MarqueeText(long, style: style)),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      // 30 single-line rows; anything huge means the marquee's box blew past
      // its line and inflated the scroll extent.
      expect(controller.position.maxScrollExtent, lessThan(2000));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('measures with the active text scaler', (tester) async {
      // 6 glyphs at 12px fit in 80dp at scale 1 and overflow at scale 2, so
      // only a scaler-aware measurement may enter the scrolling branch.
      const scaled = '崩坏星穹铁道';
      await tester.pumpWidget(
        localizedApp(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
            child: Scaffold(
              body: SizedBox(width: 80, child: MarqueeText(scaled, style: style)),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        find.descendant(
          of: find.byType(MarqueeText),
          matching: find.byType(AnimatedBuilder),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
