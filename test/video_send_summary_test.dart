import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/presentation/playlist.dart';
import 'package:kayan_assistant/tv/tv_controller.dart';
import 'package:kayan_assistant/tv/tv_discovery.dart';
import 'package:kayan_assistant/tv/video_prep.dart';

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

Playlist _show(String path) => Playlist(
  items: <MediaItem>[
    MediaItem(name: 'BB.mp4', path: path, kind: MediaKind.video),
  ],
);

void main() {
  test('no converter on Windows: nothing is sent and the line says where it looked', () async {
    final FakeScreen screen = FakeScreen();
    await screen.start();
    final TvController tv = await _paired(screen);
    final Directory dir = await Directory.systemTemp.createTemp('vs');
    final File v = File('${dir.path}/BB.mp4')..writeAsBytesSync(<int>[1, 2, 3]);
    final bool done = await tv.sendShow(
      _show(v.path),
      (MediaItem _) async => <int>[1, 2, 3],
      converterMissingIn: r'C:\Kayan Manager\tools',
    );
    expect(done, isFalse);
    expect(tv.problem, contains(r'tools\ffmpeg.exe'));
    expect(tv.problem, contains(r'C:\Kayan Manager\tools'));
    expect(screen.uploaded, isEmpty);
    tv.dispose();
    await screen.stop();
    await dir.delete(recursive: true);
  });

  test('the send says how many videos were converted and how many went as they were', () async {
    final VideoPrep? prep = await VideoPrep.locate();
    if (prep == null) {
      markTestSkipped('no ffmpeg on this machine');
      return;
    }
    final Directory dir = await Directory.systemTemp.createTemp('vs');
    final String src = '${dir.path}/BB.mp4';
    final ProcessResult mk = await Process.run(prep.ffmpeg, <String>[
      '-y',
      '-f',
      'lavfi',
      '-i',
      'testsrc=size=720x1280:rate=24:duration=2',
      '-c:v',
      'libx264',
      '-pix_fmt',
      'yuv420p',
      src,
    ]);
    if (mk.exitCode != 0) {
      markTestSkipped('this ffmpeg has no libx264');
      return;
    }
    final FakeScreen screen = FakeScreen();
    await screen.start();
    final TvController tv = await _paired(screen);
    final VideoPrep p = VideoPrep(
      ffmpeg: prep.ffmpeg,
      cache: Directory('${dir.path}/c'),
    );
    final bool done = await tv.sendShow(
      _show(src),
      (MediaItem i) => File(i.path).readAsBytes(),
      videoPrep: p,
    );
    expect(done, isTrue, reason: tv.problem ?? '');
    expect(
      tv.sendSummary,
      'الفيديو: اتحوّل 1 (h264 Main 406x720)، واتبعت زي ما هو 0.',
    );
    tv.dispose();
    await screen.stop();
    await dir.delete(recursive: true);
  });

  test(
    'the screen gets the prepared file under the item name, not the source',
    () async {
      final Directory dir = await Directory.systemTemp.createTemp('vs');
      final File source = File('${dir.path}/BB.mp4')
        ..writeAsBytesSync(<int>[1, 1, 1, 1, 1]);
      final File prepared = File('${dir.path}/made.mp4')
        ..writeAsBytesSync(<int>[9, 9]);
      final FakeScreen screen = FakeScreen();
      await screen.start();
      final TvController tv = await _paired(screen);
      final Playlist show0 = _show(source.path);
      final bool done = await tv.sendShow(
        show0,
        // Reading the item gives the source bytes: if they reach the screen the
        // prepared file was ignored.
        (MediaItem i) => File(i.path).readAsBytes(),
        videoPrep: _Fixed(prepared.path),
      );
      expect(done, isTrue, reason: tv.problem ?? '');
      final String wire = wireNameFor(show0.items.first);
      expect(screen.files[wire], <int>[9, 9]);
      expect(screen.uploadedBytes, 2);
      tv.dispose();
      await screen.stop();
      await dir.delete(recursive: true);
    },
  );

  test('a video that cannot be made lighter goes as it is, with a line', () async {
    final Directory dir = await Directory.systemTemp.createTemp('vs');
    final File source = File('${dir.path}/heavy.mp4')
      ..writeAsBytesSync(<int>[1, 1, 1, 1, 1]);
    final FakeScreen screen = FakeScreen();
    await screen.start();
    final TvController tv = await _paired(screen);
    final Playlist show0 = _show(source.path);
    final bool done = await tv.sendShow(
      show0,
      (MediaItem i) => File(i.path).readAsBytes(),
      videoPrep: _Broken(),
    );
    expect(done, isTrue, reason: tv.problem ?? '');
    final String wire = wireNameFor(show0.items.first);
    // The person's own file, byte for byte.
    expect(screen.files[wire], <int>[1, 1, 1, 1, 1]);
    expect(tv.warnings, isNotEmpty);
    expect(tv.warnings.first, contains('1920×1080'));
    expect(tv.warnings.first, contains('ممكن يتقطع'));
    tv.dispose();
    await screen.stop();
    await dir.delete(recursive: true);
  });

  test('a cancelled conversion sends nothing', () async {
    final Directory dir = await Directory.systemTemp.createTemp('vs');
    final File source = File('${dir.path}/stop.mp4')
      ..writeAsBytesSync(<int>[1, 1, 1, 1, 1]);
    final FakeScreen screen = FakeScreen();
    await screen.start();
    final TvController tv = await _paired(screen);
    final bool done = await tv.sendShow(
      _show(source.path),
      (MediaItem i) => File(i.path).readAsBytes(),
      videoPrep: _Stops(tv.cancelPrep),
    );
    expect(done, isFalse);
    expect(tv.problem, contains('اتلغى'));
    expect(screen.uploaded, isEmpty, reason: 'nothing half-made is uploaded');
    tv.dispose();
    await screen.stop();
    await dir.delete(recursive: true);
  });
}

/// A converter that always answers with the same prepared file.
class _Fixed extends VideoPrep {
  _Fixed(this.path) : super(ffmpeg: 'none');
  final String path;

  @override
  Future<String> prepare(
    String input, {
    void Function(double fraction)? onProgress,
    bool Function()? cancelled,
  }) async => path;

  @override
  Future<String> infoOf(String path) async =>
      'Stream #0:0: Video: h264 (Main), yuv420p, 1280x720, 1900 kb/s, 25 fps';
}

/// A converter that cannot make the file lighter.
class _Broken extends VideoPrep {
  _Broken() : super(ffmpeg: 'none');

  @override
  Future<String> prepare(
    String input, {
    void Function(double fraction)? onProgress,
    bool Function()? cancelled,
  }) async => throw VideoPrepError('مش قادر أحوّل الفيديو');

  @override
  Future<String> infoOf(String path) async =>
      'Stream #0:0: Video: h264 (High), yuv420p, 1920x1080, 3200 kb/s, 30 fps';
}

/// A converter the person stops while it runs.
class _Stops extends VideoPrep {
  _Stops(this.stop) : super(ffmpeg: 'none');
  final void Function() stop;

  @override
  Future<String> prepare(
    String input, {
    void Function(double fraction)? onProgress,
    bool Function()? cancelled,
  }) async {
    stop();
    if (cancelled?.call() ?? false) throw const VideoPrepCancelled();
    return input;
  }

  @override
  Future<String> infoOf(String path) async => '';
}
