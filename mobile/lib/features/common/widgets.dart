import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_error.dart';
import '../../core/files.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';

class ToneChip extends StatelessWidget {
  const ToneChip(this.label, this.tone, {super.key});

  final String label;
  final Tone tone;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = context.colors.tone(tone);
    // web `.badge`: soft tone background, tone ink, pill
    return Container(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(color: fg, height: 1.4),
      ),
    );
  }
}

/// Wraps [s] in a left-to-right isolate so numbers and codes keep their order inside Arabic sentences.
String ltrIsolate(String s) => '${String.fromCharCode(0x2066)}$s${String.fromCharCode(0x2069)}';

/// Phone numbers, InstaPay numbers and codes always read left-to-right, also inside Arabic text.
class Ltr extends StatelessWidget {
  const Ltr(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: style,
    textDirection: TextDirection.ltr,
    // still lined up with the Arabic text around it
    textAlign: Directionality.of(context) == TextDirection.rtl ? TextAlign.right : null,
  );
}

/// Friendly empty / error / coming-soon state with at most one action.
class MessageView extends StatelessWidget {
  const MessageView({super.key, required this.icon, required this.text, this.actionLabel, this.onAction});

  final IconData icon;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.colors;
    final box = Center(
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 16, vertical: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: CircleAvatar(
                    radius: 44,
                    backgroundColor: c.brandSoft,
                    child: Icon(icon, size: 40, color: c.brandSoftInk),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  text,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge?.copyWith(color: c.text),
                ),
                if (actionLabel != null && onAction != null) ...[
                  const SizedBox(height: 24),
                  FilledButton(onPressed: onAction, child: Text(actionLabel!)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    // centered when there is room; scrolls instead of being cut off on short screens (keyboard open, big fonts)
    return LayoutBuilder(
      builder: (context, size) => !size.hasBoundedHeight
          ? box
          : SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: size.maxHeight),
                child: box,
              ),
            ),
    );
  }
}

/// Short success vibration.
void hapticSuccess() => HapticFeedback.mediumImpact();

/// Page with the primary action in a bar pinned to the bottom. The bar rides above the keyboard, and
/// snack bars appear above the bar (not on top of the button the user needs next).
class StickyActionScaffold extends StatelessWidget {
  const StickyActionScaffold({super.key, this.appBar, required this.body, this.bottom});

  final PreferredSizeWidget? appBar;
  final Widget body;

  /// Null: nothing to do on this page right now, so no bar.
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return Scaffold(
      appBar: appBar,
      // the bar carries the keyboard height itself, so the body ends right above it
      resizeToAvoidBottomInset: bottom == null,
      body: SafeArea(bottom: false, child: body),
      bottomNavigationBar: bottom == null ? null : Padding(
        padding: EdgeInsetsDirectional.only(bottom: keyboard),
        child: ColoredBox(
          color: theme.scaffoldBackgroundColor,
          child: SafeArea(
            top: false,
            minimum: keyboard > 0 ? EdgeInsets.zero : const EdgeInsets.only(bottom: 4),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(pagePadding, 12, pagePadding, 14),
              // as a non-flex child of a min-size column, a Column passed as [bottom] takes only its own height
              child: Center(
                heightFactor: 1,
                // on a laptop the button stays a button, not a bar across the window
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [bottom!]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Placeholder block shown while content loads (instead of a spinner), with the website's shimmer.
class Skeleton extends StatefulWidget {
  const Skeleton({super.key, this.width, this.height = 16, this.radius = 8});

  final double? width;
  final double height;
  final double radius;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final _shimmer = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // reduced motion: a still block
    if (MediaQuery.disableAnimationsOf(context)) {
      _shimmer.stop();
    } else if (!_shimmer.isAnimating) {
      _shimmer.repeat();
    }
  }

  @override
  void dispose() {
    _shimmer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AnimatedBuilder(
      animation: _shimmer,
      builder: (_, _) {
        final x = 2 - 4 * _shimmer.value; // sweep from right to left like `background-position: 200% -> -200%`
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            gradient: LinearGradient(begin: Alignment(x - 1, 0), end: Alignment(x + 1, 0), colors: [c.surface2, c.surface3, c.surface2]),
          ),
        );
      },
    );
  }
}

/// A stack of skeleton cards for list and detail pages.
class SkeletonList extends ConsumerWidget {
  const SkeletonList({super.key, this.count = 4, this.cardHeight = 96});

  final int count;
  final double cardHeight;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Semantics(
    label: ref.watch(i18nProvider).t('common.loading'),
    child: ExcludeSemantics(
      child: ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsetsDirectional.symmetric(horizontal: pagePadding, vertical: 12),
        itemCount: count,
        separatorBuilder: (_, _) => const SizedBox(height: 16),
        itemBuilder: (_, _) => Skeleton(height: cardHeight, radius: 16),
      ),
    ),
  );
}

/// Error state: the translated message and a Retry button.
class ErrorView extends ConsumerWidget {
  const ErrorView({super.key, required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final offline = ApiError.of(error).network;
    return MessageView(
      icon: offline ? Icons.wifi_off_rounded : Icons.error_outline_rounded,
      text: t.error(error),
      actionLabel: t.t('m.common.retry'),
      onAction: onRetry,
    );
  }
}

/// Inline notice for a form-level error (field errors go under their inputs).
class NoticeBanner extends StatelessWidget {
  const NoticeBanner(this.text, {super.key, this.tone = Tone.bad, this.icon, this.actionLabel, this.onAction});

  final String text;
  final Tone tone;
  final IconData? icon;

  /// An optional link under the text ("Pay now").
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = context.colors.tone(tone);
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(color: bg, borderRadius: AppRadius.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              icon ??
                  switch (tone) {
                    Tone.good => Icons.check_circle_outline_rounded,
                    Tone.warn => Icons.warning_amber_rounded,
                    Tone.bad => Icons.error_outline_rounded,
                    _ => Icons.info_outline_rounded,
                  },
              color: fg,
              size: 20,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    text,
                    style: TextStyle(color: fg, fontWeight: FontWeight.w500, height: 1.45),
                  ),
                  if (actionLabel != null && onAction != null)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(top: 6),
                      child: InkWell(
                        onTap: onAction,
                        borderRadius: AppRadius.sm,
                        child: Padding(
                          padding: const EdgeInsetsDirectional.symmetric(vertical: 4),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  actionLabel!,
                                  style: TextStyle(
                                    color: fg,
                                    fontWeight: FontWeight.w700,
                                    decoration: TextDecoration.underline,
                                    decorationColor: fg,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(Icons.arrow_forward_rounded, size: 16, color: fg),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Primary button that shows progress and ignores taps while [busy].
class BusyButton extends StatelessWidget {
  const BusyButton({super.key, required this.label, required this.onPressed, this.busy = false});

  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: busy ? null : onPressed,
    child: busy ? SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5, semanticsLabel: label)) : Text(label),
  );
}

/// A round picture from a stored file (through its signed URL), or [fallback] (initial / icon) without one.
class FileAvatar extends ConsumerWidget {
  const FileAvatar({super.key, this.fileId, this.size = 48, this.fallback, this.label, this.background});

  final int? fileId;
  final double size;
  final Widget? fallback;

  /// For screen readers.
  final String? label;

  /// Behind the initial (the soft accent colour by default; the page's colour on a tinted block).
  final Color? background;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final url = fileId == null ? null : ref.watch(fileUrlProvider(fileId!)).valueOrNull;
    return Semantics(
      label: label,
      image: true,
      child: CircleAvatar(
        radius: size / 2,
        backgroundColor: background ?? theme.colorScheme.primaryContainer,
        foregroundColor: theme.colorScheme.onPrimaryContainer,
        foregroundImage: url == null ? null : NetworkImage(url.toString()),
        child: fallback ?? Icon(Icons.person_outline, size: size / 2),
      ),
    );
  }
}

/// The first letter of a name, for [FileAvatar.fallback].
class Initial extends StatelessWidget {
  const Initial(this.name, {super.key, this.size = 17});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Text(
      name.isEmpty ? '?' : name.characters.first.toUpperCase(),
      style: Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: size, color: context.colors.brandSoftInk),
    ),
  );
}

/// A text button whose words line up with the text above it.
final startAligned = TextButton.styleFrom(padding: EdgeInsets.zero, alignment: AlignmentDirectional.centerStart);

/// A picture with its title and hint, and a "Choose" button (profile photos).
class PhotoPickerRow extends ConsumerWidget {
  const PhotoPickerRow({
    super.key,
    required this.fileId,
    required this.title,
    required this.hint,
    required this.busy,
    required this.onPick,
    this.fallback,
  });

  final int? fileId;
  final String title, hint;
  final bool busy;
  final VoidCallback onPick;
  final Widget? fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final theme = Theme.of(context);
    return Row(
      children: [
        FileAvatar(fileId: fileId, size: 64, fallback: fallback, label: title),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleMedium),
              Text(hint, style: theme.textTheme.bodySmall),
              TextButton.icon(
                onPressed: busy ? null : onPick,
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                label: Text(t.t('m.ref.choosePhoto')),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A small ⓘ next to a title: the explanation stays one tap away instead of filling the screen.
class InfoTip extends ConsumerWidget {
  const InfoTip(this.text, {super.key, this.title});

  final String text;
  final String? title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    final c = context.colors;
    return IconButton(
      tooltip: t.t('m.info'),
      visualDensity: VisualDensity.compact,
      iconSize: 18,
      icon: Icon(Icons.info_outline_rounded, color: c.muted),
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.lightbulb_outline_rounded, color: c.brand),
                    const SizedBox(width: 10),
                    Expanded(child: Text(title ?? t.t('m.info'), style: Theme.of(ctx).textTheme.titleMedium)),
                  ],
                ),
                const SizedBox(height: 12),
                Text(text, style: Theme.of(ctx).textTheme.bodyLarge?.copyWith(color: c.muted, height: 1.45)),
                const SizedBox(height: 20),
                FilledButton.tonal(onPressed: () => Navigator.pop(ctx), child: Text(t.t('m.gotIt'))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

