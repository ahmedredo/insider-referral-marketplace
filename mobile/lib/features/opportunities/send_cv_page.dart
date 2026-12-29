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
import '../common/simple.dart';
import '../common/widgets.dart';
import '../requests/request_providers.dart';
import 'opportunity_providers.dart';

/// "Send your CV to {name}": the CV, an optional note, Send. Then the new request opens.
class SendCvPage extends ConsumerStatefulWidget {
  const SendCvPage({super.key, required this.offer});

  final OfferCard offer;

  static Future<void> open(BuildContext context, {required OfferCard offer}) async {
    final created = await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<RequestView>(builder: (_) => SendCvPage(offer: offer)),
    );
    if (created != null && context.mounted) context.push(Paths.request(created.id));
  }

  @override
  ConsumerState<SendCvPage> createState() => _SendCvPageState();
}

class _SendCvPageState extends ConsumerState<SendCvPage> {
  final _message = TextEditingController();

  /// Asked only while the account has no LinkedIn link: a request always carries one.
  final _linkedin = TextEditingController();

  /// The CV link to send; when the job seeker has exactly one it is used without asking.
  int? _cvId;

  /// "Change" was tapped: the list of CVs is open.
  bool _choosing = false;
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
    final name = referrerLabel(widget.offer.referrer, t);
    final cv = cvs.where((x) => x.id == cvId).firstOrNull;

    return StickyActionScaffold(
      appBar: AppBar(),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 12, pagePadding, 24),
            children: [
              Semantics(header: true, child: Text(widget.offer.referrer.anonymous ? t.t('m.send.titleAnon') : t.t('m.send.title', {'name': name}), style: theme.textTheme.headlineSmall)),
              const SizedBox(height: 28),
              // why it can't be sent now comes first
              if (points.valueOrNull case final p? when p.locked) ...[
                NoticeBanner(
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
                ),
                const SizedBox(height: 20),
              ] else if (points.hasValue && noPoints) ...[
                NoticeBanner(t.t('err.NOT_ENOUGH_POINTS')),
                const SizedBox(height: 20),
              ],
              if (!profile.hasValue)
                const Skeleton(height: 76, radius: 20)
              else if (cv != null && !_choosing)
                Container(
                  padding: const EdgeInsetsDirectional.fromSTEB(20, 12, 8, 12),
                  decoration: BoxDecoration(color: c.surface2, borderRadius: AppRadius.md),
                  child: Row(
                    children: [
                      Icon(Icons.description_rounded, color: c.brand, size: 28),
                      const SizedBox(width: 16),
                      Expanded(child: Text(cv.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium)),
                      TextButton(onPressed: () => setState(() => _choosing = true), child: Text(t.t('m.send.change'))),
                    ],
                  ),
                )
              else
                CvPicker(
                  cvs: cvs,
                  selected: cvId,
                  onChanged: (id) => setState(() {
                    _cvId = id;
                    _choosing = false;
                  }),
                ),
              const SizedBox(height: 28),
              Text.rich(
                TextSpan(
                  text: t.t('m.send.note'),
                  style: theme.textTheme.labelLarge,
                  children: [TextSpan(text: ' (${t.t('common.optional')})', style: theme.textTheme.bodyLarge?.copyWith(color: c.muted))],
                ),
              ),
              const SizedBox(height: 10),
              Semantics(
                label: t.t('m.send.note'),
                child: TextField(
                  controller: _message,
                  minLines: 5,
                  maxLines: 8,
                  maxLength: 2000,
                  textCapitalization: TextCapitalization.sentences,
                  textDirection: _message.text.isEmpty ? null : textDirOf(_message.text),
                  // the counter shows only when the limit is near
                  buildCounter: (_, {required currentLength, required isFocused, required maxLength}) =>
                      currentLength < 1700 ? null : Text('$currentLength / $maxLength', style: theme.textTheme.bodySmall),
                  decoration: InputDecoration(hintText: t.t('m.send.noteHint')),
                ),
              ),
              if (needLinkedin) ...[
                const SizedBox(height: 20),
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
              if (_error != null) ...[const SizedBox(height: 20), NoticeBanner(t.error(_error!))],
            ],
          ),
        ),
      ),
      bottom: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (points.valueOrNull case final p? when !noPoints) ActionNote(t.t('m.req.pointsLine', {'n': t.number(p.balance)})),
          BusyButton(label: t.t('m.req.send'), busy: _sending, onPressed: canSend ? () => _send(profile.requireValue) : null),
        ],
      ),
    );
  }
}
