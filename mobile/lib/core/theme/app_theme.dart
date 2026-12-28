import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../i18n/i18n.dart';

/// Status tones shared with the web app (web/src/styles.scss): info / good / bad / warn / muted.
/// Always shown together with a text label, never colour alone.
enum Tone { info, good, bad, warn, muted }

/// The web app's design tokens (web/src/styles.scss `:root` and `dark-tokens`), one to one, so the
/// mobile app looks like the website in light and dark mode.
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
  });

  final Color bg, surface, surface2, surface3, text, muted, faint, line, lineStrong;
  final Color brand, brandHover, brandInk, brandSoft, brandSoftInk;
  final Color good, goodSoft, bad, badSoft, info, infoSoft, warn, warnSoft, star;
  final Color bubble, bubbleMine, bubblePlatform;

  /// Muted chip background (web: `.badge[data-tone='muted']` uses --surface-2).
  Color get mutedSoft => surface2;

  static const light = AppColors(
    bg: Color(0xFFF4F6F9),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFF0F2F6),
    surface3: Color(0xFFE7EAF0),
    text: Color(0xFF111827),
    muted: Color(0xFF5B6475),
    faint: Color(0xFF8A93A3),
    line: Color(0xFFE3E7EE),
    lineStrong: Color(0xFFCFD5DF),
    brand: Color(0xFF0F766E),
    brandHover: Color(0xFF0B5F58),
    brandInk: Color(0xFFFFFFFF),
    brandSoft: Color(0xFFE3F3F0),
    brandSoftInk: Color(0xFF0B5F58),
    good: Color(0xFF15803D),
    goodSoft: Color(0xFFE3F5EA),
    bad: Color(0xFFB42318),
    badSoft: Color(0xFFFDECEA),
    info: Color(0xFF1D4ED8),
    infoSoft: Color(0xFFE6EDFD),
    warn: Color(0xFF9A5B00),
    warnSoft: Color(0xFFFFF3DC),
    star: Color(0xFFF5A524),
    bubble: Color(0xFFEEF1F5),
    bubbleMine: Color(0xFFDCEFEB),
    bubblePlatform: Color(0xFFFFF3DC),
  );

  static const dark = AppColors(
    bg: Color(0xFF0B1220),
    surface: Color(0xFF111A2B),
    surface2: Color(0xFF172236),
    surface3: Color(0xFF1F2C44),
    text: Color(0xFFE7EBF2),
    muted: Color(0xFFA1ABBD),
    faint: Color(0xFF7D889C),
    line: Color(0xFF24314A),
    lineStrong: Color(0xFF33425F),
    brand: Color(0xFF2CC5B2),
    brandHover: Color(0xFF4FD6C5),
    brandInk: Color(0xFF04201C),
    brandSoft: Color(0x242CC5B2), // rgba(44,197,178,.14)
    brandSoftInk: Color(0xFF6FE0D1),
    good: Color(0xFF4ADE80),
    goodSoft: Color(0x214ADE80), // .13
    bad: Color(0xFFF87171),
    badSoft: Color(0x24F87171), // .14
    info: Color(0xFF7CACF8),
    infoSoft: Color(0x247CACF8), // .14
    warn: Color(0xFFFBBF24),
    warnSoft: Color(0x21FBBF24), // .13
    star: Color(0xFFFBBF24),
    bubble: Color(0xFF1B2740),
    bubbleMine: Color(0xFF133A39),
    bubblePlatform: Color(0xFF3A2F12),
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
    brand: const Color(0xFF4F46E5),
    brandHover: const Color(0xFF4338CA),
    brandInk: const Color(0xFFFFFFFF),
    brandSoft: const Color(0xFFECEBFD),
    brandSoftInk: const Color(0xFF3730A3),
    bubbleMine: const Color(0xFFE4E2FB),
  );

  static final referDark = dark.copyWith(
    brand: const Color(0xFF8B85FF),
    brandHover: const Color(0xFFA5A0FF),
    brandInk: const Color(0xFF120F3A),
    brandSoft: const Color(0x248B85FF), // .14
    brandSoftInk: const Color(0xFFB9B5FF),
    bubbleMine: const Color(0xFF27244A),
  );

  @override
  AppColors copyWith({Color? brand, Color? brandHover, Color? brandInk, Color? brandSoft, Color? brandSoftInk, Color? bubbleMine}) =>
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
    );
  }
}

extension AppColorsX on BuildContext {
  AppColors get colors => Theme.of(this).extension<AppColors>()!;
}

/// Shapes from the web: --radius-sm 8 (inputs, buttons), --radius 12 (cards), --radius-lg 16 (dialogs, sheets).
abstract final class AppRadius {
  static const sm = BorderRadius.all(Radius.circular(8));
  static const md = BorderRadius.all(Radius.circular(12));
  static const lg = BorderRadius.all(Radius.circular(16));
}

/// Arabic letters join, so any letter spacing breaks words apart; it is zero in every style.
TextTheme _arabicText(TextTheme t, bool fonts) {
  TextStyle? face(TextStyle? s) {
    final joined = s?.copyWith(letterSpacing: 0);
    return fonts && joined != null ? GoogleFonts.ibmPlexSansArabic(textStyle: joined) : joined;
  }

  return TextTheme(
    displayLarge: face(t.displayLarge),
    displayMedium: face(t.displayMedium),
    displaySmall: face(t.displaySmall),
    headlineLarge: face(t.headlineLarge),
    headlineMedium: face(t.headlineMedium),
    headlineSmall: face(t.headlineSmall),
    titleLarge: face(t.titleLarge),
    titleMedium: face(t.titleMedium),
    titleSmall: face(t.titleSmall),
    bodyLarge: face(t.bodyLarge),
    bodyMedium: face(t.bodyMedium),
    bodySmall: face(t.bodySmall),
    labelLarge: face(t.labelLarge),
    labelMedium: face(t.labelMedium),
    labelSmall: face(t.labelSmall),
  );
}

/// Material 3 theme built from the web tokens. Inter, like the website; Arabic uses IBM Plex Sans Arabic (Inter has
/// no Arabic letters). [fonts] is off in tests (no network).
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
  // the website uses Inter's normal spacing; Material's defaults space body and label text out
  final inter = fonts ? GoogleFonts.interTextTheme(plain) : plain;
  TextStyle? tight(TextStyle? s) => s?.copyWith(letterSpacing: 0);
  // web: h1 1.65rem/700, h2 1.25rem/650, h3 1.05rem/650, body 15px, labels .88rem/600, line-height 1.55
  final sized = inter.copyWith(
    headlineSmall: inter.headlineSmall?.copyWith(fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: -.2, height: 1.25),
    titleLarge: inter.titleLarge?.copyWith(fontSize: 20, fontWeight: FontWeight.w600, letterSpacing: -.15, height: 1.25),
    titleMedium: tight(inter.titleMedium)?.copyWith(fontSize: 16.5, fontWeight: FontWeight.w600, height: 1.3),
    titleSmall: tight(inter.titleSmall)?.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
    bodyLarge: tight(inter.bodyLarge)?.copyWith(fontSize: 15.5, height: 1.55),
    bodyMedium: tight(inter.bodyMedium)?.copyWith(fontSize: 14.5, height: 1.55),
    bodySmall: tight(inter.bodySmall)?.copyWith(fontSize: 13, height: 1.45, color: c.muted),
    labelLarge: tight(inter.labelLarge)?.copyWith(fontSize: 14.5, fontWeight: FontWeight.w600),
    labelMedium: tight(inter.labelMedium)?.copyWith(fontSize: 12, fontWeight: FontWeight.w600),
  );
  final text = lang == Lang.ar ? _arabicText(sized, fonts) : sized;

  OutlineInputBorder field(Color color, [double width = 1]) => OutlineInputBorder(
    borderRadius: AppRadius.sm,
    borderSide: BorderSide(color: color, width: width),
  );
  const buttonSize = Size(64, 48); // 48dp touch target; the look matches the web's 40px buttons
  const buttonPadding = EdgeInsets.symmetric(horizontal: 18, vertical: 12);

  return base.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: c.bg,
    canvasColor: c.bg,
    dividerColor: c.line,
    dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
    extensions: [c],
    appBarTheme: AppBarTheme(
      // web header: translucent surface with a hairline under it
      backgroundColor: c.surface,
      foregroundColor: c.text,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleMedium?.copyWith(fontSize: 17, fontWeight: FontWeight.w700, color: c.text),
      iconTheme: IconThemeData(color: c.muted),
      actionsIconTheme: IconThemeData(color: c.muted),
      shape: Border(bottom: BorderSide(color: c.line)),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: c.surface,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.black.withValues(alpha: dark ? .35 : .05),
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.md,
        side: BorderSide(color: c.line),
      ),
    ),
    listTileTheme: ListTileThemeData(iconColor: c.muted, textColor: c.text),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surface,
      isDense: false,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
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
        disabledBackgroundColor: c.brand.withValues(alpha: .5),
        disabledForegroundColor: c.brandInk.withValues(alpha: .8),
        minimumSize: buttonSize,
        padding: buttonPadding,
        textStyle: text.labelLarge,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.sm),
      ),
    ),
    // web `button.secondary`: surface, text colour, strong line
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
    // web `button.link` / `button.ghost`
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
        foregroundColor: c.muted,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
      ),
    ),
    // web inputs: surface, strong line, radius-sm (not Material's pill search bar)
    searchBarTheme: SearchBarThemeData(
      elevation: const WidgetStatePropertyAll(0),
      backgroundColor: WidgetStatePropertyAll(c.surface),
      surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
      side: WidgetStateProperty.resolveWith((s) => BorderSide(color: s.contains(WidgetState.focused) ? c.brand : c.lineStrong)),
      shape: const WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: AppRadius.sm)),
      constraints: const BoxConstraints(minHeight: 48),
      hintStyle: WidgetStatePropertyAll(TextStyle(color: c.faint, fontSize: 15)),
      textStyle: WidgetStatePropertyAll(TextStyle(color: c.text, fontSize: 15)),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: c.surface,
      selectedColor: c.brandSoft,
      side: BorderSide(color: c.line),
      labelStyle: text.labelLarge?.copyWith(fontSize: 13.5, color: c.text),
      secondaryLabelStyle: text.labelLarge?.copyWith(fontSize: 13.5, color: c.brandSoftInk),
      checkmarkColor: c.brandSoftInk,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.sm),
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
        backgroundColor: c.surface,
        foregroundColor: c.text,
        selectedBackgroundColor: c.brandSoft,
        selectedForegroundColor: c.brandSoftInk,
        side: BorderSide(color: c.lineStrong),
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.sm),
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.brand,
      linearTrackColor: c.surface3,
      circularTrackColor: Colors.transparent,
    ),
    // web dialogs / sheets: surface, line, radius-lg, dimmed backdrop
    bottomSheetTheme: BottomSheetThemeData(
      showDragHandle: true,
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      dragHandleColor: c.lineStrong,
      modalBarrierColor: dark ? Colors.black.withValues(alpha: .6) : const Color(0x80101828),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.lg,
        side: BorderSide(color: c.line),
      ),
    ),
    // web toasts: inverted (text colour background), errors in --bad
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: c.text,
      contentTextStyle: text.bodyMedium?.copyWith(color: c.bg, fontWeight: FontWeight.w500),
      actionTextColor: dark ? c.brand : c.brandSoft,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.sm),
    ),
    // web nav links: muted text, active = brand-soft pill with brand-soft-ink
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 68,
      indicatorColor: c.brandSoft,
      indicatorShape: const RoundedRectangleBorder(borderRadius: AppRadius.sm),
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(color: s.contains(WidgetState.selected) ? c.brandSoftInk : c.muted, size: 22),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => text.labelMedium?.copyWith(color: s.contains(WidgetState.selected) ? c.brandSoftInk : c.muted, fontWeight: FontWeight.w600),
      ),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: c.brandSoftInk,
      unselectedLabelColor: c.muted,
      indicatorColor: c.brand,
      dividerColor: c.line,
      labelStyle: text.labelLarge,
    ),
    badgeTheme: BadgeThemeData(backgroundColor: c.bad, textColor: Colors.white),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: c.text, borderRadius: AppRadius.sm),
      textStyle: TextStyle(color: c.bg),
    ),
  );
}
