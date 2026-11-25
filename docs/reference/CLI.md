**[English](CLI.md)** · [中文](CLI.zh-CN.md) · [日本語](CLI.ja.md)

# Parasite CLI Reference

`rdoc.sh` is the module's on-device command entry point. The WebUI, the action menu, the app's root agent and the PC-side scripts all call it in the end; this page indexes the commands, while the full arguments, response fields and state machines live in the respective reference pages.

## Invocation

The device must be rooted and the module installed:

```sh
SH=/data/adb/modules/parasite/bin/rdoc.sh

# From the PC
adb shell su -c "sh $SH status"

# On the device terminal
su -c "sh $SH status"
```

Configuration lives in `/data/adb/parasite/config.sh`, outside the module directory, so upgrading the module does not reset it.

Conventions:

- Exit code `0` means success; non-zero means failure, usually together with `ERROR:` or `usage:` output.
- `status`, `health`, `overview`, `about`, `control`, `trigger`, `layer`, `target`, `capture list/sync/export-*` and `repair` return mostly JSON; `arm`, `disarm`, `launch`, `set`, `agent` and the like print human-readable text.
- The app uses API 4 argument arrays and request UUIDs and does not parse the human-readable output described here.

## Status and diagnostics

| Command | Purpose | Details |
| :--- | :--- | :--- |
| `status` | Full state snapshot: target, attach state, layers, captures, agent, health | [API_4.md](API_4.md) |
| `health` | Aggregated health-check JSON, shared by scripts and the card | “Module health” below |
| `card` | Refresh the module panel's two-line `status: <health> · <attach>` / `target: <pkg>` description | “Module health” below |
| `overview` | Lightweight state; does not compute SO hashes or enumerate captures | [MODULE.md](MODULE.md) |
| `about` | Read-only module, environment and build records | [MODULE.md](MODULE.md) |
| `diagnostics [--app-summary-base64 <summary>]` | Generate a diagnostics bundle at `/sdcard/Download/rdoc_diag_*.txt` | [MODULE.md](MODULE.md) |
| `log [N]` | Last N lines of the runtime log (default 60, max 2000) | [REALTIME_CONTROL.md](REALTIME_CONTROL.md) |
| `captures [N]` | List the most recent RDCs in the target directory and the collection directory (default 20) | [API_4.md](API_4.md) |

## Module health

`rdoc.sh health` prints the aggregated result, and `rdoc.sh card` uses the same result to refresh the module panel:

```json
{"state":"running","reason":"","checks":{"enabled":true,"agent":true,"api":true,"version":true,"layer":true,"target":true}}
```

| Condition | `state` | Card text |
| :--- | :--- | :--- |
| Module disabled or marked for deletion | `not_running` | `Not running` |
| Agent not running, and either `agent=0` or an `agent.stopped` marker is present | `not_running` | `Not running` |
| Agent not running, but config has `agent=1` and there is no stop marker | `problems` | `❌ meet some problems` |
| API, version, layer or target check failed | `problems` | `❌ meet some problems` |
| Everything passed | `running` | `✅ success running` |

The card always has two lines:

```text
status: ✅ success running · ⚪ Not attached
target: com.Sunborn.SnqxExilium
```

Attach state is kept separately as `✅ Attached` / `⚪ Not attached`. After KSU disables the module, `service.sh` does not run and the card can no longer update itself; in that case the manager's enable switch is authoritative. If the agent is still alive when the module is disabled, the maintenance loop detects the `disable` marker within 30 seconds and writes `Not running`.

## Target management

| Command | Purpose |
| :--- | :--- |
| `target use PKG` | Register the target if needed and make it the current one; changes are refused while armed |
| `target-add PKG` | Append a target; returns immediately if it already exists |
| `select-target PKG` | Set the current target `active_target` |
| `target-remove PKG` | Remove a target; at least one is kept |
| `packages` | List third-party package names installed on the device |

The target list and `active_target` are stored in `/data/adb/parasite/config.sh`. Targets cannot be changed while armed.

## Arm, launch and capture

| Command | Purpose |
| :--- | :--- |
| `arm [PKG...]` | Deploy the layer and set capture properties; without arguments it arms only the current target |
| `disarm [PKG...]` | Detach and clean properties/settings; without arguments it cleans every configured target |
| `control arm` / `control disarm` | Same as `arm` / `disarm`, but return the actual state in the JSON response |
| `control state` | Read-only lightweight attach state |
| `launch` | Start the app for the current target (`launch-set` can override the Activity) |
| `launch-info [PKG]` | Query the default / override / actual Activity |
| `launch-set PKG ACTIVITY [EXTRA_ARGS] [0\|1]` | Set the launch Activity and extra `am start` arguments for the current target |
| `trigger [FRAMES] [auto\|socket\|prop]` | Request captures; 1–10 frames, default 1 / auto |
| `overlay on\|off\|unset` | Set the in-layer text switch; requires the bundled layer's overlay capability |
| `action` | The action menu's toggle logic: disarm if armed, otherwise arm |

Arming requires the target to have `lib/arm64` and not be a Play streaming install; failures print error codes such as `install_incremental` and `libdir_unwritable`. `trigger` requires the target to be running and presenting frames continuously. See [MODULE.md](MODULE.md).

## Live target control

| Command | Purpose |
| :--- | :--- |
| `target list` | Enumerate the current target process's `@renderdoc_38920..38927` sockets |
| `target status` | Read the connection snapshot |
| `target query REQUEST_UUID` | Query the result of a live request |
| `target connect PID START_TIME PORT [OWNER] [TAKEOVER]` | Connect to the given process |
| `target cycle SESSION` | Switch windows |
| `target trigger SESSION [FRAMES]` | Capture on an already connected session |
| `target release SESSION` | Release the session |

Live connections require protocol 9 and are bound to the current session; on failure they do not fall back to global property triggers. See [LIVE_TARGET_CONTROL.md](LIVE_TARGET_CONTROL.md) and [REALTIME_CONTROL.md](REALTIME_CONTROL.md).

## Captures and export

| Command | Purpose |
| :--- | :--- |
| `collect [full\|quick] [budget seconds]` | Collect completed RDCs into the controller's media directory |
| `capture list` | List the capture index |
| `capture show ID` | Return one capture's JSON and re-verify file identity |
| `capture path ID` | Print the verified capture path |
| `capture sync` | Synchronize the capture index; goes through a background job when the live service is ready |
| `capture sync-start` / `capture sync-status UUID` | Submit and query a background sync |
| `capture delete ID` | Delete a single capture |
| `capture delete-all --all` / `capture delete-all PKG` | Delete all captures or the captures of one package |
| `capture thumbnail ID APP_PRIVATE_OUTPUT` | Generate a JPEG thumbnail |
| `capture export ID` | CLI public asynchronous export; returns job and output |
| `capture export-start ID APP_PRIVATE_OUTPUT JOB_ID` | Asynchronous export staged privately by the app |
| `capture export-status JOB_ID` / `capture export-cancel JOB_ID` | Query or cancel an export |
| `capture cleanup` | Clean terminal export jobs older than 7 days |

Capture identity is the persisted `capture_id`. Thumbnails and the app's `export-start` output must be regular files that already exist in the app-private `captures` directory.

The CLI `capture export ID` writes to `/sdcard/Download/RDCParasite/` and automatically returns `job` and `output`. If the name is taken, a name carrying the capture ID is used; if that conflicts too, it returns `export_exists` and never overwrites. Terminal states contain `path` and `sha256`; cancellation or failure only cleans this run's temporary files and keeps the original RDC. See [API_4.md](API_4.md).

## Capture layers

| Command | Purpose |
| :--- | :--- |
| `layer scan` | Scan the device for extended candidate layers |
| `layer status` | Show the current source, capabilities and actual deployment |
| `layer select bundled` | Use the layer bundled with the module |
| `layer select extended [PACKAGE]` | Use a RenderDocCmd layer installed on the device |
| `layer-logs` | Manually clean layer logs older than `layer_log_keep` days |

Disarm every target, exit the target and drop connections before switching sources. See [LAYER_SOURCES.md](LAYER_SOURCES.md).

## Agent

| Command | Purpose |
| :--- | :--- |
| `agent start` | Start the root-side agent |
| `agent stop` | Stop the agent and the workers it manages |
| `agent status` | Show the agent's actual process state |

The app never calls `su` directly; every privileged operation goes through the agent's private file request channel. See [APP.md](APP.md).

## Configuration

| Command | Purpose |
| :--- | :--- |
| `set <key> <value>` | Change a setting in `config.sh` |
| `set launch_activity ''` | Restore the current target's automatic launch entry |
| `set frida 0\|1` | Also deploy the Frida gadget payload on `arm` (see below) |
| `compat-set PKG hook_policy auto\|legacy` | Set the Hook policy for a target |
| `compat-set PKG deployment_name parasite\|original\|khronos\|random` | Set the deployment name for a target |
| `compat-set PKG frida_preload LIB.so` | Preload one target library before the Frida gadget (empty value clears it) |
| `compat-set PKG frida_rename 0\|1` | Rename Frida's threads inside the target (default 1) |
| `compat-set PKG frida_unhook SECONDS` | Keep Frida's hooks out of libc.so / linker64 for SECONDS after load, 0-600 (default 0) |

Settable keys: `targets`, `active_target`, `settings_gate`, `force_debuggable`, `trigger_wait`, `trigger_mode`, `agent`, `frida`, `collect`, `layer_log_keep`, `overlay`, `launch_activity`. Defaults and allowed ranges are in the configuration table of [MODULE.md](MODULE.md).

## Frida payload

`set frida 1` makes every `arm` deploy, alongside the capture layer:

- a pass-through GLES/Vulkan bootstrap layer whose constructor dlopens the gadget
- the bundled Florida (anti-detection patched) frida-gadget 17.6.0, arm64
- a generated listen config (`on_load: resume`, never blocks capture)

Every arm **rolls fresh aliases** for all three files (one hex per arm: `libVkLayer_P<hex>.so` / `librs<hex>.so`, recorded in `parasite-frida.conf`), so the target's lib dir and `/proc/<pid>/maps` never carry a fixed fingerprint. The listen port rolls too by default (`set frida_port_roll 0` pins 27042). `disarm` removes everything, including legacy fixed names from v0.14 deployments.

The payload needs the module packaged with `tools/frida/` populated (`python scripts/fetch_frida_gadget.py` first); `arm` fails fast otherwise. `set frida_source` currently accepts only `bundled` — `extended`/`official` are reserved (TODO) for an external gadget .so and the unpatched upstream build.

`compat-set PKG frida_preload LIB.so` records a per-target library basename in `parasite-frida.conf`. The bootstrap loads that library from the target's native lib directory **before** loading the gadget. This is intended for protected apps whose own constructors assume only one `linker64` mapping exists (for example `libmsaoaidauth.so` in `com.manjuu.promilia`). An invalid or failed preload skips only the gadget and leaves RenderDoc available. Clear the setting with `compat-set PKG frida_preload ''`.

Two more per-target settings cover what Frida leaves inside the process. `frida_rename` (default `1`) renames threads such as `frida-gadget`, `gmain`, `gdbus` and `gum-js-loop` to `Binder:<pid>_<n>`: security SDKs such as `libmsaoaidsec.so` read the thread names about four seconds after launch and exit the app when they find them. `frida_unhook SECONDS` (default `0`) restores the `libc.so` and `linker64` code pages that Frida patches at startup from the file on disk, for that many seconds after the gadget loads. Targets that check those files after login — `com.manjuu.promilia` needs `compat-set com.manjuu.promilia frida_unhook 20` — otherwise exit about 25 seconds in. Hooks written to those files during the window are removed as well, a script's own included.

Read the live port from status before connecting; the frida keys are rejected while armed:

```sh
sh $SH status | grep -A3 '"frida"'      # "port": e.g. 27481
adb forward tcp:27481 tcp:27481
pip install frida==17.6.0 frida-tools
frida-ps -H 127.0.0.1:27481            # the target shows up as "Gadget"
frida -H 127.0.0.1:27481 -l script.js Gadget
```

The gadget rides the same loader path as the capture layer (GLES via `gpu_debug_layers_gles`, Vulkan via `gpu_debug_layers`), so Vulkan-first games and GLES games are both covered; the two lists use different separators (`:` for GLES, `,` for Vulkan) — the pipeline handles this internally.

## Install repair

| Command | Purpose |
| :--- | :--- |
| `repair start PKG` | Pre-check and start a Play incremental install / PairIP repair |
| `repair status [JOB]` | Query a job; without JOB it takes the most recent one |
| `repair cancel JOB` | Cancel at a stage boundary |
| `repair cleanup` | Clean terminal jobs older than 7 days |

A finished repair does not arm automatically. The state machine, error codes and rollback boundaries are in [REPAIR_INSTALL.md](REPAIR_INSTALL.md).

## Common workflows

`help`, `help target` and `help capture` print command summaries on the device. When selecting a new target for the first time, `target use` registers and selects it in the same locked operation; existing targets can still be handled step by step with `target-add` and `select-target`.

Arm, launch, capture one frame, sync and export:

```sh
SH=/data/adb/modules/parasite/bin/rdoc.sh
su -c "sh $SH target use com.example.game"
su -c "sh $SH arm"
su -c "sh $SH launch"
su -c "sh $SH trigger 1 auto"
su -c "sh $SH capture sync"
su -c "sh $SH capture list"
su -c "sh $SH capture export CAPTURE_ID"
su -c "sh $SH capture export-status JOB_ID"
su -c "sh $SH disarm"
```

Capture after a live connection:

```sh
su -c "sh $SH target list"
su -c "sh $SH target connect <PID> <START_TIME> <PORT>"
su -c "sh $SH target trigger <SESSION> 1"
su -c "sh $SH target release <SESSION>"
```

Install repair:

```sh
su -c "sh $SH repair start com.example.game"
su -c "sh $SH repair status"
# re-arm manually afterwards
su -c "sh $SH arm"
```

## Notes

- `arm` arms only the current target by default, while `disarm` cleans every configured target by default; the two scopes differ.
- `trigger`'s `auto` prefers the socket; it falls back to `debug.rdoc.capturenow` only when the socket produced nothing and the layer supports properties.
- The target must keep presenting frames; loading, pausing or freezing produces no capture immediately.
- The old path-based form such as `capture delete PACKAGE media NAME.rdc` is API 3 history; the current identity is `capture_id`.
