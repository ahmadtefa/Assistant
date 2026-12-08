import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import 'ring.dart';

/// Makes a bell call impossible to miss.
///
/// Android: a high-importance notification with a full-screen intent, so the
/// alert lands over whatever the secretary is doing.
/// Windows: the program window comes to the front, stays on top, and a ring
/// plays through a separate process until the call is answered, so a
/// minimised window or another program in front does not silence it.
class AlertService {
  static const MethodChannel _channel =
      MethodChannel('kayan.assistant/alerts');
  static Timer? _beep;
  static Process? _ringProcess;

  static Future<void> init() async {
    if (Platform.isAndroid) {
      await startKeepAlive();
      return;
    }
    if (!Platform.isWindows) return;
    try {
      await windowManager.ensureInitialized();
    } catch (_) {}
  }

  /// Gets the ring ready before the first call arrives.
  ///
  /// The ring file is written the first time it is needed and the player is a
  /// cold PowerShell process, so a call in the first seconds after the program
  /// opens used to land late or in silence. Writing both files and starting one
  /// throwaway player at start-up makes the first ring immediate.
  static Future<void> warmUp() async {
    if (!Platform.isWindows) return;
    try {
      final File ring = await RingTone.file();
      await RingTone.pingFile();
      await Process.run(
        'powershell',
        <String>[
          '-NoProfile',
          '-NonInteractive',
          '-WindowStyle',
          'Hidden',
          '-Command',
          r"$p = New-Object System.Media.SoundPlayer '" + ring.path + r"'; $p.Load()",
        ],
      );
    } catch (_) {}
  }

  /// Keeps the program alive on the phone after the screen is locked, so a
  /// message arrives and rings instead of waiting for the program to be opened.
  ///
  /// The connection itself lives in the program, so what this asks the phone
  /// for is one quiet line in the notifications that holds the program up.
  static Future<void> startKeepAlive() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('keepAlive');
    } catch (_) {}
  }

  /// A notice about a screen, in the phone's notification list. It does not
  /// ring on its own: the caller decides whether the moment deserves a ring.
  static Future<void> notify({
    required int id,
    required String title,
    required String body,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('notify', <String, dynamic>{
        'id': id,
        'title': title,
        'body': body,
      });
    } catch (_) {}
  }

  /// Takes a notice back, for the moment the screen comes back.
  static Future<void> clearNotice(int id) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('clear', <String, dynamic>{'id': id});
    } catch (_) {}
  }

  static Future<void> setWindowTitle(String title) async {
    if (!Platform.isWindows) return;
    try {
      await windowManager.setTitle(title);
    } catch (_) {}
  }

  static int _notificationId(String callId) =>
      (callId.hashCode.abs() % 100000) + 1;

  static Future<void> callAlert({
    required String managerName,
    required String callId,
  }) async {
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod<void>('callAlert', <String, dynamic>{
          'id': _notificationId(callId),
          'title': 'استدعاء من $managerName',
          'body': 'المدير في انتظار الرد. الرد من جوه البرنامج.',
        });
      } catch (_) {}
    }
    if (Platform.isWindows) {
      await _raiseWindow('استدعاء من $managerName');
      await _startRinging();
    }
  }

  static Future<void> cancelAlert(String callId) async {
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod<void>('cancel', <String, dynamic>{
          'id': _notificationId(callId),
        });
      } catch (_) {}
    }
    if (Platform.isWindows) {
      await _stopRinging();
      await _releaseWindow();
    }
  }

  static Future<void> _raiseWindow(String title) async {
    try {
      await windowManager.setTitle(title);
      await windowManager.show();
      await windowManager.setAlwaysOnTop(true);
      await windowManager.focus();
    } catch (_) {}
  }

  static Future<void> _releaseWindow() async {
    try {
      await windowManager.setAlwaysOnTop(false);
      await windowManager.setTitle('سكرتاريا كيان');
    } catch (_) {}
  }

  /// Plays the ring on a loop until the call is answered.
  ///
  /// The sound runs in its own PowerShell process: the player loops the file
  /// and the process sleeps beside it, so the ring keeps going while the
  /// window is minimised or another program is in front. Answering kills the
  /// process and the sound stops with it.
  static Future<void> _startRinging() async {
    await _stopRinging();
    if (!Platform.isWindows) return;
    try {
      final File ring = await RingTone.file();
      // If the player starts but the file will not play, the beeps keep the
      // call audible instead of leaving it silent.
      final String script =
          r"try { $p = New-Object System.Media.SoundPlayer '" +
              ring.path +
              r"'; $p.PlayLooping(); Start-Sleep -Seconds 1800 } "
              r"catch { 1..600 | ForEach-Object { [console]::beep(880,220); "
              r"Start-Sleep -Milliseconds 140 } }";
      _ringProcess = await Process.start(
        'powershell',
        <String>[
          '-NoProfile',
          '-NonInteractive',
          '-WindowStyle',
          'Hidden',
          '-Command',
          script,
        ],
      );
    } catch (_) {
      // If the player will not start, the old beep is better than silence.
      _startBeep();
    }
  }

  static Future<void> _stopRinging() async {
    final Process? player = _ringProcess;
    _ringProcess = null;
    if (player != null) {
      try {
        player.kill();
      } catch (_) {}
    }
    _stopBeep();
  }

  static void _startBeep() {
    _stopBeep();
    _beepOnce();
    _beep = Timer.periodic(const Duration(seconds: 3), (_) => _beepOnce());
  }

  static void _stopBeep() {
    _beep?.cancel();
    _beep = null;
  }

  static void _beepOnce() {
    if (!Platform.isWindows) return;
    unawaited(Process.run(
      'powershell',
      <String>[
        '-NoProfile',
        '-Command',
        '1..3 | ForEach-Object { [console]::beep(880,220); Start-Sleep -Milliseconds 140 }',
      ],
    ).then((ProcessResult _) {}).catchError((Object _) {}));
  }
}
