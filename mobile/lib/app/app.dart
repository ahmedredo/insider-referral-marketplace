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
    final lang = ref.watch(langProvider);
    final fonts = ref.watch(useGoogleFontsProvider);
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      onGenerateTitle: (_) => ref.read(i18nProvider).t('app.name'),
      routerConfig: ref.watch(routerProvider),
      // the Arabic locale flips the whole app to RTL through the localizations delegates
      locale: lang.locale,
      supportedLocales: [for (final l in Lang.values) l.locale],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: buildTheme(Brightness.light, lang, fonts: fonts),
      darkTheme: buildTheme(Brightness.dark, lang, fonts: fonts),
      themeMode: ref.watch(themeModeProvider),
    );
  }
}
