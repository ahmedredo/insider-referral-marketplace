import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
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
  late DisplayMode _mode = widget.p.displayMode;
  late PayoutMode _payout = widget.p.payoutMode;
  bool _busy = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _instapay.dispose();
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
    final asSeen = PublicReferrer(
      displayName: _name.text.trim(),
      anonymous: _mode == DisplayMode.anonymous,
      companyName: p.companyName,
      roleTitle: p.roleTitle,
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
      bottom: BusyButton(label: t.t('common.save'), busy: _busy, onPressed: _save),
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
            CircleAvatar(
              backgroundColor: theme.colorScheme.primaryContainer,
              child: r.anonymous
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
