import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../i18n/i18n.dart';

/// Status tones shared with the web app (styles.scss): info / good / bad / muted.
/// Always shown together with a text label, never colour alone.
enum Tone { info, good, bad, muted }

@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.good,
    required this.goodSoft,
    required this.bad,
    required this.badSoft,
    required this.info,
    required this.infoSoft,
    required this.muted,
    required this.mutedSoft,
  });

  final Color good, goodSoft, bad, badSoft, info, infoSoft, muted, mutedSoft;

  static const light = AppColors(
    good: Color(0xFF1C7C43),
    goodSoft: Color(0xFFE4F4EA),
    bad: Color(0xFFB3261E),
    badSoft: Color(0xFFFBE9E7),
    info: Color(0xFF24589E),
    infoSoft: Color(0xFFE6EEF9),
    muted: Color(0xFF5D6472),
    mutedSoft: Color(0xFFEEF0F3),
  );

  // Lighter inks on dark, tinted surfaces: all pairs keep AA contrast.
  static const dark = AppColors(
    good: Color(0xFF7FD6A0),
    goodSoft: Color(0xFF173A26),
    bad: Color(0xFFFFB4AB),
    badSoft: Color(0xFF4A1F1B),
    info: Color(0xFFA8C8FF),
    infoSoft: Color(0xFF1C3354),
    muted: Color(0xFFB8BEC9),
    mutedSoft: Color(0xFF2B2F36),
  );

  (Color fg, Color bg) tone(Tone t) => switch (t) {
    Tone.good => (good, goodSoft),
    Tone.bad => (bad, badSoft),
    Tone.info => (info, infoSoft),
    Tone.muted => (muted, mutedSoft),
  };

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) => t < .5 ? this : (other as AppColors? ?? this);
}

extension AppColorsX on BuildContext {
  AppColors get colors => Theme.of(this).extension<AppColors>()!;
}

const brand = Color(0xFF0F6B5C);

/// Material 3 theme. Cairo for Arabic, Inter for Latin. [fonts] is off in tests (no network).
ThemeData buildTheme(Brightness brightness, Lang lang, {bool fonts = true}) {
  final dark = brightness == Brightness.dark;
  var scheme = ColorScheme.fromSeed(seedColor: brand, brightness: brightness);
  if (!dark) scheme = scheme.copyWith(primary: brand, onPrimary: Colors.white);

  final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: brightness);
  final textTheme = !fonts
      ? base.textTheme
      : (lang == Lang.ar ? GoogleFonts.cairoTextTheme(base.textTheme) : GoogleFonts.interTextTheme(base.textTheme));

  const radius = BorderRadius.all(Radius.circular(12));
  return base.copyWith(
    textTheme: textTheme,
    scaffoldBackgroundColor: dark ? const Color(0xFF111316) : const Color(0xFFF6F7F9),
    extensions: [dark ? AppColors.dark : AppColors.light],
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: dark ? const Color(0xFF1A1D21) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: dark ? const Color(0xFF2B2F36) : const Color(0xFFE3E6EB)),
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder(borderRadius: radius)),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: const RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: const RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(minimumSize: const Size(48, 48))),
    bottomSheetTheme: const BottomSheetThemeData(showDragHandle: true),
    navigationBarTheme: NavigationBarThemeData(
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      indicatorColor: scheme.primaryContainer,
    ),
  );
}
