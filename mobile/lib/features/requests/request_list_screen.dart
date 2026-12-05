import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/preferences.dart';
import '../../core/privacy.dart';
import '../chat/job_chats.dart';
import '../common/widgets.dart';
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
    return Column(
      children: [
        SizedBox(
          height: 56,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 16, vertical: 4),
            children: [
              for (final (active, key) in [(true, 'req.filterActive'), (false, 'req.filterAll')])
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: ChoiceChip(
                    label: Text(t.t(key)),
                    selected: _activeOnly == active,
                    onSelected: (_) => setState(() => _activeOnly = active),
                  ),
                ),
            ],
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
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (_, i) => RequestCard(list[i]),
                ),
        );
      },
    );
  }
}

/// One request row: title, company · other party · date (with a chat chip when there are messages), price and status.
class RequestCard extends ConsumerWidget {
  const RequestCard(this.r, {super.key});

  final RequestView r;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final isReferrer = r.viewedAsReferrer;
    final other = isReferrer ? (r.candidate?.fullName ?? '') : referrerLabel(r.referrer, t);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push(Paths.request(r.id)),
        child: Padding(
          padding: const EdgeInsetsDirectional.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // the status never takes more than half the card (very large phone fonts shrink it to fit)
              LayoutBuilder(
                builder: (context, size) => Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(r.opportunity.title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    ),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: size.maxWidth / 2),
                      child: FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.topEnd, child: StatusChip(r.status)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      [r.opportunity.companyName, other, t.date(r.createdAt, withTime: false)].where((s) => s.isNotEmpty).join(' · '),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  RequestChatChip(requestId: r.id),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.money(r.price), style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: r.expiresAt != null && r.status.isActive
                        ? Text(t.t('req.expires', {'t': t.date(r.expiresAt)}), style: theme.textTheme.bodySmall, textAlign: TextAlign.end)
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
