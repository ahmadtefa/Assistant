import 'dart:io';

import 'package:flutter/services.dart';

/// A picture the program can draw, made from one it cannot.
///
/// An iPhone saves a photo as HEIC. Windows has no HEIC decoder that Flutter
/// can use, and an older Android phone has none either, so the picture would
/// arrive on the screen as an empty box. The original file is never changed:
/// a JPEG copy is written beside it and that copy is what the show keeps.
class PictureConvert {
  static const MethodChannel _channel = MethodChannel(
    'kayan.assistant/alerts',
  );

  /// True for the iPhone's own picture format.
  static bool isHeic(String path) {
    final String lower = path.toLowerCase();
    return lower.endsWith('.heic') || lower.endsWith('.heif');
  }

  /// Asks the phone for a JPEG copy of [path] at [out].
  ///
  /// Android 9 and later can do it; older phones answer false, and then the
  /// caller sends the original and says why.
  static Future<bool> phoneToJpeg(String path, String out) async {
    if (!Platform.isAndroid) return false;
    try {
      final bool? done = await _channel.invokeMethod<bool>(
        'heicToJpeg',
        <String, String>{'in': path, 'out': out},
      );
      return done ?? false;
    } catch (_) {
      return false;
    }
  }
}
