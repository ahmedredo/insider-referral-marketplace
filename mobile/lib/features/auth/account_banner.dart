import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../common/sheets.dart';

/// Shown above every tab, like the website's account banner:
/// - while the account waits for review, or was not approved (with the reason and "review again");
/// - otherwise while a sign-up step is open (email not confirmed, LinkedIn not verified).
/// The account is fetched again on start and whenever the app comes back, so the banner goes away by itself.
class AccountBanner extends ConsumerStatefulWidget {
  const AccountBanner({super.key});

  /// Whether there is anything to show for [me].
  static bool visible(Me? me) => me != null && me.role != Role.admin && (me.approvalStatus != Approval.approved || me.setupOpen);

  @override
  ConsumerState<AccountBanner> createState() => _AccountBannerState();
}

class _AccountBannerState extends ConsumerState<AccountBanner> with WidgetsBindingObserver {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reload();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reload();
  }

  void _reload() => ref.read(sessionProvider.notifier).reloadMe().then((_) {}, onError: (_) {});

  Future<void> _act(Future<void> Function() call, String doneKey) async {
    setState(() => _busy = true);
    final t = ref.read(i18nProvider);
    try {
      await call();
      if (mounted) showToast(context, t.t(doneKey));
    } catch (e) {
      if (mounted) showToast(context, t.error(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() => _act(() => ref.read(apiProvider).resendVerification(), 'verifyEmail.resent');

  Future<void> _reviewAgain() => _act(() async {
    final me = await ref.read(apiProvider).reviewAgain();
    await ref.read(sessionProvider.notifier).updateMe(me);
  }, 'approval.sentAgain');

  /// A referrer-only account edits the referrer profile; everyone else the job-seeker profile.
  String _profileLink(Me me) => me.holds(Role.referrer) && !me.holds(Role.candidate) ? Paths.referrerProfile : Paths.profile;

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final me = ref.watch(meProvider);
    if (!AccountBanner.visible(me)) return const SizedBox.shrink();
    final m = me!;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 4),
      child: switch (m.approvalStatus) {
        Approval.rejected => _Box(
          tone: Tone.bad,
          icon: Icons.report_gmailerrorred_rounded,
          title: t.t('approval.rejectedTitle'),
          lines: [
            t.t('rejectReason.${m.approvalReason ?? 'OTHER'}'),
            if ((m.approvalNote ?? '').isNotEmpty) '“${m.approvalNote}”',
            t.t('approval.fixHint'),
          ],
          actions: [
            TextButton(onPressed: () => context.push(_profileLink(m)), child: Text(t.t('approval.editProfile'))),
            FilledButton(onPressed: _busy ? null : _reviewAgain, child: Text(t.t('approval.reviewAgain'))),
          ],
        ),
        Approval.pending => _Box(
          tone: Tone.warn,
          icon: Icons.hourglass_top_rounded,
          title: t.t('approval.pendingTitle'),
          lines: [t.t('approval.pendingText')],
          actions: [
            if (m.setupOpen) TextButton(onPressed: () => context.push(Paths.account), child: Text(t.t('setup.open'))),
            TextButton(onPressed: () => context.push(_profileLink(m)), child: Text(t.t('approval.checkProfile'))),
          ],
        ),
        Approval.approved => _Box(
          tone: Tone.info,
          icon: Icons.checklist_rounded,
          title: t.t('setup.bannerTitle'),
          lines: _setupLines(m, t),
          actions: [
            if (m.email != null && !m.emailVerified) TextButton(onPressed: _busy ? null : _resend, child: Text(t.t('verifyEmail.resend'))),
            FilledButton(onPressed: () => context.push(Paths.account), child: Text(t.t('setup.open'))),
          ],
        ),
      },
    );
  }

  static List<String> _setupLines(Me m, I18n t) => [
    if (m.email != null && !m.emailVerified) t.t('setup.bannerEmail', {'email': m.email}),
    if (m.linkedinStatus != LinkedinStatus.verified) t.t('setup.bannerLi.${m.linkedinStatus.wire}'),
  ];
}

class _Box extends StatelessWidget {
  const _Box({required this.tone, required this.icon, required this.title, required this.lines, required this.actions});

  final Tone tone;
  final IconData icon;
  final String title;
  final List<String> lines;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = context.colors.tone(tone);
    final theme = Theme.of(context);
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 8, 4),
        decoration: BoxDecoration(color: bg, borderRadius: AppRadius.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: fg, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleSmall?.copyWith(color: fg, fontWeight: FontWeight.w700),
                      ),
                      for (final l in lines)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(top: 2),
                          child: Text(l, style: theme.textTheme.bodySmall, maxLines: 3, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            Wrap(alignment: WrapAlignment.end, spacing: 4, children: actions),
          ],
        ),
      ),
    );
  }
}
