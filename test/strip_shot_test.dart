import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/app/theme.dart';
import 'package:kayan_assistant/app/ticker_card.dart';
import 'package:kayan_assistant/presentation/playlist.dart';

/// A picture of the line the office sees when the strip is switched off.
///
/// Run it with the picture next to it:
///   SCREENS=1 flutter test test/strip_shot_test.dart --update-goldens
final bool _enabled = Platform.environment['SCREENS'] == '1';

Future<void> _load(String family, List<String> files) async {
  final FontLoader loader = FontLoader(family);
  for (final String f in files) {
    final File file = File(f);
    if (!file.existsSync()) continue;
    final Uint8List bytes = await file.readAsBytes();
    loader.addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

Widget _shell(Widget home) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildAssistantTheme(),
    locale: const Locale('ar'),
    supportedLocales: const <Locale>[Locale('ar')],
    localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    builder: (BuildContext context, Widget? child) => Directionality(
      textDirection: TextDirection.rtl,
      child: child ?? const SizedBox.shrink(),
    ),
    home: home,
  );
}

Future<void> _settle(WidgetTester tester, {int rounds = 12}) async {
  for (int i = 0; i < rounds; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
}

void main() {
  setUpAll(() async {
    if (!_enabled) return;
    const List<String> files = <String>[
      'assets/fonts/IBMPlexSansArabic-Regular.ttf',
      'assets/fonts/IBMPlexSansArabic-Medium.ttf',
      'assets/fonts/IBMPlexSansArabic-SemiBold.ttf',
      'assets/fonts/IBMPlexSansArabic-Bold.ttf',
    ];
    await _load('IBMPlexSansArabic', files);
    await _load('Roboto', files);
    await _load('MaterialIcons', <String>[
      '/tmp/sdk/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
  });

  testWidgets('the line for a switched-off strip', (
    WidgetTester tester,
  ) async {
    if (!_enabled) return;

    await tester.binding.setSurfaceSize(const Size(420, 620));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final Ticker ticker = Ticker(enabled: false, text: 'اجتماع الساعة عشر');
    await tester.pumpWidget(
      _shell(
        Scaffold(
          backgroundColor: const Color(0xFFF2F4F7),
          body: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: TickerCard(
                ticker: ticker,
                onChanged: () {},
                onSend: (Ticker _) async => true,
              ),
            ),
          ),
        ),
      ),
    );
    await _settle(tester);
    await tester.tap(find.text('ابعت الشريط للشاشة'));
    await _settle(tester);
    await expectLater(
      find.byType(Scaffold).last,
      matchesGoldenFile('goldens/manager-ticker-off.png'),
    );
    stderr.writeln('SHOT manager-ticker-off');
  });
}
