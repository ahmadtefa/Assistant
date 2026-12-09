import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/app/settings.dart';
import 'package:kayan_assistant/core/protocol.dart';
import 'package:kayan_assistant/core/server.dart';
import 'package:kayan_assistant/core/store.dart';

/// A manager program that takes its own identity on a machine that already
/// runs the secretary is a new device to the network. It asks for the pairing
/// code once, and never again: the answer to "does it ask every time" is no.
void main() {
  late Directory dir;
  late Directory data;
  late AssistantServer server;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('assistant_pair_once');
    data = Directory('${dir.path}${Platform.pathSeparator}data');
    await data.create(recursive: true);
    // The machine already runs the secretary: one identity file both programs
    // used to read, and the secretary's own data beside it.
    await File('${data.path}${Platform.pathSeparator}settings.json')
        .writeAsString(
          jsonEncode(<String, dynamic>{
            'deviceId': 'dev-secretary',
            'name': 'لابتوب المكتب',
            'named': true,
          }),
        );
    await File('${data.path}${Platform.pathSeparator}state.json')
        .writeAsString('{}');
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
        'name': 'لابتوب المكتب',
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

  test(
    'the manager that took its own identity asks for the code once only',
    () async {
      final AppSettings manager = await AppSettings.loadFrom(
        data,
        manager: true,
      );
      expect(
        manager.deviceId,
        isNot('dev-secretary'),
        reason: 'المدير ماياخدش هوية السكرتارية',
      );

      final Map<String, dynamic> before = await hello(
        deviceId: manager.deviceId,
      );
      expect(
        before['t'],
        'pairing.required',
        reason: 'جهاز جديد لازم يطلب الكود مرة واحدة',
      );

      final Map<String, dynamic> joined = await hello(
        deviceId: manager.deviceId,
        code: server.state.pairingCode,
      );
      expect(joined['t'], 'hello.ok');

      final Map<String, dynamic> after = await hello(
        deviceId: manager.deviceId,
      );
      expect(
        after['t'],
        'hello.ok',
        reason: 'بعد الاقتران مابقاش يطلب الكود تاني',
      );

      // The secretary keeps the identity it always had.
      final AppSettings secretary = await AppSettings.loadFrom(data);
      expect(secretary.deviceId, 'dev-secretary');
    },
  );
}
