import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/core/models.dart';
import 'package:kayan_assistant/core/store.dart';

void main() {
  test('what the secretary saved is still there after a restart', () async {
    final Directory dir = await Directory.systemTemp.createTemp(
      'assistant_store_test',
    );
    Store store = await Store.open(dir);
    store.state.secretaryName = 'منى';
    store.state.messages.add(
      ChatMessage(
        id: 'm1',
        conversationId: conversationIdFor('dev-1', 'sec'),
        fromId: 'dev-1',
        fromName: 'مدير',
        text: 'سلام',
        at: nowIso(),
      ),
    );
    store.log('message', 'منى', 'سلام');
    await store.save();

    store = await Store.open(dir);

    expect(store.state.secretaryName, 'منى');
    expect(store.state.messages.single.text, 'سلام');
    expect(store.state.log.length, 1);

    await dir.delete(recursive: true);
  });

  test('an attachment is written and read back', () async {
    final Directory dir = await Directory.systemTemp.createTemp(
      'assistant_store_file',
    );
    final Store store = await Store.open(dir);
    await store.writeFile('f1', <int>[1, 2, 3, 4]);

    final File f = store.fileFor('f1');
    expect(await f.exists(), isTrue);
    expect(await f.readAsBytes(), <int>[1, 2, 3, 4]);

    await dir.delete(recursive: true);
  });

  test('trimming throws away old read messages before unread ones', () async {
    final Directory dir = await Directory.systemTemp.createTemp(
      'assistant_store_trim',
    );
    final Store store = await Store.open(dir);
    for (int i = 0; i < 900; i++) {
      store.state.messages.add(
        ChatMessage(
          id: 'm$i',
          conversationId: conversationIdFor('dev-1', 'sec'),
          fromId: i.isEven ? 'dev-1' : 'sec',
          fromName: 'طرف',
          text: 'سطر $i',
          at: nowIso(),
          readBy: i < 850 ? <String>[i.isEven ? 'sec' : 'dev-1'] : <String>[],
        ),
      );
    }
    store.trim();

    expect(store.state.messages.length, lessThanOrEqualTo(800));
    // The newest unread messages must still be there.
    expect(
      store.state.messages.any((ChatMessage m) => m.text == 'سطر 899'),
      isTrue,
    );

    await dir.delete(recursive: true);
  });

  test(
    'a damaged state file is kept aside and the program still opens',
    () async {
      final Directory dir = await Directory.systemTemp.createTemp(
        'assistant_store_broken',
      );
      await Store.stateFile(dir).writeAsString('{ this is not json');
      final Store store = await Store.open(dir);

      expect(store.state.devices, isEmpty);
      final List<FileSystemEntity> files = dir.listSync();
      expect(
        files.where((FileSystemEntity f) => f.path.contains('.broken-')).length,
        1,
      );

      await dir.delete(recursive: true);
    },
  );
}
