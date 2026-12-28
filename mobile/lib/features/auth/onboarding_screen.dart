import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/preferences.dart';
import '../../app/shells.dart' show WideFrame;
import '../common/brand.dart';
import '../common/widgets.dart';
import 'welcome_art.dart';

/// Three slides, first launch only. Ends on "Sign up" / "Log in".
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _pages = PageController();
  int _page = 0;

  static const _count = 3;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _finish(String to) {
    ref.read(onboardingSeenProvider.notifier).markSeen();
    context.go(to);
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final slides = [
      (Icons.handshake_outlined, t.t('app.slogan'), t.t('app.sloganSub')),
      (Icons.work_outline_rounded, t.t('m.onb.s2.title'), t.t('landing.forCandidatesText')),
      (Icons.badge_outlined, t.t('m.onb.s3.title'), t.t('landing.forReferrersText')),
    ];
    final last = _page == _count - 1;

    return StickyActionScaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const BrandLogo(),
        actions: [if (!last) TextButton(onPressed: () => _finish(Paths.login), child: Text(t.t('m.onb.skip')))],
      ),
      body: Column(
        children: [
          Expanded(
            child: PageView.builder(
              controller: _pages,
              itemCount: _count,
              onPageChanged: (i) => setState(() => _page = i),
              itemBuilder: (_, i) {
                final (icon, title, text) = slides[i];
                final artHeight = (MediaQuery.sizeOf(context).height * .32).clamp(110.0, 300.0);
                return WelcomeBody(
                  children: [
                    if (i == 0 && !WideFrame.isWide(context))
                      WelcomeArt(height: artHeight)
                    else
                      RoleArt(
                        icon: icon,
                        detail: [Icons.arrow_upward_rounded, Icons.search_rounded, Icons.verified_outlined][i],
                        height: artHeight,
                      ),
                    const SizedBox(height: 28),
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      text,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                );
              },
            ),
          ),
          Semantics(
            label: '${_page + 1} / $_count',
            child: ExcludeSemantics(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < _count; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsetsDirectional.symmetric(horizontal: 4, vertical: 16),
                      width: i == _page ? 24 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: i == _page ? theme.colorScheme.primary : theme.colorScheme.outlineVariant,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
      bottom: last
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton(onPressed: () => _finish(Paths.register), child: Text(t.t('nav.register'))),
                const SizedBox(height: 8),
                OutlinedButton(onPressed: () => _finish(Paths.login), child: Text(t.t('nav.login'))),
              ],
            )
          : FilledButton.icon(
              icon: const Icon(Icons.arrow_forward_rounded),
              iconAlignment: IconAlignment.end,
              onPressed: () => _pages.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut),
              label: Text(t.t('common.next')),
            ),
    );
  }
}
