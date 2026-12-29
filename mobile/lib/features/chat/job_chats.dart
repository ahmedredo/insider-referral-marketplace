import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/app_mode.dart';
import '../../core/auth/session.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../../core/privacy.dart';
import '../../core/realtime.dart';
import '../../core/theme/app_theme.dart';
import '../common/simple.dart';
import '../common/widgets.dart';
import 'chat_screen.dart' show chatLive;

/// Chats live inside the jobs they're about: a referrer opens the conversations of one of their posts from that
/// post, a job seeker opens theirs from the job and from their request. Each mode keeps its own chats: in
/// job-hunting mode only the conversations where I'm the job seeker load, in referring mode only those where I
/// refer (the server filters with `as`).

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

/// The conversations of the current mode, newest activity first, with unread counts.
final chatsProvider = FutureProvider.autoDispose<List<ChatSummary>>((ref) {
  if (ref.watch(meProvider) == null) return const <ChatSummary>[];
  _refreshOnChatActivity(ref);
  return ref.watch(apiProvider).listChats(as: ref.watch(appModeProvider).role);
});

/// Unread chat messages in the current mode, for the tab badge; 0 when signed out or it can't be loaded.
final chatUnreadProvider = FutureProvider.autoDispose<int>((ref) async {
  if (ref.watch(meProvider) == null) return 0;
  _refreshOnChatActivity(ref);
  try {
    return await ref.watch(apiProvider).chatUnreadCount(as: ref.watch(appModeProvider).role);
  } catch (_) {
    return 0;
  }
});

/// The conversation of one request in the current mode, if there is one.
final chatForRequestProvider = Provider.autoDispose.family<ChatSummary?, int>((ref, requestId) {
  final list = ref.watch(chatsProvider).valueOrNull ?? const <ChatSummary>[];
  return list.where((c) => c.request.id == requestId).firstOrNull;
});

/// The conversations on one of my posts (referring mode).
final chatsForOfferProvider = Provider.autoDispose.family<List<ChatSummary>, int>((ref, offerId) {
  final list = ref.watch(chatsProvider).valueOrNull ?? const <ChatSummary>[];
  return [
    for (final c in list)
      if (c.request.offerId == offerId) c,
  ];
});

/// My conversations about one job (job-hunting mode): usually one, with the referrer I asked.
final chatsForJobProvider = Provider.autoDispose.family<List<ChatSummary>, int>((ref, opportunityId) {
  final list = ref.watch(chatsProvider).valueOrNull ?? const <ChatSummary>[];
  return [
    for (final c in list)
      if (c.request.opportunity.id == opportunityId) c,
  ];
});

String _otherName(ChatSummary c, I18n t) =>
    c.side == ActorType.referrer ? (c.request.candidate?.fullName ?? t.t('actor.CANDIDATE')) : referrerLabel(c.request.referrer, t);

int? _otherPhoto(ChatSummary c) => c.side == ActorType.referrer ? c.request.candidate?.photoFileId : c.request.referrer.photoFileId;

Widget _avatar(ChatSummary c, I18n t, double size) {
  final name = _otherName(c, t);
  return FileAvatar(
    fileId: _otherPhoto(c),
    size: size,
    label: name,
    fallback: Initial(name, size: size * .36),
  );
}

/// The last-message line of a chat: the text, and whether the job seeker is waiting for the referrer's first message.
({String text, bool waiting}) _previewOf(ChatSummary c, I18n t) {
  final asReferrer = c.side == ActorType.referrer;
  final m = c.lastMessage;
  final waiting = m == null && !asReferrer && !c.writable && chatLive(c.request);
  final text = waiting
      ? t.t('m.chat.waitingShort')
      : m == null
      ? t.t(asReferrer ? 'm.chat.sayHi' : 'inbox.noMessages')
      : [
          if (m.mine) '${t.t('chat.you')}:',
          if (m.deleted) t.t('chat.deleted') else if (m.body != null) m.body! else '📎 ${t.t('chat.attachment')}',
        ].join(' ');
  return (text: text, waiting: waiting);
}

/// One conversation: the other person, the last message and when; a dot when it's unread. [showJob] adds the job's
/// title under the name; inside a job's own list the request's status shows there instead.
class ConversationTile extends ConsumerWidget {
  const ConversationTile(this.c, {super.key, this.showJob = true, this.onOpen, this.inset = pagePadding});

  final ChatSummary c;
  final bool showJob;
  final double inset;

  /// Runs before the chat opens (e.g. closing the sheet the tile is in).
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final colors = context.colors;
    final r = c.request;
    final unread = c.unread > 0;
    final m = c.lastMessage;
    final (:text, :waiting) = _previewOf(c, t);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: colors.muted);
    return Semantics(
      label: unread ? t.t('inbox.unread', {'n': t.number(c.unread)}) : null,
      child: PlainRow(
        padding: EdgeInsetsDirectional.symmetric(horizontal: inset, vertical: 14),
        leading: NewDot(show: unread, child: _avatar(c, t, 48)),
        title: _otherName(c, t),
        titleLines: 1,
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(showJob ? r.opportunity.title : t.t('status.${r.status.wire}'), maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 2),
            Row(
              children: [
                if (waiting) ...[Icon(Icons.lock_clock_outlined, size: 16, color: colors.muted), const SizedBox(width: 4)],
                Expanded(
                  child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: unread ? theme.textTheme.labelLarge : muted),
                ),
              ],
            ),
          ],
        ),
        trailing: m == null ? null : Text(chatWhen(t, m.createdAt), style: theme.textTheme.bodySmall),
        onTap: () {
          final router = GoRouter.of(context);
          onOpen?.call();
          router.push(Paths.requestChat(r.id));
        },
      ),
    );
  }
}

/// A time today, "Yesterday", or a short date.
String chatWhen(I18n t, DateTime at) {
  final d = at.toLocal(), now = DateTime.now();
  bool same(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
  if (same(d, now)) return t.time(d);
  if (same(d, now.subtract(const Duration(days: 1)))) return t.t('m.chat.yesterday');
  return t.date(d, withTime: false);
}

/// On one of my posts: a chat button that opens the post's conversations, with a dot while some are unread. Nothing
/// before anyone writes.
class OfferChatsButton extends ConsumerWidget {
  const OfferChatsButton({super.key, required this.offerId, required this.title, required this.company});

  final int offerId;
  final String title, company;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final list = ref.watch(chatsForOfferProvider(offerId));
    if (list.isEmpty) return const SizedBox.shrink();
    final unread = list.fold<int>(0, (s, c) => s + c.unread);
    return IconButton(
      tooltip: t.list([t.t('m.jc.title'), if (unread > 0) t.t('inbox.unread', {'n': t.number(unread)})]),
      icon: NewDot(show: unread > 0, offset: 3, child: Icon(Icons.chat_outlined, color: context.colors.brand)),
      onPressed: () => showOfferConversations(context, offerId: offerId, title: title, company: company),
    );
  }
}

/// The conversations on one of my posts, in a sheet over the post list.
Future<void> showOfferConversations(BuildContext context, {required int offerId, required String title, required String company}) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .6,
        minChildSize: .4,
        maxChildSize: .92,
        builder: (_, scroll) => _OfferConversationsSheet(offerId: offerId, title: title, company: company, scroll: scroll),
      ),
    );

class _OfferConversationsSheet extends ConsumerWidget {
  const _OfferConversationsSheet({required this.offerId, required this.title, required this.company, required this.scroll});

  final int offerId;
  final String title, company;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final colors = context.colors;
    final list = ref.watch(chatsForOfferProvider(offerId));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 0, pagePadding, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t.t('m.jc.title'), style: theme.textTheme.titleLarge),
              const SizedBox(height: 2),
              Text(
                t.list([title, company]),
                style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
              ),
            ],
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? ListView(
                  controller: scroll,
                  children: [
                    const SizedBox(height: 32),
                    MessageView(icon: Icons.forum_outlined, text: t.t('m.jc.none')),
                  ],
                )
              : ListView.builder(
                  controller: scroll,
                  padding: const EdgeInsetsDirectional.only(bottom: 24),
                  itemCount: list.length,
                  itemBuilder: (_, i) => ConversationTile(list[i], showJob: false),
                ),
        ),
      ],
    );
  }
}

/// On a job's page in job-hunting mode: my conversation(s) with the referrer(s) I asked about this job.
class JobConversationsCard extends ConsumerWidget {
  const JobConversationsCard({super.key, required this.opportunityId});

  final int opportunityId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(chatsForJobProvider(opportunityId));
    if (list.isEmpty) return const SizedBox.shrink();
    return Semantics(
      label: ref.watch(i18nProvider).t('m.jc.yourChat'),
      container: true,
      child: Material(
        color: context.colors.surface2,
        borderRadius: AppRadius.lg,
        clipBehavior: Clip.antiAlias,
        child: Column(children: [for (final c in list) ConversationTile(c, showJob: false, inset: 18)]),
      ),
    );
  }
}

/// On a request in a list: a chat button with a dot while there are messages I haven't read; nothing otherwise
/// (the chat is always on the request's page).
class UnreadChatButton extends ConsumerWidget {
  const UnreadChatButton({super.key, required this.requestId});

  final int requestId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final n = ref.watch(chatForRequestProvider(requestId))?.unread ?? 0;
    if (n == 0) return const SizedBox.shrink();
    return IconButton(
      tooltip: t.t('m.req.chatNew', {'n': n > 99 ? '99+' : t.number(n)}),
      icon: NewDot(show: true, offset: 3, child: Icon(Icons.chat_outlined, color: context.colors.brand)),
      onPressed: () => context.push(Paths.requestChat(requestId)),
    );
  }
}

/// The chat icon in the top bar of "My posts" (referring) and "Requests" (job hunting): a red dot while there are
/// messages I haven't read yet in this mode's chats. Opens all of them; each says who it's
/// with and which job it's about, and opens the chat.
class ChatsAction extends ConsumerWidget {
  const ChatsAction({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final list = ref.watch(chatsProvider).valueOrNull ?? const <ChatSummary>[];
    final unread = list.fold<int>(0, (s, c) => s + c.unread);
    return IconButton(
      tooltip: t.t('m.chats.tooltip'),
      onPressed: () => showAllConversations(context),
      icon: NewDot(
        show: unread > 0,
        offset: 3,
        child: Icon(
          Icons.chat_outlined,
          semanticLabel: [t.t('m.chats.tooltip'), if (unread > 0) t.t('inbox.unread', {'n': t.number(unread)})].join(', '),
        ),
      ),
    );
  }
}

/// All the chats of the current mode, newest first, in a sheet.
Future<void> showAllConversations(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: .7,
    minChildSize: .4,
    maxChildSize: .92,
    builder: (_, scroll) => _AllConversationsSheet(scroll: scroll),
  ),
);

class _AllConversationsSheet extends ConsumerWidget {
  const _AllConversationsSheet({required this.scroll});

  final ScrollController scroll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final referring = ref.watch(appModeProvider) == AppMode.referring;
    final async = ref.watch(chatsProvider);
    final list = async.valueOrNull ?? const <ChatSummary>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 0, pagePadding, 8),
          child: Text(t.t(referring ? 'm.chats.referrer' : 'm.chats.seeker'), style: theme.textTheme.titleLarge),
        ),
        Expanded(
          child: async.isLoading && list.isEmpty
              ? const SkeletonList(count: 3, cardHeight: 64)
              : list.isEmpty
              ? ListView(
                  controller: scroll,
                  children: [
                    const SizedBox(height: 32),
                    MessageView(icon: Icons.forum_outlined, text: t.t(referring ? 'm.chats.noneReferrer' : 'm.chats.none')),
                  ],
                )
              : ListView.builder(
                  controller: scroll,
                  padding: const EdgeInsetsDirectional.only(bottom: 24),
                  itemCount: list.length,
                  // the sheet closes so the chat opens on the page underneath
                  itemBuilder: (_, i) => ConversationTile(list[i], onOpen: () => Navigator.of(context).pop()),
                ),
        ),
      ],
    );
  }
}
