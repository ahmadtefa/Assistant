import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/tv/tv_client.dart';
import 'package:kayan_assistant/tv/tv_controller.dart';
import 'package:kayan_assistant/tv/tv_discovery.dart';
import 'package:kayan_assistant/tv/tv_screen.dart';

import 'fake_screen.dart';

/// A stand-in for the reception screen: the same endpoints and packets the
/// real screen protocol defines, so the office programs are tested against
/// the contract and not against a guess.
Future<void> _until(bool Function() ready, {int tries = 40}) async {
  for (int i = 0; i < tries; i++) {
    if (ready()) return;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

void main() {
  late FakeScreen screen;
  late TvDiscovery discovery;

  setUp(() async {
    screen = FakeScreen();
    await screen.start();
    // The screen and the program share this machine here, so the program
    // keeps a port of its own: on two machines both hold the same number.
    discovery = TvDiscovery(
      port: screen.udpPort,
      listenPort: 0,
      interval: const Duration(milliseconds: 200),
    );
  });

  tearDown(() async {
    discovery.stop();
    await screen.stop();
  });

  test('the screen is found on the network with its name and port', () async {
    await discovery.start(target: InternetAddress.loopbackIPv4);
    await _until(() => discovery.screens.isNotEmpty);
    expect(discovery.screens, hasLength(1));
    final TvScreen s = discovery.screens.values.first;
    expect(s.name, 'شاشة السيرفر');
    expect(s.port, screen.port);
    expect(s.canTalk, isTrue);
  });

  test(
    'an answer on the discovery port is counted, the question is not',
    () async {
      await discovery.start(target: InternetAddress.loopbackIPv4);
      await _until(() => discovery.screens.isNotEmpty);
      // The question this program sends to itself must not look like an answer:
      // a silent network would then look like a screen that is there.
      expect(discovery.received, 1);
      expect(discovery.lastFrom, '127.0.0.1');
      expect(discovery.lastAt, isNotNull);
    },
  );

  test('a wrong PIN is refused with a line that says what to do', () async {
    final TvClient client = TvClient(
      screen: TvScreen(
        id: 'screen-1',
        name: 'شاشة',
        ip: '127.0.0.1',
        port: screen.port,
      ),
    );
    await expectLater(
      client.pair(pin: '000000', client: 'manager', name: 'أحمد'),
      throwsA(
        isA<TvError>()
            .having((TvError e) => e.statusCode, 'status', 403)
            .having((TvError e) => e.message, 'message', contains('PIN')),
      ),
    );
  });

  test('the PIN buys a token, and without it the screen refuses', () async {
    final TvScreen s = TvScreen(
      id: 'screen-1',
      name: 'شاشة',
      ip: '127.0.0.1',
      port: screen.port,
    );
    final TvClient client = TvClient(screen: s);
    await expectLater(
      client.info(),
      throwsA(
        isA<TvError>().having((TvError e) => e.statusCode, 'status', 401),
      ),
    );
    final String token = await client.pair(
      pin: FakeScreen.pin,
      client: 'manager',
      name: 'أحمد',
    );
    expect(token, FakeScreen.token);
    final Map<String, dynamic> info = await client.info();
    expect((info['device'] as Map)['name'], 'شاشة السيرفر');
    expect((await client.status())['nowTitle'], 'منتج-1.png');
  });

  test('only local addresses count as office screens', () {
    expect(isLocalNetworkAddress('192.168.1.20'), isTrue);
    expect(isLocalNetworkAddress('10.0.0.5'), isTrue);
    expect(isLocalNetworkAddress('172.16.4.9'), isTrue);
    expect(isLocalNetworkAddress('127.0.0.1'), isTrue);
    expect(isLocalNetworkAddress('8.8.8.8'), isFalse);
    expect(isLocalNetworkAddress('172.32.0.1'), isFalse);
    expect(isLocalNetworkAddress('example.com'), isFalse);
  });

  test('a screen announced from the internet is ignored', () {
    Map<String, dynamic> announce(String ip) => <String, dynamic>{
      'kayan': 'tv',
      'v': 1,
      'type': 'announce',
      'device': <String, dynamic>{
        'id': 'x',
        'name': 'شاشة',
        'ip': ip,
        'port': 47800,
        'protocol': 1,
      },
    };
    expect(TvScreen.fromAnnounce(announce('192.168.1.20')), isNotNull);
    expect(TvScreen.fromAnnounce(announce('8.8.8.8')), isNull);
  });

  test(
    'talking to an address outside the network is refused locally',
    () async {
      final TvClient client = TvClient(
        screen: TvScreen(id: 'x', name: 'شاشة', ip: '8.8.8.8', port: 47800),
      );
      await expectLater(
        client.info(),
        throwsA(
          isA<TvError>().having(
            (TvError e) => e.message,
            'message',
            contains('الشبكة الداخلية'),
          ),
        ),
      );
    },
  );

  test('the manager pairs once, rings, and the answer comes back', () async {
    final TvController c = TvController(
      discovery: TvDiscovery(
        port: screen.udpPort,
        listenPort: 0,
        interval: const Duration(milliseconds: 200),
      ),
      clientName: 'أحمد',
      role: 'manager',
    );
    await c.start(target: InternetAddress.loopbackIPv4);
    await _until(() => c.screens.isNotEmpty);
    expect(c.screens.first.name, 'شاشة السيرفر');
    expect(c.isPaired, isFalse);

    await c.pair(c.screens.first, FakeScreen.pin);
    expect(c.isPaired, isTrue);
    expect(c.problem, isNull);

    await c.ring(from: 'أحمد');
    expect(c.callState, TvCallState.ringing);
    expect(c.call?.from, 'أحمد');

    await c.answer();
    await _until(() => c.callState == TvCallState.answered);
    expect(c.callState, TvCallState.answered);
    c.dispose();
  });

  test('a wrong PIN leaves a line the person can act on', () async {
    final TvController c = TvController(
      discovery: TvDiscovery(
        port: screen.udpPort,
        listenPort: 0,
        interval: const Duration(milliseconds: 200),
      ),
      clientName: 'أحمد',
    );
    await c.start(target: InternetAddress.loopbackIPv4);
    await _until(() => c.screens.isNotEmpty);
    await expectLater(
      c.pair(c.screens.first, '111111'),
      throwsA(isA<TvError>()),
    );
    expect(c.problem, contains('PIN'));
    expect(c.isPaired, isFalse);
    c.dispose();
  });

  test(
    'the screen leaves kiosk on one command from the office program',
    () async {
      final TvScreen s = TvScreen(
        id: 'screen-1',
        name: 'شاشة',
        ip: '127.0.0.1',
        port: screen.port,
      );
      final TvClient client = TvClient(screen: s);
      await client.pair(pin: FakeScreen.pin, client: 'manager', name: 'أحمد');

      await client.exitKiosk();
      expect(screen.inKiosk, isFalse);
      expect(screen.kioskCommands, 1);

      // The screen is already out, and the line says so instead of pretending.
      await expectLater(
        client.exitKiosk(),
        throwsA(
          isA<TvError>().having(
            (TvError e) => e.message,
            'message',
            contains('الكشك'),
          ),
        ),
      );
      expect(screen.kioskCommands, 2);
    },
  );

  test('a screen that was never paired refuses the kiosk command', () async {
    final TvClient client = TvClient(
      screen: TvScreen(
        id: 'screen-1',
        name: 'شاشة',
        ip: '127.0.0.1',
        port: screen.port,
      ),
    );
    await expectLater(
      client.exitKiosk(),
      throwsA(
        isA<TvError>()
            .having((TvError e) => e.statusCode, 'status', 401)
            // A screen that does not know this device wants a pairing code,
            // not a network check: the line says the code, not «PIN» in
            // English.
            .having((TvError e) => e.message, 'message', contains('الربط')),
      ),
    );
    expect(screen.inKiosk, isTrue);
  });

  test('a call rings on the screen and ends when someone answers', () async {
    final TvScreen s = TvScreen(
      id: 'screen-1',
      name: 'شاشة',
      ip: '127.0.0.1',
      port: screen.port,
    );
    final TvClient client = TvClient(screen: s);
    await client.pair(pin: FakeScreen.pin, client: 'manager', name: 'أحمد');

    final List<TvEvent> events = <TvEvent>[];
    final StreamSubscription<TvEvent> sub = client.events().listen(events.add);
    await Future<void>.delayed(const Duration(milliseconds: 200));

    final TvCall call = await client.call(
      from: 'أحمد',
      role: 'manager',
      timeoutSec: 45,
    );
    expect(call.id, 'call-1');
    expect(call.timeoutSec, 45);

    await _until(() => events.any((TvEvent e) => e.type == 'call.ringing'));
    expect(events.first.type, 'call.ringing');
    expect(events.first.call?.from, 'أحمد');

    await client.answer(call.id, by: 'manager');
    await _until(() => events.any((TvEvent e) => e.type == 'call.ended'));
    final TvEvent ended = events.firstWhere(
      (TvEvent e) => e.type == 'call.ended',
    );
    expect(ended.call?.id, 'call-1');
    expect(ended.call?.isAnswered, isTrue);
    await sub.cancel();
  });
}
