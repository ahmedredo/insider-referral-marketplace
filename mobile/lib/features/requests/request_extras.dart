import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_error.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/catalog.dart';
import '../../core/files.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../common/sheets.dart';
import '../common/widgets.dart';

// The parts of the request page that come after acceptance, like the website: proofs, "Report a problem"
// and the rating once the request has ended.

const _referredOrLater = {
  RequestStatus.referred,
  RequestStatus.interviewScheduled,
  RequestStatus.paid,
  RequestStatus.completed,
  RequestStatus.notSelected,
};
const _interviewOrLater = {RequestStatus.interviewScheduled, RequestStatus.paid, RequestStatus.completed};

/// Ratings are given once a request has ended this way.
const ratingStage = {RequestStatus.completed, RequestStatus.notSelected};

final proofsProvider = FutureProvider.autoDispose.family<List<Proof>, int>((ref, id) => ref.watch(apiProvider).listProofs(id));

/// My rating of this request, or null while I haven't rated (404).
final myRatingProvider = FutureProvider.autoDispose.family<Rating?, int>((ref, id) async {
  try {
    return await ref.watch(apiProvider).myRating(id);
  } on ApiError catch (e) {
    if (e.status == 404) return null;
    rethrow;
  }
});

// ---------------------------------------------------------------- proofs

/// Proofs both sides uploaded (referral, interview invitation, …); each side can add the ones its stage allows.
class ProofsCard extends ConsumerStatefulWidget {
  const ProofsCard({super.key, required this.requestId, required this.status});

  final int requestId;
  final RequestStatus status;

  @override
  ConsumerState<ProofsCard> createState() => _ProofsCardState();
}

class _ProofsCardState extends ConsumerState<ProofsCard> {
  bool _busy = false;

  List<ProofType> get _allowed => [
    if (_referredOrLater.contains(widget.status)) ProofType.referral,
    if (_interviewOrLater.contains(widget.status)) ProofType.interview,
  ];

  Future<void> _add() async {
    final t = ref.read(i18nProvider);
    final allowed = _allowed;
    final type = allowed.length == 1
        ? allowed.first
        : await showChoiceSheet<ProofType>(
            context,
            title: t.t('proof.add'),
            options: [for (final p in allowed) (p, t.t('proof.type.${p.wire}'))],
          );
    if (type == null) return;
    final file = await ref.read(filePickingProvider).pickProof();
    if (file == null) return;
    setState(() => _busy = true);
    try {
      final api = ref.read(apiProvider);
      await api.addProof(widget.requestId, type, (await uploadProof(api, file)).id);
      hapticSuccess();
      ref.invalidate(proofsProvider(widget.requestId));
      if (mounted) showToast(context, t.t('proof.added'));
    } catch (e) {
      if (mounted) showToast(context, t.error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final proofs = ref.watch(proofsProvider(widget.requestId));
    final list = proofs.valueOrNull ?? const <Proof>[];
    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(header: true, child: Text(t.t('proof.title'), style: theme.textTheme.titleMedium)),
            if (proofs.hasError)
              ErrorView(error: proofs.error!, onRetry: () => ref.invalidate(proofsProvider(widget.requestId)))
            else if (proofs.isLoading && list.isEmpty)
              const Padding(padding: EdgeInsetsDirectional.only(top: 8), child: Skeleton(height: 40))
            else if (list.isEmpty)
              Padding(
                padding: const EdgeInsetsDirectional.only(top: 8),
                child: Text(t.t('proof.none'), style: theme.textTheme.bodySmall),
              ),
            for (final p in list)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(t.t('proof.type.${p.type.wire}')),
                subtitle: Text('${t.t(p.mine ? 'chat.you' : 'actor.${p.uploadedByRole.wire}')} · ${t.date(p.createdAt)}'),
                trailing: TextButton(
                  onPressed: () async {
                    try {
                      await openStoredFile(ref, p.fileId);
                    } catch (e) {
                      if (context.mounted) showToast(context, t.error(e));
                    }
                  },
                  child: Text(t.t('common.view')),
                ),
              ),
            if (_allowed.isNotEmpty)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: _busy ? null : _add,
                  icon: _busy
                      ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.add),
                  label: Text(t.t('proof.add')),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- report

/// Report reasons per side, like the website.
List<ReportReason> reportReasonsFor({required bool asReferrer}) => asReferrer
    ? const [ReportReason.didNotPay, ReportReason.fakeProfile, ReportReason.abuse, ReportReason.other]
    : const [ReportReason.didNotRefer, ReportReason.fakeProfile, ReportReason.abuse, ReportReason.other];

/// Opens the "Report a problem" sheet and sends the report. True when sent.
Future<bool> showReportSheet(BuildContext context, {required int requestId, required bool asReferrer}) async {
  final sent = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (_) => _ReportSheet(requestId: requestId, asReferrer: asReferrer),
  );
  return sent ?? false;
}

class _ReportSheet extends ConsumerStatefulWidget {
  const _ReportSheet({required this.requestId, required this.asReferrer});

  final int requestId;
  final bool asReferrer;

  @override
  ConsumerState<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends ConsumerState<_ReportSheet> {
  late ReportReason _reason = reportReasonsFor(asReferrer: widget.asReferrer)[1]; // FAKE_PROFILE, like the website
  final _text = TextEditingController();
  final _files = <PickedFile>[];
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final f = await ref.read(filePickingProvider).pickProof();
    if (f == null) return;
    setState(() {
      _error = f.size > proofMaxBytes ? ref.read(i18nProvider).t('err.FILE_TOO_LARGE') : null;
      if (f.size <= proofMaxBytes) _files.add(f);
    });
  }

  Future<void> _send() async {
    final t = ref.read(i18nProvider);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = ref.read(apiProvider);
      final ids = [for (final f in _files) (await uploadProof(api, f, purpose: FilePurpose.reportAttachment)).id];
      await api.createReport(widget.requestId, _reason, _text.text.trim(), attachmentFileIds: ids);
      hapticSuccess();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = t.error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t.t('report.title'), style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(t.t('report.text'), style: theme.textTheme.bodySmall),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in reportReasonsFor(asReferrer: widget.asReferrer))
                  ChoiceChip(
                    label: Text(t.t('report.reason.${r.wire}')),
                    selected: r == _reason,
                    onSelected: (_) => setState(() => _reason = r),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _text,
              minLines: 3,
              maxLines: 6,
              maxLength: 4000,
              decoration: InputDecoration(labelText: t.t('report.describe'), alignLabelWithHint: true),
            ),
            Text('${t.t('report.attachments')} (${t.t('common.optional')})', style: theme.textTheme.titleSmall),
            for (final (i, f) in _files.indexed)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(f.isPdf ? Icons.picture_as_pdf_outlined : Icons.image_outlined),
                title: Text(f.name),
                subtitle: Text(fileSize(f.size)),
                trailing: IconButton(
                  tooltip: t.t('common.remove'),
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _files.removeAt(i)),
                ),
              ),
            if (_files.length < 10)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(onPressed: _busy ? null : _pick, icon: const Icon(Icons.attach_file), label: Text(t.t('chat.attach'))),
              ),
            if (_error != null) ...[const SizedBox(height: 8), NoticeBanner(_error!)],
            const SizedBox(height: 16),
            BusyButton(
              label: t.t('report.send'),
              busy: _busy,
              onPressed: _text.text.trim().isEmpty ? null : _send,
            ),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: Text(t.t('common.cancel'))),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- rating

/// "Rate your referrer" / "Rate the candidate" once the request ended; shows my rating once given.
class RatingCard extends ConsumerStatefulWidget {
  const RatingCard({super.key, required this.requestId, required this.asReferrer});

  final int requestId;
  final bool asReferrer;

  @override
  ConsumerState<RatingCard> createState() => _RatingCardState();
}

class _RatingCardState extends ConsumerState<RatingCard> {
  int _stars = 0;
  bool _busy = false;
  final _comment = TextEditingController();

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _rate() async {
    final t = ref.read(i18nProvider);
    setState(() => _busy = true);
    try {
      final c = _comment.text.trim();
      await ref.read(apiProvider).rate(widget.requestId, _stars, comment: c.isEmpty ? null : c);
      hapticSuccess();
      ref.invalidate(myRatingProvider(widget.requestId));
      if (mounted) showToast(context, t.t('rate.thanks'));
    } catch (e) {
      if (mounted) showToast(context, t.error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _starRow(int value, {ValueChanged<int>? onTap}) {
    final t = ref.read(i18nProvider);
    return Row(
      children: [
        for (var s = 1; s <= 5; s++)
          IconButton(
            tooltip: onTap == null ? null : '$s / 5',
            visualDensity: VisualDensity.compact,
            isSelected: s <= value,
            onPressed: onTap == null ? null : () => onTap(s),
            icon: Icon(
              s <= value ? Icons.star_rounded : Icons.star_outline_rounded,
              color: s <= value ? context.colors.star : context.colors.lineStrong,
              size: 32,
              semanticLabel: onTap == null ? t.t('m.rate.stars', {'n': value}) : null,
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final mine = ref.watch(myRatingProvider(widget.requestId));
    if (mine.isLoading && !mine.hasValue) return const Skeleton(height: 120);
    final rating = mine.valueOrNull;
    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(t.t(widget.asReferrer ? 'rate.titleCandidate' : 'rate.titleReferrer'), style: theme.textTheme.titleMedium),
            ),
            const SizedBox(height: 4),
            if (rating != null) ...[
              _starRow(rating.stars),
              if ((rating.comment ?? '').isNotEmpty) Text(rating.comment!, textDirection: textDirOf(rating.comment!)),
              const SizedBox(height: 4),
              Text(t.t('rate.thanks'), style: theme.textTheme.bodySmall),
            ] else ...[
              _starRow(_stars, onTap: (s) => setState(() => _stars = s)),
              TextField(
                controller: _comment,
                minLines: 2,
                maxLines: 4,
                maxLength: 2000,
                decoration: InputDecoration(hintText: t.t('rate.comment')),
              ),
              if (widget.asReferrer) Text(t.t('rate.adminOnly'), style: theme.textTheme.bodySmall),
              const SizedBox(height: 8),
              BusyButton(label: t.t('common.submit'), busy: _busy, onPressed: _stars == 0 ? null : _rate),
            ],
          ],
        ),
      ),
    );
  }
}
