import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/app/settings.dart';
import 'package:kayan_assistant/presentation/playlist.dart';
import 'package:kayan_assistant/tv/tv_client.dart';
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
    dir = await Directory.systemTemp.createTemp('kayan-rev');
    picture = File('${dir.path}${Platform.pathSeparator}a.png');
    await picture.writeAsBytes(<int>[1, 2, 3, 4]);
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  test('إرسالين ورا بعض بيعدّوا، والرقم بيزيد واحد كل مرة', () async {
    final FakeScreen screen = FakeScreen();
    await screen.start();
    final TvController tv = await _paired(screen);
    final Playlist show = _show(picture);
    Future<List<int>> read(MediaItem _) async => <int>[1, 2, 3, 4];

    int first = 0;
    int second = 0;
    expect(
      await tv.sendShow(
        show,
        read,
        revision: 1,
        onRevisionUsed: (int used) => first = used,
      ),
      isTrue,
    );
    expect(
      await tv.sendShow(
        show,
        read,
        revision: first + 1,
        onRevisionUsed: (int used) => second = used,
      ),
      isTrue,
    );
    expect(first, 1);
    expect(second, 2);
    expect(screen.applied, 2);
    tv.dispose();
    await screen.stop();
  });

  test('شاشة سبقت البرنامج بمراجعة: الإرسال بيتكرر لوحده وينجح', () async {
    final FakeScreen screen = FakeScreen();
    await screen.start();
    screen.applied = 5;
    final TvController tv = await _paired(screen);
    final Playlist show = _show(picture);
    Future<List<int>> read(MediaItem _) async => <int>[1, 2, 3, 4];

    int used = 0;
    final bool done = await tv.sendShow(
      show,
      read,
      revision: 1,
      onRevisionUsed: (int value) => used = value,
    );
    expect(done, isTrue, reason: tv.problem ?? '');
    expect(used, 6);
    expect(screen.applied, 6);
    tv.dispose();
    await screen.stop();
  });

  test('الرقم بيتحفظ ويرجع بعد إعادة تشغيل البرنامج', () async {
    final AppSettings settings = AppSettings(
      deviceId: 'dev-1',
      name: 'المدير',
      manager: true,
      home: dir,
    );
    settings.screenRevisions['screen-1'] = 7;
    await settings.save();
    final AppSettings again = await AppSettings.loadFrom(dir, manager: true);
    expect(again.screenRevisions['screen-1'], 7);
  });

  test('قراءة الرقم من رد الشاشة', () {
    expect(revisionFromErrorBody('{"error":"قديمة","revision":9}'), 9);
    expect(revisionFromErrorBody('{"current":12}'), 12);
    expect(revisionFromErrorBody('ابعت نسخة برقم revision أكبر من 4'), 4);
    expect(revisionFromErrorBody('حاجة تانية'), isNull);
  });
}
