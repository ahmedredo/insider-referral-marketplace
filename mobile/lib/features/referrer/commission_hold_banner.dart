import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import 'referrer_providers.dart';

/// Shown where a referrer would post or join a job while something stops them: a commission with no proof, a
/// rejected proof (with the admin's reason), or missing InstaPay details. One calm card: an icon, what's wrong in a
/// sentence, and the one button that fixes it. A proof waiting for review never shows this.
class PostingHoldBanner extends ConsumerWidget {
  const PostingHoldBanner({super.key, required this.hold});

  final PostingHold hold;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final amount = hold.commission == null ? '' : t.money(hold.commission!.amount);
    final (icon, tint, title, text, action, path) = switch (hold.kind) {
      PostingHoldKind.proofRejected => (
        Icons.report_gmailerrorred_rounded,
        c.bad,
        t.t('m.hold.rejected.title'),
        t.t('m.hold.rejected.text', {'amount': amount, 'reason': hold.commission?.rejectReason ?? ''}),
        t.t('m.hold.rejected.action'),
        Paths.referrerCommissions,
      ),
      PostingHoldKind.commissionUnpaid => (
        Icons.lock_outline_rounded,
        c.warn,
        t.t('m.hold.unpaid.title'),
        t.t('m.commission.hold', {'amount': amount}),
        t.t('m.commission.payNow'),
        Paths.referrerCommissions,
      ),
      PostingHoldKind.payoutDetails => (
        Icons.account_balance_wallet_outlined,
        c.warn,
        t.t('m.hold.payout.title'),
        t.t('m.hold.payout.text'),
        t.t('m.hold.payout.action'),
        Paths.referrerProfile,
      ),
    };
    return Container(
      decoration: BoxDecoration(
        color: tint.withValues(alpha: .08),
        borderRadius: AppRadius.md,
        border: Border.all(color: tint.withValues(alpha: .35)),
      ),
      padding: const EdgeInsetsDirectional.fromSTEB(14, 14, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: tint.withValues(alpha: .15), shape: BoxShape.circle),
                child: Icon(icon, size: 20, color: tint),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(text, style: theme.textTheme.bodySmall?.copyWith(height: 1.35)),
                  ],
                ),
              ),
            ],
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              onPressed: () => context.push(path),
              icon: const Icon(Icons.arrow_forward_rounded, size: 18),
              label: Text(action),
            ),
          ),
        ],
      ),
    );
  }
}
