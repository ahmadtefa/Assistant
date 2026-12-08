import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/presentation/playlist.dart';
import 'package:kayan_assistant/tv/tv_controller.dart';
import 'package:kayan_assistant/tv/tv_discovery.dart';

import 'fake_screen.dart';

Future<TvController> _manager(FakeScreen screen) async {
  final TvController tv = TvController(
    discovery: TvDiscovery(
      port: screen.udpPort,
      listenPort: 0,
      interval: const Duration(seconds: 30),
    ),
  );
  await tv.restorePairing(
    savedId: '127.0.0.1:${screen.port}',
    token: FakeScreen.token,
    savedName: 'شاشة الريسبشن',
  );
  return tv;
}

void main() {
  test('مدير تاني بيفتح يلاقي إعداد المدير الأول زي ما هو', () async {
    final Directory dir = await Directory.systemTemp.createTemp('kayan-cfg');
    final File picture = File('${dir.path}${Platform.pathSeparator}a.png');
    await picture.writeAsBytes(<int>[1, 2, 3, 4]);

    final FakeScreen screen = FakeScreen();
    await screen.start();

    // المدير الأول: تقسيمة عمودين، خلفية رمادية، ظل مقفول، شريط عريض.
    final TvController first = await _manager(screen);
    final Playlist show = Playlist(
      layout: PlaylistLayout.pair,
      gap: 20,
      background: 0xFF223344,
      slotShadow: false,
      slots: <PlaylistSlot>[
        PlaylistSlot(id: 'slot-1', files: <String>[picture.path]),
        PlaylistSlot(id: 'slot-2', files: <String>[picture.path]),
      ],
    );
    final Ticker strip = Ticker(
      enabled: true,
      text: 'كيان',
      bold: true,
      textColor: 0xFFFFCC00,
      background: 0xFF102030,
    );
    final bool sent = await first.sendShow(
      show,
      (MediaItem item) => File(item.path).readAsBytes(),
      ticker: strip,
      revision: 1,
    );
    expect(sent, isTrue, reason: first.problem ?? '');

    // المدير التاني: بيقرا من الشاشة، مش من فراغ.
    final TvController second = await _manager(screen);
    final Map<String, dynamic>? saved = await second.fetchSavedShow();
    expect(saved, isNotNull);
    final Playlist? adopted = Playlist.fromManifest(saved);
    expect(adopted, isNotNull);
    expect(adopted!.layout, PlaylistLayout.pair);
    expect(adopted.gap, 20);
    expect(adopted.background, 0xFF223344);
    expect(adopted.slotShadow, isFalse);
    expect(adopted.slots.length, 2);
    final Ticker? adoptedStrip = Playlist.tickerFromManifest(saved);
    expect(adoptedStrip, isNotNull);
    expect(adoptedStrip!.text, 'كيان');
    expect(adoptedStrip.bold, isTrue);
    expect(adoptedStrip.textColor, 0xFFFFCC00);

    // وإعادة فتح البرنامج (اتصال جديد) ترجع نفس الإعداد.
    final TvController third = await _manager(screen);
    final Map<String, dynamic>? again = await third.fetchSavedShow();
    final Playlist? reopened = Playlist.fromManifest(again);
    expect(reopened!.background, 0xFF223344);
    expect(reopened.slotShadow, isFalse);

    first.dispose();
    second.dispose();
    third.dispose();
    await screen.stop();
    await dir.delete(recursive: true);
  });
}
