import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/paths.dart';
import '../../app/router.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/preferences.dart';
import '../common/forms.dart';
import '../common/settings_screen.dart';
import '../common/widgets.dart';
import 'auth_fields.dart';
import 'otp_field.dart';

/// Phone OTP. Sends a code automatically when opened (unless one was sent in the last 10 minutes,
/// the server allows 3 per 10 minutes), with a 60-second resend timer.
class VerifyPhoneScreen extends ConsumerStatefulWidget {
  const VerifyPhoneScreen({super.key});

  static const resendAfter = Duration(seconds: 60);
  static const autoSendWindow = Duration(minutes: 10);

  @override
  ConsumerState<VerifyPhoneScreen> createState() => _VerifyPhoneScreenState();
}

class _VerifyPhoneScreenState extends ConsumerState<VerifyPhoneScreen> {
  final _code = TextEditingController();
  final _focus = FocusNode();
  Timer? _ticker;
  DateTime? _sentAt;
  bool _sending = false;
  bool _verifying = false;
  Object? _error;

  String get _prefsKey => 'otpSentAt:${ref.read(meProvider)?.id}';

  @override
  void initState() {
    super.initState();
    _code.addListener(() => setState(() {}));
    final last = ref.read(sharedPrefsProvider).getInt(_prefsKey);
    _sentAt = last == null ? null : DateTime.fromMillisecondsSinceEpoch(last);
    final recent = _sentAt != null && DateTime.now().difference(_sentAt!) < VerifyPhoneScreen.autoSendWindow;
    if (!recent) WidgetsBinding.instance.addPostFrameCallback((_) => _send());
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _cooldown > 0) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  int get _cooldown {
    if (_sentAt == null) return 0;
    final left = VerifyPhoneScreen.resendAfter - DateTime.now().difference(_sentAt!);
    return left.isNegative ? 0 : left.inSeconds + 1;
  }

  Future<void> _send() async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await ref.read(apiProvider).sendPhoneOtp();
      final now = DateTime.now();
      await ref.read(sharedPrefsProvider).setInt(_prefsKey, now.millisecondsSinceEpoch);
      if (!mounted) return;
      setState(() => _sentAt = now);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ref.read(i18nProvider).t('auth.codeSent'))));
      _focus.requestFocus();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _verify(String code) async {
    if (_verifying || code.length != 6) return;
    setState(() {
      _verifying = true;
      _error = null;
    });
    final session = ref.read(sessionProvider.notifier);
    try {
      final me = await ref.read(apiProvider).verifyPhone(code);
      hapticSuccess();
      await ref.read(sharedPrefsProvider).remove(_prefsKey);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ref.read(i18nProvider).t('m.otp.verified'))));
      // like the web: candidates go and upload their CV, referrers verify their profile
      final redirect = ref.read(appRedirectProvider);
      redirect.pending ??= me.role == Role.candidate ? Paths.candidateProfile : Paths.referrerVerification;
      await session.updateMe(me);
      unawaited(session.reloadReferrerStatus().catchError((_) {}));
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
      _code.clear();
      _focus.requestFocus();
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final phone = ref.watch(meProvider)?.phone ?? '';
    final banner = formError(_error, t);
    final cooldown = _cooldown;

    return StickyActionScaffold(
      appBar: AppBar(automaticallyImplyLeading: false, actions: const [SettingsAction()]),
      body: ListView(
        padding: const EdgeInsetsDirectional.fromSTEB(24, 8, 24, 24),
        children: [
          Icon(Icons.sms_outlined, size: 56, color: theme.colorScheme.primary),
          const SizedBox(height: 16),
          Semantics(
            header: true,
            child: Text(
              t.t('auth.phoneTitle'),
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 8),
          Text(t.t(_sentAt == null ? 'auth.phoneText' : 'm.otp.sentTo'), textAlign: TextAlign.center),
          const SizedBox(height: 4),
          Center(child: Ltr(phone, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
          const SizedBox(height: 24),
          if (banner != null) ...[NoticeBanner(banner), const SizedBox(height: 16)],
          OtpField(
            controller: _code,
            focusNode: _focus,
            enabled: !_verifying,
            semanticLabel: t.t('auth.code'),
            errorText: fieldError(_error, 'code', t),
            onCompleted: _verify,
          ),
          const SizedBox(height: 24),
          Text(t.t('m.otp.notReceived'), textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
          Center(
            child: cooldown > 0
                ? Padding(
                    padding: const EdgeInsetsDirectional.symmetric(vertical: 14),
                    child: Text(t.t('m.otp.resendIn', {'s': t.number(cooldown)}),
                        style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
                  )
                : TextButton(
                    onPressed: _sending ? null : _send,
                    child: Text(t.t(_sentAt == null ? 'auth.sendCode' : 'auth.resendCode')),
                  ),
          ),
          const SizedBox(height: 16),
          Text(t.t('m.otp.wrongNumber'), textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
          Center(child: TextButton(onPressed: () => confirmLogout(context, ref), child: Text(t.t('nav.logout')))),
        ],
      ),
      bottom: BusyButton(
        label: t.t('auth.verify'),
        busy: _verifying,
        onPressed: _code.text.length == 6 ? () => _verify(_code.text) : null,
      ),
    );
  }
}
