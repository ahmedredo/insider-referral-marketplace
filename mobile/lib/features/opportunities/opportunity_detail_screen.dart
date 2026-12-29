import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/app_mode.dart';
import '../../core/auth/session.dart';
import '../../core/catalog.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../../core/privacy.dart';
import '../../core/theme/app_theme.dart';
import '../chat/job_chats.dart';
import '../common/simple.dart';
import '../common/widgets.dart';
import '../common/wide_layout.dart';
import '../referrer/join_card.dart';
import '../referrer/referrer_providers.dart';
import 'follow_company.dart';
import 'opportunity_providers.dart';
import 'send_cv_page.dart';

/// One job: its name, and who can review your CV. The rest of the job is behind "Job details".
class OpportunityDetailScreen extends ConsumerStatefulWidget {
  const OpportunityDetailScreen({super.key, required this.id});

  final int id;

  @override
  ConsumerState<OpportunityDetailScreen> createState() => _OpportunityDetailScreenState();
}

class _OpportunityDetailScreenState extends ConsumerState<OpportunityDetailScreen> {
  bool _details = false;

  /// The offer tapped last; until then the first one that can still be asked.
  int? _tapped;

  int get id => widget.id;

  Future<void> _refresh() async {
    ref
      ..invalidate(opportunityProvider(id))
      ..invalidate(offersProvider(id));
    await Future.wait([ref.read(opportunityProvider(id).future), ref.read(offersProvider(id).future)]);
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final opp = ref.watch(opportunityProvider(id));
    final offers = ref.watch(offersProvider(id));
    // job-hunting mode, not the role the account signed up with: referrers look for jobs too (switching to job
    // hunting adds that side to the account), so they can ask like anyone else
    final isCandidate = ref.watch(meProvider) != null && ref.watch(appModeProvider) == AppMode.seeking;
    // my own offers on this job (when I also refer): I can't ask myself, the server would refuse it anyway
    final mine = isCandidate && (ref.watch(meProvider)?.holds(Role.referrer) ?? false)
        ? {for (final m in ref.watch(myOffersProvider).valueOrNull ?? const <MyOffer>[]) m.offerId}
        : const <int>{};
    final o = opp.valueOrNull;
    final list = offers.valueOrNull ?? const <OfferCard>[];
    // no new requests after the application deadline (DEADLINE_PASSED)
    bool canAsk(OfferCard c) =>
        isCandidate &&
        o != null &&
        !o.deadlinePassed &&
        !mine.contains(c.offerId) &&
        c.status == OfferStatus.open &&
        c.remainingCapacity > 0;
    final open = list.where((c) => c.offerId == _tapped).firstOrNull ?? list.where(canAsk).firstOrNull;
    final picked = open != null && canAsk(open) ? open : null;
    final wide = cardColumns(context) > 1;
    final details = _details || wide;

    final action = !list.any(canAsk)
        ? null
        : details && !wide
        ? FilledButton(onPressed: () => setState(() => _details = false), child: Text(t.t('m.job.choose'), textAlign: TextAlign.center))
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ActionNote(t.t(picked?.price == 0 ? 'req.freeReferral' : 'm.job.payLater')),
              FilledButton(
                onPressed: picked == null ? null : () => SendCvPage.open(context, offer: picked),
                child: Text(t.t('signup.continue')),
              ),
            ],
          );

    return StickyActionScaffold(
      appBar: AppBar(),
      body: opp.when(
        loading: () => const SkeletonList(count: 4, cardHeight: 72),
        error: (e, _) => ErrorView(error: e, onRetry: _refresh),
        data: (o) {
          final job = <Widget>[
            _JobHead(o, open: details, onToggle: wide ? null : () => setState(() => _details = !_details)),
            Reveal(open: details, child: _JobDetails(o, isCandidate: isCandidate)),
            // my chat with the referrer I asked about this job, right on the job
            if (isCandidate) _Gap(child: JobConversationsCard(opportunityId: o.id)),
            if (!isCandidate) _Gap(child: JoinOpportunityCard(opportunity: o)),
          ];
          final people = <Widget>[
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 24, pagePadding, 8),
              child: Semantics(
                header: true,
                child: Text(t.t(isCandidate ? 'm.job.who' : 'm.job.referring'), style: Theme.of(context).textTheme.titleLarge),
              ),
            ),
            ...offers.when(
              loading: () => [
                const Padding(padding: EdgeInsets.symmetric(horizontal: pagePadding, vertical: 8), child: Skeleton(height: 80, radius: 20)),
              ],
              error: (e, _) => [ErrorView(error: e, onRetry: () => ref.invalidate(offersProvider(id)))],
              data: (list) => list.isEmpty
                  ? [MessageView(icon: Icons.person_search_outlined, text: t.t('m.opp.noReferrers'))]
                  : [
                      for (final c in list)
                        ReferrerOfferRow(
                          offer: c,
                          mine: mine.contains(c.offerId),
                          open: c.offerId == open?.offerId,
                          canAsk: canAsk(c),
                          onTap: () => setState(() => _tapped = c.offerId),
                        ),
                    ],
            ),
          ];
          // on a laptop: the job on the left, the people to pick from beside it
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              padding: const EdgeInsetsDirectional.only(bottom: 24),
              children: wide
                  ? [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 3, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: job)),
                          const SizedBox(width: 24),
                          Expanded(
                            flex: 2,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                ...people,
                                if (action != null) Padding(padding: const EdgeInsets.all(pagePadding), child: action),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ]
                  : [...job, ...people],
            ),
          );
        },
      ),
      bottom: wide ? null : action,
    );
  }
}

/// Page margins around blocks that may turn out empty.
class _Gap extends StatelessWidget {
  const _Gap({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 8, pagePadding, 0), child: child);
}

/// The job's name, "Company, City", and the link that opens the details. A closed job says so here.
class _JobHead extends ConsumerWidget {
  const _JobHead(this.o, {required this.open, required this.onToggle});

  final Opportunity o;
  final bool open;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final city = o.location ?? '';
    final closed = o.deadlinePassed && o.applicationDeadline != null
        ? t.t('opp.deadlinePassed', {'d': t.date(o.applicationDeadline!, withTime: false)})
        : o.status != OpportunityStatus.open
        ? t.t('opp.status.${o.status.wire}')
        : null;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 12, pagePadding, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              o.title,
              textDirection: textDirOf(o.title),
              textAlign: Directionality.of(context) == TextDirection.rtl ? TextAlign.right : TextAlign.left,
              style: theme.textTheme.headlineSmall,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            t.list([o.companyName, if (city.isNotEmpty) t.city(city)]),
            style: theme.textTheme.bodyLarge?.copyWith(color: context.colors.muted),
          ),
          if (closed != null) ...[const SizedBox(height: 14), NoticeBanner(closed, tone: Tone.warn, icon: Icons.event_busy_outlined)],
          const SizedBox(height: 2),
          if (onToggle != null) RevealLink(label: t.t(open ? 'm.job.hide' : 'm.job.details'), open: open, onTap: onToggle!),
        ],
      ),
    );
  }
}

class _JobDetails extends ConsumerWidget {
  const _JobDetails(this.o, {required this.isCandidate});

  final Opportunity o;
  final bool isCandidate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final deadline = o.applicationDeadline;
    // a profession or a skill opens the jobs like this one
    void jobsWith(OpportunityFilter f) {
      ref.read(opportunityFilterProvider.notifier).set(f);
      context.go(Paths.opportunities);
    }

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 6, pagePadding, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if ((o.description ?? '').isNotEmpty) ...[
            Text(o.description!, textDirection: textDirOf(o.description!), style: theme.textTheme.bodyLarge),
            const SizedBox(height: 12),
          ],
          if (o.internal)
            Padding(
              padding: const EdgeInsetsDirectional.symmetric(vertical: 10),
              child: Text(t.t('opp.internal'), style: theme.textTheme.labelLarge),
            ),
          if (o.specialization != null)
            LabelValue(
              t.t('tx.profession'),
              _LinkWord(
                t.category('spec', o.specialization!.code, o.specialization!.name),
                hint: t.t('tx.moreLikeThis'),
                onTap: () => jobsWith(
                  OpportunityFilter(profession: Profession(field: o.field?.code, specialization: o.specialization!.code)),
                ),
              ),
            ),
          if (o.industry != null) LabelValue(t.t('tx.industry'), Text(t.category('industry', o.industry!.code, o.industry!.name))),
          if (o.seniority != null) LabelValue(t.t('m.filters.level'), Text(t.t('seniority.${o.seniority}'))),
          if (o.employmentType != null) LabelValue(t.t('m.filters.jobType'), Text(t.t('employment.${o.employmentType!.wire}'))),
          if (o.workMode != null) LabelValue(t.t('post.workMode'), Text(t.t('workMode.${o.workMode!.wire}'))),
          if (o.skills.isNotEmpty)
            LabelValue(
              t.t('tx.skills'),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 12,
                runSpacing: 10,
                children: [
                  for (final skill in o.skills)
                    _LinkWord(skill, hint: t.t('tx.skillFilter', {'skill': skill}), onTap: () => jobsWith(OpportunityFilter(skill: skill))),
                ],
              ),
            ),
          if (deadline != null && !o.deadlinePassed) LabelValue(t.t('m.job.applyBy'), Text(t.date(deadline, withTime: false))),
          LabelValue(t.t('m.job.posted'), Text(t.date(o.createdAt, withTime: false))),
          const SizedBox(height: 8),
          if ((o.jobLink ?? '').isNotEmpty)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                style: startAligned,
                onPressed: () async {
                  final uri = Uri.tryParse(o.jobLink!);
                  if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
                },
                icon: const Icon(Icons.open_in_new_rounded, size: 24),
                label: Text(t.t('m.job.openPosting')),
              ),
            ),
          if (isCandidate) FollowCompanyButton(o),
        ],
      ),
    );
  }
}

/// A value that is also a link.
class _LinkWord extends StatelessWidget {
  const _LinkWord(this.text, {required this.hint, required this.onTap});

  final String text, hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: hint,
    child: InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Text(text, textAlign: TextAlign.end, style: Theme.of(context).textTheme.labelLarge?.copyWith(color: context.colors.brand)),
    ),
  );
}

/// Someone who can review your CV: picture, name, fee. The one that is [open] is tinted and also shows how they've
/// done so far. Name and photo only through the privacy helpers.
class ReferrerOfferRow extends ConsumerWidget {
  const ReferrerOfferRow({super.key, required this.offer, required this.open, required this.canAsk, required this.onTap, this.mine = false});

  final OfferCard offer;
  final bool open, canAsk;
  final VoidCallback onTap;

  /// The offer is my own (I refer on this job): says so instead of offering a request.
  final bool mine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final r = offer.referrer;
    final label = referrerLabel(r, t);
    final full = offer.status == OfferStatus.full || offer.remainingCapacity <= 0;

    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: pagePadding, vertical: 4),
      child: Semantics(
        button: true,
        selected: open,
        child: Material(
          color: open ? c.brandSoft : Colors.transparent,
          borderRadius: AppRadius.md,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 16, vertical: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      // the real photo, or the nickname picture for anonymous referrers (the server sends the right one)
                      FileAvatar(
                        fileId: referrerPhotoId(r),
                        size: 48,
                        label: label,
                        background: open ? c.bg : null,
                        fallback: r.anonymous ? Icon(Icons.person_outline, semanticLabel: t.t('opp.anonymous')) : Initial(label),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(label, style: theme.textTheme.titleMedium),
                            const SizedBox(height: 2),
                            Text(t.price(offer.price), style: theme.textTheme.bodyMedium?.copyWith(color: c.muted)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      if (canAsk)
                        Tick(open)
                      else if (mine || full)
                        Text(t.t(mine ? 'm.job.yours' : 'opp.full'), style: theme.textTheme.labelMedium?.copyWith(color: c.muted)),
                    ],
                  ),
                  Reveal(open: open, child: _more(t, theme, c, r, full)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _more(I18n t, ThemeData theme, AppColors c, PublicReferrer r, bool full) {
    final stats = r.stats;
    final atATime = offer.capacityMode == CapacityMode.atATime;
    final lines = [
      if (mine) t.t('m.opp.yourOffer'),
      if (r.verifiedProfile) t.t('opp.verified'),
      // an anonymous name already ends with the job title
      if ((r.roleTitle ?? '').isNotEmpty && !r.anonymous) r.roleTitle!,
      t.t('opp.track', {'referred': t.number(stats.referralsSent), 'interviews': t.number(stats.reachedInterview)}),
      if (stats.avgResponseMinutes != null) t.t('opp.responseTime', {'t': responseTime(stats.avgResponseMinutes!, t)}),
      if (full)
        if (atATime) t.t('opp.fullNow') else t.t('opp.full')
      else if (atATime)
        t.t('opp.openNow', {'n': t.number(offer.remainingCapacity), 'cap': t.number(offer.capacity)})
      else
        t.t('opp.remaining', {'n': t.number(offer.remainingCapacity)}),
    ];
    return Padding(
      padding: const EdgeInsetsDirectional.only(top: 12, start: 64),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in lines)
            Padding(
              padding: const EdgeInsetsDirectional.only(top: 3),
              child: Text(line, style: theme.textTheme.bodySmall?.copyWith(color: c.muted)),
            ),
        ],
      ),
    );
  }
}
