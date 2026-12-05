import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/core/models.dart';
import 'package:kayan_assistant/core/store.dart';

void main() {
  test('what the secretary saved is still there after a restart', () async {
    final Directory dir =
        await Directory.systemTemp.createTemp('assistant_store_test');
    Store store = await Store.open(dir);
    store.state.secretaryName = 'منى';
    store.state.messages.add(ChatMessage(
      id: 'm1',
      managerId: 'dev-1',
      fromManager: true,
      text: 'سلام',
      at: nowIso(),
    ));
    store.log('message', 'منى', 'سلام');
    await store.save();

    store = await Store.open(dir);

    expect(store.state.secretaryName, 'منى');
    expect(store.state.messages.single.text, 'سلام');
    expect(store.state.log.length, 1);

    await dir.delete(recursive: true);
  });

  test('an attachment is written and read back', () async {
    final Directory dir =
        await Directory.systemTemp.createTemp('assistant_store_file');
    final Store store = await Store.open(dir);
    await store.writeFile('f1', <int>[1, 2, 3, 4]);

    final File f = store.fileFor('f1');
    expect(await f.exists(), isTrue);
    expect(await f.readAsBytes(), <int>[1, 2, 3, 4]);

    await dir.delete(recursive: true);
  });

  test('a damaged state file is kept aside and the program still opens',
      () async {
    final Directory dir =
        await Directory.systemTemp.createTemp('assistant_store_broken');
    await Store.stateFile(dir).writeAsString('{ this is not json');
    final Store store = await Store.open(dir);

    expect(store.state.managers, isEmpty);
    final List<FileSystemEntity> files = dir.listSync();
    expect(
      files.where((FileSystemEntity f) => f.path.contains('.broken-')).length,
      1,
    );

    await dir.delete(recursive: true);
  });
}
