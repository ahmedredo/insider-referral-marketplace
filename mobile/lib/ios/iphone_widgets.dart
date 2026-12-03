import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/models.dart';
import '../core/preferences.dart';
import '../features/common/sheets.dart' show showToast;
import 'iphone.dart';

/// Hide My Email: Apple's private relay addresses (Sign in with Apple can share one instead of the real address).
bool isAppleRelayEmail(String? email) => email?.toLowerCase().endsWith('@privaterelay.appleid.com') ?? false;

/// The email step of sign-up, on iPhone: "Open Mail" to find the confirmation email, and a note when the address
/// is a Hide My Email one (Apple forwards our emails to the real inbox).
class IPhoneEmailHelp extends ConsumerWidget {
  const IPhoneEmailHelp({super.key, required this.email, required this.verified});

  final String? email;
  final bool verified;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!isIPhone) return const SizedBox.shrink();
    final t = ref.watch(i18nProvider);
    final relay = isAppleRelayEmail(email);
    if (verified && !relay) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (relay) Text(t.t('m.ios.relayEmail'), style: Theme.of(context).textTheme.bodySmall),
        if (!verified)
          TextButton.icon(
            onPressed: () async {
              final ok = await ref.read(iPhoneProvider).openMail();
              if (!ok && context.mounted) showToast(context, t.t('m.ios.noMailApp'));
            },
            icon: const Icon(Icons.mail_outline_rounded),
            label: Text(t.t('m.ios.openMail')),
          ),
      ],
    );
  }
}

/// Share a job with the iOS share sheet (Messages, WhatsApp, Mail, AirDrop…). Goes in the job page's app bar.
class ShareJobButton extends ConsumerWidget {
  const ShareJobButton({super.key, required this.opportunity});

  final Opportunity? opportunity;

  /// The job on the website, when the app knows the website's address (--dart-define=WEB_BASE_URL=https://…).
  static const _webBase = String.fromEnvironment('WEB_BASE_URL');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = opportunity;
    if (!isIPhone || o == null) return const SizedBox.shrink();
    final t = ref.watch(i18nProvider);
    final url = _webBase.isNotEmpty ? '$_webBase/opportunities/${o.id}' : o.jobLink;
    return IconButton(
      tooltip: t.t('m.ios.share'),
      icon: const Icon(Icons.ios_share_rounded),
      onPressed: () => ref
          .read(iPhoneProvider)
          .share(text: t.t('m.ios.shareText', {'title': o.title, 'company': o.companyName}), url: url),
    );
  }
}
