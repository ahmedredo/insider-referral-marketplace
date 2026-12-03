import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/app_mode.dart';
import '../../core/auth/session.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import 'widgets.dart';

/// Job hunting ⇄ referring, in one tap. A pill with a sliding thumb: [labels] off = icons only (top bars),
/// on = icons and words (profile). Switching reshapes the tabs, glides the app's colour and says what changed.
class ModeSwitch extends ConsumerStatefulWidget {
  const ModeSwitch({super.key, this.labels = false});

  final bool labels;

  @override
  ConsumerState<ModeSwitch> createState() => _ModeSwitchState();
}

class _ModeSwitchState extends ConsumerState<ModeSwitch> {
  bool _busy = false;

  Future<void> _pick(AppMode mode) async {
    if (_busy || ref.read(appModeProvider) == mode) return;
    final t = ref.read(i18nProvider);
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final ink = Theme.of(context).snackBarTheme.contentTextStyle?.color;
    setState(() => _busy = true);
    try {
      await ref.read(appModeProvider.notifier).set(mode);
      hapticSuccess();
      router.go(mode == AppMode.referring ? Paths.requests : Paths.opportunities);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Row(
              children: [
                Icon(_icon(mode), size: 20, color: ink),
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
      if (mounted) setState(() => _busy = false);
    }
  }

  static IconData _icon(AppMode m) => m == AppMode.seeking ? Icons.work_outline_rounded : Icons.handshake_outlined;

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider);
    if (me == null || me.role == Role.admin) return const SizedBox.shrink();
    final t = ref.watch(i18nProvider);
    final c = context.colors;
    final theme = Theme.of(context);
    final mode = ref.watch(appModeProvider);
    final labels = widget.labels;
    final height = labels ? 48.0 : 36.0;
    const pad = 3.0;

    Widget segment(AppMode m) {
      final on = mode == m;
      final color = on ? c.brandInk : c.muted;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          label: t.t('m.mode.${m.name}'),
          excludeSemantics: true,
          child: Tooltip(
            message: on ? t.t('m.mode.${m.name}') : t.t('m.mode.switchTo.${m.name}'),
            child: InkWell(
              borderRadius: BorderRadius.circular(height / 2),
              onTap: () => _pick(m),
              child: Center(
                child: TweenAnimationBuilder<Color?>(
                  tween: ColorTween(end: color),
                  duration: const Duration(milliseconds: 250),
                  builder: (_, col, _) => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(_icon(m), size: labels ? 20 : 18, color: col),
                      if (labels) ...[
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            t.t('m.mode.${m.name}'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelLarge?.copyWith(color: col, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final pill = Container(
      height: height,
      width: labels ? null : 84,
      padding: const EdgeInsets.all(pad),
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: BorderRadius.circular(height / 2),
        border: Border.all(color: c.line),
      ),
      child: Stack(
        children: [
          // the thumb slides under the chosen side
          AnimatedAlign(
            alignment: mode == AppMode.seeking ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutBack,
            child: FractionallySizedBox(
              widthFactor: .5,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: c.brand,
                  borderRadius: BorderRadius.circular((height - pad * 2) / 2),
                  boxShadow: [BoxShadow(color: c.brand.withValues(alpha: .35), blurRadius: 10, offset: const Offset(0, 2))],
                ),
              ),
            ),
          ),
          Row(children: [segment(AppMode.seeking), segment(AppMode.referring)]),
          if (_busy)
            const Positioned.fill(
              child: Center(child: SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2))),
            ),
        ],
      ),
    );
    // the top-bar pill keeps its size with large phone fonts (it shows icons only)
    return labels
        ? pill
        : Padding(
            padding: const EdgeInsetsDirectional.only(end: 4),
            child: Center(child: pill),
          );
  }
}

/// Top of the Profile tab: "What are you here for?" with the full switch (icons and words).
class ModeCard extends ConsumerWidget {
  const ModeCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    if (me == null || me.role == Role.admin) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(ref.watch(i18nProvider).t('m.mode.title'), style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          const ModeSwitch(labels: true),
        ],
      ),
    );
  }
}
