import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'parasite.dart';
import 'pages.dart';
import 'about_info.dart';
import 'launch_activity.dart';
import 'input_focus.dart';
import 'theme.dart';
import 'theme_controller.dart';
import 'layout.dart';
import 'motion.dart';
import 'wallpaper_controller.dart';
import 'wallpaper_scaffold.dart';
import 'capture_notification.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await themeController.load();
  await wallpaperController.load();
  runApp(const ConsoleApp());
}

class ConsoleApp extends StatelessWidget {
  const ConsoleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: themeController,
      builder: (context, _) => MaterialApp(
        themeMode: themeController.mode,
        title: 'Parasite',
        debugShowCheckedModeBanner: false,
        builder: (context, child) => InputFocusPolicy(child: child!),
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        home: const HomePage(),
      ),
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
  DateTime? statusUpdatedAt;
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

  /// Install-repair tracking. The module's state.json is the source of truth; [repairJob]
  /// mirrors it for the progress UI. The app process is killed by the framework restart in the
  /// spoof phase, so [checkRepairJob] re-attaches to the running job after a relaunch.
  RepairJobState? repairJob;
  bool repairNeeded =
      false; // arm failed with install_incremental; offer the fix banner
  bool _repairPolling =
      false; // a poll loop is attached; independent of the job's state

  /// Detects an install repair that is still running module-side (app relaunch, resume).
  Future<void> checkRepairJob() async {
    if (_repairPolling) return; // a poll loop is already attached
    try {
      final s = await Parasite.repairStatus();
      if (s == null) return;
      repairJob = s;
      if (s.active) {
        output = '检测到进行中的安装修复：${s.phaseText}';
        notifyListeners();
        unawaited(_pollRepair());
      } else {
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> startRepair(String package) async {
    if (busy) {
      setOutput('正在执行上一操作，完成后请重新操作');
      return;
    }
    _statusRevision++;
    busy = true;
    repairNeeded = false;
    output = '安装修复：预检…';
    notifyListeners();
    try {
      final start = await Parasite.repairStart(package);
      if (!start.ok) {
        output = '安装修复未执行\n${start.message}';
        return;
      }
      final plan = start.plan;
      repairJob = RepairJobState(
        job: start.jobId,
        state: 'preparing',
        pkg: package,
        total: plan.total,
        spoof: plan.spoof,
      );
      output =
          '安装修复已启动：${plan.apks} 个安装包，共 '
          '${(plan.total / 1048576).toStringAsFixed(0)} MB'
          '${plan.spoof ? '；重装后如安装来源被改写将自动恢复，期间系统界面会黑屏约半分钟' : ''}';
      await _pollRepair();
    } catch (e) {
      output = '安装修复失败：$e';
    } finally {
      busy = false;
      notifyListeners();
      await _refreshAfterMutation();
    }
  }

  /// 1s polling over the module's job state; the app process can die under a framework
  /// restart mid-loop, in which case [checkRepairJob] resumes tracking on the next launch.
  Future<void> _pollRepair() async {
    if (_repairPolling) return;
    _repairPolling = true;
    try {
      var job = repairJob;
      final startedAt = DateTime.now();
      var failures = 0;
      var detached =
          false; // process being torn down; the final refresh would fail too
      while (job != null && job.active) {
        if (DateTime.now().difference(startedAt) >
            const Duration(minutes: 30)) {
          // a healthy job finishes in minutes; anything longer means the worker is stuck
          output = '安装修复超时未完成：请检查设备状态后重试，或通过 CLI 查看 repair status';
          break;
        }
        await Future<void>.delayed(const Duration(seconds: 1));
        RepairJobState? s;
        try {
          s = await Parasite.repairStatus(job.job);
        } catch (_) {
          detached = true; // channel gone (process being torn down)
          break;
        }
        if (s == null) {
          // transport trouble (e.g. a timed-out request latches -6 needsStatus): a fresh status
          // clears the channel; give up on a job id the module no longer knows
          failures++;
          if (failures >= 3) {
            failures = 0;
            await _refreshAfterMutation();
            if (repairJob?.job != job.job)
              break; // superseded by another poller
          }
          continue;
        }
        failures = 0;
        job = s;
        repairJob = s;
        final percent = s.total > 0 && s.state == 'extracting'
            ? '${(s.bytes * 100 ~/ s.total)}%'
            : '';
        output =
            '安装修复：${s.phaseText}$percent'
            '${s.error.isEmpty ? '' : '（${s.error}）'}';
        notifyListeners();
      }
      if (!detached) {
        // every exit (done/error/timeout/superseded) must land a fresh status: the reinstall
        // changes the libdir, and a stale incremental probe would re-offer a needless repair
        await _refreshAfterMutation();
      }
    } finally {
      _repairPolling = false;
      notifyListeners();
    }
  }

  /// Targets whose compat policy was edited since the last arm: the module only
  /// applies the file at arm time, so edits stay pending until then.
  final Set<String> _compatEdited = <String>{};
  bool compatPending(String package) => _compatEdited.contains(package);
  void markCompatEdited(String package) {
    if (_compatEdited.add(package)) notifyListeners();
  }

  Future<void>? _refreshTask;
  Future<void>? _queuedFreshRefresh;
  bool _refreshIsFresh = false;
  int _refreshRevision = -1;
  Future<void> refresh({bool fresh = false}) {
    final current = _refreshTask;
    if (current != null) {
      if (!fresh || (_refreshIsFresh && _refreshRevision == _statusRevision)) {
        return current;
      }
      // A resume or completed overlay command must not reuse an older snapshot.
      return _queuedFreshRefresh ??= current.then((_) {
        _queuedFreshRefresh = null;
        return refresh(fresh: true);
      });
    }
    _refreshIsFresh = fresh;
    _refreshRevision = _statusRevision;
    return _refreshTask = _refreshOnce(fresh: fresh)
        .whenComplete(() => _refreshTask = null);
  }

  Future<void> handleOverlayControl(Map<String, dynamic> event) async {
    final operation = event['operation'];
    if (operation != 'arm' && operation != 'disarm') return;
    _statusRevision++; // Discard reads begun before the operation completed.
    final label = operation == 'arm' ? '附加' : '解除';
    final stdout = event['stdout'] as String? ?? '';
    final stderr = event['stderr'] as String? ?? '';
    output =
        '$label\n${[stdout, stderr].where((s) => s.isNotEmpty).join('\n')}';
    try {
      final response = (jsonDecode(stdout) as Map).cast<String, dynamic>();
      output = '$label\n${response['output'] ?? stdout}';
      if (state != null && response['state'] is Map) {
        state = state!.withControl(
          (response['state'] as Map).cast<String, dynamic>(),
        );
        statusError = '';
        agentReady = true;
        statusUpdatedAt = DateTime.now();
        if (operation == 'arm' && event['code'] == 0 && state!.armed) {
          _compatEdited.removeAll(
            state!.targetList.where((t) => t.deployed).map((t) => t.package),
          );
        }
      }
    } catch (_) {
      // Transport failures have no control snapshot; retain the error and re-probe.
    }
    notifyListeners();
    await refresh(fresh: true);
  }

  Future<void> _refreshOnce({bool fresh = false}) async {
    final revision = _statusRevision;
    await refreshOverlayState();
    try {
      final s = await Parasite.status(fresh: fresh);
      if (revision != _statusRevision) return;
      if ((aboutState.loaded || aboutState.loading) &&
          state != null &&
          (s?.layerSha != state!.layerSha ||
              s?.layerPath != state!.layerPath ||
              s?.moduleVersion != state!.moduleVersion)) {
        aboutState.invalidate();
      }
      agentReady = s != null;
      if (s != null) {
        state = s;
        final generatedAt = (s.snapshot['snapshot_updated_at'] as num?)
            ?.toInt();
        statusUpdatedAt = generatedAt == null
            ? DateTime.now()
            : DateTime.fromMillisecondsSinceEpoch(generatedAt * 1000);
      }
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
    permission = await try_(Bridge.hasOverlayPermission);
    running = await try_(Bridge.overlayRunning);
    notificationState = await try_(Bridge.notificationState);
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
    await refresh(fresh: true);
  }

  Future<void> setArmed(bool desired) async {
    if (busy) {
      setOutput('正在执行上一操作，完成后请重新操作');
      return;
    }
    final operationState = state;
    final edited = Set<String>.of(_compatEdited);
    _statusRevision++;
    busy = true;
    pendingArmed = desired;
    final label = desired ? '附加' : '解除';
    output = '$label …';
    notifyListeners();
    try {
      final r = await Parasite.control(desired);
      Map<String, dynamic>? response;
      try {
        response = (jsonDecode(r.stdout) as Map).cast<String, dynamic>();
      } catch (_) {}
      output = '$label\n${response?['output'] ?? r.text}';
      var applied = false;
      if (response?['state'] is Map) {
        state = operationState!.withControl(
          (response!['state'] as Map).cast<String, dynamic>(),
        );
        statusError = '';
        agentReady = true;
        _statusRevision++;
        applied = r.ok && state?.armed == desired;
      } else {
        await _refreshAfterMutation();
        applied = r.ok && state?.armed == desired;
      }
      if (desired && applied) {
        final deployed = state!.targetList
            .where((t) => t.deployed)
            .map((t) => t.package)
            .toSet();
        _compatEdited.removeAll(edited.intersection(deployed));
      }
      // the proactive precheck runs before arm; this covers an install that turned incremental
      // after the loaded status snapshot (arm fails fast with a machine-readable error code)
      if (desired && !applied && output.contains('install_incremental')) {
        repairNeeded = true;
        output = '$output\n\n检测到增量安装：点下方「修复安装」自动处理。';
        // the fast-control path hot-swaps targets without the install probe; fetch a fresh
        // status so the repair banner reads real probe data instead of a null install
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
    if (busy) {
      setOutput('正在执行上一操作，完成后请重新操作');
      return;
    }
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
    busy = false;
    notifyListeners();
    if (refreshAfter) await _refreshAfterMutation();
  }
}

final appState = AppState();
final aboutState = AboutController(statusHint: () => appState.state);

/// Failure keeps the caller's previous value; the next refresh retries.
Future<T?> try_<T>(Future<T> Function() f) async {
  try {
    return await f();
  } catch (_) {
    return null;
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  int _tab = 0;
  StreamSubscription<bool>? _overlaySubscription;
  StreamSubscription<Map<String, dynamic>>? _progressSubscription;
  StreamSubscription<Map<String, dynamic>>? _controlSubscription;
  StreamSubscription<dynamic>? _captureSubscription;
  final _capturesKey = GlobalKey<CapturesPageState>();
  bool _consumingCapture = false;
  bool _captureSignal = false;
  bool _captureSelecting = false;
  int _captureSelectedCount = 0;

  void _onCaptureSelection(bool selecting, int count) {
    if (!mounted) return;
    setState(() {
      _captureSelecting = selecting;
      _captureSelectedCount = count;
    });
  }

  Future<void> _consumeCapture() async {
    _captureSignal = true;
    if (_consumingCapture) return;
    _consumingCapture = true;
    try {
      do {
        _captureSignal = false;
        Map<String, dynamic>? notice;
        try {
          notice = await Bridge.consumeCaptureNotification();
        } catch (_) {
          // Preview and older native bridges may not support notification taps.
          return;
        }
        if (notice != null) {
          if (!mounted) return;
          Navigator.of(context).popUntil((route) => route.isFirst);
          _selectTab(1);
          await _afterTabTransition();
          if (!mounted) return;
          await appState.refresh();
          if (!mounted) return;
          final file = findNotifiedCapture(
            notice,
            appState.state?.captures ?? const [],
          );
          if (file == null) {
            ScaffoldMessenger.of(context)
                .showSnackBar(const SnackBar(content: Text('该截帧文件已删除或暂时无法读取')));
          } else {
            await WidgetsBinding.instance.endOfFrame;
            if (mounted) await _capturesKey.currentState?.reveal(file.identity);
          }
        }
      } while (_captureSignal && mounted);
    } finally {
      _consumingCapture = false;
    }
  }

  /// All tab changes go through this hook so notification jumps animate exactly
  /// like a destination tap.
  void _selectTab(int tab) {
    if (tab == _tab) return;
    setState(() => _tab = tab);
  }

  /// Waits out the active page transition before code scrolls to content on the
  /// target tab; notification reveals otherwise race the PageView's neighbor
  /// layout and can aim at a card that is not laid out yet.
  Future<void> _afterTabTransition() {
    if (Motion.resolve(context, Motion.base) == Duration.zero) {
      return WidgetsBinding.instance.endOfFrame;
    }
    return Future<void>.delayed(Motion.base * 2);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controlSubscription = Bridge.controlResults.listen(
      (event) => unawaited(appState.handleOverlayControl(event)),
      onError: (Object _) {},
    );
    _captureSubscription = Bridge.captureNotifications.listen(
      (_) => unawaited(_consumeCapture()),
      onError: (Object _) {},
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_consumeCapture());
    });
    _progressSubscription = Bridge.operationProgress.listen((event) {
      if (appState.busy ||
          (event['message']?.toString().startsWith('结果已确认') ?? false))
        appState.setOutput('${event['message']}（${event['request_id']}）');
    }, onError: (Object _) {});
    _overlaySubscription = Bridge.overlayStates.listen(
      appState.updateOverlayRunning,
      onError: (
        Object _,
      ) {}, // Older bridges still refresh on resume and after actions.
    );
    // refresh() dedupes concurrent calls; when it settles, re-attach to a repair job that
    // survived a framework restart module-side
    unawaited(appState.refresh().whenComplete(() => appState.checkRepairJob()));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Permission results must not reuse a full status request begun before opening Settings.
      appState.refreshOverlayState();
      unawaited(
        appState
            .refresh(fresh: true)
            .whenComplete(() => appState.checkRepairJob()),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _overlaySubscription?.cancel();
    _progressSubscription?.cancel();
    _controlSubscription?.cancel();
    _captureSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: appState,
      builder: (context, _) {
        // not const on purpose: these read the shared appState at build time, and a const widget
        // would be canonicalised so the subtree is never rebuilt on notifyListeners()
        final pages = <Widget>[
          ControlPage(),
          CapturesPage(
            key: _capturesKey,
            active: _tab == 1,
            onSelectionChanged: _onCaptureSelection,
          ),
          SettingsPage(),
        ];
        // Multi-select owns the app bar only while the artifacts tab is up;
        // switching away keeps the selection alive underneath.
        final selectingCaptures = _captureSelecting && _tab == 1;
        return WallpaperScaffold(
          appBar: AppBar(
            leading: selectingCaptures
                ? IconButton(
                    tooltip: '退出多选',
                    icon: const Icon(Icons.close),
                    onPressed: () => _capturesKey.currentState?.exitSelection(),
                  )
                : null,
            title: Text(
              selectingCaptures ? '已选 $_captureSelectedCount 项' : 'Parasite',
            ),
            actions: selectingCaptures
                ? [
                    IconButton(
                      tooltip: '全选 / 取消全选',
                      onPressed: appState.busy
                          ? null
                          : () => _capturesKey.currentState
                                ?.toggleSelectAllVisible(),
                      icon: const Icon(Icons.select_all),
                    ),
                    IconButton(
                      tooltip: '导出到 Download',
                      onPressed: appState.busy
                          ? null
                          : () => _capturesKey.currentState?.exportSelected(),
                      icon: const Icon(Icons.save_alt),
                    ),
                    IconButton(
                      tooltip: '分享',
                      onPressed: appState.busy
                          ? null
                          : () => _capturesKey.currentState?.shareSelected(),
                      icon: const Icon(Icons.share),
                    ),
                    IconButton(
                      tooltip: '删除',
                      color: Theme.of(context).colorScheme.error,
                      onPressed: appState.busy
                          ? null
                          : () => _capturesKey.currentState?.deleteSelected(),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ]
                : [
                    IconButton(
                      tooltip: '刷新状态',
                      onPressed: () => appState.refresh(fresh: true),
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
          ),
          body: AnimatedTabStack(index: _tab, children: pages),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: _selectTab,
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.tune_outlined),
                selectedIcon: Icon(Icons.tune),
                label: '控制',
              ),
              NavigationDestination(
                icon: Icon(Icons.photo_library_outlined),
                selectedIcon: Icon(Icons.photo_library),
                label: '产物',
              ),
              NavigationDestination(
                icon: Icon(Icons.settings_outlined),
                selectedIcon: Icon(Icons.settings),
                label: '设置',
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
      onRefresh: () => appState.refresh(fresh: true),
      // Single column at every width: the control page is one workflow
      // (state -> actions -> inspect), and the log panel reads better under the
      // card that produced its output than in a parallel scroll of its own.
      child: SingleColumnPage(
        pageKey: const PageStorageKey<String>('control'),
        maxWidth: 820,
        children: [
          if (appState.statusError.isNotEmpty)
            WarningCard(
              text:
                  '${appState.statusError}${appState.statusUpdatedAt == null ? '' : '\n最近有效状态：${appState.statusUpdatedAt!.toLocal()}'}',
            ),
          if (s != null && !s.layerPropTrigger)
            const WarningCard(
              text:
                  '当前层不支持属性触发（debug.rdoc.capturenow），截帧会自动回退到 socket 方式。'
                  '要启用属性触发，把新的层 .so 放进模块 tools/ 后重新附加。',
            ),
          _StatusHeader(state: s, pendingArmed: appState.pendingArmed),
          if (appState.repairJob?.active == true)
            _RepairProgressCard(job: appState.repairJob!),
          if (appState.repairNeeded && appState.repairJob?.active != true)
            _RepairBanner(package: s?.first?.package ?? ''),
          const SizedBox(height: Space.md),
          _Actions(state: s),
          if (s != null) const SizedBox(height: Space.md),
          if (s != null)
            _DetailCard(
              key: const ValueKey('control/status-details'),
              state: s,
            ),
          if (s != null) const SizedBox(height: Space.md),
          const LogPanel(key: ValueKey('control/log-panel')),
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
      color: wallpaperCardColor(context, c.errorContainer),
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

/// The page's hero: one glance answers "is it attached, and to what".
///
/// The status used to be a small pill on a line shared with the package name, so
/// the most important fact on the page had no more weight than the metadata
/// under it. It now leads, with the target as the second line and the module
/// facts reduced to a wrapping chip row.
class _StatusHeader extends StatelessWidget {
  final ParasiteState? state;
  final bool? pendingArmed;
  const _StatusHeader({required this.state, this.pendingArmed});

  @override
  Widget build(BuildContext context) {
    final s = state;
    final t = s?.first;
    final armed = s?.armed ?? false;
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final busy = pendingArmed != null;

    final label = busy
        ? (pendingArmed! ? '正在附加…' : '正在解除…')
        : (s == null ? '状态未知' : (armed ? '已附加' : '未附加'));
    final badgeColor = busy
        ? c.secondaryContainer
        : (armed ? c.primary : c.surfaceContainerHighest);
    final badgeInk = busy
        ? c.onSecondaryContainer
        : (armed ? c.onPrimary : c.onSurfaceVariant);

    final targetState = t == null
        ? '未安装或未选择目标'
        : t.running
        ? '目标运行中 · pid ${t.pid}'
        : t.installed
        ? '目标未运行'
        : '目标未安装';

    final chips = <(IconData, String)>[
      if (s != null) (Icons.bolt_outlined, '触发 ${s.triggerMode}'),
      if (s != null) (Icons.extension_outlined, '模块 ${s.moduleVersion}'),
      if (s != null) (Icons.api, 'API ${s.api}'),
      if (s != null) (Icons.photo_library_outlined, '产物 ${s.captures.length}'),
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AnimatedStatusBadge(
                  label: label,
                  background: badgeColor,
                  foreground: badgeInk,
                  leading: busy
                      ? SizedBox(
                          width: 13,
                          height: 13,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: badgeInk,
                          ),
                        )
                      : null,
                ),
                const Spacer(),
                if (t != null && t.running)
                  Icon(Icons.circle, size: 8, color: c.primary),
              ],
            ),
            const SizedBox(height: Space.md),
            Row(
              children: [
                Expanded(
                  child: Text(
                    t?.package ?? '未选择目标应用',
                    style: theme.textTheme.titleLarge,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.xs),
            Text(targetState, style: theme.textTheme.bodySmall),
            if (chips.isNotEmpty) ...[
              const SizedBox(height: Space.md),
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  for (final (icon, text) in chips)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: Space.sm,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: c.surfaceContainerHighest.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(Radii.pill),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(icon, size: 13, color: c.onSurfaceVariant),
                          const SizedBox(width: 5),
                          Text(
                            text,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: c.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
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

/// Pre-arm confirmation for the automated reinstall of an incremental-fs target.
Future<bool> showRepairConfirmDialog(
  BuildContext context,
  InstallState install, {
  bool pairipUnknown = false,
}) {
  // the reinstall itself may rewrite the installer attribution (even for store installs), so
  // every PairIP target — and any target whose probe is unknown — has to warn about the
  // possible source-restore restart
  final spoofNeeded = install.pairip || pairipUnknown;
  return showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('检测到增量安装'),
      content: Text(
        '目标是 Play 流式安装（${install.fs}），应用 lib 目录不可写，附加会失败。\n\n'
        '修复方式：把当前已安装的 APK 完整重装一遍——保留应用数据，无需重新下载，'
        '但需要约 2 倍安装包大小的临时空间。'
        '${spoofNeeded ? '\n\n${pairipUnknown ? '该应用的 PairIP 状态未知' : '该应用带 PairIP 启动校验'}：重装可能改写安装来源，届时需要恢复，'
                  '期间系统界面会黑屏约 30–60 秒，本应用会被系统关闭，完成后重新打开即可。' : ''}'
        '\n\n开始后请保持设备通电，流程结束前不要强行重启。',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('开始修复'),
        ),
      ],
    ),
  ).then((v) => v ?? false);
}

/// Live progress of the running repair job; cancel stops between phases (never mid-commit).
class _RepairProgressCard extends StatelessWidget {
  final RepairJobState job;
  const _RepairProgressCard({required this.job});

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final extracting = job.state == 'extracting' && job.total > 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '安装修复：${job.phaseText}'
                    '${extracting ? ' ${(job.bytes * 100 ~/ job.total)}%' : ''}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                TextButton(
                  onPressed: () => Parasite.repairCancel(job.job),
                  child: const Text('取消'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: extracting ? job.bytes / job.total : null,
              minHeight: 4,
            ),
            const SizedBox(height: 6),
            Text(
              '修复期间无法附加或截帧；完成后请手动点击「附加」',
              style: TextStyle(color: c.onSurfaceVariant, fontSize: 12.5),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shown when arm failed with install_incremental after the loaded snapshot went stale.
class _RepairBanner extends StatelessWidget {
  final String package;
  const _RepairBanner({required this.package});

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Card(
      color: wallpaperCardColor(context, c.errorContainer),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '检测到增量安装：目标 lib 目录不可写，附加无法完成',
                style: TextStyle(color: c.onErrorContainer),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
              onPressed: () async {
                final state = appState.state;
                if (state == null) return;
                // the error code already proved the target is incremental, but PairIP is only
                // known from a fresh probe — fetch it so the dialog can warn about the
                // source-restore restart instead of surprising the user mid-job
                await appState.refresh(fresh: true);
                if (!context.mounted) return;
                final current = appState.state!;
                final probe = current.activeInstall;
                final install =
                    probe ?? const InstallState(fs: 'incremental-fs');
                final proceed = await showRepairConfirmDialog(
                  context,
                  install,
                  pairipUnknown: probe == null || probe.pairipUnknown,
                );
                if (proceed) await appState.startRepair(current.first!.package);
              },
              child: const Text('修复安装'),
            ),
          ],
        ),
      ),
    );
  }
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
    final editor = _activityKey.currentState;
    if (editor != null && !await editor.confirmPending()) {
      return;
    }
    if (!mounted || appState.busy) return;
    await appState.run('启动目标', Parasite.launch);
  }

  /// Arm goes through the repair confirm dialog first: an incremental-fs target makes the
  /// copy fail, so offer the automated reinstall before wasting the attempt.
  Future<void> _onArmPressed(BuildContext context, bool desired) async {
    if (desired) {
      final install = appState.state?.activeInstall;
      if (install != null &&
          install.incremental &&
          appState.state?.first != null) {
        if (!context.mounted) return;
        final proceed = await showRepairConfirmDialog(
          context,
          install,
          pairipUnknown: install.pairipUnknown,
        );
        if (!proceed || !context.mounted) return;
        await appState.startRepair(appState.state!.first!.package);
        return;
      }
    }
    await appState.setArmed(desired);
  }

  Future<void> _pickTarget(BuildContext context) async {
    if (appState.busy || state?.armed != false) return;
    final editor = _activityKey.currentState;
    if (editor != null && !await editor.confirmPending()) {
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

    Widget pickTargetButton() {
      return OutlinedButton.icon(
        onPressed: busy || armed != false ? null : () => _pickTarget(context),
        style: OutlinedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          minimumSize: const Size(0, 32),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          textStyle: Theme.of(context).textTheme.labelMedium,
        ),
        icon: const Icon(Icons.apps, size: 16),
        label: const Text('选择应用'),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ---- target
            if (state?.first != null)
              Builder(
                builder: (context) {
                  final package = state!.first!.package;
                  final app = appState.apps
                      .where((a) => a.package == package)
                      .firstOrNull;
                  return Row(
                    children: [
                      _AppIcon(icon: app?.icon, size: 40),
                      const SizedBox(width: Space.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              app?.label ?? package,
                              style: Theme.of(context).textTheme.titleMedium,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              package,
                              style: Theme.of(context).textTheme.bodySmall,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: Space.sm),
                      pickTargetButton(),
                    ],
                  );
                },
              )
            else
              Row(
                children: [
                  const _AppIcon(icon: null, size: 40),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Text(
                      '尚未选择目标',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  pickTargetButton(),
                ],
              ),

            if (state?.first != null) ...[
              const _CardDivider(label: '启动配置'),
              LaunchActivityEditor(
                key: _activityKey,
                package: state!.first!.package,
                busy: busy,
                refreshToken: state,
                onSave: _saveActivity,
              ),
            ],

            const _CardDivider(label: '操作'),
            _AttachToggle(
              armed: armed,
              busy: busy,
              onSelect: (desired) => _onArmPressed(context, desired),
            ),
            const SizedBox(height: Space.md),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: busy || state?.first == null ? null : _launch,
                    icon: const Icon(Icons.play_arrow, size: 18),
                    label: const Text('启动应用'),
                  ),
                ),
                const SizedBox(width: Space.sm),
                const Expanded(child: _CaptureButton()),
              ],
            ),
            // The overlay switch is owned by LaunchActivityEditor above, which is
            // where it lived before; adding a second one here rendered it twice.
            if (armed == true)
              Padding(
                padding: const EdgeInsets.only(top: Space.xs),
                child: Text(
                  '请先解除附加再切换目标',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Two-state attach control. Was a pair of buttons with a gap, which read as
/// two independent actions; a joined pair with a shared divider reads as one
/// choice of two states.
class _AttachToggle extends StatelessWidget {
  const _AttachToggle({
    required this.armed,
    required this.busy,
    required this.onSelect,
  });

  final bool? armed;
  final bool busy;
  final ValueChanged<bool> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget segment({
      required bool desired,
      required IconData icon,
      required String label,
      required bool leading,
    }) {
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
            elevation: 0,
            minimumSize: const Size(0, 48),
            padding: const EdgeInsets.symmetric(horizontal: Space.sm),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.horizontal(
                left: Radius.circular(leading ? Radii.control : 0),
                right: Radius.circular(leading ? 0 : Radii.control),
              ),
              side: BorderSide(
                color: selected ? colors.primary : colors.outlineVariant,
              ),
            ),
          ),
          onPressed: busy || armed == null || selected
              ? null
              : () => onSelect(desired),
          icon: Icon(icon, size: 18),
          label: Text(label),
        ),
      );
    }

    return ClipRRect(
      borderRadius: Radii.controlBorder,
      child: Row(
        children: [
          Expanded(
            child: segment(
              desired: true,
              icon: Icons.shield_moon,
              label: '附加',
              leading: true,
            ),
          ),
          // Hairline between the halves; without it the two fills read as one
          // merged button when neither is selected.
          VerticalDivider(
            width: 1,
            thickness: 1,
            indent: 6,
            endIndent: 6,
            color: colors.outlineVariant,
          ),
          Expanded(
            child: segment(
              desired: false,
              icon: Icons.gpp_bad,
              label: '解除',
              leading: false,
            ),
          ),
        ],
      ),
    );
  }
}

/// App icon with a themed placeholder, shared by the target row and picker.
class _AppIcon extends StatelessWidget {
  const _AppIcon({required this.icon, this.size = 40});

  final Uint8List? icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(Radii.thumb),
      ),
      clipBehavior: Clip.antiAlias,
      child: icon == null
          ? Icon(
              Icons.android,
              size: size * 0.6,
              color: scheme.onSurfaceVariant,
            )
          : Image.memory(icon!, width: size, height: size),
    );
  }
}

/// Labeled rule inside a card, used to separate subsections without adding
/// another surface.
class _CardDivider extends StatelessWidget {
  const _CardDivider({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: Space.lg, bottom: Space.md),
      child: Row(
        children: [
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(width: Space.md),
          Expanded(child: Divider(color: theme.colorScheme.outlineVariant)),
        ],
      ),
    );
  }
}

/// The floating panel is the reason this is an app and not just the module's WebUI: it needs
/// SYSTEM_ALERT_WINDOW plus a foreground service, and it is deliberately off by default.
/// The overlay switch inside the launch card: one row, no separate card or hints.
class OverlayToggleLine extends StatelessWidget {
  const OverlayToggleLine({super.key});

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: appState,
    builder: (context, _) => SwitchListTile(
      key: const ValueKey('overlay-toggle'),
      contentPadding: EdgeInsets.zero,
      title: const Text('悬浮窗'),
      value: appState.overlayRunning,
      onChanged: appState.busy || appState.overlayBusy
          ? null
          : (_) => appState.toggleOverlay(),
    ),
  );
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
  const _DetailCard({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    String short(String v, [int n = 16]) =>
        v.length > n ? '${v.substring(0, n)}…' : v;
    final rows = <List<String>>[
      [
        '层文件',
        '${state.layerPath.split('/').last}  ${(state.layerSize / 1048576).toStringAsFixed(1)} MB',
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
        'debug.gles.layers',
        state.propGlesLayers.isEmpty ? '-' : state.propGlesLayers,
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
      if (state.first?.install case final InstallState install?) ...[
        ['安装来源', install.installer == 'none' ? '-' : install.installer],
        ['安装文件系统', install.fs == 'none' ? '-' : install.fs],
        [
          'PairIP 校验',
          install.pairip ? '是' : (install.pairipUnknown ? '未知' : '否'),
        ],
      ],
    ];
    return Card(
      child: ExpansionTile(
        key: const PageStorageKey<String>('control/status-details'),
        leading: const Icon(Icons.list_alt_outlined),
        title: const Text('状态明细'),
        maintainState: true,
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [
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

  /// Icons in the grid are plain
  /// [Icon]/[Image.memory] rather than a leading tile slot, so they keep their
  /// own size at both widths.
  Widget _appIcon(AppEntry a, {required double size}) => a.icon == null
      ? Icon(Icons.android, size: size)
      : Image.memory(a.icon!, width: size, height: size);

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
    final columns = isWideLayout(context) ? 3 : 1;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      builder: (context, controller) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.lg,
              Space.sm,
              Space.lg,
              Space.md,
            ),
            child: TextField(
              autofocus: true,
              // No local border/isDense override: the theme's
              // inputDecorationTheme already carries both.
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: '搜索应用名或包名',
              ),
              onChanged: (v) => setState(() => _filter = v),
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? Center(
                    child: Text('没有匹配的应用', style: theme.textTheme.bodySmall),
                  )
                : columns == 1
                ? ListView.builder(
                    controller: controller,
                    padding: const EdgeInsets.only(bottom: Space.lg),
                    itemCount: list.length,
                    itemBuilder: (context, i) {
                      final a = list[i];
                      return ListTile(
                        leading: _appIcon(a, size: 36),
                        title: Text(a.label),
                        subtitle: Text(a.package),
                        trailing: a.package == widget.current
                            ? Icon(Icons.check_circle, color: scheme.primary)
                            : null,
                        onTap: () => Navigator.of(context).pop(a),
                      );
                    },
                  )
                // Rows are packed eagerly rather than built lazily by a
                // GridView: every row is a widget of its own, so the last
                // row's tiles keep column width instead of stretching, and
                // the sheet's drag controller still owns the scroll.
                : ListView.builder(
                    controller: controller,
                    padding: const EdgeInsets.fromLTRB(
                      Space.lg,
                      0,
                      Space.lg,
                      Space.lg,
                    ),
                    itemCount: (list.length + columns - 1) ~/ columns,
                    itemBuilder: (context, row) {
                      final cells = <Widget>[];
                      for (var c = 0; c < columns; c++) {
                        final i = row * columns + c;
                        if (i >= list.length) {
                          cells.add(const SizedBox.shrink());
                          continue;
                        }
                        final a = list[i];
                        final selected = a.package == widget.current;
                        cells.add(
                          StaggeredEntrance(
                            key: ValueKey('target-option/${a.package}'),
                            index: i,
                            offset: 8,
                            child: Card(
                              color: selected
                                  ? scheme.primary.withValues(alpha: 0.12)
                                  : null,
                              child: InkWell(
                                borderRadius: Radii.cardBorder,
                                onTap: () => Navigator.of(context).pop(a),
                                child: Padding(
                                  padding: const EdgeInsets.all(Space.md),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          _appIcon(a, size: 32),
                                          const Spacer(),
                                          if (selected)
                                            Icon(
                                              Icons.check_circle,
                                              size: 18,
                                              color: scheme.primary,
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: Space.sm),
                                      Text(
                                        a.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.titleSmall,
                                      ),
                                      Text(
                                        a.package,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: packIntoRows(cells, columns: columns),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
