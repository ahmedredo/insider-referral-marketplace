import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../core/api/api_error.dart';
import '../../core/api/models.dart';
import '../../core/auth/apple_auth.dart';
import '../../core/auth/google_auth.dart';
import '../../core/auth/session.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../common/brand.dart';
import '../common/forms.dart';
import '../common/widgets.dart';
import '../common/company_picker.dart';
import 'auth_fields.dart';
import 'login_screen.dart' show AppleButton, GoogleButton;

/// Sign-up, the same three short steps as the website:
/// 1. what you want to do — look for a job, or refer people (job search included);
/// 2. Continue with Google, or Apple on iPhone (no username, no password);
/// 3. one page about you. Referrers add where they work and how job seekers see them (their name, or anonymous
///    under a name they pick); the company code comes on the next page.
class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key, this.initialRole});

  final Role? initialRole;

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _linkedin = TextEditingController();
  final _title = TextEditingController();
  final _nickname = TextEditingController();

  Role? _as;
  bool _details = false;
  bool _anonymous = false;
  CompanyChoice? _company;
  bool _companyMissing = false;
  bool _showRoleTitle = true;
  List<String> _suggestions = const [];
  bool _busy = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _as = widget.initialRole;
    final pending = ref.read(pendingSignUpProvider);
    if (pending?.name != null) _name.text = pending!.name!;
  }

  @override
  void dispose() {
    for (final c in [_name, _linkedin, _title, _nickname]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _referrer => _as == Role.referrer;

  /// After choosing: Google / Apple first (unless they already said who you are), then the details page.
  Future<void> _continue([SignInProvider via = SignInProvider.google]) async {
    if (ref.read(pendingSignUpProvider) != null) {
      setState(() => _details = true);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = via == SignInProvider.apple
          ? await ref.read(appleAuthProvider).pick(context)
          : await ref.read(googleAuthProvider).pick(context);
      if (id == null) return;
      try {
        // an account we already know just signs in
        await ref.read(sessionProvider.notifier).social(id);
      } on ApiError catch (e) {
        if (!(e.code?.endsWith('_SIGNUP_REQUIRED') ?? false)) rethrow;
        ref.read(pendingSignUpProvider.notifier).state = id;
        if (_name.text.isEmpty && id.name != null) _name.text = id.name!;
        if (mounted) setState(() => _details = true);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setAnonymous(bool on) async {
    setState(() => _anonymous = on);
    if (on && _suggestions.isEmpty) {
      try {
        final s = await ref.read(apiProvider).nicknameSuggestions();
        if (mounted) setState(() => _suggestions = s);
      } catch (_) {}
    }
  }

  Future<void> _create() async {
    final pending = ref.read(pendingSignUpProvider);
    if (pending == null) {
      setState(() => _details = false);
      return;
    }
    final formOk = _form.currentState!.validate();
    setState(() => _companyMissing = _referrer && _company == null);
    if (_busy || !formOk || _companyMissing) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(sessionProvider.notifier)
          .social(
            pending,
            signUp: GoogleSignUp(
              role: _as!,
              fullName: _name.text.trim(),
              linkedinUrl: _linkedin.text.trim(),
              companyId: _referrer ? _company?.id : null,
              companyName: _referrer ? _company?.name : null,
              roleTitle: _referrer ? _title.text.trim() : null,
              showRoleTitle: _referrer ? _showRoleTitle : null,
              anonymous: _referrer && _anonymous,
              nickname: _nickname.text.trim(),
            ),
          );
      ref.read(pendingSignUpProvider.notifier).state = null;
      // referrers see their company code next; job seekers start by adding a CV link (like the website)
      if (mounted) context.go(_referrer ? Paths.referrerVerification : Paths.candidateProfile);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _changeGoogle() {
    ref.read(pendingSignUpProvider.notifier).state = null;
    setState(() => _details = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    return PopScope(
      canPop: !_details,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _details = false);
      },
      child: _details ? _detailsPage(t) : _choosePage(t),
    );
  }

  AppBar _appBar({VoidCallback? back}) => AppBar(
    automaticallyImplyLeading: false,
    leading: back == null ? null : BackButton(onPressed: back),
    titleSpacing: back == null ? 20 : 0,
    title: const BrandLogo(),
    actions: const [ThemeToggleButton(), SettingsAction()],
  );

  Widget? _googleBanner(I18n t) {
    final p = ref.watch(pendingSignUpProvider);
    if (p == null) return null;
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 6, 6, 6),
      decoration: BoxDecoration(color: context.colors.goodSoft, borderRadius: AppRadius.sm),
      child: Row(
        children: [
          Icon(Icons.check_circle_outline_rounded, size: 20, color: context.colors.good),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              p.provider == SignInProvider.apple
                  ? (p.email.isEmpty ? t.t('m.signup.apple') : t.t('m.signup.appleAs', {'email': p.email}))
                  : t.t('signup.googleAs', {'email': p.email}),
              style: TextStyle(color: context.colors.good, fontWeight: FontWeight.w500),
            ),
          ),
          TextButton(onPressed: _changeGoogle, child: Text(t.t('signup.change'))),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- step 1 + 2: choose, then Google

  Widget _choosePage(I18n t) {
    final theme = Theme.of(context);
    final google = _googleBanner(t);
    final signedWithGoogle = ref.watch(pendingSignUpProvider) != null;
    final apple = ref.watch(appleConfigProvider).valueOrNull != null;
    return StickyActionScaffold(
      appBar: _appBar(),
      body: ListView(
        padding: const EdgeInsetsDirectional.fromSTEB(24, 16, 24, 24),
        children: [
          Semantics(header: true, child: Text(t.t('signup.title'), style: theme.textTheme.headlineSmall)),
          const SizedBox(height: 20),
          if (google != null) ...[google, const SizedBox(height: 16)],
          if (_error != null) ...[NoticeBanner(t.error(_error!)), const SizedBox(height: 16)],
          ChoiceCard(
            icon: Icons.search_rounded,
            title: t.t('signup.lookForJob'),
            text: t.t('signup.lookForJobText'),
            selected: _as == Role.candidate,
            onTap: () => setState(() => _as = Role.candidate),
          ),
          const SizedBox(height: 12),
          ChoiceCard(
            icon: Icons.badge_outlined,
            title: t.t('signup.refer'),
            text: t.t('signup.referText'),
            extra: t.t('signup.jobSearchIncluded'),
            selected: _as == Role.referrer,
            onTap: () => setState(() => _as = Role.referrer),
          ),
          const SizedBox(height: 20),
          if (!signedWithGoogle)
            Text(t.t(apple ? 'm.signup.appleOrGoogleWhy' : 'signup.googleWhy'), style: theme.textTheme.bodySmall),
        ],
      ),
      bottom: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!signedWithGoogle) ...[
            if (apple) ...[
              Opacity(
                opacity: _as == null ? .5 : 1,
                child: AppleButton(busy: _busy, onPressed: _as == null ? () {} : () => _continue(SignInProvider.apple)),
              ),
              const SizedBox(height: 10),
            ],
            Opacity(
              opacity: _as == null ? .5 : 1,
              child: GoogleButton(busy: _busy, onPressed: _as == null ? () {} : _continue),
            ),
          ] else
            FilledButton(onPressed: _as == null ? null : _continue, child: Text(t.t('signup.continue'))),
          TextButton(onPressed: () => context.go(Paths.login), child: Text('${t.t('auth.haveAccount')} ${t.t('nav.login')}')),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- step 3: one page about you

  Widget _detailsPage(I18n t) {
    final theme = Theme.of(context);
    final banner = formError(_error, t);
    Widget section(String key) => Padding(
      padding: const EdgeInsetsDirectional.only(top: 8, bottom: 10),
      child: Semantics(header: true, child: Text(t.t(key), style: theme.textTheme.titleMedium)),
    );

    return StickyActionScaffold(
      appBar: _appBar(back: () => setState(() => _details = false)),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsetsDirectional.fromSTEB(24, 16, 24, 24),
          children: [
            Semantics(header: true, child: Text(t.t('signup.title'), style: theme.textTheme.headlineSmall)),
            const SizedBox(height: 16),
            ?_googleBanner(t),
            const SizedBox(height: 8),
            if (banner != null) ...[NoticeBanner(banner), const SizedBox(height: 12)],

            section('signup.aboutYou'),
            AuthField(
              controller: _name,
              label: t.t('auth.fullName'),
              autofillHints: const [AutofillHints.name],
              keyboardType: TextInputType.name,
              validator: (v) => (v ?? '').trim().isEmpty ? t.t('m.val.fullName') : null,
              serverError: fieldError(_error, 'fullName', t),
            ),
            AuthField(
              controller: _linkedin,
              label: t.t('auth.linkedin'),
              hint: t.t('m.auth.linkedinHint'),
              ltr: true,
              keyboardType: TextInputType.url,
              validator: (v) => validateLinkedin(v, t),
              serverError: fieldError(_error, 'linkedinUrl', t),
            ),

            if (_referrer) ...[
              section('signup.whereYouWork'),
              CompanyPicker(
                initial: _company?.name,
                errorText: _companyMissing ? t.t('err.COMPANY_REQUIRED') : null,
                onChanged: (c) => setState(() {
                  _company = c;
                  if (c != null) _companyMissing = false;
                }),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _title,
                decoration: InputDecoration(labelText: t.t('verify.role')),
                textInputAction: TextInputAction.next,
                validator: (s) => (s ?? '').trim().isEmpty ? t.t('m.val.required') : null,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _showRoleTitle,
                onChanged: (on) => setState(() => _showRoleTitle = on),
                title: Text(t.t('verify.showRoleTitle')),
                subtitle: Text(t.t('ref.showRoleTitleHint')),
              ),
              const SizedBox(height: 8),

              section('signup.howToShow'),
              ChoiceCard(
                icon: Icons.person_outline_rounded,
                title: t.t('signup.showName'),
                text: t.t('signup.showNameText'),
                selected: !_anonymous,
                onTap: () => _setAnonymous(false),
                dense: true,
              ),
              const SizedBox(height: 8),
              ChoiceCard(
                icon: Icons.theater_comedy_outlined,
                title: t.t('signup.stayAnonymous'),
                text: t.t('signup.stayAnonymousText'),
                selected: _anonymous,
                onTap: () => _setAnonymous(true),
                dense: true,
              ),
              if (_anonymous) ...[
                const SizedBox(height: 16),
                TextFormField(
                  controller: _nickname,
                  maxLength: 40,
                  decoration: InputDecoration(
                    labelText: t.t('signup.nicknamePick'),
                    hintText: t.t('ref.nicknamePlaceholder'),
                    helperText: t.t('ref.nicknameHint'),
                    helperMaxLines: 2,
                    errorText: fieldError(_error, 'nickname', t),
                  ),
                  validator: (s) => (s ?? '').trim().length < 3 ? t.t('err.NICKNAME_REQUIRED') : null,
                ),
                if (_suggestions.isNotEmpty)
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final s in _suggestions) ActionChip(label: Text(s), onPressed: () => setState(() => _nickname.text = s)),
                    ],
                  ),
              ],
              const SizedBox(height: 16),
              Text(t.t('signup.codeNext'), style: theme.textTheme.bodySmall),
            ],
            const SizedBox(height: 12),
            NoticeBanner(t.t('m.auth.privacyNote'), tone: Tone.info, icon: Icons.lock_outline),
          ],
        ),
      ),
      bottom: BusyButton(label: t.t('signup.create'), busy: _busy, onPressed: _create),
    );
  }
}

/// A choice shown as a card (the website's `label.choice`): brand-soft and a brand border when chosen.
class ChoiceCard extends StatelessWidget {
  const ChoiceCard({
    super.key,
    required this.icon,
    required this.title,
    required this.text,
    required this.selected,
    required this.onTap,
    this.extra,
    this.dense = false,
  });

  final IconData icon;
  final String title, text;
  final String? extra;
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
                      const SizedBox(height: 3),
                      Text(text, style: theme.textTheme.bodyMedium?.copyWith(color: c.muted)),
                      if (extra != null) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Icon(Icons.check_rounded, size: 16, color: c.brand),
                            const SizedBox(width: 4),
                            Flexible(child: Text(extra!, style: theme.textTheme.labelLarge?.copyWith(color: c.brand, fontSize: 13))),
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
