import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/catalog.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../common/sheets.dart';
import '../../core/theme/app_theme.dart';
import '../common/taxonomy_pickers.dart';
import '../common/widgets.dart';
import '../common/company_badge.dart';
import 'job_search_bar.dart';
import 'opportunity_badges.dart';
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
  final _filters = ScrollController();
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
    _filters.dispose();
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

  Future<void> _pickProfession(I18n t) async {
    final v = await pickProfession(context, ref, anyLabel: t.t('tx.anyProfession'), selected: _f.profession);
    if (v != null) _set(_f.copyWith(profession: v));
  }

  Future<void> _pickIndustry(I18n t) async {
    final v = await pickIndustry(context, ref, selected: _f.industry, anyLabel: t.t('tx.anyIndustry'));
    if (v != null) _set(_f.copyWith(industry: () => v.isEmpty ? null : v));
  }

  Future<void> _pickWorkMode(I18n t) async {
    final v = await showChoiceSheet<String>(
      context,
      title: t.t('post.workMode'),
      options: [for (final m in WorkMode.values) (m.wire, t.t('workMode.${m.wire}'))],
      selected: _f.workMode?.wire,
      anyLabel: t.t('tx.anyWorkMode'),
      clearValue: '',
    );
    if (v != null) _set(_f.copyWith(workMode: () => WorkMode.values.where((m) => m.wire == v).firstOrNull));
  }

  Future<void> _pickEmployment(I18n t) async {
    final v = await showChoiceSheet<String>(
      context,
      title: t.t('post.employmentType'),
      options: [for (final m in EmploymentType.values) (m.wire, t.t('employment.${m.wire}'))],
      selected: _f.employmentType?.wire,
      anyLabel: t.t('tx.anyEmployment'),
      clearValue: '',
    );
    if (v != null) _set(_f.copyWith(employmentType: () => EmploymentType.values.where((m) => m.wire == v).firstOrNull));
  }

  Future<void> _pickLevel(I18n t) async {
    final v = await showChoiceSheet<String>(
      context,
      title: t.t('post.seniority'),
      options: [for (final s in seniorities) (s, t.t('seniority.$s'))],
      selected: _f.seniority,
      anyLabel: t.t('opp.allSeniority'),
      clearValue: '',
    );
    if (v != null) _set(_f.copyWith(seniority: () => v.isEmpty ? null : v));
  }

  Future<void> _pickCompany(I18n t) async {
    final companies = await ref.read(companiesProvider.future).catchError((_) => <Company>[]);
    if (!mounted) return;
    const any = Company(id: -1, name: '');
    final v = await showChoiceSheet<Company>(
      context,
      title: t.t('verify.company'),
      options: [for (final c in companies) (c, c.name)],
      selected: _f.company == null ? null : companies.where((c) => c.id == _f.company!.id).firstOrNull,
      anyLabel: t.t('candidate.anyCompany'),
      clearValue: any,
    );
    if (v != null) _set(_f.copyWith(company: () => v.id == -1 ? null : v));
  }

  Future<void> _pickLocation(I18n t) async {
    final v = await pickCity(context, selected: _f.location, anyLabel: t.t('opp.anyLocation'));
    if (v != null) _set(_f.copyWith(location: v));
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final f = ref.watch(opportunityFilterProvider);
    final feed = ref.watch(opportunityFeedProvider);
    final tx = ref.watch(taxonomyProvider).valueOrNull;
    final cols = cardColumns(context);

    return Scaffold(
      appBar: brandAppBar(title: t.t('nav.opportunities')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 4),
            child: JobSearchBar(
              controller: _search,
              onChanged: _onSearch,
              onSubmitted: (q) {
                _debounce?.cancel();
                _set(_f.copyWith(q: q));
              },
              onClear: () {
                _search.clear();
                _set(_f.copyWith(q: ''));
                setState(() {});
              },
            ),
          ),
          SizedBox(
            // grows with the phone's font size, so the chips never get cut
            height: 56 + 14 * (MediaQuery.textScalerOf(context).scale(14) / 14 - 1).clamp(0, 2),
            child: Scrollbar(
              controller: _filters,
              thumbVisibility: cols > 1,
              thickness: 4,
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
                child: ListView(
                  controller: _filters,
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsetsDirectional.symmetric(horizontal: 16, vertical: 7),
                  children: [
                    if (!f.isEmpty || _search.text.isNotEmpty)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: ActionChip(
                          avatar: const Icon(Icons.restart_alt_rounded, size: 18),
                          label: Text(t.t('m.opp.reset')),
                          tooltip: t.t('m.opp.clearFilters'),
                          onPressed: _reset,
                        ),
                      ),
                    if (f.skill != null)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: InputChip(
                          label: Text(t.t('tx.skillFilter', {'skill': f.skill})),
                          selected: true,
                          showCheckmark: false,
                          onDeleted: () => _set(f.copyWith(skill: () => null)),
                        ),
                      ),
                    _FilterChip(
                      label: professionLabel(tx, f.profession, t) ?? t.t('tx.anyProfession'),
                      active: !f.profession.isAny,
                      onTap: () => _pickProfession(t),
                    ),
                    _FilterChip(
                      label: f.industry == null ? t.t('tx.anyIndustry') : (tx?.industryName(f.industry) ?? f.industry!),
                      active: f.industry != null,
                      onTap: () => _pickIndustry(t),
                    ),
                    _FilterChip(
                      label: f.seniority == null ? t.t('opp.allSeniority') : t.t('seniority.${f.seniority}'),
                      active: f.seniority != null,
                      onTap: () => _pickLevel(t),
                    ),
                    _FilterChip(
                      label: f.company?.name ?? t.t('candidate.anyCompany'),
                      active: f.company != null,
                      onTap: () => _pickCompany(t),
                    ),
                    _FilterChip(
                      label: f.workMode == null ? t.t('tx.anyWorkMode') : t.t('workMode.${f.workMode!.wire}'),
                      active: f.workMode != null,
                      onTap: () => _pickWorkMode(t),
                    ),
                    _FilterChip(
                      label: f.employmentType == null ? t.t('tx.anyEmployment') : t.t('employment.${f.employmentType!.wire}'),
                      active: f.employmentType != null,
                      onTap: () => _pickEmployment(t),
                    ),
                    _FilterChip(
                      label: f.location.isEmpty ? t.t('opp.location') : t.city(f.location),
                      active: f.location.isNotEmpty,
                      onTap: () => _pickLocation(t),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // "For you": the person's own categories, unless they picked a profession above
          if (f.profession.isAny)
            _ForYouStrip(
              forYou: f.forYou,
              onChanged: (v) => _set(f.copyWith(forYou: v)),
            ),
          if (f.skill != null) _SkillHint(f.skill!, onPick: (s) => _set(f.copyWith(skill: () => s))),
          Expanded(
            child: feed.when(
              skipLoadingOnRefresh: true,
              skipLoadingOnReload: false,
              loading: () => const SkeletonList(),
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
                        padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 24),
                        // on a laptop the cards sit in a grid
                        itemCount: gridRows(d.items.length, cols) + 1,
                        separatorBuilder: (_, _) => SizedBox(height: cols > 1 ? 16 : 12),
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
                          if (d.loadingMore) return const Skeleton(height: 96, radius: 12);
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

/// A filter: a soft pill with a small arrow; filled with the accent colour once something is picked.
class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.active, required this.onTap});

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fg = active ? c.brandSoftInk : c.text;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: Semantics(
        button: true,
        selected: active,
        child: Material(
          color: active ? c.brandSoft : c.surface,
          shape: StadiumBorder(side: BorderSide(color: active ? c.brand.withValues(alpha: .7) : c.lineStrong)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(14, 0, 8, 0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (active) ...[Icon(Icons.check_rounded, size: 16, color: fg), const SizedBox(width: 4)],
                  Text(
                    label,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(color: fg, fontWeight: FontWeight.w600),
                  ),
                  Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: active ? fg : c.muted),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Opportunity row: company, title, role / level / location, referrer count.
class OpportunityCard extends ConsumerWidget {
  const OpportunityCard(this.o, {super.key});

  final Opportunity o;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push(Paths.opportunity(o.id)),
        child: Padding(
          padding: const EdgeInsetsDirectional.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  CompanyBadge(o.companyName),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          o.title,
                          textDirection: textDirOf(o.title),
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 3),
                        Text(o.companyName, style: theme.textTheme.bodyMedium?.copyWith(color: context.colors.muted)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(Icons.chevron_right_rounded, color: context.colors.muted, size: 20),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OpportunityBadges(o),
                  if (o.location != null && o.location!.isNotEmpty)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.place_outlined, size: 16, color: theme.colorScheme.onSurfaceVariant),
                        const SizedBox(width: 2),
                        Flexible(child: Text(t.city(o.location!), style: theme.textTheme.bodySmall)),
                      ],
                    ),
                ],
              ),
              const Divider(height: 24),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.people_outline_rounded, size: 18, color: context.colors.brand),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          o.openOffers == 1 ? t.t('opp.referrersOne') : t.t('opp.referrers', {'n': t.number(o.openOffers)}),
                          style: theme.textTheme.bodySmall?.copyWith(color: context.colors.brand, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                  Text(t.date(o.createdAt, withTime: false), style: theme.textTheme.bodySmall),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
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
      padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 4),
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

/// Under the filters: "For you" or "All jobs", with the person's categories and a link to change them. Without any
/// categories yet, a small card invites them to pick (the list shows every job meanwhile).
class _ForYouStrip extends ConsumerWidget {
  const _ForYouStrip({required this.forYou, required this.onChanged});

  final bool forYou;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final mine = ref.watch(myCategoriesProvider);
    if (!mine.hasValue) return const SizedBox.shrink();
    final codes = mine.value!;
    final tx = ref.watch(taxonomyProvider).valueOrNull;

    if (codes.isEmpty) {
      return Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
        child: Material(
          color: c.brandSoft,
          borderRadius: AppRadius.md,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => context.push(Paths.categories),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 8, 10),
              child: Row(
                children: [
                  Icon(Icons.auto_awesome_rounded, size: 20, color: c.brand),
                  const SizedBox(width: 10),
                  Expanded(child: Text(t.t('m.cat.invite'), style: theme.textTheme.bodyMedium)),
                  Icon(Icons.chevron_right_rounded, color: c.brand),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Widget pill(String label, IconData icon, bool on, VoidCallback onTap) => Expanded(
      child: Semantics(
        button: true,
        selected: on,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: on ? null : onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsetsDirectional.symmetric(vertical: 8),
              decoration: BoxDecoration(color: on ? c.brand : Colors.transparent, borderRadius: BorderRadius.circular(999)),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 16, color: on ? c.brandInk : c.muted),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      style: theme.textTheme.labelLarge?.copyWith(color: on ? c.brandInk : c.muted, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: c.surface2,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: c.line),
            ),
            child: Row(
              children: [
                pill(t.t('m.cat.forYou'), Icons.auto_awesome_rounded, forYou, () => onChanged(true)),
                pill(t.t('m.cat.allJobs'), Icons.public_rounded, !forYou, () => onChanged(false)),
              ],
            ),
          ),
          if (forYou)
            Padding(
              padding: const EdgeInsetsDirectional.only(top: 6, start: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      categoryNames(tx, codes, t),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: c.muted),
                    ),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => context.push(Paths.categories),
                    child: Padding(
                      padding: const EdgeInsetsDirectional.symmetric(horizontal: 6, vertical: 4),
                      child: Text(
                        t.t('m.cat.change'),
                        style: theme.textTheme.bodySmall?.copyWith(color: c.brand, fontWeight: FontWeight.w700),
                      ),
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
