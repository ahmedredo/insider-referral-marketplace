import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/preferences.dart';
import '../common/widgets.dart';
import '../requests/request_list_screen.dart';
import '../requests/request_providers.dart';

/// Referrer's incoming requests with status filter chips.
class IncomingRequestsScreen extends ConsumerStatefulWidget {
  const IncomingRequestsScreen({super.key});

  @override
  ConsumerState<IncomingRequestsScreen> createState() => _IncomingRequestsScreenState();
}

class _IncomingRequestsScreenState extends ConsumerState<IncomingRequestsScreen> {
  IncomingFilter _filter = IncomingFilter.active;

  static const _labels = {
    IncomingFilter.active: 'req.filterActive',
    IncomingFilter.toReview: 'm.incoming.toReview',
    IncomingFilter.inProgress: 'm.incoming.inProgress',
    IncomingFilter.all: 'req.filterAll',
  };

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final async = ref.watch(incomingRequestsProvider(_filter));

    return Scaffold(
      appBar: AppBar(
        title: Text(t.t('nav.incoming')),
        actions: [
          IconButton(
            tooltip: t.t('comm.title'),
            icon: const Icon(Icons.account_balance_wallet_outlined),
            onPressed: () => context.push(Paths.referrerCommissions),
          ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 16, vertical: 4),
              children: [
                for (final f in IncomingFilter.values)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      label: Text(t.t(_labels[f]!)),
                      selected: f == _filter,
                      onSelected: (_) => setState(() => _filter = f),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: async.when(
              skipLoadingOnRefresh: true,
              loading: () => const SkeletonList(),
              error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(incomingRequestsProvider(_filter))),
              data: (list) => RefreshIndicator(
                onRefresh: () => ref.refresh(incomingRequestsProvider(_filter).future),
                child: list.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: [
                          const SizedBox(height: 48),
                          MessageView(
                            icon: Icons.inbox_outlined,
                            text: t.t('m.incoming.empty'),
                            actionLabel: t.t('nav.post'),
                            onAction: () => context.go(Paths.referrerPost),
                          ),
                        ],
                      )
                    : ListView.separated(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 24),
                        itemCount: list.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (_, i) => RequestCard(list[i]),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
