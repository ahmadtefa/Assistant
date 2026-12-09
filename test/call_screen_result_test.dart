import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/core/client.dart';
import 'package:kayan_assistant/core/server.dart';
import 'package:kayan_assistant/core/store.dart';
import 'package:kayan_assistant/tv/tv_controller.dart';
import 'package:kayan_assistant/tv/tv_discovery.dart';

import 'fake_screen.dart';

Future<void> waitFor(
  bool Function() c, {
  Duration timeout = const Duration(seconds: 12),
}) async {
  final DateTime end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    if (c()) return;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  fail('the condition never came true');
}

/// The server says to the manager whether the reception screen rang, and the
/// secretary program hands its screen to the server it hosts.
void main() {
  late Directory dir;
  late AssistantServer server;
  late ManagerClient client;
  bool? rung;
  String reason = '';

  setUp(() async {
    rung = null;
    reason = '';
    dir = await Directory.systemTemp.createTemp('call_screen_result');
    final Store store = await Store.open(Directory('${dir.path}/server'));
    server = AssistantServer(store, selfId: 'dev-secretary', selfName: 'منى');
    await server.start(preferredPort: 0);
    client = ManagerClient(deviceId: 'dev-test', name: 'أحمد', device: 'test');
    client.onCallScreen = (bool r, String why) {
      rung = r;
      reason = why;
    };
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
    await server.stop();
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  Future<(TvController, FakeScreen)> attach() async {
    final FakeScreen fake = FakeScreen();
    await fake.start();
    final TvController tv = TvController(
      discovery: TvDiscovery(
        port: fake.udpPort,
        listenPort: 0,
        interval: const Duration(seconds: 30),
      ),
      clientName: 'السكرتاريا',
    );
    await tv.restorePairing(
      savedId: '127.0.0.1:${fake.port}',
      token: FakeScreen.token,
    );
    server.attachScreen(tv);
    await waitFor(() => tv.connected);
    return (tv, fake);
  }

  test('the screen rang: the manager is told it rang', () async {
    final (TvController tv, FakeScreen fake) = await attach();
    client.placeCall();
    await waitFor(() => rung != null);
    expect(rung, isTrue);
    expect(reason, isEmpty);
    expect(fake.lastCallFrom, 'أحمد');
    tv.dispose();
    await fake.stop();
  });

  test('no screen on the server: the manager is told so, in words', () async {
    client.placeCall();
    await waitFor(() => rung != null);
    expect(rung, isFalse);
    expect(reason, contains('الشاشة مش مربوطة'));
  });

  test(
    'a screen that is away: told it did not ring, and it rings on return',
    () async {
      final (TvController tv, FakeScreen fake) = await attach();
      fake.refuseCalls = true;
      await fake.cutEvents();
      await waitFor(() => !tv.connected);
      fake.lastCallFrom = null;
      client.placeCall();
      await waitFor(() => rung != null);
      expect(rung, isFalse);
      expect(reason, contains('الشاشة مش بترد'));
      fake.refuseCalls = false;
      await waitFor(
        () => fake.lastCallFrom == 'أحمد',
        timeout: const Duration(seconds: 20),
      );
      tv.dispose();
      await fake.stop();
    },
  );

  test('a second bell the screen refuses is not reported as rung', () async {
    final (TvController tv, FakeScreen fake) = await attach();
    client.placeCall();
    await waitFor(() => rung == true);
    rung = null;
    fake.refuseCalls = true;
    client.placeCall();
    await waitFor(() => rung != null);
    expect(rung, isFalse, reason: 'the old ringing state must not count');
    expect(reason, contains('الشاشة مش بترد'));
    fake.refuseCalls = false;
    tv.dispose();
    await fake.stop();
  });

  test('the secretary program gives its screen to the server it hosts', () {
    final String src = File('lib/app/secretary_app.dart').readAsStringSync();
    expect(src, contains('server.attachScreen(tv)'));
    expect(src, contains('_server?.attachScreen(null)'));
  });
}
