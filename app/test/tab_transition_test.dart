import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parasite_console/motion.dart';
import 'support/l10n_harness.dart';

void main() {
  // The suite asserts the original Chinese copy; pin the controller too.
  setUp(() => pinLocale('zh'));
  testWidgets('tab pages slide in destination order and retain state', (
    tester,
  ) async {
    final first = TextEditingController(text: 'control draft');
    final second = TextEditingController(text: 'captures draft');
    final third = TextEditingController(text: 'settings draft');
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    addTearDown(third.dispose);
    final index = ValueNotifier<int>(0);
    addTearDown(index.dispose);

    await tester.pumpWidget(
      localizedApp(
        Scaffold(
          body: ValueListenableBuilder<int>(
            valueListenable: index,
            builder: (context, value, _) => AnimatedTabStack(
              index: value,
              children: [
                TextField(controller: first),
                TextField(controller: second),
                TextField(controller: third),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final pageView = tester.widget<PageView>(find.byType(PageView));
    expect(pageView.physics, isA<NeverScrollableScrollPhysics>());
    expect(tester.widget<TextField>(find.byType(TextField)).controller, first);

    index.value = 2;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final mid = tester.widget<PageView>(find.byType(PageView));
    expect(mid.controller!.page, greaterThan(0));
    expect(mid.controller!.page, lessThan(2));
    await tester.pumpAndSettle();
    expect(mid.controller!.page, 2);
    expect(tester.widget<TextField>(find.byType(TextField)).controller, third);

    index.value = 0;
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller, first);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('reduced motion switches instantly without a PageView', (
    tester,
  ) async {
    final index = ValueNotifier<int>(0);
    addTearDown(index.dispose);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: localizedApp(
          Scaffold(
            body: ValueListenableBuilder<int>(
              valueListenable: index,
              builder: (context, value, _) => AnimatedTabStack(
                index: value,
                children: const [Text('控制'), Text('产物'), Text('设置')],
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(IndexedStack), findsOneWidget);
    expect(find.byType(PageView), findsNothing);
    index.value = 1;
    await tester.pump();
    expect(find.text('产物'), findsOneWidget);
    expect(find.byType(PageView), findsNothing);
  });
}
