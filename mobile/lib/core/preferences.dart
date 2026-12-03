import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'i18n/i18n.dart';

/// Overridden in main() once SharedPreferences has loaded (non-secret, per-device choices only).
final sharedPrefsProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError('override in main'));

/// Overridden in main() with the dictionaries loaded from assets.
final dictionariesProvider = Provider<Dictionaries>((ref) => throw UnimplementedError('override in main'));

/// English only (like the website); kept as a provider so screens and tests read the language one way.
final langProvider = Provider<Lang>((ref) => Lang.en);

final i18nProvider = Provider<I18n>((ref) => I18n(ref.watch(langProvider), ref.watch(dictionariesProvider)));

class ThemeModeController extends Notifier<ThemeMode> {
  static const key = 'themeMode';

  @override
  ThemeMode build() {
    // light or dark only; dark unless light was picked (an old "same as phone" choice becomes dark)
    return ref.read(sharedPrefsProvider).getString(key) == ThemeMode.light.name ? ThemeMode.light : ThemeMode.dark;
  }

  void set(ThemeMode mode) {
    state = mode;
    ref.read(sharedPrefsProvider).setString(key, mode.name);
  }
}

final themeModeProvider = NotifierProvider<ThemeModeController, ThemeMode>(ThemeModeController.new);

class OnboardingSeen extends Notifier<bool> {
  static const key = 'onboardingSeen';

  @override
  bool build() => ref.read(sharedPrefsProvider).getBool(key) ?? false;

  void markSeen() {
    state = true;
    ref.read(sharedPrefsProvider).setBool(key, true);
  }
}

final onboardingSeenProvider = NotifierProvider<OnboardingSeen, bool>(OnboardingSeen.new);
