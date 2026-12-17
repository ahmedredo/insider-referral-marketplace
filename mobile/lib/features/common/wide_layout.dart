import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/shells.dart';

/// The web app on a laptop ([WideFrame]): how many cards fit on a row of this page (always 1 on phones).
int cardColumns(BuildContext context, {double minCard = 340, int max = 3}) {
  if (!WideFrame.isWide(context)) return 1;
  final width = MediaQuery.sizeOf(context).width - 32;
  return math.max(1, ((width + 16) / (minCard + 16)).floor()).clamp(1, max);
}

/// [count] items as rows of [columns] (one item a row on phones): the number of rows a list builds.
int gridRows(int count, int columns) => (count / columns).ceil();

/// Row [row] of a card grid: up to [columns] cards side by side, with empty space after the last card.
/// [sameHeight]: the cards of a row get the tallest one's height (cards that can be measured: no LayoutBuilder).
Widget gridRow<T>(List<T> items, int row, int columns, Widget Function(T item) card, {double gap = 16, bool sameHeight = false}) {
  if (columns == 1) return card(items[row]);
  final from = row * columns;
  final cards = Row(
    crossAxisAlignment: sameHeight ? CrossAxisAlignment.stretch : CrossAxisAlignment.start,
    children: [
      for (var k = 0; k < columns; k++) ...[
        if (k > 0) SizedBox(width: gap),
        Expanded(child: from + k < items.length ? card(items[from + k]) : const SizedBox.shrink()),
      ],
    ],
  );
  return sameHeight ? IntrinsicHeight(child: cards) : cards;
}
