import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/api/models.dart';
import '../../core/i18n/i18n.dart';
import '../../core/theme/app_theme.dart';
import 'sheets.dart';

/// Where to send money by InstaPay: the number (copyable), the name InstaPay shows, and InstaPay's pay link,
/// which opens InstaPay with the receiver filled in. Without a number: the details aren't ready yet.
class InstapayBox extends StatelessWidget {
  const InstapayBox({super.key, required this.how, required this.introKey, required this.t, this.footer});

  final PaymentInstructions how;
  final String introKey;
  final I18n t;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final payTo = how.payTo;
    return Container(
      padding: const EdgeInsetsDirectional.all(12),
      decoration: BoxDecoration(color: context.colors.tone(Tone.warn).$2, borderRadius: AppRadius.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(t.t(introKey)),
          const SizedBox(height: 6),
          if (payTo == null)
            Text(t.t('pay.detailsMissing'), style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600))
          else ...[
            Row(
              children: [
                Expanded(
                  child: SelectableText(
                    payTo,
                    textDirection: TextDirection.ltr,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: context.colors.brand,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
                IconButton(
                  tooltip: t.t('pay.copyNumber'),
                  icon: const Icon(Icons.copy_rounded),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: payTo));
                    if (context.mounted) showToast(context, t.t('m.common.copied'), icon: Icons.content_copy_rounded);
                  },
                ),
              ],
            ),
            if (how.payToName != null) ...[
              const SizedBox(height: 4),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: '${t.t('pay.nameOnInstapay')} '),
                    TextSpan(text: how.payToName, style: const TextStyle(fontWeight: FontWeight.w700, fontFamily: 'monospace')),
                  ],
                ),
                style: theme.textTheme.bodySmall,
              ),
              Text(t.t('pay.checkName'), style: theme.textTheme.bodySmall),
            ],
            if (how.payLink != null) ...[
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: () async {
                  final uri = Uri.tryParse(how.payLink!);
                  final ok = uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication);
                  if (!ok && context.mounted) showToast(context, t.t('err.generic'), error: true);
                },
                icon: const Icon(Icons.open_in_new_rounded),
                label: Text(t.t('pay.openInstapay')),
              ),
            ],
          ],
          if (footer != null) ...[const SizedBox(height: 4), Text(footer!, style: theme.textTheme.bodySmall)],
        ],
      ),
    );
  }
}
