import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/core/client.dart';
import 'package:kayan_assistant/core/models.dart';
import 'package:kayan_assistant/core/server.dart';
import 'package:kayan_assistant/core/store.dart';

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

void main() {
  late Directory dir;
  late AssistantServer server;
  late ManagerClient client;

  const String secretaryId = 'dev-secretary';

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('assistant_net_test');
    final Store store = await Store.open(Directory('${dir.path}/server'));
    server = AssistantServer(store, selfId: secretaryId, selfName: 'منى');
    await server.start(preferredPort: 0);
    client = ManagerClient(
      deviceId: 'dev-test',
      name: 'مدير الاختبار',
      device: 'test',
    );
    await client.connectDirect(
      '127.0.0.1',
      server.port,
      code: server.state.pairingCode,
    );
    await waitFor(() => client.online);
  });

  tearDown(() async {
    await client.stop();
    await server.stop();
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test(
    'a device that opens the program shows up by name on the network',
    () async {
      final Device? me = server.state.deviceById('dev-test');
      expect(me, isNotNull);
      expect(me!.name, 'مدير الاختبار');
      expect(client.state, isNotNull);
      expect(client.otherDevices.map((Device d) => d.name), contains('منى'));
    },
  );

  test('a private message from one device reaches the other one', () async {
    await client.sendTo(secretaryId, text: 'القهوة لو سمحتي');
    await waitFor(() => server.state.messages.isNotEmpty);

    final ChatMessage message = server.state.messages.single;
    expect(message.text, 'القهوة لو سمحتي');
    expect(message.fromId, 'dev-test');
    expect(message.conversationId, conversationIdFor('dev-test', secretaryId));
    expect(server.state.unreadFor(secretaryId), 1);
  });

  test(
    'a reply reaches the manager and shows as unread until he opens it',
    () async {
      await server.sendMessageFromSecretary('dev-test', text: 'حاضر');
      await waitFor(() => client.messagesWith(secretaryId).isNotEmpty);

      expect(client.messagesWith(secretaryId).single.text, 'حاضر');
      expect(client.myUnread, 1);

      client.markRead(conversationIdFor('dev-test', secretaryId));
      await waitFor(() => client.myUnread == 0);
    },
  );

  test(
    'the bell call carries the manager name and the answer comes back',
    () async {
      client.placeCall();
      await waitFor(() => server.state.openCall != null);
      final CallRequest call = server.state.openCall!;
      expect(call.managerName, 'مدير الاختبار');

      await server.ackCall(call.id, CallAck.coming);
      await waitFor(() => client.myOpenCall?.ack == CallAck.coming);
    },
  );

  test('the secretary status reaches the manager', () async {
    await server.setSecretaryStatus(SecretaryStatus.busy);
    await waitFor(() => client.state?.status == SecretaryStatus.busy);
  });

  test(
    'a task from the manager reaches the secretary with its due time',
    () async {
      client.createTask(title: 'ملف العملاء', dueAt: nowIso());
      await waitFor(() => server.state.tasks.isNotEmpty);

      expect(server.state.tasks.single.title, 'ملف العملاء');
      expect(server.state.tasks.single.managerName, 'مدير الاختبار');
    },
  );

  test('a blocked device is refused', () async {
    await server.setDeviceBlocked('dev-test', true);
    await waitFor(() => client.phase == 'blocked');
  });

  test('an announcement reaches every device on the network', () async {
    final ManagerClient second = ManagerClient(
      deviceId: 'dev-two',
      name: 'مدير تاني',
      device: 'pc-2',
    );
    await second.connectDirect(
      '127.0.0.1',
      server.port,
      code: server.state.pairingCode,
    );
    await waitFor(() => second.online);

    await client.announce(text: 'اجتماع الساعة ١٠');
    await waitFor(() => second.announcements.isNotEmpty);

    expect(second.announcements.single.text, 'اجتماع الساعة ١٠');
    expect(second.announcements.single.fromId, 'dev-test');
    // The sender does not see it as unread; everybody else does.
    expect(client.unreadAnnouncements, 0);
    expect(second.unreadAnnouncements, 1);
    expect(server.state.unreadFor(secretaryId), 1);

    await second.stop();
  });

  test('two managers talk privately and the third one sees nothing', () async {
    final ManagerClient second = ManagerClient(
      deviceId: 'dev-two',
      name: 'مدير تاني',
      device: 'pc-2',
    );
    await second.connectDirect(
      '127.0.0.1',
      server.port,
      code: server.state.pairingCode,
    );
    await waitFor(() => second.online);

    await client.sendTo('dev-two', text: 'كلام بيننا');
    await waitFor(() => second.messagesWith('dev-test').isNotEmpty);

    expect(second.messagesWith('dev-test').single.text, 'كلام بيننا');
    // The secretary is not part of that conversation.
    expect(
      server.state.messagesIn(conversationIdFor('dev-test', secretaryId)),
      isEmpty,
    );
    expect(server.snapshotFor(secretaryId)['messages'], isEmpty);
    // And neither manager sees the other's talk with the secretary.
    expect(client.messagesWith(secretaryId), isEmpty);

    await second.stop();
  });
}
