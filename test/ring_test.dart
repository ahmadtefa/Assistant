import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/app/ring.dart';

/// The sound of a bell call is made in code, so it is worth checking that the
/// bytes really are a playable tone and not a silent file.
void main() {
  test('the ring is a valid mono 16-bit wav of the right length', () {
    final Uint8List bytes = RingTone.wavBytes();
    final ByteData view = ByteData.sublistView(bytes);

    String ascii(int at, int length) =>
        String.fromCharCodes(bytes.sublist(at, at + length));

    expect(ascii(0, 4), 'RIFF');
    expect(ascii(8, 4), 'WAVE');
    expect(ascii(12, 4), 'fmt ');
    expect(view.getUint16(20, Endian.little), 1); // PCM
    expect(view.getUint16(22, Endian.little), 1); // mono
    expect(view.getUint32(24, Endian.little), RingTone.sampleRate);
    expect(view.getUint16(34, Endian.little), 16);

    final int dataBytes = view.getUint32(40, Endian.little);
    final double seconds = dataBytes / 2 / RingTone.sampleRate;
    expect(seconds, closeTo(RingTone.lengthSeconds, 0.01));

    // The tone part must actually carry a loud signal.
    double peak = 0;
    for (int i = 44; i < 44 + dataBytes; i += 2) {
      final int sample = view.getInt16(i, Endian.little);
      final double value = sample.abs() / 32768;
      if (value > peak) peak = value;
    }
    expect(peak, greaterThan(0.6));

    // The last part is the silence between rings.
    final int gapStart =
        44 + ((RingTone.toneSeconds * RingTone.sampleRate).round() * 2);
    double gapPeak = 0;
    for (int i = gapStart + 2000; i < 44 + dataBytes; i += 2) {
      final double value = view.getInt16(i, Endian.little).abs() / 32768;
      if (value > gapPeak) gapPeak = value;
    }
    expect(gapPeak, lessThan(0.01));

    File('/tmp/kayan-ring-test.wav').writeAsBytesSync(bytes);
  });

  test('the message sound is a short blip, not a ring', () {
    final Uint8List bytes = RingTone.pingWavBytes();
    final ByteData view = ByteData.sublistView(bytes);
    expect(String.fromCharCodes(bytes.sublist(0, 4)), 'RIFF');
    final int dataBytes = view.getUint32(40, Endian.little);
    final double seconds = dataBytes / 2 / RingTone.sampleRate;
    expect(seconds, lessThan(0.4));
    expect(seconds, greaterThan(0.1));

    double peak = 0;
    for (int i = 44; i < 44 + dataBytes; i += 2) {
      final double value = view.getInt16(i, Endian.little).abs() / 32768;
      if (value > peak) peak = value;
    }
    expect(peak, greaterThan(0.3));
    File('/tmp/kayan-ping-test.wav').writeAsBytesSync(bytes);
  });
}
