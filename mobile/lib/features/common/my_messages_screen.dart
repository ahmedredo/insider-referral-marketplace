import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/catalog.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import 'brand.dart';
import 'feedback_sheet.dart';
import 'sheets.dart' show showToast;
import 'simple.dart';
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

/// How many of our replies you haven't opened yet (the "new" count on the Help page).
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
        actions: [
          IconButton(tooltip: t.t('m.messages.write'), icon: const Icon(Icons.edit_outlined), onPressed: () => _write(FeedbackKind.problem)),
          const SizedBox(width: 12),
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
                : ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 12, pagePadding, 24),
                    children: [
                      PageHead(t.t('m.messages.title'), padding: EdgeInsets.zero),
                      for (final m in list) _Message(m),
                    ],
                  ),
          );
        },
      ),
    );
  }
}

/// What you wrote, when, and our reply under it in a tinted block (with a red dot while new).
class _Message extends ConsumerWidget {
  const _Message(this.m);

  final MyMessage m;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final small = theme.textTheme.bodySmall?.copyWith(color: c.muted);
    return Padding(
      padding: const EdgeInsetsDirectional.only(top: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(t.list([t.t('m.feedback.kind.${m.kind.name}'), t.date(m.createdAt, withTime: false)]), style: small),
          const SizedBox(height: 6),
          Text(m.message, textDirection: textDirOf(m.message), style: theme.textTheme.bodyLarge),
          const SizedBox(height: 12),
          if (m.reply == null)
            Text(t.t('m.messages.waitingText'), style: small)
          else
            Semantics(
              label: m.replyNew ? t.t('m.messages.new') : null,
              child: NewDot(
                show: m.replyNew,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsetsDirectional.all(18),
                  decoration: BoxDecoration(color: c.brandSoft, borderRadius: AppRadius.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(t.t('m.messages.team'), style: theme.textTheme.labelLarge?.copyWith(color: c.brandSoftInk)),
                      const SizedBox(height: 4),
                      Text(m.reply!, textDirection: textDirOf(m.reply!), style: theme.textTheme.bodyLarge),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
