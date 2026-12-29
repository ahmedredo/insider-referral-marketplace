import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../app/shells.dart' show WideFrame;
import 'welcome_art.dart';
import '../../core/api/api_error.dart';
import '../../core/auth/google_auth.dart';
import '../../core/auth/google_web_button.dart';
import '../../core/i18n/i18n.dart';
import '../../core/auth/session.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../common/brand.dart';
import '../common/legal_links.dart';
import '../common/widgets.dart';
import 'auth_fields.dart';

/// Sign in with Google — no username or password (like the website). A Google account we don't know yet is sent
/// to sign-up to choose what they want to do.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  bool _busy = false;
  Object? _error;

  Future<void> _google() => _with((c) => ref.read(googleAuthProvider).pick(c));

  Future<void> _with(Future<SignInIdentity?> Function(BuildContext) pick) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = await pick(context);
      if (id == null) return;
      try {
        await ref.read(sessionProvider.notifier).social(id);
        // signed in: the router opens home
      } on ApiError catch (e) {
        if (!(e.code?.endsWith('_SIGNUP_REQUIRED') ?? false)) rethrow;
        ref.read(pendingSignUpProvider.notifier).state = id;
        if (mounted) context.go(Paths.register);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    return StickyActionScaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        titleSpacing: pagePadding,
        title: const BrandLogo(size: 32),
        actions: const [ThemeToggleButton(), SettingsAction(), SizedBox(width: 12)],
      ),
      body: WelcomeBody(
        center: false,
        children: [
          if (!WideFrame.isWide(context)) ...[
            WelcomeArt(height: (MediaQuery.sizeOf(context).height * .32).clamp(100.0, 300.0)),
            const SizedBox(height: 32),
          ],
          Semantics(header: true, child: Text(t.t('auth.loginTitle'), style: theme.textTheme.headlineSmall)),
          const SizedBox(height: 10),
          Text(t.t('m.welcome.sub'), style: theme.textTheme.bodyLarge?.copyWith(color: context.colors.muted)),
          if (_error != null) ...[const SizedBox(height: 20), NoticeBanner(t.error(_error!))],
          if (!LegalAgreeNote.fitsInBar(context)) ...[const SizedBox(height: 24), const LegalAgreeNote()],
        ],
      ),
      bottom: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GoogleButton(busy: _busy, onPressed: _google),
          const SizedBox(height: 6),
          TextButton(onPressed: () => context.go(Paths.register), child: Text(t.t('nav.register'))),
          if (LegalAgreeNote.fitsInBar(context)) const LegalAgreeNote(),
        ],
      ),
    );
  }
}

/// "Continue with Google": an outlined button with Google's "G", white in the dark theme too (Google's rule).
class GoogleButton extends ConsumerWidget {
  const GoogleButton({super.key, required this.onPressed, this.busy = false});

  final VoidCallback onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    // in a browser Google signs people in through its own button; a sign-in there continues like a tap here
    if (kIsWeb && !busy) return _WebGoogleButton(onPicked: onPressed, fallback: _button(t));
    return _button(t);
  }

  Widget _button(I18n t) {
    return OutlinedButton(
      onPressed: busy ? null : onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(54),
        backgroundColor: Colors.white,
        disabledBackgroundColor: Colors.white,
        foregroundColor: AppColors.light.text,
        side: BorderSide(color: AppColors.light.lineStrong, width: 1.5),
      ),
      child: busy
          ? SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5, semanticsLabel: t.t('m.auth.google')))
          : Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const _GoogleG(),
                const SizedBox(width: 12),
                // inside cards (the account page) the button is narrower: wrap instead of overflowing
                Flexible(child: Text(t.t('m.auth.google'), textAlign: TextAlign.center)),
              ],
            ),
    );
  }
}

/// Web: Google's own button once Google is ready (the app's button while it loads, or when Google is simulated).
class _WebGoogleButton extends ConsumerStatefulWidget {
  const _WebGoogleButton({required this.onPicked, required this.fallback});

  final VoidCallback onPicked;
  final Widget fallback;

  @override
  ConsumerState<_WebGoogleButton> createState() => _WebGoogleButtonState();
}

class _WebGoogleButtonState extends ConsumerState<_WebGoogleButton> {
  bool _ready = false;
  StreamSubscription<void>? _sub;

  @override
  void initState() {
    super.initState();
    final google = ref.read(googleAuthProvider);
    _sub = google.webPicks.listen((_) => widget.onPicked());
    google.prepareWeb().then((ok) {
      if (mounted && ok) setState(() => _ready = true);
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _ready ? Center(child: SizedBox(height: 52, child: googleRenderedButton(ref.watch(langProvider).name))) : widget.fallback;
}

/// Google's four-colour "G" drawn as text (no image asset needed).
class _GoogleG extends StatelessWidget {
  const _GoogleG();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ShaderMask(
      shaderCallback: (r) => const SweepGradient(
        colors: [Color(0xFFEA4335), Color(0xFFFBBC05), Color(0xFF34A853), Color(0xFF4285F4), Color(0xFFEA4335)],
        stops: [0, .25, .5, .75, 1],
      ).createShader(r),
      child: const Text(
        'G',
        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white, height: 1),
      ),
    ),
  );
}
