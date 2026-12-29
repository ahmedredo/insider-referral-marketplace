import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/catalog.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../common/simple.dart';
import '../common/widgets.dart';
import '../common/company_badge.dart';
import 'filters_page.dart';
import 'job_search_bar.dart';
import 'opportunity_providers.dart';
import '../common/brand.dart';
import '../common/wide_layout.dart';
import '../common/categories.dart';

class OpportunityListScreen extends ConsumerStatefulWidget {
  const OpportunityListScreen({super.key});

  @override
  ConsumerState<OpportunityListScreen> createState() => _OpportunityListScreenState();
}

class _OpportunityListScreenState extends ConsumerState<OpportunityListScreen> {
  final _scroll = ScrollController();
  late final _search = TextEditingController(text: ref.read(opportunityFilterProvider).q);
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 600) ref.read(opportunityFeedProvider.notifier).loadMore();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  OpportunityFilter get _f => ref.read(opportunityFilterProvider);
  void _set(OpportunityFilter f) => ref.read(opportunityFilterProvider.notifier).set(f);

  /// Reset: empty search box and no filters.
  void _reset() {
    _debounce?.cancel();
    _search.clear();
    ref.read(opportunityFilterProvider.notifier).clear();
    setState(() {});
  }

  void _onSearch(String q) {
    setState(() {}); // show / hide the clear button
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () => _set(_f.copyWith(q: q)));
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final f = ref.watch(opportunityFilterProvider);
    final feed = ref.watch(opportunityFeedProvider);
    final cols = cardColumns(context);

    return Scaffold(
      appBar: brandAppBar(title: t.t('m.nav.jobs')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 4, pagePadding, 12),
            child: JobSearchBar(
              controller: _search,
              onChanged: _onSearch,
              onSubmitted: (q) {
                _debounce?.cancel();
                _set(_f.copyWith(q: q));
              },
              onClear: () {
                _debounce?.cancel();
                _search.clear();
                _set(_f.copyWith(q: ''));
              },
              filtersOn: f.picked,
              onFilters: () {
                // what is typed counts, also when it wasn't sent yet
                if (_debounce?.isActive ?? false) {
                  _debounce!.cancel();
                  _set(_f.copyWith(q: _search.text));
                }
                FiltersPage.open(context);
              },
            ),
          ),
          if (f.skill != null) ...[
            Padding(
              padding: const EdgeInsetsDirectional.symmetric(horizontal: pagePadding),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: InputChip(
                  label: Text(t.t('tx.skillFilter', {'skill': f.skill})),
                  selected: true,
                  showCheckmark: false,
                  onDeleted: () => _set(f.copyWith(skill: () => null)),
                ),
              ),
            ),
            _SkillHint(f.skill!, onPick: (s) => _set(f.copyWith(skill: () => s))),
          ],
          if (f.isEmpty) const _FieldsInvite(),
          Expanded(
            child: feed.when(
              skipLoadingOnRefresh: true,
              skipLoadingOnReload: false,
              loading: () => const SkeletonList(count: 6, cardHeight: 60),
              error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(opportunityFeedProvider)),
              data: (d) => RefreshIndicator(
                onRefresh: () => ref.read(opportunityFeedProvider.notifier).refresh(),
                child: d.items.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: [
                          const SizedBox(height: 48),
                          MessageView(
                            icon: Icons.search_off_rounded,
                            text: t.t('opp.noResults'),
                            actionLabel: f.isEmpty ? null : t.t('m.opp.clearFilters'),
                            onAction: f.isEmpty ? null : _reset,
                          ),
                        ],
                      )
                    : ListView.separated(
                        controller: _scroll,
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsetsDirectional.only(bottom: 24),
                        // on a laptop the jobs sit in columns
                        itemCount: gridRows(d.items.length, cols) + 1,
                        separatorBuilder: (_, _) => const SizedBox(height: 2),
                        itemBuilder: (_, i) {
                          if (i < gridRows(d.items.length, cols)) return gridRow(d.items, i, cols, OpportunityCard.new, sameHeight: true);
                          if (d.moreError != null) {
                            return Center(
                              child: TextButton.icon(
                                onPressed: () => ref.read(opportunityFeedProvider.notifier).loadMore(),
                                icon: const Icon(Icons.refresh),
                                label: Text(t.dots([t.error(d.moreError!), t.t('m.common.retry')])),
                              ),
                            );
                          }
                          if (d.loadingMore) {
                            return const Padding(
                              padding: EdgeInsets.symmetric(horizontal: pagePadding, vertical: 12),
                              child: Skeleton(height: 56, radius: 16),
                            );
                          }
                          return const SizedBox(height: 8);
                        },
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One job: the company's badge, the title, the company. Everything else is on the job's page.
class OpportunityCard extends ConsumerWidget {
  const OpportunityCard(this.o, {super.key});

  final Opportunity o;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PlainRow(
    leading: CompanyBadge(o.companyName),
    title: o.title,
    titleDirection: textDirOf(o.title),
    subtitle: Text(o.companyName, maxLines: 1, overflow: TextOverflow.ellipsis),
    onTap: () => context.push(Paths.opportunity(o.id)),
  );
}

/// Under a skill search, like the website: "Includes Spring Boot, Hibernate…" and "Also try:" with related skills.
class _SkillHint extends ConsumerWidget {
  const _SkillHint(this.skill, {required this.onPick});

  final String skill;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final g = ref.watch(skillGraphProvider(skill)).valueOrNull;
    if (g == null) return const SizedBox.shrink();
    final others = [...g.broader, ...g.related].take(6).toList();
    if (g.narrower.isEmpty && others.isEmpty) return const SizedBox.shrink();
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(color: context.colors.muted);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 0, pagePadding, 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (g.narrower.isNotEmpty)
            Text(t.t('skills.includes', {'list': '${t.list(g.narrower.take(5))}${g.narrower.length > 5 ? ' …' : ''}'}), style: muted),
          if (others.isNotEmpty) ...[
            Text(t.t('skills.alsoTry'), style: muted),
            for (final s in others) ActionChip(label: Text(s), visualDensity: VisualDensity.compact, onPressed: () => onPick(s)),
          ],
        ],
      ),
    );
  }
}

/// For people who haven't picked their fields yet: one line that asks. ("Only my fields" is on the filters page.)
class _FieldsInvite extends ConsumerWidget {
  const _FieldsInvite();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mine = ref.watch(myCategoriesProvider);
    if (!mine.hasValue || mine.value!.isNotEmpty) return const SizedBox.shrink();
    final t = ref.watch(i18nProvider);
    final c = context.colors;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 0, pagePadding, 8),
      child: Material(
        color: c.brandSoft,
        borderRadius: AppRadius.sm,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push(Paths.categories),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(18, 14, 12, 14),
            child: Row(
              children: [
                Expanded(child: Text(t.t('m.cat.invite'), style: Theme.of(context).textTheme.bodyMedium)),
                const SizedBox(width: 8),
                Icon(Icons.chevron_right_rounded, color: c.brand),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
