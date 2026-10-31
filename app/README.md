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
