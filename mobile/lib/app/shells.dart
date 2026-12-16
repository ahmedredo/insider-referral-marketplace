import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/auth/session.dart';
import '../core/preferences.dart';
import '../core/theme/app_theme.dart';
import '../core/app_mode.dart';
import '../features/auth/account_banner.dart';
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
    if (referring) (AppShell.posts, Icons.post_add_outlined, Icons.post_add, t.t('m.nav.myPosts')),
    (AppShell.alerts, Icons.notifications_outlined, Icons.notifications, t.t('m.nav.alerts')),
    (4, Icons.person_outline, Icons.person, t.t('nav.profile')),
  ];
}

/// A tab's icon, with the unread notifications (Alerts) or unread chat messages (Requests) on it.
Widget navIcon(WidgetRef ref, I18n t, int branch, IconData data) {
  final me = ref.watch(meProvider);
  final unread = me == null ? 0 : ref.watch(unreadCountProvider).valueOrNull ?? 0;
  final chats = me == null ? 0 : ref.watch(chatUnreadProvider).valueOrNull ?? 0;
  return branch == AppShell.alerts && unread > 0
      ? Badge(
          label: Text(unread > 99 ? '99+' : '$unread'),
          child: Icon(data, semanticLabel: t.t('m.notif.unreadCount', {'n': unread})),
        )
      // unread chat messages of this mode on Requests; each request card there shows its own count
      : branch == AppShell.requestsTab && chats > 0
      ? Badge(
          label: Text(chats > 99 ? '99+' : '$chats'),
          child: Icon(data, semanticLabel: t.t('inbox.unread', {'n': chats})),
        )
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

/// The web app on a laptop-wide window: the tabs become a side menu that stays on every page, and the app's pages
/// sit in a centred column at phone-like reading width. Phones, tablets and narrow browser windows are unchanged.
class WideFrame extends ConsumerWidget {
  const WideFrame({super.key, required this.child});

  final Widget child;

  /// Wider than this (in a browser) the side menu shows.
  static const breakpoint = 840.0;

  /// The pages' column.
  static const contentWidth = 720.0;

  /// Pages are inside the wide layout (its side menu replaces the bottom tabs). Their own screen size is the
  /// column's, so they can't tell from it.
  static bool isWide(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_WideScope>() != null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!kIsWeb || MediaQuery.sizeOf(context).width < breakpoint) return child;
    final router = ref.watch(routerProvider);
    return ListenableBuilder(
      listenable: router.routerDelegate,
      builder: (context, _) {
        final path = router.routerDelegate.currentConfiguration.uri.path;
        final signedIn = ref.watch(meProvider) != null && !Paths.entry.contains(path) && !Paths.guest.contains(path);
        final media = MediaQuery.of(context);
        final width = media.size.width;
        final railWidth = signedIn ? (width >= 1100 ? 240.0 : 88.0) : 0.0;
        final column = math.min(contentWidth, width - railWidth);
        final c = context.colors;
        return ColoredBox(
          color: c.surface2,
          child: Row(
            children: [
              if (signedIn) _SideMenu(path: path, extended: railWidth > 100),
              Expanded(
                child: Center(
                  child: Container(
                    width: column,
                    decoration: BoxDecoration(border: Border.symmetric(vertical: BorderSide(color: c.line))),
                    // the pages lay themselves out for the column, not the whole window
                    child: _WideScope(
                      child: MediaQuery(data: media.copyWith(size: Size(column, media.size.height)), child: child),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _WideScope extends InheritedWidget {
  const _WideScope({required super.child});

  @override
  bool updateShouldNotify(_WideScope old) => false;
}

class _SideMenu extends ConsumerWidget {
  const _SideMenu({required this.path, required this.extended});

  final String path;
  final bool extended;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final all = navTabs(ref, t);
    // detail pages keep their tab lit: /requests/42 is under Requests
    final branch = tabPaths.indexWhere((p) => path == p || path.startsWith('$p/'));
    final selected = all.indexWhere((d) => d.$1 == branch);
    final c = context.colors;
    return Material(
      color: c.surface,
      child: Container(
        decoration: BoxDecoration(border: Border(right: BorderSide(color: c.line))),
        child: NavigationRail(
          extended: extended,
          minExtendedWidth: 240,
          labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.all,
          leading: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: extended ? const BrandLogo(size: 28) : const BrandMark(size: 32),
          ),
          selectedIndex: selected < 0 ? null : selected,
          onDestinationSelected: (i) {
            final b = all[i].$1;
            refreshForTab(ref, b);
            ref.read(routerProvider).go(tabPaths[b]);
          },
          destinations: [
            for (final d in all)
              NavigationRailDestination(
                icon: navIcon(ref, t, d.$1, d.$2),
                selectedIcon: navIcon(ref, t, d.$1, d.$3),
                label: Text(d.$4),
              ),
          ],
        ),
      ),
    );
  }
}
