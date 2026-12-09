import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/core/client.dart';
import 'package:kayan_assistant/core/models.dart';
import 'package:kayan_assistant/core/server.dart';
import 'package:kayan_assistant/core/store.dart';
import 'package:kayan_assistant/app/views.dart';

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

/// Requirement 5: the status the secretariat picks is the status the manager
/// sees. The pills on the secretariat screen and the status line on the
/// manager screen read the same value.
void main() {
  late Directory dir;
  late AssistantServer server;
  late ManagerClient client;

  const String secretaryId = 'dev-secretary';

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('assistant_status_test');
    final Store store = await Store.open(Directory('${dir.path}/server'));
    server = AssistantServer(
      store,
      selfId: secretaryId,
      selfName: 'سكرتاريا كيان',
    );
    await server.start(preferredPort: 0);
    client = ManagerClient(
      deviceId: 'dev-manager',
      name: 'أحمد',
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

  test('a fresh secretariat starts as available', () {
    expect(server.state.status, SecretaryStatus.available);
    expect(client.state!.status, SecretaryStatus.available);
  });

  for (final SecretaryStatus status in SecretaryStatus.values) {
    test(
      'picking «${secretaryStatusLabels[status]}» reaches the manager',
      () async {
        await server.setSecretaryStatus(status);
        await waitFor(() => client.state!.status == status);
        expect(server.state.status, status);
        expect(secretaryStatusLabels[status], isNotEmpty);
      },
    );
  }

  test('the manager sees the last status after reconnecting', () async {
    await server.setSecretaryStatus(SecretaryStatus.meeting);
    await client.stop();

    final ManagerClient again = ManagerClient(
      deviceId: 'dev-manager-2',
      name: 'محمد',
      device: 'test',
    );
    await again.connectDirect(
      '127.0.0.1',
      server.port,
      code: server.state.pairingCode,
    );
    await waitFor(() => again.online);
    expect(again.state!.status, SecretaryStatus.meeting);
    await again.stop();
  });

  test('the status survives a restart of the secretariat program', () async {
    await server.setSecretaryStatus(SecretaryStatus.away);
    await server.stop();

    final Store store = await Store.open(Directory('${dir.path}/server'));
    final AssistantServer restarted = AssistantServer(
      store,
      selfId: secretaryId,
      selfName: 'سكرتاريا كيان',
    );
    expect(restarted.state.status, SecretaryStatus.away);
    await restarted.stop();
  });

  test(
    'changing the name of the secretariat reaches the manager too',
    () async {
      await server.setSecretaryName('سكرتاريا القاهرة');
      await waitFor(() => client.state!.secretaryName == 'سكرتاريا القاهرة');
    },
  );

  test('two devices with the same name stay distinguishable', () {
    final List<Device> devices = <Device>[
      Device(id: 'dev-aaaa1111', name: 'جهاز المكتب', addedAt: '2026-12-05'),
      Device(id: 'dev-bbbb2222', name: 'جهاز المكتب', addedAt: '2026-12-05'),
      Device(id: 'dev-cccc3333', name: 'جهاز أحمد', addedAt: '2026-12-05'),
    ];
    expect(deviceLabel(devices[0], devices), 'جهاز المكتب (1111)');
    expect(deviceLabel(devices[1], devices), 'جهاز المكتب (2222)');
    expect(deviceNameIsShared(devices[0], devices), isTrue);
    expect(deviceNameIsShared(devices[2], devices), isFalse);
    expect(deviceLabel(devices[2], devices), 'جهاز أحمد');
  });
}
