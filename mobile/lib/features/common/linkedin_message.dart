import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/i18n/i18n.dart';
import 'sheets.dart';
import 'widgets.dart';

/// "My ProLink verification code is 482913": LinkedIn refuses page messages under 25 characters,
/// so the code alone can't be sent.
String linkedinMessage(I18n t, String code) => t.t('verify.message', {'code': code});

/// Copies the message to send to our LinkedIn page.
Future<void> copyLinkedinMessage(BuildContext context, I18n t, String code) async {
  await Clipboard.setData(ClipboardData(text: linkedinMessage(t, code)));
  hapticSuccess();
  if (context.mounted) showToast(context, t.t('verify.copied'), icon: Icons.content_copy_rounded);
}

/// Copies the message, then opens our LinkedIn page (in the LinkedIn app when installed). LinkedIn has
/// no link that opens the chat with a page, so the user taps Message there and pastes.
Future<void> copyAndOpenLinkedin(BuildContext context, I18n t, String code, String pageUrl) async {
  await copyLinkedinMessage(context, t, code);
  final uri = Uri.tryParse(pageUrl);
  final ok = uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) showToast(context, t.t('err.generic'), error: true);
}

/// The three steps on LinkedIn, then the message as it will be sent.
class LinkedinHowTo extends StatelessWidget {
  const LinkedinHowTo({super.key, required this.t, required this.code});

  final I18n t;
  final String code;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, key) in [(1, 'verify.howTo1'), (2, 'verify.howTo2'), (3, 'verify.howTo3')])
          Padding(
            padding: const EdgeInsetsDirectional.only(bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(radius: 12, child: Text(t.number(i), style: theme.textTheme.labelSmall)),
                const SizedBox(width: 10),
                Expanded(child: Text(t.t(key), style: theme.textTheme.bodyMedium)),
              ],
            ),
          ),
        Container(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            border: Border.all(color: theme.colorScheme.outlineVariant),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(linkedinMessage(t, code), style: theme.textTheme.bodyMedium),
        ),
      ],
    );
  }
}
