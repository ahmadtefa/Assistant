import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/app/sounds.dart';
import 'package:kayan_assistant/core/client.dart';
import 'package:kayan_assistant/core/models.dart';
import 'package:kayan_assistant/core/server.dart';
import 'package:kayan_assistant/core/store.dart';

/// Waits for a condition, or fails with a sentence a person can read.
Future<void> waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  final DateTime end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  fail('الشرط ما اتحققش في الوقت');
}

/// Two managers talking to each other while the secretary program relays their
/// messages and its own screen shows every one of them.
///
/// The sound is the one thing that must not be relayed: a message between two
/// managers is theirs, and the secretary making a sound for it tells everybody
/// in the office that something happened that is none of their business.
void main() {
  late Directory dir;
  late AssistantServer server;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('assistant_m2m');
    final Store store = await Store.open(Directory('${dir.path}/server'));
    server = AssistantServer(store, selfId: 'sec-dev', selfName: 'منى');
    await server.start(preferredPort: 0);
  });

  tearDown(() async {
    await server.stop();
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  Future<ManagerClient> manager(String id, Map<String, int> rang) async {
    final ManagerClient c = ManagerClient(deviceId: id, name: id, device: 'pc');
    c.onMessageArrived = (ChatMessage _) => rang[id] = (rang[id] ?? 0) + 1;
    await c.connectDirect(
      '127.0.0.1',
      server.port,
      code: server.state.pairingCode,
    );
    await waitFor(() => c.online);
    return c;
  }

  test(
    'a message between two managers rings only on the manager it went to',
    () async {
      final Map<String, int> rang = <String, int>{};
      final ManagerClient m1 = await manager('dev-one', rang);
      final ManagerClient m2 = await manager('dev-two', rang);
      final ManagerClient m3 = await manager('dev-three', rang);

      // What the secretary program's own screen is told, so the test knows the
      // relay happens and only the sound is missing.
      final List<String> secretarySaw = <String>[];
      server.onEvent = (String event, Map<String, dynamic> data) {
        if (event == 'message.new' && data['message'] is Map) {
          secretarySaw.add(
            ChatMessage.fromJson(
              Map<String, dynamic>.from(data['message'] as Map),
            ).text,
          );
        }
      };

      await m1.sendTo('dev-two', text: 'الملف على مكتبك');
      await waitFor(() => server.state.messages.isNotEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 400));

      expect(
        rang['dev-two'] ?? 0,
        1,
        reason: 'المستقبل هو اللي المفروض يسمع الصوت',
      );
      expect(rang['dev-one'] ?? 0, 0, reason: 'اللي بعت مايسمعش صوته');
      expect(
        rang['dev-three'] ?? 0,
        0,
        reason: 'مدير تالت مالهوش دعوة بالرسالة',
      );

      // The secretary relays the message to its own screen, and still stays
      // silent: the sound belongs to the manager the message went to.
      final ChatMessage relayed = server.state.messages.single;
      expect(secretarySaw, contains('الملف على مكتبك'));
      expect(
        MessageSound.shouldRingFor(relayed, selfId: 'sec-dev'),
        isFalse,
        reason: 'رسالة بين مديرين مايطلعش عليها صوت عند السكرتيرة',
      );

      await m1.stop();
      await m2.stop();
      await m3.stop();
    },
  );

  test('a message to the secretary rings there and on no manager', () async {
    final Map<String, int> rang = <String, int>{};
    final ManagerClient m1 = await manager('dev-one', rang);
    final ManagerClient m2 = await manager('dev-two', rang);

    await m1.sendTo('sec-dev', text: 'محتاج أوراق الاجتماع');
    await waitFor(() => server.state.messages.isNotEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 400));

    final ChatMessage m = server.state.messages.single;
    expect(MessageSound.shouldRingFor(m, selfId: 'sec-dev'), isTrue);
    expect(rang['dev-two'] ?? 0, 0);
    expect(rang['dev-one'] ?? 0, 0);

    await m1.stop();
    await m2.stop();
  });
}
