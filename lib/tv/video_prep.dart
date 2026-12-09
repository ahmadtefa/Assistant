import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Why a video could not be made ready for the screen.
class VideoPrepError implements Exception {
  VideoPrepError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Makes every video the same kind of file before it goes to the screen.
///
/// A phone records HEVC or a variable frame rate, and the screen's player
/// refuses it. The screen plays one shape only: MP4 with the index first,
/// H.264 Main level 4.0, 8 bit, no B-frames, a key frame every second, 30
/// frames, 1920x1080 with bars, 3 to 5 Mbps, AAC-LC 48 kHz stereo. Converting
/// here, once, is cheaper than a black screen in the reception.
class VideoPrep {
  VideoPrep({required this.ffmpeg, Directory? cache})
    : cache = cache ?? Directory('${Directory.systemTemp.path}/kayan-video');

  /// Path to ffmpeg, or the plain name when it is on the PATH.
  final String ffmpeg;
  final Directory cache;

  /// The place the converter is expected to be, for the line that says it is
  /// missing.
  static String expectedFolder() {
    if (Platform.isWindows) {
      return '${File(Platform.resolvedExecutable).parent.path}\\tools';
    }
    return '';
  }

  /// The converter that ships beside the program, or the one on the PATH.
  /// Null when this machine has neither, and the file is then sent as it is.
  static Future<VideoPrep?> locate() async {
    final List<String> tries = <String>[];
    if (Platform.isWindows) {
      final String dir = File(Platform.resolvedExecutable).parent.path;
      tries.add('$dir\\tools\\ffmpeg.exe');
      tries.add('$dir\\ffmpeg.exe');
    }
    tries.add('ffmpeg');
    for (final String t in tries) {
      try {
        final ProcessResult r = await Process.run(t, <String>['-version']);
        if (r.exitCode == 0) return VideoPrep(ffmpeg: t);
      } catch (_) {
        // Not there: try the next place.
      }
    }
    return null;
  }

  /// The arguments that make the file the screen plays.
  static List<String> convertArgs(String input, String output) => <String>[
    '-hide_banner',
    '-nostdin',
    '-y',
    '-i',
    input,
    '-map',
    '0:v:0',
    '-map',
    '0:a:0?',
    '-vf',
    'scale=1920:1080:force_original_aspect_ratio=decrease,'
        'pad=1920:1080:(ow-iw)/2:(oh-ih)/2,setsar=1,fps=30,format=yuv420p',
    '-c:v',
    'libx264',
    '-profile:v',
    'main',
    '-level',
    '4.0',
    '-preset',
    'veryfast',
    '-crf',
    '23',
    '-maxrate',
    '5M',
    '-bufsize',
    '10M',
    '-g',
    '30',
    '-keyint_min',
    '30',
    '-sc_threshold',
    '0',
    '-bf',
    '0',
    '-c:a',
    'aac',
    '-b:a',
    '128k',
    '-ar',
    '48000',
    '-ac',
    '2',
    '-movflags',
    '+faststart',
    '-progress',
    'pipe:1',
    '-nostats',
    output,
  ];

  /// Whether the text ffmpeg prints about a file says it already has the
  /// screen's shape. B-frames and key frame spacing are not in that text, so
  /// only a file in this exact profile, size and rate is left alone.
  static bool matchesInfo(String info) {
    final RegExpMatch? video = RegExp(r'Video: h264 \(Main\)[^\n]*')
        .firstMatch(info);
    if (video == null) return false;
    final String v = video.group(0)!;
    if (!v.contains('yuv420p')) return false;
    if (!RegExp(r'[ ,]1920x1080[ ,\[]').hasMatch(v)) return false;
    if (!RegExp(r'[ ,]30(\.0+)? fps').hasMatch(v)) return false;
    if (!info.contains('mp4')) return false;
    final RegExpMatch? audio = RegExp(r'Audio: ([^\n]*)').firstMatch(info);
    if (audio != null) {
      final String a = audio.group(1)!;
      if (!a.startsWith('aac (LC)') ||
          !a.contains('48000 Hz') ||
          !a.contains('stereo')) {
        return false;
      }
    }
    final RegExpMatch? rate = RegExp(r'bitrate: (\d+) kb/s').firstMatch(info);
    if (rate != null && int.parse(rate.group(1)!) > 5500) return false;
    return true;
  }

  /// Whether a file the converter just wrote has what the screen plays:
  /// H.264 Main, 8 bit, 1920x1080, 30 fps. Anything else is a conversion that
  /// did not do its job, and it is never uploaded.
  static bool outputOk(String info) {
    final RegExpMatch? video = RegExp(r'Video: h264 \(Main\)[^\n]*')
        .firstMatch(info);
    if (video == null) return false;
    final String v = video.group(0)!;
    return v.contains('yuv420p') &&
        RegExp(r'[ ,]1920x1080[ ,\[]').hasMatch(v) &&
        RegExp(r'[ ,]30(\.0+)? fps').hasMatch(v);
  }

  /// The codec, profile and size of a file, for the line after a send.
  static String describe(String info) {
    final RegExpMatch? m = RegExp(
      r'Video: (\w+)(?: \(([^)]*)\))?[^\n]*?[ ,](\d{2,5}x\d{2,5})',
    ).firstMatch(info);
    if (m == null) return 'مش معروف';
    final String profile = m.group(2) == null ? '' : ' ${m.group(2)}';
    return '${m.group(1)}$profile ${m.group(3)}';
  }

  /// What `ffmpeg -i` says about a file.
  Future<String> infoOf(String path) => _info(path);

  static Duration? durationOf(String info) {
    final RegExpMatch? m = RegExp(r'Duration: (\d+):(\d+):(\d+)\.(\d+)')
        .firstMatch(info);
    if (m == null) return null;
    return Duration(
      hours: int.parse(m.group(1)!),
      minutes: int.parse(m.group(2)!),
      seconds: int.parse(m.group(3)!),
      milliseconds: (int.parse(m.group(4)!.padRight(3, '0').substring(0, 3))),
    );
  }

  Future<String> _info(String path) async {
    final ProcessResult r = await Process.run(ffmpeg, <String>[
      '-hide_banner',
      '-i',
      path,
    ]);
    // ffmpeg exits with an error when only reading: the text is what matters.
    return '${r.stderr}';
  }

  /// The path to send: the file itself when it already fits, or the converted
  /// copy. [onProgress] gets 0..1 while the conversion runs.
  Future<String> prepare(
    String input, {
    void Function(double fraction)? onProgress,
  }) async {
    final File source = File(input);
    if (!await source.exists()) {
      throw VideoPrepError(
        'ملف الفيديو مش موجود: $input. اتأكد إنه لسه في مكانه وبعدها ابعت تاني.',
      );
    }
    final String info = await _info(input);
    if (matchesInfo(info)) return input;
    final FileStat stat = await source.stat();
    final String key =
        '${input.hashCode.toUnsigned(32).toRadixString(16)}-${stat.size}-'
        '${stat.modified.millisecondsSinceEpoch}';
    await cache.create(recursive: true);
    final File done = File('${cache.path}/$key.mp4');
    if (await done.exists() && await done.length() > 0) {
      if (outputOk(await _info(done.path))) {
        onProgress?.call(1);
        return done.path;
      }
      await done.delete();
    }
    final File part = File('${cache.path}/$key.part.mp4');
    if (await part.exists()) await part.delete();
    final Duration? total = durationOf(info);
    final Process p = await Process.start(
      ffmpeg,
      convertArgs(input, part.path),
    );
    final StringBuffer err = StringBuffer();
    p.stderr.transform(utf8.decoder).listen(err.write);
    p.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((
      String line,
    ) {
      final RegExpMatch? m = RegExp(r'^out_time_(?:us|ms)=(\d+)')
          .firstMatch(line);
      if (m == null || total == null || total.inMicroseconds == 0) return;
      final double f = int.parse(m.group(1)!) / total.inMicroseconds;
      onProgress?.call(f.clamp(0.0, 0.99));
    });
    final int code = await p.exitCode;
    if (code != 0 || !await part.exists() || await part.length() == 0) {
      if (await part.exists()) await part.delete();
      final String tail = '$err'.trim().split('\n').last;
      throw VideoPrepError(
        'مش قادر أحوّل الفيديو "${source.uri.pathSegments.last}" لشكل تقدر '
        'الشاشة تشغله. جرّب فيديو تاني أو صوّره بجودة أقل. ($tail)',
      );
    }
    // The result is read back before anything is uploaded: a file that is not
    // the shape the screen plays is a failed conversion, not a send.
    if (!outputOk(await _info(part.path))) {
      await part.delete();
      throw VideoPrepError(
        'مش قادر أحوّل الفيديو "${source.uri.pathSegments.last}" لشكل تقدر '
        'الشاشة تشغله. جرّب فيديو تاني أو صوّره بجودة أقل. (الملف الناتج '
        'مش H.264 Main بمقاس 1920x1080)',
      );
    }
    await part.rename(done.path);
    onProgress?.call(1);
    return done.path;
  }
}
