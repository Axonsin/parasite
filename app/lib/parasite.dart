import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'locale_controller.dart';

/// Everything privileged is executed by the module's root-side agent; the module's rdoc.sh is the
/// single implementation of "what does arming mean", so this app asks it rather than reimplementing
/// it. The app itself holds no root and needs no permission for this - see AgentClient.kt.
class Bridge {
  static final Stream<Map<String, dynamic>> controlResults = const EventChannel(
    'com.rdcparasite.console/control_results',
  ).receiveBroadcastStream().map((event) => (event as Map).cast<String, dynamic>());

  static final Stream<dynamic> captureNotifications = const EventChannel(
    'com.rdcparasite.console/capture_notifications',
  ).receiveBroadcastStream();
  static Future<Map<String, dynamic>?> consumeCaptureNotification() async {
    final result = await _ch.invokeMethod('consumeCaptureNotification');
    return result == null ? null : (result as Map).cast<String, dynamic>();
  }
  static final Stream<Map<String, dynamic>> operationProgress = const EventChannel(
    'com.rdcparasite.console/progress',
  ).receiveBroadcastStream().map((event) => (event as Map).cast<String, dynamic>());
  static Future<Map<String, dynamic>> environmentInfo() async =>
      ((await _ch.invokeMethod('environmentInfo')) as Map)
          .cast<String, dynamic>();

  static Future<void> openProject(String url) =>
      _ch.invokeMethod('openProject', {'url': url});

  static const MethodChannel _ch = MethodChannel(
    'com.rdcparasite.console/module',
  );

  /// Runs a module command with already-tokenized arguments.
  static Future<ExecResult> moduleArgs(
    List<String> args, {
    int timeoutMs = 15000,
    bool fresh = false,
  }) async {
    final r = await _ch.invokeMethod('exec', {
      'args': args,
      'timeoutMs': timeoutMs,
      if (fresh) 'fresh': true,
    });
    final m = (r as Map).cast<String, dynamic>();
    return ExecResult(
      code: (m['code'] as num).toInt(),
      stdout: (m['stdout'] as String?) ?? '',
      stderr: (m['stderr'] as String?) ?? '',
    );
  }

  /// Runs a module command line, e.g. "status" or "trigger 1 prop".
  static Future<ExecResult> module(String cmd, {int timeoutMs = 15000, bool fresh = false}) =>
      moduleArgs(cmd.trim().split(RegExp(r'\s+')), timeoutMs: timeoutMs, fresh: fresh);

  static Future<Map<String, dynamic>> notificationState() async =>
      ((await _ch.invokeMethod('notificationState')) as Map)
          .cast<String, dynamic>();
  static Future<void> requestNotifications({bool force = false}) async {
    await _ch.invokeMethod('requestNotificationPermission', {'force': force});
  }

  static Future<void> notificationSettings() =>
      _ch.invokeMethod('notificationSettings');
  static Future<String?> thumbnail(CaptureFile file) =>
      _ch.invokeMethod<String>('thumbnail', file.arguments);
  static Future<String?> startExport(CaptureFile file) async {
    await requestNotifications();
    final result = await _ch.invokeMethod('startExport', file.arguments);
    return result == null ? null : (result as Map)['id'] as String?;
  }

  static Future<List<Map<String, dynamic>>> exports() async =>
      ((await _ch.invokeMethod('exportState')) as List)
          .map((e) => (e as Map).cast<String, dynamic>())
          .toList();
  static Future<void> cancelExport(String id) =>
      _ch.invokeMethod('cancelExport', {'id': id});

  /// Removes one export record (the notice card); the exported file stays.
  static Future<void> deleteExport(String id) =>
      _ch.invokeMethod('deleteExport', {'id': id});
  static Future<void> shareCapture(String uri) =>
      _ch.invokeMethod('shareCapture', {'uri': uri});

  /// Shares a capture file straight from storage (the game's or the collected folder).
  static Future<void> sharePath(String path) =>
      _ch.invokeMethod('sharePath', {'path': path});

  /// Shares several captures at once through the system multi-file chooser.
  static Future<void> sharePaths(List<String> paths) =>
      _ch.invokeMethod('sharePaths', {'paths': paths});

  /// Opens the folder containing the capture in the system file manager.
  static Future<void> openFolder(String path) =>
      _ch.invokeMethod('openFolder', {'path': path});

  static Future<List<ActivityEntry>> listActivities(String package) async =>
      ((await _ch.invokeMethod('listActivities', {'package': package})) as List)
          .map(
            (entry) =>
                ActivityEntry.fromMap((entry as Map).cast<String, dynamic>()),
          )
          .toList();

  static Future<List<AppEntry>> listApps() async {
    final r = await _ch.invokeMethod('listApps');
    return (r as List)
        .map((e) => AppEntry.fromMap((e as Map).cast<String, dynamic>()))
        .toList();
  }

  static Future<bool> hasOverlayPermission() async =>
      (await _ch.invokeMethod('hasOverlayPermission') as bool?) ?? false;

  static Future<void> requestOverlayPermission() =>
      _ch.invokeMethod('requestOverlayPermission');

  static Stream<bool> get overlayStates =>
      const EventChannel('com.rdcparasite.console/overlay')
          .receiveBroadcastStream()
          .map((value) => value == true);

  static Future<bool> overlayRunning() async =>
      (await _ch.invokeMethod('overlayRunning') as bool?) ?? false;

  static Future<void> startOverlay() => _ch.invokeMethod('startOverlay');

  static Future<void> stopOverlay() => _ch.invokeMethod('stopOverlay');

  /// Why the last start failed, if it did (empty when the window came up).
  static Future<String> overlayError() async =>
      (await _ch.invokeMethod('overlayError') as String?) ?? '';

  static const EventChannel logChannel = EventChannel(
    'com.rdcparasite.console/log',
  );

  static Future<void> startLog() => _ch.invokeMethod('startLog');

  static Future<void> stopLog() => _ch.invokeMethod('stopLog');

  /// Opens the module's daily-log folder in a file manager (browses the app
  /// media tree directly; no agent round trip).
  static Future<void> openLogFolder() => _ch.invokeMethod('openLogFolder');
}

class ExecResult {
  final int code;
  final String stdout;
  final String stderr;
  const ExecResult({
    required this.code,
    required this.stdout,
    required this.stderr,
  });

  bool get ok => code == 0;
  String get text => (stdout + (stderr.isEmpty ? '' : '\n$stderr')).trim();
}

class AppEntry {
  final String package;
  final String label;
  final Uint8List? icon;
  const AppEntry({
    required this.package,
    required this.label,
    this.icon,
  });

  factory AppEntry.fromMap(Map<String, dynamic> m) => AppEntry(
    package: m['package'] as String,
    label: (m['label'] as String?) ?? m['package'] as String,
    icon: m['icon'] as Uint8List?,
  );
}

/// Install-source probe of one target (rdoc.sh status targets[].install).
class InstallState {
  final String fs; // none | normal | incremental-fs
  final String installer; // recorded installer package, 'none' when absent
  final bool pairip;
  final bool pairipUnknown; // scan failed (unreadable apk); pairip is not a real "no"
  const InstallState({
    this.fs = 'none',
    this.installer = 'none',
    this.pairip = false,
    this.pairipUnknown = false,
  });

  /// Play streamed installs put the app dir on incremental-fs, which arm cannot write to.
  bool get incremental => fs.startsWith('incremental');

  factory InstallState.fromMap(Map<String, dynamic> m) => InstallState(
    fs: (m['fs'] as String?) ?? 'none',
    installer: (m['installer'] as String?) ?? 'none',
    pairip: (m['pairip'] as bool?) ?? false,
    pairipUnknown: (m['pairip_unknown'] as bool?) ?? false,
  );
}

/// One entry of rdoc.sh status --targets[]
class TargetState {
  final String package;
  final bool installed;
  final bool deployed;
  final String libdir;
  final String pid;

  /// Install-source probe; null when this snapshot omits it (the lightweight
  /// control response does). Null means "unknown", never a confirmed negative.
  final InstallState? install;
  const TargetState({
    required this.package,
    required this.installed,
    required this.deployed,
    required this.libdir,
    required this.pid,
    required this.install,
  });

  bool get running => pid.isNotEmpty;

  factory TargetState.fromMap(Map<String, dynamic> m) => TargetState(
    package: m['package'] as String,
    installed: (m['installed'] as bool?) ?? false,
    deployed: (m['deployed'] as bool?) ?? false,
    libdir: (m['libdir'] as String?) ?? '',
    pid: ((m['pid'] as String?) ?? '').trim(),
    install: (m['install'] as Map?) == null
        ? null
        : InstallState.fromMap((m['install'] as Map).cast<String, dynamic>()),
  );
}

class CaptureFile {
  final String captureId;
  final String storageName;
  final String location;
  final String name;
  final int size;
  final int mtime;
  final String package;
  final String origin;
  final String path;
  const CaptureFile({
    this.captureId = '',
    this.storageName = '',
    this.location = 'source',
    required this.name,
    required this.size,
    required this.mtime,
    this.package = '',
    this.origin = 'media',
    this.path = '',
  });
  String get identity =>
      captureId.isNotEmpty ? captureId : '$package/$origin/$name/$mtime/$size';
  Map<String, dynamic> get arguments => {
    'capture_id': captureId,
    'storage_name': storageName,
    'location': location,
    'package': package,
    'origin': origin,
    'name': name,
    'size': size,
    'mtime': mtime,
  };

  String get sizeText => size > 1024 * 1024 * 1024
      ? '${(size / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB'
      : '${(size / (1024 * 1024)).toStringAsFixed(0)} MB';

  /// Bottom-left card stamp, e.g. `2026-10-04 | 01:23:45`.
  String get stampText => formatStamp(mtime);

  factory CaptureFile.fromMap(Map<String, dynamic> m) => CaptureFile(
    captureId: m['capture_id'] as String? ?? '',
    storageName: m['storage_name'] as String? ?? '',
    location: m['location'] as String? ?? 'source',
    name: m['name'] as String,
    size: (m['size'] as num?)?.toInt() ?? 0,
    mtime: (m['mtime'] as num?)?.toInt() ?? 0,
    package: m['package'] as String? ?? '',
    origin: m['origin'] as String? ?? 'media',
    path: m['path'] as String? ?? '',
  );
}

/// Shared card timestamp: date | wall time with seconds, from epoch seconds.
String formatStamp(int epochSeconds) {
  final d = DateTime.fromMillisecondsSinceEpoch(epochSeconds * 1000);
  String p(int v) => v.toString().padLeft(2, '0');
  return '${d.year}-${p(d.month)}-${p(d.day)} | '
      '${p(d.hour)}:${p(d.minute)}:${p(d.second)}';
}

class ActivityEntry {
  final String component;
  final String name;
  final bool enabled;
  final bool exported;
  final bool alias;
  ActivityEntry.fromMap(Map<String, dynamic> value)
    : component = value['component'] as String,
      name = value['name'] as String,
      enabled = value['enabled'] == true,
      exported = value['exported'] == true,
      alias = value['alias'] == true;

  bool matches(String value) {
    String normalize(String text) {
      final parts = text.split('/');
      if (parts.length != 2) return text;
      final name = parts[1].startsWith('.')
          ? '${parts[0]}${parts[1]}'
          : parts[1];
      return '${parts[0]}/$name';
    }

    return normalize(component) == normalize(value);
  }
}

class LaunchInfo {
  final String package;
  final String defaultActivity;
  final String overrideActivity;
  final String warning;
  final String extraArguments;
  final bool extraArgumentsEnabled;
  LaunchInfo.fromJson(Map<String, dynamic> value)
    : package = value['package'] as String,
      defaultActivity = value['default_activity'] as String? ?? '',
      overrideActivity = value['override_activity'] as String? ?? '',
      warning = value['warning'] as String? ?? '',
      extraArguments = value['extra_arguments'] as String? ?? '',
      extraArgumentsEnabled = value['extra_arguments_enabled'] == 1;
}

/// Parsed `rdoc.sh status` snapshot.
class ParasiteState {
  final int api;
  final String moduleVersion;
  final String moduleDir;
  final String targets;
  final int settingsGate;
  final int forceDebuggable;
  final String triggerMode;
  final int triggerWait;
  final int layerLogKeep;
  final String layerPath;
  final int layerSize;
  final String layerSha;
  final bool layerPropTrigger;
  final bool armed;
  final String propForceDebuggable;
  final String propGpuDebugLayers;
  final String propGpuDebugApp;
  final String propCaptureNow;
  final String propOverlay;
  final String propGlesLayers;
  final int port;
  final List<TargetState> targetList;
  final List<CaptureFile> captures;
  final String activeTarget;
  final String configuredOverlay;
  final String launchActivity;
  final bool agentEnabled;
  final bool fridaEnabled;
  final bool fridaPayload;
  final bool fridaDeployed;
  final int fridaPort;
  final bool fridaPortRoll;
  final Map<String, dynamic> snapshot;

  const ParasiteState({
    required this.api,
    required this.moduleVersion,
    required this.moduleDir,
    required this.targets,
    required this.settingsGate,
    required this.forceDebuggable,
    required this.triggerMode,
    required this.triggerWait,
    required this.layerPath,
    required this.layerSize,
    required this.layerSha,
    required this.layerPropTrigger,
    required this.armed,
    required this.propForceDebuggable,
    required this.propGpuDebugLayers,
    required this.propGpuDebugApp,
    required this.propCaptureNow,
    required this.propOverlay,
    required this.propGlesLayers,
    required this.port,
    required this.targetList,
    required this.captures,
    this.activeTarget = '',
    this.configuredOverlay = 'unset',
    this.launchActivity = '',
    this.agentEnabled = true,
    this.fridaEnabled = false,
    this.fridaPayload = false,
    this.fridaDeployed = false,
    this.fridaPort = 27042,
    this.fridaPortRoll = true,
    this.layerLogKeep = 7,
    this.snapshot = const {},
  });

  /// Keep capture metadata and settings while replacing authoritative live control fields.
  ParasiteState withControl(Map<String, dynamic> control) {
    if (control['armed'] is! bool || control['targets'] is! List) {
      throw FormatException(localeController.l10n.moduleControlStateMissing);
    }
    return ParasiteState.fromJson({
      ...snapshot,
      'armed': control['armed'],
      'targets': control['targets'],
      if (control['frida'] is Map) 'frida': control['frida'],
      if (control['layer_selection'] is Map) 'layer_selection': control['layer_selection'],
      if (control['compatibility'] is Map)
        'compatibility': control['compatibility'],
      'props': {
        ...(snapshot['props'] as Map? ?? {}),
        ...(control['props'] as Map? ?? {}),
      },
    });
  }

  Map<String, dynamic> get layerSelection =>
      (snapshot['layer_selection'] as Map?)?.cast<String, dynamic>() ?? {};

  /// Layer features of the effective layer: the deployed record wins when present,
  /// otherwise the selected source (rdoc.sh layer_selection.features).
  bool layerFeature(String feature) =>
      ((snapshot['layer_selection'] as Map?)?['features'] as Map?)?[feature] ==
      true;
  String get effectiveTriggerMode =>
      (snapshot['layer_selection'] as Map?)?['effective_trigger_mode']
          as String? ??
      triggerMode;

  InstallState? get activeInstall => first?.install;

  TargetState? get first =>
      targetList.where((t) => t.package == activeTarget).firstOrNull ??
      targetList.firstOrNull;

  factory ParasiteState.fromJson(Map<String, dynamic> j) {
    final cfg = (j['config'] as Map?)?.cast<String, dynamic>() ?? {};
    final layer = (j['layer'] as Map?)?.cast<String, dynamic>() ?? {};
    final mod = (j['module'] as Map?)?.cast<String, dynamic>() ?? {};
    final props = (j['props'] as Map?)?.cast<String, dynamic>() ?? {};
    final frida = (j['frida'] as Map?)?.cast<String, dynamic>() ?? {};
    int asInt(dynamic v) =>
        v == null ? 0 : (v is num ? v.toInt() : int.tryParse('$v') ?? 0);
    String asStr(dynamic v) => v == null ? '' : '$v';
    return ParasiteState(
      snapshot: Map.unmodifiable(j),
      api: asInt(j['api']),
      moduleVersion: asStr(mod['version']),
      moduleDir: asStr(mod['dir']),
      targets: asStr(cfg['targets']),
      activeTarget: asStr(cfg['active_target']).isEmpty
          ? asStr(cfg['targets']).split(' ').first
          : asStr(cfg['active_target']),
      configuredOverlay: cfg['overlay'] as String? ?? 'unset',
      launchActivity: asStr(cfg['launch_activity']),
      agentEnabled: asInt(cfg['agent'] ?? 1) == 1,
      fridaEnabled: asInt(cfg['frida'] ?? frida['enabled'] ?? 0) == 1,
      fridaPayload: (frida['payload'] as bool?) ?? false,
      fridaDeployed: (frida['deployed'] as bool?) ?? false,
      fridaPort: asInt(frida['port'] ?? 27042) == 0 ? 27042 : asInt(frida['port']),
      fridaPortRoll: asInt(cfg['frida_port_roll'] ?? 1) == 1,
      settingsGate: asInt(cfg['settings_gate']),
      forceDebuggable: asInt(cfg['force_debuggable']),
      triggerMode: asStr(cfg['trigger_mode']),
      triggerWait: asInt(cfg['trigger_wait']),
      layerLogKeep: asInt(cfg['layer_log_keep'] ?? 7),
      layerPath: asStr(layer['path']),
      layerSize: asInt(layer['size']),
      layerSha: asStr(layer['sha256']),
      layerPropTrigger: (layer['prop_trigger'] as bool?) ?? false,
      armed: (j['armed'] as bool?) ?? false,
      propForceDebuggable: asStr(props['force_debuggable']),
      propGpuDebugLayers: asStr(props['enable_gpu_debug_layers']),
      propGpuDebugApp: asStr(props['gpu_debug_app']),
      propCaptureNow: asStr(props['rdoc_capturenow']),
      propOverlay: asStr(props['rdoc_overlay']),
      propGlesLayers: asStr(props['gles_layers']),
      port: asInt(j['port']),
      targetList: ((j['targets'] as List?) ?? [])
          .map((e) => TargetState.fromMap((e as Map).cast<String, dynamic>()))
          .toList(),
      captures:
          ((j['captures'] as List?) ?? [])
              .map(
                (e) => CaptureFile.fromMap((e as Map).cast<String, dynamic>()),
              )
              .toList()
            ..sort((a, b) => b.mtime.compareTo(a.mtime)),
    );
  }
}

/// Thin wrapper over the module's rdoc.sh commands.
class Parasite {
  static const int supportedApi = 4;
  static const String repairStore = 'com.android.vending';
  static int triggerWait = 90;
  static String triggerMode = 'auto';
  static bool liveSession = false;
  static String liveSessionId = '';
  static int captureTimeout(String? mode) =>
      (triggerWait +
          30 +
          (!liveSession && (mode ?? triggerMode) == 'auto'
              ? triggerWait.clamp(0, 30)
              : 0)) *
      1000;

  static Future<ExecResult> _run(String args, {int timeoutMs = 30000}) =>
      Bridge.module(args, timeoutMs: timeoutMs);

  /// null when the module is not installed / not usable, with [statusError] explaining why.
  static String statusError = '';

  static Future<ParasiteState?> status({bool fresh = false}) async {
    final r = await Bridge.module('status', timeoutMs: 25000, fresh: fresh);
    if (r.stdout.trim().isEmpty) {
      final l10n = localeController.l10n;
      statusError = l10n.moduleStatusUnreadable(
        r.text.isEmpty ? l10n.moduleNoOutput : r.text,
      );
      return null;
    }
    try {
      final state = ParasiteState.fromJson(
        (jsonDecode(r.stdout) as Map).cast<String, dynamic>(),
      );
      if (!r.ok || state.api != supportedApi) {
        statusError = localeController.l10n.moduleApiMismatch('${state.api}');
        return null;
      }
      final connection = state.snapshot['target_control'] as Map?;
      liveSession = connection?['state'] == 'connected';
      liveSessionId = liveSession ? '${connection?['session'] ?? ''}' : '';
      triggerWait = state.triggerWait.clamp(1, 600);
      triggerMode = state.effectiveTriggerMode;
      statusError = '';
      return state;
    } catch (e) {
      statusError = localeController.l10n.moduleParseFailed('$e');
      return null;
    }
  }

  static Future<ExecResult> control(bool armed) => Bridge.moduleArgs([
    'control',
    armed ? 'arm' : 'disarm',
  ], timeoutMs: 90000);
  static Future<LaunchInfo> launchInfo(String package) async {
    final result = await Bridge.moduleArgs(['launch-info', package]);
    if (!result.ok) throw Exception(result.text);
    return LaunchInfo.fromJson(
      (jsonDecode(result.stdout) as Map).cast<String, dynamic>(),
    );
  }

  static Future<ExecResult> setLaunchActivity(
    String package,
    String activity, [
    String? extraArguments,
    bool? extraArgumentsEnabled,
  ]) {
    if (extraArguments != null &&
        (extraArguments.contains('\n') || extraArguments.contains('\r'))) {
      return Future.value(
        ExecResult(
          code: 1,
          stdout: '',
          stderr: localeController.l10n.moduleExtraArgsSingleLine,
        ),
      );
    }
    return Bridge.moduleArgs([
      'launch-set',
      package,
      activity,
      ?extraArguments,
      if (extraArgumentsEnabled != null) extraArgumentsEnabled ? '1' : '0',
    ]);
  }

  static Future<ExecResult> launch() => _run('launch', timeoutMs: 30000);
  static Future<ExecResult> overlay(String state) => _run('overlay $state');
  static Future<ExecResult> setKey(String key, String value) =>
      Bridge.moduleArgs(['set', key, value], timeoutMs: 30000);

  static Future<ExecResult> addTarget(String package) =>
      Bridge.moduleArgs(['target-add', package]);
  static Future<ExecResult> removeTarget(String package) =>
      Bridge.moduleArgs(['target-remove', package]);
  static Future<ExecResult> selectTarget(String package) =>
      Bridge.moduleArgs(['select-target', package]);
  static Future<ExecResult> deleteFile(CaptureFile file) => Bridge.moduleArgs([
    'capture',
    'delete',
    file.captureId,
  ], timeoutMs: 30000);
  static Future<ExecResult> deleteTarget(String package) =>
      Bridge.moduleArgs(['capture', 'delete-all', package], timeoutMs: 60000);

  /// Waits for the capture to be written, so the timeout has to cover a ~600 MB file.
  static Future<ExecResult> trigger({int frames = 1, String? mode}) async {
    // A denied or unavailable permission never prevents the capture itself.
    try { await Bridge.requestNotifications(); } catch (_) {}
    return liveSessionId.isNotEmpty
      ? Bridge.moduleArgs([
          'target',
          'trigger',
          liveSessionId,
          '$frames',
        ], timeoutMs: captureTimeout('socket'))
      : _run(
          'trigger $frames${mode == null ? '' : ' $mode'}',
          timeoutMs: captureTimeout(mode),
        );
  }

  static Future<ExecResult> deleteAll() =>
      Bridge.moduleArgs(['capture', 'delete-all', '--all'], timeoutMs: 60000);
  static Future<ExecResult> syncCaptures() => _run('capture sync-start');
  static Future<ExecResult> syncStatus([String? requestId]) => Bridge.moduleArgs(['capture', 'sync-status', ?requestId]);

  /// Starts the install-repair job for [package]. The command returns as soon as the precheck
  /// passed and the worker is spawned; phases are polled via [repairStatus].
  static Future<RepairStartResult> repairStart(String package) async {
    final r = await Bridge.moduleArgs(
      ['repair', 'start', package],
      timeoutMs: 45000,
    );
    if (!r.ok) {
      return RepairStartResult(ok: false, message: r.text);
    }
    final json = r.stdout.trim().isEmpty
        ? null
        : (jsonDecode(r.stdout) as Map).cast<String, dynamic>();
    final plan = (json?['plan'] as Map?)?.cast<String, dynamic>() ?? {};
    return RepairStartResult(
      ok: true,
      jobId: (json?['job'] as String?) ?? '',
      plan: RepairPlan.fromMap(plan),
    );
  }

  /// null when there is no (recent) job. A malformed reply is surfaced instead of
  /// being mistaken for "no job" - the module is same-repo, so parsing bugs must show.
  static RepairJobState? _parseJob(ExecResult r) {
    if (!r.ok || r.stdout.trim().isEmpty) return null;
    try {
      return RepairJobState.fromMap(
        (jsonDecode(r.stdout) as Map).cast<String, dynamic>(),
      );
    } catch (e) {
      debugPrint('repair job parse failed: $e');
      return null;
    }
  }

  static Future<RepairJobState?> repairStatus([String? jobId]) async =>
      _parseJob(await Bridge.moduleArgs([
        'repair',
        'status',
        ?jobId,
      ], timeoutMs: 15000));

  static Future<RepairJobState?> repairCancel(String jobId) async =>
      _parseJob(await Bridge.moduleArgs(
        ['repair', 'cancel', jobId],
        timeoutMs: 15000,
      ));
}

/// The repair precheck carried in `repair start`'s response.
class RepairPlan {
  final String pkg;
  final String fs;
  final String installer;
  final bool pairip;
  final bool spoof;
  final int total;
  final int apks;
  const RepairPlan({
    this.pkg = '',
    this.fs = '',
    this.installer = 'none',
    this.pairip = false,
    this.spoof = false,
    this.total = 0,
    this.apks = 0,
  });

  bool get incremental => fs.startsWith('incremental');

  factory RepairPlan.fromMap(Map<String, dynamic> m) => RepairPlan(
    pkg: (m['pkg'] as String?) ?? '',
    fs: (m['fs'] as String?) ?? '',
    installer: (m['installer'] as String?) ?? 'none',
    pairip: (m['pairip'] as bool?) ?? false,
    spoof: (m['spoof'] as bool?) ?? false,
    total: (m['total'] as num?)?.toInt() ?? 0,
    apks: (m['apks'] as num?)?.toInt() ?? 0,
  );
}

class RepairStartResult {
  final bool ok;
  final String jobId;
  final RepairPlan plan;
  final String message;
  const RepairStartResult({
    required this.ok,
    this.jobId = '',
    this.plan = const RepairPlan(),
    this.message = '',
  });
}

/// Progress of one repair job (`repair status`).
class RepairJobState {
  final String job;
  final String state; // preparing|stopping|extracting|installing|verifying|spoofing|booting|done|error|cancelled
  final String pkg;
  final String error;
  final int bytes;
  final int total;
  final bool spoof;
  const RepairJobState({
    this.job = '',
    this.state = '',
    this.pkg = '',
    this.error = '',
    this.bytes = 0,
    this.total = 0,
    this.spoof = false,
  });

  /// An empty state means the payload was not a repair job at all (e.g. another
  /// command's JSON), never an in-flight job - the module always reports a
  /// concrete state for a real job.
  bool get active =>
      state.isNotEmpty &&
      state != 'done' &&
      state != 'error' &&
      state != 'cancelled';

  String get phaseText {
    final l10n = localeController.l10n;
    final names = {
      'preparing': l10n.modulePhasePreparing,
      'stopping': l10n.modulePhaseStopping,
      'extracting': l10n.modulePhaseExtracting,
      'installing': l10n.modulePhaseInstalling,
      'verifying': l10n.modulePhaseVerifying,
      'spoofing': l10n.modulePhaseSpoofing,
      'booting': l10n.modulePhaseBooting,
      'done': l10n.modulePhaseDone,
      'error': l10n.modulePhaseError,
      'cancelled': l10n.modulePhaseCancelled,
    };
    return names[state] ?? state;
  }

  factory RepairJobState.fromMap(Map<String, dynamic> m) => RepairJobState(
    job: (m['job'] as String?) ?? '',
    state: (m['state'] as String?) ?? '',
    pkg: (m['pkg'] as String?) ?? '',
    error: (m['error'] as String?) ?? '',
    bytes: (m['bytes'] as num?)?.toInt() ?? 0,
    total: (m['total'] as num?)?.toInt() ?? 0,
    spoof: (m['spoof'] as bool?) ?? false,
  );
}
