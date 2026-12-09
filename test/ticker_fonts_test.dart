import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/app/ticker_card.dart';
import 'package:kayan_assistant/presentation/playlist.dart';

/// The fonts a person can pick for the strip.
///
/// The four items that were already there stay first, in the same order, and
/// the ten Arabic families come after them. Every item in the list is a family
/// the program really bundles, so the preview is the same face the screen
/// draws, and the screen is told a name it has.
void main() {
  const List<String> current = <String>[
    'Tajawal',
    'Almarai',
    'NotoSansArabic',
    'system',
  ];
  const List<String> added = <String>[
    'Cairo',
    'Changa',
    'ElMessiri',
    'ReemKufi',
    'Amiri',
    'NotoKufiArabic',
    'NotoNaskhArabic',
    'Rubik',
  ];

  test('the four current items stay first and in the same order', () {
    expect(tickerFonts.keys.take(4).toList(), current);
  });

  test('the new families come after them', () {
    final List<String> keys = tickerFonts.keys.toList();
    expect(keys.skip(4).toList(), added);
  });

  test('every item in the picker is a font the screen has', () {
    for (final String family in tickerFonts.keys) {
      expect(
        Ticker.screenFonts,
        contains(family),
        reason: '$family is offered but the screen is never told it',
      );
    }
  });

  test('every family the picker offers is bundled in pubspec', () {
    final String pubspec = File('pubspec.yaml').readAsStringSync();
    for (final String family in tickerFonts.keys) {
      if (family == 'system') continue;
      expect(
        pubspec,
        contains('family: $family'),
        reason: '$family is offered but no font is declared for it',
      );
    }
  });

  test(
    'a bundled font is sent as itself, an unknown one as the system font',
    () {
      expect(Ticker(fontFamily: 'Cairo').wireFont, 'Cairo');
      expect(Ticker(fontFamily: 'NotoNaskhArabic').wireFont, 'NotoNaskhArabic');
      expect(Ticker(fontFamily: 'Some Font Nobody Has').wireFont, 'system');
    },
  );

  test('the strip the program keeps carries its weight', () {
    final Ticker t = Ticker(fontFamily: 'Cairo', bold: true);
    expect(t.bold, isTrue);
    expect(Ticker.fromJson(t.toJson()).bold, isTrue);
  });
}
