import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/catalog.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../candidate/cv_links.dart';
import '../chat/job_chats.dart';
import '../common/simple.dart';
import '../common/widgets.dart';
import '../requests/request_providers.dart';

/// Requests people sent me. The next one to review is open at the top, with their note; then one row per person.
/// Lives inside the Requests tab.
class IncomingRequestsBody extends ConsumerWidget {
  const IncomingRequestsBody({super.key});

  static bool _isNew(RequestView r) => r.status == RequestStatus.requested || r.status == RequestStatus.underReview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final filter = ref.watch(incomingFilterProvider);

    return ref
        .watch(incomingRequestsProvider(filter))
        .when(
          skipLoadingOnRefresh: true,
          loading: () => const SkeletonList(count: 4, cardHeight: 88),
          error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(incomingRequestsProvider(filter))),
          data: (all) {
            // the ones to review first, otherwise in the server's order
            final list = [...all.where(_isNew), ...all.where((r) => !_isNew(r))];
            final top = list.isNotEmpty && _isNew(list.first) ? list.first : null;
            final rows = top == null ? list : list.skip(1).toList();
            return RefreshIndicator(
              onRefresh: () => ref.refresh(incomingRequestsProvider(filter).future),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsetsDirectional.only(top: 4, bottom: 24),
                children: [
                  if (list.isEmpty) ...[
                    const SizedBox(height: 48),
                    MessageView(
                      icon: Icons.inbox_outlined,
                      text: t.t('m.incoming.empty'),
                      actionLabel: t.t('nav.post'),
                      onAction: () => context.push(Paths.referrerPost),
                    ),
                  ],
                  if (top != null) NextApplicant(top),
                  for (final r in rows) ApplicantRow(r),
                ],
              ),
            );
          },
        );
  }
}

String _name(RequestView r, String fallback) => (r.candidate?.fullName ?? '').isEmpty ? fallback : r.candidate!.fullName;

/// The next person to review: who, for which job, their note, and "Open CV".
class NextApplicant extends ConsumerWidget {
  const NextApplicant(this.r, {super.key});

  final RequestView r;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final name = _name(r, t.t('req.candidate'));
    final cv = r.candidate?.cvUrl ?? '';
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 0, pagePadding, 16),
      child: Material(
        color: c.brandSoft,
        borderRadius: AppRadius.lg,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push(Paths.request(r.id)),
          child: Padding(
            padding: const EdgeInsetsDirectional.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    FileAvatar(fileId: r.candidate?.photoFileId, label: name, background: c.bg, fallback: Initial(name)),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(name, style: theme.textTheme.titleMedium),
                          const SizedBox(height: 2),
                          Text(r.opportunity.title, style: theme.textTheme.bodyMedium?.copyWith(color: c.muted)),
                        ],
                      ),
                    ),
                    UnreadChatButton(requestId: r.id),
                  ],
                ),
                if ((r.message ?? '').isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Text(
                    '“${r.message!}”',
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    textDirection: textDirOf(r.message!),
                    style: theme.textTheme.bodyLarge,
                  ),
                ],
                const SizedBox(height: 20),
                // the request opens underneath, so "Accept" is there when they come back from the CV
                FilledButton(
                  onPressed: () {
                    context.push(Paths.request(r.id));
                    if (cv.isNotEmpty) openCvLink(context, ref, cv);
                  },
                  child: Text(t.t('m.j.btn.openCv')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One person: the job while their CV is new, otherwise what the request waits for.
class ApplicantRow extends ConsumerWidget {
  const ApplicantRow(this.r, {super.key});

  final RequestView r;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final name = _name(r, t.t('req.candidate'));
    final line = switch (r.status) {
      RequestStatus.requested || RequestStatus.underReview => r.opportunity.title,
      RequestStatus.accepted => t.t('m.req.referNow'),
      RequestStatus.referred => t.t('m.req.waitingHr'),
      _ => t.t('status.${r.status.wire}'),
    };
    return PlainRow(
      leading: FileAvatar(fileId: r.candidate?.photoFileId, label: name, fallback: Initial(name)),
      title: name,
      subtitle: Text(line),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          UnreadChatButton(requestId: r.id),
          Icon(Icons.chevron_right_rounded, color: context.colors.lineStrong),
        ],
      ),
      onTap: () => context.push(Paths.request(r.id)),
    );
  }
}
