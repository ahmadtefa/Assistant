import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/app/permissions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel('kayan/permissions');

  void mockStatus(Map<String, bool> status) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          if (call.method == 'status') return status;
          return null;
        });
  }

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets(
    'a refused setting shows as مقفول with the one button that fixes it',
    (WidgetTester tester) async {
      mockStatus(<String, bool>{
        'notifications': false,
        'fullScreen': true,
        'battery': false,
      });
      await tester.pumpWidget(
        MaterialApp(home: PermissionsScreen(onDone: () {})),
      );
      await tester.pumpAndSettle();

      expect(find.text('مقفول'), findsNWidgets(2));
      expect(find.text('مسموح'), findsOneWidget);
      expect(find.text('اسمح بالإشعارات'), findsOneWidget);
      expect(find.text('غير التقييد'), findsOneWidget);
    },
  );

  testWidgets('everything allowed shows no action button', (
    WidgetTester tester,
  ) async {
    mockStatus(<String, bool>{
      'notifications': true,
      'fullScreen': true,
      'battery': true,
    });
    await tester.pumpWidget(
      MaterialApp(home: PermissionsScreen(onDone: () {})),
    );
    await tester.pumpAndSettle();

    expect(find.text('مسموح'), findsNWidgets(3));
    expect(find.text('مقفول'), findsNothing);
  });

  testWidgets('the warning bar stays inside the program and opens the screen', (
    WidgetTester tester,
  ) async {
    bool opened = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PermissionsWarning(onOpen: () => opened = true)),
      ),
    );
    expect(find.textContaining('الصوت مقفول على الجهاز ده'), findsOneWidget);
    await tester.tap(find.text('افتح'));
    expect(opened, isTrue);
  });
}
