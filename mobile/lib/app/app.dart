import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/i18n/i18n.dart';
import '../core/preferences.dart';
import '../core/theme/app_theme.dart';
import 'router.dart';

/// Turned off by tests (google_fonts would try to download).
final useGoogleFontsProvider = Provider<bool>((ref) => true);

class App extends ConsumerWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fonts = ref.watch(useGoogleFontsProvider);
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      onGenerateTitle: (_) => ref.read(i18nProvider).t('app.name'),
      routerConfig: ref.watch(routerProvider),
      // English only, left-to-right, like the website
      locale: Lang.en.locale,
      supportedLocales: [Lang.en.locale],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: buildTheme(Brightness.light, fonts: fonts),
      darkTheme: buildTheme(Brightness.dark, fonts: fonts),
      themeMode: ref.watch(themeModeProvider),
    );
  }
}
