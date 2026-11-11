import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parasite_console/settings_widgets.dart';
import 'package:parasite_console/wallpaper_controller.dart';
import 'package:parasite_console/wallpaper_scaffold.dart';
import 'package:parasite_console/wallpaper_settings.dart';
import 'package:parasite_console/main.dart' show WarningCard;
import 'support/l10n_harness.dart';

void main() {
  // The suite asserts the original Chinese copy; pin the controller too.
  setUp(() => pinLocale('zh'));
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.rdcparasite.console/module');
  late Directory temp;
  late File image;
  late Map<String, Object?> stored;
  final calls = <MethodCall>[];
  var cancelPick = false;
  String? failure;
  Completer<void>? saveGate;

  Map<String, Object?> defaults() => {
    'enabled': false,
    'path': null,
    'opacity': 0.6,
    'blur': 0.0,
    'cardTransparency': 0.12,
  };

  setUp(() async {
    temp = Directory.systemTemp.createTempSync('parasite-wallpaper-test-');
    // Keep the small deterministic fixture in the test: PNG files are ignored by the repository.
    image = File('${temp.path}/wallpaper.png')..writeAsBytesSync(base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAACAAAABACAIAAAD07OL5AAAAW0lEQVR4nO3RQREAIAzEwAMXiMAe+tCAHT5ICJ/+sgKuM2kb66RSL12PBz74A2QiZCJkImQiZCJkImQiZCLU7p6p1EvX44EP/gCZCJkImQiZCJkImQiZCJko5AGmhQPI/oNJZAAAAABJRU5ErkJggg==',
    ));
    stored = defaults();
    calls.clear();
    cancelPick = false;
    failure = null;
    saveGate = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getLanguage') return 'zh';
          if (call.method == 'setLanguage') return null;
          calls.add(call);
          if (call.method == failure) {
            throw PlatformException(code: 'WALLPAPER');
          }
          switch (call.method) {
            case 'getWallpaperSettings':
              return Map<String, Object?>.from(stored);
            case 'pickWallpaper':
              if (cancelPick) return null;
              stored = {...stored, 'enabled': true, 'path': image.path};
              return Map<String, Object?>.from(stored);
            case 'setWallpaperSettings':
              await saveGate?.future;
              stored.addAll((call.arguments as Map).cast<String, Object?>());
              return Map<String, Object?>.from(stored);
            case 'resetWallpaper':
              stored = defaults();
              return Map<String, Object?>.from(stored);
          }
          return null;
        });
    await wallpaperController.load();
  });

  tearDown(() async {
    // Release cached providers before deleting the temporary image.
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    temp.deleteSync(recursive: true);
  });

  test('default and missing file fall back to the theme, invalid numbers are bounded', () async {
    expect(wallpaperController.settings.enabled, isFalse);
    expect(wallpaperController.settings.opacity, 0.6);
    expect(wallpaperController.settings.blur, 0);
    expect(wallpaperController.settings.cardTransparency, 0.12);
    stored = {
      'enabled': true,
      'path': '${temp.path}/missing.png',
      'opacity': double.nan,
      'blur': 90,
      'cardTransparency': 90,
    };
    await wallpaperController.load();
    expect(wallpaperController.settings.visible, isFalse);
    expect(wallpaperController.settings.path, isNull);
    expect(wallpaperController.settings.opacity, 0.6);
    expect(wallpaperController.settings.blur, 20);
    expect(wallpaperController.settings.cardTransparency, 1);
    failure = 'getWallpaperSettings';
    await wallpaperController.load();
    // A failed reload keeps the last good settings instead of dropping the wallpaper.
    expect(wallpaperController.settings.blur, 20);
    expect(wallpaperController.settings.visible, isFalse);
  });

  test('enabling without a file picks it, cancelled or failed replacement keeps original', () async {
    expect(await wallpaperController.setEnabled(true), isTrue);
    expect(wallpaperController.settings.path, image.path);
    expect(wallpaperController.settings.visible, isTrue);
    expect(calls.last.method, 'pickWallpaper');
    cancelPick = true;
    expect(await wallpaperController.pick(), isTrue);
    expect(wallpaperController.settings.path, image.path);
    failure = 'pickWallpaper';
    expect(await wallpaperController.pick(), isFalse);
    expect(wallpaperController.settings.path, image.path);
    expect(wallpaperController.busy, isFalse);
  });

  test('toggle retains image and parameters; preview persists only on release and reloads', () async {
    await wallpaperController.pick();
    calls.clear();
    wallpaperController.preview(opacity: 0.35, blur: 12, cardTransparency: 0.65);
    expect(wallpaperController.settings.opacity, 0.35);
    expect(wallpaperController.settings.blur, 12);
    expect(calls, isEmpty);
    await wallpaperController.savePreview();
    expect(calls.single.method, 'setWallpaperSettings');
    await wallpaperController.setEnabled(false);
    expect(wallpaperController.settings.visible, isFalse);
    expect(wallpaperController.settings.path, image.path);
    await wallpaperController.setEnabled(true);
    final restored = WallpaperController();
    await restored.load();
    expect(restored.settings.enabled, isTrue);
    expect(restored.settings.path, image.path);
    expect(restored.settings.opacity, 0.35);
    expect(restored.settings.blur, 12);
    expect(restored.settings.cardTransparency, 0.65);
    restored.dispose();
  });

  test('failed save/reset rolls back and busy writes cannot overlap', () async {
    await wallpaperController.pick();
    failure = 'setWallpaperSettings';
    wallpaperController.preview(opacity: 1, blur: 20, cardTransparency: 0.8);
    expect(await wallpaperController.savePreview(), isFalse);
    expect(wallpaperController.settings.opacity, 0.6);
    expect(wallpaperController.settings.blur, 0);
    expect(wallpaperController.settings.cardTransparency, 0.12);
    failure = 'resetWallpaper';
    expect(await wallpaperController.reset(), isFalse);
    expect(wallpaperController.settings.visible, isTrue);
    failure = null;
    saveGate = Completer<void>();
    final pending = wallpaperController.setEnabled(false);
    expect(wallpaperController.busy, isTrue);
    expect(await wallpaperController.pick(), isFalse);
    saveGate!.complete();
    await pending;
    await wallpaperController.reset();
    expect(stored, defaults());
    expect(calls.where((c) => c.method.contains('Theme')), isEmpty);
  });

  Future<void> show(
    WidgetTester tester, {
    bool dark = false,
    double scale = 1,
    ScrollController? scroll,
  }) async {
    await tester.pumpWidget(
      localizedApp(
        WallpaperScaffold(
          appBar: AppBar(title: const Text('外观')),
          body: ListView(
            controller: scroll,
            padding: const EdgeInsets.all(12),
            children: const [
              SettingsSection(
                title: '背景设置',
                children: [WallpaperSettingsControls()],
              ),
              SizedBox(height: 700),
              Text('保留滚动位置'),
            ],
          ),
        ),
        theme: dark
            ? ThemeData.dark(useMaterial3: true)
            : ThemeData(useMaterial3: true),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> loadImage(WidgetTester tester) async {
    await tester.runAsync(() async {
      await precacheImage(
        FileImage(image),
        tester.element(find.byType(WallpaperScaffold)),
      );
    });
    await tester.pumpAndSettle();
  }

  testWidgets(
    'controls fit a small large-text page, selection and save failures show feedback',
    (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await show(tester, dark: true, scale: 2);
      expect(
        tester
            .widget<Slider>(find.byKey(const ValueKey('wallpaper-opacity')))
            .onChanged,
        isNull,
      );
      failure = 'pickWallpaper';
      await tester.ensureVisible(find.text('选择背景'));
      await tester.tap(find.text('选择背景'));
      await tester.pumpAndSettle();
      expect(find.text('壁纸操作失败，请检查图片后重试'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'wallpaper covers page with translucent cards in both themes and scroll stays fixed',
    (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      for (final dark in [false, true]) {
        await show(tester, dark: dark, scroll: scroll);
        await wallpaperController.pick();
        await loadImage(tester);
        expect(find.byType(Image), findsOneWidget);
        final context = tester.element(find.byType(SettingsSection));
        expect(Theme.of(context).cardTheme.color!.a, closeTo(0.88, 0.01));
        scroll.jumpTo(200);
        await tester.pump();
        wallpaperController.preview(blur: 8, opacity: 0.9);
        await tester.pump();
        expect(scroll.offset, 200);
        final filter = tester.widget<ImageFiltered>(find.byType(ImageFiltered));
        expect(filter.enabled, isTrue);
        expect(
          find.descendant(
            of: find.byType(ImageFiltered),
            matching: find.byType(Text),
          ),
          findsNothing,
        );
        await wallpaperController.setEnabled(false);
        await tester.pumpAndSettle();
        expect(find.byType(Image), findsNothing);
        expect(Theme.of(context).scaffoldBackgroundColor.a, 1);
        scroll.jumpTo(0);
      }
    },
  );

  testWidgets(
    'slider release saves, reset restores defaults, zero opacity hides image',
    (tester) async {
      await show(tester);
      await tester.tap(find.text('选择背景'));
      await loadImage(tester);
      final opacityFinder = find.byKey(const ValueKey('wallpaper-opacity'));
      await tester.ensureVisible(opacityFinder);
      final opacity = tester.widget<Slider>(opacityFinder);
      calls.clear();
      opacity.onChanged!(0.8);
      await tester.pump();
      expect(stored['opacity'], 0.6);
      opacity.onChangeEnd!(0.8);
      await tester.pumpAndSettle();
      expect(stored['opacity'], 0.8);
      final cardFinder = find.byKey(const ValueKey('wallpaper-card-transparency'));
      await tester.ensureVisible(cardFinder);
      final cards = tester.widget<Slider>(cardFinder);
      cards.onChanged!(0.7);
      await tester.pump();
      expect(stored['cardTransparency'], 0.12);
      expect(wallpaperController.settings.cardTransparency, 0.7);
      cards.onChangeEnd!(0.7);
      await tester.pumpAndSettle();
      expect(stored['cardTransparency'], 0.7);
      wallpaperController.preview(opacity: 0);
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsNothing);
      tester.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.tap(find.text('恢复默认背景'));
      await tester.pumpAndSettle();
      expect(stored, defaults());
      expect(wallpaperController.settings.path, isNull);
    },
  );

  testWidgets('card materials and warning cards become transparent without fading text', (tester) async {
    await wallpaperController.pick();
    wallpaperController.preview(opacity: 1, cardTransparency: 0);
    await tester.runAsync(() async {
      await tester.pumpWidget(localizedApp(WallpaperScaffold(body: Column(children: [
        const Align(alignment: Alignment.topCenter, child: Card(
          margin: EdgeInsets.zero,
          child: SizedBox(width: 300, height: 120, child: Center(child: Text('清晰文字'))),
        )),
        const WarningCard(text: '提示消息'),
      ]))));
      await precacheImage(FileImage(image), tester.element(find.byType(WallpaperScaffold)));
    });
    await tester.pumpAndSettle();
    Material cardMaterial() => tester.widget<Material>(find.descendant(of: find.byType(Card).first, matching: find.byType(Material)).first);
    expect(cardMaterial().color!.a, 1);
    wallpaperController.preview(cardTransparency: 1);
    await tester.pumpAndSettle();
    expect(cardMaterial().color!.a, 0);
    expect(cardMaterial().elevation, 0);
    final warning = tester.widget<Card>(find.descendant(of: find.byType(WarningCard), matching: find.byType(Card)));
    expect(warning.color!.a, 0);
    expect(find.text('清晰文字'), findsOneWidget);
    expect(find.ancestor(of: find.text('清晰文字'), matching: find.byType(Opacity)), findsNothing);
    wallpaperController.preview(cardTransparency: 0.6);
    await tester.pumpAndSettle();
    expect(cardMaterial().color!.a, closeTo(0.4, 0.01));
    await wallpaperController.setEnabled(false);
    await tester.pumpAndSettle();
    final restoredWarning = tester.widget<Card>(find.descendant(of: find.byType(WarningCard), matching: find.byType(Card)));
    expect(restoredWarning.color!.a, 1);
    expect(cardMaterial().color!.a, 1);
  });

  testWidgets(
    'corrupt image restores opaque theme background without an exception',
    (tester) async {
      image.writeAsStringSync('invalid image');
      await wallpaperController.pick();
      await tester.runAsync(() async {
        await show(tester);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsNothing);
      expect(tester.takeException(), isNull);
      expect(
        Theme.of(tester.element(find.byType(SettingsSection)))
            .scaffoldBackgroundColor
            .a,
        1,
      );
    },
  );
}
