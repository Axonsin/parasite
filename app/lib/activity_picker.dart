import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'parasite.dart';

Future<String?> showActivityPicker(
  BuildContext context, {
  required String package,
  required String defaultActivity,
  required String selectedActivity,
}) {
  final reducedMotion = MediaQuery.disableAnimationsOf(context);
  return showGeneralDialog<String>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭 Activity 选择',
    barrierColor: Colors.transparent,
    transitionDuration: Duration(milliseconds: reducedMotion ? 0 : 240),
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
              child: const DecoratedBox(
                key: ValueKey('activity-picker-backdrop'),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x993C3E44), Color(0xC4101115)],
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  20,
                  20,
                  20 + MediaQuery.viewInsetsOf(context).bottom,
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return Center(
                      child: ScaleTransition(
                        scale: Tween<double>(begin: 0.94, end: 1).animate(
                          CurvedAnimation(
                            parent: animation,
                            curve: Curves.easeOutCubic,
                          ),
                        ),
                        child: SizedBox(
                          width: math.min(560, constraints.maxWidth),
                          height: math.min(620, constraints.maxHeight * 0.82),
                          child: Material(
                            color: Theme.of(context).colorScheme.surface,
                            elevation: 16,
                            borderRadius: BorderRadius.circular(24),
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
      opacity: CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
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
      // The bridge must not accidentally supply a component from another package.
      if (entries.any(
        (entry) => !entry.component.startsWith('${widget.package}/'),
      )) {
        throw const FormatException('扫描结果与当前应用不匹配');
      }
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
      setState(() => _error = '读取 Activity 失败：$e');
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _entries
        .where(
          (entry) =>
              entry.component.toLowerCase().contains(_filter.toLowerCase()),
        )
        .toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '选择启动 Activity',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                tooltip: '关闭',
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.package,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              TextField(
                onChanged: (value) => setState(() => _filter = value),
                decoration: const InputDecoration(
                  hintText: '搜索 Activity',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 12),
                      Text('正在扫描 Activity…'),
                    ],
                  ),
                )
              : _error != null
              ? Center(
                  child: SingleChildScrollView(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!),
                          TextButton(onPressed: _scan, child: const Text('重试')),
                        ],
                      ),
                    ),
                  ),
                )
              : filtered.isEmpty
              ? Center(
                  child: Text(
                    _entries.isEmpty ? '未找到 Activity' : '没有匹配的 Activity',
                  ),
                )
              : ListView.separated(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) =>
                      const Divider(height: 1, indent: 20, endIndent: 20),
                  itemBuilder: (context, index) {
                    final entry = filtered[index];
                    final isDefault = entry.matches(widget.defaultActivity);
                    final selected = entry.matches(
                      widget.selectedActivity.isEmpty
                          ? widget.defaultActivity
                          : widget.selectedActivity,
                    );
                    final tags = [
                      if (isDefault) '默认入口',
                      if (entry.alias) '别名',
                      if (!entry.exported) '内部入口',
                      if (!entry.enabled) '已停用',
                    ];
                    return ListTile(
                      enabled: entry.enabled,
                      selected: selected,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 4,
                      ),
                      title: Text(entry.name.split('.').last),
                      subtitle: Text(
                        '${entry.component}${tags.isEmpty ? '' : '\n${tags.join(' · ')}'}',
                      ),
                      trailing: selected
                          ? const Icon(Icons.check_circle_outline)
                          : null,
                      onTap: entry.enabled
                          ? () => Navigator.pop(context, entry.component)
                          : null,
                    );
                  },
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: Text(
            '选择后填入编辑框，保存后生效。内部入口可能需要额外启动参数。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}
