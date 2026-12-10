import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/app/layout_card.dart';
import 'package:kayan_assistant/presentation/playlist.dart';

Widget _card(Playlist list, {VoidCallback? onAddMedia, VoidCallback? onSplit}) {
  return MaterialApp(
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: SingleChildScrollView(
          child: LayoutCard(
            playlist: list,
            onChanged: () {},
            onAddFiles: (PlaylistSlot slot) async {},
            onSplit: onSplit ?? () {},
            onSingleImage: () {},
            onAddMedia: onAddMedia,
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('a show with no files still lets him press the part buttons', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    bool askedForFiles = false;
    final Playlist empty = Playlist();
    await tester.pumpWidget(
      _card(empty, onAddMedia: () => askedForFiles = true),
    );
    final Finder split = find.widgetWithText(OutlinedButton, 'قسّم على أجزاء');
    final Finder one = find.widgetWithText(OutlinedButton, 'صورة واحدة');
    expect(tester.widget<OutlinedButton>(split).onPressed, isNotNull);
    expect(tester.widget<OutlinedButton>(one).onPressed, isNotNull);
    await tester.tap(split);
    await tester.pump();
    expect(askedForFiles, isTrue, reason: 'the button opens the file picker');
  });

  testWidgets('with files the buttons split instead of asking for more', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    bool askedForFiles = false;
    bool split = false;
    final Playlist show = Playlist();
    show.items.add(
      MediaItem(
        name: 'a.jpg',
        path: '/tmp/kayan-test/a.jpg',
        kind: MediaKind.image,
      ),
    );
    await tester.pumpWidget(
      _card(
        show,
        onAddMedia: () => askedForFiles = true,
        onSplit: () => split = true,
      ),
    );
    await tester.tap(find.widgetWithText(OutlinedButton, 'قسّم على أجزاء'));
    await tester.pump();
    expect(split, isTrue);
    expect(askedForFiles, isFalse);
  });

  testWidgets('golden: the parts card on a show with no files', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.noScaling),
        child: _card(Playlist()),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(LayoutCard),
      matchesGoldenFile('goldens/layout_card_empty.png'),
    );
  });
}
