import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../common/categories.dart';
import '../common/taxonomy_pickers.dart';

export '../common/taxonomy_pickers.dart' show Profession, taxonomyProvider;

/// Search + filters of the jobs tab, the same as the website's: profession (a field or one specialization),
/// industry, level, company, work mode, job type, skill and location.
class OpportunityFilter {
  const OpportunityFilter({
    this.q = '',
    this.profession = Profession.any,
    this.industry,
    this.seniority,
    this.company,
    this.workMode,
    this.employmentType,
    this.skill,
    this.location = '',
    this.forYou = true,
  });

  /// "For you": while no profession is picked, only jobs in the person's own categories (if they picked any).
  /// On by default, so the list opens personalised; "All jobs" turns it off.
  final bool forYou;

  final String q;
  final Profession profession;
  final String? industry, seniority, skill;
  final Company? company;
  final WorkMode? workMode;
  final EmploymentType? employmentType;
  final String location;

  bool get isEmpty =>
      q.isEmpty &&
      profession.isAny &&
      industry == null &&
      seniority == null &&
      company == null &&
      workMode == null &&
      employmentType == null &&
      skill == null &&
      location.isEmpty;

  /// How many filters are on (the search box doesn't count).
  int get picked => [
    !profession.isAny,
    industry != null,
    seniority != null,
    company != null,
    workMode != null,
    employmentType != null,
    skill != null,
    location.isNotEmpty,
  ].where((on) => on).length;

  OpportunityFilter copyWith({
    String? q,
    Profession? profession,
    String? Function()? industry,
    String? Function()? seniority,
    Company? Function()? company,
    WorkMode? Function()? workMode,
    EmploymentType? Function()? employmentType,
    String? Function()? skill,
    String? location,
    bool? forYou,
  }) => OpportunityFilter(
    q: q ?? this.q,
    profession: profession ?? this.profession,
    industry: industry != null ? industry() : this.industry,
    seniority: seniority != null ? seniority() : this.seniority,
    company: company != null ? company() : this.company,
    workMode: workMode != null ? workMode() : this.workMode,
    employmentType: employmentType != null ? employmentType() : this.employmentType,
    skill: skill != null ? skill() : this.skill,
    location: location ?? this.location,
    forYou: forYou ?? this.forYou,
  );

  @override
  bool operator ==(Object other) =>
      other is OpportunityFilter &&
      other.q == q &&
      other.profession == profession &&
      other.industry == industry &&
      other.seniority == seniority &&
      other.company?.id == company?.id &&
      other.workMode == workMode &&
      other.employmentType == employmentType &&
      other.skill == skill &&
      other.location == location &&
      other.forYou == forYou;

  @override
  int get hashCode => Object.hash(q, profession, industry, seniority, company?.id, workMode, employmentType, skill, location, forYou);
}

class OpportunityFilterController extends Notifier<OpportunityFilter> {
  @override
  OpportunityFilter build() => const OpportunityFilter();

  void set(OpportunityFilter f) => state = f;
  /// Clears the filters; "For you" / "All jobs" stays as the person left it.
  void clear() => state = OpportunityFilter(forYou: state.forYou);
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
  Future<Feed<Opportunity>> build() async {
    final f = ref.watch(opportunityFilterProvider);
    // the person's categories (none, or not loaded: every job)
    _mine = await ref.watch(myCategoriesProvider.future).catchError((_) => const <String>[]);
    final p = await _page(f, 0);
    return Feed(items: p.content, page: 0, isLast: p.isLast);
  }

  List<String> _mine = const [];

  /// The field filter sent: the picked profession's field, else (For you) the person's categories, comma separated.
  String? _field(OpportunityFilter f) {
    if (f.profession.specialization != null) return null;
    if (f.profession.field != null) return f.profession.field;
    return f.forYou && _mine.isNotEmpty ? _mine.join(',') : null;
  }

  Future<Page<Opportunity>> _page(OpportunityFilter f, int page) => ref
      .read(apiProvider)
      .searchOpportunities(
        q: f.q.trim(),
        field: _field(f),
        specialization: f.profession.specialization,
        industry: f.industry,
        skill: f.skill,
        seniority: f.seniority,
        workMode: f.workMode,
        employmentType: f.employmentType,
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

/// Approved companies for the filter and the alerts editor (rarely changes; kept while the app runs).
/// Broader / narrower / related skills of the skill being searched (the hint under the filters); null without one.
final skillGraphProvider = FutureProvider.autoDispose.family<SkillGraph?, String>((ref, name) async {
  try {
    return await ref.watch(apiProvider).skillGraph(name);
  } catch (_) {
    return null;
  }
});

final companiesProvider = FutureProvider<List<Company>>((ref) => ref.watch(apiProvider).searchCompanies());

final opportunityProvider = FutureProvider.autoDispose.family<Opportunity, int>((ref, id) => ref.watch(apiProvider).getOpportunity(id));

final offersProvider = FutureProvider.autoDispose.family<List<OfferCard>, int>((ref, id) => ref.watch(apiProvider).listOffers(id));

/// The candidate's points (shown in the request sheet and the profile).
final pointsProvider = FutureProvider.autoDispose<PointsBalance>((ref) => ref.watch(apiProvider).getPoints());

final candidateProfileProvider = FutureProvider.autoDispose<CandidateProfile>((ref) => ref.watch(apiProvider).getCandidateProfile());
