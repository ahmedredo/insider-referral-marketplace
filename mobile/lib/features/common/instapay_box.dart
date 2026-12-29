import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/api/models.dart';
import '../../core/i18n/i18n.dart';
import '../../core/theme/app_theme.dart';
import 'sheets.dart';

/// Where to send money by InstaPay: the number (copyable) and the name InstaPay shows, with a reminder to compare
/// it. Without a number: the details aren't ready yet. The button is [InstapayButton].
class InstapayBox extends StatelessWidget {
  const InstapayBox({super.key, required this.how, required this.t});

  final PaymentInstructions how;
  final I18n t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.colors;
    final payTo = how.payTo;
    final small = theme.textTheme.bodyMedium?.copyWith(color: c.muted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsetsDirectional.fromSTEB(20, 20, 12, 20),
          decoration: BoxDecoration(color: c.surface2, borderRadius: AppRadius.lg),
          child: payTo == null
              ? Text(t.t('pay.detailsMissing'), style: theme.textTheme.bodyLarge)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.t('m.pay.number'), style: small),
                    Row(
                      children: [
                        Expanded(
                          child: SelectableText(
                            payTo,
                            textDirection: TextDirection.ltr,
                            textAlign: Directionality.of(context) == TextDirection.rtl ? TextAlign.right : TextAlign.left,
                            style: theme.textTheme.titleLarge,
                          ),
                        ),
                        IconButton(
                          tooltip: t.t('pay.copyNumber'),
                          icon: Icon(Icons.copy_rounded, color: c.brand),
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: payTo));
                            if (context.mounted) showToast(context, t.t('m.common.copied'), icon: Icons.content_copy_rounded);
                          },
                        ),
                      ],
                    ),
                    if (how.payToName != null) ...[
                      const SizedBox(height: 14),
                      Text(t.t('m.pay.name'), style: small),
                      const SizedBox(height: 4),
                      Text(how.payToName!, textDirection: TextDirection.ltr, style: theme.textTheme.titleMedium),
                    ],
                  ],
                ),
        ),
        if (payTo != null && how.payToName != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 22),
            child: Row(
              children: [
                Icon(Icons.verified_user_outlined, color: c.brand, size: 26),
                const SizedBox(width: 12),
                Expanded(child: Text(t.t('m.pay.check'), style: theme.textTheme.bodyLarge)),
              ],
            ),
          ),
      ],
    );
  }
}

/// "Pay with InstaPay": opens InstaPay with the receiver filled in.
class InstapayButton extends StatelessWidget {
  const InstapayButton({super.key, required this.link, required this.t});

  final String link;
  final I18n t;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: () async {
      final uri = Uri.tryParse(link);
      final ok = uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && context.mounted) showToast(context, t.t('err.generic'), error: true);
    },
    child: Text(t.t('pay.openInstapay')),
  );
}
