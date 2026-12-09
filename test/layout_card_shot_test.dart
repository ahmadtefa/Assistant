import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/app/layout_card.dart';
import 'package:kayan_assistant/app/theme.dart';
import 'package:kayan_assistant/presentation/playlist.dart';

void main() {
  testWidgets('the parts card with the shadow preview', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final Playlist show = Playlist(
      layout: PlaylistLayout.grid,
      slots: <PlaylistSlot>[
        PlaylistSlot(id: 'slot-1', files: <String>['a.png', 'b.png']),
        PlaylistSlot(id: 'slot-2', files: <String>['c.png']),
        PlaylistSlot(id: 'slot-3', files: <String>['d.png']),
        PlaylistSlot(
          id: 'slot-4',
          kind: SlotKind.video,
          files: <String>['v.mp4'],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssistantTheme(),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: Brand.background,
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: LayoutCard(
                playlist: show,
                onChanged: () {},
                onAddFiles: (PlaylistSlot _) async {},
                onSplit: () {},
                onSingleImage: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(LayoutCard),
      matchesGoldenFile('goldens/layout-shadow.png'),
    );
    // A golden is a picture of one machine, so CI leaves it alone.
  }, skip: Platform.environment['SCREENS'] != '1');
}
