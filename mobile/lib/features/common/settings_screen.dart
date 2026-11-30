import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/session.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import 'role_switch.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final lang = ref.watch(langProvider);
    final mode = ref.watch(themeModeProvider);
    final signedIn = ref.watch(meProvider) != null;
    final theme = Theme.of(context);

    Widget header(String key) => Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 24, 16, 8),
      child: Semantics(header: true, child: Text(t.t(key), style: theme.textTheme.titleSmall)),
    );

    return Scaffold(
      appBar: AppBar(title: Text(t.t('m.settings.title'))),
      body: ListView(
        children: [
          header('m.settings.language'),
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
            child: SegmentedButton<Lang>(
              segments: [
                ButtonSegment(value: Lang.ar, label: Text(t.t('m.lang.ar'))),
                ButtonSegment(value: Lang.en, label: Text(t.t('m.lang.en'))),
              ],
              selected: {lang},
              onSelectionChanged: (s) => ref.read(langProvider.notifier).set(s.first),
            ),
          ),
          header('m.settings.theme'),
          RadioGroup<ThemeMode>(
            groupValue: mode,
            onChanged: (m) => ref.read(themeModeProvider.notifier).set(m ?? ThemeMode.system),
            child: Column(
              children: [
                for (final (m, key) in [
                  (ThemeMode.system, 'm.theme.system'),
                  (ThemeMode.light, 'm.theme.light'),
                  (ThemeMode.dark, 'm.theme.dark'),
                ])
                  RadioListTile<ThemeMode>(value: m, title: Text(t.t(key))),
              ],
            ),
          ),
          if (signedIn) ...[
            const Divider(height: 32),
            const Padding(padding: EdgeInsetsDirectional.symmetric(horizontal: 16), child: RoleSwitchCard()),
            const SizedBox(height: 8),
            ListTile(
              leading: Icon(Icons.logout, color: theme.colorScheme.error),
              title: Text(t.t('nav.logout'), style: TextStyle(color: theme.colorScheme.error)),
              onTap: () => confirmLogout(context, ref),
            ),
          ],
        ],
      ),
    );
  }
}

/// Confirmation as a bottom sheet that says exactly what happens.
Future<void> confirmLogout(BuildContext context, WidgetRef ref) async {
  final t = ref.read(i18nProvider);
  final ok = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t.t('m.logout.title'), style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(t.t('m.logout.text')),
            const SizedBox(height: 24),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(t.t('nav.logout')),
            ),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t.t('common.cancel'))),
          ],
        ),
      ),
    ),
  );
  if (ok == true) await ref.read(sessionProvider.notifier).signOut();
}
