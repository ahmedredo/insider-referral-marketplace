import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// The few building blocks every page is made of: plain rows, a link that opens the details, a round tick.

/// One thing in a list: a picture, its name and one quiet line. No box and no line around it.
class PlainRow extends StatelessWidget {
  const PlainRow({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.below,
    this.padding = const EdgeInsetsDirectional.symmetric(horizontal: pagePadding, vertical: 16),
    this.titleLines = 2,
    this.titleDirection,
  });

  final Widget? leading;
  final String title;
  final Widget? subtitle;
  final Widget? trailing;

  /// Under the row, across its full width (a chain).
  final Widget? below;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final int titleLines;

  /// For titles people typed: an English job title inside the Arabic app, and the other way round.
  final TextDirection? titleDirection;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: padding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 16)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: titleLines,
                        overflow: TextOverflow.ellipsis,
                        textDirection: titleDirection,
                        style: theme.textTheme.titleMedium,
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 3),
                        DefaultTextStyle.merge(style: theme.textTheme.bodyMedium?.copyWith(color: context.colors.muted), child: subtitle!),
                      ],
                    ],
                  ),
                ),
                if (trailing != null) ...[const SizedBox(width: 12), trailing!],
              ],
            ),
            if (below != null) ...[const SizedBox(height: 14), below!],
          ],
        ),
      ),
    );
  }
}

/// A row that opens a page: icon, name, what is set there now, arrow. [picked] shows the value in the accent colour.
class NavRow extends StatelessWidget {
  const NavRow({
    super.key,
    this.icon,
    required this.title,
    this.value,
    this.picked = false,
    this.external = false,
    this.color,
    required this.onTap,
    this.inset = pagePadding,
  });

  final IconData? icon;
  final String title;
  final String? value;
  final bool picked;

  /// Opens another app or the browser.
  final bool external;

  /// Something final (delete), without an arrow.
  final Color? color;
  final VoidCallback? onTap;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.colors;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: EdgeInsetsDirectional.symmetric(horizontal: inset, vertical: 12),
          child: Row(
            children: [
              if (icon != null) ...[Icon(icon, color: color ?? c.brand, size: 26), const SizedBox(width: 16)],
              Expanded(child: Text(title, style: theme.textTheme.titleMedium?.copyWith(color: color))),
              if (value != null) ...[
                const SizedBox(width: 12),
                // the title gets the room the value doesn't need
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: math.min(MediaQuery.sizeOf(context).width * .42, 280)),
                  child: Text(
                    value!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: picked ? theme.textTheme.labelLarge?.copyWith(color: c.brand) : theme.textTheme.bodyLarge?.copyWith(color: c.muted),
                  ),
                ),
              ],
              if (onTap != null && color == null) ...[
                const SizedBox(width: 8),
                Icon(external ? Icons.open_in_new_rounded : Icons.chevron_right_rounded, color: c.lineStrong, size: external ? 20 : 24),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// One of two or three, side by side: "Find a job | Refer people", "Light | Dark". The chosen one is filled.
class Segments<T> extends StatelessWidget {
  const Segments({super.key, required this.options, required this.selected, required this.onChanged, this.busy});

  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onChanged;

  /// The one being switched to, while we wait.
  final T? busy;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget side(T value, String label) {
      final on = value == selected;
      final ink = on ? c.brandInk : c.muted;
      return Semantics(
        button: true,
        selected: on,
        inMutuallyExclusiveGroup: true,
        child: AnimatedContainer(
          duration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 220),
          curve: Curves.easeOutCubic,
          constraints: const BoxConstraints(minHeight: 48),
          decoration: BoxDecoration(color: on ? c.brand : c.brand.withValues(alpha: 0), borderRadius: AppRadius.sm),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: AppRadius.sm,
              onTap: on ? null : () => onChanged(value),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                child: Center(
                  child: value == busy
                      ? SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, color: ink))
                      : Text(label, textAlign: TextAlign.center, style: Theme.of(context).textTheme.labelLarge?.copyWith(color: ink)),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(20)),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final (v, label) in options) Expanded(child: side(v, label))],
        ),
      ),
    );
  }
}

/// "Job details ⌄" / "Hide details ⌃": opens what isn't needed at first sight.
class RevealLink extends StatelessWidget {
  const RevealLink({super.key, required this.label, required this.open, required this.onTap});

  final String label;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Semantics(
        button: true,
        expanded: open,
        child: InkWell(
          borderRadius: AppRadius.sm,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: Text(label, style: Theme.of(context).textTheme.labelLarge?.copyWith(color: c.brand))),
                const SizedBox(width: 6),
                AnimatedRotation(
                  turns: open ? .5 : 0,
                  duration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 200),
                  child: Icon(Icons.keyboard_arrow_down_rounded, color: c.brand, size: 22),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What a [RevealLink] opens: grows and shrinks in place.
class Reveal extends StatelessWidget {
  const Reveal({super.key, required this.open, required this.child});

  final bool open;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSize(
    duration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 1 : 220),
    curve: Curves.easeOutCubic,
    alignment: Alignment.topCenter,
    child: open ? child : const SizedBox(width: double.infinity),
  );
}

/// "Level            Mid-level"
class LabelValue extends StatelessWidget {
  const LabelValue(this.label, this.value, {super.key});

  final String label;
  final Widget value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 2, child: Text(label, style: theme.textTheme.bodyLarge?.copyWith(color: context.colors.muted))),
          const SizedBox(width: 16),
          Expanded(
            flex: 3,
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: DefaultTextStyle.merge(style: theme.textTheme.labelLarge, textAlign: TextAlign.end, child: value),
            ),
          ),
        ],
      ),
    );
  }
}

/// A picked / not picked circle.
class Tick extends StatelessWidget {
  const Tick(this.on, {super.key});

  final bool on;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: on ? c.brand : Colors.transparent,
        border: Border.all(color: on ? c.brand : c.lineStrong, width: 2),
      ),
      child: on ? Icon(Icons.check_rounded, size: 16, color: c.brandInk) : null,
    );
  }
}

/// A small red dot on the corner of [child]: something new inside.
class NewDot extends StatelessWidget {
  const NewDot({super.key, required this.show, required this.child, this.offset = 0});

  final bool show;
  final Widget child;
  final double offset;

  @override
  Widget build(BuildContext context) {
    if (!show) return child;
    final c = context.colors;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        PositionedDirectional(
          top: -offset,
          end: -offset,
          child: Container(
            width: 13,
            height: 13,
            decoration: BoxDecoration(color: c.dot, shape: BoxShape.circle, border: Border.all(color: c.bg, width: 2)),
          ),
        ),
      ],
    );
  }
}

/// The quiet line above a page's button: "Pay only after an interview".
class ActionNote extends StatelessWidget {
  const ActionNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(bottom: 12),
    child: Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: context.colors.muted)),
  );
}

/// Opens a page over the tabs.
Future<T?> openPage<T>(BuildContext context, Widget page) =>
    Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<T>(builder: (_) => page));
