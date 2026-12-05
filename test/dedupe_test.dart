import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/core/models.dart';
import 'package:kayan_assistant/core/server.dart';
import 'package:kayan_assistant/core/store.dart';

void main() {
  late Directory dir;
  late AssistantServer server;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('kayan_dedupe_test');
    final Store store = await Store.open(Directory('${dir.path}/server'));
    server = AssistantServer(store, selfId: 'dev-secretary', selfName: 'منى');
    await server.start(preferredPort: 0);
    server.state.devices.add(Device(
      id: 'dev-manager',
      name: 'أحمد',
      addedAt: nowIso(),
    ));
  });

  tearDown(() async {
    await server.stop();
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('the same message arriving twice is stored once', () async {
    final ChatMessage? first = await server.sendMessageFrom(
      'dev-manager',
      'dev-secretary',
      text: 'حاضر',
      clientId: 'msg-fixed-1',
    );
    final ChatMessage? again = await server.sendMessageFrom(
      'dev-manager',
      'dev-secretary',
      text: 'حاضر',
      clientId: 'msg-fixed-1',
    );
    expect(first, isNotNull);
    expect(again?.id, first!.id);
    expect(server.state.messages.length, 1);
  });

  test('an empty message is never stored', () async {
    final ChatMessage? none = await server.sendMessageFrom(
      'dev-manager',
      'dev-secretary',
      text: '   ',
      clientId: 'msg-empty',
    );
    expect(none, isNull);
    expect(server.state.messages, isEmpty);
  });
}
