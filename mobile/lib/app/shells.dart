import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/preferences.dart';

typedef _Dest = ({IconData icon, IconData selected, String label});

/// Bottom navigation around the role's tabs; each tab keeps its own stack.
class _RoleShell extends ConsumerWidget {
  const _RoleShell({required this.shell, required this.destinations});

  final StatefulNavigationShell shell;
  final List<_Dest> Function(String Function(String) t) destinations;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        // tapping the current tab again goes back to its first page
        onDestinationSelected: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
        destinations: [
          for (final d in destinations(t.t))
            NavigationDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selected), label: d.label),
        ],
      ),
    );
  }
}

class CandidateShell extends StatelessWidget {
  const CandidateShell(this.shell, {super.key});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) => _RoleShell(
        shell: shell,
        destinations: (t) => [
          (icon: Icons.work_outline, selected: Icons.work, label: t('nav.opportunities')),
          (icon: Icons.assignment_outlined, selected: Icons.assignment, label: t('nav.myRequests')),
          (icon: Icons.notifications_outlined, selected: Icons.notifications, label: t('nav.notifications')),
          (icon: Icons.person_outline, selected: Icons.person, label: t('nav.profile')),
        ],
      );
}

class ReferrerShell extends StatelessWidget {
  const ReferrerShell(this.shell, {super.key});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) => _RoleShell(
        shell: shell,
        destinations: (t) => [
          (icon: Icons.inbox_outlined, selected: Icons.inbox, label: t('m.nav.requests')),
          (icon: Icons.local_offer_outlined, selected: Icons.local_offer, label: t('nav.myOffers')),
          (icon: Icons.add_circle_outline, selected: Icons.add_circle, label: t('m.nav.post')),
          (icon: Icons.notifications_outlined, selected: Icons.notifications, label: t('nav.notifications')),
          (icon: Icons.person_outline, selected: Icons.person, label: t('nav.profile')),
        ],
      );
}
