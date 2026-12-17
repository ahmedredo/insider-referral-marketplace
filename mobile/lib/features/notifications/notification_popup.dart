import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/paths.dart';
import '../../app/router.dart';
import '../../core/api/models.dart';
import '../../core/auth/session.dart';
import '../../core/preferences.dart';
import '../../core/realtime.dart';
import '../../core/theme/app_theme.dart';
import 'notifications_screen.dart';

/// A notification that arrives while the app is open slides in from the top for a few seconds:
/// tap to open it, swipe it up to dismiss. Not shown on the alerts tab (it's already in the list) or when you
/// are already on the page it points to (e.g. that chat).
class NotificationPopupHost extends ConsumerStatefulWidget {
  const NotificationPopupHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<NotificationPopupHost> createState() => _NotificationPopupHostState();
}

class _NotificationPopupHostState extends ConsumerState<NotificationPopupHost> {
  static const _showFor = Duration(milliseconds: 4500);

  StreamSubscription<Json>? _sub;
  AppNotification? _current;
  bool _shown = false;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    _sub = ref.read(realtimeProvider).notifications.listen(_onLive);
  }

  @override
  void dispose() {
    _sub?.cancel();
    _hide?.cancel();
    super.dispose();
  }

  /// The page on screen: the last one pushed (e.g. a chat opened from the Requests tab), else the tab's own page.
  String? _location() {
    try {
      final config = ref.read(routerProvider).routerDelegate.currentConfiguration;
      if (config.isEmpty) return null;
      final last = config.last;
      return last is ImperativeRouteMatch ? last.matches.uri.path : config.uri.path;
    } catch (_) {
      return null;
    }
  }

  void _onLive(Json j) {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    // more of the same a moment later (the chat goes on, more job alerts): the lists update, no second banner
    if (j['repeat'] == true) return;
    final n = AppNotification(
      id: j['id'] is num ? (j['id'] as num).toInt() : int.tryParse('${j['id']}') ?? 0,
      type: '${j['type'] ?? ''}',
      payload: {...j}
        ..remove('id')
        ..remove('type'),
      createdAt: DateTime.now(),
    );
    final here = _location();
    if (here == Paths.notifications || (here != null && notificationTarget(n) == here)) return;
    HapticFeedback.lightImpact();
    setState(() {
      _current = n;
      _shown = true;
    });
    _hide?.cancel();
    _hide = Timer(_showFor, _dismiss);
  }

  void _dismiss() {
    _hide?.cancel();
    if (mounted && _shown) setState(() => _shown = false);
  }

  void _open() {
    final n = _current;
    _dismiss();
    if (n == null) return;
    ref.read(apiProvider).markNotificationRead(n.id).then((_) => ref.invalidate(unreadCountProvider), onError: (_) {});
    final target = notificationTarget(n);
    ref.read(routerProvider).push(target ?? Paths.notifications);
  }

  @override
  Widget build(BuildContext context) {
    final n = _current;
    final top = MediaQuery.paddingOf(context).top;
    return Stack(
      children: [
        widget.child,
        if (n != null)
          Positioned(
            top: top + 8,
            left: 12,
            right: 12,
            child: AnimatedSlide(
              offset: _shown ? Offset.zero : const Offset(0, -1.6),
              duration: const Duration(milliseconds: 320),
              curve: _shown ? Curves.easeOutBack : Curves.easeIn,
              onEnd: () {
                if (!_shown && mounted) setState(() => _current = null);
              },
              child: AnimatedOpacity(
                opacity: _shown ? 1 : 0,
                duration: const Duration(milliseconds: 220),
                child: Dismissible(
                  key: ValueKey(n.id),
                  direction: DismissDirection.up,
                  onDismissed: (_) => setState(() {
                    _shown = false;
                    _current = null;
                  }),
                  child: NotificationBanner(n: n, onTap: _open, onClose: _dismiss),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The pop-up card: kind icon, a short heading, the text, "now".
class NotificationBanner extends ConsumerWidget {
  const NotificationBanner({super.key, required this.n, required this.onTap, required this.onClose});

  final AppNotification n;
  final VoidCallback onTap, onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final (icon, kind) = notificationKind(n.type);
    return Semantics(
      liveRegion: true,
      button: true,
      child: Material(
        color: c.surface,
        elevation: 10,
        shadowColor: Colors.black.withValues(alpha: .25),
        shape: RoundedRectangleBorder(borderRadius: AppRadius.lg, side: BorderSide(color: c.line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 4, color: c.brand),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 4, 12),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(color: c.brandSoft, shape: BoxShape.circle),
                          child: Icon(icon, size: 20, color: c.brand),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      t.t(kind),
                                      style: theme.textTheme.labelMedium?.copyWith(color: c.brand, fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                  Text(t.t('m.notif.now'), style: theme.textTheme.labelSmall?.copyWith(color: c.muted)),
                                ],
                              ),
                              if (notificationSubject(n, t) case final subject?) ...[
                                const SizedBox(height: 2),
                                Text(
                                  subject,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                                ),
                              ],
                              const SizedBox(height: 2),
                              Text(
                                notificationText(n, t),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600, height: 1.3),
                              ),
                            ],
                          ),
                        ),
                        // no tooltip: the banner sits above the app's navigator, where there is no overlay to show one
                        Semantics(
                          label: t.t('m.common.close'),
                          button: true,
                          excludeSemantics: true,
                          child: IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: onClose,
                            icon: Icon(Icons.close_rounded, size: 18, color: c.muted),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
