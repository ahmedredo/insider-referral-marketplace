import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/catalog.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../common/categories.dart';
import '../common/sheets.dart';
import '../common/simple.dart';
import '../common/taxonomy_pickers.dart';
import '../common/widgets.dart';
import 'opportunity_providers.dart';

/// Every jobs filter on one page, one row each. Nothing changes in the list until "Show jobs"; closing the page
/// leaves the list as it was.
class FiltersPage extends ConsumerStatefulWidget {
  const FiltersPage({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const FiltersPage()),
  );

  @override
  ConsumerState<FiltersPage> createState() => _FiltersPageState();
}

class _FiltersPageState extends ConsumerState<FiltersPage> {
  late OpportunityFilter _f = ref.read(opportunityFilterProvider);

  void _set(OpportunityFilter f) => setState(() => _f = f);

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
    final theme = Theme.of(context);
    final c = context.colors;
    final tx = ref.watch(taxonomyProvider).valueOrNull;
    final mine = ref.watch(myCategoriesProvider).valueOrNull;
    Widget row(String title, String? value, Future<void> Function(I18n) pick) =>
        NavRow(title: title, value: value ?? t.t('m.filters.any'), picked: value != null, onTap: () => pick(t));

    return StickyActionScaffold(
      appBar: AppBar(
        leading: IconButton(tooltip: t.t('common.cancel'), icon: const Icon(Icons.close_rounded, size: 28), onPressed: () => Navigator.pop(context)),
        actions: [
          TextButton(
            onPressed: _f.isEmpty ? null : () => _set(OpportunityFilter(q: _f.q, forYou: _f.forYou)),
            child: Text(t.t('m.opp.reset')),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: ListView(
            padding: const EdgeInsetsDirectional.only(top: 12, bottom: 16),
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 0, pagePadding, 20),
                child: Semantics(header: true, child: Text(t.t('m.filters.title'), style: theme.textTheme.headlineSmall)),
              ),
              if (mine != null && mine.isNotEmpty)
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 0, pagePadding, 12),
                  child: Material(
                    color: c.brandSoft,
                    borderRadius: AppRadius.sm,
                    clipBehavior: Clip.antiAlias,
                    child: SwitchListTile(
                      contentPadding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 8),
                      title: Text(t.t('m.filters.mine'), style: theme.textTheme.titleMedium),
                      // a picked profession is looked for in every field
                      value: _f.forYou && _f.profession.isAny,
                      onChanged: (on) => _set(_f.copyWith(forYou: on, profession: on ? Profession.any : null)),
                    ),
                  ),
                )
              else if (mine != null)
                NavRow(title: t.t('m.cat.card'), value: t.t('m.cat.pick'), picked: true, onTap: () => context.push(Paths.categories)),
              row(t.t('tx.profession'), professionLabel(tx, _f.profession, t), _pickProfession),
              row(t.t('tx.industry'), _f.industry == null ? null : (tx?.industryName(_f.industry) ?? _f.industry!), _pickIndustry),
              row(t.t('m.filters.level'), _f.seniority == null ? null : t.t('seniority.${_f.seniority}'), _pickLevel),
              row(t.t('verify.company'), _f.company?.name, _pickCompany),
              row(t.t('post.workMode'), _f.workMode == null ? null : t.t('workMode.${_f.workMode!.wire}'), _pickWorkMode),
              row(
                t.t('m.filters.jobType'),
                _f.employmentType == null ? null : t.t('employment.${_f.employmentType!.wire}'),
                _pickEmployment,
              ),
              row(t.t('m.filters.city'), _f.location.isEmpty ? null : t.city(_f.location), _pickLocation),
            ],
          ),
        ),
      ),
      bottom: FilledButton(
        onPressed: () {
          ref.read(opportunityFilterProvider.notifier).set(_f);
          Navigator.pop(context);
        },
        child: Text(t.t('m.filters.show')),
      ),
    );
  }
}
