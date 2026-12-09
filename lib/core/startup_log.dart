import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';

/// A line in the startup log.
///
/// A Windows program that closes without a word leaves nothing behind to read.
/// This writes what the program was doing when it started, and any error that
/// killed it, so the reason can be read instead of guessed.
///
/// The log goes beside the program when that folder can be written to, and in
/// the user's own local app data otherwise, because a folder such as Program
/// Files is read only and that must not cost us the log.
class StartupLog {
  static File? _file;
  static bool _started = false;

  /// Where this program's log is, once [start] has run.
  static File? get file => _file;

  /// Starts the log for this program and catches what would otherwise kill it
  /// silently.
  static void start(String program) {
    if (_started) return;
    _started = true;
    _file = _open();
    write('$program $version started');
    FlutterError.onError = (FlutterErrorDetails details) {
      write('flutter error: ${details.exceptionAsString()}');
      FlutterError.presentError(details);
    };
    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      write('uncaught: $error\n$stack');
      return false;
    };
  }

  /// One line, with the time in front of it.
  static void write(String line) {
    final File? target = _file;
    if (target == null) return;
    final DateTime now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final String stamp =
        '${now.year}-${two(now.month)}-${two(now.day)} '
        '${two(now.hour)}:${two(now.minute)}:${two(now.second)}';
    try {
      target.writeAsStringSync(
        '$stamp  $line${Platform.lineTerminator}',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {}
  }

  /// The version this build carries, so a log from an old package is not read
  /// as a report about the new one.
  static String get version {
    try {
      return Platform.environment['KAYAN_VERSION'] ?? '';
    } catch (_) {
      return '';
    }
  }

  static File? _open() {
    for (final Directory dir in _candidates()) {
      try {
        if (!dir.existsSync()) dir.createSync(recursive: true);
        final File f = File(
          '${dir.path}${Platform.pathSeparator}kayan-startup.log',
        );
        if (!f.existsSync()) f.createSync(recursive: true);
        // Prove it is writable now rather than at the first error.
        f.writeAsStringSync('', mode: FileMode.append, flush: true);
        return f;
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  static List<Directory> _candidates() {
    final List<Directory> out = <Directory>[];
    if (Platform.isWindows) {
      try {
        final String exe = Platform.resolvedExecutable;
        final int cut = exe.lastIndexOf(Platform.pathSeparator);
        if (cut > 0) out.add(Directory(exe.substring(0, cut)));
      } catch (_) {}
      final String? local = Platform.environment['LOCALAPPDATA'];
      if (local != null && local.isNotEmpty) {
        out.add(Directory('$local${Platform.pathSeparator}KayanAssistant'));
      }
      final String? temp = Platform.environment['TEMP'];
      if (temp != null && temp.isNotEmpty) out.add(Directory(temp));
    }
    return out;
  }
}
