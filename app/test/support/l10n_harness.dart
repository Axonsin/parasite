import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parasite_console/l10n/app_localizations.dart';
import 'package:parasite_console/locale_controller.dart';

/// The locale the existing copy assertions are written in.
const Locale zhLocale = Locale('zh');

/// Pins the app-wide locale controller: used by code without a [BuildContext] (app state
/// messages, models) and by [`ConsoleApp`] when it builds its own `MaterialApp`.
void pinLocale(String choice) {
  localeController.debugSetChoice(choice);
  addTearDown(() => localeController.debugSetChoice('en'));
}

/// A `MaterialApp` wired with the app's localization delegates, pinned to [locale] (Chinese by
/// default, because the suite asserts the original copy).
Widget localizedApp(
  Widget home, {
  Locale locale = zhLocale,
  ThemeData? theme,
  TransitionBuilder? builder,
}) => MaterialApp(
  locale: locale,
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  theme: theme,
  builder: builder,
  home: home,
);
