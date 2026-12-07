import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// The reception screen's own side of the protocol, running as a separate
/// process on this machine, so a picture of the office program is a picture of
/// the program talking to a screen over the network. Nothing here is drawn
/// into the picture: it only answers the packets the screen program answers.
Future<void> main() async {
  const String token = 'shot-token';
  final StringBuffer log = StringBuffer();
  void note(String line) {
    log.writeln('${DateTime.now().toIso8601String()} $line');
    File('fake-screen-hits.log').writeAsStringSync(log.toString());
  }

  final HttpServer http =
      await HttpServer.bind(InternetAddress.anyIPv4, 47800);
  final RawDatagramSocket udp = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4, 47801,
      reuseAddress: false);
  udp.broadcastEnabled = true;
  note('fake reception screen on 47800/47801');

  final List<String> targets = <String>['127.0.0.1'];
  for (final NetworkInterface i in await NetworkInterface.list(
      type: InternetAddressType.IPv4)) {
    for (final InternetAddress a in i.addresses) {
      if (!a.isLoopback) targets.add(a.address);
    }
  }
  note('announcing to $targets');

  final List<int> announce = utf8.encode(jsonEncode(<String, dynamic>{
    'kayan': 'tv',
    'v': 1,
    'type': 'announce',
    'device': <String, dynamic>{
      'id': 'screen-1',
      'name': 'شاشة الريسبشن',
      'role': 'screen',
      'protocol': 1,
      'version': '1.0.0',
      'ip': '127.0.0.1',
      'port': 47800,
    },
  }));
  for (final String t in targets) {
    try {
      udp.send(announce, InternetAddress(t), 47801);
    } catch (_) {}
  }
  Timer.periodic(const Duration(seconds: 2), (Timer _) {
    for (final String t in targets) {
      try {
        udp.send(announce, InternetAddress(t), 47801);
      } catch (_) {}
    }
  });

  udp.listen((RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    final Datagram? d = udp.receive();
    if (d == null) return;
    Map<String, dynamic> packet;
    try {
      packet = Map<String, dynamic>.from(jsonDecode(utf8.decode(d.data)) as Map);
    } catch (_) {
      note('unreadable packet from ${d.address.address}:${d.port}');
      return;
    }
    if (packet['type'] != 'discover') return;
    udp.send(announce, d.address, d.port);
    note('answered ${d.address.address}:${d.port}');
  });

  await for (final HttpRequest r in http) {
    await _answer(r, token, note);
  }
}

Future<void> _answer(
    HttpRequest r, String token, void Function(String) note) async {
  final String path = r.uri.path;
  note('${r.method} $path');
  if (path == '/ws') {
    final WebSocket socket = await WebSocketTransformer.upgrade(r);
    socket.listen((Object? _) {});
    return;
  }
  final String body = await utf8.decoder.bind(r).join();
  final Map<String, dynamic> json = body.isEmpty
      ? <String, dynamic>{}
      : Map<String, dynamic>.from(jsonDecode(body) as Map);
  r.response.headers.contentType = ContentType.json;
  if (path == '/api/v1/pair') {
    r.response.write(jsonEncode(<String, dynamic>{'token': token}));
  } else if (path == '/api/v1/display' && r.method == 'GET') {
    r.response.write(jsonEncode(<String, dynamic>{'headerVisible': true}));
  } else if (path == '/api/v1/info') {
    r.response.write(jsonEncode(<String, dynamic>{
      'device': <String, dynamic>{'id': 'screen-1', 'name': 'شاشة الريسبشن'},
      'protocol': 1,
    }));
  } else if (path == '/api/v1/brand' && r.method == 'GET') {
    r.response.write(jsonEncode(<String, dynamic>{'name': '', 'logoFile': ''}));
  } else if (path == '/api/v1/live/start') {
    r.response.write(jsonEncode(<String, dynamic>{
      'sessionId': json['sessionId'],
      'accepted': true,
      'answer': <String, dynamic>{'type': 'answer', 'sdp': 'v=0\r\n'},
    }));
  } else {
    r.response.write(jsonEncode(<String, dynamic>{'ok': true}));
  }
  await r.response.close();
}
