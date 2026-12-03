import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';

/// The website's logo mark: "IR" on a brand gradient, rounded square (app.component.ts `.mark`).
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 30});

  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * .3),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.brand, c.brandHover]),
        ),
        child: Text(
          'IR',
          style: TextStyle(color: c.brandInk, fontSize: size * .4, fontWeight: FontWeight.w800, height: 1),
        ),
      ),
    );
  }
}

/// Mark + "Insider Referral", like the website's header logo.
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
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, fontSize: size * .56),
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
      icon: Icon(dark ? Icons.dark_mode_outlined : Icons.light_mode_outlined, size: 21),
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
    icon: const Icon(Icons.settings_outlined, size: 21),
    onPressed: () => context.push(Paths.settings),
  );
}

/// Top bar of a main tab, styled like the website's header: brand mark, the page title, then icon buttons
/// (page actions, theme toggle, settings). A hairline separates it from the page (theme's AppBar shape).
/// Tab top bar: logo, title, the page's own buttons. [settings] adds the gear (only on the Profile tab: settings
/// live there). Switching between job hunting and referring lives in the Profile tab.
AppBar brandAppBar({required String title, List<Widget> actions = const [], PreferredSizeWidget? bottom, bool settings = false}) => AppBar(
  automaticallyImplyLeading: false,
  titleSpacing: 16,
  toolbarHeight: 60,
  title: Row(
    children: [
      const BrandMark(),
      const SizedBox(width: 10),
      Flexible(child: Text(title, overflow: TextOverflow.ellipsis)),
    ],
  ),
  actions: [...actions, if (settings) const SettingsButton(), const SizedBox(width: 8)],
  bottom: bottom,
);

/// Page heading with an optional line under it, like the website's `.page-head` (h1 + muted text).
class PageHead extends StatelessWidget {
  const PageHead(this.title, {super.key, this.subtitle, this.trailing});

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 18, 16, 6),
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
                  Text(subtitle!, style: theme.textTheme.bodyMedium?.copyWith(color: context.colors.muted)),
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
