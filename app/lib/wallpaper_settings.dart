import 'package:flutter/material.dart';

import 'l10n/app_localizations.dart';
import 'motion.dart';
import 'settings_widgets.dart';
import 'theme.dart';
import 'wallpaper_controller.dart';

class WallpaperSettingsControls extends StatelessWidget {
  const WallpaperSettingsControls({super.key});

  Future<void> _perform(BuildContext context, Future<bool> operation) async {
    if (!await operation && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).wallpaperFailedSnack)),
      );
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: wallpaperController,
    builder: (context, _) {
      final l10n = AppLocalizations.of(context);
      final settings = wallpaperController.settings;
      final busy = wallpaperController.busy;
      final adjustable = !busy && settings.enabled && settings.available;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsToggle(
            label: l10n.wallpaperEnableLabel,
            value: settings.enabled,
            onChanged: busy
                ? null
                : (value) =>
                      _perform(context, wallpaperController.setEnabled(value)),
          ),
          const SizedBox(height: Space.xs),
          SettingsRow(
            title: l10n.wallpaperChooseTitle,
            trailing: busy
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.chevron_right),
            compactTrailing: true,
            enabled: !busy,
            onTap: () => _perform(context, wallpaperController.pick()),
          ),
          SettingsRow(
            title: l10n.wallpaperResetTitle,
            trailing: const Icon(Icons.restart_alt, size: 20),
            compactTrailing: true,
            enabled: !busy,
            onTap: () => _perform(context, wallpaperController.reset()),
          ),
          // The three sliders dim together when the wallpaper cannot be shown,
          // so the group reads as one disabled block instead of three.
          _SliderGroup(
            enabled: adjustable,
            controls: [
              _SliderRow(
                label: l10n.wallpaperOpacityLabel,
                value: settings.opacity,
                display: '${(settings.opacity * 100).round()}%',
                max: 1,
                divisions: 100,
                storageKey: const ValueKey('wallpaper-opacity'),
                enabled: adjustable,
                onChanged: (value) => wallpaperController.preview(opacity: value),
                onSettled: () => _perform(
                  context,
                  wallpaperController.savePreview(),
                ),
              ),
              _SliderRow(
                label: l10n.wallpaperBlurLabel,
                value: settings.blur,
                display: '${settings.blur.round()}',
                max: 20,
                divisions: 20,
                storageKey: const ValueKey('wallpaper-blur'),
                enabled: adjustable,
                onChanged: (value) => wallpaperController.preview(blur: value),
                onSettled: () => _perform(
                  context,
                  wallpaperController.savePreview(),
                ),
              ),
              _SliderRow(
                label: l10n.wallpaperCardTransparencyLabel,
                value: settings.cardTransparency,
                display: '${(settings.cardTransparency * 100).round()}%',
                max: 1,
                divisions: 100,
                storageKey: const ValueKey('wallpaper-card-transparency'),
                enabled: adjustable,
                onChanged: (value) =>
                    wallpaperController.preview(cardTransparency: value),
                onSettled: () => _perform(
                  context,
                  wallpaperController.savePreview(),
                ),
              ),
            ],
          ),
        ],
      );
    },
  );
}

/// Dims its children as one block; the label carries the disabled state so the
/// reason is readable rather than implied by greyed sliders alone.
class _SliderGroup extends StatelessWidget {
  const _SliderGroup({required this.enabled, required this.controls});

  final bool enabled;
  final List<Widget> controls;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (!enabled) ...[
        const SizedBox(height: Space.sm),
        Text(
          AppLocalizations.of(context).wallpaperSlidersDisabledHint,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
      for (final control in controls) control,
    ],
  );
}

/// One labelled slider with its value shown on the label line, so the row does
/// not need a floating value bubble to be readable.
///
/// [enabled] gates both callbacks: with the wallpaper off the sliders have to be
/// inert, not merely greyed.
class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.value,
    required this.display,
    required this.max,
    required this.divisions,
    required this.storageKey,
    required this.enabled,
    required this.onChanged,
    required this.onSettled,
  });

  final String label;
  final double value;
  final String display;
  final double max;
  final int divisions;
  final Key storageKey;
  final bool enabled;
  final ValueChanged<double> onChanged;
  final VoidCallback onSettled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: Space.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
              CountSwapText(
                display,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          Slider(
            key: storageKey,
            value: value,
            max: max,
            divisions: divisions,
            onChanged: enabled ? onChanged : null,
            onChangeEnd: enabled ? (_) => onSettled() : null,
          ),
        ],
      ),
    );
  }
}

