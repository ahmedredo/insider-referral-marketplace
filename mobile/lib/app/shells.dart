import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/auth/session.dart';
import '../core/preferences.dart';
import '../core/theme/app_theme.dart';
import '../core/app_mode.dart';
import '../features/auth/account_banner.dart';
import '../features/chat/job_chats.dart';
import '../features/notifications/notifications_screen.dart';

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
    // job hunting: Jobs · Requests · Alerts · Profile; referring: Requests · My posts · Alerts · Profile
    final referring = ref.watch(appModeProvider) == AppMode.referring;
    final banner = AccountBanner.visible(me);
    final all = <(int, IconData, IconData, String)>[
      if (!referring) (0, Icons.work_outline, Icons.work, t.t('m.nav.jobs')),
      (1, Icons.inbox_outlined, Icons.inbox, t.t('m.nav.requests')),
      if (referring) (posts, Icons.post_add_outlined, Icons.post_add, t.t('m.nav.myPosts')),
      (alerts, Icons.notifications_outlined, Icons.notifications, t.t('m.nav.alerts')),
      (4, Icons.person_outline, Icons.person, t.t('nav.profile')),
    ];
    final selected = all.indexWhere((d) => d.$1 == shell.currentIndex);
    final unread = me == null ? 0 : ref.watch(unreadCountProvider).valueOrNull ?? 0;
    final chats = me == null ? 0 : ref.watch(chatUnreadProvider).valueOrNull ?? 0;
    Widget icon(int branch, IconData data) => branch == alerts && unread > 0
        ? Badge(
            label: Text(unread > 99 ? '99+' : '$unread'),
            child: Icon(data, semanticLabel: t.t('m.notif.unreadCount', {'n': unread})),
          )
        // unread chat messages of this mode on Requests; each request card there shows its own count
        : branch == requestsTab && chats > 0
        ? Badge(
            label: Text(chats > 99 ? '99+' : '$chats'),
            child: Icon(data, semanticLabel: t.t('inbox.unread', {'n': chats})),
          )
        : Icon(data);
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
      bottomNavigationBar: DecoratedBox(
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
              // fresh list and badge every time the alerts tab is opened
              if (branch == alerts) ref.invalidate(notificationsProvider);
              ref
                ..invalidate(unreadCountProvider)
                ..invalidate(chatUnreadProvider);
              shell.goBranch(branch, initialLocation: branch == shell.currentIndex);
            },
            destinations: [for (final d in all) NavigationDestination(icon: icon(d.$1, d.$2), selectedIcon: icon(d.$1, d.$3), label: d.$4)],
          ),
        ),
      ),
    );
  }
}
