import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/preferences.dart';
import 'settings_screen.dart';
import 'widgets.dart';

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
