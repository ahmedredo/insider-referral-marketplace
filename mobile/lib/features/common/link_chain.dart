import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// ProLink's chain: one link per step. Steps that are done interlock; the ones ahead are thin, open links that
/// aren't joined yet. Used for a request's progress and for the interviews of a post.
class LinkChain extends StatelessWidget {
  /// Across the full width. [height] 20 in lists, 36 on a page of its own.
  const LinkChain({super.key, required this.count, required this.done, this.height = 20, this.background, this.label})
    : _step = null;

  /// Down the side of a list of steps, one link per row of [step] height.
  const LinkChain.vertical({super.key, required this.count, required this.done, required double step, this.background, this.label})
    : _step = step,
      height = 28;

  /// The most links that still read as links on a phone; longer chains are drawn to scale.
  static const maxLinks = 10;

  final int count, done;

  /// Thickness of the chain (its height, or its width when vertical).
  final double height;
  final double? _step;

  /// What the chain is drawn on (the page by default): the gap where one link passes over another.
  final Color? background;

  /// For screen readers; without it the chain is decoration (the text next to it says the same).
  final String? label;

  /// (links drawn, links joined): long chains keep their proportion, never showing full or empty when they aren't.
  static (int, int) scale(int count, int done) {
    final n = math.max(1, count);
    final d = done.clamp(0, n);
    if (n <= maxLinks) return (n, d);
    if (d == 0 || d == n) return (maxLinks, d == 0 ? 0 : maxLinks);
    return (maxLinks, (d * maxLinks / n).round().clamp(1, maxLinks - 1));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final vertical = _step != null;
    final (links, joined) = vertical ? (count, done.clamp(0, count)) : scale(count, done);
    final chain = CustomPaint(
      size: vertical ? Size(height, _step * links) : Size(double.infinity, height),
      painter: _ChainPainter(
        links: links,
        joined: joined,
        vertical: vertical,
        rtl: !vertical && Directionality.of(context) == TextDirection.rtl,
        stroke: vertical ? 8 : height * .28 + .4,
        colors: (c.brand, c.link2),
        open: c.lineStrong,
        background: background ?? c.bg,
      ),
    );
    return label == null ? ExcludeSemantics(child: chain) : Semantics(label: label, excludeSemantics: true, child: chain);
  }
}

class _ChainPainter extends CustomPainter {
  _ChainPainter({
    required this.links,
    required this.joined,
    required this.vertical,
    required this.rtl,
    required this.stroke,
    required this.colors,
    required this.open,
    required this.background,
  });

  final int links, joined;
  final bool vertical, rtl;
  final double stroke;
  final (Color, Color) colors;
  final Color open, background;

  @override
  void paint(Canvas canvas, Size size) {
    final length = vertical ? size.height : size.width;
    final thick = vertical ? size.width : size.height;
    final cell = length / links;
    final overlap = math.min(thick * .62, cell * .5);
    const gap = 5.0;
    if (rtl) {
      canvas
        ..translate(size.width, 0)
        ..scale(-1, 1);
    }

    void link(int i) {
      final on = i < joined;
      final from = i == 0
          ? 0.0
          : on
          ? i * cell - overlap / 2
          : i * cell + gap / 2;
      final to = i == links - 1
          ? length
          : i + 1 < joined
          ? (i + 1) * cell + overlap / 2
          : (i + 1) * cell - gap / 2;
      final inset = on ? stroke / 2 : 1.5;
      final rect = vertical
          ? Rect.fromLTRB(inset, from + inset, thick - inset, to - inset)
          : Rect.fromLTRB(from + inset, inset, to - inset, thick - inset);
      final shape = RRect.fromRectAndRadius(rect, Radius.circular(rect.shortestSide / 2));
      final paint = Paint()..style = PaintingStyle.stroke;
      if (on) {
        canvas.drawRRect(
          shape,
          paint
            ..color = background
            ..strokeWidth = stroke + 4,
        );
      }
      canvas.drawRRect(
        shape,
        paint
          ..color = on ? (i.isEven ? colors.$1 : colors.$2) : open
          ..strokeWidth = on ? stroke : 2,
      );
    }

    for (var i = 0; i < links; i++) {
      link(i);
    }
    // each joined link passes under the next on one side and over it on the other
    for (var i = 0; i < joined - 1; i++) {
      final joint = (i + 1) * cell;
      canvas
        ..save()
        ..clipRect(
          vertical
              ? Rect.fromLTRB(thick / 2, joint - overlap, thick + 4, joint + overlap)
              : Rect.fromLTRB(joint - overlap, thick / 2, joint + overlap, thick + 4),
          doAntiAlias: false, // a soft edge would leave a pale line across the link
        );
      link(i);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ChainPainter o) =>
      o.links != links ||
      o.joined != joined ||
      o.vertical != vertical ||
      o.rtl != rtl ||
      o.stroke != stroke ||
      o.colors != colors ||
      o.open != open ||
      o.background != background;
}
