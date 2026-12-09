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
    dir = await Directory.systemTemp.createTemp('kayan_pairing_test');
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

  Future<Map<String, dynamic>> hello({
    required String deviceId,
    String? code,
  }) async {
    final WebSocket ws = await WebSocket.connect(
      'ws://127.0.0.1:${server.port}/ws',
    );
    final Completer<Map<String, dynamic>> first =
        Completer<Map<String, dynamic>>();
    ws.listen((Object? raw) {
      if (raw is! String || first.isCompleted) return;
      final Map<String, dynamic> j = Map<String, dynamic>.from(
        jsonDecode(raw) as Map,
      );
      // The line also carries broadcasts for other devices; the answer to
      // this hello is the one we wait for.
      if (j['t'] == 'hello.ok' ||
          j['t'] == 'pairing.required' ||
          j['t'] == 'denied') {
        first.complete(j);
      }
    });
    ws.add(
      jsonEncode(<String, dynamic>{
        't': 'hello',
        'deviceId': deviceId,
        'name': 'أحمد',
        'device': 'pc',
        'role': 'manager',
        'v': Protocol.version,
        if (code != null) 'code': code,
      }),
    );
    final Map<String, dynamic> reply = await first.future.timeout(
      const Duration(seconds: 5),
    );
    await ws.close();
    return reply;
  }

  test('a new device without the code is turned away and not added', () async {
    final Map<String, dynamic> reply = await hello(deviceId: 'dev-new');
    expect(reply['t'], 'pairing.required');
    expect(server.state.deviceById('dev-new'), isNull);
  });

  test('a new device with the right code joins', () async {
    final Map<String, dynamic> reply = await hello(
      deviceId: 'dev-new',
      code: server.state.pairingCode,
    );
    expect(reply['t'], 'hello.ok');
    expect(server.state.deviceById('dev-new'), isNotNull);
  });

  test('a wrong code is refused', () async {
    final String wrong = server.state.pairingCode == '000000'
        ? '111111'
        : '000000';
    final Map<String, dynamic> reply = await hello(
      deviceId: 'dev-new',
      code: wrong,
    );
    expect(reply['t'], 'pairing.required');
    expect(server.state.deviceById('dev-new'), isNull);
  });

  test('a device that already joined comes back without the code', () async {
    await hello(deviceId: 'dev-new', code: server.state.pairingCode);
    final Map<String, dynamic> back = await hello(deviceId: 'dev-new');
    expect(back['t'], 'hello.ok');
  });

  test('a new code locks out the old one', () async {
    final String old = server.state.pairingCode;
    final String fresh = await server.regeneratePairingCode();
    expect(fresh, isNot(old));
    final Map<String, dynamic> withOld = await hello(
      deviceId: 'dev-other',
      code: old,
    );
    expect(withOld['t'], 'pairing.required');
    final Map<String, dynamic> withNew = await hello(
      deviceId: 'dev-other',
      code: fresh,
    );
    expect(withNew['t'], 'hello.ok');
  });
}
