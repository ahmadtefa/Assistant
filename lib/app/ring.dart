import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// The sound a bell call makes, made here so the program carries no extra
/// file and the same ring is used on every Windows machine.
///
/// The shape is a telephone ring: a warble between two tones, then a short
/// silence, about three seconds, and it repeats until the call is answered.
class RingTone {
  static const int sampleRate = 44100;

  /// Two tones that alternate, the way an office phone rings.
  static const double lowTone = 660;
  static const double highTone = 990;

  static const double toneSeconds = 0.9;
  static const double gapSeconds = 0.6;
  static const double warbleSeconds = 0.15;
  static const double amplitude = 0.85;

  static double get lengthSeconds => toneSeconds + gapSeconds;

  /// 16-bit mono PCM, wrapped in a WAV header.
  static Uint8List wavBytes() {
    final List<double> samples = samplesOf();
    final int dataBytes = samples.length * 2;
    final ByteData out = ByteData(44 + dataBytes);

    void ascii(int at, String text) {
      for (int i = 0; i < text.length; i++) {
        out.setUint8(at + i, text.codeUnitAt(i));
      }
    }

    ascii(0, 'RIFF');
    out.setUint32(4, 36 + dataBytes, Endian.little);
    ascii(8, 'WAVE');
    ascii(12, 'fmt ');
    out.setUint32(16, 16, Endian.little); // size of this block
    out.setUint16(20, 1, Endian.little); // PCM
    out.setUint16(22, 1, Endian.little); // mono
    out.setUint32(24, sampleRate, Endian.little);
    out.setUint32(28, sampleRate * 2, Endian.little); // bytes per second
    out.setUint16(32, 2, Endian.little); // bytes per sample frame
    out.setUint16(34, 16, Endian.little); // bits per sample
    ascii(36, 'data');
    out.setUint32(40, dataBytes, Endian.little);

    for (int i = 0; i < samples.length; i++) {
      final int value = (samples[i] * 32767).round().clamp(-32768, 32767);
      out.setInt16(44 + i * 2, value, Endian.little);
    }
    return out.buffer.asUint8List();
  }

  /// The ring as numbers from -1 to 1, one per sample.
  static List<double> samplesOf() {
    final int total = (lengthSeconds * sampleRate).round();
    final int toneSamples = (toneSeconds * sampleRate).round();
    final List<double> samples = List<double>.filled(total, 0);

    for (int i = 0; i < toneSamples; i++) {
      final double t = i / sampleRate;
      final int step = (t / warbleSeconds).floor();
      final double frequency = step.isEven ? highTone : lowTone;
      // Fade the first and last few milliseconds so the tone does not click.
      double envelope = 1;
      final int fade = (0.01 * sampleRate).round();
      if (i < fade) envelope = i / fade;
      if (i > toneSamples - fade) envelope = (toneSamples - i) / fade;
      samples[i] =
          amplitude * envelope * math.sin(2 * math.pi * frequency * t);
    }
    return samples;
  }

  /// The short sound a message makes: two quick blips, quieter than the ring.
  static Uint8List pingWavBytes() {
    const double blip = 0.07;
    const double pause = 0.05;
    const double level = 0.55;
    final int one = (blip * sampleRate).round();
    final int gap = (pause * sampleRate).round();
    final int total = one * 2 + gap;
    final ByteData out = ByteData(44 + total * 2);

    void ascii(int at, String text) {
      for (int i = 0; i < text.length; i++) {
        out.setUint8(at + i, text.codeUnitAt(i));
      }
    }

    ascii(0, 'RIFF');
    out.setUint32(4, 36 + total * 2, Endian.little);
    ascii(8, 'WAVE');
    ascii(12, 'fmt ');
    out.setUint32(16, 16, Endian.little);
    out.setUint16(20, 1, Endian.little);
    out.setUint16(22, 1, Endian.little);
    out.setUint32(24, sampleRate, Endian.little);
    out.setUint32(28, sampleRate * 2, Endian.little);
    out.setUint16(32, 2, Endian.little);
    out.setUint16(34, 16, Endian.little);
    ascii(36, 'data');
    out.setUint32(40, total * 2, Endian.little);

    for (int i = 0; i < total; i++) {
      double value = 0;
      final bool inFirst = i < one;
      final bool inSecond = i >= one + gap;
      if (inFirst || inSecond) {
        final int local = inFirst ? i : i - one - gap;
        final double t = local / sampleRate;
        final int fade = (0.005 * sampleRate).round();
        double envelope = 1;
        if (local < fade) envelope = local / fade;
        if (local > one - fade) envelope = (one - local) / fade;
        value = level * envelope * math.sin(2 * math.pi * 1180 * t);
      }
      final int sample = (value * 32767).round().clamp(-32768, 32767);
      out.setInt16(44 + i * 2, sample, Endian.little);
    }
    return out.buffer.asUint8List();
  }

  /// Where the message sound lives on this machine, written once.
  static Future<File> pingFile() async {
    final Directory dir = Directory(
      '${Directory.systemTemp.path}${Platform.pathSeparator}KayanAssistant',
    );
    await dir.create(recursive: true);
    final File f =
        File('${dir.path}${Platform.pathSeparator}message-ping.wav');
    if (!await f.exists() || await f.length() < 500) {
      await f.writeAsBytes(pingWavBytes(), flush: true);
    }
    return f;
  }

  /// Where the ring file lives on this machine, written once.
  static Future<File> file() async {
    final Directory dir = Directory(
      '${Directory.systemTemp.path}${Platform.pathSeparator}KayanAssistant',
    );
    await dir.create(recursive: true);
    final File f =
        File('${dir.path}${Platform.pathSeparator}call-ring.wav');
    if (!await f.exists() || await f.length() < 1000) {
      await f.writeAsBytes(wavBytes(), flush: true);
    }
    return f;
  }
}
