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

  /// The picture formats every screen draws as they are.
  static const List<String> plain = <String>['jpg', 'jpeg', 'png'];

  /// Whether this picture has to be turned into a JPEG copy before it goes to
  /// the screen.
  ///
  /// The office takes every picture a person has: an iPhone's HEIC, a shop's
  /// WebP, a scan as TIFF or BMP, a GIF. The ones the screen draws as they are
  /// go as they are; everything else becomes one JPEG copy beside it, so
  /// nobody is asked to convert anything by hand.
  static bool needsCopy(String path) {
    final int dot = path.lastIndexOf('.');
    if (dot < 0) return false;
    final String ext = path.substring(dot + 1).toLowerCase();
    return !plain.contains(ext);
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
