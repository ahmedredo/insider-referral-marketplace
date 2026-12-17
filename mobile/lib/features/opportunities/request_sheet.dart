import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/catalog.dart';
import '../../core/preferences.dart';
import '../../core/privacy.dart';
import '../../core/theme/app_theme.dart';
import '../candidate/cv_links.dart';
import '../common/forms.dart';
import '../common/sheets.dart';
import '../common/widgets.dart';
import '../requests/request_providers.dart';
import 'opportunity_providers.dart';

/// "Ask for a referral": who you ask, which CV link to send, an optional note, points left.
Future<void> showRequestSheet(BuildContext context, {required OfferCard offer}) async {
  final created = await showModalBottomSheet<RequestView>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _RequestSheet(offer: offer),
  );
  if (created != null && context.mounted) context.push(Paths.request(created.id));
}

class _RequestSheet extends ConsumerStatefulWidget {
  const _RequestSheet({required this.offer});

  final OfferCard offer;

  @override
  ConsumerState<_RequestSheet> createState() => _RequestSheetState();
}

class _RequestSheetState extends ConsumerState<_RequestSheet> {
  final _message = TextEditingController();

  /// Asked only while the account has no LinkedIn link: a request always carries one.
  final _linkedin = TextEditingController();

  /// The CV link to send; when the job seeker has exactly one it is used without asking.
  int? _cvId;
  bool _sending = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _message.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _message.dispose();
    _linkedin.dispose();
    super.dispose();
  }

  Future<void> _send(CandidateProfile profile) async {
    setState(() {
      _sending = true;
      _error = null;
    });
    final api = ref.read(apiProvider);
    try {
      final me = ref.read(meProvider);
      if (me != null && me.linkedinUrl == null) {
        // saved on the account first, like the website, so the next request doesn't ask again
        final li = await api.setLinkedin(_linkedin.text.trim());
        await ref.read(sessionProvider.notifier).updateMe(me.copyWith(linkedinStatus: li.status, linkedinUrl: () => li.linkedinUrl));
      }
      final msg = _message.text.trim();
      final cvId = _chosenCv(profile.cvs);
      final r = await api.createRequest(CreateRequest(offerId: widget.offer.offerId, cvId: cvId, message: msg.isEmpty ? null : msg));
      hapticSuccess();
      ref
        ..invalidate(pointsProvider)
        ..invalidate(myRequestsProvider);
      if (!mounted) return;
      showToast(context, ref.read(i18nProvider).t('opp.requestSent'));
      Navigator.pop(context, r);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// The picked CV if it still exists; the only one when there is exactly one.
  int? _chosenCv(List<Cv> cvs) {
    if (cvs.any((c) => c.id == _cvId)) return _cvId;
    return cvs.length == 1 ? cvs.single.id : null;
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final profile = ref.watch(candidateProfileProvider);
    final points = ref.watch(pointsProvider);
    final cvs = profile.valueOrNull?.cvs ?? const <Cv>[];
    final cvId = _chosenCv(cvs);
    final locked = points.valueOrNull?.locked ?? false;
    final noPoints = locked || (points.valueOrNull?.balance ?? 1) <= 0;
    final needLinkedin = ref.watch(meProvider)?.linkedinUrl == null;
    final canSend = !_sending && !noPoints && cvId != null && profile.hasValue && (!needLinkedin || _linkedin.text.trim().isNotEmpty);

    final c = context.colors;
    final referrer = widget.offer.referrer;
    final name = referrerLabel(referrer, t);
    final where = [referrer.roleTitle, referrer.companyName].whereType<String>().where((x) => x.isNotEmpty).join(' · ');

    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t.t('m.req.sheetTitle'), style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
            // who you're asking, and what it costs if you get an interview
            Container(
              padding: const EdgeInsetsDirectional.all(12),
              decoration: BoxDecoration(color: c.surface2, borderRadius: AppRadius.md),
              child: Row(
                children: [
                  FileAvatar(
                    fileId: referrer.photoFileId,
                    size: 40,
                    label: name,
                    fallback: Text(name.isEmpty ? '?' : name.characters.first, style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: theme.textTheme.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                        if (where.isNotEmpty)
                          Text(where, style: theme.textTheme.bodySmall?.copyWith(color: c.muted), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(t.price(widget.offer.price), style: theme.textTheme.titleSmall?.copyWith(color: c.brand, fontWeight: FontWeight.w700)),
                        Text(t.t(widget.offer.price == 0 ? 'req.freeReferral' : 'm.req.payLater'), textAlign: TextAlign.end, maxLines: 2, style: theme.textTheme.labelSmall?.copyWith(color: c.muted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            if (profile.hasValue)
              CvPicker(cvs: cvs, selected: cvId, onChanged: (id) => setState(() => _cvId = id))
            else
              const Skeleton(height: 56),
            const SizedBox(height: 8),
            TextField(
              controller: _message,
              minLines: 2,
              maxLines: 5,
              maxLength: 2000,
              textCapitalization: TextCapitalization.sentences,
              textDirection: _message.text.isEmpty ? null : textDirOf(_message.text),
              decoration: InputDecoration(
                labelText: '${t.t('m.req.whyFit')} (${t.t('common.optional')})',
                hintText: t.t('m.req.whyFitHint'),
                alignLabelWithHint: true,
              ),
            ),
            if (needLinkedin) ...[
              const SizedBox(height: 4),
              TextField(
                controller: _linkedin,
                keyboardType: TextInputType.url,
                textDirection: TextDirection.ltr,
                autocorrect: false,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: t.t('auth.linkedin'),
                  hintText: 'https://www.linkedin.com/in/your-name',
                  errorText: fieldError(_error, 'linkedinUrl', t),
                ),
              ),
            ],
            const SizedBox(height: 8),
            points.when(
              loading: () => const Skeleton(height: 20),
              error: (_, _) => const SizedBox.shrink(),
              data: (p) => p.locked
                  ? NoticeBanner(
                      t.t(p.lockedByQuestion ? 'm.points.lockedQuestionReq' : 'm.points.lockedReq'),
                      tone: Tone.warn,
                      icon: Icons.lock_outline_rounded,
                      actionLabel: p.lockedRequestId == null ? null : t.t('m.points.payNow'),
                      onAction: p.lockedRequestId == null
                          ? null
                          : () {
                              final router = GoRouter.of(context);
                              Navigator.pop(context);
                              router.push(Paths.request(p.lockedRequestId!));
                            },
                    )
                  : noPoints
                  ? NoticeBanner(t.t('err.NOT_ENOUGH_POINTS'))
                  : Row(
                      children: [
                        Icon(Icons.bolt_rounded, size: 18, color: c.brand),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            t.t('m.req.pointsLine', {'n': t.number(p.balance)}),
                            style: theme.textTheme.bodySmall?.copyWith(color: c.muted),
                          ),
                        ),
                      ],
                    ),
            ),
            if (_error != null) ...[const SizedBox(height: 12), NoticeBanner(t.error(_error!))],
            const SizedBox(height: 16),
            BusyButton(label: t.t('m.req.send'), busy: _sending, onPressed: canSend ? () => _send(profile.requireValue) : null),
            const SizedBox(height: 4),
            TextButton(onPressed: _sending ? null : () => Navigator.pop(context), child: Text(t.t('common.cancel'))),
          ],
        ),
      ),
    );
  }
}
