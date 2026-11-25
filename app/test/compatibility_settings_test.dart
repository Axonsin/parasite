import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parasite_console/compatibility_settings.dart';
import 'package:parasite_console/settings_widgets.dart';
import 'support/l10n_harness.dart';

void main() {
  // The suite asserts the original Chinese copy; pin the controller too.
  setUp(() => pinLocale('zh'));
  testWidgets('always-visible settings fit a narrow screen with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      localizedApp(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
          child: Scaffold(
            body: SingleChildScrollView(
              child: CompatibilitySettings(
                state: const {
                  'package': 'com.example.long_package_name',
                  'hook_policy': 'legacy',
                },
                disabled: false,
                armed: false,
                onChanged: (_, _) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
  testWidgets('policy selection is explicit and disabled while armed', (
    tester,
  ) async {
    final changes = <String>[];
    Future<void> show(bool armed) async {
      await tester.pumpWidget(
        localizedApp(
          Scaffold(
            body: SingleChildScrollView(
              child: CompatibilitySettings(
                state: const {
                  'package': 'com.example.game',
                  'hook_policy': 'auto',
                  'deployment_name': 'parasite',
                  'runtime_hook': 'unknown',
                },
                disabled: false,
                armed: armed,
                onChanged: (key, value) => changes.add('$key=$value'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(false);
    await tester.pumpAndSettle();
    expect(find.textContaining('尚未确认'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('hook_policy')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text('不使用短入口修复').last,
        matching: find.byType(CheckedPopupMenuItem<String>),
      ),
    );
    await tester.pumpAndSettle();
    expect(changes, ['hook_policy=legacy']);
    await show(true);
    final choice = tester.widget<SettingsChoice>(
      find.byKey(const ValueKey('hook_policy')),
    );
    expect(choice.enabled, isFalse);
  });
  testWidgets('deployment alias options emit their values', (tester) async {
    final changes = <String>[];
    Future<void> show() => tester.pumpWidget(
      localizedApp(
        Scaffold(
          body: SingleChildScrollView(
            child: CompatibilitySettings(
              state: const {
                'package': 'com.example.game',
                'deployment_name': 'parasite',
              },
              disabled: false,
              armed: false,
              onChanged: (key, value) => changes.add('$key=$value'),
            ),
          ),
        ),
      ),
    );

    await show();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('deployment_name')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text('伪装系统校验层（khronos_validation）').last,
        matching: find.byType(CheckedPopupMenuItem<String>),
      ),
    );
    await tester.pumpAndSettle();
    expect(changes, ['deployment_name=khronos']);
    await tester.tap(find.byKey(const ValueKey('deployment_name')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text('随机后缀（每次附加更换）').last,
        matching: find.byType(CheckedPopupMenuItem<String>),
      ),
    );
    await tester.pumpAndSettle();
    expect(changes, ['deployment_name=khronos', 'deployment_name=random']);
  });
  testWidgets('pending edits show a warning row until the next arm', (
    tester,
  ) async {
    Future<void> pump(bool pending) => tester.pumpWidget(
      localizedApp(
        Scaffold(
          body: SingleChildScrollView(
            child: CompatibilitySettings(
              state: const {
                'package': 'com.example.game',
                'hook_policy': 'auto',
              },
              disabled: false,
              armed: false,
              pending: pending,
              onChanged: (_, _) {},
            ),
          ),
        ),
      ),
    );

    await pump(false);
    await tester.pumpAndSettle();
    expect(find.text('兼容设置已修改，重新附加并启动后生效。'), findsNothing);
    await pump(true);
    await tester.pumpAndSettle();
    expect(find.text('兼容设置已修改，重新附加并启动后生效。'), findsOneWidget);
  });
  testWidgets('engine capture evidence names the proving graphics API', (
    tester,
  ) async {
    Future<void> pump(Map<String, dynamic> extra) => tester.pumpWidget(
      localizedApp(
        Scaffold(
          body: SingleChildScrollView(
            child: CompatibilitySettings(
              state: Map<String, dynamic>.from({
                'package': 'com.example.game',
                'hook_policy': 'auto',
              })..addAll(extra),
              disabled: false,
              armed: false,
              onChanged: (_, _) {},
            ),
          ),
        ),
      ),
    );

    await pump(const {'engine_capture': 'observed', 'graphics_api': 'gles'});
    await tester.pumpAndSettle();
    expect(find.textContaining('已观察到引擎注入及层初始化（GLES）'), findsOneWidget);

    await pump(const {'engine_capture': 'observed', 'graphics_api': 'vulkan'});
    await tester.pumpAndSettle();
    expect(find.textContaining('已观察到引擎注入及层初始化（Vulkan）'), findsOneWidget);

    await pump(const {'engine_capture': 'observed'});
    await tester.pumpAndSettle();
    expect(find.textContaining('已观察到引擎注入及层初始化'), findsOneWidget);
    expect(find.textContaining('（GLES）'), findsNothing);
  });

  Future<void> pumpFrida(
    WidgetTester tester,
    Map<String, dynamic> state, {
    bool armed = false,
    bool pending = false,
    void Function(String key, String value)? onChanged,
  }) => tester.pumpWidget(
    localizedApp(
      Scaffold(
        body: SingleChildScrollView(
          child: FridaCompatibilitySettings(
            state: state,
            disabled: false,
            armed: armed,
            pending: pending,
            onChanged: onChanged ?? (_, _) {},
          ),
        ),
      ),
    ),
  );
  const fridaState = <String, dynamic>{
    'package': 'com.example.game',
    'frida_rename': '1',
    'frida_unhook': '20',
    'frida_preload': 'libmsaoaidauth.so',
  };
  const unhookTitle = '加载后清除 Frida 留在 libc 的 hook（0 为关闭）';
  const preloadTitle = '加载 gadget 前预加载目标库';
  Finder field(String key) => find.descendant(
    of: find.byKey(ValueKey(key)),
    matching: find.byType(TextField),
  );
  String text(WidgetTester tester, String key) =>
      tester.widget<TextField>(field(key)).controller!.text;

  testWidgets('Frida settings fit a narrow screen with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpFrida(tester, fridaState);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
  testWidgets('thread renaming is a choice between on and off', (tester) async {
    final changes = <String>[];
    await pumpFrida(
      tester,
      fridaState,
      onChanged: (key, value) => changes.add('$key=$value'),
    );
    await tester.pumpAndSettle();
    expect(find.text('开启（推荐）'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('frida_rename')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text('关闭').last,
        matching: find.byType(CheckedPopupMenuItem<String>),
      ),
    );
    await tester.pumpAndSettle();
    expect(changes, ['frida_rename=0']);
  });
  testWidgets('hook removal accepts 0 to 600 seconds only', (tester) async {
    final changes = <String>[];
    await pumpFrida(
      tester,
      fridaState,
      onChanged: (key, value) => changes.add('$key=$value'),
    );
    await tester.pumpAndSettle();
    expect(text(tester, 'frida_unhook'), '20');
    await tester.enterText(field('frida_unhook'), '601');
    await tester.tap(find.byTooltip('确定$unhookTitle'));
    await tester.pumpAndSettle();
    expect(changes, isEmpty);
    expect(find.text('请输入 0-600 之间的秒数'), findsOneWidget);
    await tester.enterText(field('frida_unhook'), 'abc');
    await tester.tap(find.byTooltip('确定$unhookTitle'));
    await tester.pumpAndSettle();
    expect(changes, isEmpty);
    await tester.enterText(field('frida_unhook'), '600');
    await tester.tap(find.byTooltip('确定$unhookTitle'));
    await tester.pumpAndSettle();
    expect(changes, ['frida_unhook=600']);
    expect(find.text('请输入 0-600 之间的秒数'), findsNothing);
  });
  testWidgets('preload takes a library basename or nothing, never a path', (
    tester,
  ) async {
    final changes = <String>[];
    await pumpFrida(
      tester,
      fridaState,
      onChanged: (key, value) => changes.add('$key=$value'),
    );
    await tester.pumpAndSettle();
    expect(text(tester, 'frida_preload'), 'libmsaoaidauth.so');
    await tester.enterText(field('frida_preload'), '../libbad.so');
    await tester.tap(find.byTooltip('确定$preloadTitle'));
    await tester.pumpAndSettle();
    expect(changes, isEmpty);
    expect(
      find.text('只允许库文件名（字母、数字、. _ -），最长 128 个字符'),
      findsOneWidget,
    );
    await tester.enterText(field('frida_preload'), 'libother.so');
    await tester.tap(find.byTooltip('确定$preloadTitle'));
    await tester.pumpAndSettle();
    // An empty name means no preload; the field shows the hint for it.
    await tester.enterText(field('frida_preload'), '');
    await tester.tap(find.byTooltip('确定$preloadTitle'));
    await tester.pumpAndSettle();
    expect(changes, ['frida_preload=libother.so', 'frida_preload=']);
  });
  testWidgets('armed locks every Frida setting behind the locked row', (
    tester,
  ) async {
    await pumpFrida(tester, fridaState, armed: true);
    await tester.pumpAndSettle();
    expect(
      tester.widget<SettingsChoice>(find.byKey(const ValueKey('frida_rename'))).enabled,
      isFalse,
    );
    expect(tester.widget<TextField>(field('frida_unhook')).enabled, isFalse);
    expect(tester.widget<TextField>(field('frida_preload')).enabled, isFalse);
    expect(find.text('兼容设置已锁定'), findsOneWidget);
  });
  testWidgets('a pending edit shows the warning until the next arm', (
    tester,
  ) async {
    await pumpFrida(tester, fridaState);
    await tester.pumpAndSettle();
    expect(find.text('兼容设置已修改，重新附加并启动后生效。'), findsNothing);
    await pumpFrida(tester, fridaState, pending: true);
    await tester.pumpAndSettle();
    expect(find.text('兼容设置已修改，重新附加并启动后生效。'), findsOneWidget);
  });
  testWidgets('settings a module does not report are left out', (tester) async {
    await pumpFrida(tester, const {'package': 'com.example.game'});
    await tester.pumpAndSettle();
    expect(find.text('当前模块不支持这些设置，请更新模块'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.byKey(const ValueKey('frida_rename')), findsNothing);

    // A module that predates the rename/unhook pair still knows the preload.
    await pumpFrida(tester, const {
      'package': 'com.example.game',
      'frida_preload': '',
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('frida_preload')), findsOneWidget);
    expect(find.byKey(const ValueKey('frida_rename')), findsNothing);
    expect(find.byKey(const ValueKey('frida_unhook')), findsNothing);
    expect(find.text('当前模块不支持这些设置，请更新模块'), findsNothing);
  });
}
