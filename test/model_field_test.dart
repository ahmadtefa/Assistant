import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kayan_assistant/app/model_field.dart';

void main() {
  testWidgets('a page rebuilding around the field does not break the typing', (
    WidgetTester tester,
  ) async {
    String model = 'كيان';
    int saves = 0;
    late StateSetter setOuter;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setState) {
            setOuter = setState;
            return Scaffold(
              body: ModelField(
                value: model,
                labelText: 'اسم الشركة',
                onChanged: (String v) => model = v,
                onSave: () => saves++,
              ),
            );
          },
        ),
      ),
    );
    final TextEditingController before = tester
        .widget<TextField>(find.byType(TextField))
        .controller!;

    await tester.enterText(find.byType(TextField), 'كيان للطباعة');
    await tester.pump();
    expect(model, 'كيان للطباعة');

    // The office sends something every couple of seconds and the page is drawn
    // again. The field keeps its own controller, so nothing is lost.
    setOuter(() {});
    await tester.pump();
    final TextEditingController after = tester
        .widget<TextField>(find.byType(TextField))
        .controller!;
    expect(identical(before, after), isTrue);
    expect(after.text, 'كيان للطباعة');

    // A value coming from somewhere else does not overwrite a word being typed.
    model = 'اسم تاني';
    setOuter(() {});
    await tester.pump();
    expect(after.text, 'كيان للطباعة');

    // The show is written once, after the person stops, not on every letter.
    await tester.pump(const Duration(milliseconds: 700));
    expect(saves, 1);
  });

  testWidgets('a value from outside is taken while the field is left alone', (
    WidgetTester tester,
  ) async {
    String model = 'كيان';
    late StateSetter setOuter;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setState) {
            setOuter = setState;
            return Scaffold(
              body: ModelField(
                value: model,
                onChanged: (String v) => model = v,
              ),
            );
          },
        ),
      ),
    );
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'كيان',
    );

    model = 'كيان الأمل';
    setOuter(() {});
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'كيان الأمل',
    );
  });
}
