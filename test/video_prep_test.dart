import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/tv/video_prep.dart';

const String _fits = '''
Input #0, mov,mp4,m4a,3gp,3g2,mj2, from 'a.mp4':
  Duration: 00:00:10.04, start: 0.000000, bitrate: 2100 kb/s
  Stream #0:0[0x1](und): Video: h264 (Main) (avc1 / 0x31637661), yuv420p(progressive), 1280x720 [SAR 1:1 DAR 16:9], 1900 kb/s, 25 fps, 30 tbr, 15360 tbn (default)
  Stream #0:1[0x2](und): Audio: aac (LC) (mp4a / 0x6134706D), 48000 Hz, stereo, fltp, 128 kb/s (default)
''';

const String _phone = '''
Input #0, mov,mp4,m4a,3gp,3g2,mj2, from 'rec.mp4':
  Duration: 00:01:02.50, start: 0.000000, bitrate: 9000 kb/s
  Stream #0:0[0x1](und): Video: hevc (Main) (hvc1 / 0x31637668), yuv420p(tv, bt709), 1080x2400, 8800 kb/s, 60 fps, 60 tbr, 600 tbn (default)
  Stream #0:1[0x2](und): Audio: aac (LC) (mp4a / 0x6134706D), 44100 Hz, stereo, fltp, 128 kb/s (default)
''';

void main() {
  test('a file already in the screen shape is left alone', () {
    expect(VideoPrep.matchesInfo(_fits), isTrue);
  });

  test('a phone recording is converted', () {
    expect(VideoPrep.matchesInfo(_phone), isFalse);
    expect(
      VideoPrep.matchesInfo(_fits.replaceAll('(Main)', '(High)')),
      isFalse,
    );
    expect(
      VideoPrep.matchesInfo(_fits.replaceAll('25 fps', '30 fps')),
      isFalse,
    );
    expect(
      VideoPrep.matchesInfo(_fits.replaceAll('2100 kb/s', '9000 kb/s')),
      isFalse,
    );
    expect(
      VideoPrep.matchesInfo(_fits.replaceAll('1280x720', '1920x1080')),
      isFalse,
    );
  });

  test('an output that is not the screen shape is refused', () {
    expect(VideoPrep.outputOk(_fits), isTrue);
    expect(VideoPrep.outputOk(_phone), isFalse);
    expect(VideoPrep.outputOk(_fits.replaceAll('(Main)', '(High)')), isFalse);
    expect(
      VideoPrep.outputOk(_fits.replaceAll('1280x720', '1920x1080')),
      isFalse,
    );
    expect(
      VideoPrep.outputOk(_fits.replaceAll('25 fps', '30 fps')),
      isFalse,
    );
    expect(VideoPrep.describe(_fits), 'h264 Main 1280x720');
  });

  test('the length is read from the file text', () {
    expect(
      VideoPrep.durationOf(_phone),
      const Duration(minutes: 1, seconds: 2, milliseconds: 500),
    );
  });

  test('the command is the one the screen agent gave', () {
    final String a = VideoPrep.convertArgs('in.mp4', 'out.mp4').join(' ');
    for (final String part in <String>[
      'libx264',
      '-profile:v main',
      '-level 3.1',
      '-pix_fmt yuv420p',
      '-crf 23',
      '-maxrate 2000k',
      '-bufsize 4000k',
      '-preset veryfast',
      '-ac 2',
      '-b:a 96k',
      '+faststart',
      'scale=-2:720:flags=bilinear,fps=25',
      // A video with no sound must not stop the conversion.
      '-map 0:v:0',
      '-map 0:a:0?',
    ]) {
      expect(a, contains(part));
    }
  });

  test('a real clip is converted, with progress, then left alone', () async {
    final VideoPrep? prep = await VideoPrep.locate();
    if (prep == null) {
      markTestSkipped('no ffmpeg on this machine');
      return;
    }
    final Directory dir = await Directory.systemTemp.createTemp('vp');
    final String src = '${dir.path}/phone.mp4';
    final ProcessResult mk = await Process.run(prep.ffmpeg, <String>[
      '-y',
      '-f',
      'lavfi',
      '-i',
      'testsrc=size=720x1280:rate=24:duration=2',
      '-f',
      'lavfi',
      '-i',
      'sine=frequency=440:duration=2',
      '-c:v',
      'libx264',
      '-profile:v',
      'high',
      '-pix_fmt',
      'yuv420p',
      '-c:a',
      'aac',
      '-ar',
      '44100',
      src,
    ]);
    if (mk.exitCode != 0) {
      markTestSkipped('this ffmpeg has no libx264');
      return;
    }
    final VideoPrep p = VideoPrep(
      ffmpeg: prep.ffmpeg,
      cache: Directory('${dir.path}/c'),
    );
    final List<double> seen = <double>[];
    final String out = await p.prepare(src, onProgress: seen.add);
    expect(out, isNot(src));
    expect(seen, isNotEmpty);
    expect(seen.last, 1);
    final String info =
        (await Process.run(prep.ffmpeg, <String>[
              '-hide_banner',
              '-i',
              out,
            ])).stderr
            as String;
    expect(VideoPrep.matchesInfo(info), isTrue, reason: info);
    // The converted file is already the right shape, so nothing runs again.
    expect(await p.prepare(out), out);
    // The same source again comes from the kept copy.
    expect(await p.prepare(src), out);
    await dir.delete(recursive: true);
  });

  test('a missing file says what to do', () async {
    final VideoPrep p = VideoPrep(ffmpeg: 'ffmpeg');
    expect(p.prepare('/nope/none.mp4'), throwsA(isA<VideoPrepError>()));
  });
}
