import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';

/// The privacy policy and terms live on the website (/privacy, /terms); the app opens them in the browser.
enum LegalPage { privacy, terms }

Future<void> openLegal(LegalPage page) =>
    launchUrl(Uri.parse('${AppConfig.websiteBase}/${page.name}'), mode: LaunchMode.externalApplication);

/// "By continuing, you agree to our Terms of Use and Privacy Policy." with both names as links (under the sign-in
/// and sign-up buttons).
class LegalAgreeNote extends ConsumerWidget {
  const LegalAgreeNote({super.key});

  /// Room for the note under the buttons; on small phones and with large text it goes in the scrolling part, so the
  /// buttons' bar stays short.
  static bool fitsInBar(BuildContext context) =>
      MediaQuery.sizeOf(context).height >= 680 && MediaQuery.textScalerOf(context).scale(10) <= 11.5;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final c = context.colors;
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(fontSize: 13, fontWeight: FontWeight.w400, color: c.muted, height: 1.5);
    final link = style?.copyWith(color: c.text, decoration: TextDecoration.underline, decorationColor: c.muted);
    // the sentence has {terms} and {privacy} where the links go
    final spans = <InlineSpan>[];
    t.t('legal.agree').splitMapJoin(
      RegExp(r'\{(terms|privacy)\}'),
      onMatch: (m) {
        final page = m[1] == 'terms' ? LegalPage.terms : LegalPage.privacy;
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: Semantics(
            link: true,
            child: InkWell(
              onTap: () => openLegal(page),
              child: Text(t.t(page == LegalPage.terms ? 'legal.terms' : 'legal.privacy'), style: link),
            ),
          ),
        ));
        return '';
      },
      onNonMatch: (s) {
        if (s.isNotEmpty) spans.add(TextSpan(text: s));
        return '';
      },
    );
    return Text.rich(TextSpan(style: style, children: spans), textAlign: TextAlign.center);
  }
}
