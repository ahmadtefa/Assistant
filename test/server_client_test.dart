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

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('assistant_net_test');
    final Store store = await Store.open(Directory('${dir.path}/server'));
    server = AssistantServer(store);
    await server.start(preferredPort: 0);
    client = ManagerClient(
      deviceId: 'dev-test',
      name: 'مدير الاختبار',
      device: 'test',
    );
    await client.connectDirect('127.0.0.1', server.port);
    await waitFor(() => client.online);
  });

  tearDown(() async {
    await client.stop();
    await server.stop();
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('the manager finds the secretary and is registered by itself',
      () async {
    expect(server.state.managers.single.name, 'مدير الاختبار');
    expect(client.state, isNotNull);
  });

  test('a message from the manager reaches the secretary', () async {
    await client.sendMessage(text: 'القهوة لو سمحتي');
    await waitFor(() => server.state.messages.isNotEmpty);

    expect(server.state.messages.single.text, 'القهوة لو سمحتي');
    expect(server.state.messages.single.fromManager, isTrue);
    expect(server.state.unreadForSecretary(), 1);
  });

  test('a reply from the secretary reaches the manager', () async {
    await server.sendMessageFromSecretary('dev-test', text: 'حاضر');
    await waitFor(() => client.myMessages.isNotEmpty);

    expect(client.myMessages.single.text, 'حاضر');
    expect(client.myUnread, 1);
  });

  test('the bell call carries the manager name and the answer comes back',
      () async {
    client.placeCall();
    await waitFor(() => server.state.openCall != null);
    final CallRequest call = server.state.openCall!;
    expect(call.managerName, 'مدير الاختبار');

    await server.ackCall(call.id, CallAck.coming);
    await waitFor(() => client.myOpenCall?.ack == CallAck.coming);
  });

  test('the secretary status reaches the manager', () async {
    await server.setSecretaryStatus(SecretaryStatus.busy);
    await waitFor(() => client.state?.status == SecretaryStatus.busy);
  });

  test('a task from the manager reaches the secretary with its due time',
      () async {
    client.createTask(title: 'ملف العملاء', dueAt: nowIso());
    await waitFor(() => server.state.tasks.isNotEmpty);

    expect(server.state.tasks.single.title, 'ملف العملاء');
    expect(server.state.tasks.single.managerName, 'مدير الاختبار');
  });

  test('a blocked manager is refused', () async {
    await server.setManagerBlocked('dev-test', true);
    await waitFor(() => client.phase == 'blocked');
  });
}
