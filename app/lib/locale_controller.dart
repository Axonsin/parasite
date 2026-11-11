import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'l10n/app_localizations.dart';

/// App language choices, in display order: English, Chinese, Japanese, follow system.
const List<String> kLocaleChoices = <String>['en', 'zh', 'ja', 'system'];

/// Language preference persisted by the Android side in the `appearance` shared preferences
/// (same store as the theme mode), so both sides read one source of truth.
class LocaleController extends ChangeNotifier with WidgetsBindingObserver {
  static const _channel = MethodChannel('com.rdcparasite.console/module');
  static const Locale _fallback = Locale('en');

  String _choice = 'en';
  Locale _locale = _fallback;
  AppLocalizations _l10n = lookupAppLocalizations(_fallback);
  bool _saving = false;
  bool _observing = false;

  /// The persisted preference: `en`, `zh`, `ja` or `system`.
  String get choice => _choice;

  /// The concrete locale used by [MaterialApp.locale]; `system` is already resolved.
  Locale get locale => _locale;

  /// Localized strings for code that has no [BuildContext] (app state messages, models, the
  /// debug preview banner). Widgets should keep using `AppLocalizations.of(context)`.
  AppLocalizations get l10n => _l10n;

  bool get saving => _saving;

  /// Labels for the four choices, in [kLocaleChoices] order. The three languages are written in
  /// their own script so a user can always find their language; only "follow system" is localized.
  List<({String value, String label})> optionLabels() => [
    (value: 'en', label: 'English'),
    (value: 'zh', label: '中文'),
    (value: 'ja', label: '日本語'),
    (value: 'system', label: _l10n.localeOptionSystem),
  ];

  /// Resolves a stored choice to a locale. `system` takes the first device locale whose language is
  /// Chinese or Japanese and otherwise falls back to English, so an unsupported device language
  /// never leaves the app blank.
  static Locale resolve(String choice, Iterable<Locale> systemLocales) {
    switch (choice) {
      case 'zh':
        return const Locale('zh');
      case 'ja':
        return const Locale('ja');
      case 'en':
        return _fallback;
    }
    for (final locale in systemLocales) {
      if (locale.languageCode == 'zh') return const Locale('zh');
      if (locale.languageCode == 'ja') return const Locale('ja');
    }
    return _fallback;
  }

  Future<void> load() async {
    try {
      final value = await _channel.invokeMethod<String>('getLanguage');
      if (kLocaleChoices.contains(value)) _choice = value!;
    } catch (_) {
      // Keep the default (English); widget tests run without the channel.
    }
    _applyChoice();
    _startObserving();
  }

  /// Only publish a selection after it has been saved successfully.
  Future<bool> select(String value) async {
    if (!kLocaleChoices.contains(value)) return false;
    if (_saving) return false;
    if (value == _choice) return true;
    _saving = true;
    notifyListeners();
    try {
      await _channel.invokeMethod<void>('setLanguage', {'language': value});
      _choice = value;
      _applyChoice();
      return true;
    } catch (_) {
      return false;
    } finally {
      _saving = false;
      notifyListeners();
    }
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    if (_choice != 'system') return;
    final resolved = resolve(_choice, locales ?? _systemLocales());
    if (resolved == _locale) return;
    _locale = resolved;
    _l10n = lookupAppLocalizations(resolved);
    notifyListeners();
  }

  /// Device locales, or none before the binding exists (plain unit tests).
  static List<Locale> _systemLocales() {
    try {
      return WidgetsBinding.instance.platformDispatcher.locales;
    } catch (_) {
      return const <Locale>[];
    }
  }

  void _applyChoice() {
    _locale = resolve(_choice, _systemLocales());
    _l10n = lookupAppLocalizations(_locale);
    notifyListeners();
  }

  void _startObserving() {
    if (_observing) return;
    _observing = true;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    if (_observing) {
      WidgetsBinding.instance.removeObserver(this);
      _observing = false;
    }
    super.dispose();
  }

  /// Test hook: adopt a choice without touching the platform channel.
  @visibleForTesting
  void debugSetChoice(String value) {
    _choice = kLocaleChoices.contains(value) ? value : 'en';
    _applyChoice();
  }
}

final localeController = LocaleController();
