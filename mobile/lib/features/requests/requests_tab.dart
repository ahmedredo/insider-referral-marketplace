import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/preferences.dart';
import '../chat/chat_inbox_screen.dart';
import '../common/brand.dart';
import '../referrer/incoming_requests_screen.dart';
import '../referrer/verified_gate.dart';
import 'request_list_screen.dart';

/// The Requests tab. Job seekers see the requests they sent. People who refer see two tabs, no switching:
/// "To review" (people asking them) and "My applications" (the jobs they applied for themselves).
/// `/requests?tab=review` opens "To review".
class RequestsTab extends ConsumerWidget {
  const RequestsTab({super.key, this.initialTab});

  final String? initialTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final me = ref.watch(meProvider);
    final refers = me?.holds(Role.referrer) ?? false;
    final seeks = me?.holds(Role.candidate) ?? true;

    if (!refers) {
      return Scaffold(appBar: brandAppBar(title: t.t('m.nav.requests'), actions: const [ChatInboxButton()]), body: const MyRequestsBody());
    }
    if (!seeks) {
      return Scaffold(appBar: brandAppBar(title: t.t('m.nav.requests'), actions: const [ChatInboxButton()]), body: const VerifiedGate(child: IncomingRequestsBody()));
    }
    return DefaultTabController(
      length: 2,
      initialIndex: initialTab == 'mine' ? 1 : 0,
      child: Scaffold(
        appBar: brandAppBar(
          title: t.t('m.nav.requests'),
          actions: const [ChatInboxButton()],
          bottom: TabBar(
            tabs: [
              Tab(text: t.t('m.req.toReview')),
              Tab(text: t.t('m.req.myApplications')),
            ],
          ),
        ),
        body: const TabBarView(children: [VerifiedGate(child: IncomingRequestsBody()), MyRequestsBody()]),
      ),
    );
  }
}
