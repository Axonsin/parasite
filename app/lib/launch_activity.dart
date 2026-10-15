import 'package:flutter/material.dart';

import 'main.dart' show OverlayToggleLine;
import 'parasite.dart';
import 'activity_picker.dart';
import 'theme.dart';

/// Owns the draft separately from the module snapshot and asynchronous default lookup.
class LaunchActivityEditor extends StatefulWidget {
  final String package;
  final bool busy;
  final Object? refreshToken;
  final Future<ExecResult> Function(
    String package,
    String activity,
    String? extraArguments,
    bool? extraArgumentsEnabled,
  )
  onSave;

  const LaunchActivityEditor({
    super.key,
    required this.package,
    required this.busy,
    required this.onSave,
    this.refreshToken,
  });

  @override
  State<LaunchActivityEditor> createState() => LaunchActivityEditorState();
}

class LaunchActivityEditorState extends State<LaunchActivityEditor> {
  final _controller = TextEditingController();
  final _argumentsController = TextEditingController();
  String _savedArguments = '';
  bool _useArguments = false;
  bool _savedUseArguments = false;
  LaunchInfo? _info;
  String _saved = '';
  String _error = '';
  bool _loading = false;
  bool _saving = false;
  int _generation = 0;
  bool get _dirty =>
      _controller.text.trim() != _saved ||
      _argumentsController.text.trim() != _savedArguments ||
      _useArguments != _savedUseArguments;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(LaunchActivityEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.package != oldWidget.package) {
      _controller.clear();
      _argumentsController.clear();
      _savedArguments = '';
      _useArguments = _savedUseArguments = false;
      _saved = '';
      _info = null;
      _load();
    } else if (widget.refreshToken != oldWidget.refreshToken &&
        !_dirty &&
        !_saving &&
        !_loading) {
      _load();
    }
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final package = widget.package;
    _loading = package.isNotEmpty;
    _error = '';
    if (!_loading) return;
    try {
      final info = await Parasite.launchInfo(package);
      if (!mounted || generation != _generation) {
        return;
      }
      if (info.package != package) throw const FormatException('启动入口返回了错误的应用');
      if (!_dirty) {
        _saved = info.overrideActivity;
        _controller.text = _saved;
        _useArguments = _savedUseArguments = info.extraArgumentsEnabled;
        _savedArguments = info.extraArguments;
        _argumentsController.text = _savedArguments;
      }
      _info = info;
    } catch (e) {
      if (!mounted || generation != _generation) return;
      _error = '读取启动入口失败：$e';
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  Future<bool> _save({bool automatic = false}) async {
    if (_saving || widget.busy || _info == null) {
      return false;
    }
    final package = widget.package;
    final arguments = _argumentsController.text.trim();
    final value = automatic ? '' : _controller.text.trim();
    setState(() {
      _saving = true;
      _error = '';
    });
    try {
      final result = await widget.onSave(package, value, arguments, _useArguments);
      if (!mounted || package != widget.package) return false;
      if (!result.ok) throw Exception(result.text);
      _saved = value;
      _controller.text = value;
      _savedUseArguments = _useArguments;
      _savedArguments = arguments;
      _argumentsController.text = arguments;
      await _load();
      return true;
    } catch (e) {
      if (mounted && package == widget.package) {
        setState(() => _error = '保存失败：$e');
      }
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickActivity() async {
    final package = widget.package;
    FocusScope.of(context).unfocus();
    final selected = await showActivityPicker(
      context,
      package: package,
      defaultActivity: _info?.defaultActivity ?? '',
      selectedActivity: _controller.text.trim(),
    );
    if (!mounted ||
        package != widget.package ||
        selected == null ||
        widget.busy ||
        _saving) {
      return;
    }
    setState(() {
      _controller.text = selected;
      _error = '';
    });
  }

  /// Used before switching or launching so an unsaved draft cannot silently be ignored.
  Future<bool> confirmPending() async {
    if (_saving) return false;
    if (!_dirty) return true;
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('启动配置尚未保存'),
        content: const Text('保存修改后继续，或放弃本次修改。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'cancel'),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'discard'),
            child: const Text('放弃'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'save'),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (!mounted) return false;
    if (choice == 'save') return _save();
    if (choice == 'discard') {
      setState(() {
        _controller.text = _saved;
        _argumentsController.text = _savedArguments;
        _useArguments = _savedUseArguments;
      });
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    _generation++;
    _controller.dispose();
    _argumentsController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disabled = widget.busy || _saving || _loading || _info == null;
    final hint = _loading
        ? '正在解析…'
        : _info?.defaultActivity.isNotEmpty == true
        ? _info!.defaultActivity
        : '无法解析默认启动入口';
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          key: const ValueKey('launch-activity'),
          controller: _controller,
          enabled: !disabled,
          minLines: 1,
          maxLines: 3,
          autocorrect: false,
          enableSuggestions: false,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: '启动 Activity',
            suffixIcon: IconButton(
              tooltip: '选择启动 Activity',
              onPressed: disabled ? null : _pickActivity,
              icon: const Icon(Icons.manage_search, size: 20),
            ),
            floatingLabelBehavior: FloatingLabelBehavior.always,
            hintText: hint,
            hintMaxLines: 3,
            // The theme owns the border, density and fill now; only the hint
            // needs the extra softening because it carries a long component name.
            hintStyle: TextStyle(
              color: scheme.onSurfaceVariant.withValues(alpha: 0.65),
            ),
          ),
        ),
        const SizedBox(height: Space.sm),
        Row(
          children: [
            Expanded(
              child: Text(
                '使用额外启动参数',
                style: theme.textTheme.bodyMedium,
              ),
            ),
            Switch(
              key: const ValueKey('use-launch-extra-arguments'),
              value: _useArguments,
              onChanged: disabled
                  ? null
                  : (value) => setState(() => _useArguments = value),
            ),
          ],
        ),
        AnimatedSize(
          duration: Motion.resolve(context, Motion.base),
          curve: Motion.standard,
          alignment: Alignment.topCenter,
          child: _useArguments
              ? Padding(
                  padding: const EdgeInsets.only(top: Space.sm),
                  child: TextField(
                    key: const ValueKey('launch-extra-arguments'),
                    controller: _argumentsController,
                    enabled: !disabled,
                    minLines: 1,
                    maxLines: 3,
                    autocorrect: false,
                    enableSuggestions: false,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: '额外启动参数',
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      hintText: '--es key "value" --ez debug true',
                    ),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
        const SizedBox(height: Space.sm),
        const OverlayToggleLine(),
        if (_error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: Space.xs),
            child: Text(
              _error,
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
            ),
          ),
        if (_info?.warning.isNotEmpty == true)
          Padding(
            padding: const EdgeInsets.only(top: Space.xs),
            child: Text(_info!.warning, style: theme.textTheme.bodySmall),
          ),
        const SizedBox(height: Space.sm),
        Wrap(
          spacing: Space.xs,
          runSpacing: Space.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            // Stays a TextButton: the unsaved-draft dialog owns the only
            // FilledButton labelled 保存, and the editor's action row is all
            // secondary actions next to the card's 附加/解除/截帧 controls.
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(0, 38)),
              onPressed: disabled || !_dirty ? null : () => _save(),
              child: Text(_saving ? '保存中…' : '保存'),
            ),
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(0, 38)),
              onPressed: disabled || (_saved.isEmpty && !_dirty)
                  ? null
                  : () => _save(automatic: true),
              child: const Text('恢复默认'),
            ),
            if (!_loading &&
                (_info == null ||
                    _info!.defaultActivity.isEmpty ||
                    _error.isNotEmpty))
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(0, 38)),
                onPressed: widget.busy || _saving
                    ? null
                    : () {
                        setState(() {});
                        _load();
                      },
                child: const Text('重试'),
              ),
          ],
        ),
      ],
    );
  }
}
