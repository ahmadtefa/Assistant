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
  late WebSocket ws;
  late StreamController<Map<String, dynamic>> inbox;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('kayan_rate_test');
    final Store store = await Store.open(Directory('${dir.path}/server'));
    server = AssistantServer(store, selfId: 'dev-secretary', selfName: 'منى');
    await server.start(preferredPort: 0);
    ws = await WebSocket.connect('ws://127.0.0.1:${server.port}/ws');
    inbox = StreamController<Map<String, dynamic>>.broadcast();
    ws.listen((Object? raw) {
      if (raw is String) {
        inbox.add(Map<String, dynamic>.from(jsonDecode(raw) as Map));
      }
    });
    ws.add(
      jsonEncode(<String, dynamic>{
        't': 'hello',
        'deviceId': 'dev-1',
        'name': 'أحمد',
        'device': 'pc',
        'role': 'manager',
        'v': Protocol.version,
        'code': server.state.pairingCode,
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 200));
  });

  tearDown(() async {
    await ws.close();
    await inbox.close();
    await server.stop();
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('a device that floods the line is asked to slow down', () async {
    for (int i = 0; i < AssistantServer.commandsPerMinute; i++) {
      ws.add(
        jsonEncode(<String, dynamic>{
          't': 'cmd',
          'op': 'ping',
          'data': <String, dynamic>{},
        }),
      );
    }
    ws.add(
      jsonEncode(<String, dynamic>{
        't': 'cmd',
        'op': 'ping',
        'data': <String, dynamic>{},
      }),
    );
    final Map<String, dynamic> reply = await inbox.stream
        .firstWhere(
          (Map<String, dynamic> m) => m['reason'] == 'slow',
          orElse: () => <String, dynamic>{},
        )
        .timeout(const Duration(seconds: 5));
    expect(reply['t'], 'denied');
    expect(reply['reason'], 'slow');
  });
}
