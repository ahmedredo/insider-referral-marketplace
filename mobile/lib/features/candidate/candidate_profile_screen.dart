import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/catalog.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../common/categories.dart';
import '../common/my_details_page.dart';
import '../common/profile_page.dart';
import '../common/sheets.dart';
import '../common/simple.dart';
import '../common/taxonomy_pickers.dart';
import '../common/widgets.dart';
import '../opportunities/opportunity_providers.dart';
import '../common/brand.dart';
import 'cv_links.dart';

/// Interests (saved on every change, optimistically).
class InterestsController extends AutoDisposeAsyncNotifier<List<Interest>> {
  @override
  Future<List<Interest>> build() => ref.watch(apiProvider).getInterests();

  Future<void> _replace(List<Interest> next) async {
    final before = state.valueOrNull ?? const [];
    state = AsyncData(next);
    try {
      state = AsyncData(await ref.read(apiProvider).replaceInterests(next));
    } catch (_) {
      state = AsyncData(before);
      rethrow;
    }
  }

  Future<void> add(Interest i) => _replace([...?state.valueOrNull, i]);
  Future<void> removeAt(int index) => _replace([...?state.valueOrNull]..removeAt(index));
}

final interestsProvider = AsyncNotifierProvider.autoDispose<InterestsController, List<Interest>>(InterestsController.new);

class CandidateProfileScreen extends ConsumerWidget {
  const CandidateProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final profile = ref.watch(candidateProfileProvider);
    final p = profile.valueOrNull;
    final noFields = ref.watch(myCategoriesProvider).valueOrNull?.isEmpty ?? false;

    return ProfilePage(
      loading: p == null && !profile.hasError,
      error: p == null ? profile.error : null,
      onRefresh: () async {
        ref
          ..invalidate(candidateProfileProvider)
          ..invalidate(pointsProvider);
        await ref.read(candidateProfileProvider.future).then((_) {}, onError: (_) {});
      },
      header: p == null
          ? null
          : ProfileHeader(
              fileId: p.photoFileId,
              name: p.fullName,
              onTap: () => openPage<void>(context, MyDetailsPage(referring: false, name: p.fullName)),
            ),
      rows: p == null
          ? const []
          : [
              NavRow(
                icon: Icons.description_outlined,
                title: t.t('m.profile.myCv'),
                value: p.cvs.isEmpty ? t.t('m.profile.add') : null,
                picked: true,
                onTap: () => openPage<void>(context, const MyCvsPage()),
              ),
              NavRow(
                icon: Icons.category_outlined,
                title: t.t('m.cat.card'),
                value: noFields ? t.t('m.cat.pick') : null,
                picked: true,
                onTap: () => context.push(Paths.categories),
              ),
              NavRow(
                icon: Icons.notifications_active_outlined,
                title: t.t('candidate.interests'),
                onTap: () => openPage<void>(context, const JobAlertsPage()),
              ),
              const _PointsRow(),
            ],
    );
  }
}

// ---------------------------------------------------------------- points

/// "3 points left today". Tap for what points are and when they renew, or why they're paused.
class _PointsRow extends ConsumerWidget {
  const _PointsRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final p = ref.watch(pointsProvider).valueOrNull;
    if (p == null) return const SizedBox.shrink();
    final title = p.locked
        ? t.t('m.points.paused')
        : p.balance == 1
        ? t.t('m.points.leftOne')
        : t.t('m.points.left', {'n': t.number(p.balance)});
    return NavRow(
      icon: p.locked ? Icons.lock_outline_rounded : Icons.toll_outlined,
      title: title,
      onTap: () => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 0, pagePadding, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: Theme.of(ctx).textTheme.titleLarge),
                const SizedBox(height: 10),
                Text(
                  p.locked
                      ? t.t(p.lockedByQuestion ? 'm.points.lockedQuestionShort' : 'm.points.lockedShort')
                      : [t.t('m.points.info'), if (p.nextResetAt != null) t.t('m.points.nextReset', {'t': t.date(p.nextResetAt)})].join('\n\n'),
                  style: Theme.of(ctx).textTheme.bodyLarge?.copyWith(color: context.colors.muted),
                ),
                const SizedBox(height: 24),
                if (p.locked && p.lockedRequestId != null)
                  FilledButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      context.push(Paths.request(p.lockedRequestId!));
                    },
                    child: Text(t.t('m.points.payNow')),
                  )
                else
                  FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(t.t('m.gotIt'))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- job alerts

/// The searches we watch for you: one row each, with a cross to remove it, and "Add alert".
class JobAlertsPage extends ConsumerWidget {
  const JobAlertsPage({super.key});

  static String label(Interest i, I18n t, List<Company> companies, Taxonomy? tx) {
    final parts = [
      ?professionLabel(tx, Profession(field: i.field, specialization: i.specialization), t),
      if (i.industry != null) tx?.industryName(i.industry) ?? i.industry!,
      if (i.keyword != null) '“${i.keyword}”',
      if (i.seniority != null) t.t('seniority.${i.seniority}'),
      if (i.companyId != null) companies.where((c) => c.id == i.companyId).firstOrNull?.name ?? '#${i.companyId}',
      if (i.location != null) t.city(i.location!),
    ];
    return t.list(parts);
  }

  Future<void> _change(BuildContext context, WidgetRef ref, Future<void> Function() action) async {
    try {
      await action();
      hapticSuccess();
    } catch (e) {
      if (context.mounted) showToast(context, ref.read(i18nProvider).error(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final interests = ref.watch(interestsProvider);
    final companies = ref.watch(companiesProvider).valueOrNull ?? const <Company>[];
    final tx = ref.watch(taxonomyProvider).valueOrNull;

    final list = interests.valueOrNull;
    return StickyActionScaffold(
      appBar: AppBar(actions: [InfoTip(t.t('candidate.interestsText'), title: t.t('candidate.interests')), const SizedBox(width: 12)]),
      body: ListView(
        padding: const EdgeInsetsDirectional.only(bottom: 24),
        children: [
          PageHead(t.t('candidate.interests'), subtitle: t.t('m.alerts.sub')),
          const SizedBox(height: 12),
          if (list == null && interests.hasError)
            ErrorView(error: interests.error!, onRetry: () => ref.invalidate(interestsProvider))
          else if (list == null)
            const Padding(padding: EdgeInsets.all(pagePadding), child: Skeleton(height: 48))
          else if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: pagePadding, vertical: 12),
              child: Text(t.t('m.interests.empty'), style: Theme.of(context).textTheme.bodyLarge),
            )
          else
            for (final (i, a) in list.indexed)
              PlainRow(
                padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 8, 12, 8),
                title: label(a, t, companies, tx),
                trailing: IconButton(
                  tooltip: t.t('candidate.remove'),
                  icon: Icon(Icons.close_rounded, color: context.colors.muted),
                  onPressed: () => _change(context, ref, () => ref.read(interestsProvider.notifier).removeAt(i)),
                ),
              ),
        ],
      ),
      bottom: list == null || list.length >= 20
          ? null
          : FilledButton.icon(
              onPressed: () async {
                final added = await showModalBottomSheet<Interest>(
                  context: context,
                  useRootNavigator: true,
                  isScrollControlled: true,
                  builder: (_) => const _AddInterestSheet(),
                );
                if (added != null && context.mounted) {
                  await _change(context, ref, () => ref.read(interestsProvider.notifier).add(added));
                }
              },
              icon: const Icon(Icons.add_rounded),
              label: Text(t.t('candidate.addInterest')),
            ),
    );
  }
}

class _AddInterestSheet extends ConsumerStatefulWidget {
  const _AddInterestSheet();

  @override
  ConsumerState<_AddInterestSheet> createState() => _AddInterestSheetState();
}

class _AddInterestSheetState extends ConsumerState<_AddInterestSheet> {
  Profession _profession = Profession.any;
  String? _industry, _level;
  Company? _company;
  final _keyword = TextEditingController();

  @override
  void initState() {
    super.initState();
    _keyword.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _keyword.dispose();
    super.dispose();
  }

  String? get _kw => _keyword.text.trim().isEmpty ? null : _keyword.text.trim();

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final companies = ref.watch(companiesProvider).valueOrNull ?? const <Company>[];
    final tx = ref.watch(taxonomyProvider).valueOrNull;
    // at least a profession (or field), industry, company or keyword
    final valid = !_profession.isAny || _industry != null || _company != null || _kw != null;

    Widget picker(String title, String value, VoidCallback onTap) => NavRow(inset: 0, title: title, value: value, onTap: onTap);

    return SafeArea(
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(24, 0, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(t.t('candidate.addInterest'), style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(t.t('m.interests.needOne'), style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: context.colors.muted)),
              const SizedBox(height: 8),
              picker(t.t('tx.profession'), professionLabel(tx, _profession, t) ?? t.t('tx.anyProfession'), () async {
                final v = await pickProfession(context, ref, anyLabel: t.t('tx.anyProfession'), selected: _profession);
                if (v != null) setState(() => _profession = v);
              }),
              picker(t.t('tx.industry'), _industry == null ? t.t('tx.anyIndustry') : (tx?.industryName(_industry) ?? _industry!), () async {
                final v = await pickIndustry(context, ref, selected: _industry, anyLabel: t.t('tx.anyIndustry'));
                if (v != null) setState(() => _industry = v.isEmpty ? null : v);
              }),
              picker(t.t('verify.company'), _company?.name ?? t.t('candidate.anyCompany'), () async {
                const any = Company(id: -1, name: '');
                final v = await showChoiceSheet<Company>(
                  context,
                  title: t.t('verify.company'),
                  options: [for (final c in companies) (c, c.name)],
                  selected: _company,
                  anyLabel: t.t('candidate.anyCompany'),
                  clearValue: any,
                );
                if (v != null) setState(() => _company = v.id == -1 ? null : v);
              }),
              picker(t.t('post.seniority'), _level == null ? t.t('opp.allSeniority') : t.t('seniority.$_level'), () async {
                final v = await showChoiceSheet<String>(
                  context,
                  title: t.t('post.seniority'),
                  options: [for (final s in seniorities) (s, t.t('seniority.$s'))],
                  selected: _level,
                  anyLabel: t.t('opp.allSeniority'),
                  clearValue: '',
                );
                if (v != null) setState(() => _level = v.isEmpty ? null : v);
              }),
              const SizedBox(height: 8),
              TextField(
                controller: _keyword,
                maxLength: 40,
                decoration: InputDecoration(labelText: t.t('candidate.keyword'), hintText: t.t('candidate.keywordPlaceholder')),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: valid
                    ? () => Navigator.pop(
                        context,
                        Interest(
                          field: _profession.specialization == null ? _profession.field : null,
                          specialization: _profession.specialization,
                          industry: _industry,
                          companyId: _company?.id,
                          seniority: _level,
                          keyword: _kw,
                        ),
                      )
                    : null,
                child: Text(t.t('candidate.addInterest')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
