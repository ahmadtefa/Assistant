import 'dart:convert';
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

Future<List<int>> _read(MediaItem _) async => <int>[1, 2, 3, 4];

void main() {
  late Directory dir;
  late File picture;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('kayan-conflict');
    picture = File('${dir.path}${Platform.pathSeparator}a.png');
    await picture.writeAsBytes(<int>[1, 2, 3, 4]);
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  test('الرقم بيبدأ من اللي على الشاشة، مش من رقم البرنامج', () async {
    final FakeScreen screen = FakeScreen();
    await screen.start();
    screen.applied = 7;
    screen.playlist = <String, dynamic>{'revision': 7};
    final TvController tv = await _paired(screen);

    final bool ok = await tv.sendShow(_show(picture), _read, revision: 1);
    expect(ok, isTrue, reason: tv.problem ?? '');
    expect(screen.applied, 8, reason: 'the screen number plus one');
  });

  test('409 بيتعاد مرة واحدة بالرقم اللي الشاشة بعتته', () async {
    final FakeScreen screen = FakeScreen();
    await screen.start();
    screen.strictRevision = true;
    // The screen keeps a number the program cannot read before sending, so the
    // first try is refused and the answer carries the number.
    screen.applied = 9;
    screen.playlist = null;
    final TvController tv = await _paired(screen);

    final bool ok = await tv.sendShow(_show(picture), _read, revision: 1);
    expect(ok, isTrue, reason: tv.problem ?? '');
    expect(screen.applied, 10);
    expect(
      tv.problem,
      isNull,
      reason: 'a retry that worked says nothing about a problem',
    );
  });

  test('401 بيقول ربط، مش مشكلة شبكة', () async {
    final FakeScreen screen = FakeScreen();
    await screen.start();
    final TvController tv = await _paired(screen);
    // The screen forgets this device, the way a re-installed screen does.
    screen.forgetToken();

    final bool ok = await tv.sendShow(_show(picture), _read, revision: 1);
    expect(ok, isFalse);
    expect(tv.problem, contains('ربط'));
    expect(tv.problem, isNot(contains('الشبكة')));
  });

  test('400 بيوصل بنص الشاشة نفسه', () async {
    final FakeScreen screen = FakeScreen();
    await screen.start();
    screen.applyError = 'المانيفست فيه جزء مش معروف عند الشاشة';
    final TvController tv = await _paired(screen);

    final bool ok = await tv.sendShow(_show(picture), _read, revision: 1);
    expect(ok, isFalse);
    expect(tv.problem, contains('جزء مش معروف'));
  });

  test('رفض الرفع بيقول كود الشاشة ونصها، مش اسم الملف', () async {
    final FakeScreen screen = FakeScreen();
    await screen.start();
    screen.fileError = 'الفلاشة مليانة، مفيش مكان للملف';
    final TvController tv = await _paired(screen);

    final bool ok = await tv.sendShow(_show(picture), _read, revision: 1);
    expect(ok, isFalse);
    expect(tv.problem, contains('507'));
    expect(tv.problem, contains('الفلاشة مليانة'));
    expect(tv.problem, isNot(contains('غيّر اسم الملف')));
  });

  test('اسم فيه مسافة بيتبعت باسم نضيف والعرض يشاور عليه', () async {
    final FakeScreen screen = FakeScreen();
    await screen.start();
    // This screen keeps a name with a space under another name, so the file
    // it has is not the file the show names.
    screen.storeName = (String n) => n.replaceAll(' ', '_');
    final TvController tv = await _paired(screen);
    final Playlist show = Playlist(
      items: <MediaItem>[
        MediaItem(
          name: 'WhatsApp Image 2026-12-10 at 6.10.01 PM (3).jpeg',
          path: picture.path,
          kind: MediaKind.image,
          seconds: 8,
        ),
      ],
    );

    final bool ok = await tv.sendShow(show, _read, revision: 1);
    expect(ok, isTrue, reason: tv.problem ?? '');
    final String sent = wireNameFor(show.items.first);
    expect(
      screen.playlist?['images'] is List
          ? ((screen.playlist!['images'] as List).first as Map)['file']
          : null,
      sent,
      reason: 'the show points at the name the file went up under',
    );
    expect(screen.files.containsKey(sent), isTrue);
    expect(sent, isNot(contains(' ')));
  });

  test('ملف مش اترفع بيقول اسمه ومبيتبعتش العرض', () async {
    final FakeScreen screen = FakeScreen();
    await screen.start();
    // A screen that keeps every name differently: no name the program sends
    // will ever be on its list.
    screen.storeName = (String n) => 'x-$n';
    final TvController tv = await _paired(screen);

    final bool ok = await tv.sendShow(
      _show(picture),
      _read,
      revision: 1,
    );
    expect(ok, isFalse);
    expect(tv.problem, contains('مش شايفة الملف'));
    expect(tv.problem, contains('a.png'));
    expect(
      tv.problem,
      isNot(contains('غيّر اسم الملف')),
      reason: 'the name the office gave the file is never the reason',
    );
    expect(screen.applied, 0, reason: 'no manifest for a missing file');
  });

  test('الشريط لوحده بيروح على /api/v1/ticker', () async {
    final FakeScreen screen = FakeScreen();
    await screen.start();
    final TvController tv = await _paired(screen);

    final bool ok = await tv.setTicker(enabled: true, text: 'عرض جديد');
    expect(ok, isTrue, reason: tv.problem ?? '');
    expect(screen.ticker, isNotNull);
    expect(screen.ticker!['text'], 'عرض جديد');
    expect(
      screen.applied,
      0,
      reason: 'the strip alone never sends a manifest',
    );
    expect(jsonEncode(screen.ticker), isNot(contains('revision')));
  });
}
