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
}
