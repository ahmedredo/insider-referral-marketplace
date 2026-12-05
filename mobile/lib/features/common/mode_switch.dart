import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/app_mode.dart';
import '../../core/auth/session.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import 'settings_screen.dart' show AccountActionsCard;
import 'widgets.dart';

/// "I'm here to…": job hunting or referring, as two big friendly tiles at the top of the Profile tab.
/// The chosen one is filled and ticked; tapping the other switches at once and keeps you on the Profile tab
/// (the tabs reshape, the accent colour glides, a short note says what changed). The first switch to referring adds that side to the account and opens
/// the company check.
class ModeCard extends ConsumerStatefulWidget {
  const ModeCard({super.key});

  @override
  ConsumerState<ModeCard> createState() => _ModeCardState();
}

class _ModeCardState extends ConsumerState<ModeCard> {
  AppMode? _busy;

  Future<void> _pick(AppMode mode) async {
    if (_busy != null || ref.read(appModeProvider) == mode) return;
    final t = ref.read(i18nProvider);
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final ink = Theme.of(context).snackBarTheme.contentTextStyle?.color;
    final newSide = !(ref.read(meProvider)?.holds(mode.role) ?? true);
    setState(() => _busy = mode);
    try {
      await ref.read(appModeProvider.notifier).set(mode);
      hapticSuccess();
      // stay on the Profile tab: it reshapes itself for the new side, and the tabs below change with it
      // a brand-new referrer has one thing left to do: confirm where they work
      if (newSide && mode == AppMode.referring) router.push(Paths.referrerVerification);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Row(
              children: [
                Icon(modeIcon(mode), size: 20, color: ink),
                const SizedBox(width: 12),
                Expanded(child: Text(t.t('m.mode.now.${mode.name}'))),
              ],
            ),
            duration: const Duration(seconds: 3),
          ),
        );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(t.error(e))));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider);
    if (me == null || me.role == Role.admin) return const SizedBox.shrink();
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final mode = ref.watch(appModeProvider);

    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(14, 14, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 2, bottom: 10),
              child: Semantics(
                header: true,
                child: Text(t.t('m.mode.title'), style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              ),
            ),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _ModeTile(
                      mode: AppMode.seeking,
                      on: mode == AppMode.seeking,
                      busy: _busy == AppMode.seeking,
                      onTap: () => _pick(AppMode.seeking),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _ModeTile(
                      mode: AppMode.referring,
                      on: mode == AppMode.referring,
                      busy: _busy == AppMode.referring,
                      onTap: () => _pick(AppMode.referring),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.swap_horiz_rounded, size: 16, color: c.muted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(t.t('m.mode.anyTime'), style: theme.textTheme.bodySmall?.copyWith(color: c.muted)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The Profile tab when the profile can't load: the mode tiles, what went wrong with a retry, and log out.
Widget profileTabFallback(I18n t, Object error, VoidCallback retry) => ListView(
  padding: const EdgeInsetsDirectional.all(16),
  children: [
    const ModeCard(),
    const SizedBox(height: 16),
    NoticeBanner(t.error(error), actionLabel: t.t('m.common.retry'), onAction: retry),
    const SizedBox(height: 24),
    const AccountActionsCard(),
  ],
);

IconData modeIcon(AppMode m) => m == AppMode.seeking ? Icons.work_outline_rounded : Icons.handshake_outlined;

/// One side: an icon bubble, a short name and what you do there. Filled with the accent and ticked when chosen.
class _ModeTile extends ConsumerWidget {
  const _ModeTile({required this.mode, required this.on, required this.busy, required this.onTap});

  final AppMode mode;
  final bool on, busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final fg = on ? c.brandInk : c.text;
    final sub = on ? c.brandInk.withValues(alpha: .85) : c.muted;
    const radius = BorderRadius.all(Radius.circular(18));

    return Semantics(
      button: true,
      selected: on,
      label: '${t.t('m.mode.card.${mode.name}')}. ${t.t('m.mode.card.${mode.name}.text')}',
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: on ? c.brand : c.surface2,
          borderRadius: radius,
          border: Border.all(color: on ? c.brand : c.line, width: 1.5),
          boxShadow: on ? [BoxShadow(color: c.brand.withValues(alpha: .30), blurRadius: 14, offset: const Offset(0, 4))] : const [],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: radius,
            onTap: on ? null : onTap,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 10, 12),
              child: Stack(
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 280),
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: on ? c.brandInk.withValues(alpha: .18) : c.brandSoft,
                          shape: BoxShape.circle,
                        ),
                        child: busy
                            ? Padding(
                                padding: const EdgeInsets.all(11),
                                child: CircularProgressIndicator(strokeWidth: 2, color: on ? fg : c.brand),
                              )
                            : Icon(modeIcon(mode), size: 21, color: on ? fg : c.brand),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        t.t('m.mode.card.${mode.name}'),
                        style: theme.textTheme.titleSmall?.copyWith(color: fg, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        t.t('m.mode.card.${mode.name}.text'),
                        style: theme.textTheme.bodySmall?.copyWith(color: sub, height: 1.3),
                      ),
                    ],
                  ),
                  // the tick pops in on the chosen side; the other side says "tap to switch"
                  PositionedDirectional(
                    top: 0,
                    end: 0,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      transitionBuilder: (child, a) => ScaleTransition(scale: a, child: child),
                      child: on
                          ? Container(
                              key: const ValueKey('on'),
                              width: 22,
                              height: 22,
                              decoration: BoxDecoration(color: c.brandInk, shape: BoxShape.circle),
                              child: Icon(Icons.check_rounded, size: 15, color: c.brand),
                            )
                          : Container(
                              key: const ValueKey('off'),
                              width: 22,
                              height: 22,
                              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: c.lineStrong, width: 1.5)),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
