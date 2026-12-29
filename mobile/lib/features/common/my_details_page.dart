import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/files.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../opportunities/opportunity_providers.dart' show candidateProfileProvider;
import '../referrer/referrer_providers.dart';
import 'brand.dart';
import 'sheets.dart';
import 'simple.dart';
import 'widgets.dart';

/// "Your name and photo": one photo for both sides, and the name. Opened from the top of the Profile tab.
class MyDetailsPage extends ConsumerStatefulWidget {
  const MyDetailsPage({super.key, required this.referring, required this.name});

  final bool referring;
  final String name;

  @override
  ConsumerState<MyDetailsPage> createState() => _MyDetailsPageState();
}

class _MyDetailsPageState extends ConsumerState<MyDetailsPage> {
  late final _name = TextEditingController(text: widget.name);
  bool _busy = false, _photoBusy = false;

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

  void _reloadProfiles() => ref
    ..invalidate(candidateProfileProvider)
    ..invalidate(referrerProfileProvider);

  Future<void> _uploadPhoto() async {
    final t = ref.read(i18nProvider);
    final file = await ref.read(filePickingProvider).pickPhoto();
    if (file == null) return;
    setState(() => _photoBusy = true);
    try {
      final api = ref.read(apiProvider);
      final f = await uploadPhoto(api, file);
      widget.referring
          ? await api.updateReferrerProfile(UpdateReferrerProfile(photoFileId: f.id))
          : await api.updateCandidateProfile(photoFileId: f.id);
      hapticSuccess();
      // one photo for both sides
      _reloadProfiles();
      if (mounted) showToast(context, t.t('ref.photoSaved'));
    } catch (e) {
      if (mounted) showToast(context, t.error(e), error: true);
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  Future<void> _save() async {
    final t = ref.read(i18nProvider);
    setState(() => _busy = true);
    try {
      final api = ref.read(apiProvider);
      final name = _name.text.trim();
      widget.referring
          ? await api.updateReferrerProfile(UpdateReferrerProfile(fullName: name))
          : await api.updateCandidateProfile(fullName: name);
      _reloadProfiles();
      hapticSuccess();
      if (!mounted) return;
      showToast(context, t.t('common.saved'));
      Navigator.pop(context);
    } catch (e) {
      if (mounted) showToast(context, t.error(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final me = ref.watch(meProvider);
    final fileId = widget.referring
        ? ref.watch(referrerProfileProvider).valueOrNull?.photoFileId
        : ref.watch(candidateProfileProvider).valueOrNull?.photoFileId;
    final name = _name.text.trim();
    return StickyActionScaffold(
      appBar: AppBar(),
      body: ListView(
        padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 12, pagePadding, 24),
        children: [
          PageHead(t.t('m.profile.edit'), padding: EdgeInsets.zero),
          const SizedBox(height: 28),
          Row(
            children: [
              FileAvatar(fileId: fileId, size: 84, label: t.t('cand.photo'), fallback: Initial(widget.name, size: 30)),
              const SizedBox(width: 20),
              Expanded(
                child: TextButton(
                  style: startAligned,
                  onPressed: _photoBusy ? null : _uploadPhoto,
                  child: _photoBusy
                      ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(t.t('m.ref.choosePhoto')),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(t.t('m.cand.photoHint'), style: theme.textTheme.bodySmall),
          const SizedBox(height: 28),
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: t.t('auth.fullName'),
              helperText: t.t(widget.referring ? 'ref.realNameHint' : 'cand.realNameHint'),
              helperMaxLines: 3,
            ),
          ),
          if (me != null) ...[
            const SizedBox(height: 16),
            NavRow(inset: 0, title: t.t('m.settings.emailLinkedin'), onTap: () => context.push(Paths.account)),
          ],
        ],
      ),
      bottom: BusyButton(label: t.t('common.save'), busy: _busy, onPressed: name.isEmpty || name == widget.name ? null : _save),
    );
  }
}
