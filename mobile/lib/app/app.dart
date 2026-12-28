import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_mode.dart';
import '../core/i18n/i18n.dart';
import '../core/preferences.dart';
import '../core/scroll_behavior.dart';
import '../core/theme/app_theme.dart';
import '../features/notifications/notification_popup.dart';
import '../ios/iphone_layer.dart';
import 'router.dart';
import 'shells.dart';

/// Turned off by tests (google_fonts would try to download).
final useGoogleFontsProvider = Provider<bool>((ref) => true);

class App extends ConsumerWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fonts = ref.watch(useGoogleFontsProvider);
    final lang = ref.watch(langProvider);
    // job hunting is teal, referring is indigo: switching the mode glides the whole app to the other colour
    final referring = ref.watch(appModeProvider) == AppMode.referring;
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      onGenerateTitle: (_) => ref.read(i18nProvider).t('app.name'),
      routerConfig: ref.watch(routerProvider),
      // notifications pop in from the top while the app is open; on iPhone, quick actions and the Apple ID check too;
      // on a laptop-wide browser: side menu + a centred column (phones unchanged)
      builder: (context, child) =>
          IPhoneLayer(child: NotificationPopupHost(child: WideFrame(child: child ?? const SizedBox.shrink()))),
      // Arabic turns the whole app right-to-left through the localizations delegates
      locale: lang.locale,
      supportedLocales: [for (final l in Lang.values) l.locale],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      scrollBehavior: const AppScrollBehavior(),
      theme: buildTheme(Brightness.light, lang: lang, fonts: fonts, referring: referring),
      darkTheme: buildTheme(Brightness.dark, lang: lang, fonts: fonts, referring: referring),
      themeAnimationDuration: const Duration(milliseconds: 450),
      themeAnimationCurve: Curves.easeOutCubic,
      themeMode: ref.watch(themeModeProvider),
    );
  }
}
