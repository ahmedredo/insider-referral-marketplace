import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/router.dart';
import '../core/auth/session.dart';
import '../core/preferences.dart';
import 'apple_id_watch.dart';
import 'iphone.dart';
import 'quick_actions.dart';

/// Wraps the shared app on iPhone (MaterialApp.router's builder): Home Screen quick actions, and the Apple ID check
/// on launch, on returning to the app and when iOS reports the Apple ID revoked. Elsewhere it is just [child].
class IPhoneLayer extends ConsumerStatefulWidget {
  const IPhoneLayer({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<IPhoneLayer> createState() => _IPhoneLayerState();
}

class _IPhoneLayerState extends ConsumerState<IPhoneLayer> with WidgetsBindingObserver {
  String? _pendingAction;

  @override
  void initState() {
    super.initState();
    if (!isIPhone) return;
    WidgetsBinding.instance.addObserver(this);
    ref.read(iPhoneProvider).listen(onQuickAction: _open, onAppleRevoked: _checkAppleId);
    unawaited(
      ref.read(iPhoneProvider).takeLaunchQuickAction().then((t) {
        if (t != null) _open(t);
      }),
    );
    ref.listenManual<SessionState>(sessionProvider, (prev, next) {
      final watch = ref.read(appleIdWatchProvider);
      if (next is SignedIn && prev is! SignedIn) {
        unawaited(next.me.appleLinked ? watch.keep().then((_) => _checkAppleId()) : watch.forget());
      } else if (next is SignedOut && prev is SignedIn) {
        unawaited(watch.forget());
      }
      // a quick action tapped before the session was restored
      if (next is! SessionLoading && _pendingAction != null) {
        final t = _pendingAction!;
        _pendingAction = null;
        _open(t);
      }
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    if (isIPhone) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_checkAppleId());
  }

  void _open(String type) {
    final path = QuickActions.pathFor(type);
    if (path == null) return;
    // wait for the stored session: the router would otherwise send the person to sign-in first
    if (ref.read(sessionProvider) is SessionLoading) {
      _pendingAction = type;
      return;
    }
    ref.read(routerProvider).go(path);
  }

  Future<void> _checkAppleId() async {
    final s = ref.read(sessionProvider);
    if (s is! SignedIn || !s.me.appleLinked) return;
    if (await ref.read(appleIdWatchProvider).stillAllowed()) return;
    await ref.read(sessionProvider.notifier).signOut();
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(ref.read(i18nProvider).t('m.ios.appleRevoked'))));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
