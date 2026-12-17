import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import 'feedback_sheet.dart';
import 'sheets.dart' show showToast;
import 'widgets.dart';

/// One message sent from Settings, with our reply when there is one.
class MyMessage {
  const MyMessage({required this.kind, required this.message, required this.createdAt, this.reply, this.replyNew = false});

  factory MyMessage.fromJson(Json j) => MyMessage(
    kind: FeedbackKind.values.firstWhere((k) => k.wire == j['kind'], orElse: () => FeedbackKind.other),
    message: j['message'] as String? ?? '',
    createdAt: DateTime.tryParse(j['createdAt'] as String? ?? ''),
    reply: j['reply'] as String?,
    replyNew: j['replyNew'] == true,
  );

  final FeedbackKind kind;
  final String message;
  final DateTime? createdAt;
  final String? reply;
  final bool replyNew;
}

final myMessagesProvider = FutureProvider.autoDispose<List<MyMessage>>((ref) async {
  final list = await ref.watch(apiProvider).myFeedback();
  return [for (final j in list) MyMessage.fromJson(j)];
});

/// How many of our replies you haven't opened yet (the "new" count on the Settings row).
final newRepliesProvider = Provider.autoDispose<int>(
  (ref) => ref.watch(myMessagesProvider).valueOrNull?.where((m) => m.replyNew).length ?? 0,
);

/// "Your messages": what you sent from Settings and our replies. Opening it counts as reading the replies; the
/// new ones stay highlighted for this visit.
class MyMessagesScreen extends ConsumerStatefulWidget {
  const MyMessagesScreen({super.key});

  @override
  ConsumerState<MyMessagesScreen> createState() => _MyMessagesScreenState();
}

class _MyMessagesScreenState extends ConsumerState<MyMessagesScreen> {
  bool _marked = false;

  void _markSeen(List<MyMessage> list) {
    if (_marked || !list.any((m) => m.replyNew)) return;
    _marked = true;
    // the Settings badge refreshes next time it loads; this page keeps showing which replies are new
    ref.read(apiProvider).markFeedbackSeen().catchError((_) {});
  }

  Future<void> _write(FeedbackKind kind) async {
    final t = ref.read(i18nProvider);
    if (await showFeedbackSheet(context, kind) && mounted) {
      showToast(context, t.t('m.feedback.sent'));
      ref.invalidate(myMessagesProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final async = ref.watch(myMessagesProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(t.t('m.messages.title')),
        actions: [
          IconButton(tooltip: t.t('m.messages.write'), icon: const Icon(Icons.edit_outlined), onPressed: () => _write(FeedbackKind.problem)),
        ],
      ),
      body: async.when(
        skipLoadingOnRefresh: true,
        loading: () => const SkeletonList(cardHeight: 140),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(myMessagesProvider)),
        data: (list) {
          _markSeen(list);
          return RefreshIndicator(
            onRefresh: () => ref.refresh(myMessagesProvider.future),
            child: list.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      const SizedBox(height: 48),
                      MessageView(
                        icon: Icons.forum_outlined,
                        text: t.t('m.messages.empty'),
                        actionLabel: t.t('m.messages.write'),
                        onAction: () => _write(FeedbackKind.problem),
                      ),
                    ],
                  )
                : ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsetsDirectional.all(16),
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (_, i) => _MessageCard(list[i]),
                  ),
          );
        },
      ),
    );
  }
}

class _MessageCard extends ConsumerWidget {
  const _MessageCard(this.m);

  final MyMessage m;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final bubble = BorderRadius.circular(12);
    return Card(
      margin: EdgeInsets.zero,
      shape: m.replyNew ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: c.brand)) : null,
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(t.t('m.feedback.kind.${m.kind.name}'), style: theme.textTheme.titleSmall)),
                if (m.replyNew) ...[ToneChip(t.t('m.messages.new'), Tone.info), const SizedBox(width: 6)],
                ToneChip(t.t(m.reply == null ? 'm.messages.waiting' : 'm.messages.replied'), m.reply == null ? Tone.muted : Tone.good),
              ],
            ),
            const SizedBox(height: 2),
            Text(t.date(m.createdAt), style: theme.textTheme.bodySmall?.copyWith(color: c.muted)),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsetsDirectional.all(12),
              decoration: BoxDecoration(color: c.surface2, borderRadius: bubble),
              child: Text(m.message),
            ),
            if (m.reply != null) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(Icons.support_agent_rounded, size: 16, color: c.brand),
                  const SizedBox(width: 6),
                  Text(t.t('m.messages.team'), style: theme.textTheme.labelMedium?.copyWith(color: c.brand)),
                ],
              ),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsetsDirectional.all(12),
                decoration: BoxDecoration(color: c.brandSoft, borderRadius: bubble),
                child: Text(m.reply!, style: TextStyle(color: c.brandSoftInk)),
              ),
            ] else ...[
              const SizedBox(height: 8),
              Text(t.t('m.messages.waitingText'), style: theme.textTheme.bodySmall?.copyWith(color: c.muted)),
            ],
          ],
        ),
      ),
    );
  }
}
