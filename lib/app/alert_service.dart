import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

/// Makes a bell call impossible to miss.
///
/// Android: a high-importance notification with a full-screen intent, so the
/// alert lands over whatever the secretary is doing.
/// Windows: the program window comes to the front, stays on top, and beeps
/// until the call is answered.
class AlertService {
  static const MethodChannel _channel =
      MethodChannel('kayan.assistant/alerts');
  static Timer? _beep;

  static Future<void> init() async {
    if (!Platform.isWindows) return;
    try {
      await windowManager.ensureInitialized();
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
          'body': 'المدير مستنيكي دلوقتي - اضغطي على التنبيه',
        });
      } catch (_) {}
    }
    if (Platform.isWindows) {
      await _raiseWindow('استدعاء من $managerName');
      _startBeep();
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
      _stopBeep();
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

  static void _startBeep() {
    _stopBeep();
    _beepOnce();
    _beep = Timer.periodic(const Duration(seconds: 4), (_) => _beepOnce());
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
