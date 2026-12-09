import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/core/protocol.dart';
import 'package:kayan_assistant/core/server.dart';
import 'package:kayan_assistant/core/store.dart';

void main() {
  late Directory dir;
  late AssistantServer server;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('assistant_version_test');
    final Store store = await Store.open(Directory('${dir.path}/server'));
    server = AssistantServer(store, selfId: 'dev-secretary', selfName: 'منى');
    await server.start(preferredPort: 0);
  });

  tearDown(() async {
    await server.stop();
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  Future<Map<String, dynamic>> hello(Object? v) async {
    final WebSocket ws = await WebSocket.connect(
      'ws://127.0.0.1:${server.port}/ws',
    );
    final Completer<Map<String, dynamic>> first =
        Completer<Map<String, dynamic>>();
    ws.listen((Object? raw) {
      if (raw is String && !first.isCompleted) {
        first.complete(Map<String, dynamic>.from(jsonDecode(raw) as Map));
      }
    });
    ws.add(
      jsonEncode(<String, dynamic>{
        't': 'hello',
        'deviceId': 'dev-1',
        'name': 'مدير',
        'device': 'pc',
        'role': 'manager',
        'v': v,
        'code': server.state.pairingCode,
      }),
    );
    final Map<String, dynamic> reply = await first.future.timeout(
      const Duration(seconds: 5),
    );
    await ws.close();
    return reply;
  }

  test(
    'a program from another release is turned away with a clear reason',
    () async {
      final Map<String, dynamic> reply = await hello(Protocol.version - 1);
      expect(reply['t'], 'denied');
      expect(reply['reason'], 'version');
      expect(reply['v'], Protocol.version);
    },
  );

  test('a hello without a version counts as another release', () async {
    final Map<String, dynamic> reply = await hello(null);
    expect(reply['t'], 'denied');
    expect(reply['reason'], 'version');
  });

  test(
    'the same release connects and the answer carries the version',
    () async {
      final Map<String, dynamic> reply = await hello(Protocol.version);
      expect(reply['t'], 'hello.ok');
      expect(reply['v'], Protocol.version);
      expect(reply['snapshot'], isA<Map<dynamic, dynamic>>());
    },
  );
}
