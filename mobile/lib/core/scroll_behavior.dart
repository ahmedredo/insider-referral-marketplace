import 'package:flutter/material.dart';

/// Android: sliding a finger along a one-line text box moves the cursor letter by letter, like in other apps. When the
/// text is longer than the box, Flutter scrolls the text instead and the cursor stays where it was, so one letter in
/// the middle of a long name is hard to reach. The text still follows the cursor to both ends.
///
/// Flutter already does the same on iPhones (EditableText's _NeverUserScrollableScrollPhysics).
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    final physics = super.getScrollPhysics(context);
    final oneLineText =
        getPlatform(context) == TargetPlatform.android && context.findAncestorWidgetOfExactType<EditableText>()?.maxLines == 1;
    return oneLineText ? _NotByFinger(parent: physics) : physics;
  }
}

/// Fingers don't scroll it; the cursor does. (NeverScrollableScrollPhysics would also stop the page from bringing the
/// box into view.)
class _NotByFinger extends ScrollPhysics {
  const _NotByFinger({super.parent});

  @override
  _NotByFinger applyTo(ScrollPhysics? ancestor) => _NotByFinger(parent: buildParent(ancestor));

  @override
  bool get allowUserScrolling => false;
}
