import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/files.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../common/forms.dart';
import '../common/mode_switch.dart';
import '../common/settings_screen.dart' show AccountActionsCard;
import '../common/sheets.dart';
import '../common/widgets.dart';
import 'referrer_providers.dart';
import '../opportunities/opportunity_providers.dart' show candidateProfileProvider;
import '../common/brand.dart';

class ReferrerProfileScreen extends ConsumerWidget {
  const ReferrerProfileScreen({super.key, this.inTab = false});

  /// The Profile tab of a referrer-only account; otherwise a page opened from the profile.
  final bool inTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final async = ref.watch(referrerProfileProvider);
    final appBar = inTab ? brandAppBar(title: t.t('ref.profileTitle'), settings: true) : AppBar(title: Text(t.t('ref.profileTitle')));
    return async.when(
      skipLoadingOnRefresh: true,
      loading: () => Scaffold(appBar: appBar, body: const SkeletonList(count: 3, cardHeight: 140)),
      // in the tab, switching sides and logging out still work when the profile can't load
      error: (e, _) => Scaffold(
        appBar: appBar,
        body: inTab
            ? profileTabFallback(t, e, () => ref.invalidate(referrerProfileProvider))
            : ErrorView(error: e, onRetry: () => ref.invalidate(referrerProfileProvider)),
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
  late PayoutMode _payout = widget.p.payoutMode;
  bool _busy = false;
  bool _photoBusy = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
    _instapayName.addListener(() => setState(() {}));
  }

  /// Picks a picture and saves it as the real photo.
  Future<void> _upload() async {
    final t = ref.read(i18nProvider);
    final file = await ref.read(filePickingProvider).pickPhoto();
    if (file == null) return;
    setState(() => _photoBusy = true);
    try {
      final api = ref.read(apiProvider);
      final f = await uploadPhoto(api, file);
      await api.updateReferrerProfile(UpdateReferrerProfile(photoFileId: f.id));
      hapticSuccess();
      // one photo for both sides: the job-seeker profile shows it too
      ref
        ..invalidate(referrerProfileProvider)
        ..invalidate(candidateProfileProvider);
      if (mounted) showToast(context, t.t('ref.photoSaved'));
    } catch (e) {
      if (mounted) showToast(context, t.error(e), error: true);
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
              // payout details go along only when they changed, so a name-only save never trips the payout check
              payoutMode: _payout == widget.p.payoutMode ? null : _payout,
              // a cleared number is sent as '' so the server can say direct payout needs one
              instapayNumber: _instapay.text.trim() == (widget.p.instapayNumber ?? '') ? null : _instapay.text.trim(),
              instapayName: _cleanInstapayName.isEmpty || _cleanInstapayName == (widget.p.instapayName ?? '') ? null : _cleanInstapayName,
            ),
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
    final p = widget.p;
    final preview = ref.watch(payoutPreviewProvider(null)).valueOrNull;
    final c = context.colors;
    final banner = formError(_error, t);

    return StickyActionScaffold(
      appBar: widget.appBar,
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(referrerProfileProvider.future),
        child: ListView(
          padding: const EdgeInsetsDirectional.all(16),
          children: [
            // who you are first: photo (tap to change), name, company check; then which side of the app you're on
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    _PhotoButton(
                      fileId: p.photoFileId,
                      busy: _photoBusy,
                      onTap: _upload,
                      fallback: Text(_name.text.trim().isEmpty ? '?' : _name.text.trim().characters.first),
                      tooltip: t.t('ref.realPhoto'),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(t.dots([p.roleTitle, p.companyName]), style: theme.textTheme.titleMedium),
                          const SizedBox(height: 6),
                          p.verified
                              ? ToneChip('✓ ${t.t('opp.verified')}', Tone.good)
                              : ActionChip(
                                  avatar: Icon(Icons.verified_user_outlined, size: 18, color: c.warn),
                                  label: Text(t.t('ref.verifyNow')),
                                  onPressed: () => context.push(Paths.referrerVerification),
                                ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (banner != null) ...[const SizedBox(height: 12), NoticeBanner(banner)],
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              decoration: InputDecoration(labelText: t.t('auth.fullName'), helperText: t.t('ref.realNameHint')),
            ),
            if (widget.inTab) ...[const SizedBox(height: 16), const ModeCard()],
            const SizedBox(height: 20),
            // track record at a glance
            Row(
              children: [
                _Stat(value: t.number(p.stats.referralsSent), label: t.t('m.stats.referred'), icon: Icons.send_rounded),
                const SizedBox(width: 10),
                _Stat(value: t.number(p.stats.reachedInterview), label: t.t('m.stats.interviews'), icon: Icons.event_available_rounded),
              ],
            ),
            const SizedBox(height: 24),
            TitleWithInfo(t.t('ref.payout'), info: t.t('m.payout.info')),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<PayoutMode>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: PayoutMode.direct,
                    icon: const Icon(Icons.phone_iphone_rounded),
                    label: Text(t.t('m.payout.direct', {'pct': t.number(preview?.directCommissionPct)})),
                  ),
                  ButtonSegment(
                    value: PayoutMode.platform,
                    icon: const Icon(Icons.account_balance_outlined),
                    label: Text(t.t('m.payout.platform', {'pct': t.number(preview?.platformCommissionPct)})),
                  ),
                ],
                selected: {_payout},
                onSelectionChanged: (m) => setState(() => _payout = m.first),
              ),
            ),
            if (preview != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(top: 10),
                child: Row(
                  children: [
                    Icon(Icons.payments_outlined, size: 18, color: c.good),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        t.t('m.payout.net', {
                          'price': t.number(preview.price),
                          'net': t.number(_payout == PayoutMode.direct ? preview.directNet : preview.platformNet),
                        }),
                        style: theme.textTheme.bodyMedium?.copyWith(color: c.muted),
                      ),
                    ),
                  ],
                ),
              ),
            AnimatedSize(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOutCubic,
              alignment: AlignmentDirectional.topStart,
              child: _payout != PayoutMode.direct
                  ? const SizedBox(width: double.infinity)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 16),
                        TextField(
                          controller: _instapay,
                          textDirection: TextDirection.ltr,
                          decoration: InputDecoration(
                            labelText: t.t('ref.instapay'),
                            helperText: t.t('m.ref.instapayNote'),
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
                            helperText: t.t('m.ref.instapayNameShort'),
                            counterText: '',
                            suffixIcon: InfoTip(t.t('ref.instapayNameHint'), title: t.t('ref.instapayName')),
                            errorText:
                                fieldError(_error, 'instapayName', t) ??
                                (_cleanInstapayName.isNotEmpty && !_instapayNameOk ? t.t('err.INVALID_INSTAPAY_NAME') : null),
                            errorMaxLines: 3,
                          ),
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: 16),
            Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(Icons.visibility_outlined, color: c.brand),
                    title: Text(t.t('ref.displayMode')),
                    subtitle: Text(
                      p.displayMode == DisplayMode.anonymous ? t.dots([t.t('m.privacy.anonymous'), p.nickname]) : t.t('m.privacy.public'),
                    ),
                    trailing: Icon(Icons.chevron_right_rounded, color: c.faint),
                    onTap: () => context.push(Paths.privacy),
                  ),
                  Divider(height: 1, indent: 56, color: c.line),
                  ListTile(
                    leading: Icon(Icons.account_balance_wallet_outlined, color: c.brand),
                    title: Text(t.t('comm.title')),
                    trailing: Icon(Icons.chevron_right_rounded, color: c.faint),
                    onTap: () => context.push(Paths.referrerCommissions),
                  ),
                  Divider(height: 1, indent: 56, color: c.line),
                  ListTile(
                    leading: Icon(Icons.verified_user_outlined, color: c.brand),
                    title: Text(t.t('nav.verification')),
                    trailing: Icon(Icons.chevron_right_rounded, color: c.faint),
                    onTap: () => context.push(Paths.referrerVerification),
                  ),
                ],
              ),
            ),
            if (widget.inTab) ...[const SizedBox(height: 24), const AccountActionsCard()],
          ],
        ),
      ),
      bottom: BusyButton(
        label: t.t('common.save'),
        busy: _busy,
        // a half-typed InstaPay name blocks saving; an empty one doesn't (the photo and name save without payout details)
        onPressed: _name.text.trim().isEmpty || (_payout == PayoutMode.direct && _cleanInstapayName.isNotEmpty && !_instapayNameOk)
            ? null
            : _save,
      ),
    );
  }
}

/// A round photo with a small camera badge: tap to change it.
class _PhotoButton extends StatelessWidget {
  const _PhotoButton({required this.fileId, required this.busy, required this.onTap, required this.fallback, required this.tooltip});

  final int? fileId;
  final bool busy;
  final VoidCallback onTap;
  final Widget fallback;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: busy ? null : onTap,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            FileAvatar(fileId: fileId, size: 72, fallback: fallback, label: tooltip),
            PositionedDirectional(
              end: -2,
              bottom: -2,
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: c.brand,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.bg, width: 2),
                ),
                child: busy
                    ? SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2, color: c.brandInk))
                    : Icon(Icons.photo_camera_rounded, size: 14, color: c.brandInk),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One number of the track record: big value, small label.
class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label, required this.icon});

  final String value, label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);
    return Expanded(
      child: Container(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 8, 12),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: AppRadius.md,
          border: Border.all(color: c.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: c.brand),
            const SizedBox(height: 6),
            Text(value, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: c.muted),
            ),
          ],
        ),
      ),
    );
  }
}
