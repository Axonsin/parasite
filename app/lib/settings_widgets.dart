import 'package:flutter/material.dart';

import 'l10n/app_localizations.dart';
import 'theme.dart';

/// Fixed, always-visible groups shared by all settings categories.
///
/// The card now carries the grouping instead of a divider between every row:
/// rows are separated by spacing alone, which is what makes a settings list read
/// as grouped rather than as a table.
class SettingsSection extends StatelessWidget {
  final String title;
  final String? description;
  final List<Widget> children;
  final IconData? icon;

  const SettingsSection({
    super.key,
    required this.title,
    this.description,
    required this.children,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: Space.md),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Space.lg,
          Space.lg,
          Space.lg,
          Space.sm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 18, color: scheme.primary),
                  const SizedBox(width: Space.sm),
                ],
                Expanded(
                  child: Text(title, style: theme.textTheme.titleMedium),
                ),
              ],
            ),
            if (description != null) ...[
              const SizedBox(height: Space.xs),
              Text(description!, style: theme.textTheme.bodySmall),
            ],
            const SizedBox(height: Space.sm),
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(height: Space.xs),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// A labelled group inside a [SettingsSection], without nesting another card.
class SettingsSubsection extends StatelessWidget {
  final String title;
  final String? description;
  final List<Widget> children;

  const SettingsSubsection({
    super.key,
    required this.title,
    this.description,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: Space.md, bottom: Space.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleSmall),
          if (description != null) ...[
            const SizedBox(height: Space.xs),
            Text(description!, style: theme.textTheme.bodySmall),
          ],
          const SizedBox(height: Space.sm),
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(height: Space.xs),
            children[i],
          ],
        ],
      ),
    );
  }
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
        Text(
          title,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: color,
            fontWeight: FontWeight.w500,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 3),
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
      borderRadius: Radii.controlBorder,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: Space.sm,
          horizontal: Space.xs,
        ),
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
                if (leading != null) ...[
                  IconTheme.merge(
                    data: IconThemeData(
                      size: 20,
                      color: color ?? theme.colorScheme.onSurfaceVariant,
                    ),
                    child: leading!,
                  ),
                  const SizedBox(width: Space.md),
                ],
                Expanded(
                  child: stack
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            label,
                            const SizedBox(height: Space.sm),
                            trailing!,
                          ],
                        )
                      : label,
                ),
                if (trailing != null && !stack) ...[
                  const SizedBox(width: Space.md),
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
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Semantics(
      container: true,
      child: PopupMenuButton<String>(
        tooltip: l10n.settingsChoiceTooltip(label),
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
              child: Text(
                option.value,
                style: disabledValues.contains(option.key)
                    ? TextStyle(color: Theme.of(context).disabledColor)
                    : null,
              ),
            ),
        ],
        child: SettingsRow(
          title: label,
          subtitle: options[value] ?? l10n.settingsChoiceCurrent(value),
          // A value chip plus a chevron reads as "tap to change" far better than a
          // bare arrow next to a sentence.
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: Space.sm,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: enabled
                      ? Theme.of(context).colorScheme.surfaceContainerHighest
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(Radii.pill),
                ),
                child: Text(
                  l10n.settingsChoiceChange,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: enabled
                        ? Theme.of(context).colorScheme.onSurfaceVariant
                        : Theme.of(context).disabledColor,
                  ),
                ),
              ),
              Icon(
                Icons.expand_more,
                size: 20,
                color: enabled ? null : Theme.of(context).disabledColor,
              ),
            ],
          ),
          compactTrailing: true,
          enabled: enabled,
        ),
      ),
    );
  }
}

class SettingsToggle extends StatelessWidget {
  final String label;
  final String? description;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const SettingsToggle({
    super.key,
    required this.label,
    this.description,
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

  /// Unit shown after the number; defaults to seconds (the module's trigger wait).
  final String? suffix;

  const SettingsNumber({
    super.key,
    required this.label,
    required this.value,
    required this.enabled,
    required this.onSubmitted,
    this.suffix,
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
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.sm),
      child: SettingsRow(
        title: widget.label,
        subtitle: _dirty ? l10n.settingsNumberUnsaved : null,
        enabled: widget.enabled,
        compactTrailing: true,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 104,
              child: TextField(
                controller: _controller,
                enabled: widget.enabled,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                textAlign: TextAlign.center,
                onChanged: (_) {
                  setState(() {
                    _dirty = true;
                    _submitted = null;
                  });
                },
                onSubmitted: (_) => _save(),
                decoration: InputDecoration(
                  suffixText: widget.suffix ?? l10n.commonSecondsUnit,
                ),
              ),
            ),
            const SizedBox(width: Space.xs),
            IconButton.filledTonal(
              tooltip: l10n.settingsNumberConfirm(widget.label),
              onPressed: widget.enabled ? _save : null,
              icon: const Icon(Icons.check, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}
