import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../common/widgets.dart';

/// "Send the commission first": shown where a referrer would post or join an opportunity while a commission
/// has no proof yet. Uploading the proof on the commissions page lifts the block.
class CommissionHoldBanner extends ConsumerWidget {
  const CommissionHoldBanner({super.key, required this.commission});

  final Commission commission;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    return NoticeBanner(
      t.t('m.commission.hold', {'amount': t.money(commission.amount)}),
      tone: Tone.warn,
      icon: Icons.lock_outline_rounded,
      actionLabel: t.t('m.commission.payNow'),
      onAction: () => context.push(Paths.referrerCommissions),
    );
  }
}
