import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/files.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../../core/privacy.dart';
import '../../core/theme/app_theme.dart';
import '../common/forms.dart';
import '../common/sheets.dart';
import '../common/widgets.dart';
import 'referrer_providers.dart';

/// Settings › How job seekers see you. A live preview on top changes as you choose, so the choices explain
/// themselves: public (your name and photo) or anonymous (a nickname), and whether your job title shows.
class PrivacyScreen extends ConsumerWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final async = ref.watch(referrerProfileProvider);
    final appBar = AppBar(title: Text(t.t('ref.displayMode')));
    return async.when(
      skipLoadingOnRefresh: true,
      loading: () => Scaffold(appBar: appBar, body: const SkeletonList(count: 2, cardHeight: 120)),
      error: (e, _) => Scaffold(appBar: appBar, body: ErrorView(error: e, onRetry: () => ref.invalidate(referrerProfileProvider))),
      data: (p) => _PrivacyForm(p: p, appBar: appBar, key: ValueKey(p.hashCode)),
    );
  }
}

class _PrivacyForm extends ConsumerStatefulWidget {
  const _PrivacyForm({super.key, required this.p, required this.appBar});

  final ReferrerProfile p;
  final PreferredSizeWidget appBar;

  @override
  ConsumerState<_PrivacyForm> createState() => _PrivacyFormState();
}

class _PrivacyFormState extends ConsumerState<_PrivacyForm> {
  late final _nickname = TextEditingController(text: widget.p.nickname ?? '');
  late DisplayMode _mode = widget.p.displayMode;
  late bool _showRoleTitle = widget.p.showRoleTitle;
  List<String> _ideas = const [];
  bool _busy = false;
  bool _photoBusy = false;
  Object? _error;

  bool get _dirty =>
      _mode != widget.p.displayMode || _showRoleTitle != widget.p.showRoleTitle || _nickname.text.trim() != (widget.p.nickname ?? '');

  @override
  void initState() {
    super.initState();
    _nickname.addListener(() => setState(() {}));
    _suggest();
  }

  @override
  void dispose() {
    _nickname.dispose();
    super.dispose();
  }

  Future<void> _suggest() async {
    try {
      final ideas = await ref.read(apiProvider).nicknameSuggestions();
      if (mounted) setState(() => _ideas = ideas);
    } catch (_) {}
  }

  Future<void> _pickNickPhoto() async {
    final t = ref.read(i18nProvider);
    final file = await ref.read(filePickingProvider).pickPhoto();
    if (file == null) return;
    setState(() => _photoBusy = true);
    try {
      final api = ref.read(apiProvider);
      final f = await uploadPhoto(api, file);
      await api.updateReferrerProfile(UpdateReferrerProfile(nickPhotoFileId: f.id));
      hapticSuccess();
      ref.invalidate(referrerProfileProvider);
      if (mounted) showToast(context, t.t('ref.photoSaved'));
    } catch (e) {
      if (mounted) showToast(context, t.error(e), error: true);
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  Future<void> _save() async {
    final t = ref.read(i18nProvider);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(apiProvider)
          .updateReferrerProfile(
            UpdateReferrerProfile(displayMode: _mode, nickname: _nickname.text.trim(), showRoleTitle: _showRoleTitle),
          );
      hapticSuccess();
      ref.invalidate(referrerProfileProvider);
      if (!mounted) return;
      showToast(context, t.t('common.saved'));
      // saved: back to where I came from (a page opened from the Profile tab); the tab's own page stays
      if (context.canPop()) context.pop();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final p = widget.p;
    final anonymous = _mode == DisplayMode.anonymous;
    final banner = formError(_error, t);

    final asSeen = PublicReferrer(
      displayName: anonymous ? (_nickname.text.trim().isEmpty ? t.t('ref.nicknamePlaceholder') : _nickname.text.trim()) : p.fullName,
      anonymous: anonymous,
      companyName: p.companyName,
      roleTitle: _showRoleTitle ? (p.roleTitle ?? t.t('ref.roleUnknown')) : null,
      photoFileId: anonymous ? p.nickPhotoFileId : p.photoFileId,
      verifiedProfile: p.verified,
      stats: p.stats,
    );

    return StickyActionScaffold(
      appBar: widget.appBar,
      body: ListView(
        padding: const EdgeInsetsDirectional.all(16),
        children: [
          Text(t.t('m.privacy.seenAs'), style: theme.textTheme.labelLarge?.copyWith(color: c.muted)),
          const SizedBox(height: 8),
          SeenAsCard(asSeen),
          if (banner != null) ...[const SizedBox(height: 12), NoticeBanner(banner)],
          const SizedBox(height: 24),
          SegmentedButton<DisplayMode>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: DisplayMode.public, icon: const Icon(Icons.visibility_outlined), label: Text(t.t('m.privacy.public'))),
              ButtonSegment(value: DisplayMode.anonymous, icon: const Icon(Icons.visibility_off_outlined), label: Text(t.t('m.privacy.anonymous'))),
            ],
            selected: {_mode},
            onSelectionChanged: (s) => setState(() => _mode = s.first),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  t.t(anonymous ? 'm.privacy.anonymousText' : 'm.privacy.publicText'),
                  style: theme.textTheme.bodySmall?.copyWith(color: c.muted),
                ),
              ),
              InfoTip(t.t('ref.anonNote'), title: t.t('ref.displayMode')),
            ],
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _showRoleTitle,
            onChanged: (v) => setState(() => _showRoleTitle = v),
            title: Text(t.t('m.privacy.showTitle')),
            subtitle: Text(p.roleTitle ?? t.t('ref.roleUnknown')),
          ),
          // anonymous with the job title showing: company + title can be enough to guess who it is
          if (anonymous && _showRoleTitle)
            Container(
              margin: const EdgeInsetsDirectional.only(top: 4),
              padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 4, 10),
              decoration: BoxDecoration(color: c.brandSoft, borderRadius: AppRadius.md),
              child: Row(
                children: [
                  Icon(Icons.lightbulb_outline_rounded, size: 20, color: c.brand),
                  const SizedBox(width: 10),
                  Expanded(child: Text(t.t('m.privacy.hideTitleTip'), style: theme.textTheme.bodySmall)),
                  TextButton(onPressed: () => setState(() => _showRoleTitle = false), child: Text(t.t('m.privacy.hideTitle'))),
                ],
              ),
            ),
          // going public: conversations that started anonymously stay anonymous
          if (!anonymous && p.displayMode == DisplayMode.anonymous) ...[
            const SizedBox(height: 8),
            NoticeBanner(t.t('m.privacy.keepsOld'), tone: Tone.info, icon: Icons.shield_outlined),
          ],
          // the nickname part only matters when anonymous: it slides in and out
          AnimatedSize(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
            alignment: AlignmentDirectional.topStart,
            child: !anonymous
                ? const SizedBox(width: double.infinity)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 12),
                      TextField(
                        controller: _nickname,
                        maxLength: 40,
                        decoration: InputDecoration(
                          labelText: t.t('ref.nickname'),
                          hintText: t.t('ref.nicknamePlaceholder'),
                          helperText: t.t('ref.nicknameHint'),
                          errorText: fieldError(_error, 'nickname', t),
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (final s in _ideas) ActionChip(label: Text(s), onPressed: () => _nickname.text = s),
                          IconButton(
                            tooltip: t.t('ref.moreSuggestions'),
                            onPressed: _suggest,
                            icon: const Icon(Icons.casino_outlined, size: 20),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      PhotoPickerRow(
                        fileId: p.nickPhotoFileId,
                        title: t.t('ref.nickPhoto'),
                        hint: t.t('ref.nickPhotoHint'),
                        busy: _photoBusy,
                        onPick: _pickNickPhoto,
                      ),
                    ],
                  ),
          ),
        ],
      ),
      bottom: BusyButton(
        label: t.t('common.save'),
        busy: _busy,
        onPressed: !_dirty || (anonymous && _nickname.text.trim().isEmpty) ? null : _save,
      ),
    );
  }
}

/// The card job seekers see, built with the same privacy helpers; it updates live as the choices change.
class SeenAsCard extends ConsumerWidget {
  const SeenAsCard(this.r, {super.key});

  final PublicReferrer r;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final I18n t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final label = referrerLabel(r, t);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      padding: const EdgeInsetsDirectional.all(16),
      decoration: BoxDecoration(
        borderRadius: AppRadius.lg,
        border: Border.all(color: c.brand.withValues(alpha: .35)),
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [c.brandSoft, c.surface],
        ),
      ),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: Row(
          key: ValueKey('${r.anonymous}|$label|${r.roleTitle}'),
          children: [
            FileAvatar(
              fileId: referrerPhotoId(r),
              size: 52,
              fallback: r.anonymous
                  ? const Icon(Icons.person_outline)
                  : Text(label.isEmpty ? '?' : label.characters.first, style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(child: Text(label, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
                      if (r.verifiedProfile) ...[const SizedBox(width: 6), Icon(Icons.verified_rounded, size: 18, color: c.good)],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text([r.roleTitle, r.companyName].whereType<String>().join(' · '), style: theme.textTheme.bodySmall),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
