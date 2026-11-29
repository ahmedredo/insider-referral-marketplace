import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../common/forms.dart';
import '../common/widgets.dart';
import 'auth_fields.dart';

/// Sign-up: the role is chosen first, then the details.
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
  final _phone = TextEditingController();
  final _linkedin = TextEditingController();

  Role? _picked;
  bool _detailsStep = false;
  bool _obscure = true;
  bool _busy = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _picked = widget.initialRole;
  }

  @override
  void dispose() {
    for (final c in [_name, _email, _password, _phone, _linkedin]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(sessionProvider.notifier).register(RegisterRequest(
            email: _email.text.trim(),
            password: _password.text,
            role: _picked!,
            fullName: _name.text.trim(),
            phone: normalizeDigits(_phone.text.trim()),
            linkedinUrl: _linkedin.text.trim(),
            locale: ref.read(langProvider).name,
          ));
      TextInput.finishAutofillContext();
      // signed in with an unverified phone: the router opens the OTP screen
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _clearServerError(String _) {
    if (_error != null) setState(() => _error = null);
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    return PopScope(
      canPop: !_detailsStep,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _detailsStep = false);
      },
      child: _detailsStep ? _details(t) : _rolePicker(t),
    );
  }

  Widget _rolePicker(I18n t) {
    final theme = Theme.of(context);
    return StickyActionScaffold(
      appBar: AppBar(automaticallyImplyLeading: false, actions: const [SettingsAction()]),
      body: ListView(
        padding: const EdgeInsetsDirectional.fromSTEB(24, 8, 24, 24),
        children: [
          Semantics(
            header: true,
            child: Text(t.t('auth.registerTitle'), style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 8),
          Text(t.t('m.auth.chooseRole'), style: theme.textTheme.bodyLarge),
          const SizedBox(height: 24),
          _RoleCard(
            icon: Icons.work_outline_rounded,
            title: t.t('auth.roleCandidate'),
            text: t.t('landing.forCandidatesText'),
            selected: _picked == Role.candidate,
            onTap: () => setState(() => _picked = Role.candidate),
          ),
          const SizedBox(height: 12),
          _RoleCard(
            icon: Icons.badge_outlined,
            title: t.t('auth.roleReferrer'),
            text: t.t('landing.forReferrersText'),
            selected: _picked == Role.referrer,
            onTap: () => setState(() => _picked = Role.referrer),
          ),
        ],
      ),
      bottom: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton(
            onPressed: _picked == null ? null : () => setState(() => _detailsStep = true),
            child: Text(t.t('m.auth.continue')),
          ),
          TextButton(
            onPressed: () => context.go(Paths.login),
            child: Text('${t.t('auth.haveAccount')} ${t.t('nav.login')}'),
          ),
        ],
      ),
    );
  }

  Widget _details(I18n t) {
    final theme = Theme.of(context);
    final banner = formError(_error, t);
    final roleLabel = t.t(_picked == Role.referrer ? 'auth.roleReferrer' : 'auth.roleCandidate');
    return StickyActionScaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => setState(() => _detailsStep = false)),
        actions: const [SettingsAction()],
      ),
      body: AutofillGroup(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 24, 24),
            children: [
              Semantics(
                header: true,
                child: Text(t.t('auth.registerTitle'), style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: Text('${t.t('auth.iAm')}: $roleLabel', style: theme.textTheme.bodyLarge)),
                  TextButton(onPressed: () => setState(() => _detailsStep = false), child: Text(t.t('m.auth.change'))),
                ],
              ),
              const SizedBox(height: 8),
              if (banner != null) ...[NoticeBanner(banner), const SizedBox(height: 16)],
              AuthField(
                controller: _name,
                label: t.t('auth.fullName'),
                autofillHints: const [AutofillHints.name],
                keyboardType: TextInputType.name,
                validator: (v) => (v ?? '').trim().isEmpty ? t.t('m.val.fullName') : null,
                serverError: fieldError(_error, 'fullName', t),
                onChanged: _clearServerError,
              ),
              AuthField(
                controller: _email,
                label: t.t('auth.email'),
                ltr: true,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                validator: (v) => validateEmail(v, t),
                serverError: fieldError(_error, 'email', t),
                onChanged: _clearServerError,
              ),
              AuthField(
                controller: _password,
                label: t.t('auth.password'),
                helper: t.t('m.auth.passwordHint'),
                obscure: _obscure,
                autofillHints: const [AutofillHints.newPassword],
                validator: (v) => validatePassword(v, t),
                serverError: fieldError(_error, 'password', t),
                onChanged: _clearServerError,
                suffix: IconButton(
                  tooltip: t.t(_obscure ? 'm.auth.showPassword' : 'm.auth.hidePassword'),
                  icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
              AuthField(
                controller: _phone,
                label: t.t('auth.phone'),
                hint: t.t('m.auth.phoneHint'),
                ltr: true,
                keyboardType: TextInputType.phone,
                autofillHints: const [AutofillHints.telephoneNumber],
                inputFormatters: [PhoneFormatter()],
                validator: (v) => validatePhone(v, t),
                serverError: fieldError(_error, 'phone', t),
                onChanged: _clearServerError,
              ),
              AuthField(
                controller: _linkedin,
                label: t.t('auth.linkedin'),
                hint: t.t('m.auth.linkedinHint'),
                ltr: true,
                keyboardType: TextInputType.url,
                autofillHints: const [AutofillHints.url],
                validator: (v) => validateLinkedin(v, t),
                serverError: fieldError(_error, 'linkedinUrl', t),
                onChanged: _clearServerError,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
              ),
              NoticeBanner(t.t('m.auth.privacyNote'), tone: Tone.info, icon: Icons.lock_outline),
            ],
          ),
        ),
      ),
      bottom: BusyButton(label: t.t('nav.register'), busy: _busy, onPressed: _submit),
    );
  }
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({required this.icon, required this.title, required this.text, required this.selected, required this.onTap});

  final IconData icon;
  final String title, text;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      button: true,
      child: Card(
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: selected ? scheme.primary : scheme.outlineVariant, width: selected ? 2 : 1),
        ),
        color: selected ? scheme.primaryContainer.withValues(alpha: .35) : null,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsetsDirectional.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 32, color: scheme.primary),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text(text),
                    ],
                  ),
                ),
                Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off, color: selected ? scheme.primary : scheme.outline),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
