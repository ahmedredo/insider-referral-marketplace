import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_error.dart';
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
    RequestStatus.completed => Tone.good,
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
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(color: fg, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Wraps [s] in a left-to-right isolate so numbers and codes keep their order inside Arabic sentences.
String ltrIsolate(String s) => '${String.fromCharCode(0x2066)}$s${String.fromCharCode(0x2069)}';

/// Phone numbers, InstaPay numbers and codes always read left-to-right, also inside Arabic text.
class Ltr extends StatelessWidget {
  const Ltr(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Text(text, style: style, textDirection: TextDirection.ltr),
  );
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

/// Page with the primary action in a bar pinned to the bottom. The bar rides above the keyboard, and
/// snack bars appear above the bar (not on top of the button the user needs next).
class StickyActionScaffold extends StatelessWidget {
  const StickyActionScaffold({super.key, this.appBar, required this.body, required this.bottom});

  final PreferredSizeWidget? appBar;
  final Widget body;
  final Widget bottom;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return Scaffold(
      appBar: appBar,
      // the bar carries the keyboard height itself, so the body ends right above it
      resizeToAvoidBottomInset: false,
      body: SafeArea(bottom: false, child: body),
      bottomNavigationBar: Padding(
        padding: EdgeInsetsDirectional.only(bottom: keyboard),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: theme.scaffoldBackgroundColor,
            border: Border(top: BorderSide(color: theme.dividerColor.withValues(alpha: .4))),
          ),
          child: SafeArea(
            top: false,
            minimum: keyboard > 0 ? EdgeInsets.zero : const EdgeInsets.only(bottom: 4),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 12),
              // as a non-flex child of a min-size column, a Column passed as [bottom] takes only its own height
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [bottom]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Grey placeholder block shown while content loads (instead of a spinner).
class Skeleton extends StatelessWidget {
  const Skeleton({super.key, this.width, this.height = 16, this.radius = 8});

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(color: context.colors.mutedSoft, borderRadius: BorderRadius.circular(radius)),
  );
}

/// A stack of skeleton cards for list and detail pages.
class SkeletonList extends ConsumerWidget {
  const SkeletonList({super.key, this.count = 4, this.cardHeight = 96});

  final int count;
  final double cardHeight;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Semantics(
    label: ref.watch(i18nProvider).t('common.loading'),
    child: ExcludeSemantics(
      child: ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsetsDirectional.all(16),
        itemCount: count,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (_, _) => Skeleton(height: cardHeight, radius: 12),
      ),
    ),
  );
}

/// Error state: the translated message and a Retry button.
class ErrorView extends ConsumerWidget {
  const ErrorView({super.key, required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final offline = ApiError.of(error).network;
    return MessageView(
      icon: offline ? Icons.wifi_off_rounded : Icons.error_outline_rounded,
      text: t.error(error),
      actionLabel: t.t('m.common.retry'),
      onAction: onRetry,
    );
  }
}

/// Inline notice for a form-level error (field errors go under their inputs).
class NoticeBanner extends StatelessWidget {
  const NoticeBanner(this.text, {super.key, this.tone = Tone.bad, this.icon});

  final String text;
  final Tone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = context.colors.tone(tone);
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsetsDirectional.all(12),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon ?? (tone == Tone.bad ? Icons.error_outline : Icons.info_outline), color: fg, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(text, style: TextStyle(color: fg)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Primary button that shows progress and ignores taps while [busy].
class BusyButton extends StatelessWidget {
  const BusyButton({super.key, required this.label, required this.onPressed, this.busy = false});

  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: busy ? null : onPressed,
    child: busy ? SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5, semanticsLabel: label)) : Text(label),
  );
}
