import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import 'help_page.dart';
import 'mode_switch.dart';
import 'settings_screen.dart' show confirmLogout;
import 'simple.dart';
import 'widgets.dart';

/// The Profile tab, for both sides: who you are, "Find a job | Refer people", then one row per thing.
/// [rows] are the side's own; Settings, Help and Log out are always there. Without a profile ([error]), those and the
/// switch still work.
class ProfilePage extends ConsumerWidget {
  const ProfilePage({super.key, this.header, this.rows = const [], this.error, required this.onRefresh, this.loading = false});

  final Widget? header;
  final List<Widget> rows;
  final Object? error;
  final bool loading;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: onRefresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsetsDirectional.only(top: 28, bottom: 24),
            children: [
              if (loading)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: pagePadding),
                  child: Skeleton(height: 72, radius: 20),
                )
              else if (error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: pagePadding),
                  child: NoticeBanner(t.error(error!), actionLabel: t.t('m.common.retry'), onAction: onRefresh),
                )
              else
                ?header,
              const Padding(padding: EdgeInsetsDirectional.fromSTEB(pagePadding, 28, pagePadding, 24), child: ModeCard()),
              ...rows,
              NavRow(icon: Icons.settings_outlined, title: t.t('m.settings.title'), onTap: () => context.push(Paths.settings)),
              NavRow(icon: Icons.help_outline_rounded, title: t.t('m.profile.help'), onTap: () => openPage<void>(context, const HelpPage())),
              NavRow(icon: Icons.logout_rounded, title: t.t('nav.logout'), onTap: () => confirmLogout(context, ref), color: context.colors.muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// The big picture and name. Tap to change them.
class ProfileHeader extends ConsumerWidget {
  const ProfileHeader({super.key, required this.fileId, required this.name, this.line, required this.onTap});

  final int? fileId;
  final String name;

  /// A quiet line under the name (the referrer's job and company).
  final String? line;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    return Semantics(
      button: true,
      hint: t.t('m.profile.edit'),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: pagePadding, vertical: 8),
          child: Row(
            children: [
              FileAvatar(fileId: fileId, size: 68, label: name, fallback: Initial(name, size: 26)),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.headlineSmall),
                    if ((line ?? '').isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(line!, style: theme.textTheme.bodyMedium?.copyWith(color: c.muted)),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.edit_outlined, size: 22, color: c.lineStrong),
            ],
          ),
        ),
      ),
    );
  }
}
