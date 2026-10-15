import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'about_info.dart';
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
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([appState, controller]),
    builder: (context, _) => WallpaperScaffold(
      appBar: AppBar(
        title: const Text('关于'),
        actions: [
          IconButton(
            tooltip: '刷新信息',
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
    setState(() {
      _exporting = true;
      _diagnosticResult = '';
    });
    try {
      final snapshot = widget.controller.snapshot;
      final result = await Bridge.moduleArgs([
        'diagnostics',
        '--app-summary-base64',
        base64Encode(utf8.encode(snapshot.summary)),
      ], timeoutMs: 60000);
      if (mounted) {
        setState(() {
          _diagnosticResult = result.code == 0
              ? '诊断包已写入：${result.stdout.trim()}'
              : '导出失败：${result.text}';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _diagnosticResult = '导出失败：$e';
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
    try {
      await Bridge.openProject(url);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('无法打开项目地址：$e')));
      }
    }
  }

  Future<void> _showLicenses() async {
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
          ),
        );
      }
    } catch (e) {
      _licenses = null;
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('无法读取许可：$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) {
      final controller = widget.controller;
      final snapshot = controller.snapshot;
      final groups = snapshot.groups;
      final canExport =
          !controller.loading && !appState.busy && snapshot.status != null;
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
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
      // Cards enter in sequence. StaggeredEntrance latches on first
      // didChangeDependencies, so the controller's refresh rebuilds below this
      // point do not replay the entrance.
      var entrance = 0;
      Widget entering(Key? key, Widget child) => StaggeredEntrance(
        key: key,
        index: entrance++,
        child: child,
      );

      return RefreshIndicator(
        onRefresh: controller.refresh,
        child: SingleColumnPage(
          maxWidth: 820,
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            entering(
              const ValueKey('about/identity'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(Space.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Container(
                            width: 56,
                            height: 56,
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHighest,
                              borderRadius: Radii.thumbBorder,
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
                                const SizedBox(height: 2),
                                Text(
                                  'RDC Parasite',
                                  style: theme.textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: Space.lg),
                      const Text('通过 Android 模块部署 RenderDoc 捕获层，完成截帧、预览和 RDC 导出。'),
                      const SizedBox(height: Space.sm),
                      Text(
                        snapshot.collectedAt == null
                            ? '尚未采集'
                            : '采集时间：${snapshot.collectedAt!.toLocal().toString().split('.').first}',
                        style: theme.textTheme.bodySmall,
                      ),
                      if (controller.loading) ...[
                        const SizedBox(height: Space.md),
                        const AnimatedProgressBar(minHeight: 4),
                        const SizedBox(height: Space.sm),
                        Text(
                          controller.loaded
                              ? '正在采集；下方保留上次快照，完成后更新。'
                              : '正在采集模块信息；基本信息已可查看。',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                      if (snapshot.errors.isNotEmpty) ...[
                        const SizedBox(height: Space.md),
                        for (final error in snapshot.errors.entries)
                          SelectableText(
                            '${error.key}：${error.value}',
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
            for (final group in groups.entries) ...[
              entering(
                ValueKey('about/card/${group.key}'),
                _InfoCard(title: group.key, rows: group.value),
              ),
              if (group.key == 'SO 构建环境')
                entering(
                  const ValueKey('about/build-details'),
                  Card(
                    child: ExpansionTile(
                      title: const Text('详细构建参数'),
                      childrenPadding: const EdgeInsets.fromLTRB(
                        Space.lg,
                        0,
                        Space.lg,
                        Space.md,
                      ),
                      children: [_InfoRows(rows: snapshot.buildDetails)],
                    ),
                  ),
                ),
            ],
            entering(
              const ValueKey('about/diagnostics'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(Space.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('诊断', style: theme.textTheme.titleMedium),
                      const SizedBox(height: Space.md),
                      Wrap(
                        spacing: Space.sm,
                        runSpacing: Space.sm,
                        children: [
                          OutlinedButton.icon(
                            onPressed: controller.loading
                                ? null
                                : controller.refresh,
                            icon: const Icon(Icons.refresh, size: 18),
                            label: const Text('刷新信息'),
                          ),
                          OutlinedButton.icon(
                            onPressed: !controller.loaded || controller.loading
                                ? null
                                : () async {
                                    await Clipboard.setData(
                                      ClipboardData(text: snapshot.summary),
                                    );
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        const SnackBar(content: Text('已复制诊断摘要')),
                                      );
                                    }
                                  },
                            icon: const Icon(Icons.copy, size: 18),
                            label: const Text('复制诊断摘要'),
                          ),
                          OutlinedButton.icon(
                            onPressed: canExport && !_exporting ? _export : null,
                            icon: const Icon(
                              Icons.description_outlined,
                              size: 18,
                            ),
                            label: Text(_exporting ? '正在导出…' : '导出诊断包'),
                          ),
                        ],
                      ),
                      const SizedBox(height: Space.md),
                      Text(
                        '摘要包含当前信息快照。完整诊断包另含配置与日志，写入 Download/rdoc_diag_*.txt。',
                        style: theme.textTheme.bodySmall,
                      ),
                      if (!canExport && !controller.loading)
                        Text(
                          '完整诊断导出需要可连接的 API 3 模块。',
                          style: theme.textTheme.bodySmall,
                        ),
                      if (_diagnosticResult.isNotEmpty) ...[
                        const SizedBox(height: Space.sm),
                        SelectableText(_diagnosticResult),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            entering(
              const ValueKey('about/licenses'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(Space.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('项目与开源许可', style: theme.textTheme.titleMedium),
                      const SizedBox(height: Space.xs),
                      Text(
                        'RenderDic 基于 RenderDoc；RenderDoc 由 Baldur Karlsson 等贡献者开发，采用 MIT 许可。',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: Space.sm),
                      Wrap(
                        spacing: Space.xs,
                        runSpacing: Space.xs,
                        children: [
                          for (final project in const {
                            'Parasite 项目':
                                'https://github.com/Axonsin/parasite',
                            'RenderDic 项目':
                                'https://github.com/Axonsin/renderdic',
                            'RenderDoc 官网': 'https://renderdoc.org',
                          }.entries)
                            TextButton.icon(
                              onPressed: () => _open(project.value),
                              icon: const Icon(Icons.open_in_new, size: 16),
                              label: Text(project.key),
                            ),
                          TextButton.icon(
                            onPressed: _showLicenses,
                            icon: const Icon(Icons.article_outlined, size: 16),
                            label: const Text('开源许可（离线）'),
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

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.title, required this.rows});
  final String title;
  final Map<String, String> rows;
  @override
  Widget build(BuildContext context) => Card(
    child: ExpansionTile(
      // SelectableText owns a scrollable: an ancestor PageStorageKey would
      // make it read the tile's saved bool as a scroll offset (double).
      key: ValueKey<String>('about/$title'),
      leading: const Icon(Icons.folder_open_outlined, size: 20),
      title: Text(title, style: Theme.of(context).textTheme.titleMedium),
      childrenPadding: const EdgeInsets.fromLTRB(
        Space.lg,
        0,
        Space.lg,
        Space.md,
      ),
      children: [_InfoRows(rows: rows)],
    ),
  );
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
