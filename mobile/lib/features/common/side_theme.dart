import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app.dart' show useGoogleFontsProvider;
import '../../core/app_mode.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';

/// Gives a page the colour of the side I'm on there, whatever the app's mode: a request I review opened from a
/// notification while job hunting is indigo like the rest of referring, and the other way round.
class SideTheme extends ConsumerWidget {
  const SideTheme({super.key, required this.referring, required this.child});

  final bool referring;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (referring == (ref.watch(appModeProvider) == AppMode.referring)) return child;
    final theme = buildTheme(Theme.of(context).brightness, lang: ref.watch(langProvider), fonts: ref.watch(useGoogleFontsProvider), referring: referring);
    return AnimatedTheme(data: theme, child: child);
  }
}
