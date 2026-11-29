import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/preferences.dart';
import 'settings_screen.dart';
import 'widgets.dart';

/// Stand-in for screens built in later steps.
class ComingSoonScreen extends ConsumerWidget {
  const ComingSoonScreen({super.key, required this.titleKey, this.showSettings = false, this.inShell = false});

  final String titleKey;
  final bool showSettings;

  /// Tabs inside a bottom-nav shell have no back button.
  final bool inShell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(t.t(titleKey)),
        automaticallyImplyLeading: !inShell,
        actions: [
          if (showSettings)
            IconButton(
              tooltip: t.t('m.settings.title'),
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => context.push(Paths.settings),
            ),
        ],
      ),
      body: MessageView(icon: Icons.construction_outlined, text: t.t('m.common.soon')),
    );
  }
}

/// Admin accounts are web-only.
class WebOnlyScreen extends ConsumerWidget {
  const WebOnlyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    return Scaffold(
      appBar: AppBar(title: Text(t.t('app.name')), automaticallyImplyLeading: false),
      body: MessageView(
        icon: Icons.desktop_windows_outlined,
        text: t.t('m.admin.webOnly'),
        actionLabel: t.t('nav.logout'),
        onAction: () => confirmLogout(context, ref),
      ),
    );
  }
}
