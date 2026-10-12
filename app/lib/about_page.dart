import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'about_info.dart';
import 'main.dart' show appState;
// 足迹提示卡片暂时下线，恢复时取消下面导入与正文中的注释即可。
// import 'pages.dart' show FootprintCard;
import 'parasite.dart';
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
        if (infoMap(snapshot.status?.snapshot['capabilities'])['about'] ==
            true) ...[
          '--app-summary-base64',
          base64Encode(utf8.encode(snapshot.summary)),
        ],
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
          !controller.loading &&
          !appState.busy &&
          snapshot.status != null &&
          snapshot.status!.api >= 3;
      Widget icon = const Icon(Icons.bug_report_outlined, size: 48);
      try {
        final encoded = snapshot.app['icon_base64'];
        if (encoded is String) {
          icon = Image.memory(
            base64Decode(encoded),
            width: 48,
            height: 48,
            errorBuilder: (_, _, _) =>
                const Icon(Icons.bug_report_outlined, size: 48),
          );
        }
      } catch (_) {}
      return RefreshIndicator(
        onRefresh: controller.refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        icon,
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Parasite',
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineSmall,
                              ),
                              const Text('RDC Parasite'),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      '通过 Android 模块部署 RenderDoc 捕获层，完成截帧、预览和 RDC 导出。',
                    ),
                    const SizedBox(height: 8),
                    Text(
                      snapshot.collectedAt == null
                          ? '尚未采集'
                          : '采集时间：${snapshot.collectedAt!.toLocal().toString().split('.').first}',
                    ),
                    if (controller.loading) ...[
                      const SizedBox(height: 8),
                      const LinearProgressIndicator(),
                      Text(
                        controller.loaded
                            ? '正在采集；下方保留上次快照，完成后更新。'
                            : '正在采集模块信息；基本信息已可查看。',
                      ),
                    ],
                    if (snapshot.errors.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      for (final error in snapshot.errors.entries)
                        SelectableText(
                          '${error.key}：${error.value}',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
            for (final group in groups.entries) ...[
              _InfoCard(title: group.key, rows: group.value),
              if (group.key == 'SO 构建环境')
                Card(
                  child: ExpansionTile(
                    title: const Text('详细构建参数'),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    children: [_InfoRows(rows: snapshot.buildDetails)],
                  ),
                ),
            ],
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('诊断', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: controller.loading
                              ? null
                              : controller.refresh,
                          icon: const Icon(Icons.refresh),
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
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(content: Text('已复制诊断摘要')),
                                    );
                                  }
                                },
                          icon: const Icon(Icons.copy),
                          label: const Text('复制诊断摘要'),
                        ),
                        OutlinedButton.icon(
                          onPressed: canExport && !_exporting ? _export : null,
                          icon: const Icon(Icons.description_outlined),
                          label: Text(_exporting ? '正在导出…' : '导出诊断包'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '摘要包含当前信息快照。完整诊断包另含配置与日志，写入 Download/rdoc_diag_*.txt。',
                    ),
                    if (!canExport && !controller.loading)
                      const Text('完整诊断导出需要可连接的 API 3 模块。'),
                    if (_diagnosticResult.isNotEmpty)
                      SelectableText(_diagnosticResult),
                  ],
                ),
              ),
            ),
            // const FootprintCard(),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '项目与开源许可',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const Text(
                      'RenderDic 基于 RenderDoc；RenderDoc 由 Baldur Karlsson 等贡献者开发，采用 MIT 许可。',
                    ),
                    for (final project in const {
                      'Parasite 项目': 'https://github.com/Axonsin/parasite',
                      'RenderDic 项目': 'https://github.com/Axonsin/renderdic',
                      'RenderDoc 官网': 'https://renderdoc.org',
                    }.entries)
                      TextButton.icon(
                        onPressed: () => _open(project.value),
                        icon: const Icon(Icons.open_in_new),
                        label: Text(project.key),
                      ),
                    TextButton.icon(
                      onPressed: _showLicenses,
                      icon: const Icon(Icons.article_outlined),
                      label: const Text('开源许可（离线）'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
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
      title: Text(title),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      children: [_InfoRows(rows: rows)],
    ),
  );
}

class _InfoRows extends StatelessWidget {
  const _InfoRows({required this.rows});
  final Map<String, String> rows;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final row in rows.entries)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                row.key,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              SelectableText(row.value),
            ],
          ),
        ),
    ],
  );
}
