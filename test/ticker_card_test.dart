import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/app/theme.dart';
import 'package:kayan_assistant/app/ticker_card.dart';
import 'package:kayan_assistant/presentation/playlist.dart';

void main() {
  Widget host(
    Ticker ticker, {
    required VoidCallback onChanged,
    Future<bool> Function(Ticker)? onSend,
  }) {
    return MaterialApp(
      theme: buildAssistantTheme(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: TickerCard(
            ticker: ticker,
            onChanged: onChanged,
            onSend: onSend ?? (Ticker _) async => true,
          ),
        ),
      ),
    );
  }

  testWidgets('the words stay in the field they are typed into', (
    WidgetTester tester,
  ) async {
    final Ticker ticker = Ticker();
    int saves = 0;
    await tester.pumpWidget(host(ticker, onChanged: () => saves++));

    await tester.enterText(find.byType(TextField).first, 'اجتماع الساعة عشر');
    await tester.pump();
    expect(ticker.text, 'اجتماع الساعة عشر');

    final TextEditingController first = tester
        .widget<TextField>(find.byType(TextField).first)
        .controller!;

    // The program rebuilds this card whenever a device on the network says
    // something. The field has to keep the same controller, or the keyboard
    // loses the letters it is still joining and Arabic comes out scrambled.
    await tester.pumpWidget(host(ticker, onChanged: () => saves++));
    final TextField after = tester.widget<TextField>(
      find.byType(TextField).first,
    );
    expect(identical(after.controller, first), isTrue);
    expect(after.controller!.text, 'اجتماع الساعة عشر');

    // Typing does not write the file on every letter; it is written once the
    // person stops.
    expect(saves, 0);
    await tester.pump(const Duration(milliseconds: 700));
    expect(saves, 1);
  });

  testWidgets('the colours and the font wait behind one line', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(host(Ticker(), onChanged: () {}));
    expect(find.text('الكلام اللي يمشي على الشاشة'), findsOneWidget);
    expect(find.text('السرعة'), findsOneWidget);
    expect(find.text('نوع الخط'), findsNothing);

    await tester.tap(find.text('الشكل والخط'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('نوع الخط'), findsOneWidget);
  });

  testWidgets('the send button carries the words that were typed', (
    WidgetTester tester,
  ) async {
    final Ticker ticker = Ticker(enabled: true);
    Ticker? sent;
    await tester.pumpWidget(
      host(
        ticker,
        onChanged: () {},
        onSend: (Ticker t) async {
          sent = t;
          return true;
        },
      ),
    );
    await tester.enterText(find.byType(TextField).first, 'برجاء التوجه للقاعة');
    await tester.pump();
    await tester.tap(find.text('ابعت الشريط للشاشة'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(sent?.text, 'برجاء التوجه للقاعة');
  });

  testWidgets('a switched-off strip says where its switch is', (
    WidgetTester tester,
  ) async {
    final Ticker ticker = Ticker(enabled: false);
    await tester.pumpWidget(
      host(ticker, onChanged: () {}, onSend: (Ticker t) async => true),
    );
    await tester.tap(find.text('ابعت الشريط للشاشة'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.text(
        'الشريط مقفول: افتح تاب «العرض» وشغّل «شريط النص المتحرك» وبعدها ابعت.',
      ),
      findsOneWidget,
    );
  });

  test('a show saved before the strip had a switch opens with it showing', () {
    expect(Ticker.fromJson(<String, dynamic>{}).enabled, isTrue);
    expect(
      Ticker.fromJson(<String, dynamic>{'enabled': false}).enabled,
      isFalse,
    );
  });

  testWidgets('a position button moves the strip and keeps it', (
    WidgetTester tester,
  ) async {
    final Ticker ticker = Ticker(y: 0.9);
    int saves = 0;
    await tester.pumpWidget(host(ticker, onChanged: () => saves++));
    await tester.tap(find.text('فوق'));
    await tester.pump();
    expect(ticker.y, closeTo(0.10, 0.001));
    expect(saves, 1);
  });

  testWidgets('the size slider runs 24 to 120 and starts at 48', (
    WidgetTester tester,
  ) async {
    final Ticker ticker = Ticker(enabled: true);
    expect(ticker.fontSize, 48);
    await tester.pumpWidget(host(ticker, onChanged: () {}));
    await tester.tap(find.text('الشكل والخط'));
    await tester.pump(const Duration(milliseconds: 400));
    final Slider size = tester
        .widgetList<Slider>(find.byType(Slider))
        .firstWhere((Slider s) => s.max == 120);
    expect(size.min, 24);
    expect(size.max, 120);
    expect(size.value, 48);
  });

  test('a saved size outside the screen range is brought inside it', () {
    expect(Ticker.fromJson(<String, dynamic>{'fontSize': 18}).fontSize, 24);
    expect(Ticker.fromJson(<String, dynamic>{'fontSize': 200}).fontSize, 120);
    expect(Ticker.fromJson(<String, dynamic>{}).fontSize, 48);
  });

  testWidgets('a very narrow bar gets a hint, a wide one gets nothing', (
    WidgetTester tester,
  ) async {
    const String hint = 'العرض ده صغير أوي، النص مش هيبان';
    final Ticker ticker = Ticker(enabled: true)..width = 0.1;
    await tester.pumpWidget(host(ticker, onChanged: () {}));
    await tester.tap(find.text('الشكل والخط'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(hint), findsOneWidget);
    ticker.width = 0.2;
    await tester.pumpWidget(host(ticker, onChanged: () {}));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(hint), findsNothing);
    ticker.width = 0.5;
    await tester.pumpWidget(host(ticker, onChanged: () {}));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(hint), findsNothing);
  });
}
