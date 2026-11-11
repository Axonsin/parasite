import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'about_info.dart';
import 'l10n/app_localizations.dart';
import 'layout.dart';
import 'main.dart' show appState;
import 'motion.dart';
import 'parasite.dart';
import 'theme.dart';
import 'wallpaper_scaffold.dart';

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key, required this.controller});
  final AboutController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AnimatedBuilder(
      animation: Listenable.merge([appState, controller]),
      builder: (context, _) => WallpaperScaffold(
        appBar: AppBar(
          title: Text(l10n.aboutPageTitle),
          actions: [
            IconButton(
              tooltip: l10n.aboutPageRefreshTooltip,
              onPressed: appState.busy || controller.loading
                  ? null
                  : controller.refresh,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: AboutPage(
            controller: controller,
            active: ModalRoute.of(context)?.isCurrent ?? true,
          ),
        ),
      ),
    );
  }
}

class AboutPage extends StatefulWidget {
  const AboutPage({super.key, required this.controller, required this.active});
  final AboutController controller;
  final bool active;
  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  bool _exporting = false;
  String _diagnosticResult = '';
  static Future<void>? _licenses;

  @override
  void initState() {
    super.initState();
    _loadWhenVisible();
  }

  @override
  void didUpdateWidget(AboutPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _loadWhenVisible();
  }

  void _loadWhenVisible() {
    if (!widget.active ||
        widget.controller.loaded ||
        widget.controller.loading) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.active && !widget.controller.loaded) {
        widget.controller.refresh();
      }
    });
  }

  Future<void> _export() async {
    final l10n = AppLocalizations.of(context);
    setState(() {
      _exporting = true;
      _diagnosticResult = '';
    });
    try {
      final snapshot = widget.controller.snapshot;
      final result = await Bridge.moduleArgs([
        'diagnostics',
        '--app-summary-base64',
        base64Encode(utf8.encode(snapshot.summaryFor(l10n))),
      ], timeoutMs: 60000);
      if (mounted) {
        setState(() {
          _diagnosticResult = result.code == 0
              ? l10n.aboutPageDiagnosticsWritten(result.stdout.trim())
              : l10n.aboutPageExportFailed(result.text);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _diagnosticResult = l10n.aboutPageExportFailed('$e');
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _exporting = false;
        });
      }
    }
  }

  Future<void> _open(String url) async {
    final l10n = AppLocalizations.of(context);
    try {
      await Bridge.openProject(url);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.aboutPageOpenFailed('$e'))),
        );
      }
    }
  }

  Future<void> _showLicenses() async {
    final l10n = AppLocalizations.of(context);
    _licenses ??= () async {
      final text = await rootBundle.loadString('assets/renderdoc-license.txt');
      LicenseRegistry.addLicense(() async* {
        yield LicenseEntryWithLineBreaks(['RenderDoc / RenderDic'], text);
      });
    }();
    try {
      await _licenses;
      if (mounted) {
        showLicensePage(
          context: context,
          applicationName: 'Parasite',
          applicationVersion: infoText(
            widget.controller.snapshot.app['version'],
            l10n,
          ),
        );
      }
    } catch (e) {
      _licenses = null;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.aboutPageLicensesFailed('$e'))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        final snapshot = controller.snapshot;
        final canExport =
            !controller.loading && !appState.busy && snapshot.status != null;
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final groups = snapshot.groupsFor(l10n);
        Widget icon = Icon(
          Icons.bug_report_outlined,
          size: 56,
          color: scheme.onSurfaceVariant,
        );
        final encoded = snapshot.app['icon_base64'];
        if (encoded is String) {
          icon = Image.memory(
            base64Decode(encoded),
            width: 56,
            height: 56,
            errorBuilder: (_, _, _) => Icon(
              Icons.bug_report_outlined,
              size: 56,
              color: scheme.onSurfaceVariant,
            ),
          );
        }
        // Only the four top-level cards enter in sequence. Refreshing the
        // controller does not replay the latched entrance animations.
        var entrance = 0;
        Widget entering(Key key, Widget child) =>
            StaggeredEntrance(key: key, index: entrance++, child: child);

        return RefreshIndicator(
          onRefresh: controller.refresh,
          child: SingleColumnPage(
            maxWidth: 820,
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              entering(
                const ValueKey('about/identity'),
                Card(
                  margin: const EdgeInsets.only(bottom: Space.md),
                  child: Padding(
                    padding: const EdgeInsets.all(Space.xl),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 64,
                              height: 64,
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerHighest,
                                borderRadius: Radii.cardBorder,
                                border: hairline(context),
                              ),
                              child: Center(child: icon),
                            ),
                            const SizedBox(width: Space.lg),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Parasite',
                                    style: theme.textTheme.headlineSmall,
                                  ),
                                  const SizedBox(height: Space.xs),
                                  Text(
                                    l10n.aboutPageVersionBuild(
                                      infoText(
                                        snapshot.app['build_number'],
                                        l10n,
                                      ),
                                      infoText(snapshot.app['version'], l10n),
                                    ),
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: Space.lg),
                        Text(l10n.aboutPageTagline),
                        const SizedBox(height: Space.md),
                        Text(
                          snapshot.collectedAt == null
                              ? l10n.aboutPageNotUpdated
                              : l10n.aboutPageUpdatedAt(
                                  snapshot.collectedAt!
                                      .toLocal()
                                      .toString()
                                      .split('.')
                                      .first,
                                ),
                          style: theme.textTheme.bodySmall,
                        ),
                        if (controller.loading) ...[
                          const SizedBox(height: Space.md),
                          const AnimatedProgressBar(minHeight: 4),
                          const SizedBox(height: Space.sm),
                          Text(
                            controller.loaded
                                ? l10n.aboutPageUpdating
                                : l10n.aboutPageCollecting,
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                        if (snapshot.errors.isNotEmpty) ...[
                          const SizedBox(height: Space.md),
                          for (final error in snapshot.errors.entries)
                            SelectableText(
                              l10n.aboutSummaryRow(error.key, error.value),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.error,
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              entering(
                const ValueKey('about/application'),
                _InfoSection(
                  title: l10n.aboutPageSectionAppModule,
                  description: l10n.aboutPageSectionAppModuleDesc,
                  groups: {
                    for (final title in [
                      l10n.aboutGroupApplication,
                      l10n.aboutGroupModule,
                      l10n.aboutGroupRenderDic,
                      l10n.aboutGroupBuildEnv,
                    ])
                      title: groups[title] ?? const {},
                    l10n.aboutPageGroupBuildDetails: snapshot.buildDetailsFor(
                      l10n,
                    ),
                  },
                ),
              ),
              entering(
                const ValueKey('about/device'),
                _InfoSection(
                  title: l10n.aboutPageSectionDevice,
                  description: l10n.aboutPageSectionDeviceDesc,
                  groups: {
                    for (final title in [
                      l10n.aboutGroupDevice,
                      l10n.aboutGroupGraphics,
                    ])
                      title: groups[title] ?? const {},
                  },
                ),
              ),
              entering(
                const ValueKey('about/support'),
                Card(
                  margin: const EdgeInsets.only(bottom: Space.md),
                  child: Padding(
                    padding: const EdgeInsets.all(Space.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.aboutPageSupportTitle,
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: Space.xs),
                        Text(
                          l10n.aboutPageSupportDesc,
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: Space.xl),
                        Text(
                          l10n.aboutPageDiagnosticsTitle,
                          style: theme.textTheme.titleSmall,
                        ),
                        const SizedBox(height: Space.xs),
                        Text(
                          l10n.aboutPageDiagnosticsDesc,
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: Space.md),
                        Wrap(
                          spacing: Space.sm,
                          runSpacing: Space.sm,
                          children: [
                            OutlinedButton(
                              onPressed: !controller.loaded || controller.loading
                                  ? null
                                  : () async {
                                      await Clipboard.setData(
                                        ClipboardData(
                                          text: snapshot.summaryFor(l10n),
                                        ),
                                      );
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          SnackBar(
                                            content: Text(l10n.aboutPageCopied),
                                          ),
                                        );
                                      }
                                    },
                              child: Text(l10n.aboutPageCopy),
                            ),
                            OutlinedButton(
                              onPressed: canExport && !_exporting
                                  ? _export
                                  : null,
                              child: Text(
                                _exporting
                                    ? l10n.aboutPageExporting
                                    : l10n.aboutPageExport,
                              ),
                            ),
                          ],
                        ),
                        if (!canExport && !controller.loading) ...[
                          const SizedBox(height: Space.sm),
                          Text(
                            l10n.aboutPageExportNeedsModule,
                            style: theme.textTheme.bodySmall,
                          ),
                        ] else ...[
                          const SizedBox(height: Space.sm),
                          Text(
                            l10n.aboutPageExportDestination,
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                        if (_diagnosticResult.isNotEmpty) ...[
                          const SizedBox(height: Space.sm),
                          SelectableText(_diagnosticResult),
                        ],
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: Space.lg),
                          child: Divider(height: 1),
                        ),
                        Text(
                          l10n.aboutPageProjectLicensesTitle,
                          style: theme.textTheme.titleSmall,
                        ),
                        const SizedBox(height: Space.xs),
                        Text(
                          l10n.aboutPageLicenseNote,
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: Space.sm),
                        Wrap(
                          spacing: Space.xs,
                          runSpacing: Space.xs,
                          children: [
                            for (final project in {
                              l10n.aboutPageParasiteProject:
                                  'https://github.com/Axonsin/parasite',
                              l10n.aboutPageRenderdicProject:
                                  'https://github.com/Axonsin/renderdic',
                              l10n.aboutPageRenderdocWebsite:
                                  'https://renderdoc.org',
                            }.entries)
                              TextButton(
                                onPressed: () => _open(project.value),
                                child: Text(project.key),
                              ),
                            TextButton(
                              onPressed: _showLicenses,
                              child: Text(l10n.aboutPageLicenses),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// One card containing related disclosures, rather than a card per data group.
class _InfoSection extends StatelessWidget {
  const _InfoSection({
    required this.title,
    required this.description,
    required this.groups,
  });

  final String title;
  final String description;
  final Map<String, Map<String, String>> groups;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.lg,
              Space.lg,
              Space.lg,
              Space.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleMedium),
                const SizedBox(height: Space.xs),
                Text(description, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
          for (final group in groups.entries) ...[
            const Divider(indent: Space.lg, endIndent: Space.lg),
            ExpansionTile(
              // SelectableText owns a scrollable: an ancestor PageStorageKey
              // would make it read the tile's saved bool as a scroll offset.
              key: ValueKey<String>('about/${group.key}'),
              title: Text(
                group.key,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
              childrenPadding: const EdgeInsets.fromLTRB(
                Space.lg,
                0,
                Space.lg,
                Space.lg,
              ),
              children: [_InfoRows(rows: group.value)],
            ),
          ],
        ],
      ),
    );
  }
}

/// Label/value rows. Stacks on a phone; on a wider card the labels move into a
/// fixed column so the values line up and there is no ragged left edge.
class _InfoRows extends StatelessWidget {
  const _InfoRows({required this.rows});
  final Map<String, String> rows;

  /// Below this the label column would squeeze the value too hard to read.
  static const double _twoColumnAt = 420;

  /// Label column width once the two-column layout kicks in.
  static const double _labelWidth = 148;

  @override
  Widget build(BuildContext context) {
    final labelStyle = Theme.of(context).textTheme.bodySmall;
    return LayoutBuilder(
      builder: (context, constraints) {
        final twoColumn = constraints.maxWidth >= _twoColumnAt;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final row in rows.entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.xs),
                child: twoColumn
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: _labelWidth,
                            child: Text(row.key, style: labelStyle),
                          ),
                          const SizedBox(width: Space.md),
                          Expanded(child: SelectableText(row.value)),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(row.key, style: labelStyle),
                          const SizedBox(height: 2),
                          SelectableText(row.value),
                        ],
                      ),
              ),
          ],
        );
      },
    );
  }
}
