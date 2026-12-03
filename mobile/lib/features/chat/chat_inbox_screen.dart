import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/preferences.dart';
import '../../core/privacy.dart';
import '../../core/realtime.dart';
import '../../core/theme/app_theme.dart';
import '../common/widgets.dart';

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
                  padding: const EdgeInsetsDirectional.all(16),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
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
    final other = c.side == ActorType.referrer ? (r.candidate?.fullName ?? '') : referrerLabel(r.referrer, t);
    final m = c.lastMessage;
    final preview = m == null
        ? t.t('inbox.noMessages')
        : [
            if (m.mine) '${t.t('chat.you')}:',
            if (m.deleted)
              t.t('chat.deleted')
            else if (m.body != null)
              m.body!
            else
              '📎 ${t.t('chat.attachment')}',
          ].join(' ');
    final strong = unread ? const TextStyle(fontWeight: FontWeight.w700) : null;

    return Material(
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(borderRadius: AppRadius.md, side: BorderSide(color: colors.line)),
      child: InkWell(
        borderRadius: AppRadius.md,
        onTap: () => context.push(Paths.requestChat(r.id)),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 12, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.opportunity.title, style: theme.textTheme.titleSmall?.merge(strong)),
                    const SizedBox(height: 2),
                    Text(
                      [if (showSide) t.t('mode.${c.side.wire}'), r.opportunity.companyName, other].where((s) => s.isNotEmpty).join(' · '),
                      style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      preview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(color: unread ? null : colors.muted).merge(strong),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (m != null) Text(t.date(m.createdAt), style: theme.textTheme.labelSmall?.copyWith(color: colors.muted)),
                  const SizedBox(height: 6),
                  if (unread)
                    Badge(label: Text('${c.unread}'), backgroundColor: colors.brand, textColor: colors.brandInk)
                  else
                    StatusChip(r.status),
                ],
              ),
            ],
          ),
        ),
      ),
    );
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
