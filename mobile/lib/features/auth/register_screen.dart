import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/api_error.dart';
import '../../core/api/models.dart';
import '../../core/auth/google_auth.dart';
import '../../core/auth/session.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../common/brand.dart';
import '../common/forms.dart';
import '../common/widgets.dart';
import 'auth_fields.dart';
import 'login_screen.dart' show GoogleButton;

/// What the new account is for: look for a job, refer, or both (one account holds both roles).
enum SignUpAs { candidate, referrer, both }

/// Sign-up step 1 (email), like the website: what you want to do, your name, then email + password or Google.
/// LinkedIn is step 2, on the account page that opens next.
class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key, this.initialRole});

  final Role? initialRole;

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();

  late SignUpAs _as = widget.initialRole == Role.referrer ? SignUpAs.referrer : SignUpAs.candidate;
  bool _busy = false;
  bool _showPassword = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    final pending = ref.read(pendingGoogleProvider);
    if (pending?.name != null) _name.text = pending!.name!;
  }

  @override
  void dispose() {
    for (final c in [_name, _email, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  /// "Both" starts as a job seeker and gets the referrer role too.
  Role get _role => _as == SignUpAs.referrer ? Role.referrer : Role.candidate;
  bool get _both => _as == SignUpAs.both;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _create() async {
    if (!_form.currentState!.validate()) return;
    final pending = ref.read(pendingGoogleProvider);
    await _run(() async {
      final session = ref.read(sessionProvider.notifier);
      if (pending != null) {
        await session.google(
          pending.idToken,
          signUp: GoogleSignUp(role: _role, fullName: _name.text.trim(), bothRoles: _both),
        );
      } else {
        await session.register(
          RegisterRequest(email: _email.text.trim(), password: _password.text, role: _role, fullName: _name.text.trim(), bothRoles: _both),
        );
      }
      ref.read(pendingGoogleProvider.notifier).state = null;
      // step 1 done: the account page shows both steps (email, LinkedIn), each with its own status
      if (mounted) context.go(Paths.accountWelcome);
    });
  }

  /// A Google account we already know just signs in; a new one fills in the rest of this form.
  Future<void> _google() => _run(() async {
    final id = await ref.read(googleAuthProvider).pick(context);
    if (id == null) return;
    try {
      await ref.read(sessionProvider.notifier).google(id.idToken);
    } on ApiError catch (e) {
      if (e.code != 'GOOGLE_SIGNUP_REQUIRED') rethrow;
      ref.read(pendingGoogleProvider.notifier).state = id;
      if (_name.text.isEmpty && id.name != null) _name.text = id.name!;
    }
  });

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final pending = ref.watch(pendingGoogleProvider);
    final google = ref.watch(googleClientIdProvider).valueOrNull != null;
    final banner = formError(_error, t);

    Widget choice(SignUpAs value, IconData icon, String title, {String? extra}) => Padding(
      padding: const EdgeInsetsDirectional.only(bottom: 10),
      child: ChoiceCard(
        icon: icon,
        title: title,
        extra: extra,
        dense: true,
        selected: _as == value,
        onTap: () => setState(() => _as = value),
      ),
    );

    return StickyActionScaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        titleSpacing: 20,
        title: const BrandLogo(),
        actions: const [ThemeToggleButton(), SettingsAction()],
      ),
      body: Form(
        key: _form,
        child: AutofillGroup(
          child: ListView(
            padding: const EdgeInsetsDirectional.fromSTEB(24, 16, 24, 24),
            children: [
              Semantics(header: true, child: Text(t.t('auth.registerTitle'), style: theme.textTheme.headlineSmall)),
              const SizedBox(height: 6),
              Text(t.t('setup.registerHint'), style: theme.textTheme.bodySmall),
              const SizedBox(height: 16),
              if (banner != null) ...[NoticeBanner(banner), const SizedBox(height: 12)],
              if (pending != null) ...[
                Container(
                  padding: const EdgeInsetsDirectional.fromSTEB(14, 6, 6, 6),
                  decoration: BoxDecoration(color: context.colors.goodSoft, borderRadius: AppRadius.sm),
                  child: Row(
                    children: [
                      Icon(Icons.check_circle_outline_rounded, size: 20, color: context.colors.good),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          t.t('auth.googleFinish', {'email': pending.email}),
                          style: TextStyle(color: context.colors.good, fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    onPressed: () => ref.read(pendingGoogleProvider.notifier).state = null,
                    child: Text(t.t('auth.googleCancel')),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Semantics(header: true, child: Text(t.t('auth.iAm'), style: theme.textTheme.titleMedium)),
              const SizedBox(height: 10),
              choice(SignUpAs.candidate, Icons.search_rounded, t.t('auth.roleCandidate')),
              choice(SignUpAs.referrer, Icons.badge_outlined, t.t('auth.roleReferrer')),
              choice(SignUpAs.both, Icons.swap_horiz_rounded, t.t('auth.roleBoth')),
              Text(t.t('auth.bothRolesHint'), style: theme.textTheme.bodySmall),
              const SizedBox(height: 20),
              AuthField(
                controller: _name,
                label: t.t('auth.fullName'),
                autofillHints: const [AutofillHints.name],
                keyboardType: TextInputType.name,
                validator: (v) => (v ?? '').trim().isEmpty ? t.t('m.val.fullName') : null,
                serverError: fieldError(_error, 'fullName', t),
              ),
              if (pending == null) ...[
                AuthField(
                  controller: _email,
                  label: t.t('auth.email'),
                  ltr: true,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  validator: (v) => validateEmail(v, t),
                  serverError: fieldError(_error, 'email', t),
                ),
                AuthField(
                  controller: _password,
                  label: t.t('auth.password'),
                  helper: t.t('pw.rule'),
                  obscure: !_showPassword,
                  autofillHints: const [AutofillHints.newPassword],
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _create(),
                  validator: (v) => validatePassword(v, t),
                  serverError: fieldError(_error, 'password', t),
                  suffix: IconButton(
                    tooltip: t.t(_showPassword ? 'm.auth.hidePassword' : 'm.auth.showPassword'),
                    icon: Icon(_showPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                    onPressed: () => setState(() => _showPassword = !_showPassword),
                  ),
                ),
                if (google) ...[GoogleButton(busy: _busy, onPressed: _google), const SizedBox(height: 8)],
              ],
            ],
          ),
        ),
      ),
      bottom: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BusyButton(label: t.t('nav.register'), busy: _busy, onPressed: _create),
          TextButton(onPressed: () => context.go(Paths.login), child: Text('${t.t('auth.haveAccount')} ${t.t('nav.login')}')),
        ],
      ),
    );
  }
}

/// A choice shown as a card (the website's `label.choice`): brand-soft and a brand border when chosen.
class ChoiceCard extends StatelessWidget {
  const ChoiceCard({
    super.key,
    required this.icon,
    required this.title,
    this.text,
    required this.selected,
    required this.onTap,
    this.extra,
    this.dense = false,
  });

  final IconData icon;
  final String title;
  final String? text, extra;
  final bool selected, dense;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      button: true,
      child: Material(
        color: selected ? c.brandSoft : c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.md,
          side: BorderSide(color: selected ? c.brand : c.line, width: selected ? 2 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsetsDirectional.all(dense ? 12 : 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: dense ? 24 : 30, color: c.brand),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.titleMedium?.copyWith(color: selected ? c.brandSoftInk : null)),
                      if (text != null) ...[
                        const SizedBox(height: 3),
                        Text(text!, style: theme.textTheme.bodyMedium?.copyWith(color: c.muted)),
                      ],
                      if (extra != null) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Icon(Icons.check_rounded, size: 16, color: c.brand),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(extra!, style: theme.textTheme.labelLarge?.copyWith(color: c.brand, fontSize: 13)),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off, color: selected ? c.brand : c.lineStrong),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
