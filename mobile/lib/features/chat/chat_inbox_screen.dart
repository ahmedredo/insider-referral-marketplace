import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../../core/privacy.dart';
import '../../core/realtime.dart';
import '../../core/theme/app_theme.dart';
import '../common/widgets.dart';
import 'chat_screen.dart' show chatWritable;

/// Loads again whenever a chat message or read mark arrives (here or over the live connection), on reconnect,
/// and every 30 seconds while shown, like the website.
void _refreshOnChatActivity(Ref ref) {
  final rt = ref.watch(realtimeProvider);
  final subs = <StreamSubscription<dynamic>>[
    rt.chat.listen((_) => ref.invalidateSelf()),
    rt.reads.listen((_) => ref.invalidateSelf()),
    rt.readLocally.listen((_) => ref.invalidateSelf()),
    rt.reconnected.listen((_) => ref.invalidateSelf()),
  ];
  final poll = Timer(const Duration(seconds: 30), ref.invalidateSelf);
  ref.onDispose(() {
    poll.cancel();
    for (final s in subs) {
      s.cancel();
    }
  });
}

/// Every conversation, newest activity first, with unread counts.
final chatsProvider = FutureProvider.autoDispose<List<ChatSummary>>((ref) {
  _refreshOnChatActivity(ref);
  return ref.watch(apiProvider).listChats();
});

/// Unread chat messages over all conversations, for the badges; 0 when signed out or it can't be loaded.
final chatUnreadProvider = FutureProvider.autoDispose<int>((ref) async {
  if (ref.watch(meProvider) == null) return 0;
  _refreshOnChatActivity(ref);
  try {
    return await ref.watch(apiProvider).chatUnreadCount();
  } catch (_) {
    return 0;
  }
});

/// "Messages": all chats in one list (the website's chat inbox).
class ChatInboxScreen extends ConsumerWidget {
  const ChatInboxScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final me = ref.watch(meProvider);
    final both = (me?.holds(Role.candidate) ?? false) && (me?.holds(Role.referrer) ?? false);
    final async = ref.watch(chatsProvider);

    Future<void> refresh() async {
      ref.invalidate(chatsProvider);
      await ref.read(chatsProvider.future);
    }

    return Scaffold(
      appBar: AppBar(title: Text(t.t('inbox.title'))),
      body: async.when(
        skipLoadingOnRefresh: true,
        loading: () => const SkeletonList(cardHeight: 80),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(chatsProvider)),
        data: (list) => RefreshIndicator(
          onRefresh: refresh,
          child: list.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [const SizedBox(height: 48), MessageView(icon: Icons.forum_outlined, text: t.t('inbox.empty'))],
                )
              : ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsetsDirectional.symmetric(vertical: 4),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => Divider(height: 1, indent: 80, color: context.colors.line),
                  itemBuilder: (_, i) => _ConversationTile(list[i], showSide: both),
                ),
        ),
      ),
    );
  }
}

class _ConversationTile extends ConsumerWidget {
  const _ConversationTile(this.c, {required this.showSide});

  final ChatSummary c;
  final bool showSide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final colors = context.colors;
    final r = c.request;
    final unread = c.unread > 0;
    final asReferrer = c.side == ActorType.referrer;
    final other = asReferrer ? (r.candidate?.fullName ?? t.t('actor.CANDIDATE')) : referrerLabel(r.referrer, t);
    final photo = asReferrer ? r.candidate?.photoFileId : r.referrer.photoFileId;
    final m = c.lastMessage;
    // the job seeker waits for the referrer's first message
    final waiting = m == null && !asReferrer && !c.writable && chatWritable.contains(r.status);
    final preview = waiting
        ? t.t('m.chat.waitingShort')
        : m == null
        ? t.t(asReferrer ? 'm.chat.sayHi' : 'inbox.noMessages')
        : [
            if (m.mine) '${t.t('chat.you')}:',
            if (m.deleted)
              t.t('chat.deleted')
            else if (m.body != null)
              m.body!
            else
              '📎 ${t.t('chat.attachment')}',
          ].join(' ');

    return InkWell(
      onTap: () => context.push(Paths.requestChat(r.id)),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 12),
        child: Row(
          children: [
            FileAvatar(
              fileId: photo,
              size: 52,
              label: other,
              fallback: Text(other.isEmpty ? '?' : other.characters.first, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          other,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(fontWeight: unread ? FontWeight.w800 : FontWeight.w600),
                        ),
                      ),
                      if (m != null)
                        Text(
                          _when(t, m.createdAt),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: unread ? colors.brand : colors.muted,
                            fontWeight: unread ? FontWeight.w700 : null,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 1),
                  Text(
                    [if (showSide) t.t('mode.${c.side.wire}'), r.opportunity.title, r.opportunity.companyName].where((s) => s.isNotEmpty).join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(color: colors.muted),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      if (waiting) ...[Icon(Icons.lock_clock_outlined, size: 15, color: colors.muted), const SizedBox(width: 4)],
                      if (m != null && m.mine && !m.deleted) ...[
                        Icon(m.seen ? Icons.done_all_rounded : Icons.done_rounded, size: 15, color: m.seen ? colors.brand : colors.muted),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: unread ? colors.text : colors.muted,
                            fontWeight: unread ? FontWeight.w600 : null,
                            fontStyle: m == null ? FontStyle.italic : null,
                          ),
                        ),
                      ),
                      if (unread) ...[
                        const SizedBox(width: 8),
                        Container(
                          constraints: const BoxConstraints(minWidth: 22),
                          padding: const EdgeInsetsDirectional.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(color: colors.brand, borderRadius: BorderRadius.circular(99)),
                          child: Text(
                            c.unread > 99 ? '99+' : '${c.unread}',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.labelSmall?.copyWith(color: colors.brandInk, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A time today, "Yesterday", or a short date.
  static String _when(I18n t, DateTime at) {
    final d = at.toLocal(), now = DateTime.now();
    bool same(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
    if (same(d, now)) return t.time(d);
    if (same(d, now.subtract(const Duration(days: 1)))) return t.t('m.chat.yesterday');
    return t.date(d, withTime: false);
  }
}

/// The app bar button that opens the chat inbox, with the unread count.
class ChatInboxButton extends ConsumerWidget {
  const ChatInboxButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final unread = ref.watch(chatUnreadProvider).valueOrNull ?? 0;
    const icon = Icon(Icons.forum_outlined);
    return IconButton(
      tooltip: unread > 0 ? '${t.t('nav.chats')} · ${t.t('inbox.unread', {'n': unread})}' : t.t('nav.chats'),
      onPressed: () => context.push(Paths.chats),
      icon: unread > 0 ? Badge(label: Text(unread > 99 ? '99+' : '$unread'), child: icon) : icon,
    );
  }
}
