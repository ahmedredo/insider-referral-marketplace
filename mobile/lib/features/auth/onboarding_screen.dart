import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../common/widgets.dart';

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
        actions: [
          TextButton(
            onPressed: () => ref.read(langProvider.notifier).set(t.isAr ? Lang.en : Lang.ar),
            child: Text(t.t('lang.switch')),
          ),
          if (!last) TextButton(onPressed: () => _finish(Paths.login), child: Text(t.t('m.onb.skip'))),
        ],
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
                return SingleChildScrollView(
                  padding: const EdgeInsetsDirectional.fromSTEB(28, 24, 28, 24),
                  child: Column(
                    children: [
                      CircleAvatar(
                        radius: 64,
                        backgroundColor: theme.colorScheme.primaryContainer,
                        child: Icon(icon, size: 64, color: theme.colorScheme.onPrimaryContainer),
                      ),
                      const SizedBox(height: 32),
                      Semantics(
                        header: true,
                        child: Text(
                          title,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(text, textAlign: TextAlign.center, style: theme.textTheme.bodyLarge),
                    ],
                  ),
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
          : FilledButton(
              onPressed: () => _pages.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut),
              child: Text(t.t('common.next')),
            ),
    );
  }
}
