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

  test(
    'the manager stops the call: the office and the screen both end it',
    () async {
      final (TvController tv, FakeScreen fake) = await attach();
      bool? screenEnded;
      CallAck? endedAck;
      client.onCallEnded = (CallAck a, bool e) {
        endedAck = a;
        screenEnded = e;
      };
      client.placeCall();
      await waitFor(() => rung == true);
      final String id = client.myOpenCall!.id;
      client.stopCall(id);
      await waitFor(() => endedAck != null);
      expect(endedAck, CallAck.stopped);
      expect(screenEnded, isTrue);
      expect(fake.cancelled, isNotEmpty);
      expect(server.state.openCall, isNull);
      expect(tv.callState, TvCallState.idle);
      tv.dispose();
      await fake.stop();
    },
  );

  test(
    'the secretary answers: the screen is told and the call is closed',
    () async {
      final (TvController tv, FakeScreen fake) = await attach();
      bool? screenEnded;
      client.onCallEnded = (CallAck a, bool e) => screenEnded = e;
      client.placeCall();
      await waitFor(() => rung == true);
      await server.ackCall(client.myOpenCall!.id, CallAck.coming);
      await waitFor(() => screenEnded != null);
      expect(screenEnded, isTrue);
      expect(fake.lastAnsweredBy, isNotNull);
      expect(server.state.openCall, isNull);
      expect(tv.callState, TvCallState.answered);
      // A second answer for a call that already ended changes nothing.
      await server.ackCall(client.myOpenCall!.id, CallAck.busy);
      expect(client.myOpenCall!.ack, CallAck.coming);
      tv.dispose();
      await fake.stop();
    },
  );

  test('a stop for a call that is not his own is ignored', () async {
    final (TvController tv, FakeScreen fake) = await attach();
    client.placeCall();
    await waitFor(() => rung == true);
    final String id = client.myOpenCall!.id;
    final ManagerClient other = ManagerClient(
      deviceId: 'dev-other',
      name: 'تاني',
      device: 'test',
    );
    await other.connectDirect(
      '127.0.0.1',
      server.port,
      code: server.state.pairingCode,
    );
    await waitFor(() => other.online);
    other.stopCall(id);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(server.state.openCall?.id, id);
    await other.stop();
    tv.dispose();
    await fake.stop();
  });

  test(
    'the answer goes to the call the screen is ringing, not a stale id',
    () async {
      final (TvController tv, FakeScreen fake) = await attach();
      client.placeCall();
      await waitFor(() => rung == true);
      final String first = fake.ringingId!;
      // Somebody else rings the screen: the id the office remembers is stale.
      final TvController other = TvController(
        discovery: TvDiscovery(
          port: fake.udpPort,
          listenPort: 0,
          interval: const Duration(seconds: 30),
        ),
        clientName: 'تاني',
      );
      await other.restorePairing(
        savedId: '127.0.0.1:${fake.port}',
        token: FakeScreen.token,
      );
      await other.ring(from: 'تاني');
      expect(fake.ringingId, isNot(first));
      final String current = fake.ringingId!;
      await server.ackCall(client.myOpenCall!.id, CallAck.coming);
      await waitFor(() => fake.ringingId == null);
      expect(fake.lastAnsweredBy, current);
      other.dispose();
      tv.dispose();
      await fake.stop();
    },
  );

  test(
    'the answer is sent even when the office state is not ringing',
    () async {
      final (TvController tv, FakeScreen fake) = await attach();
      client.placeCall();
      await waitFor(() => rung == true);
      // The office forgot it was ringing; the screen still is.
      await tv.cancelCall();
      expect(fake.ringingId, isNull);
      client.placeCall();
      await waitFor(() => fake.ringingId != null);
      await server.ackCall(client.myOpenCall!.id, CallAck.coming);
      await waitFor(() => fake.ringingId == null);
      tv.dispose();
      await fake.stop();
    },
  );

  test('the secretary program gives its screen to the server it hosts', () {
    final String src = File('lib/app/secretary_app.dart').readAsStringSync();
    expect(src, contains('server.attachScreen(tv)'));
    expect(src, contains('_server?.attachScreen(null)'));
  });
}
