import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/presentation/playlist.dart';
import 'package:kayan_assistant/tv/tv_client.dart';
import 'package:kayan_assistant/tv/tv_screen.dart';

import 'fake_screen.dart';

void main() {
  test('the shape follows the count, and the person can pick one', () {
    expect(layoutForCount(0), PlaylistLayout.single);
    expect(layoutForCount(1), PlaylistLayout.single);
    expect(layoutForCount(2), PlaylistLayout.pair);
    expect(layoutForCount(5), PlaylistLayout.grid);
    expect(layoutForCount(9), PlaylistLayout.wall);

    final Playlist p = Playlist(
      items: <MediaItem>[
        MediaItem(name: 'a.jpg', path: '/x/a.jpg', kind: MediaKind.image),
        MediaItem(name: 'b.jpg', path: '/x/b.jpg', kind: MediaKind.image),
      ],
    );
    expect(p.shape, PlaylistLayout.pair);
    p.layout = PlaylistLayout.single;
    expect(p.shape, PlaylistLayout.single);
  });

  test('only pictures and videos are taken, and the extension decides', () {
    expect(kindOf('منتج.JPG'), MediaKind.image);
    expect(kindOf('فيلم.mp4'), MediaKind.video);
    expect(kindOf('ملف.pdf'), isNull);
    expect(kindOf('بلا امتداد'), isNull);
  });

  test('a show with no files says what to do before it is sent', () {
    final Playlist empty = Playlist();
    expect(empty.problems.single, contains('مفيش ملفات'));

    final Playlist bad = Playlist(
      items: <MediaItem>[
        MediaItem(
          name: 'a.jpg',
          path: '/nope/a.jpg',
          kind: MediaKind.image,
          seconds: 1,
        ),
      ],
    );
    final List<String> lines = bad.problems;
    expect(lines.any((String l) => l.contains('مدة')), isTrue);
    expect(lines.any((String l) => l.contains('مش موجود')), isTrue);
  });

  test('the show survives being written and read again', () {
    final Presentation p = Presentation(
      playlist: Playlist(
        items: <MediaItem>[
          MediaItem(
            name: 'a.jpg',
            path: '/x/a.jpg',
            kind: MediaKind.image,
            seconds: 12,
          ),
          MediaItem(name: 'v.mp4', path: '/x/v.mp4', kind: MediaKind.video),
        ],
        layout: PlaylistLayout.grid,
      ),
      windows: <ShowWindow>[ShowWindow(start: '09:00', end: '17:30')],
    );
    p.record(
      SendEntry(
        at: '2026-12-06T06:00:00',
        screen: 'شاشة',
        count: 2,
        layout: 'grid',
      ),
    );

    final Presentation back = Presentation.fromJson(p.toJson());
    expect(back.playlist.items.length, 2);
    expect(back.playlist.items.first.seconds, 12);
    expect(back.playlist.items.last.kind, MediaKind.video);
    expect(back.playlist.layout, PlaylistLayout.grid);
    expect(back.windows.single.end, '17:30');
    expect(back.log.single.count, 2);
  });

  test('the log keeps the newest lines and stops at its limit', () {
    final Presentation p = Presentation();
    for (int i = 0; i < Presentation.logLimit + 5; i++) {
      p.record(
        SendEntry(
          at: '2026-12-06T06:00:0$i',
          screen: 'شاشة',
          count: i,
          layout: 'grid',
        ),
      );
    }
    expect(p.log.length, Presentation.logLimit);
    expect(p.log.first.count, Presentation.logLimit + 4);
  });

  test('a window with the end before the start is refused', () {
    expect(ShowWindow(start: '09:00', end: '17:00').valid, isTrue);
    expect(ShowWindow(start: '17:00', end: '09:00').valid, isFalse);
    expect(ShowWindow(start: 'xx', end: '09:00').valid, isFalse);
  });

  test('the files and the list reach the screen over the network', () async {
    final FakeScreen screen = FakeScreen();
    await screen.start();
    final TvClient client = TvClient(
      screen: TvScreen(
        id: 'screen-1',
        name: 'شاشة',
        ip: '127.0.0.1',
        port: screen.port,
      ),
    );
    await client.pair(pin: FakeScreen.pin, client: 'manager', name: 'أحمد');

    await client.uploadMedia('a.jpg', <int>[1, 2, 3, 4]);
    await client.uploadMedia('v.mp4', <int>[9, 9]);
    expect(screen.uploaded, <String>['a.jpg', 'v.mp4']);

    expect(screen.uploadedBytes, 6);

    final Playlist show = Playlist(
      items: <MediaItem>[
        MediaItem(
          name: 'a.jpg',
          path: '/x/a.jpg',
          kind: MediaKind.image,
          seconds: 8,
        ),
        MediaItem(name: 'v.mp4', path: '/x/v.mp4', kind: MediaKind.video),
      ],
    );
    await client.applyManifest(
      show.toManifest(
        playlistId: 'show-1',
        sentBy: 'أحمد',
        windows: <ShowWindow>[ShowWindow(start: '09:00', end: '17:00')],
      ),
    );
    expect(screen.playlist?['playlistId'], 'show-1');
    expect(screen.playlist?['mode'], 'both');
    expect((screen.playlist?['images'] as List).length, 1);
    expect((screen.playlist?['videos'] as List).length, 1);
    expect((screen.playlist?['schedule'] as List).length, 1);

    final Map<String, dynamic>? saved = await client.savedPlaylist();
    expect(saved?['playlistId'], 'show-1');
    final TvMediaList media = await client.mediaList();
    expect(media.files, <String>['a.jpg', 'v.mp4']);
    expect(media.usbPresent, isTrue);
    final TvSpace room = await client.checkSpace(1000);
    expect(room.ok, isTrue);
    final TvSpace tight = await client.checkSpace(9999999999);
    expect(tight.ok, isFalse);
    expect(tight.error, contains('مش كافية'));

    await client.setTicker(enabled: true, text: 'عروض الأسبوع', speed: 80);
    expect(screen.ticker?['text'], 'عروض الأسبوع');
    expect(screen.ticker?['speed'], 80);

    expect(await client.setBrightness(150), 100);
    expect(await client.setBrightness(5), 10);

    final TvScreenStatus status = await client.screenStatus();
    expect(status.brightness, 10);
    expect(status.usbMounted, isTrue);
    expect(status.freeBytes, greaterThan(0));
    expect(status.line, contains('الفلاشة راكبة'));
    await screen.stop();
  });

  test(
    'the live stream goes out with an offer and comes back with an answer',
    () async {
      final FakeScreen screen = FakeScreen();
      await screen.start();
      final TvClient client = TvClient(
        screen: TvScreen(
          id: 'screen-1',
          name: 'شاشة',
          ip: '127.0.0.1',
          port: screen.port,
        ),
      );
      await client.pair(pin: FakeScreen.pin, client: 'manager', name: 'أحمد');

      final Map<String, dynamic> answer = await client.liveStart(
        sessionId: 'live-1',
        title: 'شاشة أحمد',
        from: 'أحمد',
        offer: <String, dynamic>{
          'type': 'offer',
          'sdp': 'v=0\r\no=- 1 1 IN IP4 0.0.0.0\r\ns=-\r\n',
        },
      );
      expect(answer['sdp'], contains('v=0'));
      expect(screen.liveSession, 'live-1');
      expect(screen.liveKind, 'webrtc');

      await client.liveStop();
      expect(screen.liveSession, isNull);
      await screen.stop();
    },
  );

  test('the storage line follows what the screen says, not the stick', () {
    // A screen that plays from its own memory answers usbPresent false and
    // still has room: that is storage, not a missing stick.
    final TvScreenStatus inside = TvScreenStatus.fromJson(<String, dynamic>{
      'usbPresent': false,
      'freeBytes': 5368709120,
    });
    expect(inside.storageMode, 'internal');
    expect(inside.hasStorage, isTrue);
    expect(inside.line, contains('الذاكرة الداخلية'));

    // The same screen on a stick.
    final TvScreenStatus stick = TvScreenStatus.fromJson(<String, dynamic>{
      'usbPresent': true,
      'usbFreeBytes': 3435973836,
      'usbTotalBytes': 8589934592,
    });
    expect(stick.storageMode, 'flash');
    expect(stick.line, contains('الفلاشة راكبة'));

    // A screen that names its mode is believed over the flag.
    final TvScreenStatus named = TvScreenStatus.fromJson(<String, dynamic>{
      'usbPresent': false,
      'storageMode': 'flash',
      'freeBytes': 1000,
    });
    expect(named.storageMode, 'flash');

    // Only a screen that says there is nowhere to write stops the send.
    final TvScreenStatus none = TvScreenStatus.fromJson(<String, dynamic>{
      'usbPresent': false,
      'storageMode': 'none',
    });
    expect(none.hasStorage, isFalse);
    expect(none.line, contains('مش لاقية مكان'));

    // A screen that says nothing about storage is not called empty.
    final TvScreenStatus quiet = TvScreenStatus(usbMounted: false);
    expect(quiet.storageMode, '');
    expect(quiet.hasStorage, isTrue);
    expect(quiet.line, isNot(contains('مش راكبة')));

    final TvScreenStatus low = TvScreenStatus(
      usbMounted: true,
      freeBytes: 10,
      totalBytes: 1000,
      storageMode: 'flash',
    );
    expect(low.lowSpace, isTrue);
  });
}
