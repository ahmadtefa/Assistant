import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/core/client.dart';
import 'package:kayan_assistant/core/models.dart';
import 'package:kayan_assistant/core/server.dart';
import 'package:kayan_assistant/core/store.dart';
import 'package:kayan_assistant/tv/tv_controller.dart';
import 'package:kayan_assistant/tv/tv_discovery.dart';

import 'fake_screen.dart';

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

/// The office server owns the bell: it rings the reception screen itself, so a
/// call reaches the screen whether or not any program is open, and a call
/// placed while the screen was away goes out when it comes back.
void main() {
  late Directory dir;
  late AssistantServer server;
  late ManagerClient client;
  late FakeScreen fake;
  late TvController tv;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('assistant_screen_call');
    final Store store = await Store.open(Directory('${dir.path}/server'));
    server = AssistantServer(store, selfId: 'dev-secretary', selfName: 'منى');
    await server.start(preferredPort: 0);

    fake = FakeScreen();
    await fake.start();
    tv = TvController(
      discovery: TvDiscovery(
        port: fake.udpPort,
        listenPort: 0,
        interval: const Duration(seconds: 30),
      ),
      clientName: 'خادم كيان',
    );
    await tv.restorePairing(
      savedId: '127.0.0.1:${fake.port}',
      token: FakeScreen.token,
    );
    server.attachScreen(tv);
    await waitFor(() => tv.connected);

    client = ManagerClient(deviceId: 'dev-test', name: 'أحمد', device: 'test');
    await client.connectDirect(
      '127.0.0.1',
      server.port,
      code: server.state.pairingCode,
    );
    await waitFor(() => client.online);
  });

  tearDown(() async {
    await client.stop();
    server.attachScreen(null);
    tv.dispose();
    await fake.stop();
    await server.stop();
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('a bell rings the screen from the server itself', () async {
    client.placeCall();
    await waitFor(() => fake.lastCallFrom == 'أحمد');
    expect(server.screenJson()['paired'], isTrue);
    expect(server.screenJson()['reachable'], isTrue);
  });

  test('a call placed while the screen is away shows when it comes back', () async {
    fake.refuseCalls = true;
    await fake.cutEvents();
    await waitFor(() => !tv.connected);
    fake.lastCallFrom = null;

    client.placeCall();
    await Future<void>.delayed(const Duration(milliseconds: 800));
    expect(
      fake.lastCallFrom,
      isNull,
      reason: 'the screen is away, so nothing can be shown on it yet',
    );

    // The screen comes back on its own, and the waiting call goes out with it.
    fake.refuseCalls = false;
    await waitFor(() => tv.connected, timeout: const Duration(seconds: 12));
    await waitFor(
      () => fake.lastCallFrom == 'أحمد',
      timeout: const Duration(seconds: 15),
    );
  });

  test(
    'the secretary answers through the server and the screen hears it',
    () async {
      client.placeCall();
      await waitFor(() => fake.lastCallFrom == 'أحمد');

      final ManagerClient secretary = ManagerClient(
        deviceId: 'dev-secretary',
        name: 'منى',
        device: 'test',
      );
      await secretary.connectDirect(
        '127.0.0.1',
        server.port,
        code: server.state.pairingCode,
      );
      await waitFor(() => secretary.online);

      final String callId = server.state.calls.last.id;
      secretary.ackCall(callId, CallAck.coming);
      await waitFor(() => fake.lastAnsweredBy != null);
      expect(server.state.calls.last.ack, CallAck.coming);
      await secretary.stop();
    },
  );

  test('a manager cannot do the desk actions, the secretary can', () async {
    client.addVisitor(name: 'زائر من المدير');
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(
      server.state.visitors,
      isEmpty,
      reason: 'the desk alone may add a visitor',
    );

    final ManagerClient secretary = ManagerClient(
      deviceId: 'dev-secretary',
      name: 'منى',
      device: 'test',
    );
    await secretary.connectDirect(
      '127.0.0.1',
      server.port,
      code: server.state.pairingCode,
    );
    await waitFor(() => secretary.online);
    secretary.addVisitor(name: 'زائر من السكرتارية');
    await waitFor(() => server.state.visitors.isNotEmpty);
    expect(server.state.visitors.last.name, 'زائر من السكرتارية');
    await secretary.stop();
  });
}
