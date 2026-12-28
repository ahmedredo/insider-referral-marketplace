import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/models.dart';
import '../../core/app_mode.dart';
import '../../core/auth/session.dart';
import '../../core/catalog.dart';
import '../../core/files.dart';
import '../../core/preferences.dart';
import '../../core/privacy.dart';
import '../../core/realtime.dart';
import '../../core/theme/app_theme.dart';
import '../common/sheets.dart';
import '../common/widgets.dart';
import '../requests/request_detail_screen.dart';
import 'job_chats.dart';

/// The chat can be written in while the request is in one of these; afterwards it is read-only.
const chatWritable = {
  RequestStatus.underReview,
  RequestStatus.accepted,
  RequestStatus.referred,
  RequestStatus.interviewScheduled,
  RequestStatus.paid,
};

/// The chat of [r] can be written in now: a live request, or a completed one in the days after it completed.
bool chatLive(RequestView r) =>
    chatWritable.contains(r.status) || (r.chatOpenUntil != null && DateTime.now().isBefore(r.chatOpenUntil!));

/// Messages can be edited for this long after sending (same rule as the server).
const chatEditWindow = Duration(minutes: 15);

/// The 1:1 chat of a request, like the website's chat panel: messages arrive live (with a slow refresh as a
/// fallback), "Seen" on my messages, read marks while the chat is on screen, "typing…", attachments, and
/// editing (15 minutes) or deleting my own messages (long-press a message).
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.requestId, this.embedded = false});

  final int requestId;

  /// Shown beside the request on a laptop (web app): no back arrow, the request page is right there.
  final bool embedded;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> with WidgetsBindingObserver {
  final _text = TextEditingController();
  final _subs = <StreamSubscription<dynamic>>[];
  List<ChatMessage>? _messages;
  Object? _loadError;
  bool _busy = false;
  ActorType? _typing;
  Timer? _typingTimer, _poll, _readDebounce;
  DateTime _lastTypingSent = DateTime.fromMillisecondsSinceEpoch(0);
  int _lastMarked = 0;
  late final Realtime _rt;

  int get _id => widget.requestId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _rt = ref.read(realtimeProvider);
    _subs.addAll([
      _rt.chat.where((m) => m.requestId == _id).listen((m) {
        _upsert([m]);
        // the referrer's first message opens the chat for the job seeker: the request page should know too
        if (m.senderRole == ActorType.referrer && !(ref.read(requestDetailProvider(_id)).valueOrNull?.chatStarted ?? true)) {
          ref.invalidate(requestDetailProvider(_id));
        }
        if (!m.mine) {
          // replying means they've read everything before it (the server records it the same way)
          setState(() {
            _typing = null;
            _messages = [for (final x in _messages ?? const <ChatMessage>[]) x.mine && x.id < m.id && !x.seen ? x.withSeen() : x];
          });
          _markRead();
        }
      }),
      // the other party read my messages
      _rt.reads.where((r) => r.requestId == _id).listen((r) {
        setState(() => _messages = [for (final m in _messages ?? const <ChatMessage>[]) m.mine && m.id <= r.lastReadId ? m.withSeen() : m]);
      }),
      // "typing…" for a few seconds after each signal
      _rt.typing.where((s) => s.requestId == _id).listen((s) {
        setState(() => _typing = s.role);
        _typingTimer?.cancel();
        _typingTimer = Timer(const Duration(seconds: 5), () {
          if (mounted) setState(() => _typing = null);
        });
      }),
      _rt.reconnected.listen((_) => _refresh()),
    ]);
    _poll = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final s in _subs) {
      s.cancel();
    }
    _typingTimer?.cancel();
    _poll?.cancel();
    _readDebounce?.cancel();
    _text.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  /// Re-reads the whole conversation: picks up anything missed, including edits, deletes and "seen".
  Future<void> _refresh() async {
    try {
      final list = await ref.read(apiProvider).listChat(_id);
      if (!mounted) return;
      setState(() {
        _messages = list;
        _loadError = null;
      });
      _markRead();
    } catch (e) {
      if (mounted && _messages == null) setState(() => _loadError = e);
    }
  }

  /// Adds new messages and replaces changed ones (edits, deletes), keeping "seen" if a receipt already came.
  void _upsert(List<ChatMessage> list) {
    final byId = {for (final m in _messages ?? const <ChatMessage>[]) m.id: m};
    for (final m in list) {
      final old = byId[m.id];
      byId[m.id] = old != null && old.seen && !m.seen ? m.withSeen() : m;
    }
    setState(() => _messages = byId.values.toList()..sort((a, b) => a.id.compareTo(b.id)));
  }

  /// Read marks only while the chat is on screen in the foreground.
  void _markRead() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    final upTo = (_messages ?? const <ChatMessage>[]).lastWhere((m) => !m.mine, orElse: () => _none).id;
    if (upTo <= _lastMarked) return;
    _readDebounce?.cancel();
    _readDebounce = Timer(const Duration(milliseconds: 400), () async {
      if (upTo <= _lastMarked) return;
      _lastMarked = upTo;
      try {
        await ref.read(apiProvider).markChatRead(_id, upTo);
        _rt.markedReadLocally(_id);
        ref.invalidate(chatUnreadProvider);
      } catch (_) {
        _lastMarked = 0;
      }
    });
  }

  void _onTyped(String _) {
    final now = DateTime.now();
    if (now.difference(_lastTypingSent) < const Duration(seconds: 3)) return;
    _lastTypingSent = now;
    _rt.sendTyping(_id);
  }

  Future<void> _guard(Future<void> Function() call) async {
    final t = ref.read(i18nProvider);
    setState(() => _busy = true);
    try {
      await call();
    } catch (e) {
      if (mounted) showToast(context, t.error(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty) return;
    await _guard(() async {
      final m = await ref.read(apiProvider).sendChat(_id, body: body);
      _text.clear();
      _upsert([m]);
    });
  }

  Future<void> _attach() async {
    final file = await ref.read(filePickingProvider).pickProof();
    if (file == null) return;
    await _guard(() async {
      final api = ref.read(apiProvider);
      final f = await uploadProof(api, file, purpose: FilePurpose.chatAttachment);
      _upsert([await api.sendChat(_id, attachmentFileId: f.id)]);
    });
  }

  /// Long-press: copy the text; on my own messages (while the chat is open) edit within 15 minutes, or delete.
  Future<void> _actions(ChatMessage m, bool canWrite) async {
    if (m.deleted) return;
    final t = ref.read(i18nProvider);
    final own = m.mine && canWrite;
    final editable = own && m.body != null && DateTime.now().difference(m.createdAt.toLocal()) < chatEditWindow;
    final options = [
      if (m.body != null) ('copy', t.t('m.common.copy')),
      if (editable) ('edit', t.t('chat.edit')),
      if (own) ('delete', t.t('chat.delete')),
    ];
    if (options.isEmpty) return;
    final choice = await showChoiceSheet<String>(context, title: t.t('chat.title'), options: options);
    if (!mounted) return;
    if (choice == 'copy') {
      await Clipboard.setData(ClipboardData(text: m.body!));
      if (mounted) showToast(context, t.t('m.common.copied'), icon: Icons.content_copy_rounded);
      return;
    }
    if (choice == 'edit') return _edit(m);
    if (choice == 'delete') {
      final ok = await confirmSheet(
        context,
        title: t.t('chat.delete'),
        text: t.t('m.chat.deleteQuestion'),
        confirmLabel: t.t('chat.delete'),
        cancelLabel: t.t('common.cancel'),
        destructive: true,
      );
      if (ok) await _guard(() async => _upsert([await ref.read(apiProvider).deleteChat(_id, m.id)]));
    }
  }

  Future<void> _edit(ChatMessage m) async {
    final body = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => _EditSheet(initial: m.body ?? ''),
    );
    if (body == null || body.trim().isEmpty || body.trim() == m.body) return;
    await _guard(() async => _upsert([await ref.read(apiProvider).editChat(_id, m.id, body.trim())]));
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final req = ref.watch(requestDetailProvider(_id)).valueOrNull;
    final list = _messages;
    final asReferrer = req?.viewedAsReferrer ?? false;
    // the referrer writes first; a message from them arriving live unlocks the job seeker's box right away
    final referrerWrote = (req?.chatStarted ?? false) || (list ?? const <ChatMessage>[]).any((m) => m.senderRole == ActorType.referrer);
    final live = req != null && chatLive(req);
    final canWrite = live && (asReferrer || referrerWrote);
    final otherName = req == null
        ? ''
        : asReferrer
        ? (req.candidate?.fullName ?? t.t('actor.CANDIDATE'))
        : referrerLabel(req.referrer, t);
    final otherPhoto = req == null ? null : (asReferrer ? req.candidate?.photoFileId : req.referrer.photoFileId);
    // each mode keeps its own chats: one from the other side (an old link, a notification) asks to switch first
    final mode = ref.watch(appModeProvider);
    if (req != null && req.viewerSide != null && req.viewerSide != mode.role.wire) {
      return OtherSideChat(belongsTo: asReferrer ? AppMode.referring : AppMode.seeking, otherName: otherName, job: req.opportunity.title);
    }

    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embedded,
        titleSpacing: widget.embedded ? 16 : 0,
        title: Row(
          children: [
            FileAvatar(
              fileId: otherPhoto,
              size: 36,
              label: otherName,
              fallback: Text(otherName.isEmpty ? '?' : otherName.characters.first, style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(otherName.isEmpty ? t.t('chat.title') : otherName, style: theme.textTheme.titleMedium, overflow: TextOverflow.ellipsis),
                  if (req != null)
                    Text(
                      _typing != null
                          ? t.t('m.chat.typingShort')
                          : t.dots([req.opportunity.title, req.opportunity.companyName]),
                      style: theme.textTheme.bodySmall?.copyWith(color: _typing != null ? c.brand : c.muted),
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: list == null
                  ? (_loadError != null ? ErrorView(error: _loadError!, onRetry: _refresh) : const SkeletonList(cardHeight: 56))
                  : list.isEmpty
                  ? _EmptyChat(asReferrer: asReferrer, canWrite: canWrite, live: live, name: otherName)
                  : ListView.builder(
                      reverse: true, // newest at the bottom, and the list starts there
                      padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 8),
                      itemCount: list.length + 1,
                      itemBuilder: (_, i) {
                        if (i == list.length) return const _MaskNote(); // top of the conversation
                        final idx = list.length - 1 - i;
                        final m = list[idx];
                        final prev = idx > 0 ? list[idx - 1] : null;
                        final next = idx < list.length - 1 ? list[idx + 1] : null;
                        final newDay = prev == null || !_sameDay(prev.createdAt, m.createdAt);
                        // consecutive messages from one sender stick together; the last of a run gets the tail
                        final firstOfRun = newDay || prev.senderRole != m.senderRole || prev.mine != m.mine;
                        final lastOfRun =
                            next == null || next.senderRole != m.senderRole || next.mine != m.mine || !_sameDay(next.createdAt, m.createdAt);
                        return Column(
                          children: [
                            if (newDay) _DaySeparator(m.createdAt),
                            _Bubble(m, firstOfRun: firstOfRun, lastOfRun: lastOfRun, onLongPress: () => _actions(m, canWrite)),
                          ],
                        );
                      },
                    ),
            ),
            if (_typing != null) const _TypingBubble(),
            if (req == null)
              const SizedBox.shrink()
            else if (canWrite)
              _Composer(controller: _text, busy: _busy, onChanged: _onTyped, onSend: _send, onAttach: _attach)
            else
              _LockedBar(text: !live ? t.t('m.chat.ended') : t.t('m.chat.waitingForName', {'name': otherName})),
          ],
        ),
      ),
    );
  }
}

bool _sameDay(DateTime a, DateTime b) {
  final x = a.toLocal(), y = b.toLocal();
  return x.year == y.year && x.month == y.month && x.day == y.day;
}

final _none = ChatMessage(id: 0, requestId: 0, senderRole: ActorType.system, mine: false, createdAt: DateTime.utc(1970));

/// "Phone numbers and emails are hidden", once, at the top of the conversation.
class _MaskNote extends ConsumerWidget {
  const _MaskNote();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final c = context.colors;
    return Padding(
      padding: const EdgeInsetsDirectional.only(top: 4, bottom: 8),
      child: Center(
        child: Container(
          padding: const EdgeInsetsDirectional.fromSTEB(10, 6, 12, 6),
          decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(99)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.shield_outlined, size: 14, color: c.muted),
              const SizedBox(width: 6),
              Flexible(child: Text(t.t('chat.maskNote'), style: Theme.of(context).textTheme.labelSmall?.copyWith(color: c.muted))),
            ],
          ),
        ),
      ),
    );
  }
}

/// Today / Yesterday / a date, between days.
class _DaySeparator extends ConsumerWidget {
  const _DaySeparator(this.at);

  final DateTime at;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final c = context.colors;
    final now = DateTime.now();
    final day = at.toLocal();
    final label = _sameDay(day, now)
        ? t.t('m.chat.today')
        : _sameDay(day, now.subtract(const Duration(days: 1)))
        ? t.t('m.chat.yesterday')
        : t.date(day, withTime: false);
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(vertical: 10),
      child: Center(
        child: Container(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(99), border: Border.all(color: c.line)),
          child: Text(label, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: c.muted, fontWeight: FontWeight.w600)),
        ),
      ),
    );
  }
}

/// Nothing written yet: who starts, and how.
class _EmptyChat extends ConsumerWidget {
  const _EmptyChat({required this.asReferrer, required this.canWrite, required this.live, required this.name});

  final bool asReferrer, canWrite, live;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final (icon, title, text) = !live
        ? (Icons.forum_outlined, t.t('chat.empty'), t.t('m.chat.ended'))
        : asReferrer
        ? (Icons.waving_hand_outlined, t.t('m.chat.startTitle'), t.t('m.chat.startText'))
        : (Icons.mark_chat_unread_outlined, t.t('m.chat.waitTitle'), t.t('m.chat.waitText', {'name': name}));
    return ListView(
      padding: const EdgeInsetsDirectional.fromSTEB(32, 48, 32, 24),
      children: [
        Center(
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(color: c.brandSoft, shape: BoxShape.circle),
            child: Icon(icon, size: 34, color: c.brand),
          ),
        ),
        const SizedBox(height: 16),
        Text(title, textAlign: TextAlign.center, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text(text, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium?.copyWith(color: c.muted, height: 1.45)),
        const SizedBox(height: 20),
        const _MaskNote(),
      ],
    );
  }
}

class _Bubble extends ConsumerWidget {
  const _Bubble(this.m, {required this.onLongPress, this.firstOfRun = true, this.lastOfRun = true});

  final ChatMessage m;
  final VoidCallback onLongPress;
  final bool firstOfRun, lastOfRun;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final colors = context.colors;
    final platform = !m.mine && (m.senderRole == ActorType.admin || m.senderRole == ActorType.system);
    final bg = m.deleted
        ? Colors.transparent
        : m.mine
        ? colors.brand
        : platform
        ? colors.bubblePlatform
        : colors.surface;
    final fg = m.mine && !m.deleted ? colors.brandInk : colors.text;
    final metaColor = m.mine && !m.deleted ? colors.brandInk.withValues(alpha: .88) : colors.muted;
    final meta = theme.textTheme.labelSmall?.copyWith(color: metaColor, fontSize: 11);
    const r = Radius.circular(18), tail = Radius.circular(6);
    final radius = platform
        ? AppRadius.md
        // the side facing the sender is rounded only at the top of a run, so a run reads as one block
        : BorderRadiusDirectional.only(
            topStart: m.mine || firstOfRun ? r : tail,
            topEnd: !m.mine || firstOfRun ? r : tail,
            bottomStart: m.mine ? r : tail,
            bottomEnd: m.mine ? tail : r,
          ).resolve(Directionality.of(context));

    return Align(
      alignment: platform
          ? Alignment.center
          : m.mine
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: (MediaQuery.sizeOf(context).width * .82).clamp(0.0, 520.0)),
        child: Padding(
          padding: EdgeInsetsDirectional.only(top: firstOfRun ? 10 : 2, bottom: lastOfRun ? 2 : 0),
          child: Material(
            color: bg,
            elevation: m.mine || m.deleted || platform ? 0 : .5,
            shadowColor: Colors.black26,
            shape: RoundedRectangleBorder(
              borderRadius: radius,
              side: m.deleted || platform ? BorderSide(color: colors.line) : BorderSide.none,
            ),
            child: InkWell(
              borderRadius: radius,
              onLongPress: onLongPress,
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 14, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (platform)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(bottom: 2),
                        child: Text(
                          chatSenderLabel(m, t),
                          style: theme.textTheme.labelSmall?.copyWith(color: colors.warn, fontWeight: FontWeight.w700),
                        ),
                      ),
                    if (m.deleted)
                      Text(
                        t.t(m.mine ? 'chat.youDeleted' : 'chat.deleted'),
                        style: theme.textTheme.bodyMedium?.copyWith(fontStyle: FontStyle.italic, color: colors.muted),
                      )
                    else ...[
                      if (m.body != null)
                        Text(m.body!, textDirection: textDirOf(m.body!), style: theme.textTheme.bodyLarge?.copyWith(color: fg, height: 1.45)),
                      if (m.attachmentFileId != null)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(top: 4),
                          child: InkWell(
                            borderRadius: AppRadius.sm,
                            onTap: () async {
                              try {
                                await openStoredFile(ref, m.attachmentFileId!);
                              } catch (e) {
                                if (context.mounted) showToast(context, t.error(e), error: true);
                              }
                            },
                            child: Container(
                              padding: const EdgeInsetsDirectional.fromSTEB(8, 6, 10, 6),
                              decoration: BoxDecoration(
                                color: (m.mine ? colors.brandInk : colors.text).withValues(alpha: .08),
                                borderRadius: AppRadius.sm,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.insert_drive_file_outlined, size: 18, color: fg),
                                  const SizedBox(width: 6),
                                  Flexible(child: Text(t.t('chat.attachment'), style: theme.textTheme.labelLarge?.copyWith(color: fg))),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                    const SizedBox(height: 3),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      widthFactor: 1,
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (m.editedAt != null && !m.deleted) ...[Text(t.t('chat.edited'), style: meta), const SizedBox(width: 4)],
                          Text(t.time(m.createdAt), style: meta),
                          if (m.mine && !m.deleted) ...[
                            const SizedBox(width: 3),
                            Icon(
                              m.seen ? Icons.done_all_rounded : Icons.done_rounded,
                              size: 15,
                              semanticLabel: t.t(m.seen ? 'chat.seen' : 'chat.sent'),
                              color: metaColor,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Three dots bouncing in a bubble while the other person types.
class _TypingBubble extends StatefulWidget {
  const _TypingBubble();

  @override
  State<_TypingBubble> createState() => _TypingBubbleState();
}

class _TypingBubbleState extends State<_TypingBubble> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 0, 12, 6),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Container(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(color: colors.surface, borderRadius: BorderRadius.circular(18)),
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, _) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < 3; i++)
                  Padding(
                    padding: const EdgeInsetsDirectional.symmetric(horizontal: 2),
                    child: Transform.translate(
                      offset: Offset(0, -3 * math.sin(((_c.value - i * .15) % 1) * math.pi).clamp(0, 1)),
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(color: colors.muted, shape: BoxShape.circle),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// In place of the message box: why you can't write (yet).
class _LockedBar extends StatelessWidget {
  const _LockedBar({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: double.infinity,
      margin: const EdgeInsetsDirectional.fromSTEB(12, 4, 12, 12),
      padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 14, 12),
      decoration: BoxDecoration(color: c.surface2, borderRadius: AppRadius.lg),
      child: Row(
        children: [
          Icon(Icons.lock_outline_rounded, size: 18, color: c.muted),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: c.muted))),
        ],
      ),
    );
  }
}

class _Composer extends ConsumerWidget {
  const _Composer({required this.controller, required this.busy, required this.onChanged, required this.onSend, required this.onAttach});

  final TextEditingController controller;
  final bool busy;
  final ValueChanged<String> onChanged;
  final VoidCallback onSend, onAttach;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final c = context.colors;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(10, 4, 10, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Container(
              decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(24), border: Border.all(color: c.line)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  IconButton(
                    tooltip: t.t('chat.attach'),
                    onPressed: busy ? null : onAttach,
                    icon: Icon(Icons.attach_file_rounded, color: c.muted),
                  ),
                  Expanded(
                    child: TextField(
                      controller: controller,
                      minLines: 1,
                      maxLines: 5,
                      maxLength: 4000,
                      buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                      textCapitalization: TextCapitalization.sentences,
                      onChanged: onChanged,
                      decoration: InputDecoration(
                        hintText: t.t('m.chat.placeholder'),
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: const EdgeInsetsDirectional.fromSTEB(0, 12, 12, 12),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          ValueListenableBuilder(
            valueListenable: controller,
            builder: (_, v, _) {
              final ready = !busy && v.text.trim().isNotEmpty;
              return AnimatedScale(
                scale: ready ? 1 : .9,
                duration: const Duration(milliseconds: 150),
                child: IconButton.filled(
                  tooltip: t.t('chat.send'),
                  style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: ready ? onSend : null,
                  icon: busy
                      ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.send_rounded),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _EditSheet extends ConsumerStatefulWidget {
  const _EditSheet({required this.initial});

  final String initial;

  @override
  ConsumerState<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends ConsumerState<_EditSheet> {
  late final _c = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(24, 0, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(t.t('chat.edit'), style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          TextField(controller: _c, autofocus: true, minLines: 2, maxLines: 6, maxLength: 4000),
          const SizedBox(height: 12),
          ValueListenableBuilder(
            valueListenable: _c,
            builder: (_, v, _) => FilledButton(
              onPressed: v.text.trim().isEmpty ? null : () => Navigator.pop(context, v.text),
              child: Text(t.t('common.save')),
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: () => Navigator.pop(context), child: Text(t.t('common.cancel'))),
        ],
      ),
    );
  }
}

/// Shown instead of a chat that belongs to the other mode: what it is, and one button to switch over.
class OtherSideChat extends ConsumerStatefulWidget {
  const OtherSideChat({super.key, required this.belongsTo, required this.otherName, required this.job});

  final AppMode belongsTo;
  final String otherName, job;

  @override
  ConsumerState<OtherSideChat> createState() => _OtherSideChatState();
}

class _OtherSideChatState extends ConsumerState<OtherSideChat> {
  bool _busy = false;

  Future<void> _switch() async {
    setState(() => _busy = true);
    try {
      await ref.read(appModeProvider.notifier).set(widget.belongsTo);
    } catch (e) {
      if (mounted) showToast(context, ref.read(i18nProvider).error(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final mode = t.t('m.mode.${widget.belongsTo.name}');
    return Scaffold(
      appBar: AppBar(title: Text(t.t('chat.title'))),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(color: c.brandSoft, shape: BoxShape.circle),
                  child: Icon(Icons.swap_horiz_rounded, size: 36, color: c.brand),
                ),
                const SizedBox(height: 20),
                Text(
                  t.t('m.chat.otherSide.title', {'mode': mode}),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(
                  t.t('m.chat.otherSide.text', {'name': widget.otherName, 'job': widget.job, 'mode': mode}),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(color: c.muted, height: 1.4),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _busy ? null : _switch,
                  icon: _busy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.swap_horiz_rounded),
                  label: Text(t.t('m.mode.switchTo.${widget.belongsTo.name}')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
