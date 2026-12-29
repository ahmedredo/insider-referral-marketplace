import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../i18n/i18n.dart';

/// Status tones shared with the web app (web/src/styles.scss): info / good / bad / warn / muted.
/// Always shown together with a text label, never colour alone.
enum Tone { info, good, bad, warn, muted }

/// The app's colours. Few on purpose: ink on a plain page, one soft surface, one accent (teal while job hunting,
/// indigo while referring), and yellow only for "your turn".
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.surface3,
    required this.text,
    required this.muted,
    required this.faint,
    required this.line,
    required this.lineStrong,
    required this.brand,
    required this.brandHover,
    required this.brandInk,
    required this.brandSoft,
    required this.brandSoftInk,
    required this.good,
    required this.goodSoft,
    required this.bad,
    required this.badSoft,
    required this.info,
    required this.infoSoft,
    required this.warn,
    required this.warnSoft,
    required this.star,
    required this.bubble,
    required this.bubbleMine,
    required this.bubblePlatform,
    required this.link2,
    required this.sun,
    required this.sunInk,
    required this.dot,
    required this.sheet,
  });

  final Color bg, surface, surface2, surface3, text, muted, faint, line, lineStrong;
  final Color brand, brandHover, brandInk, brandSoft, brandSoftInk;
  final Color good, goodSoft, bad, badSoft, info, infoSoft, warn, warnSoft, star;
  final Color bubble, bubbleMine, bubblePlatform;

  /// The second colour of a chain's links ([brand] is the first).
  final Color link2;

  /// "Your turn": the only yellow in the app, with its own ink.
  final Color sun, sunInk;

  /// The small "something new" dot.
  final Color dot;

  /// Bottom sheets and dialogs: a step above the page in the dark.
  final Color sheet;

  /// Muted chip background.
  Color get mutedSoft => surface2;

  static const light = AppColors(
    bg: Color(0xFFFFFFFF),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFF2F6F5),
    surface3: Color(0xFFE3EAE8),
    text: Color(0xFF14213D),
    muted: Color(0xFF5A687B),
    faint: Color(0xFF5F6D80),
    line: Color(0xFFE6ECEA),
    lineStrong: Color(0xFF82938F),
    brand: Color(0xFF006C62),
    brandHover: Color(0xFF00574F),
    brandInk: Color(0xFFFFFFFF),
    brandSoft: Color(0xFFDDF3EA),
    brandSoftInk: Color(0xFF006C62),
    good: Color(0xFF15713A),
    goodSoft: Color(0xFFE3F5EA),
    bad: Color(0xFFB42318),
    badSoft: Color(0xFFFDECEA),
    info: Color(0xFF1D4ED8),
    infoSoft: Color(0xFFE6EDFD),
    warn: Color(0xFF875000),
    warnSoft: Color(0xFFFFF3DC),
    star: Color(0xFFF5A524),
    bubble: Color(0xFFF2F6F5),
    bubbleMine: Color(0xFF006C62),
    bubblePlatform: Color(0xFFFFF3DC),
    link2: Color(0xFF5CC7A8),
    sun: Color(0xFFFFD066),
    sunInk: Color(0xFF3A2700),
    dot: Color(0xFFD63F12),
    sheet: Color(0xFFFFFFFF),
  );

  static const dark = AppColors(
    bg: Color(0xFF0E1A2B),
    surface: Color(0xFF0E1A2B),
    surface2: Color(0xFF182739),
    surface3: Color(0xFF223347),
    text: Color(0xFFF1F6F7),
    muted: Color(0xFFA9BAC6),
    faint: Color(0xFF9DAFBC),
    line: Color(0xFF223347),
    lineStrong: Color(0xFF6C8297),
    brand: Color(0xFF5FDDBD),
    brandHover: Color(0xFF80ECD6),
    brandInk: Color(0xFF04261F),
    brandSoft: Color(0xFF163B40),
    brandSoftInk: Color(0xFF5FDDBD),
    good: Color(0xFF4ADE80),
    goodSoft: Color(0xFF16363A),
    bad: Color(0xFFFF8F8A),
    badSoft: Color(0xFF3A2430),
    info: Color(0xFF8DB6FA),
    infoSoft: Color(0xFF1C2F4C),
    warn: Color(0xFFFBC64A),
    warnSoft: Color(0xFF352F2A),
    star: Color(0xFFFBBF24),
    bubble: Color(0xFF182739),
    bubbleMine: Color(0xFF5FDDBD),
    bubblePlatform: Color(0xFF352F2A),
    link2: Color(0xFFC9F7E6),
    sun: Color(0xFFFFD066),
    sunInk: Color(0xFF3A2700),
    dot: Color(0xFFFF7A50),
    sheet: Color(0xFF132135),
  );

  (Color fg, Color bg) tone(Tone t) => switch (t) {
    Tone.good => (good, goodSoft),
    Tone.bad => (bad, badSoft),
    Tone.info => (info, infoSoft),
    Tone.warn => (warn, warnSoft),
    Tone.muted => (muted, surface2),
  };

  /// Referring mode: the same tokens with an indigo accent instead of teal, so the two modes never look alike.
  static final referLight = light.copyWith(
    brand: const Color(0xFF4338B8),
    brandHover: const Color(0xFF352B9C),
    brandInk: const Color(0xFFFFFFFF),
    brandSoft: const Color(0xFFE9E7FF),
    brandSoftInk: const Color(0xFF4338B8),
    bubbleMine: const Color(0xFF4338B8),
    link2: const Color(0xFF958CF2),
  );

  static final referDark = dark.copyWith(
    brand: const Color(0xFFADA6FF),
    brandHover: const Color(0xFFC9C3FF),
    brandInk: const Color(0xFF17133F),
    brandSoft: const Color(0xFF262A55),
    brandSoftInk: const Color(0xFFADA6FF),
    bubbleMine: const Color(0xFFADA6FF),
    link2: const Color(0xFFE0DDFF),
  );

  @override
  AppColors copyWith({
    Color? brand,
    Color? brandHover,
    Color? brandInk,
    Color? brandSoft,
    Color? brandSoftInk,
    Color? bubbleMine,
    Color? link2,
  }) =>
      AppColors(
        bg: bg,
        surface: surface,
        surface2: surface2,
        surface3: surface3,
        text: text,
        muted: muted,
        faint: faint,
        line: line,
        lineStrong: lineStrong,
        brand: brand ?? this.brand,
        brandHover: brandHover ?? this.brandHover,
        brandInk: brandInk ?? this.brandInk,
        brandSoft: brandSoft ?? this.brandSoft,
        brandSoftInk: brandSoftInk ?? this.brandSoftInk,
        good: good,
        goodSoft: goodSoft,
        bad: bad,
        badSoft: badSoft,
        info: info,
        infoSoft: infoSoft,
        warn: warn,
        warnSoft: warnSoft,
        star: star,
        bubble: bubble,
        bubbleMine: bubbleMine ?? this.bubbleMine,
        bubblePlatform: bubblePlatform,
        link2: link2 ?? this.link2,
        sun: sun,
        sunInk: sunInk,
        dot: dot,
        sheet: sheet,
      );

  /// Colours glide between themes (light/dark, and the accent when the mode changes).
  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      bg: l(bg, other.bg),
      surface: l(surface, other.surface),
      surface2: l(surface2, other.surface2),
      surface3: l(surface3, other.surface3),
      text: l(text, other.text),
      muted: l(muted, other.muted),
      faint: l(faint, other.faint),
      line: l(line, other.line),
      lineStrong: l(lineStrong, other.lineStrong),
      brand: l(brand, other.brand),
      brandHover: l(brandHover, other.brandHover),
      brandInk: l(brandInk, other.brandInk),
      brandSoft: l(brandSoft, other.brandSoft),
      brandSoftInk: l(brandSoftInk, other.brandSoftInk),
      good: l(good, other.good),
      goodSoft: l(goodSoft, other.goodSoft),
      bad: l(bad, other.bad),
      badSoft: l(badSoft, other.badSoft),
      info: l(info, other.info),
      infoSoft: l(infoSoft, other.infoSoft),
      warn: l(warn, other.warn),
      warnSoft: l(warnSoft, other.warnSoft),
      star: l(star, other.star),
      bubble: l(bubble, other.bubble),
      bubbleMine: l(bubbleMine, other.bubbleMine),
      bubblePlatform: l(bubblePlatform, other.bubblePlatform),
      link2: l(link2, other.link2),
      sun: l(sun, other.sun),
      sunInk: l(sunInk, other.sunInk),
      dot: l(dot, other.dot),
      sheet: l(sheet, other.sheet),
    );
  }
}

extension AppColorsX on BuildContext {
  AppColors get colors => Theme.of(this).extension<AppColors>()!;
}

/// Space between the page's edge and its content.
const pagePadding = 24.0;

/// Shared radii for controls, soft blocks, and modal surfaces.
abstract final class AppRadius {
  static const sm = BorderRadius.all(Radius.circular(16));
  static const md = BorderRadius.all(Radius.circular(20));
  static const lg = BorderRadius.all(Radius.circular(24));
}

/// Alexandria (Latin and Arabic) for headings, names and prices; IBM Plex Sans for everything that is read, with its
/// Arabic sister in Arabic. Applied after the sizes and weights are set, so each style loads its own real weight.
/// Arabic letters join, so any letter spacing would break words apart: it is zero in every Arabic style.
TextTheme _faces(TextTheme t, Lang lang, bool fonts) {
  final ar = lang == Lang.ar;
  TextStyle? head(TextStyle? s) {
    final spaced = ar ? s?.copyWith(letterSpacing: 0) : s;
    return fonts && spaced != null ? GoogleFonts.alexandria(textStyle: spaced) : spaced;
  }

  TextStyle? body(TextStyle? s) {
    final plain = s?.copyWith(letterSpacing: 0);
    if (!fonts || plain == null) return plain;
    return ar ? GoogleFonts.ibmPlexSansArabic(textStyle: plain) : GoogleFonts.ibmPlexSans(textStyle: plain);
  }

  return TextTheme(
    displayLarge: head(t.displayLarge),
    displayMedium: head(t.displayMedium),
    displaySmall: head(t.displaySmall),
    headlineLarge: head(t.headlineLarge),
    headlineMedium: head(t.headlineMedium),
    headlineSmall: head(t.headlineSmall),
    titleLarge: head(t.titleLarge),
    titleMedium: head(t.titleMedium),
    titleSmall: head(t.titleSmall),
    bodyLarge: body(t.bodyLarge),
    bodyMedium: body(t.bodyMedium),
    bodySmall: body(t.bodySmall),
    labelLarge: body(t.labelLarge),
    labelMedium: body(t.labelMedium),
    labelSmall: body(t.labelSmall),
  );
}

/// Material 3 theme built from [AppColors]. [fonts] is off in tests (no network).
/// [referring]: the referring mode's indigo accent instead of teal.
ThemeData buildTheme(Brightness brightness, {Lang lang = Lang.en, bool fonts = true, bool referring = false}) {
  final dark = brightness == Brightness.dark;
  final c = referring ? (dark ? AppColors.referDark : AppColors.referLight) : (dark ? AppColors.dark : AppColors.light);

  final scheme = ColorScheme(
    brightness: brightness,
    primary: c.brand,
    onPrimary: c.brandInk,
    primaryContainer: c.brandSoft,
    onPrimaryContainer: c.brandSoftInk,
    secondary: c.brand,
    onSecondary: c.brandInk,
    secondaryContainer: c.brandSoft,
    onSecondaryContainer: c.brandSoftInk,
    tertiary: c.info,
    onTertiary: dark ? c.bg : Colors.white,
    error: c.bad,
    onError: Colors.white,
    errorContainer: c.badSoft,
    onErrorContainer: c.bad,
    surface: c.surface,
    onSurface: c.text,
    onSurfaceVariant: c.muted,
    surfaceContainerLowest: c.surface,
    surfaceContainerLow: c.surface,
    surfaceContainer: c.surface2,
    surfaceContainerHigh: c.surface2,
    surfaceContainerHighest: c.surface3,
    outline: c.lineStrong,
    outlineVariant: c.line,
    shadow: Colors.black,
    scrim: Colors.black,
    inverseSurface: c.text,
    onInverseSurface: c.bg,
    inversePrimary: c.brandSoftInk,
    surfaceTint: Colors.transparent,
  );

  final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: brightness);
  final plain = base.textTheme.apply(bodyColor: c.text, displayColor: c.text);
  TextStyle? size(TextStyle? s, double px, FontWeight w, {double height = 1.45, double spacing = 0, Color? color}) =>
      s?.copyWith(fontSize: px, fontWeight: w, height: height, letterSpacing: px * spacing, color: color);
  final text = _faces(
    plain.copyWith(
      headlineMedium: size(plain.headlineMedium, 31, FontWeight.w600, height: 1.2, spacing: -.025), // a tab's name
      headlineSmall: size(plain.headlineSmall, 27, FontWeight.w600, height: 1.28, spacing: -.025), // a page's name
      titleLarge: size(plain.titleLarge, 20, FontWeight.w600, height: 1.35, spacing: -.02),
      titleMedium: size(plain.titleMedium, 16.5, FontWeight.w500, height: 1.35, spacing: -.015), // names in lists
      titleSmall: size(plain.titleSmall, 15, FontWeight.w500, height: 1.4, spacing: -.01),
      bodyLarge: size(plain.bodyLarge, 16, FontWeight.w400, height: 1.5),
      bodyMedium: size(plain.bodyMedium, 15, FontWeight.w400, height: 1.5),
      bodySmall: size(plain.bodySmall, 14, FontWeight.w400, color: c.muted),
      labelLarge: size(plain.labelLarge, 15.5, FontWeight.w600, height: 1.35), // buttons, links, values
      labelMedium: size(plain.labelMedium, 13, FontWeight.w600, height: 1.35),
      labelSmall: size(plain.labelSmall, 12, FontWeight.w500, height: 1.35),
    ),
    lang,
    fonts,
  );

  OutlineInputBorder field(Color color, [double width = 1]) => OutlineInputBorder(
    borderRadius: AppRadius.sm,
    borderSide: BorderSide(color: color, width: width),
  );
  const buttonSize = Size(64, 54);
  const buttonPadding = EdgeInsets.symmetric(horizontal: 20, vertical: 14);

  return base.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: c.bg,
    canvasColor: c.bg,
    dividerColor: c.line,
    dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
    extensions: [c],
    appBarTheme: AppBarTheme(
      // part of the page: no bar, no line
      backgroundColor: c.bg,
      foregroundColor: c.text,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge?.copyWith(fontSize: 18, color: c.text),
      iconTheme: IconThemeData(color: c.text),
      actionsIconTheme: IconThemeData(color: c.text),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      // a soft block, never an outlined box
      color: c.surface2,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.md),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: c.brand,
      textColor: c.text,
      titleTextStyle: text.titleSmall?.copyWith(color: c.text),
      subtitleTextStyle: text.bodySmall,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surface,
      isDense: false,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      hintStyle: TextStyle(color: c.faint),
      labelStyle: TextStyle(color: c.muted),
      floatingLabelStyle: TextStyle(color: c.brand, fontWeight: FontWeight.w600),
      helperStyle: TextStyle(color: c.muted),
      border: field(c.lineStrong),
      enabledBorder: field(c.lineStrong),
      focusedBorder: field(c.brand, 2),
      errorBorder: field(c.bad),
      focusedErrorBorder: field(c.bad, 2),
      disabledBorder: field(c.line),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.brand,
        foregroundColor: c.brandInk,
        disabledBackgroundColor: c.surface3,
        disabledForegroundColor: c.muted,
        minimumSize: buttonSize,
        padding: buttonPadding,
        textStyle: text.labelLarge,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.sm),
      ),
    ),
    // for a choice that needs an edge (Google); the usual second button is a plain text button
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        backgroundColor: c.surface,
        foregroundColor: c.text,
        side: BorderSide(color: c.lineStrong),
        minimumSize: buttonSize,
        padding: buttonPadding,
        textStyle: text.labelLarge,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.sm),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.brand,
        minimumSize: const Size(48, 48),
        textStyle: text.labelLarge,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.sm),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: c.text,
        minimumSize: const Size(48, 48),
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.sm),
      ),
    ),
    // a soft field, no line until it is used
    searchBarTheme: SearchBarThemeData(
      elevation: const WidgetStatePropertyAll(0),
      backgroundColor: WidgetStatePropertyAll(c.surface2),
      surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
      side: WidgetStateProperty.resolveWith(
        (s) => BorderSide(color: s.contains(WidgetState.focused) ? c.brand : Colors.transparent, width: 1.5),
      ),
      shape: const WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: AppRadius.sm)),
      constraints: const BoxConstraints(minHeight: 54),
      hintStyle: WidgetStatePropertyAll(text.bodyLarge?.copyWith(color: c.faint)),
      textStyle: WidgetStatePropertyAll(text.bodyLarge?.copyWith(color: c.text)),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: c.surface2,
      selectedColor: c.brandSoft,
      side: BorderSide.none,
      labelStyle: text.labelMedium?.copyWith(fontSize: 14, color: c.text),
      secondaryLabelStyle: text.labelMedium?.copyWith(fontSize: 14, color: c.brandSoftInk),
      checkmarkColor: c.brandSoftInk,
      shape: const StadiumBorder(),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.brand : null),
      checkColor: WidgetStatePropertyAll(c.brandInk),
      side: BorderSide(color: c.lineStrong, width: 1.5),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.brand : c.lineStrong),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.brandInk : c.faint),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.brand : c.surface3),
      trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.brand : c.lineStrong),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        backgroundColor: c.surface2,
        foregroundColor: c.muted,
        selectedBackgroundColor: c.brand,
        selectedForegroundColor: c.brandInk,
        side: BorderSide.none,
        textStyle: text.labelLarge,
        minimumSize: const Size(48, 50),
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.sm),
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.brand,
      linearTrackColor: c.surface3,
      circularTrackColor: Colors.transparent,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      showDragHandle: true,
      backgroundColor: c.sheet,
      surfaceTintColor: Colors.transparent,
      dragHandleColor: c.lineStrong,
      modalBarrierColor: dark ? Colors.black.withValues(alpha: .6) : const Color(0x80101828),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.sheet,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.lg),
    ),
    // web toasts: inverted (text colour background), errors in --bad
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: c.text,
      contentTextStyle: text.bodyMedium?.copyWith(color: c.bg, fontWeight: FontWeight.w500),
      actionTextColor: dark ? c.brand : c.brandSoft,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.sm),
    ),
    // outline icons; the open tab is a filled icon and a bold word in the accent colour
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.bg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 72,
      indicatorColor: Colors.transparent,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(color: s.contains(WidgetState.selected) ? c.brand : c.muted, size: 26),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => (s.contains(WidgetState.selected) ? text.labelMedium : text.labelSmall)?.copyWith(
          fontSize: 13,
          color: s.contains(WidgetState.selected) ? c.brand : c.muted,
        ),
      ),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: c.brandSoftInk,
      unselectedLabelColor: c.muted,
      indicatorColor: c.brand,
      dividerColor: c.line,
      labelStyle: text.labelLarge,
    ),
    badgeTheme: BadgeThemeData(backgroundColor: c.dot, textColor: dark ? c.bg : Colors.white, smallSize: 9),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: c.text, borderRadius: const BorderRadius.all(Radius.circular(10))),
      textStyle: text.labelMedium?.copyWith(color: c.bg),
    ),
  );
}
