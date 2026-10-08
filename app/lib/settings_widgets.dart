import 'package:flutter/material.dart';

/// Fixed, always-visible groups shared by all settings categories.
class SettingsSection extends StatelessWidget {
  final String title;
  final String? description;
  final List<Widget> children;

  const SettingsSection({
    super.key,
    required this.title,
    this.description,
    required this.children,
  });

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          if (description != null) ...[
            const SizedBox(height: 4),
            Text(description!, style: Theme.of(context).textTheme.bodySmall),
          ],
          const SizedBox(height: 8),
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const Divider(height: 16),
            children[i],
          ],
        ],
      ),
    ),
  );
}

/// Let substantial controls move below their label on narrow/large-text views.
class SettingsRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final bool compactTrailing;
  final bool enabled;
  final VoidCallback? onTap;

  const SettingsRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.compactTrailing = false,
    this.enabled = true,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = enabled ? null : theme.disabledColor;
    final label = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: theme.textTheme.bodyLarge?.copyWith(color: color)),
        if (subtitle != null) ...[
          const SizedBox(height: 4),
          Text(
            subtitle!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: color ?? theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stack =
                trailing != null &&
                !compactTrailing &&
                (constraints.maxWidth < 420 ||
                    MediaQuery.textScalerOf(context).scale(14) > 19);
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 12)],
                Expanded(
                  child: stack
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            label,
                            const SizedBox(height: 8),
                            trailing!,
                          ],
                        )
                      : label,
                ),
                if (trailing != null && !stack) ...[
                  const SizedBox(width: 12),
                  trailing!,
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class SettingsChoice extends StatelessWidget {
  final String label;
  final String value;
  final Map<String, String> options;
  final bool enabled;
  final ValueChanged<String> onChanged;
  final Set<String> disabledValues;

  const SettingsChoice({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.enabled = true,
    this.disabledValues = const {},
  });

  @override
  Widget build(BuildContext context) => Semantics(container: true, child: PopupMenuButton<String>(
    tooltip: '选择 $label',
    enabled: enabled,
    initialValue: options.containsKey(value) ? value : null,
    position: PopupMenuPosition.under,
    onOpened: () => FocusScope.of(context).unfocus(),
    onSelected: (selected) {
      if (enabled && selected != value) onChanged(selected);
    },
    itemBuilder: (_) => [
      for (final option in options.entries)
        CheckedPopupMenuItem<String>(
          value: option.key,
          checked: option.key == value,
          enabled: !disabledValues.contains(option.key),
          child: Text(option.value, style: disabledValues.contains(option.key) ? TextStyle(color: Theme.of(context).disabledColor) : null),
        ),
    ],
    child: SettingsRow(
      title: label,
      subtitle: options[value] ?? '当前：$value',
      trailing: Icon(
        Icons.arrow_drop_down,
        color: enabled ? null : Theme.of(context).disabledColor,
      ),
      compactTrailing: true,
      enabled: enabled,
    ),
  ));
}

class SettingsToggle extends StatelessWidget {
  final String label;
  final String description;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const SettingsToggle({
    super.key,
    required this.label,
    required this.description,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: SettingsRow(
      title: label,
      subtitle: description,
      enabled: onChanged != null,
      compactTrailing: true,
      onTap: onChanged == null ? null : () => onChanged!(!value),
      trailing: Switch(value: value, onChanged: onChanged),
    ),
  );
}

class SettingsNumber extends StatefulWidget {
  final String label;
  final String value;
  final bool enabled;
  final Future<void> Function(String) onSubmitted;

  const SettingsNumber({
    super.key,
    required this.label,
    required this.value,
    required this.enabled,
    required this.onSubmitted,
  });

  @override
  State<SettingsNumber> createState() => _SettingsNumberState();
}

class _SettingsNumberState extends State<SettingsNumber>
    with AutomaticKeepAliveClientMixin {
  late final TextEditingController _controller;
  bool _dirty = false;
  String? _submitted;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value);
  }

  @override
  void didUpdateWidget(SettingsNumber oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_submitted == widget.value) {
      _dirty = false;
      _submitted = null;
    }
    if (!_dirty && _controller.text != widget.value) {
      _controller.text = widget.value;
    }
  }

  Future<void> _save() async {
    if (!widget.enabled) return;
    FocusScope.of(context).unfocus();
    final submitted = _controller.text.trim();
    _submitted = submitted;
    await widget.onSubmitted(submitted);
    if (!mounted) return;
    // A rejected command leaves the snapshot unchanged and the draft editable.
    if (widget.value == submitted) {
      _dirty = false;
      _submitted = null;
      _controller.text = widget.value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsRow(title: widget.label),
        TextField(
          controller: _controller,
          enabled: widget.enabled,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          onChanged: (_) {
            _dirty = true;
            _submitted = null;
          },
          onSubmitted: (_) => _save(),
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            isDense: true,
            suffixText: '秒',
          ),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: widget.enabled ? _save : null,
            icon: const Icon(Icons.check),
            label: const Text('保存等待时间'),
          ),
        ),
      ],
    );
  }
}
