import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';

/// The ProLink logo: two chain links on a navy tile (same drawing as branding/prolink-logo.svg and the
/// website's header logo).
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 30});

  final double size;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: CustomPaint(size: Size.square(size), painter: _LogoPainter(edge: context.colors.line)),
    );
  }
}

class _LogoPainter extends CustomPainter {
  _LogoPainter({required this.edge});

  /// A hairline round the tile, so the navy stays visible on the dark theme.
  final Color edge;

  static const _navy = Color(0xFF0B1220);
  static const _teal = Color(0xFF2CC5B2);
  static const _light = Color(0xFFE8FFF9);

  @override
  void paint(Canvas canvas, Size size) {
    // drawn on the logo's 110 x 110 grid
    final u = size.width / 110;
    canvas.scale(u);
    final tile = RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, 110, 110), const Radius.circular(26));
    canvas.drawRRect(tile, Paint()..color = _navy);
    canvas.drawRRect(tile.deflate(.5 / u), Paint()
      ..color = edge
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1 / u);
    for (final (centre, colour) in [(const Offset(43, 67), _teal), (const Offset(67, 43), _light)]) {
      canvas.save();
      canvas.translate(centre.dx, centre.dy);
      canvas.rotate(-math.pi / 4);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: 50, height: 24), const Radius.circular(12)),
        Paint()
          ..color = colour
          ..style = PaintingStyle.stroke
          ..strokeWidth = 9,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_LogoPainter old) => old.edge != edge;
}

/// Logo + "ProLink", like the website's header logo.
class BrandLogo extends ConsumerWidget {
  const BrandLogo({super.key, this.size = 30});

  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    return Semantics(
      label: t.t('app.name'),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          BrandMark(size: size),
          SizedBox(width: size * .35),
          // narrow top bars (back button + icons) shorten the name instead of overflowing
          Flexible(
            child: ExcludeSemantics(
              child: Text(
                t.t('app.name'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontSize: size * .56),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Light ⇄ dark in one tap (shown where there is no Settings page, e.g. before signing in).
class ThemeToggleButton extends ConsumerWidget {
  const ThemeToggleButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final mode = ref.watch(themeModeProvider);
    final dark = mode != ThemeMode.light;
    return IconButton(
      tooltip: t.t(dark ? 'theme.dark' : 'theme.light'),
      icon: Icon(dark ? Icons.dark_mode_outlined : Icons.light_mode_outlined, size: 24),
      onPressed: () => ref.read(themeModeProvider.notifier).set(dark ? ThemeMode.light : ThemeMode.dark),
    );
  }
}

/// Settings (gear) button used in top bars.
class SettingsButton extends ConsumerWidget {
  const SettingsButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => IconButton(
    tooltip: ref.watch(i18nProvider).t('m.settings.title'),
    icon: const Icon(Icons.settings_outlined, size: 24),
    onPressed: () => context.push(Paths.settings),
  );
}

/// Top of a main tab: the page's name in big letters, then its own buttons. No logo, no line.
/// [settings] adds the gear. Switching between job hunting and referring lives in the Profile tab.
AppBar brandAppBar({required String title, List<Widget> actions = const [], PreferredSizeWidget? bottom, bool settings = false}) => AppBar(
  automaticallyImplyLeading: false,
  titleSpacing: pagePadding,
  toolbarHeight: 76,
  title: Builder(
    builder: (context) => MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: Semantics(
        header: true,
        child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.headlineMedium),
      ),
    ),
  ),
  actions: [...actions, if (settings) const SettingsButton(), const SizedBox(width: 12)],
  bottom: bottom,
);

/// Page heading with an optional line under it, like the website's `.page-head` (h1 + muted text).
class PageHead extends StatelessWidget {
  const PageHead(
    this.title, {
    super.key,
    this.subtitle,
    this.trailing,
    this.padding = const EdgeInsetsDirectional.fromSTEB(pagePadding, 12, pagePadding, 8),
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(header: true, child: Text(title, style: theme.textTheme.headlineSmall)),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(subtitle!, style: theme.textTheme.bodyLarge?.copyWith(color: context.colors.muted)),
                ],
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
