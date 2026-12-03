import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/paths.dart';
import '../../ios/iphone_widgets.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/catalog.dart';
import '../../core/preferences.dart';
import '../../core/privacy.dart';
import '../../core/theme/app_theme.dart';
import '../common/widgets.dart';
import '../referrer/join_card.dart';
import 'follow_company.dart';
import 'opportunity_badges.dart';
import 'opportunity_providers.dart';
import 'request_sheet.dart';

class OpportunityDetailScreen extends ConsumerWidget {
  const OpportunityDetailScreen({super.key, required this.id});

  final int id;

  Future<void> _refresh(WidgetRef ref) async {
    ref
      ..invalidate(opportunityProvider(id))
      ..invalidate(offersProvider(id));
    await Future.wait([ref.read(opportunityProvider(id).future), ref.read(offersProvider(id).future)]);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final opp = ref.watch(opportunityProvider(id));
    final offers = ref.watch(offersProvider(id));
    final isCandidate = ref.watch(meProvider)?.role == Role.candidate;

    return Scaffold(
      appBar: AppBar(
        title: Text(opp.valueOrNull?.companyName ?? ''),
        actions: [ShareJobButton(opportunity: opp.valueOrNull)],
      ),
      body: opp.when(
        loading: () => const SkeletonList(count: 3, cardHeight: 140),
        error: (e, _) => ErrorView(error: e, onRetry: () => _refresh(ref)),
        data: (o) => RefreshIndicator(
          onRefresh: () => _refresh(ref),
          child: ListView(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 32),
            children: [
              _JobCard(o, isCandidate: isCandidate),
              if (!isCandidate) ...[const SizedBox(height: 12), JoinOpportunityCard(opportunity: o)],
              const SizedBox(height: 24),
              Semantics(header: true, child: Text(t.t('opp.chooseReferrer'), style: Theme.of(context).textTheme.titleLarge)),
              const SizedBox(height: 12),
              ...offers.when(
                loading: () => [const Skeleton(height: 180, radius: 12)],
                error: (e, _) => [ErrorView(error: e, onRetry: () => ref.invalidate(offersProvider(id)))],
                data: (list) => list.isEmpty
                    ? [MessageView(icon: Icons.person_search_outlined, text: t.t('m.opp.noReferrers'))]
                    : [
                        for (final c in list) ...[
                          ReferrerOfferCard(
                            offer: c,
                            // no new requests after the application deadline (DEADLINE_PASSED)
                            onRequest: isCandidate && c.status == OfferStatus.open && !o.deadlinePassed
                                ? () => showRequestSheet(context, offer: c)
                                : null,
                          ),
                          const SizedBox(height: 12),
                        ],
                      ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _JobCard extends ConsumerWidget {
  const _JobCard(this.o, {required this.isCandidate});

  final Opportunity o;
  final bool isCandidate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(o.companyName, style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 4),
            Semantics(
              header: true,
              child: Text(
                o.title,
                textDirection: textDirOf(o.title),
                style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            if (o.specialization != null || o.industry != null) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  // the profession opens more jobs like this one, like the website's badge
                  if (o.specialization != null)
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      tooltip: t.t('tx.moreLikeThis'),
                      label: Text(o.field != null ? '${o.field!.name} › ${o.specialization!.name}' : o.specialization!.name),
                      onPressed: () {
                        ref
                            .read(opportunityFilterProvider.notifier)
                            .set(OpportunityFilter(profession: Profession(field: o.field?.code, specialization: o.specialization!.code)));
                        context.go(Paths.opportunities);
                      },
                    ),
                  if (o.industry != null) Text(o.industry!.name, style: theme.textTheme.bodySmall),
                ],
              ),
            ],
            const SizedBox(height: 12),
            OpportunityBadges(o, showStatus: true),
            if (o.skills.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(t.t('tx.skills'), style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              // a skill opens the jobs that ask for it
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final skill in o.skills)
                    ActionChip(
                      label: Text(skill),
                      tooltip: t.t('tx.skillFilter', {'skill': skill}),
                      onPressed: () {
                        ref.read(opportunityFilterProvider.notifier).set(OpportunityFilter(skill: skill));
                        context.go(Paths.opportunities);
                      },
                    ),
                ],
              ),
            ],
            if (isCandidate) ...[const SizedBox(height: 8), FollowCompanyButton(o)],
            if ((o.location ?? '').isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(Icons.place_outlined, size: 18, color: theme.colorScheme.onSurfaceVariant),
                  const SizedBox(width: 4),
                  Expanded(child: Text(o.location!)),
                ],
              ),
            ],
            if ((o.jobExternalId ?? '').isNotEmpty) ...[
              const SizedBox(height: 4),
              Ltr('#${o.jobExternalId}', style: theme.textTheme.bodySmall),
            ],
            if ((o.description ?? '').isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(t.t('opp.description'), style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(o.description!, textDirection: textDirOf(o.description!)),
            ],
            if ((o.jobLink ?? '').isNotEmpty) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  final uri = Uri.tryParse(o.jobLink!);
                  if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
                },
                icon: const Icon(Icons.open_in_new_rounded),
                label: Text(t.t('opp.jobLink')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A referrer's offer as candidates see it. Name / photo / LinkedIn only through the privacy helpers.
class ReferrerOfferCard extends ConsumerWidget {
  const ReferrerOfferCard({super.key, required this.offer, this.onRequest});

  final OfferCard offer;
  final VoidCallback? onRequest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final r = offer.referrer;
    final label = referrerLabel(r, t);
    final linkedin = referrerLinkedin(r);
    final stats = r.stats;
    final full = offer.status == OfferStatus.full || offer.remainingCapacity <= 0;

    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                // the real photo, or the nickname picture for anonymous referrers (the server sends the right one)
                FileAvatar(
                  fileId: referrerPhotoId(r),
                  size: 44,
                  label: label,
                  fallback: r.anonymous
                      ? Icon(Icons.person_outline, semanticLabel: t.t('opp.anonymous'))
                      : Text(label.isEmpty ? '?' : label.characters.first, style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      Text(
                        [r.roleTitle, r.companyName].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (r.verifiedProfile) ToneChip('✓ ${t.t('opp.verified')}', Tone.good),
                if (linkedin != null)
                  TextButton.icon(
                    onPressed: () => launchUrl(Uri.parse(linkedin), mode: LaunchMode.externalApplication),
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: Text(t.t('req.linkedin')),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(t.t('opp.track', {'referred': t.number(stats.referralsSent), 'interviews': t.number(stats.reachedInterview)})),
            const SizedBox(height: 2),
            Semantics(
              label: stats.averageRating == null
                  ? t.t('opp.noRating')
                  : t.t('m.opp.ratingA11y', {'stars': stats.averageRating!.toStringAsFixed(1), 'n': stats.ratingCount}),
              excludeSemantics: true,
              child: Row(
                children: [
                  Icon(Icons.star_rounded, size: 18, color: stats.averageRating == null ? theme.disabledColor : context.colors.star),
                  const SizedBox(width: 4),
                  Text(
                    stats.averageRating == null
                        ? t.t('opp.noRating')
                        : '${t.number(double.parse(stats.averageRating!.toStringAsFixed(1)))} (${t.number(stats.ratingCount)})',
                  ),
                ],
              ),
            ),
            for (final rv in r.recentReviews.take(2)) ...[const SizedBox(height: 8), _Review(rv)],
            if (stats.avgResponseMinutes != null) ...[
              const SizedBox(height: 8),
              Text(t.t('opp.responseTime', {'t': responseTime(stats.avgResponseMinutes!, t)}), style: theme.textTheme.bodySmall),
            ],
            const Divider(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(t.money(offer.price), style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                ),
                Flexible(
                  child: switch ((full, offer.capacityMode)) {
                    (true, CapacityMode.atATime) => Text(t.t('opp.fullNow'), textAlign: TextAlign.end, style: theme.textTheme.bodySmall),
                    (true, _) => ToneChip(t.t('opp.full'), Tone.muted),
                    (false, CapacityMode.atATime) => Text(
                      t.t('opp.openNow', {'n': t.number(offer.remainingCapacity), 'cap': t.number(offer.capacity)}),
                      textAlign: TextAlign.end,
                    ),
                    (false, _) => Text(t.t('opp.remaining', {'n': t.number(offer.remainingCapacity)})),
                  },
                ),
              ],
            ),
            if (onRequest != null && !full) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton(onPressed: onRequest, child: Text(t.t('opp.request'))),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Review extends ConsumerWidget {
  const _Review(this.rv);

  final Review rv;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 8),
      decoration: BoxDecoration(
        border: BorderDirectional(start: BorderSide(color: theme.colorScheme.outlineVariant, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            label: t.t('m.opp.starsA11y', {'n': rv.stars}),
            excludeSemantics: true,
            child: Text('★' * rv.stars.clamp(0, 5), style: TextStyle(color: context.colors.star)),
          ),
          if ((rv.comment ?? '').isNotEmpty) Text(rv.comment!, textDirection: textDirOf(rv.comment!), style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}
