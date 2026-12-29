import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/catalog.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../../core/realtime.dart';
import '../../core/theme/app_theme.dart';
import '../common/brand.dart';
import '../common/simple.dart';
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

/// The same, short, for the end of a row: "5 min", "2 h", "3 days", then the date.
String notificationAgeShort(DateTime at, I18n t, {DateTime? now}) {
  final d = (now ?? DateTime.now()).difference(at.toLocal());
  if (d.inMinutes < 1) return t.t('m.alert.ago.now');
  if (d.inMinutes < 60) return t.t('m.alert.ago.min', {'n': t.number(d.inMinutes)});
  if (d.inHours < 24) return t.t('m.alert.ago.h', {'n': t.number(d.inHours)});
  if (d.inDays == 1) return t.t('m.alert.ago.day');
  if (d.inDays < 7) return t.t('m.alert.ago.days', {'n': t.number(d.inDays)});
  return t.date(at, withTime: false);
}

/// The alert in a few words: "CV sent to HR", "Got the interview?". Types without one use their kind's name.
String notificationHeading(AppNotification n, I18n t) {
  final base = 'm.alert.${n.type}';
  final key = ['$base.${n.toStatus?.wire}', base].where(t.has).firstOrNull;
  // a heading with an amount needs the amount
  return key == null || (t.t(key).contains('{amount}') && n.payload['amount'] == null)
      ? t.t(notificationKind(n.type).$2)
      : t.t(key, n.payload);
}

/// The line under the heading: the job it's about. When there is more to know than the heading says (a reason, our
/// reply, an amount) or no page to open, the whole text.
String notificationLine(AppNotification n, I18n t) {
  final job = n.jobTitle ?? '';
  if (n.type == 'NEW_OPPORTUNITY_MATCH' && n.payload['title'] != null && n.payload['count'] == null) {
    return t.list(['${n.payload['title']}', if (n.payload['company'] != null) '${n.payload['company']}']);
  }
  // the heading already says what to do; the reason is what's new
  if (n.type == 'COMMISSION_PROOF_REJECTED' && '${n.payload['reason'] ?? ''}'.isNotEmpty) return '${n.payload['reason']}';
  final more = n.payload['reason'] != null || n.payload['reply'] != null || n.payload['reference'] != null;
  return job.isEmpty || more || notificationTarget(n) == null ? notificationText(n, t) : job;
}

/// Where a notification's link opens in the app. The payment part of a request is on the request page.
/// A reply to something sent from Settings opens "Your messages" (also alerts from before it carried a link).
String? notificationTarget(AppNotification n) =>
    n.type == 'FEEDBACK_REPLY' ? Paths.myMessages : n.link?.replaceFirst(RegExp(r'/payment$'), '');

/// An icon and a short heading for each kind of notification (the list and the pop-up banner).
(IconData, String) notificationKind(String type) {
  if (type == 'NEW_CHAT_MESSAGE') return (Icons.chat_outlined, 'm.notif.kind.chat');
  if (type == 'NEW_REQUEST') return (Icons.description_outlined, 'm.notif.kind.newRequest');
  if (type == 'INTERVIEW_PREP') return (Icons.event_available_outlined, 'm.notif.kind.request');
  const moreTime = {'STILL_PLANNING_TO_REFER', 'ANY_NEWS_FROM_HR', 'REFERRAL_TIME_EXTENDED', 'HR_WAIT_EXTENDED'};
  if (moreTime.contains(type)) return (Icons.schedule_rounded, 'm.notif.kind.request');
  if (type.startsWith('STATUS_CHECK')) return (Icons.help_outline_rounded, 'm.notif.kind.request');
  if (type == 'INTERVIEW_CONFIRM_NEEDED') return (Icons.event_available_outlined, 'm.notif.kind.request');
  if (type.startsWith('REQUEST_') || type == 'NEW_PROOF') return (Icons.description_outlined, 'm.notif.kind.request');
  if (type.startsWith('PAYMENT') || type.startsWith('PAYOUT') || type.startsWith('COMMISSION')) {
    return (Icons.payments_outlined, 'm.notif.kind.payment');
  }
  if (type.startsWith('NEW_OPPORTUNITY') || type.startsWith('OPPORTUNITY')) return (Icons.work_outline_rounded, 'm.notif.kind.job');
  if (type == 'FEEDBACK_REPLY') return (Icons.support_agent_rounded, 'm.notif.kind.feedback');
  if (type.startsWith('REPORT')) return (Icons.flag_outlined, 'm.notif.kind.report');
  if (type.startsWith('ACCOUNT') || type.startsWith('VERIFICATION') || type.startsWith('LINKEDIN')) {
    return (Icons.verified_user_outlined, 'm.notif.kind.account');
  }
  return (Icons.notifications_none_rounded, 'm.notif.kind.other');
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
      appBar: brandAppBar(title: t.t('m.nav.alerts')),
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
              : ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsetsDirectional.only(top: 4, bottom: 24),
                  itemCount: list.length,
                  itemBuilder: (_, i) =>
                      _NotificationTile(list[i], fresh: !list[i].read || _fresh.contains(list[i].id), onTap: () => _open(list[i])),
                ),
        ),
      ),
    );
  }
}

/// One alert: a round icon (tinted, with a red dot, while new), what happened in a few words, the job, and when.
class _NotificationTile extends ConsumerWidget {
  const _NotificationTile(this.n, {required this.fresh, required this.onTap});

  final AppNotification n;
  final bool fresh;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final c = context.colors;
    final target = notificationTarget(n);
    final line = notificationLine(n, t);
    final icon = n.toStatus == RequestStatus.referred ? Icons.send_outlined : notificationKind(n.type).$1;
    return Semantics(
      button: target != null,
      label: fresh ? t.t('m.notif.new') : null,
      child: PlainRow(
        leading: NewDot(
          show: fresh,
          child: CircleAvatar(
            radius: 24,
            backgroundColor: fresh ? c.brandSoft : c.surface2,
            child: Icon(icon, size: 24, color: fresh ? c.brandSoftInk : c.muted),
          ),
        ),
        title: notificationHeading(n, t),
        subtitle: Text(line, maxLines: 5, overflow: TextOverflow.ellipsis, textDirection: line == n.jobTitle ? textDirOf(line) : null),
        trailing: Text(notificationAgeShort(n.createdAt, t), style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.muted)),
        onTap: target == null ? null : onTap,
      ),
    );
  }
}
