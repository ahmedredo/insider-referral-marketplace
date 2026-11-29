import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/models.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';

/// Coloured status pill. The colour always comes with the translated text.
class StatusChip extends ConsumerWidget {
  const StatusChip(this.status, {super.key});

  final RequestStatus status;

  static Tone toneOf(RequestStatus s) => switch (s) {
        RequestStatus.requested || RequestStatus.underReview => Tone.info,
        RequestStatus.accepted ||
        RequestStatus.referred ||
        RequestStatus.interviewScheduled ||
        RequestStatus.paid ||
        RequestStatus.completed =>
          Tone.good,
        RequestStatus.rejected => Tone.bad,
        _ => Tone.muted,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    return ToneChip(t.t('status.${status.wire}'), toneOf(status));
  }
}

class ToneChip extends StatelessWidget {
  const ToneChip(this.label, this.tone, {super.key});

  final String label;
  final Tone tone;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = context.colors.tone(tone);
    return Container(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(label, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: fg, fontWeight: FontWeight.w600)),
    );
  }
}

/// Phone numbers, InstaPay numbers and codes always read left-to-right, also inside Arabic text.
class Ltr extends StatelessWidget {
  const Ltr(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) =>
      Directionality(textDirection: TextDirection.ltr, child: Text(text, style: style, textDirection: TextDirection.ltr));
}

/// Friendly empty / error / coming-soon state with at most one action.
class MessageView extends StatelessWidget {
  const MessageView({super.key, required this.icon, required this.text, this.actionLabel, this.onAction});

  final IconData icon;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsetsDirectional.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: theme.colorScheme.primary, semanticLabel: ''),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center, style: theme.textTheme.bodyLarge),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              FilledButton.tonal(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Short success vibration.
void hapticSuccess() => HapticFeedback.mediumImpact();
