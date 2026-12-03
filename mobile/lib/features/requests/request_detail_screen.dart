import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/paths.dart';
import '../../core/api/api.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/catalog.dart';
import '../../core/files.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../../core/privacy.dart';
import '../../core/theme/app_theme.dart';
import '../candidate/cv_links.dart';
import '../common/sheets.dart';
import '../common/widgets.dart';
import 'payment_card.dart';
import 'request_extras.dart';
import 'request_providers.dart';

/// Loads a request; a referrer opening a REQUESTED one moves it to UNDER_REVIEW (the candidate sees it's being looked at).
class RequestDetailController extends AutoDisposeFamilyAsyncNotifier<RequestView, int> {
  @override
  Future<RequestView> build(int id) async {
    final api = ref.watch(apiProvider);
    final r = await api.getRequest(id);
    // one account can be on both sides: the request says which side I am on
    if (r.viewedAsReferrer && r.status == RequestStatus.requested) {
      try {
        final opened = await api.openRequest(id);
        ref.invalidate(historyProvider(id));
        _invalidateLists();
        return opened;
      } catch (_) {
        return r; // still show it; the next action will report the problem
      }
    }
    return r;
  }

  void _invalidateLists() => ref
    ..invalidate(myRequestsProvider)
    ..invalidate(incomingRequestsProvider);

  /// Runs a state change and shows its result right away.
  Future<RequestView> act(Future<RequestView> Function(Api api) call) async {
    final r = await call(ref.read(apiProvider));
    state = AsyncData(r);
    ref.invalidate(historyProvider(arg));
    _invalidateLists();
    return r;
  }

  Future<void> reload() async {
    ref.invalidate(historyProvider(arg));
    state = await AsyncValue.guard(() => ref.read(apiProvider).getRequest(arg));
  }
}

final requestDetailProvider = AsyncNotifierProvider.autoDispose.family<RequestDetailController, RequestView, int>(
  RequestDetailController.new,
);

class RequestDetailScreen extends ConsumerWidget {
  const RequestDetailScreen({super.key, required this.id});

  final int id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final async = ref.watch(requestDetailProvider(id));
    final appBar = AppBar(title: Text(async.valueOrNull?.opportunity.companyName ?? t.t('req.title')));

    return async.when(
      skipLoadingOnRefresh: true,
      loading: () => Scaffold(appBar: appBar, body: const SkeletonList(count: 3, cardHeight: 140)),
      error: (e, _) => Scaffold(
        appBar: appBar,
        body: ErrorView(error: e, onRetry: () => ref.invalidate(requestDetailProvider(id))),
      ),
      data: (r) => _Detail(r: r, appBar: appBar),
    );
  }
}

class _Detail extends ConsumerStatefulWidget {
  const _Detail({required this.r, required this.appBar});

  final RequestView r;
  final PreferredSizeWidget appBar;

  @override
  ConsumerState<_Detail> createState() => _DetailState();
}

class _DetailState extends ConsumerState<_Detail> {
  bool _busy = false;

  RequestView get r => widget.r;
  /// Which side I am on for this request (one account can refer and look for a job).
  bool get _isReferrer => r.viewedAsReferrer;

  Future<void> _run(Future<RequestView> Function(Api api) call, {String? okText}) async {
    final t = ref.read(i18nProvider);
    setState(() => _busy = true);
    try {
      final next = await ref.read(requestDetailProvider(r.id).notifier).act(call);
      hapticSuccess();
      if (mounted) showToast(context, okText ?? t.t('status.${next.status.wire}'));
    } catch (e) {
      if (mounted) showToast(context, t.error(e));
      await ref.read(requestDetailProvider(r.id).notifier).reload();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---------------------------------------------------------------- actions

  Future<void> _reject(I18n t) async {
    final result = await showModalBottomSheet<(RejectionReason, String?)>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => const _RejectSheet(),
    );
    if (result == null) return;
    await _run((api) => api.rejectRequest(r.id, result.$1, feedback: result.$2));
  }

  Future<void> _sentToHr(I18n t) async {
    final proof = await showModalBottomSheet<_ProofChoice>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => const _ReferredSheet(),
    );
    if (proof == null) return;
    await _run((api) async {
      int? fileId;
      if (proof.file != null) fileId = (await uploadProof(api, proof.file!)).id;
      return api.markReferred(r.id, proofFileId: fileId);
    });
  }

  Future<void> _dispute(I18n t) async {
    final text = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => const _DisputeSheet(),
    );
    if (text == null) return;
    setState(() => _busy = true);
    try {
      await ref.read(apiProvider).disputeInterview(r.id, description: text.isEmpty ? null : text);
      hapticSuccess();
      if (mounted) showToast(context, t.t('report.sent'));
    } catch (e) {
      if (mounted) showToast(context, t.error(e));
    } finally {
      await ref.read(requestDetailProvider(r.id).notifier).reload();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _report(I18n t) async {
    final sent = await showReportSheet(context, requestId: r.id, asReferrer: _isReferrer);
    if (!sent) return;
    if (mounted) showToast(context, t.t('report.sent'));
    await ref.read(requestDetailProvider(r.id).notifier).reload();
  }

  Future<void> _confirmThen(
    I18n t, {
    required String title,
    required String text,
    required String confirm,
    required Future<RequestView> Function(Api) call,
  }) async {
    final ok = await confirmSheet(context, title: title, text: text, confirmLabel: confirm, cancelLabel: t.t('common.cancel'));
    if (ok) await _run(call);
  }

  List<Widget> _actions(I18n t) {
    final s = r.status;
    if (_isReferrer) {
      return switch (s) {
        RequestStatus.requested || RequestStatus.underReview => [
          BusyButton(label: t.t('req.accept'), busy: _busy, onPressed: () => _run((api) => api.acceptRequest(r.id))),
          OutlinedButton(onPressed: _busy ? null : () => _reject(t), child: Text(t.t('req.reject'))),
        ],
        RequestStatus.accepted => [BusyButton(label: t.t('req.sentToHr'), busy: _busy, onPressed: () => _sentToHr(t))],
        RequestStatus.referred => [
          BusyButton(
            label: t.t('req.markInterview'),
            busy: _busy,
            onPressed: () => _confirmThen(
              t,
              title: t.t('req.markInterview'),
              text: t.t('m.req.markInterviewText'),
              confirm: t.t('common.confirmBtn'),
              call: (api) => api.markInterview(r.id),
            ),
          ),
        ],
        _ => const [],
      };
    }
    // the referrer reported an interview: the job seeker confirms it (the payment comes next) or says it didn't happen
    if (s == RequestStatus.interviewScheduled && r.interviewConfirmDeadline != null && !r.disputed) {
      return [
        BusyButton(label: t.t('req.confirmInterview'), busy: _busy, onPressed: () => _run((api) => api.confirmInterview(r.id))),
        OutlinedButton(onPressed: _busy ? null : () => _dispute(t), child: Text(t.t('req.disputeInterview'))),
      ];
    }
    if (s == RequestStatus.referred) {
      return [
        BusyButton(
          label: t.t('req.iGotInterview'),
          busy: _busy,
          onPressed: () => _confirmThen(
            t,
            title: t.t('req.iGotInterview'),
            text: t.t('m.req.iGotInterviewText', {'amount': t.money(r.price)}),
            confirm: t.t('common.confirmBtn'),
            call: (api) => api.markInterview(r.id),
          ),
        ),
        OutlinedButton(
          onPressed: _busy
              ? null
              : () => _confirmThen(
                  t,
                  title: t.t('req.notSelected'),
                  text: t.t('m.req.notSelectedText'),
                  confirm: t.t('common.confirmBtn'),
                  call: (api) => api.markNotSelected(r.id),
                ),
          child: Text(t.t('req.notSelected')),
        ),
      ];
    }
    return const [];
  }

  // ---------------------------------------------------------------- page

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final history = ref.watch(historyProvider(r.id)).valueOrNull ?? const <HistoryEntry>[];
    final roleKey = _isReferrer ? 'r' : 'c';
    final next = 'm.next.$roleKey.${r.status.wire}';
    final actions = _actions(t);
    // the chat opens once the referrer opened the request (UNDER_REVIEW) and stays readable afterwards
    final chatOpen =
        r.status != RequestStatus.requested &&
        (r.status == RequestStatus.underReview || r.payoutMode != null || history.any((h) => h.toStatus == RequestStatus.underReview));

    final body = RefreshIndicator(
      onRefresh: () => ref.read(requestDetailProvider(r.id).notifier).reload(),
      child: ListView(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 24),
        children: [
          // header
          InkWell(
            onTap: () => context.push(Paths.opportunity(r.opportunity.id)),
            child: Text(r.opportunity.companyName, style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
          ),
          const SizedBox(height: 4),
          Semantics(
            header: true,
            child: Text(r.opportunity.title, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 6, children: [StatusChip(r.status), if (r.disputed) ToneChip(t.t('req.disputed'), Tone.bad)]),
          // while the candidate still has to confirm an interview the referrer reported, nothing is due yet:
          // the deadline notice below explains the wait instead
          if (t.has(next) && r.interviewConfirmDeadline == null) ...[
            const SizedBox(height: 12),
            NoticeBanner(t.t(next), tone: Tone.info, icon: Icons.lightbulb_outline),
          ],
          ..._reasonBanners(t, history),
          if (r.interviewConfirmDeadline != null) ...[
            const SizedBox(height: 12),
            NoticeBanner(
              t.t(_isReferrer ? 'req.waitingCandidateConfirm' : 'req.confirmInterviewText', {'t': t.date(r.interviewConfirmDeadline)}),
              tone: Tone.info,
              icon: Icons.schedule,
            ),
          ],
          // the payment step, once the interview is confirmed (nothing is due while the job seeker still has to confirm)
          if (paymentStage.contains(r.status) && r.interviewConfirmDeadline == null) ...[
            const SizedBox(height: 16),
            PaymentCard(
              requestId: r.id,
              asReferrer: _isReferrer,
              onStatusChanged: () => ref.read(requestDetailProvider(r.id).notifier).reload(),
            ),
          ],
          const SizedBox(height: 16),
          _PartyCard(r: r, isReferrer: _isReferrer),
          if (chatOpen) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => context.push(Paths.requestChat(r.id)),
              icon: const Icon(Icons.chat_bubble_outline),
              label: Text(t.t('chat.title')),
            ),
          ] else ...[
            const SizedBox(height: 12),
            Text(t.t('chat.opensOnReview'), style: theme.textTheme.bodySmall),
          ],
          // after acceptance (the payout mode is locked then): proofs, the rating once it ended, "Report a problem"
          if (r.payoutMode != null) ...[
            const SizedBox(height: 16),
            ProofsCard(requestId: r.id, status: r.status),
          ],
          if (ratingStage.contains(r.status)) ...[
            const SizedBox(height: 16),
            RatingCard(requestId: r.id, asReferrer: _isReferrer),
          ],
          const SizedBox(height: 16),
          _Timeline(history),
          if (r.payoutMode != null) ...[
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => _report(t),
                icon: const Icon(Icons.flag_outlined),
                label: Text(t.t('report.button')),
              ),
            ),
          ],
        ],
      ),
    );

    if (actions.isEmpty) {
      return Scaffold(
        appBar: widget.appBar,
        body: SafeArea(child: body),
      );
    }
    return StickyActionScaffold(
      appBar: widget.appBar,
      body: body,
      bottom: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < actions.length; i++) ...[if (i > 0) const SizedBox(height: 8), actions[i]],
        ],
      ),
    );
  }

  /// Why a request ended (rejection reason + feedback, refund reasons).
  List<Widget> _reasonBanners(I18n t, List<HistoryEntry> history) {
    final out = <Widget>[];
    if (r.status == RequestStatus.rejected && r.rejectionReason != null) {
      final feedback = history.where((h) => h.toStatus == RequestStatus.rejected).lastOrNull?.reasonText;
      out.add(const SizedBox(height: 12));
      out.add(NoticeBanner([t.t('reason.${r.rejectionReason!.wire}'), if ((feedback ?? '').isNotEmpty) feedback].join('\n')));
    }
    const closing = {RequestStatus.closedByReferrer, RequestStatus.expired, RequestStatus.opportunityDeleted, RequestStatus.cancelled};
    if (closing.contains(r.status)) {
      final code = history.where((h) => h.toStatus == r.status).lastOrNull?.reasonCode;
      if (code != null && t.has('reason.$code')) {
        out.add(const SizedBox(height: 12));
        out.add(NoticeBanner(t.t('reason.$code'), tone: Tone.muted));
      }
    }
    return out;
  }
}

// ---------------------------------------------------------------- the other party

class _PartyCard extends ConsumerStatefulWidget {
  const _PartyCard({required this.r, required this.isReferrer});

  final RequestView r;
  final bool isReferrer;

  @override
  ConsumerState<_PartyCard> createState() => _PartyCardState();
}

class _PartyCardState extends ConsumerState<_PartyCard> {

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final r = widget.r;
    final c = r.candidate;

    Widget row(String label, String value) => Padding(
      padding: const EdgeInsetsDirectional.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 2, child: Text(label, style: theme.textTheme.bodySmall)),
          const SizedBox(width: 12),
          Expanded(
            flex: 3,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );

    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.isReferrer && c != null) ...[
              Row(
                children: [
                  FileAvatar(
                    fileId: c.photoFileId,
                    size: 52,
                    label: c.fullName,
                    fallback: Text(c.fullName.isEmpty ? '?' : c.fullName.characters.first, style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '${t.t('req.candidate')}: ${c.fullName}',
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  // the CV link as sent with the request (website: "Open CV: <name>")
                  if ((c.cvUrl ?? '').isNotEmpty)
                    FilledButton.icon(
                      onPressed: () => openCvLink(context, ref, c.cvUrl!),
                      icon: const Icon(Icons.description_outlined),
                      label: Text(t.t('req.openCvNamed', {'name': c.cvLabel ?? ''})),
                    ),
                  if ((c.linkedinUrl ?? '').isNotEmpty)
                    OutlinedButton.icon(
                      onPressed: () => launchUrl(Uri.parse(c.linkedinUrl!), mode: LaunchMode.externalApplication),
                      icon: const Icon(Icons.open_in_new_rounded),
                      label: Text(t.t('req.linkedin')),
                    ),
                ],
              ),
            ] else ...[
              Text(referrerLabel(r.referrer, t), style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              Text(
                [r.referrer.roleTitle, r.referrer.companyName].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              Text(
                t.t('opp.track', {
                  'referred': t.number(r.referrer.stats.referralsSent),
                  'interviews': t.number(r.referrer.stats.reachedInterview),
                }),
                style: theme.textTheme.bodySmall,
              ),
            ],
            const Divider(height: 24),
            row(t.t('req.price'), t.money(r.price)),
            if (r.payoutMode != null) row(t.t('pay.mode'), t.t('payout.${r.payoutMode!.wire}')),
            if (r.expiresAt != null && r.status.isActive) row(t.t('m.req.expiresAt'), t.date(r.expiresAt)),
            if ((r.message ?? '').isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(t.t('req.message'), style: theme.textTheme.bodySmall),
              const SizedBox(height: 4),
              Text(r.message!, textDirection: textDirOf(r.message!)),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- timeline

class _Timeline extends ConsumerWidget {
  const _Timeline(this.history);

  final List<HistoryEntry> history;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(header: true, child: Text(t.t('req.timeline'), style: theme.textTheme.titleMedium)),
            const SizedBox(height: 8),
            for (final (i, h) in history.indexed)
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Column(
                      children: [
                        Container(
                          width: 12,
                          height: 12,
                          margin: const EdgeInsetsDirectional.only(top: 4),
                          decoration: BoxDecoration(color: context.colors.tone(StatusChip.toneOf(h.toStatus)).$1, shape: BoxShape.circle),
                        ),
                        if (i < history.length - 1) Expanded(child: Container(width: 2, color: theme.dividerColor)),
                      ],
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(bottom: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(t.t('status.${h.toStatus.wire}'), style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text(
                              '${t.date(h.createdAt)} · ${t.t('req.by', {'actor': t.t('actor.${h.actorType.wire}')})}',
                              style: theme.textTheme.bodySmall,
                            ),
                            if (h.reasonCode != null && t.has('reason.${h.reasonCode}')) Text(t.t('reason.${h.reasonCode}')),
                            if ((h.reasonText ?? '').isNotEmpty) Text(h.reasonText!, textDirection: textDirOf(h.reasonText!)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- sheets

class _RejectSheet extends ConsumerStatefulWidget {
  const _RejectSheet();

  @override
  ConsumerState<_RejectSheet> createState() => _RejectSheetState();
}

class _RejectSheetState extends ConsumerState<_RejectSheet> {
  RejectionReason _reason = RejectionReason.cvNotMatch;
  final _feedback = TextEditingController();

  bool get _needsFeedback => _reason == RejectionReason.cvNeedsImprovement || _reason == RejectionReason.other;

  @override
  void initState() {
    super.initState();
    _feedback.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _feedback.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final ok = !_needsFeedback || _feedback.text.trim().isNotEmpty;
    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t.t('req.rejectTitle'), style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(t.t('req.rejectIntro'), style: theme.textTheme.bodySmall),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final reason in const [
                  RejectionReason.roleNotApplicable,
                  RejectionReason.cvNotMatch,
                  RejectionReason.cvNeedsImprovement,
                  RejectionReason.other,
                ])
                  ChoiceChip(
                    label: Text(t.t('reason.${reason.wire}')),
                    selected: reason == _reason,
                    onSelected: (_) => setState(() => _reason = reason),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(t.t('reasonHint.${_reason.wire}'), style: theme.textTheme.bodySmall),
            const SizedBox(height: 16),
            TextField(
              controller: _feedback,
              minLines: 3,
              maxLines: 6,
              maxLength: 2000,
              textDirection: _feedback.text.isEmpty ? null : textDirOf(_feedback.text),
              decoration: InputDecoration(
                labelText: '${t.t('req.feedback')}${_needsFeedback ? '' : ' (${t.t('common.optional')})'}',
                hintText: t.t('req.feedbackPlaceholder'),
                helperText: t.t('req.feedbackHint'),
                helperMaxLines: 3,
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: theme.colorScheme.error),
              onPressed: ok ? () => Navigator.pop(context, (_reason, _feedback.text.trim().isEmpty ? null : _feedback.text.trim())) : null,
              child: Text(t.t('req.reject')),
            ),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: () => Navigator.pop(context), child: Text(t.t('common.cancel'))),
          ],
        ),
      ),
    );
  }
}

class _ProofChoice {
  const _ProofChoice(this.file);

  final PickedFile? file;
}

class _ReferredSheet extends ConsumerStatefulWidget {
  const _ReferredSheet();

  @override
  ConsumerState<_ReferredSheet> createState() => _ReferredSheetState();
}

class _ReferredSheetState extends ConsumerState<_ReferredSheet> {
  PickedFile? _file;
  String? _error;

  Future<void> _pick() async {
    final f = await ref.read(filePickingProvider).pickProof();
    if (f == null) return;
    setState(() {
      _error = f.size > proofMaxBytes ? ref.read(i18nProvider).t('err.FILE_TOO_LARGE') : null;
      _file = f.size > proofMaxBytes ? null : f;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t.t('req.sentToHr'), style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(t.t('m.req.sentToHrText')),
            const SizedBox(height: 16),
            Text('${t.t('req.referralProof')} (${t.t('common.optional')})', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            if (_file == null)
              OutlinedButton.icon(onPressed: _pick, icon: const Icon(Icons.attach_file), label: Text(t.t('chat.attach')))
            else
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(_file!.isPdf ? Icons.picture_as_pdf_outlined : Icons.image_outlined),
                title: Text(_file!.name),
                subtitle: Text(fileSize(_file!.size)),
                trailing: IconButton(
                  tooltip: t.t('candidate.remove'),
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _file = null),
                ),
              ),
            if (_error != null) ...[const SizedBox(height: 8), NoticeBanner(_error!)],
            const SizedBox(height: 16),
            FilledButton(onPressed: () => Navigator.pop(context, _ProofChoice(_file)), child: Text(t.t('common.confirmBtn'))),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: () => Navigator.pop(context), child: Text(t.t('common.cancel'))),
          ],
        ),
      ),
    );
  }
}

/// "The interview didn't happen": an optional description for our team. Returns the text ('' = none), null = cancelled.
class _DisputeSheet extends ConsumerStatefulWidget {
  const _DisputeSheet();

  @override
  ConsumerState<_DisputeSheet> createState() => _DisputeSheetState();
}

class _DisputeSheetState extends ConsumerState<_DisputeSheet> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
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
            Text(t.t('req.disputeInterview'), style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(t.t('req.disputeText'), style: theme.textTheme.bodySmall),
            const SizedBox(height: 12),
            TextField(controller: _text, minLines: 3, maxLines: 6, maxLength: 2000),
            const SizedBox(height: 8),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: theme.colorScheme.error, foregroundColor: theme.colorScheme.onError),
              onPressed: () => Navigator.pop(context, _text.text.trim()),
              child: Text(t.t('common.submit')),
            ),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: () => Navigator.pop(context), child: Text(t.t('common.cancel'))),
          ],
        ),
      ),
    );
  }
}
