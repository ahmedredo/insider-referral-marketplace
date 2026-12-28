import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/api_error.dart';
import '../../core/auth/apple_auth.dart';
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

  Future<void> _apple() => _with((c) => ref.read(appleAuthProvider).pick(c));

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
    final apple = ref.watch(appleConfigProvider).valueOrNull != null;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        titleSpacing: 20,
        title: const BrandLogo(),
        actions: const [ThemeToggleButton(), SettingsAction()],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsetsDirectional.fromSTEB(24, 32, 24, 24),
          children: [
            const Center(child: BrandMark(size: 64)),
            const SizedBox(height: 24),
            Semantics(
              header: true,
              child: Text(t.t('auth.loginTitle'), textAlign: TextAlign.center, style: theme.textTheme.headlineSmall),
            ),
            const SizedBox(height: 8),
            Text(
              t.t('app.slogan'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge?.copyWith(color: context.colors.muted),
            ),
            const SizedBox(height: 32),
            if (_error != null) ...[NoticeBanner(t.error(_error!)), const SizedBox(height: 16)],
            if (apple) ...[AppleButton(busy: _busy, onPressed: _apple), const SizedBox(height: 12)],
            GoogleButton(busy: _busy, onPressed: _google),
            const SizedBox(height: 14),
            const LegalAgreeNote(),
            const SizedBox(height: 24),
            TextButton(onPressed: () => context.go(Paths.register), child: Text('${t.t('auth.noAccount')} ${t.t('nav.register')}')),
          ],
        ),
      ),
    );
  }
}

/// "Continue with Apple" as Apple's guidelines want it: black with the Apple logo (white in dark mode), at least as
/// big and as high on the page as the Google button.
class AppleButton extends ConsumerWidget {
  const AppleButton({super.key, required this.onPressed, this.busy = false});

  final VoidCallback onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? Colors.black : Colors.white;
    return FilledButton(
      onPressed: busy ? null : onPressed,
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        backgroundColor: dark ? Colors.white : Colors.black,
        foregroundColor: fg,
        disabledBackgroundColor: (dark ? Colors.white : Colors.black).withValues(alpha: .6),
        disabledForegroundColor: fg,
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      ),
      child: busy
          ? SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5, color: fg, semanticsLabel: t.t('m.auth.apple')),
            )
          : Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.apple, size: 24, color: fg),
                const SizedBox(width: 8),
                Flexible(child: Text(t.t('m.auth.apple'), textAlign: TextAlign.center)),
              ],
            ),
    );
  }
}

/// "Continue with Google": the website's secondary button look, with Google's "G".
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
      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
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
      child: const Text('G', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white, height: 1)),
    ),
  );
}
