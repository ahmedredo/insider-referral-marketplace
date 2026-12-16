import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/files.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../common/instapay_box.dart';
import '../common/sheets.dart';
import '../common/widgets.dart';
import 'referrer_providers.dart';

/// Direct payouts: the platform's share the referrer owes. An overdue one blocks accepting new requests.
class CommissionsScreen extends ConsumerWidget {
  const CommissionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final async = ref.watch(commissionsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(t.t('comm.title')), actions: [InfoTip(t.t('comm.text'), title: t.t('comm.title'))]),
      body: async.when(
        skipLoadingOnRefresh: true,
        loading: () => const SkeletonList(cardHeight: 110),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(commissionsProvider)),
        data: (list) => RefreshIndicator(
          onRefresh: () => ref.refresh(commissionsProvider.future),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsetsDirectional.all(16),
            children: [
              if (list.any((c) => c.overdue)) ...[NoticeBanner(t.t('comm.overdueBlock')), const SizedBox(height: 12)],
              // our InstaPay, once above the list, while anything is still to pay
              if (list.map((c) => c.instructions).nonNulls.firstOrNull case final how?) ...[
                InstapayBox(how: how, introKey: 'comm.payTo', t: t),
                const SizedBox(height: 12),
              ],

              if (list.isEmpty) MessageView(icon: Icons.check_circle_outline, text: t.t('m.comm.empty')),
              for (final c in list) ...[_CommissionCard(c), const SizedBox(height: 12)],
            ],
          ),
        ),
      ),
    );
  }
}

class _CommissionCard extends ConsumerStatefulWidget {
  const _CommissionCard(this.c);

  final Commission c;

  @override
  ConsumerState<_CommissionCard> createState() => _CommissionCardState();
}

class _CommissionCardState extends ConsumerState<_CommissionCard> {
  bool _busy = false;
  double? _progress;

  Future<void> _upload() async {
    final t = ref.read(i18nProvider);
    final f = await ref.read(filePickingProvider).pickProof();
    if (f == null) return;
    setState(() {
      _busy = true;
      _progress = null;
    });
    try {
      final api = ref.read(apiProvider);
      final info = await uploadProof(
        api,
        f,
        onProgress: (s, total) {
          if (total > 0 && mounted) setState(() => _progress = s / total);
        },
      );
      await api.uploadCommissionProof(widget.c.id, info.id);
      hapticSuccess();
      ref.invalidate(commissionsProvider);
      if (mounted) showToast(context, t.t('comm.proofSent'));
    } catch (e) {
      if (mounted) showToast(context, t.error(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = widget.c;
    final rejected = c.status == CommissionStatus.proofRejected;
    final (label, tone) = c.overdue
        ? (t.t('comm.overdue'), Tone.bad)
        : (
            t.t('comm.status.${c.status.wire}'),
            switch (c.status) {
              CommissionStatus.confirmed => Tone.good,
              CommissionStatus.proofRejected => Tone.bad,
              _ => Tone.info,
            },
          );
    final colors = context.colors;
    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(t.money(c.amount), style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                ),
                ToneChip(label, tone),
              ],
            ),
            TextButton(
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              onPressed: () => context.push(Paths.request(c.requestId)),
              child: Text(t.t('comm.request', {'id': c.requestId})),
            ),
            if (c.dueAt != null && !rejected) Text(t.t('comm.dueBy', {'t': t.date(c.dueAt)}), style: theme.textTheme.bodySmall),
            // the admin couldn't accept the proof: say why, and that posting waits for a new one
            if (rejected) ...[
              const SizedBox(height: 4),
              Container(
                width: double.infinity,
                padding: const EdgeInsetsDirectional.all(12),
                decoration: BoxDecoration(
                  color: colors.bad.withValues(alpha: .08),
                  borderRadius: AppRadius.sm,
                  border: Border.all(color: colors.bad.withValues(alpha: .3)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.report_gmailerrorred_rounded, size: 20, color: colors.bad),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(t.t('m.comm.rejectedWhy'), style: theme.textTheme.labelLarge),
                          const SizedBox(height: 2),
                          Text(c.rejectReason ?? '', style: theme.textTheme.bodyMedium),
                          const SizedBox(height: 6),
                          Text(t.t('m.comm.rejectedNext'), style: theme.textTheme.bodySmall?.copyWith(color: colors.muted)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (_busy) ...[const SizedBox(height: 8), LinearProgressIndicator(value: _progress, semanticsLabel: t.t('m.common.uploading'))],
            if (c.status != CommissionStatus.confirmed) ...[
              const SizedBox(height: 8),
              if (rejected)
                FilledButton.icon(
                  onPressed: _busy ? null : _upload,
                  icon: const Icon(Icons.upload_file_rounded),
                  label: Text(t.t('m.comm.uploadNew')),
                )
              else
                OutlinedButton.icon(
                  onPressed: _busy ? null : _upload,
                  icon: const Icon(Icons.upload_file_rounded),
                  label: Text(t.t(c.status == CommissionStatus.proofUploaded ? 'comm.replaceProof' : 'comm.uploadProof')),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
