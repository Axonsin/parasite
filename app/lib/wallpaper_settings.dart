import 'package:flutter/material.dart';

import 'settings_widgets.dart';
import 'wallpaper_controller.dart';

class WallpaperSettingsControls extends StatelessWidget {
  const WallpaperSettingsControls({super.key});

  Future<void> _perform(BuildContext context, Future<bool> operation) async {
    if (!await operation && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('壁纸操作失败，请检查图片后重试')));
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: wallpaperController,
    builder: (context, _) {
      final settings = wallpaperController.settings;
      final busy = wallpaperController.busy;
      final adjustable = !busy && settings.enabled && settings.available;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsToggle(
            label: '启用背景图片',
            value: settings.enabled,
            onChanged: busy
                ? null
                : (value) =>
                      _perform(context, wallpaperController.setEnabled(value)),
          ),
          const Divider(height: 16),
          SettingsRow(
            title: '选择背景',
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
          const Divider(height: 16),
          SettingsRow(
            title: '恢复默认背景',
            enabled: !busy,
            onTap: () => _perform(context, wallpaperController.reset()),
          ),
          const Divider(height: 16),
          Text('壁纸显示强度：${(settings.opacity * 100).round()}%'),
          Slider(
            key: const ValueKey('wallpaper-opacity'),
            value: settings.opacity,
            divisions: 100,
            label: '${(settings.opacity * 100).round()}%',
            onChanged: adjustable
                ? (value) => wallpaperController.preview(opacity: value)
                : null,
            onChangeEnd: adjustable
                ? (_) => _perform(context, wallpaperController.savePreview())
                : null,
          ),
          const Divider(height: 16),
          Text('背景模糊度：${settings.blur.round()}'),
          Slider(
            key: const ValueKey('wallpaper-blur'),
            value: settings.blur,
            max: 20,
            divisions: 20,
            label: '${settings.blur.round()}',
            onChanged: adjustable
                ? (value) => wallpaperController.preview(blur: value)
                : null,
            onChangeEnd: adjustable
                ? (_) => _perform(context, wallpaperController.savePreview())
                : null,
          ),
          const Divider(height: 16),
          Text('消息卡透明度：${(settings.cardTransparency * 100).round()}%'),
          Slider(
            key: const ValueKey('wallpaper-card-transparency'),
            value: settings.cardTransparency,
            divisions: 100,
            label: '${(settings.cardTransparency * 100).round()}%',
            onChanged: adjustable
                ? (value) => wallpaperController.preview(cardTransparency: value)
                : null,
            onChangeEnd: adjustable
                ? (_) => _perform(context, wallpaperController.savePreview())
                : null,
          ),
        ],
      );
    },
  );
}
