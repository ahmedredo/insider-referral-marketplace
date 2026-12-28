import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insider_referral/core/scroll_behavior.dart';

/// A name longer than its box, in a scrolling form like the sign-up page.
Future<(TextEditingController, ScrollController)> _pump(WidgetTester tester) async {
  final name = TextEditingController(text: 'Mahmoud Abdelhamid Mohamed Selim Abdelrahman');
  final scroll = ScrollController();
  addTearDown(name.dispose);
  addTearDown(scroll.dispose);
  await tester.pumpWidget(
    MaterialApp(
      scrollBehavior: const AppScrollBehavior(),
      home: Scaffold(
        body: ListView(
          children: [
            SizedBox(width: 300, child: TextField(controller: name, scrollController: scroll)),
            const SizedBox(height: 2000),
          ],
        ),
      ),
    ),
  );
  return (name, scroll);
}

void main() {
  setUp(() {
    final view = TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.physicalSize = const Size(300, 700);
    view.devicePixelRatio = 1;
    addTearDown(view.reset);
  });

  testWidgets('a long name: sliding along it moves the cursor, also past the edge of the box', (tester) async {
    final (name, scroll) = await _pump(tester);
    final box = tester.getRect(find.byType(TextField));
    await tester.tapAt(box.centerLeft + const Offset(40, 0));
    await tester.pump(const Duration(seconds: 1));
    final start = name.selection.extentOffset;
    expect(scroll.position.maxScrollExtent, greaterThan(0), reason: 'the name is longer than the box');

    final finger = await tester.startGesture(box.centerLeft + const Offset(40, 0));
    for (var i = 0; i < 10; i++) {
      await finger.moveBy(const Offset(12, 0));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(name.selection.isCollapsed, isTrue, reason: 'a cursor, not selected text');
    final middle = name.selection.extentOffset;
    expect(middle, greaterThan(start));

    // one letter back (test letters are 16 wide)
    await finger.moveBy(const Offset(-16, 0));
    await tester.pump();
    expect(name.selection.extentOffset, middle - 1);

    // past the edge: the text follows, all the way to the last letter
    await finger.moveTo(box.centerRight + const Offset(20, 0));
    for (var i = 0; i < 60; i++) {
      await finger.moveBy(Offset(i.isEven ? 1 : -1, 0));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await finger.up();
    await tester.pumpAndSettle();
    expect(name.selection.extentOffset, name.text.length);
    expect(scroll.offset, greaterThan(0), reason: 'the text follows the cursor');
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
