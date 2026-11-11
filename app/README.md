# Parasite

Parasite 的全称为 RDC Parasite，界面、安装后的应用名及 APK 文件名统一使用短名称。

Flutter front-end for the `parasite` module: the detailed settings and the floating
overlay live here, the module keeps the basic operations (its WebUI is intentionally minimal).

The app never calls `su`: on this device the KernelSU `su` is not reachable from an app process at
all (susfs `try_umount` removes the KSU mount from app namespaces), so privileged work goes to the
module's root-side agent through files in this app's private directory. See
`docs/reference/APP.md` in the repository root for the protocol, the permissions, the known issues
and the on-device test log. Build and signing instructions are in `docs/guides/BUILD.md`; install,
upgrade and rollback are in `docs/guides/INSTALL.md`.

```sh
# from the repository root
bash scripts/build_app.sh            # signed release APK into local/
bash scripts/build_app.sh debug      # debug build
```

Layout: `lib/main.dart` (app shell, control page, target picker), `lib/parasite.dart` (module adapter
and models), `lib/pages.dart` (captures, live log, settings),
`lib/about_info.dart` / `lib/about_page.dart` (version/environment snapshot and diagnostics), `android/app/src/main/kotlin/...`
(platform channel: agent client, app list, overlay service + bridge).

## 多语言（l10n）

App 默认英文，支持 English / 中文 / 日本語（另有「跟随系统」），语言偏好持久化在原生 `appearance` SharedPreferences 的 `language` 键。

- `lib/l10n/app_en.arb`：模板，也是默认语言；`app_zh.arb`、`app_ja.arb` 为中文与日文。新增或修改文案必须三份同时补齐，key 与占位符保持同名同类型。
- `lib/l10n/app_localizations*.dart`：`flutter gen-l10n` 生成（`flutter pub get` / `build` / `run` 会自动触发），已入库，不要手改。
- `lib/locale_controller.dart`：全局单例 `localeController`，持有 `choice`（`en`/`zh`/`ja`/`system`）、解析后的 `locale` 与 `l10n`；`select()` 经原生通道 `setLanguage` 保存，`load()` 在启动时读取 `getLanguage`。
- `lib/main.dart`：`MaterialApp` 接线 `locale` / `localizationsDelegates` / `supportedLocales`。
- 设置页语言入口在 `lib/pages.dart` 的 `SettingsPage`：English / 中文 / 日本語 / 跟随系统，切换立即生效。
- widget 内用 `AppLocalizations.of(context)` 取串；无 `BuildContext` 的代码（`lib/parasite.dart`、AppState 消息、debug 预览横幅）用 `localeController.l10n`。
- 原生侧：`AppLocale.kt` 读写同一份偏好，`NativeStrings.kt` 提供悬浮窗、通知等原生文案，`ModuleChannel.kt` 暴露 `getLanguage` / `setLanguage`。

## Android 模拟器 UI 预览

在 Android Studio 中打开本目录，配置 Flutter SDK，启动 ARM64 Android 模拟器。
运行 `lib/main_preview.dart`，即可用原有页面和模拟模块数据检查布局、切换目标、
附加状态、产物、日志和设置，无需连接手机、安装 root 模块或编译 RenderDoc。
右上角的「模拟预览」标记表示所有 Parasite 平台调用均在内存中模拟；
预览入口仅允许 debug 构建。缩略图为生成的示例图，导出和悬浮窗操作仅模拟状态。

```sh
flutter pub get
flutter run -t lib/main_preview.dart -d emulator-5554
```

模拟器编号以 `flutter devices` 输出为准。Android Studio Debug 运行时，
修改 Dart 布局后点击 Hot Reload（闪电图标）；命令行运行时按 `r`。
真机功能测试继续运行 `lib/main.dart`。同一设备上的 debug 和 release 安装包
签名不同，请勿用 debug 构建覆盖已有 release 安装；安装与签名细节见 `docs/guides/INSTALL.md`。
