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
import '../../core/realtime.dart';
import '../../core/theme/app_theme.dart';
import '../candidate/cv_links.dart';
import '../chat/chat_screen.dart' show ChatScreen, chatLive;
import '../chat/job_chats.dart' show chatForRequestProvider;
import '../common/sheets.dart';
import '../common/instapay_box.dart';
import '../common/link_chain.dart';
import '../common/side_theme.dart';
import '../common/simple.dart';
import '../common/widgets.dart';
import '../common/wide_layout.dart';
import 'request_extras.dart';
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
    final async = ref.watch(requestDetailProvider(id));
    final appBar = AppBar();

    return async.when(
      skipLoadingOnRefresh: true,
      loading: () => Scaffold(appBar: appBar, body: const SkeletonList(count: 3, cardHeight: 72)),
      error: (e, _) => Scaffold(
        appBar: appBar,
        body: ErrorView(error: e, onRetry: () => ref.invalidate(requestDetailProvider(id))),
      ),
      data: (r) => SideTheme(referring: r.viewedAsReferrer, child: _Detail(r: r)),
    );
  }
}

class _Detail extends ConsumerStatefulWidget {
  const _Detail({required this.r});

  final RequestView r;

  @override
  ConsumerState<_Detail> createState() => _DetailState();
}

class _DetailState extends ConsumerState<_Detail> {
  bool _busy = false;

  RequestView get r => widget.r;

  /// Which side I am on for this request (one account can refer and look for a job).
  bool get _isReferrer => r.viewedAsReferrer;

  /// A free referral (price 0): no fee, no payment, no commission.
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

  // ---------------------------------------------------------------- the payment

  Future<void> _payment(Future<Payment> Function() call, String okKey, {bool statusChanged = false}) async {
    final t = ref.read(i18nProvider);
    setState(() => _busy = true);
    try {
      await call();
      hapticSuccess();
      ref.invalidate(paymentProvider(r.id));
      if (statusChanged) await ref.read(requestDetailProvider(r.id).notifier).reload();
      if (mounted) showToast(context, t.t(okKey));
    } catch (e) {
      if (mounted) showToast(context, t.error(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _uploadTransfer() async {
    final file = await ref.read(filePickingProvider).pickProof();
    if (file == null) return;
    final api = ref.read(apiProvider);
    await _payment(() async => api.markPaid(r.id, (await uploadProof(api, file)).id), 'pay.markedToast');
  }

  Future<void> _confirmReceived() async {
    final t = ref.read(i18nProvider);
    final ok = await confirmSheet(
      context,
      title: t.t('pay.confirmReceived'),
      text: t.t('pay.confirmQuestion'),
      confirmLabel: t.t('pay.confirmReceived'),
      cancelLabel: t.t('common.cancel'),
    );
    if (!ok) return;
    await _payment(() => ref.read(apiProvider).confirmPaymentReceived(r.id), 'pay.confirmedToast', statusChanged: true);
  }

  Widget _remindButton(I18n t) => TextButton(
    onPressed: _busy ? null : () => _payment(() => ref.read(apiProvider).remindCandidate(r.id), 'pay.remindedToast'),
    child: Text(t.t('pay.remind')),
  );

  /// The job seeker pays by InstaPay and uploads the screenshot.
  _Page _payPage(I18n t, Payment? p, String who) {
    final direct = p?.mode != PayoutMode.platform;
    final to = direct ? who : 'ProLink';
    final how = p?.instructions;
    if (p?.status == PaymentStatus.markedPaid) return _Page(t.t('m.j.h.c.PAID'), text: _cap(t.t('m.pay.waiting', {'name': to})));
    if (p != null && p.status != PaymentStatus.due) return _Page(t.t('m.j.h.c.PAID'), text: t.t('m.j.now.c.PAID'));
    final link = how?.payTo == null ? null : how?.payLink;
    final upload = how == null
        ? null
        : link == null
        ? BusyButton(label: t.t('pay.uploadScreenshot'), busy: _busy, onPressed: _uploadTransfer)
        : TextButton(onPressed: _busy ? null : _uploadTransfer, child: Text(t.t('pay.uploadScreenshot')));
    return _Page(
      t.t('m.pay.title', {'name': to, 'amount': t.money(p?.amount ?? r.price)}),
      small: t.t('m.pay.congrats'),
      paying: true,
      body: [if (how != null) InstapayBox(how: how, t: t)],
      note: t.t('m.pay.paused'),
      actions: [if (link != null) InstapayButton(link: link, t: t), ?upload],
    );
  }

  /// The referrer's side: what they receive, and "I received the money".
  _Page _paidToMePage(I18n t, Payment? p) {
    if (p == null) return _Page(t.t('m.j.h.r.PAY'), text: t.t('m.j.now.r.PAY'));
    final direct = p.mode == PayoutMode.direct;
    final amounts = [
      LabelValue(t.t('pay.amount'), Text(t.money(p.amount))),
      if (p.referrerNet != null) ...[
        LabelValue(t.t('pay.commission', {'pct': t.number(p.commissionPct)}), Text(t.money(p.commissionAmount ?? 0))),
        LabelValue(t.t('pay.net'), Text(t.money(p.referrerNet!), style: Theme.of(context).textTheme.titleLarge)),
      ],
    ];
    final received = BusyButton(label: t.t('pay.confirmReceived'), busy: _busy, onPressed: _confirmReceived);
    return switch (p.status) {
      PaymentStatus.due => _Page(
        t.t('m.j.h.r.PAY'),
        text: t.t('m.j.now.r.PAY'),
        body: amounts,
        actions: [if (direct) received, _remindButton(t)],
      ),
      PaymentStatus.markedPaid when direct => _Page(t.t('m.pay.gotIt'), text: t.t('pay.candidateMarked'), body: amounts, actions: [received]),
      PaymentStatus.markedPaid => _Page(t.t('m.pay.checking'), body: amounts),
      PaymentStatus.payoutSent => _Page(t.t('m.j.h.r.PAID'), text: t.t('pay.payoutSent', {'ref': p.payoutReference ?? ''}), body: amounts),
      _ => _Page(t.t('m.j.h.r.PAID'), text: t.t(direct ? 'pay.commissionCreated' : 'pay.payoutPending'), body: amounts),
    };
  }

  // ---------------------------------------------------------------- what the page says now

  /// The one thing this page is about now: a short heading, a line, and the buttons for it.
  _Page _pageNow(I18n t, List<HistoryEntry> history, AsyncValue<Payment?>? pay, String who) {
    final side = _isReferrer ? 'r' : 'c';
    final args = <String, Object?>{'name': who, 'amount': t.money(r.price)};
    String head(String key) => _cap(t.t('m.j.h.$side.$key', args));
    String say(String key) => _cap(t.t(t.freeKey('m.j.now.$side.$key', _free), args));
    final expires = r.expiresAt != null && r.status.isActive && stepsDone(r.status) <= 2 ? t.t('req.expires', {'t': t.date(r.expiresAt)}) : null;
    final freeNote = _free ? t.t('req.freeReferral') : null;

    if (r.disputed) return _Page(t.t('m.j.h.DISPUTED'), text: t.t('m.j.now.DISPUTED'));

    switch (r.status) {
      case RequestStatus.requested || RequestStatus.underReview when !_isReferrer:
        return _Page(head(r.status.wire), text: say(r.status.wire), note: expires);
      case RequestStatus.requested || RequestStatus.underReview:
        return _Page(
          head('UNDER_REVIEW'),
          text: say('UNDER_REVIEW'),
          body: [_ApplicantBlock(r)],
          note: expires,
          actions: [
            BusyButton(label: t.t('req.accept'), busy: _busy, onPressed: () => _run((api) => api.acceptRequest(r.id))),
            TextButton(onPressed: _busy ? null : () => _reject(t), child: Text(t.t('m.j.btn.notMatch'))),
          ],
        );
      case RequestStatus.accepted:
        if (!_isReferrer) return _Page(head('ACCEPTED'), text: say('ACCEPTED'));
        final asked = r.askToExtend;
        return _Page(
          asked ? t.t('req.ask.acceptedTitle') : head('ACCEPTED'),
          key: asked ? const ValueKey('ask-to-extend') : null,
          text: asked ? t.t('req.ask.acceptedText', {'t': t.date(r.expiresAt, withTime: false)}) : say('ACCEPTED'),
          actions: [
            BusyButton(label: t.t('m.j.btn.referred'), busy: _busy, onPressed: () => _sentToHr(t)),
            if (asked) ...[
              _moreTime(t, 'req.ask.acceptedYes'),
              TextButton(onPressed: _busy ? null : () => _cannotRefer(t), child: Text(t.t('req.ask.cannotRefer'))),
            ],
          ],
        );
      case RequestStatus.referred when _isReferrer:
        final asked = r.askToExtend;
        return _Page(
          asked ? t.t('req.ask.referredTitle') : head('REFERRED'),
          key: asked ? const ValueKey('ask-to-extend') : null,
          text: asked ? t.t('req.ask.referredText', {'t': t.date(r.expiresAt, withTime: false)}) : say('REFERRED'),
          note: freeNote ?? t.t('m.j.note.theyPay', args),
          actions: [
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
            if (asked) _moreTime(t, 'req.ask.referredYes'),
          ],
        );
      case RequestStatus.referred when r.statusCheck:
        // "Any news from the company?", asked of the job seeker every week while referred. Paid referral: unanswered
        // for 2 days, they can't send new requests until they answer. Only "I got an interview" reaches the referrer.
        final locksAt = r.statusCheckLocksAt;
        final locked = locksAt != null && !locksAt.isAfter(DateTime.now());
        return _Page(
          t.t('m.check.title', {'company': r.opportunity.companyName}),
          key: const ValueKey('status-check'),
          text: t.t('m.check.text', {'title': r.opportunity.title}),
          body: [if (locksAt != null) Text(locked ? t.t('m.check.locked') : t.t('m.check.answerBy', {'t': t.date(locksAt)}))],
          note: freeNote,
          actions: [
            BusyButton(
              label: t.t('m.check.interview'),
              busy: _busy,
              onPressed: () => _interviewThen(t, args, (api) => api.answerStatusCheck(r.id, 'INTERVIEW')),
            ),
            TextButton(
              onPressed: _busy ? null : () => _run((api) => api.answerStatusCheck(r.id, 'NOT_YET'), okText: t.t('m.check.notYetDone')),
              child: Text(t.t('m.check.notYet')),
            ),
            TextButton(onPressed: _busy ? null : () => _rejected(t), child: Text(t.t('m.check.rejected'))),
          ],
        );
      case RequestStatus.referred:
        // no "no interview" button here: the job seeker is asked every week (above), and without an interview in
        // 2 months the request closes by itself (nothing to pay)
        return _Page(
          head('REFERRED'),
          text: say('REFERRED'),
          note: freeNote ?? t.t('m.job.payLater'),
          actions: [
            BusyButton(
              label: t.t(t.freeKey('m.j.btn.gotInterview', _free)),
              busy: _busy,
              onPressed: () => _interviewThen(t, args, (api) => api.markInterview(r.id)),
            ),
          ],
        );
      case RequestStatus.interviewScheduled when r.awaitingInterviewConfirm:
        // the referrer reported it: the job seeker says yes (and pays) or that it didn't happen
        return _Page(
          head('CONFIRM'),
          text: say('CONFIRM'),
          note: _isReferrer ? null : freeNote ?? t.t('m.j.note.ifYes', args),
          actions: _isReferrer
              ? const []
              : [
                  BusyButton(
                    label: t.t('m.j.btn.confirmInterview'),
                    busy: _busy,
                    onPressed: () => _interviewThen(t, args, (api) => api.confirmInterview(r.id)),
                  ),
                  TextButton(onPressed: _busy ? null : () => _dispute(t), child: Text(t.t('m.j.btn.noInterview'))),
                ],
        );
      case RequestStatus.interviewScheduled:
        if (pay != null && pay.hasError) {
          return _Page(
            t.t(_isReferrer ? 'm.j.h.r.PAY' : 'm.pay.congrats'),
            body: [ErrorView(error: pay.error!, onRetry: () => ref.invalidate(paymentProvider(r.id)))],
          );
        }
        if (pay != null && pay.isLoading && !pay.hasValue) {
          return _Page(t.t(_isReferrer ? 'm.j.h.r.PAY' : 'm.pay.congrats'), body: const [Skeleton(height: 150, radius: 20)]);
        }
        return _isReferrer ? _paidToMePage(t, pay?.valueOrNull) : _payPage(t, pay?.valueOrNull, who);
      case RequestStatus.paid:
        return _isReferrer && pay?.valueOrNull != null ? _paidToMePage(t, pay!.requireValue) : _Page(head('PAID'), text: say('PAID'));
      case RequestStatus.completed:
        return _Page(t.t('m.j.done.$side'));
      default:
        final feedback = r.status == RequestStatus.rejected ? _feedback(history) : null;
        return _Page(
          t.t('status.${r.status.wire}'),
          text: _endNote(t, history) ?? '',
          body: [if (feedback != null) _FeedbackBlock(feedback: feedback, isReferrer: _isReferrer)],
        );
    }
  }

  Widget _moreTime(I18n t, String label) => TextButton(
    onPressed: _busy ? null : () => _run((api) => api.extendRequest(r.id), okText: t.t('m.j.moreTimeAdded')),
    child: Text(t.t(label), textAlign: TextAlign.center),
  );

  // ---------------------------------------------------------------- page

  bool _steps = false;

  /// Everything that isn't the next step: who it's with, the note, the job, proofs, history, reporting a problem.
  Future<void> _more(I18n t, List<HistoryEntry> history) async {
    final picked = await showModalBottomSheet<_More>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => _MoreSheet(r: r, chatOpen: chatOpens(r, history), hasHistory: history.isNotEmpty),
    );
    if (picked == null || !mounted) return;
    switch (picked) {
      case _More.job:
        context.push(Paths.opportunity(r.opportunity.id));
      case _More.linkedin:
        await launchUrl(Uri.parse(r.candidate!.linkedinUrl!), mode: LaunchMode.externalApplication);
      case _More.proofs:
        await _sheet(ProofsCard(requestId: r.id, status: r.status));
      case _More.history:
        await _sheet(_Timeline(history));
      case _More.report:
        await _report(t);
    }
  }

  Future<void> _sheet(Widget child) => showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => SafeArea(
      child: SingleChildScrollView(padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 0, pagePadding, 20), child: child),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final history = ref.watch(historyProvider(r.id)).valueOrNull ?? const <HistoryEntry>[];
    // a free referral (price 0) has no payment
    final pay = !_free && paymentStage.contains(r.status) && !r.awaitingInterviewConfirm && !r.disputed ? ref.watch(paymentProvider(r.id)) : null;
    final who = _isReferrer
        ? ((r.candidate?.fullName ?? '').isEmpty ? t.t('req.candidate') : r.candidate!.fullName)
        : r.referrer.anonymous
        ? t.t('m.j.yourReferrer')
        : referrerLabel(r.referrer, t);
    final journey = journeyOf(r, history);
    final page = _pageNow(t, history, pay, who);
    final chatOpen = chatOpens(r, history);
    final unread = ref.watch(chatForRequestProvider(r.id))?.unread ?? 0;
    final cv = _isReferrer ? r.candidate?.cvUrl ?? '' : '';
    final cvName = r.candidate?.cvLabel ?? '';
    // on a laptop (web app) the chat sits beside the request instead of a page of its own
    final chatBeside = cardColumns(context) > 1;
    final muted = theme.textTheme.bodyLarge?.copyWith(color: c.muted);

    final appBar = AppBar(
      actions: [
        if (cv.isNotEmpty)
          IconButton(
            tooltip: cvName.isEmpty ? t.t('req.openCv') : t.t('req.openCvNamed', {'name': cvName}),
            icon: const Icon(Icons.description_outlined),
            onPressed: () => openCvLink(context, ref, cv),
          ),
        if (chatOpen && !chatBeside)
          IconButton(
            tooltip: unread > 0 ? t.t('m.req.chatNew', {'n': t.number(unread)}) : t.t('chat.title'),
            icon: NewDot(show: unread > 0, offset: 3, child: const Icon(Icons.chat_outlined)),
            onPressed: () => context.push(Paths.requestChat(r.id)),
          ),
        IconButton(tooltip: t.t('m.j.more'), icon: const Icon(Icons.more_horiz_rounded), onPressed: () => _more(t, history)),
        const SizedBox(width: 12),
      ],
    );

    final body = RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(paymentProvider(r.id));
        await ref.read(requestDetailProvider(r.id).notifier).reload();
      },
      child: ListView(
        padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 12, pagePadding, 24),
        children: [
          // the chain gives way to the steps when they're open; paying has the page to itself
          Reveal(
            open: !_steps && !page.paying,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(top: 16, bottom: 36),
              child: LinkChain(count: 4, done: linksDone(journey.done), height: 36),
            ),
          ),
          Column(
            key: page.key,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (page.small != null) Padding(padding: const EdgeInsetsDirectional.only(bottom: 6), child: Text(page.small!, style: theme.textTheme.bodyLarge)),
              Semantics(header: true, child: Text(page.title, style: theme.textTheme.headlineSmall)),
              if (!page.paying) ...[
                const SizedBox(height: 10),
                Text(t.list([r.opportunity.title, if (r.opportunity.companyName.isNotEmpty) r.opportunity.companyName]), style: muted),
              ],
              if (page.text.isNotEmpty) Padding(padding: const EdgeInsetsDirectional.only(top: 10), child: Text(page.text, style: muted)),
              for (final (i, w) in page.body.indexed) Padding(padding: EdgeInsetsDirectional.only(top: i == 0 ? 24 : 4), child: w),
            ],
          ),
          const SizedBox(height: 8),
          RevealLink(label: t.t(_steps ? 'm.j.hide' : 'm.j.see'), open: _steps, onTap: () => setState(() => _steps = !_steps)),
          Reveal(open: _steps, child: _Steps(r: r, journey: journey, history: history)),
        ],
      ),
    );

    final bottom = page.note == null && page.actions.isEmpty
        ? null
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (page.note != null) ActionNote(page.note!),
              for (final (i, a) in page.actions.indexed) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 4), child: a),
            ],
          );

    if (!chatBeside) return StickyActionScaffold(appBar: appBar, body: body, bottom: bottom);
    return Scaffold(
      appBar: appBar,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: 5, child: StickyActionScaffold(body: body, bottom: bottom)),
          VerticalDivider(width: 1, color: c.line),
          Expanded(
            flex: 4,
            child: chatOpen
                ? ChatScreen(requestId: r.id, embedded: true)
                : Center(child: MessageView(icon: Icons.lock_outline_rounded, text: t.t(chatClosedReason(r)))),
          ),
        ],
      ),
    );
  }
}

/// "your referrer is reading…" at the start of a sentence.
String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// What a request page shows: a heading, one line, something to look at, and the buttons pinned under it.
class _Page {
  const _Page(this.title, {this.text = '', this.small, this.body = const [], this.note, this.actions = const [], this.key, this.paying = false});

  final String title, text;

  /// A line above the heading.
  final String? small;
  final List<Widget> body;

  /// The quiet line above the buttons, and the buttons: the main one first.
  final String? note;
  final List<Widget> actions;
  final Key? key;

  /// The InstaPay page: only what is needed to pay.
  final bool paying;
}

/// Who asks, their note, and their CV: what the referrer needs to decide.
class _ApplicantBlock extends ConsumerWidget {
  const _ApplicantBlock(this.r);

  final RequestView r;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final p = r.candidate;
    final name = (p?.fullName ?? '').isEmpty ? t.t('req.candidate') : p!.fullName;
    final cv = p?.cvUrl ?? '', linkedin = p?.linkedinUrl ?? '';
    return Container(
      padding: const EdgeInsetsDirectional.all(20),
      decoration: BoxDecoration(color: c.brandSoft, borderRadius: AppRadius.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              FileAvatar(fileId: p?.photoFileId, label: name, background: c.bg, fallback: Initial(name)),
              const SizedBox(width: 16),
              Expanded(child: Text(name, style: theme.textTheme.titleMedium)),
            ],
          ),
          if ((r.message ?? '').isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('“${r.message!}”', textDirection: textDirOf(r.message!), style: theme.textTheme.bodyLarge),
          ],
          if (cv.isNotEmpty) ...[
            const SizedBox(height: 18),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: c.bg, foregroundColor: c.brand),
              onPressed: () => openCvLink(context, ref, cv),
              icon: const Icon(Icons.description_outlined),
              label: Text(t.t('m.j.btn.openCv')),
            ),
          ],
          if (linkedin.isNotEmpty)
            TextButton(
              onPressed: () => launchUrl(Uri.parse(linkedin), mode: LaunchMode.externalApplication),
              child: Text(t.t('req.linkedin')),
            ),
        ],
      ),
    );
  }
}

/// The referrer's written feedback on a rejection, where the job seeker sees it first.
class _FeedbackBlock extends ConsumerWidget {
  const _FeedbackBlock({required this.feedback, required this.isReferrer});

  final String feedback;
  final bool isReferrer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    return Container(
      padding: const EdgeInsetsDirectional.all(20),
      decoration: BoxDecoration(color: c.brandSoft, borderRadius: AppRadius.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(t.t(isReferrer ? 'm.req.feedback.yours' : 'm.req.feedback.title'), style: theme.textTheme.bodyMedium?.copyWith(color: c.muted)),
          const SizedBox(height: 8),
          SelectableText('“$feedback”', textDirection: textDirOf(feedback), style: theme.textTheme.bodyLarge),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- the journey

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

/// The four links of the short chain (sent, accepted, referred, interview) out of the seven steps.
int linksDone(int steps) => switch (steps) {
  <= 2 => 1,
  3 => 2,
  4 => 3,
  _ => 4,
};

/// Every step, one link of the chain each: when it happened, or "Now", or the fee. A request that ended early shows
/// how it ended in place of the next step.
class _Steps extends ConsumerWidget {
  const _Steps({required this.r, required this.journey, required this.history});

  final RequestView r;
  final Journey journey;
  final List<HistoryEntry> history;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final free = r.price == 0;
    // when each step was reached (the first time the request entered its status)
    DateTime? reachedAt(int i) => history.where((h) => stepsDone(h.toStatus) == i + 1).firstOrNull?.createdAt;
    final ended = journey.ended;
    final rows = ended == null ? journeySteps : journey.done + 1;
    final height = 54 * (MediaQuery.textScalerOf(context).scale(16) / 16).clamp(1.0, 2.0);

    Widget row(int i) {
      final over = ended != null && i == journey.done;
      final now = i == journey.current;
      final color = over
          ? c.bad
          : now
          ? c.brand
          : i < journey.done
          ? c.text
          : c.muted;
      final end = now
          ? t.t('m.j.word.now')
          : i < journey.done
          ? (reachedAt(i) == null ? '' : t.date(reachedAt(i), withTime: false))
          : i == 5 && !free
          ? t.money(r.price)
          : '';
      return MergeSemantics(
        child: SizedBox(
          height: height,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  over ? t.t('status.${ended.wire}') : t.t(t.freeKey('m.j.s$i', free)),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(color: color),
                ),
              ),
              if (end.isNotEmpty) ...[
                const SizedBox(width: 12),
                // big text: the date takes two lines instead of pushing the step off the screen
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .32),
                  child: Text(
                    end,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: now ? theme.textTheme.labelLarge?.copyWith(color: color) : theme.textTheme.bodyMedium?.copyWith(color: c.muted),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsetsDirectional.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LinkChain.vertical(count: rows, done: journey.done, step: height),
          const SizedBox(width: 22),
          Expanded(child: Column(children: [for (var i = 0; i < rows; i++) row(i)])),
        ],
      ),
    );
  }
}

/// Before a step that matters: a big icon, a title, what happens next line by line, then do it / not now.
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
            Text(title, textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
            const SizedBox(height: 18),
            for (final line in lines)
              Padding(
                padding: const EdgeInsetsDirectional.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.check_rounded, size: 22, color: c.brand),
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

// ---------------------------------------------------------------- chat

/// The chat can be opened: the referrer opened the request (it stays readable afterwards), and wrote first when I'm
/// the job seeker.
bool chatOpens(RequestView r, List<HistoryEntry> history) {
  final open =
      r.status != RequestStatus.requested &&
      (r.status == RequestStatus.underReview || r.payoutMode != null || history.any((h) => h.toStatus == RequestStatus.underReview));
  return open && !(chatLive(r) && !r.viewedAsReferrer && !r.chatStarted);
}

/// Why it can't yet.
String chatClosedReason(RequestView r) => r.status == RequestStatus.requested ? 'm.chat.opensOnReview' : 'm.chat.waitingForReferrer';

// ---------------------------------------------------------------- more

enum _More { job, linkedin, proofs, history, report }

class _MoreSheet extends ConsumerWidget {
  const _MoreSheet({required this.r, required this.chatOpen, required this.hasHistory});

  final RequestView r;
  final bool chatOpen, hasHistory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final isReferrer = r.viewedAsReferrer;
    final p = r.candidate;
    final name = isReferrer ? (p?.fullName ?? '') : referrerLabel(r.referrer, t);
    final sub = isReferrer ? t.t('req.candidate') : t.list([?r.referrer.roleTitle, ?r.referrer.companyName]);
    Widget row(IconData icon, String title, _More value) => NavRow(icon: icon, title: title, onTap: () => Navigator.pop(context, value));

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsetsDirectional.only(bottom: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PlainRow(
              leading: FileAvatar(fileId: isReferrer ? p?.photoFileId : referrerPhotoId(r.referrer), label: name, fallback: Initial(name)),
              title: name,
              subtitle: sub.isEmpty ? null : Text(sub),
              padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 0, pagePadding, 12),
            ),
            if ((r.message ?? '').isNotEmpty)
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 4, pagePadding, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(t.t(isReferrer ? 'm.req.theirNote' : 'm.req.yourNote'), style: theme.textTheme.bodySmall),
                    const SizedBox(height: 4),
                    Text('“${r.message!}”', textDirection: textDirOf(r.message!), style: theme.textTheme.bodyLarge),
                  ],
                ),
              ),
            row(Icons.work_outline_rounded, t.t('m.j.viewJob'), _More.job),
            if (isReferrer && (p?.linkedinUrl ?? '').isNotEmpty) row(Icons.open_in_new_rounded, t.t('req.linkedin'), _More.linkedin),
            // after acceptance (the payout mode is locked then): proofs and "Report a problem"
            if (r.payoutMode != null) row(Icons.attach_file_rounded, t.t('proof.title'), _More.proofs),
            if (hasHistory) row(Icons.history_rounded, t.t('m.req.history'), _More.history),
            if (r.payoutMode != null) row(Icons.flag_outlined, t.t('report.button'), _More.report),
            if (!chatOpen)
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 12, pagePadding, 0),
                child: Row(
                  children: [
                    Icon(Icons.lock_outline_rounded, size: 26, color: c.muted),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(t.t(chatClosedReason(r)), style: theme.textTheme.bodyMedium?.copyWith(color: c.muted)),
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

// ---------------------------------------------------------------- history

/// Everything that happened, newest first, with the time.
class _Timeline extends ConsumerWidget {
  const _Timeline(this.history);

  final List<HistoryEntry> history;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(t.t('m.req.history'), style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        for (final h in history.reversed) ...[
          const SizedBox(height: 14),
          Text(t.t('status.${h.toStatus.wire}'), style: theme.textTheme.titleMedium),
          const SizedBox(height: 2),
          Text(t.date(h.createdAt), style: theme.textTheme.bodySmall),
          if ((h.reasonText ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.only(top: 4),
              child: Text(h.reasonText!, textDirection: textDirOf(h.reasonText!)),
            ),
        ],
      ],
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
            TextButton(onPressed: () => Navigator.pop(context), child: Text(t.t('common.cancel'))),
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
            TextButton(onPressed: () => Navigator.pop(context), child: Text(t.t('common.cancel'))),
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
            TextButton(onPressed: () => Navigator.pop(context), child: Text(t.t('common.cancel'))),
          ],
        ),
      ),
    );
  }
}
