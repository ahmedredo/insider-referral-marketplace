import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/paths.dart';
import '../../core/api/api_error.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/i18n/i18n.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../auth/auth_fields.dart';
import '../common/widgets.dart';

/// The referrer's current LinkedIn verification; null when none was started yet (404).
class VerificationController extends AutoDisposeAsyncNotifier<Verification?> {
  @override
  Future<Verification?> build() => _fetch();

  Future<Verification?> _fetch() async {
    try {
      return await ref.read(apiProvider).currentVerification();
    } on ApiError catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }

  /// Keeps showing the current data while it reloads.
  Future<void> reload() async {
    final next = await AsyncValue.guard(_fetch);
    state = next;
  }

  Future<Verification> start(String company, String role) async {
    final v = await ref.read(apiProvider).startVerification(company, role);
    state = AsyncData(v);
    return v;
  }
}

final verificationProvider = AsyncNotifierProvider.autoDispose<VerificationController, Verification?>(VerificationController.new);

class VerificationScreen extends ConsumerStatefulWidget {
  const VerificationScreen({super.key});

  @override
  ConsumerState<VerificationScreen> createState() => _VerificationScreenState();
}

class _VerificationScreenState extends ConsumerState<VerificationScreen> with WidgetsBindingObserver {
  /// An approved referrer re-verifying after a company / role change.
  bool _changing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Coming back from LinkedIn: check whether the admin already approved.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.read(verificationProvider.notifier).reload();
  }

  Future<void> _refresh() => ref.read(verificationProvider.notifier).reload();

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final async = ref.watch(verificationProvider);

    // approval seen here -> unlock the referrer pages without waiting for the next app start
    ref.listen(verificationProvider, (prev, next) {
      // a new request was started from the "change company/role" form -> leave the form
      if (_changing && next.valueOrNull != null && next.valueOrNull?.id != prev?.valueOrNull?.id) {
        setState(() => _changing = false);
      }
      final s = ref.read(sessionProvider);
      if (next.valueOrNull?.status == VerificationCodeStatus.approved && s is SignedIn && s.referrerStatus != VerificationStatus.verified) {
        ref.read(sessionProvider.notifier).reloadReferrerStatus().catchError((_) {});
      }
    });

    final appBar = AppBar(title: Text(t.t('verify.title')), actions: const [SettingsAction()]);
    return async.when(
      skipLoadingOnReload: true,
      loading: () => Scaffold(appBar: appBar, body: const SkeletonList(count: 3, cardHeight: 120)),
      error: (e, _) => Scaffold(
        appBar: appBar,
        body: ErrorView(error: e, onRetry: _refresh),
      ),
      data: (v) => switch (v) {
        Verification(status: VerificationCodeStatus.pending, expired: false) => _PendingView(v: v, appBar: appBar, onRefresh: _refresh),
        Verification(status: VerificationCodeStatus.approved) when !_changing => _ApprovedView(
          v: v,
          appBar: appBar,
          onChange: () => setState(() => _changing = true),
        ),
        _ => _StartView(current: v, appBar: appBar),
      },
    );
  }
}

// ---------------------------------------------------------------- no code yet / expired / rejected

class _StartView extends ConsumerStatefulWidget {
  const _StartView({required this.current, required this.appBar});

  final Verification? current;
  final PreferredSizeWidget appBar;

  @override
  ConsumerState<_StartView> createState() => _StartViewState();
}

class _StartViewState extends ConsumerState<_StartView> {
  final _form = GlobalKey<FormState>();
  late final _company = TextEditingController(text: widget.current?.companyName ?? '');
  late final _role = TextEditingController(text: widget.current?.roleTitle ?? '');
  bool _busy = false;
  Object? _error;

  @override
  void dispose() {
    _company.dispose();
    _role.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(verificationProvider.notifier).start(_company.text.trim(), _role.text.trim());
      hapticSuccess();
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
    final v = widget.current;
    return StickyActionScaffold(
      appBar: widget.appBar,
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsetsDirectional.all(24),
          children: [
            Icon(Icons.verified_user_outlined, size: 56, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text(t.t('m.verify.intro'), textAlign: TextAlign.center, style: theme.textTheme.bodyLarge),
            const SizedBox(height: 24),
            if (v != null && v.status == VerificationCodeStatus.pending && v.expired) ...[
              NoticeBanner(t.t('verify.expired')),
              const SizedBox(height: 16),
            ],
            if (v != null && v.status == VerificationCodeStatus.rejected) ...[
              NoticeBanner(v.reason == null ? t.t('verify.status.REJECTED') : t.t('verify.reason', {'reason': v.reason})),
              const SizedBox(height: 16),
            ],
            if (_error != null) ...[NoticeBanner(t.error(_error!)), const SizedBox(height: 16)],
            CompanyField(controller: _company, label: t.t('verify.company')),
            const SizedBox(height: 16),
            TextFormField(
              controller: _role,
              decoration: InputDecoration(labelText: t.t('verify.role')),
              textInputAction: TextInputAction.done,
              validator: (s) => (s ?? '').trim().isEmpty ? t.t('m.val.required') : null,
              onFieldSubmitted: (_) => _start(),
            ),
            const SizedBox(height: 16),
            Text(t.t('verify.changeNote'), style: theme.textTheme.bodySmall),
            // job search is included: look for jobs while the company is checked
            if (ref.watch(meProvider)?.holds(Role.candidate) ?? false) ...[
              const SizedBox(height: 16),
              const Divider(),
              const SizedBox(height: 8),
              Text(t.t('verify.skipNote'), style: theme.textTheme.bodySmall),
              const SizedBox(height: 4),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () => context.go(Paths.opportunities),
                  icon: const Icon(Icons.search_rounded),
                  label: Text(t.t('verify.skip')),
                ),
              ),
            ],
          ],
        ),
      ),
      bottom: BusyButton(label: t.t(v == null ? 'verify.generate' : 'verify.regenerate'), busy: _busy, onPressed: _start),
    );
  }
}

/// Company name with suggestions from existing companies (free text is allowed).
class CompanyField extends ConsumerStatefulWidget {
  const CompanyField({super.key, required this.controller, required this.label});

  final TextEditingController controller;
  final String label;

  @override
  ConsumerState<CompanyField> createState() => _CompanyFieldState();
}

class _CompanyFieldState extends ConsumerState<CompanyField> {
  final _focus = FocusNode();
  List<String> _names = const [];

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    ref.read(apiProvider).searchCompanies().then((c) {
      if (mounted) setState(() => _names = [for (final x in c) x.name]);
    }, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    return RawAutocomplete<String>(
      textEditingController: widget.controller,
      focusNode: _focus,
      optionsBuilder: (value) {
        final q = value.text.trim().toLowerCase();
        if (q.isEmpty) return const [];
        return _names.where((n) => n.toLowerCase().contains(q)).take(6);
      },
      fieldViewBuilder: (context, controller, focus, onSubmit) => TextFormField(
        controller: controller,
        focusNode: focus,
        decoration: InputDecoration(labelText: widget.label),
        textInputAction: TextInputAction.next,
        validator: (s) => (s ?? '').trim().isEmpty ? t.t('m.val.required') : null,
      ),
      optionsViewBuilder: (context, onSelected, options) => Align(
        alignment: AlignmentDirectional.topStart,
        child: Material(
          elevation: 4,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 240, maxWidth: 360),
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              children: [for (final o in options) ListTile(title: Text(o), onTap: () => onSelected(o))],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- code waiting to be sent / reviewed

class _PendingView extends ConsumerWidget {
  const _PendingView({required this.v, required this.appBar, required this.onRefresh});

  final Verification v;
  final PreferredSizeWidget appBar;
  final Future<void> Function() onRefresh;

  Future<void> _copy(BuildContext context, I18n t) async {
    await Clipboard.setData(ClipboardData(text: v.otp ?? ''));
    hapticSuccess();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.t('m.common.copied'))));
    }
  }

  Future<void> _openLinkedin(BuildContext context, I18n t) async {
    final uri = Uri.tryParse(v.platformLinkedinUrl);
    final ok = uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.t('err.generic'))));
    }
  }

  Future<void> _newCode(BuildContext context, WidgetRef ref, I18n t) async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(t.t('m.verify.newCodeTitle'), style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(t.t('m.verify.newCodeText')),
              const SizedBox(height: 24),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t.t('verify.regenerate'))),
              const SizedBox(height: 8),
              OutlinedButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t.t('common.cancel'))),
            ],
          ),
        ),
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(verificationProvider.notifier).start(v.companyName ?? '', v.roleTitle ?? '');
      hapticSuccess();
    } catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.error(e))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final code = v.otp ?? '';
    return StickyActionScaffold(
      appBar: appBar,
      body: RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(
          padding: const EdgeInsetsDirectional.all(20),
          children: [
            Row(
              children: [
                ToneChip(t.t('verify.status.PENDING'), Tone.info),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    [v.roleTitle, v.companyName].whereType<String>().join(' · '),
                    style: theme.textTheme.bodySmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsetsDirectional.all(20),
                child: Column(
                  children: [
                    Text(t.t('m.verify.codeLabel'), style: theme.textTheme.labelLarge),
                    const SizedBox(height: 8),
                    Semantics(
                      label: '${t.t('m.verify.codeLabel')}: ${code.split('').join(' ')}',
                      excludeSemantics: true,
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
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () => _copy(context, t),
                      icon: const Icon(Icons.copy_rounded),
                      label: Text(t.t('m.common.copy')),
                    ),
                    const SizedBox(height: 12),
                    if (v.expiresAt != null) _Countdown(until: v.expiresAt!, onExpired: onRefresh),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            for (final (i, key) in [(1, 'm.verify.step1'), (2, 'm.verify.step2'), (3, 'm.verify.step3')])
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(radius: 14, child: Text(t.number(i))),
                title: Text(t.t(key)),
              ),
            const SizedBox(height: 8),
            Text(t.t('verify.instructions', {'linkedin': v.linkedinUrl ?? ''}), style: theme.textTheme.bodySmall),
            const SizedBox(height: 16),
            NoticeBanner(t.t('m.verify.pendingNote'), tone: Tone.info, icon: Icons.notifications_active_outlined),
            const SizedBox(height: 8),
            Center(
              child: TextButton(onPressed: () => _newCode(context, ref, t), child: Text(t.t('verify.regenerate'))),
            ),
            // job search is included: look for jobs while the company is checked
            if (ref.watch(meProvider)?.holds(Role.candidate) ?? false) ...[
              const SizedBox(height: 16),
              const Divider(),
              const SizedBox(height: 8),
              Text(t.t('verify.skipNote'), style: theme.textTheme.bodySmall),
              const SizedBox(height: 4),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () => context.go(Paths.opportunities),
                  icon: const Icon(Icons.search_rounded),
                  label: Text(t.t('verify.skip')),
                ),
              ),
            ],
          ],
        ),
      ),
      bottom: FilledButton.icon(
        onPressed: () => _openLinkedin(context, t),
        icon: const Icon(Icons.open_in_new_rounded),
        label: Text(t.t('verify.openPage')),
      ),
    );
  }
}

/// "Code expires in 23:59:10", ticking every second.
class _Countdown extends ConsumerStatefulWidget {
  const _Countdown({required this.until, required this.onExpired});

  final DateTime until;
  final VoidCallback onExpired;

  @override
  ConsumerState<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends ConsumerState<_Countdown> {
  late final Timer _timer;
  bool _fired = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {});
      if (!_fired && widget.until.isBefore(DateTime.now())) {
        _fired = true;
        widget.onExpired();
      }
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    var left = widget.until.difference(DateTime.now());
    if (left.isNegative) left = Duration.zero;
    String two(int n) => n.toString().padLeft(2, '0');
    final hms = '${two(left.inHours)}:${two(left.inMinutes % 60)}:${two(left.inSeconds % 60)}';
    final parts = t.t('m.verify.expiresIn', {'t': ltrIsolate(hms)});
    return Text(parts, style: Theme.of(context).textTheme.bodySmall);
  }
}

// ---------------------------------------------------------------- approved

class _ApprovedView extends ConsumerWidget {
  const _ApprovedView({required this.v, required this.appBar, required this.onChange});

  final Verification v;
  final PreferredSizeWidget appBar;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    return StickyActionScaffold(
      appBar: appBar,
      body: ListView(
        padding: const EdgeInsetsDirectional.all(24),
        children: [
          Icon(Icons.verified_rounded, size: 72, color: context.colors.good),
          const SizedBox(height: 16),
          Text(
            t.t('verify.status.APPROVED'),
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text([v.roleTitle, v.companyName].whereType<String>().join(' · '), textAlign: TextAlign.center),
          const SizedBox(height: 16),
          Text(t.t('notif.VERIFICATION_APPROVED'), textAlign: TextAlign.center, style: theme.textTheme.bodyLarge),
          const SizedBox(height: 24),
          Center(
            child: TextButton(
              onPressed: onChange,
              child: Text(t.t('verify.changeNote'), textAlign: TextAlign.center),
            ),
          ),
        ],
      ),
      bottom: FilledButton(onPressed: () => context.go(Paths.toReview), child: Text(t.t('m.verify.goHome'))),
    );
  }
}
