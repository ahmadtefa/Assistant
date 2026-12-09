import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/presentation/playlist.dart';
import 'package:kayan_assistant/presentation/ticker_preview.dart';

/// Pictures of the strip in every family the program bundles, so the faces can
/// be looked at instead of assumed.
///
///   SCREENS=1 flutter test test/font_faces_shot_test.dart --update-goldens
///
/// It is skipped in CI because a golden is a picture of one machine.
final bool _enabled = Platform.environment['SCREENS'] == '1';

/// The files behind each family, exactly as pubspec declares them.
const Map<String, List<String>> _faces = <String, List<String>>{
  'Tajawal': <String>[
    'assets/fonts/Tajawal/Tajawal-Regular.ttf',
    'assets/fonts/Tajawal/Tajawal-Bold.ttf',
  ],
  'Almarai': <String>[
    'assets/fonts/Almarai/Almarai-Regular.ttf',
    'assets/fonts/Almarai/Almarai-Bold.ttf',
  ],
  'NotoSansArabic': <String>[
    'assets/fonts/NotoSansArabic/NotoSansArabic-Variable.ttf',
  ],
  'Amiri': <String>[
    'assets/fonts/Amiri/Amiri-Regular.ttf',
    'assets/fonts/Amiri/Amiri-Bold.ttf',
  ],
  'Cairo': <String>['assets/fonts/Cairo/Cairo-Variable.ttf'],
  'Changa': <String>['assets/fonts/Changa/Changa-Variable.ttf'],
  'ElMessiri': <String>['assets/fonts/ElMessiri/ElMessiri-Variable.ttf'],
  'ReemKufi': <String>['assets/fonts/ReemKufi/ReemKufi-Variable.ttf'],
  'NotoKufiArabic': <String>[
    'assets/fonts/NotoKufiArabic/NotoKufiArabic-Variable.ttf',
  ],
  'NotoNaskhArabic': <String>[
    'assets/fonts/NotoNaskhArabic/NotoNaskhArabic-Variable.ttf',
  ],
  'Rubik': <String>['assets/fonts/Rubik/Rubik-Variable.ttf'],
};

Future<void> _load(String family, List<String> paths) async {
  final FontLoader loader = FontLoader(family);
  for (final String path in paths) {
    final Uint8List bytes = await File(path).readAsBytes();
    loader.addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

void main() {
  setUpAll(() async {
    await _load('IBMPlexSansArabic', <String>[
      'assets/fonts/IBMPlexSansArabic-Regular.ttf',
      'assets/fonts/IBMPlexSansArabic-Bold.ttf',
    ]);
    for (final MapEntry<String, List<String>> face in _faces.entries) {
      await _load(face.key, face.value);
    }
  });

  for (final String family in _faces.keys) {
    testWidgets('the strip in $family', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(760, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              backgroundColor: const Color(0xFF101820),
              body: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Text(
                      family,
                      style: const TextStyle(
                        fontFamily: 'IBMPlexSansArabic',
                        fontSize: 18,
                        color: Colors.white70,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'عروض الأسبوع على كيان ١٢٣٤٥',
                      style: TextStyle(
                        fontFamily: family,
                        fontSize: 30,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      'عروض الأسبوع على كيان ١٢٣٤٥',
                      style: TextStyle(
                        fontFamily: family,
                        fontSize: 30,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: 700,
                      child: TickerPreview(
                        height: 300,
                        ticker: Ticker(
                          enabled: true,
                          text: 'عروض الأسبوع على كيان ١٢٣٤٥',
                          fontFamily: family,
                          fontSize: 34,
                          speed: 100,
                          x: 0.5,
                          y: 0.5,
                          width: 1.0,
                          noBackground: true,
                          textColor: 0xFFFFFFFF,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: 700,
                      child: TickerPreview(
                        height: 150,
                        ticker: Ticker(
                          enabled: true,
                          text: 'نفس الخط عريض ١٢٣٤٥',
                          fontFamily: family,
                          bold: true,
                          fontSize: 30,
                          speed: 100,
                          x: 0.5,
                          y: 0.5,
                          width: 1.0,
                          noBackground: true,
                          textColor: 0xFFFFFFFF,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      // Three seconds in, the words are on the strip instead of just outside
      // its right edge, so the face can be looked at.
      await tester.pump(const Duration(seconds: 3));
      await expectLater(
        find.byType(Scaffold),
        matchesGoldenFile('goldens/fonts/$family.png'),
      );
    }, skip: !_enabled);
  }
}
