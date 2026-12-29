import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import 'referrer_providers.dart';

/// Shown where a referrer would post or join a job while something stops them: a commission with no proof, a
/// rejected proof (with the admin's reason), or missing InstaPay details. One yellow block, like every "your turn":
/// what's wrong in a sentence, and the one link that fixes it. A proof waiting for review never shows this.
class PostingHoldBanner extends ConsumerWidget {
  const PostingHoldBanner({super.key, required this.hold});

  final PostingHold hold;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final amount = hold.commission == null ? '' : t.money(hold.commission!.amount);
    final (title, text, action, path) = switch (hold.kind) {
      PostingHoldKind.proofRejected => (
        t.t('m.hold.rejected.title'),
        t.t('m.hold.rejected.text', {'amount': amount, 'reason': hold.commission?.rejectReason ?? ''}),
        t.t('m.hold.rejected.action'),
        Paths.referrerCommissions,
      ),
      PostingHoldKind.commissionUnpaid => (
        t.t('m.hold.unpaid.title'),
        t.t('m.commission.hold', {'amount': amount}),
        t.t('m.commission.payNow'),
        Paths.referrerCommissions,
      ),
      PostingHoldKind.payoutDetails => (
        t.t('m.hold.payout.title'),
        t.t('m.hold.payout.text'),
        t.t('m.hold.payout.action'),
        Paths.referrerProfile,
      ),
    };
    return Material(
      color: c.sun,
      borderRadius: AppRadius.lg,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push(path),
        child: Padding(
          padding: const EdgeInsetsDirectional.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: theme.textTheme.titleMedium?.copyWith(color: c.sunInk)),
              const SizedBox(height: 6),
              Text(text, style: theme.textTheme.bodyMedium?.copyWith(color: c.sunInk)),
              const SizedBox(height: 14),
              Row(
                children: [
                  Flexible(child: Text(action, style: theme.textTheme.labelLarge?.copyWith(color: c.sunInk))),
                  const SizedBox(width: 6),
                  Icon(Icons.chevron_right_rounded, size: 22, color: c.sunInk),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
