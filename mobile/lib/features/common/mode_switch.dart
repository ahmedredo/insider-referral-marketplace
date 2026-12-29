import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/app_mode.dart';
import '../../core/auth/session.dart';
import '../../core/preferences.dart';
import 'widgets.dart';
import 'simple.dart';
import 'sheets.dart';

/// "Find a job | Refer people" at the top of the Profile tab. The chosen side is filled; tapping the other switches at once and keeps you on the Profile tab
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
    final overlay = Overlay.of(context, rootOverlay: true);
    final router = GoRouter.of(context);
    final newSide = !(ref.read(meProvider)?.holds(mode.role) ?? true);
    setState(() => _busy = mode);
    try {
      await ref.read(appModeProvider.notifier).set(mode);
      hapticSuccess();
      // stay on the Profile tab: it reshapes itself for the new side, and the tabs below change with it
      // a brand-new referrer has one thing left to do: confirm where they work
      if (newSide && mode == AppMode.referring) router.push(Paths.referrerVerification);
      showToastIn(overlay, t.t('m.mode.now.${mode.name}'), icon: modeIcon(mode));
    } catch (e) {
      showToastIn(overlay, t.error(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider);
    if (me == null || me.role == Role.admin) return const SizedBox.shrink();
    final t = ref.watch(i18nProvider);
    return Segments<AppMode>(
      options: [
        for (final m in [AppMode.seeking, AppMode.referring]) (m, t.t('m.mode.card.${m.name}')),
      ],
      selected: ref.watch(appModeProvider),
      busy: _busy,
      onChanged: _pick,
    );
  }
}

IconData modeIcon(AppMode m) => m == AppMode.seeking ? Icons.work_outline_rounded : Icons.handshake_outlined;
