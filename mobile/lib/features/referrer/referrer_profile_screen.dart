import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/files.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../../core/privacy.dart';
import '../../core/theme/app_theme.dart';
import '../common/forms.dart';
import '../common/referring_card.dart';
import '../common/sheets.dart';
import '../common/widgets.dart';
import 'referrer_providers.dart';
import '../common/brand.dart';

class ReferrerProfileScreen extends ConsumerWidget {
  const ReferrerProfileScreen({super.key, this.inTab = false});

  /// The Profile tab of a referrer-only account; otherwise a page opened from the profile.
  final bool inTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final async = ref.watch(referrerProfileProvider);
    final appBar = inTab ? brandAppBar(title: t.t('ref.profileTitle')) : AppBar(title: Text(t.t('ref.profileTitle')));
    return async.when(
      skipLoadingOnRefresh: true,
      loading: () => Scaffold(appBar: appBar, body: const SkeletonList(count: 3, cardHeight: 140)),
      error: (e, _) => Scaffold(
        appBar: appBar,
        body: ErrorView(error: e, onRetry: () => ref.invalidate(referrerProfileProvider)),
      ),
      data: (p) => _ProfileForm(p: p, appBar: appBar, inTab: inTab, key: ValueKey(p.hashCode)),
    );
  }
}

class _ProfileForm extends ConsumerStatefulWidget {
  const _ProfileForm({super.key, required this.p, required this.appBar, required this.inTab});

  final ReferrerProfile p;
  final PreferredSizeWidget appBar;
  final bool inTab;

  @override
  ConsumerState<_ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends ConsumerState<_ProfileForm> {
  late final _name = TextEditingController(text: widget.p.fullName);
  late final _instapay = TextEditingController(text: widget.p.instapayNumber ?? '');
  late final _instapayName = TextEditingController(text: widget.p.instapayName ?? '');
  late final _nickname = TextEditingController(text: widget.p.nickname ?? '');
  late bool _showRoleTitle = widget.p.showRoleTitle;
  List<String> _ideas = const [];
  late DisplayMode _mode = widget.p.displayMode;
  late PayoutMode _payout = widget.p.payoutMode;
  bool _busy = false;
  bool _photoBusy = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
    _nickname.addListener(() => setState(() {}));
    _instapayName.addListener(() => setState(() {}));
    _suggest();
  }

  Future<void> _suggest() async {
    try {
      final ideas = await ref.read(apiProvider).nicknameSuggestions();
      if (mounted) setState(() => _ideas = ideas);
    } catch (_) {}
  }

  /// Picks a picture and saves it as the real photo ([nick] false) or the nickname picture.
  Future<void> _upload({required bool nick}) async {
    final t = ref.read(i18nProvider);
    final file = await ref.read(filePickingProvider).pickPhoto();
    if (file == null) return;
    setState(() => _photoBusy = true);
    try {
      final api = ref.read(apiProvider);
      final f = await uploadPhoto(api, file);
      await api.updateReferrerProfile(nick ? UpdateReferrerProfile(nickPhotoFileId: f.id) : UpdateReferrerProfile(photoFileId: f.id));
      hapticSuccess();
      ref.invalidate(referrerProfileProvider);
      if (mounted) showToast(context, t.t('ref.photoSaved'));
    } catch (e) {
      if (mounted) showToast(context, t.error(e));
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  /// Same rule as the server: the first name, then each other name as one letter and stars ("AHMED R**** J****").
  static final _instapayNamePattern = RegExp(r'^[A-Z]{2,30}( [A-Z]\*{1,20}){1,4}$');

  String get _cleanInstapayName => _instapayName.text.trim().replaceAll(RegExp(r'\s+'), ' ');

  bool get _instapayNameOk => _instapayNamePattern.hasMatch(_cleanInstapayName);

  @override
  void dispose() {
    _name.dispose();
    _instapay.dispose();
    _instapayName.dispose();
    _nickname.dispose();
    super.dispose();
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
            UpdateReferrerProfile(
              fullName: _name.text.trim().isEmpty ? null : _name.text.trim(),
              displayMode: _mode,
              payoutMode: _payout,
              instapayNumber: _instapay.text.trim().isEmpty ? null : _instapay.text.trim(),
              instapayName: _cleanInstapayName.isEmpty ? null : _cleanInstapayName,
              nickname: _nickname.text.trim(),
              showRoleTitle: _showRoleTitle,
            ),
          );
      hapticSuccess();
      ref.invalidate(referrerProfileProvider);
      if (mounted) showToast(context, t.t('common.saved'));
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
    final p = widget.p;
    final preview = ref.watch(payoutPreviewProvider(null)).valueOrNull;
    final me = ref.watch(meProvider);
    final banner = formError(_error, t);

    // exactly what candidates will see with the current choice
    final anonymous = _mode == DisplayMode.anonymous;
    final asSeen = PublicReferrer(
      displayName: anonymous ? (_nickname.text.trim().isEmpty ? t.t('ref.nicknamePlaceholder') : _nickname.text.trim()) : _name.text.trim(),
      anonymous: anonymous,
      companyName: p.companyName,
      roleTitle: _showRoleTitle ? (p.roleTitle ?? t.t('ref.roleUnknown')) : null,
      photoFileId: anonymous ? p.nickPhotoFileId : p.photoFileId,
      linkedinUrl: me?.linkedinUrl,
      verifiedProfile: p.verified,
      stats: p.stats,
    );

    return StickyActionScaffold(
      appBar: widget.appBar,
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(referrerProfileProvider.future),
        child: ListView(
          padding: const EdgeInsetsDirectional.all(16),
          children: [
            if (!p.verified) ...[
              NoticeBanner(t.t('ref.notVerified'), tone: Tone.info),
              const SizedBox(height: 8),
              OutlinedButton(onPressed: () => context.push(Paths.referrerVerification), child: Text(t.t('ref.verifyNow'))),
            ] else
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ToneChip('✓ ${t.t('opp.verified')}', Tone.good),
                  Text([p.roleTitle, p.companyName].whereType<String>().join(' · ')),
                ],
              ),
            if (banner != null) ...[const SizedBox(height: 12), NoticeBanner(banner)],
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              decoration: InputDecoration(labelText: t.t('auth.fullName')),
            ),
            const SizedBox(height: 12),
            _PhotoRow(
              fileId: p.photoFileId,
              title: t.t('ref.realPhoto'),
              hint: t.t('ref.realPhotoHint'),
              busy: _photoBusy,
              onPick: () => _upload(nick: false),
              fallback: Text(_name.text.trim().isEmpty ? '?' : _name.text.trim().characters.first),
            ),
            const SizedBox(height: 24),
            _Section(t.t('ref.displayMode')),
            RadioGroup<DisplayMode>(
              groupValue: _mode,
              onChanged: (m) => setState(() => _mode = m ?? _mode),
              child: Column(
                children: [
                  RadioListTile<DisplayMode>(contentPadding: EdgeInsets.zero, value: DisplayMode.public, title: Text(t.t('ref.public'))),
                  RadioListTile<DisplayMode>(
                    contentPadding: EdgeInsets.zero,
                    value: DisplayMode.anonymous,
                    title: Text(t.t('ref.anonymous')),
                  ),
                ],
              ),
            ),
            Text(t.t('ref.anonNote'), style: theme.textTheme.bodySmall),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _showRoleTitle,
              onChanged: (v) => setState(() => _showRoleTitle = v),
              title: Text(t.t('ref.showRoleTitle', {'role': p.roleTitle ?? t.t('ref.roleUnknown')})),
              subtitle: Text(t.t('ref.showRoleTitleHint')),
            ),
            if (anonymous) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _nickname,
                maxLength: 40,
                decoration: InputDecoration(
                  labelText: t.t('ref.nickname'),
                  hintText: t.t('ref.nicknamePlaceholder'),
                  helperText: t.t('ref.nicknameHint'),
                  helperMaxLines: 2,
                  errorText: fieldError(_error, 'nickname', t),
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(t.t('ref.suggestions'), style: theme.textTheme.bodySmall),
                  for (final s in _ideas) ActionChip(label: Text(s), onPressed: () => _nickname.text = s),
                  TextButton.icon(onPressed: _suggest, icon: const Icon(Icons.refresh, size: 18), label: Text(t.t('ref.moreSuggestions'))),
                ],
              ),
              const SizedBox(height: 8),
              _PhotoRow(
                fileId: p.nickPhotoFileId,
                title: t.t('ref.nickPhoto'),
                hint: t.t('ref.nickPhotoHint'),
                busy: _photoBusy,
                onPick: () => _upload(nick: true),
              ),
            ],
            const SizedBox(height: 12),
            Text(t.t('m.ref.previewTitle'), style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            _SeenAs(asSeen),
            const SizedBox(height: 24),
            _Section(t.t('ref.payout')),
            RadioGroup<PayoutMode>(
              groupValue: _payout,
              onChanged: (m) => setState(() => _payout = m ?? _payout),
              child: Column(
                children: [
                  RadioListTile<PayoutMode>(
                    contentPadding: EdgeInsets.zero,
                    value: PayoutMode.direct,
                    title: Text(t.t('ref.payoutDirect', {'pct': t.number(preview?.directCommissionPct)})),
                  ),
                  RadioListTile<PayoutMode>(
                    contentPadding: EdgeInsets.zero,
                    value: PayoutMode.platform,
                    title: Text(t.t('ref.payoutPlatform', {'pct': t.number(preview?.platformCommissionPct)})),
                  ),
                ],
              ),
            ),
            if (preview != null)
              NoticeBanner(
                t.t('ref.netPreview', {
                  'price': t.number(preview.price),
                  'net': t.number(_payout == PayoutMode.direct ? preview.directNet : preview.platformNet),
                }),
                tone: Tone.info,
                icon: Icons.payments_outlined,
              ),
            if (_payout == PayoutMode.direct) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _instapay,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  labelText: t.t('ref.instapay'),
                  helperText: t.t('m.ref.instapayNote'),
                  helperMaxLines: 3,
                  errorText: fieldError(_error, 'instapayNumber', t),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _instapayName,
                textDirection: TextDirection.ltr,
                textCapitalization: TextCapitalization.characters,
                autocorrect: false,
                maxLength: 64,
                onChanged: (v) {
                  final up = v.toUpperCase();
                  if (up != v) _instapayName.value = _instapayName.value.copyWith(text: up);
                },
                style: const TextStyle(fontFamily: 'monospace'),
                decoration: InputDecoration(
                  labelText: t.t('ref.instapayName'),
                  hintText: 'AHMED R**** J****',
                  helperText: t.t('ref.instapayNameHint'),
                  helperMaxLines: 4,
                  counterText: '',
                  errorText:
                      fieldError(_error, 'instapayName', t) ??
                      (_cleanInstapayName.isNotEmpty && !_instapayNameOk ? t.t('err.INVALID_INSTAPAY_NAME') : null),
                  errorMaxLines: 3,
                ),
              ),
            ],
            const SizedBox(height: 24),
            _Section(t.t('ref.stats')),
            Text(t.t('opp.track', {'referred': t.number(p.stats.referralsSent), 'interviews': t.number(p.stats.reachedInterview)})),
            Text(
              p.stats.averageRating == null
                  ? t.t('opp.noRating')
                  : '★ ${t.number(double.parse(p.stats.averageRating!.toStringAsFixed(1)))} (${t.number(p.stats.ratingCount)})',
            ),
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.account_balance_wallet_outlined),
              title: Text(t.t('comm.title')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push(Paths.referrerCommissions),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.verified_user_outlined),
              title: Text(t.t('nav.verification')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push(Paths.referrerVerification),
            ),
            const SizedBox(height: 8),
            if (widget.inTab) const ReferringCard(),
          ],
        ),
      ),
      bottom: BusyButton(
        label: t.t('common.save'),
        busy: _busy,
        onPressed: _name.text.trim().isEmpty || (_payout == PayoutMode.direct && !_instapayNameOk) ? null : _save,
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Semantics(header: true, child: Text(title, style: Theme.of(context).textTheme.titleMedium));
}

/// Compact version of the card candidates see, built with the same privacy helpers.
class _SeenAs extends ConsumerWidget {
  const _SeenAs(this.r);

  final PublicReferrer r;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final I18n t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final label = referrerLabel(r, t);
    final linkedin = referrerLinkedin(r);
    return Card(
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: .4),
      child: Padding(
        padding: const EdgeInsetsDirectional.all(12),
        child: Row(
          children: [
            FileAvatar(
              fileId: referrerPhotoId(r),
              fallback: r.anonymous
                  ? const Icon(Icons.person_outline)
                  : Text(label.isEmpty ? '?' : label.characters.first, style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text([r.roleTitle, r.companyName].whereType<String>().join(' · '), style: theme.textTheme.bodySmall),
                  if (linkedin != null)
                    Text(t.t('req.linkedin'), style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary)),
                ],
              ),
            ),
            if (r.verifiedProfile) ToneChip('✓', Tone.good),
          ],
        ),
      ),
    );
  }
}

/// A picture with a button to choose a new one.
class _PhotoRow extends ConsumerWidget {
  const _PhotoRow({required this.fileId, required this.title, required this.hint, required this.busy, required this.onPick, this.fallback});

  final int? fileId;
  final String title, hint;
  final bool busy;
  final VoidCallback onPick;
  final Widget? fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    return Row(
      children: [
        FileAvatar(fileId: fileId, size: 56, fallback: fallback, label: title),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleSmall),
              Text(hint, style: theme.textTheme.bodySmall),
            ],
          ),
        ),
        TextButton(onPressed: busy ? null : onPick, child: Text(t.t('m.ref.choosePhoto'))),
      ],
    );
  }
}
