import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/files.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../common/brand.dart';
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
      appBar: AppBar(actions: [InfoTip(t.t('comm.text'), title: t.t('comm.title')), const SizedBox(width: 12)]),
      body: async.when(
        skipLoadingOnRefresh: true,
        loading: () => const SkeletonList(cardHeight: 110),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(commissionsProvider)),
        data: (list) => RefreshIndicator(
          onRefresh: () => ref.refresh(commissionsProvider.future),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 12, pagePadding, 24),
            children: [
              PageHead(t.t('comm.title'), padding: EdgeInsets.zero),
              const SizedBox(height: 24),
              if (list.any((c) => c.overdue)) ...[NoticeBanner(t.t('comm.overdueBlock')), const SizedBox(height: 12)],
              // our InstaPay, once above the list, while anything is still to pay
              if (list.map((c) => c.instructions).nonNulls.firstOrNull case final how?) ...[
                InstapayBox(how: how, t: t),
                if (how.payTo != null && how.payLink != null) ...[const SizedBox(height: 16), InstapayButton(link: how.payLink!, t: t)],
                const SizedBox(height: 12),
              ],
              if (list.isEmpty) MessageView(icon: Icons.check_circle_outline, text: t.t('m.comm.empty')),
              for (final c in list) _CommissionRow(c),
            ],
          ),
        ),
      ),
    );
  }
}

class _CommissionRow extends ConsumerStatefulWidget {
  const _CommissionRow(this.c);

  final Commission c;

  @override
  ConsumerState<_CommissionRow> createState() => _CommissionRowState();
}

class _CommissionRowState extends ConsumerState<_CommissionRow> {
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
    final muted = theme.textTheme.bodyMedium?.copyWith(color: colors.muted);
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(vertical: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(t.money(c.amount), style: theme.textTheme.titleLarge)),
              Text(label, style: theme.textTheme.labelLarge?.copyWith(color: tone == Tone.info ? colors.brand : colors.tone(tone).$1)),
            ],
          ),
          if (c.dueAt != null && !rejected && c.status != CommissionStatus.confirmed)
            Text(t.t('comm.dueBy', {'t': t.date(c.dueAt, withTime: false)}), style: muted),
          // the admin couldn't accept the proof: say why, and that posting waits for a new one
          if (rejected) ...[
            const SizedBox(height: 8),
            Text(c.rejectReason ?? '', style: theme.textTheme.bodyLarge),
            const SizedBox(height: 4),
            Text(t.t('m.comm.rejectedNext'), style: muted),
          ],
          if (_busy) ...[const SizedBox(height: 12), LinearProgressIndicator(value: _progress, semanticsLabel: t.t('m.common.uploading'))],
          if (c.status != CommissionStatus.confirmed) ...[
            const SizedBox(height: 14),
            if (rejected)
              FilledButton(onPressed: _busy ? null : _upload, child: Text(t.t('m.comm.uploadNew')))
            else
              OutlinedButton(
                onPressed: _busy ? null : _upload,
                child: Text(t.t(c.status == CommissionStatus.proofUploaded ? 'comm.replaceProof' : 'comm.uploadProof')),
              ),
          ],
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              style: startAligned,
              onPressed: () => context.push(Paths.request(c.requestId)),
              child: Text(t.t('comm.request', {'id': c.requestId})),
            ),
          ),
        ],
      ),
    );
  }
}
