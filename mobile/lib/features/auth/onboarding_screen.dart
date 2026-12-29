import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../app/shells.dart' show WideFrame;
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import 'welcome_art.dart';

/// The first page, first launch only: what ProLink does in one sentence, then "Sign up" / "Log in".
class OnboardingScreen extends ConsumerWidget {
  const OnboardingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    void finish(String to) {
      ref.read(onboardingSeenProvider.notifier).markSeen();
      context.go(to);
    }

    // a laptop shows the picture next to this page (WideFrame)
    final picture = !WideFrame.isWide(context);
    final page = Scaffold(
      body: LayoutBuilder(
        builder: (context, size) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: size.maxHeight),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // the picture takes the room the words leave
                  Expanded(child: picture ? const WelcomeBlock(minHeight: 200) : const SizedBox.shrink()),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 32, pagePadding, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Semantics(header: true, child: Text(t.t('m.welcome.title'), style: theme.textTheme.headlineSmall)),
                          const SizedBox(height: 10),
                          Text(t.t('m.welcome.sub'), style: theme.textTheme.bodyLarge?.copyWith(color: context.colors.muted)),
                          const SizedBox(height: 40),
                          FilledButton(onPressed: () => finish(Paths.register), child: Text(t.t('nav.register'))),
                          const SizedBox(height: 6),
                          TextButton(onPressed: () => finish(Paths.login), child: Text(t.t('nav.login'))),
                        ],
                      ),
                    ),
                  ),
                  // no picture above: the words sit in the middle
                  if (!picture) const Spacer(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    // the clock and battery sit on the light picture, also in the dark theme
    return picture ? AnnotatedRegion(value: SystemUiOverlayStyle.dark, child: page) : page;
  }
}
