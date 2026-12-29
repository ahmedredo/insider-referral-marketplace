import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/auth/session.dart';
import '../core/preferences.dart';
import '../core/theme/app_theme.dart';
import '../core/app_mode.dart';
import '../features/auth/account_banner.dart';
import '../features/auth/welcome_art.dart';
import '../features/chat/job_chats.dart';
import '../features/common/brand.dart';
import '../features/notifications/notifications_screen.dart';
import '../core/i18n/i18n.dart';
import 'paths.dart';
import 'router.dart';

/// One app for everyone — like the website, nothing to switch. The branches are always:
/// 0 Jobs · 1 Requests · 2 My posts · 3 Alerts · 4 Profile. "My posts" is only shown to people who refer;
/// job seekers see the other four. Each tab keeps its own page stack.
class AppShell extends ConsumerWidget {
  const AppShell(this.shell, {super.key});

  final StatefulNavigationShell shell;

  static const requestsTab = 1;
  static const posts = 2;
  static const alerts = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final me = ref.watch(meProvider);
    final banner = AccountBanner.visible(me);
    final all = navTabs(ref, t);
    final selected = all.indexWhere((d) => d.$1 == shell.currentIndex);
    Widget icon(int branch, IconData data) => navIcon(ref, t, branch, data);
    return Scaffold(
      // the account review and the open sign-up steps show above every tab, like the website's banner
      body: Column(
        children: [
          if (banner) const SafeArea(bottom: false, child: AccountBanner()),
          Expanded(
            // read the screen info from inside this Scaffold: it already took off the keyboard; the shell's own
            // context still has it, and the tab's Scaffold would take the keyboard height off a second time
            child: Builder(
              builder: (inner) => MediaQuery.removePadding(context: inner, removeTop: banner, child: shell),
            ),
          ),
        ],
      ),
      // hairline above the tabs, like the line under the website's header
      // on a laptop-wide browser the tabs are a side menu instead (WideFrame)
      bottomNavigationBar: WideFrame.isWide(context)
          ? null
          : DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: context.colors.line)),
        ),
        // five short labels on one line each; very large phone font sizes are capped here so they can't wrap
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.15,
          child: NavigationBar(
            selectedIndex: selected < 0 ? 0 : selected,
            // tapping the current tab again goes back to its first page
            onDestinationSelected: (i) {
              final branch = all[i].$1;
              refreshForTab(ref, branch);
              shell.goBranch(branch, initialLocation: branch == shell.currentIndex);
            },
            destinations: [for (final d in all) NavigationDestination(icon: icon(d.$1, d.$2), selectedIcon: icon(d.$1, d.$3), label: d.$4)],
          ),
        ),
      ),
    );
  }
}

/// The tabs this person sees: (branch, icon, selected icon, label).
/// Job hunting: Jobs · Requests · Alerts · Profile; referring: Requests · My posts · Alerts · Profile.
List<(int, IconData, IconData, String)> navTabs(WidgetRef ref, I18n t) {
  final referring = ref.watch(appModeProvider) == AppMode.referring;
  return [
    if (!referring) (0, Icons.work_outline, Icons.work, t.t('m.nav.jobs')),
    (AppShell.requestsTab, Icons.inbox_outlined, Icons.inbox, t.t('m.nav.requests')),
    if (referring) (AppShell.posts, Icons.article_outlined, Icons.article, t.t('m.nav.myPosts')),
    (AppShell.alerts, Icons.notifications_outlined, Icons.notifications, t.t('m.nav.alerts')),
    (4, Icons.person_outline, Icons.person, t.t('nav.profile')),
  ];
}

/// A tab's icon, with a small red dot when there are unread notifications (Alerts) or chat messages (Requests).
/// The number is read out by screen readers; on screen the dot is enough.
Widget navIcon(WidgetRef ref, I18n t, int branch, IconData data) {
  final me = ref.watch(meProvider);
  final unread = me == null ? 0 : ref.watch(unreadCountProvider).valueOrNull ?? 0;
  final chats = me == null ? 0 : ref.watch(chatUnreadProvider).valueOrNull ?? 0;
  return branch == AppShell.alerts && unread > 0
      ? Badge(child: Icon(data, semanticLabel: t.t('m.notif.unreadCount', {'n': unread})))
      // unread chat messages of this mode on Requests; each request card there shows its own count
      : branch == AppShell.requestsTab && chats > 0
      ? Badge(child: Icon(data, semanticLabel: t.t('inbox.unread', {'n': chats})))
      : Icon(data);
}

/// Opening a tab: fresh list and badge every time Alerts is opened, fresh counts always.
void refreshForTab(WidgetRef ref, int branch) {
  if (branch == AppShell.alerts) ref.invalidate(notificationsProvider);
  ref
    ..invalidate(unreadCountProvider)
    ..invalidate(chatUnreadProvider);
}

/// Where each tab starts (the shell's branches, in order).
const tabPaths = [Paths.opportunities, Paths.requests, Paths.referrerOffers, Paths.notifications, Paths.profile];

/// The web app on a laptop-wide window, laid out like a website: a top bar with the logo and the tabs, and the
/// pages under it. Lists and detail pages use the width (up to [maxWidth]: card grids, side-by-side columns); forms
/// and settings stay at a comfortable reading width ([readingWidth]); the sign-in pages are a narrow centred column.
/// Phones, tablets and narrow browser windows are unchanged.
class WideFrame extends ConsumerWidget {
  const WideFrame({super.key, required this.child});

  final Widget child;

  /// Wider than this (in a browser) the website layout shows.
  static const breakpoint = 840.0;

  /// Lists and detail pages.
  static const maxWidth = 1200.0;

  /// Forms, settings, alerts.
  static const readingWidth = 820.0;

  /// Sign-in and sign-up.
  static const entryWidth = 560.0;

  static const _barHeight = 64.0;

  /// Pages are inside the website layout (its top bar replaces the bottom tabs). Their own screen size is their
  /// column's, so they can't tell from it.
  static bool isWide(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_WideScope>() != null;

  /// Pages that use the full width.
  static bool _widePage(String path) =>
      path == Paths.opportunities ||
      path == Paths.requests ||
      path == Paths.referrerOffers ||
      RegExp(r'^/(opportunities|requests)/\d+$').hasMatch(path);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!kIsWeb || MediaQuery.sizeOf(context).width < breakpoint) return child;
    final router = ref.watch(routerProvider);
    return _OnRoute(
      router: router,
      builder: (context) {
        final path = router.routerDelegate.currentConfiguration.uri.path;
        final signedIn = ref.watch(meProvider) != null && !Paths.entry.contains(path) && !Paths.guest.contains(path);
        final media = MediaQuery.of(context);
        final width = media.size.width;
        final showArt = !signedIn && {Paths.onboarding, Paths.login, Paths.register}.contains(path);
        final page = math.min(
          showArt ? (width - 64) * .52 : width,
          !signedIn
              ? entryWidth
              : _widePage(path)
              ? maxWidth
              : readingWidth,
        );
        // signed out: a card in the middle of the window, like a website's sign-in box
        final height = math.max(0.0, signedIn ? media.size.height - _barHeight : math.min(media.size.height - 48, 720.0));
        final theme = Theme.of(context);
        final c = context.colors;
        Widget content = _WideScope(
          child: MediaQuery(
            data: media.copyWith(size: Size(page, height), padding: media.padding.copyWith(top: signedIn ? 0 : null)),
            // page headers sit on the page like a website's headings, not as a bar of their own
            child: Theme(
              data: theme.copyWith(
                scaffoldBackgroundColor: signedIn ? c.bg : c.surface,
                appBarTheme: theme.appBarTheme.copyWith(backgroundColor: signedIn ? c.bg : c.surface, shape: const Border()),
              ),
              child: child,
            ),
          ),
        );
        if (!signedIn) {
          return ColoredBox(
            color: c.bg,
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showArt)
                    SizedBox(
                      width: page * .92,
                      height: height,
                      child: const Padding(padding: EdgeInsetsDirectional.only(end: 48), child: WelcomeArt()),
                    ),
                  Container(
                    width: page,
                    height: height,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: c.surface,
                      border: Border.all(color: c.line),
                      borderRadius: AppRadius.lg,
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .09), blurRadius: 36, offset: const Offset(0, 12))],
                    ),
                    child: content,
                  ),
                ],
              ),
            ),
          );
        } else {
          content = SizedBox(width: page, child: content);
        }
        return ColoredBox(
          color: c.bg,
          child: Column(
            children: [
              _TopBar(path: path, height: _barHeight),
              Expanded(child: Align(alignment: Alignment.topCenter, child: content)),
            ],
          ),
        );
      },
    );
  }
}

/// Builds again when the page changes. The router reports the first page while the frame is still being built, when
/// nothing may ask to be built again: that one waits for the next frame.
class _OnRoute extends StatefulWidget {
  const _OnRoute({required this.router, required this.builder});

  final GoRouter router;
  final WidgetBuilder builder;

  @override
  State<_OnRoute> createState() => _OnRouteState();
}

class _OnRouteState extends State<_OnRoute> {
  @override
  void initState() {
    super.initState();
    widget.router.routerDelegate.addListener(_changed);
  }

  @override
  void didUpdateWidget(_OnRoute old) {
    super.didUpdateWidget(old);
    if (old.router == widget.router) return;
    old.router.routerDelegate.removeListener(_changed);
    widget.router.routerDelegate.addListener(_changed);
  }

  @override
  void dispose() {
    widget.router.routerDelegate.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _rebuild());
    } else {
      _rebuild();
    }
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}

class _WideScope extends InheritedWidget {
  const _WideScope({required super.child});

  @override
  bool updateShouldNotify(_WideScope old) => false;
}

/// The website's header: the logo, then the tabs as menu items.
class _TopBar extends ConsumerWidget {
  const _TopBar({required this.path, required this.height});

  final String path;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final all = navTabs(ref, t);
    // detail pages keep their tab lit: /requests/42 is under Requests
    final branch = tabPaths.indexWhere((p) => path == p || path.startsWith('$p/'));
    final c = context.colors;
    return Material(
      color: c.surface,
      child: Container(
        height: height,
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
        alignment: Alignment.center,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: WideFrame.maxWidth),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => ref.read(routerProvider).go(tabPaths[all.first.$1]),
                  child: const Padding(padding: EdgeInsets.all(6), child: BrandLogo(size: 28)),
                ),
                const Spacer(),
                for (final d in all)
                  _TopNavItem(
                    icon: navIcon(ref, t, d.$1, d.$1 == branch ? d.$3 : d.$2),
                    label: d.$4,
                    selected: d.$1 == branch,
                    onTap: () {
                      refreshForTab(ref, d.$1);
                      ref.read(routerProvider).go(tabPaths[d.$1]);
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TopNavItem extends StatelessWidget {
  const _TopNavItem({required this.icon, required this.label, required this.selected, required this.onTap});

  final Widget icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = selected ? c.brand : c.muted;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 4),
      child: Semantics(
        selected: selected,
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: selected ? c.brandSoft : null,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconTheme.merge(data: IconThemeData(color: color, size: 20), child: icon),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(color: selected ? c.brand : c.text),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
