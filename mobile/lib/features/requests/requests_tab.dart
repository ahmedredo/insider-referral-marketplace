import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/models.dart';
import '../../core/app_mode.dart';
import '../../core/auth/session.dart';
import '../../core/preferences.dart';
import '../chat/job_chats.dart';
import '../common/brand.dart';
import '../referrer/incoming_requests_screen.dart';
import '../referrer/verified_gate.dart';
import 'request_list_screen.dart';

/// The Requests tab, by mode: job hunting = the requests I sent; referring = the people asking me
/// (behind the company check). `/requests?tab=mine` / `?tab=review` still open the matching side.
class RequestsTab extends ConsumerWidget {
  const RequestsTab({super.key, this.initialTab});

  final String? initialTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final me = ref.watch(meProvider);
    final refers = me?.holds(Role.referrer) ?? false;
    // a link (e.g. a notification) can ask for one side; otherwise the mode decides
    final referring =
        refers &&
        switch (initialTab) {
          'review' => true,
          'mine' => false,
          _ => ref.watch(appModeProvider) == AppMode.referring,
        };
    return Scaffold(
      appBar: brandAppBar(
        title: t.t('m.nav.requests'),
        // which requests to show; job hunting: all my chats with referrers too
        actions: [if (!referring) const ChatsAction(), RequestFilterAction(referring: referring)],
      ),
      body: referring ? const VerifiedGate(child: IncomingRequestsBody()) : const MyRequestsBody(),
    );
  }
}
