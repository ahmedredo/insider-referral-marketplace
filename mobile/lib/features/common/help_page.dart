import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/paths.dart';
import '../../core/auth/session.dart';
import '../../core/config.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import 'brand.dart';
import 'feedback_sheet.dart';
import 'my_messages_screen.dart' show myMessagesProvider, newRepliesProvider;
import 'sheets.dart' show showToast;
import 'simple.dart';

/// Where people write to us ("Contact us").
const supportEmail = 'prolinkapp.support@gmail.com';

/// Our Instagram and Facebook pages, as the admins set them (empty until they do: those rows stay hidden).
final socialLinksProvider = FutureProvider.autoDispose<({String? instagram, String? facebook})>(
  (ref) => ref.watch(apiProvider).publicLinks(),
);

/// Help: tell us about a problem or an idea, read our replies, write to us, follow us.
class HelpPage extends ConsumerWidget {
  const HelpPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final me = ref.watch(meProvider);
    final social = ref.watch(socialLinksProvider).valueOrNull;
    final newReplies = me == null ? 0 : ref.watch(newRepliesProvider);
    Future<void> feedback(FeedbackKind kind) async {
      if (await showFeedbackSheet(context, kind) && context.mounted) {
        showToast(context, t.t('m.feedback.sent'));
        ref.invalidate(myMessagesProvider);
      }
    }

    Widget follow(IconData icon, String name, String? url) => url == null || url.isEmpty
        ? const SizedBox.shrink()
        : NavRow(
            icon: icon,
            title: name,
            external: true,
            onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
          );
    final follows = [social?.instagram, social?.facebook, AppConfig.linkedinPageUrl].any((u) => (u ?? '').isNotEmpty);

    return Scaffold(
      appBar: AppBar(),
      body: ListView(
        padding: const EdgeInsetsDirectional.only(bottom: 24),
        children: [
          PageHead(t.t('m.settings.help')),
          const SizedBox(height: 12),
          if (me != null) ...[
            NavRow(icon: Icons.bug_report_outlined, title: t.t('m.settings.reportProblem'), onTap: () => feedback(FeedbackKind.problem)),
            NavRow(icon: Icons.lightbulb_outline_rounded, title: t.t('m.settings.suggest'), onTap: () => feedback(FeedbackKind.suggestion)),
            NavRow(
              icon: Icons.forum_outlined,
              title: t.t('m.messages.title'),
              value: newReplies > 0 ? t.t('m.messages.newCount', {'count': t.number(newReplies)}) : null,
              picked: true,
              onTap: () async {
                await context.push(Paths.myMessages);
                ref.invalidate(myMessagesProvider); // the replies just read aren't new any more
              },
            ),
          ],
          NavRow(
            icon: Icons.mail_outline_rounded,
            title: t.t('m.settings.contact'),
            external: true,
            onTap: () => launchUrl(Uri(scheme: 'mailto', path: supportEmail, query: 'subject=ProLink')),
          ),
          if (follows)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 24, pagePadding, 4),
              child: Text(t.t('m.settings.followUs'), style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: context.colors.muted)),
            ),
          // our pages: LinkedIn (AppConfig.linkedinPageUrl), Instagram and Facebook (set by the admins)
          follow(Icons.camera_alt_outlined, 'Instagram', social?.instagram),
          follow(Icons.facebook_rounded, 'Facebook', social?.facebook),
          follow(Icons.work_outline_rounded, 'LinkedIn', AppConfig.linkedinPageUrl),
        ],
      ),
    );
  }
}
