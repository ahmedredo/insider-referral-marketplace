import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/app_mode.dart';
import '../../core/auth/session.dart';
import '../../core/catalog.dart';
import '../../core/preferences.dart';
import '../../core/privacy.dart';
import '../../core/theme/app_theme.dart';
import '../chat/job_chats.dart';
import '../common/widgets.dart';
import '../common/company_badge.dart';
import '../referrer/join_card.dart';
import '../referrer/referrer_providers.dart';
import 'follow_company.dart';
import 'opportunity_badges.dart';
import 'opportunity_providers.dart';
import '../common/wide_layout.dart';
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
    // job-hunting mode, not the role the account signed up with: referrers look for jobs too (switching to job
    // hunting adds that side to the account), so they get the request buttons like anyone else
    final isCandidate = ref.watch(meProvider) != null && ref.watch(appModeProvider) == AppMode.seeking;
    // my own offers on this job (when I also refer): no request button, the server would refuse it anyway
    final mine = isCandidate && (ref.watch(meProvider)?.holds(Role.referrer) ?? false)
        ? {for (final m in ref.watch(myOffersProvider).valueOrNull ?? const <MyOffer>[]) m.offerId}
        : const <int>{};

    return Scaffold(
      appBar: AppBar(title: Text(opp.valueOrNull?.companyName ?? '')),
      body: opp.when(
        loading: () => const SkeletonList(count: 3, cardHeight: 140),
        error: (e, _) => ErrorView(error: e, onRetry: () => _refresh(ref)),
        data: (o) => RefreshIndicator(
          onRefresh: () => _refresh(ref),
          child: Builder(
            builder: (context) {
              final job = <Widget>[
              _JobCard(o, isCandidate: isCandidate),
              // my chat with the referrer I asked about this job, right on the job
              if (isCandidate) ...[const SizedBox(height: 12), JobConversationsCard(opportunityId: o.id)],
              if (!isCandidate) ...[const SizedBox(height: 12), JoinOpportunityCard(opportunity: o)],
              ];
              final referrers = <Widget>[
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
                            mine: mine.contains(c.offerId),
                            // no new requests after the application deadline (DEADLINE_PASSED)
                            onRequest: isCandidate && !mine.contains(c.offerId) && c.status == OfferStatus.open && !o.deadlinePassed
                                ? () => showRequestSheet(context, offer: c)
                                : null,
                          ),
                          const SizedBox(height: 12),
                        ],
                      ],
              ),
              ];
              // on a laptop: the job on the left, the professionals to pick from beside it
              if (cardColumns(context) > 1) {
                return ListView(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 32),
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 3, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: job)),
                        const SizedBox(width: 24),
                        Expanded(flex: 2, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: referrers)),
                      ],
                    ),
                  ],
                );
              }
              return ListView(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 32),
                children: [...job, const SizedBox(height: 24), ...referrers],
              );
            },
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
            Row(children: [
              CompanyBadge(o.companyName),
              const SizedBox(width: 12),
              Expanded(child: Text(o.companyName, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant))),
            ]),
            const SizedBox(height: 14),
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
                      label: Text(
                        [
                          if (o.field != null) t.category('field', o.field!.code, o.field!.name),
                          t.category('spec', o.specialization!.code, o.specialization!.name),
                        ].join(' › '),
                      ),
                      onPressed: () {
                        ref
                            .read(opportunityFilterProvider.notifier)
                            .set(OpportunityFilter(profession: Profession(field: o.field?.code, specialization: o.specialization!.code)));
                        context.go(Paths.opportunities);
                      },
                    ),
                  if (o.industry != null) Text(t.category('industry', o.industry!.code, o.industry!.name), style: theme.textTheme.bodySmall),
                ],
              ),
            ],
            const SizedBox(height: 12),
            OpportunityBadges(o, showStatus: true),
            if (o.skills.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(t.t('post.requirements'), style: theme.textTheme.titleSmall),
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
                  Expanded(child: Text(t.city(o.location!))),
                ],
              ),
            ],
            if ((o.description ?? '').isNotEmpty) ...[
              const Divider(height: 30),
              Text(t.t('opp.description'), style: theme.textTheme.titleMedium),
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
  const ReferrerOfferCard({super.key, required this.offer, this.onRequest, this.mine = false});

  /// The offer is my own (I refer on this job): says so instead of offering a request.
  final bool mine;

  final OfferCard offer;
  final VoidCallback? onRequest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final r = offer.referrer;
    final label = referrerLabel(r, t);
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
                        t.dots([r.roleTitle, r.companyName]),
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (r.verifiedProfile) ...[
              const SizedBox(height: 10),
              ToneChip('✓ ${t.t('opp.verified')}', Tone.good),
            ],
            const SizedBox(height: 8),
            Row(children: [
              Icon(Icons.insights_rounded, size: 18, color: context.colors.muted),
              const SizedBox(width: 8),
              Expanded(child: Text(t.t('opp.track', {'referred': t.number(stats.referralsSent), 'interviews': t.number(stats.reachedInterview)}))),
            ]),
            if (stats.avgResponseMinutes != null) ...[
              const SizedBox(height: 8),
              Text(t.t('opp.responseTime', {'t': responseTime(stats.avgResponseMinutes!, t)}), style: theme.textTheme.bodySmall),
            ],
            const Divider(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(t.price(offer.price), style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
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
            if (mine) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsetsDirectional.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(color: context.colors.mutedSoft, borderRadius: AppRadius.md),
                child: Row(
                  children: [
                    Icon(Icons.person_pin_outlined, size: 18, color: context.colors.muted),
                    const SizedBox(width: 8),
                    Expanded(child: Text(t.t('m.opp.yourOffer'), style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
                  ],
                ),
              ),
            ] else if (onRequest != null && !full) ...[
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
