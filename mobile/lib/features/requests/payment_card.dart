import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_error.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/files.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../common/sheets.dart';
import '../common/widgets.dart';

/// Requests in these statuses have (or will have) a payment, once no interview confirmation is pending.
const paymentStage = {RequestStatus.interviewScheduled, RequestStatus.paid, RequestStatus.completed};

/// The payment of a request, or null while there is none yet (404).
final paymentProvider = FutureProvider.autoDispose.family<Payment?, int>((ref, requestId) async {
  try {
    return await ref.watch(apiProvider).getPayment(requestId);
  } on ApiError catch (e) {
    if (e.status == 404) return null;
    rethrow;
  }
});

/// The payment step, per side, like the website's payment panel:
/// the job seeker sees where to pay and sends a screenshot; the referrer sees their net and confirms or reminds.
class PaymentCard extends ConsumerStatefulWidget {
  const PaymentCard({super.key, required this.requestId, required this.asReferrer, this.onStatusChanged, this.embedded = false});

  final int requestId;
  final bool asReferrer;

  /// Inside a journey step: no card around it and no title (the step says what it is).
  final bool embedded;

  /// Called after a change that moves the request on (confirmed), so the page reloads it.
  final VoidCallback? onStatusChanged;

  @override
  ConsumerState<PaymentCard> createState() => _PaymentCardState();
}

class _PaymentCardState extends ConsumerState<PaymentCard> {
  bool _busy = false;

  Future<void> _do(Future<Payment> Function() call, String okKey, {bool statusChanged = false}) async {
    final t = ref.read(i18nProvider);
    setState(() => _busy = true);
    try {
      await call();
      hapticSuccess();
      ref.invalidate(paymentProvider(widget.requestId));
      if (statusChanged) widget.onStatusChanged?.call();
      if (mounted) showToast(context, t.t(okKey));
    } catch (e) {
      if (mounted) showToast(context, t.error(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _markPaid() async {
    final file = await ref.read(filePickingProvider).pickProof();
    if (file == null) return;
    final api = ref.read(apiProvider);
    await _do(() async => api.markPaid(widget.requestId, (await uploadProof(api, file)).id), 'pay.markedToast');
  }

  Future<void> _confirm() async {
    final t = ref.read(i18nProvider);
    final ok = await confirmSheet(
      context,
      title: t.t('pay.confirmReceived'),
      text: t.t('pay.confirmQuestion'),
      confirmLabel: t.t('pay.confirmReceived'),
      cancelLabel: t.t('common.cancel'),
    );
    if (!ok) return;
    await _do(() => ref.read(apiProvider).confirmPaymentReceived(widget.requestId), 'pay.confirmedToast', statusChanged: true);
  }

  Future<void> _remind() => _do(() => ref.read(apiProvider).remindCandidate(widget.requestId), 'pay.remindedToast');

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final payment = ref.watch(paymentProvider(widget.requestId));
    return switch (payment) {
      AsyncValue(:final error?) => ErrorView(error: error, onRetry: () => ref.invalidate(paymentProvider(widget.requestId))),
      AsyncValue(:final valueOrNull?) => _card(valueOrNull, t),
      AsyncValue(isLoading: true) => const Skeleton(height: 120),
      _ => const SizedBox.shrink(), // no payment yet
    };
  }

  Widget _card(Payment p, I18n t) {
    final theme = Theme.of(context);
    final tone = switch (p.status) {
      PaymentStatus.due => Tone.bad,
      PaymentStatus.markedPaid => Tone.info,
      _ => Tone.good,
    };
    Widget row(String label, String value, {bool strong = false}) => Padding(
      padding: const EdgeInsetsDirectional.only(top: 6),
      child: Row(
        children: [
          Expanded(child: Text(label, style: theme.textTheme.bodyMedium?.copyWith(color: context.colors.muted))),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: strong ? theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700) : null,
            ),
          ),
        ],
      ),
    );
    final direct = p.mode == PayoutMode.direct;

    if (widget.embedded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(alignment: AlignmentDirectional.centerStart, child: ToneChip(t.t('pay.status.${p.status.wire}'), tone)),
          row(t.t('pay.amount'), t.money(p.amount), strong: true),
          const SizedBox(height: 12),
          if (!widget.asReferrer) ..._candidate(p, t, theme) else ..._referrer(p, t, row, direct),
        ],
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // the status chip moves under the title when both don't fit on one line
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Text(t.t('pay.title'), style: theme.textTheme.titleMedium),
                ToneChip(t.t('pay.status.${p.status.wire}'), tone),
              ],
            ),
            row(t.t('pay.amount'), t.money(p.amount), strong: true),
            row(t.t('pay.mode'), t.t('payout.${p.mode.wire}')),
            const SizedBox(height: 12),
            if (!widget.asReferrer) ..._candidate(p, t, theme) else ..._referrer(p, t, row, direct),
          ],
        ),
      ),
    );
  }

  List<Widget> _candidate(Payment p, I18n t, ThemeData theme) {
    final i = p.instructions;
    return [
      if (p.status == PaymentStatus.due && i != null) ...[
        Container(
          padding: const EdgeInsetsDirectional.all(12),
          decoration: BoxDecoration(color: context.colors.tone(Tone.warn).$2, borderRadius: AppRadius.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t.t(p.mode == PayoutMode.direct ? 'pay.payReferrer' : 'pay.payPlatform')),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: SelectableText(
                      i.payTo ?? '—',
                      textDirection: TextDirection.ltr,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: context.colors.brand,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                  if (i.payTo != null)
                    IconButton(
                      tooltip: t.t('m.common.copy'),
                      icon: const Icon(Icons.copy_rounded),
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: i.payTo!));
                        if (mounted) showToast(context, t.t('m.common.copied'), icon: Icons.content_copy_rounded);
                      },
                    ),
                ],
              ),
              if (i.payToName != null) ...[
                const SizedBox(height: 4),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: '${t.t('pay.nameOnInstapay')} '),
                      TextSpan(
                        text: i.payToName,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontFamily: 'monospace'),
                      ),
                    ],
                  ),
                  style: theme.textTheme.bodySmall,
                ),
                Text(t.t('pay.checkName'), style: theme.textTheme.bodySmall),
              ],
              const SizedBox(height: 4),
              Text(t.t('pay.afterTransfer'), style: theme.textTheme.bodySmall),
            ],
          ),
        ),
        const SizedBox(height: 12),
        BusyButton(label: t.t('pay.uploadScreenshot'), busy: _busy, onPressed: _markPaid),
      ],
      if (p.status == PaymentStatus.markedPaid) NoticeBanner(t.t('pay.waitingConfirm'), tone: Tone.info),
      if (p.status == PaymentStatus.confirmed || p.status == PaymentStatus.payoutSent) NoticeBanner(t.t('pay.thanks'), tone: Tone.good),
    ];
  }

  List<Widget> _referrer(Payment p, I18n t, Widget Function(String, String, {bool strong}) row, bool direct) {
    final due = p.status == PaymentStatus.due;
    return [
      if (p.referrerNet != null) ...[
        row(t.t('pay.commission', {'pct': t.number(p.commissionPct)}), t.money(p.commissionAmount ?? 0)),
        row(t.t('pay.net'), t.money(p.referrerNet!), strong: true),
        const SizedBox(height: 12),
      ],
      if (p.status == PaymentStatus.markedPaid) ...[NoticeBanner(t.t('pay.candidateMarked'), tone: Tone.info), const SizedBox(height: 8)],
      if (direct && (due || p.status == PaymentStatus.markedPaid)) ...[
        BusyButton(label: t.t('pay.confirmReceived'), busy: _busy, onPressed: _confirm),
        if (due) ...[const SizedBox(height: 8), OutlinedButton(onPressed: _busy ? null : _remind, child: Text(t.t('pay.remind')))],
      ],
      if (!direct && due) OutlinedButton(onPressed: _busy ? null : _remind, child: Text(t.t('pay.remind'))),
      if (!direct && p.status == PaymentStatus.confirmed) NoticeBanner(t.t('pay.payoutPending'), tone: Tone.info),
      if (p.status == PaymentStatus.payoutSent) NoticeBanner(t.t('pay.payoutSent', {'ref': p.payoutReference ?? ''}), tone: Tone.good),
      if (direct && p.status == PaymentStatus.confirmed) NoticeBanner(t.t('pay.commissionCreated'), tone: Tone.good),
    ];
  }
}
