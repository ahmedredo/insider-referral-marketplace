import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/catalog.dart';
import '../../core/files.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../common/categories.dart';
import '../common/mode_switch.dart';
import '../common/settings_screen.dart' show AccountActionsCard;
import '../common/sheets.dart';
import '../common/taxonomy_pickers.dart';
import '../common/widgets.dart';
import '../opportunities/opportunity_providers.dart';
import '../common/brand.dart';
import 'cv_links.dart';
import '../referrer/referrer_providers.dart';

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

    Future<void> refresh() async {
      ref
        ..invalidate(candidateProfileProvider)
        ..invalidate(pointsProvider)
        ..invalidate(interestsProvider);
      await ref.read(candidateProfileProvider.future);
    }

    return Scaffold(
      appBar: brandAppBar(title: t.t('candidate.profileTitle'), settings: true),
      body: profile.when(
        skipLoadingOnRefresh: true,
        loading: () => const SkeletonList(count: 3, cardHeight: 120),
        // switching sides and logging out still work when the profile can't load
        error: (e, _) => profileTabFallback(t, e, () => ref.invalidate(candidateProfileProvider)),
        data: (p) => RefreshIndicator(
          onRefresh: refresh,
          child: ListView(
            padding: const EdgeInsetsDirectional.all(16),
            children: [
              // who you are first, then which side of the app you're on
              _NameCard(p),
              const SizedBox(height: 12),
              const ModeCard(),
              const SizedBox(height: 12),
              const MyCategoriesCard(),
              const SizedBox(height: 12),
              CvLinksCard(p.cvs),
              const SizedBox(height: 12),
              const _PointsCard(),
              const SizedBox(height: 12),
              const _InterestsCard(),
              const SizedBox(height: 24),
              const AccountActionsCard(),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- name

class _NameCard extends ConsumerStatefulWidget {
  const _NameCard(this.p);

  final CandidateProfile p;

  @override
  ConsumerState<_NameCard> createState() => _NameCardState();
}

class _NameCardState extends ConsumerState<_NameCard> {
  late final _name = TextEditingController(text: widget.p.fullName);
  bool _busy = false, _photoBusy = false;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _uploadPhoto() async {
    final t = ref.read(i18nProvider);
    final file = await ref.read(filePickingProvider).pickPhoto();
    if (file == null) return;
    setState(() => _photoBusy = true);
    try {
      final api = ref.read(apiProvider);
      final f = await uploadPhoto(api, file);
      await api.updateCandidateProfile(photoFileId: f.id);
      hapticSuccess();
      // one photo for both sides: the referrer profile shows it too
      ref
        ..invalidate(candidateProfileProvider)
        ..invalidate(referrerProfileProvider);
      if (mounted) showToast(context, t.t('ref.photoSaved'));
    } catch (e) {
      if (mounted) showToast(context, t.error(e), error: true);
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  Future<void> _save() async {
    final t = ref.read(i18nProvider);
    setState(() => _busy = true);
    try {
      await ref.read(apiProvider).updateCandidateProfile(fullName: _name.text.trim());
      ref.invalidate(candidateProfileProvider);
      hapticSuccess();
      if (!mounted) return;
      showToast(context, t.t('common.saved'));
      // saved: back to where I came from (a page opened from the Profile tab); the tab's own page stays
      if (context.canPop()) context.pop();
    } catch (e) {
      if (mounted) showToast(context, t.error(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final changed = _name.text.trim().isNotEmpty && _name.text.trim() != widget.p.fullName;
    final me = ref.watch(meProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PhotoPickerRow(
              fileId: widget.p.photoFileId,
              title: t.t('cand.photo'),
              hint: t.t('m.cand.photoHint'),
              busy: _photoBusy,
              onPick: _uploadPhoto,
              fallback: Text(widget.p.fullName.isEmpty ? '?' : widget.p.fullName.characters.first.toUpperCase()),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              decoration: InputDecoration(labelText: t.t('auth.fullName'), helperText: t.t('cand.realNameHint'), helperMaxLines: 4),
            ),
            if (changed) ...[
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: SizedBox(
                  width: 140,
                  child: BusyButton(label: t.t('common.save'), busy: _busy, onPressed: _save),
                ),
              ),
            ],
            if (me != null) ...[
              const Divider(height: 24),
              Row(
                children: [
                  Expanded(child: Ltr(me.email ?? '@${me.username}', style: Theme.of(context).textTheme.bodySmall)),
                  TextButton.icon(
                    onPressed: () => context.push(Paths.account),
                    icon: const Icon(Icons.manage_accounts_outlined, size: 18),
                    label: Text(t.t('nav.account')),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- points

class _PointsCard extends ConsumerWidget {
  const _PointsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final points = ref.watch(pointsProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: points.when(
          loading: () => const Skeleton(height: 96),
          error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(pointsProvider)),
          data: (p) => Row(
            children: [
              Semantics(
                label: t.t('candidate.pointsText', {'balance': p.balance, 'daily': p.dailyAllowance}),
                excludeSemantics: true,
                child: SizedBox.square(
                  dimension: 96,
                  child: CustomPaint(
                    painter: _RingPainter(
                      value: p.dailyAllowance == 0 ? 0 : math.min(1, p.balance / p.dailyAllowance),
                      color: theme.colorScheme.primary,
                      track: context.colors.mutedSoft,
                    ),
                    child: Center(
                      child: p.locked
                          ? Icon(Icons.lock_rounded, size: 34, color: context.colors.warn)
                          : Text(t.number(p.balance), style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TitleWithInfo(
                      t.t('candidate.points'),
                      info: [t.t('m.points.info'), if (p.nextResetAt != null) t.t('m.points.nextReset', {'t': t.date(p.nextResetAt)})].join('\n\n'),
                    ),
                    if (p.locked) ...[
                      Text(t.t(p.lockedByQuestion ? 'm.points.lockedQuestionShort' : 'm.points.lockedShort'), style: TextStyle(color: context.colors.warn, fontWeight: FontWeight.w600)),
                      if (p.lockedRequestId != null)
                        TextButton.icon(
                          style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                          onPressed: () => context.push(Paths.request(p.lockedRequestId!)),
                          icon: const Icon(Icons.lock_open_rounded, size: 18),
                          label: Text(t.t('m.points.payNow')),
                        ),
                    ] else
                      Text(t.t('candidate.pointsText', {'balance': t.number(p.balance), 'daily': t.number(p.dailyAllowance)})),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.value, required this.color, required this.track});

  final double value;
  final Color color, track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 10.0;
    final rect = Offset.zero & size;
    final arc = rect.deflate(stroke / 2);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    canvas.drawArc(arc, 0, math.pi * 2, false, base);
    if (value > 0) {
      canvas.drawArc(
        arc,
        -math.pi / 2,
        math.pi * 2 * value,
        false,
        base
          ..color = color
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.value != value || old.color != color || old.track != track;
}

// ---------------------------------------------------------------- interests

class _InterestsCard extends ConsumerWidget {
  const _InterestsCard();

  static String label(Interest i, I18n t, List<Company> companies, Taxonomy? tx) {
    final parts = [
      ?professionLabel(tx, Profession(field: i.field, specialization: i.specialization), t),
      if (i.industry != null) tx?.industryName(i.industry) ?? i.industry!,
      if (i.keyword != null) '“${i.keyword}”',
      if (i.seniority != null) t.t('seniority.${i.seniority}'),
      if (i.companyId != null) companies.where((c) => c.id == i.companyId).firstOrNull?.name ?? '#${i.companyId}',
      if (i.location != null) t.city(i.location!),
    ];
    return t.dots(parts);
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

    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TitleWithInfo(t.t('candidate.interests'), info: t.t('candidate.interestsText')),
            const SizedBox(height: 8),
            interests.when(
              loading: () => const Skeleton(height: 40),
              error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(interestsProvider)),
              data: (list) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (list.isEmpty) Text(t.t('m.interests.empty')),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var i = 0; i < list.length; i++)
                        InputChip(
                          label: Text(label(list[i], t, companies, tx)),
                          onDeleted: () => _change(context, ref, () => ref.read(interestsProvider.notifier).removeAt(i)),
                          deleteButtonTooltipMessage: t.t('candidate.remove'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (list.length < 20)
                    TextButton.icon(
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
                      icon: const Icon(Icons.add),
                      label: Text(t.t('candidate.addInterest')),
                    ),
                ],
              ),
            ),
          ],
        ),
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

    Widget picker(String title, String value, VoidCallback onTap) => ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: Text(value),
      trailing: const Icon(Icons.arrow_drop_down),
      onTap: onTap,
    );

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
              Text(t.t('candidate.interestsText'), style: Theme.of(context).textTheme.bodySmall),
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
              if (!valid) Text(t.t('m.interests.needOne'), style: Theme.of(context).textTheme.bodySmall),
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
