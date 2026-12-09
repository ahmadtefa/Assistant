import 'dart:io';

import 'package:archive/archive_io.dart';

/// One zip file that holds everything the secretary knows: the state file and
/// the attachments next to it.
///
/// A backup is only worth anything if it can be put somewhere else, so the
/// file is a single zip that can go on a flash drive or a shared folder. The
/// office identity travels inside `state.json`, so a restore keeps the same
/// identity and the managers keep working.
class BackupService {
  /// How many daily copies stay on disk before the oldest goes.
  static const int keep = 7;

  static const String _prefix = 'kayan-backup-';

  /// The folder beside the data, unless the owner picked another one.
  static Directory defaultFolder(Directory dataDir) =>
      Directory('${dataDir.parent.path}${Platform.pathSeparator}نسخ احتياطية');

  static Future<Directory> folder(Directory dataDir, {String? chosen}) async {
    final String picked = (chosen ?? '').trim();
    final Directory dir = picked.isEmpty
        ? defaultFolder(dataDir)
        : Directory(picked);
    try {
      await dir.create(recursive: true);
    } catch (_) {}
    return dir;
  }

  static String _name(File f) => f.uri.pathSegments.last;

  static Future<List<File>> list(Directory folder) async {
    if (!await folder.exists()) return <File>[];
    final List<File> out = <File>[];
    await for (final FileSystemEntity e in folder.list()) {
      if (e is! File) continue;
      final String name = _name(e);
      if (name.startsWith(_prefix) && name.toLowerCase().endsWith('.zip')) {
        out.add(e);
      }
    }
    out.sort((File a, File b) => _name(b).compareTo(_name(a)));
    return out;
  }

  static Future<File?> newest(Directory folder) async {
    final List<File> all = await list(folder);
    return all.isEmpty ? null : all.first;
  }

  /// Writes one zip and keeps only the newest [keep] copies.
  static Future<File> make(Directory dataDir, Directory folder) async {
    await folder.create(recursive: true);
    final DateTime now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final String stamp =
        '${now.year}-${two(now.month)}-${two(now.day)}'
        '-${two(now.hour)}${two(now.minute)}${two(now.second)}';
    final File out = File(
      '${folder.path}${Platform.pathSeparator}$_prefix$stamp.zip',
    );
    final ZipFileEncoder encoder = ZipFileEncoder();
    encoder.create(out.path);
    try {
      final File state = File(
        '${dataDir.path}${Platform.pathSeparator}state.json',
      );
      if (await state.exists()) encoder.addFile(state, 'state.json');
      final Directory files = Directory(
        '${dataDir.path}${Platform.pathSeparator}files',
      );
      if (await files.exists()) {
        await for (final FileSystemEntity e in files.list()) {
          if (e is File) {
            encoder.addFile(e, 'files/${e.uri.pathSegments.last}');
          }
        }
      }
    } finally {
      await encoder.close();
    }
    final List<File> all = await list(folder);
    for (int i = keep; i < all.length; i++) {
      try {
        await all[i].delete();
      } catch (_) {}
    }
    return out;
  }

  /// Puts one backup back in place of the current data.
  ///
  /// Everything is unpacked beside the data folder first, and only when the
  /// whole backup is on disk does it replace the old data, so a half-read
  /// backup never leaves a half office.
  static Future<void> restore(File zip, Directory dataDir) async {
    final Directory staged = Directory(
      '${dataDir.path}.restore-${DateTime.now().millisecondsSinceEpoch}',
    );
    await staged.create(recursive: true);
    final InputFileStream input = InputFileStream(zip.path);
    try {
      final Archive archive = ZipDecoder().decodeBuffer(input);
      for (final ArchiveFile f in archive) {
        if (!f.isFile) continue;
        final String name = f.name.replaceAll('\\', '/');
        if (name.startsWith('/') || name.contains('..')) continue;
        final File out = File(
          '${staged.path}${Platform.pathSeparator}'
          '${name.replaceAll('/', Platform.pathSeparator)}',
        );
        await out.parent.create(recursive: true);
        await out.writeAsBytes(f.content as List<int>, flush: true);
      }
    } finally {
      await input.close();
    }
    final File state = File(
      '${dataDir.path}${Platform.pathSeparator}state.json',
    );
    final Directory files = Directory(
      '${dataDir.path}${Platform.pathSeparator}files',
    );
    try {
      if (await state.exists()) await state.delete();
    } catch (_) {}
    try {
      if (await files.exists()) await files.delete(recursive: true);
    } catch (_) {}
    final File stagedState = File(
      '${staged.path}${Platform.pathSeparator}state.json',
    );
    if (await stagedState.exists()) await stagedState.copy(state.path);
    final Directory stagedFiles = Directory(
      '${staged.path}${Platform.pathSeparator}files',
    );
    if (await stagedFiles.exists()) {
      await files.create(recursive: true);
      await for (final FileSystemEntity e in stagedFiles.list()) {
        if (e is File) {
          await e.copy(
            '${files.path}${Platform.pathSeparator}${e.uri.pathSegments.last}',
          );
        }
      }
    }
    try {
      await staged.delete(recursive: true);
    } catch (_) {}
  }
}
