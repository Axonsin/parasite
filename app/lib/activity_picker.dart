import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'l10n/app_localizations.dart';
import 'motion.dart';
import 'parasite.dart';
import 'theme.dart';

Future<String?> showActivityPicker(
  BuildContext context, {
  required String package,
  required String defaultActivity,
  required String selectedActivity,
}) {
  final l10n = AppLocalizations.of(context);
  return showGeneralDialog<String>(
    context: context,
    barrierDismissible: true,
    barrierLabel: l10n.activityPickerBarrierLabel,
    barrierColor: Colors.transparent,
    // Reads the platform's reduce-motion setting and collapses to zero.
    transitionDuration: Motion.resolve(context, Motion.slow),
    pageBuilder: (context, animation, secondaryAnimation) => CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.pop(context),
      },
      child: Focus(
        autofocus: true,
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              onTap: () => Navigator.pop(context),
              excludeFromSemantics: true,
              child: DecoratedBox(
                key: const ValueKey('activity-picker-backdrop'),
                decoration: overlayBackdrop(),
              ),
            ),
            SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  Space.xl,
                  Space.xl,
                  Space.xl,
                  Space.xl + MediaQuery.viewInsetsOf(context).bottom,
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return Center(
                      child: ScaleTransition(
                        scale: Tween<double>(begin: 0.94, end: 1).animate(
                          CurvedAnimation(
                            parent: animation,
                            curve: Motion.emphasized,
                          ),
                        ),
                        child: SizedBox(
                          width: math.min(560, constraints.maxWidth),
                          height: math.min(620, constraints.maxHeight * 0.82),
                          child: Material(
                            color: Theme.of(context).colorScheme.surface,
                            elevation: 16,
                            borderRadius: Radii.sheetBorder,
                            clipBehavior: Clip.antiAlias,
                            child: ActivityPicker(
                              package: package,
                              defaultActivity: defaultActivity,
                              selectedActivity: selectedActivity,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    ),
    transitionBuilder: (_, animation, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: Motion.standard),
      child: child,
    ),
  );
}

class ActivityPicker extends StatefulWidget {
  final String package;
  final String defaultActivity;
  final String selectedActivity;
  const ActivityPicker({
    super.key,
    required this.package,
    required this.defaultActivity,
    required this.selectedActivity,
  });

  @override
  State<ActivityPicker> createState() => _ActivityPickerState();
}

class _ActivityPickerState extends State<ActivityPicker> {
  List<ActivityEntry> _entries = [];
  String _filter = '';
  String? _error;
  bool _loading = true;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _scan();
  }

  Future<void> _scan() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final entries = await Bridge.listActivities(widget.package);
      entries.sort((a, b) {
        int rank(ActivityEntry entry) => !entry.enabled
            ? 2
            : entry.matches(widget.defaultActivity)
            ? 0
            : 1;
        final order = rank(a).compareTo(rank(b));
        return order != 0 ? order : a.name.compareTo(b.name);
      });
      if (!mounted || request != _request) return;
      setState(() => _entries = entries);
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(
        () => _error = AppLocalizations.of(context).activityPickerScanFailed(
          '$e',
        ),
      );
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final filtered = _entries
        .where(
          (entry) =>
              entry.component.toLowerCase().contains(_filter.toLowerCase()),
        )
        .toList();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.sm, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  l10n.activityPickerTitle,
                  style: theme.textTheme.titleLarge,
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                tooltip: l10n.activityPickerCloseTooltip,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.xl,
            Space.sm,
            Space.xl,
            Space.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.package, style: theme.textTheme.bodySmall),
              const SizedBox(height: Space.md),
              // No local border/isDense override: the theme's
              // inputDecorationTheme already carries both.
              TextField(
                onChanged: (value) => setState(() => _filter = value),
                decoration: InputDecoration(
                  hintText: l10n.activityPickerSearchHint,
                  prefixIcon: const Icon(Icons.search),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: Space.md),
                      Text(
                        l10n.activityPickerScanning,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                )
              : _error != null
              ? Center(
                  child: SingleChildScrollView(
                    child: Padding(
                      padding: const EdgeInsets.all(Space.xl),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: Space.sm),
                          TextButton(
                            onPressed: _scan,
                            child: Text(l10n.activityPickerRetry),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : filtered.isEmpty
              ? Center(
                  child: Text(
                    _entries.isEmpty
                        ? l10n.activityPickerEmpty
                        : l10n.activityPickerNoMatch,
                    style: theme.textTheme.bodySmall,
                  ),
                )
              : ListView.separated(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.only(bottom: Space.sm),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => Divider(
                    height: 1,
                    indent: Space.xl,
                    endIndent: Space.xl,
                    color: scheme.outlineVariant,
                  ),
                  itemBuilder: (context, index) {
                    final entry = filtered[index];
                    final isDefault = entry.matches(widget.defaultActivity);
                    final selected = entry.matches(
                      widget.selectedActivity.isEmpty
                          ? widget.defaultActivity
                          : widget.selectedActivity,
                    );
                    final tags = [
                      if (isDefault) l10n.activityPickerTagDefault,
                      if (entry.alias) l10n.activityPickerTagAlias,
                      if (!entry.exported) l10n.activityPickerTagInternal,
                      if (!entry.enabled) l10n.activityPickerTagDisabled,
                    ];
                    return StaggeredEntrance(
                      index: index,
                      offset: 8,
                      child: ListTile(
                        enabled: entry.enabled,
                        selected: selected,
                        selectedTileColor: scheme.primary.withValues(
                          alpha: 0.08,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: Space.xl,
                          vertical: Space.xs,
                        ),
                        title: Text(entry.name.split('.').last),
                        subtitle: Text(
                          '${entry.component}${tags.isEmpty ? '' : '\n${tags.join(' · ')}'}',
                        ),
                        trailing: selected
                            ? Icon(
                                Icons.check_circle_outline,
                                color: scheme.primary,
                              )
                            : null,
                        onTap: entry.enabled
                            ? () => Navigator.pop(context, entry.component)
                            : null,
                      ),
                    );
                  },
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.xl,
            Space.sm,
            Space.xl,
            Space.lg,
          ),
          child: Text(
            l10n.activityPickerFooterHint,
            style: theme.textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}
