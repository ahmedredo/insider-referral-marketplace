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
import '../common/role_switch.dart';
import '../common/sheets.dart';
import '../common/widgets.dart';
import '../opportunities/opportunity_providers.dart';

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
      appBar: AppBar(
        title: Text(t.t('candidate.profileTitle')),
        actions: [
          IconButton(
            tooltip: t.t('m.settings.title'),
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push(Paths.settings),
          ),
        ],
      ),
      body: profile.when(
        skipLoadingOnRefresh: true,
        loading: () => const SkeletonList(count: 3, cardHeight: 120),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(candidateProfileProvider)),
        data: (p) => RefreshIndicator(
          onRefresh: refresh,
          child: ListView(
            padding: const EdgeInsetsDirectional.all(16),
            children: [
              _NameCard(p),
              const SizedBox(height: 12),
              _CvCard(p),
              const SizedBox(height: 12),
              const _PointsCard(),
              const SizedBox(height: 12),
              const _InterestsCard(),
              const SizedBox(height: 12),
              const RoleSwitchCard(),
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
  bool _busy = false;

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

  Future<void> _save() async {
    final t = ref.read(i18nProvider);
    setState(() => _busy = true);
    try {
      await ref.read(apiProvider).updateCandidateProfile(fullName: _name.text.trim());
      ref.invalidate(candidateProfileProvider);
      hapticSuccess();
      if (mounted) showToast(context, t.t('common.saved'));
    } catch (e) {
      if (mounted) showToast(context, t.error(e));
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
            TextField(
              controller: _name,
              decoration: InputDecoration(labelText: t.t('auth.fullName')),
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
            if (me != null) ...[const SizedBox(height: 12), Ltr('@${me.username}', style: Theme.of(context).textTheme.bodySmall)],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- CV

class _CvCard extends ConsumerStatefulWidget {
  const _CvCard(this.p);

  final CandidateProfile p;

  @override
  ConsumerState<_CvCard> createState() => _CvCardState();
}

class _CvCardState extends ConsumerState<_CvCard> {
  bool _uploading = false;
  bool _opening = false;
  double? _progress;
  Object? _error;

  Future<void> _upload() async {
    final f = await ref.read(filePickingProvider).pickPdf();
    if (f == null) return;
    final t = ref.read(i18nProvider);
    setState(() {
      _uploading = true;
      _progress = null;
      _error = null;
    });
    try {
      final api = ref.read(apiProvider);
      final info = await uploadCv(
        api,
        f,
        onProgress: (s, total) {
          if (total > 0 && mounted) setState(() => _progress = s / total);
        },
      );
      await api.updateCandidateProfile(defaultCvFileId: info.id);
      ref.invalidate(candidateProfileProvider);
      hapticSuccess();
      if (mounted) showToast(context, t.t('candidate.cvUploaded'));
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _open(int id) async {
    setState(() => _opening = true);
    try {
      await openStoredFile(ref, id);
    } catch (e) {
      if (mounted) showToast(context, ref.read(i18nProvider).error(e));
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final cvId = widget.p.defaultCvFileId;
    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.picture_as_pdf_outlined, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(child: Text(t.t('candidate.cv'), style: theme.textTheme.titleMedium)),
                if (cvId != null) ToneChip('✓ ${t.t('candidate.cvCurrent')}', Tone.good),
              ],
            ),
            const SizedBox(height: 12),
            if (cvId == null) ...[NoticeBanner(t.t('err.CV_REQUIRED'), tone: Tone.info), const SizedBox(height: 12)],
            if (_error != null) ...[NoticeBanner(t.error(_error!)), const SizedBox(height: 12)],
            if (_uploading) ...[
              LinearProgressIndicator(value: _progress, semanticsLabel: t.t('m.cv.uploading')),
              const SizedBox(height: 12),
            ],
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (cvId != null)
                  OutlinedButton.icon(
                    onPressed: _opening ? null : () => _open(cvId),
                    icon: const Icon(Icons.visibility_outlined),
                    label: Text(t.t('req.openCv')),
                  ),
                FilledButton.tonalIcon(
                  onPressed: _uploading ? null : _upload,
                  icon: const Icon(Icons.upload_file_rounded),
                  label: Text(t.t(cvId == null ? 'm.cv.upload' : 'm.cv.replace')),
                ),
              ],
            ),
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
                      child: Text(t.number(p.balance), style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.t('candidate.points'), style: theme.textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text(t.t('candidate.pointsText', {'balance': t.number(p.balance), 'daily': t.number(p.dailyAllowance)})),
                    if (p.nextResetAt != null) ...[
                      const SizedBox(height: 4),
                      Text(t.t('m.points.nextReset', {'t': t.date(p.nextResetAt)}), style: theme.textTheme.bodySmall),
                    ],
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

  static String label(Interest i, I18n t, List<Company> companies) {
    final parts = [
      if (i.roleCategory != null) t.t('roleCat.${i.roleCategory}'),
      if (i.seniority != null) t.t('seniority.${i.seniority}'),
      if (i.companyId != null) companies.where((c) => c.id == i.companyId).firstOrNull?.name ?? '#${i.companyId}',
    ];
    return parts.join(' · ');
  }

  Future<void> _change(BuildContext context, WidgetRef ref, Future<void> Function() action) async {
    try {
      await action();
      hapticSuccess();
    } catch (e) {
      if (context.mounted) showToast(context, ref.read(i18nProvider).error(e));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final interests = ref.watch(interestsProvider);
    final companies = ref.watch(companiesProvider).valueOrNull ?? const <Company>[];

    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t.t('candidate.interests'), style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(t.t('candidate.interestsText'), style: theme.textTheme.bodySmall),
            const SizedBox(height: 12),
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
                          label: Text(label(list[i], t, companies)),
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
  String? _role, _level;
  Company? _company;

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final companies = ref.watch(companiesProvider).valueOrNull ?? const <Company>[];
    final valid = _role != null || _company != null;

    Widget picker(String title, String value, VoidCallback onTap) => ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: Text(value),
      trailing: const Icon(Icons.arrow_drop_down),
      onTap: onTap,
    );

    return SafeArea(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t.t('candidate.addInterest'), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            picker(t.t('post.roleCategory'), _role == null ? t.t('opp.allRoles') : t.t('roleCat.$_role'), () async {
              final v = await showChoiceSheet<String>(
                context,
                title: t.t('post.roleCategory'),
                options: [for (final r in roleCategories) (r, t.t('roleCat.$r'))],
                selected: _role,
                anyLabel: t.t('opp.allRoles'),
                clearValue: '',
              );
              if (v != null) setState(() => _role = v.isEmpty ? null : v);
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
            if (!valid) Text(t.t('m.interests.needOne'), style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: valid
                  ? () => Navigator.pop(context, Interest(roleCategory: _role, companyId: _company?.id, seniority: _level))
                  : null,
              child: Text(t.t('candidate.addInterest')),
            ),
          ],
        ),
      ),
    );
  }
}
