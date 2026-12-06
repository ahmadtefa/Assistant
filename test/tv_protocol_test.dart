import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/tv/tv_client.dart';
import 'package:kayan_assistant/tv/tv_controller.dart';
import 'package:kayan_assistant/tv/tv_discovery.dart';
import 'package:kayan_assistant/tv/tv_screen.dart';

/// A stand-in for the reception screen: the same endpoints and packets the
/// real screen protocol defines, so the office programs are tested against
/// the contract and not against a guess.
class FakeScreen {
  static const String pin = '123456';
  static const String token = 'tok-1';

  late HttpServer _http;
  late RawDatagramSocket _udp;
  final List<WebSocket> _sockets = <WebSocket>[];
  final Set<String> _calls = <String>{};
  int _n = 0;

  int get port => _http.port;
  int get udpPort => _udp.port;

  Future<void> start() async {
    _http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _udp = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    _udp.listen((RawSocketEvent e) {
      if (e != RawSocketEvent.read) return;
      final Datagram? d = _udp.receive();
      if (d != null) _onUdp(d);
    });
    _http.listen(_onHttp);
  }

  void _onUdp(Datagram d) {
    final Object? j = jsonDecode(utf8.decode(d.data));
    if (j is Map && j['type'] == 'discover') {
      _udp.send(
        utf8.encode(jsonEncode(<String, dynamic>{
          'kayan': 'tv',
          'v': 1,
          'type': 'announce',
          'device': <String, dynamic>{
            'id': 'screen-1',
            'name': 'شاشة السيرفر',
            'role': 'screen',
            'protocol': 1,
            'version': '1.0.0',
            'ip': '127.0.0.1',
            'port': _http.port,
          },
        })),
        d.address,
        d.port,
      );
    }
  }

  Future<void> _onHttp(HttpRequest r) async {
    final String path = r.uri.path;
    final String body = await utf8.decoder.bind(r).join();
    final Map<String, dynamic> j = body.isEmpty
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(jsonDecode(body) as Map);
    final bool authed = r.headers.value('authorization') == 'Bearer $token';

    if (path == '/ws') {
      _sockets.add(await WebSocketTransformer.upgrade(r));
      return;
    }
    if (path == '/api/v1/pair') {
      if (j['pin'] != pin) {
        r.response.statusCode = 403;
      } else {
        r.response.headers.contentType = ContentType.json;
        r.response.write(jsonEncode(<String, dynamic>{'token': token}));
      }
      await r.response.close();
      return;
    }
    if (!authed) {
      r.response.statusCode = 401;
      await r.response.close();
      return;
    }
    if (path == '/api/v1/info') {
      r.response.headers.contentType = ContentType.json;
      r.response.write(jsonEncode(<String, dynamic>{
        'device': <String, dynamic>{'id': 'screen-1', 'name': 'شاشة السيرفر'},
        'protocol': 1,
      }));
    } else if (path == '/api/v1/status') {
      r.response.headers.contentType = ContentType.json;
      r.response.write(jsonEncode(<String, dynamic>{'status': 'playing'}));
    } else if (path == '/api/v1/call') {
      _n++;
      final Map<String, dynamic> call = <String, dynamic>{
        'id': 'call-$_n',
        'from': j['from'],
        'role': j['role'],
        'timeoutSec': j['timeoutSec'],
        'answeredBy': '',
      };
      _calls.add('call-$_n');
      _broadcast(<String, dynamic>{'type': 'call.ringing', 'call': call});
      r.response.headers.contentType = ContentType.json;
      r.response.write(jsonEncode(<String, dynamic>{'call': call}));
    } else {
      final RegExpMatch? m =
          RegExp(r'^/api/v1/call/([^/]+)/answer$').firstMatch(path);
      if (m == null || !_calls.contains(m.group(1))) {
        r.response.statusCode = 404;
      } else {
        _broadcast(<String, dynamic>{
          'type': 'call.ended',
          'call': <String, dynamic>{
            'id': m.group(1),
            'from': 'أحمد',
            'role': 'manager',
            'timeoutSec': 45,
            'answeredBy': 'manager',
          },
        });
        r.response.headers.contentType = ContentType.json;
        r.response.write(jsonEncode(<String, dynamic>{'ok': true}));
      }
    }
    await r.response.close();
  }

  void _broadcast(Map<String, dynamic> j) {
    for (final WebSocket ws in _sockets) {
      ws.add(jsonEncode(j));
    }
  }

  Future<void> stop() async {
    for (final WebSocket ws in _sockets) {
      await ws.close();
    }
    await _http.close(force: true);
    _udp.close();
  }
}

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
    discovery = TvDiscovery(
      port: screen.udpPort,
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

  test('a wrong PIN is refused with a line that says what to do', () async {
    final TvClient client = TvClient(
      screen: TvScreen(
          id: 'screen-1', name: 'شاشة', ip: '127.0.0.1', port: screen.port),
    );
    await expectLater(
      client.pair(pin: '000000', client: 'manager', name: 'أحمد'),
      throwsA(isA<TvError>()
          .having((TvError e) => e.statusCode, 'status', 403)
          .having((TvError e) => e.message, 'message', contains('PIN'))),
    );
  });

  test('the PIN buys a token, and without it the screen refuses', () async {
    final TvScreen s = TvScreen(
        id: 'screen-1', name: 'شاشة', ip: '127.0.0.1', port: screen.port);
    final TvClient client = TvClient(screen: s);
    await expectLater(
      client.info(),
      throwsA(isA<TvError>().having((TvError e) => e.statusCode, 'status', 401)),
    );
    final String token =
        await client.pair(pin: FakeScreen.pin, client: 'manager', name: 'أحمد');
    expect(token, FakeScreen.token);
    final Map<String, dynamic> info = await client.info();
    expect((info['device'] as Map)['name'], 'شاشة السيرفر');
    expect((await client.status())['status'], 'playing');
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

  test('talking to an address outside the network is refused locally',
      () async {
    final TvClient client = TvClient(
      screen: TvScreen(id: 'x', name: 'شاشة', ip: '8.8.8.8', port: 47800),
    );
    await expectLater(
      client.info(),
      throwsA(isA<TvError>().having(
        (TvError e) => e.message,
        'message',
        contains('الشبكة الداخلية'),
      )),
    );
  });

  test('the manager pairs once, rings, and the answer comes back', () async {
    final TvController c = TvController(
      discovery: TvDiscovery(
        port: screen.udpPort,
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

  test('a call rings on the screen and ends when someone answers', () async {
    final TvScreen s = TvScreen(
        id: 'screen-1', name: 'شاشة', ip: '127.0.0.1', port: screen.port);
    final TvClient client = TvClient(screen: s);
    await client.pair(pin: FakeScreen.pin, client: 'manager', name: 'أحمد');

    final List<TvEvent> events = <TvEvent>[];
    final StreamSubscription<TvEvent> sub = client.events().listen(events.add);
    await Future<void>.delayed(const Duration(milliseconds: 200));

    final TvCall call =
        await client.call(from: 'أحمد', role: 'manager', timeoutSec: 45);
    expect(call.id, 'call-1');
    expect(call.timeoutSec, 45);

    await _until(() => events.any((TvEvent e) => e.type == 'call.ringing'));
    expect(events.first.type, 'call.ringing');
    expect(events.first.call?.from, 'أحمد');

    await client.answer(call.id, by: 'manager');
    await _until(() => events.any((TvEvent e) => e.type == 'call.ended'));
    final TvEvent ended =
        events.firstWhere((TvEvent e) => e.type == 'call.ended');
    expect(ended.call?.id, 'call-1');
    expect(ended.call?.isAnswered, isTrue);
    await sub.cancel();
  });
}
