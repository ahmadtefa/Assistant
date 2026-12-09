import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/presentation/playlist.dart';
import 'package:kayan_assistant/presentation/ticker_preview.dart';

void main() {
  group('the strip as it is saved', () {
    test('a new strip is white on navy, right to left, along the bottom', () {
      final Ticker t = Ticker();
      expect(t.isRightToLeft, isTrue);
      expect(t.noBackground, isFalse);
      expect(t.textColor, Ticker.defaultTextColor);
      expect(t.background, Ticker.defaultBackground);
      expect(t.fontFamily, Ticker.defaultFont);
      expect(t.y, greaterThan(0.8));
      expect(t.width, 1.0);
    });

    test('every choice survives being written and read back', () {
      final Ticker t = Ticker(
        enabled: true,
        text: 'اجتماع الساعة عشر',
        speed: 90,
        direction: TickerDirection.leftToRight,
        background: 0xFFC62828,
        noBackground: true,
        textColor: 0xFFE08A00,
        fontFamily: 'Tahoma',
        fontSize: 48,
        x: 0.25,
        y: 0.4,
        width: 0.6,
      );
      final Ticker back = Ticker.fromJson(t.toJson());
      expect(back.enabled, isTrue);
      expect(back.text, 'اجتماع الساعة عشر');
      expect(back.speed, 90);
      expect(back.direction, TickerDirection.leftToRight);
      expect(back.background, 0xFFC62828);
      expect(back.noBackground, isTrue);
      expect(back.textColor, 0xFFE08A00);
      expect(back.fontFamily, 'Tahoma');
      expect(back.fontSize, 48);
      expect(back.x, 0.25);
      expect(back.y, 0.4);
      expect(back.width, 0.6);
    });

    test('a show saved by an older version still opens', () {
      final Ticker back = Ticker.fromJson(<String, dynamic>{
        'enabled': true,
        'text': 'قديم',
        'speed': 60,
      });
      expect(back.text, 'قديم');
      expect(back.background, Ticker.defaultBackground);
      expect(back.y, 0.9);
      expect(back.width, 1.0);
    });

    test('a colour is read with or without the alpha', () {
      expect(Ticker.parseArgb('#FF102030', 0), 0xFF102030);
      expect(Ticker.parseArgb('#102030', 0), 0xFF102030);
      expect(Ticker.parseArgb('102030', 0), 0xFF102030);
      expect(Ticker.parseArgb('لا لون', 0xFF123456), 0xFF123456);
      expect(Ticker.parseArgb(null, 0xFF123456), 0xFF123456);
      expect(Ticker.argbHex(0xFF102030), '#FF102030');
    });

    test('a place outside the screen is pulled back inside', () {
      final Ticker t = Ticker.fromJson(<String, dynamic>{
        'x': 1.7,
        'y': -0.3,
        'width': 4,
      });
      expect(t.x, 1.0);
      expect(t.y, 0.0);
      expect(t.width, 1.0);
    });
  });

  group('the movement in the preview', () {
    test('right to left goes from the right edge to the left one', () {
      final double start = tickerOffset(
        rightToLeft: true,
        stripWidth: 200,
        textWidth: 100,
        phase: 0,
      );
      final double end = tickerOffset(
        rightToLeft: true,
        stripWidth: 200,
        textWidth: 100,
        phase: 1,
      );
      expect(start, 200);
      expect(end, -100);
    });

    test('left to right is the same journey the other way', () {
      expect(
        tickerOffset(
          rightToLeft: false,
          stripWidth: 200,
          textWidth: 100,
          phase: 0,
        ),
        -100,
      );
      expect(
        tickerOffset(
          rightToLeft: false,
          stripWidth: 200,
          textWidth: 100,
          phase: 1,
        ),
        200,
      );
    });

    test('twice the speed is twice the distance in the same second', () {
      final double slow = tickerPhase(
        elapsedSeconds: 1,
        speed: 40,
        distance: 1000,
      );
      final double fast = tickerPhase(
        elapsedSeconds: 1,
        speed: 80,
        distance: 1000,
      );
      expect(fast, closeTo(slow * 2, 0.0001));
    });

    test('the journey repeats, so the words come round again', () {
      final double a = tickerPhase(
        elapsedSeconds: 0,
        speed: 100,
        distance: 1000,
      );
      final double b = tickerPhase(
        elapsedSeconds: 10,
        speed: 100,
        distance: 1000,
      );
      expect(b, closeTo(a, 0.0001));
    });
  });

  group('the picture the person sees before sending', () {
    Future<void> pumpPreview(
      WidgetTester tester,
      Ticker ticker, {
      void Function(double x, double y)? onMoved,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 320,
                  child: TickerPreview(ticker: ticker, onMoved: onMoved),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }

    testWidgets('the words on the strip are the words that will go out', (
      WidgetTester tester,
    ) async {
      await pumpPreview(tester, Ticker(text: 'اجتماع الساعة عشر'));
      expect(find.text('اجتماع الساعة عشر'), findsOneWidget);
      expect(find.text('صورة نموذجية'), findsOneWidget);
    });

    testWidgets('a strip with no text still shows a line to judge the look', (
      WidgetTester tester,
    ) async {
      await pumpPreview(tester, Ticker(text: '   '));
      expect(find.text('نص الشريط'), findsOneWidget);
    });

    testWidgets('the strip is dragged to another place on the picture', (
      WidgetTester tester,
    ) async {
      double? x;
      double? y;
      await pumpPreview(
        tester,
        Ticker(text: 'شريط'),
        onMoved: (double nx, double ny) {
          x = nx;
          y = ny;
        },
      );
      // The drag starts on the strip itself, which is where a person grabs it.
      await tester.drag(
        find
            .descendant(
              of: find.byType(TickerPreview),
              matching: find.byType(GestureDetector),
            )
            .first,
        const Offset(-40, -30),
      );
      await tester.pump();
      expect(x, isNotNull);
      expect(y, isNotNull);
      expect(x, lessThan(0.5));
      expect(y, lessThan(0.9));
    });

    testWidgets('a strip with no background still shows over the picture', (
      WidgetTester tester,
    ) async {
      await pumpPreview(
        tester,
        Ticker(text: 'بدون خلفية', noBackground: true, textColor: 0xFFFFFFFF),
      );
      expect(find.text('بدون خلفية'), findsOneWidget);
      // The sample picture is there either way, so the words are judged over
      // something and not over a white page.
      expect(find.text('صورة نموذجية'), findsOneWidget);
    });
  });

  group('the company name and logo', () {
    test('a logo the person picked travels under its own file name', () {
      final CompanyBrand b = CompanyBrand(
        name: 'كيان',
        logoPath: 'C:\\صور\\kayan-logo.png',
      );
      expect(b.usesShippedLogo, isFalse);
      expect(b.logoFileName, 'kayan-logo.png');
    });

    test('with no picture picked the program logo is used', () {
      final CompanyBrand b = CompanyBrand(name: 'كيان');
      expect(b.usesShippedLogo, isTrue);
      expect(b.logoFileName, isEmpty);
    });

    test('the name and the logo travel in the show the screen applies', () {
      final Map<String, dynamic> manifest = Playlist().toManifest(
        playlistId: 'show-1',
        sentBy: 'أحمد',
        brand: CompanyBrand(name: 'كيان', logoPath: '/tmp/kayan.png'),
      );
      expect((manifest['brand'] as Map<String, dynamic>)['name'], 'كيان');
      expect((manifest['brand'] as Map<String, dynamic>)['logo'], 'kayan.png');
    });

    test('hiding the screen top bar is kept and travels with the show', () {
      final Presentation p = Presentation(hideHeader: true);
      expect(Presentation.fromJson(p.toJson()).hideHeader, isTrue);
      expect(
        Playlist().toManifest(
          playlistId: 'show-1',
          sentBy: 'أحمد',
          hideHeader: true,
        )['hideHeader'],
        isTrue,
      );
      // A show saved before the switch existed opens with the bar showing.
      expect(Presentation.fromJson(<String, dynamic>{}).hideHeader, isFalse);
    });

    test('a saved show keeps the name and the logo', () {
      final Presentation p = Presentation(
        brand: CompanyBrand(name: 'كيان', logoPath: '/tmp/kayan.png'),
      );
      final Presentation back = Presentation.fromJson(p.toJson());
      expect(back.brand.name, 'كيان');
      expect(back.brand.logoPath, '/tmp/kayan.png');
    });
  });
}
