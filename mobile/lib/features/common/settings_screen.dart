import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/apple_auth.dart';
import '../../core/auth/google_auth.dart';
import '../../core/auth/session.dart';
import '../../core/preferences.dart';
import 'sheets.dart' show showToast;

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final mode = ref.watch(themeModeProvider);
    final signedIn = ref.watch(meProvider) != null;
    final theme = Theme.of(context);

    Widget header(String key) => Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 24, 16, 8),
      child: Semantics(header: true, child: Text(t.t(key), style: theme.textTheme.titleSmall)),
    );

    return Scaffold(
      appBar: AppBar(title: Text(t.t('m.settings.title'))),
      body: ListView(
        children: [
          header('m.settings.theme'),
          RadioGroup<ThemeMode>(
            groupValue: mode,
            onChanged: (m) => ref.read(themeModeProvider.notifier).set(m ?? ThemeMode.system),
            child: Column(
              children: [
                for (final (m, key) in [
                  (ThemeMode.system, 'm.theme.system'),
                  (ThemeMode.light, 'm.theme.light'),
                  (ThemeMode.dark, 'm.theme.dark'),
                ])
                  RadioListTile<ThemeMode>(value: m, title: Text(t.t(key))),
              ],
            ),
          ),
          if (signedIn) ...[
            const Divider(height: 32),
            const SizedBox(height: 8),
            ListTile(
              leading: Icon(Icons.logout, color: theme.colorScheme.error),
              title: Text(t.t('nav.logout'), style: TextStyle(color: theme.colorScheme.error)),
              onTap: () => confirmLogout(context, ref),
            ),
            // App Store rule 5.1.1(v): an account made in the app can be deleted in the app
            ListTile(
              leading: Icon(Icons.delete_forever_outlined, color: theme.colorScheme.error),
              title: Text(t.t('m.deleteAccount.action'), style: TextStyle(color: theme.colorScheme.error)),
              onTap: () => confirmDeleteAccount(context, ref),
            ),
          ],
        ],
      ),
    );
  }
}

/// Confirmation as a bottom sheet that says exactly what happens.
Future<void> confirmLogout(BuildContext context, WidgetRef ref) async {
  final t = ref.read(i18nProvider);
  final ok = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t.t('m.logout.title'), style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(t.t('m.logout.text')),
            const SizedBox(height: 24),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(t.t('nav.logout')),
            ),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t.t('common.cancel'))),
          ],
        ),
      ),
    ),
  );
  if (ok == true) {
    await ref.read(sessionProvider.notifier).signOut();
    // the next sign-in can pick another Google account
    await ref.read(googleAuthProvider).forget();
  }
}

/// Deleting the account: says what goes and that it can't be undone, then deletes and signs out.
Future<void> confirmDeleteAccount(BuildContext context, WidgetRef ref) async {
  final t = ref.read(i18nProvider);
  final ok = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t.t('m.deleteAccount.title'), style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(t.t('m.deleteAccount.text')),
            const SizedBox(height: 8),
            Text(t.t('m.deleteAccount.inProgress'), style: Theme.of(ctx).textTheme.bodySmall),
            const SizedBox(height: 24),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(t.t('m.deleteAccount.confirm')),
            ),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t.t('common.cancel'))),
          ],
        ),
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  try {
    // Apple asks apps to revoke "Sign in with Apple" too: that needs a fresh code from Apple's sheet
    final me = ref.read(meProvider);
    final code = me?.appleLinked == true ? await ref.read(appleAuthProvider).authorizationCodeForDeletion() : null;
    await ref.read(sessionProvider.notifier).deleteAccount(appleAuthorizationCode: code);
    await ref.read(googleAuthProvider).forget();
    messenger.showSnackBar(SnackBar(content: Text(t.t('m.deleteAccount.done'))));
  } catch (e) {
    if (context.mounted) showToast(context, t.error(e));
  }
}
