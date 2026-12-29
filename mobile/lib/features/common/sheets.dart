import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// Single-choice list in a bottom sheet. Returns the chosen value, [clearValue] for "any", or null when dismissed.
Future<T?> showChoiceSheet<T>(
  BuildContext context, {
  required String title,
  required List<(T, String)> options,
  T? selected,
  String? anyLabel,
  T? clearValue,
}) {
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: .6,
      maxChildSize: .9,
      builder: (ctx, scroll) => SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 24, 8),
              child: Text(title, style: Theme.of(ctx).textTheme.titleLarge),
            ),
            Expanded(
              child: ListView(
                controller: scroll,
                children: [
                  if (anyLabel != null)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                      title: Text(anyLabel),
                      trailing: selected == null ? const Icon(Icons.check) : null,
                      selected: selected == null,
                      onTap: () => Navigator.pop(ctx, clearValue),
                    ),
                  for (final (value, label) in options)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                      title: Text(label),
                      trailing: value == selected ? const Icon(Icons.check) : null,
                      selected: value == selected,
                      onTap: () => Navigator.pop(ctx, value),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Confirmation as a bottom sheet that says exactly what happens. Returns true on confirm.
Future<bool> confirmSheet(
  BuildContext context, {
  required String title,
  required String text,
  required String confirmLabel,
  required String cancelLabel,
  bool destructive = false,
}) async {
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
            Text(title, style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(text),
            const SizedBox(height: 24),
            FilledButton(
              style: destructive ? FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error) : null,
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(confirmLabel),
            ),
            const SizedBox(height: 8),
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(cancelLabel)),
          ],
        ),
      ),
    ),
  );
  return ok ?? false;
}

OverlayEntry? _toast;

/// A short message that slides in at the top of the screen: a green tick for done, a red mark when something went
/// wrong ([error]). It goes away by itself; tap or swipe it up to close it sooner. A new one replaces the old one.
void showToast(BuildContext context, String text, {bool error = false, IconData? icon}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay != null) showToastIn(overlay, text, error: error, icon: icon);
}

/// [showToast] for after an `await`, when the page that asked may be gone: take the overlay before waiting.
void showToastIn(OverlayState overlay, String text, {bool error = false, IconData? icon}) {
  if (!overlay.mounted) return;
  _toast?.remove();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _TopToast(
      text: text,
      error: error,
      icon: icon,
      onGone: () {
        if (_toast != entry) return;
        entry.remove();
        _toast = null;
      },
    ),
  );
  _toast = entry;
  overlay.insert(entry);
}

class _TopToast extends StatefulWidget {
  const _TopToast({required this.text, required this.error, required this.onGone, this.icon});

  final String text;
  final bool error;
  final IconData? icon;
  final VoidCallback onGone;

  @override
  State<_TopToast> createState() => _TopToastState();
}

class _TopToastState extends State<_TopToast> with SingleTickerProviderStateMixin {
  late final _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 320), reverseDuration: const Duration(milliseconds: 200));
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _anim.forward();
    // errors stay a little longer, so there's time to read them
    _timer = Timer(Duration(milliseconds: widget.error ? 4200 : 2600), _close);
  }

  Future<void> _close() async {
    _timer?.cancel();
    if (!mounted) return;
    await _anim.reverse();
    widget.onGone();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.colors;
    final (icon, ink, soft) = widget.error
        ? (Icons.error_outline_rounded, c.bad, c.badSoft)
        : widget.icon != null
        ? (widget.icon!, c.brand, c.brandSoft)
        : (Icons.check_circle_rounded, c.good, c.goodSoft);
    final curve = CurvedAnimation(parent: _anim, curve: Curves.easeOutBack, reverseCurve: Curves.easeIn);
    return Positioned(
      top: MediaQuery.paddingOf(context).top + 8,
      left: 16,
      right: 16,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, -1.4), end: Offset.zero).animate(curve),
        child: FadeTransition(
          opacity: _anim,
          child: Semantics(
            liveRegion: true,
            child: GestureDetector(
              onTap: _close,
              onVerticalDragEnd: (d) {
                if ((d.primaryVelocity ?? 0) < 0) _close();
              },
              child: Material(
                color: c.surface,
                elevation: 8,
                shadowColor: Colors.black.withValues(alpha: .2),
                shape: RoundedRectangleBorder(borderRadius: AppRadius.lg, side: BorderSide(color: c.line)),
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 16, 12),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(color: soft, shape: BoxShape.circle),
                        child: Icon(icon, size: 20, color: ink),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          widget.text,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelLarge?.copyWith(height: 1.3),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
