import 'compatibility_settings.dart';
import 'capture_preview.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import 'parasite.dart';
import 'main.dart';

// ---------------------------------------------------------------- captures

class CapturesPage extends StatefulWidget {
  const CapturesPage({super.key});
  @override
  State<CapturesPage> createState() => _CapturesPageState();
}

class _CapturesPageState extends State<CapturesPage> {
  Timer? _timer;
  List<Map<String, dynamic>> _jobs = [];
  Map<String, dynamic> _notifications = {};
  @override
  void initState() {
    super.initState();
    _poll();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _poll());
  }

  Future<void> _poll() async {
    try {
      final jobs = await Bridge.exports();
      final notifications = await Bridge.notificationState();
      if (mounted) {
        setState(() {
          _jobs = jobs;
          _notifications = notifications;
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = appState.state;
    final caps = state?.captures ?? const <CaptureFile>[];
    final modern = (state?.api ?? 0) >= 3;
    final total = caps.fold<int>(0, (a, b) => a + b.size);
    return RefreshIndicator(
      onRefresh: appState.refresh,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${caps.length} 个产物 · 共 '
                      '${(total / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB',
                    ),
                  ),
                  TextButton.icon(
                    onPressed: appState.busy || caps.isEmpty
                        ? null
                        : () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (c) => AlertDialog(
                                title: const Text('删除全部产物？'),
                                content: const Text(
                                  '目标应用目录与归集目录下的所有 .rdc 会被删除，不可恢复。',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(c, false),
                                    child: const Text('取消'),
                                  ),
                                  FilledButton(
                                    onPressed: () => Navigator.pop(c, true),
                                    child: const Text('删除'),
                                  ),
                                ],
                              ),
                            );
                            if (ok == true) {
                              await appState.run('删除全部产物', () async {
                                if (modern) {
                                  // the page lists every game, so the button
                                  // clears configured targets plus every game
                                  // still holding captures, not just the active one
                                  final pkgs = <String>{
                                    for (final t in state!.targetList) t.package,
                                    for (final c in state.captures)
                                      if (c.package.isNotEmpty) c.package,
                                  };
                                  for (final p in pkgs) {
                                    await Parasite.deleteTarget(p);
                                  }
                                  return const ExecResult(
                                    code: 0,
                                    stdout: '已删除全部目标的产物',
                                    stderr: '',
                                  );
                                }
                                return Parasite.deleteAll();
                              });
                            }
                          },
                    icon: const Icon(Icons.delete_sweep),
                    label: const Text('全部删除'),
                  ),
                ],
              ),
            ),
          ),
          if (caps.isEmpty && _jobs.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('还没有截帧产物')),
            ),
          if (!modern)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('缩略图、导出和多目标管理需要模块 API 3'),
            ),
          if (modern &&
              _notifications.isNotEmpty &&
              (_notifications['enabled'] != true ||
                  _notifications['exportChannelEnabled'] != true))
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: TextButton.icon(
                onPressed: Bridge.notificationSettings,
                icon: const Icon(Icons.notifications_off_outlined),
                label: const Text('导出通知未开启 · 去设置（任务仍可运行）'),
              ),
            ),
          ...buildCaptureTimeline(
            caps,
            modern ? _jobs : const <Map<String, dynamic>>[],
            modern: modern,
          ),
          const SizedBox(height: 60),
        ],
      ),
    );
  }
}

/// The artifacts page is one timeline: capture tiles and export records
/// interleaved by their timestamps, newest first, every target together. A tie
/// puts the export record first because exporting a capture always happens
/// after the capture itself. Export records only join on API 3 (the store the
/// modern export flow writes); older modules keep the plain capture list.
List<Widget> buildCaptureTimeline(
  Iterable<CaptureFile> captures,
  Iterable<Map<String, dynamic>> jobs, {
  bool modern = true,
}) {
  final entries = <(int, int, Widget)>[
    for (final c in captures)
      (
        c.mtime,
        1,
        CaptureTile(key: ValueKey(c.identity), capture: c, modern: modern),
      ),
    for (final j in jobs)
      (
        (j['updated'] as num? ?? 0).toInt(),
        0,
        _ExportJobCard(key: ValueKey('export-record/${j['id']}'), job: j),
      ),
  ]..sort((a, b) => b.$1 != a.$1 ? b.$1.compareTo(a.$1) : a.$2.compareTo(b.$2));
  return [for (final e in entries) e.$3];
}

class CaptureTile extends StatefulWidget {
  final CaptureFile capture;
  final bool modern;
  const CaptureTile({super.key, required this.capture, required this.modern});
  @override
  State<CaptureTile> createState() => _CaptureTileState();
}

class _CaptureTileState extends State<CaptureTile> {
  Future<String?>? _thumbnail;
  @override
  void initState() {
    super.initState();
    if (widget.modern) {
      _thumbnail = Bridge.thumbnail(widget.capture).catchError((_) => null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.capture;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onLongPress: widget.modern ? _showActions : null,
        child: Column(
          children: [
            ListTile(
              leading: SizedBox(
                width: 72,
                height: 48,
                child: FutureBuilder<String?>(
                  future: _thumbnail,
                  builder: (_, snapshot) => snapshot.data == null
                      ? const Icon(Icons.movie_outlined)
                      : Semantics(
                          button: true,
                          label: '放大预览 ${c.name}',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => showCapturePreview(
                              context,
                              path: snapshot.data!,
                              tag: 'capture-preview/${c.identity}',
                              name: c.name,
                            ),
                            child: CapturePreviewImage(
                              path: snapshot.data!,
                              tag: 'capture-preview/${c.identity}',
                            ),
                          ),
                        ),
                ),
              ),
              title: Text(c.name, style: const TextStyle(fontSize: 13.5)),
              subtitle: Text(c.sizeText),
            ),
            Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 16),
                    child: Text(
                      c.stampText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.black54,
                      ),
                    ),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (widget.modern)
                      IconButton(
                        key: const ValueKey('capture-more'),
                        tooltip: '更多操作 ${c.name}',
                        icon: const Icon(Icons.more_vert),
                        onPressed: appState.busy ? null : _showActions,
                      ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: '删除 ${c.name}',
                      onPressed: appState.busy
                          ? null
                          : () => appState.run(
                              '删除 ${c.name}',
                              () => widget.modern
                                  ? Parasite.deleteFile(c)
                                  : Parasite.deleteCapture(c.name),
                            ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _export() => appState.run('导出 ${widget.capture.name}', () async {
    final id = await Bridge.startExport(widget.capture);
    return ExecResult(
      code: 0,
      stdout: id == null ? '已取消保存' : '导出任务已启动',
      stderr: '',
    );
  }, refreshAfter: false);

  Future<void> _share() => appState.run('分享 ${widget.capture.name}', () async {
    await Bridge.sharePath(widget.capture.path);
    return const ExecResult(code: 0, stdout: '已调起系统分享', stderr: '');
  }, refreshAfter: false);

  Future<void> _openFolder() =>
      appState.run('打开 ${widget.capture.name} 所在文件夹', () async {
        await Bridge.openFolder(widget.capture.path);
        return const ExecResult(code: 0, stdout: '已调起文件管理器', stderr: '');
      }, refreshAfter: false);

  Future<void> _showActions() {
    final c = widget.capture;
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                c.name,
                style: Theme.of(sheet).textTheme.titleSmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.download),
              title: const Text('导出到 Download'),
              onTap: () {
                Navigator.pop(sheet);
                _export();
              },
            ),
            ListTile(
              leading: const Icon(Icons.folder_open),
              title: const Text('打开所在文件夹'),
              onTap: () {
                Navigator.pop(sheet);
                _openFolder();
              },
            ),
            ListTile(
              leading: const Icon(Icons.share),
              title: const Text('分享'),
              onTap: () {
                Navigator.pop(sheet);
                _share();
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// One export record on the timeline (the page owns the polling).
class _ExportJobCard extends StatelessWidget {
  const _ExportJobCard({super.key, required this.job});

  final Map<String, dynamic> job;

  @override
  Widget build(BuildContext context) {
    final j = job;
    return Card(
      // stretch keeps the notice card as wide as the capture tiles instead of
      // shrink-wrapping to its own text width and centering it.
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${j['name']}'),
            Text(
              '${{'queued': '准备导出', 'copying': '读取产物', 'publishing': '写入 Download', 'done': '已完成', 'cancelled': '已取消', 'error': '失败'}[j['state']] ?? j['state']} · ${j['path'] ?? j['error'] ?? ''}',
            ),
            if ([
              'queued',
              'copying',
              'publishing',
            ].contains(j['state'])) ...[
              LinearProgressIndicator(
                value: (j['total'] as num? ?? 0) > 0
                    ? ((j['bytes'] as num? ?? 0) / (j['total'] as num))
                          .clamp(0, 1)
                          .toDouble()
                    : null,
              ),
              Row(
                children: [
                  Expanded(child: _JobStamp(j)),
                  TextButton(
                    onPressed: () => Bridge.cancelExport(j['id'] as String),
                    child: const Text('取消导出'),
                  ),
                ],
              ),
            ],
            if (j['state'] == 'done' ||
                j['state'] == 'error' ||
                j['state'] == 'cancelled')
              Row(
                children: [
                  Expanded(child: _JobStamp(j)),
                  const SizedBox(width: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (j['state'] == 'done')
                        TextButton.icon(
                          onPressed: () =>
                              Bridge.shareCapture(j['uri'] as String),
                          icon: const Icon(Icons.share),
                          label: const Text('分享 RDC'),
                        )
                      else
                        TextButton.icon(
                          onPressed: () => appState.run('重试导出', () async {
                            await Bridge.startExport(
                              CaptureFile.fromMap(j),
                            );
                            return const ExecResult(
                              code: 0,
                              stdout: '导出任务已启动',
                              stderr: '',
                            );
                          }, refreshAfter: false),
                          icon: const Icon(Icons.refresh),
                          label: const Text('重试导出'),
                        ),
                      // clears the record only - the exported file stays in Download
                      IconButton(
                        key: ValueKey('delete-export/${j['id']}'),
                        tooltip: '删除记录 ${j['name']}',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: appState.busy
                            ? null
                            : () => appState.run(
                                '删除导出记录 ${j['name']}', () async {
                                await Bridge.deleteExport(
                                  j['id'] as String,
                                );
                                return const ExecResult(
                                  code: 0,
                                  stdout: '已删除记录（导出文件保留）',
                                  stderr: '',
                                );
                              }),
                      ),
                    ],
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- live log

/// Bottom-left record stamp: when the export job reached its current state
/// (the store stamps each record with its file mtime).
class _JobStamp extends StatelessWidget {
  final Map<String, dynamic> job;
  const _JobStamp(this.job);

  @override
  Widget build(BuildContext context) {
    final updated = (job['updated'] as num?)?.toInt() ?? 0;
    return Text(
      updated > 0 ? formatStamp(updated) : '',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 12, color: Colors.black54),
    );
  }
}

class LogPage extends StatefulWidget {
  const LogPage({super.key});

  @override
  State<LogPage> createState() => _LogPageState();
}

class _LogPageState extends State<LogPage> {
  final List<String> _lines = [];
  StreamSubscription<dynamic>? _sub;
  bool _running = false;
  bool _autoscroll = true;
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    // IndexedStack builds every tab at cold start, so tailing begins with the
    // app; 开始/停止 remains the manual control from there.
    _running = true;
    _begin();
  }

  @override
  void dispose() {
    _sub?.cancel();
    Bridge.stopLog();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _begin() async {
    _lines.clear();
    _sub = Bridge.logChannel.receiveBroadcastStream().listen(
      (event) {
        final line = '$event';
        if (line == '__LOG_ENDED__') {
          setState(() => _running = false);
          return;
        }
        _lines.add(line);
        if (_lines.length > 2000) _lines.removeAt(0);
        setState(() {});
        if (_autoscroll && _scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      },
      onError: (e) {
        _lines.add('log stream error: $e');
        setState(() => _running = false);
      },
    );
    await Bridge.startLog(lines: 300);
  }

  Future<void> _start() async {
    if (_running) return;
    setState(() => _running = true);
    await _begin();
  }

  Future<void> _stop() async {
    await Bridge.stopLog();
    await _sub?.cancel();
    _sub = null;
    setState(() => _running = false);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: Row(
            children: [
              FilledButton.icon(
                onPressed: _running ? _stop : _start,
                icon: Icon(_running ? Icons.stop : Icons.play_arrow),
                label: Text(_running ? '停止' : '开始'),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: () => setState(_lines.clear),
                child: const Text('清空'),
              ),
              const Spacer(),
              Text(
                '${_lines.length} 行',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        SwitchListTile(
          dense: true,
          value: _autoscroll,
          onChanged: (v) => setState(() => _autoscroll = v),
          title: const Text('自动滚动到末尾'),
        ),
        Expanded(
          child: Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
            ),
            child: _lines.isEmpty
                ? Center(
                    child: Text(
                      _running
                          ? '正在读取层日志（logcat 的 renderdoc 标签，需要 root）…'
                          : '点「开始」读取层日志（logcat 的 renderdoc 标签，需要 root）',
                    ),
                  )
                : ListView.builder(
                    controller: _scroll,
                    itemCount: _lines.length,
                    itemBuilder: (context, i) => Text(
                      _lines[i],
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                      ),
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- settings

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = appState.state;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        if (s == null)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('读不到模块状态：先在「控制」页确认 root 与模块是否正常')),
          ),
        if (s != null) ...[
          _Section(
            title: '截帧捕获',
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('捕获帧数'),
                subtitle: const Text('每次截帧的帧数，默认 1 帧'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: '减少捕获帧数',
                      onPressed: appState.busy || appState.captureFrames <= 1
                          ? null
                          : () => appState.setCaptureFrames(
                              appState.captureFrames - 1,
                            ),
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                    Text('${appState.captureFrames} 帧'),
                    IconButton(
                      tooltip: '增加捕获帧数',
                      onPressed: appState.busy || appState.captureFrames >= 10
                          ? null
                          : () => appState.setCaptureFrames(
                              appState.captureFrames + 1,
                            ),
                      icon: const Icon(Icons.add_circle_outline),
                    ),
                  ],
                ),
              ),
              _Choice(
                label: '触发方式',
                value: s.triggerMode,
                options: const {
                  'auto': '自动（层支持就先用属性）',
                  'prop': '属性（debug.rdoc.capturenow）',
                  'socket': 'socket（模块里的 rdoc-trigger）',
                },
                onChanged: (v) => appState.run(
                  '触发方式 = $v',
                  () => Parasite.setKey('trigger_mode', v),
                ),
              ),
              _NumberField(
                label: '等待截帧写入上限（秒）',
                value: '${s.triggerWait}',
                onSubmitted: (v) => appState.run(
                  'trigger_wait = $v',
                  () => Parasite.setKey('trigger_wait', v),
                ),
              ),
              _Choice(
                label: '层内 overlay 文字',
                value: s.configuredOverlay,
                options: const {'unset': '默认（显示）', '1': '强制显示', '0': '隐藏'},
                onChanged: (v) => appState.run(
                  'overlay = $v',
                  () => Parasite.overlay(v == 'unset' ? 'unset' : v),
                ),
              ),
            ],
          ),
          if ((s.snapshot['capabilities'] as Map?)?['compatibility'] == true)
            CompatibilitySettings(
              state:
                  (s.snapshot['compatibility'] as Map?)
                      ?.cast<String, dynamic>() ??
                  {},
              disabled: appState.busy,
              armed: s.armed,
              pending: appState.compatPending(s.activeTarget),
              onChanged: (key, value) {
                // The module refuses writes while armed, so reaching here means
                // the edit stays pending until the next arm applies the file.
                appState.markCompatEdited(s.activeTarget);
                appState.run(
                  '保存兼容设置',
                  () => Bridge.moduleArgs([
                    'compat-set',
                    s.activeTarget,
                    key,
                    value,
                  ]),
                );
              },
            ),
          _Section(
            title: '层文件',
            children: [
              ListTile(
                dense: true,
                title: const Text('属性触发支持'),
                trailing: Text(s.layerPropTrigger ? '是' : '否（使用 socket）'),
              ),
              const _SoImportTile(),
            ],
          ),
          _Section(
            title: '武装系统门控',
            children: [
              _Choice(
                label: 'ro.force.debuggable',
                value: '${s.forceDebuggable}',
                options: const {'1': '武装时设为 1', '0': '不动这个属性'},
                onChanged: (v) => appState.run(
                  'force_debuggable = $v',
                  () => Parasite.setKey('force_debuggable', v),
                ),
              ),
              _Choice(
                label: 'gpu_debug_* settings',
                value: '${s.settingsGate}',
                options: const {'1': '武装时写入', '0': '不写'},
                onChanged: (v) => appState.run(
                  'settings_gate = $v',
                  () => Parasite.setKey('settings_gate', v),
                ),
              ),
            ],
          ),
          _Section(
            title: '代理与通知',
            children: [
              if (s.api >= 3)
                _Choice(
                  label: '开机启动 root 代理',
                  value: s.agentEnabled ? '1' : '0',
                  options: const {'1': '开启', '0': '关闭'},
                  onChanged: (v) => appState.run(
                    '开机代理 = $v',
                    () => Parasite.setKey('agent', v),
                  ),
                ),
              TextButton.icon(
                onPressed: Bridge.notificationSettings,
                icon: const Icon(Icons.notifications),
                label: const Text('系统通知设置'),
              ),
            ],
          ),
        ],
        const SizedBox(height: 60),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _Section({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// Show all choices before changing a setting, with the current value marked.
class _Choice extends StatelessWidget {
  final String label;
  final String value;
  final Map<String, String> options;
  final ValueChanged<String> onChanged;
  const _Choice({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: '选择 $label',
      enabled: !appState.busy,
      initialValue: options.containsKey(value) ? value : null,
      position: PopupMenuPosition.under,
      onSelected: (selected) {
        if (!appState.busy && selected != value) onChanged(selected);
      },
      itemBuilder: (_) => [
        for (final option in options.entries)
          CheckedPopupMenuItem<String>(
            value: option.key,
            checked: option.key == value,
            child: Text(option.value),
          ),
      ],
      child: ListTile(
        enabled: !appState.busy,
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        subtitle: Text(options[value] ?? '当前：$value'),
        trailing: const Icon(Icons.expand_more),
      ),
    );
  }
}

class _NumberField extends StatelessWidget {
  final String label;
  final String value;
  final ValueChanged<String> onSubmitted;
  const _NumberField({
    required this.label,
    required this.value,
    required this.onSubmitted,
  });

  @override
  Widget build(BuildContext context) {
    final ctl = TextEditingController(text: value);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: TextField(
        controller: ctl,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          border: const OutlineInputBorder(),
          suffixIcon: IconButton(
            icon: const Icon(Icons.check),
            onPressed: () {
              FocusScope.of(context).unfocus();
              onSubmitted(ctl.text.trim());
            },
          ),
        ),
        onSubmitted: onSubmitted,
      ),
    );
  }
}

/// Import a layer .so from the phone into the module, so a new build can be deployed without a PC.
class _SoImportTile extends StatefulWidget {
  const _SoImportTile();

  @override
  State<_SoImportTile> createState() => _SoImportTileState();
}

class _SoImportTileState extends State<_SoImportTile> {
  List<String> _found = const [];
  bool _scanning = false;

  static const _dirs = [
    '/sdcard/Download',
    '/sdcard/Documents',
    '/sdcard/Android/media/com.rdcparasite.console/files',
    '/storage/emulated/0/Download',
  ];

  Future<void> _scan() async {
    setState(() => _scanning = true);
    final r = await Bridge.shell(
      "for d in ${_dirs.join(' ')}; do [ -d \$d ] && ls -1 \"\$d\"/*.so 2>/dev/null; done",
    );
    setState(() {
      _scanning = false;
      _found = r.stdout
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
    });
  }

  Future<void> _import(String path) async {
    await appState.run(
      '导入层 $path',
      () => Bridge.moduleArgs(['import-layer', path], timeoutMs: 120000),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('导入新的层 .so'),
          subtitle: const Text(
            '从 Download/Documents 里选一个 arm64 的 libVkLayer_*.so，'
            '校验层入口后备份并替换（先解除武装，之后重新武装生效）',
          ),
          trailing: IconButton(
            icon: _scanning
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.search),
            onPressed: _scanning || (appState.state?.api ?? 0) < 3
                ? null
                : _scan,
          ),
        ),
        for (final f in _found)
          ListTile(
            dense: true,
            leading: const Icon(Icons.memory),
            title: Text(f.split('/').last),
            subtitle: Text(f, style: const TextStyle(fontSize: 11)),
            trailing: TextButton(
              onPressed:
                  appState.busy ||
                      (appState.state?.armed ?? false) ||
                      (appState.state?.api ?? 0) < 3
                  ? null
                  : () => _import(f),
              child: const Text('导入'),
            ),
          ),
        if (_found.isEmpty && !_scanning)
          Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
              (appState.state?.api ?? 0) < 3
                  ? '安全导入和诊断导出需要升级至模块 API 3'
                  : '（点右边的搜索图标扫描 .so 文件）',
              style: const TextStyle(fontSize: 12),
            ),
          ),
      ],
    );
  }
}

class FootprintCard extends StatelessWidget {
  const FootprintCard({super.key});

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
                const Icon(Icons.visibility_outlined, size: 18),
                const SizedBox(width: 6),
                Text('足迹提示', style: Theme.of(context).textTheme.titleSmall),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              '· 武装：向目标应用的 lib/arm64 写入层 .so；设 ro.force.debuggable=1 与 gpu_debug_* settings\n'
              '· 解除：删掉层、还原属性与 settings，但武装期间的痕迹无法追溯抹除\n'
              '· 截帧：产物归集到 Parasite 自己的 Android/media/<包名>/files/RenderDoc，约 0.6 GB/帧\n'
              '· 悬浮窗：系统悬浮窗与层内 overlay 不是一回事，前者对游戏/反作弊是另一类可见窗口\n'
              '· 导出到 Download/RDCParasite 并支持系统分享；原始 RDC 保留\n'
              '· 本应用不需要存储权限：通过系统下载目录发布文件',
              style: TextStyle(fontSize: 12.5, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }
}
