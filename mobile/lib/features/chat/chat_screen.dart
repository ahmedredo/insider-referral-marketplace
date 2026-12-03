import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/models.dart';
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
import 'chat_inbox_screen.dart';

/// The chat can be written in while the request is in one of these; afterwards it is read-only.
const chatWritable = {
  RequestStatus.underReview,
  RequestStatus.accepted,
  RequestStatus.referred,
  RequestStatus.interviewScheduled,
  RequestStatus.paid,
};

/// Messages can be edited for this long after sending (same rule as the server).
const chatEditWindow = Duration(minutes: 15);

/// The 1:1 chat of a request, like the website's chat panel: messages arrive live (with a slow refresh as a
/// fallback), "Seen" on my messages, read marks while the chat is on screen, "typing…", attachments, and
/// editing (15 minutes) or deleting my own messages (long-press a message).
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.requestId});

  final int requestId;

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
      if (mounted) showToast(context, t.error(e));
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
      if (mounted) showToast(context, t.t('m.common.copied'));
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
    final req = ref.watch(requestDetailProvider(_id)).valueOrNull;
    final canWrite = req != null && chatWritable.contains(req.status);
    final list = _messages;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t.t('chat.title')),
            if (req != null)
              Text(
                '${req.opportunity.title} · ${req.opportunity.companyName}',
                style: theme.textTheme.bodySmall?.copyWith(color: context.colors.muted),
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 4),
              child: Text(t.t('chat.maskNote'), style: theme.textTheme.bodySmall?.copyWith(color: context.colors.muted)),
            ),
            Expanded(
              child: list == null
                  ? (_loadError != null ? ErrorView(error: _loadError!, onRetry: _refresh) : const SkeletonList(cardHeight: 56))
                  : list.isEmpty
                  ? MessageView(icon: Icons.chat_bubble_outline, text: t.t('chat.empty'))
                  : ListView.builder(
                      reverse: true, // newest at the bottom, and the list starts there
                      padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 8),
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final m = list[list.length - 1 - i];
                        return _Bubble(m, onLongPress: () => _actions(m, canWrite));
                      },
                    ),
            ),
            if (_typing != null)
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 4),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    t.t('chat.typing', {'who': t.t('actor.${_typing!.wire}')}),
                    style: theme.textTheme.bodySmall?.copyWith(color: context.colors.muted),
                  ),
                ),
              ),
            if (req != null && !canWrite)
              Padding(
                padding: const EdgeInsetsDirectional.all(16),
                child: Text(t.t('chat.readOnly'), style: theme.textTheme.bodySmall?.copyWith(color: context.colors.muted)),
              )
            else if (canWrite)
              _Composer(controller: _text, busy: _busy, onChanged: _onTyped, onSend: _send, onAttach: _attach),
          ],
        ),
      ),
    );
  }
}

final _none = ChatMessage(id: 0, requestId: 0, senderRole: ActorType.system, mine: false, createdAt: DateTime.utc(1970));

class _Bubble extends ConsumerWidget {
  const _Bubble(this.m, {required this.onLongPress});

  final ChatMessage m;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final colors = context.colors;
    final platform = !m.mine && (m.senderRole == ActorType.admin || m.senderRole == ActorType.system);
    final bg = m.deleted
        ? Colors.transparent
        : m.mine
        ? colors.bubbleMine
        : platform
        ? colors.bubblePlatform
        : colors.bubble;
    final meta = theme.textTheme.labelSmall?.copyWith(color: colors.muted);

    return Align(
      alignment: platform
          ? Alignment.center
          : m.mine
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.8),
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(vertical: 4),
          child: Material(
            color: bg,
            shape: RoundedRectangleBorder(
              borderRadius: AppRadius.md,
              side: m.deleted || platform ? BorderSide(color: colors.line) : BorderSide.none,
            ),
            child: InkWell(
              borderRadius: AppRadius.md,
              onLongPress: onLongPress,
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (m.deleted)
                      Text(
                        t.t(m.mine ? 'chat.youDeleted' : 'chat.deleted'),
                        style: theme.textTheme.bodyMedium?.copyWith(fontStyle: FontStyle.italic, color: colors.muted),
                      )
                    else ...[
                      if (m.body != null) Text(m.body!, textDirection: textDirOf(m.body!)),
                      if (m.attachmentFileId != null)
                        TextButton.icon(
                          style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                          onPressed: () async {
                            try {
                              await openStoredFile(ref, m.attachmentFileId!);
                            } catch (e) {
                              if (context.mounted) showToast(context, t.error(e));
                            }
                          },
                          icon: const Icon(Icons.attach_file, size: 18),
                          label: Text(t.t('chat.attachment')),
                        ),
                    ],
                    const SizedBox(height: 2),
                    Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text('${chatSenderLabel(m, t)} · ${t.date(m.createdAt)}', style: meta),
                        if (m.editedAt != null && !m.deleted) Text('(${t.t('chat.edited')})', style: meta),
                        if (m.mine && !m.deleted)
                          Text(
                            m.seen ? '✓✓ ${t.t('chat.seen')}' : '✓',
                            semanticsLabel: t.t(m.seen ? 'chat.seen' : 'chat.sent'),
                            style: meta?.copyWith(
                              color: m.seen ? colors.brand : colors.muted,
                              fontWeight: m.seen ? FontWeight.w700 : null,
                            ),
                          ),
                      ],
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

class _Composer extends ConsumerWidget {
  const _Composer({required this.controller, required this.busy, required this.onChanged, required this.onSend, required this.onAttach});

  final TextEditingController controller;
  final bool busy;
  final ValueChanged<String> onChanged;
  final VoidCallback onSend, onAttach;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    return DecoratedBox(
      decoration: BoxDecoration(border: Border(top: BorderSide(color: context.colors.line))),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(8, 8, 8, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            IconButton(tooltip: t.t('chat.attach'), onPressed: busy ? null : onAttach, icon: const Icon(Icons.attach_file)),
            Expanded(
              child: TextField(
                controller: controller,
                minLines: 1,
                maxLines: 5,
                maxLength: 4000,
                buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                textCapitalization: TextCapitalization.sentences,
                onChanged: onChanged,
                decoration: InputDecoration(hintText: t.t('m.chat.placeholder')),
              ),
            ),
            ValueListenableBuilder(
              valueListenable: controller,
              builder: (_, v, _) => IconButton.filled(
                tooltip: t.t('chat.send'),
                onPressed: busy || v.text.trim().isEmpty ? null : onSend,
                icon: const Icon(Icons.send_rounded),
              ),
            ),
          ],
        ),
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
