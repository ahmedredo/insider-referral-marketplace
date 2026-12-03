import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/paths.dart';
import '../../app/redirect.dart';
import '../../ios/iphone_widgets.dart';
import '../../core/app_mode.dart';
import '../../core/api/api_error.dart';
import '../../core/api/models.dart';
import '../../core/auth/google_auth.dart';
import '../../core/auth/session.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../common/forms.dart';
import '../common/sheets.dart';
import '../common/widgets.dart';
import 'auth_fields.dart';
import 'login_screen.dart' show GoogleButton;

/// Where "Continue" goes: home when signed in, otherwise the login screen.
String _homeOrLogin(WidgetRef ref) => switch (ref.read(sessionProvider)) {
  final SignedIn s => AppRedirect.homeFor(s, referring: ref.read(appModeProvider) == AppMode.referring),
  _ => Paths.login,
};

/// Leaves a page opened on its own (from a link) or pushed on top of another.
void _leave(BuildContext context, WidgetRef ref) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(_homeOrLogin(ref));
  }
}

// ---------------------------------------------------------------- forgot password

/// "Forgot your password?": we email a link (the answer is the same whether or not the email has an account).
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  bool _busy = false;
  bool _sent = false;
  Object? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(apiProvider).forgotPassword(_email.text.trim());
      if (mounted) setState(() => _sent = true);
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
        title: Text(t.t('pw.forgotTitle')),
        leading: BackButton(onPressed: () => _leave(context, ref)),
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsetsDirectional.all(24),
          children: [
            if (_sent) ...[
              NoticeBanner(t.t('pw.forgotSent', {'email': _email.text.trim()}), tone: Tone.good, icon: Icons.mark_email_read_outlined),
              const SizedBox(height: 12),
              Text(t.t('pw.forgotSpam'), style: theme.textTheme.bodySmall),
            ] else ...[
              Text(t.t('pw.forgotText'), style: theme.textTheme.bodyMedium),
              const SizedBox(height: 20),
              if (_error != null) ...[NoticeBanner(t.error(_error!)), const SizedBox(height: 16)],
              AuthField(
                controller: _email,
                label: t.t('auth.email'),
                ltr: true,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _send(),
                validator: (v) => validateEmail(v, t),
              ),
            ],
          ],
        ),
      ),
      bottom: _sent
          ? OutlinedButton(onPressed: () => context.go(Paths.login), child: Text(t.t('pw.backToLogin')))
          : BusyButton(label: t.t('pw.sendLink'), busy: _busy, onPressed: _send),
    );
  }
}

// ---------------------------------------------------------------- new password (shared form)

/// New password typed twice, with the website's rule (8-100 characters).
class _NewPasswordFields extends ConsumerStatefulWidget {
  const _NewPasswordFields({required this.password, required this.confirm, this.onSubmitted});

  final TextEditingController password, confirm;
  final VoidCallback? onSubmitted;

  @override
  ConsumerState<_NewPasswordFields> createState() => _NewPasswordFieldsState();
}

class _NewPasswordFieldsState extends ConsumerState<_NewPasswordFields> {
  bool _show = false;

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    return Column(
      children: [
        AuthField(
          controller: widget.password,
          label: t.t('pw.new'),
          helper: t.t('pw.rule'),
          obscure: !_show,
          autofillHints: const [AutofillHints.newPassword],
          validator: (v) => validatePassword(v, t) ?? ((v ?? '').length > 100 ? t.t('pw.rule') : null),
          suffix: IconButton(
            tooltip: t.t(_show ? 'm.auth.hidePassword' : 'm.auth.showPassword'),
            icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
            onPressed: () => setState(() => _show = !_show),
          ),
        ),
        AuthField(
          controller: widget.confirm,
          label: t.t('pw.confirm'),
          obscure: !_show,
          autofillHints: const [AutofillHints.newPassword],
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => widget.onSubmitted?.call(),
          validator: (v) => v != widget.password.text ? t.t('pw.mismatch') : null,
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- reset password (emailed link)

/// Opened from the emailed link: choose a new password. Every session ends on the server, so this phone signs out.
class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({super.key, this.token});

  final String? token;

  @override
  ConsumerState<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  Object? _error;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final t = ref.read(i18nProvider);
    try {
      await ref.read(apiProvider).resetPassword(widget.token!, _password.text);
      final session = ref.read(sessionProvider.notifier);
      if (ref.read(sessionProvider) is SignedIn) await session.signOut(callServer: false);
      if (!mounted) return;
      showToast(context, t.t('pw.resetDone'));
      context.go(Paths.login);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final token = widget.token;
    final expired = _error != null && ApiError.of(_error!).code == 'INVALID_TOKEN';
    final appBar = AppBar(
      title: Text(t.t('pw.resetTitle')),
      leading: BackButton(onPressed: () => _leave(context, ref)),
    );
    if (token == null || token.isEmpty) {
      return Scaffold(
        appBar: appBar,
        body: MessageView(
          icon: Icons.link_off_rounded,
          text: t.t('err.INVALID_TOKEN'),
          actionLabel: t.t('pw.askNew'),
          onAction: () => context.go(Paths.forgotPassword),
        ),
      );
    }
    return StickyActionScaffold(
      appBar: appBar,
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsetsDirectional.all(24),
          children: [
            if (_error != null) ...[
              NoticeBanner(t.error(_error!)),
              if (expired)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(onPressed: () => context.go(Paths.forgotPassword), child: Text(t.t('pw.askNew'))),
                ),
              const SizedBox(height: 16),
            ],
            _NewPasswordFields(password: _password, confirm: _confirm, onSubmitted: _save),
          ],
        ),
      ),
      bottom: BusyButton(label: t.t('pw.save'), busy: _busy, onPressed: _save),
    );
  }
}

// ---------------------------------------------------------------- confirm email (emailed link)

/// Opened from the confirmation email: confirms the address (no sign-in needed).
class VerifyEmailScreen extends ConsumerStatefulWidget {
  const VerifyEmailScreen({super.key, this.token});

  final String? token;

  @override
  ConsumerState<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

enum _VerifyState { working, done, failed }

class _VerifyEmailScreenState extends ConsumerState<VerifyEmailScreen> {
  _VerifyState _state = _VerifyState.working;

  @override
  void initState() {
    super.initState();
    _confirm();
  }

  Future<void> _confirm() async {
    final token = widget.token;
    if (token == null || token.isEmpty) {
      setState(() => _state = _VerifyState.failed);
      return;
    }
    try {
      await ref.read(apiProvider).verifyEmail(token);
      final me = ref.read(meProvider);
      if (me != null) await ref.read(sessionProvider.notifier).updateMe(me.copyWith(emailVerified: true));
      if (mounted) setState(() => _state = _VerifyState.done);
    } catch (_) {
      if (mounted) setState(() => _state = _VerifyState.failed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final colors = context.colors;
    final (icon, color, title, text) = switch (_state) {
      _VerifyState.working => (Icons.mark_email_unread_outlined, colors.muted, t.t('verifyEmail.working'), ''),
      _VerifyState.done => (Icons.mark_email_read_rounded, colors.good, t.t('verifyEmail.doneTitle'), t.t('verifyEmail.doneText')),
      _VerifyState.failed => (Icons.link_off_rounded, colors.warn, t.t('verifyEmail.failedTitle'), t.t('verifyEmail.failedText')),
    };
    return Scaffold(
      appBar: AppBar(automaticallyImplyLeading: false),
      body: SafeArea(
        child: Center(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsetsDirectional.all(32),
            children: [
              Icon(icon, size: 64, color: color),
              const SizedBox(height: 16),
              Text(title, textAlign: TextAlign.center, style: theme.textTheme.headlineSmall),
              if (text.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  text,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(color: colors.muted),
                ),
              ],
              if (_state != _VerifyState.working) ...[
                const SizedBox(height: 24),
                FilledButton(onPressed: () => context.go(_homeOrLogin(ref)), child: Text(t.t('verifyEmail.continue'))),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- change / set password

/// Account → change password (or set one, for accounts created with Google).
class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  ConsumerState<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  late final bool _hasPassword = ref.read(meProvider)?.hasPassword ?? true;
  bool _busy = false;
  Object? _error;

  @override
  void dispose() {
    for (final c in [_current, _password, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final t = ref.read(i18nProvider);
    try {
      await ref.read(apiProvider).changePassword(currentPassword: _hasPassword ? _current.text : null, newPassword: _password.text);
      final me = ref.read(meProvider);
      if (me != null) await ref.read(sessionProvider.notifier).updateMe(me.copyWith(hasPassword: true));
      if (!mounted) return;
      showToast(context, t.t('pw.changed'));
      _leave(context, ref);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    return StickyActionScaffold(
      appBar: AppBar(title: Text(t.t(_hasPassword ? 'pw.changeTitle' : 'pw.setTitle'))),
      body: Form(
        key: _form,
        child: AutofillGroup(
          child: ListView(
            padding: const EdgeInsetsDirectional.all(24),
            children: [
              if (_error != null) ...[NoticeBanner(t.error(_error!)), const SizedBox(height: 16)],
              if (_hasPassword) ...[
                AuthField(
                  controller: _current,
                  label: t.t('pw.current'),
                  obscure: true,
                  autofillHints: const [AutofillHints.password],
                  validator: (v) => validateRequired(v, t),
                ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(onPressed: () => context.push(Paths.forgotPassword), child: Text(t.t('pw.forgotLink'))),
                ),
                const SizedBox(height: 8),
              ],
              _NewPasswordFields(password: _password, confirm: _confirm, onSubmitted: _save),
            ],
          ),
        ),
      ),
      bottom: BusyButton(label: t.t('pw.save'), busy: _busy, onPressed: _save),
    );
  }
}

// ---------------------------------------------------------------- the two sign-up steps

final _linkedinProvider = FutureProvider.autoDispose<LinkedinState>((ref) {
  ref.watch(sessionKeyProvider);
  return ref.read(apiProvider).linkedin();
});

/// The two sign-up steps, independent of each other, each with its own status (the website's /account):
/// 1. Email: confirmed by Google (sign up with it, or link it here) or by the emailed link.
/// 2. LinkedIn: add the profile, send our page a code from it, our team confirms.
class AccountSetupScreen extends ConsumerStatefulWidget {
  const AccountSetupScreen({super.key, this.welcome = false});

  /// Just signed up.
  final bool welcome;

  @override
  ConsumerState<AccountSetupScreen> createState() => _AccountSetupScreenState();
}

class _AccountSetupScreenState extends ConsumerState<AccountSetupScreen> with WidgetsBindingObserver {
  final _url = TextEditingController();
  bool _busy = false;
  String? _savedUrl;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _url.addListener(() => setState(() {}));
    ref.read(sessionProvider.notifier).reloadMe().then((_) {}, onError: (_) {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _url.dispose();
    super.dispose();
  }

  /// Back from LinkedIn or the mail app: check again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    ref.invalidate(_linkedinProvider);
    ref.read(sessionProvider.notifier).reloadMe().then((_) {}, onError: (_) {});
  }

  void _keep(LinkedinState l) {
    if (_savedUrl != l.linkedinUrl) {
      _savedUrl = l.linkedinUrl;
      _url.text = l.linkedinUrl ?? '';
    }
    final me = ref.read(meProvider);
    if (me != null && (me.linkedinStatus != l.status || me.linkedinUrl != l.linkedinUrl)) {
      ref.read(sessionProvider.notifier).updateMe(me.copyWith(linkedinStatus: l.status, linkedinUrl: () => l.linkedinUrl));
    }
  }

  bool get _urlChanged {
    final now = (_savedUrl ?? '').toLowerCase();
    final typed = _url.text.trim().replaceAll(RegExp(r'/+$'), '').toLowerCase();
    return typed.isNotEmpty && typed != now;
  }

  Future<void> _run<T>(Future<T> Function() call, {void Function(T)? ok, String? doneKey}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final t = ref.read(i18nProvider);
    try {
      final v = await call();
      ok?.call(v);
      if (doneKey != null && mounted) showToast(context, t.t(doneKey));
    } catch (e) {
      if (mounted) showToast(context, t.error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveUrl() {
    final t = ref.read(i18nProvider);
    final msg = validateLinkedin(_url.text, t);
    if (msg != null) {
      showToast(context, msg);
      return Future.value();
    }
    return _run(() => ref.read(apiProvider).setLinkedin(_url.text.trim()), ok: _apply, doneKey: 'setup.linkedinSaved');
  }

  Future<void> _getCode() => _run(() => ref.read(apiProvider).startLinkedin(), ok: _apply);

  void _apply(LinkedinState l) {
    _keep(l);
    ref.invalidate(_linkedinProvider);
  }

  Future<void> _resend() => _run(() => ref.read(apiProvider).resendVerification(), doneKey: 'verifyEmail.resent');

  Future<void> _linkGoogle() => _run(
    () async {
      final id = await ref.read(googleAuthProvider).pick(context);
      if (id == null) return false;
      final me = await ref.read(apiProvider).linkGoogle(id.idToken);
      await ref.read(sessionProvider.notifier).updateMe(me);
      return true;
    },
    ok: (linked) {
      if (linked && mounted) showToast(context, ref.read(i18nProvider).t('setup.googleLinkedOk'));
    },
  );

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final me = ref.watch(meProvider);
    final li = ref.watch(_linkedinProvider);
    ref.listen(_linkedinProvider, (_, next) {
      if (next.valueOrNull case final l?) _keep(l);
    });
    if (me == null) return const Scaffold();
    final google = ref.watch(googleClientIdProvider).valueOrNull != null;
    final status = li.valueOrNull?.status ?? me.linkedinStatus;

    return Scaffold(
      appBar: AppBar(title: Text(t.t('setup.title'))),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(_linkedinProvider);
          await ref.read(sessionProvider.notifier).reloadMe().catchError((_) => null);
        },
        child: ListView(
          padding: const EdgeInsetsDirectional.all(16),
          children: [
            Text(t.t('setup.intro'), style: theme.textTheme.bodyMedium?.copyWith(color: context.colors.muted)),
            if (widget.welcome) ...[const SizedBox(height: 12), NoticeBanner(t.t('setup.welcome'), tone: Tone.good)],
            const SizedBox(height: 16),

            // step 1: the Google email (username accounts, e.g. admins, have none)
            if (me.email == null)
              _StepCard(
                number: 1,
                done: true,
                title: t.t('auth.username'),
                badge: const SizedBox.shrink(),
                children: [
                  Ltr('@${me.username}', style: theme.textTheme.titleSmall),
                  Text(t.t('setup.noEmailText'), style: theme.textTheme.bodySmall?.copyWith(color: context.colors.muted)),
                ],
              )
            else
            _StepCard(
              number: 1,
              done: me.emailVerified,
              title: t.t('setup.emailTitle'),
              badge: ToneChip(
                t.t(me.emailVerified ? 'setup.email.VERIFIED' : 'setup.email.UNVERIFIED'),
                me.emailVerified ? Tone.good : Tone.warn,
              ),
              children: [
                Ltr(me.email!, style: theme.textTheme.titleSmall),
                if (me.googleLinked) Text(t.t('setup.googleLinked'), style: theme.textTheme.bodySmall),
                if (!me.emailVerified) ...[
                  Text(t.t('setup.emailPending'), style: theme.textTheme.bodySmall),
                  OutlinedButton(onPressed: _busy ? null : _resend, child: Text(t.t('verifyEmail.resend'))),
                ] else
                  Text(t.t('setup.emailDoneText'), style: theme.textTheme.bodySmall?.copyWith(color: context.colors.muted)),
                IPhoneEmailHelp(email: me.email, verified: me.emailVerified),
                if (!me.googleLinked && google) ...[
                  Text(t.t('setup.linkGoogleHint'), style: theme.textTheme.bodySmall),
                  GoogleButton(busy: _busy, onPressed: _linkGoogle),
                ],
              ],
            ),
            const SizedBox(height: 12),

            // step 2: LinkedIn
            _StepCard(
              number: 2,
              done: status == LinkedinStatus.verified,
              title: t.t('setup.linkedinTitle'),
              badge: ToneChip(t.t('setup.li.${status.wire}'), switch (status) {
                LinkedinStatus.verified => Tone.good,
                LinkedinStatus.pending => Tone.info,
                LinkedinStatus.rejected => Tone.bad,
                _ => Tone.warn,
              }),
              children: switch (li) {
                // error first: reading `value` of a failed load rethrows the error
                AsyncValue(:final error?) => [ErrorView(error: error, onRetry: () => ref.invalidate(_linkedinProvider))],
                AsyncValue(:final valueOrNull?) => _linkedinStep(valueOrNull, t, theme),
                _ => [const Skeleton(height: 48)],
              },
            ),
            if (me.holds(Role.referrer)) ...[
              const SizedBox(height: 12),
              Text(t.t('setup.referrerNote'), style: theme.textTheme.bodySmall),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(onPressed: () => context.push(Paths.referrerVerification), child: Text(t.t('setup.workCheck'))),
              ),
            ],
            const SizedBox(height: 8),
            Text(t.t('setup.independent'), style: theme.textTheme.bodySmall?.copyWith(color: context.colors.muted)),
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.password_rounded),
              title: Text(t.t(me.hasPassword ? 'pw.changeTitle' : 'pw.setTitle')),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => context.push(Paths.changePassword),
            ),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: () => _leave(context, ref), child: Text(t.t('setup.continue'))),
          ],
        ),
      ),
    );
  }

  List<Widget> _linkedinStep(LinkedinState l, I18n t, ThemeData theme) {
    if (l.status == LinkedinStatus.verified) {
      return [
        Ltr(l.linkedinUrl ?? '', style: theme.textTheme.titleSmall),
        Text(t.t('setup.liDoneText'), style: theme.textTheme.bodySmall?.copyWith(color: context.colors.muted)),
      ];
    }
    final check = l.check;
    return [
      if (l.status == LinkedinStatus.rejected && (check?.reason ?? '').isNotEmpty)
        NoticeBanner(t.t('verify.reason', {'reason': check!.reason})),
      TextField(
        controller: _url,
        keyboardType: TextInputType.url,
        textDirection: TextDirection.ltr,
        autocorrect: false,
        decoration: InputDecoration(labelText: t.t('auth.linkedin'), hintText: t.t('m.auth.linkedinHint')),
      ),
      if (_urlChanged) FilledButton(onPressed: _busy ? null : _saveUrl, child: Text(t.t('setup.saveLinkedin'))),
      if ((l.linkedinUrl ?? '').isNotEmpty && !_urlChanged) ...[
        if (l.status == LinkedinStatus.pending && check != null && !check.expired)
          _CodeBox(check: check, linkedinUrl: l.linkedinUrl!)
        else ...[
          if (l.status == LinkedinStatus.pending && (check?.expired ?? false)) NoticeBanner(t.t('verify.expired')),
          Text(t.t('setup.liHow'), style: theme.textTheme.bodySmall),
          FilledButton(onPressed: _busy ? null : _getCode, child: Text(t.t('verify.generate'))),
        ],
      ],
    ];
  }
}

/// One numbered step: a check mark once done, its status badge, then its content.
class _StepCard extends StatelessWidget {
  const _StepCard({required this.number, required this.done, required this.title, required this.badge, required this.children});

  final int number;
  final bool done;
  final String title;
  final Widget badge;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 14,
                  backgroundColor: done ? c.good : c.brandSoft,
                  child: done
                      ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
                      : Text(
                          '$number',
                          style: TextStyle(color: c.brand, fontWeight: FontWeight.w700),
                        ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Semantics(header: true, child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
                ),
                badge,
              ],
            ),
            for (final w in children) Padding(padding: const EdgeInsetsDirectional.only(top: 10), child: w),
          ],
        ),
      ),
    );
  }
}

/// The LinkedIn code to send to our page, with copy and "open our page".
class _CodeBox extends ConsumerWidget {
  const _CodeBox({required this.check, required this.linkedinUrl});

  final Verification check;
  final String linkedinUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final code = check.otp ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: '${t.t('m.verify.codeLabel')}: ${code.split('').join(' ')}',
          excludeSemantics: true,
          child: Center(
            child: Ltr(
              code,
              style: theme.textTheme.displaySmall?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: 8,
                color: theme.colorScheme.primary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(t.t('verify.instructions', {'linkedin': linkedinUrl}), style: theme.textTheme.bodySmall),
        if ((check.companyName ?? '').isNotEmpty)
          Text(t.t('setup.sameAsWork', {'company': check.companyName}), style: theme.textTheme.bodySmall),
        if (check.expiresAt != null) Text(t.t('verify.expires', {'t': t.date(check.expiresAt)}), style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: code));
                  hapticSuccess();
                  if (context.mounted) showToast(context, t.t('m.common.copied'));
                },
                icon: const Icon(Icons.copy_rounded),
                label: Text(t.t('m.common.copy')),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                onPressed: () async {
                  final uri = Uri.tryParse(check.platformLinkedinUrl);
                  final ok = uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication);
                  if (!ok && context.mounted) showToast(context, t.t('err.generic'));
                },
                icon: const Icon(Icons.open_in_new_rounded),
                label: Text(t.t('verify.openPage')),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
