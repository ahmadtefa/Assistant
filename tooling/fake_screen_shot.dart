import 'dart:convert';
import 'dart:io';

/// The reception screen's own side of the protocol, running as a separate
/// process on this machine, so a picture of the office program is a picture of
/// the program finding a real screen over the network. Nothing here is drawn
/// into the picture; it only answers the packets the screen program answers.
Future<void> main() async {
  const String token = 'shot-token';
  final HttpServer http =
      await HttpServer.bind(InternetAddress.anyIPv4, 47800);
  final RawDatagramSocket udp = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4, 47801,
      reuseAddress: true);
  udp.broadcastEnabled = true;
  udp.listen((RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    final Datagram? d = udp.receive();
    if (d == null) return;
    Map<String, dynamic> packet;
    try {
      packet = Map<String, dynamic>.from(jsonDecode(utf8.decode(d.data)) as Map);
    } catch (_) {
      return;
    }
    if (packet['type'] != 'discover') return;
    final List<int> answer = utf8.encode(jsonEncode(<String, dynamic>{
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
    udp.send(answer, d.address, d.port);
    File('fake-screen-hits.log').writeAsStringSync(
        'answered ${d.address.address}:${d.port}\n',
        mode: FileMode.append);
  });
  File('fake-screen-hits.log').writeAsStringSync(
      'fake reception screen on 47800/47801\n');
  stdout.writeln('fake reception screen on 47800/47801');
  await for (final HttpRequest r in http) {
    await _answer(r, token);
  }
}

Future<void> _answer(HttpRequest r, String token) async {
  final String path = r.uri.path;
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
  stdout.writeln('${r.method} $path');
}
