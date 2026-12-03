import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/models.dart';
import '../../core/auth/session.dart';

/// Search + filter chips of the opportunities tab.
class OpportunityFilter {
  const OpportunityFilter({this.q = '', this.roleCategory, this.seniority, this.company, this.location = ''});

  final String q;
  final String? roleCategory, seniority;
  final Company? company;
  final String location;

  bool get isEmpty => q.isEmpty && roleCategory == null && seniority == null && company == null && location.isEmpty;

  OpportunityFilter copyWith({
    String? q,
    String? Function()? roleCategory,
    String? Function()? seniority,
    Company? Function()? company,
    String? location,
  }) => OpportunityFilter(
    q: q ?? this.q,
    roleCategory: roleCategory != null ? roleCategory() : this.roleCategory,
    seniority: seniority != null ? seniority() : this.seniority,
    company: company != null ? company() : this.company,
    location: location ?? this.location,
  );

  @override
  bool operator ==(Object other) =>
      other is OpportunityFilter &&
      other.q == q &&
      other.roleCategory == roleCategory &&
      other.seniority == seniority &&
      other.company?.id == company?.id &&
      other.location == location;

  @override
  int get hashCode => Object.hash(q, roleCategory, seniority, company?.id, location);
}

class OpportunityFilterController extends Notifier<OpportunityFilter> {
  @override
  OpportunityFilter build() => const OpportunityFilter();

  void set(OpportunityFilter f) => state = f;
  void clear() => state = const OpportunityFilter();
}

final opportunityFilterProvider = NotifierProvider<OpportunityFilterController, OpportunityFilter>(OpportunityFilterController.new);

/// One page-accumulating list. [moreError] is a failed "load more" (the loaded items stay).
class Feed<T> {
  const Feed({required this.items, required this.page, required this.isLast, this.loadingMore = false, this.moreError});

  final List<T> items;
  final int page;
  final bool isLast;
  final bool loadingMore;
  final Object? moreError;

  Feed<T> copyWith({List<T>? items, int? page, bool? isLast, bool? loadingMore, Object? Function()? moreError}) => Feed(
    items: items ?? this.items,
    page: page ?? this.page,
    isLast: isLast ?? this.isLast,
    loadingMore: loadingMore ?? this.loadingMore,
    moreError: moreError != null ? moreError() : this.moreError,
  );
}

/// Opportunities for the current filter, 20 per page, infinite scroll.
class OpportunityFeed extends AsyncNotifier<Feed<Opportunity>> {
  static const pageSize = 20;

  @override
  Future<Feed<Opportunity>> build() {
    final f = ref.watch(opportunityFilterProvider);
    return _page(f, 0).then((p) => Feed(items: p.content, page: 0, isLast: p.isLast));
  }

  Future<Page<Opportunity>> _page(OpportunityFilter f, int page) => ref
      .read(apiProvider)
      .searchOpportunities(
        q: f.q.trim(),
        roleCategory: f.roleCategory,
        seniority: f.seniority,
        companyId: f.company?.id,
        location: f.location.trim(),
        page: page,
        size: pageSize,
      );

  Future<void> loadMore() async {
    final cur = state.valueOrNull;
    if (cur == null || cur.isLast || cur.loadingMore) return;
    final f = ref.read(opportunityFilterProvider);
    state = AsyncData(cur.copyWith(loadingMore: true, moreError: () => null));
    try {
      final p = await _page(f, cur.page + 1);
      if (ref.read(opportunityFilterProvider) != f) return; // the filter changed meanwhile; build() reloads
      state = AsyncData(Feed(items: [...cur.items, ...p.content], page: cur.page + 1, isLast: p.isLast));
    } catch (e) {
      if (ref.read(opportunityFilterProvider) != f) return;
      state = AsyncData(cur.copyWith(loadingMore: false, moreError: () => e));
    }
  }

  /// Pull to refresh: page 0 again, keeping the list visible meanwhile.
  Future<void> refresh() async {
    final f = ref.read(opportunityFilterProvider);
    final next = await AsyncValue.guard(() => _page(f, 0).then((p) => Feed(items: p.content, page: 0, isLast: p.isLast)));
    state = next;
  }
}

final opportunityFeedProvider = AsyncNotifierProvider<OpportunityFeed, Feed<Opportunity>>(OpportunityFeed.new);

/// Companies for the filter and the interests editor (rarely changes; kept while the app runs).
final companiesProvider = FutureProvider<List<Company>>((ref) => ref.watch(apiProvider).searchCompanies());

final opportunityProvider = FutureProvider.autoDispose.family<Opportunity, int>((ref, id) => ref.watch(apiProvider).getOpportunity(id));

final offersProvider = FutureProvider.autoDispose.family<List<OfferCard>, int>((ref, id) => ref.watch(apiProvider).listOffers(id));

/// The candidate's points (shown in the request sheet and the profile).
final pointsProvider = FutureProvider.autoDispose<PointsBalance>((ref) => ref.watch(apiProvider).getPoints());

final candidateProfileProvider = FutureProvider.autoDispose<CandidateProfile>((ref) => ref.watch(apiProvider).getCandidateProfile());
