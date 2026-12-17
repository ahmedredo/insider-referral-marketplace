import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/paths.dart';
import '../../core/api/api.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/catalog.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../../core/privacy.dart';
import '../../core/realtime.dart';
import '../../core/theme/app_theme.dart';
import '../candidate/cv_links.dart';
import '../chat/chat_screen.dart' show ChatScreen, chatLive;
import '../common/sheets.dart';
import '../common/side_theme.dart';
import '../common/widgets.dart';
import 'payment_card.dart';
import 'request_extras.dart';
import '../common/wide_layout.dart';
import 'request_providers.dart';

/// Loads a request; a referrer opening a REQUESTED one moves it to UNDER_REVIEW (the candidate sees it's being looked at).
class RequestDetailController extends AutoDisposeFamilyAsyncNotifier<RequestView, int> {
  @override
  Future<RequestView> build(int id) async {
    final api = ref.watch(apiProvider);
    // live: the referrer's first message opens the chat here without a pull-to-refresh; after a dropped
    // connection, fetch what changed meanwhile
    final rt = ref.watch(realtimeProvider);
    final subs = [
      rt.chat.where((m) => m.requestId == id).listen((_) {
        if (state.valueOrNull?.chatStarted == false) reload();
      }),
      rt.reconnected.listen((_) => reload()),
    ];
    ref.onDispose(() {
      for (final s in subs) {
        s.cancel();
      }
    });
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
      data: (r) => SideTheme(referring: r.viewedAsReferrer, child: _Detail(r: r, appBar: appBar)),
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

  /// A free referral (price 0): no consultation fee, no payment, no commission.
  bool get _free => r.price == 0;

  Future<void> _run(Future<RequestView> Function(Api api) call, {String? okText}) async {
    final t = ref.read(i18nProvider);
    setState(() => _busy = true);
    try {
      final next = await ref.read(requestDetailProvider(r.id).notifier).act(call);
      hapticSuccess();
      if (mounted) showToast(context, okText ?? t.t('status.${next.status.wire}'));
    } catch (e) {
      if (mounted) showToast(context, t.error(e), error: true);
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
    final ok = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => const _ReferredSheet(),
    );
    if (ok != true) return;
    await _run((api) => api.markReferred(r.id));
  }

  /// "I can't refer them" (accepted, not referred yet): closes the request after a confirmation.
  Future<void> _cannotRefer(I18n t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(t.t('req.ask.cannotReferConfirm')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t.t('common.cancel'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t.t('req.ask.cannotRefer'))),
        ],
      ),
    );
    if (ok != true) return;
    await _run((api) => api.cannotRefer(r.id));
  }

  /// Only the referrer is asked, shortly before an accepted / referred request closes; yes gives it more time.
  Widget _askCard(I18n t) {
    final accepted = r.status == RequestStatus.accepted;
    final c = context.colors;
    return Card(
      key: const ValueKey('ask-to-extend'),
      color: c.brandSoft,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.schedule_rounded, size: 20, color: c.brand),
                const SizedBox(width: 8),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      t.t(accepted ? 'req.ask.acceptedTitle' : 'req.ask.referredTitle'),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(t.t(accepted ? 'req.ask.acceptedText' : 'req.ask.referredText', {'t': t.date(r.expiresAt, withTime: false)})),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                BusyButton(
                  label: t.t(accepted ? 'req.ask.acceptedYes' : 'req.ask.referredYes'),
                  busy: _busy,
                  onPressed: () => _run((api) => api.extendRequest(r.id), okText: t.t('m.j.moreTimeAdded')),
                ),
                if (accepted) OutlinedButton(onPressed: _busy ? null : () => _cannotRefer(t), child: Text(t.t('req.ask.cannotRefer'))),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// "Any news from the company?", asked of the job seeker every week while referred. Paid referral: unanswered
  /// for 2 days, they can't send new requests until they answer. Only "I got an interview" reaches the referrer.
  Widget _statusCheckCard(I18n t, Map<String, Object?> args) {
    final c = context.colors;
    final theme = Theme.of(context);
    final locksAt = r.statusCheckLocksAt;
    final locked = locksAt != null && !locksAt.isAfter(DateTime.now());
    return Card(
      key: const ValueKey('status-check'),
      color: c.brandSoft,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.help_outline_rounded, size: 20, color: c.brand),
                const SizedBox(width: 8),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(t.t('m.check.title', {'company': r.opportunity.companyName}), style: theme.textTheme.titleSmall),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(t.t('m.check.text', {'title': r.opportunity.title})),
            if (locksAt != null) ...[
              const SizedBox(height: 6),
              Text(
                locked ? t.t('m.check.locked') : t.t('m.check.answerBy', {'t': t.date(locksAt)}),
                style: theme.textTheme.bodySmall?.copyWith(color: c.warn, fontWeight: FontWeight.w600),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                BusyButton(
                  label: t.t('m.check.interview'),
                  busy: _busy,
                  onPressed: () => _interviewThen(t, args, (api) => api.answerStatusCheck(r.id, 'INTERVIEW')),
                ),
                OutlinedButton(
                  onPressed: _busy ? null : () => _run((api) => api.answerStatusCheck(r.id, 'NOT_YET'), okText: t.t('m.check.notYetDone')),
                  child: Text(t.t('m.check.notYet')),
                ),
                OutlinedButton(onPressed: _busy ? null : () => _rejected(t), child: Text(t.t('m.check.rejected'))),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _rejected(I18n t) => _explainThen(
    icon: Icons.sentiment_neutral_rounded,
    title: t.t('m.check.rejectedTitle'),
    lines: [t.t('m.check.rejectedL1'), t.t('m.check.rejectedL2')],
    confirm: t.t('m.check.rejectedConfirm'),
    call: (api) => api.answerStatusCheck(r.id, 'REJECTED'),
  );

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
      if (mounted) showToast(context, t.error(e), error: true);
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

  /// Says what a step means (what happens next, what it costs) before doing it.
  Future<void> _explainThen({
    required IconData icon,
    required String title,
    required List<String> lines,
    required String confirm,
    required Future<RequestView> Function(Api) call,
  }) async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => _ExplainSheet(icon: icon, title: title, lines: lines, confirm: confirm),
    );
    if (ok == true) await _run(call);
  }

  /// "I got an interview" / confirming the one the referrer reported: from here on the job seeker pays.
  Future<void> _interviewThen(I18n t, Map<String, Object?> args, Future<RequestView> Function(Api) call) => _explainThen(
    icon: Icons.celebration_rounded,
    title: t.t('m.j.sheet.c.title'),
    lines: [
      // the reward for telling us: they can message the referrer to prepare, even if the referrer hasn't written yet
      if (!_free) t.t('m.j.sheet.c.prep', args),
      for (final l in ['l1', 'l2', 'l3']) t.t(t.freeKey('m.j.sheet.c.$l', _free), args),
    ],
    confirm: t.t('m.j.btn.yesGotIt'),
    call: call,
  );

  // ---------------------------------------------------------------- the open step

  /// The step that is open now: whose turn it is, one friendly line, and the buttons for it.
  _Now _now(I18n t, Payment? pay, String other) {
    final side = _isReferrer ? 'r' : 'c';
    final args = <String, Object?>{'name': other, 'amount': t.money(r.price)};
    String say(String key) => t.t(t.freeKey('m.j.now.$side.$key', _free), args);
    final mine = _isReferrer ? Turn.me : Turn.them;
    final theirs = _isReferrer ? Turn.them : Turn.me;

    if (r.disputed) return _Now(Turn.team, t.t('m.j.now.DISPUTED'));

    switch (r.status) {
      case RequestStatus.requested:
      case RequestStatus.underReview:
        if (!_isReferrer) return _Now(Turn.them, say(r.status.wire));
        final cv = r.candidate?.cvUrl ?? '';
        return _Now(Turn.me, say('UNDER_REVIEW'), [
          if (cv.isNotEmpty)
            FilledButton.tonalIcon(
              onPressed: () => openCvLink(context, ref, cv),
              icon: const Icon(Icons.description_outlined, size: 18),
              label: Text(t.t('m.j.btn.openCv')),
            ),
          BusyButton(label: t.t('req.accept'), busy: _busy, onPressed: () => _run((api) => api.acceptRequest(r.id))),
          OutlinedButton(onPressed: _busy ? null : () => _reject(t), child: Text(t.t('m.j.btn.notMatch'))),
        ]);
      case RequestStatus.accepted:
        return _Now(mine, say('ACCEPTED'), [
          if (_isReferrer) BusyButton(label: t.t('m.j.btn.referred'), busy: _busy, onPressed: () => _sentToHr(t)),
        ]);
      case RequestStatus.referred:
        if (_isReferrer) {
          return _Now(Turn.me, say('REFERRED'), [
            BusyButton(
              label: t.t('m.j.btn.theyGotInterview'),
              busy: _busy,
              onPressed: () => _explainThen(
                icon: Icons.event_available_rounded,
                title: t.t('m.j.sheet.r.title'),
                lines: [t.t('m.j.sheet.r.l1', args), t.t(t.freeKey('m.j.sheet.r.l2', _free), args)],
                confirm: t.t('m.j.btn.yesTheyGotOne'),
                call: (api) => api.markInterview(r.id),
              ),
            ),
          ]);
        }
        // no "no interview" button here: the job seeker is asked every week ("Any news?", the card above), and
        // without an interview in 2 months the request closes by itself (nothing to pay)
        return _Now(Turn.me, say('REFERRED'), [
          BusyButton(label: t.t(t.freeKey('m.j.btn.gotInterview', _free)), busy: _busy, onPressed: () => _interviewThen(t, args, (api) => api.markInterview(r.id))),
        ]);
      case RequestStatus.interviewScheduled when r.awaitingInterviewConfirm:
        // the referrer reported it: the job seeker says yes (and pays) or that it didn't happen
        return _Now(theirs, say('CONFIRM'), [
          if (!_isReferrer) ...[
            BusyButton(
              label: t.t('m.j.btn.confirmInterview'),
              busy: _busy,
              onPressed: () => _interviewThen(t, args, (api) => api.confirmInterview(r.id)),
            ),
            OutlinedButton(onPressed: _busy ? null : () => _dispute(t), child: Text(t.t('req.disputeInterview'))),
          ],
        ]);
      case RequestStatus.interviewScheduled:
      case RequestStatus.paid:
        final turn = r.status == RequestStatus.paid
            ? Turn.none
            : switch (pay?.status) {
                PaymentStatus.due => theirs,
                PaymentStatus.markedPaid => pay!.mode == PayoutMode.direct ? mine : Turn.team,
                _ => Turn.none,
              };
        return _Now(
          turn,
          say(r.status == RequestStatus.paid ? 'PAID' : 'PAY'),
          const [],
          PaymentCard(
            requestId: r.id,
            asReferrer: _isReferrer,
            embedded: true,
            onStatusChanged: () => ref.read(requestDetailProvider(r.id).notifier).reload(),
          ),
        );
      default:
        return const _Now(Turn.none, '');
    }
  }

  /// The referrer's written feedback on a rejection (older requests: from the history).
  String? _feedback(List<HistoryEntry> history) {
    final text = r.rejectionFeedback ??
        history.where((h) => h.toStatus == RequestStatus.rejected).lastOrNull?.reasonText;
    return text == null || text.trim().isEmpty ? null : text.trim();
  }

  /// Why a request ended early, in one or two lines (null = nothing to add).
  String? _endNote(I18n t, List<HistoryEntry> history) {
    final last = history.where((h) => h.toStatus == r.status).lastOrNull;
    switch (r.status) {
      case RequestStatus.rejected:
        // the written feedback has its own card at the top of the page
        return r.rejectionReason == null ? null : t.t('reason.${r.rejectionReason!.wire}');
      case RequestStatus.notSelected:
        return t.t('m.j.end.NOT_SELECTED');
      case RequestStatus.cancelled when (last?.fromStatus == RequestStatus.interviewScheduled):
        return t.t('m.j.end.CANCELLED');
      default:
        final code = last?.reasonCode;
        return code != null && t.has('reason.$code') ? t.t('reason.$code') : null;
    }
  }

  // ---------------------------------------------------------------- page

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final history = ref.watch(historyProvider(r.id)).valueOrNull ?? const <HistoryEntry>[];
    // a free referral (price 0) has no payment
    final pay = !_free && paymentStage.contains(r.status) && !r.awaitingInterviewConfirm
        ? ref.watch(paymentProvider(r.id)).valueOrNull
        : null;
    final other = _isReferrer
        ? ((r.candidate?.fullName ?? '').isEmpty ? t.t('req.candidate') : r.candidate!.fullName)
        : referrerLabel(r.referrer, t);
    final journey = journeyOf(r, history);
    final now = journey.current == null ? null : _now(t, pay, other);
    final turn = journey.ended != null
        ? Turn.ended
        : r.status == RequestStatus.completed
        ? Turn.done
        : now?.turn ?? Turn.none;

    // on a laptop (web app) the chat sits beside the request instead of a page of its own
    final chatBeside = cardColumns(context) > 1;
    final details = RefreshIndicator(
          onRefresh: () => ref.read(requestDetailProvider(r.id).notifier).reload(),
          child: ListView(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 24),
            children: [
              _Hero(r: r, turn: turn, other: other),
              const SizedBox(height: 12),
              if (_isReferrer && r.askToExtend) ...[_askCard(t), const SizedBox(height: 12)],
              if (!_isReferrer && r.statusCheck) ...[
                _statusCheckCard(t, {'name': other, 'amount': t.money(r.price)}),
                const SizedBox(height: 12),
              ],
              if (r.status == RequestStatus.rejected && _feedback(history) != null) ...[
                _FeedbackCard(r: r, feedback: _feedback(history)!, isReferrer: _isReferrer),
                const SizedBox(height: 12),
              ],
              _JourneyCard(
                r: r,
                journey: journey,
                history: history,
                isReferrer: _isReferrer,
                other: other,
                now: now,
                endNote: journey.ended == null ? null : _endNote(t, history),
              ),
              const SizedBox(height: 12),
              _PartyCard(r: r, isReferrer: _isReferrer),
              if (!chatBeside) ...[const SizedBox(height: 12), _ChatTile(r: r, history: history)],
              // after acceptance (the payout mode is locked then): proofs and "Report a problem"
              if (r.payoutMode != null) ...[
                const SizedBox(height: 12),
                ProofsCard(requestId: r.id, status: r.status),
              ],
              const SizedBox(height: 12),
              _Timeline(history),
              if (r.payoutMode != null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: () => _report(t),
                    icon: const Icon(Icons.flag_outlined, size: 18),
                    label: Text(t.t('report.button')),
                  ),
                ),
            ],
          ),
        );

    return Scaffold(
      appBar: widget.appBar,
      body: SafeArea(
        child: !chatBeside
            ? details
            : Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(flex: 5, child: details),
                  Expanded(
                    flex: 4,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(4, 8, 16, 16),
                      child: _ChatTile.opens(r, history)
                          ? DecoratedBox(
                              decoration: BoxDecoration(border: Border.all(color: context.colors.line), borderRadius: AppRadius.md),
                              child: ClipRRect(borderRadius: AppRadius.md, child: ChatScreen(requestId: r.id, embedded: true)),
                            )
                          : Align(alignment: Alignment.topCenter, child: _ChatTile(r: r, history: history)),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// A rejected request: the referrer's reason and written feedback, where the job seeker sees it first.
class _FeedbackCard extends ConsumerWidget {
  const _FeedbackCard({required this.r, required this.feedback, required this.isReferrer});

  final RequestView r;
  final String feedback;
  final bool isReferrer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    return Card(
      color: c.brandSoft,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.rate_review_outlined, size: 20, color: c.brand),
                const SizedBox(width: 8),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      t.t(isReferrer ? 'm.req.feedback.yours' : 'm.req.feedback.title'),
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ),
            if (r.rejectionReason != null) ...[
              const SizedBox(height: 6),
              Text(
                t.t('reason.${r.rejectionReason!.wire}'),
                style: theme.textTheme.labelLarge?.copyWith(color: c.brand, fontWeight: FontWeight.w700),
              ),
            ],
            const SizedBox(height: 6),
            SelectableText('“$feedback”', style: theme.textTheme.bodyLarge?.copyWith(height: 1.4)),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- the journey

/// Whose move it is now. [ended] / [done]: the request is over.
enum Turn { me, them, team, none, done, ended }

/// The open step: whose turn, one friendly line, its buttons and (for the payment) the payment panel.
class _Now {
  const _Now(this.turn, this.text, [this.actions = const [], this.extra]);

  final Turn turn;
  final String text;
  final List<Widget> actions;
  final Widget? extra;
}

/// The seven steps everyone goes through: sent, CV opened, accepted, referred to HR, interview, payment, done.
const journeySteps = 7;

/// How many steps a status means are done (requested = "sent" done = 1 … completed = all 7).
int stepsDone(RequestStatus s) => switch (s) {
  RequestStatus.requested => 1,
  RequestStatus.underReview => 2,
  RequestStatus.accepted => 3,
  RequestStatus.referred => 4,
  RequestStatus.interviewScheduled => 5,
  RequestStatus.paid => 6,
  RequestStatus.completed => 7,
  _ => 0,
};

/// Where a request is: [done] steps ticked; the next one is open, unless it [ended] early (shown in its place).
class Journey {
  const Journey(this.done, [this.ended]);

  final int done;
  final RequestStatus? ended;

  /// The open step's index, or null when it ended or is complete.
  int? get current => ended != null || done >= journeySteps ? null : done;
}

Journey journeyOf(RequestView r, List<HistoryEntry> history) {
  final s = r.status;
  if (s.isActive || s == RequestStatus.completed) {
    // an interview the job seeker still has to confirm (or that is disputed) keeps the interview step open
    final waiting = s == RequestStatus.interviewScheduled && (r.awaitingInterviewConfirm || r.disputed);
    return Journey(waiting ? 4 : stepsDone(s));
  }
  // ended early: as far as it got, then the end in place of the next step
  var done = history.fold(0, (m, h) => stepsDone(h.toStatus) > m ? stepsDone(h.toStatus) : m);
  if (s == RequestStatus.rejected && done < 2) done = 2;
  if (s == RequestStatus.notSelected && done < 4) done = 4;
  if (done == 0) done = 1;
  // a cancelled interview claim ends where the interview would have been
  if (done > 4) done = 4;
  return Journey(done, s);
}

/// The job, the price and — big and clear — whose turn it is.
class _Hero extends ConsumerWidget {
  const _Hero({required this.r, required this.turn, required this.other});

  final RequestView r;
  final Turn turn;
  final String other;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final early = stepsDone(r.status) <= 2 && r.status.isActive;
    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () => context.push(Paths.opportunity(r.opportunity.id)),
                    child: Text(
                      r.opportunity.companyName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(color: c.brand, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(child: _TurnPill(turn: turn, status: r.status, other: other)),
              ],
            ),
            const SizedBox(height: 4),
            Semantics(
              header: true,
              child: Text(r.opportunity.title, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.payments_outlined, size: 17, color: c.muted),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: t.price(r.price), style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                            TextSpan(text: '  ${t.t(r.price == 0 ? 'req.freeReferral' : 'm.req.payLater')}', style: theme.textTheme.bodySmall?.copyWith(color: c.muted)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                if (r.expiresAt != null && early)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.schedule_rounded, size: 16, color: c.muted),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(t.t('req.expires', {'t': t.date(r.expiresAt)}), style: theme.textTheme.bodySmall?.copyWith(color: c.muted)),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// "Your turn" (filled), "Waiting for Sara", "With our team", "Completed", or how it ended.
class _TurnPill extends ConsumerWidget {
  const _TurnPill({required this.turn, required this.status, required this.other});

  final Turn turn;
  final RequestStatus status;
  final String other;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final c = context.colors;
    if (turn == Turn.ended) return StatusChip(status);
    final (IconData icon, String text, Color fg, Color bg) = switch (turn) {
      Turn.me => (Icons.touch_app_rounded, t.t('m.j.turn.me'), c.brandInk, c.brand),
      Turn.them => (Icons.hourglass_top_rounded, t.t('m.j.turn.them', {'name': other}), c.muted, c.surface2),
      Turn.team => (Icons.support_agent_rounded, t.t('m.j.turn.team'), c.tone(Tone.warn).$1, c.tone(Tone.warn).$2),
      Turn.done => (Icons.check_circle_rounded, t.t('status.COMPLETED'), c.tone(Tone.good).$1, c.tone(Tone.good).$2),
      _ => (Icons.more_horiz_rounded, t.t('m.j.turn.none'), c.muted, c.surface2),
    };
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(8, 4, 10, 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: fg),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(color: fg, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

enum _StepState { done, current, upcoming, ended }

/// The steps, top to bottom: ticked ones with their date, the open one with what to do, the rest greyed with
/// who does them. A request that ended early shows how it ended in place of the next step.
class _JourneyCard extends ConsumerWidget {
  const _JourneyCard({
    required this.r,
    required this.journey,
    required this.history,
    required this.isReferrer,
    required this.other,
    required this.now,
    required this.endNote,
  });

  final RequestView r;
  final Journey journey;
  final List<HistoryEntry> history;
  final bool isReferrer;
  final String other;
  final _Now? now;
  final String? endNote;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final side = isReferrer ? 'r' : 'c';
    final args = {'name': other, 'amount': t.money(r.price)};
    // when each step was reached (the first time the request entered its status)
    DateTime? reachedAt(int i) => history.where((h) => stepsDone(h.toStatus) == i + 1).firstOrNull?.createdAt;
    final ended = journey.ended;
    final rows = ended == null ? journeySteps : journey.done + 1;

    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(t.t('m.j.title'), style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: 16),
            for (var i = 0; i < rows; i++)
              if (ended != null && i == journey.done)
                _StepRow(
                  index: i,
                  state: _StepState.ended,
                  title: t.t('status.${ended.wire}'),
                  subtitle: endNote,
                  last: true,
                )
              else
                _StepRow(
                  index: i,
                  state: i < journey.done
                      ? _StepState.done
                      : i == journey.current
                      ? _StepState.current
                      : _StepState.upcoming,
                  title: t.t(t.freeKey('m.j.s$i', r.price == 0)),
                  subtitle: i < journey.done
                      ? (reachedAt(i) == null ? null : t.date(reachedAt(i), withTime: false))
                      : i == journey.current
                      ? null
                      : t.t(t.freeKey('m.j.who.$side.$i', r.price == 0), args),
                  last: i == rows - 1,
                  child: i == journey.current ? _NowPanel(now: now) : null,
                ),
            if (r.status == RequestStatus.completed) ...[
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 14, 12),
                decoration: BoxDecoration(color: c.tone(Tone.good).$2, borderRadius: AppRadius.md),
                child: Row(
                  children: [
                    Icon(Icons.celebration_rounded, color: c.tone(Tone.good).$1),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        t.t('m.j.done.$side'),
                        style: TextStyle(color: c.tone(Tone.good).$1, fontWeight: FontWeight.w600, height: 1.4),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One step: a node on the rail (ticked / open / numbered / ended) and its text, with the open step's panel.
class _StepRow extends StatelessWidget {
  const _StepRow({required this.index, required this.state, required this.title, this.subtitle, required this.last, this.child});

  final int index;
  final _StepState state;
  final String title;
  final String? subtitle;
  final bool last;
  final Widget? child;

  static const _node = 28.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.colors;
    final (bad, badSoft) = c.tone(Tone.bad);

    final Widget node = switch (state) {
      _StepState.done => Container(
        decoration: BoxDecoration(color: c.brand, shape: BoxShape.circle),
        child: Icon(Icons.check_rounded, size: 17, color: c.brandInk),
      ),
      _StepState.current => Container(
        decoration: BoxDecoration(
          color: c.brandSoft,
          shape: BoxShape.circle,
          border: Border.all(color: c.brand, width: 2),
          boxShadow: [BoxShadow(color: c.brand.withValues(alpha: .35), blurRadius: 10)],
        ),
        child: Center(
          child: Container(width: 10, height: 10, decoration: BoxDecoration(color: c.brand, shape: BoxShape.circle)),
        ),
      ),
      _StepState.upcoming => Container(
        decoration: BoxDecoration(color: c.surface, shape: BoxShape.circle, border: Border.all(color: c.lineStrong, width: 1.5)),
        child: Center(
          child: Text('${index + 1}', style: theme.textTheme.labelSmall?.copyWith(color: c.muted, fontWeight: FontWeight.w700)),
        ),
      ),
      _StepState.ended => Container(
        decoration: BoxDecoration(color: badSoft, shape: BoxShape.circle, border: Border.all(color: bad, width: 2)),
        child: Icon(Icons.close_rounded, size: 16, color: bad),
      ),
    };

    final titleStyle = switch (state) {
      _StepState.current => theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
      _StepState.upcoming => theme.textTheme.titleSmall?.copyWith(color: c.muted, fontWeight: FontWeight.w500),
      _StepState.ended => theme.textTheme.titleSmall?.copyWith(color: bad, fontWeight: FontWeight.w800),
      _ => theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
    };

    return Semantics(
      container: true,
      selected: state == _StepState.current,
      child: Stack(
        children: [
          // the rail to the next step: coloured once this step is done
          if (!last)
            PositionedDirectional(
              start: _node / 2 - 1,
              top: _node + 2,
              bottom: 2,
              child: Container(width: 2, color: state == _StepState.done ? c.brand : c.line),
            ),
          Padding(
            padding: EdgeInsetsDirectional.only(bottom: last ? 4 : 18),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox.square(dimension: _node, child: node),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsetsDirectional.only(top: 4),
                        child: Text(title, style: titleStyle),
                      ),
                      if ((subtitle ?? '').isNotEmpty)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(top: 2),
                          child: Text(
                            subtitle!,
                            textDirection: state == _StepState.ended ? textDirOf(subtitle!) : null,
                            style: theme.textTheme.bodySmall?.copyWith(color: c.muted, height: 1.35),
                          ),
                        ),
                      ?child,
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The open step's panel: the friendly line, then the buttons (or the payment).
class _NowPanel extends StatelessWidget {
  const _NowPanel({required this.now});

  final _Now? now;

  @override
  Widget build(BuildContext context) {
    final n = now;
    if (n == null) return const SizedBox.shrink();
    final c = context.colors;
    return Container(
      margin: const EdgeInsetsDirectional.only(top: 10),
      padding: const EdgeInsetsDirectional.all(14),
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: AppRadius.md,
        border: Border.all(color: c.brand.withValues(alpha: .55), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (n.text.isNotEmpty) Text(n.text, style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.45)),
          for (final (i, a) in n.actions.indexed) ...[SizedBox(height: i == 0 ? 14 : 8), a],
          if (n.extra != null) ...[const SizedBox(height: 14), n.extra!],
        ],
      ),
    );
  }
}

/// Before a step that matters: a big icon, a title, what happens next as numbered lines, then do it / not now.
class _ExplainSheet extends ConsumerWidget {
  const _ExplainSheet({required this.icon, required this.title, required this.lines, required this.confirm});

  final IconData icon;
  final String title;
  final List<String> lines;
  final String confirm;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(color: c.brandSoft, shape: BoxShape.circle),
                child: Icon(icon, size: 30, color: c.brand),
              ),
            ),
            const SizedBox(height: 14),
            Text(title, textAlign: TextAlign.center, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 18),
            for (final (i, line) in lines.indexed)
              Padding(
                padding: const EdgeInsetsDirectional.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 24,
                      height: 24,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: c.brand, shape: BoxShape.circle),
                      child: Text(
                        '${i + 1}',
                        style: theme.textTheme.labelSmall?.copyWith(color: c.brandInk, fontWeight: FontWeight.w800),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(line, style: theme.textTheme.bodyMedium?.copyWith(height: 1.45))),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(confirm)),
            const SizedBox(height: 6),
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(t.t('m.j.btn.notNow'))),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- the other party

class _PartyCard extends ConsumerWidget {
  const _PartyCard({required this.r, required this.isReferrer});

  final RequestView r;
  final bool isReferrer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final colors = context.colors;
    final c = r.candidate;
    final name = isReferrer ? (c?.fullName ?? '') : referrerLabel(r.referrer, t);
    final sub = isReferrer
        ? t.t('req.candidate')
        : [r.referrer.roleTitle, r.referrer.companyName].whereType<String>().where((s) => s.isNotEmpty).join(' · ');

    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                FileAvatar(
                  fileId: isReferrer ? c?.photoFileId : r.referrer.photoFileId,
                  size: 48,
                  label: name,
                  fallback: Text(name.isEmpty ? '?' : name.characters.first, style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      if (sub.isNotEmpty) Text(sub, style: theme.textTheme.bodySmall?.copyWith(color: colors.muted)),
                    ],
                  ),
                ),
              ],
            ),
            // the referrer opens what the job seeker sent: the CV link (as named) and LinkedIn
            if (isReferrer && c != null && ((c.cvUrl ?? '').isNotEmpty || (c.linkedinUrl ?? '').isNotEmpty)) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if ((c.cvUrl ?? '').isNotEmpty)
                    FilledButton.tonalIcon(
                      onPressed: () => openCvLink(context, ref, c.cvUrl!),
                      icon: const Icon(Icons.description_outlined, size: 18),
                      label: Text((c.cvLabel ?? '').isEmpty ? t.t('req.openCv') : t.t('req.openCvNamed', {'name': c.cvLabel!})),
                    ),
                  if ((c.linkedinUrl ?? '').isNotEmpty)
                    OutlinedButton.icon(
                      onPressed: () => launchUrl(Uri.parse(c.linkedinUrl!), mode: LaunchMode.externalApplication),
                      icon: const Icon(Icons.open_in_new_rounded, size: 18),
                      label: Text(t.t('req.linkedin')),
                    ),
                ],
              ),
            ],
            if ((r.message ?? '').isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 12, 10),
                decoration: BoxDecoration(
                  color: colors.surface2,
                  borderRadius: AppRadius.md,
                  border: BorderDirectional(start: BorderSide(color: colors.brand, width: 3)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.t(isReferrer ? 'm.req.theirNote' : 'm.req.yourNote'),
                      style: theme.textTheme.labelSmall?.copyWith(color: colors.muted),
                    ),
                    const SizedBox(height: 4),
                    Text(r.message!, textDirection: textDirOf(r.message!)),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- chat entry

/// Opens the chat. The referrer writes first: until then the job seeker sees why they can't write yet.
class _ChatTile extends ConsumerWidget {
  const _ChatTile({required this.r, required this.history});

  final RequestView r;
  final List<HistoryEntry> history;

  /// The chat can be opened (not locked, not waiting for the referrer's first message).
  static bool opens(RequestView r, List<HistoryEntry> history) {
    final open =
        r.status != RequestStatus.requested &&
        (r.status == RequestStatus.underReview || r.payoutMode != null || history.any((h) => h.toStatus == RequestStatus.underReview));
    return open && !(chatLive(r) && !r.viewedAsReferrer && !r.chatStarted);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final referrer = r.viewedAsReferrer;
    // the chat opens once the referrer opened the request (UNDER_REVIEW) and stays readable afterwards
    final open =
        r.status != RequestStatus.requested &&
        (r.status == RequestStatus.underReview || r.payoutMode != null || history.any((h) => h.toStatus == RequestStatus.underReview));
    final live = chatLive(r);
    final waiting = open && live && !referrer && !r.chatStarted;

    final (IconData icon, String title, String sub, bool tappable) = !open
        ? (Icons.lock_outline_rounded, t.t('chat.title'), t.t('m.chat.opensOnReview'), false)
        : waiting
        ? (Icons.lock_clock_outlined, t.t('chat.title'), t.t('m.chat.waitingForReferrer'), false)
        : !live
        ? (Icons.forum_outlined, t.t('chat.title'), t.t('m.chat.ended'), true)
        : referrer && !r.chatStarted
        ? (Icons.chat_bubble_outline_rounded, t.t('m.chat.messageCandidate'), t.t('m.chat.youStart'), true)
        : (Icons.chat_bubble_outline_rounded, t.t(referrer ? 'm.chat.withCandidate' : 'm.chat.withReferrer'), t.t('m.chat.openHint'), true);

    return Card(
      child: InkWell(
        borderRadius: AppRadius.md,
        onTap: tappable ? () => context.push(Paths.requestChat(r.id)) : null,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 12, 14),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: tappable ? c.brandSoft : c.surface2, borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, size: 20, color: tappable ? c.brand : c.muted),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(sub, style: theme.textTheme.bodySmall?.copyWith(color: c.muted)),
                  ],
                ),
              ),
              if (tappable) Icon(Icons.chevron_right_rounded, color: c.muted),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- history (folded)

class _Timeline extends ConsumerWidget {
  const _Timeline(this.history);

  final List<HistoryEntry> history;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    if (history.isEmpty) return const SizedBox.shrink();
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: theme.copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
          childrenPadding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
          leading: Icon(Icons.history_rounded, color: context.colors.muted),
          title: Text(t.t('m.req.history'), style: theme.textTheme.titleSmall),
          children: [
            for (final (i, h) in history.reversed.indexed)
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Column(
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          margin: const EdgeInsetsDirectional.only(top: 5),
                          decoration: BoxDecoration(color: context.colors.tone(StatusChip.toneOf(h.toStatus)).$1, shape: BoxShape.circle),
                        ),
                        if (i < history.length - 1) Expanded(child: Container(width: 2, color: theme.dividerColor)),
                      ],
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(bottom: 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(t.t('status.${h.toStatus.wire}'), style: const TextStyle(fontWeight: FontWeight.w600)),
                            Text(t.date(h.createdAt), style: theme.textTheme.bodySmall),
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

/// "Referred to HR": what it means, then confirm.
class _ReferredSheet extends ConsumerWidget {
  const _ReferredSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
            const SizedBox(height: 20),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(t.t('common.confirmBtn'))),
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
