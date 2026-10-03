import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import 'parasite.dart';
import 'pages.dart';
import 'about_info.dart';
import 'about_page.dart';
import 'launch_activity.dart';

void main() {
  runApp(const ConsoleApp());
}

class ConsoleApp extends StatelessWidget {
  const ConsoleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Parasite',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF4A6CF7)),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF7D95FF),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

/// Shared app state: one status snapshot, one "last command output" box, one busy flag.
class AppState extends ChangeNotifier {
  void setOutput(String value) {
    output = value;
    notifyListeners();
  }

  ParasiteState? state;
  String statusError = '';
  String output = '';
  bool busy = false;
  int captureFrames = 1;

  void setCaptureFrames(int value) {
    if (busy || value < 1 || value > 10 || value == captureFrames) return;
    captureFrames = value;
    notifyListeners();
  }

  bool? pendingArmed;
  int _statusRevision = 0;
  bool agentReady = false;
  bool overlayPermission = false;
  bool overlayRunning = false;
  bool overlayBusy = false;
  int _environmentRevision = 0;
  int _overlayEventRevision = 0;
  List<AppEntry> apps = const [];
  Map<String, dynamic> notifications = const {};

  Future<void>? _refreshTask;
  Future<void> refresh() =>
      _refreshTask ??= _refreshOnce().whenComplete(() => _refreshTask = null);
  Future<void> _refreshOnce() async {
    final revision = _statusRevision;
    await refreshOverlayState();
    try {
      final s = await Parasite.status();
      if (revision != _statusRevision) return;
      if ((aboutState.loaded || aboutState.loading) &&
          state != null &&
          (s?.layerSha != state!.layerSha ||
              s?.layerPath != state!.layerPath ||
              s?.moduleVersion != state!.moduleVersion)) {
        aboutState.invalidate();
      }
      agentReady = s != null;
      state = s;
      statusError = s == null ? Parasite.statusError : '';
    } catch (e) {
      if (revision != _statusRevision) return;
      statusError = '刷新失败：$e';
    }
    notifyListeners();
  }

  void updateOverlayRunning(bool running) {
    _overlayEventRevision++;
    overlayRunning = running;
    notifyListeners();
  }

  Future<void> refreshOverlayState() async {
    final revision = ++_environmentRevision;
    final eventRevision = _overlayEventRevision;
    bool? permission;
    bool? running;
    Map<String, dynamic>? notificationState;
    try {
      permission = await Bridge.hasOverlayPermission();
    } catch (_) {}
    try {
      running = await Bridge.overlayRunning();
    } catch (_) {}
    try {
      notificationState = await Bridge.notificationState();
    } catch (_) {}
    if (revision != _environmentRevision) return;
    if (permission != null) overlayPermission = permission;
    if (running != null && eventRevision == _overlayEventRevision) {
      overlayRunning = running;
    }
    if (notificationState != null) notifications = notificationState;
    notifyListeners();
  }

  Future<void> toggleOverlay() async {
    if (busy || overlayBusy) return;
    final desired = !overlayRunning;
    overlayBusy = true;
    output = desired ? '正在启动悬浮窗…' : '正在停止悬浮窗…';
    notifyListeners();
    try {
      if (desired) {
        await Bridge.requestNotifications();
        await Bridge.startOverlay();
      } else {
        await Bridge.stopOverlay();
      }
      // Starting/stopping a Service is asynchronous; wait for the actual window state.
      var matched = false;
      for (var attempt = 0; attempt < 30; attempt++) {
        final revision = _overlayEventRevision;
        final running = await Bridge.overlayRunning();
        if (revision == _overlayEventRevision) updateOverlayRunning(running);
        if (overlayRunning == desired) {
          matched = true;
          break;
        }
        if (desired && (await Bridge.overlayError()).isNotEmpty) break;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      if (matched) {
        output = desired ? '悬浮窗已启动：小球可拖动，点开是操作面板' : '悬浮窗已停止';
      } else {
        final error = desired ? await Bridge.overlayError() : '';
        output = desired
            ? '悬浮窗未启动${error.isEmpty ? '，请检查悬浮窗授权' : '：$error'}'
            : '悬浮窗尚未停止，请重试';
      }
    } catch (e) {
      output = '悬浮窗操作失败：$e';
    } finally {
      await refreshOverlayState();
      overlayBusy = false;
      notifyListeners();
    }
  }

  Future<void> _refreshAfterMutation() async {
    // An older in-flight refresh is discarded by the revision check; never reuse it.
    final previous = _refreshTask;
    if (previous != null) await previous;
    await refresh();
  }

  Future<void> setArmed(bool desired) async {
    if (busy) return;
    _statusRevision++;
    busy = true;
    pendingArmed = desired;
    final label = desired ? '武装' : '解除';
    output = '$label …';
    notifyListeners();
    try {
      if (state?.fastControl == true) {
        final r = await Parasite.control(desired);
        Map<String, dynamic>? response;
        try {
          response = (jsonDecode(r.stdout) as Map).cast<String, dynamic>();
        } catch (_) {}
        output = '$label\n${response?['output'] ?? r.text}';
        if (response?['state'] is Map) {
          state = state!.withControl(
            (response!['state'] as Map).cast<String, dynamic>(),
          );
          statusError = '';
          agentReady = true;
          _statusRevision++;
        } else {
          await _refreshAfterMutation();
        }
      } else {
        final r = await (desired ? Parasite.arm() : Parasite.disarm());
        output = '$label\n${r.text}';
        await _refreshAfterMutation();
      }
    } catch (e) {
      output = '$label\n执行异常：$e';
      await _refreshAfterMutation();
    } finally {
      pendingArmed = null;
      busy = false;
      notifyListeners();
    }
  }

  Future<void> loadApps() async {
    // Installed apps and package visibility can change while this process stays alive.
    apps = await Bridge.listApps();
    notifyListeners();
  }

  Future<void> run(
    String label,
    Future<ExecResult> Function() action, {
    bool refreshAfter = true,
  }) async {
    if (busy) return;
    _statusRevision++;
    busy = true;
    output = '$label …';
    notifyListeners();
    try {
      final r = await action();
      output = '$label\n${r.text.isEmpty ? '(无输出，退出码 ${r.code})' : r.text}';
    } catch (e) {
      output = '$label\n执行异常：$e';
    }
    if (refreshAfter) await _refreshAfterMutation();
    busy = false;
    notifyListeners();
  }
}

final appState = AppState();
final aboutState = AboutController(statusHint: () => appState.state);

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  int _tab = 0;
  StreamSubscription<bool>? _overlaySubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _overlaySubscription = Bridge.overlayStates.listen(
      appState.updateOverlayRunning,
      onError: (
        Object _,
      ) {}, // Older bridges still refresh on resume and after actions.
    );
    appState.refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Permission results must not reuse a full status request begun before opening Settings.
      appState.refreshOverlayState();
      appState.refresh();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _overlaySubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([appState, aboutState]),
      builder: (context, _) {
        // not const on purpose: these read the shared appState at build time, and a const widget
        // would be canonicalised so the subtree is never rebuilt on notifyListeners()
        final pages = <Widget>[
          ControlPage(),
          CapturesPage(),
          LogPage(),
          SettingsPage(),
          AboutPage(controller: aboutState, active: _tab == 4),
        ];
        return Scaffold(
          appBar: AppBar(
            title: const Text('Parasite'),
            actions: [
              IconButton(
                tooltip: '刷新状态',
                onPressed: appState.busy || (_tab == 4 && aboutState.loading)
                    ? null
                    : _tab == 4
                    ? aboutState.refresh
                    : appState.refresh,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          body: IndexedStack(index: _tab, children: pages),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: (i) => setState(() => _tab = i),
            destinations: const [
              NavigationDestination(icon: Icon(Icons.tune), label: '控制'),
              NavigationDestination(
                icon: Icon(Icons.photo_library),
                label: '产物',
              ),
              NavigationDestination(icon: Icon(Icons.terminal), label: '日志'),
              NavigationDestination(icon: Icon(Icons.settings), label: '设置'),
              NavigationDestination(
                icon: Icon(Icons.info_outline),
                label: '关于',
              ),
            ],
          ),
        );
      },
    );
  }
}

class ControlPage extends StatelessWidget {
  const ControlPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = appState.state;
    return RefreshIndicator(
      onRefresh: appState.refresh,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (appState.statusError.isNotEmpty)
            WarningCard(text: appState.statusError),
          if (s != null && s.api < Parasite.supportedApi)
            WarningCard(
              text:
                  '模块 API 版本 ${s.api} 太旧（本应用需要 ${Parasite.supportedApi}）。'
                  '请重新刷入最新的模块 zip，然后重启本应用。',
            ),
          if (s != null && !s.layerPropTrigger)
            const WarningCard(
              text:
                  '当前层不支持属性触发（debug.rdoc.capturenow），截帧会自动回退到 socket 方式。'
                  '要启用属性触发，把新的层 .so 放进模块 tools/ 后重新武装。',
            ),
          _StatusHeader(state: s, pendingArmed: appState.pendingArmed),
          const SizedBox(height: 12),
          _Actions(state: s),
          const SizedBox(height: 12),
          const OverlayCard(),
          const SizedBox(height: 12),
          if (s != null) _DetailCard(state: s),
          const SizedBox(height: 12),
          ConsoleBox(),
          const SizedBox(height: 80),
        ],
      ),
    );
  }
}

class WarningCard extends StatelessWidget {
  final String text;
  const WarningCard({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Card(
      color: c.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.warning_amber, color: c.onErrorContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Text(text, style: TextStyle(color: c.onErrorContainer)),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusHeader extends StatelessWidget {
  final ParasiteState? state;
  final bool? pendingArmed;
  const _StatusHeader({required this.state, this.pendingArmed});

  @override
  Widget build(BuildContext context) {
    final s = state;
    final t = s?.first;
    final armed = s?.armed ?? false;
    final c = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: armed ? c.primary : c.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (pendingArmed != null) ...[
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: armed ? c.onPrimary : c.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        pendingArmed != null
                            ? (pendingArmed! ? '正在武装…' : '正在解除…')
                            : (s == null
                                  ? '状态未知'
                                  : armed
                                  ? '已武装'
                                  : '未武装'),
                        style: TextStyle(
                          color: armed ? c.onPrimary : c.onSurfaceVariant,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    t?.package ?? '未选择目标应用',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              t == null
                  ? '未安装或未选择目标'
                  : t.running
                  ? '目标运行中 (pid ${t.pid})'
                  : t.installed
                  ? '目标未运行'
                  : '目标未安装',
              style: TextStyle(color: c.onSurfaceVariant),
            ),
            if (s != null) ...[
              const SizedBox(height: 4),
              Text(
                '触发方式 ${s.triggerMode} · 模块 ${s.moduleVersion} · API ${s.api} · '
                '产物 ${s.captures.length}',
                style: TextStyle(color: c.onSurfaceVariant, fontSize: 12.5),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Actions extends StatefulWidget {
  final ParasiteState? state;
  const _Actions({required this.state});

  @override
  State<_Actions> createState() => _ActionsState();
}

class _ActionsState extends State<_Actions> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  final _activityKey = GlobalKey<LaunchActivityEditorState>();
  ParasiteState? get state => widget.state;

  @override
  void initState() {
    super.initState();
    appState.loadApps().catchError((Object _) {});
  }

  Future<ExecResult> _saveActivity(
    String package,
    String value,
    String? extraArguments,
    bool? extraArgumentsEnabled,
  ) async {
    ExecResult result = const ExecResult(
      code: 1,
      stdout: '',
      stderr: '模块正在执行其他操作',
    );
    await appState.run('保存启动 Activity', () async {
      result = await Parasite.setLaunchActivity(
        package,
        value,
        extraArguments,
        extraArgumentsEnabled,
      );
      return result;
    });
    return result;
  }

  Future<void> _launch() async {
    if (!await (_activityKey.currentState?.confirmPending() ??
        Future.value(true))) {
      return;
    }
    if (!mounted || appState.busy) return;
    await appState.run('启动目标', Parasite.launch);
  }

  Future<void> _pickTarget(BuildContext context) async {
    if (appState.busy || state?.armed != false) return;
    if (!await (_activityKey.currentState?.confirmPending() ??
        Future.value(true))) {
      return;
    }
    if (!context.mounted) return;
    try {
      await appState.loadApps();
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('读取应用列表失败：$e')));
      return;
    }
    if (!context.mounted) return;
    final picked = await showModalBottomSheet<AppEntry>(
      context: context,
      isScrollControlled: true,
      builder: (_) =>
          TargetPicker(apps: appState.apps, current: state?.first?.package),
    );
    if (picked != null && !appState.busy && appState.state?.armed == false) {
      await appState.run('设置目标 ${picked.package}', () async {
        if ((state?.api ?? 0) < 3) {
          return Parasite.setKey('targets', picked.package);
        }
        final added = await Parasite.addTarget(picked.package);
        if (!added.ok) return added;
        return Parasite.selectTarget(picked.package);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final busy = appState.busy;
    final armed = state?.armed;
    final colors = Theme.of(context).colorScheme;
    Widget stateButton(bool desired, IconData icon, String label) {
      final selected = armed == desired;
      final background = selected ? colors.primary : Colors.transparent;
      final foreground = selected ? colors.onPrimary : colors.onSurfaceVariant;
      return Semantics(
        selected: selected,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: background,
            foregroundColor: foreground,
            disabledBackgroundColor: background,
            disabledForegroundColor: foreground,
            side: BorderSide(color: selected ? colors.primary : colors.outline),
          ),
          onPressed: busy || armed == null || selected
              ? null
              : () => appState.setArmed(desired),
          icon: Icon(icon),
          label: Text(label),
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            if (state?.first != null) ...[
              Builder(
                builder: (context) {
                  final package = state!.first!.package;
                  final app = appState.apps
                      .where((a) => a.package == package)
                      .firstOrNull;
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: app?.icon == null
                        ? const Icon(Icons.android, size: 36)
                        : Image.memory(app!.icon!, width: 36, height: 36),
                    title: Text(app?.label ?? package),
                    subtitle: app == null ? null : Text(package),
                  );
                },
              ),
              const SizedBox(height: 8),
              LaunchActivityEditor(
                key: _activityKey,
                package: state!.first!.package,
                supported: state!.launchProfiles,
                busy: busy,
                refreshToken: state,
                onSave: _saveActivity,
              ),
              const SizedBox(height: 12),
            ] else
              const ListTile(title: Text('尚未选择目标')),
            Row(
              children: [
                Expanded(child: stateButton(true, Icons.shield_moon, '武装')),
                const SizedBox(width: 10),
                Expanded(child: stateButton(false, Icons.gpp_bad, '解除')),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: busy || state?.first == null ? null : _launch,
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('启动应用'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: busy || armed != false
                        ? null
                        : () => _pickTarget(context),
                    icon: const Icon(Icons.apps),
                    label: const Text('选择目标'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _CaptureButton(),
            if (armed == true)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('请先解除武装再切换目标'),
              ),
          ],
        ),
      ),
    );
  }
}

/// The floating panel is the reason this is an app and not just the module's WebUI: it needs
/// SYSTEM_ALERT_WINDOW plus a foreground service, and it is deliberately off by default.
class OverlayCard extends StatelessWidget {
  const OverlayCard({super.key});

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: appState,
    builder: (context, _) => _buildCard(context),
  );

  Widget _buildCard(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final running = appState.overlayRunning;
    final granted = appState.overlayPermission || running;
    final changing = appState.overlayBusy;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.picture_in_picture_alt, size: 18),
                const SizedBox(width: 6),
                Text('悬浮窗', style: Theme.of(context).textTheme.titleSmall),
                const Spacer(),
                Text(
                  running ? '运行中' : (!granted ? '未授权' : '已停止'),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: running ? c.primary : c.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: appState.busy || changing
                    ? null
                    : appState.toggleOverlay,
                icon: Icon(running ? Icons.stop : Icons.play_arrow),
                label: Text(
                  changing
                      ? '处理中…'
                      : running
                      ? '停止悬浮窗'
                      : '启动悬浮窗',
                ),
              ),
            ),
            const SizedBox(height: 4),
            if (appState.notifications['enabled'] == false ||
                appState.notifications['overlayChannelEnabled'] == false)
              TextButton.icon(
                onPressed: Bridge.notificationSettings,
                icon: const Icon(Icons.notifications_off_outlined),
                label: Text(
                  appState.notifications['enabled'] == false
                      ? '通知未开启 · 去设置（悬浮窗仍可运行）'
                      : '悬浮窗通知已关闭 · 去设置',
                ),
              ),
            if (!granted)
              SizedBox(
                width: double.infinity,
                child: TextButton.icon(
                  onPressed: appState.busy || changing
                      ? null
                      : () async {
                          await Bridge.requestOverlayPermission();
                          await appState.refreshOverlayState();
                        },
                  icon: const Icon(Icons.layers, size: 18),
                  label: const Text('去系统授权页'),
                ),
              ),
            Text(
              '小球可拖动，点开是操作面板（武装/解除/启动/截帧/收起/隐藏）。'
              '截帧完成后几秒自动收起，通知栏里也能一键关闭。'
              '${granted ? "" : "系统当前报告未授权。"}',
              style: TextStyle(fontSize: 12.5, color: c.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            Text(
              '注意：系统悬浮窗和游戏里那行层内 overlay 不是一回事 —— 前者是另一个应用画的窗口，'
              '对游戏/反作弊更显眼，建议只在需要截帧那段时间打开。',
              style: TextStyle(fontSize: 12, color: c.error),
            ),
          ],
        ),
      ),
    );
  }
}

class _CaptureButton extends StatelessWidget {
  const _CaptureButton();

  @override
  Widget build(BuildContext context) {
    final busy = appState.busy;
    return SizedBox(
      width: double.infinity,
      child: FilledButton.tonalIcon(
        onPressed: busy
            ? null
            : () {
                final frames = appState.captureFrames;
                appState.run(
                  '截帧 $frames 帧',
                  () => Parasite.trigger(frames: frames),
                );
              },
        icon: busy
            ? const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.camera_alt),
        label: Text(busy ? '进行中…' : '截帧'),
      ),
    );
  }
}

class _DetailCard extends StatelessWidget {
  final ParasiteState state;
  const _DetailCard({required this.state});

  @override
  Widget build(BuildContext context) {
    String short(String v, [int n = 16]) =>
        v.length > n ? '${v.substring(0, n)}…' : v;
    final rows = <List<String>>[
      [
        '层文件',
        '${state.soFile}  ${(state.layerSize / 1048576).toStringAsFixed(1)} MB',
      ],
      ['层 SHA256', short(state.layerSha)],
      ['属性触发支持', state.layerPropTrigger ? '是' : '否'],
      [
        'ro.force.debuggable',
        state.propForceDebuggable.isEmpty ? '-' : state.propForceDebuggable,
      ],
      [
        'gpu_debug_layers',
        state.propGpuDebugLayers.isEmpty ? '-' : state.propGpuDebugLayers,
      ],
      [
        'gpu_debug_app',
        state.propGpuDebugApp.isEmpty ? '-' : state.propGpuDebugApp,
      ],
      [
        'debug.rdoc.overlay',
        state.propOverlay.isEmpty ? '默认（显示）' : state.propOverlay,
      ],
      [
        'debug.rdoc.capturenow',
        state.propCaptureNow.isEmpty ? '-' : state.propCaptureNow,
      ],
      ['target control 端口', '${state.port}'],
      ['目标 lib 目录', state.first?.libdir ?? '-'],
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('状态明细', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            for (final r in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 140,
                      child: Text(
                        r[0],
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        r[1],
                        style: const TextStyle(fontSize: 13),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class ConsoleBox extends StatelessWidget {
  const ConsoleBox({super.key});
  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('命令输出', style: Theme.of(context).textTheme.titleSmall),
                const Spacer(),
                TextButton(
                  onPressed: () {
                    appState.setOutput('');
                  },
                  child: const Text('清空'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              appState.output.isEmpty ? '（还没有执行过命令）' : appState.output,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

/// Searchable launcher-app picker.
class TargetPicker extends StatefulWidget {
  final List<AppEntry> apps;
  final String? current;
  const TargetPicker({super.key, required this.apps, required this.current});

  @override
  State<TargetPicker> createState() => _TargetPickerState();
}

class _TargetPickerState extends State<TargetPicker> {
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    final list = widget.apps
        .where(
          (a) =>
              _filter.isEmpty ||
              a.label.toLowerCase().contains(_filter.toLowerCase()) ||
              a.package.toLowerCase().contains(_filter.toLowerCase()),
        )
        .toList();
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      builder: (context, controller) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: TextField(
              autofocus: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: '搜索应用名或包名',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _filter = v),
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const Center(child: Text('没有匹配的应用'))
                : ListView.builder(
                    controller: controller,
                    itemCount: list.length,
                    itemBuilder: (context, i) {
                      final a = list[i];
                      return ListTile(
                        leading: a.icon == null
                            ? const Icon(Icons.android, size: 36)
                            : Image.memory(a.icon!, width: 36, height: 36),
                        title: Text(a.label),
                        subtitle: Text(
                          a.package,
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: a.package == widget.current
                            ? const Icon(Icons.check_circle)
                            : null,
                        onTap: () => Navigator.of(context).pop(a),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
