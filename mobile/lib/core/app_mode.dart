import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api/models.dart';
import 'auth/session.dart';
import 'preferences.dart';

/// What the app is for right now: looking for a job, or referring people. One account can do both; the mode only
/// changes which tabs show and the accent colour. Switching is instant and never asks for anything again: the
/// first switch to a side the account doesn't have yet adds it on the server (the company check stays where it was).
enum AppMode {
  seeking,
  referring;

  Role get role => this == seeking ? Role.candidate : Role.referrer;
}

class AppModeController extends Notifier<AppMode> {
  static const key = 'appMode';

  @override
  AppMode build() {
    final me = ref.watch(meProvider);
    final saved = ref.read(sharedPrefsProvider).getString(key);
    final mode = AppMode.values.where((m) => m.name == saved).firstOrNull;
    // the saved choice, while the account still has that side; otherwise the side the account signed in as
    if (me == null) return mode ?? AppMode.seeking;
    if (mode != null && me.holds(mode.role)) return mode;
    return me.role == Role.referrer ? AppMode.referring : AppMode.seeking;
  }

  /// Switches to [mode]. Adds that side to the account first if it doesn't have it yet. The choice is kept on this
  /// phone and on the server (the account's current side), so the app reopens in it even after signing in again
  /// or reinstalling.
  Future<void> set(AppMode mode) async {
    await ref.read(sharedPrefsProvider).setString(key, mode.name);
    final me = ref.read(meProvider);
    if (me != null && me.role != mode.role) await ref.read(sessionProvider.notifier).switchRole(mode.role);
    state = mode;
  }

  /// The session's side changed some other way (a link that switches side): the app follows and remembers it.
  Future<void> follow(Role role) async {
    final mode = role == Role.referrer ? AppMode.referring : AppMode.seeking;
    await ref.read(sharedPrefsProvider).setString(key, mode.name);
    state = mode;
  }
}

final appModeProvider = NotifierProvider<AppModeController, AppMode>(AppModeController.new);
