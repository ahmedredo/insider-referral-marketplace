import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/preferences.dart';
import '../common/brand.dart';
import '../common/widgets.dart';

/// Referrer pages (requests to review, my posts) before the company is confirmed: a friendly note with one
/// button to the company code, instead of the page. Unknown status (offline) shows the page; the server still checks.
class VerifiedGate extends ConsumerWidget {
  const VerifiedGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider);
    final status = s is SignedIn ? s.referrerStatus : null;
    if (status == null || status == VerificationStatus.verified) return child;
    final t = ref.watch(i18nProvider);
    final pending = status == VerificationStatus.pendingVerification;
    return ListView(
      children: [
        const SizedBox(height: 32),
        MessageView(
          icon: pending ? Icons.hourglass_top_rounded : Icons.verified_user_outlined,
          text: t.t(pending ? 'm.gate.pending' : 'm.gate.verify'),
          actionLabel: t.t(pending ? 'm.gate.seeCode' : 'm.gate.verifyNow'),
          onAction: () => context.push(Paths.referrerVerification),
        ),
      ],
    );
  }
}

/// A whole tab (with its own top bar) behind [VerifiedGate]: the "My posts" tab.
class VerifiedGateScaffold extends ConsumerWidget {
  const VerifiedGateScaffold({super.key, required this.child, this.titleKey = 'm.nav.myPosts'});

  final Widget child;
  final String titleKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider);
    final status = s is SignedIn ? s.referrerStatus : null;
    if (status == null || status == VerificationStatus.verified) return child;
    return Scaffold(
      appBar: brandAppBar(title: ref.watch(i18nProvider).t(titleKey)),
      body: const VerifiedGate(child: SizedBox.shrink()),
    );
  }
}
