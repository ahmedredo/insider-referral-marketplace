import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/auth/google_auth.dart';
import '../../core/auth/session.dart';
import '../../core/config.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../referrer/referrer_providers.dart';
import 'feedback_sheet.dart';
import 'legal_links.dart';
import 'widgets.dart' show ToneChip;
import 'my_messages_screen.dart' show myMessagesProvider, newRepliesProvider;
import 'sheets.dart' show showToast, showToastIn;

/// Where people write to us ("Contact us" in Settings).
const supportEmail = 'prolinkapp.support@gmail.com';

/// Our Instagram and Facebook pages, as the admins set them (empty until they do: those rows stay hidden).
final socialLinksProvider = FutureProvider.autoDispose<({String? instagram, String? facebook})>(
  (ref) => ref.watch(apiProvider).publicLinks(),
);

/// Settings as a few calm groups: who you are, how job seekers see you (referrers), your account and
/// how the app looks. Logging out and deleting the account live at the bottom of the Profile tab.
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
    final social = ref.watch(socialLinksProvider).valueOrNull;
    final newReplies = me == null ? 0 : ref.watch(newRepliesProvider);
    void open(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    Future<void> feedback(FeedbackKind kind) async {
      if (await showFeedbackSheet(context, kind) && context.mounted) {
        showToast(context, t.t('m.feedback.sent'));
        ref.invalidate(myMessagesProvider);
      }
    }

    Widget group(String? key, List<Widget> rows) => Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (key != null)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(4, 8, 4, 8),
              child: Semantics(
                header: true,
                child: Text(
                  t.t(key).toUpperCase(),
                  style: theme.textTheme.labelMedium?.copyWith(color: c.muted, letterSpacing: t.isAr ? 0 : 1.15),
                ),
              ),
            ),
          Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < rows.length; i++) ...[if (i > 0) Divider(height: 1, indent: 68, color: c.line), rows[i]],
              ],
            ),
          ),
        ],
      ),
    );

    // [external]: opens another app or the browser
    Widget row(IconData icon, String title, {String? subtitle, VoidCallback? onTap, Color? color, bool external = false}) => ListTile(
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: color == null ? c.brandSoft : c.badSoft, borderRadius: AppRadius.sm),
        child: Icon(icon, size: 20, color: color ?? c.brandSoftInk),
      ),
      title: Text(title, style: color == null ? null : TextStyle(color: color)),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: onTap == null || color != null
          ? null
          : Icon(external ? Icons.open_in_new_rounded : Icons.chevron_right_rounded, color: c.faint, size: external ? 18 : null),
      onTap: onTap,
    );

    final seenAs = referrer == null
        ? null
        : referrer.displayMode == DisplayMode.anonymous
        ? t.dots([t.t('m.privacy.anonymous'), referrer.nickname])
        : t.t('m.privacy.public');

    return Scaffold(
      appBar: AppBar(title: Text(t.t('m.settings.title'))),
      body: ListView(
        padding: const EdgeInsetsDirectional.only(top: 16, bottom: 24),
        children: [
          if (me != null)
            group(null, [
              ListTile(
                contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 8),
                leading: CircleAvatar(
                  backgroundColor: c.brandSoft,
                  child: Text(
                    (me.username.isNotEmpty ? me.username : me.email ?? '?').characters.first.toUpperCase(),
                    style: TextStyle(color: c.brandSoftInk, fontWeight: FontWeight.w700),
                  ),
                ),
                title: Text(me.username.isNotEmpty ? '@${me.username}' : me.email ?? '', style: theme.textTheme.titleMedium),
                subtitle: me.username.isNotEmpty && me.email != null ? Text(me.email!) : null,
              ),
            ]),
          if (refers)
            group('m.settings.referring', [
              row(Icons.visibility_outlined, t.t('ref.displayMode'), subtitle: seenAs, onTap: () => context.push(Paths.privacy)),
            ]),
          if (me != null)
            group('m.settings.account', [
              row(Icons.mark_email_read_outlined, t.t('m.settings.emailLinkedin'), onTap: () => context.push(Paths.account)),
            ]),
          group('m.settings.language', [
            Padding(
              padding: const EdgeInsets.all(12),
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<Lang>(
                  showSelectedIcon: false,
                  // each language under its own name, so it can be found from the other one
                  segments: [for (final l in Lang.values) ButtonSegment(value: l, label: Text(l.label))],
                  selected: {t.lang},
                  onSelectionChanged: (l) => ref.read(langProvider.notifier).set(l.first),
                ),
              ),
            ),
          ]),
          group('m.settings.theme', [
            Padding(
              padding: const EdgeInsets.all(12),
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<ThemeMode>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(value: ThemeMode.light, icon: const Icon(Icons.light_mode_outlined), label: Text(t.t('m.theme.light'))),
                    ButtonSegment(value: ThemeMode.dark, icon: const Icon(Icons.dark_mode_outlined), label: Text(t.t('m.theme.dark'))),
                  ],
                  selected: {mode},
                  onSelectionChanged: (m) => ref.read(themeModeProvider.notifier).set(m.first),
                ),
              ),
            ),
          ]),
          // the stores require the privacy policy to be reachable inside the app
          group(null, [
            row(Icons.privacy_tip_outlined, t.t('legal.privacy'), onTap: () => openLegal(LegalPage.privacy)),
            row(Icons.description_outlined, t.t('legal.terms'), onTap: () => openLegal(LegalPage.terms)),
          ]),
          group('m.settings.help', [
            if (me != null) ...[
              row(
                Icons.bug_report_outlined,
                t.t('m.settings.reportProblem'),
                subtitle: t.t('m.settings.reportProblemSub'),
                onTap: () => feedback(FeedbackKind.problem),
              ),
              row(
                Icons.lightbulb_outline_rounded,
                t.t('m.settings.suggest'),
                subtitle: t.t('m.settings.suggestSub'),
                onTap: () => feedback(FeedbackKind.suggestion),
              ),
              ListTile(
                leading: Icon(Icons.forum_outlined, color: c.brand),
                title: Text(t.t('m.messages.title')),
                subtitle: Text(t.t('m.settings.messagesSub')),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (newReplies > 0) ToneChip(t.t('m.messages.newCount', {'count': '$newReplies'}), Tone.info),
                    Icon(Icons.chevron_right_rounded, color: c.faint),
                  ],
                ),
                onTap: () async {
                  await context.push(Paths.myMessages);
                  ref.invalidate(myMessagesProvider); // the replies just read aren't new any more
                },
              ),
            ],
            row(
              Icons.mail_outline_rounded,
              t.t('m.settings.contact'),
              subtitle: supportEmail,
              external: true,
              onTap: () => launchUrl(Uri(scheme: 'mailto', path: supportEmail, query: 'subject=ProLink')),
            ),
          ]),
          // our pages: LinkedIn (AppConfig.linkedinPageUrl), Instagram and Facebook (set by the admins)
          if (AppConfig.linkedinPageUrl.isNotEmpty || social?.instagram != null || social?.facebook != null)
            group('m.settings.followUs', [
              if (social?.instagram != null)
                row(Icons.camera_alt_outlined, 'Instagram', external: true, onTap: () => open(social!.instagram!)),
              if (social?.facebook != null) row(Icons.facebook_rounded, 'Facebook', external: true, onTap: () => open(social!.facebook!)),
              if (AppConfig.linkedinPageUrl.isNotEmpty)
                row(Icons.work_outline_rounded, 'LinkedIn', external: true, onTap: () => open(AppConfig.linkedinPageUrl)),
            ]),
        ],
      ),
    );
  }
}

/// The end of the Profile tab: log out, and delete the account (App Store rule 5.1.1(v): an account made in the
/// app can be deleted in the app). Both ask first.
class AccountActionsCard extends ConsumerWidget {
  const AccountActionsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(meProvider) == null) return const SizedBox.shrink();
    final t = ref.watch(i18nProvider);
    final c = context.colors;
    final error = Theme.of(context).colorScheme.error;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          ListTile(
            leading: Icon(Icons.logout_rounded, color: c.muted),
            title: Text(t.t('nav.logout')),
            onTap: () => confirmLogout(context, ref),
          ),
          Divider(height: 1, indent: 56, color: c.line),
          ListTile(
            leading: Icon(Icons.delete_forever_outlined, color: error),
            title: Text(t.t('m.deleteAccount.action'), style: TextStyle(color: error)),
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
  final overlay = Overlay.of(context, rootOverlay: true);
  try {
    await ref.read(sessionProvider.notifier).deleteAccount();
    await ref.read(googleAuthProvider).forget();
    showToastIn(overlay, t.t('m.deleteAccount.done'));
  } catch (e) {
    if (context.mounted) showToast(context, t.error(e), error: true);
  }
}
