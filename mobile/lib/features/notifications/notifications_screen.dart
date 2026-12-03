import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../../core/realtime.dart';
import '../../core/theme/app_theme.dart';
import '../common/brand.dart';
import '../common/sheets.dart';
import '../common/widgets.dart';

/// The latest notifications (newest first).
final notificationsProvider = FutureProvider.autoDispose<List<AppNotification>>((ref) {
  _refreshOnLive(ref);
  return ref.watch(apiProvider).listNotifications(size: 50);
});

/// Unread notifications, for the tab badge. Refreshed when the list changes or one arrives live; 0 when it can't be loaded.
final unreadCountProvider = FutureProvider.autoDispose<int>((ref) async {
  if (ref.watch(meProvider) == null) return 0;
  _refreshOnLive(ref);
  try {
    return await ref.watch(apiProvider).unreadCount();
  } catch (_) {
    return 0;
  }
});

/// Loads again when a notification arrives over the live connection (or it reconnected).
void _refreshOnLive(Ref ref) {
  final rt = ref.watch(realtimeProvider);
  final subs = [rt.notifications.listen((_) => ref.invalidateSelf()), rt.reconnected.listen((_) => ref.invalidateSelf())];
  ref.onDispose(() {
    for (final s in subs) {
      s.cancel();
    }
  });
}

/// The text of a notification, the same way the website builds it: `notif.<TYPE>` (or its variant, e.g.
/// `notif.ACCOUNT_APPROVED.REFERRER`) filled from the payload; `notif.default` for types this app doesn't know.
String notificationText(AppNotification n, I18n t) {
  final p = <String, Object?>{...n.payload};
  if (p['to'] is String) p['toLabel'] = t.t('status.${p['to']}');
  final base = 'notif.${n.type}';
  final variant = p['variant'] is String ? '$base.${p['variant']}' : null;
  final key = variant != null && t.has(variant) ? variant : base;
  return t.t(t.has(key) ? key : 'notif.default', p);
}

/// Where a notification's link opens in the app. The payment part of a request is on the request page.
String? notificationTarget(AppNotification n) => n.link?.replaceFirst(RegExp(r'/payment$'), '');

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    ref
      ..invalidate(unreadCountProvider)
      ..invalidate(notificationsProvider);
    await ref.read(notificationsProvider.future);
  }

  Future<void> _readAll(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(apiProvider).markAllNotificationsRead();
      await _refresh(ref);
    } catch (e) {
      if (context.mounted) showToast(context, ref.read(i18nProvider).error(e));
    }
  }

  Future<void> _open(BuildContext context, WidgetRef ref, AppNotification n) async {
    if (!n.read) {
      // fire and forget, like the website; the list and badge refresh either way
      ref.read(apiProvider).markNotificationRead(n.id).then((_) => _refresh(ref), onError: (_) {});
    }
    final target = notificationTarget(n);
    if (target != null && context.mounted) await context.push(target);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final async = ref.watch(notificationsProvider);
    final hasUnread = async.valueOrNull?.any((n) => !n.read) ?? false;
    return Scaffold(
      appBar: brandAppBar(
        title: t.t('notif.title'),
        actions: [
          if (hasUnread)
            IconButton(tooltip: t.t('notif.markAll'), icon: const Icon(Icons.done_all), onPressed: () => _readAll(context, ref)),
        ],
      ),
      body: async.when(
        skipLoadingOnRefresh: true,
        loading: () => const SkeletonList(cardHeight: 72),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(notificationsProvider)),
        data: (list) => RefreshIndicator(
          onRefresh: () => _refresh(ref),
          child: list.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    const SizedBox(height: 48),
                    MessageView(icon: Icons.notifications_none_rounded, text: t.t('common.empty')),
                  ],
                )
              : ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsetsDirectional.all(16),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) => _NotificationTile(list[i], onTap: () => _open(context, ref, list[i])),
                ),
        ),
      ),
    );
  }
}

class _NotificationTile extends ConsumerWidget {
  const _NotificationTile(this.n, {required this.onTap});

  final AppNotification n;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final colors = context.colors;
    return Semantics(
      button: true,
      label: n.read ? null : t.t('m.notif.unread'),
      child: Material(
        color: n.read ? theme.colorScheme.surface : colors.brandSoft,
        shape: RoundedRectangleBorder(borderRadius: AppRadius.md, side: BorderSide(color: colors.line)),
        child: InkWell(
          borderRadius: AppRadius.md,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 12, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        notificationText(n, t),
                        style: theme.textTheme.bodyMedium?.copyWith(fontWeight: n.read ? null : FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      Text(t.date(n.createdAt), style: theme.textTheme.bodySmall?.copyWith(color: colors.muted)),
                    ],
                  ),
                ),
                if (notificationTarget(n) != null) Icon(Icons.chevron_right, color: colors.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
