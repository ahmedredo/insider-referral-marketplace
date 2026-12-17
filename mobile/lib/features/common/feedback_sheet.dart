import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/files.dart';
import '../../core/preferences.dart';
import 'widgets.dart';

/// What the person is writing about; the first two have their own row in Settings.
enum FeedbackKind {
  problem('PROBLEM'),
  suggestion('SUGGESTION'),
  other('OTHER');

  const FeedbackKind(this.wire);
  final String wire;
}

/// "Report a problem" / "Suggest an improvement" from Settings: a message and an optional screenshot. The admins
/// read it and may reply; the reply arrives as an alert. Returns true once sent.
Future<bool> showFeedbackSheet(BuildContext context, FeedbackKind kind) async {
  final sent = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (_) => _FeedbackSheet(kind: kind),
  );
  return sent ?? false;
}

String get _platform => kIsWeb ? 'web' : (defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android');

class _FeedbackSheet extends ConsumerStatefulWidget {
  const _FeedbackSheet({required this.kind});

  final FeedbackKind kind;

  @override
  ConsumerState<_FeedbackSheet> createState() => _FeedbackSheetState();
}

class _FeedbackSheetState extends ConsumerState<_FeedbackSheet> {
  late FeedbackKind _kind = widget.kind;
  final _text = TextEditingController();
  PickedFile? _shot;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final f = await ref.read(filePickingProvider).pickPhoto();
    if (f == null) return;
    setState(() {
      _error = f.size > proofMaxBytes ? ref.read(i18nProvider).t('err.FILE_TOO_LARGE') : null;
      if (f.size <= proofMaxBytes) _shot = f;
    });
  }

  Future<void> _send() async {
    final t = ref.read(i18nProvider);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = ref.read(apiProvider);
      final shot = _shot == null ? null : (await uploadProof(api, _shot!, purpose: FilePurpose.reportAttachment)).id;
      await api.sendFeedback(_kind.wire, _text.text.trim(), screenshotFileId: shot, platform: _platform);
      hapticSuccess();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = t.error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final hint = switch (_kind) {
      FeedbackKind.problem => 'm.feedback.hintProblem',
      FeedbackKind.suggestion => 'm.feedback.hintSuggestion',
      FeedbackKind.other => 'm.feedback.hintOther',
    };
    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t.t('m.feedback.title'), style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(t.t('m.feedback.text'), style: theme.textTheme.bodySmall),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final k in FeedbackKind.values)
                  ChoiceChip(
                    label: Text(t.t('m.feedback.kind.${k.name}')),
                    selected: k == _kind,
                    onSelected: (_) => setState(() => _kind = k),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _text,
              minLines: 4,
              maxLines: 8,
              maxLength: 4000,
              decoration: InputDecoration(hintText: t.t(hint), alignLabelWithHint: true),
            ),
            if (_shot != null)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.image_outlined),
                title: Text(_shot!.name),
                subtitle: Text(fileSize(_shot!.size)),
                trailing: IconButton(
                  tooltip: t.t('common.remove'),
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _shot = null),
                ),
              )
            else
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: _busy ? null : _pick,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: Text('${t.t('m.feedback.screenshot')} (${t.t('common.optional')})'),
                ),
              ),
            if (_error != null) ...[const SizedBox(height: 8), NoticeBanner(_error!)],
            const SizedBox(height: 16),
            BusyButton(label: t.t('m.feedback.send'), busy: _busy, onPressed: _text.text.trim().isEmpty ? null : _send),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: Text(t.t('common.cancel'))),
          ],
        ),
      ),
    );
  }
}
