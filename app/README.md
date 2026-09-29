# RD 控制台 (RenderDoc Hider console)

Flutter front-end for the `KSU_renderdochider` module: the detailed settings and the floating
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

Layout: `lib/main.dart` (app shell, control page, target picker), `lib/hider.dart` (module adapter
and models), `lib/pages.dart` (captures, live log, settings), `android/app/src/main/kotlin/...`
(platform channel: agent client, app list, overlay service + bridge).
