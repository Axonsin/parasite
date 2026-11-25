import 'compatibility_settings.dart';
import 'settings_widgets.dart';
import 'capture_preview.dart';

import 'l10n/app_localizations.dart';
import 'locale_controller.dart';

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
  final l10n = AppLocalizations.of(context);
  final path = (e.details as Map?)?['directory'] as String?;
  if (path != null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(e.message ?? l10n.capturesOpenDirectoryFailed),
        action: SnackBarAction(
          label: l10n.capturesCopyDirectoryPath,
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
    setState(
      () => _selected.contains(c.identity)
          ? _selected.remove(c.identity)
          : _selected.add(c.identity),
    );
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
    return [
      for (final c in caps)
        if (_selected.contains(c.identity)) c,
    ];
  }

  Future<void> exportSelected() async {
    final l10n = AppLocalizations.of(context);
    final targets = _selectedCaptures();
    if (targets.isEmpty || appState.busy) return;
    await appState.run(
      l10n.capturesOpExportItems('${targets.length}'),
      () async {
        final doneIds = <String>{};
        final problems = <String>[];
        var queued = 0;
        for (final c in targets) {
          try {
            final id = await Bridge.startExport(c);
            if (id == null) {
              // The save dialog was cancelled on this one: not queued, and it
              // stays selected so the choice is visible and retryable.
              problems.add(l10n.capturesExportCancelledForName(c.name));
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
          if (queued > 0) l10n.capturesExportQueued('$queued'),
          ...problems,
        ];
        return ExecResult(
          code: problems.isEmpty ? 0 : 1,
          stdout: summary.isEmpty
              ? l10n.capturesExportNoneSubmitted
              : summary.join(l10n.capturesExportListSeparator),
          stderr: '',
        );
      },
      refreshAfter: false,
    );
  }

  Future<void> shareSelected() async {
    final l10n = AppLocalizations.of(context);
    final targets = _selectedCaptures();
    if (targets.isEmpty || appState.busy) return;
    await appState.run(l10n.capturesOpShareItems('${targets.length}'), () async {
      // Clear at action start, before any await: a selection made while the
      // chooser is up belongs to the user's next intent and must survive.
      exitSelection();
      await Bridge.sharePaths([for (final c in targets) c.path]);
      return ExecResult(code: 0, stdout: l10n.capturesShareStarted, stderr: '');
    }, refreshAfter: false);
  }

  Future<void> deleteSelected() async {
    final l10n = AppLocalizations.of(context);
    final targets = _selectedCaptures();
    if (targets.isEmpty || appState.busy) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.capturesDeleteSelectedTitle('${targets.length}')),
        content: Text(l10n.capturesDeleteSelectedBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(l10n.capturesCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(l10n.capturesDelete),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await appState.run(
      l10n.capturesOpDeleteItems('${targets.length}'),
      () async {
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
              ? l10n.capturesDeletedCount('${targets.length}')
              : l10n.capturesDeletedWithFailures(
                  '${targets.length - failed.length}',
                  failed.join(l10n.capturesNameListSeparator),
                ),
          stderr: '',
        );
      },
    );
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
        await Scrollable.ensureVisible(
          target,
          alignment: 0.2,
          duration: const Duration(milliseconds: 200),
        );
        break;
      }
      if (!_scroll.hasClients ||
          _scroll.position.pixels >= _scroll.position.maxScrollExtent) {
        break;
      }
      _scroll.jumpTo(
        (_scroll.position.pixels + _scroll.position.viewportDimension * 0.8)
            .clamp(0, _scroll.position.maxScrollExtent),
      );
    }
    if (mounted && revision == _revealRevision) {
      _highlightTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _highlighted = null);
      });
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
    final l10n = AppLocalizations.of(context);
    _showSync(l10n.capturesSyncPreparing);
    final result = await Parasite.syncCaptures();
    if (!result.ok) {
      _showSync(l10n.capturesSyncNotSubmitted);
      appState.setOutput(result.text);
      return;
    }
    final accepted = jsonDecode(result.stdout) as Map;
    _syncRequestId = '${accepted['request_id']}';
    _syncTicks = 0;
    _showSync(l10n.capturesSyncQueued);
    await _pollSync();
  }

  /// Progress polling rides the page's 1s lifecycle timer: no wakeups while the
  /// app is backgrounded or the artifacts tab is hidden.
  Future<void> _pollSync() async {
    final id = _syncRequestId;
    if (id == null || !mounted || !_foreground || !widget.active) return;
    final l10n = AppLocalizations.of(context);
    if (++_syncTicks >= 600) {
      _syncRequestId = null;
      _showSync(l10n.capturesSyncStillRunning);
      appState.setOutput(l10n.capturesSyncStillRunningShort);
      return;
    }
    final status = await Parasite.syncStatus(id);
    if (_syncRequestId != id || !mounted) return;
    if (!status.ok) {
      _showSync(l10n.capturesSyncProgressUnavailable);
      return;
    }
    final value = jsonDecode(status.stdout) as Map;
    if (value['request_id'].toString() != id) return;
    final processed = (value['progress'] as Map?)?['processed'];
    _showSync(
      value['state'] == 'queued'
          ? l10n.capturesSyncQueued
          : processed is num
          ? l10n.capturesSyncRunningProgress('$processed')
          : l10n.capturesSyncRunning,
    );
    if (value['state'] == 'done' || value['state'] == 'error') {
      final failed = value['state'] == 'error';
      _showSync(failed ? l10n.capturesSyncFailed : l10n.capturesSyncDone);
      if (failed) appState.setOutput(l10n.capturesSyncFailedShort);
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
    final l10n = AppLocalizations.of(context);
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
        : _jobs
              .where((j) => '${j['name']}'.toLowerCase().contains(query))
              .toList();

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
                _showSync(l10n.capturesSyncResultUnavailable);
                appState.setOutput(l10n.capturesSyncFailedWithError('$error'));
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
                      color: Theme.of(context).colorScheme.onSurfaceVariant
                          .withValues(alpha: 0.7),
                    ),
                    const SizedBox(height: Space.md),
                    Text(
                      l10n.capturesNoSearchResults(_search.text.trim()),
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
                  label: Text(l10n.capturesNotificationsOffBanner),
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
    final l10n = AppLocalizations.of(context);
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
        hintText: l10n.capturesSearchHint,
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
          child: Text(l10n.capturesCountUnit, style: theme.textTheme.bodySmall),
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
      label: Text(l10n.capturesDeleteAll),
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
                    children: [stats, const Spacer(), deleteAll],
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
    final l10n = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l10n.capturesDeleteAllTitle),
        content: Text(l10n.capturesDeleteAllBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(l10n.capturesCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(l10n.capturesDelete),
          ),
        ],
      ),
    );
    if (ok == true) {
      await appState.run(l10n.capturesOpDeleteAll, Parasite.deleteAll);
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
    final l10n = AppLocalizations.of(context);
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
            Text(l10n.capturesEmpty, style: Theme.of(context).textTheme.bodyMedium),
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
    final l10n = AppLocalizations.of(context);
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
                          Text(
                            l10n.capturesUnknownSource,
                            style: theme.textTheme.bodySmall,
                          ),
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
                    tooltip: l10n.capturesMoreActionsTooltip(c.name),
                    visualDensity: VisualDensity.compact,
                    iconSize: 20,
                    icon: const Icon(Icons.more_vert),
                    onPressed: appState.busy ? null : _showActions,
                  ),
                  IconButton(
                    tooltip: l10n.capturesDeleteTooltip(c.name),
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
    final l10n = AppLocalizations.of(context);
    final c = widget.capture;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.capturesDeleteOneTitle),
        content: Text(l10n.capturesDeleteOneBody(c.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(l10n.capturesCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(l10n.capturesDelete),
          ),
        ],
      ),
    );
    if (ok == true) {
      await appState.run(
        l10n.capturesDeleteTooltip(c.name),
        () => Parasite.deleteFile(c),
      );
    }
  }

  Future<void> _export() {
    final l10n = AppLocalizations.of(context);
    return appState.run(l10n.capturesOpExportFile(widget.capture.name), () async {
      final id = await Bridge.startExport(widget.capture);
      return ExecResult(
        code: 0,
        stdout: id == null
            ? l10n.capturesSaveCancelled
            : l10n.capturesExportStarted,
        stderr: '',
      );
    }, refreshAfter: false);
  }

  Future<void> _share() {
    final l10n = AppLocalizations.of(context);
    return appState.run(l10n.capturesOpShareFile(widget.capture.name), () async {
      await Bridge.sharePath(widget.capture.path);
      return ExecResult(code: 0, stdout: l10n.capturesShareStarted, stderr: '');
    }, refreshAfter: false);
  }

  Future<void> _openFolder() {
    final l10n = AppLocalizations.of(context);
    return appState.run(
      l10n.capturesOpOpenFolder(widget.capture.name),
      () async {
        try {
          await Bridge.openFolder(widget.capture.path);
        } on PlatformException catch (e) {
          if (mounted) showDirectoryError(context, e);
          rethrow;
        }
        return ExecResult(
          code: 0,
          stdout: l10n.capturesFileManagerOpened,
          stderr: '',
        );
      },
      refreshAfter: false,
    );
  }

  Future<void> _showActions() {
    final l10n = AppLocalizations.of(context);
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
                l10n.capturesSourceLine(
                  c.storageName.isEmpty ? c.name : c.storageName,
                  c.origin,
                  c.package.isEmpty ? l10n.capturesUnknownSource : c.package,
                ),
              ),
            ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: Space.xl),
              leading: const Icon(Icons.download),
              title: Text(l10n.capturesExportToDownload),
              onTap: () {
                Navigator.pop(sheet);
                _export();
              },
            ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: Space.xl),
              leading: const Icon(Icons.folder_open),
              title: Text(l10n.capturesOpenFolder),
              onTap: () {
                Navigator.pop(sheet);
                _openFolder();
              },
            ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: Space.xl),
              leading: const Icon(Icons.share),
              title: Text(l10n.capturesShare),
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
    final l10n = AppLocalizations.of(context);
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
            label: l10n.capturesEnlargePreview(name),
            child: InkWell(
              borderRadius: Radii.thumbBorder,
              onTap:
                  onTap ??
                  () => showCapturePreview(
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

  static Map<String, String> _stateLabels(AppLocalizations l10n) => {
    'queued': l10n.capturesJobStateQueued,
    'copying': l10n.capturesJobStateCopying,
    'publishing': l10n.capturesJobStatePublishing,
    'done': l10n.capturesJobStateDone,
    'cancelled': l10n.capturesJobStateCancelled,
    'error': l10n.capturesJobStateError,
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
    final l10n = AppLocalizations.of(context);
    final stateLabels = _stateLabels(l10n);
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
              '${stateLabels[j['state']] ?? j['state']}'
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
                    child: Text(l10n.capturesCancelExport),
                  )
                else ...[
                  if (j['state'] == 'done')
                    TextButton.icon(
                      onPressed: () => Bridge.shareCapture(j['uri'] as String),
                      icon: const Icon(Icons.share, size: 17),
                      label: Text(l10n.capturesShareRdc),
                    )
                  else
                    TextButton.icon(
                      onPressed: () =>
                          appState.run(l10n.capturesRetryExport, () async {
                            final id = j['capture_id'] as String? ?? '';
                            if (id.isEmpty) {
                              throw StateError(l10n.capturesRetryNoMatch);
                            }
                            final file = appState.state?.captures
                                .where((c) => c.captureId == id)
                                .firstOrNull;
                            if (file == null) {
                              throw StateError(l10n.capturesRetryFileMissing);
                            }
                            await Bridge.startExport(file);
                            return ExecResult(
                              code: 0,
                              stdout: l10n.capturesExportStarted,
                              stderr: '',
                            );
                          }, refreshAfter: false),
                      icon: const Icon(Icons.refresh, size: 17),
                      label: Text(l10n.capturesRetryExport),
                    ),
                  // clears the record only - the exported file stays in Download
                  IconButton(
                    key: ValueKey('delete-export/${j['id']}'),
                    tooltip: l10n.capturesDeleteRecordTooltip('${j['name']}'),
                    visualDensity: VisualDensity.compact,
                    iconSize: 20,
                    icon: const Icon(Icons.delete_outline),
                    onPressed: appState.busy
                        ? null
                        : () => appState.run(
                            l10n.capturesOpDeleteRecord('${j['name']}'),
                            () async {
                              await Bridge.deleteExport(j['id'] as String);
                              return ExecResult(
                                code: 0,
                                stdout: l10n.capturesExportRecordDeleted,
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
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return SectionAccordion(
      title: l10n.logSectionTitle,
      subtitle: _opened ? null : l10n.logSectionSubtitle,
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
    builder: (context, _) {
      final l10n = AppLocalizations.of(context);
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  l10n.logLastResultTitle,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                TextButton(
                  onPressed: appState.output.isEmpty
                      ? null
                      : () => appState.setOutput(''),
                  child: Text(l10n.logClearOutput),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              appState.output.isEmpty ? l10n.logNoResult : appState.output,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ],
        ),
      );
    },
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
    final l10n = AppLocalizations.of(context);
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
                l10n.logLayerLogTitle,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: Space.md),
                ),
                onPressed: _running ? _stop : _start,
                icon: Icon(_running ? Icons.stop : Icons.play_arrow, size: 17),
                label: Text(_running ? l10n.logStop : l10n.logStart),
              ),
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(0, 36)),
                onPressed: () => setState(_lines.clear),
                child: Text(l10n.logClearLog),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(minimumSize: const Size(0, 36)),
                onPressed: _openLogFolder,
                icon: const Icon(Icons.folder_open, size: 17),
                label: Text(l10n.logOpenFolder),
              ),
              CountSwapText(
                l10n.logLineCount('${_lines.length}'),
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
          title: Text(l10n.logAutoScroll),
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
                        _running ? l10n.logReadingHint : l10n.logStartHint,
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

  Widget _captureNotificationRow(AppLocalizations l10n) => SettingsRow(
    title: l10n.settingsCaptureNotification,
    subtitle:
        appState.notifications['enabled'] == false ||
            appState.notifications['captureChannelEnabled'] == false
        ? l10n.settingsCaptureNotificationOff
        : l10n.settingsCaptureNotificationOn,
    onTap: Bridge.notificationSettings,
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final s = appState.state;
    final target = s?.activeTarget ?? '';
    final compat =
        (s?.snapshot['compatibility'] as Map?)?.cast<String, dynamic>() ??
        {};
    // Both compatibility groups save through the same per-target command. The
    // returned future lets an input row tell a rejected value from a saved one.
    Future<void> saveCompat(String key, String value) => appState.run(
      l10n.settingsOpSaveCompatibility,
      () async {
        final result = await Bridge.moduleArgs(['compat-set', target, key, value]);
        if (result.ok) appState.markCompatEdited(target);
        return result;
      },
    );
    return SingleColumnPage(
      pageKey: const PageStorageKey<String>('settings'),
      children: [
        // Language is the first section: it changes the copy of every row below it.
        AnimatedBuilder(
          animation: localeController,
          builder: (context, _) {
            final localeL10n = AppLocalizations.of(context);
            return SettingsSection(
              title: localeL10n.settingsLanguageTitle,
              children: [
                SettingsChoice(
                  label: localeL10n.settingsLanguageTitle,
                  value: localeController.choice,
                  options: {
                    for (final option in localeController.optionLabels())
                      option.value: option.label,
                  },
                  enabled: !localeController.saving,
                  onChanged: (value) async {
                    final saved = await localeController.select(value);
                    if (!saved && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            AppLocalizations.of(
                              context,
                            ).settingsLanguageSaveFailed,
                          ),
                        ),
                      );
                    }
                  },
                ),
              ],
            );
          },
        ),
        AnimatedBuilder(
          animation: themeController,
          builder: (context, _) {
            final themeL10n = AppLocalizations.of(context);
            return SettingsSection(
              title: themeL10n.settingsAppearance,
              children: [
                SettingsChoice(
                  label: themeL10n.settingsThemeMode,
                  value: themeController.mode.name,
                  options: {
                    'light': themeL10n.settingsThemeLight,
                    'dark': themeL10n.settingsThemeDark,
                    'system': themeL10n.settingsThemeSystem,
                  },
                  enabled: !themeController.saving,
                  onChanged: (value) async {
                    final saved = await themeController.select(
                      ThemeMode.values.firstWhere((mode) => mode.name == value),
                    );
                    if (!saved && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            AppLocalizations.of(
                              context,
                            ).settingsThemeSaveFailed,
                          ),
                        ),
                      );
                    }
                  },
                ),
                const WallpaperSettingsControls(),
              ],
            );
          },
        ),
        if (s == null)
          SettingsSection(
            title: l10n.settingsBackgroundNotifications,
            children: [_captureNotificationRow(l10n)],
          ),
        if (s == null)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Center(child: Text(l10n.settingsModuleStateUnavailable)),
          ),
        if (s != null) ...[
          SettingsSection(
            key: const ValueKey('renderdoc_section'),
            title: l10n.settingsRenderDocSection,
            children: [
              SettingsSubsection(
                title: l10n.settingsCaptureSection,
                children: [
                  SettingsRow(
                    title: l10n.settingsCaptureFrames,
                    subtitle: l10n.settingsCaptureFramesDescription,
                    enabled: !appState.busy,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: l10n.settingsDecreaseCaptureFrames,
                          onPressed:
                              appState.busy || appState.captureFrames <= 1
                              ? null
                              : () => appState.setCaptureFrames(
                                  appState.captureFrames - 1,
                                ),
                          icon: const Icon(Icons.remove_circle_outline),
                        ),
                        Text(
                          l10n.settingsCaptureFramesValue(
                            '${appState.captureFrames}',
                          ),
                        ),
                        IconButton(
                          tooltip: l10n.settingsIncreaseCaptureFrames,
                          onPressed:
                              appState.busy || appState.captureFrames >= 10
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
                    label: l10n.settingsTriggerMode,
                    disabledValues: s.layerFeature('prop_trigger')
                        ? const {}
                        : const {'prop'},
                    value: s.triggerMode,
                    enabled: !appState.busy,
                    options: {
                      'auto': l10n.settingsTriggerAuto,
                      'prop': l10n.settingsTriggerProp,
                      'socket': l10n.settingsTriggerSocket,
                    },
                    onChanged: (v) => appState.run(
                      l10n.settingsOpTriggerMode(v),
                      () => Parasite.setKey('trigger_mode', v),
                    ),
                  ),
                  SettingsRow(
                    title: l10n.settingsEffectiveTriggerMode,
                    subtitle: s.layerFeature('prop_trigger')
                        ? s.effectiveTriggerMode
                        : l10n.settingsEffectiveTriggerUnavailable(
                            s.effectiveTriggerMode,
                          ),
                    enabled: s.layerFeature('prop_trigger'),
                  ),
                  SettingsNumber(
                    key: const ValueKey('trigger_wait'),
                    label: l10n.settingsTriggerWait,
                    value: '${s.triggerWait}',
                    enabled: !appState.busy,
                    onSubmitted: (v) => appState.run(
                      'trigger_wait = $v',
                      () => Parasite.setKey('trigger_wait', v),
                    ),
                  ),
                  SettingsNumber(
                    key: const ValueKey('layer_log_keep'),
                    label: l10n.settingsLayerLogKeep,
                    value: '${s.layerLogKeep}',
                    enabled: !appState.busy,
                    suffix: l10n.settingsDayUnit,
                    onSubmitted: (v) => appState.run(
                      'layer_log_keep = $v',
                      () => Parasite.setKey('layer_log_keep', v),
                    ),
                  ),
                  SettingsRow(
                    title: l10n.settingsLayerLogCleanup,
                    subtitle: l10n.settingsLayerLogCleanupDescription,
                  ),
                  SettingsChoice(
                    label: l10n.settingsOverlayText,
                    value: s.configuredOverlay,
                    enabled:
                        !appState.busy && s.layerFeature('overlay_control'),
                    options: {
                      'unset': l10n.settingsOverlayDefault,
                      '1': l10n.settingsOverlayForceShow,
                      '0': l10n.settingsOverlayHidden,
                    },
                    onChanged: (v) =>
                        appState.run('overlay = $v', () => Parasite.overlay(v)),
                  ),
                  if (!s.layerFeature('overlay_control'))
                    SettingsRow(
                      title: l10n.settingsOverlayUnavailable,
                      subtitle: l10n.settingsOverlayUnavailableDescription,
                      enabled: false,
                    ),
                ],
              ),
              CompatibilitySettings(
                embedded: true,
                state: compat,
                disabled: appState.busy,
                armed: s.armed,
                shortHookSupported: s.layerFeature('short_hook'),
                pending: appState.compatPending(s.activeTarget),
                onChanged: saveCompat,
              ),
              SettingsSubsection(
                title: l10n.settingsLayerSection,
                children: [
                  SettingsRow(
                    title: l10n.settingsPropTriggerSupport,
                    subtitle: s.layerPropTrigger
                        ? l10n.settingsSupported
                        : l10n.settingsNotSupportedSocket,
                  ),
                  const _LayerSourceTile(),
                ],
              ),
              SettingsSubsection(
                title: l10n.settingsAttachBehavior,
                children: [
                  SettingsToggle(
                    key: const ValueKey('force_debuggable'),
                    label: l10n.settingsForceDebuggable,
                    description: l10n.settingsForceDebuggableDescription,
                    value: s.forceDebuggable == 1,
                    onChanged: appState.busy
                        ? null
                        : (enabled) => appState.runSet(
                            'force_debuggable',
                            enabled ? '1' : '0',
                            'force_debuggable = ${enabled ? 1 : 0}',
                          ),
                  ),
                  SettingsToggle(
                    key: const ValueKey('settings_gate'),
                    label: l10n.settingsSettingsGate,
                    description: l10n.settingsSettingsGateDescription,
                    value: s.settingsGate == 1,
                    onChanged: appState.busy
                        ? null
                        : (enabled) => appState.runSet(
                            'settings_gate',
                            enabled ? '1' : '0',
                            'settings_gate = ${enabled ? 1 : 0}',
                          ),
                  ),
                ],
              ),
            ],
          ),
          SettingsSection(
            key: const ValueKey('frida_section'),
            title: l10n.settingsFridaSection,
            children: [
              SettingsToggle(
                key: const ValueKey('frida'),
                label: l10n.settingsFrida,
                description: s.fridaPayload
                    ? l10n.settingsFridaDescription
                    : l10n.settingsFridaMissingPayload,
                value: s.fridaEnabled,
                // the module rejects set frida while armed; grey out instead of erroring
                onChanged: appState.busy || s.armed
                    ? null
                    : (enabled) => appState.runSet(
                        'frida',
                        enabled ? '1' : '0',
                        'frida = ${enabled ? 1 : 0}',
                      ),
              ),
              SettingsToggle(
                key: const ValueKey('frida_port_roll'),
                label: l10n.settingsFridaPortRoll,
                description: l10n.settingsFridaPortRollDescription,
                value: s.fridaPortRoll,
                // The module rejects port-policy changes for every armed deployment.
                  onChanged: appState.busy || s.armed
                      ? null
                      : (enabled) => appState.runSet(
                            'frida_port_roll',
                            enabled ? '1' : '0',
                            'frida_port_roll = ${enabled ? 1 : 0}',
                          ),
              ),
              // Per target, like the compatibility group above, but it belongs
              // with the Frida switch that decides whether it is used at all.
              FridaCompatibilitySettings(
                state: compat,
                disabled: appState.busy,
                armed: s.armed,
                pending: appState.compatPending(s.activeTarget),
                onChanged: saveCompat,
              ),
            ],
          ),
          SettingsSection(
            title: l10n.settingsBackgroundNotifications,
            children: [
              _captureNotificationRow(l10n),
              SettingsToggle(
                key: const ValueKey('agent'),
                label: l10n.settingsAgent,
                description: l10n.settingsAgentDescription,
                value: s.agentEnabled,
                onChanged: appState.busy
                    ? null
                    : (enabled) => appState.run(
                        l10n.settingsOpAgent('${enabled ? 1 : 0}'),
                        () => Parasite.setKey('agent', enabled ? '1' : '0'),
                      ),
              ),
              SettingsRow(
                title: l10n.settingsSystemNotificationSettings,
                subtitle: l10n.settingsSystemNotificationSettingsDescription,
                leading: const Icon(Icons.notifications_outlined),
                trailing: const Icon(Icons.chevron_right),
                compactTrailing: true,
                onTap: Bridge.notificationSettings,
              ),
            ],
          ),
        ],
        SettingsSection(
          title: l10n.settingsAppInfoSection,
          children: [
            SettingsRow(
              title: l10n.settingsAbout,
              subtitle: l10n.settingsAboutDescription,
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
    final l10n = AppLocalizations.of(context);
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
      if (mounted) {
        setState(
          () => _found = items
              .map((e) => (e as Map).cast<String, dynamic>())
              .toList(),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = l10n.settingsLayerScanFailed('$e'));
      }
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _select(String source, [String? package]) => appState.run(
    AppLocalizations.of(context).settingsOpSwitchLayerSource,
    () => Bridge.moduleArgs([
      'layer',
      'select',
      source,
      ?package,
    ], timeoutMs: 60000),
  );
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final s = appState.state!;
    final selected = s.layerSelection;
    final locked =
        appState.busy || s.armed || selected['locked'] == true || _scanning;
    final deployments = selected['deployments'] as List? ?? [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsChoice(
          label: l10n.settingsLayerSource,
          value: selected['source'] as String? ?? 'bundled',
          enabled: !locked,
          options: {
            'bundled': l10n.settingsLayerSourceBundled,
            'extended': l10n.settingsLayerSourceExtended,
          },
          onChanged: (value) => _select(value),
        ),
        if (s.armed || selected['locked'] == true)
          SettingsRow(
            title: l10n.settingsLayerSourceLocked,
            subtitle: l10n.settingsLayerSourceLockedDescription,
          ),
        if (selected['source'] == 'extended') ...[
          SettingsRow(
            title: l10n.settingsSelectedRenderDocCmd,
            subtitle:
                '${selected['package'] ?? l10n.settingsNotSelected}\n${selected['version'] ?? ''}',
          ),
          if (selected['available'] != true)
            SettingsRow(
              title: l10n.settingsNoUsableSo,
              subtitle: '${selected['reason'] ?? l10n.settingsRescanHint}',
            ),
          SettingsRow(
            title: l10n.settingsRescanExternal,
            subtitle: l10n.settingsRescanExternalDescription,
            trailing: FilledButton.tonal(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: Space.md),
              ),
              onPressed: _scanning || appState.busy ? null : _scan,
              child: Text(
                _scanning
                    ? l10n.settingsScanning
                    : l10n.settingsScanRenderDocCmd,
              ),
            ),
          ),
          if (_error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.xs),
              child: Text(
                _error,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: Theme.of(context).colorScheme.error),
              ),
            ),
          for (final item in _found)
            SettingsRow(
              title: '${item['package']}',
              subtitle:
                  '${item['version']} · ${item['size']} ${l10n.settingsByteUnit}\n${item['input']}\n${item['sha256']}\n${item['valid'] == true ? l10n.settingsEntryValidationPassed : item['reason']}',
              trailing: TextButton(
                onPressed: locked || item['valid'] != true
                    ? null
                    : () => _select('extended', item['package'] as String),
                child: Text(l10n.settingsSelect),
              ),
            ),
        ],
        // Provenance rows read better as a labelled block than as more rows in
        // the same rhythm as the controls above them.
        SettingsRow(title: l10n.settingsDeploymentInfo),
        SettingsRow(
          title: l10n.settingsSelectedSo,
          subtitle:
              '${selected['input'] ?? s.layerPath}\n${selected['sha256'] ?? s.layerSha}',
        ),
        for (final item in deployments)
          SettingsRow(
            title: l10n.settingsDeployedTo('${(item as Map)['target']}'),
            subtitle:
                '${item['source']} · ${item['package']}\n${item['version']}\n${item['sha256']}',
          ),
      ],
    );
  }
}
