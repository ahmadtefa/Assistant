import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/presentation/playlist.dart';
import 'package:kayan_assistant/tv/tv_controller.dart';
import 'package:kayan_assistant/tv/tv_discovery.dart';

import 'fake_screen.dart';

void main() {
  test('الجزء الجديد افتراضيًا بيملا ويقص (cover)، وcontain اختياري', () {
    final PlaylistSlot slot = PlaylistSlot(id: 'slot-1');
    expect(slot.fit, SlotFit.cover);
    expect(slot.toWire()['fit'], 'cover');
    slot.fit = SlotFit.contain;
    expect(slot.toWire()['fit'], 'contain');
  });

  test('صورة 4000×3000 بتوصل للشاشة بحجمها الأصلي من غير أي تصغير', () async {
    final Directory dir = await Directory.systemTemp.createTemp('kayan-cover');
    final File picture = File('${dir.path}${Platform.pathSeparator}big.png');
    const int bytes = 3000000;
    await picture.writeAsBytes(List<int>.filled(bytes, 7));

    final FakeScreen screen = FakeScreen();
    await screen.start();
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

    final Playlist show = Playlist(
      items: <MediaItem>[
        MediaItem(
          name: 'big.png',
          path: picture.path,
          kind: MediaKind.image,
          seconds: 5,
        ),
      ],
      slots: <PlaylistSlot>[
        PlaylistSlot(id: 'slot-1', files: <String>[picture.path]),
      ],
    );

    final bool done = await tv.sendShow(
      show,
      (MediaItem item) => File(item.path).readAsBytes(),
      revision: 1,
    );
    expect(done, isTrue, reason: tv.problem ?? '');

    expect(
      screen.uploaded,
      contains(wireNameFor(MediaItem(
        name: 'big.png',
        path: picture.path,
        kind: MediaKind.image,
      ))),
    );
    expect(screen.uploadedBytes, greaterThanOrEqualTo(bytes));
    final Map<String, dynamic> layout = Map<String, dynamic>.from(
      screen.playlist!['layout'] as Map,
    );
    final List<dynamic> slots = layout['slots'] as List<dynamic>;
    final Map<String, dynamic> first = Map<String, dynamic>.from(
      slots.first as Map,
    );
    // The picture's own shape was never read here, so it is shown whole with
    // black around it instead of being cut.
    expect(first['fit'], 'contain');

    tv.dispose();
    await screen.stop();
    await dir.delete(recursive: true);
  });
}
