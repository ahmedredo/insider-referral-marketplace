import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/auth/session.dart';
import '../../core/preferences.dart';
import '../common/forms.dart';
import '../common/widgets.dart';
import 'auth_fields.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  Object? _error;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(sessionProvider.notifier).login(_username.text.trim(), _password.text);
      TextInput.finishAutofillContext();
      // the router moves on by itself once the session is signed in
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
    final banner = formError(_error, t);

    return StickyActionScaffold(
      appBar: AppBar(automaticallyImplyLeading: false, actions: const [SettingsAction()]),
      body: AutofillGroup(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsetsDirectional.fromSTEB(24, 8, 24, 24),
            children: [
              Semantics(
                header: true,
                child: Text(t.t('auth.loginTitle'), style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
              ),
              const SizedBox(height: 8),
              Text(t.t('app.slogan'), style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              const SizedBox(height: 24),
              if (banner != null) ...[NoticeBanner(banner), const SizedBox(height: 16)],
              AuthField(
                controller: _username,
                label: t.t('auth.username'),
                ltr: true,
                keyboardType: TextInputType.visiblePassword, // no autocorrect / auto-capitalisation on usernames
                autofillHints: const [AutofillHints.username],
                validator: (v) => validateRequired(v, t),
              ),
              AuthField(
                controller: _password,
                label: t.t('auth.password'),
                obscure: _obscure,
                autofillHints: const [AutofillHints.password],
                validator: (v) => validateRequired(v, t),
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
                suffix: IconButton(
                  tooltip: t.t(_obscure ? 'm.auth.showPassword' : 'm.auth.hidePassword'),
                  icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
            ],
          ),
        ),
      ),
      bottom: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BusyButton(label: t.t('nav.login'), busy: _busy, onPressed: _submit),
          TextButton(onPressed: () => context.go(Paths.register), child: Text('${t.t('auth.noAccount')} ${t.t('nav.register')}')),
        ],
      ),
    );
  }
}
