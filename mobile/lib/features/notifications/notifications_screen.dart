import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../../core/realtime.dart';
import '../../core/theme/app_theme.dart';
import '../common/brand.dart';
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
/// `notif.ACCOUNT_APPROVED.REFERRER`, or for a status change `notif.REQUEST_STATUS_CHANGED.EXPIRED.ACCEPTED` then
/// `.EXPIRED`) filled from the payload; `notif.default` for types this app doesn't know.
String notificationText(AppNotification n, I18n t) {
  final p = <String, Object?>{...n.payload};
  if (p['to'] is String) p['toLabel'] = t.t('status.${p['to']}');
  final base = 'notif.${n.type}';
  final candidates = [
    if (p['variant'] is String) '$base.${p['variant']}',
    if (n.type == 'REQUEST_STATUS_CHANGED' && p['to'] is String) ...['$base.${p['to']}.${p['from']}', '$base.${p['to']}'],
    base,
  ];
  final key = candidates.firstWhere(t.has, orElse: () => 'notif.default');
  return t.t(key, p);
}

/// What a request alert is about: "Backend Engineer · Vodafone", or "Request #5" when the job isn't known; null for
/// alerts that aren't about a request.
String? notificationSubject(AppNotification n, I18n t) {
  final title = n.jobTitle;
  if (title != null && title.isNotEmpty) {
    final company = n.company;
    return company == null || company.isEmpty ? title : '$title · $company';
  }
  final id = n.requestId;
  return id == null ? null : t.t('notif.requestNo', {'id': id});
}

/// "Just now", "5 min ago", "3 h ago", "Yesterday", "3 days ago", then the date.
String notificationAge(DateTime at, I18n t, {DateTime? now}) {
  final d = (now ?? DateTime.now()).difference(at.toLocal());
  if (d.inMinutes < 1) return t.t('m.notif.ago.now');
  if (d.inMinutes < 60) return t.t('m.notif.ago.min', {'n': d.inMinutes});
  if (d.inHours < 24) return t.t('m.notif.ago.h', {'n': d.inHours});
  if (d.inDays < 2) return t.t('m.notif.ago.yesterday');
  if (d.inDays < 7) return t.t('m.notif.ago.days', {'n': d.inDays});
  return t.date(at, withTime: false);
}

/// Where a notification's link opens in the app. The payment part of a request is on the request page.
/// A reply to something sent from Settings opens "Your messages" (also alerts from before it carried a link).
String? notificationTarget(AppNotification n) =>
    n.type == 'FEEDBACK_REPLY' ? Paths.myMessages : n.link?.replaceFirst(RegExp(r'/payment$'), '');

/// An icon and a short heading for each kind of notification (the list and the pop-up banner).
(IconData, String) notificationKind(String type) {
  if (type == 'NEW_CHAT_MESSAGE') return (Icons.chat_bubble_rounded, 'm.notif.kind.chat');
  if (type == 'NEW_REQUEST') return (Icons.move_to_inbox_rounded, 'm.notif.kind.newRequest');
  if (type == 'INTERVIEW_PREP') return (Icons.school_rounded, 'm.notif.kind.request');
  const moreTime = {'STILL_PLANNING_TO_REFER', 'ANY_NEWS_FROM_HR', 'REFERRAL_TIME_EXTENDED', 'HR_WAIT_EXTENDED'};
  if (moreTime.contains(type)) return (Icons.schedule_rounded, 'm.notif.kind.request');
  if (type.startsWith('STATUS_CHECK')) return (Icons.help_outline_rounded, 'm.notif.kind.request');
  if (type == 'INTERVIEW_CONFIRM_NEEDED') return (Icons.event_available_rounded, 'm.notif.kind.request');
  if (type.startsWith('REQUEST_') || type == 'NEW_PROOF') return (Icons.swap_horiz_rounded, 'm.notif.kind.request');
  if (type.startsWith('PAYMENT') || type.startsWith('PAYOUT') || type.startsWith('COMMISSION')) {
    return (Icons.payments_rounded, 'm.notif.kind.payment');
  }
  if (type.startsWith('NEW_OPPORTUNITY') || type.startsWith('OPPORTUNITY')) return (Icons.work_rounded, 'm.notif.kind.job');
  if (type == 'FEEDBACK_REPLY') return (Icons.support_agent_rounded, 'm.notif.kind.feedback');
  if (type.startsWith('REPORT')) return (Icons.flag_rounded, 'm.notif.kind.report');
  if (type.startsWith('ACCOUNT') || type.startsWith('VERIFICATION') || type.startsWith('LINKEDIN')) {
    return (Icons.verified_user_rounded, 'm.notif.kind.account');
  }
  return (Icons.notifications_rounded, 'm.notif.kind.other');
}

/// The alerts tab. Opening it counts as seeing everything in it: unread ones are marked read right away (the badge
/// clears) and stay highlighted as "new" until you leave the tab. Nothing to tap to mark them read.
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> with WidgetsBindingObserver {
  /// Unread when you opened the tab (or arrived while it is open): highlighted for this visit.
  final _fresh = <int>{};
  bool _visible = false, _marking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // the tabs stay alive in the background with their tickers off: on = this tab is the one on screen
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible && !_visible) _fresh.clear(); // a new visit: last visit's highlights are old news
    _visible = visible;
    if (visible) _markSeen(ref.read(notificationsProvider).valueOrNull);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _markSeen(ref.read(notificationsProvider).valueOrNull);
  }

  /// Everything shown is seen: remember what was new, then mark all read on the server.
  void _markSeen(List<AppNotification>? list) {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (!_visible || list == null || (lifecycle != null && lifecycle != AppLifecycleState.resumed)) return;
    final unread = [
      for (final n in list)
        if (!n.read) n.id,
    ];
    if (unread.isEmpty) return;
    _fresh.addAll(unread);
    if (_marking) return;
    _marking = true;
    ref
        .read(apiProvider)
        .markAllNotificationsRead()
        // reload too, so the next visit doesn't start from the old unread copy (this visit keeps its highlights)
        .then((_) {
          if (!mounted) return;
          ref
            ..invalidate(unreadCountProvider)
            ..invalidate(notificationsProvider);
        }, onError: (_) {})
        .whenComplete(() => _marking = false);
  }

  Future<void> _refresh() async {
    ref
      ..invalidate(unreadCountProvider)
      ..invalidate(notificationsProvider);
    await ref.read(notificationsProvider.future);
  }

  Future<void> _open(AppNotification n) async {
    final target = notificationTarget(n);
    if (target != null && mounted) await context.push(target);
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    ref.listen(notificationsProvider, (_, next) {
      final list = next.valueOrNull;
      if (list == null) return;
      setState(() => _markSeen(list));
    });
    final async = ref.watch(notificationsProvider);
    return Scaffold(
      appBar: brandAppBar(title: t.t('notif.title')),
      body: async.when(
        skipLoadingOnRefresh: true,
        loading: () => const SkeletonList(cardHeight: 72),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(notificationsProvider)),
        data: (list) => RefreshIndicator(
          onRefresh: _refresh,
          child: list.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    const SizedBox(height: 48),
                    MessageView(icon: Icons.notifications_none_rounded, text: t.t('m.notif.empty')),
                  ],
                )
              : ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsetsDirectional.all(16),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) =>
                      _NotificationTile(list[i], fresh: !list[i].read || _fresh.contains(list[i].id), onTap: () => _open(list[i])),
                ),
        ),
      ),
    );
  }
}

class _NotificationTile extends ConsumerWidget {
  const _NotificationTile(this.n, {required this.fresh, required this.onTap});

  final AppNotification n;
  final bool fresh;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final colors = context.colors;
    final (icon, kind) = notificationKind(n.type);
    final target = notificationTarget(n);
    final subject = notificationSubject(n, t);
    final status = n.toStatus;
    return Semantics(
      button: target != null,
      label: fresh ? t.t('m.notif.new') : null,
      child: Material(
        color: theme.colorScheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.md,
          side: BorderSide(color: fresh ? colors.brand.withValues(alpha: .65) : colors.line),
        ),
        child: InkWell(
          borderRadius: AppRadius.md,
          onTap: target == null ? null : onTap,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 12, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: fresh ? colors.brand : colors.surface2, borderRadius: AppRadius.sm),
                  child: Icon(icon, size: 20, color: fresh ? colors.brandInk : colors.muted),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: Text(
                              t.t(kind),
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: fresh ? colors.brandSoftInk : colors.muted,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Flexible(
                            fit: FlexFit.loose,
                            child: Text(notificationAge(n.createdAt, t), style: theme.textTheme.bodySmall),
                          ),
                        ],
                      ),
                      if (subject != null) ...[
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(Icons.work_outline_rounded, size: 15, color: colors.muted),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                subject,
                                key: const ValueKey('notif-subject'),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        notificationText(n, t),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: fresh && subject == null ? FontWeight.w600 : null,
                          height: 1.35,
                        ),
                      ),
                      if (status != null) ...[const SizedBox(height: 8), StatusChip(status)],
                    ],
                  ),
                ),
                if (target != null) ...[const SizedBox(width: 4), Icon(Icons.chevron_right_rounded, color: colors.muted)],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
