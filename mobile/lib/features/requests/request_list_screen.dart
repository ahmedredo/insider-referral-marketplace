import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/preferences.dart';
import '../../core/privacy.dart';
import '../../core/theme/app_theme.dart';
import '../chat/job_chats.dart';
import '../common/widgets.dart';
import '../common/wide_layout.dart';
import 'request_providers.dart';

/// The requests I sent as a job seeker ("My applications"), with Active / All chips. Lives inside the Requests tab.
class MyRequestsBody extends ConsumerStatefulWidget {
  const MyRequestsBody({super.key});

  @override
  ConsumerState<MyRequestsBody> createState() => _MyRequestsBodyState();
}

class _MyRequestsBodyState extends ConsumerState<MyRequestsBody> {
  bool _activeOnly = true;

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final colors = context.colors;
    final all = ref.watch(myRequestsProvider).valueOrNull;
    String label(bool active, String key) {
      if (all == null) return t.t(key);
      final n = active ? all.where((r) => r.status.isActive).length : all.length;
      return '${t.t(key)} · ${t.number(n)}';
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 0),
          child: Container(
            padding: const EdgeInsetsDirectional.all(4),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: colors.line),
            ),
            child: Row(
              children: [
                for (final (active, key) in [(true, 'req.filterActive'), (false, 'req.filterAll')])
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: _activeOnly == active,
                      child: Material(
                        color: _activeOnly == active ? colors.brandSoft : Colors.transparent,
                        shape: const StadiumBorder(),
                        child: InkWell(
                          customBorder: const StadiumBorder(),
                          onTap: () => setState(() => _activeOnly = active),
                          child: Padding(
                            padding: const EdgeInsetsDirectional.symmetric(vertical: 9),
                            child: Text(
                              label(active, key),
                              textAlign: TextAlign.center,
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: _activeOnly == active ? colors.brand : colors.muted,
                                fontWeight: _activeOnly == active ? FontWeight.w700 : FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Expanded(child: _RequestList(activeOnly: _activeOnly)),
      ],
    );
  }
}

class _RequestList extends ConsumerWidget {
  const _RequestList({required this.activeOnly});

  final bool activeOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final async = ref.watch(myRequestsProvider);
    Future<void> refresh() => ref.refresh(myRequestsProvider.future);

    return async.when(
      skipLoadingOnRefresh: true,
      loading: () => const SkeletonList(),
      error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(myRequestsProvider)),
      data: (all) {
        final list = activeOnly ? all.where((r) => r.status.isActive).toList() : all;
        final cols = cardColumns(context, minCard: 380, max: 2);
        return RefreshIndicator(
          onRefresh: refresh,
          child: list.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    const SizedBox(height: 48),
                    MessageView(
                      icon: Icons.assignment_outlined,
                      text: t.t('req.none'),
                      actionLabel: t.t('landing.cta'),
                      onAction: () => context.go(Paths.opportunities),
                    ),
                  ],
                )
              : ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsetsDirectional.all(16),
                  // on a laptop the cards sit in a grid
                  itemCount: gridRows(list.length, cols),
                  separatorBuilder: (_, _) => SizedBox(height: cols > 1 ? 16 : 12),
                  itemBuilder: (_, i) => gridRow(list, i, cols, RequestCard.new),
                ),
        );
      },
    );
  }
}

/// Where a request is on the way to an interview (1 sent … 4 interview), or null once it ended without one.
int? requestStep(RequestStatus s) => switch (s) {
  RequestStatus.requested || RequestStatus.underReview => 1,
  RequestStatus.accepted => 2,
  RequestStatus.referred => 3,
  RequestStatus.interviewScheduled || RequestStatus.paid || RequestStatus.completed => 4,
  _ => null,
};

const _stepKeys = ['m.req.step.sent', 'm.req.step.accepted', 'm.req.step.referred', 'm.req.step.interview'];

/// Two letters for a company's badge: "Asset Technology Group" -> "AT", "E&" -> "E&".
String companyInitials(String name) {
  final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return '?';
  if (words.length == 1) return words.first.characters.take(2).toString().toUpperCase();
  return (words[0].characters.first + words[1].characters.first).toUpperCase();
}

/// One request: company badge, job title and company, status; a four-step progress bar; when it expires;
/// then who it's with, the date and the price, and a chat button. A brand border when the chat has unread messages.
class RequestCard extends ConsumerWidget {
  const RequestCard(this.r, {super.key});

  final RequestView r;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final colors = context.colors;
    final isReferrer = r.viewedAsReferrer;
    final other = isReferrer ? (r.candidate?.fullName ?? '') : referrerLabel(r.referrer, t);
    final chat = ref.watch(chatForRequestProvider(r.id));
    final unread = (chat?.unread ?? 0) > 0;
    final step = requestStep(r.status);
    final company = r.opportunity.companyName;

    return Card(
      clipBehavior: Clip.antiAlias,
      shape: unread
          ? RoundedRectangleBorder(
              borderRadius: AppRadius.md,
              side: BorderSide(color: colors.brand, width: 1.5),
            )
          : null,
      child: InkWell(
        onTap: () => context.push(Paths.request(r.id)),
        child: Padding(
          padding: const EdgeInsetsDirectional.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // the status never takes more than a third of the card (very large phone fonts shrink it to fit)
              LayoutBuilder(
                builder: (context, size) => Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: colors.brandSoft, borderRadius: AppRadius.md),
                      child: Text(
                        companyInitials(company),
                        style: theme.textTheme.labelLarge?.copyWith(color: colors.brandSoftInk, fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(r.opportunity.title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                          if (company.isNotEmpty) Text(company, style: theme.textTheme.bodySmall?.copyWith(color: colors.muted)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: size.maxWidth / 3),
                      child: FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.topEnd, child: StatusChip(r.status)),
                    ),
                  ],
                ),
              ),
              if (step != null) ...[
                const SizedBox(height: 14),
                Row(
                  children: [
                    for (var i = 1; i <= 4; i++) ...[
                      if (i > 1) const SizedBox(width: 5),
                      Expanded(
                        child: Container(
                          height: 5,
                          decoration: BoxDecoration(color: i <= step ? colors.brand : colors.line, borderRadius: BorderRadius.circular(3)),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    for (var i = 1; i <= 4; i++)
                      Expanded(
                        child: Text(
                          t.t(_stepKeys[i - 1]),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: i == 1 ? TextAlign.start : (i == 4 ? TextAlign.end : TextAlign.center),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: i == step ? colors.brand : colors.muted,
                            fontWeight: i == step ? FontWeight.w700 : null,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              if (r.expiresAt != null && r.status.isActive) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(Icons.schedule_rounded, size: 15, color: colors.warn),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        t.t('req.expires', {'t': t.date(r.expiresAt)}),
                        style: theme.textTheme.bodySmall?.copyWith(color: colors.warn),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              Divider(height: 1, color: colors.line),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(Icons.person_outline_rounded, size: 16, color: colors.muted),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      [other, t.date(r.createdAt, withTime: false), t.price(r.price)].where((s) => s.isNotEmpty).join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
                    ),
                  ),
                  const SizedBox(width: 8),
                  RequestChatChip(requestId: r.id),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
