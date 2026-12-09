import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/core/backup.dart';
import 'package:kayan_assistant/core/store.dart';

void main() {
  late Directory root;
  late Directory data;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('kayan_backup_test');
    data = Directory('${root.path}${Platform.pathSeparator}secretary');
    await data.create(recursive: true);
    await File('${data.path}${Platform.pathSeparator}state.json')
        .writeAsString('{"serverId":"srv-1","secretaryName":"منى"}');
    final Directory files = Directory(
      '${data.path}${Platform.pathSeparator}files',
    );
    await files.create(recursive: true);
    await File('${files.path}${Platform.pathSeparator}att-1')
        .writeAsBytes(<int>[1, 2, 3, 4]);
  });

  tearDown(() async {
    try {
      await root.delete(recursive: true);
    } catch (_) {}
  });

  test('a backup holds the state file and the attachments', () async {
    final Directory folder = await BackupService.folder(data);
    final File zip = await BackupService.make(data, folder);
    expect(await zip.exists(), isTrue);
    expect(await zip.length(), greaterThan(0));
    expect(folder.path.endsWith('نسخ احتياطية'), isTrue);
    final List<File> all = await BackupService.list(folder);
    expect(all.length, 1);
  });

  test(
    'a restore puts everything back, including the office identity',
    () async {
      final Directory folder = await BackupService.folder(data);
      final File zip = await BackupService.make(data, folder);

      // The machine loses its data, then gets it back from the backup.
      await File('${data.path}${Platform.pathSeparator}state.json').delete();
      await Directory('${data.path}${Platform.pathSeparator}files')
          .delete(recursive: true);
      await BackupService.restore(zip, data);

      final File state = File(
        '${data.path}${Platform.pathSeparator}state.json',
      );
      expect(await state.exists(), isTrue);
      expect(await state.readAsString(), contains('srv-1'));
      final File att = File(
        '${data.path}${Platform.pathSeparator}files'
        '${Platform.pathSeparator}att-1',
      );
      expect(await att.exists(), isTrue);
      expect(await att.readAsBytes(), <int>[1, 2, 3, 4]);
    },
  );

  test('only the newest seven copies stay', () async {
    final Directory folder = await BackupService.folder(data);
    for (int i = 0; i < 9; i++) {
      await File(
        '${folder.path}${Platform.pathSeparator}'
        'kayan-backup-2026-11-0${i + 1}-030000.zip',
      ).writeAsBytes(<int>[0]);
    }
    await BackupService.make(data, folder);
    final List<File> all = await BackupService.list(folder);
    expect(all.length, BackupService.keep);
    // The newest is the one just written, and the oldest days are gone. The
    // date is read from the clock, because CI runs in another timezone.
    final DateTime now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final String today = '${now.year}-${two(now.month)}-${two(now.day)}';
    expect(all.any((File f) => f.path.contains(today)), isTrue);
    expect(all.any((File f) => f.path.contains('2026-11-01')), isFalse);
  });

  test(
    'a damaged state file stops the program instead of opening empty',
    () async {
      await File('${data.path}${Platform.pathSeparator}state.json')
          .writeAsString('{ this is not json');
      final Store store = await Store.open(data);
      expect(store.corruptCopy, isNotNull);
      expect(await File(store.corruptCopy!).exists(), isTrue);
    },
  );
}
