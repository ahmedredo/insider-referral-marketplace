import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/preferences.dart';
import '../../core/privacy.dart';
import '../common/widgets.dart';
import 'request_providers.dart';

/// "My requests" (candidate): Active / All tabs.
class MyRequestsScreen extends ConsumerWidget {
  const MyRequestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(t.t('nav.myRequests')),
          bottom: TabBar(
            tabs: [
              Tab(text: t.t('req.filterActive')),
              Tab(text: t.t('req.filterAll')),
            ],
          ),
        ),
        body: const TabBarView(children: [_RequestList(activeOnly: true), _RequestList(activeOnly: false)]),
      ),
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

/// One request row: title, company · other party · date, price and status.
class RequestCard extends ConsumerWidget {
  const RequestCard(this.r, {super.key});

  final RequestView r;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final isReferrer = ref.watch(meProvider)?.role == Role.referrer;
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
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(r.opportunity.title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(width: 8),
                  StatusChip(r.status),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                [r.opportunity.companyName, other, t.date(r.createdAt, withTime: false)].where((s) => s.isNotEmpty).join(' · '),
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(t.money(r.price), style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                  const Spacer(),
                  if (r.expiresAt != null && r.status.isActive)
                    Text(t.t('req.expires', {'t': t.date(r.expiresAt)}), style: theme.textTheme.bodySmall),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
