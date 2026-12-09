import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/core/client.dart';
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

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('assistant_robust');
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

  test(
    'a message typed before the line is up is delivered, not lost',
    () async {
      final ManagerClient client = ManagerClient(
        deviceId: 'dev-offline',
        name: 'مدير',
        device: 'pc',
      );
      await client.sendTo('sec-dev', text: 'وصلت؟');
      expect(client.waiting, 1);

      await client.connectDirect(
        '127.0.0.1',
        server.port,
        code: server.state.pairingCode,
      );
      await waitFor(() => server.state.messages.isNotEmpty);
      expect(server.state.messages.single.text, 'وصلت؟');
      expect(client.waiting, 0);

      await client.stop();
    },
  );

  test('pressing the bell twice rings the same call again', () async {
    final ManagerClient client = ManagerClient(
      deviceId: 'dev-bell',
      name: 'مدير',
      device: 'pc',
    );
    await client.connectDirect(
      '127.0.0.1',
      server.port,
      code: server.state.pairingCode,
    );
    await waitFor(() => client.online);

    client.placeCall();
    await waitFor(() => server.state.openCall != null);
    final String firstId = server.state.openCall!.id;
    final String firstAt = server.state.openCall!.at;

    await Future<void>.delayed(const Duration(milliseconds: 20));
    client.placeCall();
    await waitFor(() => server.state.openCall!.at != firstAt);

    expect(server.state.calls.length, 1);
    expect(server.state.openCall!.id, firstId);

    await client.stop();
  });

  test(
    'what one manager is sent never contains another manager\'s work',
    () async {
      final ManagerClient a = ManagerClient(
        deviceId: 'dev-a',
        name: 'مدير أ',
        device: 'pc-a',
      );
      await a.connectDirect(
        '127.0.0.1',
        server.port,
        code: server.state.pairingCode,
      );
      await waitFor(() => a.online);
      await server.sendMessageFrom('dev-a', 'sec-dev', text: 'سري');
      await server.createTask('dev-a', title: 'مهمة أ');
      await server.addVisitor(name: 'زائر');

      final Map<String, dynamic> mine = server.snapshotFor('dev-a');
      final Map<String, dynamic> other = server.snapshotFor('dev-b');

      expect((mine['messages'] as List<Object?>).length, 1);
      expect((other['messages'] as List<Object?>), isEmpty);
      expect((other['tasks'] as List<Object?>), isEmpty);
      expect((other['visitors'] as List<Object?>), isEmpty);
      expect((mine['visitors'] as List<Object?>), isEmpty);

      await a.stop();
    },
  );

  test(
    'a blocked machine stays blocked when it comes back with a new id',
    () async {
      final ManagerClient first = ManagerClient(
        deviceId: 'dev-old',
        name: 'مدير',
        device: 'PC-OFFICE',
      );
      await first.connectDirect(
        '127.0.0.1',
        server.port,
        code: server.state.pairingCode,
      );
      await waitFor(() => first.online);

      await server.setDeviceBlocked('dev-old', true);
      await waitFor(() => first.phase == 'blocked');
      await first.stop();

      final ManagerClient again = ManagerClient(
        deviceId: 'dev-new',
        name: 'مدير',
        device: 'PC-OFFICE',
      );
      await again.connectDirect(
        '127.0.0.1',
        server.port,
        code: server.state.pairingCode,
      );
      await waitFor(() => again.phase == 'blocked');

      await again.stop();
    },
  );

  test(
    'an attachment with a path in its name lands inside the folder',
    () async {
      final ManagerClient client = ManagerClient(
        deviceId: 'dev-file',
        name: 'مدير',
        device: 'pc',
      );
      await client.connectDirect(
        '127.0.0.1',
        server.port,
        code: server.state.pairingCode,
      );
      await waitFor(() => client.online);

      final Directory uploads = Directory('${dir.path}/up');
      await uploads.create(recursive: true);
      final File source = File('${uploads.path}/note.txt');
      await source.writeAsString('سلام');

      final Map<String, dynamic>? up = await client.uploadFile(
        path: source.path,
        name: 'note.txt',
        mime: 'text/plain',
      );
      expect(up, isNotNull);

      final Directory target = Directory('${dir.path}/downloads');
      final String? saved = await client.downloadFile(
        fileId: up!['id'] as String,
        name: '../../evil.txt',
        directory: target.path,
      );

      expect(saved, isNotNull);
      expect(saved!.contains('..'), isFalse);
      expect(saved.startsWith(target.path), isTrue);

      await client.stop();
    },
  );
}
