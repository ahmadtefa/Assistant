import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/presentation/playlist.dart';
import 'package:kayan_assistant/presentation/ticker_preview.dart';

/// The font of the strip, on both roads to the screen.
///
/// The screen's own ticker endpoint names the font `fontFamily`, and the show
/// the program applies carries the strip in the same shape. The program's own
/// saved show keeps `font`, so a show saved before this change still opens with
/// the font it was saved with.
void main() {
  group('the show the screen applies', () {
    Playlist show() => Playlist(
      items: <MediaItem>[
        MediaItem(name: 'a.png', path: '/tmp/a.png', kind: MediaKind.image),
      ],
      slots: <PlaylistSlot>[
        PlaylistSlot(id: 'slot-1', files: <String>['a.png']),
      ],
    );

    test('carries the font under the name the screen reads', () {
      final Map<String, dynamic> manifest = show().toManifest(
        playlistId: 'show-1',
        sentBy: 'أحمد',
        ticker: Ticker(enabled: true, text: 'خبر', fontFamily: 'Cairo'),
      );
      final Map<String, dynamic> strip =
          manifest['ticker'] as Map<String, dynamic>;
      expect(strip['fontFamily'], 'Cairo');
    });

    test('still carries the name the program saves, so old shows open', () {
      final Map<String, dynamic> manifest = show().toManifest(
        playlistId: 'show-1',
        sentBy: 'أحمد',
        ticker: Ticker(enabled: true, text: 'خبر', fontFamily: 'Changa'),
      );
      final Map<String, dynamic> strip =
          manifest['ticker'] as Map<String, dynamic>;
      expect(strip['font'], 'Changa');
      expect(Ticker.fromJson(strip).fontFamily, 'Changa');
    });

    test('asks for the system font when the screen has no such font', () {
      final Map<String, dynamic> manifest = show().toManifest(
        playlistId: 'show-1',
        sentBy: 'أحمد',
        ticker: Ticker(enabled: true, text: 'خبر', fontFamily: 'Comic Sans'),
      );
      final Map<String, dynamic> strip =
          manifest['ticker'] as Map<String, dynamic>;
      expect(strip['fontFamily'], 'system');
    });
  });

  group('a show saved before this change', () {
    test('opens with the font it was saved with', () {
      expect(
        Ticker.fromJson(<String, dynamic>{'font': 'Amiri'}).fontFamily,
        'Amiri',
      );
    });

    test('a show that came back from a screen is read by its screen name', () {
      expect(
        Ticker.fromJson(<String, dynamic>{'fontFamily': 'Rubik'}).fontFamily,
        'Rubik',
      );
    });
  });

  group('the picture before sending', () {
    Future<void> pump(WidgetTester tester, Ticker ticker) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 320,
                  child: TickerPreview(ticker: ticker),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }

    FontWeight? weightOf(WidgetTester tester, String words) {
      final Text text = tester.widget<Text>(find.text(words).first);
      return text.style?.fontWeight;
    }

    testWidgets('heavy words are heavy in the picture too', (
      WidgetTester tester,
    ) async {
      await pump(tester, Ticker(text: 'خبر', fontFamily: 'Cairo', bold: true));
      expect(weightOf(tester, 'خبر'), FontWeight.w700);
    });

    testWidgets('plain words are not', (WidgetTester tester) async {
      await pump(tester, Ticker(text: 'خبر', fontFamily: 'Cairo'));
      expect(weightOf(tester, 'خبر'), FontWeight.w600);
    });

    testWidgets('the words move as the clock ticks', (
      WidgetTester tester,
    ) async {
      await pump(
        tester,
        Ticker(text: 'خبر عاجل', fontFamily: 'Cairo', speed: 120),
      );
      final Rect first = tester.getRect(find.text('خبر عاجل'));
      await tester.pump(const Duration(seconds: 1));
      final Rect second = tester.getRect(find.text('خبر عاجل'));
      expect(
        second.left,
        lessThan(first.left),
        reason: 'the strip is drawn once and never again',
      );
    });

    testWidgets('the picture uses the chosen family', (
      WidgetTester tester,
    ) async {
      await pump(tester, Ticker(text: 'خبر', fontFamily: 'ReemKufi'));
      final Text text = tester.widget<Text>(find.text('خبر').first);
      expect(text.style?.fontFamily, 'ReemKufi');
    });
  });
}
