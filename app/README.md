# Parasite

Parasite 的全称为 RDC Parasite，界面、安装后的应用名及 APK 文件名统一使用短名称。

Flutter front-end for the `parasite` module: the detailed settings and the floating
overlay live here, the module keeps the basic operations (its WebUI is intentionally minimal).

The app never calls `su`: on this device the KernelSU `su` is not reachable from an app process at
all (susfs `try_umount` removes the KSU mount from app namespaces), so privileged work goes to the
module's root-side agent through files in this app's private directory. See `docs/APP.md` in the
repository root for the protocol, the permissions, the known issues and the on-device test log.

```sh
# from the repository root
bash scripts/build_app.sh            # signed release APK into local/
bash scripts/build_app.sh debug      # debug build
```

Layout: `lib/main.dart` (app shell, control page, target picker), `lib/parasite.dart` (module adapter
and models), `lib/pages.dart` (captures, live log, settings), `android/app/src/main/kotlin/...`
(platform channel: agent client, app list, overlay service + bridge).
