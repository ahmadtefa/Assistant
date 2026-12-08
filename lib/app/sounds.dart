import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../core/models.dart';
import 'ring.dart';

/// The small sound a message makes when it lands on this device.
///
/// It only plays on the device that receives the message, and the caller only
/// asks for it when that message is not already in front of the person.
class MessageSound {
  static const MethodChannel _channel =
      MethodChannel('kayan.assistant/alerts');

  /// One sound per burst: a message that lands within this window of the last
  /// sound is part of the same burst and stays silent.
  static const Duration burstWindow = Duration(seconds: 3);

  static DateTime? _lastPlayed;

  /// Whether a message that just reached the secretary program is a message
  /// for this device at all.
  ///
  /// The secretary program relays every message between the managers, and the
  /// relay hands the event to its own screen too. A message between two other
  /// devices is not a message for the secretary: it must stay silent here.
  static bool shouldRingFor(
    ChatMessage message, {
    required String selfId,
    String? openConversationId,
  }) {
    // A device with no identity yet is not the addressee of anything.
    if (selfId.isEmpty) return false;
    if (message.fromId == selfId) return false;
    // The conversation has to be exactly this device's own conversation with
    // the sender, or the announcements everybody reads. Anything else, a
    // message between two other devices included, is not this device's
    // business and stays silent.
    final bool mine = message.isAnnouncement ||
        message.conversationId == conversationIdFor(selfId, message.fromId);
    if (!mine) return false;
    return message.conversationId != openConversationId;
  }

  /// Whether this message should make a sound, and remembers it when it does.
  static bool shouldPlay(DateTime now) {
    final DateTime? last = _lastPlayed;
    if (last != null && now.difference(last) < burstWindow) return false;
    _lastPlayed = now;
    return true;
  }

  /// Forgets the last sound, so a test starts from a quiet device.
  static void reset() => _lastPlayed = null;

  static Future<void> play() async {
    if (!shouldPlay(DateTime.now())) return;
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
            // Twice, quickly: one short note is lost in an office, two in a
            // row are heard.
            r"$p = New-Object System.Media.SoundPlayer '" +
                ping.path +
                r"'; $p.PlaySync(); Start-Sleep -Milliseconds 120; $p.PlaySync()",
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
