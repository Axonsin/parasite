import 'compatibility_settings.dart';
import 'settings_widgets.dart';
import 'capture_preview.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'parasite.dart';
import 'main.dart';
import 'about_page.dart';
import 'theme_controller.dart';
import 'wallpaper_settings.dart';
import 'wallpaper_scaffold.dart';

// ---------------------------------------------------------------- captures

class CapturesPage extends StatefulWidget {
  final bool active;
  const CapturesPage({super.key, this.active = true});
  @override
  State<CapturesPage> createState() => CapturesPageState();
}

class CapturesPageState extends State<CapturesPage>
    with WidgetsBindingObserver {
  final _scroll = ScrollController();
  final _captureKeys = <String, GlobalKey>{};
  String? _highlighted;
  Timer? _highlightTimer;
  int _revealRevision = 0;

  Future<void> reveal(String identity) async {
    final revision = ++_revealRevision;
    _highlightTimer?.cancel();
    setState(() => _highlighted = identity);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !_scroll.hasClients) return;
    if (_captureKeys[identity]?.currentContext == null) _scroll.jumpTo(0);
    for (var i = 0; i < 200 && mounted && revision == _revealRevision; i++) {
      await WidgetsBinding.instance.endOfFrame;
      final target = _captureKeys[identity]?.currentContext;
      if (target != null && target.mounted) {
        await Scrollable.ensureVisible(target, alignment: 0.2, duration: const Duration(milliseconds: 200));
        break;
      }
      if (!_scroll.hasClients || _scroll.position.pixels >= _scroll.position.maxScrollExtent) break;
      _scroll.jumpTo((_scroll.position.pixels + _scroll.position.viewportDimension * 0.8).clamp(0, _scroll.position.maxScrollExtent));
    }
    if (mounted && revision == _revealRevision) {
      _highlightTimer = Timer(const Duration(seconds: 3), () { if (mounted) setState(() => _highlighted = null); });
    }
  }
  Future<void>? _syncTask;
  String? _syncSummary;
  void _showSync(String message) {
    if (mounted) {
      setState(() {
        _syncSummary = message;
      });
    }
  }

  Future<void> _startSync(bool realtime) async {
    _showSync('正在准备后台同步…');
    final result = await Parasite.syncCaptures(realtime: realtime);
    if (!result.ok) {
      _showSync('后台同步未提交，已保留产物列表');
      appState.setOutput(result.text);
      return;
    }
    if (realtime) {
      final accepted = jsonDecode(result.stdout) as Map;
      final id = accepted['request_id'];
      _showSync('后台同步已排队，产物列表仍可使用');
      var complete = false;
      for (var i = 0; i < 600 && mounted; i++) {
        await Future<void>.delayed(const Duration(seconds: 1));
        if (!_foreground || !widget.active) continue;
        final status = await Parasite.syncStatus(id.toString());
        if (!status.ok) {
          _showSync('暂时读不到同步进度，已保留产物列表');
          continue;
        }
        final value = jsonDecode(status.stdout) as Map;
        if (value['request_id'] != id) continue;
        final progress = value['progress'] as Map?;
        final processed = progress?['processed'];
        _showSync(
          value['state'] == 'queued'
              ? '后台同步已排队，产物列表仍可使用'
              : '正在后台同步${processed is num ? ' · 已处理 $processed 项' : ''}',
        );
        if (value['state'] == 'done' || value['state'] == 'error') {
          final failed = value['state'] == 'error';
          _showSync(failed ? '后台同步失败，已保留产物列表，可重新刷新' : '后台同步完成');
          if (failed) appState.setOutput('后台同步失败，可重新刷新');
          complete = true;
          break;
        }
      }
      if (!complete) {
        _showSync('后台同步仍在进行，可刷新查询，已保留产物列表');
        appState.setOutput('后台同步仍在进行，已保留产物列表');
      }
    } else {
      _showSync('后台同步完成');
    }
    await appState.refresh();
  }

  bool _foreground = true;
  bool _polling = false;
  Timer? _timer;
  List<Map<String, dynamic>> _jobs = [];
  Map<String, dynamic> _notifications = {};
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _updatePolling();
  }

  @override
  void didUpdateWidget(CapturesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updatePolling();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _updatePolling();
  }

  void _updatePolling() {
    _timer?.cancel();
    _timer = null;
    if (!widget.active || !_foreground) return;
    _poll();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _poll());
  }

  Future<void> _poll() async {
    if (_polling || !widget.active || !_foreground || !mounted) return;
    _polling = true;
    try {
      final jobs = await Bridge.exports();
      final notifications = await Bridge.notificationState();
      if (mounted && widget.active && _foreground) {
        setState(() {
          _jobs = jobs;
          _notifications = notifications;
        });
      }
    } catch (_) {
    } finally {
      _polling = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _highlightTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = appState.state;
    final caps = state?.captures ?? const <CaptureFile>[];
    final modern = (state?.api ?? 0) == 4;
    final total = caps.fold<int>(0, (a, b) => a + b.size);
    return RefreshIndicator(
      onRefresh: () async {
        await appState.refresh();
        final realtime =
            (appState.state?.snapshot['capabilities']
                as Map?)?['realtime_control'] ==
            true;
        _syncTask ??= _startSync(realtime)
            .catchError((Object error) {
              _showSync('暂时读不到同步结果，已保留产物列表，可刷新查询');
              appState.setOutput('后台同步失败：$error');
            })
            .whenComplete(() {
              _syncTask = null;
            });
      },
      child: ListView(
        controller: _scroll,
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
                    onPressed: appState.busy || caps.isEmpty || !modern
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
          if (_syncSummary != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              child: Text(
                _syncSummary!,
                style: Theme.of(context).textTheme.bodySmall,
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
              child: Text('请同步升级 App 与模块至 API 4 后操作产物'),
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
            captureWrapper: (file, tile) => Container(
              key: _captureKeys.putIfAbsent(file.identity, GlobalKey.new),
              decoration: _highlighted == file.identity
                  ? BoxDecoration(border: Border.all(color: Theme.of(context).colorScheme.primary, width: 2), borderRadius: BorderRadius.circular(16))
                  : null,
              child: tile,
            ),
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
  Widget Function(CaptureFile, Widget)? captureWrapper,
}) {
  final entries = <(int, int, Widget)>[
    for (final c in captures)
      (
        c.mtime,
        1,
        captureWrapper?.call(c, CaptureTile(key: ValueKey(c.identity), capture: c, modern: modern)) ?? CaptureTile(key: ValueKey(c.identity), capture: c, modern: modern),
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
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(c.sizeText),
                  if (c.package.isEmpty) const Text('来源未知'),
                ],
              ),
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
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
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
                      onPressed: appState.busy || !widget.modern
                          ? null
                          : () => appState.run(
                              '删除 ${c.name}',
                              () => Parasite.deleteFile(c),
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
        try {
          await Bridge.openFolder(widget.capture.path);
        } on PlatformException catch (e) {
          final path = (e.details as Map?)?['directory'] as String?;
          if (mounted && path != null) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(e.message ?? '无法打开目录'),
                action: SnackBarAction(
                  label: '复制目录路径',
                  onPressed: () => Clipboard.setData(ClipboardData(text: path)),
                ),
              ),
            );
          }
          rethrow;
        }
        return const ExecResult(code: 0, stdout: '已打开文件管理器', stderr: '');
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
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                '来源：${c.package.isEmpty ? '来源未知' : c.package} · ${c.origin}\n${c.storageName.isEmpty ? c.name : c.storageName}',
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
            if (['queued', 'copying', 'publishing'].contains(j['state'])) ...[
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
                            final id = j['capture_id'] as String? ?? '';
                            if (id.isEmpty)
                              throw StateError('历史记录无法唯一匹配，请在产物列表重新选择文件');
                            final file = appState.state?.captures
                                .where((c) => c.captureId == id)
                                .firstOrNull;
                            if (file == null)
                              throw StateError('原文件已替换或删除，请重新选择文件');
                            await Bridge.startExport(file);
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
                                '删除导出记录 ${j['name']}',
                                () async {
                                  await Bridge.deleteExport(j['id'] as String);
                                  return const ExecResult(
                                    code: 0,
                                    stdout: '已删除记录（导出文件保留）',
                                    stderr: '',
                                  );
                                },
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
      style: TextStyle(
        fontSize: 12,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class LogPanel extends StatefulWidget {
  const LogPanel({super.key});

  @override
  State<LogPanel> createState() => _LogPanelState();
}

class _LogPanelState extends State<LogPanel>
    with AutomaticKeepAliveClientMixin {
  bool _opened = false;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Card(
      child: ExpansionTile(
        leading: const Icon(Icons.terminal),
        title: const Text('日志与输出'),
        maintainState: true,
        onExpansionChanged: (expanded) {
          if (expanded && !_opened) setState(() => _opened = true);
        },
        children: [
          if (_opened) ...[
            const _CommandOutput(),
            const Divider(indent: 16, endIndent: 16),
            const SizedBox(height: 420, child: LogPage()),
          ],
        ],
      ),
    );
  }
}

class _CommandOutput extends StatelessWidget {
  const _CommandOutput();

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: appState,
    builder: (context, _) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('最近操作结果', style: Theme.of(context).textTheme.titleSmall),
              TextButton(
                onPressed: appState.output.isEmpty
                    ? null
                    : () => appState.setOutput(''),
                child: const Text('清空输出'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            appState.output.isEmpty ? '暂无操作结果' : appState.output,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
        ],
      ),
    ),
  );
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
    // The panel creates this view on first expansion and retains it when folded.
    _running = true;
    _begin();
  }

  @override
  void dispose() {
    _sub?.cancel();
    unawaited(Bridge.stopLog().catchError((Object _) {}));
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _begin() async {
    if (!mounted) return;
    _lines.clear();
    // Keep one event subscription through stop/start; only the native reader toggles.
    _sub ??= Bridge.logChannel.receiveBroadcastStream().listen(
      (event) {
        if (!mounted || !_running) return;
        final line = '$event';
        if (line == '__LOG_ENDED__') {
          setState(() => _running = false);
          return;
        }
        _lines.add(line);
        if (_lines.length > 2000) _lines.removeAt(0);
        setState(() {});
        _scrollToEnd();
      },
      onError: (e) {
        if (!mounted) return;
        _lines.add('log stream error: $e');
        setState(() => _running = false);
      },
    );
    try {
      await Bridge.startLog(lines: 300);
    } catch (e) {
      if (!mounted) return;
      _lines.add('log stream error: $e');
      setState(() => _running = false);
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _autoscroll && _scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _start() async {
    if (_running) return;
    setState(() => _running = true);
    await _begin();
  }

  Future<void> _stop() async {
    try {
      await Bridge.stopLog();
    } catch (e) {
      if (mounted) _lines.add('log stream error: $e');
    }
    if (mounted) setState(() => _running = false);
  }

  /// The module writes its daily logs into this app's media tree, so the folder
  /// opens directly in a file manager — no root, no export step.
  Future<void> _openLogFolder() async {
    try {
      await Bridge.openLogFolder();
    } on PlatformException catch (e) {
      final path = (e.details as Map?)?['directory'] as String?;
      if (mounted && path != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.message ?? '无法打开目录'),
            action: SnackBarAction(
              label: '复制目录路径',
              onPressed: () => Clipboard.setData(ClipboardData(text: path)),
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('层日志', style: Theme.of(context).textTheme.titleSmall),
              FilledButton.icon(
                onPressed: _running ? _stop : _start,
                icon: Icon(_running ? Icons.stop : Icons.play_arrow),
                label: Text(_running ? '停止' : '开始'),
              ),
              TextButton(
                onPressed: () => setState(_lines.clear),
                child: const Text('清空日志'),
              ),
              TextButton.icon(
                onPressed: _openLogFolder,
                icon: const Icon(Icons.folder_open, size: 18),
                label: const Text('日志文件夹'),
              ),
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
          onChanged: (v) {
            setState(() => _autoscroll = v);
            if (v) _scrollToEnd();
          },
          title: const Text('自动滚动到末尾'),
        ),
        Expanded(
          child: Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: wallpaperCardColor(context, Theme.of(context).colorScheme.surfaceContainerHighest),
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

  Widget _captureNotificationRow() => SettingsRow(
    title: '截帧完成通知',
    subtitle: appState.notifications['enabled'] == false || appState.notifications['captureChannelEnabled'] == false
        ? '未开启 · 点击前往系统通知设置'
        : '每个 RDC 一条通知，包含文件名与缩略图',
    onTap: Bridge.notificationSettings,
  );

  @override
  Widget build(BuildContext context) {
    final s = appState.state;
    return ListView(
      key: const PageStorageKey<String>('settings'),
      padding: const EdgeInsets.all(12),
      children: [
        AnimatedBuilder(
          animation: themeController,
          builder: (context, _) => SettingsSection(
            title: '外观',
            children: [
              SettingsChoice(
                label: '主题模式',
                value: themeController.mode.name,
                options: const {
                  'light': '浅色',
                  'dark': '深色',
                  'system': '跟随系统',
                },
                enabled: !themeController.saving,
                onChanged: (value) async {
                  final saved = await themeController.select(
                    ThemeMode.values.firstWhere((mode) => mode.name == value),
                  );
                  if (!saved && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('主题保存失败，请重试')),
                    );
                  }
                },
              ),
              const WallpaperSettingsControls(),
            ],
          ),
        ),
        if (s == null)
          SettingsSection(title: '后台与通知', children: [_captureNotificationRow()]),
        if (s == null)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('读不到模块状态：先在「控制」页确认 root 与模块是否正常')),
          ),
        if (s != null) ...[
          SettingsSection(
            title: '截帧捕获',
            children: [
              SettingsRow(
                title: '连续捕获帧数',
                subtitle: '发起截帧请求后，连续截帧的帧数。默认 1 帧',
                enabled: !appState.busy,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: '减少连续捕获帧数',
                      onPressed: appState.busy || appState.captureFrames <= 1
                          ? null
                          : () => appState.setCaptureFrames(
                              appState.captureFrames - 1,
                            ),
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                    Text('${appState.captureFrames} 帧'),
                    IconButton(
                      tooltip: '增加连续捕获帧数',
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
              SettingsChoice(
                label: '触发方式',
                disabledValues: s.layerFeature('prop_trigger')
                    ? const {}
                    : const {'prop'},
                value: s.triggerMode,
                enabled: !appState.busy,
                options: const {
                  'auto': '自动（不支持属性时使用 socket）',
                  'prop': '属性（debug.rdoc.capturenow）',
                  'socket': 'socket（模块里的 rdoc-trigger）',
                },
                onChanged: (v) => appState.run(
                  '触发方式 = $v',
                  () => Parasite.setKey('trigger_mode', v),
                ),
              ),
              SettingsRow(
                title: '实际触发方式',
                subtitle:
                    '${s.effectiveTriggerMode}${s.layerFeature('prop_trigger') ? '' : ' · 属性截帧不可用，需要 bundled 扩展'}',
                enabled: s.layerFeature('prop_trigger'),
              ),
              SettingsNumber(
                key: const ValueKey('trigger_wait'),
                label: '写入等待时间上限',
                value: '${s.triggerWait}',
                enabled: !appState.busy,
                onSubmitted: (v) => appState.run(
                  'trigger_wait = $v',
                  () => Parasite.setKey('trigger_wait', v),
                ),
              ),
              SettingsChoice(
                label: '层内文字显示',
                value: s.configuredOverlay,
                enabled: !appState.busy && s.layerFeature('overlay_control'),
                options: const {'unset': '默认（显示）', '1': '强制显示', '0': '隐藏'},
                onChanged: (v) =>
                    appState.run('overlay = $v', () => Parasite.overlay(v)),
              ),
            ],
          ),
          if (!s.layerFeature('overlay_control'))
            const SettingsRow(
              title: '层内文字开关不可用',
              subtitle: '当前捕获层需要 bundled 扩展，原设置已保留',
              enabled: false,
            ),
          if ((s.snapshot['capabilities'] as Map?)?['compatibility'] == true)
            CompatibilitySettings(
              state:
                  (s.snapshot['compatibility'] as Map?)
                      ?.cast<String, dynamic>() ??
                  {},
              disabled: appState.busy,
              armed: s.armed,
              shortHookSupported: s.layerFeature('short_hook'),
              pending: appState.compatPending(s.activeTarget),
              onChanged: (key, value) {
                appState.run('保存兼容设置', () async {
                  final result = await Bridge.moduleArgs([
                    'compat-set',
                    s.activeTarget,
                    key,
                    value,
                  ]);
                  if (result.ok) appState.markCompatEdited(s.activeTarget);
                  return result;
                });
              },
            ),
          SettingsSection(
            title: '捕获层管理',
            children: [
              SettingsRow(
                title: '属性触发支持',
                subtitle: s.layerPropTrigger ? '支持' : '不支持（使用 socket）',
              ),
              const _LayerSourceTile(),
            ],
          ),
          SettingsSection(
            title: '附加行为',
            children: [
              SettingsToggle(
                key: const ValueKey('force_debuggable'),
                label: '设置调试属性',
                description: '附加时设 ro.force.debuggable=1；关闭后附加时不修改该属性',
                value: s.forceDebuggable == 1,
                onChanged: appState.busy
                    ? null
                    : (enabled) => appState.run(
                        'force_debuggable = ${enabled ? 1 : 0}',
                        () => Parasite.setKey(
                          'force_debuggable',
                          enabled ? '1' : '0',
                        ),
                      ),
              ),
              SettingsToggle(
                key: const ValueKey('settings_gate'),
                label: '写入 GPU 调试设置',
                description: '附加时写入 gpu_debug_* settings；关闭后附加时不写入',
                value: s.settingsGate == 1,
                onChanged: appState.busy
                    ? null
                    : (enabled) => appState.run(
                        'settings_gate = ${enabled ? 1 : 0}',
                        () => Parasite.setKey(
                          'settings_gate',
                          enabled ? '1' : '0',
                        ),
                      ),
              ),
            ],
          ),
          SettingsSection(
            title: '后台与通知',
            children: [
              _captureNotificationRow(),
              if (s.api >= 3)
                SettingsToggle(
                  key: const ValueKey('agent'),
                  label: '开机启动 root 代理',
                  description: '后续开机时自动启动；关闭不会停止当前正在运行的代理',
                  value: s.agentEnabled,
                  onChanged: appState.busy
                      ? null
                      : (enabled) => appState.run(
                          '开机代理 = ${enabled ? 1 : 0}',
                          () => Parasite.setKey('agent', enabled ? '1' : '0'),
                        ),
                ),
              SettingsRow(
                title: '系统通知设置',
                subtitle: '管理通知权限与通知渠道',
                leading: const Icon(Icons.notifications_outlined),
                trailing: const Icon(Icons.chevron_right),
                compactTrailing: true,
                onTap: Bridge.notificationSettings,
              ),
            ],
          ),
        ],
        SettingsSection(
          title: '应用信息',
          children: [
            SettingsRow(
              title: '关于',
              subtitle: '应用、模块信息与诊断',
              leading: const Icon(Icons.info_outline),
              trailing: const Icon(Icons.chevron_right),
              compactTrailing: true,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AboutScreen(controller: aboutState),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

class _LayerSourceTile extends StatefulWidget {
  const _LayerSourceTile();
  @override
  State<_LayerSourceTile> createState() => _LayerSourceTileState();
}

class _LayerSourceTileState extends State<_LayerSourceTile> {
  List<Map<String, dynamic>> _found = const [];
  bool _scanning = false;
  String _error = '';
  Future<void> _scan() async {
    if (_scanning) return;
    setState(() {
      _scanning = true;
      _error = '';
    });
    try {
      final result = await Bridge.moduleArgs([
        'layer',
        'scan',
      ], timeoutMs: 60000);
      if (!result.ok) throw StateError(result.text);
      final items = (jsonDecode(result.stdout) as Map)['candidates'] as List;
      if (mounted)
        setState(
          () => _found = items
              .map((e) => (e as Map).cast<String, dynamic>())
              .toList(),
        );
    } catch (e) {
      if (mounted) setState(() => _error = '扫描失败，可重试：$e');
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _select(String source, [String? package]) => appState.run(
    '切换捕获层来源',
    () => Bridge.moduleArgs([
      'layer',
      'select',
      source,
      ?package,
    ], timeoutMs: 60000),
  );
  @override
  Widget build(BuildContext context) {
    final s = appState.state!;
    final selected = s.layerSelection;
    final locked =
        appState.busy ||
        s.armed ||
        selected['locked'] == true ||
        !s.layerSources ||
        _scanning;
    final deployments = selected['deployments'] as List? ?? [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsChoice(
          label: '捕获层来源',
          value: selected['source'] as String? ?? 'bundled',
          enabled: !locked,
          options: const {
            'bundled': '内置 bundled · fork，随包分发',
            'extended': '外部 extended · RenderDocCmd',
          },
          onChanged: (value) => _select(value),
        ),
        if (!s.layerSources)
          const SettingsRow(
            title: '来源选择需要升级模块',
            subtitle: '请升级至支持捕获层来源的模块',
            enabled: false,
          ),
        if (s.armed || selected['locked'] == true)
          const SettingsRow(title: '来源已锁定', subtitle: '请先解除全部目标附加并断开连接'),
        if (selected['source'] == 'extended') ...[
          SettingsRow(
            title: '所选 RenderDocCmd',
            subtitle:
                '${selected['package'] ?? '未选择'}\n${selected['version'] ?? ''}',
          ),
          if (selected['available'] != true)
            SettingsRow(
              title: '未扫描到可使用的 SO',
              subtitle: '${selected['reason'] ?? '请重新扫描'}',
            ),
          SettingsRow(
            title: '重新扫描外部来源',
            subtitle: '每次注入前重新获取，不使用旧副本替代。协议 9 在连接时验证。',
            trailing: TextButton(
              onPressed: _scanning || appState.busy ? null : _scan,
              child: Text(_scanning ? '扫描中…' : '扫描 RenderDocCmd'),
            ),
          ),
          if (_error.isNotEmpty) Text(_error),
          for (final item in _found)
            SettingsRow(
              title: '${item['package']}',
              subtitle:
                  '${item['version']} · ${item['size']} 字节\n${item['input']}\n${item['sha256']}\n${item['valid'] == true ? '入口校验通过；协议待握手验证' : item['reason']}',
              trailing: TextButton(
                onPressed: locked || item['valid'] != true
                    ? null
                    : () => _select('extended', item['package'] as String),
                child: const Text('选择'),
              ),
            ),
        ],
        SettingsRow(
          title: '所选 SO',
          subtitle:
              '${selected['input'] ?? s.layerPath}\n${selected['sha256'] ?? s.layerSha}',
        ),
        for (final item in deployments)
          SettingsRow(
            title: '实际已投送 · ${(item as Map)['target']}',
            subtitle:
                '${item['source']} · ${item['package']}\n${item['version']}\n${item['sha256']}',
          ),
        if ((selected['migration_notice'] ?? '').toString().isNotEmpty)
          SettingsRow(
            title: '升级提示',
            subtitle: '${selected['migration_notice']}',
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
              '· 附加：向目标应用的 lib/arm64 写入层 .so；设 ro.force.debuggable=1 与 gpu_debug_* settings\n'
              '· 解除：删掉层、还原属性与 settings，但附加期间的痕迹无法追溯抹除\n'
              '· 截帧：产物归集到 Parasite 自己的 Android/media/<包名>/files/RenderDoc，约 0.6 GB/帧\n'
              '· 日志：模块按天写在 Android/media/<包名>/files/logs，层日志页「日志文件夹」可直接打开\n'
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
