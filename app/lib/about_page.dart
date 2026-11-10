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
                                  '版本 ${infoText(snapshot.app['version'])}'
                                  ' · 构建 ${infoText(snapshot.app['build_number'])}',
                                  style: theme.textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: Space.lg),
                      const Text('在 Android 上捕获、预览并导出 RenderDoc 帧。'),
                      const SizedBox(height: Space.md),
                      Text(
                        snapshot.collectedAt == null
                            ? '设备信息尚未更新'
                            : '信息更新于 ${snapshot.collectedAt!.toLocal().toString().split('.').first}',
                        style: theme.textTheme.bodySmall,
                      ),
                      if (controller.loading) ...[
                        const SizedBox(height: Space.md),
                        const AnimatedProgressBar(minHeight: 4),
                        const SizedBox(height: Space.sm),
                        Text(
                          controller.loaded
                              ? '正在更新，当前内容仍可查看。'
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
            entering(
              const ValueKey('about/application'),
              _InfoSection(
                title: '应用与模块',
                description: '版本、构建与捕获层信息',
                groups: {
                  for (final title in [
                    '应用信息',
                    '模块信息',
                    'RenderDic / SO',
                    'SO 构建环境',
                  ])
                    title: snapshot.groups[title] ?? const {},
                  '详细构建参数': snapshot.buildDetails,
                },
              ),
            ),
            entering(
              const ValueKey('about/device'),
              _InfoSection(
                title: '设备与运行环境',
                description: '硬件、图形驱动与权限状态',
                groups: {
                  for (final title in ['手机环境', '图形与运行状态'])
                    title: snapshot.groups[title] ?? const {},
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
                      Text('支持与开源', style: theme.textTheme.titleMedium),
                      const SizedBox(height: Space.xs),
                      Text('问题排查、项目源码与许可信息', style: theme.textTheme.bodySmall),
                      const SizedBox(height: Space.xl),
                      Text('诊断', style: theme.textTheme.titleSmall),
                      const SizedBox(height: Space.xs),
                      Text(
                        '复制当前信息快照，或导出包含配置与日志的完整诊断包。',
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
                                      ClipboardData(text: snapshot.summary),
                                    );
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                            const SnackBar(
                                              content: Text('已复制诊断摘要'),
                                            ),
                                          );
                                    }
                                  },
                            child: const Text('复制诊断摘要'),
                          ),
                          OutlinedButton(
                            onPressed: canExport && !_exporting
                                ? _export
                                : null,
                            child: Text(_exporting ? '正在导出…' : '导出诊断包'),
                          ),
                        ],
                      ),
                      if (!canExport && !controller.loading) ...[
                        const SizedBox(height: Space.sm),
                        Text(
                          '完整诊断导出需要可连接的 API 3 模块。',
                          style: theme.textTheme.bodySmall,
                        ),
                      ] else ...[
                        const SizedBox(height: Space.sm),
                        Text(
                          '诊断包将保存至 Download/rdoc_diag_*.txt。',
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
                      Text('项目与许可', style: theme.textTheme.titleSmall),
                      const SizedBox(height: Space.xs),
                      Text(
                        'RenderDic 基于 RenderDoc（MIT 许可），感谢 Baldur Karlsson 及各位贡献者。',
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
                            TextButton(
                              onPressed: () => _open(project.value),
                              child: Text(project.key),
                            ),
                          TextButton(
                            onPressed: _showLicenses,
                            child: const Text('开源许可（离线）'),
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
