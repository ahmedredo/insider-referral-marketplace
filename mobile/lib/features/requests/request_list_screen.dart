import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/catalog.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../chat/job_chats.dart';
import '../common/company_badge.dart';
import '../common/link_chain.dart';
import '../common/sheets.dart';
import '../common/simple.dart';
import '../common/wide_layout.dart';
import '../common/widgets.dart';
import '../opportunities/opportunity_providers.dart' show pointsProvider;
import 'request_providers.dart';

/// Which requests to show, behind one icon next to the title; a dot while it isn't the usual choice.
class RequestFilterAction extends ConsumerWidget {
  const RequestFilterAction({super.key, required this.referring});

  final bool referring;

  static const _incoming = {
    IncomingFilter.active: 'req.filterActive',
    IncomingFilter.toReview: 'm.incoming.toReview',
    IncomingFilter.inProgress: 'm.incoming.inProgress',
    IncomingFilter.all: 'req.filterAll',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final c = context.colors;
    final changed = referring ? ref.watch(incomingFilterProvider) != IncomingFilter.active : ref.watch(showAllRequestsProvider);
    return IconButton(
      tooltip: t.t('m.req.show'),
      icon: Badge(
        isLabelVisible: changed,
        backgroundColor: c.brand,
        child: Icon(Icons.tune_rounded, color: changed ? c.brand : null),
      ),
      onPressed: () async {
        if (referring) {
          final v = await showChoiceSheet<IncomingFilter>(
            context,
            title: t.t('m.req.show'),
            options: [for (final f in IncomingFilter.values) (f, t.t(_incoming[f]!))],
            selected: ref.read(incomingFilterProvider),
          );
          if (v != null) ref.read(incomingFilterProvider.notifier).state = v;
        } else {
          final v = await showChoiceSheet<bool>(
            context,
            title: t.t('m.req.show'),
            options: [(false, t.t('req.filterActive')), (true, t.t('req.filterAll'))],
            selected: ref.read(showAllRequestsProvider),
          );
          if (v != null) ref.read(showAllRequestsProvider.notifier).state = v;
        }
      },
    );
  }
}

/// The requests I sent as a job seeker. The ones that wait for me come first, in yellow. Lives inside the Requests tab.
class MyRequestsBody extends ConsumerWidget {
  const MyRequestsBody({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final showAll = ref.watch(showAllRequestsProvider);
    final points = ref.watch(pointsProvider).valueOrNull;

    return ref
        .watch(myRequestsProvider)
        .when(
          skipLoadingOnRefresh: true,
          loading: () => const SkeletonList(count: 4, cardHeight: 88),
          error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(myRequestsProvider)),
          data: (all) {
            // what I'm asked to do on a request, if anything
            String? turn(RequestView r) {
              if (r.disputed || !r.status.isActive) return null;
              if (r.awaitingInterviewConfirm) return t.t('m.turn.interview');
              if (r.statusCheck) return t.t('m.check.title', {'company': r.opportunity.companyName});
              final unpaid = points != null && points.locked && !points.lockedByQuestion && points.lockedRequestId == r.id;
              return unpaid && r.status == RequestStatus.interviewScheduled ? t.t('m.turn.pay', {'amount': t.money(r.price)}) : null;
            }

            final shown = showAll ? all : all.where((r) => r.status.isActive).toList();
            final mine = [
              for (final r in shown)
                if (turn(r) case final String text) (r, text),
            ];
            final rest = [
              for (final r in shown)
                if (turn(r) == null) r,
            ];
            final cols = cardColumns(context, minCard: 380, max: 2);
            return RefreshIndicator(
              onRefresh: () {
                ref.invalidate(pointsProvider);
                return ref.refresh(myRequestsProvider.future);
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsetsDirectional.only(top: 4, bottom: 24),
                children: [
                  if (shown.isEmpty) ...[
                    const SizedBox(height: 48),
                    if (all.isEmpty)
                      MessageView(
                        icon: Icons.inbox_outlined,
                        text: t.t('req.none'),
                        actionLabel: t.t('landing.cta'),
                        onAction: () => context.go(Paths.opportunities),
                      )
                    else
                      MessageView(
                        icon: Icons.inbox_outlined,
                        text: t.t('m.req.noActive'),
                        actionLabel: t.t('m.req.seeAll'),
                        onAction: () => ref.read(showAllRequestsProvider.notifier).state = true,
                      ),
                  ],
                  for (final (r, text) in mine) TurnBlock(r, text),
                  if (mine.isNotEmpty) const SizedBox(height: 12),
                  // on a laptop the requests sit in columns
                  for (var i = 0; i < gridRows(rest.length, cols); i++) gridRow(rest, i, cols, RequestCard.new),
                ],
              ),
            );
          },
        );
  }
}

/// How many of the four links (sent, accepted, referred, interview) are joined, or null once it ended without one.
int? requestStep(RequestView r) => switch (r.status) {
  RequestStatus.requested || RequestStatus.underReview => 1,
  RequestStatus.accepted => 2,
  RequestStatus.referred => 3,
  RequestStatus.interviewScheduled when r.awaitingInterviewConfirm => 3,
  RequestStatus.interviewScheduled || RequestStatus.paid || RequestStatus.completed => 4,
  _ => null,
};

/// Your turn: the question or the payment that waits, and the job it's about. The only yellow thing in the app.
class TurnBlock extends ConsumerWidget {
  const TurnBlock(this.r, this.text, {super.key});

  final RequestView r;
  final String text;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final c = context.colors;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 4, pagePadding, 12),
      child: Material(
        color: c.sun,
        borderRadius: AppRadius.lg,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push(Paths.request(r.id)),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 20, 16, 20),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(text, style: theme.textTheme.titleMedium?.copyWith(color: c.sunInk)),
                      const SizedBox(height: 3),
                      Text(r.opportunity.title, style: theme.textTheme.bodyMedium?.copyWith(color: c.sunInk)),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Icon(Icons.chevron_right_rounded, color: c.sunInk),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One request I sent: the company's badge, the job, where it stands, and the chain. Unread messages show a chat
/// button with a dot.
class RequestCard extends ConsumerWidget {
  const RequestCard(this.r, {super.key});

  final RequestView r;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final step = requestStep(r);
    return PlainRow(
      leading: CompanyBadge(r.opportunity.companyName),
      title: r.opportunity.title,
      titleDirection: textDirOf(r.opportunity.title),
      subtitle: Text(t.t(r.status == RequestStatus.requested ? 'm.req.sent' : 'status.${r.status.wire}')),
      trailing: UnreadChatButton(requestId: r.id),
      below: step == null ? null : LinkChain(count: 4, done: step),
      onTap: () => context.push(Paths.request(r.id)),
    );
  }
}
