import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/auth/google_auth.dart';
import '../../core/auth/session.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../referrer/referrer_providers.dart';
import 'brand.dart';
import 'help_page.dart';
import 'legal_links.dart';
import 'sheets.dart' show showToast, showToastIn;
import 'simple.dart';

/// Settings: how job seekers see you (referrers), your account, language, light or dark, help, and deleting the
/// account (App Store rule 5.1.1(v): an account made in the app can be deleted in the app). Log out is on the
/// Profile tab.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final mode = ref.watch(themeModeProvider);
    final me = ref.watch(meProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final refers = me?.holds(Role.referrer) ?? false;
    final referrer = refers ? ref.watch(referrerProfileProvider).valueOrNull : null;

    Widget choice(String title, Widget control) => Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 14, pagePadding, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(t.t(title), style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
          control,
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(),
      body: ListView(
        padding: const EdgeInsetsDirectional.only(bottom: 24),
        children: [
          PageHead(t.t('m.settings.title'), subtitle: me == null ? null : me.email ?? '@${me.username}'),
          const SizedBox(height: 12),
          if (refers)
            NavRow(
              icon: Icons.visibility_outlined,
              title: t.t('ref.displayMode'),
              value: referrer == null
                  ? null
                  : t.t(referrer.displayMode == DisplayMode.anonymous ? 'm.privacy.anonymous' : 'm.privacy.public'),
              onTap: () => context.push(Paths.privacy),
            ),
          if (me != null)
            NavRow(icon: Icons.mail_outline_rounded, title: t.t('m.settings.emailLinkedin'), onTap: () => context.push(Paths.account)),
          choice(
            'm.settings.language',
            // each language under its own name, so it can be found from the other one
            Segments<Lang>(
              options: [for (final l in Lang.values) (l, l.label)],
              selected: t.lang,
              onChanged: ref.read(langProvider.notifier).set,
            ),
          ),
          choice(
            'm.settings.theme',
            Segments<ThemeMode>(
              options: [(ThemeMode.light, t.t('m.theme.light')), (ThemeMode.dark, t.t('m.theme.dark'))],
              selected: mode,
              onChanged: ref.read(themeModeProvider.notifier).set,
            ),
          ),
          const SizedBox(height: 12),
          NavRow(icon: Icons.help_outline_rounded, title: t.t('m.settings.help'), onTap: () => openPage<void>(context, const HelpPage())),
          // the stores require the privacy policy to be reachable inside the app
          NavRow(icon: Icons.shield_outlined, title: t.t('legal.privacy'), external: true, onTap: () => openLegal(LegalPage.privacy)),
          NavRow(icon: Icons.article_outlined, title: t.t('legal.terms'), external: true, onTap: () => openLegal(LegalPage.terms)),
          if (me != null)
            NavRow(
              icon: Icons.delete_outline_rounded,
              title: t.t('m.deleteAccount.action'),
              color: c.bad,
              onTap: () => confirmDeleteAccount(context, ref),
            ),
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
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t.t('common.cancel'))),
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
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t.t('common.cancel'))),
          ],
        ),
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  final overlay = Overlay.of(context, rootOverlay: true);
  try {
    await ref.read(sessionProvider.notifier).deleteAccount();
    await ref.read(googleAuthProvider).forget();
    showToastIn(overlay, t.t('m.deleteAccount.done'));
  } catch (e) {
    if (context.mounted) showToast(context, t.error(e), error: true);
  }
}
