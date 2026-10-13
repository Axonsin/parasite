import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class ThemeController extends ChangeNotifier {
  static const _channel = MethodChannel('com.rdcparasite.console/module');
  ThemeMode _mode = ThemeMode.system;
  bool _saving = false;

  ThemeMode get mode => _mode;
  bool get saving => _saving;

  Future<void> load() async {
    try {
      final value = await _channel.invokeMethod<String>('getThemeMode');
      _mode = ThemeMode.values.firstWhere(
        (mode) => mode.name == value,
        orElse: () => ThemeMode.system,
      );
    } catch (_) {
      // Keep the default mode; widget tests run without the channel.
    }
    notifyListeners();
  }

  /// Only publish a selection after it has been saved successfully.
  Future<bool> select(ThemeMode mode) async {
    if (_saving) return false;
    if (mode == _mode) return true;
    _saving = true;
    notifyListeners();
    try {
      await _channel.invokeMethod<void>('setThemeMode', {'mode': mode.name});
      _mode = mode;
      return true;
    } catch (_) {
      return false;
    } finally {
      _saving = false;
      notifyListeners();
    }
  }
}

final themeController = ThemeController();
