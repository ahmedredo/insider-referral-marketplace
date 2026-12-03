import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/catalog.dart';
import '../../core/preferences.dart';
import '../../core/privacy.dart';
import '../candidate/cv_links.dart';
import '../common/forms.dart';
import '../common/sheets.dart';
import '../common/widgets.dart';
import '../requests/request_providers.dart';
import 'opportunity_providers.dart';

/// "Request review · 1 point": message, which CV link to send, points left.
Future<void> showRequestSheet(BuildContext context, {required OfferCard offer}) async {
  final created = await showModalBottomSheet<RequestView>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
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
    final noPoints = (points.valueOrNull?.balance ?? 1) <= 0;
    final needLinkedin = ref.watch(meProvider)?.linkedinUrl == null;
    final canSend = !_sending && !noPoints && cvId != null && profile.hasValue && (!needLinkedin || _linkedin.text.trim().isNotEmpty);

    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t.t('opp.requestTitle'), style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text('${referrerLabel(widget.offer.referrer, t)} · ${t.money(widget.offer.price)}', style: theme.textTheme.bodyMedium),
            const SizedBox(height: 16),
            TextField(
              controller: _message,
              minLines: 3,
              maxLines: 6,
              maxLength: 2000,
              textDirection: _message.text.isEmpty ? null : textDirOf(_message.text),
              decoration: InputDecoration(labelText: '${t.t('opp.message')} (${t.t('common.optional')})', alignLabelWithHint: true),
            ),
            const SizedBox(height: 8),
            if (profile.hasValue)
              CvPicker(cvs: cvs, selected: cvId, onChanged: (id) => setState(() => _cvId = id))
            else
              const Skeleton(height: 56),
            if (needLinkedin) ...[
              const SizedBox(height: 12),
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
            const SizedBox(height: 12),
            points.when(
              loading: () => const Skeleton(height: 20),
              error: (_, _) => const SizedBox.shrink(),
              data: (p) => noPoints
                  ? NoticeBanner(t.t('err.NOT_ENOUGH_POINTS'))
                  : Text(
                      '${t.t('candidate.pointsText', {'balance': t.number(p.balance), 'daily': t.number(p.dailyAllowance)})}\n${t.t('m.req.cost')}',
                      style: theme.textTheme.bodySmall,
                    ),
            ),
            if (_error != null) ...[const SizedBox(height: 12), NoticeBanner(t.error(_error!))],
            const SizedBox(height: 16),
            BusyButton(label: t.t('opp.request'), busy: _sending, onPressed: canSend ? () => _send(profile.requireValue) : null),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: _sending ? null : () => Navigator.pop(context), child: Text(t.t('common.cancel'))),
          ],
        ),
      ),
    );
  }
}
