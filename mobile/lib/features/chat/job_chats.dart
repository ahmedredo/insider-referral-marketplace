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
import '../common/widgets.dart';
import 'chat_screen.dart' show chatWritable;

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
    fallback: Text(
      name.isEmpty ? '?' : name.characters.first,
      style: TextStyle(fontWeight: FontWeight.w700, fontSize: size * .36),
    ),
  );
}

/// The last-message line of a chat: the text, and whether the job seeker is waiting for the referrer's first message.
({String text, bool waiting}) _previewOf(ChatSummary c, I18n t) {
  final asReferrer = c.side == ActorType.referrer;
  final m = c.lastMessage;
  final waiting = m == null && !asReferrer && !c.writable && chatWritable.contains(c.request.status);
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

/// A round brand pill with an unread count.
class UnreadPill extends StatelessWidget {
  const UnreadPill(this.n, {super.key});

  final int n;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      constraints: const BoxConstraints(minWidth: 22),
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(color: colors.brand, borderRadius: BorderRadius.circular(99)),
      child: Text(
        n > 99 ? '99+' : '$n',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: colors.brandInk, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// One conversation: the other person, the last message and when, an unread count. [showJob] adds the job's
/// title under the name; inside a job's own list the request's status shows there instead.
class ConversationTile extends ConsumerWidget {
  const ConversationTile(this.c, {super.key, this.showJob = true, this.onOpen});

  final ChatSummary c;
  final bool showJob;

  /// Runs before the chat opens (e.g. closing the sheet the tile is in).
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final colors = context.colors;
    final r = c.request;
    final unread = c.unread > 0;
    final other = _otherName(c, t);
    final m = c.lastMessage;
    final (:text, :waiting) = _previewOf(c, t);
    final preview = text;
    final sub = showJob
        ? [r.opportunity.title, r.opportunity.companyName].where((s) => s.isNotEmpty).join(' · ')
        : t.t('status.${r.status.wire}');

    return InkWell(
      onTap: () {
        final router = GoRouter.of(context);
        onOpen?.call();
        router.push(Paths.requestChat(r.id));
      },
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 12),
        child: Row(
          children: [
            _avatar(c, t, 48),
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
                          chatWhen(t, m.createdAt),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: unread ? colors.brand : colors.muted,
                            fontWeight: unread ? FontWeight.w700 : null,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 1),
                  Text(
                    sub,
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
                      if (unread) ...[const SizedBox(width: 8), UnreadPill(c.unread)],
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
}

/// A time today, "Yesterday", or a short date.
String chatWhen(I18n t, DateTime at) {
  final d = at.toLocal(), now = DateTime.now();
  bool same(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
  if (same(d, now)) return t.time(d);
  if (same(d, now.subtract(const Duration(days: 1)))) return t.t('m.chat.yesterday');
  return t.date(d, withTime: false);
}

/// Up to three overlapping faces.
class _Faces extends ConsumerWidget {
  const _Faces(this.list);

  final List<ChatSummary> list;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final shown = list.take(3).toList();
    const size = 32.0, step = 22.0;
    return SizedBox(
      width: size + step * (shown.length - 1),
      height: size,
      child: Stack(
        children: [
          for (var i = 0; i < shown.length; i++)
            PositionedDirectional(
              start: i * step,
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: context.colors.surface, width: 2),
                ),
                child: _avatar(shown[i], t, size - 4),
              ),
            ),
        ],
      ),
    );
  }
}

/// The "Conversations" row at the bottom of one of my posts: faces of the people I'm talking to, how many, how
/// many unread. Opens the post's conversations. Before anyone writes it says where chats will show up.
class OfferConversationsRow extends ConsumerWidget {
  const OfferConversationsRow({super.key, required this.offerId, required this.title, required this.company});

  final int offerId;
  final String title, company;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final colors = context.colors;
    final list = ref.watch(chatsForOfferProvider(offerId));
    final unread = list.fold<int>(0, (s, c) => s + c.unread);
    if (list.isEmpty) {
      return Row(
        children: [
          Icon(Icons.forum_outlined, size: 18, color: colors.muted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(t.t('m.jc.none'), style: theme.textTheme.bodySmall?.copyWith(color: colors.muted)),
          ),
        ],
      );
    }
    return Material(
      color: unread > 0 ? colors.brand.withValues(alpha: .07) : colors.mutedSoft.withValues(alpha: .5),
      borderRadius: AppRadius.md,
      child: InkWell(
        borderRadius: AppRadius.md,
        onTap: () => showOfferConversations(context, offerId: offerId, title: title, company: company),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 8, 10),
          child: Row(
            children: [
              _Faces(list),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.t('m.jc.title'), style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    Text(
                      [
                        t.t(list.length == 1 ? 'm.jc.countOne' : 'm.jc.count', {'n': t.number(list.length)}),
                        if (unread > 0) t.t('inbox.unread', {'n': t.number(unread)}),
                      ].join(' · '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: unread > 0 ? colors.brand : colors.muted,
                        fontWeight: unread > 0 ? FontWeight.w600 : null,
                      ),
                    ),
                  ],
                ),
              ),
              if (unread > 0) UnreadPill(unread),
              Icon(Icons.chevron_right_rounded, color: colors.muted),
            ],
          ),
        ),
      ),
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
          padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t.t('m.jc.title'), style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(
                [title, company].where((s) => s.isNotEmpty).join(' · '),
                style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: colors.line),
        Expanded(
          child: list.isEmpty
              ? ListView(
                  controller: scroll,
                  children: [
                    const SizedBox(height: 32),
                    MessageView(icon: Icons.forum_outlined, text: t.t('m.jc.none')),
                  ],
                )
              : ListView.separated(
                  controller: scroll,
                  padding: const EdgeInsetsDirectional.only(bottom: 24),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => Divider(height: 1, indent: 76, color: colors.line),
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
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final list = ref.watch(chatsForJobProvider(opportunityId));
    if (list.isEmpty) return const SizedBox.shrink();
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 0),
            child: Row(
              children: [
                Icon(Icons.forum_outlined, size: 18, color: context.colors.brand),
                const SizedBox(width: 8),
                Text(t.t('m.jc.yourChat'), style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          for (final c in list) ConversationTile(c, showJob: false),
        ],
      ),
    );
  }
}

/// The chat button on a request card: filled with "N new" when there are unread messages, "Chat" once someone
/// wrote, "Message" when the chat is open and empty and I may write first; nothing otherwise. Opens the chat.
class RequestChatChip extends ConsumerWidget {
  const RequestChatChip({super.key, required this.requestId});

  final int requestId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final c = ref.watch(chatForRequestProvider(requestId));
    if (c == null) return const SizedBox.shrink();
    final colors = context.colors;
    final unread = c.unread > 0;
    final String label;
    if (unread) {
      label = t.t('m.req.chatNew', {'n': c.unread > 99 ? '99+' : t.number(c.unread)});
    } else if (c.lastMessage != null) {
      label = t.t('m.req.chat');
    } else if (c.writable) {
      label = t.t('m.req.message');
    } else {
      return const SizedBox.shrink();
    }
    final fg = unread ? colors.brandInk : colors.text;
    return Material(
      color: unread ? colors.brand : Colors.transparent,
      shape: StadiumBorder(side: BorderSide(color: unread ? colors.brand : colors.lineStrong)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () => context.push(Paths.requestChat(requestId)),
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(unread ? Icons.chat_bubble_rounded : Icons.chat_bubble_outline_rounded, size: 15, color: fg),
              const SizedBox(width: 6),
              Text(
                label,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(color: fg, fontWeight: unread ? FontWeight.w700 : FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The chat icon in the top bar of "My posts" (referring) and "My applications" (job hunting): a red badge with
/// how many messages I haven't read yet, across all of this mode's chats. Opens all of them; each says who it's
/// with and which job it's about, and opens the chat.
class ChatsAction extends ConsumerWidget {
  const ChatsAction({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final colors = context.colors;
    final list = ref.watch(chatsProvider).valueOrNull ?? const <ChatSummary>[];
    final unread = list.fold<int>(0, (s, c) => s + c.unread);
    return IconButton(
      tooltip: t.t('m.chats.tooltip'),
      onPressed: () => showAllConversations(context),
      icon: Badge(
        isLabelVisible: unread > 0,
        backgroundColor: colors.bad,
        textColor: Colors.white,
        label: Text(unread > 99 ? '99+' : '$unread'),
        child: Icon(
          unread > 0 ? Icons.forum_rounded : Icons.forum_outlined,
          color: unread > 0 ? colors.brand : null,
          semanticLabel: [
            t.t('m.chats.tooltip'),
            if (unread > 0) t.t('inbox.unread', {'n': t.number(unread)}),
          ].join(', '),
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
    final colors = context.colors;
    final referring = ref.watch(appModeProvider) == AppMode.referring;
    final async = ref.watch(chatsProvider);
    final list = async.valueOrNull ?? const <ChatSummary>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 16),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: colors.brandSoft, borderRadius: AppRadius.md),
                child: Icon(Icons.forum_outlined, color: colors.brand),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.t(referring ? 'm.chats.referrer' : 'm.chats.seeker'),
                      style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      t.t(referring ? 'm.chats.referrerText' : 'm.chats.seekerText'),
                      style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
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
              : ListView.separated(
                  controller: scroll,
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 24),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  // the sheet closes so the chat opens on the page underneath
                  itemBuilder: (_, i) => ChatCard(list[i], onOpen: () => Navigator.of(context).pop()),
                ),
        ),
      ],
    );
  }
}

/// One chat as a card in the "Your chats" list: the other person, the job, the last message and when, and an
/// unread count. Unread chats get a brand stripe on the leading edge.
class ChatCard extends ConsumerWidget {
  const ChatCard(this.c, {super.key, this.onOpen});

  final ChatSummary c;

  /// Runs before the chat opens (e.g. closing the sheet the card is in).
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final colors = context.colors;
    final unread = c.unread > 0;
    final m = c.lastMessage;
    final (:text, :waiting) = _previewOf(c, t);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          final router = GoRouter.of(context);
          onOpen?.call();
          router.push(Paths.requestChat(c.request.id));
        },
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 4, color: unread ? colors.brand : Colors.transparent),
              Expanded(
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(12, 14, 8, 14),
                  child: Row(
                    children: [
                      _avatar(c, t, 52),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _otherName(c, t),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: unread ? FontWeight.w800 : FontWeight.w700),
                                  ),
                                ),
                                if (m != null)
                                  Text(
                                    chatWhen(t, m.createdAt),
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: unread ? colors.brand : colors.muted,
                                      fontWeight: unread ? FontWeight.w700 : null,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                Icon(Icons.work_outline_rounded, size: 15, color: colors.muted),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    c.request.opportunity.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelMedium?.copyWith(color: colors.muted),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Row(
                              children: [
                                if (waiting) ...[Icon(Icons.lock_clock_outlined, size: 15, color: colors.muted), const SizedBox(width: 4)],
                                if (m != null && m.mine && !m.deleted) ...[
                                  Icon(
                                    m.seen ? Icons.done_all_rounded : Icons.done_rounded,
                                    size: 15,
                                    color: m.seen ? colors.brand : colors.muted,
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Expanded(
                                  child: Text(
                                    text,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: unread ? colors.text : colors.muted,
                                      fontWeight: unread ? FontWeight.w600 : null,
                                      fontStyle: m == null ? FontStyle.italic : null,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (unread) ...[const SizedBox(width: 8), UnreadPill(c.unread)],
                      Icon(Icons.chevron_right_rounded, color: colors.muted),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
