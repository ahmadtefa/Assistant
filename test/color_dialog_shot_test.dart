import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/app/color_picker.dart';
import 'package:kayan_assistant/app/theme.dart';

void main() {
  testWidgets('the full colour dialog', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssistantTheme(),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: Brand.background,
            body: Center(
              child: ColorPickerDialog(
                current: 0xFF1E3A5F,
                recent: <int>[0xFFC62828, 0xFFFFC107, 0xFF1B7F3B],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(ColorPickerDialog),
      matchesGoldenFile('goldens/color-dialog.png'),
    );
  });
}
