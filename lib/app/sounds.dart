import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'ring.dart';

/// The small sound a message makes when it lands on this device.
///
/// It only plays on the device that receives the message, and the caller only
/// asks for it when that message is not already in front of the person.
class MessageSound {
  static const MethodChannel _channel =
      MethodChannel('kayan.assistant/alerts');

  static Future<void> play() async {
    if (Platform.isWindows) {
      try {
        final File ping = await RingTone.pingFile();
        unawaited(Process.run(
          'powershell',
          <String>[
            '-NoProfile',
            '-NonInteractive',
            '-WindowStyle',
            'Hidden',
            '-Command',
            r"$p = New-Object System.Media.SoundPlayer '" +
                ping.path +
                r"'; $p.PlaySync()",
          ],
        ));
      } catch (_) {}
      return;
    }
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod<void>('messagePing');
      } catch (_) {}
    }
  }
}
