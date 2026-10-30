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
import 'layout.dart';
import 'motion.dart';
import 'theme.dart';
import 'theme_controller.dart';
import 'wallpaper_settings.dart';
import 'wallpaper_scaffold.dart';

// ---------------------------------------------------------------- captures

/// A failed folder open offers the directory path for copy instead of a dead end.
void showDirectoryError(BuildContext context, PlatformException e) {
  final path = (e.details as Map?)?['directory'] as String?;
  if (path != null) {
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

class CapturesPage extends StatefulWidget {
  final bool active;
  final void Function(bool selecting, int count)? onSelectionChanged;
  const CapturesPage({super.key, this.active = true, this.onSelectionChanged});
  @override
  State<CapturesPage> createState() => CapturesPageState();
}

class CapturesPageState extends State<CapturesPage>
    with WidgetsBindingObserver {
  final _scroll = ScrollController();
  final _search = TextEditingController();

  /// Package → display label, so searching "崩坏" finds captures whose index
  /// entry only carries `com.miHoYo.hkrpg`.
  Map<String, String> get _appLabels => {
    for (final a in appState.apps) a.package: a.label,
  };

  // -------------------------------------------------------------- selection

  final Set<String> _selected = {};
  bool get selecting => _selected.isNotEmpty;
  void _notifySelection() =>
      widget.onSelectionChanged?.call(selecting, _selected.length);

  void enterSelection(CaptureFile c) {
    setState(() => _selected.add(c.identity));
    _notifySelection();
  }

  void toggleSelection(CaptureFile c) {
    setState(() => _selected.contains(c.identity)
        ? _selected.remove(c.identity)
        : _selected.add(c.identity));
    _notifySelection();
  }

  void exitSelection() {
    if (!selecting) return;
    setState(_selected.clear);
    _notifySelection();
  }

  /// The filtered list the page currently shows, shared by the search build and
  /// the AppBar's select-all so both always agree on what "all" means.
  List<CaptureFile> _visibleCaps() {
    final caps = appState.state?.captures ?? const <CaptureFile>[];
    final query = _search.text.trim().toLowerCase();
    if (query.isEmpty) return caps;
    return caps
        .where((c) => captureMatchesQuery(c, query, _appLabels))
        .toList();
  }

  void toggleSelectAllVisible() {
    final visible = _visibleCaps();
    if (visible.isEmpty) return;
    setState(() {
      // Compare identities, not the files themselves: Set<String>.contains
      // accepts any Object? and a tearoff here would report "never all
      // selected", making the second click unable to deselect.
      if (visible.every((c) => _selected.contains(c.identity))) {
        _selected.removeAll(visible.map((c) => c.identity));
      } else {
        _selected.addAll(visible.map((c) => c.identity));
      }
    });
    _notifySelection();
  }

  /// Resolved against the authoritative list, not the filtered view: deleting a
  /// capture hidden by the active filter must still work.
  List<CaptureFile> _selectedCaptures() {
    final caps = appState.state?.captures ?? const <CaptureFile>[];
    return [for (final c in caps) if (_selected.contains(c.identity)) c];
  }

  Future<void> exportSelected() async {
    final targets = _selectedCaptures();
    if (targets.isEmpty || appState.busy) return;
    await appState.run('导出 ${targets.length} 项产物', () async {
      final doneIds = <String>{};
      final problems = <String>[];
      var queued = 0;
      for (final c in targets) {
        try {
          final id = await Bridge.startExport(c);
          if (id == null) {
            // The save dialog was cancelled on this one: not queued, and it
            // stays selected so the choice is visible and retryable.
            problems.add('${c.name}（已取消保存）');
            continue;
          }
          doneIds.add(c.identity);
          queued++;
        } catch (e) {
          problems.add('${c.name}：$e');
          // A hard failure (e.g. storage full) would repeat for the rest of
          // the batch; stop and leave the unsubmitted captures selected.
          break;
        }
      }
      // Only successes leave the selection; retries never duplicate queued jobs.
      if (mounted && doneIds.isNotEmpty) {
        setState(() => _selected.removeAll(doneIds));
        _notifySelection();
      }
      final summary = [
        if (queued > 0) '已排队 $queued 个导出任务',
        ...problems,
      ];
      return ExecResult(
        code: problems.isEmpty ? 0 : 1,
        stdout: summary.isEmpty ? '没有提交任何导出任务' : summary.join('；'),
        stderr: '',
      );
    }, refreshAfter: false);
  }

  Future<void> shareSelected() async {
    final targets = _selectedCaptures();
    if (targets.isEmpty || appState.busy) return;
    await appState.run('分享 ${targets.length} 项产物', () async {
      // Clear at action start, before any await: a selection made while the
      // chooser is up belongs to the user's next intent and must survive.
      exitSelection();
      await Bridge.sharePaths([for (final c in targets) c.path]);
      return const ExecResult(code: 0, stdout: '已调起系统分享', stderr: '');
    }, refreshAfter: false);
  }

  Future<void> deleteSelected() async {
    final targets = _selectedCaptures();
    if (targets.isEmpty || appState.busy) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('删除 ${targets.length} 项产物？'),
        content: const Text('选中的 .rdc 文件会被删除，不可恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await appState.run('删除 ${targets.length} 项产物', () async {
      // Clear at action start, before any await: a selection made while the
      // deletes run belongs to the user's next intent and must survive. The
      // action only starts when the run is accepted, so a busy rejection
      // leaves the selection untouched for a retry.
      exitSelection();
      final failed = <String>[];
      for (final c in targets) {
        final r = await Parasite.deleteFile(c);
        if (!r.ok) failed.add(c.name);
      }
      return ExecResult(
        code: failed.isEmpty ? 0 : 1,
        stdout: failed.isEmpty
            ? '已删除 ${targets.length} 项'
            : '已删除 ${targets.length - failed.length} 项，失败：${failed.join('、')}',
        stderr: '',
      );
    });
  }

  // ------------------------------------------------------------ reveal/sync

  final _captureKeys = <String, GlobalKey>{};
  String? _highlighted;
  Timer? _highlightTimer;
  int _revealRevision = 0;

  Future<void> reveal(String identity) async {
    // Multi-select chrome and the highlight would fight over the same card, and
    // a filter that hides the target would leave its GlobalKey unbuilt with the
    // scan below spinning forever. Drop both before scrolling.
    exitSelection();
    final query = _search.text.trim().toLowerCase();
    if (query.isNotEmpty) {
      final caps = appState.state?.captures ?? const <CaptureFile>[];
      if (!caps
          .where((c) => captureMatchesQuery(c, query, _appLabels))
          .any((c) => c.identity == identity)) {
        setState(_search.clear);
      }
    }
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
  String? _syncRequestId;
  int _syncTicks = 0;
  void _showSync(String message) {
    if (mounted) {
      setState(() {
        _syncSummary = message;
      });
    }
  }

  Future<void> _startSync() async {
    _showSync('正在准备后台同步…');
    final result = await Parasite.syncCaptures();
    if (!result.ok) {
      _showSync('后台同步未提交，已保留产物列表');
      appState.setOutput(result.text);
      return;
    }
    final accepted = jsonDecode(result.stdout) as Map;
    _syncRequestId = '${accepted['request_id']}';
    _syncTicks = 0;
    _showSync('后台同步已排队，产物列表仍可使用');
    await _pollSync();
  }

  /// Progress polling rides the page's 1s lifecycle timer: no wakeups while the
  /// app is backgrounded or the artifacts tab is hidden.
  Future<void> _pollSync() async {
    final id = _syncRequestId;
    if (id == null || !mounted || !_foreground || !widget.active) return;
    if (++_syncTicks >= 600) {
      _syncRequestId = null;
      _showSync('后台同步仍在进行，可刷新查询，已保留产物列表');
      appState.setOutput('后台同步仍在进行，已保留产物列表');
      return;
    }
    final status = await Parasite.syncStatus(id);
    if (_syncRequestId != id || !mounted) return;
    if (!status.ok) {
      _showSync('暂时读不到同步进度，已保留产物列表');
      return;
    }
    final value = jsonDecode(status.stdout) as Map;
    if (value['request_id'].toString() != id) return;
    final processed = (value['progress'] as Map?)?['processed'];
    _showSync(
      value['state'] == 'queued'
          ? '后台同步已排队，产物列表仍可使用'
          : '正在后台同步${processed is num ? ' · 已处理 $processed 项' : ''}',
    );
    if (value['state'] == 'done' || value['state'] == 'error') {
      final failed = value['state'] == 'error';
      _showSync(failed ? '后台同步失败，已保留产物列表，可重新刷新' : '后台同步完成');
      if (failed) appState.setOutput('后台同步失败，可重新刷新');
      _syncRequestId = null;
      await appState.refresh();
    }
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
      await _pollSync();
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
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = appState.state;
    final caps = state?.captures ?? const <CaptureFile>[];
    final total = caps.fold<int>(0, (a, b) => a + b.size);
    final wide = isWideLayout(context);
    // Captures deleted elsewhere (another tab, the row's own delete, the
    // module) leave ghost identities behind: the bar would count files that
    // no longer exist and every batch action would no-op. Prune against the
    // authoritative list after this frame; search-hidden captures survive
    // because they are still in `caps`.
    final known = {for (final c in caps) c.identity};
    if (_selected.any((id) => !known.contains(id))) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _selected.retainAll(known);
          _notifySelection();
        });
      });
    }
    // The summary card stays on the unfiltered totals: it describes the
    // storage, not the current view.
    final query = _search.text.trim().toLowerCase();
    final visibleCaps = _visibleCaps();
    final visibleJobs = query.isEmpty
        ? _jobs
        : _jobs.where((j) => '${j['name']}'.toLowerCase().contains(query)).toList();

    final tiles = buildCaptureTimeline(
      visibleCaps,
      visibleJobs,
      selecting: selecting,
      selected: _selected,
      onToggle: toggleSelection,
      onLongPress: enterSelection,
      captureWrapper: (file, tile) => Container(
        key: _captureKeys.putIfAbsent(file.identity, GlobalKey.new),
        decoration: _highlighted == file.identity
            ? BoxDecoration(
                border: Border.all(
                  color: Theme.of(context).colorScheme.primary,
                  width: 2,
                ),
                borderRadius: Radii.cardBorder,
              )
            : null,
        child: tile,
      ),
    );

    // Back gesture leaves multi-select first; only a second back pops the app.
    // IndexedStack keeps this page mounted on other tabs, so the interception
    // must stay off while the artifacts tab is not the visible one.
    final interceptingBack = selecting && widget.active;
    return PopScope(
      canPop: !interceptingBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && widget.active) exitSelection();
      },
      child: RefreshIndicator(
      onRefresh: () async {
        await appState.refresh();
        _syncTask ??= _startSync()
            .catchError((Object error) {
              _showSync('暂时读不到同步结果，已保留产物列表，可刷新查询');
              appState.setOutput('后台同步失败：$error');
            })
            .whenComplete(() {
              _syncTask = null;
            });
      },
      child: ResponsiveColumns(
        pageKey: const PageStorageKey<String>('captures'),
        controller: _scroll,
        // One timeline: tiles and export records are interleaved by timestamp,
        // and reveal() scrolls this page's controller to a tile's GlobalKey.
        // Only the tiles themselves pack two-across when there is room.
        left: [
          _SummaryCard(
            caps: caps,
            total: total,
            search: _search,
            onQueryChanged: () => setState(() {}),
          ),
          if (_syncSummary != null) _SyncNotice(text: _syncSummary!),
          if (caps.isEmpty && _jobs.isEmpty) const _EmptyCaptures(),
          if (query.isNotEmpty && visibleCaps.isEmpty && visibleJobs.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.xxl),
              child: Column(
                children: [
                  Icon(
                    Icons.search_off,
                    size: 36,
                    color: Theme.of(context)
                        .colorScheme
                        .onSurfaceVariant
                        .withValues(alpha: 0.7),
                  ),
                  const SizedBox(height: Space.md),
                  Text(
                    '没有匹配「${_search.text.trim()}」的产物',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
          if (_notifications.isNotEmpty &&
              (_notifications['enabled'] != true ||
                  _notifications['exportChannelEnabled'] != true))
            Padding(
              padding: const EdgeInsets.only(bottom: Space.sm),
              child: TextButton.icon(
                onPressed: Bridge.notificationSettings,
                icon: const Icon(Icons.notifications_off_outlined, size: 18),
                label: const Text('导出通知未开启 · 去设置（任务仍可运行）'),
              ),
            ),
          // Packed rows rather than a lazy grid on purpose: reveal() scrolls to
          // a tile through its GlobalKey, and the timeline's order is asserted
          // by the tests, so every tile has to stay built and in source order.
          ...packIntoRows(tiles, columns: wide ? 2 : 1),
        ],
      ),
      ),
    );
  }
}

/// One bar above the timeline: search on the left where the header used to be
/// empty, storage totals and the destructive action packed against the right
/// edge. The totals are the storage's numbers — they do not follow the filter.
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.caps,
    required this.total,
    required this.search,
    required this.onQueryChanged,
  });

  final List<CaptureFile> caps;
  final int total;
  final TextEditingController search;
  final VoidCallback onQueryChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final gb = total / (1024 * 1024 * 1024);
    final sizeText = gb >= 1
        ? gb.toStringAsFixed(2)
        : (total / (1024 * 1024)).toStringAsFixed(1);
    final unit = gb >= 1 ? 'GB' : 'MB';
    final searchField = TextField(
      key: const ValueKey('capture-search'),
      controller: search,
      // No local decoration overrides: inputDecorationTheme owns fill, borders
      // and hint styling.
      decoration: InputDecoration(
        prefixIcon: const Icon(Icons.search),
        hintText: '搜索名称、应用或包名',
        suffixIcon: search.text.isEmpty
            ? null
            : IconButton(
                icon: const Icon(Icons.close),
                onPressed: () {
                  search.clear();
                  onQueryChanged();
                },
              ),
      ),
      onChanged: (_) => onQueryChanged(),
    );
    // Natural width on purpose: the only flex children in the shared row are
    // the search field (or the spacer), so flex sharing never squeezes these.
    final stats = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        // Same size as the storage number: the two figures read as one line of
        // stats, hierarchy carried by weight and color.
        CountSwapText(
          '${caps.length}',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(width: 6),
        Padding(
          padding: const EdgeInsets.only(bottom: 1),
          child: Text('个产物', style: theme.textTheme.bodySmall),
        ),
        const SizedBox(width: Space.md),
        Flexible(
          child: CountSwapText(
            sizeText,
            style: theme.textTheme.titleLarge?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: 3),
        Padding(
          padding: const EdgeInsets.only(bottom: 1),
          child: Text(unit, style: theme.textTheme.bodySmall),
        ),
      ],
    );
    final deleteAll = TextButton.icon(
      // The destructive action stays a text button: it should not compete with
      // the numbers for attention.
      style: TextButton.styleFrom(foregroundColor: scheme.error),
      onPressed: appState.busy || caps.isEmpty
          ? null
          : () => _confirmDeleteAll(context),
      icon: const Icon(Icons.delete_sweep, size: 18),
      label: const Text('全部删除'),
    );
    return Card(
      margin: const EdgeInsets.only(bottom: Space.md),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        // Below ~560dp the stats and the delete button leave the shared search
        // row too little room to stay editable, so the search drops to its own
        // line and the numbers pair with the delete action underneath.
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 560;
            if (compact) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (caps.isNotEmpty) ...[
                    searchField,
                    const SizedBox(height: Space.md),
                  ],
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      stats,
                      const Spacer(),
                      deleteAll,
                    ],
                  ),
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (caps.isNotEmpty) ...[
                  Expanded(child: searchField),
                  const SizedBox(width: Space.lg),
                ] else
                  const Spacer(),
                stats,
                const SizedBox(width: Space.md),
                deleteAll,
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _confirmDeleteAll(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('删除全部产物？'),
        content: const Text('目标应用目录与归集目录下的所有 .rdc 会被删除，不可恢复。'),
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
  }
}

class _SyncNotice extends StatelessWidget {
  const _SyncNotice({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.md),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.sync,
          size: 15,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: Space.sm),
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.bodySmall),
        ),
      ],
    ),
  );
}

class _EmptyCaptures extends StatelessWidget {
  const _EmptyCaptures();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: Space.md),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.xxl),
        child: Column(
          children: [
            Icon(
              Icons.movie_filter_outlined,
              size: 36,
              color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
            ),
            const SizedBox(height: Space.md),
            Text('还没有截帧产物', style: Theme.of(context).textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}

/// Keyword filter for the artifacts page: user-visible names only — the
/// capture name, its on-storage filename, and the owning app by package or by
/// display label (the index itself only carries the raw package).
bool captureMatchesQuery(
  CaptureFile c,
  String lowerQuery,
  Map<String, String> appLabels,
) =>
    c.name.toLowerCase().contains(lowerQuery) ||
    c.storageName.toLowerCase().contains(lowerQuery) ||
    c.package.toLowerCase().contains(lowerQuery) ||
    (appLabels[c.package]?.toLowerCase().contains(lowerQuery) ?? false);

/// The artifacts page is one timeline: capture tiles and export records
/// interleaved by their timestamps, newest first, every target together. A tie
/// puts the export record first because exporting a capture always happens
/// after the capture itself.
List<Widget> buildCaptureTimeline(
  Iterable<CaptureFile> captures,
  Iterable<Map<String, dynamic>> jobs, {
  Widget Function(CaptureFile, Widget)? captureWrapper,
  bool selecting = false,
  Set<String> selected = const {},
  void Function(CaptureFile)? onToggle,
  void Function(CaptureFile)? onLongPress,
}) {
  Widget tile(CaptureFile c) => CaptureTile(
    key: ValueKey(c.identity),
    capture: c,
    selecting: selecting,
    selected: selected.contains(c.identity),
    onToggle: onToggle == null ? null : () => onToggle(c),
    onLongPress: onLongPress == null ? null : () => onLongPress(c),
  );
  final entries = <(int, int, Widget)>[
    for (final c in captures)
      (c.mtime, 1, captureWrapper?.call(c, tile(c)) ?? tile(c)),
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
  final bool selecting;
  final bool selected;
  final VoidCallback? onToggle;
  final VoidCallback? onLongPress;

  /// Normal mode: long-press hands over to the page (it enters multi-select).
  /// In multi-select the tile toggles on tap instead. The row actions stay put
  /// either way — hiding them would reflow the bottom row and visually shrink
  /// the card — and selection is only the card theme's own hairline swapping
  /// to the accent color, so the tile's geometry never changes.
  const CaptureTile({
    super.key,
    required this.capture,
    this.selecting = false,
    this.selected = false,
    this.onToggle,
    this.onLongPress,
  });
  @override
  State<CaptureTile> createState() => _CaptureTileState();
}

class _CaptureTileState extends State<CaptureTile> {
  Future<String?>? _thumbnail;
  @override
  void initState() {
    super.initState();
    _thumbnail = Bridge.thumbnail(widget.capture).catchError((_) => null);
  }

  /// The index only carries the raw package; the display label comes from the
  /// installed-apps list the console already holds. Uninstalled → no label.
  String? _appLabel(String package) {
    if (package.isEmpty) return null;
    for (final a in appState.apps) {
      if (a.package == package) return a.label;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.capture;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final label = _appLabel(c.package);
    // Selection recolors the hairline the card theme already draws; the shape
    // and the geometry that comes with it are inherited, never redefined. The
    // fallback only exists for foreign themes (widget tests) without a card
    // shape of their own.
    final themeShape = theme.cardTheme.shape;
    final selectedShape = themeShape is RoundedRectangleBorder
        ? themeShape.copyWith(
            side: BorderSide(
              color: scheme.primary.withValues(alpha: 0.45),
              width: 1.5,
            ),
          )
        : RoundedRectangleBorder(
            borderRadius: Radii.cardBorder,
            side: BorderSide(
              color: scheme.primary.withValues(alpha: 0.45),
              width: 1.5,
            ),
          );
    return Card(
      margin: const EdgeInsets.only(bottom: Space.md),
      shape: widget.selected ? selectedShape : themeShape,
      child: InkWell(
        onTap: widget.selecting ? widget.onToggle : null,
        onLongPress: widget.selecting ? null : widget.onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(Space.sm),
          child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Thumbnail(
                        future: _thumbnail,
                        name: c.name,
                        identity: c.identity,
                        onTap: widget.selecting ? widget.onToggle : null,
                      ),
                      const SizedBox(width: Space.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              c.name,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 3),
                            Text(c.sizeText, style: theme.textTheme.bodySmall),
                            if (c.package.isEmpty)
                              Text('来源未知', style: theme.textTheme.bodySmall),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.sm),
                  Row(
                    children: [
                      Expanded(
                        flex: label == null ? 1 : 3,
                        child: Padding(
                          padding: const EdgeInsets.only(left: Space.xs),
                          child: Text(
                            c.stampText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            // Explicit color, not the ambient style: this stamp sits
                            // on the card and has to stay readable there.
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                      if (label != null)
                        Expanded(
                          flex: 2,
                          child: Padding(
                            padding: const EdgeInsets.only(right: Space.xs),
                            child: MarqueeText(
                              label,
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      IconButton(
                        key: const ValueKey('capture-more'),
                        tooltip: '更多操作 ${c.name}',
                        visualDensity: VisualDensity.compact,
                        iconSize: 20,
                        icon: const Icon(Icons.more_vert),
                        onPressed: appState.busy ? null : _showActions,
                      ),
                      IconButton(
                        tooltip: '删除 ${c.name}',
                        visualDensity: VisualDensity.compact,
                        iconSize: 20,
                        color: scheme.error,
                        icon: const Icon(Icons.delete_outline),
                        onPressed: appState.busy ? null : _confirmDeleteOne,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      );
  }

  Future<void> _confirmDeleteOne() async {
    final c = widget.capture;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('删除该截帧？'),
        content: Text('「${c.name}」会被删除，不可恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await appState.run('删除 ${c.name}', () => Parasite.deleteFile(c));
    }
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
          if (mounted) showDirectoryError(context, e);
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
              contentPadding: const EdgeInsets.symmetric(horizontal: Space.xl),
              leading: const Icon(Icons.download),
              title: const Text('导出到 Download'),
              onTap: () {
                Navigator.pop(sheet);
                _export();
              },
            ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: Space.xl),
              leading: const Icon(Icons.folder_open),
              title: const Text('打开所在文件夹'),
              onTap: () {
                Navigator.pop(sheet);
                _openFolder();
              },
            ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: Space.xl),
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

/// The capture's frame thumbnail, or a placeholder while it loads.
///
/// Tap opens the full preview through the shared [Hero] tag; [onTap] replaces
/// that in multi-select, where the thumbnail toggles the row's selection like
/// the rest of the card.
class _Thumbnail extends StatelessWidget {
  const _Thumbnail({
    required this.future,
    required this.name,
    required this.identity,
    this.onTap,
  });

  final Future<String?>? future;
  final String name;
  final String identity;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 96,
      height: 54,
      child: FutureBuilder<String?>(
        future: future,
        builder: (_, snapshot) {
          if (snapshot.data == null) {
            return DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
                borderRadius: Radii.thumbBorder,
              ),
              child: Icon(
                Icons.movie_outlined,
                size: 22,
                color: scheme.onSurfaceVariant,
              ),
            );
          }
          return Semantics(
            button: true,
            label: '放大预览 $name',
            child: InkWell(
              borderRadius: Radii.thumbBorder,
              onTap: onTap ?? () => showCapturePreview(
                context,
                path: snapshot.data!,
                tag: 'capture-preview/$identity',
                name: name,
              ),
              child: CapturePreviewImage(
                path: snapshot.data!,
                tag: 'capture-preview/$identity',
              ),
            ),
          );
        },
      ),
    );
  }
}

/// One export record on the timeline (the page owns the polling).
class _ExportJobCard extends StatelessWidget {
  const _ExportJobCard({super.key, required this.job});

  final Map<String, dynamic> job;

  static const _stateLabels = {
    'queued': '准备导出',
    'copying': '读取产物',
    'publishing': '写入 Download',
    'done': '已完成',
    'cancelled': '已取消',
    'error': '失败',
  };

  /// Terminal states show a result action instead of a cancel button.
  bool get _terminal =>
      const {'done', 'error', 'cancelled'}.contains(job['state']);

  Color _stateColor(ColorScheme scheme) => switch (job['state']) {
    'done' => scheme.primary,
    'error' => scheme.error,
    'cancelled' => scheme.onSurfaceVariant,
    _ => scheme.onSurfaceVariant,
  };

  @override
  Widget build(BuildContext context) {
    final j = job;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: Space.md),
      // stretch keeps the notice card as wide as the capture tiles instead of
      // shrink-wrapping to its own text width and centering it.
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  switch (j['state']) {
                    'done' => Icons.check_circle_outline,
                    'error' => Icons.error_outline,
                    'cancelled' => Icons.cancel_outlined,
                    _ => Icons.upload_file_outlined,
                  },
                  size: 18,
                  color: _stateColor(scheme),
                ),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Text(
                    '${j['name']}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.xs),
            Text(
              '${_stateLabels[j['state']] ?? j['state']}'
              '${(j['path'] ?? j['error'] ?? '').toString().isEmpty ? '' : ' · ${j['path'] ?? j['error']}'}',
              style: theme.textTheme.bodySmall,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if (!_terminal) ...[
              const SizedBox(height: Space.md),
              AnimatedProgressBar(
                value: (j['total'] as num? ?? 0) > 0
                    ? ((j['bytes'] as num? ?? 0) / (j['total'] as num))
                          .clamp(0, 1)
                          .toDouble()
                    : null,
              ),
            ],
            const SizedBox(height: Space.sm),
            Row(
              children: [
                Expanded(child: _JobStamp(j)),
                if (!_terminal)
                  TextButton(
                    onPressed: () => Bridge.cancelExport(j['id'] as String),
                    child: const Text('取消导出'),
                  )
                else ...[
                  if (j['state'] == 'done')
                    TextButton.icon(
                      onPressed: () => Bridge.shareCapture(j['uri'] as String),
                      icon: const Icon(Icons.share, size: 17),
                      label: const Text('分享 RDC'),
                    )
                  else
                    TextButton.icon(
                      onPressed: () => appState.run('重试导出', () async {
                        final id = j['capture_id'] as String? ?? '';
                        if (id.isEmpty) {
                          throw StateError('历史记录无法唯一匹配，请在产物列表重新选择文件');
                        }
                        final file = appState.state?.captures
                            .where((c) => c.captureId == id)
                            .firstOrNull;
                        if (file == null) {
                          throw StateError('原文件已替换或删除，请重新选择文件');
                        }
                        await Bridge.startExport(file);
                        return const ExecResult(
                          code: 0,
                          stdout: '导出任务已启动',
                          stderr: '',
                        );
                      }, refreshAfter: false),
                      icon: const Icon(Icons.refresh, size: 17),
                      label: const Text('重试导出'),
                    ),
                  // clears the record only - the exported file stays in Download
                  IconButton(
                    key: ValueKey('delete-export/${j['id']}'),
                    tooltip: '删除记录 ${j['name']}',
                    visualDensity: VisualDensity.compact,
                    iconSize: 20,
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
    final scheme = Theme.of(context).colorScheme;
    return SectionAccordion(
      title: '日志与输出',
      subtitle: _opened ? null : '操作结果与层日志',
      icon: Icons.terminal,
      children: [
        if (_opened) ...[
          const _CommandOutput(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.lg),
            child: Divider(color: scheme.outlineVariant),
          ),
          const SizedBox(height: 460, child: LogPage()),
        ],
      ],
      // The panel builds its body on first expansion and keeps it afterwards;
      // the accordion owns the open state, so mirror it here.
      onExpansionChanged: (expanded) {
        if (expanded && !_opened) setState(() => _opened = true);
      },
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
      await Bridge.startLog();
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
      if (mounted) showDirectoryError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.lg,
            Space.md,
            Space.md,
            Space.xs,
          ),
          child: Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '层日志',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: Space.md),
                ),
                onPressed: _running ? _stop : _start,
                icon: Icon(_running ? Icons.stop : Icons.play_arrow, size: 17),
                label: Text(_running ? '停止' : '开始'),
              ),
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(0, 36)),
                onPressed: () => setState(_lines.clear),
                child: const Text('清空日志'),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(minimumSize: const Size(0, 36)),
                onPressed: _openLogFolder,
                icon: const Icon(Icons.folder_open, size: 17),
                label: const Text('日志文件夹'),
              ),
              CountSwapText(
                '${_lines.length} 行',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        SwitchListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: Space.lg),
          value: _autoscroll,
          onChanged: (v) {
            setState(() => _autoscroll = v);
            if (v) _scrollToEnd();
          },
          title: const Text('自动滚动到末尾'),
        ),
        Expanded(
          child: Container(
            margin: const EdgeInsets.all(Space.md),
            padding: const EdgeInsets.symmetric(
              horizontal: Space.sm,
              vertical: Space.xs,
            ),
            decoration: BoxDecoration(
              color: wallpaperCardColor(
                context,
                Theme.of(context).colorScheme.surfaceContainerHighest,
              ),
              borderRadius: Radii.thumbBorder,
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: _lines.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(Space.lg),
                      child: Text(
                        _running
                            ? '正在读取层日志（logcat 的 renderdoc 标签，需要 root）…'
                            : '点「开始」读取层日志（logcat 的 renderdoc 标签，需要 root）',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _scroll,
                    itemCount: _lines.length,
                    itemBuilder: (context, i) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 1),
                      child: Text(
                        _lines[i],
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          height: 1.35,
                        ),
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
    return SingleColumnPage(
      pageKey: const PageStorageKey<String>('settings'),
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
                  'auto': '自动（优先 socket，失败时回退属性）',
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
              SettingsNumber(
                key: const ValueKey('layer_log_keep'),
                label: '层日志保留天数',
                value: '${s.layerLogKeep}',
                enabled: !appState.busy,
                suffix: '天',
                saveLabel: '保存保留天数',
                onSubmitted: (v) => appState.run(
                  'layer_log_keep = $v',
                  () => Parasite.setKey('layer_log_keep', v),
                ),
              ),
              SettingsRow(
                title: '层日志清理',
                subtitle:
                    '超过保留天数的层会话日志在解除附加与开机时清理；0 = 不清理，每个游戏目录始终保留最新一份',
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
        appState.busy || s.armed || selected['locked'] == true || _scanning;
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
            trailing: FilledButton.tonal(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: Space.md),
              ),
              onPressed: _scanning || appState.busy ? null : _scan,
              child: Text(_scanning ? '扫描中…' : '扫描 RenderDocCmd'),
            ),
          ),
          if (_error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.xs),
              child: Text(
                _error,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ),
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
        // Provenance rows read better as a labelled block than as more rows in
        // the same rhythm as the controls above them.
        const SettingsRow(title: '当前投送信息'),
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
      ],
    );
  }
}
