import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/models.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../common/widgets.dart';

/// Profession, level, internal, employment type, work mode and deadline, like the web's badge row.
class OpportunityBadges extends ConsumerWidget {
  const OpportunityBadges(this.o, {super.key, this.showStatus = false});

  final Opportunity o;

  /// The detail page already has a tappable profession. Include status here instead.
  final bool showStatus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final deadline = o.applicationDeadline;
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (!showStatus && o.specialization != null) ToneChip(t.category('spec', o.specialization!.code, o.specialization!.name), Tone.info),
        if (o.seniority != null) ToneChip(t.t('seniority.${o.seniority}'), Tone.muted),
        if (o.internal) ToneChip(t.t('opp.internal'), Tone.info),
        if (o.employmentType != null) ToneChip(t.t('employment.${o.employmentType!.wire}'), Tone.muted),
        if (o.workMode != null) ToneChip(t.t('workMode.${o.workMode!.wire}'), Tone.muted),
        if (deadline != null)
          ToneChip(
            t.t(o.deadlinePassed ? 'opp.deadlinePassed' : 'opp.applyBy', {'d': t.date(deadline, withTime: false)}),
            o.deadlinePassed ? Tone.bad : Tone.muted,
          ),
        if (showStatus && o.status != OpportunityStatus.open) ToneChip(t.t('opp.status.${o.status.wire}'), Tone.muted),
      ],
    );
  }
}
