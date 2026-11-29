import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/api_error.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/catalog.dart';
import '../../core/files.dart';
import '../../core/preferences.dart';
import '../../core/privacy.dart';
import '../../core/theme/app_theme.dart';
import '../common/sheets.dart';
import '../common/widgets.dart';
import '../requests/request_providers.dart';
import 'opportunity_providers.dart';

/// "Request review · 1 point": message, default CV or another PDF, points left.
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
  PickedFile? _otherCv;
  bool _useOther = false;
  bool _sending = false;
  double? _progress;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _message.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final f = await ref.read(filePickingProvider).pickPdf();
    if (f == null) return;
    final problem = checkCv(f);
    setState(() {
      _error = problem == null ? null : ApiError(code: problem);
      _otherCv = problem == null ? f : null;
      _useOther = problem == null;
    });
  }

  Future<void> _send(CandidateProfile profile) async {
    setState(() {
      _sending = true;
      _error = null;
      _progress = null;
    });
    final api = ref.read(apiProvider);
    try {
      int? cvId;
      if (_useOther && _otherCv != null) {
        final file = await uploadCv(
          api,
          _otherCv!,
          onProgress: (sent, total) {
            if (total > 0 && mounted) setState(() => _progress = sent / total);
          },
        );
        cvId = file.id;
      }
      final msg = _message.text.trim();
      final r = await api.createRequest(CreateRequest(offerId: widget.offer.offerId, cvFileId: cvId, message: msg.isEmpty ? null : msg));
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

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final profile = ref.watch(candidateProfileProvider);
    final points = ref.watch(pointsProvider);
    final hasDefault = profile.valueOrNull?.defaultCvFileId != null;
    final noPoints = (points.valueOrNull?.balance ?? 1) <= 0;
    final cvMissing = !hasDefault && _otherCv == null;
    final canSend = !_sending && !noPoints && !cvMissing && profile.hasValue;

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
            Text(t.t('candidate.cv'), style: theme.textTheme.titleSmall),
            RadioGroup<bool>(
              groupValue: _useOther,
              onChanged: (v) {
                if (v == true && _otherCv == null) {
                  _pick();
                } else {
                  setState(() => _useOther = v ?? false);
                }
              },
              child: Column(
                children: [
                  if (hasDefault) RadioListTile<bool>(contentPadding: EdgeInsets.zero, value: false, title: Text(t.t('m.req.cvDefault'))),
                  RadioListTile<bool>(
                    contentPadding: EdgeInsets.zero,
                    value: true,
                    title: Text(hasDefault ? t.t('opp.useOtherCv') : t.t('m.req.cvPick')),
                    subtitle: _otherCv == null ? null : Text('${_otherCv!.name} · ${fileSize(_otherCv!.size)}'),
                    secondary: _otherCv == null
                        ? null
                        : IconButton(tooltip: t.t('m.req.cvPick'), icon: const Icon(Icons.swap_horiz), onPressed: _pick),
                  ),
                ],
              ),
            ),
            if (cvMissing && profile.hasValue) NoticeBanner(t.t('m.req.noCv'), tone: Tone.info),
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
            if (_progress != null && _sending) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(value: _progress, semanticsLabel: t.t('m.cv.uploading')),
            ],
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
