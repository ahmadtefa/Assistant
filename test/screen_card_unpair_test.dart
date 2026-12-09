import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/app/views.dart';
import 'package:kayan_assistant/tv/tv_controller.dart';

/// The card has to show the way out of a pairing that no longer works.
void main() {
  testWidgets('a paired card shows the button that lets the screen go', (
    WidgetTester tester,
  ) async {
    bool unpairPressed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: TvScreenCard(
              screenName: 'شاشة الريسبشن',
              paired: true,
              state: TvCallState.idle,
              onRing: () {},
              onUnpair: () => unpairPressed = true,
            ),
          ),
        ),
      ),
    );
    expect(find.text('إلغاء الربط'), findsOneWidget);
    await tester.tap(find.text('إلغاء الربط'));
    expect(unpairPressed, isTrue);
  });

  testWidgets('an unpaired card shows the code button and no unpair', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: TvScreenCard(
              screenName: 'شاشة الريسبشن',
              paired: false,
              state: TvCallState.idle,
              onPair: () {},
              onUnpair: () {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('اقتران بالكود'), findsOneWidget);
    expect(find.text('إلغاء الربط'), findsNothing);
  });
}
