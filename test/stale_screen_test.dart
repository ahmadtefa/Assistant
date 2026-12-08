import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/presentation/playlist.dart';
import 'package:kayan_assistant/tv/tv_controller.dart';
import 'package:kayan_assistant/tv/tv_discovery.dart';

import 'fake_screen.dart';

Future<TvController> _paired(FakeScreen screen) async {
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

Playlist _show(File picture) => Playlist(
      items: <MediaItem>[
        MediaItem(
          name: 'a.png',
          path: picture.path,
          kind: MediaKind.image,
          seconds: 5,
        ),
      ],
    );

void main() {
  late Directory dir;
  late File picture;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('kayan-stale');
    picture = File('${dir.path}${Platform.pathSeparator}a.png');
    await picture.writeAsBytes(<int>[1, 2, 3, 4]);
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  test('شاشة فضلت على عرض قديم بتقول كده بدل ما تسيب الشغل ساكت', () async {
    final FakeScreen screen = FakeScreen();
    await screen.start();
    final TvController tv = await _paired(screen);
    Future<List<int>> read(MediaItem _) async => <int>[1, 2, 3, 4];

    final bool first =
        await tv.sendShow(_show(picture), read, revision: 1);
    expect(first, isTrue, reason: tv.problem ?? '');

    // The screen takes the answer and keeps the show it already had.
    screen.ignoreApply = true;
    final bool second =
        await tv.sendShow(_show(picture), read, revision: 2);
    expect(second, isFalse);
    expect(tv.problem ?? '', contains('عرض قديم'));
  });

  test('ملف كبير بيتبعت على دفعات والتقدم بيوصل لآخره', () async {
    final FakeScreen screen = FakeScreen();
    await screen.start();
    final TvController tv = await _paired(screen);
    final File big = File('${dir.path}${Platform.pathSeparator}big.png');
    // Bigger than one slice, so the send is cut into more than one write.
    await big.writeAsBytes(
        List<int>.filled(1024 * 1024, 9)); // 1 MB

    double last = 0;
    tv.addListener(() {
      final double? at = tv.uploadProgress;
      if (at != null) last = at;
    });

    final bool done = await tv.sendShow(
      _show(big),
      (MediaItem item) => File(item.path).readAsBytes(),
      revision: 1,
    );
    expect(done, isTrue, reason: tv.problem ?? '');
    expect(last, greaterThan(0.9));
    expect(tv.uploadProgress, isNull);
    // Every slice arrived: nothing was cut off at the screen.
    expect(screen.uploadedBytes, 1024 * 1024);
  });
}
