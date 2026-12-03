import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/api_error.dart';
import '../../core/auth/google_auth.dart';
import '../../core/auth/session.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../common/brand.dart';
import '../common/forms.dart';
import '../common/widgets.dart';
import 'auth_fields.dart';

/// Log in with email and password, or with Google (like the website). A Google account we don't know yet is sent
/// to sign-up to finish the form.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _showPassword = false;
  Object? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      // signed in: the router opens home
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _login() async {
    if (!_form.currentState!.validate()) return;
    await _run(() => ref.read(sessionProvider.notifier).login(_email.text.trim(), _password.text));
  }

  Future<void> _google() => _run(() async {
    final id = await ref.read(googleAuthProvider).pick(context);
    if (id == null) return;
    try {
      await ref.read(sessionProvider.notifier).google(id.idToken);
    } on ApiError catch (e) {
      if (e.code != 'GOOGLE_SIGNUP_REQUIRED') rethrow;
      ref.read(pendingGoogleProvider.notifier).state = id;
      if (mounted) context.go(Paths.register);
    }
  });

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final google = ref.watch(googleClientIdProvider).valueOrNull != null;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        titleSpacing: 20,
        title: const BrandLogo(),
        actions: const [ThemeToggleButton(), SettingsAction()],
      ),
      body: SafeArea(
        child: Form(
          key: _form,
          child: AutofillGroup(
            child: ListView(
              padding: const EdgeInsetsDirectional.fromSTEB(24, 24, 24, 24),
              children: [
                const Center(child: BrandMark(size: 56)),
                const SizedBox(height: 20),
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
                const SizedBox(height: 28),
                if (_error != null) ...[NoticeBanner(t.error(_error!)), const SizedBox(height: 16)],
                AuthField(
                  controller: _email,
                  label: t.t('auth.email'),
                  ltr: true,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  validator: (v) => validateEmail(v, t),
                ),
                AuthField(
                  controller: _password,
                  label: t.t('auth.password'),
                  obscure: !_showPassword,
                  autofillHints: const [AutofillHints.password],
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _login(),
                  validator: (v) => validateRequired(v, t),
                  suffix: IconButton(
                    tooltip: t.t(_showPassword ? 'm.auth.hidePassword' : 'm.auth.showPassword'),
                    icon: Icon(_showPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                    onPressed: () => setState(() => _showPassword = !_showPassword),
                  ),
                ),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(onPressed: () => context.push(Paths.forgotPassword), child: Text(t.t('pw.forgotLink'))),
                ),
                const SizedBox(height: 8),
                BusyButton(label: t.t('nav.login'), busy: _busy, onPressed: _login),
                if (google) ...[const SizedBox(height: 12), GoogleButton(busy: _busy, onPressed: _google)],
                const SizedBox(height: 24),
                TextButton(onPressed: () => context.go(Paths.register), child: Text('${t.t('auth.noAccount')} ${t.t('nav.register')}')),
              ],
            ),
          ),
        ),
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
