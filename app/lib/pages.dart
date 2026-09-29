import 'dart:async';

import 'package:flutter/material.dart';

import 'parasite.dart';
import 'main.dart';

// ---------------------------------------------------------------- captures

class CapturesPage extends StatelessWidget {
  const CapturesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final caps = appState.state?.captures ?? const <CaptureFile>[];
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
                                content: const Text('目标应用目录下的所有 .rdc 会被删除，不可恢复。'),
                                actions: [
                                  TextButton(
                                      onPressed: () => Navigator.pop(c, false),
                                      child: const Text('取消')),
                                  FilledButton(
                                      onPressed: () => Navigator.pop(c, true),
                                      child: const Text('删除')),
                                ],
                              ),
                            );
                            if (ok == true) {
                              await appState.run('删除全部产物', Parasite.deleteAll);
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
          for (final c in caps)
            Card(
              child: ListTile(
                leading: const Icon(Icons.movie_outlined),
                title: Text(c.name, style: const TextStyle(fontSize: 13.5)),
                subtitle: Text('${c.sizeText} · ${c.timeText}'),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: appState.busy
                      ? null
                      : () => appState.run('删除 ${c.name}',
                          () => Parasite.deleteCapture(c.name)),
                ),
              ),
            ),
          const SizedBox(height: 60),
        ],
      ),
    );
  }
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
    _sub = Bridge.logChannel.receiveBroadcastStream().listen((event) {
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
    }, onError: (e) {
      _lines.add('log stream error: $e');
      setState(() => _running = false);
    });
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
              Text('${_lines.length} 行',
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant)),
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
                    child: Text('点「开始」读取层日志（logcat 的 renderdoc 标签，需要 root）'))
                : ListView.builder(
                    controller: _scroll,
                    itemCount: _lines.length,
                    itemBuilder: (context, i) => Text(
                      _lines[i],
                      style: const TextStyle(
                          fontFamily: 'monospace', fontSize: 11),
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
          _Section(title: '截帧触发', children: [
            _Choice(
              label: '触发方式',
              value: s.triggerMode,
              options: const {
                'auto': '自动（层支持就先用属性）',
                'prop': '属性（debug.rdoc.capturenow）',
                'socket': 'socket（模块里的 rdoc-trigger）',
              },
              onChanged: (v) =>
                  appState.run('触发方式 = $v', () => Parasite.setKey('trigger_mode', v)),
            ),
            _Choice(
              label: '层内 overlay 文字',
              value: s.propOverlay.isEmpty ? 'unset' : s.propOverlay,
              options: const {
                'unset': '默认（显示）',
                '1': '强制显示',
                '0': '隐藏',
              },
              onChanged: (v) => appState.run(
                'overlay = $v',
                () => Parasite.overlay(v == 'unset' ? 'unset' : v),
              ),
            ),
            _NumberField(
              label: '等待截帧写入上限（秒）',
              value: '${s.triggerWait}',
              onSubmitted: (v) =>
                  appState.run('trigger_wait = $v', () => Parasite.setKey('trigger_wait', v)),
            ),
          ]),
          _Section(title: '部署范围', children: [
            _Choice(
              label: 'ro.force.debuggable',
              value: '${s.forceDebuggable}',
              options: const {'1': '武装时设为 1', '0': '不动这个属性'},
              onChanged: (v) => appState.run(
                  'force_debuggable = $v', () => Parasite.setKey('force_debuggable', v)),
            ),
            _Choice(
              label: 'gpu_debug_* settings',
              value: '${s.settingsGate}',
              options: const {'1': '武装时写入', '0': '不写'},
              onChanged: (v) => appState.run(
                  'settings_gate = $v', () => Parasite.setKey('settings_gate', v)),
            ),
            _TextField(
              label: '启动 Activity（留空=自动解析）',
              value: '',
              hint: 'com.example/.MainActivity',
              onSubmitted: (v) =>
                  appState.run('launch_activity = $v', () => Parasite.setKey('launch_activity', v)),
            ),
          ]),
          _Section(title: '层构建', children: [
            ListTile(
              dense: true,
              title: Text(s.soFile),
              subtitle: Text('${(s.layerSize / 1048576).toStringAsFixed(1)} MB · '
                  '${s.layerSha.substring(0, s.layerSha.length > 16 ? 16 : s.layerSha.length)}…'),
            ),
            ListTile(
              dense: true,
              title: const Text('属性触发支持'),
              trailing: Text(s.layerPropTrigger ? '是' : '否'),
            ),
            const _SoImportTile(),
          ]),
          _Section(title: '模块', children: [
            ListTile(dense: true, title: const Text('版本'), trailing: Text(s.moduleVersion)),
            ListTile(dense: true, title: const Text('API'), trailing: Text('${s.api}')),
            ListTile(
                dense: true,
                title: const Text('目录'),
                subtitle: Text(s.moduleDir, style: const TextStyle(fontSize: 12))),
          ]),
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
    final target = '${ModulePaths.moduleDir}/tools/${appState.state?.soFile ?? 'libVkLayer_GLES_RenderDoc.so'}';
    await appState.run(
      '导入层 $path',
      () => Bridge.shell(
        // verify it looks like an arm64 shared object before replacing the module's copy
        "f='$path'; h=\$(head -c 20 \"\$f\" | od -An -tx1 | tr -d ' \\n'); "
        "case \"\$h\" in 7f454c46*) ;; *) echo '不是 ELF 文件，已拒绝'; exit 1;; esac; "
        "case \"\$h\" in *b700*) ;; *) echo '不是 64 位 ARM 库（e_machine 不是 AArch64），已拒绝'; exit 1;; esac; "
        "cp -f \"\$f\" '$target' && chmod 644 '$target' && sha256sum '$target'",
        timeoutMs: 120000,
      ),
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
          subtitle: const Text('从 Download/Documents 里选一个 arm64 的 libVkLayer_*.so，'
              '校验 ELF 后覆盖模块 tools/（之后重新武装生效）'),
          trailing: IconButton(
            icon: _scanning
                ? const SizedBox(
                    width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.search),
            onPressed: _scanning ? null : _scan,
          ),
        ),
        for (final f in _found)
          ListTile(
            dense: true,
            leading: const Icon(Icons.memory),
            title: Text(f.split('/').last),
            subtitle: Text(f, style: const TextStyle(fontSize: 11)),
            trailing: TextButton(
              onPressed: appState.busy ? null : () => _import(f),
              child: const Text('导入'),
            ),
          ),
        if (_found.isEmpty && !_scanning)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('（点右边的搜索图标扫描 .so 文件）',
                style: TextStyle(fontSize: 12)),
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
                    onPressed: appState.busy
                        ? null
                        : () => appState.run(
                              '导出诊断包',
                              () => Bridge.shell(
                                "D=/sdcard/Download/rdoc_diag_\$(date +%m%d_%H%M%S).txt; "
                                "{ echo '== status =='; sh ${Parasite.script} status; echo; "
                                "echo '== config =='; cat ${ModulePaths.dataDir}/config.sh; echo; "
                                "echo '== module.prop =='; cat ${ModulePaths.moduleDir}/module.prop; echo; "
                                "echo '== logcat renderdoc =='; logcat -d -s renderdoc:V | tail -300; "
                                "} > \$D 2>&1; echo \"\$D\"; wc -c < \$D",
                                timeoutMs: 60000,
                              ),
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
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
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
              '· 本应用不需要存储权限：所有文件操作都由 root 完成',
              style: TextStyle(fontSize: 12.5, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }
}
