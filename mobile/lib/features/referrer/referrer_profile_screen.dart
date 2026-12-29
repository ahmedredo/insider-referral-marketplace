import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../common/forms.dart';
import '../common/my_details_page.dart';
import '../common/profile_page.dart';
import '../common/sheets.dart';
import '../common/simple.dart';
import '../common/widgets.dart';
import 'referrer_providers.dart';
import '../common/brand.dart';

/// The Profile tab while referring: who you are, then how you get paid, how job seekers see you, commissions and the
/// LinkedIn check, one row each.
class ReferrerProfileTab extends ConsumerWidget {
  const ReferrerProfileTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final async = ref.watch(referrerProfileProvider);
    final p = async.valueOrNull;
    return ProfilePage(
      loading: p == null && !async.hasError,
      error: p == null ? async.error : null,
      onRefresh: () => ref.refresh(referrerProfileProvider.future).then((_) {}, onError: (_) {}),
      header: p == null
          ? null
          : ProfileHeader(
              fileId: p.photoFileId,
              name: p.fullName,
              line: t.list([?p.roleTitle, ?p.companyName]),
              onTap: () => openPage<void>(context, MyDetailsPage(referring: true, name: p.fullName)),
            ),
      rows: p == null
          ? const []
          : [
              NavRow(
                icon: Icons.payments_outlined,
                title: t.t('ref.payout'),
                value: t.t('m.profile.payTo.${p.payoutMode == PayoutMode.direct ? 'DIRECT' : 'PLATFORM'}'),
                onTap: () => context.push(Paths.referrerProfile),
              ),
              NavRow(
                icon: Icons.visibility_outlined,
                title: t.t('ref.displayMode'),
                value: t.t(p.displayMode == DisplayMode.anonymous ? 'm.privacy.anonymous' : 'm.privacy.public'),
                onTap: () => context.push(Paths.privacy),
              ),
              NavRow(
                icon: Icons.account_balance_wallet_outlined,
                title: t.t('comm.title'),
                onTap: () => context.push(Paths.referrerCommissions),
              ),
              NavRow(
                icon: Icons.verified_user_outlined,
                title: t.t('m.profile.linkedin'),
                value: t.t(p.verified ? 'm.profile.checked' : 'ref.verifyNow'),
                picked: !p.verified,
                onTap: () => context.push(Paths.referrerVerification),
              ),
              if (p.stats.referralsSent > 0)
                NavRow(
                  icon: Icons.emoji_events_outlined,
                  title: t.t('m.profile.track', {'n': t.number(p.stats.referralsSent), 'm': t.number(p.stats.reachedInterview)}),
                  onTap: null,
                ),
            ],
    );
  }
}

/// "How you get paid": straight to your InstaPay, or through us.
class PayoutScreen extends ConsumerWidget {
  const PayoutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(referrerProfileProvider)
        .when(
          skipLoadingOnRefresh: true,
          loading: () => Scaffold(appBar: AppBar(), body: const SkeletonList(count: 3, cardHeight: 72)),
          error: (e, _) => Scaffold(
            appBar: AppBar(),
            body: ErrorView(error: e, onRetry: () => ref.invalidate(referrerProfileProvider)),
          ),
          data: (p) => _PayoutForm(p: p, key: ValueKey(p.hashCode)),
        );
  }
}

class _PayoutForm extends ConsumerStatefulWidget {
  const _PayoutForm({super.key, required this.p});

  final ReferrerProfile p;

  @override
  ConsumerState<_PayoutForm> createState() => _PayoutFormState();
}

class _PayoutFormState extends ConsumerState<_PayoutForm> {
  late final _instapay = TextEditingController(text: widget.p.instapayNumber ?? '');
  late final _instapayName = TextEditingController(text: widget.p.instapayName ?? '');
  late PayoutMode _payout = widget.p.payoutMode;
  bool _busy = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _instapayName.addListener(() => setState(() {}));
  }

  /// Same rule as the server: the first name, then each other name as one letter and stars ("AHMED R**** J****").
  static final _instapayNamePattern = RegExp(r'^[A-Z]{2,30}( [A-Z]\*{1,20}){1,4}$');

  String get _cleanInstapayName => _instapayName.text.trim().replaceAll(RegExp(r'\s+'), ' ');

  bool get _instapayNameOk => _instapayNamePattern.hasMatch(_cleanInstapayName);

  @override
  void dispose() {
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
              // only what changed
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
    final preview = ref.watch(payoutPreviewProvider(null)).valueOrNull;
    final c = context.colors;
    final banner = formError(_error, t);

    return StickyActionScaffold(
      appBar: AppBar(
        actions: [
          InfoTip(t.t('m.payout.info'), title: t.t('ref.payout')),
          const SizedBox(width: 12),
        ],
      ),
      body: ListView(
        padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 12, pagePadding, 24),
        children: [
          PageHead(t.t('ref.payout'), padding: EdgeInsets.zero),
          const SizedBox(height: 24),
          if (banner != null) ...[NoticeBanner(banner), const SizedBox(height: 16)],
          Segments<PayoutMode>(
            options: [
              (PayoutMode.direct, t.t('m.payout.direct', {'pct': t.number(preview?.directCommissionPct)})),
              (PayoutMode.platform, t.t('m.payout.platform', {'pct': t.number(preview?.platformCommissionPct)})),
            ],
            selected: _payout,
            onChanged: (m) => setState(() => _payout = m),
          ),
          if (preview != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(top: 16),
              child: Text(
                t.t('m.payout.net', {
                  'price': t.number(preview.price),
                  'net': t.number(_payout == PayoutMode.direct ? preview.directNet : preview.platformNet),
                }),
                style: theme.textTheme.bodyLarge?.copyWith(color: c.muted),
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
                      const SizedBox(height: 28),
                      TextField(
                        controller: _instapay,
                        textDirection: TextDirection.ltr,
                        decoration: InputDecoration(
                          labelText: t.t('ref.instapay'),
                          helperText: t.t('m.ref.instapayNote'),
                          errorText: fieldError(_error, 'instapayNumber', t),
                        ),
                      ),
                      const SizedBox(height: 18),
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
        ],
      ),
      bottom: BusyButton(
        label: t.t('common.save'),
        busy: _busy,
        // a half-typed InstaPay name blocks saving
        onPressed: _payout == PayoutMode.direct && _cleanInstapayName.isNotEmpty && !_instapayNameOk ? null : _save,
      ),
    );
  }
}
