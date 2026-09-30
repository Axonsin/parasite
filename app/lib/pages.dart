import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'parasite.dart';
import 'main.dart';

// ---------------------------------------------------------------- captures

class CapturesPage extends StatelessWidget {
  const CapturesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = appState.state;
    final caps = state?.activeCaptures ?? const <CaptureFile>[];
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
                                  '目标应用目录下的所有 .rdc 会被删除，不可恢复。',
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
                              await appState.run(
                                '删除当前目标全部产物',
                                () => (state?.api ?? 0) >= 3
                                    ? Parasite.deleteTarget(
                                        state!.first!.package,
                                      )
                                    : Parasite.deleteAll(),
                              );
                            }
                          },
                    icon: const Icon(Icons.delete_sweep),
                    label: const Text('全部删除'),
                  ),
                ],
              ),
            ),
          ),
          if (caps.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('还没有截帧产物')),
            ),
          if ((state?.api ?? 0) < 3)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('缩略图、导出和多目标管理需要模块 API 3'),
            ),
          if ((state?.api ?? 0) >= 3) const ExportCard(),
          for (final c in caps)
            CaptureTile(
              key: ValueKey(c.identity),
              capture: c,
              modern: (state?.api ?? 0) >= 3,
            ),
          const SizedBox(height: 60),
        ],
      ),
    );
  }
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
                    : Image.file(
                        File(snapshot.data!),
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) =>
                            const Icon(Icons.movie_outlined),
                      ),
              ),
            ),
            title: Text(c.name, style: const TextStyle(fontSize: 13.5)),
            subtitle: Text('${c.sizeText} · ${c.timeText}'),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (widget.modern)
                TextButton.icon(
                  icon: const Icon(Icons.download),
                  label: const Text('导出到 Download'),
                  onPressed: appState.busy
                      ? null
                      : () async {
                          await appState.run('导出 ${c.name}', () async {
                            final id = await Bridge.startExport(c);
                            return ExecResult(
                              code: 0,
                              stdout: id == null ? '已取消保存' : '导出任务已启动',
                              stderr: '',
                            );
                          }, refreshAfter: false);
                        },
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
    );
  }
}

class ExportCard extends StatefulWidget {
  const ExportCard({super.key});
  @override
  State<ExportCard> createState() => _ExportCardState();
}

class _ExportCardState extends State<ExportCard> {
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
  Widget build(BuildContext context) => Column(
    children: [
      if (_notifications.isNotEmpty &&
          (_notifications['enabled'] != true ||
              _notifications['exportChannelEnabled'] != true))
        TextButton.icon(
          onPressed: Bridge.notificationSettings,
          icon: const Icon(Icons.notifications_off_outlined),
          label: const Text('导出通知未开启 · 去设置（任务仍可运行）'),
        ),
      for (final j in _jobs.take(5))
        Card(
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
                  TextButton(
                    onPressed: () => Bridge.cancelExport(j['id'] as String),
                    child: const Text('取消导出'),
                  ),
                ],
                if (j['state'] == 'done')
                  TextButton.icon(
                    onPressed: () => Bridge.shareCapture(j['uri'] as String),
                    icon: const Icon(Icons.share),
                    label: const Text('分享 RDC'),
                  ),
                if (j['state'] == 'error' || j['state'] == 'cancelled')
                  TextButton.icon(
                    onPressed: () => appState.run('重试导出', () async {
                      await Bridge.startExport(CaptureFile.fromMap(j));
                      return const ExecResult(
                        code: 0,
                        stdout: '导出任务已启动',
                        stderr: '',
                      );
                    }, refreshAfter: false),
                    icon: const Icon(Icons.refresh),
                    label: const Text('重试导出'),
                  ),
              ],
            ),
          ),
        ),
    ],
  );
}

// ---------------------------------------------------------------- live log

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
  void dispose() {
    _sub?.cancel();
    Bridge.stopLog();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (_running) return;
    _lines.clear();
    setState(() => _running = true);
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
                ? const Center(
                    child: Text('点「开始」读取层日志（logcat 的 renderdoc 标签，需要 root）'),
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
            title: '截帧触发',
            children: [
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
              _Choice(
                label: '层内 overlay 文字',
                value: s.configuredOverlay,
                options: const {'unset': '默认（显示）', '1': '强制显示', '0': '隐藏'},
                onChanged: (v) => appState.run(
                  'overlay = $v',
                  () => Parasite.overlay(v == 'unset' ? 'unset' : v),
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
            ],
          ),
          _Section(
            title: '部署范围',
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
              _TextField(
                label: '启动 Activity（留空=自动解析）',
                value: s.launchActivity,
                hint: 'com.example/.MainActivity',
                onSubmitted: (v) => appState.run(
                  'launch_activity = $v',
                  () => Parasite.setKey('launch_activity', v),
                ),
              ),
            ],
          ),
          _Section(
            title: '层构建',
            children: [
              ListTile(
                dense: true,
                title: Text(s.soFile),
                subtitle: Text(
                  '${(s.layerSize / 1048576).toStringAsFixed(1)} MB · '
                  '${s.layerSha.substring(0, s.layerSha.length > 16 ? 16 : s.layerSha.length)}…',
                ),
              ),
              ListTile(
                dense: true,
                title: const Text('属性触发支持'),
                trailing: Text(s.layerPropTrigger ? '是' : '否'),
              ),
              const _SoImportTile(),
            ],
          ),
          _Section(
            title: '模块',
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
              ListTile(
                dense: true,
                title: const Text('版本'),
                trailing: Text(s.moduleVersion),
              ),
              ListTile(
                dense: true,
                title: const Text('API'),
                trailing: Text('${s.api}'),
              ),
              ListTile(
                dense: true,
                title: const Text('目录'),
                subtitle: Text(
                  s.moduleDir,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
          const _DiagnosticsCard(),
          const _FootprintCard(),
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

/// A row that cycles through a small set of options (keeps the UI simple, no dialogs).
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
    final keys = options.keys.toList();
    final idx = keys.indexOf(value);
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      subtitle: Text(options[value] ?? '当前：$value'),
      trailing: IconButton(
        tooltip: '切换',
        icon: const Icon(Icons.swap_horiz),
        onPressed: appState.busy
            ? null
            : () {
                final next = keys[(idx + 1) % keys.length];
                onChanged(next);
              },
      ),
    );
  }
}

class _TextField extends StatelessWidget {
  final String label;
  final String value;
  final String hint;
  final ValueChanged<String> onSubmitted;
  const _TextField({
    required this.label,
    required this.value,
    required this.hint,
    required this.onSubmitted,
  });

  @override
  Widget build(BuildContext context) {
    final ctl = TextEditingController(text: value);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: TextField(
        controller: ctl,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          isDense: true,
          border: const OutlineInputBorder(),
          suffixIcon: IconButton(
            icon: const Icon(Icons.check),
            onPressed: () => onSubmitted(ctl.text.trim()),
          ),
        ),
        onSubmitted: onSubmitted,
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
            onPressed: () => onSubmitted(ctl.text.trim()),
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

class _DiagnosticsCard extends StatelessWidget {
  const _DiagnosticsCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('诊断', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: appState.busy || (appState.state?.api ?? 0) < 3
                        ? null
                        : () => appState.run(
                            '导出诊断包',
                            () => Bridge.moduleArgs([
                              'diagnostics',
                            ], timeoutMs: 60000),
                          ),
                    icon: const Icon(Icons.description_outlined),
                    label: const Text('导出诊断包'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '写到 /sdcard/Download/rdoc_diag_*.txt（状态 + 配置 + 层日志尾部），'
              '不用给这个 App 存储权限，走 root 写。',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FootprintCard extends StatelessWidget {
  const _FootprintCard();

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
              '· 截帧：产物写在目标应用自己的 Android/media/<包名>/files/RenderDoc，约 0.6 GB/帧\n'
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
