import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

@immutable
class WallpaperSettings {
  const WallpaperSettings({
    this.enabled = false,
    this.path,
    this.opacity = 0.6,
    this.blur = 0,
    this.cardTransparency = 0.12,
  });

  final bool enabled;
  final String? path;
  final double opacity;
  final double blur;
  final double cardTransparency;

  /// fromMap validated the file at load time; a later deletion is handled by the
  /// scaffold's image errorBuilder, so this must not stat on every build.
  bool get available => path != null;
  bool get visible => enabled && available && opacity > 0;

  WallpaperSettings copyWith({bool? enabled, double? opacity, double? blur, double? cardTransparency}) =>
      WallpaperSettings(
        enabled: enabled ?? this.enabled,
        path: path,
        opacity: opacity ?? this.opacity,
        blur: blur ?? this.blur,
        cardTransparency: cardTransparency ?? this.cardTransparency,
      );

  factory WallpaperSettings.fromMap(Map<Object?, Object?> map) {
    double number(String key, double fallback, double max) {
      final value = map[key];
      return value is num && value.isFinite
          ? value.toDouble().clamp(0, max)
          : fallback;
    }

    final path = map['path'] is String ? map['path'] as String : null;
    final available = path != null && File(path).existsSync();
    return WallpaperSettings(
      enabled: available && map['enabled'] == true,
      path: available ? path : null,
      opacity: number('opacity', 0.6, 1),
      blur: number('blur', 0, 20),
      cardTransparency: number('cardTransparency', 0.12, 1),
    );
  }

  Map<String, Object> get parameters => {
    'enabled': enabled,
    'opacity': opacity,
    'blur': blur,
    'cardTransparency': cardTransparency,
  };
}

class WallpaperController extends ChangeNotifier {
  static const _channel = MethodChannel('com.rdcparasite.console/module');
  WallpaperSettings _settings = const WallpaperSettings();
  WallpaperSettings _saved = const WallpaperSettings();
  bool _busy = false;

  WallpaperSettings get settings => _settings;
  bool get busy => _busy;

  Future<void> load() async {
    try {
      final result = await _channel.invokeMapMethod<Object?, Object?>(
        'getWallpaperSettings',
      );
      _settings = WallpaperSettings.fromMap(result ?? {});
    } catch (_) {
      // Keep the defaults; widget tests run without the channel.
    }
    _saved = _settings;
    notifyListeners();
  }

  Future<bool> _change(String method, [Object? arguments]) async {
    if (_busy) return false;
    _busy = true;
    notifyListeners();
    try {
      final result = await _channel.invokeMapMethod<Object?, Object?>(
        method,
        arguments,
      );
      // A cancelled picker returns null and keeps the current selection.
      if (result != null) {
        _settings = WallpaperSettings.fromMap(result);
        _saved = _settings;
      }
      return true;
    } catch (_) {
      _settings = _saved;
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<bool> pick() => _change('pickWallpaper');
  Future<bool> reset() => _change('resetWallpaper');
  Future<bool> setEnabled(bool enabled) => enabled && !_settings.available
      ? pick()
      : _change(
          'setWallpaperSettings',
          _settings.copyWith(enabled: enabled).parameters,
        );

  void preview({double? opacity, double? blur, double? cardTransparency}) {
    if (_busy) return;
    _settings = _settings.copyWith(
      opacity: opacity?.clamp(0, 1),
      blur: blur?.clamp(0, 20),
      cardTransparency: cardTransparency?.clamp(0, 1),
    );
    notifyListeners();
  }

  Future<bool> savePreview() =>
      _change('setWallpaperSettings', _settings.parameters);
}

final wallpaperController = WallpaperController();
