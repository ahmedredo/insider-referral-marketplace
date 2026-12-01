import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../referrer/referrer_providers.dart';
import 'sheets.dart';
import 'widgets.dart';

/// The referrer side of the profile, in one place (no switching):
/// - someone who refers: company and role, whether the company is confirmed, and links to the referrer profile
///   (how job seekers see you, payouts), commissions and the company code;
/// - a job seeker: "Start referring" — adds the referrer side to the same account, then the company code.
class ReferringCard extends ConsumerWidget {
  const ReferringCard({super.key});

  Future<void> _start(BuildContext context, WidgetRef ref) async {
    final t = ref.read(i18nProvider);
    final ok = await confirmSheet(
      context,
      title: t.t('mode.addTitle.REFERRER'),
      text: t.t('mode.addText.REFERRER'),
      confirmLabel: t.t('mode.add'),
      cancelLabel: t.t('common.cancel'),
    );
    if (!ok || !context.mounted) return;
    // the profile reloads once the referrer side exists, which removes this card: keep the router and messenger
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      // the first switch to the referrer side creates it on the server; nothing else changes in the app
      await ref.read(sessionProvider.notifier).switchRole(Role.referrer);
      hapticSuccess();
      router.push(Paths.referrerVerification);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(t.error(e))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final me = ref.watch(meProvider);
    if (me == null || me.role == Role.admin) return const SizedBox.shrink();

    if (!me.holds(Role.referrer)) {
      return Card(
        child: ListTile(
          contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 8, 12, 8),
          leading: Icon(Icons.badge_outlined, color: context.colors.brand),
          title: Text(t.t('m.referring.start'), style: theme.textTheme.titleMedium),
          subtitle: Text(t.t('m.referring.startText')),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => _start(context, ref),
        ),
      );
    }

    final profile = ref.watch(referrerProfileProvider);
    final p = profile.valueOrNull;
    final status = p?.verificationStatus;
    final (tone, statusKey) = switch (status) {
      VerificationStatus.verified => (Tone.good, 'm.referring.verified'),
      VerificationStatus.pendingVerification => (Tone.warn, 'm.referring.pending'),
      VerificationStatus.verificationRejected => (Tone.bad, 'm.referring.rejected'),
      _ => (Tone.muted, 'm.referring.notConfirmed'),
    };
    final work = [p?.roleTitle, p?.companyName].whereType<String>().where((s) => s.isNotEmpty).join(' · ');

    Widget row(IconData icon, String key, String path) => ListTile(
      contentPadding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
      leading: Icon(icon),
      title: Text(t.t(key)),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => context.push(path),
    );

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 8),
            child: Row(
              children: [
                Icon(Icons.badge_outlined, color: context.colors.brand),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.t('m.referring.title'), style: theme.textTheme.titleMedium),
                      if (work.isNotEmpty) Text(work, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                if (p != null) ToneChip(t.t(statusKey), tone),
              ],
            ),
          ),
          if (status != VerificationStatus.verified)
            row(Icons.verified_user_outlined, status == VerificationStatus.pendingVerification ? 'm.gate.seeCode' : 'm.gate.verifyNow',
                Paths.referrerVerification),
          row(Icons.person_pin_outlined, 'm.referring.profile', Paths.referrerProfile),
          row(Icons.account_balance_wallet_outlined, 'comm.title', Paths.referrerCommissions),
          const SizedBox(height: 4),
        ],
      ),
    );
  }
}
