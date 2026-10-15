import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// Design tokens and the app's ThemeData.
///
/// Everything visual funnels through here so pages stop inventing their own
/// numbers: the pages were previously a wall of literal 12s and 16s, which is
/// most of why the app read as unstyled Material defaults.

// ---------------------------------------------------------------- spacing

/// 4pt spacing ramp. Use these instead of literal paddings.
abstract final class Space {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;

  /// Page-level horizontal/vertical inset.
  static const double page = 16;

  /// Trailing spacer that keeps the last card clear of the nav bar.
  static const double pageBottom = 88;
}

// ---------------------------------------------------------------- radii

abstract final class Radii {
  /// Standard content card.
  static const double card = 16;

  /// Outer shell of a grouped section (settings).
  static const double section = 20;

  /// Thumbnails and inline images.
  static const double thumb = 10;

  /// Buttons, inputs, inner tiles.
  static const double control = 12;

  /// Sheets, dialogs, and anything that floats above the page.
  static const double sheet = 24;

  /// Fully rounded: chips, pills, the status badge.
  static const double pill = 999;

  static BorderRadius get cardBorder => BorderRadius.circular(card);
  static BorderRadius get sectionBorder => BorderRadius.circular(section);
  static BorderRadius get thumbBorder => BorderRadius.circular(thumb);
  static BorderRadius get controlBorder => BorderRadius.circular(control);
  static BorderRadius get sheetBorder => BorderRadius.circular(sheet);
}

// ---------------------------------------------------------------- motion

/// Shared durations and curves.
///
/// Every primitive in `motion.dart` reads these, and every one of them collapses
/// to [Duration.zero] when the platform asks for reduced motion.
abstract final class Motion {
  static const Duration fast = Duration(milliseconds: 120);
  static const Duration base = Duration(milliseconds: 200);
  static const Duration slow = Duration(milliseconds: 320);

  /// Per-item delay in a staggered entrance.
  static const Duration stagger = Duration(milliseconds: 40);

  /// Cap on the stagger ramp: past this many items the delay stops growing, so a
  /// long list never turns into a multi-second entrance.
  static const int staggerLimit = 6;

  /// Standard decelerating curve for anything entering the screen.
  static const Curve standard = Curves.easeOutCubic;

  /// Material 3 emphasized-decelerate, for larger surfaces.
  static const Curve emphasized = Cubic(0.05, 0.7, 0.1, 1);

  /// Playful overshoot for press-release and badge pops.
  static const Curve overshoot = Curves.easeOutBack;

  /// Hold before chrome that would otherwise land on top of an in-flight
  /// transition fades in (the capture preview's close button and filename bar).
  static const Duration chromeDelay = Duration(milliseconds: 100);

  /// Resolves a duration against the platform's reduce-motion setting.
  static Duration resolve(BuildContext context, Duration duration) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;

  /// Per-index delay for a staggered entrance, clamped by [staggerLimit].
  static Duration delayFor(BuildContext context, int index) {
    if (MediaQuery.disableAnimationsOf(context)) return Duration.zero;
    final capped = index.clamp(0, staggerLimit);
    return Duration(milliseconds: stagger.inMilliseconds * capped);
  }
}

// ---------------------------------------------------------------- theme

/// Seed colors, kept from the original build so the accent identity is unchanged.
const _seedLight = Color(0xFF4A6CF7);
const _seedDark = Color(0xFF7D95FF);

/// Builds the light or dark theme from one shared set of tokens.
ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: dark ? _seedDark : _seedLight,
    brightness: brightness,
  );

  // The wallpaper layer reads `cardTheme.color` and lowers its alpha in place
  // (wallpaper_scaffold.dart), and a widget test asserts that alpha. So the card
  // color has to be set explicitly here rather than left to the M3 default.
  final cardColor = dark ? const Color(0xFF1B1E24) : scheme.surface;

  final base = ThemeData(colorScheme: scheme, useMaterial3: true);
  final text = _textTheme(base.textTheme, scheme);

  return base.copyWith(
    textTheme: text,
    primaryTextTheme: text,
    scaffoldBackgroundColor: dark
        ? const Color(0xFF111318)
        : const Color(0xFFF5F6FA),

    cardTheme: CardThemeData(
      color: cardColor,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: Radii.cardBorder,
        side: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: dark ? 0.35 : 0.6),
        ),
      ),
    ),

    appBarTheme: AppBarTheme(
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: text.titleLarge,
      toolbarHeight: 56,
    ),

    navigationBarTheme: NavigationBarThemeData(
      height: 68,
      elevation: 0,
      backgroundColor: dark
          ? const Color(0xFF171A20)
          : scheme.surface.withValues(alpha: 0.96),
      surfaceTintColor: Colors.transparent,
      indicatorColor: scheme.primary.withValues(alpha: dark ? 0.26 : 0.16),
      indicatorShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? text.labelMedium?.copyWith(
                color: scheme.onSurface,
                fontWeight: FontWeight.w600,
              )
            : text.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 24,
          color: states.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.onSurfaceVariant,
        ),
      ),
    ),

    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: Space.lg),
        shape: RoundedRectangleBorder(borderRadius: Radii.controlBorder),
        textStyle: text.labelLarge,
        elevation: 0,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: Space.lg),
        shape: RoundedRectangleBorder(borderRadius: Radii.controlBorder),
        textStyle: text.labelLarge,
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: Space.md),
        shape: RoundedRectangleBorder(borderRadius: Radii.controlBorder),
        textStyle: text.labelLarge,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(40, 40),
        shape: RoundedRectangleBorder(borderRadius: Radii.controlBorder),
      ),
    ),

    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: scheme.surfaceContainerHighest.withValues(alpha: dark ? 0.5 : 0.5),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: Space.md,
        vertical: Space.md,
      ),
      border: OutlineInputBorder(
        borderRadius: Radii.controlBorder,
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: Radii.controlBorder,
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: Radii.controlBorder,
        borderSide: BorderSide(color: scheme.primary, width: 1.6),
      ),
      hintStyle: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
      labelStyle: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
    ),

    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.xs),
      shape: RoundedRectangleBorder(borderRadius: Radii.controlBorder),
      titleTextStyle: text.bodyLarge,
      subtitleTextStyle: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
      dense: false,
    ),

    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant.withValues(alpha: dark ? 0.4 : 0.7),
      thickness: 1,
      space: 1,
    ),

    switchTheme: SwitchThemeData(
      thumbIcon: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? const Icon(Icons.check, size: 16)
            : null,
      ),
    ),

    sliderTheme: SliderThemeData(
      trackHeight: 4,
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 9),
    ),

    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.pill)),
      side: BorderSide(color: scheme.outlineVariant),
      labelStyle: text.labelMedium,
      padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 0),
    ),

    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      insetPadding: const EdgeInsets.all(Space.lg),
      shape: RoundedRectangleBorder(borderRadius: Radii.controlBorder),
      contentTextStyle: text.bodyMedium?.copyWith(color: scheme.onInverseSurface),
    ),

    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: Radii.sheetBorder),
      titleTextStyle: text.titleLarge,
      contentTextStyle: text.bodyMedium,
      elevation: 0,
      backgroundColor: dark ? const Color(0xFF1E2128) : scheme.surface,
    ),

    bottomSheetTheme: BottomSheetThemeData(
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.sheet)),
      ),
      showDragHandle: true,
      elevation: 0,
      backgroundColor: dark ? const Color(0xFF1B1E24) : scheme.surface,
      dragHandleColor: scheme.outlineVariant,
    ),

    popupMenuTheme: PopupMenuThemeData(
      shape: RoundedRectangleBorder(borderRadius: Radii.controlBorder),
      elevation: 2,
      color: dark ? const Color(0xFF23272F) : scheme.surfaceContainerLow,
      textStyle: text.bodyMedium,
    ),

    expansionTileTheme: ExpansionTileThemeData(
      shape: RoundedRectangleBorder(borderRadius: Radii.cardBorder),
      collapsedShape: RoundedRectangleBorder(borderRadius: Radii.cardBorder),
      iconColor: scheme.onSurfaceVariant,
      collapsedIconColor: scheme.onSurfaceVariant,
      textColor: scheme.onSurface,
      collapsedTextColor: scheme.onSurface,
      tilePadding: const EdgeInsets.symmetric(horizontal: Space.lg),
      childrenPadding: EdgeInsets.zero,
    ),

    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: scheme.inverseSurface,
        borderRadius: BorderRadius.circular(Radii.control),
      ),
      textStyle: text.bodySmall?.copyWith(color: scheme.onInverseSurface),
    ),

    progressIndicatorTheme: ProgressIndicatorThemeData(
      linearMinHeight: 4,
      linearTrackColor: scheme.surfaceContainerHighest,
      circularTrackColor: Colors.transparent,
    ),
  );
}

/// A tighter type ramp than the M3 default: the stock letter spacing and line
/// heights read loose at these sizes, especially with CJK text mixed in.
TextTheme _textTheme(TextTheme base, ColorScheme scheme) {
  return base
      .copyWith(
        headlineSmall: base.headlineSmall?.copyWith(
          fontSize: 22,
          height: 1.25,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
        titleLarge: base.titleLarge?.copyWith(
          fontSize: 19,
          height: 1.25,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
        ),
        titleMedium: base.titleMedium?.copyWith(
          fontSize: 15.5,
          height: 1.3,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
        ),
        titleSmall: base.titleSmall?.copyWith(
          fontSize: 13.5,
          height: 1.3,
          fontWeight: FontWeight.w600,
        ),
        bodyLarge: base.bodyLarge?.copyWith(
          fontSize: 15,
          height: 1.4,
          letterSpacing: 0,
        ),
        bodyMedium: base.bodyMedium?.copyWith(
          fontSize: 13.5,
          height: 1.4,
          letterSpacing: 0,
        ),
        bodySmall: base.bodySmall?.copyWith(
          fontSize: 12,
          height: 1.35,
          letterSpacing: 0,
          color: scheme.onSurfaceVariant,
        ),
        labelLarge: base.labelLarge?.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
        ),
        labelMedium: base.labelMedium?.copyWith(
          fontSize: 11.5,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.1,
        ),
        labelSmall: base.labelSmall?.copyWith(
          fontSize: 10.5,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.2,
        ),
      )
      .apply(
        bodyColor: scheme.onSurface,
        displayColor: scheme.onSurface,
      );
}

/// Mixes two colors by [t] with correct alpha handling.
Color mix(Color a, Color b, double t) =>
    Color.lerp(a, b, t)!;

/// A hairline border matching the theme's dividers, for custom containers.
Border hairline(BuildContext context) => Border.all(
  color: Theme.of(context).colorScheme.outlineVariant,
);

// ---------------------------------------------------------------- overlays

/// The dimming gradient behind the full-bleed navigator overlays (the capture
/// preview and the activity picker).
///
/// Deliberately not derived from the color scheme: these sit above the page
/// wallpaper, so they have to stay dark in both light and dark mode for
/// white overlay content to stay legible.
const List<Color> overlayBackdropColors = [
  Color(0xD91C1E23),
  Color(0xEB08090C),
  Color(0xF2121418),
];

/// Foreground for text drawn on [overlayBackdropColors].
const Color overlayForeground = Color(0xFFD5D7DD);

/// The scrim itself, for the two overlays above.
BoxDecoration overlayBackdrop() => const BoxDecoration(
  gradient: LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: overlayBackdropColors,
  ),
);

/// Kept so callers that only need the value have a non-context path.
double lerpRadius(double a, double b, double t) => lerpDouble(a, b, t)!;
